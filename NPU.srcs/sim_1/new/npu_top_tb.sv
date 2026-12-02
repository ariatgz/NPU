`timescale 1ns / 1ps

// ============================================================================
// npu_top_tb
//   Full-system test of NPU_TOP through its board pins (replaces the book's
//   fpga_top2_tb / fpga_top2_npu_integrity_tb).
//
//   1. After reset: LEDs off, display shows '-'.
//   2. Bouncy BTN[1] press -> one inference. LEDs must light in order
//      0,1,2,3. Each stage's stored data is checked against golden:
//        conv RAMs      vs conv1_pool_out.hex  (pixel*4 + ch)
//        flatten RAM    vs fc_input.hex
//        fcl feat_vec   vs fc_input.hex
//        FC scores      vs fc_scores.hex
//        digit + 7-seg  vs fc_argmax.hex
//   3. A second BTN[1] press without reset is ignored.
//   4. Debug view (SW[3]=1) shows the last conv1 output of each channel.
//   5. Reset clears the result; a second run gives the same answer.
// ============================================================================

module npu_top_tb;

    localparam int NUM_CH    = 4;
    localparam int POOL_SIZE = 169;
    localparam int FEAT_DIM  = 676;
    localparam int NUM_CLASS = 10;

    logic       CLK = 0;
    logic [3:0] SW  = '0;
    logic [3:0] BTN = '0;
    logic [3:0] LED, jc, jd;

    always #5 CLK = ~CLK;                       // 100 MHz board clock

    NPU_TOP dut (.CLK(CLK), .SW(SW), .BTN(BTN), .LED(LED), .jc(jc), .jd(jd));

    // ---------------- golden data ----------------
    logic [15:0] gold_pool  [0:FEAT_DIM-1];
    logic [7:0]  gold_fcin  [0:FEAT_DIM-1];
    logic [31:0] gold_score [0:NUM_CLASS-1];
    logic [3:0]  gold_arg   [0:0];
    logic [15:0] gold_conv1 [0:676*NUM_CH-1];

    initial begin
        $readmemh("conv1_pool_out.hex", gold_pool);
        $readmemh("fc_input.hex",       gold_fcin);
        $readmemh("fc_scores.hex",      gold_score);
        $readmemh("fc_argmax.hex",      gold_arg);
        $readmemh("conv1_out.hex",      gold_conv1);
    end

    // ---------------- helpers ----------------
    int n_fail = 0;

    task automatic check(input bit ok, input string what);
        if (ok) $display("  [PASS] %s", what);
        else begin $display("  [FAIL] %s", what); n_fail++; end
    endtask

    // expected pins for one digit, same wiring as NPU_TOP
    function automatic logic [7:0] pins_for(input logic [3:0] v, input bit dash);
        logic [6:0] s;   // {A,B,C,D,E,F,G}
        if (dash) s = 7'b000_0001;
        else case (v)
            4'h0: s = 7'b111_1110; 4'h1: s = 7'b011_0000; 4'h2: s = 7'b110_1101; 4'h3: s = 7'b111_1001;
            4'h4: s = 7'b011_0011; 4'h5: s = 7'b101_1011; 4'h6: s = 7'b101_1111; 4'h7: s = 7'b111_0000;
            4'h8: s = 7'b111_1111; 4'h9: s = 7'b111_1011; 4'hA: s = 7'b111_0111; 4'hB: s = 7'b001_1111;
            4'hC: s = 7'b100_1110; 4'hD: s = 7'b011_1101; 4'hE: s = 7'b100_1111; default: s = 7'b100_0111;
        endcase
        return {1'b1, s[0], s[1], s[2], s[3], s[4], s[5], s[6]};   // {jd, jc}
    endfunction

    task automatic press_reset();
        BTN[0] = 1; #2us; BTN[0] = 0; #2us;
    endtask

    task automatic press_start_bouncy();
        BTN[1] = 1; #300ns; BTN[1] = 0; #200ns;
        BTN[1] = 1; #150ns; BTN[1] = 0; #250ns;
        BTN[1] = 1; #20us;  BTN[1] = 0;
    endtask

    // record when each LED first turns on
    time led_on [4];
    always @(posedge CLK)
        for (int i = 0; i < 4; i++)
            if (LED[i] && led_on[i] == 0) led_on[i] = $time;

    task automatic run_and_wait(output bit finished);
        foreach (led_on[i]) led_on[i] = 0;
        press_start_bouncy();
        finished = 0;
        fork
            begin wait (LED[3]); finished = 1; end
            #5ms;
        join_any
        disable fork;
        #1us;
    endtask

    // ---------------- test sequence ----------------
    bit   finished;
    int   bad;
    logic [3:0] first_class;

    initial begin
        $display("\n==================================================");
        $display("  NPU_TOP SYSTEM TEST");
        $display("==================================================");

        // 1. reset state
        $display("-- 1. reset state");
        press_reset();
        check(LED == 4'b0000, "LEDs off after reset");
        check({jd, jc} == pins_for(0, 1), "display shows '-' after reset");

        // 2. one inference
        $display("-- 2. inference");
        run_and_wait(finished);
        check(finished, $sformatf("prediction ready (LED[3]) at %0t", $time));
        check(LED == 4'b1111, "all 4 stage LEDs on");
        check(led_on[0] < led_on[1] && led_on[1] < led_on[2] && led_on[2] < led_on[3],
              $sformatf("LEDs lit in order (%0t, %0t, %0t, %0t)", led_on[0], led_on[1], led_on[2], led_on[3]));

        bad = 0;
        for (int p = 0; p < POOL_SIZE; p++) begin
            if (dut.gen_conv_ram[0].u_conv_ram.mem[p] !== gold_pool[p*4+0]) bad++;
            if (dut.gen_conv_ram[1].u_conv_ram.mem[p] !== gold_pool[p*4+1]) bad++;
            if (dut.gen_conv_ram[2].u_conv_ram.mem[p] !== gold_pool[p*4+2]) bad++;
            if (dut.gen_conv_ram[3].u_conv_ram.mem[p] !== gold_pool[p*4+3]) bad++;
        end
        check(bad == 0, $sformatf("conv RAMs = conv1_pool_out.hex (%0d / 676 wrong)", bad));

        bad = 0;
        for (int f = 0; f < FEAT_DIM; f++)
            if (dut.u_flatten.u_fc_input_ram.mem[f][7:0] !== gold_fcin[f]) bad++;
        check(bad == 0, $sformatf("flatten RAM = fc_input.hex (%0d / 676 wrong)", bad));

        bad = 0;
        for (int f = 0; f < FEAT_DIM; f++)
            if (dut.u_fcl.feat_vec[f] !== gold_fcin[f]) bad++;
        check(bad == 0, $sformatf("fcl feat_vec = fc_input.hex (%0d / 676 wrong)", bad));

        bad = 0;
        for (int c = 0; c < NUM_CLASS; c++)
            if (dut.fc_scores[c] !== $signed(gold_score[c])) begin
                bad++;
                $display("         digit %0d: HW=%0d GOLD=%0d", c, dut.fc_scores[c], $signed(gold_score[c]));
            end
        check(bad == 0, "10 FC scores = fc_scores.hex");

        check(dut.result_class == gold_arg[0],
              $sformatf("predicted digit %0d = golden %0d", dut.result_class, gold_arg[0]));
        check({jd, jc} == pins_for(gold_arg[0], 0),
              $sformatf("7-seg shows %0d (jc=%b jd=%b)", gold_arg[0], jc, jd));
        first_class = dut.result_class;

        // 3. second start without reset is ignored
        $display("-- 3. second start without reset");
        press_start_bouncy();
        #200us;
        check(LED == 4'b1111 && dut.result_class == first_class, "result unchanged, LEDs still on");

        // 4. debug view: last conv1 output (row 25, col 25 = index 675)
        $display("-- 4. debug view");
        SW[3] = 1;
        for (int ch = 0; ch < NUM_CH; ch++) begin
            logic [15:0] g;
            g = gold_conv1[675*NUM_CH + ch];
            SW[1:0] = ch;
            SW[2] = 0; #200ns;
            check({jd, jc} == pins_for(g[3:0], 0), $sformatf("ch%0d low nibble shows %h", ch, g[3:0]));
            SW[2] = 1; #200ns;
            check({jd, jc} == pins_for(g[7:4], 0), $sformatf("ch%0d high nibble shows %h", ch, g[7:4]));
        end
        SW = '0; #200ns;

        // 5. reset and run again
        $display("-- 5. reset, run again");
        press_reset();
        check(LED == 4'b0000 && {jd, jc} == pins_for(0, 1), "reset clears LEDs and display");
        run_and_wait(finished);
        check(finished && dut.result_class == first_class,
              $sformatf("second run predicts %0d again", dut.result_class));

        $display("==================================================");
        if (n_fail == 0) $display("  ==> NPU_TOP PASS (all checks)");
        else             $display("  ==> NPU_TOP FAIL (%0d checks failed)", n_fail);
        $display("==================================================\n");
        $finish;
    end

endmodule
