// チャームの数字を測る：開封 → ボットの山づくり・交換・チャームの選び → 二番勝負の2戦、を本編と同じ決まりで通す。画面も Godot も使わない。
//   node tools/botlab/charm.mjs --n=400 --from=1 --workers=8 [--brain=learned] [--pattern=charm] [--mode=1] [--set=life=32,second_coin=1]
//                               [--v="今:;弱:UP.plain=1/1,USE_SPELL=1"] [--out=qa/botlab/charm]
//   n … 卓の数（1卓＝2戦）。mode … 0 なし・1 自分用と相方用を1つずつ・2 6つから好きな2つ・3 相方チャーム（1人1つ・ずっと効く・12種類。いまの既定）・4 同じで、はじめの6種類だけ
//   v … 数字の案を ; で並べる（名前:変更,…）。変更は charm.gd の表の値：UP.<組>=攻/体・CUT.<組>=n・USE_SMALL／USE_SPELL／USE_CUT=n・FIT.<組>=点・rule.<決まり>=値（相方チャームは MATE_UP.<組>=攻/体・MATE_CUT.<組>=n・CUT_MIN.<組>=n・MATE_HIT／BIG／LIGHT／MATE_BURN／MATE_BLEED／MATE_RUSH=n・MATE_POINT.<組>=点）（その案だけの決まり）
//   vs … 山づくりの比べ。1戦目の片方のチームだけ、合う札に足す点を k 倍にする（0＝合わせず、強い札だけで20枚）。「合わせて組む」と得かが分かる
//        「plain=3.5,small=2.8,mate=0.3」のように書くと、その組だけ足す点を替える（mate＝相方用の重み。いまは 0.5）
//   look … 1 にすると、手番の頭で「1人目が使う・2人目が使う・使わない」を別々に最後まで読ませ、勝つ見込みの差を見る（迷う手番の数。4倍おそい。最強ボットだけ）
//   roll … 手番の頭（4回に1回）で、同じ3通りを早指しで最後まで n 回ずつ打ち、勝率の差を見る（裏返って「表のとき」の力が消える損まで入る。n は偶数。100 で足りる）
//   out … 試合ごとの行を <out>/<案の名前>.jsonl に残す。read … その行をコンマ区切りで読んで、集計だけする（小分けに回して、あとで合わせるとき）
//   --make … 案ごとの束（変換した JS）を作るだけ。ほかの PC では --bundles=<フォルダ> で、写した束を使う
// 読み方：先攻の勝ちは 45〜55% がねらい。「組ごとの点」＝そのチャームを1つ持つと、チームの勝率が何点動くか（12個の平均を 0 とする）。
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import { fileURLToPath } from "node:url";
import { ROOT, ensure, entriesOf } from "../gd2js/convert.mjs";
import { mind, open, usePattern } from "../gd2js/play.mjs";

const HERE = fileURLToPath(import.meta.url);
const FIRST = ["plain", "small", "tough", "spell", "heavy", "sharp"];      // はじめの6つ（mode 1・2・4）
const DECKS = [...FIRST, "twin", "even", "blood", "mid", "fire", "echo"];

function args(argv) {
  const o = { n: 100, from: 1, workers: Math.max(1, os.cpus().length - 4), brain: "learned", pattern: "charm", mode: 1, set: "", v: "今:", vs: "", look: 0, roll: 0, out: "", read: "", bundles: "", make: "" };
  for (const s of argv) { const m = /^--([\w]+)(?:=(.*))?$/s.exec(s); if (!m || !(m[1] in o)) throw new Error(`知らない引数 ${s}`); o[m[1]] = typeof o[m[1]] === "number" ? Number(m[2]) : m[2]; }
  o.list = o.v.split(";").map((x) => { const [name, ...r] = x.split(":"); const all = r.join(":").split(",").filter(Boolean); return { name, table: all.filter((y) => !y.startsWith("rule.")), rule: all.filter((y) => y.startsWith("rule.")).map((y) => y.slice(5)) }; });
  return o;
}

/** 山づくりの比べ（--vs）で、写しの swap.gd に足す口：cfg.fitb＝{on: [席ごと], fit: {組: 足す点}, mate: 相方用の重み} */
const VS = [
  ["if seat < 0 or charm_mode() <= 0:\n\t\treturn pct(cid)", "if seat < 0 or charm_mode() <= 0 or _flat(seat):\n\t\treturn pct(cid)"],
  ["add += float((Charm.MATE_POINT if is_mate() else Charm.FIT_POINT)[w[0]]) * float(w[1])", "add += _fitp(seat, String(w[0])) * (1.0 if float(w[1]) >= 1.0 else _matew(seat))"],
  ["v = float(best_val(cids, [], color_cap(seat), seat))", "v = float(best_val(cids, [], color_cap(seat), seat)) if not _flat(seat) else _afterfit(seat, String(id), cids)"],
];
const VS_FN = `

func _other(seat: int) -> bool:
	return cfg.has("fitb") and bool(cfg.fitb.on[seat])


func _flat(seat: int) -> bool:
	return _other(seat) and bool(cfg.fitb.flat)


func _fitp(seat: int, d: String) -> float:
	return float(cfg.fitb.fit[d]) if _other(seat) else float((Charm.MATE_POINT if is_mate() else Charm.FIT_POINT)[d])


func _matew(seat: int) -> float:
	return float(cfg.fitb.mate) if _other(seat) else 0.5


## 合わせない人：強い札だけで組んだ山に、いちばん合うチャームを選ぶ
func _afterfit(seat: int, id: String, cids: Array) -> float:
	var n := 0
	for i in build_best(cids, [], seat):
		if Charm.fits(id, Cards.get_card(String(cids[int(i)]))):
			n += 1
	return float(n) * float(Charm.FIT_POINT[Charm.deck_of(id)])
`;

