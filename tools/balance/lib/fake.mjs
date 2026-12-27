// 作り物の箱と試合：札の本当の強さが分かっている世界。集計が当てられるかを確かめるためだけに使う。
// 本物のルールの写しではない。手番ごとに「引く → 出す → 殴る」を動かし、集計をだます偏りをわざと入れてある：
//   ・勝っているときだけ出せる札（hold）と、重い札ほど出しにくいマナ    … 勝っているから出せる
//   ・早い色と遅い色（tempo）。早い山は短い試合で勝ち、長い試合で負ける    … 試合の長さの偏り
//   ・先攻の有利、後攻の手札1枚、引く札（draw）                          … 引いた枚数の偏り
//   ・強い札を集めた山（kind=pick。目利きの良し悪しが席ごとに違う）        … 山の質
//   ・2枚そろうと強い組（pair）                                           … 一緒に出る札
// 記録の形は本物と同じ（README「1試合の記録」）。札を差し替えた試合（pairs）も同じ種で作れる。
import { rng, clamp } from './math.mjs';
import { parsePatch } from './patch.mjs';

const COLORS = ['r', 'u', 'g', 'p', 'y'];
const START = 25, HANDS = [3, 4], MAX_T = 60, HEAD = 2.5;      // HEAD＝後攻の埋め合わせ（場の強さ）

// 札の働き。数字（攻撃・体力・効果の数）から出る値と、数字に書いていない隠れた値 e の和
const powerOf = c => (c.kind === 'm' ? 0.55 * c.atk + 0.5 * c.hp : 0) + (c.on?.[0] ? c.on[0][2] * 1.05 : 0) + c.hidden.e;

// kind: lot（くじ引きの山）／preset（用意された山2つ。a は早い・b は遅い）／pick（強い札を選んで組んだ山）
// tempo：1 より大きくすると、赤・黄は早い色（早いうちに強く、王へ直に届く）、青・緑は遅い色になる。早い山は短い試合で勝ち、長い試合で負ける（長さの偏り）
// skill：0 より大きくすると、目利きの良い席は山のまとまりも良い（毎手番、場が少し強い）。強い札が、札のせいでなく強い山に集まる（kind=pick だけ）
export function makeWorld({ seed = 1, n = 100, kind = 'lot', spread = 0.62, odd = 6, tempo = 1, skill = 0 } = {}) {
  const R = rng(seed * 7717 + 5), cards = [];
  const id = i => 'x' + String(i + 1).padStart(3, '0');
  for (let i = 0; i < n; i++) {
    const r = R.next(), cost = r < 0.24 ? R.int(2) : r < 0.8 ? 2 + R.int(3) : 5 + R.int(3), spell = R.next() < 0.3, body = 2 * cost + 1;
    const c = { id: id(i), name: '札' + String(i + 1).padStart(3, '0'), cost, kind: spell ? 's' : 'm', atk: 0, hp: 0, kw: [], text: '', color: COLORS[i % 5], rarity: ['C', 'C', 'C', 'U', 'U', 'R'][R.int(6)], token: false, on: [] };
    if (spell) { const v = Math.max(1, Math.round((1.05 * cost + 0.75) / 1.05)); c.on = [['dmg', 'pick_enemy', v]]; c.text = `敵の駒か王に${v}ダメージ。`; }
    else { c.atk = clamp(Math.round(body / 2 + (R.next() - 0.5) * 2), 0, 12); c.hp = Math.max(1, body - c.atk); }
    // 隠れた値：端数のぶんを消してから、ばらつきを足す。way＝攻めるか（face：王へ直に）守るか（heal：回復して長引かせる）
    const lean = (tempo - 1) * ({ r: 1, y: 1, u: -1, g: -1 }[c.color] || 0), way = 0.2 + R.normal() * 0.22 + lean * 0.2;
    c.hidden = { e: 0, face: clamp(way, 0, 0.75), heal: clamp(0.1 - way, 0, 0.5), early: R.normal() * 0.1 + lean * 0.3, hold: R.next() < 0.12 ? 0.5 + 2 * R.next() : -99, draw: R.next() < 0.08 ? 1 : 0 };
    c.hidden.e = 1.05 * cost + 0.75 - powerOf(c) + R.normal() * spread - (c.hidden.draw ? 0.9 : 0);
    cards.push(c);
  }
  // はっきり外れた札（強い・弱いを半分ずつ）
  const order = R.shuffle(cards.map((_, i) => i));
  for (let k = 0; k < odd; k++) cards[order[k]].hidden.e += (k % 2 ? -1 : 1) * (1.6 + 0.7 * R.next());
  const w = { seed, kind, skill, cards, index: Object.fromEntries(cards.map((c, i) => [c.id, i])), pair: null };
  if (kind === 'preset') {
    const by = [...cards.keys()].sort((a, b) => cards[b].hidden.face - cards[b].hidden.heal - cards[a].hidden.face + cards[a].hidden.heal), a = [], b = [], need = [5, 12, 3];
    const fill = (d, list) => { const left = need.slice(); for (const i of list) { const z = band(cards[i].cost); if (left[z] > 0 && !a.includes(i)) { d.push(i); left[z]--; } } };
    fill(a, by); fill(b, [...by].reverse());
    w.decks = [a, b];
  }
  // 強い2枚組：同じ山に入りうる2枚（lot・pick は同じ色）
  const cand = kind === 'preset' ? w.decks[0].filter(i => cards[i].cost <= 4) : [...cards.keys()].filter(i => cards[i].cost <= 4 && cards[i].color === cards[order[odd]].color);
  w.pair = { a: cand[0], b: cand[1], bonus: 3.5 };
  tabulate(w);
  return w;
}
export const band = cost => (cost <= 1 ? 0 : cost <= 4 ? 1 : 2);
function tabulate(w) {
  const f = g => Float64Array.from(w.cards, g);
  w.t = { cost: f(c => c.cost), power: f(powerOf), face: f(c => c.hidden.face), heal: f(c => c.hidden.heal), early: f(c => c.hidden.early), hold: f(c => c.hidden.hold), draw: f(c => c.hidden.draw), order: Float64Array.from(w.cards, (c, i) => w.index[c.id.replace(/~$/, '')] ?? i) };      // order＝同じコストの札を出す順。数字を変えた写しも元の札と同じ順（変えていない写しなら、結果も同じになる）
}
// 普通の札（正しい答えを測るときの差し替え先）と、数字を変えた札を、表の後ろに足す
export function addCard(w, c) {
  const at = w.cards.length;
  w.cards.push(c);
  tabulate(w);
  return at;
}
export function neutral(w) {
  const m = { id: 'zero', name: '普通の札', cost: 3, kind: 'm', atk: 3, hp: 4, kw: [], text: '', color: '', rarity: 'C', token: false, on: [], hidden: { e: 0, face: 0.2, heal: 0, early: 0, hold: -99, draw: 0 } };
  m.hidden.e = 1.05 * 3 + 0.75 - powerOf(m);
  return addCard(w, m);
}
export function patched(w, patch) {
  const p = parsePatch(patch), out = {};
  for (const [cid, list] of Object.entries(p.cards)) {
    const c = structuredClone(w.cards[w.index[cid]]);
    for (const { path, value } of list) { let o = c; for (const k of path.slice(0, -1)) o = o[k]; o[path.at(-1)] = value; }
    out[w.index[cid]] = addCard(w, { ...c, id: cid + '~' });
  }
  return out;
}

