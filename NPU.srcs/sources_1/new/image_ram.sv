`timescale 1ns / 1ps

// ============================================================================
// image_ram
//   Input image memory with a write port, replacing rom_image_mem in NPU_TOP.
//   Power-up contents come from INIT_FILE ($readmemh, synthesises to BRAM
//   init), so the design still works with no UART connected. The UART loader
//   overwrites it at run time.
//
//   Read side behaves exactly like rom_image_mem: 1-clock latency, and
//   rd_data is 0 whenever rd_en is low (the line buffer relies on that).
// ============================================================================

module image_ram #(
    parameter int    ADDR_W    = 10,
    parameter int    IMAGE_SIZE = 784,
    parameter string INIT_FILE = "input_img.hex"
)(
    input  logic              clk,

    input  logic              wr_en,
    input  logic [ADDR_W-1:0] wr_addr,
    input  logic [7:0]        wr_data,

    input  logic              rd_en,
    input  logic [ADDR_W-1:0] rd_addr,
    output logic [7:0]        rd_data
    );

    localparam int DEPTH = 1 << ADDR_W;

    logic [7:0] mem [0:DEPTH-1];

    initial begin
        $readmemh(INIT_FILE, mem);
    end

    always_ff @(posedge clk) begin
        if (wr_en)
            mem[wr_addr] <= wr_data;
    end

    always_ff @(posedge clk) begin
        if (rd_en && rd_addr < IMAGE_SIZE)
            rd_data <= mem[rd_addr];
        else
            rd_data <= 8'h00;
    end

endmodule
