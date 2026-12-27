// 箱をボットどうしで大量に打って、バランスを見る。要るのは Node だけ（Godot も Python も GPU も要らない）。
//   node tools/measure.mjs <箱のid> [--games=2000] [--bot=yomi] [--workers=数] [--rule=life:30,hand_second:4]
//   bot … yomi（既定。手番をまるごと読む）／old（1手だけ読む。速いが弱い）／max（返しの手まで読む。強いが遅い）
//   出る物：画面のまとめと out/<箱>.md（札ごとの表）
// 先攻の勝率と長さは、本番と同じ二番勝負で。札の強さは、箱の札からくじ引きで組んだ山で。札の「強さ」＝その札を引いた席のチームの勝率 − 引かなかったとき（同じ希少度の平均を 0 にそろえた点）。
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const o = { games: 2000, bot: "yomi", workers: Math.max(1, Math.min(8, os.cpus().length - 2)), rule: "", seed: 1 };
let box = "";
for (const s of process.argv.slice(2)) {
  const m = /^--(\w+)=(.*)$/.exec(s);
  if (!m) { box = s; continue; }
  if (!(m[1] in o)) { console.error(`知らない引数 ${s}`); process.exit(1); }
  o[m[1]] = typeof o[m[1]] === "number" ? Number(m[2]) : m[2];
}
if (!box) { console.log(fs.readFileSync(fileURLToPath(import.meta.url), "utf8").split("\n").filter((l) => l.startsWith("//")).map((l) => l.slice(3)).join("\n")); process.exit(1); }

/** ボットの対戦を回して、1試合1行の記録を返す */
function play(build, games, pattern = box, plain = false) {
  const tmp = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "regalion-")), "games.jsonl");
  const rules = o.rule && !plain ? o.rule.split(",").map((x) => `--${x.replace(":", "=")}`) : [];
  const r = spawnSync(process.execPath, [path.join(ROOT, "tools/gd2js/play.mjs"), `--pattern=${pattern}`, `--build=${build}`, `--brain=${o.bot}`, `--seed-from=${o.seed}`, `--seed-count=${games}`, `--workers=${o.workers}`, `--out=${tmp}`, ...rules], { cwd: ROOT, stdio: ["ignore", "ignore", "inherit"] });
  if (r.status !== 0) { console.error("対戦が止まった"); process.exit(1); }
  const out = fs.readFileSync(tmp, "utf8").trim().split("\n").map((l) => JSON.parse(l));
  fs.rmSync(path.dirname(tmp), { recursive: true });
  return out;
}

const { open } = await import("./gd2js/play.mjs");
const R = await open();
R.Patterns.apply(box);
if (R.Cards.pool_id() !== R.Patterns.get_def(box).pool || R.Patterns.get_def(box).id !== box) { console.error(`箱「${box}」がゲームに無い。先に python3 tools/box.py build ${box}`); process.exit(1); }
const ids = [...R.Cards.box()]; const card = (id) => R.Cards.get_card(id); const base = (id) => id.replace(/\++$/, "");

