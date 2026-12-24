`timescale 1ns / 1ps

// ============================================================================
// NPU_BOARD_TOP
//   Board wrapper for the XCKU5P core board + XCKU5PHAT hat.
//   Adapts the hat's electrical conventions to NPU_TOP, which is unchanged:
//
//     clock   : 100 MHz differential (T25/U25, DIFF_SSTL12)  -> IBUFDS -> CLK
//     buttons : SW1..SW4 active low (pressed = 0)             -> BTN[3:0] active high
//     switches: S1..S4, up = 1                                -> SW[3:0] as-is
//     LEDs    : D1..D4 active high                            -> LED[3:0] as-is
//     7-seg   : common anode, active low a..g + dp            -> from NPU_TOP's jc/jd
//     UART    : header J6 pin 1 = uart_rx (adapter TXD), pin 3 = uart_tx
//               (adapter RXD), pin 44 = GND. 3.3 V logic only. 115200 8N1.
//
//   NPU_TOP segment pinout (segments active high):
//     jc = {D, C, B, A}      jc[0]=A jc[1]=B jc[2]=C jc[3]=D
//     jd = {1, G, F, E}      jd[0]=E jd[1]=F jd[2]=G jd[3]=const 1 (unused here)
//
//   Hat usage:
//     SW1 = reset        SW2 = start inference
//     S4  = debug view   S1..S3 = debug channel / nibble select
//     D1..D4 = conv done, RAM written, flatten done, result ready
// ============================================================================

module NPU_BOARD_TOP (
    input  logic       clk_p,       // 100 MHz, bank 65, DIFF_SSTL12
    input  logic       clk_n,
    input  logic [3:0] btn_n,       // SW1..SW4, active low
    input  logic [3:0] sw,          // S1..S4
    output logic [3:0] led,         // D1..D4
    output logic [6:0] seg_n,       // {g, f, e, d, c, b, a}, active low
    output logic       dp_n,        // decimal point, active low
    input  logic       uart_rx,     // J6 pin 1
    output logic       uart_tx      // J6 pin 3
    );

    // ------------------------------------------------------------------
    // Differential clock input
    // ------------------------------------------------------------------
    logic clk100;

    IBUFDS u_clk_ibuf (
        .I  (clk_p),
        .IB (clk_n),
        .O  (clk100)
    );

    // ------------------------------------------------------------------
    // NPU core (unchanged)
    // ------------------------------------------------------------------
    logic [3:0] jc;
    logic [3:0] jd;

    NPU_TOP u_npu (
        .CLK (clk100),
        .SW  (sw),
        .BTN (~btn_n),      // active-low buttons -> active-high
        .LED (led),
        .jc  (jc),
        .jd  (jd),
        .uart_rx (uart_rx),
        .uart_tx (uart_tx)
    );

    // ------------------------------------------------------------------
    // 7-segment: common anode, so 0 = segment on
    //   seg_n[0]=a seg_n[1]=b seg_n[2]=c seg_n[3]=d seg_n[4]=e seg_n[5]=f seg_n[6]=g
    // ------------------------------------------------------------------
    assign seg_n = ~{jd[2], jd[1], jd[0], jc[3], jc[2], jc[1], jc[0]};
    assign dp_n  = 1'b1;    // decimal point off

endmodule
