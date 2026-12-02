`timescale 1ns / 1ps

// ============================================================================
// conv1_fsm
//   Streams the 28x28 image out of rom_image_mem, one pixel per clock,
//   in raster order (row 0 col 0 .. row 27 col 27).
//
//   rom_addr / rom_rd_en / x_count come straight from the counters (no
//   extra register), so the pixel at rom_addr arrives from the ROM one
//   clock later. NPU_TOP relies on this timing for its conv valid signal.
//
//   start : pulse (or level) - starts one pass over the image
//   done  : high after the last pixel was requested, until start drops
// ============================================================================

module conv1_fsm #(
    parameter int IMG_W    = 28,
    parameter int IMG_SIZE = IMG_W * IMG_W
)(
    input  logic        clk,
    input  logic        reset,
    input  logic        start,

    output logic        rom_rd_en,
    output logic [13:0] rom_addr,
    output logic [7:0]  x_count,     // column of the pixel being read
    output logic        done
    );

    typedef enum logic [1:0] {
        S_IDLE,
        S_RUN,
        S_DONE
    } state_t;

    state_t state;

    logic [13:0] pixel_cnt;   // 0 .. IMG_SIZE-1
    logic [7:0]  col_cnt;     // 0 .. IMG_W-1

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            state     <= S_IDLE;
            pixel_cnt <= '0;
            col_cnt   <= '0;
        end else begin
            case (state)
                S_IDLE: begin
                    pixel_cnt <= '0;
                    col_cnt   <= '0;
                    if (start)
                        state <= S_RUN;
                end

                S_RUN: begin
                    if (pixel_cnt == IMG_SIZE-1) begin
                        state <= S_DONE;
                    end else begin
                        pixel_cnt <= pixel_cnt + 14'd1;
                        col_cnt   <= (col_cnt == IMG_W-1) ? 8'd0 : col_cnt + 8'd1;
                    end
                end

                S_DONE: begin
                    if (!start)
                        state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    assign rom_rd_en = (state == S_RUN);
    assign rom_addr  = pixel_cnt;
    assign x_count   = col_cnt;
    assign done      = (state == S_DONE);

endmodule