/** --vs の値 → 比べる側の組み方 */
function other(vs, Charm, on, lone) {
  const fit = { ...(lone ? Charm.MATE_POINT : Charm.FIT_POINT) }; let mate = 0.5; const all = Number(vs);
  if (Number.isFinite(all)) for (const d in fit) fit[d] *= all;
  else for (const x of vs.split(",")) { const [k, v] = x.split("="); if (k === "mate") mate = Number(v); else if (k in fit) fit[k] = Number(v); else throw new Error(`知らない組 ${k}`); }
  return { on, fit, mate, flat: all === 0 };
}

/** 案の数字を charm.gd に当てた写しから、束を作る（元のファイルは触らない） */
export function bundleOf(v, dir, vs = "", look = 0) {      // look … 使える人を絞る口（cfg.charm_allow）を付ける
  const entries = [...entriesOf(ROOT)];
  const file = path.join(dir, `${v.name}.mjs`);
  let root = ROOT;
  if (v.table.length || vs !== "" || look) {
    root = path.join(dir, `src-${v.name}`); fs.rmSync(root, { recursive: true, force: true }); fs.mkdirSync(path.join(root, "tools"), { recursive: true });
    fs.cpSync(path.join(ROOT, "src"), path.join(root, "src"), { recursive: true, filter: (f) => !/\.(png|webp|import|bin|splat|wav|ogg)$/.test(f) });
    for (const f of ["tools/bench.gd", "version.gd", "project.godot"]) fs.copyFileSync(path.join(ROOT, f), path.join(root, f));
    const at = path.join(root, "src/tag/charm.gd"); let s = fs.readFileSync(at, "utf8");
    const swap = (re, to) => { if (!re.test(s)) throw new Error(`charm.gd に当たらない：${re}`); s = s.replace(re, to); };
    for (const x of v.table) {
      const [k, val] = x.split("="); const [t, d] = k.split(".");
      if (t === "UP" || t === "MATE_UP") swap(new RegExp(`(const ${t} := .*?"${d}": )\\[[^\\]]*\\]`), `$1[${val.split("/").join(", ")}]`);
      else if (t === "MATE_POINT") swap(new RegExp(`(const MATE_POINT := .*?"${d}": )[\\d.]+`), `$1${val}`);
      else if (t === "CUT" || t === "CUT_MIN" || t === "MATE_CUT") swap(new RegExp(`(const ${t} := .*?"${d}": )\\d+`), `$1${val}`);
      else if (t === "FIT") swap(new RegExp(`(const FIT_POINT := .*?"${d}": )[\\d.]+`), `$1${val}`);
      else swap(new RegExp(`(const ${t} := )\\d+`), `$1${val}`);
    }
    if (look) swap(/(\tif not on\(g\) or )(bool\(g\.s\.over\) or seat >> 1 != )/, `$1(g.cfg.has("charm_allow") and not bool(g.cfg.charm_allow[seat])) or $2`);
    fs.writeFileSync(at, s);
    if (vs !== "") {
      const sw = path.join(root, "src/tag/swap.gd"); let w = fs.readFileSync(sw, "utf8");
      for (const [a, b] of VS) { if (w.split(a).length !== 2) throw new Error(`swap.gd に当たらない：${a}`); w = w.replace(a, () => b); }
      fs.writeFileSync(sw, w + VS_FN);
    }
  }
  fs.copyFileSync(ensure({ root, entries, name: `charm-${v.name}` }).out, file);
  return file;
}

const num = (x) => (/^-?\d+$/.test(x) ? Number(x) : x === "true" ? true : x === "false" ? false : x);

/** 手番の頭で、使える人を絞って最後まで読ませる → {v: 勝つ見込み（%）, on: 使う手順になったか} */
function think(R, o, g, two, allow) {
  const c = g.clone(); c.cfg = { ...g.cfg, charm_allow: allow }; const m = mind(R, o.brain); m.begin(c, two); while (!m.step(1000));
  return { v: 50 * (m._best_v + 1), on: (m._best.seq ?? []).some((x) => x.a.k === "charm") ? 1 : 0 };
}

