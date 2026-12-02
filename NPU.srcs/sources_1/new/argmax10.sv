`timescale 1ns / 1ps


module argmax10#(
    
    parameter int NUM_CLASS = 10


)(

    input logic signed [31:0] scores [0:NUM_CLASS-1],
    input logic scores_valid,

    output logic [3:0] class_idx,
    output logic class_valid

    );

    integer i;
    logic signed [31:0] max_val;
    logic [3:0]  max_idx;

    always_comb begin

        max_val = 32'sh8000_0000;
        max_idx = 4'd0;
        class_valid = scores_valid;

        if(scores_valid) begin
            for(i=0;i<NUM_CLASS;i++) begin
                if (scores[i] > max_val) begin
                    max_val = scores[i];
                    max_idx = i[3:0];
                end
            end
        end
        
    end

    assign class_idx = max_idx;

endmodule
