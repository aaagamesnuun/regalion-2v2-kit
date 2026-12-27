// 変換したルールとボットで対戦し、1試合1行の記録（JSONL）を出す。画面も Godot も使わない。
//   node tools/gd2js/play.mjs --pattern=night_k --brain0=yomi --brain1=old --seed-from=1 --seed-count=10 [--build=preset|swap|sealed|any|…] [--workers=4] [--out=ファイル]
//   brain … old 1手先のボット／yomi 手番をまるごと読むボット／max 最強ボットの読みだけ（目なし）／learned 最強ボット（本編の既定。src/tag/eye.bin の目つき）／quick 早指し（目だけ。先読みなし・100倍速い）。--brain=yomi は両チームとも
//   build … 書かなければ、二番勝負のある箱は swap、ほかは preset（用意された山）。patterns.gd の builds にあるものと、any（くじ引きの山）
//   out   … 書かなければ標準出力。もうあるファイルには書かない（--append を付けると続きに足す）
//   bundle … もう変換してある束で遊ぶ（ほかの PC では .gd が要らない）
//   root  … ほかの作業フォルダの .gd で遊ぶ（読むだけ。変換した束はこの build/ に置く）／checked … 検査つきの変換で遊ぶ（2割ほど遅い）
//   ほかの名前（life・draw_mode・second_coin…）は、その試合のルールの上書き（Game.CFG の名前だけ）
// 種の使い方は tools/bench.gd と同じ（構築の種＝seed、対戦の種＝seed＋7919、二番勝負の2戦目はさらに＋31）。
// ただし決まりは Patterns.apply(パターン, 作り方) で取る。bench.gd は作り方を渡していないので、BUILD_RULES のある箱（night_k・night_c・night_d）の
// swap・sealed は、同じ種でもあちらと違う試合になる（こちらが、画面で遊ぶときと同じ決まり）。
//
// 記録の欄（design/briefs/botmax-common.md の約束に、draws を足した形）
//   game … 1本勝負は 0、二番勝負は 1 と 2（ルールが見る series_game と同じ）
//   rules … 確定したルール全部（Game.CFG に、箱・作り方・パターン・上書きを重ねたもの）
//   t・手番 … 試合の通し番号（先攻の最初の手番が 1）。start の札の seen は 0。200 手番で終わらなければ t は 0
//   start … 配られた最初の手札（後攻のコインも入る）／draws … 席ごとの [[手番, 札, 1?]…]。山の上から引いた順。
//           山から選んで取った札・場へ直接出た札・手札がいっぱいで燃えた札は 3つ目に 1
//   cast … 手札から出した手番（罠を伏せた・裏で出した も入る。奪った駒や、効果で出た駒は入らない）
//   lifes … 手番の終わり（次の手番が始まる前）の両王。決着した手番は、決着のときの値
import fs from "node:fs";
import path from "node:path";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import { fileURLToPath, pathToFileURL } from "node:url";
import { ensure } from "./convert.mjs";
import { Eye, packPools, readPack } from "../botlab/eye.mjs";

export const BRAINS = ["old", "yomi", "max", "learned", "quick"];
const TAG = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../src/tag");

/** 最強ボット（learned）と早指し（quick）に、遊ぶ版の目（src/tag/eye.bin）と前の版の重みを渡す。R は lib・rt・Cards・Bot を持つ物。戻り値 ready() は、箱を使う状態にしたあとに呼ぶ */
export function equip(R) {
  const L = R.lib["src/tag/bot_learned.gd"]; const B = R.lib["src/tag/eye_base.gd"]; const f = path.join(TAG, "bot_weights.json"); const pack = path.join(TAG, "eye.bin");
  if (L && fs.existsSync(f)) L.fill(JSON.parse(fs.readFileSync(f, "utf8")));
  const have = B && fs.existsSync(pack) ? packPools(pack) : [];
  return () => { const pool = R.Cards.pool_id(); if (have.includes(pool) && !B.has_eye(pool)) { const p = readPack(pack, pool); const e = new Eye(R, p.spec, p.w); e.use(pool); B.give(pool, e); } return B ? B.has_eye(pool) : false; };
}

