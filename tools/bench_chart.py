import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FixedLocator, NullFormatter
import sys
out = sys.argv[1]

BLUE, ORANGE = "#257de0", "#f47230"
INK, INK2, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"
plt.rcParams.update({"font.family": "Segoe UI", "text.color": INK, "axes.edgecolor": AXIS,
                     "xtick.color": INK2, "ytick.color": INK2})

# per-image latency in microseconds; (label, value, group, measured)
rows = [
    ("Python, bit-exact model",              20869, "laptop", True),
    ("FPGA NPU as built, 10 MHz, 1 multiplier",  942, "fpga",   True),
    ("numpy int32, one image",                  68, "laptop", True),
    ("PyTorch CPU, one image",                  51, "laptop", True),
    ("PyTorch CPU, batch of 10,000",           4.1, "laptop", True),
    ("FPGA at 100 MHz, same RTL",               94, "fpga",   False),
    ("FPGA + 10 parallel FC multipliers",       33, "fpga",   False),
    ("FPGA fully pipelined, 784-cycle bound",    8, "fpga",   False),
]
rows.sort(key=lambda r: -r[1])

def fmt(us):
    return f"{us/1000:,.1f} ms" if us >= 1000 else (f"{us:g} µs")

W, H = 1200, 1500
fig = plt.figure(figsize=(W/100, H/100), dpi=100, facecolor="white")

# ---------- title block ----------
fig.text(0.06, 0.955, "FPGA NPU vs. laptop: time to classify one MNIST digit", fontsize=25, weight="semibold", color=INK, va="top")
fig.text(0.06, 0.918, "Same int8 network (conv 3×3×4 → ReLU → maxpool → FC 676→10, 96.7 % test accuracy). "
                      "Lower is faster. Log scale.", fontsize=13.5, color=INK2, va="top")

# ---------- main chart: dot plot, log x ----------
ax = fig.add_axes([0.42, 0.395, 0.53, 0.415])
y = list(range(len(rows)))[::-1]
for yi, (lab, v, grp, meas) in zip(y, rows):
    c = BLUE if grp == "fpga" else ORANGE
    ax.plot([1, v], [yi, yi], color=GRID, lw=1, zorder=1)
    if meas:
        ax.plot(v, yi, "o", ms=13, mfc=c, mec="white", mew=2, zorder=3)
    else:
        ax.plot(v, yi, "o", ms=13, mfc="white", mec=c, mew=2.2, zorder=3)
    ax.text(v * 1.3, yi, fmt(v) + ("" if meas else "  projected"), va="center", ha="left",
            fontsize=13, color=INK if meas else INK2, fontstyle="normal" if meas else "italic")
    fig.text(0.40, ax.get_position().y0 + (yi + 0.5) / len(rows) * ax.get_position().height,
             lab, ha="right", va="center", fontsize=13.5, color=INK)
ax.set_xscale("log"); ax.set_xlim(2, 400000); ax.set_ylim(-0.6, len(rows) - 0.4)
ax.set_yticks([]); ax.spines[["left", "top", "right"]].set_visible(False)
ax.spines["bottom"].set_color(AXIS)
ticks = [10, 100, 1000, 10000, 100000]
ax.xaxis.set_major_locator(FixedLocator(ticks)); ax.xaxis.set_minor_formatter(NullFormatter())
ax.set_xticklabels(["10 µs", "100 µs", "1 ms", "10 ms", "100 ms"], fontsize=12)
ax.tick_params(axis="x", length=0, pad=8, which="both")
ax.grid(axis="x", color=GRID, lw=1, zorder=0); ax.set_axisbelow(True)
ax.set_xlabel("latency per image", fontsize=12, color=INK2, labelpad=10)

# legend (2 series + solid/hollow)
lx, ly = 0.06, 0.880
fig.patches.extend([])
for i, (c, t) in enumerate([(ORANGE, "Laptop, i9-14900HX, 24 cores"), (BLUE, "FPGA NPU, Kintex UltraScale+ KU5P")]):
    fig.text(lx + 0.012, ly - i*0.024, "●", color=c, fontsize=16, va="center")
    fig.text(lx + 0.03, ly - i*0.024, t, fontsize=12.5, color=INK, va="center")
fig.text(lx + 0.012, ly - 2*0.024, "○", color=BLUE, fontsize=16, va="center")
fig.text(lx + 0.03, ly - 2*0.024, "projected from the timing report, not built", fontsize=12.5, color=INK2, va="center")

# ---------- bottom: where the FPGA's cycles go (tall segmented bar) ----------
fig.text(0.06, 0.300, "Why the FPGA is slow as built: where its 9,423 clock cycles go", fontsize=17, weight="semibold", color=INK, va="top")
parts = [("conv + ReLU + maxpool", 786), ("flatten copy", 1183), ("feature load", 678), ("fully-connected layer, one multiply per clock", 6770)]
tot = sum(p[1] for p in parts)
bx = fig.add_axes([0.06, 0.215, 0.89, 0.028]); bx.set_xlim(0, tot); bx.set_ylim(0, 1); bx.axis("off")
shades = ["#84b9f3", "#519ced", "#257de0", "#0f4a96"]
x0 = 0
for (name, n), sh in zip(parts, shades):
    bx.add_patch(plt.Rectangle((x0 + 12, 0), n - 24, 1, color=sh, lw=0, zorder=2, joinstyle="round"))
    pct = n / tot * 100
    if n / tot > 0.09:
        bx.text(x0 + 60, 0.5, f"{pct:.0f} %", va="center", ha="left", fontsize=12.5, color="white", weight="semibold", zorder=3)
    x0 += n
# legend beneath, in block order
for i, ((name, n), sh) in enumerate(zip(parts, shades)):
    lx = 0.06 + (i % 2) * 0.45; ly2 = 0.185 - (i // 2) * 0.026
    fig.text(lx, ly2, "■", color=sh, fontsize=14, va="center")
    fig.text(lx + 0.016, ly2, f"{name}  ·  {n:,} cycles", fontsize=12, color=INK, va="center")
fig.text(0.06, 0.125, "The laptop runs at ~5 GHz with 24 cores and 256-bit SIMD. The NPU runs at 10 MHz with one multiplier and spends\n"
                      "72 % of its time doing 6,760 multiply-accumulates one at a time. The projected rows above fix exactly that.",
         fontsize=12.5, color=INK2, va="top", linespacing=1.5)
fig.text(0.06, 0.06, "FPGA: cycle counts from the RTL simulation (npu_top_tb), 100 ns clock. Laptop: best of several runs, same weights.\n"
                      "Not shown: the 115200-baud UART link adds ~73 ms per image.  Source and scripts: github.com/ariatgz/NPU",
         fontsize=10.5, color=INK2, va="top", linespacing=1.6)
fig.savefig(out, dpi=100, facecolor="white")
print("saved", out)
