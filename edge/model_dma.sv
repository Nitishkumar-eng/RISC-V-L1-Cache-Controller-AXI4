// A restricted AXI4 target: read 18 SRAM words, write the model aperture.
// AW may precede W. The write channel is backpressured until AW arrives.
module model_dma(
    input wire clk, rst_n, start,
    output wire ready, done, error,
    output wire [4:0] ram_index,
    input wire [31:0] ram_word,
    output wire cfg_valid,
    input wire cfg_ready,
    output wire [31:0] cfg_data
);
    wire [31:0] ar, aw;
    wire [7:0] arlen, awlen;
    wire [3:0] strb;
    wire arv, awv, rr, wv, last, br;
    reg reading, writing, response;
    reg [7:0] rleft, wleft;
    reg [31:0] rp, wp;
    reg [1:0] status;
    reg [4:0] received;
    wire bad_read = rp<32'h10000 || rp>=32'h10048 || |rp[1:0];
    wire bad_write = wp!=32'h20000+{25'd0,received,2'd0} ||
                     received>=18 || strb!=15 || last!=(wleft==0);
    wire wr=writing && (bad_write || cfg_ready);
    assign cfg_valid=writing && wv && !bad_write;
    assign ram_index=rp[6:2];

    pravaha_dma #(.CHANNELS(1),.MAX_BEATS(16)) dma(
        .clk(clk),.rst_n(rst_n),.cmd_valid(start),.cmd_ready(ready),
        .cmd_src(32'h10000),.cmd_dst(32'h20000),.cmd_bytes(32'd72),
        .done(done),.error(error),
        .m_araddr(ar),.m_arlen(arlen),.m_arvalid(arv),.m_arready(!reading),
        .m_rdata(ram_word),.m_rvalid(reading),.m_rready(rr),
        .m_rlast(rleft==0),.m_rresp(bad_read ? 2'b10 : 2'b00),
        .m_awaddr(aw),.m_awlen(awlen),.m_awvalid(awv),.m_awready(!writing && !response),
        .m_wdata(cfg_data),.m_wstrb(strb),.m_wvalid(wv),.m_wready(wr),.m_wlast(last),
        .m_bvalid(response),.m_bresp(status),.m_bready(br)
    );
    always @(posedge clk) begin
        if (!rst_n) begin
            reading<=0; writing<=0; response<=0; status<=0;
            rp<=0; wp<=0; received<=0; rleft<=0; wleft<=0;
        end else begin
            if (start && ready) received<=0;
            if (arv && !reading) begin
                rp<=ar; rleft<=arlen; reading<=1;
            end else if (reading && rr) begin
                rp<=rp+4; rleft<=rleft-1'b1;
                if (!rleft) reading<=0;
            end
            if (response && br) response<=0;
            if (awv && !writing && !response) begin
                wp<=aw; wleft<=awlen; writing<=1; status<=0;
            end else if (wv && wr) begin
                wp<=wp+4; wleft<=wleft-1'b1; received<=received+1'b1;
                if (bad_write) status<=2'b10;
                if (last) begin writing<=0; response<=1; end
            end
        end
    end
endmodule
