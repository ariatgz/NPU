`timescale 1ns / 1ps

module relu # (
    parameter DATA_W = 16
    )(

        input wire clk,
        input wire rst,
        input wire signed [DATA_W-1 : 0] in_data ,
        input wire  in_valid,
        output reg signed [DATA_W-1 : 0] out_data,
        output reg out_valid
    );

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            out_data <= {DATA_W{1'b0}};
            out_valid <= 1'b0;
        end else begin
            if(in_valid)begin
                out_valid <= 1'b1;
                if(in_data[DATA_W - 1] == 1'b1) begin
                    out_data <= {DATA_W{1'b0}};
                end else begin
                    out_data<= in_data;
                end

            end else begin
                out_valid <= 1'b0;
            end



        end
        
    end






endmodule
