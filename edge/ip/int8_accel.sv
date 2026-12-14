`timescale 1ns/1ps
// One packet computes LANES output neurons. Lane zero occupies the low bits.
module int8_accel #(
    parameter integer LANES = 4,
    parameter integer ISOLATE = 1
) (
    input  wire clk, rst_n,
    input  wire in_valid, in_last,
    output wire in_ready,
    input  wire signed [7:0] activation,
    input  wire [8*LANES-1:0] weights,
    input  wire [32*LANES-1:0] bias,
    input  wire [4:0] shift,
    input  wire relu,
    output reg out_valid,
    input  wire out_ready,
    output wire [8*LANES-1:0] result
);
    reg pending, final_beat, first_beat, next_first;
    reg [4:0] scale;
    reg rectify;
    reg [32*LANES-1:0] initial_sum;
    reg [LANES-1:0] enabled;
    reg [8*LANES-1:0] x_reg, w_reg;
    wire advance = !out_valid || out_ready;
    assign in_ready = rst_n && advance;

    // Round magnitude to nearest with ties away from zero. The extra bit
    // represents abs(INT32_MIN) and leaves room for the rounding offset.
    function automatic [7:0] quantize(input signed [31:0] value,
                                      input [4:0] amount, input use_relu);
        reg [32:0] magnitude, rounded;
        begin
            magnitude = value[31] ? -{value[31],value} : {1'b0,value};
            rounded = magnitude;
            if (amount != 0)
                rounded = (magnitude + (33'd1 << (amount-1))) >> amount;
            if (value[31] && use_relu) quantize = 0;
            else if (value[31]) quantize = rounded >= 128 ? 8'h80 : -rounded[7:0];
            else quantize = rounded > 127 ? 8'h7f : rounded[7:0];
        end
    endfunction

    always @(posedge clk) begin
        if (!rst_n) begin
            next_first <= 1;
            pending <= 0;
            out_valid <= 0;
        end else if (advance) begin
            out_valid <= pending && final_beat;
            pending <= in_valid;
            if (in_valid) begin
                first_beat <= next_first;
                next_first <= in_last;
                final_beat <= in_last;
                if (next_first) begin
                    initial_sum <= bias;
                    scale <= shift;
                    rectify <= relu;
                end
            end
        end
    end

    for (genvar i=0; i<LANES; i=i+1) begin : lane
        wire signed [7:0] weight = weights[8*i+:8];
        wire useful = !ISOLATE || (activation != 0 && weight != 0);
        wire signed [7:0] x = x_reg[8*i+:8];
        wire signed [7:0] w = w_reg[8*i+:8];
        wire signed [15:0] product = x * w;
        reg signed [31:0] acc;
        reg [7:0] output_byte;
        wire signed [31:0] prior = first_beat ? initial_sum[32*i+:32] : acc;
        wire signed [31:0] sum = prior + (enabled[i] ? {{16{product[15]}},product} : 32'd0);
        assign result[8*i+:8] = output_byte;

        always @(posedge clk) begin
            if (!rst_n) begin
                x_reg[8*i+:8] <= 0;
                w_reg[8*i+:8] <= 0;
                enabled[i] <= 0;
                acc <= 0;
                output_byte <= 0;
            end else if (advance) begin
                if (in_valid) begin
                    enabled[i] <= useful;
                    if (useful) begin
                        x_reg[8*i+:8] <= activation;
                        w_reg[8*i+:8] <= weight;
                    end
                end
                if (pending) begin
                    if (first_beat || enabled[i]) acc <= sum;
                    if (final_beat) output_byte <= quantize(sum,scale,rectify);
                end
            end
        end
    end
endmodule
