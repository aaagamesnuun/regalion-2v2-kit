// 目（eye.mjs）を持った早指しどうしの自己対戦。eye_train.py が子として動かし、1行1つの JSON で頼む（--serve）。
//   {"cmd":"spec","patterns":[…],"out":"spec.json","old":"前の spec.json"?}                 目の設計を書く
//   {"cmd":"play","spec":"spec.json","w":"今の重み","past":["前の重み",…],"out":"d.bin","seed":1,"games":20000,"heat":0.2,"patterns":[…],"mix":{…}}
//   {"cmd":"decks","patterns":[…],"n":200,"out":"decks.json"}                               二番勝負の山は組むのが遅い（1組 0.2 秒）ので、先に作り置く
//   {"cmd":"pools","pattern":"night_k","n":2000,"from":1,"out":"p.json"}                     二番勝負の開封（4人ぶん）。札は box の並びの番号
//   {"cmd":"games","spec":…,"w":重み,"pattern":…,"build":"swap","rules":{…},"list":"g.bin","n":試合の数,"out":"r.bin"}   渡した山どおりに早指しで打つ。list＝試合ごとに [種, 二番勝負の何戦目か, 山 4×20（box の番号。1000 を足すと箔つき）] の Int32。out＝Float32 の表（列は measure.mjs の GAME）と、札ごとの 1 引いた・2 使った（Uint8 4×20）
//   {"cmd":"first","spec":…,"cases":[{"pattern":…,"build":…,"rules":{…},"a":重みか old・yomi・max・learned}],"n":2000,"from":1}   決まりごとの先攻の勝率
//   どの頼みにも "patch":"nk083.cost=3/rule.coins=1"（tools/balance と同じ書き方）を付けると、札の数字を替えた箱で動く
//   {"cmd":"twist","patterns":[…],"k":2,"seed":1,"rate":0.5}   札の数字をでたらめに振った「もしもの箱」（night_k@1 など）の中身を作る。答えの twists を spec・play に渡すと、その箱も混ぜて打つ
//   {"cmd":"duel","spec":"spec.json","a":"重み","b":"yomi|old|重み","patterns":[…],"builds":["preset"],"from":1,"pairs":50}
// 答えも1行の JSON（ok:true と、かかった秒・試合の数・勝率など）。
// 盤の記録（play の out）：頭に JSON の長さ（u32）と、並びの名前・型・長さ。続けて数。読む側は eye_train.py の load
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import { fileURLToPath } from "node:url";
import { open, usePattern } from "../gd2js/play.mjs";
import { match } from "./duel.mjs";
import { Eye, Quick, makeSpec, readWeights } from "./eye.mjs";
import { GAME, open_packs, watch } from "./measure.mjs";

const LINE = 40; // 1戦ぶんの読みの長さ（boxlib.LINE と同じ）
const rand = (seed) => () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const LAMBDA = 0.95;

/** 伸びる並び */
class Buf {
  constructor(T, n = 1 << 16) { this.T = T; this.a = new T(n); this.n = 0; }
  push(v) { if (this.n === this.a.length) this.grow(1); this.a[this.n++] = v; }
  put(src, k) { if (this.n + k > this.a.length) this.grow(k); for (let i = 0; i < k; i++) this.a[this.n++] = src[i]; }
  grow(k) { const b = new this.T(Math.max(this.a.length * 2, this.n + k)); b.set(this.a); this.a = b; }
  cut() { return this.a.slice(0, this.n); }
}

