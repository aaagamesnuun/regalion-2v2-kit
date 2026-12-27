// 変更の書き方（1行の文字列）。play.gd も同じ書き方を読む。
//   nk025.cost=2                 札 nk025 のコストを 2 に
//   nk025.link.0.2=1             札の効果 link の 0 番目の op の 2 番目の数を 1 に
//   nk025.kw=charge|guard        キーワードを入れ替える（空なら kw= ）
//   nk025.as=nk031|nk044         1枠だけの入れ替え：その山の nk025 を、並べた札のどれか（種で決まる）に替える（札の強さを測る）
//   rule.coins=1                 その試合のルール（Game.CFG の名前）
// いくつも同時に変えるときは / でつなぐ。
const NUM = /^-?\d+(\.\d+)?$/;

export function parsePatch(text) {
  const out = { cards: {}, rules: {} };
  for (const part of String(text).split('/').map(s => s.trim()).filter(Boolean)) {
    const m = part.match(/^([A-Za-z0-9_]+)\.([A-Za-z0-9_.]+)=(.*)$/);
    if (!m) throw new Error(`変更の書き方が読めません：${part}（例 nk025.cost=2）`);
    const [, id, path, raw] = m, keys = path.split('.').map(k => (/^\d+$/.test(k) ? +k : k));
    const value = (keys[0] === 'kw' || keys[0] === 'as') && keys.length === 1 ? raw.split('|').filter(Boolean) : NUM.test(raw) ? +raw : raw;
    if (id === 'rule') { if (keys.length !== 1) throw new Error(`ルールの名前が読めません：${part}`); out.rules[keys[0]] = value; } else (out.cards[id] ??= []).push({ path: keys, value });
  }
  if (!Object.keys(out.cards).length && !Object.keys(out.rules).length) throw new Error('変更が空です');
  return out;
}
export const patchText = list => list.map(x => `${x.id}.${x.path.join('.')}=${Array.isArray(x.value) ? x.value.join('|') : x.value}`).join('/');
export const cardsOf = text => Object.keys(parsePatch(text).cards);
export const isRule = text => Object.keys(parsePatch(text).rules).length > 0;

// 変えた写しを作る（元は変えない）
export function applyTo(card, list) {
  const c = structuredClone(card);
  for (const { path, value } of list) {
    let o = c;
    for (const k of path.slice(0, -1)) { o = o?.[k]; if (o == null) throw new Error(`${card.id} に ${path.join('.')} はありません`); }
    if (o[path.at(-1)] === undefined) throw new Error(`${card.id} に ${path.join('.')} はありません`);
    o[path.at(-1)] = value;
  }
  return c;
}
