"""箱を測る道具（box_study.py・box_try.py）の共通部品：札を配る・くじで組む・渡した山どおりに早指しで打つ"""
import json, os, time
import numpy as np
from crew import Players

D = 20 # 山の枚数
COL = "win first turns fatigue open decided low swing leads decide plain weave acts close".split() # measure.mjs の GAME と同じ並び
LINE = 40 # 1戦ぶんの読みの長さ（selfplay.mjs と同じ）
OPTS = dict(dir="out/box", pattern="night_k", eye="", w="", bundle="tools/gd2js/build/botlab.mjs", decks="out/decks.json", patch="", rules="", workers=22, seed=1, dev="", herd="")


class Box:
    """1つの箱。C＝札の一覧（番号の順）、P＝対戦を頼む口"""
    def __init__(s, o):
        s.o = o; s.rng = np.random.default_rng(o.seed); os.makedirs(o.dir, exist_ok=True); s.spec = os.path.abspath(os.path.join(o.eye, "spec.json")); s.rules = json.loads(o.rules) if o.rules else {}
        s.w = os.path.abspath(o.w) if o.w else max(os.path.join(os.path.abspath(o.eye), f) for f in os.listdir(o.eye) if f.startswith("w") and f.endswith(".bin")); s.P = Players(o.workers, o.bundle, o.decks, o.patch)
        s.H = None
        if getattr(o, "herd", ""): from herd import Herd; s.H = Herd(o.herd, o.bundle, s.w, s.spec, o.patch) # 対戦だけ、ほかの PC に分ける

    def ab(s, f): return os.path.abspath(os.path.join(s.o.dir, f))

    def deal(s, n, at):
        """二番勝負の開封を n 回ぶん（4人×30〜40枚）。札は番号、1000 を足すと箔つき"""
        s.P.do(cmd="pools", pattern=s.o.pattern, n=n, **{"from": at}, out=s.ab("pools.json")); q = json.load(open(s.ab("pools.json"), encoding="utf8")); p = np.array(q["pools"], np.int32); os.remove(s.ab("pools.json"))
        if not hasattr(s, "C"):
            s.info, s.C, s.M, s.S30 = q, q["cards"], len(q["cards"]), p.shape[2]; raw = np.array([c["cost"] for c in s.C]); s.cost = np.minimum(raw, 9); s.band = np.where(raw <= 1, 0, np.where(raw <= 4, 1, 2)); s.color = np.array(["rugpy".find(c["color"]) if c["color"] else -1 for c in s.C])
            s.rar = np.array([c["rarity"] for c in s.C]); s.pairs = [(i, j) for i in range(5) for j in range(i)] if q["colors"] == 2 else [None]
        return p

    def allowed(s, h):
        """h: (B, S30) 札の番号 → (B, 色の組, S30) 使ってよいか。20枚に届かない組は使わない（全部届かなければ、色の決まりなし）"""
        if s.pairs[0] is None: return np.ones((len(h), 1, s.S30), bool)
        c = s.color[h]; m = np.stack([(c < 0) | (c == i) | (c == j) for i, j in s.pairs], 1); few = m.sum(2) < D; m[few] = False; m[few.all(1), 0] = True; return m

    def lottery(s, h):
        """くじで組む：6割は一様な20枚、4割はコストの形に合わせる。札が入るかどうかは勝ち負けと関係ない"""
        ok = s.allowed(h); B, Q = ok.shape[:2]; q = np.where(ok.sum(2) >= D, s.rng.random((B, Q)), -1).argmax(1); ok = ok[np.arange(B), q]; r = s.rng.random(h.shape); band = s.band[h]; want = np.array(s.info["curve"]); rank = np.zeros(h.shape)
        for b in range(3): rank = np.where(band == b, np.argsort(np.argsort(-np.where(band == b, r, -1), 1), 1) < want[b], rank)
        r = np.where(ok, r + np.where(s.rng.random(B) < 0.4, 1.0, 0.0)[:, None] * rank, -1); z = np.zeros(h.shape, bool); np.put_along_axis(z, np.argsort(-r, 1)[:, :D], True, 1); return z

    def play(s, decks, at, patch=None, game=1, line=False, **rules):
        """decks: (N, 4, 20)。戻り値 (COL の表 N×K, 札ごとの 1 引いた・2 使った N×4×20, 秒)"""
        N = len(decks); L = np.zeros((N, 82), np.int32); L[:, 0] = at + np.arange(N); L[:, 1] = game; L[:, 2:] = decks.reshape(N, 80); more = {} if patch is None else dict(patch=patch)
        if s.H: t0 = time.time(); r, seen, s.line = s.H.games(L, len(COL), LINE if line else 0, pattern=s.o.pattern, build="swap", rules={**s.rules, **rules}, **more); return r, seen.reshape(N, 4, 20), round(time.time() - t0, 1)
        L.tofile(s.ab("g.bin"))
        r = s.P.do(cmd="games", spec=s.spec, w=s.w, pattern=s.o.pattern, build="swap", rules={**s.rules, **rules}, list=s.ab("g.bin"), n=N, out=s.ab("r.bin"), **({"line": 1} if line else {}), **more); b = open(s.ab("r.bin"), "rb").read(); K = len(COL)
        if line: s.line = np.frombuffer(b, "<f4", N * LINE, N * K * 4 + N * 80).reshape(N, LINE)
        return np.frombuffer(b, "<f4", N * K).reshape(N, K), np.frombuffer(b, "u1", N * 80, N * K * 4).reshape(N, 4, 20), r["sec"]


