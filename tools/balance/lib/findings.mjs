// 記録 → 分かったこと。数を出す所（strength・box）と、言葉にする所（why・fixes）をつなぐ。ファイルも時計も触らない（試験から直に呼べる）。
import { quantile } from './math.mjs';
import { digest } from './records.mjs';
import { bandOf as zoneOf, prepare, strength } from './strength.mjs';
import { colorDecks, groups, pairs, perCard, shape } from './box.mjs';
import { bandOf, centerOf, judge, locksOf } from './targets.mjs';
import { peers, reasons } from './why.mjs';
import { edges, human, kappaFrom, steps, suggest } from './fixes.mjs';

export const isRandom = build => build === 'lot';      // 山そのものがくじ引きの測り方
const KIND = { m: '駒', s: '呪文', t: '罠' };

/** 1種類のボットの記録をまとめて測る */
export function measure(records, box, T, { deep = true, hint = null } = {}) {
  const info = Object.fromEntries(box.cards.map(c => [c.id, c])), D = digest(records), cost = id => info[id]?.cost ?? 3, P = prepare(D);
  const S = strength(D, { cost, band: id => bandOf(T, info[id] || { id }), center: id => centerOf(T, { id }), sure: T.sure, random: isRandom(box.build), hint }, P);
  const out = { D, S, shape: shape(D), notes: D.notes.slice() };
  if (S.fair.bad) out.notes.unshift(`引いた札がくじになっていません（ずれ ${S.fair.ratio.toFixed(1)} 倍）。記録か数え方がおかしいので、札の強さはまだ信じないでください。`);
  if (!deep) return out;
  const label = (kind, k) => `${kind}\t${k}`, keys = i => {
    const c = info[D.ids[i]];
    if (!c) return [];
    return [c.color && label('色', box.colors?.[c.color] || c.color), c.rarity && label('希少度', c.rarity), c.taba && label('束', c.taba), label('種類', KIND[c.kind] || c.kind), ...(c.kw || []).map(k => label('言葉', box.kws?.[k] || k))].filter(Boolean);
  };
  const has = {};
  D.ids.forEach((id, i) => keys(i).forEach(k => (has[k] ??= new Set()).add(id)));
  // 組の差。札が3枚に満たない組は、札の話と同じなので出さない。同じ種類の中に2つ以上の組が無い物（色なしの箱など）も出さない
  const many = {};
  for (const k of Object.keys(has)) if (has[k].size >= 3) many[k.split('\t')[0]] = (many[k.split('\t')[0]] || 0) + 1;
  out.groups = groups(D, P, S.phi, keys).filter(g => has[g.key].size >= 3 && (many[g.key.split('\t')[0]] >= 2 || g.key.startsWith('言葉'))).map(g => { const [kind, name] = g.key.split('\t'); return { ...g, kind, name, label: `${kind}「${name}」`, has: has[g.key], cards: has[g.key].size, state: judge(g, [-T.group, T.group]) }; });
  out.colorDecks = colorDecks(D, id => info[id]?.color || '').map(g => ({ ...g, name: [...g.key].map(k => box.colors?.[k] || k).join('・'), state: judge({ v: g.v - 0.5, lo: g.lo - 0.5, hi: g.hi - 0.5 }, [-T.color_deck, T.color_deck]) }));
  out.per = Object.fromEntries(perCard(D, P, cost).map(c => [c.id, c]));
  out.pairs = pairs(D, P, S.phi, { limit: T.pair, sure: T.sure });
  return out;
}

/** 箱全体の、目標とのずれ */
export function health(m, T) {
  const row = (k, name, x, goal, show) => ({ k, name, v: x.v, lo: x.lo, hi: x.hi, goal, show, state: judge(x, goal) });
  return [row('first', '先攻の勝ち', m.shape.first, T.first, 'pc'), row('turns', '片側の手番の数', m.shape.turns, T.turns, 'num'), row('fatigue', '山切れの割合', m.shape.fatigue, T.fatigue, 'pc')];
}

/** 1枠だけの入れ替えの相手：同じコスト帯で、外れが小さく、よく測れている札。用意された山なら同じ山の中から、色のある箱なら色ごとに4枚まで */
export function matesFor(id, box, S) {
  const info = Object.fromEntries(box.cards.map(c => [c.id, c])), me = info[id], homes = box.build === 'preset' ? Object.values(box.presets || {}).map(p => p.cards).filter(l => l.includes(id)) : [], near = homes.length ? new Set(homes.flat()) : null;
  const ok = c => c && c.id !== id && !c.token && c.box !== false && zoneOf(c.cost) === zoneOf(me.cost) && (!near || near.has(c.id));
  const known = S.cards.filter(c => c.se !== null && ok(info[c.id])).sort((a, b) => Math.abs(a.mean) + a.sd - Math.abs(b.mean) - b.sd), per = {}, room = near || !box.colors_max ? 8 : 4, out = [];
  for (const c of known) { const k = room === 8 ? '' : info[c.id].color || ''; if ((per[k] || 0) >= room || (Math.abs(c.mean) > 0.04 && out.length >= 3)) continue; per[k] = (per[k] || 0) + 1; out.push(c.id); }
  return out.length ? out : box.cards.filter(ok).slice(0, 8).map(c => c.id);
}

