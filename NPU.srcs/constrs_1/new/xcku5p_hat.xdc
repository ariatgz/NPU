# ============================================================================
# XCKU5P core board + XCKU5PHAT hat  --  constraints for NPU_BOARD_TOP
# Pin data from XCKU5PHAT_pinout.txt (generated 2026-12-24 from the PCB).
# ============================================================================

# ---- configuration (bank 0 VCCO = 1.8 V on this core board) ----------------
set_property CFGBVS GND         [current_design]
set_property CONFIG_VOLTAGE 1.8 [current_design]

# ---- 100 MHz differential oscillator Y1, bank 65 (1.2 V) ------------------
set_property PACKAGE_PIN T25 [get_ports clk_p]
set_property PACKAGE_PIN U25 [get_ports clk_n]
set_property IOSTANDARD DIFF_SSTL12 [get_ports {clk_p clk_n}]
create_clock -name sys_clk -period 10.000 [get_ports clk_p]

# clk_npu is a fabric divide-by-10 of sys_clk inside NPU_TOP (toggles when
# the 3-bit counter reaches 4 -> 10 MHz). Tell timing about it.
create_generated_clock -name clk_npu -divide_by 10 \
    -source [get_pins u_npu/clk_npu_reg/C] [get_pins u_npu/clk_npu_reg/Q]

# ---- push buttons SW1..SW4, active low (10k pull-up, pressed = GND) --------
set_property PACKAGE_PIN C11 [get_ports {btn_n[0]}]   ;# SW1 reset
set_property PACKAGE_PIN C12 [get_ports {btn_n[1]}]   ;# SW2 start
set_property PACKAGE_PIN D14 [get_ports {btn_n[2]}]   ;# SW3 (unused)
set_property PACKAGE_PIN B11 [get_ports {btn_n[3]}]   ;# SW4 (unused)
set_property IOSTANDARD LVCMOS33 [get_ports {btn_n[*]}]

# ---- slide switches S1..S4, up = 1 ------------------------------------------
set_property PACKAGE_PIN W13 [get_ports {sw[0]}]      ;# S1 debug channel bit 0
set_property PACKAGE_PIN G9  [get_ports {sw[1]}]      ;# S2 debug channel bit 1
set_property PACKAGE_PIN K9  [get_ports {sw[2]}]      ;# S3 debug nibble select
set_property PACKAGE_PIN J12 [get_ports {sw[3]}]      ;# S4 0 = digit, 1 = debug view
set_property IOSTANDARD LVCMOS33 [get_ports {sw[*]}]

# ---- LEDs D1..D4, active high ----------------------------------------------
set_property PACKAGE_PIN J14 [get_ports {led[0]}]     ;# D1 conv1 done
set_property PACKAGE_PIN D11 [get_ports {led[1]}]     ;# D2 conv RAM written
set_property PACKAGE_PIN G11 [get_ports {led[2]}]     ;# D3 flatten done
set_property PACKAGE_PIN F10 [get_ports {led[3]}]     ;# D4 prediction ready
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]
set_property DRIVE 8 [get_ports {led[*]}]             ;# dimmer (default 12 mA); 4 is the minimum

# ---- 7-segment J5, common anode, active low --------------------------------
set_property PACKAGE_PIN AF13 [get_ports {seg_n[0]}]  ;# a
set_property PACKAGE_PIN AE13 [get_ports {seg_n[1]}]  ;# b
set_property PACKAGE_PIN AD13 [get_ports {seg_n[2]}]  ;# c
set_property PACKAGE_PIN AC13 [get_ports {seg_n[3]}]  ;# d
set_property PACKAGE_PIN AB14 [get_ports {seg_n[4]}]  ;# e
set_property PACKAGE_PIN AA13 [get_ports {seg_n[5]}]  ;# f
set_property PACKAGE_PIN Y16  [get_ports {seg_n[6]}]  ;# g
set_property PACKAGE_PIN AF15 [get_ports {dp_n}]      ;# dp
set_property IOSTANDARD LVCMOS33 [get_ports {seg_n[*] dp_n}]

# ---- UART on header J6 (3.3 V, bank 84) ------------------------------------
#   J6 pin 1  AD15 = uart_rx  <- USB-serial adapter TXD
#   J6 pin 3  AF14 = uart_tx  -> USB-serial adapter RXD
#   J6 pin 44      = GND
#   Use a 3.3 V adapter. Never connect a 5 V TTL adapter to these pins.
set_property PACKAGE_PIN AD15 [get_ports {uart_rx}]
set_property PACKAGE_PIN AF14 [get_ports {uart_tx}]
set_property IOSTANDARD LVCMOS33 [get_ports {uart_rx uart_tx}]
set_property PULLTYPE PULLUP [get_ports {uart_rx}]   ;# idle high when nothing is plugged in

# ---- timing: buttons, switches, LEDs, display and UART are asynchronous ----
set_false_path -from [get_ports {btn_n[*] sw[*] uart_rx}]
set_false_path -to   [get_ports {led[*] seg_n[*] dp_n uart_tx}]
