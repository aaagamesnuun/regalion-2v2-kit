// 直す案：コスト・攻撃・体力・効果の数の小さな変更だけを、外れの大きさに合わせて作る。
// 動かしてよい効果の数は ops.json に登録した所だけ（配列の整数を片端から動かすと、量ではない印まで変えてしまう）。
// 文や面白さが変わる直し（条件・対象・キーワード）は、測って決める物ではないので human() に分ける。
import fs from 'node:fs';
import path from 'node:path';
import { HERE } from './targets.mjs';
import { patchText } from './patch.mjs';

const BOOK = JSON.parse(fs.readFileSync(path.join(HERE, 'ops.json'), 'utf8'));
const FIXED = new Set(['id', 'name', 'ink', 'kind', 'cost', 'atk', 'hp', 'kw', 'text', 'token', 'color', 'rarity', 'taba', 'box', 'rate', 'calc', 'hidden']);
const WHEN = { on: '', die: '倒れたとき', start: '手番の始め', end: '手番の終わり', attack: '攻撃するとき', trap: '罠', flip: '表になったとき' };
export const triggers = c => Object.keys(c).filter(k => !FIXED.has(k) && Array.isArray(c[k]) && c[k].length);

// 効果を1つずつ見る。["if", 条件, [op…]] のような入れ子の中も
function eachOp(c, see) {
  const walk = (ops, at, key) => ops.forEach((op, i) => {
    if (!Array.isArray(op)) return;
    see(op, [...at, i], key);
    op.forEach((v, j) => { if (Array.isArray(v) && Array.isArray(v[0])) walk(v, [...at, i, j], key); });
  });
  for (const k of triggers(c)) walk(c[k], [k], k);
}
// 動かしてよい数の場所（登録のある所だけ）。trigs＝条件の名前（箱の言葉）
export function numbers(c, trigs = {}) {
  const out = [];
  eachOp(c, (op, at, key) => {
    for (const [j, d] of Object.entries(BOOK.ops[op[0]] || {})) {
      const v = op[+j];
      if (typeof v !== 'number' || !Number.isInteger(v) || v === 0 || d.skip?.includes(v)) continue;
      const per = typeof d.per === 'object' ? d.per[op[1]] ?? d.per['*'] : d.per, when = trigs[key] ?? WHEN[key] ?? (key.startsWith('each_') ? '〜たび' : key);
      out.push({ path: [...at, +j], v, d, per: per ?? 0, label: (when ? when + 'の' : '') + d.name, pair: op[0] === 'buff' && op.length >= 4 ? [op[2], op[3], +j - 2] : null });
    }
  });
  for (const [k, d] of Object.entries(BOOK.fields)) if (typeof c[k] === 'number' && c[k] > 0) out.push({ path: [k], v: c[k], d, per: d.per ?? 0, label: d.name, pair: null });
  return out;
}
// 数があるのに登録の無い op（自動では動かさない）。登録はあるが量ではない物は、わけを添える
export function unknown(c) {
  const out = new Map();
  eachOp(c, op => { if (op.slice(2).some(v => typeof v === 'number') && !out.has(op[0])) { const b = BOOK.ops[op[0]]; if (!b) out.set(op[0], ''); else if (b.why) out.set(op[0], b.why); } });
  return [...out].map(([op, why]) => ({ op, why }));
}
// 案がまたぐ「境目」：数字1つで、ほかの札やルールの効き方が変わる所
export function edges(c, list, box) {
  const out = [], rules = box.rules || {}, cards = box.cards.filter(x => x.box !== false || x.token);
  for (const { path: at, value } of list) for (const e of BOOK.edges) {
    if (at.length !== 1 || at[0] !== e.stat || (c.kind !== 'm' && !e.all) || (e.rule && !(rules[e.rule] > 0))) continue;
    const lines = [];      // [境目の数, その言葉を使う札]
    if (e.rule) lines.push([rules[e.atRule] + (e.plus || 0), null]);
    else for (const x of cards) eachOp(x, op => { if (e.op ? op[0] === e.op : e.words.includes(op[1])) lines.push([e.op ? op[e.arg] + 1 : e.at, x.name]); });
    const hit = lines.filter(([n]) => (c[e.stat] >= n) !== (value >= n));
    if (!hit.length) continue;
    const who = [...new Set(hit.map(h => h[1]).filter(Boolean))];
    out.push(e.text.replace('{n}', hit[0][0]).replace('{m}', hit[0][0] - 1) + (who.length ? `（《${who.slice(0, 2).join('》《')}》${who.length > 2 ? `ほか ${who.length - 2} 枚` : ''}）` : ''));
  }
  return [...new Set(out)];
}
// 1か所だけの変更。±1 と ±2（lock＝変えてはいけない所：cost・atk・hp・text・all）
export function steps(c, lock = [], trigs = {}) {
  const out = [], add = (path, value, kind, label, n, more = {}) => out.push({ list: [{ id: c.id, path, value }], kinds: [kind], label, units: n, guess: 0, ...more });
  if (lock.includes('all')) return out;
  const nums = lock.includes('text') ? [] : numbers(c, trigs);
  for (const d of [-1, 1, -2, 2]) {
    const n = Math.abs(d);
    if (!lock.includes('cost') && c.cost + d >= 0 && c.cost + d <= 10) add(['cost'], c.cost + d, 'cost', `コスト ${c.cost}→${c.cost + d}`, n === 2 ? 3 : 1);      // コスト2つは、札の役割が変わる大きな変更
    if (c.kind === 'm') {
      if (!lock.includes('atk') && c.atk + d >= 0) add(['atk'], c.atk + d, 'body', `攻撃 ${c.atk}→${c.atk + d}`, n);
      if (!lock.includes('hp') && c.hp + d >= 1) add(['hp'], c.hp + d, 'body', `体力 ${c.hp}→${c.hp + d}`, n);
    }
    for (const x of nums) {
      const to = x.v > 0 ? x.v + d : x.v - d;
      if (to === 0 || to > 0 !== x.v > 0 || (x.d.min !== undefined && Math.abs(to) < x.d.min) || (x.d.max !== undefined && Math.abs(to) > x.d.max)) continue;
      add(x.path, to, 'text', `${x.label} ${Math.abs(x.v)}→${Math.abs(to)}`, n, { text: newText(c, x, to), guess: x.per * (to - x.v) || 0 });
    }
  }
  return out;
}
// 数を変えたあとの文。決められなければ null（人が書く）
function newText(c, x, to) {
  if (!x.pair) return retext(c.text, Math.abs(x.v), Math.abs(to)) || null;
  const sign = v => (v < 0 ? '-' : '+') + Math.abs(v), was = x.pair.slice(0, 2).map(sign).join('/'), now = x.pair.slice(0, 2).map((v, i) => sign(i === x.pair[2] ? to : v)).join('/');
  return String(c.text).split(was).length === 2 ? c.text.replace(was, now) : null;
}
// 文の中の数を1つだけ入れ替える。同じ数が2回以上出るなら、どちらか決められないので空
export function retext(text, from, to) {
  const re = new RegExp(`(?<![0-9])${from}(?![0-9])`, 'g'), hit = [...String(text || '').matchAll(re)];
  return hit.length === 1 ? text.replace(re, String(to)) : '';
}
const PEN = { body: 0, text: 0.003, cost: 0.006 };      // 好みの重し（勝率の点）：体の数字 → 文の数 → コスト の順に軽い直しとみなす。動かす幅と所が増えるほど重い
/** 案を選ぶ。card＝{ id, mean（いまの外れ） }、c＝札の中身、rateOf＝変更 → 点の差。
 * 点1つの効き目 κ はまだ粗いので、「ちょうど消す」「少し強め」「少し弱め」に散らして残す（あとは差し替えの試合が選ぶ） */
