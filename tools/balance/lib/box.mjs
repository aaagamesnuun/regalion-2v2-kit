// 箱全体の数：先攻・長さ・山切れ・色や束の差・2枚組・出せずに残る札・出したときの参考値・単純な勝率（比べるため）。
// 勝敗の単位はチーム（1つの頭が味方2席を動かす）。1試合・1チームで1回と数え、同じチームの2席を別々の試行にしない。
import { Z95, fitMixture, mean, posterior, quantile, wilson } from './math.mjs';
import { bandOf } from './strength.mjs';
import { wonBy } from './trial.mjs';

const pt = (m, se) => ({ v: m, se, lo: m - Z95 * se, hi: m + Z95 * se });
// 種ごとにまとめた平均と幅（同じ種の二番勝負を、別々の証拠として数えない）。rows＝[種, 値]
export function clustered(rows) {
  const by = new Map();
  let n = 0, s = 0;
  for (const [k, v] of rows) { const e = by.get(k) || [0, 0]; e[0] += v; e[1]++; by.set(k, e); s += v; n++; }
  if (!n) return { n: 0, v: NaN, se: Infinity, lo: NaN, hi: NaN };
  const m = s / n, c = by.size;
  let q = 0;
  for (const [a, b] of by.values()) q += (a - m * b) ** 2;
  return { n, ...pt(m, c > 1 ? Math.sqrt(q * c / (c - 1)) / n : Infinity) };
}
function rate(rows) {      // 割合。端に寄ったときも幅が 0 にならないよう、ウィルソンの幅も見る
  const c = clustered(rows), [lo, hi] = wilson(rows.reduce((a, r) => a + r[1], 0), rows.length);
  return { ...c, lo: Math.max(0, Math.min(c.lo, lo)), hi: Math.min(1, Math.max(c.hi, hi)) };
}

export function shape(D) {
  const G = D.games, done = G.filter(g => wonBy(g.rec) >= 0);
  const turns = G.map(g => g.t / 2);
  return {
    games: G.length, draws: G.filter(g => g.rec.w < 0).length,
    first: rate(done.map(g => [g.seed, wonBy(g.rec) === g.f ? 1 : 0])),
    turns: { ...clustered(G.map(g => [g.seed, g.t / 2])), p10: quantile(turns, 0.1), p90: quantile(turns, 0.9) },
    fatigue: rate(G.map(g => [g.seed, g.rec.fat ? 1 : 0])),
    life: mean(done.map(g => g.rec.life || 0)),
  };
}

// 組の差：その組の札を引いたとき − 同じ山のほかの札を引いたとき（くじのまま比べる）。keys(i)＝札 i が入る組の名前（いくつでも）
export function groups(D, P, phi, keys) {
  const { L, resid } = P, name = [], at = Object.create(null), of = D.ids.map((_, i) => keys(i).map(k => (at[k] ??= name.push(k) - 1)));
  const U = new Float64Array(name.length), J = new Float64Array(name.length), N = new Float64Array(name.length), p = new Float64Array(name.length);
  let rr = 0, hh = 0;
  for (let e = 0; e < L.m; e++) {
    const a = L.a[e], R = L.R[e], n = L.n[e], h = a * a * n * (R - n) / (R - 1), w = a * resid[e];
    const hit = new Set();
    for (let i = L.off[e]; i < L.off[e + 1]; i++) for (const g of of[L.ex[i]]) { p[g] += L.ec[i] / R; hit.add(g); }
    for (let d = L.doff[e]; d < L.doff[e + 1]; d++) for (const g of of[L.dx[d]]) { U[g] += w; N[g]++; }
    for (const g of hit) { U[g] -= w * n * p[g]; J[g] += h * p[g] * (1 - p[g]); p[g] = 0; }
    rr += h * resid[e] ** 2; hh += h;
  }
  const s2 = hh ? rr / hh : 0.25;
  return name.map((k, g) => ({ key: k, n: N[g], ...(J[g] > 1 ? pt(U[g] / J[g], Math.sqrt(s2 * phi / J[g])) : pt(0, Infinity)) })).filter(g => Number.isFinite(g.se)).sort((a, b) => b.v - a.v);
}