/** 変換した束を（古ければ作り直して）読む。o は convert.mjs の ensure と同じ（root・checked・breaks） */
export async function open(o = {}) {
  const file = o.bundle ?? ensure(o).out;
  const { lib, rt } = await import(pathToFileURL(file).href);
  const at = (n) => lib[`src/tag/${n}.gd`];
  const R = { file, lib, rt, Game: at("game"), Cards: at("cards"), Bot: at("bot"), Yomi: at("bot_yomi"), Max: at("bot_max"), Patterns: at("patterns"), Build: at("build"), Swap: at("swap"), Series: at("series"),
    decks_of: (seed, build, over) => lib["tools/bench.gd"].$new().decks_of(seed, build, over) };
  R.Learned = at("bot_learned"); R.Quick = at("bot_quick"); R.ready = equip(R);
  return R;
}

/** 頼み方のまちがい（命令は、この文だけを出して止まる） */
export class UsageError extends Error {}

/** 考える人を作る。old は状態を持たない（null） */
export function mind(R, name) {
  if (name === "old") return null;
  if (!BRAINS.includes(name)) throw new UsageError(`知らないボット「${name}」（${BRAINS.join("・")}）`);
  const S = { yomi: R.Yomi, max: R.Max, learned: R.Learned, quick: R.Quick }[name];
  if (!S) throw new UsageError(`ボット ${name} は使えない：この枝に src/tag/bot_${name}.gd が無い（--root で、ある枝の作業フォルダを指す）`);
  if (!R.ready() && name === "quick") throw new UsageError(`早指しに要る目が、この箱（${R.Cards.pool_id()}）には無い（src/tag/eye.bin。作り方は tools/botlab/README.md）`);
  return S.$new();
}

/** パターンを使う状態にして、決まりと山の作り方を返す。over＝Game.setup へ渡す上書き、rules＝確定したルール全部。extra は CLI からの上書き */
export function usePattern(R, pattern, build = "", extra = {}) {
  if (!R.Patterns.ids().includes(pattern)) throw new UsageError(`知らないパターン「${pattern}」（${R.Patterns.ids().join("・")}）`);
  const builds = R.Patterns.builds_of(pattern);
  const how = build !== "" ? build : builds.includes("swap") ? "swap" : "preset";
  if (how !== "any" && !builds.includes(how)) throw new UsageError(`パターン ${pattern} に、山の作り方「${how}」は無い（${builds.join("・")}・any）`);
  const over = R.Patterns.apply(pattern, how);
  for (const k in extra) {
    if (!(k in R.Game.CFG)) throw new UsageError(`知らない引数 --${k}`);
    over[k] = typeof R.Game.CFG[k] === "string" ? String(extra[k]) : R.rt.$int(extra[k]);
  }
  const charm = how === "swap" ? R.lib["src/tag/charm.gd"]?.default_mode(pattern) ?? 0 : 0; // チャームの決まり（charm.gd の default_mode）。0＝なし
  return { over, build: how, rules: JSON.parse(R.rt.$json({ ...R.Game.CFG, ...over }, "", false)), charm };
}

/** 1手番。tools/bench.gd の _turn と同じ。見張り watch(種類, 手) は check.mjs が使う */
export function turn(R, g, team, m, watch = null) {
  const seats = [team * 2, team * 2 + 1];
  if (m !== null) m.forget();
  for (let n = 0; n < 60; n++) {
    const a = m !== null ? m.best(g, seats) : R.Bot.best(g, seats);
    if (R.rt.$dempty(a)) break;
    if (watch !== null) watch.before?.(a, g);
    if (!R.Bot.apply(g, a)) { watch?.after("bad", a, g); break; }
    R.Bot.settle(g);
    if (watch !== null) watch.after("act", a, g);
  }
  if (R.rt.$bool(g.s.over)) return;
  g.end_turn();
  if (watch !== null) watch.after("end", null, g);
}

/** 1試合。{ g, out } を返す（out は {w, f, t, fat, life}） */
export function play(R, { seed, decks, over, series = 0, minds, watch = null, start = null }) {
  const g = R.Game.$new();
  start?.(g);
  g.setup(seed, decks, over);
  g.s.series_game = series;
  watch?.after("setup", null, g);
  let guard = 0;
  while (!g.s.over && guard < 200) { guard++; turn(R, g, g.s.turn_team, minds[g.s.turn_team], watch); }
  const s = g.s;
  return { g, out: { w: s.winner, f: s.first, t: s.over ? s.turn_no : 0, fat: s.seats.some((st) => st.fatigue > 0) ? 1 : 0, life: s.winner >= 0 ? s.teams[s.winner].life : 0 } };
}

