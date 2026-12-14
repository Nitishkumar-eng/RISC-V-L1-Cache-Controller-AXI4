`timescale 1ns/1ps
// Three stages, combinational instruction and aligned data word reads.
module core #(parameter DYNAMIC=2, parameter STALLABLE=0) (
    input wire clk, reset, mem_ready,
    output wire mem_req, mem_write,
    output wire [3:0] request_mask,
    output reg [31:0] pc,
    input wire [31:0] insn,
    output wire [31:0] addr, wdata,
    output wire [3:0] wmask,
    output wire load,
    input wire [31:0] rdata,
    output reg halted,
    output wire retire, fault,
    output reg [31:0] xpc, ir,
    output reg [31:0] next_pc, result,
    output wire [4:0] dest,
    output wire branch, miss, redirect
);
    function automatic [31:0] bimm(input [31:0] v);
        bimm={{19{v[31]}},v[31],v[7],v[30:25],v[11:8],1'b0};
    endfunction

    // F: predict conditional direction, compute direct targets from instruction.
    wire prediction;
    reg taken;
    predictor bht(clk,reset,branch,taken,pc,xpc,prediction);
    wire [9:0] token;
    reg [9:0] dtoken, xtoken;
    wire hybrid;
    tournament tournament_bp(clk,reset,branch,taken,prediction,pc,xpc,xtoken,token,hybrid);
    wire guess = (DYNAMIC==2 ? hybrid : DYNAMIC==1 && prediction) && insn[6:0]==7'h63;
    wire [31:0] jump_offset={{11{insn[31]}},insn[31],insn[19:12],insn[20],insn[30:21],1'b0};
    wire [31:0] fetch_next = insn[6:0]==7'h6f ? pc+jump_offset :
                             guess ? pc+bimm(insn) : pc+4;

    // D: capture forwarded operands at the same edge as older writeback.
    reg dv, xv, dguess, xguess;
    reg [31:0] dpc, di, dpred, xpred, a, b;
    reg [31:0] regs [0:31];
    wire [4:0] rs1=di[19:15], rs2=di[24:20];
    wire [31:0] src1 = rs1==0 ? 0 : rs1==dest ? result : regs[rs1];
    wire [31:0] src2 = rs2==0 ? 0 : rs2==dest ? result : regs[rs2];

    // X: execute, resolve control flow, access memory and retire atomically.
    wire [6:0] op=ir[6:0], f7=ir[31:25];
    wire [2:0] f=ir[14:12];
    wire [31:0] imm={{20{ir[31]}},ir[31:20]};
    wire [31:0] simm={{20{ir[31]}},ir[31:25],ir[11:7]};
    wire [31:0] rhs=op==7'h13 ? imm : b;
    wire [31:0] upper={ir[31:12],12'b0};
    wire [31:0] effective=a+(op==7'h23 ? simm : imm);
    assign addr={effective[31:2],2'b0};
    wire [4:0] shift={effective[1:0],3'b0};
    wire [31:0] read_part=rdata >> shift;
    assign wdata=b << shift;
    reg illegal, write_rd;
    reg [3:0] lanes;
    always @* begin
        illegal=0;
        write_rd=1;
        taken=0;
        lanes=0;
        result=0;
        next_pc=xpc+4;
        case (op)
            7'h37: result=upper;
            7'h17: result=xpc+upper;
            7'h6f: begin
                result=xpc+4;
                next_pc=xpc+{{11{ir[31]}},ir[31],ir[19:12],ir[20],ir[30:21],1'b0};
            end
            7'h67: begin
                illegal=f!=0;
                result=xpc+4;
                next_pc=(a+imm)&32'hfffffffe;
            end
            7'h63: begin
                write_rd=0;
                case(f)
                    0: taken=a==b;
                    1: taken=a!=b;
                    4: taken=$signed(a)<$signed(b);
                    5: taken=$signed(a)>=$signed(b);
                    6: taken=a<b;
                    7: taken=a>=b;
                    default: illegal=1;
                endcase
                if (taken) next_pc=xpc+bimm(ir);
            end
            7'h33,7'h13: begin
                if (op==7'h33 || f==1 || f==5)
                    illegal=f7!=0 && !(f7==7'h20 && (f==5 || (f==0 && op==7'h33)));
                case(f)
                    0: result=op==7'h33 && ir[30] ? a-b : a+rhs;
                    1: result=a<<rhs[4:0];
                    2: result={31'b0,$signed(a)<$signed(rhs)};
                    3: result={31'b0,a<rhs};
                    4: result=a^rhs;
                    5: if (ir[30]) result=$signed(a)>>>rhs[4:0];
                       else result=a>>rhs[4:0];
                    6: result=a|rhs;
                    7: result=a&rhs;
                endcase
            end
            7'h03: begin
                case(f)
                    0: result={{24{read_part[7]}},read_part[7:0]};
                    1: result={{16{read_part[15]}},read_part[15:0]};
                    2: result=rdata;
                    4: result={24'b0,read_part[7:0]};
                    5: result={16'b0,read_part[15:0]};
                    default: illegal=1;
                endcase
                if ((f[0] && effective[0]) || (f==2 && |effective[1:0])) illegal=1;
            end
            7'h23: begin
                write_rd=0;
                case(f)
                    0: lanes=4'b0001<<effective[1:0];
                    1: begin
                        lanes=4'b0011<<effective[1:0];
                        illegal=effective[0];
                    end
                    2: begin
                        lanes=15;
                        illegal=|effective[1:0];
                    end
                    default: illegal=1;
                endcase
            end
            7'h0f: begin
                write_rd=0;
                illegal=f!=0; // FENCE on a strictly ordered memory interface
            end
            default: illegal=1;
        endcase
    end
    wire active=xv && !reset && !halted;
    assign fault=active && (illegal || |next_pc[1:0]);
    assign mem_req=active && !fault && (op==7'h03 || op==7'h23);
    assign mem_write=mem_req && op==7'h23;
    assign request_mask=mem_write ? lanes : 0;
    wire stalled=STALLABLE && mem_req && !mem_ready;
    assign retire=active && !fault && !stalled;
    assign dest=retire && write_rd ? ir[11:7] : 0;
    assign load=retire && op==7'h03;
    assign wmask=retire ? lanes : 0;
    assign branch=retire && op==7'h63;
    assign miss=branch && (taken!=xguess);
    assign redirect=retire && (next_pc!=xpred);

    integer j;
    always @(posedge clk) begin
        if (reset) begin
            pc<=0;
            dv<=0;
            xv<=0;
            halted<=0;
            for (j=0;j<32;j=j+1) regs[j]<=0;
        end else if (!halted && !stalled) begin
            dtoken<=token;
            xtoken<=dtoken;
            if (dest!=0) regs[dest]<=result;
            if (fault) halted<=1;
            if (redirect) pc<=next_pc;
            else if (!fault) pc<=fetch_next;
            dv<=!redirect && !fault;
            xv<=dv && !redirect && !fault;
            dpc<=pc;
            di<=insn;
            dpred<=fetch_next;
            dguess<=guess;
            xpc<=dpc;
            ir<=di;
            xpred<=dpred;
            xguess<=dguess;
            a<=src1;
            b<=src2;
        end
    end
endmodule
