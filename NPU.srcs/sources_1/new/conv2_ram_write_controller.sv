`timescale 1ns / 1ps

// ============================================================================
// conv2_ram_write_controller
//   Turns the pooled stream into RAM writes at addresses 0, 1, 2, ...
//   One write per pool_valid, WRITE_COUNT writes in total (169 = 13x13).
//
//   Write enable and address are registered, so they come one clock after
//   i_conv2_valid. That is fine because maxpool2x2_stream holds pool_out
//   until its next result (at least 2 clocks later).
//
//   i_start : 1-clock pulse, arms the controller and clears o_done
//   o_done  : goes high with the last write and stays high until i_start
// ============================================================================

module conv2_ram_write_controller #(
    parameter int WRITE_COUNT = 169,
    parameter int ADDR_WIDTH  = 10
)(
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  i_start,
    input  logic                  i_conv2_valid,

    output logic                  o_ram_wr_en,
    output logic [ADDR_WIDTH-1:0] o_ram_addr,
    output logic                  o_done
    );

    logic                  armed;
    logic [ADDR_WIDTH-1:0] wr_cnt;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            armed       <= 1'b0;
            wr_cnt      <= '0;
            o_ram_wr_en <= 1'b0;
            o_ram_addr  <= '0;
            o_done      <= 1'b0;
        end else begin
            o_ram_wr_en <= 1'b0;

            if (i_start) begin
                armed  <= 1'b1;
                wr_cnt <= '0;
                o_done <= 1'b0;
            end else if (armed && i_conv2_valid) begin
                o_ram_wr_en <= 1'b1;
                o_ram_addr  <= wr_cnt;
                wr_cnt      <= wr_cnt + 1'b1;

                if (wr_cnt == WRITE_COUNT-1) begin
                    armed  <= 1'b0;
                    o_done <= 1'b1;
                end
            end
        end
    end

endmodule