class Rec {
  constructor() { this.al = new Buf(Uint8Array); this.a = new Buf(Uint16Array); this.dl = new Buf(Uint8Array); this.d = new Buf(Uint16Array); this.nu = new Buf(Uint8Array); this.ul = new Buf(Uint8Array); this.u = new Buf(Uint16Array); this.x = new Buf(Float32Array); this.y = new Buf(Float32Array); this.p = new Buf(Uint8Array); this.pat = new Buf(Uint8Array); this.z = new Buf(Uint8Array); }
  /** いま目が見ている盤を1行足す。y と z はあとで入れる */
  add(eye, p, pat) {
    this.al.push(eye.na); this.a.put(eye.a, eye.na); this.dl.push(eye.nd); this.d.put(eye.d, eye.nd); this.nu.push(eye.nu);
    let r = 0; for (let k = 0; k < eye.nu; k++) { this.ul.push(eye.ue[k] - r); r = eye.ue[k]; } this.u.put(eye.u, r);
    this.x.push(eye.xe); this.y.push(0); this.p.push(p); this.pat.push(pat); this.z.push(0);
    return this.y.n - 1;
  }
}

/** 箱・作り方・決まりの上書きを使う状態にする。patch（札の数字の替え）は、替わった時だけ当て直す。戻り値は usePattern と同じ */
function entrance(R, changed = () => {}) {
  const Core = R.lib["tools/balance/core.gd"]; let on = null;
  return (j, build, rules = {}) => {
    const key = j.patch ? `${j.pattern}|${j.patch}` : "";
    if (on && on.key !== key) { Core.patch_off(on.keep); on = null; changed(); }
    const p = j.patch ? Core.parse(j.patch) : null; if (j.patch && R.rt.$dempty(p)) throw new Error(`変更の書き方が読めない：${j.patch}`);
    const u = usePattern(R, j.pattern, build, { ...(p?.rules ?? {}), ...rules });
    if (p && !on) { const wrong = Core.wrong_of({ pattern: j.pattern }, [j.patch], [], []); if (wrong) throw new Error(wrong); on = { key, keep: Core.patch_on(p.cards) }; changed(); }
    return u;
  };
}

/** 「night_k@1」→ 元の箱と、当てる変更。ふつうの箱はそのまま */
const real_of = (p) => p.split("@")[0];
const twisted = (p, twists) => (p.includes("@") ? { pattern: real_of(p), alias: p, patch: twists[p] } : { pattern: p });

/** 札の数字（コスト・攻撃・体力・効果の数）と言葉をでたらめに少し変える書き方を作る */
function twist(R, rnd, rate) {
  const C = R.Cards; const list = []; const pick = (a) => a[Math.floor(rnd() * a.length)]; const kws = [...new Set(C.box().flatMap((id) => C.get_card(id).kw))];
  const move = (v, lo, big) => Math.max(lo, v + pick(big ? [-2, -1, -1, 1, 1, 2] : [-1, 1]));
  for (const id of C.box()) {
    if (rnd() > rate) continue;
    const c = C.get_card(id); const at = (k, v) => list.push(`${id}.${k}=${v}`);
    if (rnd() < 0.4) at("cost", move(c.cost, 0, false));
    if (c.kind === "m") {
      if (rnd() < 0.5) at("atk", move(c.atk, 0, true));
      if (rnd() < 0.5) at("hp", move(c.hp, 1, true));
      if (kws.length && rnd() < 0.25) at("kw", (c.kw.length && rnd() < 0.5 ? c.kw.slice(1) : [...new Set([...c.kw, pick(kws)])]).join("|"));
    }
    for (const k in c) if (Array.isArray(c[k]) && !["kw", "trigs", "inline_conds", "play_context"].includes(k)) c[k].forEach((op, i) => { if (Array.isArray(op)) op.forEach((v, j) => { if (j > 0 && typeof v === "number" && v > 0 && rnd() < 0.5) at(`${k}.${i}.${j}`, move(v, 1, v > 2)); }); });
  }
  return list.join("/");
}

