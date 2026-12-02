`timescale 1ns / 1ps



module conv_core1(

    input clk,
    input reset,
    input [7:0] data_in,
    input [7:0] x_count,

    input [15:0] weights [3:0][2:0][2:0],
    input [15:0] bias [3:0],

    output [15:0] mac_out[3:0]
    );

    logic [7:0] window [2:0][2:0];

    line_buffer u_line_buffer(
        .clk(clk),
        .reset(reset),
        .data_in(data_in),
        .x_count(x_count),
        .window_out(window)
    );

    sys_array u_sys_array(
        .clk(clk),
        .reset(reset),
        .data_in(window),
        .weights(weights),
        .bias(bias),
        .mac_out(mac_out)
    );


    

endmodule
