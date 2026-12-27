"""二番勝負（1人30枚→20枚。左どなり＝1戦目の相方で2戦目の敵、右どなり＝2戦目の相方）の構築の面白さを測る。box_study.py のあとに回す（deck.npz を使う）。
  python box_two.py --dir=out/night_s --eye=out/night_s/eye --pattern=night_s
出す物（two.json）
  相方しだい：相方の山を左から右へ替えると、良い20枚が何枚入れかわるか。左向けの山を右の相方と使うと何点損か（実際に打つ）
  組み直しの値打ち：1つの山で2戦するのと、1戦ごとに組み直すのとの差（1戦あたり・点）
  両方が得する交換：となりどうしで、使わない札を1枚ずつ替えて、2人とも得をする組の数。1つも無い席の割合
  札ごと：相方の山しだいで、値打ちがどれだけ動くか"""
import argparse, json, math, numpy as np, torch
from boxlib import D, OPTS, Box, pick

A = argparse.ArgumentParser()
for k, v in {**OPTS, "test": 20000}.items(): A.add_argument("--" + k, type=type(v), default=v)
o = A.parse_args(); dev = o.dev or ("cuda" if torch.cuda.is_available() else "cpu"); X = Box(o); torch.manual_seed(o.seed)
n = o.test; pools = X.deal(n, 7_000_000 * o.seed + 3); base = (pools % 1000).astype(np.int64); M, S30, C = X.M, X.S30, X.C
z = np.load(X.ab("deck.npz")); tt = lambda a: torch.tensor(a, device=dev, dtype=torch.float32); m0, H, S, T, av = (tt(z[k]) for k in ("m", "H", "S", "T", "av")); cost = torch.tensor(X.cost, device=dev); PT = 25.0; K = torch.arange(10, device=dev)
cnt = lambda h, s: torch.zeros(len(h), 10, device=dev).scatter_add_(1, cost[h], s.float()).long()


def climb(h, m):
    """h (B,30) の中から、札ごとの点 m (B,30) と形・組の点がいちばん高い 20 枚"""
    g = cost[h]; SS = S[h[:, :, None], h[:, None, :]]; best = None
    for s in range(3):
        r = m + (torch.randn_like(m) * m.std() * 2 if s else 0); s_ = torch.zeros_like(r, dtype=torch.bool).scatter_(1, r.topk(D, 1).indices, True)
        for _ in range(60):
            c = cnt(h, s_); up = H[K[None], (c + 1).clamp(max=20)] - H[K[None], c]; dn = H[K[None], c] - H[K[None], (c - 1).clamp(min=0)]; v = m + (SS * s_[:, None, :]).sum(2); same = g[:, :, None] == g[:, None, :]
            d = (v + up.gather(1, g))[:, None, :] - (v - 0 + dn.gather(1, g))[:, :, None] - SS + torch.where(same, (dn.gather(1, g) - up.gather(1, g))[:, None, :], 0.0)
            d = torch.where(s_[:, :, None] & ~s_[:, None, :], d, -1e9).reshape(len(h), -1); top, ix = d.max(1); go = top > 1e-6
            if not go.any(): break
            i, j = ix // S30, ix % S30; q = torch.arange(len(h), device=dev)[go]; s_[q, i[go]] = False; s_[q, j[go]] = True
        val = score(h, m, s_)
        if best is None: best = (s_, val)
        else: w = val > best[1]; best = (torch.where(w[:, None], s_, best[0]), torch.where(w, val, best[1]))
    return best


def score(h, m, s): c = cnt(h, s); f = s.float(); return (m * f).sum(1) + H[K[None], c].sum(1) + 0.5 * ((S[h[:, :, None], h[:, None, :]] * f[:, None, :]).sum(2) * f).sum(1)
def bag(h, s): return torch.zeros(len(h), M, device=dev).scatter_add_(1, h, s.float())
def gains(h, s):
    """いまの山に、箱のどの札でも1枚入れて、いちばん要らない1枚を外したときの得（B, M）"""
    x = bag(h, s); c = cnt(h, s); up = H[K[None], (c + 1).clamp(max=20)] - H[K[None], c]; dn = H[K[None], c] - H[K[None], (c - 1).clamp(min=0)]; m = m0 + T @ av; v = m[None] + x @ S; vin = v + up[:, cost]
    dk = h[s].reshape(len(h), D); vout = v.gather(1, dk) + dn[torch.arange(len(h), device=dev)[:, None], cost[dk]]; same = cost[dk][:, :, None] == cost[None, None, :]; adj = torch.where(same, (dn - up)[torch.arange(len(h), device=dev)[:, None], cost[dk]][:, :, None], 0.0)
    return (vin[:, None, :] - vout[:, :, None] - S[dk] + adj).amax(1)


