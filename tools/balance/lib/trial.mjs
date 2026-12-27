// 差し替えの試合（pairs）を読む：同じ種・同じ引き順で、札を替えた試合との差 D ＝ 替えた側のチームの勝敗（替えたあと − 元）。
//   1枠だけの入れ替え（<札>.as=<相手の札たち>）… 同じコスト帯のふつうの札に替える。−D が、その札の強さ δ（札の強さの本命）
//   数字の変更（<札>.cost=2 など）  … D が、その変更の効き目 Δ
// どちらも引いた枚数 k で割って「1枚あたり」にする。strength の v と同じ目盛りなので、直したあとの外れ ＝ δ ＋ Δ。
import { Phi, cholesky, inverse, rng } from './math.mjs';
import { cardsOf } from './patch.mjs';

export const swapOf = (id, list) => `${id}.as=${list.join('|')}`;
export const wonBy = r => r.win ?? r.w;      // 二番勝負で同時に倒れたときは、卓の決着（win）を読む
const winOf = (r, team) => { const w = wonBy(r); return w < 0 ? 0.5 : w === team ? 1 : 0; };
export function collect(records) {
  const rows = [], seen = new Set();
  for (const r of records) for (const p of r.pairs || []) {
    if (!(p.t > 0) || !(r.t > 0)) continue;
    const key = [r.seed, r.game || 0, r.brains?.join('-'), p.side, p.on ?? '', p.p].join('|');      // 同じ種を2回回しても1回だけ
    if (seen.has(key)) continue;
    seen.add(key);
    const both = p.side === 'both' || p.side === 'redo';
    rows.push({ seed: r.seed, p: p.p, side: p.side || 'seat', on: p.on, mate: p.as ? Object.values(p.as)[0] : null, had: p.had, has: p.has, k: typeof p.k === 'number' ? p.k : Object.values(p.k || {}).reduce((a, b) => a + b, 0) || 1, ks: typeof p.k === 'object' ? p.k : null,
      d: both ? 0 : winOf(p, p.on) - winOf(r, p.on), base: { w: wonBy(r), f: r.f, t: r.t, fat: r.fat }, next: { w: wonBy(p), f: r.f, t: p.t, fat: p.fat } });
  }
  return rows;
}

// 種ごとにまとめた最小二乗：D = Δ·k。ひっくり返った試合が少ないうちに幅が 0 へ縮まないよう、ふだんの割合（15%）の見本を8組ぶん足す
const FLIP = 0.15, SEEDED = 8;
function fit(rows) {
  let kd = 0, kk = 0;
  for (const r of rows) { kd += r.k * r.d; kk += r.k * r.k; }
  const est = kk ? kd / kk : 0, by = new Map();
  let rss = 0;
  for (const r of rows) { const e = r.k * (r.d - est * r.k); by.set(r.seed, (by.get(r.seed) || 0) + e); rss += (r.d - est * r.k) ** 2; }
  let robust = 0;
  for (const v of by.values()) robust += v * v;
  const n = rows.length, plain = (rss + SEEDED * FLIP) / (n + SEEDED - 1), deff = rss > 0 && n > 20 ? Math.max(1, robust / (rss / n * kk)) : 1;
  return { n, est, var: kk ? plain * deff / kk : Infinity, kk, by, flips: rows.filter(r => r.d).length };
}

