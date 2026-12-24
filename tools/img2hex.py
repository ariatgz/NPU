#!/usr/bin/env python3
"""
img2hex.py - turn a picture of a single handwritten digit into the 784-byte .hex the NPU reads.

  python tools/img2hex.py photo.jpg                       # writes photo.hex, prints a preview
  python tools/img2hex.py photo.jpg --predict             # also runs the bit-exact model: what the FPGA will say
  python tools/img2hex.py a.png b.png c.jpg --outdir out  # batch
  python tools/img2hex.py photo.jpg --preview photo28.png # save the 28x28 result, enlarged, as PNG

The network was trained on MNIST, so the picture is normalised the MNIST way:
  grey-scale -> auto polarity -> local paper estimate removes lighting gradients ->
  darkest marks = ink, largest blob kept -> crop -> strokes thickened to MNIST-like width ->
  scaled to fit 20x20 -> placed on a 28x28 canvas with the centre of mass at the centre.
Works with a phone photo of a digit on paper, a paint/whiteboard drawing, or a screenshot.
One digit per picture.

Needs: pip install pillow numpy
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image, ImageFilter, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))


def _ink_image(img, invert=None, max_side=512):
    """Photo -> float32 ink map (0 = paper, 255 = darkest ink), lighting gradient removed."""
    g = ImageOps.exif_transpose(img).convert("L")
    if max(g.size) > max_side:                                   # speed + noise
        f = max_side / max(g.size)
        g = g.resize((max(1, round(g.width * f)), max(1, round(g.height * f))), Image.LANCZOS)
    a = np.asarray(g, dtype=np.float32)
    # polarity: most of a paper photo is paper (light); most of an MNIST-style picture is black.
    if invert is None:
        invert = float(np.median(a)) < 128.0                     # bright digit on dark -> flip to dark-on-light
    if invert:
        a = 255.0 - a
    # local paper estimate: shrink, dilate (ink vanishes, paper stays), blur, enlarge
    small = Image.fromarray(a.astype(np.uint8)).resize((32, 32), Image.BOX)
    small = small.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1))
    bg = np.asarray(small.resize(g.size, Image.BILINEAR), dtype=np.float32)
    ink = np.clip(bg - a, 0, 255) / np.maximum(bg, 1.0) * 255.0   # relative darkness vs local paper
    return ink


def _largest_blob(mask):
    """Keep only the largest 8-connected component of a boolean mask (flood fill, no scipy)."""
    h, w = mask.shape
    seen = np.zeros_like(mask, dtype=bool)
    best, best_size = None, 0
    ys, xs = np.nonzero(mask)
    for sy, sx in zip(ys, xs):
        if seen[sy, sx]:
            continue
        stack = [(sy, sx)]; seen[sy, sx] = True; comp = []
        while stack:
            y, x = stack.pop(); comp.append((y, x))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True; stack.append((ny, nx))
        if len(comp) > best_size:
            best, best_size = comp, len(comp)
    out = np.zeros_like(mask)
    cy, cx = zip(*best)
    out[list(cy), list(cx)] = True
    return out


def mnistify(img, invert=None, ink_threshold=77, target_stroke=2.5):
    """Return a (28, 28) uint8 array in MNIST style. invert: None = auto, True/False = force."""
    a = _ink_image(img, invert)
    # contrast: the darkest few dozen pixels define full ink. A small pen digit is well
    # under 1% of a photo, so a percentile that low would only measure paper noise.
    k_top = max(30, int(a.size * 0.0002))
    top = float(np.partition(a.reshape(-1), -k_top)[-k_top])
    if top <= 0:
        raise ValueError("picture is blank after background removal")
    a = np.clip(a * (255.0 / top), 0, 255)

    # ink mask = clearly darker than paper, then keep the largest connected blob
    # (drops dust, JPEG noise, shadows and stray marks)
    mask = a > ink_threshold
    if mask.sum() < 4:
        raise ValueError("no digit found (try --threshold lower, or --invert / --no-invert)")
    mask = _largest_blob(mask)
    ys, xs = np.where(mask)
    crop = a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    crop = np.where(mask[ys.min():ys.max() + 1, xs.min():xs.max() + 1], crop, 0.0)
    h, w = crop.shape
    scale = 20.0 / max(h, w)

    # stroke width: estimate (area / half perimeter) and thicken thin pen strokes
    if target_stroke > 0:
        m = (crop > ink_threshold).astype(np.uint8) * 255
        eroded = np.asarray(Image.fromarray(m).filter(ImageFilter.MinFilter(3))) > 0
        perim = np.logical_xor(m > 0, eroded).sum()
        if perim > 0:
            stroke_now = (m > 0).sum() / (perim / 2.0)
            k = int(round(target_stroke / scale - stroke_now))
            if k >= 1:
                k = k + 1 if k % 2 == 0 else k                       # MaxFilter needs an odd size
                crop = np.asarray(Image.fromarray(crop.astype(np.uint8)).filter(ImageFilter.MaxFilter(k)),
                                  dtype=np.float32)

    # scale the digit to fit 20x20, keeping the aspect ratio
    nh, nw = max(1, int(round(h * scale))), max(1, int(round(w * scale)))
    small = np.asarray(Image.fromarray(crop.astype(np.uint8)).resize((nw, nh), Image.LANCZOS), dtype=np.float32)
    small = np.clip(small, 0, 255)
    if small.max() > 0:
        small *= 255.0 / small.max()

    # centre of mass to the middle of a 28x28 canvas
    tot = small.sum()
    cy = (small.sum(1) * np.arange(nh)).sum() / tot
    cx = (small.sum(0) * np.arange(nw)).sum() / tot
    oy = min(max(int(round(14 - cy)), 0), 28 - nh)
    ox = min(max(int(round(14 - cx)), 0), 28 - nw)
    canvas = np.zeros((28, 28), np.float32)
    canvas[oy:oy + nh, ox:ox + nw] = small
    return canvas.astype(np.uint8)


def to_hex_lines(a28):
    return [f"{int(v):02x}" for v in a28.reshape(-1)]


def ascii_art(a28):
    ramp = " .:-=+*#%@"
    return "\n".join("".join(ramp[min(9, int(v) * 10 // 256)] * 2 for v in row) for row in a28)


def predict(a28):
    sys.path.insert(0, HERE)
    from npu_model import NPUModel
    memdir = os.path.join(os.path.dirname(HERE), "NPU.srcs", "sources_1", "mem")
    out = NPUModel(memdir).run([int(v) for v in a28.reshape(-1)])
    return out["argmax"], out["scores"]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("images", nargs="+", help="jpg / png / bmp / ... one digit each")
    ap.add_argument("--outdir", help="where to put the .hex files (default: next to each image)")
    ap.add_argument("--invert", dest="invert", action="store_true", default=None, help="force inversion")
    ap.add_argument("--no-invert", dest="invert", action="store_false", help="forbid inversion")
    ap.add_argument("--threshold", type=int, default=77, help="ink threshold 0..255 relative to the darkest ink (default 77 = 30%%)")
    ap.add_argument("--stroke", type=float, default=2.5, help="target stroke width in 28x28 pixels, 0 = off (default 2.5)")
    ap.add_argument("--preview", help="save the 28x28 result as an enlarged PNG (single image only)")
    ap.add_argument("--predict", action="store_true", help="run the bit-exact model with the repo's weights")
    ap.add_argument("--quiet", action="store_true", help="no ASCII preview")
    args = ap.parse_args()

    for path in args.images:
        a28 = mnistify(Image.open(path), invert=args.invert, ink_threshold=args.threshold, target_stroke=args.stroke)
        stem = os.path.splitext(os.path.basename(path))[0]
        outdir = args.outdir or os.path.dirname(os.path.abspath(path))
        os.makedirs(outdir, exist_ok=True)
        hex_path = os.path.join(outdir, stem + ".hex")
        with open(hex_path, "w", newline="\n") as fh:
            fh.write("\n".join(to_hex_lines(a28)) + "\n")
        print(f"{path} -> {hex_path}")
        if not args.quiet:
            print(ascii_art(a28))
        if args.preview:
            Image.fromarray(a28).resize((280, 280), Image.NEAREST).save(args.preview)
            print(f"preview saved to {args.preview}")
        if args.predict:
            d, sc = predict(a28)
            print(f"model prediction: {d}   scores: {sc}")


if __name__ == "__main__":
    main()