export function suggest(card, c, rateOf, { keep = 3, kappa = [0.02, 0.01], lock = [], trigs = {}, aims = [1, 1.6, 0.6, 2.2, 1.3] } = {}) {
  const want = -Math.sign(card.mean), one = steps(c, lock, trigs).map(s => { const patch = patchText(s.list), r = rateOf(patch); return { ...s, patch, rate: Number.isFinite(r) && Math.abs(r) < 0.05 && s.guess ? s.guess : r }; }).filter(s => Number.isFinite(s.rate) && s.rate * want > 0.05), all = [...one];
  // 2か所（体の数字と文の数、など）。足して3段まで
  for (const s of one) for (const t of one) if (s.patch < t.patch && s.units + t.units <= 3 && String(s.list[0].path) !== String(t.list[0].path)) all.push({ list: [...s.list, ...t.list], kinds: [...s.kinds, ...t.kinds], label: `${s.label}・${t.label}`, units: s.units + t.units, text: s.text && !t.text ? s.text : t.text && !s.text ? t.text : null, patch: `${s.patch}/${t.patch}`, rate: s.rate + t.rate });
  for (const s of all) { s.pred = s.rate * kappa[0]; s.pen = Math.max(...s.kinds.map(k => PEN[k])) + (s.units - 1) * 0.004 + (s.kinds.length - 1) * 0.003; }
  const out = [], used = {};
  for (let i = 0; out.length < keep && i < aims.length + 2; i++) {
    const goal = card.mean * (aims[i] ?? 1), left = all.filter(s => !out.includes(s) && (used[[...s.kinds].sort().join('+')] || 0) < 2).sort((a, b) => Math.abs(goal + a.pred) + a.pen - Math.abs(goal + b.pred) - b.pen || (a.patch < b.patch ? -1 : 1));      // 1つの種類（体・文・コスト）は2つまで
    if (!left.length) break;
    // 先に選んだ案と、点がほとんど同じ物は飛ばす（散らす意味がない）
    const s = left.find(x => !out.some(y => Math.abs(y.rate - x.rate) < 0.15)) || left[0];
    out.push(s);
    const k = [...s.kinds].sort().join('+');
    used[k] = (used[k] || 0) + 1;
  }
  return out;
}