async function runner(o) {
  const R = await open({ bundle: o.bundle });
  let spec = null; let specFile = ""; const eyes = new Map();
  const eyeOf = (f) => { let e = eyes.get(f); if (!e) { e = new Eye(R, spec, readWeights(f)); eyes.set(f, e); } return e; };
  const decks = fs.existsSync(o.decks) ? JSON.parse(fs.readFileSync(o.decks, "utf8")) : {};
  const minds = new Map(); const mind = (n) => { if (n === "old") return null; const k = `${n}@${R.Cards.pool_id()}`; if (!minds.has(k)) { R.ready(); minds.set(k, R.lib[{ yomi: "src/tag/bot_yomi.gd", max: "src/tag/bot_max.gd", learned: "src/tag/bot_learned.gd" }[n]].$new()); } return minds.get(k); };

  /** 1試合。bots＝チームごとの {q: Quick, rec: 記録するか} か {m: ふつうのボット} */
  const game = (u, p, bots, rec, pat, rnd, wild) => {
    const g = R.Game.$new(); g.log_on = false; g.setup(p.seed, p.decks, u.over); if (p.series) g.s.series_game = p.series;
    const steps = [[], []]; // チームごとの [行, 見込み]
    for (let n = 0; !g.s.over && n < 200; n++) {
      const t = g.s.turn_team; const seats = [t * 2, t * 2 + 1]; const b = bots[t];
      if (!b.q) {
        b.m?.forget();
        for (let i = 0; i < 60; i++) { const a = b.m ? b.m.best(g, seats) : R.Bot.best(g, seats); if (R.rt.$dempty(a) || !R.Bot.apply(g, a)) break; R.Bot.settle(g); }
      } else {
        const q = b.q;
        for (let i = 0; i < 60 && !g.s.over; i++) {
          let a = q.best(g, seats); const odd = wild > 0 && rnd() < wild && q.acts.length > 1;
          if (b.rec) { q.eye.scan(g, t, false, true); steps[t].push([rec.add(q.eye, 0, pat), q.back, odd]); }
          if (odd) a = q.acts[Math.floor(rnd() * q.acts.length)];
          if (a === null || !R.Bot.apply(g, a)) break;
          R.Bot.settle(g);
        }
        if (!g.s.over && b.rec) { q.eye.scan(g, t, true, true); steps[t].push([rec.add(q.eye, 1, pat), -1, false]); }
      }
      if (!g.s.over) g.end_turn();
    }
    const w = g.s.over ? g.s.winner : -1;
    for (let t = 0; t < 2; t++) {
      const z = w < 0 ? 0.5 : w === t ? 1 : 0; let next = z; let ahead = z;
      for (let i = steps[t].length - 1; i >= 0; i--) {
        const [k, back, odd] = steps[t][i];
        // 手番の途中の盤：その盤から見えた手の見込み（back）と、そのあとの成り行きを混ぜる。終える直前の盤：次の自分の手番の頭の見込みと混ぜる
        // でたらめに打った手（odd）のあとの成り行きは、その盤の値打ちに数えない
        const y = odd ? back : (1 - LAMBDA) * (back >= 0 ? back : ahead) + LAMBDA * next;
        rec.y.a[k] = y; rec.z.a[k] = z * 2; next = y; if (back >= 0) ahead = back;
      }
    }
    return { w, f: g.s.first, t: g.s.turn_no, fat: g.s.seats.some((x) => x.fatigue > 0) ? 1 : 0 };
  };

  const deal = (j, u, seed) => {
    if (u.build === "swap" && decks[j.pattern]?.length) { const d = decks[j.pattern]; const four = d[seed % d.length]; const i = seed & 1; const [[a, b], [c, e]] = R.Series.pairings_two()[i].teams; return { seed: seed + 7919, decks: [four[a], four[b], four[c], four[e]], series: i + 1 }; }
    return match(R, u, seed);
  };

  const enter = entrance(R, () => { for (const e of eyes.values()) { e.info.clear(); e.decks.clear(); } });

  return (j) => {
    if (j.kind === "decks") { const u = enter(j, "swap"); return { pattern: j.pattern, decks: Array.from({ length: j.n }, (_, i) => R.decks_of(j.seed + i, "swap", u.over)) }; }
    if (j.kind === "pools") { const u = enter(j, "swap"); const at = new Map(R.Cards.box().map((c, i) => [c, i])); return { i: j.i, pools: Array.from({ length: j.n }, (_, i) => open_packs(R, j.seed + i, u.over).map((h) => h.map((c) => { const b = R.Cards.base_of(c); return at.get(b) + (b === c ? 0 : 1000); }))) }; }
    if (j.spec !== specFile) { specFile = j.spec; spec = JSON.parse(fs.readFileSync(j.spec, "utf8")); eyes.clear(); }
    const u = enter(j, j.build, j.rules ?? {}); const pool = R.Cards.pool_id() + (j.alias ? j.alias.slice(j.pattern.length) : ""); let rnd0 = rand(j.seed * 31 + 7); const rnd = () => rnd0();
    for (const f of [...eyes.keys()]) if (!j.files.includes(f)) eyes.delete(f);
    const quick = (f, heat) => { const e = eyeOf(f); e.use(pool); return new Quick(R, e, rnd, heat); };
    if (j.kind === "games") {
      const box = R.Cards.box(); const buf = new Int32Array(j.n * 82); const fd = fs.openSync(j.list, "r"); fs.readSync(fd, new Uint8Array(buf.buffer), 0, buf.byteLength, j.i * 328); fs.closeSync(fd);
      const K = GAME.length; const rows = new Float32Array(j.n * K); const seen = new Uint8Array(j.n * 80); const line = new Float32Array(j.line ? j.n * LINE : 0).fill(NaN); const q = [quick(j.w, j.heat ?? 0), quick(j.w1 ?? j.w, j.heat ?? 0)];
      for (let i = 0; i < j.n; i++) {
        const four = [0, 1, 2, 3].map((k) => Array.from(buf.subarray(i * 82 + 2 + k * 20, i * 82 + 22 + k * 20), (c) => (c >= 1000 ? `${box[c - 1000]}+` : box[c])));
        rnd0 = rand(buf[i * 82] * 31 + 7); const g = R.Game.$new(); g.log_on = false; g.setup(buf[i * 82], four, u.over); if (buf[i * 82 + 1]) g.s.series_game = buf[i * 82 + 1];
        watch(R, g, q, four, rows.subarray(i * K, i * K + K), seen.subarray(i * 80, i * 80 + 80), j.line ? line.subarray(i * LINE, i * LINE + LINE) : null);
      }
      return { i: j.i, n: j.n, arr: { rows, seen, line } };
    }
    if (j.kind === "first") {
      let first = 0; let turns = 0; let fat = 0;
      for (let i = 0; i < j.n; i++) { const p = deal(j, u, j.seed + i); const b = j.a.includes(".") ? { q: quick(j.a, 0) } : { m: mind(j.a) }; const r = game(u, p, [b, b], null, 0, rnd, 0); first += r.w < 0 ? 0.5 : r.w === r.f ? 1 : 0; turns += r.t; fat += r.fat; }
      return { k: j.k, n: j.n, first, turns, fat };
    }
    if (j.kind === "duel") {
      const out = [];
      for (let i = 0; i < j.n; i++) {
        const p = deal(j, u, j.seed + i); let pt = 0;
        for (let side = 0; side < 2; side++) {
          const mk = (x) => (x.includes(".") ? { q: quick(x, 0) } : { m: mind(x) }); const bots = []; bots[side] = mk(j.a); bots[1 - side] = mk(j.b);
          const r = game(u, p, bots, null, 0, rnd, 0); pt += r.w < 0 ? 0.25 : r.w === side ? 0.5 : 0;
        }
        out.push(pt);
      }
      return { pattern: j.pattern, build: j.build, pts: out };
    }
    const rec = new Rec(); let first = 0; let turns = 0; let won = 0; let len = 0;
    for (let i = 0; i < j.n; i++) {
      const p = deal(j, u, j.seed + i); const me = { q: quick(j.w, j.heat), rec: true }; const self = j.foe === "self";
      const foe = self ? { q: me.q, rec: true } : j.foe.includes(".") ? { q: quick(j.foe, j.heat) } : { m: mind(j.foe) };
      const side = i & 1; const bots = []; bots[side] = me; bots[1 - side] = foe;
      const r = game(u, p, bots, rec, j.pat, rnd, j.wild); first += r.w === r.f ? 1 : 0; turns += r.t; won += r.w === side ? 1 : 0; len++;
    }
    const arr = {}; for (const k of Object.keys(rec)) arr[k] = rec[k].cut();
    return { pattern: j.alias ?? j.pattern, foe: j.foe, n: len, first, turns, won, arr };
  };
}

