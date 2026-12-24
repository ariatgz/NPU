# NPU

A small neural processing unit in SystemVerilog that classifies MNIST digits on an FPGA. I built it while working through a book on NPU design.

## Network

```
28x28 image -> Conv 3x3 (4 filters) -> ReLU -> MaxPool 2x2 -> Flatten (676) -> FC (10) -> Argmax
```

All math is integer: int8 weights and activations, int32 accumulators.

The weights in `NPU.srcs/sources_1/mem` are trained with `tools/train_npu.py` and score 96.74% on
the MNIST test set with bit-exact hardware arithmetic. `input_img.hex` is an MNIST 7. The original
untrained book weights are on the `main` branch; see `tools/images/README.md`.

## Architecture

Everything below the clock divider runs on `clk_npu` (10 MHz) with the synchronised asynchronous `reset`. One image is processed per reset; `BTN1` starts it.

```mermaid
flowchart TB
    CLK(["CLK 100 MHz"])
    BTN0(["BTN0 (reset)"])
    BTN1(["BTN1 (start)"])
    SW(["SW3:0"])
    LED(["LED3:0"])
    SEG(["7-seg, PMOD JC / JD"])

    subgraph TOP["NPU_TOP"]
        direction TB

        subgraph CTRL["Clock, reset, start"]
            DIV["Clock divider ÷10<br/>clk_npu = 10 MHz"]
            RST["Reset synchroniser<br/>2 stage, async assert"]
            STRT["Start sync + rising edge<br/>busy latch: one run per reset"]
        end

        subgraph S1["Stage 1 · Conv1 · 28×28 → 26×26, 4 channels"]
            FSM["conv1_fsm<br/>raster scan addr 0..783"]
            ROM["image_ram<br/>1024 × 8b · init input_img.hex · UART write port"]
            WB["conv1_wb_loader<br/>conv1_weights.hex · conv1_bias.hex"]
            subgraph CORE["conv_core1"]
                LB["line_buffer<br/>59-deep shift register → 3×3 window"]
                SA["sys_array<br/>4 PEs × 9 MAC + bias<br/>>>>4 · saturate int8 · sign-extend to 16b"]
            end
            VLD["conv1_valid<br/>row ≥ 2 and col ≥ 2, delayed 2 clk"]
        end

        subgraph S2["Stage 2 · conv2_top · ×4 channels"]
            RELU["relu<br/>registered, 1 clk"]
            POOL["maxpool2x2_stream<br/>26×26 → 13×13 · 1-line buffer"]
        end

        subgraph S3["Stage 3 · pooled feature RAM"]
            WRC["conv2_ram_write_controller<br/>169 writes, addr 0..168"]
            RAM["4 × conv2_ram_buffer<br/>1024 × 16b simple dual-port"]
        end

        subgraph S4["Stage 4 · fc_input_buffer · flatten 4×169 → 676"]
            FFSM["flatten FSM<br/>SET_ADDR → WAIT1 → WAIT2 → WRITE_CH0..3"]
            FRAM["conv2_ram_buffer (FC input RAM)<br/>676 × 16b · addr = pixel×4 + ch"]
        end

        subgraph S5["Stage 5 · fcl · 676 → 10 → digit"]
            LOAD["LOAD FSM<br/>676 pipelined reads → feat_vec (int8)"]
            subgraph FCC["fc_core"]
                WROM["fc_weight_rom<br/>6760 × 8b · fc_weights.hex"]
                BROM["fc_bias_rom<br/>10 × 32b · fc_bias.hex"]
                MAC["sequential MAC<br/>1 feature / clk · int32 acc · 10 classes"]
            end
            AM["argmax10<br/>combinational"]
        end

        subgraph UART["UART host interface · uart_ctrl"]
            URX["uart_rx<br/>8N1, 115200"]
            UFSM["loader / reply FSM<br/>784 px → soft reset → start → 42-byte reply"]
            UTX["uart_tx"]
        end

        subgraph DISP["Status and display"]
            LATCH["result latch<br/>conv1_done_seen · result_valid · result_class"]
            DBG["debug mux<br/>last conv1 value of channel SW1:0, nibble SW2"]
            ENC["7-seg encoder<br/>shows '-' until result_valid"]
        end
    end

    %% board inputs
    CLK --> DIV
    BTN0 --> DIV
    BTN0 --> RST
    DIV -->|clk_npu| RST
    BTN1 --> STRT
    RST -->|reset| STRT

    %% stage 1
    STRT -->|start_pulse| FSM
    FSM -->|"rom_rd_en · rom_addr[13:0]"| ROM
    FSM -->|"x_count (column)"| LB
    FSM -->|"rom_rd_en · rom_addr · x_count"| VLD
    ROM -->|"rom_data 8b"| LB
    LB -->|"3×3 window 8b"| SA
    WB -->|"weights[4][3][3] · bias[4]"| SA

    %% stage 2
    SA -->|"conv1_mac[4] 16b"| RELU
    VLD -->|conv1_valid| RELU
    RELU -->|"relu data · valid"| POOL

    %% stage 3
    STRT -->|"start_pulse (i_start)"| WRC
    POOL -->|pool_valid| WRC
    POOL -->|"pool_out[4] 16b"| RAM
    WRC -->|"ram_wr_en · ram_wr_addr"| RAM

    %% stage 4
    WRC -->|"ram_wr_done (start_flatten)"| FFSM
    FFSM -->|"conv_rd_en · conv_rd_addr"| RAM
    RAM -->|"conv_ram_dout[4] 16b"| FFSM
    FFSM -->|"wr_en · feat_idx · data"| FRAM

    %% stage 5
    FFSM -->|"flatten_done (start)"| LOAD
    LOAD -->|"feat_rd_en · feat_rd_addr"| FRAM
    FRAM -->|"feat_rd_data 16b"| LOAD
    LOAD -->|"feat_vec[676] int8 · core_start"| MAC
    MAC -->|"weight_addr = class×676 + feat"| WROM
    MAC -->|"bias_addr = class"| BROM
    WROM -->|"weight_q int8"| MAC
    BROM -->|"bias_q int32"| MAC
    MAC -->|"scores[10] int32 · scores_valid"| AM

    %% status / display
    AM -->|"pred_class · pred_valid"| LATCH
    FSM -->|conv1_done| LATCH
    SA -->|"conv1_mac (on conv1_valid)"| DBG
    SW -->|"SW3 mode · SW2:0 select"| DBG
    LATCH --> ENC
    DBG --> ENC
    ENC -->|"jc = D,C,B,A · jd = Cat,G,F,E"| SEG
    URX -->|"byte · valid"| UFSM
    UFSM -->|"img_wr_en · addr · data"| ROM
    UFSM -->|"soft reset"| RST
    UFSM -->|"start"| STRT
    LATCH -->|"result_valid · result_class"| UFSM
    MAC -->|"scores[10]"| UFSM
    UFSM --> UTX
    LATCH -->|"LED0 conv1 done · LED3 result valid"| LED
    WRC -->|"LED1 RAM written"| LED
    FFSM -->|"LED2 flatten done"| LED
```

