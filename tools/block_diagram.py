"""Render docs/npu_block_diagram.{png,svg}: a compact one-row block diagram of the NPU."""
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch

INK, INK2, EDGE = "#191919", "#666666", "#c2c2c2"
IO, MEM, COMP = "#eef4fd", "#fff1e8", "#257de0"
plt.rcParams.update({"font.family": "Segoe UI"})

W, H = 16, 5.7
fig = plt.figure(figsize=(W, H), dpi=100, facecolor="white")
ax = fig.add_axes([0, 0, 1, 1]); ax.set_xlim(0, W); ax.set_ylim(0, H); ax.axis("off")

def box(x, y, w, h, title, sub="", kind="comp"):
    fc = {"comp": COMP, "mem": MEM, "io": IO}[kind]
    tc = "white" if kind == "comp" else INK
    sc = "#dce9fb" if kind == "comp" else INK2
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0,rounding_size=0.12",
                                fc=fc, ec="none" if kind == "comp" else EDGE, lw=1))
    ax.text(x + w/2, y + h/2 + (0.17 if sub else 0), title, ha="center", va="center", fontsize=12.5, weight="semibold", color=tc)
    if sub:
        ax.text(x + w/2, y + h/2 - 0.2, sub, ha="center", va="center", fontsize=10, color=sc)

def arrow(x0, y0, x1, y1, label="", above=True):
    ax.add_patch(FancyArrowPatch((x0, y0), (x1, y1), arrowstyle="-|>", mutation_scale=14, lw=1.4, color=INK2, shrinkA=0, shrinkB=0))
    if label:
        ax.text((x0+x1)/2, (y0+y1)/2 + (0.22 if above else -0.26), label, ha="center", va="center", fontsize=9.5, color=INK2)

Y, Hh = 2.25, 1.15
# main row
box(0.3,  Y, 1.5, Hh, "UART RX", "115200 8N1", "io")
box(2.35, Y, 1.7, Hh, "Image RAM", "784 × 8 bit", "mem")
box(4.6,  Y, 2.0, Hh, "Conv 3×3", "4 ch · int8 · >>4")
box(7.05, Y, 1.35, Hh, "ReLU")
box(8.85, Y, 1.7, Hh, "Maxpool 2×2", "26×26 → 13×13")
box(11.0, Y, 1.6, Hh, "Feature RAM", "676 × 8 bit", "mem")
box(13.05, Y, 1.5, Hh, "FC 676→10", "int32 acc")
box(13.05, 0.45, 1.5, 0.95, "Argmax", "")
box(13.05, 3.75, 1.5, 0.95, "Weight ROM", "6,760 × 8 bit", "mem")
box(4.6, 3.75, 2.0, 0.95, "Weight ROM", "36 × 8 + 4 bias", "mem")

arrow(1.8, Y+Hh/2, 2.35, Y+Hh/2, "pixels")
arrow(4.05, Y+Hh/2, 4.6, Y+Hh/2, "1 px / clk")
arrow(6.6, Y+Hh/2, 7.05, Y+Hh/2)
arrow(8.4, Y+Hh/2, 8.85, Y+Hh/2)
arrow(10.55, Y+Hh/2, 11.0, Y+Hh/2)
arrow(12.6, Y+Hh/2, 13.05, Y+Hh/2)
arrow(13.8, Y, 13.8, 1.4, "10 scores")
arrow(13.8, 3.75, 13.8, Y+Hh)
arrow(5.6, 3.75, 5.6, Y+Hh)
# outputs
box(14.85, 0.45, 1.0, 0.95, "7-seg\nLEDs", "", "io")
arrow(14.55, 0.92, 14.85, 0.92)
ax.text(13.8, 0.2, "digit + scores back over UART TX", ha="center", va="center", fontsize=9.5, color=INK2)

# control strip
ax.add_patch(FancyBboxPatch((0.3, 0.45), 11.9, 0.95, boxstyle="round,pad=0,rounding_size=0.12", fc="#f4f4f4", ec="none"))
ax.text(0.55, 0.92, "Control:", fontsize=11, weight="semibold", color=INK, va="center")
ax.text(1.5, 0.92, "start/reset from buttons or UART  ·  conv FSM streams the image once  ·  flatten FSM copies pooled maps  ·  FC FSM: one MAC per clock, class by class",
        fontsize=10, color=INK2, va="center")

# title + footer
ax.text(0.3, 5.35, "MNIST NPU on Kintex UltraScale+ KU5P", fontsize=16, weight="semibold", color=INK, va="center")
ax.text(0.3, 5.0, "SystemVerilog · all-integer int8/int32 · 10 MHz core clock · 9,423 cycles per image · 5.5k LUT · 3 BRAM · 0 DSP · 96.7 % MNIST", fontsize=10.5, color=INK2, va="center")
# legend
for i, (c, t, e) in enumerate([(COMP, "compute", "none"), (MEM, "memory", EDGE), (IO, "I/O", EDGE)]):
    ax.add_patch(FancyBboxPatch((11.9 + i*1.25, 5.24), 0.28, 0.22, boxstyle="round,pad=0,rounding_size=0.05", fc=c, ec=e, lw=1))
    ax.text(12.25 + i*1.25, 5.35, t, fontsize=10, color=INK2, va="center")

for out in sys.argv[1:]:
    fig.savefig(out, dpi=150 if out.endswith(".png") else None, facecolor="white")
    print("saved", out)
