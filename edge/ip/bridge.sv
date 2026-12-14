`timescale 1ns/1ps
module bridge (
    input wire clk, resetn,
    input wire [31:0] awaddr, wdata, araddr,
    input wire [2:0] awprot, arprot,
    input wire [3:0] wstrb,
    input wire awvalid, wvalid, arvalid, bready, rready,
    output wire awready, wready, arready,
    output reg bvalid, rvalid,
    output reg [1:0] bresp, rresp,
    output reg [31:0] rdata,
    output wire psel, penable,
    output reg pwrite,
    output wire [31:0] paddr, pwdata,
    output wire [2:0] pprot,
    output wire [3:0] pstrb,
    input wire [31:0] prdata,
    input wire pready, pslverr, decode_error
);
    localparam IDLE=2'd0, SETUP=2'd1, ACCESS=2'd2;
    reg [1:0] state;
    reg have_aw, have_w, have_ar, prefer_read;
    reg [31:0] wa, wd, ra;
    reg [2:0] wp, rp;
    reg [3:0] lanes;

    // Keep each slot occupied through APB completion. A blocked response
    // prevents reuse of its own direction only.
    assign awready = resetn && !have_aw && !bvalid;
    assign wready  = resetn && !have_w  && !bvalid;
    assign arready = resetn && !have_ar && !rvalid;
    assign paddr = pwrite ? wa : ra;
    assign pprot = pwrite ? wp : rp;
    assign pwdata = pwrite ? wd : 32'b0;
    assign pstrb = pwrite ? lanes : 4'b0;
    assign psel = state != IDLE;
    assign penable = state == ACCESS;
    wire [1:0] status = decode_error ? 2'b11 : pslverr ? 2'b10 : 2'b00;

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            state <= IDLE;
            have_aw <= 0;
            have_w <= 0;
            have_ar <= 0;
            prefer_read <= 0;
            pwrite <= 0;
            bvalid <= 0;
            rvalid <= 0;
            bresp <= 0;
            rresp <= 0;
            rdata <= 0;
            wa <= 0;
            wd <= 0;
            ra <= 0;
            wp <= 0;
            rp <= 0;
            lanes <= 0;
        end else begin
            if (awvalid && awready) begin
                have_aw <= 1;
                wa <= awaddr;
                wp <= awprot;
            end
            if (wvalid && wready) begin
                have_w <= 1;
                wd <= wdata;
                lanes <= wstrb;
            end
            if (arvalid && arready) begin
                have_ar <= 1;
                ra <= araddr;
                rp <= arprot;
            end
            if (bready) bvalid <= 0;
            if (rready) rvalid <= 0;
            case (state)
                IDLE: begin
                    if (have_aw && have_w && !(have_ar && prefer_read)) begin
                        pwrite <= 1;
                        state <= SETUP;
                    end else if (have_ar) begin
                        pwrite <= 0;
                        state <= SETUP;
                    end
                end
                SETUP: state <= ACCESS;
                ACCESS: if (pready) begin
                    state <= IDLE;
                    prefer_read <= pwrite;
                    if (pwrite) begin
                        have_aw <= 0;
                        have_w <= 0;
                        bvalid <= 1;
                        bresp <= status;
                    end else begin
                        have_ar <= 0;
                        rvalid <= 1;
                        rresp <= status;
                        rdata <= (status == 0) ? prdata : 0;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
