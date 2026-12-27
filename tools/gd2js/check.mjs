// 変換の採点：Godot と JS で同じ種の試合を進め、1手ごとの手・状態・結果が全部同じかを見る。
//   nice -n 10 node tools/gd2js/check.mjs                 全部（refuse → spec → fuzz → games → break の順）
//   … --stages=refuse,spec,fuzz,games,break               段を選ぶ
//        refuse … 対応していない書き方で、ファイル名と行を出して止まるか（spec/refuse.mjs。Godot は使わない）
//        spec  … 小さな答え合わせ（spec/*.gd を両方で動かす。並べ替え・指紋・数の書き方・評価の順など）
//        fuzz  … でたらめに作った .gd（spec/fuzz.mjs）を両方で動かす。--fuzz=1,2,3 で種を選ぶ（1つの種が関数 200 個）
//        games … 全パターン × 用意された山と swap × old・yomi の試合を、1手ごとに比べる
//        break … 変換をわざと壊して、上の3つが見つけるかを確かめる
//   … --patterns=night_k,hue --builds=preset,swap,any --brains=old,yomi,max --seeds=1,2    範囲を絞る・広げる（brains は old-yomi で「先のチーム-後のチーム」）
//   … --again                                             Godot の答えを取り直す（ふだんは .gd が同じあいだ、前の答えを使う）
//   … --root=<別の作業フォルダ>                             その木の .gd を採点する（読むだけ。games だけ）
// Godot は1本ずつ・1回60秒以内で動かす。食い違ったら、最初の1手と、状態のどこが違うかを出す。
import { spawnSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import { fileURLToPath, pathToFileURL } from "node:url";
import { BUILD, HERE, ROOT, COMPILE_BREAKS, RUNTIME_BREAKS, convert, ensure } from "./convert.mjs";
import { open, usePattern, plan, play, mind } from "./play.mjs";

const TRACE = path.join(HERE, "godot/trace.gd");
const SPEC = path.join(HERE, "spec");
const SPEC_RUN = path.join(HERE, "godot/spec.gd");
const FUZZ = path.join(BUILD, "fuzz");
const FUZZ_FUNCS = 200;
const FIELD = ["種類", "手", "手の指紋", "状態の指紋", "状態の JSON", "出来事", "選べる手"];

// ================================================================ JS の側（worker の中で動く。束を読むたびに、まっさらな状態から始めるため）

/** 仕事1つ（パターン/作り方/先のボット/後のボット/種）を進めて、godot/trace.gd と同じ形の並びにする。dump＝{game, at} の1手の中身を丸ごと返す */
function traceJs(R, job, dump = null) {
  const [pattern, build, b0, b1, seed] = job.split("/");
  const { over, charm } = usePattern(R, pattern, build);
  const { $hash, $json, $md5 } = R.rt;
  const can = (g) => (g.s.over ? [] : [0, 1, 2, 3].map((i) => R.Bot.actions(g, i)));
  return plan(R, Number(seed), build, over, charm).map((p, nth) => {
    const moves = [];
    let shown = 0;
    let full = null;
    const after = (kind, a, g) => {
      const act = a ?? {};
      const evs = g.events.slice(shown);
      shown = g.events.length;
      if (dump && dump.game === nth && dump.at === moves.length) full = $json({ kind, act, s: g.s, events: evs, can: can(g) }, "", false, true);
      moves.push([kind, $json(act), String($hash([act]) >>> 0), String($hash(g.s) >>> 0), $md5($json(g.s)), String($hash(evs) >>> 0), String($hash(can(g)) >>> 0)]);
    };
    let out;
    try { ({ out } = play(R, { ...p, minds: [mind(R, b0), mind(R, b1)], watch: { after } })); } catch (e) { out = { error: e.message, stack: e.stack }; }
    return { job, game: nth, out, moves, decks: String($hash(p.decks) >>> 0), full };
  });
}

/** dir の .gd を1つずつ変換して動かし、答えを [ファイル, 名前, 種類, str, JSON, 指紋] にする */
async function specJs(files, opt, dir) {
  const rows = [];
  for (const f of files) {
    try {
      const rel = path.relative(ROOT, path.join(dir, f));
      const { out } = ensure({ root: ROOT, entries: [rel], name: `spec-${f.replace(".gd", "")}`, ...opt });
      const { lib, rt } = await import(pathToFileURL(out).href);
      for (const [name, v] of lib[rel].run()) {
        try {
          rows.push([f, name, rt.$typeof(v), rt.$str1(v), rt.$json(v, "", false, f.endsWith("_ul.gd")), String(rt.$hash([v]) >>> 0)]);
        } catch (e) { rows.push([f, name, "答えを書き出せない", e.message]); }
      }
    } catch (e) { rows.push([f, null, e.name === "GdError" ? `変換できない ${e.message}` : `止まった ${opt.breaks ? e.message : e.stack}`]); }
  }
  return rows;
}

if (!isMainThread && workerData?.check) {
  const { kind, jobs, files, dir, opt, dump } = workerData.check;
  if (kind === "spec") parentPort.postMessage(await specJs(files, opt, dir));
  else {
    const R = await open(opt);
    const out = [];
    for (const j of jobs) {
      try { out.push(...traceJs(R, j, dump)); } catch (e) { out.push({ job: j, game: 0, out: { error: e.message, stack: e.stack }, moves: [], decks: "" }); }
    }
    parentPort.postMessage(out);
  }
}

function inWorker(job) {
  return new Promise((ok, ng) => {
    const w = new Worker(fileURLToPath(import.meta.url), { workerData: { check: job } });
    let got;
    w.on("message", (m) => { got = m; });
    w.on("error", ng);
    w.on("exit", () => ok(got));
  });
}

// ================================================================ 採点する側

const md5 = (...a) => { const h = crypto.createHash("md5"); for (const x of a) h.update(x); return h.digest("hex"); };
/** 長い答えは、違い始める所の前後だけ出す */
const clip = (a, b) => { a = String(a); b = String(b); let i = 0; while (i < a.length && a[i] === b[i]) i++; const s = Math.max(0, i - 60); return (s > 0 ? "…" : "") + a.slice(s, i + 100) + (a.length > i + 100 ? "…" : ""); };

/** 2つの試合の、最初の食い違い。同じなら null */
function compare(a, b) {
  if (!a || !b) return { at: 0, what: ["試合の数"], a: a?.job, b: b?.job };
  if (a.decks !== b.decks) return { at: 0, what: ["山"], a: a.decks, b: b.out.error ?? b.decks };
  const n = Math.max(a.moves.length, b.moves.length);
  for (let i = 0; i < n; i++) {
    const x = a.moves[i]; const y = b.moves[i];
    if (!x || !y) return { at: i, what: [x ? (b.out.error ? "JS が止まった" : "JS が先に終わった") : "Godot が先に終わった"], a: x, b: y };
    const what = FIELD.filter((_, j) => x[j] !== y[j]);
    if (what.length) return { at: i, what, a: x, b: y };
  }
  const key = (x) => JSON.stringify(Object.entries(x).sort());
  return key(a.out) === key(b.out) ? null : { at: n, what: ["結果"], a: a.out, b: b.out };
}

/** 手も状態も同じで、読みの値打ち（gain）の末尾の桁だけが違う試合か（OS の数学ライブラリの丸め）。違う手の数を返す。ほかも違えば -1 */
function lastDigit(a, b) {
  if (!a || !b || a.decks !== b.decks || a.moves.length !== b.moves.length) return -1;
  let n = 0;
  for (let i = 0; i < a.moves.length; i++) {
    const x = a.moves[i]; const y = b.moves[i];
    if (x.some((_, j) => j !== 1 && j !== 2 && x[j] !== y[j])) return -1;
    if (x[1] === y[1] && x[2] === y[2]) continue;
    const { gain: p, ...u } = JSON.parse(x[1]); const { gain: q, ...v } = JSON.parse(y[1]);
    if (JSON.stringify(u) !== JSON.stringify(v) || !(Math.abs(p - q) <= 1e-12 * Math.max(1, Math.abs(p)))) return -1;
    n++;
  }
  return n;
}

function deepDiff(a, b, at = "", out = []) {
  if (out.length >= 12) return out;
  if (typeof a !== "object" || typeof b !== "object" || a === null || b === null) { if (!Object.is(a, b)) out.push(`${at}: Godot ${JSON.stringify(a)} / JS ${JSON.stringify(b)}`); return out; }
  const ka = Object.keys(a); const kb = Object.keys(b);
  if (!Array.isArray(a) && ka.join() !== kb.join() && [...ka].sort().join() === [...kb].sort().join()) out.push(`${at}: 鍵の順が違う Godot ${ka} / JS ${kb}`);
  for (const k of new Set([...ka, ...kb])) {
    if (!(k in a)) out.push(`${at}.${k}: JS だけにある ${JSON.stringify(b[k])?.slice(0, 120)}`);
    else if (!(k in b)) out.push(`${at}.${k}: Godot だけにある ${JSON.stringify(a[k])?.slice(0, 120)}`);
    else deepDiff(a[k], b[k], `${at}.${k}`, out);
  }
  return out;
}

class Check {
  constructor(o) { this.o = o; this.runs = 0; this.made = new Set(); }

  // ---------------------------------------------------------------- Godot を動かす

  /** 60 秒までの1本。GD2JS で始まる行の JSON を返す */
  godot(script, args) {
    this.runs++;
    // 別の木を採点するときも、この木の trace.gd を使う
    const res = this.o.root === ROOT ? "res://" + path.relative(ROOT, script) : script;
    const r = spawnSync("nice", ["-n", "10", process.env.GODOT ?? "godot", "--headless", "--path", this.o.root, "--script", res, "--", ...args], { encoding: "utf8", timeout: this.o.limit * 1000, maxBuffer: 1 << 28 });
    const all = `${r.stdout ?? ""}\n${r.stderr ?? ""}`.split("\n");
    const err = all.filter((l) => /SCRIPT ERROR|Parse Error|Compile Error|^ERROR|^\s+at: /.test(l));
    if (r.error && r.error.code !== "ETIMEDOUT") err.push(String(r.error));
    return { lines: all.filter((l) => l.startsWith("GD2JS ")).map((l) => JSON.parse(l.slice(6))), err, late: r.error?.code === "ETIMEDOUT" };
  }

  /** 答えの置き場。ルールの .gd と、答えを作る .gd が同じあいだは使い回す */
  cached(name, stamp, make) {
    const dir = path.join(BUILD, "traces");
    const file = path.join(dir, `${name.replace(/[^\w.-]+/g, "_")}.${stamp.slice(0, 12)}.jsonl`);
    if ((!this.o.again || this.made.has(file)) && fs.existsSync(file)) return fs.readFileSync(file, "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l));
    const got = make();
    if (got) { fs.mkdirSync(dir, { recursive: true }); fs.writeFileSync(file, got.map((x) => JSON.stringify(x) + "\n").join("")); this.made.add(file); }
    return got;
  }

  // ---------------------------------------------------------------- 黙って通さないか（spec/refuse.mjs）

  async refuse() {
    const { CONVERT, RUN } = await import("./spec/refuse.mjs");
    const dir = path.join(BUILD, "refuse");
    fs.mkdirSync(dir, { recursive: true });
    const bad = [];
    const write = (src) => fs.writeFileSync(path.join(dir, "x.gd"), src);
    for (const [name, line, word, src] of CONVERT) {
      write(src);
      try {
        convert({ root: dir, entries: ["x.gd"] });
        bad.push(`${name}：止まらずに通った`);
      } catch (e) {
        if (e.name !== "GdError") bad.push(`${name}：変換器が落ちた（${e.stack.split("\n").slice(0, 2).join(" ")}）`);
        else if (!e.message.startsWith(`x.gd:${line}: `) || !e.message.includes(word)) bad.push(`${name}：x.gd:${line} で「${word}」と出るはずが「${e.message}」`);
      }
    }
    // 実行時に止まるもの。関数ごとに呼んで、答えが返ってきたら不合格
    write(RUN);
    let n = 0;
    for (const checked of [false, true]) {
      const { out } = ensure({ root: dir, entries: ["x.gd"], out: path.join(dir, checked ? "run.checked.mjs" : "run.mjs"), checked });
      const mod = (await import(pathToFileURL(out).href)).lib["x.gd"];
      for (const f of Object.keys(mod).filter((k) => k.startsWith("fast_") || (checked && k.startsWith("only_checked_")))) {
        n++;
        try { bad.push(`${f}（${checked ? "検査つき" : "ふつう"}の変換）：止まらずに ${JSON.stringify(mod[f]())} を返した`); } catch (e) { if (!["GdRuntimeError", "TypeError"].includes(e.name)) bad.push(`${f}：思わぬ止まり方 ${e.stack.split("\n")[0]}`); }
      }
    }
    for (const b of bad) console.log(`  ${b}`);
    console.log(`対応していない書き方 ${CONVERT.length} 種、実行時に止まるはずの使い方 ${n} 回：見のがし ${bad.length}`);
    return bad.length === 0;
  }

  // ---------------------------------------------------------------- 小さな答え合わせ（spec/*.gd）

  specGold() {
    const files = fs.readdirSync(SPEC).filter((f) => f.endsWith(".gd")).sort();
    this.specFiles = files.filter((f) => !f.startsWith("_"));
    return this.cached("spec", md5(fs.readFileSync(SPEC_RUN), ...files.map((f) => f + fs.readFileSync(path.join(SPEC, f)))), () => {
      const r = this.godot(SPEC_RUN, [`--files=${this.specFiles.map((f) => "res://" + path.relative(ROOT, path.join(SPEC, f))).join(",")}`]);
      if (r.err.length || r.late) { console.log(`  Godot のエラー：\n    ${r.err.slice(0, 12).join("\n    ")}`); return null; }
      return r.lines;
    });
  }

  /** JS の答えと、Godot の答えの違いの並び */
  async specRun(want, opt) {
    const got = await inWorker({ kind: "spec", files: this.specFiles, dir: SPEC, opt });
    const bad = [];
    const n = { rows: 0, all: 0, off: 0 };
    for (const f of this.specFiles) {
      const a = want.filter((r) => r[0] === f);
      const b = got.filter((r) => r[0] === f);
      const stop = b.find((r) => r[1] === null);
      if (stop) { bad.push(`${f}：${stop[2]}`); continue; }
      if (a.length !== b.length) bad.push(`${f}：答えの数が違う（Godot ${a.length}・JS ${b.length}）`);
      a.forEach((e, i) => {
        const m = b[i];
        if (!m) return;
        n.rows++;
        if (f.endsWith("_ul.gd")) { // OS の数学ライブラリに任せる関数：末尾の1桁のずれは、まれになら許す
          const y = JSON.parse(m[4]);
          JSON.parse(e[4]).forEach((x, j) => {
            n.all++;
            if (x === y[j]) return;
            n.off++;
            if (!(Math.abs(x - y[j]) <= 2.3e-16 * Math.abs(x))) bad.push(`${f}「${e[1]}」の ${j} 番目：Godot ${x}・JS ${y[j]}`);
          });
          return;
        }
        const at = e.findIndex((x, j) => x !== m[j]);
        if (at >= 0) bad.push(`${f}「${e[1]}」 ${["", "名前", "種類", "str", "JSON", "指紋"][at]} が違う\n    Godot ${clip(e[at], m[at])}\n    JS    ${clip(m[at], e[at])}`);
      });
    }
    if (n.off > n.all * 0.01) bad.push(`数学の関数の末尾の桁が、${n.all} 個のうち ${n.off} 個で違う（1% まで）`);
    return { bad, ...n };
  }

  async spec() {
    const want = this.specGold();
    if (!want) return false;
    let ok = true;
    for (const checked of [false, true]) {
      const r = await this.specRun(want, { checked });
      for (const b of r.bad.slice(0, 20)) console.log(`  ${b}`);
      ok &&= r.bad.length === 0;
      console.log(`${checked ? "検査つきの変換" : "ふつうの変換"}：${r.rows} 件、食い違い ${r.bad.length}（数学の関数は ${r.all} 個のうち ${r.off} 個だけ末尾の1桁が違う。OS のライブラリの丸め）`);
    }
    return ok;
  }

  // ---------------------------------------------------------------- でたらめに作った .gd（spec/fuzz.mjs）

  /** 種ごとに [ファイル, Godot の答え]。.gd が読めなければ null（作り方の誤り） */
  async fuzzGold() {
    const { program } = await import("./spec/fuzz.mjs");
    fs.mkdirSync(FUZZ, { recursive: true });
    const out = [];
    for (const seed of this.o.fuzz) {
      const f = `fuzz_${seed}.gd`;
      const src = program(seed, FUZZ_FUNCS);
      const at = path.join(FUZZ, f);
      if (!fs.existsSync(at) || fs.readFileSync(at, "utf8") !== src) fs.writeFileSync(at, src);
      const rows = this.cached(`fuzz_${seed}`, md5(fs.readFileSync(SPEC_RUN), src), () => {
        const r = this.godot(SPEC_RUN, [`--files=res://${path.relative(ROOT, at)}`]);
        if (r.err.length || r.late || r.lines.length !== FUZZ_FUNCS) { console.log(`  ${f}：Godot のエラー：\n    ${r.err.slice(0, 6).join("\n    ")}`); return null; }
        // 「辞書.名前 = 値」で増えた鍵は、Godot では StringName になる（str() だけ &"名前" と出る）。変換は区別しない
        return r.lines.map((x) => x.map((y, i) => (i === 3 ? y.replaceAll('&"', '"') : y)));
      });
      if (rows === null) return null;
      out.push([f, rows]);
    }
    return out;
  }

  async fuzzRun(gold, opt) {
    const got = await inWorker({ kind: "spec", files: gold.map(([f]) => f), dir: FUZZ, opt });
    const bad = [];
    for (const [f, rows] of gold) {
      const mine = new Map(got.filter((r) => r[0] === f).map((r) => [r[1], r]));
      if (mine.has(null)) { bad.push(`${f}：${mine.get(null)[2]}`); continue; }
      for (const e of rows) {
        const m = mine.get(e[1]);
        const at = m ? e.findIndex((x, j) => x !== m[j]) : 0;
        if (at >= 0) bad.push(`${f} の ${e[1]}（${["答えが無い", "名前", "種類", "str", "JSON", "指紋"][at]}）${m ? `\n    Godot ${clip(e[at], m[at])}\n    JS    ${clip(m[at], e[at])}` : ""}`);
      }
    }
    return bad;
  }

  async fuzz() {
    const gold = await this.fuzzGold();
    if (!gold) return false;
    let ok = true;
    for (const checked of [false, true]) {
      const bad = await this.fuzzRun(gold, { checked });
      for (const b of bad.slice(0, 6)) console.log(`  ${b}`);
      ok &&= bad.length === 0;
      console.log(`${checked ? "検査つきの変換" : "ふつうの変換"}：でたらめに作った関数 ${gold.length * FUZZ_FUNCS} 個（種 ${this.o.fuzz.join("・")}）、食い違い ${bad.length}${bad.length ? `（.gd は ${path.relative(ROOT, FUZZ)}/ に残してある）` : ""}`);
    }
    return ok;
  }

  // ---------------------------------------------------------------- 試合の答え合わせ

  /** 調べる試合の並び（1つの処理で続けて進める分ごと） */
  async batches() {
    const { Patterns } = await open({ root: this.o.root });
    const out = [];
    for (const br of this.o.brains) {
      for (const p of this.o.patterns ?? Patterns.ids()) {
        for (const b of this.o.builds) {
          if (b !== "any" && !Patterns.builds_of(p).includes(b)) continue;
          out.push(this.o.seeds.map((s) => `${p}/${b}/${br.split("-")[0]}/${br.split("-")[1] ?? br}/${s}`));
        }
      }
    }
    return out;
  }

  /** ルールの .gd と、答えを作る .gd の指紋（変換器を直しても、Godot の答えは取り直さない） */
  stamp() {
    this.st ??= (() => {
      const m = JSON.parse(fs.readFileSync(`${ensure({ root: this.o.root }).out}.json`, "utf8"));
      return md5(...m.files.map((f) => f + fs.readFileSync(path.join(this.o.root, f))), fs.readFileSync(TRACE));
    })();
    return this.st;
  }

  /** Godot の答え。run が false なら、取ってある分だけ */
  gold(jobs, run = true) {
    return this.cached(jobs.length === 1 ? jobs[0] : `${jobs[0]}+${jobs.length - 1}`, md5(this.stamp(), jobs.join()), () => {
      if (!run) return null;
      const r = this.godot(TRACE, [`--jobs=${jobs.join(",")}`]);
      if (r.err.length) console.log(`  Godot のエラー：${r.err.slice(0, 4).join(" / ")}`);
      return r.late ? null : r.lines;
    });
  }

  async games() {
    const sum = { games: 0, moves: 0, bad: 0, late: 0, digit: 0, endless: 0, patterns: new Set() };
    for (const jobs of await this.batches()) {
      const want = this.gold(jobs);
      const name = `${jobs[0].split("/").slice(0, 4).join(" ")}  種 ${jobs.map((j) => j.split("/")[4]).join("・")}`;
      if (!want) { sum.late++; console.log(`？ ${name}  Godot が ${this.o.limit} 秒で終わらない`); continue; }
      let ok = true;
      let digit = 0;
      sum.games += want.length;
      sum.moves += want.reduce((n, x) => n + x.moves.length, 0);
      sum.endless += want.filter((x) => x.out.t === 0).length;
      // 検査つきの変換と、play.mjs が使うふつうの変換の両方
      for (const checked of [true, false]) {
        const got = await inWorker({ kind: "games", jobs, opt: { root: this.o.root, checked } });
        for (let i = 0; i < Math.max(want.length, got.length); i++) {
          const a = want[i]; const b = got[i];
          const d = compare(a, b);
          if (!d) continue;
          const n = lastDigit(a, b);
          if (n > 0) { if (checked) { digit += n; sum.digit += n; } continue; }
          ok = false;
          if (++sum.bad <= 3) await this.explain(a, b, d, checked);
        }
        if (!ok) break;
      }
      sum.patterns.add(jobs[0].split("/")[0]);
      console.log(`${ok ? "○" : "×"} ${name}  ${want.length} 試合 ${want.reduce((n, x) => n + x.moves.length, 0)} 手${digit ? `（うち ${digit} 手は、読みの値打ちの末尾の桁だけ違う）` : ""}`);
    }
    console.log(`試合：${sum.patterns.size} パターン ${sum.games} 試合 ${sum.moves} 手（検査つきの変換と、ふつうの変換の両方で）、食い違い ${sum.bad} 試合${sum.digit ? `、読みの値打ちの末尾の桁だけ違う手 ${sum.digit}` : ""}${sum.endless ? `、終わらない試合 ${sum.endless}（両方で同じ）` : ""}${sum.late ? `、時間切れ ${sum.late} 組` : ""}`);
    return sum.bad === 0 && sum.late === 0;
  }

  /** 食い違いの中身を、両方で状態を丸ごと出して比べる */
  async explain(a, b, d, checked) {
    const { job, game } = a ?? b;
    console.log(`  食い違い（${checked ? "検査つきの" : "ふつうの"}変換）：${job} の ${game + 1} 試合目、${d.at} 手目（${d.what.join("・")}）`);
    console.log(`    Godot ${JSON.stringify(d.a)?.slice(0, 400)}`);
    console.log(`    JS    ${JSON.stringify(d.b)?.slice(0, 400)}`);
    if (b?.out.error) console.log(`    JS が止まった：${b.out.stack}`);
    if (!a || !b) return;
    for (const at of [d.at - 1, d.at]) {
      if (at < 0 || at >= Math.min(a.moves.length, b.moves.length)) continue;
      const g = this.godot(TRACE, [`--jobs=${job}`, `--dump=${at}`, `--game=${game}`]).lines[0];
      const j = (await inWorker({ kind: "games", jobs: [job], opt: { root: this.o.root, checked }, dump: { game, at } }))[game]?.full;
      if (!g || !j) { console.log(`    ${at} 手目の中身を取れない（Godot ${!!g}・JS ${!!j}）`); continue; }
      const df = deepDiff(g, JSON.parse(j));
      console.log(`    ${at} 手目のあと：${df.length ? "\n      " + df.join("\n      ") : "JSON は同じ（違うなら型だけ：1 と 1.0 など）"}`);
    }
  }

  // ---------------------------------------------------------------- わざと壊す

  /** 変換をわざと壊して、採点が見つけるかを確かめる。どの試合の何手目で見つかったかも出す */
  async broken() {
    const want = this.specGold();
    const wild = (await this.fuzzGold())?.slice(0, 1);
    if (!want || !wild) return false;
    // 取ってある Godot の答えのうち、old は全部、読むボットは2組だけ使う（壊し方1つを数秒で終えるため）
    const old = (j) => j[0].includes("/old/old/");
    const list = (await this.batches()).filter((j) => this.gold(j, false));
    const use = [...list.filter(old), ...list.filter((j) => !old(j)).slice(0, 2)];
    const gold = new Map(use.flatMap((j) => this.gold(j, false)).map((g) => [`${g.job}#${g.game}`, g]));
    let ok = true;
    for (const [b, what] of [...Object.entries(COMPILE_BREAKS), ...Object.entries(RUNTIME_BREAKS).map(([k, v]) => [k, v[0]])]) {
      const s = await this.specRun(want, { breaks: [b] });
      const got = use.length ? await inWorker({ kind: "games", jobs: use.flat(), opt: { root: this.o.root, breaks: [b] } }) : [];
      const diff = got.map((g) => [g, compare(gold.get(`${g.job}#${g.game}`), g)]).filter(([, d]) => d);
      const z = await this.fuzzRun(wild, { breaks: [b] });
      ok &&= diff.length > 0 || s.bad.length > 0 || z.length > 0;
      console.log(`${diff.length || s.bad.length || z.length ? "○" : "×"} ${b}：${what}`);
      if (diff.length) {
        const [g, d] = diff[0];
        console.log(`    試合：${got.length} 試合のうち ${diff.length} 試合が食い違う。最初は ${g.job} の ${g.game + 1} 試合目 ${d.at} 手目（${d.what.join("・")}${g.out.error ? `「${g.out.error.slice(0, 60)}」` : ""}）`);
      } else console.log(`    試合：${got.length} 試合では見つからない`);
      console.log(`    spec：${s.bad.length ? `${s.bad.length} 件で見つかった（${s.bad[0].split("\n")[0].slice(0, 80)}）` : "見つからない"}`);
      console.log(`    fuzz：${z.length ? `${z.length} 個の関数で見つかった（${z[0].split("\n")[0].slice(0, 80)}）` : "見つからない"}`);
    }
    return ok;
  }
}

// ================================================================ 命令

async function main() {
  const o = { patterns: null, brains: ["old", "yomi"], seeds: [1], builds: ["preset", "swap"], stages: ["refuse", "spec", "fuzz", "games", "break"], fuzz: [1, 2, 3], again: false, root: ROOT, limit: 60 };
  for (const a of process.argv.slice(2)) {
    const [k, v] = a.replace(/^--/, "").split(/=(.*)/s);
    if (k === "again") o.again = true;
    else if (k === "root") { o.root = path.resolve(v); o.stages = ["games"]; } else if (["patterns", "brains", "builds", "stages"].includes(k)) o[k] = v.split(",");
    else if (k === "seeds" || k === "fuzz") o[k] = v.split(",").map(Number);
    else { console.error(`知らない引数 ${a}`); process.exit(2); }
  }
  try { ensure({ root: o.root }); } catch (e) {
    if (e.name !== "GdError") throw e;
    console.error(`変換できない ${e.message}`);
    process.exit(1);
  }
  if (o.brains.some((b) => b.split("-").includes("max")) && !fs.existsSync(path.join(o.root, "src/tag/bot_max.gd"))) {
    console.error(`ボット max は使えない：${o.root} に src/tag/bot_max.gd が無い`);
    process.exit(2);
  }
  const c = new Check(o);
  let good = true;
  for (const st of o.stages) {
    if (!["refuse", "spec", "fuzz", "games", "break"].includes(st)) { console.error(`知らない段 ${st}`); process.exit(2); }
    const t = performance.now();
    const runs = c.runs;
    const ok = await (st === "break" ? c.broken() : c[st]());
    good &&= ok;
    console.log(`${ok ? "合格" : "不合格"}：${st}（${((performance.now() - t) / 1000).toFixed(1)} 秒、Godot を ${c.runs - runs} 回）\n`);
  }
  process.exit(good ? 0 : 1);
}

if (isMainThread && process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
