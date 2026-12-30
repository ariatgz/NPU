`timescale 1ns / 1ps
// The UART MODULES ARE AI-GENERATED FOR THE SOLE PURPOSE OF TESTING.
// ============================================================================
// uart_ctrl
//   Host interface for NPU_TOP over a UART (8N1).
//
//   Host -> NPU : 784 raw pixel bytes (28x28, row-major, 0..255). After the
//                 last byte the loader resets the pipeline and starts one
//                 inference.
//   NPU -> Host : 42-byte frame every time a result becomes valid, whether
//                 the run was started over UART or with the button:
//                   byte 0      : 'R' (0x52)
//                   byte 1      : predicted digit 0..9
//                   bytes 2..41 : 10 x int32 scores, little-endian, class 0..9
//
//   Loader and sender are independent state machines, so a reply in flight
//   never blocks an incoming image. Pixels are accepted in IDLE and LOAD
//   only; bytes that arrive while the pipeline is being reset/started or is
//   running are dropped, so the host should wait for the reply (about 5 ms)
//   before sending the next image.
//
//   If the host stops mid-image for longer than TIMEOUT_CLKS the partial
//   image is discarded and the next byte starts at pixel 0 again.
//
//   rst is the hardware reset only (button); the controller drives the
//   pipeline's soft reset itself and must survive it.
// ============================================================================

module uart_ctrl #(
    parameter int CLKS_PER_BIT = 87,
    parameter int IMAGE_SIZE   = 784,
    parameter int ADDR_W       = 10,
    parameter int NUM_CLASS    = 10,
    parameter int TIMEOUT_CLKS = 5_000_000      // 0.5 s at 10 MHz
)(
    input  logic                clk,
    input  logic                rst,

    input  logic                rx,
    output logic                tx,

    // image RAM write port
    output logic                img_wr_en,
    output logic [ADDR_W-1:0]   img_wr_addr,
    output logic [7:0]          img_wr_data,

    // pipeline control
    output logic                soft_rst,       // request pipeline reset (level)
    output logic                start,          // request start (level, held a few clocks)
    input  logic                pipe_reset,     // pipeline reset as the datapath sees it

    // result
    input  logic                result_valid,
    input  logic [3:0]          result_class,
    input  logic signed [31:0]  scores [0:NUM_CLASS-1]
    );

    localparam int FRAME_LEN = 2 + 4*NUM_CLASS;  // 42

    // ------------------------------------------------------------------
    // UART primitives
    // ------------------------------------------------------------------
    logic [7:0] rx_data;
    logic       rx_valid;
    logic [7:0] tx_data;
    logic       tx_start;
    logic       tx_busy;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst), .rx(rx), .data(rx_data), .valid(rx_valid));

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst), .data(tx_data), .start(tx_start), .tx(tx), .busy(tx_busy));

    // ------------------------------------------------------------------
    // Loader: pixels -> image RAM -> soft reset -> start -> wait for result
    // ------------------------------------------------------------------
    typedef enum logic [2:0] {
        L_IDLE,         // waiting for the first pixel
        L_LOAD,         // receiving pixels
        L_RESET,        // hold soft reset
        L_WAIT_RST,     // wait for the pipeline reset to release
        L_START,        // hold start
        L_RUN           // inference running; back to IDLE when the result lands
    } load_state_t;

    load_state_t                   lstate;
    logic [ADDR_W-1:0]             pix_cnt;
    logic [$clog2(TIMEOUT_CLKS):0] idle_cnt;
    logic [3:0]                    hold_cnt;
    logic                          result_valid_d;
    logic                          result_rise;

    assign result_rise = result_valid & ~result_valid_d;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            lstate         <= L_IDLE;
            pix_cnt        <= '0;
            idle_cnt       <= '0;
            hold_cnt       <= '0;
            img_wr_en      <= 1'b0;
            img_wr_addr    <= '0;
            img_wr_data    <= '0;
            soft_rst       <= 1'b0;
            start          <= 1'b0;
            result_valid_d <= 1'b0;
        end else begin
            img_wr_en      <= 1'b0;
            result_valid_d <= result_valid;

            case (lstate)
                L_IDLE: begin
                    soft_rst <= 1'b0;
                    start    <= 1'b0;
                    pix_cnt  <= '0;
                    idle_cnt <= '0;
                    if (rx_valid) begin
                        img_wr_en   <= 1'b1;
                        img_wr_addr <= '0;
                        img_wr_data <= rx_data;
                        pix_cnt     <= 1;
                        lstate      <= L_LOAD;
                    end
                end

                L_LOAD: begin
                    if (rx_valid) begin
                        idle_cnt    <= '0;
                        img_wr_en   <= 1'b1;
                        img_wr_addr <= pix_cnt;
                        img_wr_data <= rx_data;
                        pix_cnt     <= pix_cnt + 1'b1;
                        if (pix_cnt == IMAGE_SIZE - 1) begin
                            hold_cnt <= '0;
                            soft_rst <= 1'b1;
                            lstate   <= L_RESET;
                        end
                    end else if (idle_cnt == TIMEOUT_CLKS - 1) begin
                        lstate <= L_IDLE;            // host gave up: resync
                    end else begin
                        idle_cnt <= idle_cnt + 1'b1;
                    end
                end

                L_RESET: begin
                    // a few clocks of soft reset (the pipeline's reset
                    // synchroniser stretches it by 2 more)
                    if (hold_cnt == 4'd3) begin
                        soft_rst <= 1'b0;
                        hold_cnt <= '0;
                        lstate   <= L_WAIT_RST;
                    end else begin
                        hold_cnt <= hold_cnt + 1'b1;
                    end
                end

                L_WAIT_RST: begin
                    if (!pipe_reset) begin
                        if (hold_cnt == 4'd3) begin
                            start    <= 1'b1;
                            hold_cnt <= '0;
                            lstate   <= L_START;
                        end else begin
                            hold_cnt <= hold_cnt + 1'b1;
                        end
                    end
                end

                L_START: begin
                    // hold long enough for the 3-stage start synchroniser
                    if (hold_cnt == 4'd7) begin
                        start    <= 1'b0;
                        idle_cnt <= '0;
                        lstate   <= L_RUN;
                    end else begin
                        hold_cnt <= hold_cnt + 1'b1;
                    end
                end

                L_RUN: begin
                    if (result_rise) begin
                        lstate <= L_IDLE;            // the sender reports it
                    end else if (idle_cnt == TIMEOUT_CLKS - 1) begin
                        lstate <= L_IDLE;            // should never happen
                    end else begin
                        idle_cnt <= idle_cnt + 1'b1;
                    end
                end

                default: lstate <= L_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // Sender: one 42-byte frame per result_valid rising edge
    // ------------------------------------------------------------------
    logic       sending;
    logic       send_req;
    logic [5:0] byte_idx;

    // byte of the reply frame currently selected
    logic [7:0]  frame_byte;
    logic [3:0]  score_sel;
    logic [1:0]  lane_sel;
    logic [31:0] score_word;

    always_comb begin
        score_sel  = (byte_idx < 6'd2) ? 4'd0 : 4'((byte_idx - 6'd2) >> 2);
        lane_sel   = 2'((byte_idx - 6'd2) & 6'd3);
        score_word = scores[score_sel];
        case (byte_idx)
            6'd0:    frame_byte = 8'h52;                        // 'R'
            6'd1:    frame_byte = {4'b0000, result_class};
            default: frame_byte = score_word[8*lane_sel +: 8];  // little-endian
        endcase
    end

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            sending  <= 1'b0;
            send_req <= 1'b0;
            byte_idx <= '0;
            tx_start <= 1'b0;
            tx_data  <= '0;
        end else begin
            tx_start <= 1'b0;

            // remember a result that lands while a frame is still going out
            if (result_rise)
                send_req <= 1'b1;

            if (!sending) begin
                if (result_rise || send_req) begin
                    sending  <= 1'b1;
                    send_req <= 1'b0;
                    byte_idx <= '0;
                end
            end else if (!tx_start && !tx_busy) begin
                if (byte_idx == FRAME_LEN) begin
                    sending <= 1'b0;
                end else begin
                    tx_data  <= frame_byte;
                    tx_start <= 1'b1;
                    byte_idx <= byte_idx + 1'b1;
                end
            end
        end
    end

endmodule
