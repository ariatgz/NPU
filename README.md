# NPU

A small neural processing unit in SystemVerilog that classifies MNIST digits on an FPGA. I built it while working through a book on NPU design.

## Network

```
28x28 image -> Conv 3x3 (4 filters) -> ReLU -> MaxPool 2x2 -> Flatten (676) -> FC (10) -> Argmax
```

All math is integer: int8 weights and activations, int32 accumulators.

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
            ROM["rom_image_mem<br/>784 × 8b · input_img.hex"]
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
    LATCH -->|"LED0 conv1 done · LED3 result valid"| LED
    WRC -->|"LED1 RAM written"| LED
    FFSM -->|"LED2 flatten done"| LED
```

## Layout

```
NPU.xpr                 Vivado project
NPU.srcs/sources_1/new  RTL (top level: NPU_TOP.sv)
NPU.srcs/sim_1/new      Testbenches (npu_top_tb.sv, conv1_tb.sv, fcl_tb.sv)
NPU_GUIDE.md            Walkthrough of every module
```

## Running

1. Open `NPU.xpr` in Vivado.
2. Make sure the `.hex` files (image, weights, biases, golden outputs) are in the project's `mem` folders.
3. Run `npu_top_tb` in simulation, or synthesize and program the board.

## On the board

| Control | Function |
|---------|----------|
| BTN0 | Reset |
| BTN1 | Run one inference |
| SW3 | 0 = show digit, 1 = debug view |
| LED0-3 | Conv done, RAM written, flatten done, result ready |

See [NPU_GUIDE.md](NPU_GUIDE.md) for a detailed explanation of the design.
