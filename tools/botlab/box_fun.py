"""よく組んだ山どうしの、試合の面白さと先後だけを手早く測る（箱を育てたあと。box_study.py の deck.npz を使う）。決まりや札の数字を替えて比べるときに使う。
  python box_fun.py --dir=<箱の結果> --eye=<目> --pattern=night_s [--herd=win1:7,win3:5] [--n=8000] [--try='life=30 | hand_second=4 | patch:ns055.cost=6']"""
import argparse, os
import numpy as np
from boxlib import D, OPTS, Box, fair, pick

p = argparse.ArgumentParser()
for k, v in {**OPTS, "n": 8000, "try": "", "decks_from": ""}.items(): p.add_argument("--" + k, type=type(v), default=v)
o = p.parse_args(); X = Box(o); z = np.load(o.decks_from or X.ab("deck.npz")); m, H = z["m"], z["H"]; h = X.deal(o.n, 70_000_000) # (n, 4, 枚数)


def build(h):
    """札の強さの和＋コストの形の点が大きくなるように、強い順の20枚から1枚ずつ入れかえる"""
    s = m[h % 1000]; c = np.minimum(X.cost[h % 1000], 9); on = np.zeros(h.shape, bool); np.put_along_axis(on, np.argsort(-s, 1)[:, :D], True, 1); r = np.arange(len(h)); bar = H.shape[1] - 1
    for _ in range(8):
        n = np.stack([((c == k) & on).sum(1) for k in range(10)], 1); up = np.stack([H[k][np.minimum(n[:, k] + 1, bar)] - H[k][n[:, k]] for k in range(10)], 1); dn = np.stack([H[k][np.maximum(n[:, k] - 1, 0)] - H[k][n[:, k]] for k in range(10)], 1)
        a = np.where(on, -9, s + np.take_along_axis(up, c, 1)); b = np.where(on, -s + np.take_along_axis(dn, c, 1), -9); i, j = a.argmax(1), b.argmax(1); go = (a[r, i] + b[r, j] > 1e-6) & (c[r, i] != c[r, j]); on[r[go], i[go]] = True; on[r[go], j[go]] = False
    return on


four = np.stack([pick(h[:, k], build(h[:, k])) for k in range(4)], 1)
for t in [""] + [x.strip() for x in getattr(o, "try").split("|") if x.strip()]:
    more = dict(patch=t[6:]) if t.startswith("patch:") else {a: int(b) for a, b in (x.split("=") for x in t.split())}
    r, _, sec = X.play(four, 80_000_000, line=True, **more); f = fair(r, X.line); win = r[:, 0] == r[:, 1]
    print(f"{t or 'いまの決まり'}：先攻 {100 * win.mean():.1f}±{98 / len(r) ** 0.5:.1f}　手番 {r[:, 2].mean():.1f}　逆転 {f['comeback']}（そのまま {100 * (r[:, 6] <= 0.2).mean():.1f}）　入れかわり {f['leads']}　早い決着 {f['early']}　競り合い {f['close_call']}　読みのずれ {f['tilt']}　{sec}秒", flush=True)