def pick(p, z): return p[z].reshape(len(p), D)


def fair(rows, line):
    """読みのずれを合わせ直してから、逆転・入れかわり・早い決着を数える。目（早指しの読み）は箱や周でくせが違い、そのまま数えると逆転が 15% → 35% にも見える（12-26）。
    読みが正しければ、勝った側が一度は勝率2割以下だった割合は、理屈の上で 25% を超えない。"""
    ok = rows[:, 0] != 0.5; r, v = rows[ok], np.clip(np.nan_to_num(line[ok], nan=0), -12, 12); have = ~np.isnan(line[ok]); T = (np.arange(LINE)[None] % 2) ^ (r[:, 1:2] == 0) # T＝その手番がチーム1か（先攻は r[:,1]==1 ならチーム0）
    win = r[:, :1] == 1; y = np.where(T, ~win, win)[have].astype(float); x = v[have]; a, b = 1.0, 0.0
    for _ in range(30): # ニュートン法のロジスティック回帰
        p = 1 / (1 + np.exp(-(a * x + b))); w = p * (1 - p); g = np.array([((y - p) * x).sum(), (y - p).sum()]); h = np.array([[(w * x * x).sum(), (w * x).sum()], [(w * x).sum(), w.sum()]]); d = np.linalg.solve(h, g); a += d[0]; b += d[1]
    p = 1 / (1 + np.exp(-(a * v + b))); me = np.where(T == win, 1 - p, p); me[~have] = np.nan # 勝った側から見た勝率
    low = np.nanmin(me, 1); last = np.where(have & (me < 0.9), np.arange(LINE)[None] + 1, 0).max(1) / np.maximum(1, have.sum(1)); side = np.where(me > 0.6, 1, np.where(me < 0.4, -1, 0)); leads = np.zeros(len(me)); now = np.zeros(len(me))
    for i in range(LINE): z = side[:, i] * have[:, i]; leads += (z != 0) & (now != 0) & (z != now); now = np.where(z != 0, z, now)
    return dict(comeback=round(100 * float((low <= 0.2).mean()), 1), leads=round(float(leads.mean()), 2), early=round(100 * float((last <= 0.5).mean()), 1), close_call=round(100 * float((last >= 0.8).mean()), 1), tilt=[round(float(a), 2), round(float(b), 2)])
