#!/usr/bin/env python3
"""
gen_golden.py - regenerate the simulation golden files for a given weight set and image.

  python tools/gen_golden.py NPU.srcs/sources_1/mem NPU.srcs/sources_1/mem/input_img.hex NPU.srcs/sim_1/mem

Writes conv1_out.hex, conv1_pool_out.hex, fc_input.hex, fc_scores.hex, fc_argmax.hex in the
exact layouts npu_top_tb / conv1_tb / fcl_tb expect, using the bit-exact model in npu_model.py.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from npu_model import NPUModel, rd_hex, write_hex

memdir, image, outdir = sys.argv[1:4]
m = NPUModel(memdir)
img = [v & 0xFF for v in rd_hex(image, 8)]
out = m.run(img)
os.makedirs(outdir, exist_ok=True)
write_hex(f"{outdir}/conv1_out.hex", out["conv"], 4)        # (row*26+col)*4+ch, int8 sign-extended to 16b
write_hex(f"{outdir}/conv1_pool_out.hex", out["pool"], 4)   # (prow*13+pcol)*4+ch
write_hex(f"{outdir}/fc_input.hex", out["feat"], 2)         # 676 x int8
write_hex(f"{outdir}/fc_scores.hex", out["scores"], 8)      # 10 x int32
write_hex(f"{outdir}/fc_argmax.hex", [out["argmax"]], 1)
print(f"golden written to {outdir}: argmax={out['argmax']} scores={out['scores']}")
