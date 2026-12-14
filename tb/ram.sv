`timescale 1ns/1ps
// 64 KiB AXI scoreboard RAM. Accepts all W beats even before AW.
module ram(input wire clk, reset, fail_read, fail_write,
    input wire [31:0] awaddr, araddr,
    input wire [7:0] awlen, arlen,
    input wire [2:0] awsize, arsize,
    input wire [1:0] awburst, arburst,
    input wire awvalid, arvalid,
    output wire awready, arready,
    input wire [31:0] m_wdata, input wire [3:0] wstrb,
    input wire wvalid, wlast,
    output wire wready, output reg bvalid,
    output reg [1:0] bresp, input wire bready,
    output wire [31:0] m_rdata,
    output reg rvalid, output wire rlast,
    output wire [1:0] rresp, input wire rready);
    reg [31:0] mem[0:16383], payload[0:3];
    reg [3:0] lanes[0:3];
    reg [31:0] wa,ra;
    reg [7:0] len;
    reg [2:0] count;
    reg [1:0] beat;
    reg have, last_seen, reading;
    reg [31:0] rng;
    integer reads,writes,before_aw,aw_first,stalls,i,j;
    assign arready=!reading && rng[0];
    assign awready=!have && !bvalid && rng[1];
    assign wready=!last_seen && !bvalid && rng[2];
    assign m_rdata=mem[ra[15:2]+beat];
    assign rlast=beat==3;
    assign rresp=fail_read && beat==1 ? 2 : 0;
    reg [40:0] held_w;
    reg [39:0] held_aw,held_ar;
    reg hs_w,hs_aw,hs_ar;
    initial for(i=0;i<16384;i=i+1) mem[i]=32'h51ab0000^i;
    always @(posedge clk) begin
        if(reset) begin
            have<=0; last_seen<=0; count<=0; bvalid<=0; reading<=0; rvalid<=0;
            reads<=0; writes<=0; rng<=32'h5a17b693; beat<=0;
            hs_w<=0; hs_ar<=0; hs_aw<=0; before_aw<=0; aw_first<=0; stalls<=0;
        end else begin
            rng<={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
            if(hs_w && (!wvalid || held_w[36:0]!=={wlast,wstrb,m_wdata})) $fatal(1,"unstable W");
            if(hs_aw && (!awvalid || held_aw!=={awaddr,awlen})) $fatal(1,"unstable AW");
            if(hs_ar && (!arvalid || held_ar!=={araddr,arlen})) $fatal(1,"unstable AR");
            hs_w<=wvalid&&!wready; hs_aw<=awvalid&&!awready; hs_ar<=arvalid&&!arready;
            held_w<={4'b0,wlast,wstrb,m_wdata}; held_aw<={awaddr,awlen}; held_ar<={araddr,arlen};
            if(hs_w || hs_ar || hs_aw) stalls<=stalls+1;
            if(arvalid && arready) begin
                if(araddr[31:16]!=16'h8000 || araddr[3:0]!=0 || arlen!=3 ||
                   arsize!=2 || arburst!=1) $fatal(1,"AR");
                reading<=1; ra<=araddr; beat<=0; reads<=reads+1;
            end
            if(reading && !rvalid && rng[3]) rvalid<=1;
            if(rvalid && rready) begin
                rvalid<=0; beat<=beat+1'b1;
                if(rlast) reading<=0;
            end
            if(awvalid && awready) begin
                if(awaddr[31:16]!=16'h8000 || awaddr[1:0]!=0 || awsize!=2 ||
                   awburst!=1 || (awlen!=0 && (awlen!=3 || awaddr[3:0]!=0))) $fatal(1,"AW");
                if(count==0 && !(wvalid && wready)) aw_first<=aw_first+1;
                wa<=awaddr; len<=awlen; have<=1;
            end
            if(wvalid && wready) begin
                if(!have && !(awvalid && awready) && count==0) before_aw<=before_aw+1;
                if(count>=4 || !wstrb) $fatal(1,"W");
                payload[count]<=m_wdata; lanes[count]<=wstrb;
                count<=count+1'b1; last_seen<=wlast;
            end
            if(have && last_seen && rng[4]) begin
                if(count!=len+1) $fatal(1,"WLAST");
                for(i=0;i<count;i=i+1) begin
                    if(len==3 && lanes[i]!=15) $fatal(1,"partial eviction");
                    for(j=0;j<4;j=j+1)
                        if(lanes[i][j] && !fail_write)
                            mem[wa[15:2]+i][j*8+:8]<=payload[i][j*8+:8];
                end
                bvalid<=1; bresp<=fail_write ? 2 : 0; writes<=writes+1;
                have<=0; last_seen<=0; count<=0;
            end
            if(bvalid && bready) bvalid<=0;
        end
    end
endmodule
