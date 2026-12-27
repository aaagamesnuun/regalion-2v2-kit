// Godot の目（src/tag/bot_eye.gd）と Node の目（eye.mjs）が、同じ盤に同じ数・同じ手を出すかを見る。
//   node tools/botlab/eye_check.mjs [--eye=src/tag/eye.bin] [--patterns=night_k,v040] [--games=3]
import path from "node:path";
import { spawnSync } from "node:child_process";
import { open, usePattern } from "../gd2js/play.mjs";
import { Eye, readPack } from "./eye.mjs";
import { ensure, entriesOf, ROOT } from "../gd2js/convert.mjs";

const o = { eye: "src/tag/eye.bin", patterns: "night_k,v040", games: "3" };
for (const s of process.argv.slice(2)) { const m = /^--(\w+)=(.*)$/.exec(s); if (!m || !(m[1] in o)) throw new Error(`知らない引数 ${s}`); o[m[1]] = m[2]; }
o.eye = path.resolve(o.eye);
const R = await open({ bundle: ensure({ name: "botlab", entries: [...entriesOf(ROOT), "src/tag/bot_value.gd", "tools/balance/core.gd"] }).out });
const mine = [];
for (const pat of o.patterns.split(",")) {
  const u = usePattern(R, pat, "preset"); const p = readPack(o.eye, R.Cards.pool_id()); const eye = new Eye(R, p.spec, p.w); eye.use(R.Cards.pool_id()); const ps = R.Cards.presets();
  for (let i = 0; i < Number(o.games); i++) {
    const g = R.Game.$new(); g.log_on = false; g.setup(777 + i + 7919, [0, 1, 2, 3].map((c) => ps[(c % 2) % ps.length]), u.over);
    for (let n = 1; !g.s.over && n <= 200; n++) {
      const t = g.s.turn_team;
      for (let k = 0; k < 60; k++) {
        const m = eye.move(g, t); mine.push([pat, i, n, eye.value(g, t, false), eye.value(g, t, true), m.k ? `${m.k}${m.target ?? 0}` : "-"]);
        const a = R.Bot.best(g, [t * 2, t * 2 + 1]); if (R.rt.$dempty(a) || !R.Bot.apply(g, a)) break; R.Bot.settle(g);
      }
      if (!g.s.over) g.end_turn();
    }
  }
}
const r = spawnSync("godot", ["--headless", "-s", "tools/botlab/eye_check.gd", "--", `--eye=${o.eye}`, `--patterns=${o.patterns}`, `--games=${o.games}`], { cwd: ROOT, encoding: "utf8", maxBuffer: 1 << 28 });
const his = r.stdout.split("\n").filter((l) => l.startsWith("EYE ")).map((l) => { const [, p, i, n, x, y, m] = l.split(" "); return [p, Number(i), Number(n), Number(x), Number(y), m]; });
let bad = 0; let move = 0; let most = 0;
for (let i = 0; i < Math.max(mine.length, his.length); i++) {
  const a = mine[i]; const b = his[i];
  const d = a && b ? Math.max(Math.abs(a[3] - b[3]), Math.abs(a[4] - b[4])) : 9; most = Math.max(most, d);
  if (!a || !b || a[0] !== b[0] || a[2] !== b[2] || d > 0.002) { if (bad++ < 5) console.log("ちがう", i, JSON.stringify(a), JSON.stringify(b)); } else if (a[5] !== b[5]) move++;
}
console.log(r.stdout.split("\n").filter((l) => l.startsWith("EYETIME")).join("\n"));
if (!his.length) console.log((r.stderr || r.stdout).split("\n").slice(0, 12).join("\n"));
console.log(`EYE_CHECK 盤${mine.length} 食い違い${bad} 手の違い${move}（同点の選び方） いちばん大きなずれ ${most.toFixed(5)}`);
process.exit(bad || !his.length ? 1 : 0);