// 1枠だけの入れ替えを「札の強さ δ の測り」に直す。相手の札にも強い・弱いがあるぶんを、相手の外れ mates[id]＝{ mean, sd, goal } で戻す
function swapFit(rows, card, mates) {
  const use = rows.filter(r => r.side === 'seat' && r.p.startsWith(`${card.id}.as=`)), at = r => mates[r.mate] || { mean: 0, sd: 0.03, goal: 0 }, own = mates[card.id]?.goal || 0;
  const f = fit(use.map(r => ({ ...r, d: -r.d + r.k * (at(r).mean + (at(r).goal || 0) - own) }))), share = new Map();
  for (const r of use) share.set(r.mate, (share.get(r.mate) || 0) + r.k * r.k / f.kk);
  let slack = 0;
  for (const [id, w] of share) slack += (w * (mates[id]?.sd ?? 0.03)) ** 2;
  return { ...f, var: f.var + slack, flips: use.filter(r => r.d).length, mates: [...share].map(([id, w]) => ({ id, share: w })).sort((x, y) => y.share - x.share) };
}
// まとめて解く：z ~ N(mu, S0)。fits[i] は z[i] の測り（n が 0 なら無し）。同じ種の元の試合を共有しているぶん、測りどうしは一緒にぶれる
function solve(mu, S0, fits) {
  const n = mu.length, has = [...fits.keys()].filter(i => fits[i].n > 0), h = has.length;
  if (!h) return { mean: mu.slice(), cov: Float64Array.from(S0) };
  const A = new Float64Array(h * h), G = new Float64Array(n * h), cov = new Float64Array(n * n);
  // 測りどうしの相関（種ごとの残りから）。種が少ないうちは当てにならないので 0 へ寄せる。どの組にも同じ割合を掛ける（別々に切りそろえると、つじつまの合わない表になる）
  const size = has.map(i => { let t = 0; for (const x of fits[i].by.values()) t += x * x; return Math.sqrt(t); }), trust = 0.9 / (1 + 10 / Math.min(...has.map(i => fits[i].by.size)));
  has.forEach((i, a) => has.forEach((j, b) => {
    let v = fits[i].var;
    if (a !== b) {
      let xy = 0;
      if (size[a] && size[b]) for (const [s, x] of fits[i].by) xy += x * (fits[j].by.get(s) || 0);
      v = xy ? trust * xy / (size[a] * size[b]) * Math.sqrt(fits[i].var * fits[j].var) : 0;
    }
    A[a * h + b] = S0[i * n + j] + v + (a === b ? 1e-9 : 0);
  }));
  const Ai = inverse(A, h);
  for (let i = 0; i < n; i++) for (let b = 0; b < h; b++) for (let a = 0; a < h; a++) G[i * h + b] += S0[i * n + has[a]] * Ai[a * h + b];
  const mean = mu.map((x, i) => x + has.reduce((t, j, b) => t + G[i * h + b] * (fits[j].est - mu[j]), 0));
  for (let i = 0; i < n; i++) for (let j = 0; j < n; j++) { let t = 0; for (let b = 0; b < h; b++) t += G[i * h + b] * S0[has[b] * n + j]; cov[i * n + j] = S0[i * n + j] - t; }
  for (let i = 0; i < n; i++) { cov[i * n + i] += 1e-10; for (let j = 0; j < i; j++) cov[i * n + j] = cov[j * n + i] = (cov[i * n + j] + cov[j * n + i]) / 2; }
  return { mean, cov };
}

/** 1枚の札の、いまの外れ δ と案たちの効き目を、まとめて見積もる。
 * cands＝[{ patch, rate（点の差）, pen（好みの重し）, free（点が当てにならない案） }]、card＝{ id, mean, sd, band }（見た記録からの外れ）、mates＝ほかの札の外れ
 * 点1つの効き目 κ は同じ札の案で共有するので、案どうしをまとめて学ぶ。「変えない」も候補に入れて比べる。 */
export function weigh(rows, cands, card, { kappa = [0.02, 0.01], mates = {}, draws = 4000, seed = 7 } = {}) {
  const m = cands.length, n = m + 1, r = cands.map(c => c.rate), S0 = new Float64Array(n * n);
  S0[0] = card.sd ** 2;
  for (let i = 0; i < m; i++) for (let j = 0; j < m; j++) S0[(i + 1) * n + j + 1] = r[i] * r[j] * kappa[1] ** 2 + (i === j ? 0.01 ** 2 + (0.25 * kappa[0] * r[i]) ** 2 + (cands[i].free ? 0.06 ** 2 : 0) : 0);
  const fits = [swapFit(rows, card, mates), ...cands.map(c => fit(rows.filter(x => x.p === c.patch && x.side === 'seat')))], { mean, cov } = solve([card.mean, ...r.map(x => kappa[0] * x)], S0, fits);
  // どれがいちばん良いか：外れ |δ+Δ| の小ささ ＋ 好みの重し
  const L = cholesky(cov, n), R = rng(seed), best = new Float64Array(n), inside = new Float64Array(n), loss = new Float64Array(n);
  for (let s = 0; s < draws; s++) {
    const z = Array.from({ length: n }, () => R.normal());
    let d = 0, top = Infinity, who = 0;
    for (let i = 0; i < n; i++) {
      let v = mean[i];
      for (let j = 0; j <= i; j++) v += L[i * n + j] * z[j];
      if (!i) d = v; else v += d;
      const x = Math.abs(v), y = x + (i ? cands[i - 1].pen || 0 : 0);
      inside[i] += x <= card.band; loss[i] += x;
      if (y < top) { top = y; who = i; }
    }
    best[who]++;
  }
  const row = i => ({ best: best[i] / draws, inside: inside[i] / draws, left: loss[i] / draws }), raw = f => (f.n ? { v: f.est, se: Math.sqrt(f.var) } : null);
  const all = fits.map((f, i) => ({ n: f.n, flips: f.flips, raw: raw(f), mean: mean[i], sd: Math.sqrt(cov[i * n + i]), after: i ? { mean: mean[0] + mean[i], sd: Math.sqrt(Math.max(0, cov[0] + cov[i * n + i] + 2 * cov[i])) } : null }));
  return { delta: { ...all[0], mates: fits[0].mates }, none: row(0), cands: cands.map((c, i) => ({ ...c, ...all[i + 1], ...row(i + 1) })) };
}
// 残す案（いちばん良い見込みが 5% を切った物をやめる）。いちばん上が 80% を超えたら、その札は決まり
export function survivors(w, { drop = 0.05, stop = 0.8 } = {}) {
  const top = Math.max(w.none.best, ...w.cands.map(c => c.best));
  return { done: top >= stop, keep: w.cands.filter(c => c.best >= drop).map(c => c.patch) };
}
export const pick = w => [...w.cands].sort((a, b) => a.left + (a.pen || 0) - b.left - (b.pen || 0))[0] || null;

