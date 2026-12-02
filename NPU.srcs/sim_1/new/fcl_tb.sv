`timescale 1ns / 1ps

// ============================================================================
// fcl_tb
//   FC-stage test (adapted from the book's fcl_tb).
//   A behavioural RAM with a 1-clock read (like conv2_ram_buffer) holds the
//   676 golden features from fc_input.hex. fcl loads them, runs fc_core and
//   argmax10; scores and the predicted digit are compared with
//   fc_scores.hex / fc_argmax.hex.
//   Also checks that the result stays valid after start is dropped.
// ============================================================================

module fcl_tb;

    localparam int FEAT_DIM  = 676;
    localparam int NUM_CLASS = 10;
    localparam int ADDR_W    = 10;

    logic clk = 0;
    logic rst, start;
    always #50 clk = ~clk;                      // 10 MHz

    logic                     feat_rd_en;
    logic [ADDR_W-1:0]        feat_rd_addr;
    logic [15:0]              feat_rd_data;
    logic                     scores_valid;
    logic signed [31:0]       scores [0:NUM_CLASS-1];
    logic [3:0]               pred_class;
    logic                     pred_valid;

    fcl #(.FEAT_DIM(FEAT_DIM), .NUM_CLASS(NUM_CLASS), .ADDR_W(ADDR_W)) dut (
        .clk(clk), .rst(rst), .start(start),
        .feat_rd_en(feat_rd_en), .feat_rd_addr(feat_rd_addr), .feat_rd_data(feat_rd_data),
        .scores_valid(scores_valid), .scores(scores),
        .pred_class(pred_class), .pred_valid(pred_valid));

    // feature RAM model, 1-clock read
    logic [7:0]  feat_mem   [0:FEAT_DIM-1];
    logic [31:0] gold_score [0:NUM_CLASS-1];
    logic [3:0]  gold_arg   [0:0];

    always_ff @(posedge clk)
        if (feat_rd_en) feat_rd_data <= {8'h00, feat_mem[feat_rd_addr]};

    initial begin
        $readmemh("fc_input.hex",  feat_mem);
        $readmemh("fc_scores.hex", gold_score);
        $readmemh("fc_argmax.hex", gold_arg);
    end

    int n_err;
    int t_start;

    initial begin
        n_err = 0;
        rst = 1; start = 0;
        repeat (5) @(posedge clk);
        rst = 0;
        repeat (2) @(posedge clk);

        start = 1; @(posedge clk); start = 0;      // 1-clock pulse
        t_start = $time;

        fork
            wait (pred_valid);
            begin #2ms; $display("[ERROR] timeout waiting for pred_valid"); end
        join_any
        $display("INFO: pred_valid after %0d clocks", ($time - t_start) / 100);

        repeat (50) @(posedge clk);                // result must still be there

        $display("==================================================");
        $display("  FC + ARGMAX vs golden");
        for (int c = 0; c < NUM_CLASS; c++) begin
            if (scores[c] !== $signed(gold_score[c])) begin
                $display("  [MISMATCH] digit %0d: HW=%0d GOLD=%0d", c, scores[c], $signed(gold_score[c]));
                n_err++;
            end else
                $display("  [OK] digit %0d: %0d", c, scores[c]);
        end
        if (!pred_valid) begin
            $display("  [MISMATCH] pred_valid dropped before the check");
            n_err++;
        end
        if (pred_class !== gold_arg[0]) begin
            $display("  [MISMATCH] argmax HW=%0d GOLD=%0d", pred_class, gold_arg[0]);
            n_err++;
        end else
            $display("  [OK] argmax = %0d", pred_class);
        if (n_err == 0) $display("  ==> FCL PASS");
        else            $display("  ==> FCL FAIL (%0d mismatches)", n_err);
        $display("==================================================");
        $finish;
    end

endmodule