/** 手番の頭から「使わない・1人目が使う・2人目が使う」を早指しで最後まで n 回ずつ打つ → 道ごとに [前半の勝ち, 後半の勝ち, 使った回数]（前半と後半に分けるのは、あとで運のぶんを引くため） */
function rollout(R, o, g, two, Q) {
  const half = (c, allow) => {      // 1手番。allow があれば、その人だけがチャームを使える
    const t = c.s.turn_team; const m = Q[t]; m.forget(); const pair = [t * 2, t * 2 + 1]; const keep = c.cfg; let used = 0; if (allow) c.cfg = { ...keep, charm_allow: allow };
    for (let k = 0; k < 80 && !c.s.over; k++) { const a = m.best(c, pair); if (R.rt.$dempty(a)) break; if (a.k === "charm") used = 1; if (!R.Bot.apply(c, a)) break; R.Bot.settle(c); c.events.length = 0; }
    c.cfg = keep; if (!c.s.over) { c.end_turn(); c.events.length = 0; } return used;
  };
  const team = g.s.turn_team; const root = g.clone();
  return [[], [two[0]], [two[1]]].map((who) => {
    const allow = [0, 1, 2, 3].map((s) => who.includes(s)); const w = [0, 0]; let used = 0;
    for (let r = 0; r < o.roll; r++) {
      const c = root.clone(); c.s.rng = 1 + r * 7919 + g.s.turn_no; for (let z = 0; z < 4; z++) c.hide_deck(z);      // 山札の順と運だけを変える（3つの道で同じ組）
      used += half(c, allow); for (let n = 0; !c.s.over && n < 200; n++) half(c, null);
      w[r % 2] += c.s.winner === team ? 1 : c.s.winner < 0 ? 0.5 : 0;
    }
    return [...w, used];
  });
}

/** 相方チャーム：合う札を出した（合う駒で駒を攻撃した）回数と、そのうち力が付いた回数を数える。{組: [出した, 付いた]} */
function seen(R, Charm, g, a, lit) {
  const add = (d, on) => { const q = (lit[d] ??= [0, 0]); q[0]++; if (on) q[1]++; };
  if (a.k === "play") {
    const c = R.Cards.get_card(g.s.seats[a.seat].hand[a.hi]);
    for (const w of Charm.now_on(g, a.seat)) { const d = Charm.deck_of(w[1]); if (d !== "small" && Charm.suits(g, a.seat, w[1], c)) add(d, Charm.lit(g, w[0], d)); }
  } else if (a.k === "atk" && a.target > 0) {
    const u = g.find_unit(a.uid); const e = g.find_unit(a.target);
    if (u && e && Charm.now_on(g, u.owner).some((w) => Charm.deck_of(w[1]) === "small") && Charm.fits_unit("small", u)) add("small", Charm.hit(g, u, e) > 0);
  }
}

