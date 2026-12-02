`timescale 1ns / 1ps


module conv1_wb_loader #(

    parameter int CHANNELS = 4,
    parameter int k = 3

)(
    input logic  clk,
    input logic reset,

    output logic [15:0] weights_out [CHANNELS-1:0][k-1:0][k-1:0],
    output logic [15:0] bias_out [CHANNELS-1:0]

    );

    localparam int WSIZE = CHANNELS * k * k;


    logic [15:0] weights_rom [0:WSIZE-1];
    logic [15:0] bias_rom [0:CHANNELS-1];


    initial begin
        $display("INFO: [WB_LOADER] Loading conv1 weight and bias....");
        $readmemh("conv1_weights.hex",weights_rom);
        $readmemh("conv1_bias.hex",bias_rom);
    end


    int ch, r, c;
    always_ff @( posedge clk or posedge reset ) begin 
        if(reset) begin
            for (ch = 0;ch < CHANNELS; ch++ ) begin
                bias_out[ch] <= 16'h0000;
                for (r = 0; r<k ;r++ ) begin
                    for (c = 0 ;c<k ;c++ ) begin
                        weights_out[ch][r][c] <= 16'h0000;
                    end
                end
            end
        end

        else begin
            for (ch = 0; ch<CHANNELS;ch++) begin
                bias_out[ch] <= bias_rom[ch];
                for (r = 0; r<k ;r++ ) begin
                    for (c = 0 ;c<k ;c++ ) begin
                        int idx;
                        idx = ch * k*k +r*k+ c;
                        weights_out [ch][r][c] <= weights_rom[idx];
                    end
                end
            end
        end
    
    end

endmodule
