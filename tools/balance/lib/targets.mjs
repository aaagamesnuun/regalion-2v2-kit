// 目標：先攻・長さ・山切れと、札に許す幅。既定（targets.json）に、箱ごとの上書きを重ねる。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const HERE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = f => JSON.parse(fs.readFileSync(f, 'utf8'));
const merge = (a, b) => { const o = { ...a }; for (const [k, v] of Object.entries(b || {})) o[k] = v && typeof v === 'object' && !Array.isArray(v) && a?.[k] && typeof a[k] === 'object' && !Array.isArray(a[k]) ? merge(a[k], v) : v; return o; };

export function loadTargets(pattern, file) {
  const own = file || path.join(HERE, 'targets', `${pattern}.json`);
  if (file && !fs.existsSync(file)) throw new Error(`目標のファイルがありません：${file}`);
  const t = merge(read(path.join(HERE, 'targets.json')), fs.existsSync(own) ? read(own) : {});
  for (const k of ['first', 'turns', 'fatigue']) if (!Array.isArray(t[k]) || !(t[k][0] < t[k][1])) throw new Error(`目標 ${k} は [下, 上] で書いてください`);
  if (!(t.card.band > 0 && t.card.band < 0.5)) throw new Error('card.band は 0〜0.5（0.05 なら ±5 点）です');
  t.from = fs.existsSync(own) ? own : null;
  return t;
}
// 札ごとの許す幅・ねらいの強さ。card.cards = { "<札の id>": { "band": 0.08, "center": 0.03, "lock": ["cost"], "note": "切り札なので強めでよい" } }
export const bandOf = (t, card) => t.card.cards[card.id]?.band ?? t.card.rarity[card.rarity] ?? t.card.band;
export const centerOf = (t, card) => t.card.cards[card.id]?.center ?? 0;
export const locksOf = (t, card) => [...(t.fix.lock || []), ...(t.card.cards[card.id]?.lock || [])];

// 数 { v, lo, hi } が目標 [下, 上] の中か。out＝幅ごと外、edge＝真ん中は外だが幅がかかる、in＝幅ごと中、unsure＝中だが幅がはみ出す
export function judge(x, [lo, hi]) {
  if (!Number.isFinite(x.v)) return 'unsure';
  if (x.lo > hi || x.hi < lo) return 'out';
  if (x.v > hi || x.v < lo) return 'edge';
  return x.lo >= lo && x.hi <= hi ? 'in' : 'unsure';
}