acc = {k: [] for k in ("swap", "solo", "tune", "mis", "deal", "none", "bestdeal")}; dl, dr, dm = [], [], []; W = []
with torch.no_grad():
    for a in range(0, n, 1000):
        h = torch.tensor(base[a:a + 1000], device=dev); B = len(h); flat = m0 + T @ av; solo = [climb(h[:, k], flat[h[:, k]])[0] for k in range(4)]; x = [bag(h[:, k], solo[k]) for k in range(4)]
        # 席 0 から見て、左＝1、右＝3
        ml, mr = m0[None] + x[1] @ T, m0[None] + x[3] @ T; hp = h[:, 0]; gl, gr = ml.gather(1, hp), mr.gather(1, hp); zl, vl = climb(hp, gl); zr, vr = climb(hp, gr); zz, _ = climb(hp, (gl + gr) / 2)
        acc["swap"].append(D - (zl & zr).sum(1).float()); acc["tune"].append(PT * ((vl - score(hp, gl, zz)) + (vr - score(hp, gr, zz))) / 2); acc["mis"].append(PT * ((vl - score(hp, gl, zr)) + (vr - score(hp, gr, zl))) / 2)
        dl.append(zl.cpu().numpy()); dr.append(zr.cpu().numpy()); W.append([s.cpu().numpy() for s in solo])
        gp = gains(hp, solo[0]) * PT
        for nb in (1, 3):
            gn = gains(h[:, nb], solo[nb]) * PT; mine = gn.gather(1, hp).masked_fill(solo[0], -9); his = gp.gather(1, h[:, nb]).masked_fill(solo[nb], -9); both = torch.minimum(mine[:, :, None], his[:, None, :]).reshape(B, -1)
            acc["deal"].append((both > 0.3).float().sum(1)); acc["none"].append((both.amax(1) <= 0.3).float()); acc["bestdeal"].append(both.amax(1).clamp(min=0))
    sd = PT * ((torch.cat([bag(torch.tensor(base[a:a + 1000, 1], device=dev), torch.tensor(W[a // 1000][1], device=dev)) for a in range(0, min(n, 8000), 1000)]) @ T).std(0)).cpu().numpy()
dl, dr = np.concatenate(dl), np.concatenate(dr); so = [np.concatenate([w[k] for w in W]) for k in range(4)]; d = lambda k, s: pick(pools[:, k], s); f = lambda k: float(torch.cat(acc[k]).mean())
# 実際に打つ：左の相方と組む1戦目を、左向けの山と右向けの山で（同じ種）
play = lambda s: X.play(np.stack([d(0, s), d(1, so[1]), d(2, so[2]), d(3, so[3])], 1), 810_000_000 + 10_000_000 * o.seed)[0][:, 0]; q = play(dl) - play(dr)
R = dict(pattern=o.pattern, n=n, swap=round(f("swap"), 2), tune=round(f("tune"), 2), mis=round(f("mis"), 2), mis_played=[round(100 * float(q.mean()), 2), round(196 * float(q.std() / math.sqrt(n)), 2)], deals=round(f("deal"), 1), none=round(f("none"), 3), best_deal=round(f("bestdeal"), 2),
         cards=[dict(id=C[i]["id"], name=C[i]["name"], rarity=C[i]["rarity"], sd=round(float(sd[i]), 2)) for i in np.argsort(-sd)])
# 席ごとの夜（SIDES）があれば、夜の組ごとの勝率（よく組んだ山どうし・1戦目）
SD = np.array([c.get("side") or "" for c in C]); names = [str(x) for x in sorted(set(SD) - {""})]
if names:
    s4 = np.array([[(SD[base[:, k, :15]] == nm).sum(1) for nm in names] for k in range(4)]).argmax(1).T; w = X.play(np.stack([d(k, so[k]) for k in range(4)], 1), 830_000_000 + 10_000_000 * o.seed)[0][:, 0]; cell = {}
    for t, (a, b) in enumerate(((0, 1), (2, 3))):
        for i in range(n): cell.setdefault("＋".join(sorted((names[s4[i, a]], names[s4[i, b]]))), []).append(w[i] if t == 0 else 1 - w[i])
    R["nights"] = {k: [round(100 * float(np.mean(v)), 1), len(v)] for k, v in sorted(cell.items(), key=lambda z: -np.mean(z[1]))}; R["night_in"] = {nm: [round(float(np.mean([(SD[base[s4[:, k] == j, k]][so[k][s4[:, k] == j]] == nm).mean() * D for k in range(4)])), 1) for j in range(len(names))] for nm in names}; print("夜の組の勝率", R["nights"], "山の中の夜", R["night_in"])
json.dump(R, open(X.ab("two.json"), "w", encoding="utf8"), ensure_ascii=False, indent=1)
print(f"相方を替えると {R['swap']} 枚入れかわる　組み直しの値打ち {R['tune']} 点/戦　向きちがいの損 見積もり {R['mis']}・実際 {R['mis_played']}　両方得する交換 {R['deals']} 組（無い {R['none']:.0%}・いちばん良い交換 {R['best_deal']} 点）")
print("相方しだいの札", " ".join(f"{c['name']}{c['sd']}" for c in R["cards"][:16])); print("終わり")
