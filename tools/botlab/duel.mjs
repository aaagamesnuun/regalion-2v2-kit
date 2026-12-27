// ボットどうしの直接対決（変換した JS で並列に）。同じ種・同じ山で側を入れ替えて2戦＝1組。
//   node tools/botlab/duel.mjs --a="max;max:now_w=0.4" --b=yomi --patterns=night_k,v040 --seed-from=1 --pairs=100 --workers=8 [--build=preset] [--out=記録.jsonl]
//   ボットの書き方：名前[:変数=値,…]。名前は old・yomi・max・learned（本編の最強。src/tag/eye.bin の目）・fast（本編の早指し）と、.gd の道（変換に入っている物）。変数 w=<重みの.json> で learn.mjs の重みを、eye=<目の重み .bin>（同じフォルダに spec.json）で eye_train.py の目を使う（max だけ）。quick:eye=… は先読みしない早指し。a は ; で並べると、同じ種で全部を b と戦わせる
//   変換だけ：--bundle-only（束の道を出す）。ほかの PC へは tools/gd2js・tools/botlab と束を写し、--bundle=<束> で回す
// 数の読み方：点＝勝ち 1・引き分け 0.5 の平均。±は組を1つと数えた 95% の幅。
import fs from "node:fs";
import path from "node:path";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import { fileURLToPath } from "node:url";
import { ensure, entriesOf, ROOT } from "../gd2js/convert.mjs";
import { open, plan, turn, usePattern } from "../gd2js/play.mjs";
import { Eye, Quick, readWeights } from "./eye.mjs";

const NAMES = { old: null, yomi: "src/tag/bot_yomi.gd", max: "src/tag/bot_max.gd", learned: "src/tag/bot_learned.gd", fast: "src/tag/bot_quick.gd" };
const FILES = new Map();
/** 覚えた重み（learn.mjs が書く {pattern: {s, e}}） */
const weights = (f) => { if (!FILES.has(f)) FILES.set(f, JSON.parse(fs.readFileSync(f, "utf8"))); return FILES.get(f); };

function args() {
  const o = { a: "max", b: "yomi", patterns: "night_k", build: "preset", from: 1, pairs: 10, workers: 1, out: "", bundle: "", extra: "", only: false };
  for (const s of process.argv.slice(2)) {
    if (s === "--bundle-only") { o.only = true; continue; }
    const m = /^--([\w-]+)=(.*)$/s.exec(s);
    const k = m && ({ "seed-from": "from" }[m[1]] ?? m[1]);
    if (!m || !(k in o)) throw new Error(`知らない引数 ${s}`);
    o[k] = typeof o[k] === "number" ? Number(m[2]) : m[2];
  }
  return o;
}

export function maker(R, spec) {
  const [name, sets = ""] = spec.split(/:(.*)/s);
  if (name === "old") return () => null;
  let file = ""; let eyeFile = "";
  const kvs = sets.split(",").filter((x) => { if (x.startsWith("w=")) file = x.slice(2); if (x.startsWith("eye=")) eyeFile = x.slice(4); return x && !/^(w|eye)=/.test(x); });
  let eye = null;
  if (eyeFile) { const f = path.join(path.dirname(eyeFile), "spec.json"); eye = new Eye(R, JSON.parse(fs.readFileSync(f, "utf8")), readWeights(eyeFile)); }
  if (name === "quick") { let s = 1; const rnd = () => { s = (Math.imul(s, 1103515245) + 12345) & 0x7fffffff; return s / 0x80000000; }; return () => { eye.use(R.Cards.pool_id()); const q = new Quick(R, eye, rnd, 0); return { forget() {}, best: (g, seats) => q.best(g, seats) ?? {} }; }; }
  const S = R.lib[NAMES[name] ?? name];
  if (!S) throw new Error(`知らないボット ${name}`);
  const kv = kvs.map((x) => { const [k, v] = x.split("="); return [k, v === "true" ? true : v === "false" ? false : Number(v)]; });
  const make = (pattern = "") => { if (pattern) R.ready(); const b = S.$new(); if (file && pattern) { const w = weights(file)[pattern] ?? weights(file)["*"]; if (!w) throw new Error(`${file} に ${pattern} の重みが無い`); b.ws = w.s; b.we = w.e; } if (eye && pattern) { eye.use(R.Cards.pool_id()); b.eye = eye; } for (const [k, v] of kv) { if (!(k in b) || Number.isNaN(v)) throw new Error(`${name} に無い変数か、読めない値：${k}`); b[k] = v; } return b; };
  make();
  return make;
}