## Layout

```
NPU.xpr                        Vivado project
NPU.srcs/sources_1/new         RTL (core top: NPU_TOP.sv, board top: NPU_BOARD_TOP.sv)
NPU.srcs/constrs_1/new         Pin and timing constraints for the XCKU5P core board + XCKU5PHAT hat
NPU.srcs/sim_1/new             Testbenches (npu_top_tb.sv, conv1_tb.sv, fcl_tb.sv)
tools/send_image.py            Send an image over UART and print the result
tools/images/                  One MNIST digit per class as .hex, with expected outputs
tools/img2hex.py               Turn a photo or drawing of a digit into a .hex (MNIST-style normalisation)
tools/npu_model.py             Bit-exact Python model of the RTL (used for golden files)
tools/gen_golden.py            Regenerate the simulation golden files
tools/train_npu.py             Quantization-aware training of the network (numpy)
NPU_GUIDE.md                   Walkthrough of every module
```

## Running

1. Open `NPU.xpr` in Vivado.
2. Make sure the `.hex` files (image, weights, biases, golden outputs) are in the project's `mem` folders.
3. Run `npu_top_tb` in simulation (checks every stage against golden data, plus the UART path), or synthesize `NPU_BOARD_TOP` and program the board.

## On the board (XCKU5P core board + XCKU5PHAT hat)

`NPU_BOARD_TOP` wraps `NPU_TOP` and adapts it to the hat: differential 100 MHz clock in,
active-low buttons, and a common-anode 7-segment display. The core RTL is unchanged.

| Control | Function |
|---------|----------|
| SW1 (button) | Reset. Press once after programming. |
| SW2 (button) | Run one inference |
| S4 (slide) | 0 = show predicted digit, 1 = debug view |
| S1, S2 (slide) | Debug view: conv1 channel to show |
| S3 (slide) | Debug view: 0 = low nibble, 1 = high nibble |
| D1..D4 (LEDs) | Conv done, RAM written, flatten done, result ready |
| 7-seg J5 | Shows `-` until the result is ready, then the digit |

One image per reset: press SW1, then SW2. At power-up the image RAM holds `input_img.hex`.

