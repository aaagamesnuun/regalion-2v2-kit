"""箱（カードプール）を1つ、早指しの大量対戦で測る。先後・札の強さ（同じ希少度の中）・相性・デッキ構築の面白さ・試合の面白さの目安。
  python box_study.py --dir=out/box_night_k --pattern=night_k --eye=out/box_night_k/eye --games=400000 [--patch='nk083.cost=3/rule.coins=1'] [--rules='{"coins":1}']
出す物（--dir の中）：study.json（数）・study.md（読む物）
山の値打ちの見積もり：4人の山と勝敗から、札ごとの効き・コストの形・同じ山の中の2枚の組・相方の山との組 を同時に見積もる（対戦の山は、配られた札からくじで組むので、札が入ること自体は勝ち負けと関係ない）。
組み方くらべ：見積もりに使っていない開封と種で、1つの席だけ組み方を替えて実際に打つ。"""
import argparse, json, math, os, time
import numpy as np, torch
from boxlib import COL, D, OPTS, Box, fair, pick

A = argparse.ArgumentParser()
for k, v in {**OPTS, **dict(games=400000, test=30000, fun=20000, first=6000, slow=0)}.items(): A.add_argument("--" + k, type=type(v), default=v)
o = A.parse_args(); dev = o.dev or ("cuda" if torch.cuda.is_available() else "cpu"); torch.manual_seed(o.seed); torch.set_num_threads(4); t0 = time.time()
say = lambda *a: print(f"[{time.time() - t0:.0f}秒]", *a, flush=True)
X0 = Box(o); P, ab, rng, spec, W, RULES, play, lottery, allowed = X0.P, X0.ab, X0.rng, X0.spec, X0.w, X0.rules, X0.play, X0.lottery, X0.allowed
R = dict(games=o.games, pattern=o.pattern, patch=o.patch, rules=RULES, eye=f"{os.path.basename(os.path.dirname(W))}/{os.path.basename(W)}", date=time.strftime("%Y-%m-%d %H:%M"))
NP = min(60000, max(4000, o.games // 8)); pools = X0.deal(NP, 1_000_000 * o.seed + 1); info, C, M, cost, S30, PAIRS = X0.info, X0.C, X0.M, X0.cost, X0.S30, X0.pairs; base = pools % 1000
R.update(name=info["name"], cards=M, colors=info["colors"], base_rules=info["rules"]); say(info["name"], M, "枚の箱", "1人", S30, "枚から", D, "枚", R["eye"])


# ---------------------------------------------------------------- 山を組む：見積もり（m・H・S・t）の点がいちばん高い20枚を、入れ替えで探す
def climb(h, m, H, S=None, ban=None, lam=0.0, starts=1, grp=None):
    """h: (B, S30) 番号、m: (B, S30) 札ごとの点、H: (帯, 21) その帯の枚数の点、S: (M, M) 組の点、ban: (B, S30) 避けたい札（lam ずつ引く）。戻り値 (選んだ, 点)"""
    grp = torch.tensor(cost if grp is None else grp, device=dev); ok = torch.tensor(allowed(h.cpu().numpy()), device=dev); B, Q = ok.shape[:2]
    h = h.repeat_interleave(Q, 0); m = m.repeat_interleave(Q, 0); ok = ok.reshape(B * Q, S30); valid = ok.sum(1) >= D
    if ban is not None: m = m - lam * ban.repeat_interleave(Q, 0)
    g = grp[h]; K = H.shape[0]; SS = S[h[:, :, None], h[:, None, :]] if S is not None else None; best = None
    for s in range(starts):
        r = torch.where(ok, m + (torch.randn_like(m) * m.std() * 2 if s else 0), -1e9); z = torch.zeros_like(r, dtype=torch.bool).scatter_(1, r.topk(D, 1).indices, True)
        for _ in range(60):
            n = torch.zeros(len(h), K, device=dev).scatter_add_(1, g, z.float()).long(); up = H[torch.arange(K, device=dev)[None], (n + 1).clamp(max=20)] - H[torch.arange(K, device=dev)[None], n]; dn = H[torch.arange(K, device=dev)[None], (n - 1).clamp(min=0)] - H[torch.arange(K, device=dev)[None], n]
            v = m + (SS * z[:, None, :]).sum(2) if SS is not None else m; same = g[:, :, None] == g[:, None, :]
            d = (v + up.gather(1, g))[:, None, :] - (v - dn.gather(1, g))[:, :, None]; d = d - torch.where(same, (up.gather(1, g) + dn.gather(1, g))[:, None, :], 0.0)
            if SS is not None: d = d - SS
            d = torch.where(z[:, :, None] & ~z[:, None, :] & ok[:, None, :], d, -1e9).reshape(len(h), -1); top, ix = d.max(1); go = top > 1e-6
            if not go.any(): break
            i, j = ix // S30, ix % S30; rows = torch.arange(len(h), device=dev)[go]; z[rows, i[go]] = False; z[rows, j[go]] = True
        n = torch.zeros(len(h), K, device=dev).scatter_add_(1, g, z.float()).long(); val = (m * z).sum(1) + H[torch.arange(K, device=dev)[None], n].sum(1) + (0 if SS is None else 0.5 * ((SS * z[:, None, :]).sum(2) * z).sum(1)); val = torch.where(valid, val, -1e9)
        if best is None: best = (z, val)
        else: w = val > best[1]; best = (torch.where(w[:, None], z, best[0]), torch.where(w, val, best[1]))
    z, val = best[0].reshape(B, Q, S30), best[1].reshape(B, Q); k = val.argmax(1); return z[torch.arange(B, device=dev), k], val[torch.arange(B, device=dev), k]


def chunks(f, h, *a, size=2000):
    out = [f(torch.tensor(h[i:i + size], device=dev), *[x[i:i + size] for x in a]) for i in range(0, len(h), size)]; return [torch.cat([q[c] for q in out]).cpu().numpy() for c in range(len(out[0]))]


# ---------------------------------------------------------------- 1. くじで組んだ山で大量に打つ → 山の値打ちの見積もり
N = o.games; who = rng.integers(0, NP * 4, (N, 4)); fp, fb = pools.reshape(-1, S30), base.reshape(-1, S30); dk = np.stack([pick(fp[who[:, k]], lottery(fb[who[:, k]])) for k in range(4)], 1)
res, seen, sec = play(dk, 100_000_000 * o.seed); say(f"くじの山で {N} 戦 {sec:.0f}秒（毎秒 {N / sec:.0f}）")
X = np.zeros((N, 4, M), np.uint8); np.put_along_axis(X, dk % 1000, 1, 2); X = torch.tensor(X); Fo = torch.tensor((dk >= 1000).sum(2), dtype=torch.float32); y = torch.tensor(res[:, 0].copy()); first = torch.tensor(res[:, 1] * 2 - 1); CT = torch.tensor(cost)


# 札の性質：同じ2枚が出会う回数が少ない大きな箱では、札どうしの組を1つずつは見積もれない。札 × 性質（重い・軽い・言葉）の組なら見積もれる
_t = [("・".join(c.get("kw", [])) + "／" + c["text"]).replace("\n", "／") for c in C]; _w = {k for t in _t for k in __import__("re").findall(r"(?:^|／)([^：／。]{2,12})：", t)} | {k for c in C for k in c.get("kw", [])} | {"めくる", "引く", "出す", "を倒", "味方の王に", "回復", "駒すべて", "ダメージ"}
TRAIT = [("重さ", cost.astype(float)), ("軽い", (cost <= 1) * 1.0), ("重い", (cost >= 6) * 1.0), ("駒", np.array([c.get("kind", "m") == "m" for c in C]) * 1.0)] + [(k, np.array([k in t for t in _t]) * 1.0) for k in sorted(_w)] + [("夜:" + n, np.array([c.get("side") == n for c in C]) * 1.0) for n in sorted({c.get("side") or "" for c in C} - {""})]
TRAIT = [(k, x) for k, x in TRAIT if x.std() > 0 and (x > 0).sum() >= 4]; FT = torch.tensor(np.stack([(x - x.mean()) / x.std() for _, x in TRAIT], 1), dtype=torch.float32, device=dev); OFF = 1 - torch.eye(M, device=dev)


class Deck(torch.nn.Module):
    def __init__(s): super().__init__(); z = lambda *a: torch.nn.Parameter(torch.zeros(*a)); s.f, s.fo, s.m, s.H, s.S0, s.T0, s.V, s.U = z(1), z(1), z(M), z(10, 21), z(M, M), z(M, M), z(M, len(TRAIT)), z(M, len(TRAIT))
    @property
    def S(s): a = s.S0 + s.V @ FT.T; return (a + a.T) / 2 * OFF  # 同じ山の組
    @property
    def T(s): a = s.T0 + s.U @ FT.T; return (a + a.T) / 2        # 相方の山との組
    def one(s, x, S): n = torch.stack([x[:, CTd == k].sum(1) for k in range(10)], 1).long().clamp(max=20); return x @ s.m + s.H[torch.arange(10, device=x.device)[None], n].sum(1) + 0.5 * ((x @ S) * x).sum(1)
    def forward(s, x, fo, f): x = x.float(); S, T = s.S, s.T; g = lambda a, b: s.one(x[:, a], S) + s.one(x[:, b], S) + ((x[:, a] @ T) * x[:, b]).sum(1); return s.f * f + s.fo * (fo[:, 0] + fo[:, 1] - fo[:, 2] - fo[:, 3]) + g(0, 1) - g(2, 3)


CTd = CT.to(dev)
def fit(ix, l2, lf, epochs=14, bs=16384):
    net = Deck().to(dev); n = len(ix); opt = torch.optim.Adam(net.parameters(), lr=0.004); total = max(200, epochs * n // bs)
    for i in range(total):
        for g in opt.param_groups: g["lr"] = 0.004 * 0.5 * (1 + math.cos(math.pi * i / total)) + 1e-5
        j = ix[torch.randint(0, n, (bs,))]; loss = torch.nn.functional.binary_cross_entropy_with_logits(net(X[j].to(dev), Fo[j].to(dev), first[j].to(dev)), y[j].to(dev))
        pen = (l2 * ((net.S0 ** 2).sum() + (net.T0 ** 2).sum()) / 2 + lf * ((net.U ** 2).sum() + (net.V ** 2).sum()) + 20 * (net.m ** 2).sum() + 20 * (net.H ** 2).sum() + 200 * ((net.H[:, 2:] - 2 * net.H[:, 1:-1] + net.H[:, :-2]) ** 2).sum()) / n; opt.zero_grad(); (loss + pen).backward(); opt.step()
    return net


@torch.no_grad()
def miss(net, ix): return sum(torch.nn.functional.binary_cross_entropy_with_logits(net(X[j].to(dev), Fo[j].to(dev), first[j].to(dev)), y[j].to(dev), reduction="sum").item() for j in ix.split(32768)) / len(ix)


perm = torch.randperm(N); hold, rest = perm[:N // 10], perm[N // 10:]; tf = {lf: miss(fit(rest, 1e6, lf), hold) for lf in (1e3, 1e4, 1e5, 1e6, 1e8)}; lf = min(tf, key=tf.get); say("性質の効きのしばり", {int(k): round(v, 5) for k, v in tf.items()}, "→", int(lf)); tried = {l2: miss(fit(rest, l2, lf), hold) for l2 in (1e4, 3e4, 1e5, 1e6)}; l2 = min(tried, key=tried.get); say("組の効きのしばり", {int(k): round(v, 5) for k, v in tried.items()}, "→", int(l2))
net = fit(perm, l2, lf); half = [fit(p, l2, lf) for p in (perm[:N // 2], perm[N // 2:])]; q = y.mean().item(); PT = 25.0 / 1  # 五分の勝負での、対数オッズ 1 → 勝率 25 点


def parts(net):
    with torch.no_grad():
        S = net.S.clone(); T = net.T.clone(); av = X.float().mean((0, 1)).to(dev); m = net.m + T @ av; H = net.H.clone(); return m, H, S, T, av


def marg(net):  # 札1枚の効き：平均の札と入れ替えたときの勝率の動き（点）。くじの山での平均
    m, H, S, T, av = parts(net); n = torch.zeros(M, device=dev); x = X[:60000].reshape(-1, M).float().to(dev); cn = torch.stack([x[:, CTd == k].sum(1) for k in range(10)], 1).long().clamp(max=20); up = torch.stack([(H[k, (cn[:, k] + 1).clamp(max=20)] - H[k, cn[:, k]]).mean() for k in range(10)])
    v = m + S @ av + up[CTd]; return (PT * (v - (v * av).sum() / av.sum())).detach().cpu().numpy()


with torch.no_grad(): np.savez(ab("deck.npz"), m=net.m.cpu().numpy(), H=net.H.cpu().numpy(), S=net.S.cpu().numpy(), T=net.T.cpu().numpy(), av=X.float().mean((0, 1)).numpy())  # 二番勝負の測り方（box_two.py）が使う
v = marg(net); v2 = [marg(h) for h in half]; se = float(np.std(v2[0] - v2[1]) / 2); pi = float((seen > 0).mean()); say(f"札の効きの標準誤差 {se:.2f} 点　引く割合 {pi:.2f}")
one = X.sum((0, 1)).numpy(); sn = np.zeros(M); us = np.zeros(M); b = dk % 1000
np.add.at(sn, b[seen > 0], 1); np.add.at(us, b[seen == 2], 1); rar = np.array([c["rarity"] for c in C]); same = np.zeros(M)
for r in set(rar): k = rar == r; same[k] = v[k] - np.average(v[k], weights=np.maximum(1, one[k]))
R["card"] = sorted([dict(id=C[i]["id"], name=C[i]["name"], cost=C[i]["cost"], rarity=rar[i], text="・".join(C[i].get("kw", []) + [x for x in (C[i]["text"],) if x]), deck=round(float(v[i]), 2), same=round(float(same[i]), 2), drawn=round(float(same[i] / pi), 1), used=round(float(us[i] / max(1, sn[i])), 2)) for i in range(M)], key=lambda c: -c["same"]); R["card_se"] = round(se, 2); R["pi"] = round(pi, 3)
R["rarity"] = {r: round(float(np.average(v[rar == r], weights=np.maximum(1, one[rar == r]))), 2) for r in "CURM" if (rar == r).any()}
R["curve"] = {int(k): [round(float(PT * (net.H[k, n] - net.H[k, 0]).item()), 2) for n in range(0, 11)] for k in sorted(set(cost.tolist()))}


def pairs(key):
    a = [PT * getattr(h, key).detach().cpu().numpy() for h in (net, *half)]; e = np.std((a[1] - a[2])[np.triu_indices(M, 1)]) / 2; i, j = np.triu_indices(M, 1); z = a[0][i, j]; good = np.minimum(np.abs(a[1][i, j]), np.abs(a[2][i, j])) * (np.sign(a[1][i, j]) == np.sign(a[2][i, j])); od = np.argsort(-good)[:400]; rel = float(np.corrcoef(a[1][i, j], a[2][i, j])[0, 1])
    f = lambda sg: [dict(a=C[i[k]]["name"], b=C[j[k]]["name"], v=round(float(z[k]), 2)) for k in od if z[k] * sg > 0 and abs(z[k]) > max(0.3, 3 * e)][:12]
    return dict(se=round(float(e), 2), agree=round(rel, 2), sd=round(float(np.sqrt(max(0, np.mean(a[1][i, j] * a[2][i, j])))), 2), good=f(1), bad=f(-1))
def traits(key):  # 札 × 性質：同じ山（V）・相方の山（U）にその性質の札が1枚多いとき、その札の値打ちが何点動くか（半分ずつの見積もりで向きが合う物だけ）
    a = [PT * (getattr(h, key) / 2).detach().cpu().numpy() for h in (net, *half)]; sd = np.array([x.std() for _, x in TRAIT]); b = np.minimum(np.abs(a[1]), np.abs(a[2])) * (np.sign(a[1]) == np.sign(a[2])); od = np.argsort(-b, axis=None)[:24]
    return [dict(card=C[k // len(TRAIT)]["name"], trait=TRAIT[k % len(TRAIT)][0], v=round(float(a[0].flat[k] / sd[k % len(TRAIT)]), 2)) for k in od if b.flat[k] > 0]
R["trait_pair"], R["trait_mate"] = traits("V"), traits("U"); say("性質との相性", R["trait_pair"][:8], "相方と", R["trait_mate"][:8])
R["pair"] = pairs("S"); R["mate"] = pairs("T"); say("相性", {k: R["pair"][k] for k in ("se", "agree", "sd")}, "相方と", {k: R["mate"][k] for k in ("se", "agree", "sd")})

# ---------------------------------------------------------------- 2. 組み方くらべ（新しい開封・新しい種）
NT = o.test; tp = X0.deal(min(20000, NT), 1_000_000 * o.seed + 500_001); tb = tp % 1000; m, H, S, T, av = parts(net); tier = torch.tensor(v / PT, device=dev, dtype=torch.float32); flat = torch.zeros(10, 21, device=dev); rate = np.array([c["rate"] for c in C]); pct = torch.tensor([np.searchsorted(np.sort(rate), r, "left") * 100 / max(1, M - 1) for r in rate], device=dev, dtype=torch.float32)
band = X0.band; shape = lambda w: torch.stack([-w * (torch.arange(21, device=dev, dtype=torch.float32) - x).abs() for x in info["curve"]])
def bests(h, starts=4, **k): return chunks(lambda x, *a: climb(x, m[x], H, S, starts=starts, **({"ban": a[0], **k} if a else k)), h, *([k.pop("ban")] if "ban" in k else []))
ALL = tb.reshape(-1, S30); ZB, VB = bests(ALL); ZB = ZB.reshape(tb.shape); VB = VB.reshape(tb.shape[:2]); h0 = tb[:, 0]
own = {"くじ": lottery(h0), "強い順": chunks(lambda x: climb(x, tier[x], flat), h0)[0], "強い順＋形": chunks(lambda x: climb(x, tier[x], shape(float(tier.std()) * 0.25), grp=band), h0)[0], "いまのボット": chunks(lambda x: climb(x, pct[x], shape(12.0), grp=band), h0)[0], "見積もり": ZB[:, 0]}
idx = np.arange(NT) % len(tp); oth = np.stack([(idx * 7 + 1) % len(tp), (idx * 11 + 2) % len(tp), (idx * 13 + 3) % len(tp)], 1); foe = [pick(tp[oth[:, k], k + 1], ZB[oth[:, k], k + 1]) for k in range(3)]; W4 = {}
for n, z in own.items(): W4[n] = play(np.stack([pick(tp[idx, 0], z[idx]), *foe], 1), 700_000_000 + 10_000_000 * o.seed)[0][:, 0]
def diff(a, b): d = W4[a] - W4[b]; return [round(100 * float(d.mean()), 2), round(196 * float(d.std() / math.sqrt(NT)), 2)]
over = lambda a, b: round(float(D - (own[a] & own[b]).sum(1).mean()), 1); B = "見積もり"
dv = lambda z: PT * chunks(lambda x, zz: (score(x, zz),), h0, torch.tensor(z, device=dev))[0]
def score(h, z): z = z.float(); n = torch.zeros(len(h), 10, device=dev).scatter_add_(1, CTd[h], z).long(); return (m[h] * z).sum(1) + H[torch.arange(10, device=dev)[None], n].sum(1) + 0.5 * ((S[h[:, :, None], h[:, None, :]] * z[:, None, :]).sum(2) * z).sum(1)
vb = dv(own[B]); many = np.stack([dv(lottery(h0)) for _ in range(12)]); far = {}
for lam in (0.02, 0.05, 0.1, 0.2, 0.4, 1.0):
    z = bests(h0, starts=2, ban=torch.tensor(own[B], device=dev).float(), lam=lam)[0]; ds = D - (z & own[B]).sum(1); far[lam] = (float(ds.mean()), float((vb - dv(z)).mean()))
inn = np.zeros(M); cnt = np.zeros(M); np.add.at(cnt, ALL.reshape(-1), 1); np.add.at(inn, ALL.reshape(-1)[ZB.reshape(-1)], 1); rt = inn / np.maximum(1, cnt); w = cnt / cnt.sum()
R["build"] = dict(win={n: round(100 * float(x.mean()), 2) for n, x in W4.items()}, effect=diff(B, "くじ"), hidden=diff(B, "強い順"), hidden_shape=diff(B, "強い順＋形"), bot=diff(B, "いまのボット"), differ={n: over(B, n) for n in own if n != B}, spread=round(float(many.std(0).mean()), 2),
                  other=[[round(a, 1), round(b, 2)] for a, b in sorted(far.values())], always=round(float(w[rt >= 0.95].sum()), 3), never=round(float(w[rt <= 0.05].sum()), 3), depends=round(float(w[(rt > 0.05) & (rt < 0.95)].sum()), 3), core=round(float(w[(rt > 0.2) & (rt < 0.8)].sum()), 3))
for c in R["card"]: i = next(k for k in range(M) if C[k]["id"] == c["id"]); c["in"] = round(float(rt[i]), 2)
say("組み方", R["build"])

# ---------------------------------------------------------------- 3. よく組んだ山どうしの試合の面白さの目安と、先後
NF = o.fun; iF = rng.integers(0, len(tp), (NF, 4)); four = np.stack([pick(tp[iF[:, k], k], ZB[iF[:, k], k]) for k in range(4)], 1); rf, sf, _ = play(four, 900_000_000 + 10_000_000 * o.seed, line=True); mean = {c: round(float(rf[:, i].mean()), 3) for i, c in enumerate(COL)}; ln = rf[:, 2]
R["fun"] = {**mean, "first_win": round(100 * float(np.where(rf[:, 0] == 0.5, 0.5, rf[:, 0] == rf[:, 1]).mean()), 1), "comeback": round(100 * float((rf[:, 6] <= 0.2).mean()), 1), "close_call": round(100 * float((rf[:, 5] >= 0.8).mean()), 1), "early": round(100 * float((rf[:, 5] <= 0.5).mean()), 1), "big": round(100 * float((rf[:, 7] >= 0.4).mean()), 1), "turns_p": [float(np.percentile(ln, p)) for p in (10, 50, 90)]}
R["fun"]["fair"] = fair(rf, X0.line); say("面白さ", R["fun"]); base_r = {k: info["rules"][k] for k in ("coins", "hand_first", "hand_second", "life") if k in info["rules"]}; cases = []
for build in ("preset", "swap"):
    for rl in ({}, dict(coins=0), dict(coins=1), dict(coins=2), dict(coins=1, hand_second=3), dict(coins=2, hand_second=3), dict(coins=1, hand_second=4), dict(coins=1, hand_second=5), dict(coins=0, hand_second=5)): cases.append(dict(pattern=o.pattern, build=build, rules={**RULES, **rl}, a=W))
    if o.slow: cases += [dict(pattern=o.pattern, build=build, rules={**RULES, **rl}, a=a, n=o.slow) for rl in ({}, dict(coins=0), dict(coins=1), dict(coins=1, hand_second=3)) for a in ("old", "yomi")]
fr = P.do(cmd="first", spec=spec, cases=cases, n=o.first, **{"from": 300_000_000})["rows"]; R["first"] = [dict(build=x["build"], rules={k: q for k, q in x["rules"].items()}, by="早指し" if "." in x["a"] else x["a"], n=x["n"], first=x["first"], turns=x["turns"], fat=x["fat"]) for x in fr]; R["base"] = base_r
json.dump(R, open(ab("study.json"), "w", encoding="utf8"), ensure_ascii=False, indent=1); say("終わり")
