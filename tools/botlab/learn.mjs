// 局面の値打ちを、ボットどうしの対戦から覚える（src/tag/bot_value.gd の重み）。箱ごとに、自分の手番の頭 s と終える直前 e の2つ。
//   node tools/botlab/learn.mjs --out=out/w1.json --patterns=night_k,v040 --builds=preset,any --bots="yomi;yomi;old" --games=8000 --from=1000001 --workers=24 [--eps=0.03] [--l2=1,3,10] [--bundle=束] [--dump=out/d1]
//   bots … 試合ごと・側ごとに、この中から種で選ぶ（書き方は duel.mjs と同じ。同じ名前を並べると割合が増える）
//   eps  … 手をでたらめな手に替える割合（ボットがふだん作らない局面も覚えるため）
//   dump … 局面をファイルに出すだけにして、覚えるのは net.py（torch）に任せる
//   l2   … 重みを小さく保つ強さ。複数書くと、覚えていない試合（2割）での当たり具合で選ぶ
// 出す物：{pattern: {s: {特徴: 重み}, e: {…}}}。当たり具合は対数損失（小さいほど良い。勝率5割と言い続けると 0.693）
import fs from "node:fs";
import path from "node:path";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import { fileURLToPath } from "node:url";
import { ensure, entriesOf, ROOT } from "../gd2js/convert.mjs";
import { open, usePattern } from "../gd2js/play.mjs";
import { maker, match } from "./duel.mjs";

function args() {
  const o = { out: "", patterns: "night_k", builds: "preset", bots: "yomi", games: 100, from: 1000001, workers: 1, eps: 0.03, l2: "1,3,10,30", bundle: "", epochs: 30, dump: "" };
  for (const s of process.argv.slice(2)) {
    const m = /^--([\w-]+)=(.*)$/s.exec(s);
    if (!m || !(m[1] in o)) throw new Error(`知らない引数 ${s}`);
    o[m[1]] = typeof o[m[1]] === "number" ? Number(m[2]) : m[2];
  }
  if (!o.out && !o.dump) throw new Error("--out か --dump が要る");
  return o;
}

const rand = (seed) => () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };

async function runner(o) {
  const R = await open({ bundle: o.bundle });
  const V = R.lib["src/tag/bot_value.gd"];
  const bots = o.bots.split(";").map((s) => maker(R, s));
  const builds = o.builds.split(",");
  return ({ pattern, seed }) => {
    const rnd = rand(seed * 7 + 3);
    const u = usePattern(R, pattern, builds[seed % builds.length]);
    const p = match(R, u, seed);
    const minds = [0, 1].map(() => bots[Math.floor(rnd() * bots.length)](pattern));
    const g = R.Game.$new(); g.log_on = false;
    g.setup(p.seed, p.decks, u.over); if (p.series) g.s.series_game = p.series;
    const rows = [];
    const see = (kind, t) => { const f = V.feats(g, t); const ks = []; const vs = []; for (const k in f) { const v = Number(f[k]); if (v !== 0) { ks.push(k); vs.push(v); } } rows.push([kind, t, ks, vs]); };
    let n = 0;
    while (!g.s.over && n++ < 200) {
      const t = g.s.turn_team; const seats = [t * 2, t * 2 + 1]; const m = minds[t];
      see(0, t);
      m?.forget();
      for (let i = 0; i < 60; i++) {
        let a = m ? m.best(g, seats) : R.Bot.best(g, seats);
        if (R.rt.$dempty(a)) break;
        if (rnd() < o.eps) { const all = seats.flatMap((s) => R.Bot.actions(g, s)); if (all.length) { a = all[Math.floor(rnd() * all.length)]; m?.forget(); } }
        if (!R.Bot.apply(g, a)) break;
        R.Bot.settle(g);
      }
      if (g.s.over) break;
      see(1, t);
      g.end_turn();
    }
    return { pattern, seed, w: g.s.over ? Number(g.s.winner) : -1, rows };
  };
}

/** 疎な行のまとまり */
class Bag {
  constructor() { this.id = new Map(); this.names = []; this.at = [0]; this.n = 0; this.k = new Uint16Array(1 << 20); this.v = new Float32Array(1 << 20); this.y = []; this.val = []; }
  add(ks, vs, y, val) {
    if (this.n + ks.length > this.k.length) { const k = new Uint16Array(this.k.length * 2); k.set(this.k); this.k = k; const v = new Float32Array(this.v.length * 2); v.set(this.v); this.v = v; }
    for (let i = 0; i < ks.length; i++) { let j = this.id.get(ks[i]); if (j === undefined) { j = this.names.length; this.id.set(ks[i], j); this.names.push(ks[i]); } this.k[this.n] = j; this.v[this.n++] = vs[i]; }
    this.at.push(this.n); this.y.push(y); this.val.push(val);
  }
  done() { this.k = this.k.slice(0, this.n); this.v = this.v.slice(0, this.n); return this; }
}

const sig = (x) => 1 / (1 + Math.exp(-x));
function dot(b, w, r) { let x = 0; for (let i = b.at[r]; i < b.at[r + 1]; i++) x += w[b.k[i]] * b.v[i]; return x; }
function loss(b, w, val) { let s = 0; let n = 0; let hit = 0; for (let r = 0; r < b.y.length; r++) if (b.val[r] === val) { const p = Math.min(1 - 1e-6, Math.max(1e-6, sig(dot(b, w, r)))); s -= b.y[r] ? Math.log(p) : Math.log(1 - p); hit += p > 0.5 === b.y[r] > 0.5; n++; } return [s / n, hit / n]; }

