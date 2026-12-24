I built a tiny neural network accelerator in SystemVerilog, put it on a Kintex UltraScale+ FPGA on a PCB I designed, and then did the thing nobody likes doing: benchmarked it honestly against my laptop.

The network: int8 MNIST classifier, 3x3 conv with 4 channels, ReLU, 2x2 maxpool, fully connected 676 to 10. Quantization-aware trained, 96.7 % on the test set, bit-exact between RTL simulation, a Python model and the board.

Time to classify one digit:
- FPGA NPU as built, 10 MHz, one multiplier: 942 µs
- Laptop, PyTorch on CPU, one image: 51 µs
- Laptop, PyTorch, batch of 10,000: 4.1 µs per image

So my accelerator is 18x slower than a laptop. Why post that?

Because the cycle breakdown is the interesting part. The conv layer streams one pixel per clock and is done in 786 cycles. Then 72 % of the time goes into the fully connected layer doing 6,760 multiply-accumulates one at a time on a single multiplier, while the FPGA has 1,824 DSP slices sitting idle. Two data copies between layers eat most of the rest.

The timing report says the same RTL closes at 100 MHz, and the projected numbers from fixing the obvious things are 94 µs, then 33 µs with 10 parallel multipliers, then about 8 µs fully pipelined, which beats the laptop's batched throughput per image at a few watts.

Lessons I actually learned:
1. "It synthesises with 0 DSPs" is a design smell, not a win. Constant weights get folded into shift-and-add logic, and a lone 8x8 multiply lives in LUTs.
2. A bit-exact software model of the RTL paid for itself ten times over. Every golden file, every board result and every photo of my handwriting goes through it first.
3. Measure before you claim. The first weights I had scored 13 % on MNIST and nobody had noticed because the test image was noise.

Next: run the core at 100 MHz, parallelise the FC layer, and drop the copies.

Code, RTL, testbenches and the benchmark script: github.com/ariatgz/NPU

#FPGA #RTL #SystemVerilog #Vivado #MachineLearning #EdgeAI #HardwareDesign