function decksFor(w, R, lift) {
  if (w.kind === 'preset') return [0, 1, 0, 1].map(k => w.decks[k].slice());
  const need = [5, 12, 3], box = Object.values(w.index);
  return [0, 1, 2, 3].map(seat => {
    const i = R.int(5), j = (i + 1 + R.int(4)) % 5, own = box.filter(x => w.cards[x].color === COLORS[i] || w.cards[x].color === COLORS[j]);
    // pick：半分ほど開けて、見た目の強さの順に取る。目利きの良し悪しが席ごとに違うので、山の質が大きくばらつく
    const list = R.shuffle(own), eye = w.kind === 'pick' ? 0.2 + 1.6 * R.next() : 0;
    lift[seat >> 1] += w.skill * (eye - 1);
    const see = w.kind === 'pick' ? list.slice(0, 34).map(x => [x, eye * w.cards[x].hidden.e + R.normal()]).sort((a, b) => b[1] - a[1]).map(x => x[0]) : list;
    const left = need.slice(), d = [];
    for (const x of see) { const z = band(w.cards[x].cost); if (left[z] > 0) { d.push(x); left[z]--; } }
    for (const x of see) if (d.length < 20 && !d.includes(x)) d.push(x);
    return R.shuffle(d);
  });
}

// 1試合。deck は「上から引く順」。log があれば、引いた・出した・体力を書く
function battle(w, decks, { first, noise, lift }, log) {
  const { cost, power, face, heal, early, hold, draw, order } = w.t, life = [START, START], board = first ? [HEAD, 0] : [0, HEAD], turns = [0, 0], at = [0, 0, 0, 0], hands = [[], [], [], []], had = [[false, false], [false, false]], done = [false, false];
  let fat = 0, t = 0, tired = 0;
  const take = (s, turn) => {
    const d = decks[s];
    if (at[s] >= d.length) { fat = 1; tired++; life[s >> 1] -= tired; return; }
    const x = d[at[s]++];
    hands[s].push(x);
    if (log) log.draw(s, x, turn);
  };
  for (let s = 0; s < 4; s++) for (let k = 0; k < HANDS[(s >> 1) === first ? 0 : 1]; k++) take(s, 0);
  while (t < MAX_T) {
    t++;
    const T = t % 2 ? first : 1 - first, O = 1 - T;
    turns[T]++;
    if (turns[T] > 1 || T !== first) { take(T * 2, t); take(T * 2 + 1, t); }
    let mana = Math.min(10, turns[T] + 1);
    for (let s = T * 2; s < T * 2 + 2; s++) {
      let own = 1;
      const h = hands[s];
      h.sort((x, y) => cost[y] - cost[x] || order[x] - order[y]);
      for (let i = 0; i < h.length; i++) {
        const x = h[i];
        if (cost[x] > mana + own || board[T] - board[O] < hold[x]) continue;
        const pay = Math.max(0, cost[x] - own);
        own = Math.max(0, own - cost[x]);
        mana -= pay;
        h.splice(i--, 1);
        const v = power[x] + early[x] * (5 - turns[T]);
        board[T] += v * (1 - face[x]);
        life[O] -= Math.max(0, v * face[x] * 0.8);
        life[T] += Math.max(0, v * heal[x]);
        if (log) log.cast(s, x, t);
        if (draw[x]) take(s, t);
        const pr = w.pair;
        if (pr) { if (order[x] === pr.a) had[T][0] = true; if (order[x] === pr.b) had[T][1] = true; if (had[T][0] && had[T][1] && !done[T]) { done[T] = true; board[T] += pr.bonus; } }
      }
    }
    board[T] += lift[T];
    const push = board[T] * 0.35 - board[O] * 0.38 + noise[t] * 3.5;
    if (push > 0) life[O] -= push;
    const trade = Math.min(board[0], board[1]) * 0.55;
    board[0] = Math.max(0, board[0] - trade) * 0.87; board[1] = Math.max(0, board[1] - trade) * 0.87;
    if (log) log.end(life);
    if (life[0] <= 0 || life[1] <= 0) break;
  }
  const d0 = life[0] <= 0, d1 = life[1] <= 0;
  return { w: d0 && d1 ? -1 : d0 ? 1 : d1 ? 0 : -1, t, fat, life: Math.max(0, Math.round(Math.max(life[0], life[1]))) };
}

