"""目（eye.mjs）を自己対戦で育てる。早指しどうしの対戦を selfplay.mjs に頼みながら、終わった対戦から順に覚える。
  python eye_train.py --dir=out/eye1 --bundle=…/botlab.mjs --patterns=all --iters=200 --games=12000 --workers=22 [--init=out/eye0/last.pt] [--spec=…]
出す物（--dir の中）：spec.json（目の設計）・wNNN.bin（重み。eye.mjs と bot_eye.gd が読む）・last.pt（続きから育てる用）・log.jsonl
札の行は、札の属性（コスト・攻撃・言葉・効果の命令）を小さな網に通して作り、札ごとの「ずれ」を足す。属性は全部の箱で共通なので、新しい箱は --init で土台を渡すと早い。"""
import argparse, json, math, os, random, struct, time
import numpy as np, torch, torch.nn as nn, torch.nn.functional as F
from crew import Players

A = argparse.ArgumentParser()
for k, v in dict(dir="out/eye", bundle="tools/gd2js/build/botlab.mjs", decks="out/decks.json", patterns="night_k", init="", spec="", node="node", iters=100, games=10000, workers=20, steps=150, batch=8192,
                 keep=8, lr=1e-3, lr1=1e-4, heat=0.25, heat1=0.1, vary=0.25, wild=0.01, past=0.2, old=0.03, yomi=0.03, seed=1, every=5, pairs=40, dim=128, wdres=0.05, save=10, builds="preset,any", evalp="", patch="", twist=0, twistrate=0.5).items():
    A.add_argument("--" + k, type=type(v), default=v)
o = A.parse_args(); dev = "cuda" if torch.cuda.is_available() else "cpu"
MA, MD, NU, MU = 96, 40, 16, 14
ALL = "night_k,v040,steal,order,purse,clash,edge,time,polish,secret,bond,encore,hue,night_a,night_b,night_c,night_d,night_e,night_m"
pats = (ALL if o.patterns == "all" else o.patterns).split(","); evalp = o.evalp.split(",") if o.evalp else list(pats); twists = {}
torch.set_num_threads(4); torch.manual_seed(o.seed); np.random.seed(o.seed); random.seed(o.seed); os.makedirs(o.dir, exist_ok=True)


class Eye(nn.Module):
    def __init__(s, spec, dim):
        super().__init__(); s.H, s.H2, s.F0 = spec["H"], spec["H2"], spec["n"]; C, R = len(spec["cards"]), len(spec["roles"]); s.C, s.R = C, R
        s.tokens = list(dict.fromkeys(t for a in spec["attrs"] for t, _ in a)); at = {t: i for i, t in enumerate(s.tokens)}
        s.register_buffer("ti", torch.tensor([at[t] for a in spec["attrs"] for t, _ in a])); s.register_buffer("tv", torch.tensor([v for a in spec["attrs"] for _, v in a], dtype=torch.float32))
        s.register_buffer("tp", torch.tensor(np.cumsum([0] + [len(a) for a in spec["attrs"]])[:-1].copy()))
        s.free = nn.Parameter(torch.randn(s.F0, s.H) * 0.02); s.res = nn.Parameter(torch.zeros(C * R, s.H)); s.tok = nn.Parameter(torch.randn(len(s.tokens), dim) * 0.1); s.tb = nn.Parameter(torch.zeros(dim))
        s.l1 = nn.Linear(dim, dim); s.l2 = nn.Linear(dim, R * s.H); nn.init.normal_(s.l2.weight, 0, 0.01); nn.init.zeros_(s.l2.bias)
        s.b = nn.Parameter(torch.zeros(s.H)); s.ve = nn.Parameter(torch.randn(s.H) * 0.05); s.W2 = nn.Parameter(torch.randn(s.H, s.H2) / math.sqrt(s.H)); s.b2 = nn.Parameter(torch.zeros(s.H2))
        s.o = nn.Parameter(torch.randn(2, s.H2) * 0.05); s.s = nn.Parameter(torch.tensor([1.5, 1.5])); s.c = nn.Parameter(torch.zeros(2))

    def table(s):
        x = F.relu(F.embedding_bag(s.ti, s.tok, s.tp, mode="sum", per_sample_weights=s.tv) + s.tb); x = s.l2(F.relu(s.l1(x))).view(s.C * s.R, s.H)
        return torch.cat([torch.zeros(1, s.H, device=x.device), s.free[1:], x + s.res])

    def forward(s, a, d, u, x, p):
        T = s.table(); B = len(a)
        def bag(ix):
            m = ix > 0; n = m.sum(1); return F.embedding_bag(ix[m], T, n.cumsum(0) - n, mode="sum"), n
        y, _ = bag(a); y = y + s.b + x[:, None] * s.ve; q, n = bag(d); y = y + q / n.clamp(min=1)[:, None]
        u = u.reshape(B * NU, MU); has = u[:, 0] > 0; z, _ = bag(u[has]); y = y.index_add(0, torch.arange(B, device=a.device).repeat_interleave(NU)[has], F.relu(z))
        h = F.relu(F.relu(y) @ s.W2 + s.b2); return s.c[p] + s.s[p] * x + (h * s.o[p]).sum(1)

    @torch.no_grad()
    def write(s, f, note):
        parts = [("T", s.table()), ("b", s.b), ("ve", s.ve), ("W2", s.W2), ("b2", s.b2), ("o", s.o), ("s", s.s), ("c", s.c)]
        head = json.dumps({"order": [[k, v.numel()] for k, v in parts], "note": note}).encode(); head += b" " * (-(4 + len(head)) % 4)
        with open(f + ".tmp", "wb") as w:
            w.write(struct.pack("<I", len(head)) + head)
            for _, v in parts: w.write(v.detach().float().cpu().numpy().astype("<f4").tobytes())
        os.replace(f + ".tmp", f)