// 点1つの効き目 κ を、いまの箱から：文の点が高い札ほど、どれだけ強いか（点は粗い目安なので、控えめに出る。予想の足がかりだけに使う）
export function kappaFrom(cards, info, tau, [m0, s0]) {
  let a = 1 / s0 ** 2, b = m0 / s0 ** 2;
  const by = new Map();
  for (const c of cards) { const i = info[c.id]; if (!i || !Number.isFinite(c.se ?? NaN) || !Number.isFinite(i.calc)) continue; if (!by.has(i.cost)) by.set(i.cost, []); by.get(i.cost).push([i.calc, c.d, c.se]); }
  let xx = 0, xy = 0;
  for (const g of by.values()) { if (g.length < 3) continue; const mx = g.reduce((s, r) => s + r[0], 0) / g.length, my = g.reduce((s, r) => s + r[1], 0) / g.length; for (const [x, y, se] of g) { const w = 1 / (tau * tau + se * se); xx += w * (x - mx) ** 2; xy += w * (x - mx) * (y - my); } }
  // 点は本当の強さの目安でしかなく、傾きは薄まって出る（だから、疑い分を広く取る）
  if (xx > 0) { const est = xy / xx, v = 1 / xx + 0.01 ** 2; a += 1 / v; b += est / v; }
  return [Math.max(0.005, b / a), Math.sqrt(1 / a)];
}

// 測っても決まらない直し（面白さ・文・ルールの話）
export function human(card, c, why, names = {}) {
  const strong = card.mean > 0, out = [], has = k => why.some(w => w.k === k), kw = (c.kw || []).map(k => names[k] || k);
  if (has('stuck')) out.push(strong ? '出せる場面が少ないのに強い札。条件をゆるめず、起きたときの大きさを下げるか' : '出せずに残る札。条件をゆるめる・対象を広げる・軽くする、のどれが狙いに合うか');
  if (has('early')) out.push(strong ? '早く来るほど強い札。「出たとき」に条件を足して、遅くするか' : '早く来ないと弱い札。終盤でも働く一文を足すか');
  if (has('late')) out.push(strong ? '終盤に引くほど強い札。決め手として残すか、終わりを早めすぎていないか' : '終盤に引くと弱い札。終盤の使い道を足すか');
  for (const w of why.filter(w => w.k === 'pair')) out.push(`《${w.with}》と一緒のときだけ強い。どちらの札で止めるか（両方を弱くすると、組の楽しさが消える）`);
  if (kw.length) out.push(`キーワード「${kw.join('・')}」を${strong ? '外す・別の物にする' : 'そのままにして体の数字を足す、または別の物を足す'}か`);
  if (c.kind !== 'm' && triggers(c).length) out.push(strong ? '対象をせまくする（どれでも → 傷ついた駒だけ、など）か' : '対象を広げる（駒だけ → 駒か王、など）か');
  for (const u of unknown(c)) out.push(u.why ? `効果「${u.op}」の数は動かしていない（${u.why}）` : `効果「${u.op}」の数は登録が無いので動かしていない。量なら tools/balance/ops.json に足す`);
  return out.slice(0, 5);
}