function deal(w, seed) {
  const R = rng(seed * 2654435 + w.seed * 97), lift = [0, 0], decks = decksFor(w, R, lift).map(d => R.shuffle(d)), first = R.int(2), noise = new Float64Array(MAX_T + 2);
  for (let i = 0; i < noise.length; i++) noise[i] = R.normal();
  return { decks, first, noise, lift };
}

// 記録を1本作る（受け取る物は play.gd と同じ）。tries＝差し替え、mix＝くじで入れる・入れないを決める案、focus＝必ず誰かの山に入れる札、patch＝はじめから両方に当てる変更
export function fakeRecord(w, seed, { tries = [], mix = [], focus = [], brain = 'fake', patch = '' } = {}) {
  const S = deal(w, seed), name = x => w.cards[x].id.replace(/~$/, '');
  focus.forEach((cid, i) => {
    const x = w.index[cid], s = (i + seed) % 4;
    if (S.decks.some(d => d.includes(x))) return;
    const at = S.decks[s].findIndex(y => band(w.cards[y].cost) === band(w.cards[x].cost));
    S.decks[s][at < 0 ? 0 : at] = x;
  });
  w.memo ??= {};
  if (patch) { const m = (w.memo[patch] ??= patched(w, patch)); S.decks = S.decks.map(d => d.map(x => m[x] ?? x)); }
  const seen = [{}, {}, {}, {}], cast = [{}, {}, {}, {}], draws = [[], [], [], []], start = [[], [], [], []], lifes = [];
  const log = {
    draw: (s, x, t) => { (t ? draws[s] : start[s]).push(t ? [t, name(x)] : name(x)); seen[s][name(x)] ??= t; },
    cast: (s, x, t) => { (cast[s][name(x)] ??= []).push(t); },
    end: l => lifes.push([Math.max(0, Math.round(l[0])), Math.max(0, Math.round(l[1]))]),
  };
  const r = battle(w, S.decks, S, log);
  const rec = { v: 1, pool: 'fake', pattern: 'fake', build: w.kind, seed, game: 0, brains: [brain, brain], rules: {}, w: r.w, f: S.first, t: r.t, fat: r.fat, life: r.life, decks: S.decks.map(d => [...d].sort((a, b) => a - b).map(name)), start, draws, seen, cast, lifes };
  if (patch) rec.patch = patch;
  let only = -1;
  if (mix.length) {
    const R = rng(seed * 104729 + 71), on = mix.filter(() => R.next() < 0.5);
    tries = [...tries, '%' + (on.length ? on : [mix[R.int(mix.length)]]).join('/')];
    only = R.int(2);      // 片方のチームだけ
  }
  // 差し替え（tools/balance/core.gd と同じ約束）：頭が ! なら両方のチーム、% ならチームの二人とも、^ は山も組み直す（作り物の山は点を見ないので ! と同じ）、無印は1人だけ
  if (tries.length) {
    rec.pairs = [];
    tries.forEach((t, n) => {
      const side = { '!': 'both', '%': 'team', '^': 'redo' }[t[0]] || 'seat', p = t.replace(/^[!%^]/, ''), own = /^\w+\.as=/.test(p), m = own ? { [w.index[p.split('.')[0]]]: -1 } : (w.memo[p] ??= patched(w, p)), swap = d => d.map(x => m[x] ?? x);
      if (side === 'both' || side === 'redo') { const q = battle(w, S.decks.map(swap), S, null), has = Object.fromEntries(Object.keys(m).map(x => [name(+x), S.decks.flat().filter(y => y === +x).length])); rec.pairs.push({ p, side, ...(side === 'redo' ? { had: has, has } : {}), w: q.w, t: q.t, fat: q.fat, life: q.life }); return; }
      for (const T of [0, 1]) {
        if (mix.length && n === tries.length - 1 && T !== only) continue;
        let who = [T * 2, T * 2 + 1].filter(s => Object.keys(m).some(x => name(+x) in seen[s]));
        if (!who.length) continue;
        if (side === 'seat') who = [who[(seed >> 1) % who.length]];
        const k = {}, change = side === 'seat' ? who : [T * 2, T * 2 + 1];
        if (own) {      // 相手：用意された山なら同じ山の札、そうでなければまだ山に無くて色の合う札から、種で決まる1枚
          const x = +Object.keys(m)[0], deck = S.decks[who[0]], cols = new Set(deck.map(y => w.cards[y].color)), all = p.split('=')[1].split('|').map(id => w.index[id]).filter(y => y !== undefined && y !== x), fixed = w.kind === 'preset';
          const list = [fixed, !fixed].map(q => all.filter(y => deck.includes(y) === q && (deck.includes(y) || w.kind === 'preset' || cols.has(w.cards[y].color)))).find(l => l.length);
          if (!list) continue;
          m[x] = list[(seed >> 2) % list.length];
        }
        for (const s of who) for (const x of Object.keys(m)) if (name(+x) in seen[s]) k[name(+x)] = (k[name(+x)] || 0) + 1;
        const q = battle(w, S.decks.map((d, s) => (change.includes(s) ? swap(d) : d)), S, null);
        rec.pairs.push({ p, side, on: T, k, ...(own ? { as: { [p.split('.')[0]]: name(Object.values(m)[0]) } } : {}), w: q.w, t: q.t, fat: q.fat, life: q.life });
      }
    });
  }
  return rec;
}
export const fakeRecords = (w, from, count, opt) => Array.from({ length: count }, (_, i) => fakeRecord(w, from + i, opt));

// 正しい答え：札を「普通の札」に替えて同じ種で打ち直し、見た試合の勝敗の差を取る（自分の側から見た差）。
export function truth(w, ids, from, count) {
  const zero = w.cards.findIndex(c => c.id === 'zero') >= 0 ? w.cards.findIndex(c => c.id === 'zero') : neutral(w), S = new Float64Array(w.cards.length), N = new Float64Array(w.cards.length);
  const want = new Set(ids);
  for (let k = 0; k < count; k++) {
    const D = deal(w, from + k), got = [[], [], [], []];
    const y = r => (r.w < 0 ? 0.5 : r.w === 0 ? 1 : 0), r0 = battle(w, D.decks, D, { draw: (s, x) => got[s].push(x), cast() {}, end() {} });
    for (let s = 0; s < 4; s++) for (const x of got[s]) {
      if (!want.has(x)) continue;
      const r1 = battle(w, D.decks.map((d, q) => (q === s ? d.map(z => (z === x ? zero : z)) : d)), D, null);
      S[x] += (y(r0) - y(r1)) * (s < 2 ? 1 : -1);
      N[x]++;
    }
  }
  return { sum: S, n: N };
}
