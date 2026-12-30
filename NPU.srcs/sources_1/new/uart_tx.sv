`timescale 1ns / 1ps
// The UART MODULES ARE AI-GENERATED FOR THE SOLE PURPOSE OF TESTING.
// ============================================================================
// uart_tx
//   8N1 transmitter. Pulse start with data stable; busy stays high until the
//   stop bit has finished. start is ignored while busy.
// ============================================================================

module uart_tx #(
    parameter int CLKS_PER_BIT = 87
)(
    input  logic       clk,
    input  logic       rst,
    input  logic [7:0] data,
    input  logic       start,
    output logic       tx,
    output logic       busy
    );

    localparam int CNT_W = $clog2(CLKS_PER_BIT);

    logic [CNT_W-1:0] clk_cnt;
    logic [3:0]       bit_cnt;     // 0..9 : start, 8 data, stop
    logic [9:0]       shreg;       // {stop, data[7:0], start}

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            busy    <= 1'b0;
            clk_cnt <= '0;
            bit_cnt <= '0;
            shreg   <= 10'h3FF;
            tx      <= 1'b1;
        end else begin
            if (!busy) begin
                tx <= 1'b1;
                if (start) begin
                    shreg   <= {1'b1, data, 1'b0};
                    clk_cnt <= '0;
                    bit_cnt <= '0;
                    busy    <= 1'b1;
                    tx      <= 1'b0;                    // start bit
                end
            end else begin
                if (clk_cnt == CLKS_PER_BIT - 1) begin
                    clk_cnt <= '0;
                    shreg   <= {1'b1, shreg[9:1]};
                    tx      <= shreg[1];                // next bit
                    if (bit_cnt == 4'd9) begin
                        busy <= 1'b0;                   // stop bit finished
                        tx   <= 1'b1;
                    end else begin
                        bit_cnt <= bit_cnt + 1'b1;
                    end
                end else begin
                    clk_cnt <= clk_cnt + 1'b1;
                end
            end
        end
    end

endmodule
