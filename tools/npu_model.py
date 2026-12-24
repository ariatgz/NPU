"""Bit-exact software model of the NPU RTL (conv1 -> relu -> maxpool -> flatten -> fc -> argmax)."""
import sys

def rd_hex(path, bits):
    vals = []
    for line in open(path):
        tok = line.split('//')[0].strip()
        if not tok:
            continue
        v = int(tok, 16)
        if v >= 1 << (bits - 1):
            v -= 1 << bits
        vals.append(v)
    return vals

def to_i8_from_16(v):   # sys_array uses weights[..][7:0] as signed
    v &= 0xFF
    return v - 256 if v >= 128 else v

def sat8(v):
    return 127 if v > 127 else -128 if v < -128 else v

class NPUModel:
    def __init__(self, memdir):
        self.cw = [to_i8_from_16(x) for x in rd_hex(f"{memdir}/conv1_weights.hex", 16)]   # 36
        self.cb = rd_hex(f"{memdir}/conv1_bias.hex", 16)                                   # 4, sign-extended 16b
        self.fw = rd_hex(f"{memdir}/fc_weights.hex", 8)                                    # 6760
        self.fb = rd_hex(f"{memdir}/fc_bias.hex", 32)                                      # 10
        assert len(self.cw) == 36 and len(self.cb) == 4 and len(self.fw) == 6760 and len(self.fb) == 10

    def run(self, img):
        """img: 784 ints 0..255 row-major. Returns dict with every intermediate the TB checks."""
        assert len(img) == 784
        conv = []            # [(i*26+j)*4 + ch] int8 (sign-extended later)
        for i in range(26):
            for j in range(26):
                for ch in range(4):
                    acc = self.cb[ch]
                    for r in range(3):
                        for k in range(3):
                            acc += img[(i + r) * 28 + (j + k)] * self.cw[ch * 9 + r * 3 + k]
                    conv.append(sat8(acc >> 4))          # >>> 4 then saturate
        relu = [v if v > 0 else 0 for v in conv]
        pool = []            # [(pi*13+pj)*4 + ch]
        for pi in range(13):
            for pj in range(13):
                for ch in range(4):
                    a = [relu[((2 * pi + dr) * 26 + (2 * pj + dc)) * 4 + ch] for dr in (0, 1) for dc in (0, 1)]
                    pool.append(max(a))
        feat = pool          # flatten order pixel*4 + ch == pool order; values 0..127
        scores = []
        for c in range(10):
            acc = self.fb[c]
            base = c * 676
            for f in range(676):
                acc += feat[f] * self.fw[base + f]
            scores.append(acc)
        best, idx = -(1 << 31), 0
        for c, s in enumerate(scores):
            if s > best:
                best, idx = s, c
        return {"conv": conv, "pool": pool, "feat": feat, "scores": scores, "argmax": idx}

def write_hex(path, vals, width_hex):
    with open(path, "w", newline="\n") as fh:
        for v in vals:
            fh.write(f"{v & ((1 << (4 * width_hex)) - 1):0{width_hex}x}\n")

if __name__ == "__main__":
    # self-check against the golden files
    root = sys.argv[1]
    m = NPUModel(f"{root}/NPU.srcs/sources_1/mem")
    img = [v & 0xFF for v in rd_hex(f"{root}/NPU.srcs/sources_1/mem/input_img.hex", 8)]
    out = m.run(img)
    g = f"{root}/NPU.srcs/sim_1/mem"
    gold_conv = rd_hex(f"{g}/conv1_out.hex", 16)
    gold_pool = rd_hex(f"{g}/conv1_pool_out.hex", 16)
    gold_fcin = rd_hex(f"{g}/fc_input.hex", 8)
    gold_sc = rd_hex(f"{g}/fc_scores.hex", 32)
    gold_arg = rd_hex(f"{g}/fc_argmax.hex", 4)[0]
    print("conv1_out      match:", out["conv"] == gold_conv, f"({sum(a != b for a, b in zip(out['conv'], gold_conv))} diffs)")
    print("conv1_pool_out match:", out["pool"] == gold_pool)
    print("fc_input       match:", out["feat"] == gold_fcin)
    print("fc_scores      match:", out["scores"] == gold_sc, out["scores"])
    print("argmax         match:", out["argmax"] == gold_arg, out["argmax"])
