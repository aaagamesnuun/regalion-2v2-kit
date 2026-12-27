// 札の強さ：引きはくじ、を使った見積もり（考え方と反論は design/botmax/balance/DESIGN.md）。
//   点数 U(X) = Σ a·(I−p)·(y−b)、情報 J = Σ a²·Cov(I)。v = 「見た − 見なかった」勝率の差（同じ山の平均の札が 0）
// 「出したか」はここでは一切使わない（勝っているから出せる、が入り込むため）。
import { clamp, fitMixture, inverse, logistic, posterior, sigmoid } from './math.mjs';

export const bandOf = cost => (cost <= 1 ? 0 : cost <= 4 ? 1 : 2);
const F = 6;      // 勝つ見込みの材料の数（下の featuresOf）

// くじを1列に並べる。1つのくじ＝その時点の残りの山（ex・ec）と、来た札（dx）
export function lotteries(D) {
  const g = [], team = [], seat = [], t = [], R = [], n = [], off = [0], doff = [0], ex = [], ec = [], dx = [], more = [];
  D.games.forEach((G, gi) => G.seats.forEach((S, s) => {
    const c = S.c.slice();
    let r = c.reduce((a, b) => a + b, 0);
    const mine = [];
    for (const e of S.ev) {
      if (e.lot && e.xs.length < r) {
        mine.push(g.length);
        g.push(gi); team.push(s < 2 ? 0 : 1); seat.push(s); t.push(e.t); R.push(r); n.push(e.xs.length);
        for (let i = 0; i < S.x.length; i++) if (c[i] > 0) { ex.push(S.x[i]); ec.push(c[i]); }
        for (const x of e.xs) dx.push(x);
        off.push(ex.length); doff.push(dx.length);
      }
      for (const x of e.xs) c[S.x.indexOf(x)]--;
      r -= e.xs.length;
    }
    let later = 0;
    for (let i = mine.length - 1; i >= 0; i--) { more[mine[i]] = later; later += n[mine[i]]; }
  }));
  // このあと引く枚数の見込み（残り枚数ごとの平均）→ 重み a ＝「いま来た」と「この試合ではもう来ない」の差がどれだけ残っているか
  const K = [], N = [];
  for (let e = 0; e < g.length; e++) { const r = R[e] - n[e]; K[r] = (K[r] || 0) + more[e]; N[r] = (N[r] || 0) + 1; }
  const a = Float64Array.from(g, (_, e) => { const r = R[e] - n[e]; return r > 0 ? clamp(1 - K[r] / N[r] / r, 0.05, 1) : 1; });
  return { m: g.length, g: Int32Array.from(g), team: Uint8Array.from(team), seat: Uint8Array.from(seat), t: Int32Array.from(t), R: Float64Array.from(R), n: Float64Array.from(n), a, off: Int32Array.from(off), doff: Int32Array.from(doff), ex: Int32Array.from(ex), ec: Float64Array.from(ec), dx: Int32Array.from(dx) };
}

// その手番の頭に分かっていること（チーム0から見た向き。入れ替えると符号が逆になる物だけ）
function featuresOf(G, k, scale, out, o) {
  const s = G.f === 0 ? 1 : -1, late = Math.min(k, 24) / 12;
  out[o] = s; out[o + 1] = s * late; out[o + 2] = k ? ((k % 2 === 1) === (G.f === 0) ? 1 : -1) : 0;
  const l = k >= 2 && G.lifes ? G.lifes[Math.min(k - 2, G.lifes.length - 1)] : null;      // 前の手番の終わり（今の手番の終わりを使うと、引いた札の働きが混ざる）
  const d = l ? (l[0] - l[1]) / scale : 0;
  out[o + 3] = d; out[o + 4] = d * late; out[o + 5] = l ? 8 / (l[1] + 3) - 8 / (l[0] + 3) : 0;
}
// 勝つ見込み b：種で5つに分け、自分の入っていない4つで作った式を当てる。戻り値 b[試合][手番]（チーム0が勝つ見込み）
export function outlook(D, fold, folds) {
  const start = D.games.map(G => G.rec.rules?.life || (G.lifes?.length ? Math.max(...G.lifes[0]) : 0)), scale = Math.max(10, ...start.slice(0, 500));
  const rows = D.games.reduce((a, G) => a + G.t + 1, 0), X = new Float64Array(rows * F), y = new Float64Array(rows), of = new Int32Array(rows), at = [];
  let i = 0;
  D.games.forEach((G, g) => { at.push(i); for (let k = 0; k <= G.t; k++) { featuresOf(G, k, scale, X, i * F); y[i] = G.y; of[i++] = fold[g]; } });
  const b = new Float64Array(rows);
  for (let f = 0; f < folds; f++) {
    const use = Uint8Array.from(of, v => (v !== f ? 1 : 0)), w = logistic(X, y, F, { ridge: 4, use });
    for (let r = 0; r < rows; r++) if (of[r] === f) { let e = 0; for (let j = 0; j < F; j++) e += w[j] * X[r * F + j]; b[r] = clamp(sigmoid(e), 0.02, 0.98); }
  }
  return (g, k) => b[at[g] + Math.min(k, D.games[g].t)];
}

