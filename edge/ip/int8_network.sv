`timescale 1ns/1ps
// Sequential 4 -> 4 -> 4 inference with one shared MAC tile.
// A model consists of 18 accepted words. Configuration wins an idle tie.
module int8_network (
    input wire clk, rst_n,
    input wire cfg_valid,
    output wire cfg_ready,
    input wire [31:0] cfg_data,
    input wire in_valid,
    output wire in_ready,
    input wire [31:0] features,
    output wire out_valid,
    input wire out_ready,
    output wire [31:0] scores
);
    localparam IDLE=0, HIDDEN=1, WAIT_HIDDEN=2, OUTPUT_LAYER=3, WAIT_OUTPUT=4;
    reg [2:0] state;
    reg [4:0] offset;
    reg [1:0] column;
    reg loaded;
    reg [31:0] model [0:17];
    reg [31:0] vector_reg;
    wire second = state == OUTPUT_LAYER || state == WAIT_OUTPUT;
    wire sending = state == HIDDEN || state == OUTPUT_LAYER;
    wire [4:0] base = second ? 5'd9 : 5'd0;
    wire signed [7:0] activation = vector_reg[8*column+:8];
    wire [31:0] weights = model[base+column];
    wire [127:0] biases = {model[base+7],model[base+6],model[base+5],model[base+4]};
    wire [4:0] shift = model[base+8][4:0];
    wire tile_ready, tile_valid;
    wire [31:0] tile_result;
    wire consume = state == WAIT_HIDDEN || (state == WAIT_OUTPUT && out_ready);

    assign cfg_ready = rst_n && state == IDLE;
    assign in_ready = cfg_ready && loaded && !cfg_valid;
    assign out_valid = rst_n && state == WAIT_OUTPUT && tile_valid;
    assign scores = tile_result;

    int8_accel tile (
        .clk(clk), .rst_n(rst_n),
        .in_valid(sending), .in_ready(tile_ready), .in_last(column == 3),
        .activation(activation), .weights(weights), .bias(biases),
        .shift(shift), .relu(!second), .out_valid(tile_valid),
        .out_ready(consume), .result(tile_result)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            loaded <= 0;
            offset <= 0;
            column <= 0;
            vector_reg <= 0;
        end else begin
            if (cfg_valid && cfg_ready) begin
                model[offset] <= cfg_data;
                loaded <= offset == 17;
                offset <= offset == 17 ? 0 : offset + 1'b1;
            end
            case (state)
                IDLE: if (in_valid && in_ready) begin
                    vector_reg <= features;
                    state <= HIDDEN;
                end
                HIDDEN, OUTPUT_LAYER: if (tile_ready) begin
                    column <= column + 1'b1;
                    if (column == 3) state <= second ? WAIT_OUTPUT : WAIT_HIDDEN;
                end
                WAIT_HIDDEN: if (tile_valid) begin
                    vector_reg <= tile_result;
                    state <= OUTPUT_LAYER;
                end
                WAIT_OUTPUT: if (tile_valid && out_ready) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