## Performance

Measured, not estimated. FPGA numbers are cycle counts from `npu_top_tb` (the RTL is cycle exact);
laptop numbers are the same integer network on an i9-14900HX (24 cores), best of several runs.

| Where | Per-image latency | Images / s | Notes |
|-------|------------------:|-----------:|-------|
| FPGA NPU, 10 MHz core clock | 0.94 ms (9,423 cycles) | 1,060 | one image per reset, no batching |
| FPGA NPU, end to end over UART | ~73 ms | ~14 | 784 bytes up + 42 bytes down at 115200 baud |
| Laptop, pure-Python bit-exact model (`tools/npu_model.py`) | 20.9 ms | 48 | what `--predict` runs |
| Laptop, numpy int32, one image at a time | 68 µs | 14,700 | same arithmetic |
| Laptop, PyTorch CPU, one image at a time | 51 µs | 19,600 | float32, 32 threads |
| Laptop, PyTorch CPU, batch of 10,000 | 4.1 µs | 244,000 | throughput, not latency |

So as built the FPGA is about 22× faster than the plain Python model, but a vectorised CPU
implementation beats it by 14× on latency and by 230× on batched throughput. That is not a
property of FPGAs, it is this design's choices:

| Where the 9,423 cycles go | Cycles | Why |
|---------------------------|-------:|-----|
| conv1 + ReLU + maxpool + RAM write | 786 | streams 784 pixels, one per clock: already efficient |
| flatten (4 RAMs → 1 RAM) | 1,183 | 7 clocks per pooled pixel, a pure copy |
| fcl loads the 676 features into registers | 678 | a second copy |
| fc_core | 6,770 | **one** multiply per clock for 10 × 676 MACs |

The laptop runs at ~5 GHz with 24 cores and 256-bit SIMD; the NPU runs at 10 MHz with one
multiplier. Headroom in the current RTL, from the implementation timing report (the 10 MHz
domain's worst path is about 9 ns):

- Run the core at 100 MHz instead of dividing by 10: ~94 µs per image, 10× faster, no logic change.
- Compute the 10 classes in parallel (10 multipliers, 10 of the 1,824 DSPs): FC drops from 6,770
  to 677 cycles, total ~3,300 cycles, ~33 µs at 100 MHz.
- Drop the two copies (flatten and the feature register file) and overlap the FC with the conv
  stream: bounded by the 784-pixel input, ~8 µs per image at 100 MHz, i.e. faster per image than
  the laptop's batched PyTorch, at a few watts instead of a laptop.

## Loading images over UART

Connect a 3.3 V USB-serial adapter to header J6: adapter TXD to pin 1, adapter RXD to pin 3, GND to pin 44. 115200 baud, 8N1.

A Nucleo-F767ZI running the `UART_USB` bridge firmware works as the adapter: the PC talks to the
ST-LINK virtual COM port, and the Nucleo forwards bytes to USART2.

| Nucleo pin | Signal | FPGA hat |
|------------|--------|----------|
| CN9 pin 6 (PD5, USART2_TX) | to FPGA | J6 pin 1 (uart_rx) |
| CN9 pin 1 (PA3 / A0, USART2_RX) | from FPGA | J6 pin 3 (uart_tx) |
| GND | ground | J6 pin 44 |

```
pip install pyserial pillow
python tools/send_image.py COM5 NPU.srcs/sources_1/mem/input_img.hex   # should answer 7
python tools/send_image.py COM5 my_digit.png --invert --show
python tools/send_image.py COM5 --listen                                # report a button-started run
python tools/send_image.py COM5 photo_of_a_digit.jpg --show --predict   # your own picture
python tools/img2hex.py photo_of_a_digit.jpg --predict                  # just make the .hex and check it
```

Pictures are normalised the way MNIST was made (bright digit on black, cropped, strokes thickened,
fitted to 20×20, centred by centre of mass in 28×28). One digit per picture, any size, dark pen on
light paper or the reverse. `--predict` runs the bit-exact model so you can see what the FPGA will
answer without sending.

Protocol (`uart_ctrl.sv`):

| Direction | Bytes | Meaning |
|-----------|-------|---------|
| host → NPU | 784 | pixels, 28×28 row-major, 0..255 |
| NPU → host | 42 | `'R'`, predicted digit, 10 × int32 scores (little-endian) |

After the 784th byte the controller resets the pipeline, starts one inference and sends the reply. A reply is also sent after a button-started run. If the host stops mid-image for more than 0.5 s the partial image is dropped and the next byte is pixel 0 again.

See [NPU_GUIDE.md](NPU_GUIDE.md) for a detailed explanation of the design.
