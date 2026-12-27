"""learn.mjs --dump で出した局面から、線形＋小さな網の値打ちを覚える（torch。GPU があれば使う）。
  python net.py --data=out/d1,out/d2 --patterns=night_k,v040 --hidden=0,32,64 --out=out/n1.json
出す物：{pattern: {s: {特徴: 重み, …}, e: …}}。網があれば特徴ごとに [線形, h1, h2, …]、最後の段は "_b"（ずれ）と "_o"（出口の重み）。
data を , で並べると、前の物で下ごしらえして、最後の物で仕上げる（当たり具合も最後の物の試合で測る）。
hidden を複数書くと、覚えていない試合（2割）での対数損失を並べ、いちばん良いものを書き出す。"""
import argparse, json
import numpy as np, torch
import torch.nn.functional as F
a = argparse.ArgumentParser()
for k, v in dict(data="", patterns="night_k,v040", hidden="0,32", out="", epochs=12, lr=0.003, wd=1e-4, seed=1, tune=0.3).items(): a.add_argument("--" + k, type=type(v), default=v)
o = a.parse_args(); dev = "cuda" if torch.cuda.is_available() else "cpu"

def names_of(f): return json.load(open(f + ".json", encoding="utf8"))

def load(f, names):
    to = np.array([names.index(n) for n in names_of(f)], np.int64)
    at = np.fromfile(f + ".at", np.uint32).astype(np.int64); k = to[np.fromfile(f + ".k", np.uint16)]
    v = np.fromfile(f + ".v", np.float32); n = len(at) - 1
    x = torch.zeros((n, len(names)), dtype=torch.float32)
    x[torch.from_numpy(np.repeat(np.arange(n), np.diff(at))), torch.from_numpy(k)] = torch.from_numpy(v)
    return x.to(dev), torch.from_numpy(np.fromfile(f + ".y", np.uint8)).float().to(dev), torch.from_numpy(np.fromfile(f + ".val", np.uint8)).bool().to(dev)

class Net(torch.nn.Module):
    def __init__(s, n, h):
        super().__init__(); s.h = h; s.lin = torch.nn.Parameter(torch.zeros(n))
        if h: s.a = torch.nn.Parameter(torch.randn(n, h) * 0.05); s.b = torch.nn.Parameter(torch.zeros(h)); s.o = torch.nn.Parameter(torch.randn(h) * 0.1)
    def forward(s, x):
        y = x @ s.lin
        return y + torch.relu(x @ s.a + s.b) @ s.o if s.h else y

def fit(sets, h, use_all=False):
    torch.manual_seed(o.seed); m = Net(sets[0][0].shape[1], h).to(dev)
    for i, (x, y, val) in enumerate(sets): train(m, x, y, val, use_all, o.lr if i == 0 else o.lr * o.tune)
    return m

def train(m, x, y, val, use_all, lr):
    rows = torch.arange(len(y), device=dev) if use_all else torch.nonzero(~val)[:, 0]
    B = 2048; steps = o.epochs * (len(rows) // B + 1)
    op = torch.optim.AdamW(m.parameters(), lr=lr, weight_decay=o.wd * 100); sch = torch.optim.lr_scheduler.OneCycleLR(op, lr * 2, total_steps=steps + 1)
    for _ in range(o.epochs):
        for r in rows[torch.randperm(len(rows), device=dev)].split(B):
            op.zero_grad(); F.binary_cross_entropy_with_logits(m(x[r]), y[r]).backward(); op.step(); sch.step()

def loss(m, x, y):
    with torch.no_grad(): z = torch.cat([m(c) for c in x.split(65536)]); return F.binary_cross_entropy_with_logits(z, y).item(), ((z > 0) == (y > 0.5)).float().mean().item()

out = {}
for p in o.patterns.split(","):
    out[p] = {}
    for t in "se":
        fs = [f"{d}_{p}_{t}" for d in o.data.split(",")]; names = list(dict.fromkeys(n for f in fs for n in names_of(f))); sets = [load(f, names) for f in fs]; x, y, val = sets[-1]; best = None
        for h in map(int, o.hidden.split(",")):
            m = fit(sets, h); l, hit = loss(m, x[val], y[val]); print(f"{p} {t} 網{h}\t覚えた試合 {loss(m, x[~val], y[~val])[0]:.4f}\tほかの試合 {l:.4f} 的中 {100*hit:.1f}%", flush=True)
            if best is None or l < best[0]: best = (l, h)
        m = fit(sets, best[1], True); r = lambda q: [round(float(z), 4) for z in q]
        w = {n: (r([m.lin[i], *m.a[i]]) if best[1] else round(float(m.lin[i]), 5)) for i, n in enumerate(names)}
        if best[1]: w["_b"] = r(m.b); w["_o"] = r(m.o)
        out[p][t] = w; print(f"{p} {t} → 網{best[1]}", flush=True)
        del sets, x, y, val, m
if o.out: json.dump(out, open(o.out, "w", encoding="utf8"), ensure_ascii=False)
