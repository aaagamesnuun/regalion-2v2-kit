#!/usr/bin/env node
// tools/balance の Node 側の口。引数も出力も play.gd と同じ（Godot を起動しない。ルールとボットは tools/gd2js が変換した物）。
// 試合の芯は core.gd の1本だけ：ここでは、それを変換して呼ぶ。
//   node tools/balance/play.mjs --pattern=<id> --build=preset --brains=yomi,yomi --seed-from=1 --seed-count=20 [--tries=…] [--params=JSON]
//   GD2JS=<フォルダ> で、変換器の置き場を変えられる（既定 tools/gd2js）
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url)), ROOT = path.resolve(HERE, '../..');
export const converter = () => path.join(process.env.GD2JS ? path.resolve(process.env.GD2JS) : path.join(ROOT, 'tools/gd2js'), 'convert.mjs');
const stop = why => { console.error(`BALANCE: ${why}`); process.exit(1); };
const list = (v, sep) => (Array.isArray(v) ? v.map(String) : String(v ?? '').split(sep).map(s => s.trim()).filter(Boolean));

export async function open(file = process.env.BALANCE_BUNDLE || path.join(ROOT, 'qa/balance/build/rules.mjs')) {
  const { ensure, entriesOf } = await import(pathToFileURL(converter()).href);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const { out } = ensure({ root: ROOT, out: file, entries: [...entriesOf(ROOT), 'tools/balance/core.gd'] });      // 元の .gd が変わっていなければ作り直さない
  const { lib, rt } = await import(pathToFileURL(out).href), at = n => lib[`src/tag/${n}.gd`], R = { lib, rt, Cards: at('cards'), Bot: at('bot') };
  const { equip } = await import(pathToFileURL(path.join(path.dirname(converter()), 'play.mjs')).href);
  return { lib, rt, ready: equip(R), Core: lib['tools/balance/core.gd'], Patterns: lib['src/tag/patterns.gd'], say: v => rt.JSONClass.stringify(v) };
}

async function main() {
  const a = { pattern: '', build: '', brains: 'old', mode: 'play', tries: '', mix: '', patch: '', focus: '', deep: 0, seconds: 0 };
  let from = 1, count = 1;
  for (const arg of process.argv.slice(2)) {
    const m = arg.match(/^--([^=]+)=([\s\S]*)$/);
    if (!m) continue;
    if (m[1] === 'seed-from') from = +m[2];
    else if (m[1] === 'seed-count') count = +m[2];
    else if (m[1] === 'params') Object.assign(a, JSON.parse(m[2]));
    else a[m[1]] = m[2];
  }
  if (!fs.existsSync(converter())) stop(`Node 版のルールがありません（${path.relative(ROOT, converter())}）。--runner=godot を使ってください`);
  const { lib, ready, Core, Patterns, say } = await open();
  if (!Patterns.ids().includes(a.pattern)) stop(`箱（pattern）がありません：${a.pattern}　あるのは ${Patterns.ids().join('・')}`);
  const build = String(a.build || Core.default_build(a.pattern));
  if (!Core.BUILDS.includes(build)) stop(`山の作り方がありません：${build}　あるのは ${Core.BUILDS.join('・')}`);
  const over = Core.open_box(a.pattern, build, Core.rules_in(a)), tries = list(a.tries, ';'), mix = list(a.mix, ';'), focus = list(a.focus, ','), wrong = Core.wrong_of(a, tries, mix, focus);
  if (wrong) stop(wrong);
  if (a.mode === 'cards') return console.log('CARDS ' + say(Core.box_info(a.pattern, build, over)));
  if (a.mode === 'rate') { for (const t of tries) console.log('RATE ' + say(Core.rate_of(t))); return; }
  let brains = list(a.brains, ',');
  if (brains.length < 2) brains = [brains[0] ?? 'old', brains[0] ?? 'old'];
  const eye = ready();      // learned と quick に、この箱の目（src/tag/eye.bin）を持たせる
  if (brains.includes('quick') && !eye) stop(`早指しに要る目が、この箱には無い（tools/botlab/README.md）`);
  for (const b of brains) {
    const S = lib[`src/tag/bot_${b}.gd`];
    if (b !== 'old' && S) Core.minds[b] = S.$S;
    if (!Core.has_brain(b)) stop(`ボットがありません：${b}（src/tag/bot_${b}.gd）`);
  }
  const job = { build, brains, tries: tries.map(t => Core.side_of(t)), mix, patch: String(a.patch), focus, deep: Number(a.deep) || 0 };
  const t0 = performance.now(), limit = (Number(a.seconds) || 0) * 1000;
  for (let i = 0; i < count; i++) {
    if (limit > 0 && i > 0 && performance.now() - t0 > limit) break;
    fs.writeSync(1, 'GKSIM ' + say(Core.line(from + i, job, over, a.pattern)) + '\n');
  }
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
