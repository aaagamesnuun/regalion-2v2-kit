// 直す場所：札の数字が書いてあるファイルと行。
// 箱の .gd には「<元のファイル> から書き出す」と頭に書いてある物がある（手で直すと次の書き出しで消える）ので、元までたどる。
import fs from 'node:fs';
import path from 'node:path';

export function sourceOf(root, pool) {
  let at = `src/tag/pools/${pool}.gd`;
  const via = [];
  for (let hop = 0; hop < 3; hop++) {
    const f = path.join(root, at);
    if (!fs.existsSync(f)) return null;
    const m = fs.readFileSync(f, 'utf8').split('\n').slice(0, 6).join('\n').match(/([\w./-]+)\s*が\s*(\S+?)\s*から書き出す/);
    if (!m || !fs.existsSync(path.join(root, m[2]))) break;
    via.push({ file: at, by: m[1] });
    at = m[2];
  }
  return { file: at, via, lines: fs.readFileSync(path.join(root, at), 'utf8').split('\n') };
}
// 札の行：id と名前の両方がある行 → 名前がまるごと入っている行 → id の行
export function lineOf(src, card) {
  if (!src) return null;
  const has = f => { const i = src.lines.findIndex(f); return i < 0 ? null : i + 1; }, esc = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), name = new RegExp(`(^|["|《\\s])${esc(card.name)}(["|》\\s]|$)`);
  const line = has(l => l.includes(`"${card.id}"`) && l.includes(card.name)) ?? has(l => name.test(l)) ?? has(l => l.includes(`"${card.id}"`));
  return line ? { file: src.file, line, via: src.via } : null;
}
