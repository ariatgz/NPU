`timescale 1ns / 1ps

// ============================================================================
// conv1_tb
//   Stage-1 test (adapted from the book's conv1_top_tb).
//   Builds the same conv1 chain NPU_TOP uses:
//     conv1_fsm -> rom_image_mem -> conv_core1 (+ conv1_wb_loader)
//   and compares all 4 x 676 conv outputs with conv1_out.hex.
//
//   Golden layout: conv1_out[(i*26 + j)*4 + ch], i = output row, j = column.
//   Valid alignment is the same as in NPU_TOP: a window is valid when the
//   pixel requested 2 clocks earlier was at row >= 2 and col >= 2.
// ============================================================================

module conv1_tb;

    localparam int IMG_W    = 28;
    localparam int IMG_SIZE = IMG_W * IMG_W;
    localparam int OUT_W    = IMG_W - 2;
    localparam int OUT_SIZE = OUT_W * OUT_W;    // 676
    localparam int NUM_CH   = 4;

    logic clk = 0;
    logic reset, start;
    always #50 clk = ~clk;                      // 10 MHz, same as clk_npu

    // ---------------- DUT chain ----------------
    logic        rom_rd_en, done;
    logic [13:0] rom_addr;
    logic [7:0]  x_count, rom_data;
    logic [15:0] weights [NUM_CH-1:0][2:0][2:0];
    logic [15:0] bias    [NUM_CH-1:0];
    logic [15:0] mac_out [NUM_CH-1:0];

    conv1_fsm #(.IMG_W(IMG_W), .IMG_SIZE(IMG_SIZE)) u_fsm (
        .clk(clk), .reset(reset), .start(start),
        .rom_rd_en(rom_rd_en), .rom_addr(rom_addr), .x_count(x_count), .done(done));

    rom_image_mem #(.IMAGE_SIZE(IMG_SIZE)) u_rom (
        .clk(clk), .rd_en(rom_rd_en), .addr(rom_addr), .data_out(rom_data));

    conv1_wb_loader #(.CHANNELS(NUM_CH), .k(3)) u_wb (
        .clk(clk), .reset(reset), .weights_out(weights), .bias_out(bias));

    conv_core1 u_core (
        .clk(clk), .reset(reset), .data_in(rom_data), .x_count(x_count),
        .weights(weights), .bias(bias), .mac_out(mac_out));

    // ---------------- valid alignment (as in NPU_TOP) ----------------
    logic [1:0] valid_pipe;
    wire        valid_t0 = rom_rd_en && (rom_addr / IMG_W >= 2) && (x_count >= 2);

    always_ff @(posedge clk or posedge reset)
        if (reset) valid_pipe <= '0;
        else       valid_pipe <= {valid_pipe[0], valid_t0};

    wire conv_valid = valid_pipe[1];

    // ---------------- golden compare ----------------
    logic [15:0] golden [0:OUT_SIZE*NUM_CH-1];
    int n_out, n_err;
    int err_ch [NUM_CH];

    initial $readmemh("conv1_out.hex", golden);

    always @(posedge clk) begin
        if (!reset && conv_valid) begin
            for (int c = 0; c < NUM_CH; c++) begin
                if (mac_out[c] !== golden[n_out*NUM_CH + c]) begin
                    if (n_err < 20)
                        $display("[MISMATCH] out %0d (row %0d, col %0d) ch%0d: HW=%0d GOLD=%0d",
                                 n_out, n_out / OUT_W, n_out % OUT_W, c,
                                 $signed(mac_out[c]), $signed(golden[n_out*NUM_CH + c]));
                    n_err++;
                    err_ch[c]++;
                end
            end
            n_out++;
        end
    end

    // ---------------- stimulus ----------------
    initial begin
        n_out = 0; n_err = 0;
        foreach (err_ch[c]) err_ch[c] = 0;
        reset = 1; start = 0;
        repeat (5) @(posedge clk);
        reset = 0;
        repeat (3) @(posedge clk);

        start = 1; @(posedge clk); start = 0;

        fork
            wait (done);
            begin #1ms; $display("[ERROR] timeout waiting for conv1_fsm done"); end
        join_any
        repeat (5) @(posedge clk);      // let the last 2 outputs drain

        $display("==================================================");
        $display("  CONV1 vs conv1_out.hex");
        $display("  outputs checked : %0d (expected %0d)", n_out, OUT_SIZE);
        for (int c = 0; c < NUM_CH; c++)
            $display("  ch%0d mismatches : %0d", c, err_ch[c]);
        if (n_err == 0 && n_out == OUT_SIZE)
            $display("  ==> CONV1 PASS");
        else
            $display("  ==> CONV1 FAIL (%0d mismatches)", n_err);
        $display("==================================================");
        $finish;
    end

endmodule