// 山の色の組ごとの勝率（その色の山がチームにあるとき。二人とも同じ色でも1回。どの山も同じ色なら空）
export function colorDecks(D, color) {
  const by = {};
  for (const g of D.games) for (const team of [0, 1]) for (const k of new Set([0, 1].map(j => [...new Set(g.seats[team * 2 + j].x.map(i => color(D.ids[i])).filter(Boolean))].sort().join('')))) (by[k] ??= []).push([g.seed, team ? 1 - g.y : g.y]);
  const keys = Object.keys(by).filter(k => k);
  return keys.length < 2 ? [] : keys.map(k => ({ key: k, ...clustered(by[k]) })).sort((a, b) => b.v - a.v);
}

// 札ごと：引く割合・出せずに残る・出したとき（参考）・単純な勝率。どれもチームの40枚で1回と数える
export function perCard(D, P, cost) {
  const M = D.ids.length, z = D.ids.map(id => bandOf(cost(id))), T = Array.from({ length: M }, () => ({ chance: 0, stuck: 0, wait: 0, played: 0, copies: 0, came: 0, seen: [0, 0], unseen: [0, 0], cast: [] }));
  const cell = new Map();      // [手番の区切り, コスト帯] → 出したあとの伸びの平均
  let allWin = 0, allN = 0, pre = 0, preN = 0;
  D.games.forEach((G, g) => { for (const team of [0, 1]) {
    const win = team ? 1 - G.y : G.y, seats = [G.seats[team * 2], G.seats[team * 2 + 1]], see = new Map(), casts = new Map();
    allWin += win; allN++;
    for (const S of seats) {
      S.x.forEach((x, i) => { T[x].copies += S.c[i]; });
      for (const e of S.ev) for (const x of e.xs) { T[x].came++; if (e.lot && !(see.get(x) <= e.t)) see.set(x, e.t); }
      for (const x of S.x) { const k = S.cast[D.ids[x]]?.[0]; if (k !== undefined && !(casts.get(x) <= k)) casts.set(x, k); }
    }
    for (const x of new Set([...seats[0].x, ...seats[1].x])) {
      const c = T[x], t0 = see.get(x), k = casts.get(x), u = t0 === undefined ? c.unseen : c.seen;
      u[0] += win; u[1]++;
      if (t0 === undefined) continue;
      let own = 0;      // 手に来てからの味方の手番の数
      for (let q = Math.max(1, t0); q <= G.t; q++) if ((q % 2 === 1) === (G.f === team)) own++;
      if (own >= 3) { c.chance++; if (k === undefined) c.stuck++; }
      if (k === undefined) continue;
      const b0 = P.b(g, k), b = team ? 1 - b0 : b0, key = Math.min(9, Math.ceil(k / 3)) * 4 + z[x];
      c.played++; c.wait += Math.max(0, (k - Math.max(1, t0)) / 2);
      c.cast.push([G.seed, b, win - b, key]);
      const q = cell.get(key) || [0, 0]; q[0] += win - b; q[1]++; cell.set(key, q);
      pre += b; preN++;
    }
  } });
  const base = allWin / allN, before = pre / (preN || 1);
  return T.map((c, i) => {
    const [lo, hi] = wilson(c.stuck, c.chance), out = { id: D.ids[i], games: c.seen[1], drawn: c.copies ? c.came / c.copies : 0, chance: c.chance, stuck: { v: c.chance ? c.stuck / c.chance : 0, lo, hi }, wait: c.played ? c.wait / c.played : 0, played: c.played };
    if (c.played) {
      const after = clustered(c.cast.map(([k, , d, key]) => { const q = cell.get(key); return [k, d - q[0] / q[1]]; }));
      out.cast = { n: c.played, raw: mean(c.cast.map(r => r[1] + r[2])) - base, before: mean(c.cast.map(r => r[1])) - before, after };
    }
    // 単純な勝率（比べるためだけ）：引いた試合 − 味方の山にあって引かなかった試合
    const [a, b] = [c.seen, c.unseen];
    if (a[1] && b[1]) out.naive = pt(a[0] / a[1] - b[0] / b[1], Math.sqrt(0.25 / a[1] + 0.25 / b[1]));
    if (a[1]) out.seenRate = a[0] / a[1];
    return out;
  });
}

