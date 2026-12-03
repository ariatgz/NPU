# NPU

A small neural processing unit in SystemVerilog that classifies MNIST digits on an FPGA. I built it while working through a book on NPU design.

## Network

```
28x28 image -> Conv 3x3 (4 filters) -> ReLU -> MaxPool 2x2 -> Flatten (676) -> FC (10) -> Argmax
```

All math is integer: int8 weights and activations, int32 accumulators.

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

The predicted digit is shown on a 7-segment display on PMOD JC/JD.

See [NPU_GUIDE.md](NPU_GUIDE.md) for a detailed explanation of the design.
