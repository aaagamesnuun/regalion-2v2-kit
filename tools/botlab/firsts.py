"""全部の箱の先攻と後攻：コインの枚数と後攻の手札を替えて、先攻の勝率を表にする（ねらい 45〜55%）。
  python firsts.py --eye=out/base1 [--patterns=night_k,v040] [--games=4000] [--slow=400] --out=firsts.json
早指しで見当をつけ、--slow を付けると、いまの決まりと有力な決まりを、本編の最強（learned）で測る。決めるのは最強の数（12-26 本人「最強bot基準でいい」）。最強は早指しより先攻の勝率が 5〜10 点低く出るので、早指しで 57% に近い決まりを有力とみる。"""
import argparse, json, os
from crew import Players

A = argparse.ArgumentParser()
for k, v in dict(eye="", w="", patterns="", bots="learned", games=4000, slow=0, out="firsts.json", workers=8, bundle="tools/gd2js/build/botlab.mjs", patch="", seed=310_000_000).items(): A.add_argument("--" + k, type=type(v), default=v)
o = A.parse_args(); SWAP = "night_k,v040,steal,polish,encore,hue,night_a,night_b,night_c,night_d,night_e,night_m".split(","); ONE = "order,purse,clash,edge,time,secret,bond".split(",")
pats = [p for p in (o.patterns or ",".join(SWAP + ONE)).split(",") if p]; W = os.path.abspath(o.w or max(os.path.join(o.eye, f) for f in os.listdir(o.eye) if f.startswith("w") and f.endswith(".bin"))); P = Players(o.workers, o.bundle, "", o.patch)
RULES = [{}] + [dict(coins=c, hand_second=h) for c in (0, 1, 2) for h in (3, 4, 5)]; cases = [dict(pattern=p, build=b, rules=r, a=W) for p in pats for b in (("preset", "swap") if p not in ONE else ("preset",)) for r in RULES]
rows = P.do(cmd="first", spec=os.path.abspath(os.path.join(o.eye, "spec.json")), cases=cases, n=o.games, **{"from": o.seed})["rows"]; key = lambda r: "いま" if not r else f"{r['coins']}枚+{r['hand_second']}"
T = {}
for x in rows: T.setdefault((x["pattern"], x["build"]), {})[key(x["rules"])] = x
S = {}
print("箱 作り方 | " + " | ".join(key(r) for r in RULES)); [print(k[0], k[1], "|", " | ".join(f"{t[key(r)]['first']}" for r in RULES), flush=True) for k, t in T.items()]
if o.slow:
    cs = []
    for (p, b), t in T.items():
        near = sorted((x for k, x in t.items() if k != "いま" and x["rules"]["coins"] > 0), key=lambda x: abs(x["first"] - 57))[:2]
        for r in [{}] + [x["rules"] for x in near]: cs += [dict(pattern=p, build=b, rules=r, a=a, n=o.slow * (1 if a == "learned" else 4)) for a in o.bots.split(",")]
    for x in P.do(cmd="first", spec=os.path.abspath(os.path.join(o.eye, "spec.json")), cases=cs, n=o.slow, **{"from": o.seed + 5_000_000})["rows"]: S.setdefault((x["pattern"], x["build"]), {}).setdefault(key(x["rules"]), {})[x["a"]] = x["first"]
for k, t in T.items(): print(k[0], k[1], "|", " ".join(f"{q}[" + "/".join(f"{v.get(a, 0):.0f}" for a in o.bots.split(",")) + "]" for q, v in S.get(k, {}).items()), flush=True)
json.dump([dict(pattern=k[0], build=k[1], fast={q: x["first"] for q, x in t.items()}, turns=t["いま"]["turns"], slow=S.get(k, {})) for k, t in T.items()], open(o.out, "w", encoding="utf8"), ensure_ascii=False, indent=1)