/** 種1つぶんの試合の並び（1本勝負は1つ、二番勝負は2つ）：{ seed, decks, series, over }。charm＝usePattern の charm（0 でなければ、ボットが開けて選んだチャームも持って打つ） */
export function plan(R, seed, build, over, charm = 0) {
  const made = charm > 0 ? R.Swap.quick_table(seed, { bot_trade: true, colors: R.Build.colors_of("swap", over), charm }) : { decks: R.decks_of(seed, build, over) };
  const decks = made.decks;
  if (decks.length !== 4) throw new UsageError(`山が組み上がらない（作り方 ${build}、種 ${seed}）。このパターンの作り方は tools/bench.gd の decks_of と src/tag/patterns.gd を見る`);
  if (build !== "swap") return [{ seed: seed + 7919, decks, series: 0, over }];
  return R.Series.pairings_two().slice(0, 2).map((p, i) => {
    const [[a, b], [c, d]] = p.teams;
    return { seed: seed + 7919 + i * 31, decks: [a, b, c, d].map((x) => decks[x]), series: i + 1, over: charm > 0 ? { ...over, charm: [a, b, c, d].map((x) => made.charms[x]) } : over };
  });
}

/** 試合を見ながら、1行ぶんの記録を集める */
class Recorder {
  constructor(R) {
    this.R = R;
    this.start = null;
    this.draws = [[], [], [], []];
    this.seen = [{}, {}, {}, {}];
    this.cast = [{}, {}, {}, {}];
    this.lifes = [];
  }
  id(cid) { return this.R.Cards.base_of(cid); }
  lives(g) { return g.s.teams.map((t) => t.life); }
  see(seat, cid, t) { this.seen[seat][this.id(cid)] ??= t; }
  /** setup の前に呼ぶ：この試合の卓だけ、引く所と手番の頭を見張る（複製した卓には付かない） */
  attach(g) {
    const draw = g._draw;
    const begin = g._start_turn;
    g._draw = (seat, quiet) => {
      const d = g.s.seats[seat].deck;
      const top = d.length ? d[d.length - 1] : null;
      const n = g.s.seats[seat].hand.length;
      draw.call(g, seat, quiet);
      if (top === null || this.start === null) return;
      const t = g.s.turn_no;
      const burnt = g.s.seats[seat].hand.length <= n;
      this.draws[seat].push(burnt ? [t, this.id(top), 1] : [t, this.id(top)]);
      this.out[seat].push(top);
      if (!burnt) this.see(seat, top, t);
    };
    g._start_turn = (team) => {
      if (this.start === null) { // 配り終わった所
        this.start = g.s.seats.map((st) => st.hand.map((c) => this.id(c)));
        this.start.forEach((h, i) => { for (const c of h) this.see(i, c, 0); });
        this.out = [[], [], [], []];
        this.decks = g.s.seats.map((st) => st.deck.slice());
      } else this.lifes.push(this.lives(g));
      begin.call(g, team);
    };
  }
  before(a, g) {
    if (a.k !== "play") return;
    const id = this.id(g.s.seats[a.seat].hand[a.hi]);
    (this.cast[a.seat][id] ??= []).push(g.s.turn_no);
  }
  after(kind, a, g) {
    const t = g.s.turn_no;
    for (let i = 0; i < 4; i++) {
      const st = g.s.seats[i];
      for (const c of st.hand) this.see(i, c, t);
      // 山から選んで取った札：減った札のうち、上から引いたのでないもの
      if (this.decks[i].length !== st.deck.length || this.out[i].length) {
        const gone = this.decks[i].slice();
        for (const c of [...st.deck, ...this.out[i]]) { const at = gone.indexOf(c); if (at >= 0) gone.splice(at, 1); }
        for (const c of gone) this.draws[i].push([t, this.id(c), 1]);
        this.decks[i] = st.deck.slice();
        this.out[i] = [];
      }
    }
  }
  finish(g) { if (g.s.over) this.lifes.push(this.lives(g)); return { start: this.start, draws: this.draws, seen: this.seen, cast: this.cast, lifes: this.lifes }; }
}

/** 種1つぶんを遊んで、記録（1試合1つ）の並びを返す */
export function records(R, { pattern, build, over, rules, seed, brains, charm = 0 }) {
  const pool = R.Patterns.get_def(pattern).pool;
  return plan(R, seed, build, over, charm).map((p) => {
    const rec = new Recorder(R);
    const { g, out } = play(R, { ...p, minds: brains.map((b) => mind(R, b)), watch: rec, start: (x) => rec.attach(x) });
    const more = rec.finish(g);
    return { v: 1, pool, pattern, build, seed, game: p.series, brains, rules, ...(charm > 0 ? { charm: p.over.charm } : {}), ...out, decks: p.decks.map((d) => (Array.isArray(d) ? d : R.Cards.deck(d)).map((c) => R.Cards.base_of(c))), ...more };
  });
}