if (isMainThread) {
  const o = { bundle: "", decks: "", workers: 4, nice: 0 };
  for (const s of process.argv.slice(2)) { const m = /^--([\w-]+)(?:=(.*))?$/s.exec(s); if (m && m[1] in o) o[m[1]] = typeof o[m[1]] === "number" ? Number(m[2]) : path.resolve(m[2]); }
  const all = Array.from({ length: o.workers }, () => new Worker(fileURLToPath(import.meta.url), { workerData: { selfplay: o } }));
  let next = () => null; let got = () => {}; let left = 0; let done = null; const idle = new Set();
  const give = (w) => { const j = next(); if (j) { left++; idle.delete(w); w.postMessage(j); } else { idle.add(w); if (left === 0 && done) { const d = done; done = null; d(); } } };
  for (const w of all) { w.on("message", (m) => { if (m !== "ready") { left--; got(m); } give(w); }); w.on("error", (e) => { console.error(e); process.exit(1); }); }
  const work = (jobs, f) => new Promise((ok) => { let i = 0; next = () => (i < jobs.length ? jobs[i++] : null); got = f; done = ok; for (const w of [...idle]) give(w); });

  const cmds = {
    async spec(q) { const R = await open({ bundle: o.bundle }); const enter = entrance(R); const s = makeSpec(R, q.patterns, (_, p, b) => enter({ ...(q.patch ? { patch: q.patch } : {}), ...twisted(p, q.twists) }, b), match, q.old ? JSON.parse(fs.readFileSync(q.old, "utf8")) : null); fs.writeFileSync(q.out, JSON.stringify(s)); return { rows: s.rows, cards: s.cards.length }; },
    async twist(q) {
      const R = await open({ bundle: o.bundle }); const out = {}; const rnd = rand(q.seed ?? 1);
      for (const p of q.patterns) { usePattern(R, p, "preset"); for (let k = 1; k <= q.k; k++) out[`${p}@${k}`] = twist(R, rnd, q.rate ?? 0.5); }
      return { twists: out };
    },
    async decks(q) {
      const R0 = await open({ bundle: o.bundle }); const jobs = []; const out = {};
      for (const pattern of q.patterns) if (R0.Patterns.builds_of(pattern).includes("swap")) for (let i = 0; i < q.n; i += 5) jobs.push({ kind: "decks", patch: q.patch, pattern, seed: (q.from ?? 500001) + i, n: Math.min(5, q.n - i) });
      await work(jobs, (m) => (out[m.pattern] ??= []).push(...m.decks)); fs.writeFileSync(q.out, JSON.stringify(out));
      return { made: Object.fromEntries(Object.entries(out).map(([k, v]) => [k, v.length])) };
    },
    async play(q) {
      const R0 = await open({ bundle: o.bundle }); const files = [q.w, ...q.past]; const jobs = []; const rnd = rand(q.seed); const per = q.per ?? 24; let seed = q.seed;
      while (jobs.length * per < q.games) {
        const pat = Math.floor(rnd() * q.patterns.length); const what = { patch: q.patch, ...twisted(q.patterns[pat], q.twists) }; const bs = R0.Patterns.builds_of(what.pattern);
        const x = rnd(); const build = x < 0.4 ? "any" : bs.includes("swap") && x < 0.7 ? "swap" : bs.includes("preset") ? "preset" : "any";
        const y = rnd(); const mix = q.mix ?? { past: 0.2, old: 0.03, yomi: 0.03 };
        const foe = y < mix.past && q.past.length ? q.past[Math.floor(rnd() * q.past.length)] : y < mix.past + mix.old ? "old" : y < mix.past + mix.old + mix.yomi ? "yomi" : "self";
        const rules = rnd() < (q.vary ?? 0.25) ? { coins: Math.floor(rnd() * 3), hand_second: 3 + Math.floor(rnd() * 3), life: [20, 25, 30][Math.floor(rnd() * 3)] } : {};
        jobs.push({ kind: "play", ...what, spec: q.spec, files, w: q.w, foe, pat, build, rules, seed, n: per, heat: q.heat, wild: q.wild ?? 0.01 }); seed += per;
      }
      const parts = []; const st = {};
      await work(jobs, (m) => { parts.push(m.arr); const s = (st[m.pattern] ??= { n: 0, first: 0, turns: 0 }); s.n += m.n; s.first += m.first; s.turns += m.turns; const f = (st[`foe:${m.foe.includes(".") ? "past" : m.foe}`] ??= { n: 0, won: 0 }); f.n += m.n; f.won += m.won; });
      const order = []; const chunks = [];
      for (const k of Object.keys(parts[0])) { const n = parts.reduce((s, p) => s + p[k].length, 0); const all = new parts[0][k].constructor(n); let i = 0; for (const p of parts) { all.set(p[k], i); i += p[k].length; } order.push([k, all.constructor.name, n]); const b = Buffer.from(all.buffer); chunks.push(b, Buffer.alloc((8 - (b.length % 8)) % 8)); }
      const head = Buffer.from(JSON.stringify({ order, seed })); const pad = Buffer.alloc((8 - ((4 + head.length) % 8)) % 8); const len = Buffer.alloc(4); len.writeUInt32LE(head.length + pad.length);
      fs.writeFileSync(q.out + ".tmp", Buffer.concat([len, head, pad.fill(32), ...chunks])); fs.renameSync(q.out + ".tmp", q.out);
      return { games: jobs.length * per, rows: order.find((x) => x[0] === "y")[2], seed, st };
    },
    async pools(q) {
      const jobs = []; const out = []; for (let i = 0; i < q.n; i += 20) jobs.push({ kind: "pools", patch: q.patch, pattern: q.pattern, seed: q.from + i, i, n: Math.min(20, q.n - i) });
      await work(jobs, (m) => m.pools.forEach((p, k) => (out[m.i + k] = p)));
      const R0 = await open({ bundle: o.bundle }); const u = entrance(R0)(q, "swap"); const C = R0.Cards;
      const cards = C.box().map((id) => { const c = C.get_card(id); return { id, name: c.name, kind: c.kind, cost: c.cost, atk: c.atk, hp: c.hp, kw: c.kw.map((k) => C.kw_name(k)), text: c.text, rarity: C.rarity(id), color: C.color(id), rate: C.rate(id), side: (C.sides().find((x) => x.cards.includes(id)) || { name: "" }).name }; });
      fs.writeFileSync(q.out, JSON.stringify({ pattern: q.pattern, name: R0.Patterns.get_def(q.pattern).name, colors: R0.Build.colors_of("swap", u.over), curve: C.bot_curve(), rules: u.rules, cards, pools: out }));
      return { n: out.length, cards: cards.length };
    },
    /** 先攻の勝率・長さ・山切れ。cases＝[{pattern, build, rules, a: 重みか old・yomi・max・learned, n?}…] */
    async first(q) {
      const jobs = []; const out = q.cases.map((c) => ({ ...c, n: 0, first: 0, turns: 0, fat: 0 })); const files = [...new Set(q.cases.map((c) => c.a).filter((x) => x.includes(".")))];
      q.cases.forEach((c, k) => { const n = c.n ?? q.n; const per = c.a.includes(".") ? 50 : 4; for (let i = 0; i < n; i += per) jobs.push({ kind: "first", k, patch: q.patch, spec: q.spec, files, pattern: c.pattern, build: c.build, rules: c.rules, a: c.a, seed: q.from + i, n: Math.min(per, n - i) }); });
      await work(jobs, (m) => { const x = out[m.k]; x.n += m.n; x.first += m.first; x.turns += m.turns; x.fat += m.fat; });
      return { rows: out.map((x) => ({ ...x, first: +(100 * x.first / x.n).toFixed(1), turns: +(x.turns / x.n).toFixed(1), fat: +(100 * x.fat / x.n).toFixed(1) })) };
    },
    async games(q) { // list64 で頼むと、ファイルを使わず中身を行き来させる（herd.py。遠くの PC 用）
      if (q.list64) { q.list = path.join(os.tmpdir(), `herd_${process.pid}.bin`); fs.writeFileSync(q.list, Buffer.from(q.list64, "base64")); }
      const K = GAME.length; const rows = new Float32Array(q.n * K); const seen = new Uint8Array(q.n * 80); const line = new Float32Array(q.line ? q.n * LINE : 0); const jobs = []; const per = q.per ?? 50; const files = [q.w, q.w1].filter(Boolean);
      for (let i = 0; i < q.n; i += per) jobs.push({ kind: "games", line: q.line, patch: q.patch, spec: q.spec, files, w: q.w, w1: q.w1, heat: q.heat, pattern: q.pattern, build: q.build ?? "swap", rules: q.rules, list: q.list, seed: i, i, n: Math.min(per, q.n - i) });
      await work(jobs, (m) => { rows.set(m.arr.rows, m.i * K); seen.set(m.arr.seen, m.i * 80); if (q.line) line.set(m.arr.line, m.i * LINE); });
      const all = Buffer.concat([Buffer.from(rows.buffer), Buffer.from(seen.buffer), Buffer.from(line.buffer)]); if (q.list64) { fs.rmSync(q.list); return { n: q.n, cols: GAME, out64: all.toString("base64") }; }
      fs.writeFileSync(q.out, all); return { n: q.n, cols: GAME };
    },
    async duel(q) {
      const jobs = []; const files = [q.a, q.b].filter((x) => x.includes(".")); const per = q.per ?? 5;
      for (const pattern of q.patterns) for (const build of q.builds) for (let i = 0; i < q.pairs; i += per) jobs.push({ kind: "duel", patch: q.patch, rules: q.rules, spec: q.spec, files, a: q.a, b: q.b, pattern, build, seed: q.from + i, n: Math.min(per, q.pairs - i) });
      const by = {}; await work(jobs, (m) => (by[m.pattern] ??= []).push(...m.pts));
      const sum = (x) => { const n = x.length; const m = x.reduce((a, b) => a + b, 0) / n; return [+(100 * m).toFixed(1), +(196 * Math.sqrt(x.reduce((a, b) => a + (b - m) ** 2, 0) / Math.max(1, n - 1) / n)).toFixed(1), n]; };
      return { all: sum(Object.values(by).flat()), by: Object.fromEntries(Object.entries(by).map(([k, v]) => [k, sum(v)])) };
    },
  };
  if (o.nice) os.setPriority(os.constants.priority.PRIORITY_BELOW_NORMAL);
  for await (const line of readline.createInterface({ input: process.stdin })) {
    if (!line.trim()) continue;
    const q = JSON.parse(line); const t0 = performance.now();
    try { const r = await cmds[q.cmd](q); console.log(JSON.stringify({ ok: true, cmd: q.cmd, sec: +((performance.now() - t0) / 1000).toFixed(1), ...r })); } catch (e) { console.log(JSON.stringify({ ok: false, cmd: q.cmd, error: String(e.stack ?? e) })); }
  }
  process.exit(0);
} else if (workerData?.selfplay) {
  const run = await runner(workerData.selfplay);
  parentPort.on("message", (j) => { const r = run(j); parentPort.postMessage(r, r.arr ? Object.values(r.arr).map((x) => x.buffer) : []); });
  parentPort.postMessage("ready");
}
