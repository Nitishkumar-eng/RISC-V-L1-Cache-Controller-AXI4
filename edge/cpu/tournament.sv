`timescale 1ns/1ps
// Non-speculative history. Save each vote and hashed index until resolution.
module tournament(
    input wire clk, reset, train, taken, local_vote,
    input wire [31:0] pc, xpc,
    input wire [9:0] resolved,
    output wire [9:0] token,
    output wire vote
);
    reg [7:0] history;
    reg [1:0] global_table [0:255];
    reg [1:0] chooser [0:63];
    wire [7:0] key=pc[9:2]^history;
    wire global_vote=global_table[key][1];
    assign token={local_vote,global_vote,key};
    assign vote=chooser[pc[7:2]][1] ? global_vote : local_vote;
    function automatic [1:0] train_counter(input [1:0] c, input up);
        train_counter=up ? (c==3 ? c : c+1'b1) : (c==0 ? c : c-1'b1);
    endfunction
    integer i;
    always @(posedge clk) begin
        if (reset) begin
            history<=0;
            for (i=0;i<256;i=i+1) global_table[i]<=1;
            for (i=0;i<64;i=i+1) chooser[i]<=1;
        end else if (train) begin
            history<={history[6:0],taken};
            global_table[resolved[7:0]]<=train_counter(global_table[resolved[7:0]],taken);
            if (resolved[9]!=resolved[8])
                chooser[xpc[7:2]]<=train_counter(chooser[xpc[7:2]],resolved[8]==taken);
        end
    end
endmodule
