// 変換の命令。
//   node tools/gd2js/convert.mjs [--root <プロジェクトの根>] [--out <書き出し先.mjs>] [--checked] [--break=div,sort] [--entry <.gd>]… [--quiet]
// 入口を書かなければ、ルール・札・ボットの一式（ENTRIES）を変換する。
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { Compiler } from "./compiler.mjs";

export const HERE = path.dirname(fileURLToPath(import.meta.url));
export const ROOT = path.resolve(HERE, "../..");
export const BUILD = path.join(HERE, "build");

/** 変換の入口。ここから preload / load で指されている物も一緒に入る。 */
export const ENTRIES = ["game", "cards", "ext", "ext_list", "pool_list", "colors", "bot", "bot_yomi", "patterns", "build", "swap", "series"].map((n) => `src/tag/${n}.gd`);
/** あれば入れる物（# の後ろは、その中の使う関数だけ。山の作り方を tools/bench.gd と同じにするため） */
export const OPTIONAL = ["src/tag/bot_max.gd", "src/tag/bot_value.gd", "src/tag/bot_learned.gd", "src/tag/bot_quick.gd", "tools/bench.gd#decks_of,any_decks"];
const FOLDERS = ["src/tag/ext", "src/tag/pools"];

export function entriesOf(root) {
  const out = [...ENTRIES, ...OPTIONAL.filter((f) => fs.existsSync(path.join(root, f.split("#")[0])))];
  for (const d of FOLDERS) for (const f of fs.readdirSync(path.join(root, d)).sort()) if (f.endsWith(".gd")) out.push(`${d}/${f}`);
  return out;
}

const read = (f) => fs.readFileSync(path.join(HERE, f), "utf8");
const TOOL = ["lexer.mjs", "parser.mjs", "builtins.mjs", "compiler.mjs", "runtime.mjs", "convert.mjs"];

/** わざと壊すとき（check.mjs の break の段が、採点で見つかるかを確かめる）に、実行時の補助へ入れる変更 */
export const RUNTIME_BREAKS = {
  sort: ["並べ替えを、JS の安定な sort にする", "export function $sortWith(a, lessThan) {", "export function $sortWith(a, lessThan) {\n  a.sort((x, y) => (lessThan(x, y) ? -1 : lessThan(y, x) ? 1 : 0)); return;"],
  eq: ["配列・辞書を、中身でなく同じ物かどうかで比べる", "export function $same(a, b) {", "export function $same(a, b) {\n  return a === b;"],
  clone: ["duplicate(true) を浅い写しにする", "export function $deep(v) {", "export function $deep(v) {\n  return Array.isArray(v) ? v.slice() : { ...v };"],
  truth: ["空の配列・辞書を真とみなす（JS の真偽）", "export const $t = (v) => (typeof v === \"boolean\" ? v : $t2(v));", "export const $t = (v) => !!v;"],
  hash: ["指紋を 8 ビットに縮める（違う局面を同じと見る）", "const fmix = (h) => {", "const fmix = (h) => {\n  h &= 0xff;"],
  float: ["1.0 と 1 を区別しない", "export const $F = (x) => (Number.isInteger(x) ? box(x) : x);", "export const $F = (x) => x;"],
};
/** 変換のしかたを変える壊し方（compiler.mjs の breaks） */
export const COMPILE_BREAKS = {
  div: "整数どうしの割り算を、小数の割り算にする",
  rng: "64bit の積の下位を、ふつうの数の積から取る（桁が落ちる）",
  mul: "整数の積を 32bit で回す",
  intkey: "整数の鍵を、数字の文字列の鍵にする（順番が変わる）",
  order: "裸のメンバー変数を、書いた順に読む",
  capture: "内包の func に、外の変数をそのまま見せる",
};

/** 実行時の補助のうち、自分を呼ぶこの関数を、深さごとの写しに分ける（$deep → $deep・$deep_1・…）。働きは同じ。
 *  V8 の近道は「その行を通る辞書の形」が少ないほど効くので、卓の段（状態・席・札・札の中）で行を分けると速い */