// 点1つの効き目 κ を、差し替えの結果から直す
export function learnKappa(rows, rates, [m0, s0]) {
  let a = 1 / s0 ** 2, b = m0 / s0 ** 2, n = 0;
  for (const [patch, r] of Object.entries(rates)) {
    const f = fit(rows.filter(x => x.p === patch && x.side === 'seat'));
    if (!f.n || !r) continue;
    const v = f.var + 0.01 ** 2 + (0.25 * m0 * r) ** 2;      // 点に出ない、その札だけの働きのぶん
    a += r * r / v; b += r * f.est / v; n += f.n;
  }
  return { mean: b / a, sd: Math.sqrt(1 / a), n };
}

// 案どうしの影響：D = Σ Δi·xi ＋ Σ γij·xi·xj（xi＝案 i が入っていて、その札を引いた枚数）
export function mixture(rows, patches, before = {}) {
  const own = patches.map(p => cardsOf(p)), use = rows.filter(r => r.side === 'team' && r.ks), K = patches.length, terms = [...patches.keys()].map(i => [i]);
  for (let i = 0; i < K; i++) for (let j = i + 1; j < K; j++) terms.push([i, j]);
  const m = terms.length, A = new Float64Array(m * m), b = new Float64Array(m), n = new Float64Array(m);
  const s2 = (use.reduce((a, r) => a + r.d * r.d, 0) + SEEDED * FLIP) / (use.length + SEEDED);
  terms.forEach((t, i) => { const [mean, sd] = t.length === 1 ? before[patches[t[0]]] || [0, 0.06] : [0, 0.04]; A[i * m + i] += 1 / sd ** 2; b[i] += mean / sd ** 2; });
  for (const r of use) {
    const parts = new Set(r.p.split('/')), on = patches.map((p, i) => (p.split('/').every(q => parts.has(q)) ? own[i].reduce((a, c) => a + (r.ks[c] || 0), 0) : 0)), x = terms.map(t => t.reduce((a, i) => a * on[i], 1));
    for (let i = 0; i < m; i++) if (x[i]) { n[i]++; b[i] += x[i] * r.d / s2; for (let j = 0; j < m; j++) A[i * m + j] += x[i] * x[j] / s2; }
  }
  const S = inverse(A, m), v = terms.map((_, i) => { let t = 0; for (let j = 0; j < m; j++) t += S[i * m + j] * b[j]; return t; });
  return { games: use.length, terms: terms.map((t, i) => ({ patches: t.map(k => patches[k]), n: n[i], v: v[i], se: Math.sqrt(S[i * m + i]) })) };
}