/** 1卓：山づくりから2戦まで。戻り値は試合ごとの行 */
function table(R, o, v, seed) {
  const extra = Object.fromEntries([...o.set.split(",").filter(Boolean), ...v.rule].map((x) => x.split("=")));
  const u = usePattern(R, o.pattern, "swap", extra);
  for (const k in extra) u.over[k] = num(extra[k]);
  const Charm = R.lib["src/tag/charm.gd"]; const get = (c) => R.Cards.get_card(c);
  const vs = o.vs !== "" ? { fitb: other(o.vs, Charm, [0, 1, 2, 3].map((p) => p >> 1 === seed % 2), o.mode >= 3) } : {};      // 1戦目の組は 0・1 と 2・3
  const b = R.Swap.$new(); b.log_on = false; b.setup(seed, "swap", { bot_trade: true, colors: R.Build.colors_of("swap", u.over), charm: o.mode, ...vs });
  const no = [false, false, false, false];
  const last = []; let rounds = 0;
  for (; rounds < 400 && !b.finished(no); rounds++) { let moved = false; for (let p = 0; p < 4; p++) { const a = b.bot_action(p, no); if (!R.rt.$dempty(a) && b.apply(a)) { moved = true; last.push(R.rt.$json(a)); if (last.length > 12) last.shift(); } } if (!moved) break; }
  if (!b.finished(no)) return [{ bad: 1, seed, rounds, last }];      // ボットの山づくりが終わらない卓（堂々めぐり）
  const decks = b.decks(); const charms = b.charms(); const got = [0, 1, 2, 3].map((p) => b.uids(p).filter((x) => R.rt.$bool(b.card(x).got ?? false)).length);
  const lone = o.mode >= 3; const deckOfMate = (p, i) => decks[i === 0 ? p ^ 1 : 3 - p];      // 1戦目は p^1、2戦目は 3−p と組む
  const fit = [0, 1, 2, 3].map((p) => (lone ? [0, 1].map((i) => Number(b.fit_n(charms[p][0], deckOfMate(p, i)))) : o.mode ? [decks[p].filter((c) => Charm.fits(charms[p][0], get(c))).length, decks[Number(R.Swap.left_of(p))].filter((c) => Charm.fits(charms[p][1], get(c))).length] : [0, 0]));
  const strong = decks.map((d) => d.reduce((s, c) => s + b.pct(c), 0) / d.length); const rate = decks.map((d) => d.reduce((s, c) => s + b.rate_i(c), 0) / 100);
  return R.Series.pairings_two().slice(0, o.vs !== "" ? 1 : 2).map((pr, i) => {
    const who = pr.teams.flat(); const over = { ...u.over }; if (o.mode) over.charm = who.map((p) => charms[p]);
    const g = R.Game.$new(); g.setup(seed + 7919 + i * 31, who.map((p) => decks[p]), over); g.s.series_game = i + 1; g.events.length = 0;
    const minds = [mind(R, o.brain), mind(R, o.brain)]; const use = []; const up = new Map(); let n = 0; let plus = 0; const lit = {}; const lead = []; const road = []; const roll = []; const Q = o.roll ? [mind(R, "quick"), mind(R, "quick")] : null;
    while (!g.s.over && n++ < 200) {
      const t = g.s.turn_team; const two = [t * 2, t * 2 + 1]; const m = minds[t]; m?.forget(); lead.push(g.s.teams[0].life - g.s.teams[1].life);
      if (o.look && o.mode) road.push([[], [two[0]], [two[1]]].map((who) => think(R, o, g, two, [0, 1, 2, 3].map((s) => who.includes(s)))).flatMap((x) => [Number(x.v.toFixed(1)), x.on]));
      if (Q && o.mode && (seed + i + n) % 4 === 0) roll.push([g.s.turn_no, two.map((s) => R.lib["src/tag/charm.gd"].up(g, s)), rollout(R, o, g, two, Q)]);
      for (let k = 0; k < 80 && !g.s.over; k++) {
        const a = m ? m.best(g, two) : R.Bot.best(g, two); if (R.rt.$dempty(a)) break; if (lone) seen(R, Charm, g, a, lit); if (!R.Bot.apply(g, a)) break; R.Bot.settle(g);
        for (const e of g.events) { if (e.t === "charm") use.push([g.s.turn_no, e.seat, e.id, e.draw ? 1 : 0]); if (e.t === "charm_up") { plus++; up.set(e.uid, (up.get(e.uid) ?? 0) + 1); } }
        g.events.length = 0;
      }
      if (!g.s.over) { g.end_turn(); g.events.length = 0; }
    }
    return { seed, i, w: g.s.over ? g.s.winner : -1, f: g.s.first, t: g.s.turn_no, life: g.s.winner >= 0 ? g.s.teams[g.s.winner].life : 0, max: u.over.life ?? R.Game.CFG.life, charm: over.charm ?? [], use, plus, twice: [...up.values()].filter((x) => x > 1).length, got: who.map((p) => got[p]), fit: who.map((p) => (lone ? [0, fit[p][i]] : fit[p])), ...(lone ? { lit } : {}), strong: who.map((p) => strong[p]), rate: who.map((p) => rate[p]), ...(road.length ? { road } : {}), ...(roll.length ? { roll, rolls: o.roll } : {}) };
  });
}

/** 山づくりの比べ：いまの組み方のチームが、比べる組み方（k）のチームに何%勝つか */
export function duel(name, k, all) {
  const G = all.filter((r) => !r.bad && r.w >= 0); const N = G.length; const av = (f) => G.reduce((s, r) => s + f(r), 0) / N;
  const side = (r, us) => { const t = us ? 1 - (r.seed % 2) : r.seed % 2; return [t * 2, t * 2 + 1]; }; const m = (r, us, f) => side(r, us).reduce((s, p) => s + f(p), 0) / 2;
  const p = av((r) => (r.w !== r.seed % 2 ? 1 : 0));
  const kn = Number.isFinite(Number(k)) ? `${k}倍` : `（${k}）`;
  console.log(`\n■ ${name}：いまの組み方 対 ${kn}：${N}戦（終わらない ${all.length - N}）\nいまの組み方の勝ち ${(100 * p).toFixed(1)}%±${(196 * Math.sqrt((p * (1 - p)) / N)).toFixed(1)}`);
  for (const us of [true, false]) console.log(`　${us ? "いまの組み方" : kn}の山：自分用に合う札 ${av((r) => m(r, us, (q) => r.fit[q][0])).toFixed(1)}枚・相方の山で相方用に合う札 ${av((r) => m(r, us, (q) => r.fit[q][1])).toFixed(1)}枚・札の強さの平均 ${av((r) => m(r, us, (q) => r.strong[q])).toFixed(1)}・もらった札 ${av((r) => m(r, us, (q) => r.got[q])).toFixed(1)}枚`);
  return { name, k, N, p };
}

