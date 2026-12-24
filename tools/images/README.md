# Test digits

One MNIST test-set image per digit, in the same format as `input_img.hex`
(784 lines, one hex byte per line, row-major, 0 = black .. 255 = white).

```
python tools/send_image.py COM5 tools/images/digit_7.hex
```

`expected.json` holds, for every image, the exact 10 scores and the predicted digit the
hardware produces with both weight sets. These numbers come from `tools/npu_model.py`,
a bit-exact software model of the RTL, which reproduces every golden file in
`NPU.srcs/sim_1/mem` and has been checked against the RTL in simulation.

| Digit | File | MNIST test index | Prediction, trained weights | Prediction, original book weights |
|------:|------|-----------------:|:---------------------------:|:---------------------------------:|
| 0 | digit_0.hex | 9220 | **0** | 4 |
| 1 | digit_1.hex | 2316 | **1** | 8 |
| 2 | digit_2.hex | 6321 | **2** | 4 |
| 3 | digit_3.hex | 6413 | **3** | 0 |
| 4 | digit_4.hex | 3234 | **4** | 4 |
| 5 | digit_5.hex | 3877 | **5** | 0 |
| 6 | digit_6.hex | 1698 | **6** | 4 |
| 7 | digit_7.hex | 8573 | **7** | 3 |
| 8 | digit_8.hex | 9516 | **8** | 0 |
| 9 | digit_9.hex | 9432 | **9** | 4 |

The original weights shipped with the book are not a trained model. On the 10,000-image
MNIST test set they score 13.3% (chance is 10%), and `input_img.hex` was random noise, so
the "expected digit 0" of the original golden files meant nothing. The trained weights
(`tools/train_npu.py`, quantization-aware training in the hardware's own integer domain)
score 96.74% on the same 10,000 images with bit-exact hardware arithmetic.

## Regenerating

```
# train (needs numpy and the four MNIST idx .gz files in <mnist_dir>)
python tools/train_npu.py <mnist_dir> weights.npz 6 1 2048

# golden files for the simulation testbenches, for a weight set and an image
python tools/gen_golden.py NPU.srcs/sources_1/mem NPU.srcs/sources_1/mem/input_img.hex NPU.srcs/sim_1/mem
```