/** ロジスティック回帰（まとまりごとの Adam）。l2 は 0 への引き戻し（1000行あたり）。only＝使う特徴 */
function fit(b, l2, epochs, only = null, useVal = false) {
  const F = b.names.length; const w = new Float64Array(F); const m = new Float64Array(F); const q = new Float64Array(F);
  const rows = []; for (let r = 0; r < b.y.length; r++) if (useVal || !b.val[r]) rows.push(r);
  const rnd = rand(11); const B = 512; const g = new Float64Array(F); let t = 0;
  for (let ep = 0; ep < epochs; ep++) {
    for (let i = rows.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [rows[i], rows[j]] = [rows[j], rows[i]]; }
    const lr = 0.01 * (1 - ep / epochs) + 0.0003;
    for (let s = 0; s < rows.length; s += B) {
      const n = Math.min(B, rows.length - s);
      for (let j = 0; j < F; j++) g[j] = b.names[j] === "one" ? 0 : (l2 * w[j]) / rows.length;
      for (let z = s; z < s + n; z++) { const r = rows[z]; const d = (sig(dot(b, w, r)) - b.y[r]) / n; for (let i = b.at[r]; i < b.at[r + 1]; i++) g[b.k[i]] += d * b.v[i]; }
      t++; const c1 = 1 - 0.9 ** t; const c2 = 1 - 0.999 ** t;
      for (let j = 0; j < F; j++) { if (only && !only.has(b.names[j])) continue; m[j] = 0.9 * m[j] + 0.1 * g[j]; q[j] = 0.999 * q[j] + 0.001 * g[j] * g[j]; w[j] -= (lr * (m[j] / c1)) / (Math.sqrt(q[j] / c2) + 1e-8); }
    }
  }
  return w;
}

if (isMainThread) {
  const o = args();
  if (!o.bundle) o.bundle = ensure({ name: "botlab", entries: [...entriesOf(ROOT), "src/tag/bot_value.gd", "tools/balance/core.gd"] }).out;
  o.bundle = path.resolve(o.bundle);
  const pats = o.patterns.split(","); const bags = new Map(pats.map((p) => [p, [new Bag(), new Bag()]]));
  const jobs = []; for (let i = 0; i < o.games; i++) for (const pattern of pats) jobs.push({ pattern, seed: o.from + i });
  const t0 = performance.now(); let next = 0; let draws = 0;
  await Promise.all(Array.from({ length: Math.min(o.workers, jobs.length) }, () => new Promise((ok, ng) => {
    const w = new Worker(fileURLToPath(import.meta.url), { workerData: { learn: o } });
    w.on("message", (r) => {
      if (r) { if (r.w < 0) draws++; else for (const [kind, t, ks, vs] of r.rows) bags.get(r.pattern)[kind].add(ks, vs, r.w === t ? 1 : 0, r.seed % 5 === 0); }
      w.postMessage(next < jobs.length ? jobs[next++] : null);
    });
    w.on("error", ng); w.on("exit", (c) => (c === 0 ? ok() : ng(new Error(`worker ${c}`))));
  })));
  console.log(`${jobs.length} 試合（決着なし ${draws}） ${((performance.now() - t0) / 1000).toFixed(0)} 秒`);
  if (o.dump) {
    for (const p of pats) for (const [i, name] of ["s", "e"].entries()) {
      const b = bags.get(p)[i].done(); const f = `${o.dump}_${p}_${name}`;
      fs.mkdirSync(path.dirname(path.resolve(f)), { recursive: true });
      fs.writeFileSync(f + ".json", JSON.stringify(b.names));
      for (const [x, a] of [["at", Uint32Array.from(b.at)], ["k", b.k], ["v", b.v], ["y", Uint8Array.from(b.y)], ["val", Uint8Array.from(b.val.map(Number))]]) fs.writeFileSync(`${f}.${x}`, a);
      console.log(`→ ${f}  ${b.y.length}行 特徴${b.names.length}`);
    }
    process.exit(0);
  }
  const out = {};
  for (const p of pats) {
    out[p] = {};
    for (const [i, name] of ["s", "e"].entries()) {
      const b = bags.get(p)[i].done();
      const base = loss(b, fit(b, 0, 10, new Set(["one", "e"])), true);
      let best = null;
      for (const l2 of o.l2.split(",").map(Number)) { const w = fit(b, l2, o.epochs); const v = loss(b, w, true); console.log(`${p} ${name} l2=${l2}\t覚えた試合 ${loss(b, w, false)[0].toFixed(4)}\tほかの試合 ${v[0].toFixed(4)} 的中 ${(100 * v[1]).toFixed(1)}%`); if (!best || v[0] < best[1]) best = [l2, v[0]]; }
      console.log(`${p} ${name}\t${b.y.length}行 特徴${b.names.length}\t今の値打ちだけ ${base[0].toFixed(4)} 的中 ${(100 * base[1]).toFixed(1)}%\t選んだ l2=${best[0]}`);
      const w = fit(b, best[0], o.epochs, null, true);
      out[p][name] = Object.fromEntries(b.names.map((n, j) => [n, +w[j].toFixed(5)]));
    }
  }
  fs.mkdirSync(path.dirname(path.resolve(o.out)), { recursive: true });
  fs.writeFileSync(o.out, JSON.stringify(out));
  console.log(`→ ${o.out}  ${((performance.now() - t0) / 1000).toFixed(0)} 秒`);
} else if (workerData?.learn) {
  const run = await runner(workerData.learn);
  parentPort.on("message", (j) => { if (j === null) parentPort.close(); else parentPort.postMessage(run(j)); });
  parentPort.postMessage(null);
}