/** 最小二乗（小さい正則化つき）。X 行×列、y */
function solve(X, y, ridge = 1e-6) {
  const k = X[0].length; const A = Array.from({ length: k }, (_, i) => Array.from({ length: k + 1 }, (_, j) => (j === k ? 0 : i === j ? ridge : 0)));
  X.forEach((r, n) => { for (let i = 0; i < k; i++) if (r[i]) { for (let j = 0; j < k; j++) A[i][j] += r[i] * r[j]; A[i][k] += r[i] * y[n]; } });
  for (let i = 0; i < k; i++) { let p = i; for (let j = i + 1; j < k; j++) if (Math.abs(A[j][i]) > Math.abs(A[p][i])) p = j; [A[i], A[p]] = [A[p], A[i]]; for (let j = 0; j < k; j++) if (j !== i) { const q = A[j][i] / A[i][i]; for (let z = i; z <= k; z++) A[j][z] -= q * A[i][z]; } }
  return A.map((r, i) => r[k] / r[i]);
}

/** 「使うか、取っておくか」（--roll）：前半と後半の積から、運のぶんを引いた本当の差のばらつきを出し、正規分布に当てはめて割合を読む */
function hold(G) {
  const T = G.flatMap((r) => (r.roll ?? []).map(([, , w]) => { const h = r.rolls / 2; const p = w.map((x) => [x[0] / h, x[1] / h]); return { p, on: [1, 2].map((k) => w[k][2] / r.rolls > 0.5), all: (p[0][0] + p[0][1]) / 2 }; }));
  if (!T.length) return;
  const L = T.filter((x) => x.all > 0.05 && x.all < 0.95); const mean = (a) => a.reduce((s, x) => s + x, 0) / a.length;
  const fit = (D) => { const a = mean(D.map((d) => d[0])); const b = mean(D.map((d) => d[1])); return { m: 50 * (a + b), sd: 100 * Math.sqrt(Math.max(0, mean(D.map((d) => (d[0] - a) * (d[1] - b))))), se: 100 * Math.sqrt(mean(D.map((d) => ((d[0] + d[1]) / 2 - (a + b) / 2) ** 2)) / D.length) }; };
  const phi = (z) => { const t = 1 / (1 + 0.2316419 * Math.abs(z)); const q = 0.3989423 * Math.exp((-z * z) / 2) * t * (0.3193815 + t * (-0.3565638 + t * (1.781478 + t * (-1.821256 + t * 1.330274)))); return z > 0 ? 1 - q : q; };
  const near = (f, x) => phi((x - f.m) / f.sd) - phi((-x - f.m) / f.sd);
  const use = fit(L.flatMap((x) => [1, 2].filter((k) => x.on[k - 1]).map((k) => [x.p[k][0] - x.p[0][0], x.p[k][1] - x.p[0][1]]))); const who = fit(L.filter((x) => x.on[0] && x.on[1]).map((x) => [x.p[1][0] - x.p[2][0], x.p[1][1] - x.p[2][1]]));
  // 良いほうを前半で選び、後半で測る（逆も）：選んだ偏りが入らない
  const best = L.filter((x) => x.on[0] || x.on[1]).flatMap((x) => [0, 1].map((h) => { const ks = [1, 2].filter((k) => x.on[k - 1]).sort((a, b) => x.p[b][h] - x.p[a][h]); return x.p[ks[0]][1 - h] - x.p[0][1 - h]; }));
  const wins = L.filter((x) => x.on[0] || x.on[1]).flatMap((x) => [0, 1].map((h) => { const ks = [0, 1, 2].filter((k) => k === 0 || x.on[k - 1]).sort((a, b) => x.p[b][h] - x.p[a][h]); return ks[0] === 0 ? 1 : 0; }));
  console.log(`使うか、取っておくか（勝負がまだ決まっていない ${L.length}手番・1つの道を${G.find((r) => r.rolls).rolls}回）：1人が使う得 平均 ${use.m.toFixed(1)}±${(1.96 * use.se).toFixed(1)}点・本当のばらつき ${use.sd.toFixed(1)}点 → 取っておくほうが良い およそ ${pct(phi(-use.m / use.sd))}・差が3点以内 ${pct(near(use, 3))}`);
  console.log(`　良いほうの人が使う得 ${(100 * mean(best)).toFixed(1)}点・「使わない」が1番に見えた ${pct(mean(wins))}／どっちが使うかで動く勝率 平均 ${(who.sd * Math.sqrt(2 / Math.PI)).toFixed(1)}点（3点以内 ${pct(near(who, 3))}）`);
}
const pct = (x) => `${(100 * x).toFixed(0)}%`;

