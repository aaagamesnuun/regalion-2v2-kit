// 札の数字の小さな変更を並べる（box_try.py が呼ぶ）。node tools/botlab/box_steps.mjs --pattern=night_k --cards=nk083:-1,nk059:1 [--bundle=…]   :-1 は弱める向き、:1 は強める向き
import { open } from "../gd2js/play.mjs";
import { steps } from "../balance/lib/fixes.mjs";
import { patchText } from "../balance/lib/patch.mjs";

const o = { pattern: "", cards: "", bundle: "tools/gd2js/build/botlab.mjs" };
for (const s of process.argv.slice(2)) { const m = /^--(\w+)=(.*)$/.exec(s); if (m && m[1] in o) o[m[1]] = m[2]; }
const R = await open({ bundle: (await import("node:path")).resolve(o.bundle) }); const Core = R.lib["tools/balance/core.gd"];
const over = Core.open_box(o.pattern, "preset", {}); const box = JSON.parse(R.rt.JSONClass.stringify(Core.box_info(o.pattern, "preset", over))); const out = {};
for (const x of o.cards.split(",")) {
  const [id, way] = x.split(":"); const c = box.cards.find((k) => k.id === id); if (!c) throw new Error(`札が無い：${id}`);
  const one = steps(c, [], box.trigs).map((s) => { const patch = patchText(s.list); const r = Core.rate_of(patch); let d = r.after - r.before; if (Math.abs(d) < 0.05 && s.guess) d = s.guess; if (s.kinds[0] === "cost") d = s.list[0].value < c.cost ? 1 : -1; return { patch, label: s.label, units: s.units, kind: s.kinds[0], d }; }).filter((s) => s.d * Number(way) > 0.02);
  const two = []; for (const a of one) for (const b of one) if (a.patch < b.patch && a.units + b.units <= 3 && a.patch.split("=")[0] !== b.patch.split("=")[0]) two.push({ patch: `${a.patch}/${b.patch}`, label: `${a.label}・${b.label}`, units: a.units + b.units, kind: `${a.kind}+${b.kind}`, d: a.d + b.d });
  out[id] = { name: c.name, text: c.text, one, two };
}
console.log("STEPS " + JSON.stringify(out));
