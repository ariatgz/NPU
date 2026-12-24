`timescale 1ns / 1ps

// ============================================================================
// NPU_TOP
//   MNIST inference pipeline, one image per reset:
//
//   image RAM -> line_buffer + sys_array (conv1, 4ch, 3x3)
//             -> ReLU + 2x2 maxpool (conv2_top)        26x26 -> 13x13
//             -> 4x conv RAM (169 entries per channel)
//             -> flatten (fc_input_buffer)             4 x 169 -> 676
//             -> FC (fcl = loader + fc_core + argmax10) 676 -> 10 -> class
//
// Controls
//   BTN[0] : reset (also clears the result)
//   BTN[1] : start one inference (ignored while one is running / done)
//   SW[3]  : 0 = show predicted digit, 1 = debug view
//   SW[1:0]: debug view - conv1 channel to show (last conv1 pixel)
//   SW[2]  : debug view - 0 = low nibble, 1 = high nibble
//
// LEDs (progress through the pipeline)
//   LED[0] : conv1 finished streaming the image
//   LED[1] : all 169 pooled pixels written to conv RAM
//   LED[2] : flatten finished
//   LED[3] : prediction valid
//
// 7-seg (one digit on PMOD JC/JD, segments active high)
//   shows '-' until the prediction is ready
//
// UART (8N1, 115200 by default, see uart_ctrl.sv for the protocol)
//   uart_rx : 784 pixel bytes -> image RAM, then soft reset + auto start
//   uart_tx : 42-byte result frame ('R', digit, 10 x int32 scores) after
//             every inference, whether started over UART or with BTN[1]
// ============================================================================

module NPU_TOP #(
    parameter int UART_CLKS_PER_BIT = 87,           // 10 MHz / 115200
    parameter int UART_TIMEOUT_CLKS = 5_000_000     // 0.5 s: drop a partial image
)(
    input  logic       CLK,         // 100 MHz
    input  logic [3:0] SW,
    input  logic [3:0] BTN,
    output logic [3:0] LED,
    output logic [3:0] jc,          // PMOD JC: A,B,C,D
    output logic [3:0] jd,          // PMOD JD: E,F,G,Cathode
    input  logic       uart_rx,
    output logic       uart_tx
    );

    // ------------------------------------------------------------------
    // Network sizes
    // ------------------------------------------------------------------
    localparam int IMG_W      = 28;
    localparam int IMG_SIZE   = IMG_W * IMG_W;      // 784
    localparam int NUM_CH     = 4;
    localparam int CONV_W     = IMG_W - 2;          // 26 (3x3, no padding)
    localparam int POOL_W     = CONV_W / 2;         // 13
    localparam int POOL_SIZE  = POOL_W * POOL_W;    // 169
    localparam int FEAT_DIM   = POOL_SIZE * NUM_CH; // 676
    localparam int NUM_CLASS  = 10;
    localparam int RAM_ADDR_W = 10;                 // 1024 deep, enough for 676
    localparam int DATA_W     = 16;


    // ------------------------------------------------------------------
    // Clock: 100 MHz -> 10 MHz
    // ------------------------------------------------------------------
    logic       clk_npu;
    logic [2:0] clk_div_cnt;

    always_ff @(posedge CLK or posedge BTN[0]) begin
        if (BTN[0]) begin
            clk_div_cnt <= 3'd0;
            clk_npu     <= 1'b0;
        end else if (clk_div_cnt == 3'd4) begin
            clk_div_cnt <= 3'd0;
            clk_npu     <= ~clk_npu;
        end else begin
            clk_div_cnt <= clk_div_cnt + 3'd1;
        end
    end


    // ------------------------------------------------------------------
    // Resets
    //   rst_hw : BTN[0] only. Used by the UART controller, which must keep
    //            running while it resets the pipeline.
    //   reset  : BTN[0] or a soft reset from the UART controller. Asserted
    //            immediately, released in sync with clk_npu.
    // ------------------------------------------------------------------
    logic [1:0] rst_hw_sync;
    logic       rst_hw;
    logic [1:0] rst_sync;
    logic       reset;
    logic       uart_soft_rst;
    logic       uart_start;

    always_ff @(posedge clk_npu or posedge BTN[0]) begin
        if (BTN[0]) rst_hw_sync <= 2'b11;
        else        rst_hw_sync <= {rst_hw_sync[0], 1'b0};
    end

    assign rst_hw = rst_hw_sync[1];

    always_ff @(posedge clk_npu or posedge BTN[0]) begin
        if (BTN[0])             rst_sync <= 2'b11;
        else if (uart_soft_rst) rst_sync <= 2'b11;
        else                    rst_sync <= {rst_sync[0], 1'b0};
    end

    assign reset = rst_sync[1];


    logic [2:0] start_sync;
    logic       busy;
    logic       start_pulse;

    always_ff @(posedge clk_npu or posedge reset) begin
        if (reset) start_sync <= 3'b000;
        else       start_sync <= {start_sync[1:0], BTN[1] | uart_start};
    end

    assign start_pulse = start_sync[1] & ~start_sync[2] & ~busy;

    always_ff @(posedge clk_npu or posedge reset) begin
        if (reset)            busy <= 1'b0;
        else if (start_pulse) busy <= 1'b1;   // cleared only by reset
    end


    // ==================================================================
    // Stage 1: Conv1
    //   cycle t   : FSM drives rom_addr / rom_rd_en (combinational)
    //   cycle t+1 : image_ram registers the pixel
    //   cycle t+2 : pixel is in line_buffer shift_reg[0],
    //               sys_array output for that window is valid
    // ==================================================================
    logic        rom_rd_en;
    logic [13:0] rom_addr;
    logic [7:0]  rom_data;
    logic [7:0]  x_count;
    logic        conv1_done;

    conv1_fsm #(
        .IMG_W    (IMG_W),
        .IMG_SIZE (IMG_SIZE)
    ) u_conv1_fsm (
        .clk       (clk_npu),
        .reset     (reset),
        .start     (start_pulse),
        .rom_rd_en (rom_rd_en),
        .rom_addr  (rom_addr),
        .x_count   (x_count),
        .done      (conv1_done)
    );

    logic                  img_wr_en;
    logic [RAM_ADDR_W-1:0] img_wr_addr;
    logic [7:0]            img_wr_data;

    image_ram #(
        .ADDR_W     (RAM_ADDR_W),
        .IMAGE_SIZE (IMG_SIZE),
        .INIT_FILE  ("input_img.hex")
    ) u_image_ram (
        .clk     (clk_npu),
        .wr_en   (img_wr_en),
        .wr_addr (img_wr_addr),
        .wr_data (img_wr_data),
        .rd_en   (rom_rd_en),
        .rd_addr (rom_addr[RAM_ADDR_W-1:0]),
        .rd_data (rom_data)
    );

    logic [15:0] conv1_weights [NUM_CH-1:0][2:0][2:0];
    logic [15:0] conv1_bias    [NUM_CH-1:0];

    conv1_wb_loader #(
        .CHANNELS (NUM_CH),
        .k        (3)
    ) u_conv1_wb (
        .clk         (clk_npu),
        .reset       (reset),
        .weights_out (conv1_weights),
        .bias_out    (conv1_bias)
    );

    logic [15:0] conv1_mac [NUM_CH-1:0];

    conv_core1 u_conv1_core (
        .clk      (clk_npu),
        .reset    (reset),
        .data_in  (rom_data),
        .x_count  (x_count),
        .weights  (conv1_weights),
        .bias     (conv1_bias),
        .mac_out  (conv1_mac)
    );

    // conv1 output valid
    //   A window is complete once its bottom-right pixel (the one just
    //   read from ROM) is at row >= 2 and col >= 2. Delay that by 2 cycles
    //   to line up with mac_out. Gives 26 x 26 = 676 valid outputs.
    logic [4:0] rom_row;
    logic [4:0] rom_col;
    logic       conv1_valid_t0;
    logic [1:0] conv1_valid_pipe;
    logic       conv1_valid;

    assign rom_row        = rom_addr / IMG_W;
    assign rom_col        = x_count[4:0];
    assign conv1_valid_t0 = rom_rd_en && (rom_row >= 5'd2) && (rom_col >= 5'd2);

    always_ff @(posedge clk_npu or posedge reset) begin
        if (reset) conv1_valid_pipe <= 2'b00;
        else       conv1_valid_pipe <= {conv1_valid_pipe[0], conv1_valid_t0};
    end

    assign conv1_valid = conv1_valid_pipe[1];


    // ==================================================================
    // Stage 2: ReLU + 2x2 maxpool (per channel)
    // ==================================================================
    logic [DATA_W-1:0] pool_out [NUM_CH-1:0];
    logic              pool_valid;
    logic              pool_last;

    conv2_top #(
        .NUM_CH (NUM_CH),
        .DATA_W (DATA_W),
        .IN_W   (CONV_W),
        .IN_H   (CONV_W)
    ) u_conv2 (
        .clk        (clk_npu),
        .rst        (reset),
        .conv_valid (conv1_valid),
        .conv_in    (conv1_mac),
        .pool_out   (pool_out),
        .pool_valid (pool_valid),
        .pool_last  (pool_last)
    );


    // ==================================================================
    // Stage 3: store pooled maps in 4 single-channel RAMs (addr 0..168)
    //   Write port : conv2_ram_write_controller
    //   Read port  : fc_input_buffer (flatten)
    // ==================================================================
    logic                  ram_wr_en;
    logic [RAM_ADDR_W-1:0] ram_wr_addr;
    logic                  ram_wr_done;

    conv2_ram_write_controller #(
        .WRITE_COUNT (POOL_SIZE),
        .ADDR_WIDTH  (RAM_ADDR_W)
    ) u_ram_wr_ctrl (
        .clk           (clk_npu),
        .rst           (reset),
        .i_start       (start_pulse),
        .i_conv2_valid (pool_valid),
        .o_ram_wr_en   (ram_wr_en),
        .o_ram_addr    (ram_wr_addr),
        .o_done        (ram_wr_done)
    );

    logic                  conv_ram_rd_en;
    logic [RAM_ADDR_W-1:0] conv_ram_rd_addr;
    logic [DATA_W-1:0]     conv_ram_dout [0:NUM_CH-1];

    genvar ch;
    generate
        for (ch = 0; ch < NUM_CH; ch++) begin : gen_conv_ram
            conv2_ram_buffer #(
                .ADDR_W (RAM_ADDR_W),
                .DATA_W (DATA_W)
            ) u_conv_ram (
                .clk       (clk_npu),
                .wr_en     (ram_wr_en),
                .wr_addr   (ram_wr_addr),
                .data_in   (pool_out[ch]),
                .rd_en     (conv_ram_rd_en),
                .rd_addr   (conv_ram_rd_addr),
                .data_out  (conv_ram_dout[ch]),
                .o_wr_done ()
            );
        end
    endgenerate


    // ==================================================================
    // Stage 4: flatten 4 x 169 -> 676 (feature index = pixel*4 + ch)
    // ==================================================================
    logic                  fc_feat_rd_en;
    logic [RAM_ADDR_W-1:0] fc_feat_rd_addr;
    logic [DATA_W-1:0]     fc_feat_rd_data;
    logic                  flatten_done;

    fc_input_buffer #(
        .POOL_SIZE (POOL_SIZE),
        .CHANNELS  (NUM_CH),
        .ADDR_W    (RAM_ADDR_W)
    ) u_flatten (
        .clk           (clk_npu),
        .rst           (reset),
        .start_flatten (ram_wr_done),

        .conv_rd_en    (conv_ram_rd_en),
        .conv_rd_addr  (conv_ram_rd_addr),
        .conv_rd_data  (conv_ram_dout),

        .fc_in_rd_en   (fc_feat_rd_en),
        .fc_in_rd_addr (fc_feat_rd_addr),
        .fc_in_rd_data (fc_feat_rd_data),

        .flatten_done  (flatten_done)
    );


    // ==================================================================
    // Stage 5: FC layer + argmax
    //   fcl reads the 676 features out of the flatten RAM into a vector,
    //   then runs fc_core and argmax10.
    // ==================================================================
    logic signed [31:0] fc_scores [0:NUM_CLASS-1];
    logic               fc_scores_valid;
    logic [3:0]         pred_class;
    logic               pred_valid;

    fcl #(
        .FEAT_DIM  (FEAT_DIM),
        .NUM_CLASS (NUM_CLASS),
        .ADDR_W    (RAM_ADDR_W)
    ) u_fcl (
        .clk          (clk_npu),
        .rst          (reset),
        .start        (flatten_done),

        .feat_rd_en   (fc_feat_rd_en),
        .feat_rd_addr (fc_feat_rd_addr),
        .feat_rd_data (fc_feat_rd_data),

        .scores_valid (fc_scores_valid),
        .scores       (fc_scores),
        .pred_class   (pred_class),
        .pred_valid   (pred_valid)
    );


    // ==================================================================
    // Status latches (pipeline pulses -> steady values for LEDs / 7-seg)
    // ==================================================================
    logic       conv1_done_seen;
    logic       result_valid;
    logic [3:0] result_class;

    always_ff @(posedge clk_npu or posedge reset) begin
        if (reset) begin
            conv1_done_seen <= 1'b0;
            result_valid    <= 1'b0;
            result_class    <= 4'd0;
        end else begin
            if (conv1_done)
                conv1_done_seen <= 1'b1;

            if (pred_valid && !result_valid) begin
                result_valid <= 1'b1;
                result_class <= pred_class;
            end
        end
    end

    // ==================================================================
    // UART host interface: image load, auto run, result frame
    // ==================================================================
    uart_ctrl #(
        .CLKS_PER_BIT (UART_CLKS_PER_BIT),
        .IMAGE_SIZE   (IMG_SIZE),
        .ADDR_W       (RAM_ADDR_W),
        .NUM_CLASS    (NUM_CLASS),
        .TIMEOUT_CLKS (UART_TIMEOUT_CLKS)
    ) u_uart (
        .clk          (clk_npu),
        .rst          (rst_hw),
        .rx           (uart_rx),
        .tx           (uart_tx),
        .img_wr_en    (img_wr_en),
        .img_wr_addr  (img_wr_addr),
        .img_wr_data  (img_wr_data),
        .soft_rst     (uart_soft_rst),
        .start        (uart_start),
        .pipe_reset   (reset),
        .result_valid (result_valid),
        .result_class (result_class),
        .scores       (fc_scores)
    );

    // Debug: hold the last conv1 output of every channel
    logic [15:0] conv1_last [NUM_CH-1:0];

    always_ff @(posedge clk_npu or posedge reset) begin
        if (reset) begin
            for (int c = 0; c < NUM_CH; c++)
                conv1_last[c] <= 16'h0000;
        end else if (conv1_valid) begin
            for (int c = 0; c < NUM_CH; c++)
                conv1_last[c] <= conv1_mac[c];
        end
    end


    // ==================================================================
    // Display
    // ==================================================================
    logic [3:0] disp_nibble;
    logic       disp_dash;

    always_comb begin
        if (SW[3]) begin
            // debug: one nibble of the last conv1 value (int8 lives in [7:0])
            disp_dash   = 1'b0;
            disp_nibble = SW[2] ? conv1_last[SW[1:0]][7:4]
                                : conv1_last[SW[1:0]][3:0];
        end else begin
            disp_dash   = ~result_valid;
            disp_nibble = result_class;
        end
    end

    // seg = {A,B,C,D,E,F,G}, 1 = segment on
    logic [6:0] seg;

    always_comb begin
        if (disp_dash) begin
            seg = 7'b000_0001;
        end else begin
            case (disp_nibble)
                4'h0: seg = 7'b111_1110;
                4'h1: seg = 7'b011_0000;
                4'h2: seg = 7'b110_1101;
                4'h3: seg = 7'b111_1001;
                4'h4: seg = 7'b011_0011;
                4'h5: seg = 7'b101_1011;
                4'h6: seg = 7'b101_1111;
                4'h7: seg = 7'b111_0000;
                4'h8: seg = 7'b111_1111;
                4'h9: seg = 7'b111_1011;
                4'hA: seg = 7'b111_0111;
                4'hB: seg = 7'b001_1111;
                4'hC: seg = 7'b100_1110;
                4'hD: seg = 7'b011_1101;
                4'hE: seg = 7'b100_1111;
                4'hF: seg = 7'b100_0111;
                default: seg = 7'b000_0001;
            endcase
        end
    end

    assign jc = {seg[3], seg[4], seg[5], seg[6]};   // jc[3:0] = D,C,B,A
    assign jd = {1'b1,   seg[0], seg[1], seg[2]};   // jd[3:0] = Cat,G,F,E

    assign LED = {result_valid, flatten_done, ram_wr_done, conv1_done_seen};

endmodule