/** 最小二乗と、その誤差（1.96σ） */
function ols(X, y, ridge = 1e-6) {
  const k = X[0].length; const A = Array.from({ length: k }, (_, i) => Array.from({ length: 2 * k }, (_, j) => (j === i ? ridge : j === k + i ? 1 : 0))); const b = Array(k).fill(0);
  X.forEach((r, n) => { for (let i = 0; i < k; i++) if (r[i]) { for (let j = 0; j < k; j++) A[i][j] += r[i] * r[j]; b[i] += r[i] * y[n]; } });
  for (let i = 0; i < k; i++) { let p = i; for (let j = i + 1; j < k; j++) if (Math.abs(A[j][i]) > Math.abs(A[p][i])) p = j; [A[i], A[p]] = [A[p], A[i]]; const d = A[i][i]; for (let z = 0; z < 2 * k; z++) A[i][z] /= d; for (let j = 0; j < k; j++) if (j !== i && A[j][i]) { const q = A[j][i]; for (let z = 0; z < 2 * k; z++) A[j][z] -= q * A[i][z]; } }
  const V = A.map((r) => r.slice(k)); const w = V.map((r) => r.reduce((s, x, j) => s + x * b[j], 0)); const res = X.reduce((s, r, n) => s + (y[n] - r.reduce((q, x, j) => q + x * w[j], 0)) ** 2, 0) / Math.max(1, X.length - k);
  return { w, V, res, err: (c) => 1.96 * Math.sqrt(Math.max(0, res * c.reduce((s, a, i) => s + a * c.reduce((q, e, j) => q + V[i][j] * e, 0), 0))) };
}

/** 相方チャーム（1人1つ）のまとめ：組ごとの点（出てきた組の平均を 0）・力が付いた割合・合う札1枚の点（charm.gd の MATE_POINT と比べる） */
function lone3(name, G, got, first) {
  const N = G.length; const ALL = DECKS.filter((d) => G.some((r) => r.charm.some((c) => c[0] === `m_${d}`))); const K = ALL.length; const side = (r, f) => [0, 1, 2, 3].reduce((s, p) => s + (p < 2 ? 1 : -1) * f(p), 0); const y = G.map((r) => (r.w === 0 ? 0.5 : -0.5)); const head = (r) => (r.f === 0 ? 1 : -1);
  const has = (r, p, d) => (r.charm[p][0] === `m_${d}` ? 1 : 0); const row = (s) => console.log(s);
  const A = ols(G.map((r) => [...ALL.map((d) => side(r, (p) => has(r, p, d))), head(r)]), y, 1e-3 * N); const mean = ALL.reduce((s, _, i) => s + A.w[i], 0) / K; const w = ALL.map((_, i) => 100 * (A.w[i] - mean)); const e = ALL.map((_, i) => 100 * A.err([...ALL.map((_, j) => (i === j ? 1 : 0) - 1 / K), 0]));
  const F = ols(G.map((r) => [...ALL.map((d) => side(r, (p) => has(r, p, d) * r.fit[p][1])), ...ALL.map((d) => side(r, (p) => has(r, p, d))), side(r, (p) => r.rate[p]), head(r)]), y, 1e-4 * N);
  const lit = Object.fromEntries(ALL.map((d) => [d, G.reduce((s, r) => [s[0] + (r.lit?.[d]?.[0] ?? 0), s[1] + (r.lit?.[d]?.[1] ?? 0)], [0, 0])])); const n = (d) => G.reduce((s, r) => s + r.charm.filter((c) => c[0] === `m_${d}`).length, 0); const cell = (f) => ALL.map((d, i) => String(f(d, i)).padStart(11)).join("");
  row(`${got}／出した駒に力が乗った ${(G.reduce((s, r) => s + r.plus, 0) / N).toFixed(1)}回`);
  row(`　　　　　　　　　　　${cell((d) => d)}`);
  row(`その組の点（勝率）　　${cell((_, i) => `${w[i].toFixed(1)}±${e[i].toFixed(1)}`)}`);
  row(`相方の山に合う札　　　${cell((d) => { const L = G.flatMap((r) => r.charm.flatMap((c, p) => (c[0] === `m_${d}` ? [r.fit[p][1]] : []))); return (L.reduce((a, b) => a + b, 0) / Math.max(1, L.length)).toFixed(1); })}`);
  row(`1戦で合う札を出した　 ${cell((d) => (lit[d][0] / Math.max(1, n(d))).toFixed(1))}`);
  row(`　そのうち力が付いた　${cell((d) => `${((100 * lit[d][1]) / Math.max(1, lit[d][0])).toFixed(0)}%`)}`);
  row(`合う札1枚の点　　　　 ${cell((_, i) => `${(100 * F.w[i]).toFixed(1)}±${(100 * F.err(F.w.map((_, j) => (i === j ? 1 : 0)))).toFixed(1)}`)}　（札の点 1 につき ${(100 * F.w[2 * K]).toFixed(2)}）`);
  return { name, N, first, w: ALL.map((d, i) => [d, w[i]]) };
}