// U と J を足し上げる。resid(e)＝そのくじの y−b（その人のチームから見た向き）。pick(e)＝使うくじだけ
function gather(L, M, resid, pick) {
  const U = new Float64Array(M), J = new Float64Array(M * M);
  let rr = 0, hh = 0;
  for (let e = 0; e < L.m; e++) {
    if (pick && !pick(e)) continue;
    const r = resid(e), a = L.a[e], R = L.R[e], n = L.n[e], h = a * a * n * (R - n) / (R - 1), w = a * r;
    for (let d = L.doff[e]; d < L.doff[e + 1]; d++) U[L.dx[d]] += w;
    for (let i = L.off[e]; i < L.off[e + 1]; i++) {
      const x = L.ex[i], p = L.ec[i] / R;
      U[x] -= w * n * p;
      J[x * M + x] += h * p;
      const hp = h * p;
      for (let j = L.off[e]; j < L.off[e + 1]; j++) J[x * M + L.ex[j]] -= hp * L.ec[j] / R;
    }
    rr += h * r * r; hh += h;
  }
  return { U, J, s2: hh ? rr / hh : 0.25 };
}

// 山に入っていた差：チーム0の枚数 − チーム1の枚数 と、勝敗（チームの40枚どうしの回帰）。くじ引きの山なら、入ったこと自体もくじ
function deckSide(D, M, base) {
  const W = new Float64Array(M), K = new Float64Array(M * M), by = new Map();
  let rr = 0, one = 0, all = 0;
  D.games.forEach((G, g) => {
    const d = new Map(), r = G.y - base(g, 0);
    G.seats.forEach((S, s) => S.x.forEach((x, i) => d.set(x, (d.get(x) || 0) + (s < 2 ? S.c[i] : -S.c[i]))));
    const xs = [...d].filter(v => v[1]), mine = by.get(G.seed) ?? by.set(G.seed, new Map()).get(G.seed);
    for (const [x, v] of xs) { W[x] += v * r; one += (v * r) ** 2; mine.set(x, (mine.get(x) || 0) + v * r); for (const [z, u] of xs) K[x * M + z] += v * u; }
    rr += r * r;
  });
  for (const m of by.values()) for (const v of m.values()) all += v * v;      // 同じ種の試合は1つの束（同じ山で2回戦っても、証拠は2倍にならない）
  const s2 = rr / Math.max(1, D.games.length) * clamp(one ? all / one : 1, 0.7, 4);
  return { U: W.map(x => x / s2), J: K.map(x => x / s2), any: W.some(x => x) };
}
// ボットが選んで組んだ山では、強い札が「札のせいでなく強い山」に集まりうる。その偏り β ~ N(0, tb²) を足した形に直す（tb が大きいほど、山の情報を割り引く）
function discount({ U, J }, M, tb) {
  if (!(tb > 0)) return { U, J };
  const l = 1 / (tb * tb), H = inverse(J.map((x, i) => x + (i % (M + 1) ? 0 : l)), M), u = new Float64Array(M), j = new Float64Array(M * M);
  for (let a = 0; a < M; a++) for (let c = 0; c < M; c++) { const h = H[a * M + c] * l; u[a] += h * U[c]; if (h) for (let b = 0; b < M; b++) j[a * M + b] += h * J[c * M + b]; }
  return { U: u, J: j };
}

