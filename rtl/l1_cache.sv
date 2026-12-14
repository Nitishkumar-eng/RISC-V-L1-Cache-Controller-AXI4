`timescale 1ns/1ps
// One outstanding CPU word. Hold req and payload through the ready edge.
// The system decoder must route only cacheable normal memory here.
module l1_cache #(
    parameter integer KB=1, WAYS=2,
    parameter bit WB=1
)(
    input wire clk, reset, req, wr,
    input wire [31:0] addr, wdata,
    input wire [3:0] mask,
    output wire ready, error,
    output reg [31:0] rdata,
    output wire hit, miss, eviction, refill,
    output wire [31:0] awaddr, araddr,
    output wire [7:0] awlen, arlen,
    output wire [2:0] awsize, arsize,
    output wire [1:0] awburst, arburst,
    output wire awvalid, arvalid,
    input wire awready, arready,
    output wire [31:0] m_wdata,
    output wire [3:0] wstrb,
    output wire wvalid, wlast,
    input wire wready, bvalid,
    input wire [1:0] bresp,
    output wire bready,
    input wire [31:0] m_rdata,
    input wire rvalid, rlast,
    input wire [1:0] rresp,
    output wire rready
);
    localparam integer SETS=KB*64/WAYS, N=SETS*WAYS, IW=$clog2(SETS);
    localparam integer W=WAYS==1 ? 1 : $clog2(WAYS);
    if (KB<1 || KB>8 || (WAYS!=1 && WAYS!=2 && WAYS!=4)) begin : invalid
        initial $fatal(1,"illegal cache geometry");
    end
    localparam [3:0] IDLE=0, LOOK=1, SEND=2, RESP=3, READ_ADDR=4,
                     READ_DATA=5, INSTALL=6, FINISH=7, FAIL=8, DRAIN=9;
    reg [3:0] state;
    reg [127:0] lines [0:N-1];
    // Full line numbers simplify reconstruction for non-power-of-two sets.
    reg [27:0] tags [0:N-1];
    reg [N-1:0] valid, dirty;
    reg [W-1:0] age [0:N-1];
    reg [31:0] a, store;
    reg [3:0] be;
    reg write_q;
    reg [IW-1:0] idx;
    reg [W-1:0] chosen;
    reg [1:0] beat;
    reg [127:0] buffer_q;
    reg [31:0] dest;
    reg flushing, aw_done, data_done, bad;
    wire [IW+W-1:0] slot = idx*WAYS+chosen;
    reg found, empty;
    reg [W-1:0] selected;
    integer k;
    always @* begin
        selected=0; found=0; empty=0;
        for(k=0;k<WAYS;k=k+1) begin
            if(valid[idx*WAYS+k] && tags[idx*WAYS+k]==a[31:4]) begin
                selected=k; found=1;
            end else if(!found && !empty) begin
                if(!valid[idx*WAYS+k]) begin selected=k; empty=1; end
                else if(age[idx*WAYS+k]==WAYS-1) selected=k;
            end
        end
    end
    wire [IW+W-1:0] victim = idx*WAYS+selected;
    wire needs_write = valid[victim] && dirty[victim];
    assign ready=state==FINISH || state==FAIL;
    assign error=state==FAIL;
    assign hit=state==LOOK && found;
    assign miss=state==LOOK && !found;
    assign eviction=miss && needs_write;
    assign refill=state==INSTALL && !bad;
    assign awaddr=dest;
    assign awlen=flushing ? 8'd3 : 8'd0;
    assign awsize=3'd2;
    assign awburst=2'b01;
    assign awvalid=state==SEND && !aw_done;
    assign wvalid=state==SEND && !data_done;
    assign wlast=!flushing || beat==3;
    assign m_wdata=flushing ? buffer_q[beat*32+:32] : store;
    assign wstrb=flushing ? 4'hf : be;
    assign bready=state==RESP;
    assign araddr={a[31:4],4'b0};
    assign arlen=3;
    assign arsize=2;
    assign arburst=1;
    assign arvalid=state==READ_ADDR;
    assign rready=state==READ_DATA || state==DRAIN;

    function automatic [127:0] merge(input [127:0] old, input [1:0] word_idx,
                                    input [31:0] d, input [3:0] lanes);
        integer b;
        begin
            merge=old;
            for(b=0;b<4;b=b+1)
                if(lanes[b]) merge[word_idx*32+8*b+:8]=d[b*8+:8];
        end
    endfunction

    // Commit on successful completion only. A failed WT write leaves the
    // previous line untouched. A failed refill preserves the victim.
    wire commit_line=state==FINISH;
    integer i;
    always @(posedge clk) begin
        if(reset) begin
            state<=IDLE; valid<=0; dirty<=0; idx<=0; rdata<=0;
            beat<=0; bad<=0; flushing<=0; aw_done<=0; data_done<=0;
        end else begin
            if(commit_line) begin
                valid[slot]<=1;
                tags[slot]<=a[31:4];
                lines[slot]<=write_q ? merge(buffer_q,a[3:2],store,be) : buffer_q;
                dirty[slot]<=WB && (write_q || (found && dirty[slot]));
                for(i=0;i<WAYS;i=i+1) begin
                    if(i==chosen) age[idx*WAYS+i]<=0;
                    else if(valid[idx*WAYS+i] && (!found || age[idx*WAYS+i]<age[slot]))
                        age[idx*WAYS+i]<=age[idx*WAYS+i]+1'b1;
                end
            end
            case(state)
                IDLE: if(req) begin
                    a<=addr; store<=wdata; be<=mask; write_q<=wr;
                    idx<=addr[31:4]%SETS;
                    state<=LOOK; bad<=0;
                end
                LOOK: begin
                    chosen<=selected;
                    buffer_q<=lines[victim];
                    beat<=0; aw_done<=0; data_done<=0;
                    flushing<=!found && needs_write;
                    if(found) begin
                        rdata<=lines[victim][a[3:2]*32+:32];
                        dest<=a;
                        state<=write_q && !WB ? SEND : FINISH;
                    end else if(needs_write) begin
                        dest<={tags[victim],4'b0};
                        state<=SEND;
                    end else state<=READ_ADDR;
                end
                SEND: begin
                    if(awvalid && awready) aw_done<=1;
                    if(wvalid && wready) begin
                        if(wlast) data_done<=1;
                        else beat<=beat+1'b1;
                    end
                    if((aw_done || awready) && (data_done || (wready && wlast))) state<=RESP;
                end
                RESP: if(bvalid) begin
                    if(bresp!=0) state<=FAIL;
                    else if(flushing) begin
                        dirty[slot]<=0; beat<=0; state<=READ_ADDR;
                    end else state<=FINISH;
                end
                READ_ADDR: if(arready) begin beat<=0; state<=READ_DATA; end
                READ_DATA: if(rvalid) begin
                    buffer_q[beat*32+:32]<=m_rdata;
                    if(rresp!=0) bad<=1;
                    if(rlast) state<=beat==3 && !bad && rresp==0 ? INSTALL : FAIL;
                    else if(beat==3) state<=DRAIN;
                    else beat<=beat+1'b1;
                end
                DRAIN: if(rvalid && rlast) state<=FAIL;
                INSTALL: begin
                    rdata<=buffer_q[a[3:2]*32+:32];
                    dest<=a; flushing<=0; beat<=0;
                    state<=write_q && !WB ? SEND : FINISH;
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
