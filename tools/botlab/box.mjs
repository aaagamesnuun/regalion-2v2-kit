// 箱（カードプール）を1つ渡すと：強いボットを育てる → 大量に打って測る → 壊れた札の直し方をためす → 直した箱でもう一度育てて測る → 報告、まで行う。
//   node tools/botlab/box.mjs <箱> [--steps=eye,study,try,again,report] [--patch='nk083.cost=3/rule.coins=1'] [--quick] [--py=python] [--workers=8] [--out=qa/botlab] [--with=v040,hue]
//   eye     土台（tools/botlab/base.pt。全部の箱で育てた目）から、この箱だけで短く育てる（札の数字を替えたら、その箱で育て直す）
//   study   先後・札の強さ・相性・構築の面白さ・試合の面白さ（study.json）
//   two     二番勝負の構築の面白さ（相方を替えると良い20枚が何枚変わるか・組み直しの値打ち・両方が得する交換。two.json）
//   try     壊れている札の数字を1か所ずつ替えて打ち直し、おすすめを選ぶ（try.json）
//   again   おすすめ（か --patch）を当てた箱を <箱>~after として、eye と study をやり直す
//   report  読む報告（report.md。after があれば前後の比較つき）
//   終わった段は飛ばす（やり直すなら --fresh）。--quick は量を 1/5 に。win2 で回すときは tools/botlab/win2.sh box <箱> …
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { ensure, entriesOf, ROOT } from "../gd2js/convert.mjs";

const HERE = path.dirname(fileURLToPath(import.meta.url)); const venv = path.join(os.homedir(), ".cache/regalion-botlab/venv/bin/python");
const o = { steps: "eye,study,try,again,report", patch: "", quick: false, fresh: false, py: fs.existsSync(venv) ? venv : "python", workers: Math.max(2, os.cpus().length - 4), out: "out/lab", with: "", bundle: "", base: path.join(HERE, "base.pt"), iters: 0, games: 0 };
let box = "";
for (const s of process.argv.slice(2)) { const m = /^--([\w-]+)(?:=(.*))?$/s.exec(s); if (!m) { box = s; continue; } if (!(m[1] in o)) throw new Error(`知らない引数 ${s}`); o[m[1]] = typeof o[m[1]] === "boolean" ? true : typeof o[m[1]] === "number" ? Number(m[2]) : m[2]; }
if (!box) { console.log(fs.readFileSync(fileURLToPath(import.meta.url), "utf8").split("\n").filter((l) => l.startsWith("//")).map((l) => l.slice(3)).join("\n")); process.exit(1); }
if (box.includes(",")) { for (const b of box.split(",")) { console.log(`\n#### ${b}`); const r = spawnSync(process.execPath, [fileURLToPath(import.meta.url), b, ...process.argv.slice(2).filter((x) => x !== box)], { stdio: "inherit" }); if (r.status !== 0) console.log(`${b} は止まった`); } console.log("全部の箱が終わり"); process.exit(0); } // 箱を , で並べると順に回す
const bundle = path.resolve(o.bundle || ensure({ name: "botlab", entries: [...entriesOf(ROOT), "src/tag/bot_value.gd", "tools/balance/core.gd"] }).out); const k = o.quick ? 0.2 : 1; const steps = o.steps.split(",");
const run = (file, a) => { console.log(`\n== ${file} ${a.filter((x) => !x.startsWith("--bundle")).join(" ")}`); const go = () => spawnSync(o.py, ["-u", path.join(HERE, file), ...a], { stdio: "inherit", env: { ...process.env, PYTHONUTF8: "1" } }); let r = go(); if (r.status !== 0) { console.log("もう一度だけ試す（始めの所で、まれに落ちる）"); r = go(); } if (r.status !== 0) { console.error(`止まった段：${file}`); process.exit(1); } };
const say = (f) => fs.existsSync(f) && !o.fresh; const n = (x) => String(Math.round(x * k));
function measure(dir, patch, first) {
  const common = [`--pattern=${box}`, `--workers=${o.workers}`, `--bundle=${bundle}`, ...(patch ? [`--patch=${patch}`] : [])]; const eye = path.join(dir, "eye"); fs.mkdirSync(dir, { recursive: true }); const iters = o.iters || (first ? 24 : 12); const done = path.join(eye, `w${String(iters).padStart(4, "0")}.bin`);
  if (steps.includes("eye") && !say(done)) { fs.rmSync(eye, { recursive: true, force: true }); run("eye_train.py", [`--dir=${eye}`, `--init=${first ? o.base : path.join(path.dirname(dir), box, "eye/last.pt")}`, `--patterns=${box}`, `--workers=${o.workers}`, `--bundle=${bundle}`, ...(patch ? [`--patch=${patch}`] : []), `--iters=${iters}`, `--games=${n(8000)}`, "--steps=200", "--lr=5e-4", "--lr1=5e-5", "--heat=0.15", "--heat1=0.1", "--every=100", "--pairs=40", "--save=4"]); }
  if (steps.includes("study") && !say(path.join(dir, "study.json"))) run("box_study.py", [`--dir=${dir}`, `--eye=${eye}`, ...common, `--games=${o.games || n(400000)}`, `--test=${n(30000)}`, `--fun=${n(20000)}`, `--first=${n(6000)}`]);
  if (steps.includes("two") && !say(path.join(dir, "two.json"))) run("box_two.py", [`--dir=${dir}`, `--eye=${eye}`, ...common, `--test=${n(20000)}`]);
  return { common, eye };
}
const A = path.resolve(o.out, box); const B = path.resolve(o.out, `${box}~after`); const m = measure(A, "", true);
if (steps.includes("try") && !o.patch && !say(path.join(A, "try.json"))) run("box_try.py", [`--dir=${A}`, `--eye=${m.eye}`, ...m.common, `--games=${n(12000)}`]);
const t = path.join(A, "try.json"); const patch = o.patch || (fs.existsSync(t) ? JSON.parse(fs.readFileSync(t, "utf8")).patch : "");
if (steps.includes("again") && patch) { const f = path.join(B, "patch.txt"); if (fs.existsSync(f) && fs.readFileSync(f, "utf8") !== patch) fs.rmSync(B, { recursive: true, force: true }); measure(B, patch, false); fs.writeFileSync(f, patch); }
if (steps.includes("report")) { const others = o.with.split(",").filter(Boolean).map((x) => path.resolve(o.out, x)).join(","); run("box_report.py", [`--dir=${A}`, `--with=${others}`]); if (fs.existsSync(path.join(B, "study.json"))) run("box_report.py", [`--dir=${B}`, `--before=${A}`, `--with=${others}`]); }
