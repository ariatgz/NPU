`timescale 1ns / 1ps
// The UART MODULES ARE AI-GENERATED FOR THE SOLE PURPOSE OF TESTING.
// ============================================================================
// uart_rx
//   8N1 receiver. Samples each bit in the middle of its period.
//   CLKS_PER_BIT = clk frequency / baud  (10 MHz / 115200 = 87)
//   data/valid: valid is a 1-clock pulse, data holds until the next byte.
//   A byte with a bad stop bit is dropped.
// ============================================================================

module uart_rx #(
    parameter int CLKS_PER_BIT = 87
)(
    input  logic       clk,
    input  logic       rst,
    input  logic       rx,
    output logic [7:0] data,
    output logic       valid
    );

    localparam int CNT_W = $clog2(CLKS_PER_BIT);

    // 2-stage synchroniser, idles high
    logic [1:0] rx_sync;
    logic       rx_s;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) rx_sync <= 2'b11;
        else     rx_sync <= {rx_sync[0], rx};
    end
    assign rx_s = rx_sync[1];

    typedef enum logic [1:0] { S_IDLE, S_START, S_DATA, S_STOP } state_t;
    state_t state;

    logic [CNT_W-1:0] clk_cnt;
    logic [2:0]       bit_idx;
    logic [7:0]       shreg;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            state   <= S_IDLE;
            clk_cnt <= '0;
            bit_idx <= '0;
            shreg   <= '0;
            data    <= '0;
            valid   <= 1'b0;
        end else begin
            valid <= 1'b0;

            case (state)
                S_IDLE: begin
                    clk_cnt <= '0;
                    if (!rx_s) state <= S_START;        // falling edge = start bit
                end

                S_START: begin
                    // wait to the middle of the start bit and confirm it
                    if (clk_cnt == CLKS_PER_BIT/2 - 1) begin
                        clk_cnt <= '0;
                        bit_idx <= '0;
                        state   <= rx_s ? S_IDLE : S_DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_DATA: begin
                    // one full bit later we are in the middle of data bit N
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt        <= '0;
                        shreg[bit_idx] <= rx_s;         // LSB first
                        if (bit_idx == 3'd7) state <= S_STOP;
                        else                 bit_idx <= bit_idx + 1'b1;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_STOP: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= '0;
                        state   <= S_IDLE;
                        if (rx_s) begin                 // good stop bit
                            data  <= shreg;
                            valid <= 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