// 正規の事前分布 N(mu, tau²) のもとで解く。各札について「ほかの札の分からなさも込みの、記録だけの見積もり」を返す
function solve(M, parts, mu, tau) {
  const P = new Float64Array(M * M), q = new Float64Array(M), l = 1 / (tau * tau);
  for (const { U, J, c, k } of parts) for (let i = 0; i < M; i++) { q[i] += U[i] * k * c; for (let j = 0; j < M; j++) P[i * M + j] += J[i * M + j] * k * k * c; }
  for (let i = 0; i < M; i++) { P[i * M + i] += l; q[i] += mu[i] * l; }
  const S = inverse(P, M), m = new Float64Array(M), v = new Float64Array(M), se = new Float64Array(M);
  for (let i = 0; i < M; i++) { let t = 0; for (let j = 0; j < M; j++) t += S[i * M + j] * q[j]; m[i] = t; }
  for (let i = 0; i < M; i++) { const s = S[i * M + i], k = 1 / s - l; if (k > l * 1e-4) { v[i] = (m[i] / s - mu[i] * l) / k; se[i] = 1 / Math.sqrt(k); } else { v[i] = mu[i]; se[i] = Infinity; } }
  return { m, v, se };
}

// 種ごとの束で見た、実際のばらつきと式のばらつきの比
function dispersion(D, L, M, resid, v, s2) {
  const by = new Map(), V = new Float64Array(M), I = new Float64Array(M);
  D.games.forEach((G, g) => { if (!by.has(G.seed)) by.set(G.seed, by.size); });
  const c = D.games.map(G => by.get(G.seed)), first = [], next = new Int32Array(L.m).fill(-1);
  for (let e = L.m - 1; e >= 0; e--) { const k = c[L.g[e]]; next[e] = first[k] ?? -1; first[k] = e; }
  const s = new Float64Array(M), hit = [];
  for (let k = 0; k < by.size; k++) {
    for (let e = first[k] ?? -1; e >= 0; e = next[e]) {
      const a = L.a[e], R = L.R[e], n = L.n[e], h = a * a * n * (R - n) / (R - 1), w = a * resid(e);
      let bar = 0;
      for (let i = L.off[e]; i < L.off[e + 1]; i++) bar += L.ec[i] / R * v[L.ex[i]];
      for (let i = L.off[e]; i < L.off[e + 1]; i++) { const x = L.ex[i], p = L.ec[i] / R; if (s[x] === 0) hit.push(x); s[x] -= w * n * p + h * p * (v[x] - bar); I[x] += h * p * (1 - p); }
      for (let d = L.doff[e]; d < L.doff[e + 1]; d++) s[L.dx[d]] += w;
    }
    for (const x of hit) { V[x] += s[x] * s[x]; s[x] = 0; }
    hit.length = 0;
  }
  let a = 0, b = 0;
  for (let i = 0; i < M; i++) { a += V[i]; b += s2 * I[i]; }
  return b > 0 ? a / b : 1;
}

// くじの公平さ：Σ(I−p) は勝ち負けと関係なく 0 の近くのはず。外れていれば、記録か数え方がおかしい
export function fairness(L, M) {
  const S = new Float64Array(M), V = new Float64Array(M);
  for (let e = 0; e < L.m; e++) {
    const R = L.R[e], n = L.n[e], h = n * (R - n) / (R - 1);
    for (let d = L.doff[e]; d < L.doff[e + 1]; d++) S[L.dx[d]]++;
    for (let i = L.off[e]; i < L.off[e + 1]; i++) { const p = L.ec[i] / R; S[L.ex[i]] -= n * p; V[L.ex[i]] += h * p * (1 - p); }
  }
  const z = Array.from(S, (v, i) => (V[i] > 5 ? v / Math.sqrt(V[i]) : null)), ok = z.filter(v => v !== null);
  const chi = ok.reduce((a, v) => a + v * v, 0), k = ok.length;
  return { z, ratio: k ? chi / k : 1, bad: k >= 10 && (chi / k > 1 + 4 * Math.sqrt(2 / k) || Math.max(...ok.map(Math.abs)) > 5) };
}

// 下ごしらえ：くじの列 L・勝つ見込み b・残り（y−b。引いた人のチームから見た向き）。strength・組・色・出したとき、が同じ物を使う
export function prepare(D, { folds = 5 } = {}) {
  const L = lotteries(D), seeds = [...new Set(D.games.map(g => g.seed))].sort((a, b) => a - b), where = new Map(seeds.map((s, i) => [s, i % folds]));      // 種ごとに分ける（同じ種の2試合を別の組に入れない）
  const b = outlook(D, D.games.map(g => where.get(g.seed)), folds);
  const resid = Float64Array.from({ length: L.m }, (_, e) => { const G = D.games[L.g[e]], r = G.y - b(L.g[e], L.t[e]); return L.team[e] ? -r : r; });
  return { L, b, resid, seeds: seeds.length };
}