export function report(name, all) {
  const G = all.filter((r) => !r.bad && r.w >= 0); const N = G.length; const av = (f, L = G) => (L.length ? L.reduce((s, r) => s + f(r), 0) / L.length : NaN); const pc = (x) => `${(100 * x).toFixed(0)}%`; const pm = (p, n) => (196 * Math.sqrt((p * (1 - p)) / n)).toFixed(1);
  const first = av((r) => (r.w === r.f ? 1 : 0)); const ts = G.map((r) => r.t).sort((a, b) => a - b);
  console.log(`\n■ ${name}：${N}戦（終わらない ${all.length - N}）`);
  console.log(`手番 平均${av((r) => r.t).toFixed(1)}・まんなか${ts[N >> 1]}・6以下 ${pc(av((r) => (r.t <= 6 ? 1 : 0)))}・14以上 ${pc(av((r) => (r.t >= 14 ? 1 : 0)))}／先攻の勝ち ${(100 * first).toFixed(1)}%±${pm(first, N)}／勝った王の残り ${av((r) => r.life).toFixed(1)}（8割以上のこる ${pc(av((r) => (r.life >= r.max * 0.8 ? 1 : 0)))}）`);
  const got = `もらった札 ${av((r) => r.got.reduce((s, x) => s + x, 0) / 4).toFixed(1)}枚`;
  if (!G[0]?.charm.length) { console.log(got); return { name, N, t: av((r) => r.t), first }; }
  if (G[0].charm[0].length === 1) return lone3(name, G, got, first);
  const U = G.flatMap((r) => r.use.map((x) => ({ id: x[2], d: x[3], own: r.w === x[1] >> 1 ? 1 : 0 }))); const turnsN = G.reduce((s, r) => s + r.t, 0);
  console.log(`使った ${pc(U.length / turnsN)}の手番・そのうち「1枚引く」 ${pc(av((x) => x.d, U))}／出した札に乗った ${av((r) => r.plus).toFixed(1)}回・2つ重なった ${av((r) => r.twice).toFixed(2)}回／合う札 自分用${av((r) => r.fit.reduce((s, x) => s + x[0], 0) / 4).toFixed(1)}枚・相方の山に${av((r) => r.fit.reduce((s, x) => s + x[1], 0) / 4).toFixed(1)}枚／${got}`);
  const ids = [...FIRST, ...FIRST.map((d) => `m_${d}`)]; const X = []; const y = [];
  for (const r of G) { const c = ids.map((id) => [0, 1].map((t) => [0, 1].reduce((s, k) => s + (r.charm[t * 2 + k].includes(id) ? 1 : 0), 0))); X.push([...c.map(([a, b]) => a - b), r.f === 0 ? 1 : -1]); y.push(r.w === 0 ? 0.5 : -0.5); }
  const w = solve(X, y, 1e-3 * N); const mean = w.slice(0, 12).reduce((s, x) => s + x, 0) / 12; const pt = (i) => (100 * (w[i] - mean)).toFixed(1).padStart(6);
  const cnt = ids.map((id) => G.reduce((s, r) => s + r.charm.flat().filter((x) => x === id).length, 0));
  console.log(`組ごとの点（勝率）　　${FIRST.map((d) => d.padStart(7)).join("")}`);
  console.log(`　自分用 点　　　　　 ${FIRST.map((_, i) => pt(i).padStart(7)).join("")}`); console.log(`　相方用 点　　　　　 ${FIRST.map((_, i) => pt(i + 6).padStart(7)).join("")}`);
  console.log(`　選ばれた数 自／相　 ${FIRST.map((_, i) => `${cnt[i]}/${cnt[i + 6]}`.padStart(7)).join("")}`);
  console.log(`　「1枚引く」の割合　 ${FIRST.map((d) => { const L = U.filter((x) => x.id === d || x.id === `m_${d}`); return pc(av((x) => x.d, L)).padStart(7); }).join("")}`);
  // 迷う手番：3つの道（使わない・1人目が使う・2人目が使う）のうち、いちばん良い道と2番目の差
  const Z = G.flatMap((r) => r.road ?? []).map(([no, , a, ona, b, onb]) => { const w3 = [["no", no], ...(ona ? [["a", a]] : []), ...(onb ? [["b", b]] : [])].sort((x, z) => z[1] - x[1]); return { best: w3[0][0], gap: w3.length > 1 ? w3[0][1] - w3[1][1] : 99, two: ona && onb ? Math.abs(a - b) : -1 }; });
  if (Z.length) console.log(`迷う手番（${Z.length}手番）：1番と2番の道の差が3点以内 ${pc(av((x) => (x.gap <= 3 ? 1 : 0), Z))}・はっきり ${pc(av((x) => (x.gap > 3 && x.gap < 99 ? 1 : 0), Z))}・使い道なし ${pc(av((x) => (x.gap === 99 ? 1 : 0), Z))}／使わないのが1番 ${pc(av((x) => (x.best === "no" && x.gap < 99 ? 1 : 0), Z))}／2人とも使い道がある ${pc(av((x) => (x.two >= 0 ? 1 : 0), Z))}、そのうち「どっちが？」の差が3点以内 ${pc(av((x) => (x.two <= 3 ? 1 : 0), Z.filter((x) => x.two >= 0)))}`);
  hold(G);
  // 合う札1枚の値打ち：札の点（同じ物差し）をそろえたとき、合う札が1枚多いと勝率が何点動くか。charm.gd の FIT_POINT と比べる
  const F = []; for (const r of G) { const side = (f) => [0, 1, 2, 3].reduce((s, p) => s + (p < 2 ? 1 : -1) * f(p), 0); F.push([...ids.map((id, i) => side((p) => (r.charm[p].includes(id) ? r.fit[p][i < 6 ? 0 : 1] : 0))), ...ids.map((id) => side((p) => (r.charm[p].includes(id) ? 1 : 0))), side((p) => r.rate[p]), r.f === 0 ? 1 : -1]); }
  const q = solve(F, y, 1e-4 * N); const each = (i) => (100 * q[i]).toFixed(2).padStart(7);
  console.log(`　合う札1枚の点 自分用 ${FIRST.map((_, i) => each(i)).join("")}\n　合う札1枚の点 相方用 ${FIRST.map((_, i) => each(i + 6)).join("")}　（札の点 1 につき ${(100 * q[24]).toFixed(2)}）`);
  console.log(`　合う札の枚数 自／相 ${FIRST.map((d) => { const m = (id, k) => { const L = G.flatMap((r) => r.charm.flatMap((c, p) => (c.includes(id) ? [r.fit[p][k]] : []))); return (L.reduce((a, b) => a + b, 0) / Math.max(1, L.length)).toFixed(1); }; return `${m(d, 0)}/${m(`m_${d}`, 1)}`.padStart(9); }).join("")}`);
  return { name, N, t: av((r) => r.t), first, w: ids.map((id, i) => [id, 100 * (w[i] - mean)]) };
}