def load(f):
    b = open(f, "rb").read(); n = struct.unpack("<I", b[:4])[0]; at = 4 + n; q = {}
    for k, t, m in json.loads(b[4:at])["order"]:
        t = {"Uint8Array": "u1", "Uint16Array": "<u2", "Float32Array": "<f4"}[t]; z = m * int(t[-1]); q[k] = np.frombuffer(b, t, m, at); at += z + (-z) % 8
    def pad(flat, lens, m):
        lens = lens.astype(np.int64)
        if lens.size and lens.max() > m: print("長すぎる行", lens.max(), ">", m, flush=True); keep = np.concatenate([np.arange(l) < m for l in lens]); flat = flat[keep]; lens = np.minimum(lens, m)
        r = np.zeros((len(lens), m), np.int16); r[np.arange(m)[None] < lens[:, None]] = flat; return r
    u = pad(q["u"], q["ul"], MU); r = np.zeros((len(q["nu"]), NU, MU), np.int16); r[np.arange(NU)[None] < q["nu"].astype(np.int64)[:, None]] = u
    to = lambda x: torch.from_numpy(np.array(x)) # 記録は CPU に置き、使うぶんだけ GPU へ送る（ほかの仕事とビデオメモリを取り合わない）
    return [to(pad(q["a"], q["al"], MA)), to(pad(q["d"], q["dl"], MD)), to(r), to(q["x"]), to(q["p"].astype(np.int64)), to(q["y"]), to(q["z"].astype(np.float32) / 2), to(q["pat"].astype(np.int64))]


ab = lambda f: os.path.abspath(os.path.join(o.dir, f)); P = Players(o.workers, o.bundle, o.decks, o.patch, o.node); sf = ab("spec.json"); tf = ab("twists.json")
if o.twist: # 札の数字を振った「もしもの箱」を混ぜる：札の id でなく属性から読む力を付ける（新しい箱のための土台づくり）
    if not os.path.exists(tf): P.ask(cmd="twist", patterns=pats, k=o.twist, rate=o.twistrate, seed=o.seed); json.dump(P.answer()["twists"], open(tf, "w", encoding="utf8"))
    twists = json.load(open(tf, encoding="utf8")); pats = pats + list(twists)
if not os.path.exists(sf): P.ask(cmd="spec", patterns=pats, twists=twists, out=sf, **({"old": os.path.abspath(o.spec)} if o.spec else {})); print(P.answer(), flush=True)
spec = json.load(open(sf, encoding="utf8")); net = Eye(spec, o.dim).to(dev); start = 0


def graft(net, ck):
    """前の設計で育てた重みを、名前の同じ行どうしで写す（箱や札が増えていてもよい）"""
    old, sp, me = ck["net"], ck["spec"], net.state_dict(); C, R, H = net.C, net.R, net.H
    for k in me:
        if k in old and old[k].shape == me[k].shape and k not in ("free", "res", "tok", "ti", "tv", "tp"): me[k].copy_(old[k])
    def rows(s): return [(f"{k}#{i}", b + i) for k, b in s["num"].items() for i in range(NUMS[k])] + [(f"{g}:{k}#{i}", b + i) for g, n in (("kws", 1), ("flags", 1), ("dyn", 13)) for k, b in s[g].items() for i in range(n)]
    ks = sorted(sp["num"].items(), key=lambda x: x[1]); ends = [b for _, b in ks[1:]] + [min([sp["n"]] + [b for g in ("kws", "flags", "dyn") for b in sp[g].values()])]; NUMS = {k: e - b for (k, b), e in zip(ks, ends)}
    a, b = dict(rows(sp)), dict(rows(spec)); same = [k for k in b if k in a]; me["free"][[b[k] for k in same]] = old["free"][[a[k] for k in same]].to(dev)
    me["free"][[b[k] for k in b if k not in a]] = 0
    a, b = {c: i for i, c in enumerate(sp["cards"])}, {c: i for i, c in enumerate(spec["cards"])}; same = [c for c in b if c in a]
    me["res"].view(C, R, H)[[b[c] for c in same]] = old["res"].view(-1, R, H)[[a[c] for c in same]].to(dev)
    a, b = {t: i for i, t in enumerate(ck["tokens"])}, {t: i for i, t in enumerate(net.tokens)}; same = [t for t in b if t in a]
    me["tok"][[b[t] for t in b if t not in a]] = 0; me["tok"][[b[t] for t in same]] = old["tok"][[a[t] for t in same]].to(dev)
    net.load_state_dict(me); print(f"土台から：札 {len(same)}語 共通", flush=True)


