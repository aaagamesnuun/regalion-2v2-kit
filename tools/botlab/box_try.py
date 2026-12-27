"""札の直し方をためす：札ごとに、数字の小さな変更を片端から当てて、同じ種・同じ山で打ち直し、強さが「同じ希少度・近いコストのふつうの札」からどれだけ離れているかを測る。
  python box_try.py --dir=out/box_night_k --pattern=night_k --eye=… [--cards=nk083,nk073] [--patches='nk083.cost=3;nk083.link.0.2=1'] [--games=12000]
cards も patches も書かなければ、study.json で「壊れている」札（引いた試合の勝率が、同じ希少度の平均より line 点以上高い）を直す。
強さ＝その札を引いた試合で勝率が何点上がるか。「いま」は study.json の数（同じ希少度の平均が 0）にそろえ、変更ごとの動きだけをここで測る。ねらい goal は「強めだが壊れてはいない」所。変更は小さいほどよい。"""
import argparse, json, math, os, subprocess, time
import numpy as np
from boxlib import D, OPTS, Box, pick

A = argparse.ArgumentParser()
for k, v in {**OPTS, **dict(cards="", patches="", games=12000, line=8.0, goal=4.0, most=8, node="node")}.items(): A.add_argument("--" + k, type=type(v), default=v)
o = A.parse_args(); X = Box(o); t0 = time.time(); say = lambda *a: print(f"[{time.time() - t0:.0f}秒]", *a, flush=True); N = o.games; rng = X.rng
pools = X.deal(min(20000, N), 1_000_000 * o.seed + 700_001); at = {c["id"]: i for i, c in enumerate(X.C)}; tries = {}
sf = X.ab("study.json"); st = json.load(open(sf, encoding="utf8")) if os.path.exists(sf) else None; known = {c["id"]: c["drawn"] for c in st["card"]} if st else {}
if o.patches:
    for p in o.patches.split(";"): tries.setdefault(p.split(".")[0], []).append(dict(patch=p, label=p, units=1))
else:
    ids = o.cards.split(",") if o.cards else [c["id"] for c in st["card"] if c["drawn"] >= o.line]
    if not ids: print("TRY 直す札なし"); raise SystemExit(0)
    way = {c["id"]: -1 if c["drawn"] > 0 else 1 for c in st["card"]}; r = subprocess.run([o.node, os.path.join(os.path.dirname(os.path.abspath(__file__)), "box_steps.mjs"), f"--pattern={o.pattern}", f"--bundle={o.bundle}", "--cards=" + ",".join(f"{i}:{way[i]}" for i in ids)], capture_output=True, text=True, encoding="utf8")
    if r.returncode: raise SystemExit("Error: " + r.stderr)
    for k, v in json.loads(r.stdout.split("STEPS ", 1)[1]).items(): tries[k] = v["one"][:o.most]; tries[k + "+"] = v["two"]
join = lambda a, b: "/".join(x for x in (a, b) if x); out = []


def arms(cid, seed):
    """その札を1枚だけ入れた山（席は順に回す）と、かわりに同じ希少度・近いコストの札を入れた山"""
    i = at[cid]; ix = rng.integers(0, len(pools), N); p = pools[ix]; dk = np.stack([pick(p[:, k], X.lottery(p[:, k] % 1000)) for k in range(4)], 1); b = dk % 1000; n = np.arange(N); seat = n % 4
    col = X.color[i]; mates = [j for j in range(X.M) if j != i and X.rar[j] == X.rar[i] and X.band[j] == X.band[i] and (col < 0 or X.color[j] in (-1, col))] or [j for j in range(X.M) if j != i and X.band[j] == X.band[i]]
    away = [j for j in range(X.M) if j != i and X.band[j] == X.band[i] and X.color[j] == col] or mates; dk = np.where(b == i, rng.choice(away, b.shape), dk); d0 = dk[n, seat]; r = np.where(X.band[d0 % 1000] == X.band[i], rng.random(d0.shape), rng.random(d0.shape) - 1); slot = r.argmax(1)
    a, m = dk.copy(), dk.copy(); a[n, seat, slot] = i; m[n, seat, slot] = rng.choice(mates, N); return a, m, seat, slot


def win(decks, seat, slot, at_, patch): r, s, _ = X.play(decks, at_, patch=patch or None); w = np.where(seat < 2, r[:, 0], 1 - r[:, 0]); return w, s[np.arange(N), seat, slot] > 0
for cid in [k for k in tries if not k.endswith("+")]:
    seed = 1_200_000_000 + 1_000_000 * at[cid]; a, m, seat, slot = arms(cid, seed); w0, _ = win(m, seat, slot, seed, o.patch); c = X.C[at[cid]]; rows = []; shift0, first0 = [0.0], [None]
    def test(patch, label, units):
        w, s = win(a, seat, slot, seed, join(o.patch, patch)); pi = s.mean(); d = w - w0; raw = 100 * float(d.mean() / pi)
        if not rows: shift0[0] = known.get(cid, raw) - raw; first0[0] = w
        e = w - first0[0] if rows else d; rows.append(dict(patch=patch, label=label, units=units, v=round(raw + shift0[0], 1), se=round(196 * float(e.std() / math.sqrt(N) / pi), 1), seen=round(float(pi), 2))); return rows[-1]
    now = test("", "いまのまま", 0); [test(t["patch"], t["label"], t["units"]) for t in tries[cid]]; one = [r for r in rows[1:]]; way = -1 if now["v"] > 0 else 1; far = lambda r: abs(r["v"] - o.goal * -way) + 0.5 * r["units"]
    if one and min(abs(r["v"] - o.goal * -way) for r in one) > 2.5 and tries.get(cid + "+"): # 1か所では届かない・行きすぎる：足した見込みがねらいに近い2か所を試す
        eff = {r["patch"]: r["v"] - now["v"] for r in one}; two = sorted(tries[cid + "+"], key=lambda t: abs(now["v"] + sum(eff.get(p, 0) for p in t["patch"].split("/")) - o.goal * -way) + 0.5 * t["units"])[:3]; [test(t["patch"], t["label"], t["units"]) for t in two]
    best = min(rows[1:], key=far) if rows[1:] else None; out.append(dict(id=cid, name=c["name"], rarity=c["rarity"], text=c["text"], cost=c["cost"], now=now, tries=rows[1:], best=best and best["patch"]))
    say(f"《{c['name']}》{c['rarity']} いま {now['v']:+.1f}±{now['se']}  →  " + " ／ ".join(("★" if r is best else "") + f"{r['label']} {r['v']:+.1f}" for r in rows[1:]))
json.dump(dict(pattern=o.pattern, base=o.patch, goal=o.goal, cards=out, patch=join(o.patch, "/".join(x["best"] for x in out if x["best"]))), open(X.ab("try.json"), "w", encoding="utf8"), ensure_ascii=False, indent=1); say("終わり")