// 2枚組：片方がもう味方に来ている所へ、もう片方が来る（来るかどうかはくじ）。
// 効き目の差＝「X がある所へ Y が来た」−「X が無い所へ Y が来た」。順番を入れ替えた分も合わせる
export function pairs(D, P, phi, { limit = 0.04, sure = 0.9, top = 12 } = {}) {
  const M = D.ids.length, { L, resid } = P;
  if (M > 400) return { list: [], tried: 0, sd: 0 };
  const S1 = new Float64Array(M * M), S2 = new Float64Array(M * M), J0 = new Float64Array(M * M), J1 = new Float64Array(M * M), J2 = new Float64Array(M * M), here = new Float64Array(M);
  let rr = 0, hh = 0, e = 0;
  for (let g = 0; g < D.games.length; g++) for (const team of [0, 1]) {
    const seats = [D.games[g].seats[team * 2], D.games[g].seats[team * 2 + 1]], box = [...new Set([...seats[0].x, ...seats[1].x])];
    const mine = [];
    while (e < L.m && L.g[e] === g && L.team[e] === team) mine.push(e++);
    mine.sort((a, b) => L.t[a] - L.t[b] || a - b);
    for (const x of box) here[x] = 0;
    for (const k of mine) {
      const a = L.a[k], R = L.R[k], n = L.n[k], h = a * a * n * (R - n) / (R - 1), w = a * resid[k], q = 1 - a;
      for (let i = L.off[k]; i < L.off[k + 1]; i++) {
        const y = L.ex[i], p = L.ec[i] / R;
        let I = 0;
        for (let d = L.doff[k]; d < L.doff[k + 1]; d++) if (L.dx[d] === y) I++;
        const u = w * (I - n * p), v = h * p * (1 - p), o = y * M;
        for (const x of box) { const G = here[x] || q; S1[o + x] += u; S2[o + x] += u * G; J0[o + x] += v; J1[o + x] += v * G; J2[o + x] += v * G * G; }
      }
      for (let d = L.doff[k]; d < L.doff[k + 1]; d++) here[L.dx[d]] = 1;
      rr += h * resid[k] ** 2; hh += h;
    }
  }
  const s2 = (hh ? rr / hh : 0.25) * phi, rows = [];
  for (let x = 0; x < M; x++) for (let y = 0; y < x; y++) {
    let num = 0, den = 0;
    for (const o of [y * M + x, x * M + y]) if (J0[o] > 0) { num += S2[o] - S1[o] * J1[o] / J0[o]; den += J2[o] - J1[o] * J1[o] / J0[o]; }
    if (den > s2 / 0.25 ** 2) rows.push({ a: D.ids[x], b: D.ids[y], v: num / den, se: Math.sqrt(s2 / den) });
  }
  if (!rows.length) return { list: [], tried: 0, sd: 0 };
  // ほとんどの組は相性なし。真ん中へ強く寄せる
  const mix = fitMixture(rows.map(r => r.v), rows.map(r => r.se), { prior: { weight: Math.max(30, rows.length * 0.05), sd: 0.008 }, iters: 60 });
  for (const r of rows) { const p = posterior(mix, r.v, r.se); Object.assign(r, { mean: p.mean, lo: p.q(0.025), hi: p.q(0.975), out: p.cdf(-limit) + 1 - p.cdf(limit) }); r.tier = r.out >= sure ? 'out' : r.out >= 0.5 ? 'maybe' : 'no'; }
  rows.sort((a, b) => b.out - a.out || Math.abs(b.mean) - Math.abs(a.mean));
  return { list: rows.slice(0, top), tried: rows.length, sd: mix.sd, se: quantile(rows.map(r => r.se), 0.5) };
}