last = ab("last.pt")
if os.path.exists(last): ck = torch.load(last, map_location=dev, weights_only=False); net.load_state_dict(ck["net"]); start = ck["it"]; print("続きから", start, flush=True)
elif o.init: graft(net, torch.load(o.init, map_location=dev, weights_only=False))
ema = Eye(spec, o.dim).to(dev); ema.load_state_dict(net.state_dict())
opt = torch.optim.AdamW([{"params": [net.res], "weight_decay": o.wdres}, {"params": [p for n, p in net.named_parameters() if n != "res"], "weight_decay": 1e-4}], lr=o.lr, betas=(0.9, 0.99))
buf, log, seed = [], open(ab("log.jsonl"), "a", encoding="utf8"), 10_000_000 * o.seed + start * 1_000_000
name = lambda i: ab(f"w{i:04d}.bin"); ema.write(name(start), {"it": start})
kept = [name(i) for i in range(0, start + 1) if os.path.exists(name(i))]
frac = lambda i: i / max(1, o.iters)
def play(i):
    global seed
    past = random.sample(kept[:-1], min(3, len(kept) - 1)); h = o.heat * (o.heat1 / o.heat) ** frac(i)
    P.ask(cmd="play", spec=sf, w=kept[-1], past=past, out=ab(f"d{i % 2}.bin"), seed=seed, games=o.games, heat=round(h, 4), wild=o.wild, patterns=pats, twists=twists, vary=o.vary, mix={"past": o.past, "old": o.old, "yomi": o.yomi}); seed += o.games + 1000


def bce(x, y): return F.binary_cross_entropy_with_logits(x, y)
play(start + 1); t0 = time.time()
for it in range(start + 1, o.iters + 1):
    r = P.answer(); new = load(ab(f"d{it % 2}.bin"))
    with torch.no_grad(): # 覚える前に、新しい対戦の勝敗をどれだけ当てるか
        pr = torch.cat([ema(*[c[k:k + 32768].to(dev) for c in new[:5]]).cpu() for k in range(0, len(new[5]), 32768)]); miss = [round(bce(pr[new[4] == q], new[6][new[4] == q]).item(), 4) for q in (0, 1)]
    ev = None
    if it % o.every == 0 or it == o.iters: P.ask(cmd="duel", spec=sf, a=kept[-1], b="yomi", patterns=evalp, builds=o.builds.split(","), **{"from": 900001}, pairs=o.pairs); ev = P.answer()
    if it < o.iters: play(it + 1)
    buf = (buf + [new])[-o.keep:]; ends = np.cumsum([0] + [len(b[5]) for b in buf]); lr = o.lr1 + (o.lr - o.lr1) * 0.5 * (1 + math.cos(math.pi * frac(it))); tot = 0.0
    for g in opt.param_groups: g["lr"] = lr
    for k in range(o.steps):
        ix = np.sort(np.random.randint(0, ends[-1], o.batch)); cut = np.searchsorted(ix, ends); part = [(b, torch.from_numpy(ix[cut[i]:cut[i + 1]] - ends[i])) for i, b in enumerate(buf) if cut[i + 1] > cut[i]]
        a, d, u, x, p, y = [torch.cat([b[c][j] for b, j in part]).to(dev, non_blocking=True) for c in range(6)]; loss = bce(net(a.int(), d.int(), u.int(), x, p), y); opt.zero_grad(); loss.backward(); nn.utils.clip_grad_norm_(net.parameters(), 1.0); opt.step(); tot += loss.item()
        with torch.no_grad():
            for e, q in zip(ema.parameters(), net.parameters()): e.lerp_(q, 0.01)
    ema.write(name(it), {"it": it}); kept.append(name(it))
    if len(kept) > 16: kept.pop(random.randrange(1, len(kept) - 8)) # 昔の自分は、間を空けて残す（頼んだ対戦が使っているので、ファイルは消さない）
    first = {k: round(100 * v["first"] / v["n"]) for k, v in r["st"].items() if not k.startswith("foe:")}; foes = {k[4:]: round(100 * v["won"] / v["n"], 1) for k, v in r["st"].items() if k.startswith("foe:")}
    line = dict(it=it, sec=round(time.time() - t0), play=r["sec"], games=r["games"], rows=r["rows"], miss=miss, loss=round(tot / o.steps, 4), lr=round(lr, 6), foes=foes, first=first, yomi=ev and ev["all"], by=ev and {k: v[0] for k, v in ev["by"].items()})
    log.write(json.dumps(line, ensure_ascii=False) + "\n"); log.flush()
    print(f"{it} {line['sec']}秒 対戦{r['sec']}秒 {r['games']}戦 外れ {miss} 覚え {line['loss']} 相手別 {foes}" + (f" 対yomi {ev['all']} {line['by']}" if ev else ""), flush=True)
    if it % o.save == 0 or it == o.iters: torch.save({"net": ema.state_dict(), "spec": spec, "tokens": net.tokens, "it": it}, last)
