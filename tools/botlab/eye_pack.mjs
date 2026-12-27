// 育てた目を、遊ぶ版の1つのファイル（src/tag/eye.bin）に詰める。箱ごとに、要る行と網を分けて置き、数は 16 ビットに丸める。
//   node tools/botlab/eye_pack.mjs [--out=src/tag/eye.bin] [--keep] <重み.bin>[=箱,箱] …
//   同じフォルダの spec.json を使う。箱を書かなければ、その目の全部の箱。同じ箱が2度出たら、あとに書いたほう（土台 → 箱ごとの仕上げ、の順に書く）
//   --keep を付けると、いまのファイルにある箱は残して、渡した箱だけ入れ替える
import fs from "node:fs";
import path from "node:path";
import { H, ROLES, readWeights } from "./eye.mjs";

let out = "src/tag/eye.bin"; let keep = false; const src = [];
for (const s of process.argv.slice(2)) { const m = /^--out=(.*)$/.exec(s); if (m) { out = m[1]; continue; } if (s === "--keep") { keep = true; continue; } const [f, p] = s.split("="); src.push([f, p ? p.split(",") : null]); }
const pools = {}; const R = ROLES.length;
if (keep && fs.existsSync(out)) {
  const b = fs.readFileSync(out); const n = b.readUInt32LE(0); const q = JSON.parse(b.toString("utf8", 4, 4 + n));
  const get = (s) => ({ k: s.k, a: new Int16Array(b.buffer.slice(b.byteOffset + 4 + n + s.at, b.byteOffset + 4 + n + s.at + s.n * 2)) });
  for (const k in q.pools) { const p = q.pools[k]; pools[k] = { ...p, free: get(p.free), rows: get(p.rows), net: Object.fromEntries(Object.entries(p.net).map(([a, s]) => [a, get(s)])) }; }
}
const small = (a) => { let k = 0; for (const x of a) k = Math.max(k, Math.abs(x)); k = k / 32767 || 1; return { k, a: Int16Array.from(a, (x) => Math.round(x / k)) }; };
for (const [file, only] of src) {
  const spec = JSON.parse(fs.readFileSync(path.join(path.dirname(file), "spec.json"), "utf8")); const w = readWeights(file);
  for (const pool of only ?? spec.pools) {
    if (!spec.pools.includes(pool)) throw new Error(`${file} に箱 ${pool} は無い（${spec.pools.join("・")}）`);
    const ids = spec.cards.map((c, i) => [c, i]).filter(([c]) => c.startsWith(pool + "/") || c.startsWith("*/"));
    const rows = new Float32Array(ids.length * R * H); ids.forEach(([, i], j) => rows.set(w.T.subarray((spec.n + i * R) * H, (spec.n + (i + 1) * R) * H), j * R * H));
    pools[pool] = { note: `${path.basename(path.dirname(file))}/${path.basename(file)}`, num: spec.num, n: spec.n, kws: spec.kws, flags: spec.flags, dyn: spec.dyn, ids: ids.map(([c]) => c.split("/")[1]),
      free: small(w.T.subarray(0, spec.n * H)), rows: small(rows), net: Object.fromEntries(["b", "ve", "W2", "b2", "o", "s", "c"].map((k) => [k, small(w[k])])) };
  }
}
const parts = []; let at = 0;
const put = (s) => { parts.push(Buffer.from(s.a.buffer, s.a.byteOffset, s.a.byteLength)); const r = { at, n: s.a.length, k: s.k }; at += s.a.byteLength; return r; };
const head = { pools: Object.fromEntries(Object.entries(pools).map(([k, p]) => [k, { ...p, free: put(p.free), rows: put(p.rows), net: Object.fromEntries(Object.entries(p.net).map(([a, s]) => [a, put(s)])) }])) };
let h = Buffer.from(JSON.stringify(head)); h = Buffer.concat([h, Buffer.alloc((4 - (h.length % 4)) % 4, 32)]); const len = Buffer.alloc(4); len.writeUInt32LE(h.length);
fs.writeFileSync(out, Buffer.concat([len, h, ...parts])); console.log(`${out} ${(fs.statSync(out).size / 1024).toFixed(0)}KB 箱${Object.keys(pools).length}：${Object.entries(pools).map(([k, p]) => `${k}=${p.note}`).join(" ")}`);
