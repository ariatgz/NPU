`timescale 1ns/1ps

module fc_bias_rom #(
    parameter int NUM_CLASS  = 10,
    parameter int DATA_W     = 32,
    parameter string HEX_PATH = "fc_bias.hex"
)(
    input  logic [$clog2(NUM_CLASS)-1:0] addr,
    output logic signed [DATA_W-1:0]     data_out
);

    // ROM memory (int32)
    logic [DATA_W-1:0] mem [0:NUM_CLASS-1];

    initial begin
        $display("INFO[FC_ROM]: Loading fc_bias from %s ...", HEX_PATH);
        $readmemh(HEX_PATH, mem);
        $display("INFO[FC_ROM]: fc_bias ROM load complete (NUM_CLASS=%0d).", NUM_CLASS);
    end

    // Asynchronous read
    always_comb begin
        if (addr < NUM_CLASS)
            data_out = mem[addr];
        else
            data_out = '0;
    end

endmodule