
//=============================================================
// fc_input_buffer.sv (revised version)
// - Conv2 pooling result RAM (4 channels) to FC input RAM (1 channel, 676)
// Hardware block to flatten (addr = idx*4 + ch)
// - Set synchronous RAM (read 1 clock delay) timing to be the same as TB:
//    SET_ADDR -> WAIT1 -> WAIT2(latch) -> WRITE_CH0~3
//=============================================================
`timescale 1ns/1ps

module fc_input_buffer #(
    parameter int POOL_SIZE = 169,   // 13x13
    parameter int CHANNELS  = 4,
    parameter int ADDR_W    = 10     // depth 1024
)(
    input  logic                 clk,
    input  logic                 rst,

    // flatten starting conditions (level input: mode_fc & ram_wr_done, etc.)
    input  logic                 start_flatten,

    // ==== Conv RAM Read interface (read from 4-channel DUT RAM) ====
    output logic                 conv_rd_en,
    output logic [ADDR_W-1:0]    conv_rd_addr,
    input  logic [15:0]          conv_rd_data [0:CHANNELS-1],

    // ==== FC Input RAM Read Interface (Read by FC/TB) ====
    input  logic                 fc_in_rd_en,
    input  logic [ADDR_W-1:0]    fc_in_rd_addr,
    output logic [15:0]          fc_in_rd_data,

    // flatten completion sign
    output logic                 flatten_done
);

    localparam int FEAT_DIM = POOL_SIZE * CHANNELS; // 676

    // Internal FC input RAM
    logic        fc_ram_wr_en;
    logic [ADDR_W-1:0] fc_ram_wr_addr;
    logic [15:0]       fc_ram_din;
    logic [15:0]       fc_ram_dout;

    conv2_ram_buffer #(
        .ADDR_W (ADDR_W),
        .DATA_W (16)
    ) u_fc_input_ram (
        .clk      (clk),
        .wr_en    (fc_ram_wr_en),
        .wr_addr  (fc_ram_wr_addr),
        .data_in  (fc_ram_din),

        .rd_en    (fc_in_rd_en),
        .rd_addr  (fc_in_rd_addr),
        .data_out (fc_ram_dout),

        .o_wr_done()
    );

    assign fc_in_rd_data = fc_ram_dout;

    // Register for Conv RAM data latch (4 channels)
    logic [15:0] conv_data_latched [0:CHANNELS-1];

    // Flatten FSM
    typedef enum logic [3:0] {
        S_IDLE,
        S_SET_ADDR,  // conv_rd_en=1, conv_rd_addr=idx
        S_WAIT1,     // conv_rd_en=0 (apply address inside RAM)
        S_WAIT2,     // conv_rd_en=0, conv_rd_data latch in this cycle
        S_WRITE_CH0,
        S_WRITE_CH1,
        S_WRITE_CH2,
        S_WRITE_CH3
    } state_t;

    state_t state, nstate;

    logic [ADDR_W-1:0] idx;          // 0..POOL_SIZE-1 (169개)
    logic [$clog2(FEAT_DIM)-1:0] feat_idx; // 0..675

    logic run_en;      // flatten in progress flag
    logic started;     // start_flatten comes in and has already been performed once

    // Sequential
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            state        <= S_IDLE;
            idx          <= '0;
            feat_idx     <= '0;
            run_en       <= 1'b0;
            started      <= 1'b0;
            flatten_done <= 1'b0;

            conv_rd_en   <= 1'b0;
            conv_rd_addr <= '0;

            fc_ram_wr_en   <= 1'b0;
            fc_ram_wr_addr <= '0;
            fc_ram_din     <= '0;
        end else begin
            state <= nstate;

            case (state)
                S_IDLE: begin
                    conv_rd_en   <= 1'b0;
                    fc_ram_wr_en <= 1'b0;

                    // Starts only when start_flatten is 1 and has not been executed yet.
                    if (start_flatten && !started) begin
                        run_en       <= 1'b1;
                        started      <= 1'b1;
                        flatten_done <= 1'b0;
                        idx          <= '0;
                        feat_idx     <= '0;
                    end
                end

                S_SET_ADDR: begin
                    // Start reading idx address from Conv RAM
                    conv_rd_en   <= 1'b1;
                    conv_rd_addr <= idx;
                    fc_ram_wr_en <= 1'b0;
                end

                S_WAIT1: begin
                    // Applying addr in synchronous RAM
                    conv_rd_en   <= 1'b0;
                    fc_ram_wr_en <= 1'b0;
                end

                S_WAIT2: begin
                    // conv_rd_data becomes valid in this cycle
                    conv_rd_en   <= 1'b0;
                    fc_ram_wr_en <= 1'b0;

                    conv_data_latched[0] <= conv_rd_data[0];
                    conv_data_latched[1] <= conv_rd_data[1];
                    conv_data_latched[2] <= conv_rd_data[2];
                    conv_data_latched[3] <= conv_rd_data[3];
                end

                S_WRITE_CH0: begin
                    fc_ram_wr_en   <= 1'b1;
                    fc_ram_wr_addr <= feat_idx[ADDR_W-1:0];
                    fc_ram_din     <= conv_data_latched[0];
                    feat_idx       <= feat_idx + 1'b1;
                end

                S_WRITE_CH1: begin
                    fc_ram_wr_en   <= 1'b1;
                    fc_ram_wr_addr <= feat_idx[ADDR_W-1:0];
                    fc_ram_din     <= conv_data_latched[1];
                    feat_idx       <= feat_idx + 1'b1;
                end

                S_WRITE_CH2: begin
                    fc_ram_wr_en   <= 1'b1;
                    fc_ram_wr_addr <= feat_idx[ADDR_W-1:0];
                    fc_ram_din     <= conv_data_latched[2];
                    feat_idx       <= feat_idx + 1'b1;
                end

                S_WRITE_CH3: begin
                    fc_ram_wr_en   <= 1'b1;
                    fc_ram_wr_addr <= feat_idx[ADDR_W-1:0];
                    fc_ram_din     <= conv_data_latched[3];
                    feat_idx       <= feat_idx + 1'b1;

                    // 4 channel write for this idx completed
                    if (idx == POOL_SIZE-1) begin
                        run_en       <= 1'b0;
                        flatten_done <= 1'b1;
                    end else begin
                        idx <= idx + 1'b1;
                    end
                end

                default: begin
                    conv_rd_en   <= 1'b0;
                    fc_ram_wr_en <= 1'b0;
                end
            endcase
        end
    end

    // Next state logic
    always_comb begin
        nstate = state;

        case (state)
            S_IDLE: begin
                if (run_en)
                    nstate = S_SET_ADDR;
            end

            S_SET_ADDR: begin
                nstate = S_WAIT1;
            end

            S_WAIT1: begin
                nstate = S_WAIT2;
            end

            S_WAIT2: begin
                nstate = S_WRITE_CH0;
            end

            S_WRITE_CH0: begin
                nstate = S_WRITE_CH1;
            end

            S_WRITE_CH1: begin
                nstate = S_WRITE_CH2;
            end

            S_WRITE_CH2: begin
                nstate = S_WRITE_CH3;
            end

            S_WRITE_CH3: begin
             if (idx == POOL_SIZE - 1)
               nstate = S_IDLE;
             else
               nstate = S_SET_ADDR;
            end

            default: nstate = S_IDLE;
        endcase
    end

endmodule