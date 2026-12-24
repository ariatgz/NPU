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
//   6. UART: a partial image followed by silence is discarded (timeout).
//   7. UART: the golden image loaded over UART auto-runs and the 42-byte
//      reply carries the golden digit and scores.
//   8. UART: a different image (inverted) lands in the RAM exactly, runs,
//      and the reply matches the hardware's own result registers.
//   9. A button-started run is also reported over UART.
//
//   UART_TIMEOUT_CLKS is shortened to 2000 clocks (200 us) for test 6.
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
    logic       uart_rx = 1'b1;
    logic       uart_tx;

    always #5 CLK = ~CLK;                       // 100 MHz board clock

    localparam int  UART_CLKS_PER_BIT = 87;                   // 10 MHz / 115200
    localparam int  UART_TIMEOUT_CLKS = 2000;                 // 200 us for the test
    localparam time UART_BIT = UART_CLKS_PER_BIT * 100ns;     // matches the DUT divider

    NPU_TOP #(
        .UART_CLKS_PER_BIT (UART_CLKS_PER_BIT),
        .UART_TIMEOUT_CLKS (UART_TIMEOUT_CLKS)
    ) dut (
        .CLK(CLK), .SW(SW), .BTN(BTN), .LED(LED), .jc(jc), .jd(jd),
        .uart_rx(uart_rx), .uart_tx(uart_tx));

    // ---------------- golden data ----------------
    logic [15:0] gold_pool  [0:FEAT_DIM-1];
    logic [7:0]  gold_fcin  [0:FEAT_DIM-1];
    logic [31:0] gold_score [0:NUM_CLASS-1];
    logic [3:0]  gold_arg   [0:0];
    logic [15:0] gold_conv1 [0:676*NUM_CH-1];
    logic [7:0]  gold_img   [0:783];

    initial begin
        $readmemh("conv1_pool_out.hex", gold_pool);
        $readmemh("fc_input.hex",       gold_fcin);
        $readmemh("fc_scores.hex",      gold_score);
        $readmemh("fc_argmax.hex",      gold_arg);
        $readmemh("conv1_out.hex",      gold_conv1);
        $readmemh("input_img.hex",      gold_img);
    end

    // ---------------- UART bus functional model ----------------
    localparam int FRAME_LEN = 42;

    task automatic uart_send_byte(input logic [7:0] b);
        uart_rx = 1'b0;  #UART_BIT;                         // start
        for (int i = 0; i < 8; i++) begin uart_rx = b[i]; #UART_BIT; end
        uart_rx = 1'b1;  #UART_BIT;                         // stop
    endtask

    task automatic uart_send_image(input logic [7:0] img [0:783]);
        for (int i = 0; i < 784; i++) uart_send_byte(img[i]);
    endtask

    task automatic uart_recv_byte(output logic [7:0] b);
        @(negedge uart_tx);
        #(UART_BIT / 2);
        for (int i = 0; i < 8; i++) begin #UART_BIT; b[i] = uart_tx; end
        #UART_BIT;                                          // middle of stop bit
    endtask

    // receive a 42-byte reply with a timeout; ok = 0 on timeout
    task automatic uart_recv_frame(output logic [7:0] f [0:FRAME_LEN-1], output bit ok);
        ok = 0;
        fork
            begin
                for (int i = 0; i < FRAME_LEN; i++) uart_recv_byte(f[i]);
                ok = 1;
            end
            #100ms;
        join_any
        disable fork;
    endtask

    function automatic logic signed [31:0] frame_score(input logic [7:0] f [0:FRAME_LEN-1], input int c);
        return {f[2+4*c+3], f[2+4*c+2], f[2+4*c+1], f[2+4*c+0]};
    endfunction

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
        begin
            logic [7:0] f [0:FRAME_LEN-1];
            bit ok;
            fork
                run_and_wait(finished);
                uart_recv_frame(f, ok);     // the reply starts within 200 ns of the result
            join
            check(finished && dut.result_class == first_class,
                  $sformatf("second run predicts %0d again", dut.result_class));
            check(ok && f[0] == 8'h52 && f[1] == gold_arg[0], "button run reported over UART");
        end

        // 6. UART: partial image followed by silence -> discarded
        $display("-- 6. UART partial image + timeout");
        begin
            for (int i = 0; i < 10; i++) uart_send_byte(8'hAA);
            check(dut.u_uart.lstate == dut.u_uart.L_LOAD && dut.u_uart.pix_cnt == 10, "loader holding 10 pixels");
            #(UART_TIMEOUT_CLKS * 100ns + 50us);
            check(dut.u_uart.lstate == dut.u_uart.L_IDLE, "loader back to IDLE after timeout");
        end

        // 7. UART: golden image -> auto run -> reply
        $display("-- 7. UART load golden image, auto run, reply");
        begin
            logic [7:0] f [0:FRAME_LEN-1];
            bit ok;
            fork
                uart_send_image(gold_img);
                uart_recv_frame(f, ok);
            join
            check(ok, "reply frame received");
            check(f[0] == 8'h52, "frame starts with 'R'");
            check(f[1] == gold_arg[0], $sformatf("frame digit %0d = golden %0d", f[1], gold_arg[0]));
            bad = 0;
            for (int c = 0; c < NUM_CLASS; c++)
                if (frame_score(f, c) !== $signed(gold_score[c])) bad++;
            check(bad == 0, "frame scores = fc_scores.hex");
            check(LED == 4'b1111, "all 4 LEDs on after UART run");
            check({jd, jc} == pins_for(gold_arg[0], 0), "7-seg shows the digit after UART run");
            bad = 0;
            for (int i = 0; i < 784; i++)
                if (dut.u_image_ram.mem[i] !== gold_img[i]) bad++;
            check(bad == 0, $sformatf("image RAM = sent image (%0d / 784 wrong)", bad));
        end

        // 8. UART: a different image (inverted) -> RAM exact, reply = HW regs
        $display("-- 8. UART load inverted image");
        begin
            logic [7:0] inv [0:783];
            logic [7:0] f [0:FRAME_LEN-1];
            bit ok;
            for (int i = 0; i < 784; i++) inv[i] = ~gold_img[i];
            fork
                uart_send_image(inv);
                uart_recv_frame(f, ok);
            join
            check(ok, "reply frame received");
            bad = 0;
            for (int i = 0; i < 784; i++)
                if (dut.u_image_ram.mem[i] !== inv[i]) bad++;
            check(bad == 0, $sformatf("image RAM = inverted image (%0d / 784 wrong)", bad));
            check(f[1] == dut.result_class, $sformatf("frame digit %0d = HW result_class %0d", f[1], dut.result_class));
            bad = 0;
            for (int c = 0; c < NUM_CLASS; c++)
                if (frame_score(f, c) !== dut.fc_scores[c]) bad++;
            check(bad == 0, "frame scores = HW fc_scores");
            check(dut.result_valid && LED[3], "result valid after second UART run");
        end

        // 9. button run is also reported over UART
        $display("-- 9. button run reports over UART");
        begin
            logic [7:0] f [0:FRAME_LEN-1];
            bit ok;
            press_reset();
            fork
                run_and_wait(finished);
                uart_recv_frame(f, ok);
            join
            check(finished && ok, "button run finished and reply received");
            check(f[0] == 8'h52 && f[1] == dut.result_class, "reply digit = HW result_class");
            bad = 0;
            for (int c = 0; c < NUM_CLASS; c++)
                if (frame_score(f, c) !== dut.fc_scores[c]) bad++;
            check(bad == 0, "reply scores = HW fc_scores");
        end

        $display("==================================================");
        if (n_fail == 0) $display("  ==> NPU_TOP PASS (all checks)");
        else             $display("  ==> NPU_TOP FAIL (%0d checks failed)", n_fail);
        $display("==================================================\n");
        $finish;
    end

endmodule