const LEVELS = { $deep: 7, $hash: 7 };
function splitLevels(rt) {
  for (const [name, n] of Object.entries(LEVELS)) {
    const q = name.replace("$", "\\$");
    const m = new RegExp(`^export function ${q}\\(v\\) \\{\\n[\\s\\S]*?^\\}`, "m").exec(rt);
    if (!m) throw new Error(`runtime.mjs に ${name} が見つからない`);
    const at = (i) => (i === 0 ? name : `${name}_${i}`);
    const body = m[0].replace(/^export function [^\n]*\n/, "");
    const copies = Array.from({ length: n }, (_, i) => `${i === 0 ? "export " : ""}function ${at(i)}(v) {\n${body.replace(new RegExp(`${q}\\(`, "g"), () => `${at(Math.min(i + 1, n - 1))}(`).replace(/\bLEVEL\b/g, String(i))}`);
    rt = rt.replace(m[0], () => copies.join("\n"));
  }
  return rt;
}

/** 変換して文字列で返す。{ code, hash, files, notes } */
export function convert(o = {}) {
  const root = path.resolve(o.root ?? ROOT);
  const breaks = o.breaks ?? [];
  const c = new Compiler({ root, entries: o.entries ?? entriesOf(root), checked: o.checked, breaks });
  const body = c.compile();
  let rt = read("runtime.mjs");
  for (const b of breaks) {
    if (b in COMPILE_BREAKS) continue;
    const r = RUNTIME_BREAKS[b];
    if (!r) throw new Error(`知らない壊し方 ${b}`);
    if (!rt.includes(r[1])) throw new Error(`壊し方 ${b} の当てる場所が runtime.mjs に無い`);
    rt = rt.replace(r[1], () => r[2]);
  }
  rt = splitLevels(rt);
  const names = [...rt.matchAll(/^export (?:const|let|function|class) ([\w$]+)/gm)].map((m) => m[1]);
  rt = rt.replace(/^export (?=(const|let|function|class) )/gm, "");
  const files = [...c.scripts.values()].map((s) => s.rel).sort();
  const code = `// 自動で作ったもの（tools/gd2js/convert.mjs）。手で直さない。もとは .gd\n${rt}\n${/[\ud800-\udfff]/.test(body) ? "$setAstral(true);\n" : ""}${body}\nexport const rt = { ${names.join(", ")} };\n`;
  return { code, files, notes: [...new Set(c.notes)], failed: c.failed, reorders: c.reorders };
}

/** もとの .gd と変換器の中身の指紋。変わっていなければ作り直さない */
export function fingerprint(root, files, extra = "") {
  const h = crypto.createHash("md5");
  for (const f of TOOL) h.update(read(f));
  h.update(extra);
  for (const f of files) { h.update(f); const p = path.join(root, f); h.update(fs.existsSync(p) ? fs.readFileSync(p) : "-"); }
  return h.digest("hex");
}

const fileList = (used, entries) => [...new Set([...used, ...entries.map((e) => e.split("#")[0])])].sort();

/** 新しければそのまま、古ければ変換し直して、束のファイルの道を返す */
export function ensure(o = {}) {
  const root = path.resolve(o.root ?? ROOT);
  const tag = [o.name ?? "rules", o.checked ? "checked" : "", ...(o.breaks ?? []).map((b) => `break-${b}`), root === ROOT ? "" : crypto.createHash("md5").update(root).digest("hex").slice(0, 6)].filter(Boolean).join(".");
  const out = path.resolve(o.out ?? path.join(BUILD, `${tag}.mjs`));
  const meta = `${out}.json`;
  const entries = o.entries ?? entriesOf(root);
  const extra = JSON.stringify([o.checked ?? false, o.breaks ?? [], entries]);
  if (!o.force && fs.existsSync(out) && fs.existsSync(meta)) {
    const m = JSON.parse(fs.readFileSync(meta, "utf8"));
    const now = fileList(m.files, entries);
    if (m.hash === fingerprint(root, now, extra)) return { out, fresh: false, ...m };
  }
  const t = performance.now();
  const r = convert({ ...o, root });
  const files = fileList(r.files, entries);
  const m = { hash: fingerprint(root, files, extra), files, notes: r.notes, reorders: r.reorders };
  fs.mkdirSync(path.dirname(out), { recursive: true });
  // 途中まで書いたものを、ほかの worker が読まないように、書き終えてから名前を変える
  const tmp = `${out}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, r.code);
  fs.renameSync(tmp, out);
  fs.writeFileSync(`${meta}.${process.pid}.tmp`, JSON.stringify(m));
  fs.renameSync(`${meta}.${process.pid}.tmp`, meta);
  return { out, fresh: true, ms: Math.round(performance.now() - t), ...m };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const o = { entries: undefined, breaks: [] };
  const argv = process.argv.slice(2);
  let quiet = false;
  for (let i = 0; i < argv.length; i++) {
    const [k, v0] = argv[i].split(/=(.*)/s);
    const val = () => v0 ?? argv[++i];
    if (k === "--root") o.root = val();
    else if (k === "--out") o.out = val();
    else if (k === "--entry") (o.entries ??= []).push(val());
    else if (k === "--checked") o.checked = true;
    else if (k === "--break") o.breaks = val().split(",").filter(Boolean);
    else if (k === "--quiet") quiet = true;
    else { console.error(`知らない引数 ${argv[i]}`); process.exit(2); }
  }
  try {
    const r = ensure({ ...o, force: true });
    if (!quiet) for (const n of r.notes) console.log(`注意 ${n}`);
    console.log(`変換した：${r.files.length} ファイル → ${r.out}（${(fs.statSync(r.out).size / 1024).toFixed(0)} KB、${r.ms} ms）`);
  } catch (e) {
    if (e.name !== "GdError") throw e;
    console.error(`変換できない ${e.message}`);
    process.exit(1);
  }
}
