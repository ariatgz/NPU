`timescale 1ns / 1ps

module line_buffer(

    input logic clk,
    input logic reset,
    input logic [7:0] data_in,
    input logic [7:0] x_count,
    output logic [7:0] window_out [2:0][2:0]

    );


    parameter IMAGE_WIDTH = 28;

    // shift register

    logic [7:0] shift_reg [0: 2*IMAGE_WIDTH + 2];

    always_ff @( posedge clk or posedge reset ) begin 

        if(reset) begin
            int k;
            for(k=0; k <= 2*IMAGE_WIDTH + 2; k = k+1) begin
                shift_reg[k] <= 8'd0;
            end
        end else begin
            int k;

            for (k = 2*IMAGE_WIDTH + 2; k > 0; k--) begin
                shift_reg[k] <= shift_reg [k-1];
            end

            shift_reg[0] <= data_in;

        end
        
    end



    // 3 x 3 Window Extraction


    always_comb begin 

        for (int r = 0; r < 3 ; r = r + 1 ) begin
            for (int c = 0 ; c < 3 ; c = c + 1 ) begin
                window_out[r][c] = 8'd0;
            end
        end

        window_out[2][0] = shift_reg [2];
        window_out[2][1] = shift_reg [1];
        window_out[2][2] = shift_reg [0];
        
        window_out[1][0] = shift_reg [IMAGE_WIDTH + 2];
        window_out[1][1] = shift_reg [IMAGE_WIDTH + 1];
        window_out[1][2] = shift_reg [IMAGE_WIDTH];

        window_out[0][0] = shift_reg [2*IMAGE_WIDTH + 2];
        window_out[0][1] = shift_reg [2*IMAGE_WIDTH + 1];
        window_out[0][2] = shift_reg [2*IMAGE_WIDTH];

        
    end



endmodule
