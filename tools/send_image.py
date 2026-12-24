#!/usr/bin/env python3
"""
send_image.py - talk to the NPU over its UART.

  python tools/send_image.py COM5 NPU.srcs/sources_1/mem/input_img.hex
  python tools/send_image.py COM5 my_digit.png --invert
  python tools/send_image.py COM5 --listen          # wait for a button-started run

Image sources (784 pixels, 28x28, row-major, 0 = black .. 255 = white, MNIST style):
  .hex   one 2-digit hex byte per line (same format as input_img.hex)
  .bin   784 raw bytes
  other  any image Pillow can open; converted to 8-bit grey and resized to 28x28
         (--invert for a dark digit on a light background)

Reply from the board (42 bytes): 'R', digit, then 10 little-endian int32 scores.
Needs:  pip install pyserial      (and pillow for png/jpg input)
"""
import argparse
import struct
import sys
import time

FRAME_LEN = 42
IMG_LEN = 784


def load_image(path, invert=False):
    if path.lower().endswith(".hex"):
        with open(path) as fh:
            vals = [int(tok, 16) for line in fh for tok in line.split() if not tok.startswith("//")]
        data = bytes(vals)
    elif path.lower().endswith(".bin"):
        with open(path, "rb") as fh:
            data = fh.read()
    else:
        try:
            from PIL import Image
        except ImportError:
            sys.exit("Pillow is needed for image files: pip install pillow")
        img = Image.open(path).convert("L").resize((28, 28), Image.LANCZOS)
        data = img.tobytes()
    if invert:
        data = bytes(255 - b for b in data)
    if len(data) != IMG_LEN:
        sys.exit(f"image must be {IMG_LEN} bytes, got {len(data)}")
    return data


def show_image(data):
    ramp = " .:-=+*#%@"
    for r in range(28):
        row = data[r * 28:(r + 1) * 28]
        print("".join(ramp[min(9, p * 10 // 256)] * 2 for p in row))


def read_frame(ser, timeout_s):
    deadline = time.time() + timeout_s
    buf = b""
    while len(buf) < FRAME_LEN and time.time() < deadline:
        buf += ser.read(FRAME_LEN - len(buf))
    return buf


def print_frame(frame):
    if len(frame) < FRAME_LEN:
        print(f"no reply ({len(frame)} of {FRAME_LEN} bytes received)")
        return False
    if frame[0] != 0x52:
        print(f"bad frame header 0x{frame[0]:02x}, expected 'R'")
        return False
    digit = frame[1]
    scores = struct.unpack("<10i", frame[2:42])
    print(f"predicted digit: {digit}")
    for c, s in enumerate(scores):
        mark = "  <--" if c == digit else ""
        print(f"  class {c}: {s:8d}{mark}")
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("port", help="serial port, e.g. COM5 or /dev/ttyUSB0")
    ap.add_argument("image", nargs="?", help=".hex / .bin / png / jpg")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--invert", action="store_true", help="invert pixels (dark digit on light background)")
    ap.add_argument("--listen", action="store_true", help="only wait for a reply (press the start button)")
    ap.add_argument("--timeout", type=float, default=3.0, help="seconds to wait for the reply")
    ap.add_argument("--show", action="store_true", help="print the image as ASCII before sending")
    args = ap.parse_args()

    try:
        import serial
    except ImportError:
        sys.exit("pyserial is needed: pip install pyserial")

    with serial.Serial(args.port, args.baud, timeout=0.2) as ser:
        ser.reset_input_buffer()
        if args.listen:
            print("waiting for a result frame (press the start button) ...")
            frame = read_frame(ser, args.timeout if args.timeout > 3 else 60)
            sys.exit(0 if print_frame(frame) else 1)

        if not args.image:
            ap.error("an image file is required unless --listen is given")
        data = load_image(args.image, args.invert)
        if args.show:
            show_image(data)
        t0 = time.time()
        ser.write(data)
        ser.flush()
        frame = read_frame(ser, args.timeout)
        dt = (time.time() - t0) * 1000
        ok = print_frame(frame)
        if ok:
            print(f"round trip {dt:.0f} ms")
        sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