if (!isMainThread) {
  const { o, v, file } = workerData; const R = await open({ bundle: file });
  parentPort.on("message", (s) => { if (s === null) return parentPort.close(); let rows; try { rows = table(R, o, v, s); } catch (e) { rows = [{ bad: 1, seed: s, error: e.stack }]; } parentPort.postMessage(rows); });
  parentPort.postMessage(null);
} else if (process.argv[1] && path.resolve(process.argv[1]) === HERE) {
  os.setPriority(os.constants.priority.PRIORITY_BELOW_NORMAL);      // その PC を使っている人の邪魔をしない
  const o = args(process.argv.slice(2));
  if (o.read) { const rows = o.read.split(",").flatMap((f) => fs.readFileSync(f, "utf8").trim().split("\n").map((x) => JSON.parse(x))); if (o.vs !== "") duel(o.v.replace(/:$/, ""), o.vs, rows); else report(o.v.replace(/:$/, ""), rows); process.exit(0); }
  const dir = path.resolve(o.bundles || o.make || path.join(ROOT, "qa/botlab/charm")); fs.mkdirSync(dir, { recursive: true });
  const files = o.list.map((v) => (o.bundles ? path.join(dir, `${v.name}.mjs`) : bundleOf(v, dir, o.vs, o.look || o.roll)));
  if (o.make) { console.log(files.join("\n")); process.exit(0); }
  console.log(`${o.pattern} mode=${o.mode} ${o.brain} 種 ${o.from}〜${o.from + o.n - 1} ${o.set}`);
  for (let q = 0; q < o.list.length; q++) {
    const v = o.list[q]; const rows = []; let next = 0; const t0 = Date.now();
    await Promise.all(Array.from({ length: Math.min(o.workers, o.n) }, () => new Promise((ok, ng) => { const w = new Worker(HERE, { workerData: { o, v, file: files[q] } }); w.on("message", (m) => { if (m) rows.push(...m); w.postMessage(next < o.n ? o.from + next++ : null); }); w.on("error", ng); w.on("exit", ok); })));
    const e = rows.find((r) => r.error); if (e) console.log(`止まった卓：種 ${e.seed} ${e.error.slice(0, 600)}`);
    const loop = rows.filter((r) => r.last); if (loop.length) console.log(`山づくりが終わらない卓 ${loop.length}：種 ${loop.slice(0, 8).map((r) => r.seed).join("・")}／最後の手 ${loop[0].last.join(" ")}`);
    if (o.vs !== "") duel(v.name, o.vs, rows); else report(`${v.name}${v.table.length + v.rule.length ? `（${[...v.table, ...v.rule].join("・")}）` : ""}`, rows); console.log(`${((Date.now() - t0) / 1000) | 0}秒`);
    if (o.out) { fs.mkdirSync(o.out, { recursive: true }); fs.writeFileSync(path.join(o.out, `${v.name}.jsonl`), rows.map((r) => JSON.stringify(r)).join("\n") + "\n"); }
  }
}
