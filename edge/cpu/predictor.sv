`timescale 1ns/1ps
module predictor (
    input wire clk, reset, train, taken,
    input wire [31:0] fetch_pc, branch_pc,
    output wire predict
);
    reg [1:0] counters [0:63];
    wire [5:0] index = branch_pc[7:2];
    wire [1:0] old = counters[index];
    assign predict = counters[fetch_pc[7:2]][1];
    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i=0; i<64; i=i+1) counters[i] <= 2'b01;
        end else if (train) begin
            if (taken && old != 3) counters[index] <= old + 1'b1;
            if (!taken && old != 0) counters[index] <= old - 1'b1;
        end
    end
endmodule
