`timescale 1ns / 1ps

// ============================================================================
// conv2_ram_buffer
//   Simple dual-port RAM for one channel (one write port, one read port).
//   Written in the pattern Vivado maps to block RAM.
//
//   Read latency is 1 clock: put rd_addr in with rd_en=1, data_out is valid
//   after the next clock edge and holds until the next read.
//
//   o_wr_done is not used (kept so the port list matches fc_input_buffer).
// ============================================================================

module conv2_ram_buffer #(
    parameter int ADDR_W = 10,
    parameter int DATA_W = 16
)(
    input  logic              clk,

    input  logic              wr_en,
    input  logic [ADDR_W-1:0] wr_addr,
    input  logic [DATA_W-1:0] data_in,

    input  logic              rd_en,
    input  logic [ADDR_W-1:0] rd_addr,
    output logic [DATA_W-1:0] data_out,

    output logic              o_wr_done
    );

    localparam int DEPTH = 1 << ADDR_W;

    logic [DATA_W-1:0] mem [0:DEPTH-1];

    always_ff @(posedge clk) begin
        if (wr_en)
            mem[wr_addr] <= data_in;
    end

    always_ff @(posedge clk) begin
        if (rd_en)
            data_out <= mem[rd_addr];
    end

    assign o_wr_done = 1'b0;

endmodule
