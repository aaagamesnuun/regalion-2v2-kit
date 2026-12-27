// 1試合の記録（JSONL）を読み、集計しやすい形に直す。形の約束は README「1試合の記録」。
// ここで受け止める物：同じ試合の二重書き、壊れた行、コインやトークン（山に無い札）、draws が無い記録、体力の並びの1つずれ。
import fs from 'node:fs';

export function readJsonl(file) {
  const out = [];
  let bad = 0;
  for (const l of fs.readFileSync(file, 'utf8').split('\n')) {
    if (!l.trim()) continue;
    try { out.push(JSON.parse(l)); } catch { bad++; }      // 途中で止めたときの書きかけの行
  }
  if (bad) out.bad = bad;
  return out;
}
export const ruleKey = o => Object.entries(o || {}).sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([k, v]) => `${k}=${JSON.stringify(v)}`).join(',');
export const keyOf = r => [r.pattern ?? r.pool, r.build, (r.brains || []).join('-'), ruleKey(r.rules), r.patch || '', r.seed, r.game || 0].join('|');

// 記録の列 → { ids, index, games, notes }。ids は山に出てきた札。1試合ぶんは { seed, f, y（チーム0の結果）, t, life, seats: [{ x, c, ev }] }
// ev は引きの並び [{ t 手番, xs 来た札, lot くじか }]。x・c は山の札と枚数。
export function digest(records) {
  const ids = [], index = Object.create(null), notes = [], seen = new Set(), games = [];
  const at = id => (index[id] ??= ids.push(id) - 1);
  let dup = 0, broken = 0, noDraws = 0, lifeOff = 0;
  for (const r of records) {
    if (!r || !(r.t > 0) || !Array.isArray(r.decks) || r.decks.length !== 4 || !Array.isArray(r.start)) { broken++; continue; }
    const k = keyOf(r);
    if (seen.has(k)) { dup++; continue; }
    seen.add(k);
    // 体力：手番の終わりの両王。頭に最初の体力が付いていれば落とす。数が合わなければ使わない
    let lifes = Array.isArray(r.lifes) ? r.lifes : null;
    if (lifes && lifes.length === r.t + 1) lifes = lifes.slice(1);
    if (lifes && lifes.length < r.t - 1) { lifes = null; lifeOff++; }
    const exact = Array.isArray(r.draws);
    if (!exact) noDraws++;
    const seats = r.decks.map((deck, s) => {
      const left = new Map();
      for (const id of deck) { const x = at(id); left.set(x, (left.get(x) || 0) + 1); }
      const x = [...left.keys()], c = x.map(i => left.get(i)), ev = [];
      const take = id => { const i = index[id]; if (i === undefined || !(left.get(i) > 0)) return -1; left.set(i, left.get(i) - 1); return i; };
      const first = (r.start[s] || []).map(take).filter(i => i >= 0);
      if (first.length) ev.push({ t: 0, xs: first, lot: true });
      if (exact) for (const [t, id, off] of r.draws[s] || []) { const i = take(id); if (i >= 0) ev.push({ t, xs: [i], lot: !off }); }
      else {
        const by = new Map();
        for (const [id, t] of Object.entries(r.seen?.[s] || {})) { if (!(t > 0)) continue; const i = take(id); if (i >= 0) { if (!by.has(t)) by.set(t, []); by.get(t).push(i); } }
        for (const t of [...by.keys()].sort((a, b) => a - b)) ev.push({ t, xs: by.get(t), lot: true });
      }
      return { x, c, ev, cast: r.cast?.[s] || {}, seen: r.seen?.[s] || {} };
    });
    const w = r.win ?? r.w;      // 両方の王が同時に倒れた（w=-1）ときは、形式の決着（win）があれば読む。無ければ引き分け
    games.push({ rec: r, seed: r.seed, f: r.f, y: w < 0 ? 0.5 : w === 0 ? 1 : 0, t: r.t, lifes, seats });
  }
  if (dup) notes.push(`同じ試合が ${dup} 件重なっていたので、1回だけ数えました。`);
  if (broken) notes.push(`読めない・終わらなかった試合が ${broken} 件ありました。`);
  if (records.bad) notes.push(`書きかけの行が ${records.bad} 行ありました。`);
  if (noDraws) notes.push(`引いた順（draws）の無い試合が ${noDraws} 件。初めて手に来た手番から組み立てました（同じ札が2枚入った山の2枚目は数えていません）。`);
  if (lifeOff) notes.push(`体力の並びが手番の数と合わない試合が ${lifeOff} 件。勝つ見込みに体力を使いませんでした（幅が少し広くなるだけです）。`);
  return { ids, index, games, notes };
}
