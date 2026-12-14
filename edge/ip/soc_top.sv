`timescale 1ns/1ps
module soc_top (
    input wire clk, resetn,
    input wire [31:0] awaddr, wdata, araddr,
    input wire [2:0] awprot, arprot,
    input wire [3:0] wstrb,
    input wire awvalid, wvalid, arvalid, bready, rready,
    output wire awready, wready, arready,
    output wire bvalid, rvalid,
    output wire [1:0] bresp, rresp,
    output wire [31:0] rdata,
    input wire [31:0] gpio_in,
    output reg [31:0] gpio_out, gpio_oe,
    output wire irq
);
    wire psel, penable, pwrite;
    wire [31:0] paddr, pwdata;
    wire [2:0] pprot;
    wire [3:0] pstrb;
    reg [31:0] prdata;
    reg pslverr;
    wire gpio_sel = psel && paddr[31:12] == 20'h40000;
    wire timer_sel = psel && paddr[31:12] == 20'h40001;
    wire ram_sel = psel && paddr[31:12] == 20'h40002;
    wire decode_error = psel && !(gpio_sel || timer_sel || ram_sel);
    reg [1:0] delay_count;
    wire pready = !ram_sel || delay_count == 0;
    wire commit = penable && pready && !pslverr && pwrite;
    wire [11:0] offset = paddr[11:0];
    wire [31:0] mask = {{8{pstrb[3]}},{8{pstrb[2]}},{8{pstrb[1]}},{8{pstrb[0]}}};
    bridge bus (.*);

    reg [31:0] reload, count;
    reg running, periodic, irq_en, pending;
    assign irq = pending && irq_en;
    reg [31:0] mem [0:63];
    reg [31:0] ram_data;

    always @* begin
        prdata = 0;
        pslverr = 0;
        if (gpio_sel) begin
            case (offset)
                0: prdata = gpio_out;
                4: prdata = gpio_oe;
                8: begin
                    prdata = gpio_in;
                    pslverr = pwrite;
                end
                default: pslverr = 1;
            endcase
        end else if (timer_sel) begin
            case (offset)
                0: prdata = reload;
                4: begin
                    prdata = count;
                    pslverr = pwrite;
                end
                8: prdata = {29'b0, irq_en, periodic, running};
                12: prdata = {31'b0, pending};
                default: pslverr = 1;
            endcase
        end else if (ram_sel) begin
            prdata = ram_data;
            pslverr = |offset[11:8] || |offset[1:0];
        end
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            gpio_out <= 0;
            gpio_oe <= 0;
        end else if (gpio_sel && commit) begin
            if (offset == 0) gpio_out <= (gpio_out & ~mask) | (pwdata & mask);
            if (offset == 4) gpio_oe <= (gpio_oe & ~mask) | (pwdata & mask);
        end
    end

    // Control writes restart the timer. Expiry wins over a concurrent W1C.
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            reload <= 0;
            count <= 0;
            running <= 0;
            periodic <= 0;
            irq_en <= 0;
            pending <= 0;
        end else begin
            if (timer_sel && commit && offset == 0)
                reload <= (reload & ~mask) | (pwdata & mask);
            if (timer_sel && commit && offset == 12 && pstrb[0] && pwdata[0])
                pending <= 0;
            if (timer_sel && commit && offset == 8 && pstrb[0]) begin
                {irq_en,periodic,running} <= pwdata[2:0];
                count <= pwdata[0] ? reload : 0;
            end else if (running) begin
                if (count <= 1) begin
                    pending <= 1;
                    running <= periodic;
                    count <= periodic ? reload : 0;
                end else count <= count - 1;
            end
        end
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) delay_count <= 0;
        else if (ram_sel && !penable) delay_count <= 2;
        else if (delay_count != 0) delay_count <= delay_count - 1;
    end

    // No RAM reset. Software must initialize bytes before reading them.
    integer i;
    always @(posedge clk) begin
        if (ram_sel && !penable) ram_data <= mem[offset[7:2]];
        if (ram_sel && commit)
            for (i=0; i<4; i=i+1)
                if (pstrb[i]) mem[offset[7:2]][8*i+:8] <= pwdata[8*i+:8];
    end
endmodule