const pct = (x) => `${(100 * x).toFixed(1)}%`;
const rate = (a) => { const p = a.reduce((x, y) => x + y, 0) / a.length; return [p, 1.96 * Math.sqrt(p * (1 - p) / a.length)]; };
const rows = play("any", o.games); const real = play("swap", Math.max(100, Math.round(o.games / 4))).filter((g) => g.t > 0);
const done = rows.filter((g) => g.t > 0);
const won = (g, team) => (g.w === team ? 1 : g.w === 1 - team ? 0 : 0.5);
const [first, fe] = rate(real.map((g) => won(g, g.f)));      // 先攻の勝率は、本番と同じ二番勝負（開封→交換→山づくり）で見る。くじ引きの山は先攻が 10点ほど高く出る
// 席の番号は 0・1 と 2・3 が組
const st = new Map(ids.map((i) => [i, { in: 0, out: 0, inW: 0, outW: 0, seen: 0, cast: 0 }]));
for (const g of done) for (let s = 0; s < 4; s++) {
  const w = won(g, s >> 1); const have = new Set([...g.start[s], ...g.draws[s].map((d) => d[1])].map(base));
const cast = new Set(Object.keys(g.cast[s]).map(base));
  for (const id of new Set(g.decks[s].map(base))) {
    const x = st.get(id); if (!x) continue;
    if (have.has(id)) { x.in++; x.inW += w; x.seen++; if (cast.has(id)) x.cast++; } else { x.out++; x.outW += w; }
  }
}
const list = ids.map((id) => {
  const x = st.get(id); const p = x.inW / Math.max(1, x.in); const q = x.outW / Math.max(1, x.out);
  return { id, c: card(id), rar: R.Cards.rarity(id), d: 100 * (p - q), e: 196 * Math.sqrt(p * (1 - p) / Math.max(1, x.in) + q * (1 - q) / Math.max(1, x.out)), n: x.in, cast: x.cast / Math.max(1, x.seen) };
});
for (const r of "CURM") { const g = list.filter((x) => x.rar === r); const m = g.reduce((a, x) => a + x.d, 0) / Math.max(1, g.length); for (const x of g) x.s = x.d - m; }
list.sort((a, b) => b.s - a.s);
const hard = (x) => (x.s - x.e > 8 ? "強すぎ" : x.s + x.e < -8 ? "弱すぎ" : x.e > 8 ? "試合不足" : "");
const turns = real.map((g) => g.t).sort((a, b) => a - b); const q = (k) => turns[Math.floor((turns.length - 1) * k)];
// 同じボット・同じ測り方の「血盟」（最強ボットどうしでは先攻 53% の箱）を物差しにする。1回測ったら out/base.json に取っておく
const baseFile = path.join(ROOT, "out/base.json"); const saved = fs.existsSync(baseFile) ? JSON.parse(fs.readFileSync(baseFile, "utf8")) : {};
if (!saved[o.bot]) { saved[o.bot] = rate(play("swap", 1000, "night_k", true).filter((g) => g.t > 0).map((g) => won(g, g.f)))[0]; fs.mkdirSync(path.dirname(baseFile), { recursive: true }); fs.writeFileSync(baseFile, JSON.stringify(saved)); }
const ref = saved[o.bot]; const side = first - fe > ref + 0.03 ? " ← 先攻が有利すぎる" : first + fe < ref - 0.08 ? " ← 後攻が有利すぎる" : "";
const name = R.Patterns.get_def(box).name; const maxE = Math.max(...list.map((x) => x.e));
const head = [
  `# ${name}（${box}）の測定`,
  "",
  `ボット ${o.bot} どうし・二番勝負 ${real.length}戦（先攻と長さ）・くじ引きの山 ${rows.length}戦（札の強さ）${o.rule ? `・決まりの上書き ${o.rule}` : ""}`,
  "",
  `- 先攻の勝率：${pct(first)}（±${pct(fe)}）。物差しの「血盟」は、同じ測り方で ${pct(ref)}${side}`,
  `- 長さ：まん中 ${q(0.5)}手番（短いほうの1割 ${q(0.1)}・長いほうの1割 ${q(0.9)}。両チームの手番を足した数）${rows.length > done.length ? `　／ 決着しない試合 ${rows.length - done.length}` : ""}`,
  `- 壊れている疑いの札：${list.filter((x) => /すぎ/.test(hard(x))).map((x) => `《${x.c.name}》${hard(x)}（${x.s > 0 ? "+" : ""}${x.s.toFixed(0)}）`).join("・") || "なし"}`,
  ...(maxE > 8 ? [`- 札ごとの誤差が最大 ±${maxE.toFixed(0)}点ある。札を判断するには --games=${Math.ceil(rows.length * (maxE / 6) ** 2 / 1000) * 1000} くらいに増やす`] : []),
];
const table = ["", "強さは、同じ希少度の平均との差（点）。±は95%の幅。強弱はあってよく、直すのは「強すぎ」「弱すぎ」だけでよい。", "", "| 札 | 希少度 | コスト | 強さ | ± | 引いて出せた | 引いた回数 | |", "|---|---|---|---|---|---|---|---|",
  ...list.map((x) => `| ${x.c.name} | ${x.rar} | ${x.c.cost} | ${x.s > 0 ? "+" : ""}${x.s.toFixed(1)} | ${x.e.toFixed(1)} | ${pct(x.cast)} | ${x.n} | ${hard(x)} |`)];
fs.mkdirSync(path.join(ROOT, "out"), { recursive: true });
fs.writeFileSync(path.join(ROOT, "out", `${box}.md`), [...head, ...table, ""].join("\n"));
console.log(`\n${head.slice(2).filter(Boolean).join("\n")}\n\n札ごとの表：out/${box}.md`);
