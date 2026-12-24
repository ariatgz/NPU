"""
Quantization-aware training of the NPU network, in the hardware's own integer domain.

Forward model (matches NPU_TOP bit for bit except that training uses acc/16 instead of acc>>4):
  pixels 0..255 -> conv 3x3, 4 ch, int8 weights, int16 bias -> /16 -> clip 0..127 (relu + int8 sat)
  -> maxpool 2x2 -> flatten (pixel*4+ch) -> FC 676->10, int8 weights, int32 bias -> argmax
Weights are kept as float latents and rounded with a straight-through estimator.
"""
import gzip, struct, sys, time
import numpy as np
from numpy.lib.stride_tricks import sliding_window_view

def load(dl, kind):
    with gzip.open(f"{dl}/{kind}-images-idx3-ubyte.gz") as f:
        _, n, r, c = struct.unpack(">IIII", f.read(16)); x = np.frombuffer(f.read(n * 784), np.uint8).reshape(n, 28, 28)
    with gzip.open(f"{dl}/{kind}-labels-idx1-ubyte.gz") as f:
        _, n = struct.unpack(">II", f.read(8)); y = np.frombuffer(f.read(n), np.uint8)
    return x, y

def im2col(xb):                       # (N,28,28) -> (N,676,9), patch index r*3+k
    w = sliding_window_view(xb, (3, 3), axis=(1, 2))     # (N,26,26,3,3)
    return w.reshape(xb.shape[0], 676, 9)

def q(w, lo, hi):                     # round + clip (forward value for STE)
    return np.clip(np.round(w), lo, hi)

class Model:
    def __init__(self, rng):
        self.Wc = rng.normal(0, 2.0, (4, 9)); self.bc = np.zeros(4)
        self.Wf = rng.normal(0, 2.0, (10, 676)); self.bf = np.zeros(10)
        self.params = ["Wc", "bc", "Wf", "bf"]
        self.m = {p: np.zeros_like(getattr(self, p)) for p in self.params}
        self.v = {p: np.zeros_like(getattr(self, p)) for p in self.params}
        self.t = 0

    def quant(self):
        return (q(self.Wc, -127, 127), q(self.bc, -32768, 32767), q(self.Wf, -128, 127), q(self.bf, -2**31, 2**31 - 1))

    def forward(self, cols):
        Wc, bc, Wf, bf = self.quant()
        acc = cols @ Wc.T + bc                       # (N,676,4)
        z = acc / 16.0
        a = np.clip(z, 0, 127)
        a4 = a.reshape(-1, 13, 2, 13, 2, 4)
        pooled = a4.max(axis=(2, 4))                 # (N,13,13,4)
        feat = pooled.reshape(-1, 676)
        scores = feat @ Wf.T + bf
        cache = (cols, z, a4, pooled, feat, Wf)
        return scores, cache

    def backward(self, dscores, cache):
        cols, z, a4, pooled, feat, Wf = cache
        g = {}
        g["Wf"] = dscores.T @ feat
        g["bf"] = dscores.sum(0)
        dfeat = dscores @ Wf                          # (N,676)
        dpool = dfeat.reshape(-1, 13, 1, 13, 1, 4)
        mask = (a4 == pooled.reshape(-1, 13, 1, 13, 1, 4))
        da = (mask * dpool).reshape(-1, 676, 4)
        dz = da * ((z > 0) & (z < 127))
        dacc = dz / 16.0
        g["Wc"] = np.einsum("npc,npk->ck", dacc, cols)
        g["bc"] = dacc.sum(axis=(0, 1))
        return g

    def adam(self, g, lr, b1=0.9, b2=0.999, eps=1e-8):
        self.t += 1
        for p in self.params:
            self.m[p] = b1 * self.m[p] + (1 - b1) * g[p]
            self.v[p] = b2 * self.v[p] + (1 - b2) * g[p] ** 2
            mh = self.m[p] / (1 - b1 ** self.t); vh = self.v[p] / (1 - b2 ** self.t)
            setattr(self, p, getattr(self, p) - lr[p] * mh / (np.sqrt(vh) + eps))

def accuracy(model, x, y, bs=1000):
    ok = 0
    for i in range(0, len(x), bs):
        s, _ = model.forward(im2col(x[i:i + bs].astype(np.float64)))
        ok += (s.argmax(1) == y[i:i + bs]).sum()
    return ok / len(x)

def main():
    dl, out, epochs, seed = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
    T = float(sys.argv[5]) if len(sys.argv) > 5 else 2048.0
    xtr, ytr = load(dl, "train"); xte, yte = load(dl, "t10k")
    rng = np.random.default_rng(seed); model = Model(rng)
    lr = {"Wc": 0.03, "bc": 0.3, "Wf": 0.03, "bf": 3.0}
    bs = 128; n = len(xtr)
    for ep in range(epochs):
        perm = rng.permutation(n); t0 = time.time(); tot = 0.0
        if ep == epochs - 1:
            lr = {k: v * 0.3 for k, v in lr.items()}
        for i in range(0, n, bs):
            idx = perm[i:i + bs]
            cols = im2col(xtr[idx].astype(np.float64)); yb = ytr[idx]
            scores, cache = model.forward(cols)
            logits = scores / T
            logits -= logits.max(1, keepdims=True)
            p = np.exp(logits); p /= p.sum(1, keepdims=True)
            tot += -np.log(p[np.arange(len(yb)), yb] + 1e-12).sum()
            p[np.arange(len(yb)), yb] -= 1
            dscores = p / (len(yb) * T)
            g = model.backward(dscores, cache)
            model.adam(g, lr)
        Wc, bc, Wf, bf = model.quant()
        sat = 0.0
        print(f"epoch {ep+1}: loss {tot/n:.3f}  test acc (float-sim) {100*accuracy(model, xte, yte):.2f}%  "
              f"|Wc|max {np.abs(Wc).max():.0f} |Wf|max {np.abs(Wf).max():.0f}  {time.time()-t0:.0f}s", flush=True)
    Wc, bc, Wf, bf = model.quant()
    np.savez(out, Wc=Wc.astype(np.int64), bc=bc.astype(np.int64), Wf=Wf.astype(np.int64), bf=bf.astype(np.int64))
    print("saved", out)

if __name__ == "__main__":
    main()
