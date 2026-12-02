`timescale 1ns / 1ps


module fc_weight_rom #(

    parameter int FEAT_DIM = 676,
    parameter int NUM_CLASS = 10,
    parameter int DATA_W = 8,
    parameter string HEX_PATH = "fc_weights.hex"


)(
    input logic [$clog2(FEAT_DIM*NUM_CLASS)-1:0] addr,

    output logic signed [DATA_W-1:0]  data_out

    );

    localparam int DEPTH = FEAT_DIM * NUM_CLASS;

    logic [DATA_W-1:0] mem [0:DEPTH-1];

    initial begin
        $readmemh(HEX_PATH,mem);
    end


    always_comb begin
        if(addr < DEPTH) begin
            data_out = mem[addr];
        end else begin
            data_out = '0;
        end
    end
    
endmodule
