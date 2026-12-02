`timescale 1ns / 1ps

// ============================================================================
// fcl  (fully connected layer wrapper)
//   1. LOAD : read the 676 flattened features out of the flatten RAM
//             (fc_input_buffer) into feat_vec, one per clock.
//   2. RUN  : hold fc_core's start high so it computes the 10 scores.
//   3. DONE : scores stay valid until reset; argmax10 gives the digit.
//
//   RAM read is pipelined. The flatten RAM has a 1-clock read, and the
//   address here is registered, so each feature comes back 2 clocks after
//   it is requested:
//     clock k   : feat_rd_addr <= i
//     clock k+1 : RAM output   <= mem[i]   (rd_pipe holds i)
//     clock k+2 : feat_vec[i]  <= feat_rd_data
//   A new address goes out every clock, so loading takes FEAT_DIM + 2 clocks.
//
//   start : level or pulse (NPU_TOP drives flatten_done, which stays high).
//           One run per reset.
// ============================================================================

module fcl #(
    parameter int FEAT_DIM  = 676,
    parameter int NUM_CLASS = 10,
    parameter int ADDR_W    = 10
)(
    input  logic                clk,
    input  logic                rst,
    input  logic                start,

    // flatten RAM read port
    output logic                feat_rd_en,
    output logic [ADDR_W-1:0]   feat_rd_addr,
    input  logic [15:0]         feat_rd_data,   // int8 feature in [7:0]

    // results
    output logic                scores_valid,
    output logic signed [31:0]  scores [0:NUM_CLASS-1],
    output logic [3:0]          pred_class,
    output logic                pred_valid
    );

    typedef enum logic [1:0] {
        S_IDLE,
        S_LOAD,
        S_RUN,
        S_DONE
    } state_t;

    state_t state;

    logic signed [7:0] feat_vec [0:FEAT_DIM-1];

    logic [ADDR_W-1:0] rd_idx;     // next address to request
    logic              rd_pipe_v;  // a read was issued last clock
    logic [ADDR_W-1:0] rd_pipe_idx;
    logic              core_start;
    logic              core_valid;


    // ------------------------------------------------------------------
    // Control FSM + RAM address generation
    // ------------------------------------------------------------------
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            state        <= S_IDLE;
            rd_idx       <= '0;
            feat_rd_en   <= 1'b0;
            feat_rd_addr <= '0;
            core_start   <= 1'b0;
        end else begin
            feat_rd_en <= 1'b0;

            case (state)
                S_IDLE: begin
                    rd_idx     <= '0;
                    core_start <= 1'b0;
                    if (start)
                        state <= S_LOAD;
                end

                S_LOAD: begin
                    // issue one read per clock until all addresses are out
                    if (rd_idx < FEAT_DIM) begin
                        feat_rd_en   <= 1'b1;
                        feat_rd_addr <= rd_idx;
                        rd_idx       <= rd_idx + 1'b1;
                    end

                    // last feature captured -> start the FC core
                    if (rd_pipe_v && rd_pipe_idx == FEAT_DIM-1) begin
                        core_start <= 1'b1;
                        state      <= S_RUN;
                    end
                end

                S_RUN: begin
                    // keep start high: fc_core then holds scores_valid in S_DONE
                    if (core_valid)
                        state <= S_DONE;
                end

                S_DONE: begin
                    // hold the result until reset (one image per reset,
                    // same as fc_input_buffer). core_start stays high so
                    // fc_core keeps scores_valid / pred_valid high.
                end

                default: state <= S_IDLE;
            endcase
        end
    end


    // ------------------------------------------------------------------
    // Capture side of the read pipeline
    // ------------------------------------------------------------------
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            rd_pipe_v   <= 1'b0;
            rd_pipe_idx <= '0;
        end else begin
            rd_pipe_v   <= feat_rd_en;
            rd_pipe_idx <= feat_rd_addr;
        end
    end

    always_ff @(posedge clk) begin
        if (rd_pipe_v)
            feat_vec[rd_pipe_idx] <= feat_rd_data[7:0];
    end


    // ------------------------------------------------------------------
    // FC core + argmax
    // ------------------------------------------------------------------
    fc_core #(
        .FEAT_DIM  (FEAT_DIM),
        .NUM_CLASS (NUM_CLASS)
    ) u_fc_core (
        .clk          (clk),
        .reset        (rst),
        .start        (core_start),
        .feat_vec     (feat_vec),
        .scores_valid (core_valid),
        .scores       (scores)
    );

    argmax10 #(
        .NUM_CLASS (NUM_CLASS)
    ) u_argmax (
        .scores       (scores),
        .scores_valid (core_valid),
        .class_idx    (pred_class),
        .class_valid  (pred_valid)
    );

    assign scores_valid = core_valid;

endmodule