// 確かめ直し（使っていない種だけで決める）。card＝これまでに見積もった外れ { id, mean, sd, band }、want＝ねらう向き（+1・−1）
// 効いたかどうかは新しい種の差だけで見る。残りの外れは、新しい種の「1枠だけの入れ替え」も合わせて解く
export function verdict(rows, patch, card, want, rule, mates = {}) {
  const f = fit(rows.filter(x => x.p === patch && x.side === 'seat')), se = Math.sqrt(f.var), own = swapFit(rows, card, mates), z = solve([card.mean, 0], Float64Array.from([card.sd ** 2, 0, 0, 0.5 ** 2]), [own, f]);
  const left = z.mean[0] + z.mean[1], s = Math.sqrt(Math.max(1e-8, z.cov[0] + z.cov[3] + 2 * z.cov[1]));
  const sign = f.n ? Phi(want * f.est / se) : 0.5, inside = f.n ? Phi((card.band - left) / s) - Phi((-card.band - left) / s) : 0, flipped = f.n ? Phi((want * left - card.band) / s) : 0, short = f.n ? Phi((-want * left - card.band) / s) : 0;
  const d = z.mean[0], sd = Math.sqrt(z.cov[0]), still = 1 - Phi((card.band - d) / sd) + Phi((-card.band - d) / sd);      // いまのままの札が、許す幅の外にいる見込み
  // keep 測り直したら幅の中（変えない）／adopt 入れる／short 効いたが、まだ外にいる／drop 効かない・行きすぎて反対に外れる／hold まだ分からない
  const say = !f.n ? 'hold' : own.n && still < 0.5 ? 'keep' : sign >= rule.sign && inside >= rule.inside ? 'adopt' : sign <= 0.2 || flipped >= 0.5 ? 'drop' : sign >= rule.sign && short >= 0.35 ? 'short' : 'hold';
  return { patch, n: f.n, flips: f.flips, v: f.est, se, left, leftSd: s, sign, inside, say, now: { n: own.n, v: own.n ? own.est : null, se: own.n ? Math.sqrt(own.var) : null, mean: d, sd, out: still } };
}
// 全部入れたときの、足し算からのずれ（片方のチームに全部）
export function together(rows, patches, singles) {
  const all = patches.join('/'), use = rows.filter(r => r.side === 'team' && r.p === all && r.ks), by = new Map();
  let s = 0, e = 0, d2 = 0, slack = 0;
  for (const r of use) { const x = patches.reduce((a, p) => a + (singles[p]?.v || 0) * cardsOf(p).reduce((q, c) => q + (r.ks[c] || 0), 0), 0); s += r.d; e += x; by.set(r.seed, (by.get(r.seed) || 0) + r.d - x); }
  const n = use.length;
  if (!n) return null;
  const gap = (s - e) / n;
  for (const v of by.values()) d2 += (v - gap * n / by.size) ** 2;
  for (const p of patches) { const k = use.reduce((a, r) => a + cardsOf(p).reduce((q, c) => q + (r.ks[c] || 0), 0), 0) / n; slack += (k * (singles[p]?.se || 0)) ** 2; }
  return { n, real: s / n, sum: e / n, gap, se: Math.sqrt(d2 / (n * n) + slack) };
}
// 両方のチームに当てたときの箱の形（同じ種の差つき）。side＝both（山はそのまま）・redo（箱から直して、山も組み直す）
export function shift(rows, patch, side = 'both') {
  const use = rows.filter(r => r.side === side && (!patch || r.p === patch));
  if (!use.length) return null;
  const f = pickOf => {
    const a = use.map(r => pickOf(r.base)), b = use.map(r => pickOf(r.next)), n = a.length, ma = a.reduce((x, y) => x + y, 0) / n, mb = b.reduce((x, y) => x + y, 0) / n, by = new Map();
    use.forEach((r, i) => by.set(r.seed, (by.get(r.seed) || 0) + (b[i] - a[i]) - (mb - ma)));
    let v = 0, q = 0;
    for (const x of by.values()) v += x * x;
    for (const x of b) q += (x - mb) ** 2;
    const se = Math.sqrt(q) / n;
    return { before: ma, after: mb, diff: mb - ma, se: Math.sqrt(v) / n, v: mb, lo: mb - 1.96 * se, hi: mb + 1.96 * se };
  };
  // 組み直したとき、直した札が山に入る枚数（1つの卓の4つの山の合計）
  const picks = side === 'redo' ? Object.keys(use[0].has || {}).map(id => ({ id, before: use.reduce((a, r) => a + (r.had[id] || 0), 0) / use.length, after: use.reduce((a, r) => a + (r.has[id] || 0), 0) / use.length })) : null;
  return { n: use.length, ...(picks ? { picks } : {}), first: f(x => (x.w < 0 ? 0.5 : x.w === x.f ? 1 : 0)), turns: f(x => x.t / 2), fatigue: f(x => (x.fat ? 1 : 0)) };
}