// 直す順：許す幅をはみ出している量の見込み。強すぎる札を先に（弱すぎる札は、入れなければ済む）
export const urgency = (c, T) => c.over * (c.mean < 0 ? T.fix.weak : 1);
export const suspects = (S, T) => S.cards.filter(c => c.tier === 'out' || c.tier === 'maybe').sort((a, b) => (b.tier === 'out') - (a.tier === 'out') || urgency(b, T) - urgency(a, T));

/** 札1枚の「なぜ」。others＝ほかのボットで測った物 [{ brain, S }] */
export function explain(card, box, m, T, others = [], brain = '') {
  const info = Object.fromEntries(box.cards.map(c => [c.id, c])), names = id => info[id]?.name || id;
  const ctx = { info, names, cards: m.S.cards, tau: m.S.tau, groups: m.groups, pairs: m.pairs.list, stats: peers(box.cards.filter(c => c.box !== false)), stuckLine: T.stuck, brain, others: others.map(o => ({ brain: o.brain, card: o.S.cards.find(c => c.id === card.id) })) };
  return reasons(card, m.per[card.id], ctx);
}

/** いまの記録から見た「点1つの効き目」 */
export const kappaOf = (box, S, T) => kappaFrom(S.cards, Object.fromEntries(box.cards.map(c => [c.id, c])), S.tau, T.fix.kappa);
/** 点を調べる必要のある変更の一覧（口に1回で聞くため） */
export const askRates = (cards, box, T) => cards.flatMap(c => { const x = box.cards.find(y => y.id === c.id); return x ? steps(x, locksOf(T, x)).map(s => s.list.map(l => `${l.id}.${l.path.join('.')}=${l.value}`).join('/')) : []; });
export function fixesFor(card, box, T, rates, kappa, why, more = {}) {
  const c = box.cards.find(x => x.id === card.id);
  if (!c) return { list: [], human: [] };
  const list = suggest(card, c, p => rates[p] ?? NaN, { keep: T.fix.keep, kappa, lock: locksOf(T, c), trigs: box.trigs || {}, ...more });
  for (const s of list) s.notes = [...(s.units >= 3 ? ['数字の変更としては大きい（3段ぶん）。札の役割まで変わるなら、文を直すほうがよい'] : []), ...edges(c, s.list, box)];
  return { list, human: human(card, c, why, box.kws) };
}

/** 目標から外れた箱の形に、ルールの数を1つだけ動かす案（決めるのは人。測ることはできる） */
export function ruleIdeas(rows, rules) {
  const out = [], add = (k, to, text, want) => { if (typeof rules[k] === 'number' && to >= 0 && to !== rules[k]) out.push({ patch: `rule.${k}=${to}`, text: `${text} ${rules[k]}→${to}`, want }); };
  for (const r of rows) {
    if (r.state !== 'out' && r.state !== 'edge') continue;
    const high = r.v > r.goal[1];
    if (r.k === 'first') { const d = high ? 1 : -1; add('coins', rules.coins + d, '後攻に配るコイン', 'first'); add('second_coin', rules.second_coin + d, '後攻の最初の手番のマナの上乗せ', 'first'); add('hand_second', rules.hand_second + d, '後攻の最初の手札', 'first'); }
    if (r.k === 'turns' || (r.k === 'fatigue' && high)) add('life', rules.life + (high ? -5 : 5), '王のライフ', r.k);
  }
  return out.filter((x, i) => out.findIndex(y => y.patch === x.patch) === i).slice(0, 4);
}

/** 札1枚の標準誤差を target にするのに要る試合の数（推定）。いまの記録があれば、その標準誤差から。無ければ、札の数から
 * （作り物の箱 1,200 戦と、本物の 60〜100 戦のぶれを延ばした線。40枚 約1,300・100枚 約2,100・150枚 約2,750 で 2 点） */
export function gamesFor(target, { S = null, cards = 40 } = {}) {
  const se = S ? S.cards.filter(c => Number.isFinite(c.se ?? NaN)).map(c => c.se) : [];
  if (se.length && S.games >= 50) return Math.ceil(S.games * (quantile(se, 0.5) / target) ** 2 / 10) * 10;
  return Math.ceil((0.02 / target) ** 2 * (800 + 13 * cards) / 50) * 50;
}
export { zoneOf };
