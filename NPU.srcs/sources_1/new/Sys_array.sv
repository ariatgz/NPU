`timescale 1ns / 1ps

//Input is a picture data (0 - 255)
// weights: 16-bit but we take the lower 8 bit
// output: 8b sign extended to 16b.


module sys_array(

    input logic clk,
    input logic reset,

    // 3x3 image
    input  logic [7:0] data_in [2:0][2:0],
    input logic [15:0] weights [3:0][2:0][2:0],
    input  logic [15:0] bias [3:0],
    output logic [15:0] mac_out [3:0]
    );

    logic signed [31:0] acc[3:0];
    logic signed [31:0] acc_shifted[3:0];
    logic signed [7:0]  acc_sat [3:0];

    parameter SHIFT_CONV = 4;

    function automatic logic signed [7:0] satInt8(input logic signed [31:0] val );
        begin
            if(val > 32'sd127) satInt8 = 8'sd127;
            else if (val < -32'sd128) satInt8=-8'sd128;
            else satInt8 = val[7:0];
        end
    endfunction


genvar i;
generate
    
    for(i =0; i<4; i=i+1) begin: PE 
        integer j, k;

        always_comb begin
            // putting the bias into the final accumulated value, works as the base
            acc[i] = $signed(bias[i]);

            for (j = 0 ; j <3 ; j= j+1 ) begin
                for(k = 0; k < 3;k= k+1) begin
                    //data_in(Unsigned 8b) -> signed 9b (MSB=0)
                    logic signed [8:0] a_s;
                    logic signed [7:0] w_s;

                    a_s = $signed({1'b0,data_in[j][k]});
                    w_s = $signed(weights[i][j][k][7:0]);

                    acc[i] = acc[i] + (a_s * w_s);


                end
            end


            acc_shifted[i] = acc[i] >>> SHIFT_CONV;
            acc_sat[i] = satInt8(acc_shifted[i]);

            mac_out[i] = {{8{acc_sat[i][7]}},acc_sat[i]};

        end



    end

endgenerate

endmodule