/** 種1つの試合の山と種。preset は本編と同じく名前で渡す（中身は公開。並びで渡すと「作った山」の扱いになる） */
export function match(R, u, seed) {
  const p = plan(R, seed, u.build, u.over)[0];
  if (u.build === "preset") { const ps = R.Cards.presets(); p.decks = [0, 1, 2, 3].map((c) => ps[(c % 2) % ps.length]); }
  return p;
}

async function runner(o) {
  const R = await open({ bundle: o.bundle });
  const as = o.a.split(";");
  const mk = new Map([...as, o.b].map((s) => [s, maker(R, s)]));
  return ({ a, pattern, seed }) => {
    const u = usePattern(R, pattern, o.build);
    const p = match(R, u, seed);
    const games = [0, 1].map((side) => {
      const minds = [null, null];
      minds[side] = mk.get(a)(pattern); minds[1 - side] = mk.get(o.b)(pattern);
      const g = R.Game.$new(); g.log_on = false;
      g.setup(p.seed, p.decks, u.over); if (p.series) g.s.series_game = p.series;
      const ms = [0, 0]; const nt = [0, 0]; let max = 0; let n = 0;
      while (!g.s.over && n++ < 200) {
        const t = g.s.turn_team; const t0 = performance.now();
        turn(R, g, t, minds[t]);
        const d = performance.now() - t0; const who = t === side ? 0 : 1;
        ms[who] += d; nt[who]++; if (who === 0 && d > max) max = d;
      }
      return { pt: !g.s.over || g.s.winner < 0 ? 0.5 : g.s.winner === side ? 1 : 0, stuck: g.s.over ? 0 : 1, first: g.s.first === side ? 1 : 0, t: g.s.turn_no, ms, nt, max };
    });
    return { a, b: o.b, pattern, build: u.build, seed, games };
  };
}

function table(rows, o) {
  const line = (name, pat, rs) => {
    const d = rs.map((r) => (r.games[0].pt + r.games[1].pt) / 2);
    const n = d.length; const m = d.reduce((x, y) => x + y, 0) / n;
    const se = n > 1 ? Math.sqrt(d.reduce((x, y) => x + (y - m) ** 2, 0) / (n - 1) / n) : NaN;
    const g = rs.flatMap((r) => r.games); const sum = (f) => g.reduce((x, y) => x + f(y), 0);
    console.log(`${name} 対 ${o.b}\t${pat}\t${n}組\t${(100 * m).toFixed(1)}% ±${(196 * se).toFixed(1)}\t勝${g.filter((x) => x.pt === 1).length} 負${g.filter((x) => x.pt === 0).length}\t1手番 ${(sum((x) => x.ms[0]) / sum((x) => x.nt[0])).toFixed(0)}/${(sum((x) => x.ms[1]) / sum((x) => x.nt[1])).toFixed(0)}ms${sum((x) => x.stuck) ? ` 止まり${sum((x) => x.stuck)}` : ""}`);
  };
  for (const a of o.a.split(";")) {
    const mine = rows.filter((r) => r.a === a); const pats = o.patterns.split(",");
    for (const p of pats) line(a, p, mine.filter((r) => r.pattern === p));
    if (pats.length > 1) line(a, "合計", mine);
  }
}

if (isMainThread && process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const o = args();
  if (!o.bundle) o.bundle = ensure({ name: "botlab", entries: [...entriesOf(ROOT), "src/tag/bot_value.gd", "tools/balance/core.gd", ...o.extra.split(",").filter(Boolean)] }).out;
  o.bundle = path.resolve(o.bundle);
  if (o.only) { console.log(o.bundle); process.exit(0); }
  const jobs = [];
  for (let i = 0; i < o.pairs; i++) for (const pattern of o.patterns.split(",")) for (const a of o.a.split(";")) jobs.push({ a, pattern, seed: o.from + i });
  if (o.out && fs.existsSync(o.out)) throw new Error(`${o.out} はもうある`);
  const rows = []; let next = 0; const t0 = performance.now();
  await Promise.all(Array.from({ length: Math.min(o.workers, jobs.length) }, () => new Promise((ok, ng) => {
    const w = new Worker(fileURLToPath(import.meta.url), { workerData: { duel: o } });
    w.on("message", (r) => { if (r) { rows.push(r); if (o.out) fs.appendFileSync(o.out, JSON.stringify(r) + "\n"); } w.postMessage(next < jobs.length ? jobs[next++] : null); });
    w.on("error", ng); w.on("exit", (c) => (c === 0 ? ok() : ng(new Error(`worker ${c}`))));
  })));
  table(rows, o);
  console.log(`${rows.length * 2} 試合 ${((performance.now() - t0) / 1000).toFixed(0)} 秒`);
} else if (workerData?.duel) {
  const run = await runner(workerData.duel);
  parentPort.on("message", (j) => { if (j === null) parentPort.close(); else parentPort.postMessage(run(j)); });
  parentPort.postMessage(null);
}
