`timescale 1ns / 1ps



module conv2_top #(

    parameter NUM_CH = 4,
    parameter DATA_W = 16,
    parameter IN_W = 26,
    parameter IN_H = 26

)(
    input wire clk,
    input wire rst,


    input logic conv_valid,
    input logic [DATA_W - 1:0] conv_in [NUM_CH -1 : 0],

    output logic [DATA_W - 1:0] pool_out [NUM_CH -1 : 0],
    output logic pool_valid,
    output logic pool_last
    );

    logic [NUM_CH-1:0] pool_valid_ch;
    logic [NUM_CH-1:0] pool_last_ch;

    genvar c;
    generate
        for(c = 0; c< NUM_CH; c= c+ 1) begin : gen_ch

            wire signed [DATA_W-1:0] conv_signed;
            wire signed [DATA_W-1:0] relu_signed;
            wire relu_valid;


            assign conv_signed = $signed(conv_in[c]);

            relu # (    
                .DATA_W(DATA_W)
            ) u_relu (
                .clk       (clk),
                .rst       (rst),
                .in_data   (conv_signed),
                .in_valid  (conv_valid),
                .out_data  (relu_signed),
                .out_valid (relu_valid)
            );


            maxpool2x2_stream # ( 
                .DATA_W(DATA_W),
                .IN_W(IN_W),
                .IN_H(IN_H)
            ) u_maxpool (
                .clk        (clk),
                .rst        (rst),
                .in_data    (relu_signed),
                .in_valid   (relu_valid),
                .pool_out   (pool_out[c]),
                .pool_valid (pool_valid_ch[c]),
                .pool_last  (pool_last_ch[c])
            );

            
        end


   




    endgenerate

 always_comb begin
        pool_valid = pool_valid_ch[0];
        pool_last  = pool_last_ch[0];
    end


endmodule