// ================================================================ 命令

export function args(argv) {
  const o = { pattern: "v040", build: "", brain0: "old", brain1: "old", from: 1, count: 10, workers: 1, out: "", append: false, extra: {}, root: undefined, checked: false };
  for (let i = 0; i < argv.length; i++) {
    const m = /^--([^=]+)(?:=(.*))?$/s.exec(argv[i]);
    if (!m) throw new UsageError(`知らない引数 ${argv[i]}`);
    const k = m[1];
    if (k === "checked" || k === "append") { o[k] = true; continue; }
    const v = m[2] ?? argv[++i];
    if (v === undefined) throw new UsageError(`--${k} の値が無い`);
    if (k === "brain") o.brain0 = o.brain1 = v;
    else if (k === "seed-from") o.from = Number(v);
    else if (k === "seed-count") o.count = Number(v);
    else if (k === "workers") o.workers = Math.max(1, Number(v));
    else if (["pattern", "build", "brain0", "brain1", "out", "root", "bundle"].includes(k)) o[k] = v;
    else o.extra[k] = v;
  }
  for (const k of ["from", "count", "workers"]) if (!Number.isInteger(o[k])) throw new UsageError(`--${{ from: "seed-from", count: "seed-count", workers: "workers" }[k]} が数でない`);
  return o;
}

async function setup(o) {
  const R = await open({ root: o.root, checked: o.checked, bundle: o.bundle });
  const u = usePattern(R, o.pattern, o.build, o.extra);
  for (const b of [o.brain0, o.brain1]) mind(R, b);
  return (seed) => records(R, { pattern: o.pattern, ...u, seed, brains: [o.brain0, o.brain1] });
}

async function main() {
  const o = args(process.argv.slice(2));
  const run = await setup(o); // worker が同時に変換しないように、頼み方の確かめもここで済ませる
  if (o.out && !o.append && fs.existsSync(o.out)) throw new UsageError(`${path.resolve(o.out)} はもうある。続きに足すなら --append（同じ種を2度入れないこと）、作り直すなら別の名前にする`);
  const fd = o.out ? fs.openSync(path.resolve(o.out), "a") : 1;
  const t = performance.now();
  let games = 0;
  const put = (rs) => { games += rs.length; fs.writeSync(fd, rs.map((r) => JSON.stringify(r) + "\n").join("")); };
  if (o.workers === 1) {
    for (let i = 0; i < o.count; i++) put(run(o.from + i));
  } else {
    // 種を1つずつ配り、出すときは種の順にそろえる（worker の数で出力が変わらない）
    let next = 0;
    let shown = 0;
    const done = new Map();
    await Promise.all(Array.from({ length: Math.min(o.workers, o.count) }, () => new Promise((ok, ng) => {
      const w = new Worker(fileURLToPath(import.meta.url), { workerData: { gd2js: o } });
      const give = () => { if (next < o.count) w.postMessage(next++); else w.postMessage(null); };
      w.on("message", (m) => {
        if (m.i !== undefined) { done.set(m.i, m.rs); while (done.has(shown)) { put(done.get(shown)); done.delete(shown++); } }
        give();
      });
      w.on("error", ng);
      w.on("exit", (c) => (c === 0 ? ok() : ng(new Error(`worker が ${c} で止まった`))));
    })));
  }
  const sec = (performance.now() - t) / 1000;
  console.error(`${games} 試合 ${sec.toFixed(1)} 秒（${(games / sec).toFixed(2)} 試合/秒、worker ${o.workers}）${o.out ? ` → ${path.resolve(o.out)}` : ""}`);
}

if (!isMainThread && workerData?.gd2js) {
  const run = await setup(workerData.gd2js);
  parentPort.on("message", (i) => { if (i === null) parentPort.close(); else parentPort.postMessage({ i, rs: run(workerData.gd2js.from + i) }); });
  parentPort.postMessage({});
} else if (isMainThread && process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((e) => {
    const plain = e instanceof UsageError || e.name === "GdError";
    console.error(plain ? (e.name === "GdError" ? `変換できない ${e.message}` : e.message) : (e.stack ?? String(e)));
    process.exit(plain ? 2 : 1);
  });
}