// 許す幅の外にある見込みから：out 外れ／maybe 疑い／in 幅の中／unsure まだ分からない。
// fine＝試合の記録だけで見ても、じゅうぶん細かく測れている（見本に寄せただけで「幅の中」と言わないため）
export const tierOf = (far, sure = 0.9, fine = true) => (far >= sure ? 'out' : far >= 0.5 ? 'maybe' : far <= 0.1 && fine ? 'in' : 'unsure');
export const FINE = 0.8;      // 記録だけの標準誤差が、許す幅のこの倍率より小さければ fine（±5 点の幅なら 4 点。8 点の外れが見分けられる）

/** 札の強さをまとめて見積もる。cost(id)＝コスト（帯の平均を引くため）、band(id)＝許す幅、center(id)＝ねらいの強さ、random＝山がくじ引きか。
 * hint＝札ごとの見立て { id: 点 }（平均0・ばらつき1。無くてよい）。渡すと、使わないときの答えも plain に入れて返す。
 * 戻り値 cards の1枚：v 見積もり（同じ山の平均の札が 0）・se ・d（コスト帯の平均とねらいを引いた外れ）・mean/lo/hi（寄せたあとの外れと95%の幅）・out（許す幅の外にある見込み）・tier */
export function strength(D, { cost = () => 3, band = () => 0.05, center = () => 0, sure = 0.9, random = false, prior = { weight: 12, sd: 0.03 }, drift = 'auto', hint = null } = {}, P = prepare(D)) {
  const M = D.ids.length, G = D.games.length, { L, b, resid } = P;
  if (!M || !G) return { cards: [], bands: [0, 0, 0], tau: 0, games: G, seeds: 0, fair: { bad: false, ratio: 1 } };
  const zone = Uint8Array.from(D.ids, id => bandOf(cost(id))), goal = Float64Array.from(D.ids, id => center(id));
  const all = gather(L, M, e => resid[e]), deck = deckSide(D, M, b);
  // 山のうち見る割合（山に入っていた差は、この割合だけ薄まって出る）
  const pi = D.games.reduce((a, g) => a + g.seats.reduce((x, s) => x + s.ev.reduce((k, e) => k + e.xs.length, 0) / Math.max(1, s.c.reduce((k, v) => k + v, 0)), 0) / 4, 0) / G;
  let mu = goal.slice(), tau = prior.sd, phi = 1, out, mix, side = null, lean = 0;
  const level = [0, 0, 0];
  const settle = turns => {
    for (let it = 0; it < turns; it++) {
      const parts = [{ U: all.U, J: all.J, k: 1, c: 1 / (all.s2 * phi) }];
      if (side) parts.push({ ...side, k: pi, c: 1 });
      out = solve(M, parts, mu, tau);
      // コスト帯の平均（全体の平均を 0 に。札の少ない帯は 0 へ寄せる）
      const S = [0, 0, 0], W = [0, 0, 0];
      for (let i = 0; i < M; i++) if (Number.isFinite(out.se[i])) { const w = 1 / (tau * tau + out.se[i] ** 2); S[zone[i]] += w * (out.v[i] - goal[i]); W[zone[i]] += w; }
      const tot = (S[0] + S[1] + S[2]) / ((W[0] + W[1] + W[2]) || 1);
      for (let z = 0; z < 3; z++) level[z] = (S[z] - tot * W[z]) / (W[z] + 1 / 0.05 ** 2);
      mu = Float64Array.from(goal, (v, i) => v + level[zone[i]] + tot);
      const ok = [...out.v.keys()].filter(i => Number.isFinite(out.se[i]));
      mix = fitMixture(ok.map(i => out.v[i] - mu[i]), ok.map(i => out.se[i]), { prior });
      tau = clamp(mix.sd, 0.008, 0.12);
    }
  };
  settle(2);
  phi = clamp(dispersion(D, L, M, e => resid[e], out.m, all.s2), 0.7, 4);
  if (deck.any && drift !== 'off') {
    // 偏りの大きさは、引いたときの答え（くじなので偏らない）との食いちがいから見積もる。言い切れるほどの札数は無いので、ふだん2点の見本を20枚ぶん足す
    if (!random) {
      const x = solve(M, [{ U: all.U, J: all.J, k: 1, c: 1 / (all.s2 * phi) }], mu, tau), y = solve(M, [{ ...deck, k: pi, c: 1 }], mu, tau);
      let a = 0, w = 0, n = 0;
      for (let i = 0; i < M; i++) if (Number.isFinite(x.se[i]) && Number.isFinite(y.se[i])) { const v = x.se[i] ** 2 + y.se[i] ** 2; a += ((x.v[i] - y.v[i]) ** 2 - v) / (v * v); w += 1 / (v * v); n++; }
      const more = n ? 20 * w / n : 1;
      lean = Math.sqrt(Math.max(0.01 ** 2, (a + more * 0.02 ** 2) / (w + more)));
    }
    side = discount(deck, M, pi * lean);
  }
  settle(3);
  // 最初の手札で来たとき／あとから引いたとき、を別々に
  const when = pick => { const p = gather(L, M, e => resid[e], pick); return solve(M, [{ ...p, k: 1, c: 1 / (p.s2 * phi) }], mu, tau); };
  const open = when(e => L.t[e] === 0), late = when(e => L.t[e] > 0), drawn = new Float64Array(M), last = new Int32Array(M).fill(-1);
  for (let e = 0; e < L.m; e++) for (let d = L.doff[e]; d < L.doff[e + 1]; d++) { const x = L.dx[d], k = L.g[e] * 2 + L.team[e]; if (last[x] !== k) { last[x] = k; drawn[x]++; } }      // 1試合・1チームで1回
  // 見立て（札を読んで付けた点。平均0・ばらつき1）を、弱い事前情報として使う：寄せる先を 0 から 傾き×見立て へずらす。傾きは記録から学び、上限を付ける
  const z = D.ids.map(id => hint?.[id] ?? 0), d = D.ids.map((_, i) => (Number.isFinite(out.se[i]) ? out.v[i] - mu[i] : 0));
  let slope = 0, mixed = mix;
  if (hint) {
    const s0 = 0.38 * tau, v0 = (0.25 * tau) ** 2;      // 0.38＝ほかの箱で見た、見立てと実測の順位の相関
    let a = 1 / v0, q = s0 / v0;
    for (let i = 0; i < M; i++) if (Number.isFinite(out.se[i])) { const w = 1 / (tau * tau + out.se[i] ** 2); a += w * z[i] * z[i]; q += w * z[i] * d[i]; }
    slope = clamp(q / a, 0, 0.7 * tau);
    const ok = [...z.keys()].filter(i => Number.isFinite(out.se[i]));
    mixed = fitMixture(ok.map(i => d[i] - slope * z[i]), ok.map(i => out.se[i]), { prior });
  }
  // 寄せたあとの外れと、許す幅 w の外にある見込み。at＝寄せる先
  const read = (mix, i, w, at) => {
    const p = posterior(mix, d[i] - at, out.se[i]), far = p.cdf(-w - at) + 1 - p.cdf(w - at);
    return { mean: p.mean + at, sd: p.sd, lo: p.q(0.025) + at, hi: p.q(0.975) + at, out: far, over: p.above(w - at) + p.below(w + at), tier: tierOf(far, sure, out.se[i] <= FINE * w) };
  };
  const cards = D.ids.map((id, i) => {
    const w = band(id), known = Number.isFinite(out.se[i]), c = { id, n: drawn[i], v: out.v[i], se: known ? out.se[i] : null, d: d[i], goal: goal[i], band: w };
    for (const [k, o] of [['open', open], ['late', late]]) c[k] = Number.isFinite(o.se[i]) ? { v: o.v[i] - mu[i], se: o.se[i] } : null;
    if (!known) return { ...c, mean: 0, sd: tau, lo: -2 * tau, hi: 2 * tau, out: 0, over: 0, tier: 'unseen' };
    return { ...c, ...read(mixed, i, w, slope * z[i]), ...(hint ? { hint: z[i], plain: read(mix, i, w, 0) } : {}) };
  });
  return { cards, bands: level.slice(), tau: mix.sd, mix, slope, lean, games: G, seeds: P.seeds, draws: L.m, phi, s2: all.s2, fair: fairness(L, M) };
}
