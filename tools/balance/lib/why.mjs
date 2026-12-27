// なぜ外れているか：札ごとの手がかりを、確かな順に言葉にする。
const pt = x => `${x >= 0 ? '+' : '−'}${Math.abs(100 * x).toFixed(1)}`;

/** card＝strength の1枚、s＝perCard の1枚、ctx＝{ info（札の中身）, names, cards（全部の札の外れ）, tau（箱の中のばらつき）, groups, pairs, others（ほかのボットの結果 [{ brain, card }]）, stats（同じコストの札の点） } */
export function reasons(card, s, ctx) {
  const out = [], up = card.mean >= 0, c = ctx.info[card.id], add = (k, w, text, more = {}) => out.push({ k, w, text, ...more });
  // 数字がそのまま大きい・小さい
  const peer = ctx.stats(c);
  if (peer) {
    const z = (c.calc - peer.mean) / Math.max(0.3, peer.sd);
    if (Math.abs(z) >= 0.7 && z > 0 === up) add('body', 1 + Math.min(1, Math.abs(z) / 3), `同じコスト ${c.cost} の札 ${peer.n} 枚とくらべて、札の数字が${z > 0 ? '大きい' : '小さい'}（文から計算した点で ${z > 0 ? '+' : '−'}${Math.abs(c.calc - peer.mean).toFixed(1)}）`);
    else if (Math.abs(card.mean) > 0.03) add('hidden', 0.8, `札の数字は同じコストの札と${Math.abs(z) < 0.7 ? 'ほぼ同じ' : up ? 'くらべて小さい' : 'くらべて大きい'}。数字に出ない働き（効果・条件・組み合わせ）が${up ? '効いている' : '弱い'}`);
  }
  // 早い・遅い
  if (card.open && card.late) {
    const d = card.open.v - card.late.v, z = d / Math.hypot(card.open.se, card.late.se);
    if (Math.abs(z) >= 1.8) add(d > 0 ? 'early' : 'late', 1 + Math.abs(z) / 4, `最初の手札で来ると ${pt(card.open.v)}、あとから引くと ${pt(card.late.v)}。${up ? (d > 0 ? '早く来るほど強い' : '終盤に引くほど強い') : d > 0 ? '遅く引くと、とくに弱い' : '早く来ると、とくに弱い'}`);
  }
  // 出せずに残る
  if (s && s.chance >= 20 && s.stuck.lo > ctx.stuckLine) add('stuck', 1.2 + s.stuck.v, `手に来てから自分の手番が3回以上あっても、${(100 * s.stuck.v).toFixed(0)}% は出せないまま（${s.chance} 回中）。札が重い・条件が合わない、のほかに、ボットが使えていないこともある`);
  // 色・束ごと（この札を除いた、ほかの札の平均で見る）
  for (const g of ctx.groups || []) {
    if (!g.has.has(card.id)) continue;
    const rest = ctx.cards.filter(x => x.id !== card.id && g.has.has(x.id) && Number.isFinite(x.se ?? NaN)), w = rest.map(x => 1 / (x.se ** 2 + ctx.tau ** 2)), W = w.reduce((a, b) => a + b, 0);
    if (rest.length < 3) continue;
    const v = rest.reduce((a, x, i) => a + w[i] * x.d, 0) / W;
    if (v > 0 === up && Math.abs(v) >= 0.015 && Math.abs(v) > 1.64 / Math.sqrt(W)) add('group', 0.7 + Math.abs(v) * 10, `${g.label}のほかの札 ${rest.length} 枚も、平均 ${pt(v)}。この札だけの話ではない`);
  }
  // 組
  for (const p of (ctx.pairs || []).filter(p => p.tier !== 'no' && (p.a === card.id || p.b === card.id) && p.mean > 0 === up).slice(0, 1)) {
    const mate = p.a === card.id ? p.b : p.a;
    add('pair', 1.5, `《${ctx.names(mate)}》とそろうと、さらに ${pt(p.mean)}（幅 ${pt(p.lo)}〜${pt(p.hi)}）`, { with: ctx.names(mate) });
  }
  // ボットのちがい
  for (const o of ctx.others || []) if (o.card && Number.isFinite(o.card.se ?? NaN)) {
    const same = o.card.mean > 0 === up && Math.abs(o.card.mean) > card.band * 0.5;
    add('brain', same ? 0.9 : 1.1, same ? `${o.brain} どうしでも ${pt(o.card.mean)}。ボットの癖ではなさそう` : `${o.brain} どうしでは ${pt(o.card.mean)}。${ctx.brain} の使い方のときだけ外れる`);
  }
  // 単純な勝率だと、どう見えるか
  if (s?.naive && card.se < 0.04 && Math.abs(s.naive.v - card.v) > 0.03) add('naive', 0.5, `単純な勝率の差では ${pt(s.naive.v)} に見える。長さ・山・先後の影響を除くと ${pt(card.v)}`);
  if (!out.length) add('none', 0, '札の数字・来る時期・色や束・組み合わせのどこにも、はっきりした手がかりが無い。人が1戦見て確かめる');
  return out.sort((a, b) => b.w - a.w);
}
// 同じコストの札の点（平均とばらつき）
export function peers(list) {
  const by = {};
  for (const c of list) if (!c.token && Number.isFinite(c.calc)) (by[c.cost] ??= []).push(c.calc);
  return c => {
    if (!c) return null;
    let v = by[c.cost] || [];
    if (v.length < 5) v = [c.cost - 1, c.cost, c.cost + 1].flatMap(k => by[k] || []);
    if (v.length < 5) return null;
    const m = v.reduce((a, b) => a + b, 0) / v.length;
    return { n: v.length, mean: m, sd: Math.sqrt(v.reduce((a, b) => a + (b - m) ** 2, 0) / (v.length - 1)) };
  };
}
