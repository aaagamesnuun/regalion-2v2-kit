// 数の道具（依存なし）。札や試合のことは知らない。

export const Z95 = 1.959963984540054;
export const clamp = (x, lo, hi) => Math.max(lo, Math.min(hi, x));
export const sum = a => { let s = 0; for (const x of a) s += x; return s; };
export const mean = a => (a.length ? sum(a) / a.length : NaN);
export const sd = a => { if (a.length < 2) return 0; const m = mean(a); let s = 0; for (const x of a) s += (x - m) ** 2; return Math.sqrt(s / (a.length - 1)); };
export function quantile(a, q) {
  if (!a.length) return NaN;
  const s = [...a].sort((x, y) => x - y), p = (s.length - 1) * q, i = Math.floor(p);
  return i + 1 < s.length ? s[i] + (s[i + 1] - s[i]) * (p - i) : s[i];
}
export function corr(a, b) {
  const ma = mean(a), mb = mean(b);
  let ab = 0, aa = 0, bb = 0;
  for (let i = 0; i < a.length; i++) { const x = a[i] - ma, y = b[i] - mb; ab += x * y; aa += x * x; bb += y * y; }
  return ab / Math.sqrt(aa * bb || 1);
}

// ---------------------------------------------------------------- 乱数（種つき。mulberry32）
export function rng(seed) {
  let s = (seed ^ 0x9e3779b9) >>> 0;
  const next = () => { s = (s + 0x6d2b79f5) | 0; let t = Math.imul(s ^ (s >>> 15), 1 | s); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  for (let i = 0; i < 4; i++) next();
  let spare = null;
  const normal = () => {
    if (spare !== null) { const v = spare; spare = null; return v; }
    const r = Math.sqrt(-2 * Math.log(1 - next())), a = 2 * Math.PI * next();
    spare = r * Math.sin(a);
    return r * Math.cos(a);
  };
  const int = n => Math.floor(next() * n);
  const shuffle = a => { for (let i = a.length - 1; i > 0; i--) { const j = int(i + 1), t = a[i]; a[i] = a[j]; a[j] = t; } return a; };
  return { next, int, normal, shuffle, pick: a => a[int(a.length)] };
}

// ---------------------------------------------------------------- 正規分布
export const phi = x => Math.exp(-0.5 * x * x) / 2.5066282746310002;
// 下側の確率。|x| が大きくても桁落ちしない形（Hart の近似を W. J. Cody 風に並べた物）
export function Phi(x) {
  const z = Math.abs(x);
  if (z > 38) return x > 0 ? 1 : 0;
  const e = Math.exp(-z * z / 2);
  let p;
  if (z < 7.07106781186547) {
    const n = (((((3.52624965998911e-2 * z + 0.700383064443688) * z + 6.37396220353165) * z + 33.912866078383) * z + 112.079291497871) * z + 221.213596169931) * z + 220.206867912376;
    const d = ((((((8.83883476483184e-2 * z + 1.75566716318264) * z + 16.064177579207) * z + 86.7807322029461) * z + 296.564248779674) * z + 637.333633378831) * z + 793.826512519948) * z + 440.413735824752;
    p = e * n / d;
  } else p = e / (z + 1 / (z + 2 / (z + 3 / (z + 4 / (z + 0.65))))) / 2.506628274631;
  return x > 0 ? 1 - p : p;
}
export function wilson(k, n, z = Z95) {
  if (!n) return [0, 1];
  const p = k / n, d = 1 + z * z / n, c = (p + z * z / (2 * n)) / d, h = z * Math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d;
  return [Math.max(0, c - h), Math.min(1, c + h)];
}

// ---------------------------------------------------------------- 行列（対称・正定値。Float64Array の M×M）
// 逆行列と一緒に、下三角のコレスキー分解で解く。
export function cholesky(A, n) {
  const L = Float64Array.from(A);
  for (let j = 0; j < n; j++) {
    let d = L[j * n + j];
    for (let k = 0; k < j; k++) d -= L[j * n + k] ** 2;
    if (!(d > 0)) throw new Error('行列が正定値ではありません');
    d = Math.sqrt(d);
    L[j * n + j] = d;
    for (let i = j + 1; i < n; i++) {
      let s = L[i * n + j];
      for (let k = 0; k < j; k++) s -= L[i * n + k] * L[j * n + k];
      L[i * n + j] = s / d;
    }
  }
  return L;
}
export function solveL(L, n, b) {
  const x = Float64Array.from(b);
  for (let i = 0; i < n; i++) { let s = x[i]; for (let k = 0; k < i; k++) s -= L[i * n + k] * x[k]; x[i] = s / L[i * n + i]; }
  for (let i = n - 1; i >= 0; i--) { let s = x[i]; for (let k = i + 1; k < n; k++) s -= L[k * n + i] * x[k]; x[i] = s / L[i * n + i]; }
  return x;
}
export function inverse(A, n) {
  const L = cholesky(A, n), Li = new Float64Array(n * n), out = new Float64Array(n * n);
  for (let j = 0; j < n; j++) {
    Li[j * n + j] = 1 / L[j * n + j];
    for (let i = j + 1; i < n; i++) { let s = 0; for (let k = j; k < i; k++) s -= L[i * n + k] * Li[k * n + j]; Li[i * n + j] = s / L[i * n + i]; }
  }
  for (let i = 0; i < n; i++) for (let j = 0; j <= i; j++) { let s = 0; for (let k = i; k < n; k++) s += Li[k * n + i] * Li[k * n + j]; out[i * n + j] = out[j * n + i] = s; }
  return out;
}

// ---------------------------------------------------------------- ロジスティック回帰（切片なし。X は行ごとに並べた Float64Array）
export function logistic(X, y, d, { ridge = 1, iters = 12, use = null } = {}) {
  const n = y.length, w = new Float64Array(d);
  for (let it = 0; it < iters; it++) {
    const H = new Float64Array(d * d), g = new Float64Array(d);
    for (let i = 0; i < n; i++) {
      if (use && !use[i]) continue;
      let e = 0;
      for (let k = 0; k < d; k++) e += w[k] * X[i * d + k];
      const p = 1 / (1 + Math.exp(-e)), v = Math.max(1e-6, p * (1 - p)), r = y[i] - p;
      for (let k = 0; k < d; k++) { const x = X[i * d + k]; if (x === 0) continue; g[k] += x * r; for (let l = 0; l <= k; l++) H[k * d + l] += v * x * X[i * d + l]; }
    }
    for (let k = 0; k < d; k++) { g[k] -= ridge * w[k]; H[k * d + k] += ridge; for (let l = 0; l < k; l++) H[l * d + k] = H[k * d + l]; }
    const step = solveL(cholesky(H, d), d, g);
    let big = 0;
    for (let k = 0; k < d; k++) { w[k] += clamp(step[k], -4, 4); big = Math.max(big, Math.abs(step[k])); }
    if (big < 1e-6) break;
  }
  return w;
}
export const sigmoid = e => 1 / (1 + Math.exp(-e));

// ---------------------------------------------------------------- たくさん見ることへの手当て（箱のばらつきを記録から推定して、真ん中へ寄せる）
// 正規分布の混合を事前分布にした「寄せ」（中心 0、幅 sig[k] の物を何枚か重ねる）。
// prior：数の少ない箱でも暴れないように足しておく見本 { weight: 枚数ぶん, sd: ふだんのばらつき }
export const GRID = [0.002, 0.008, 0.014, 0.02, 0.027, 0.036, 0.05, 0.07, 0.1, 0.15, 0.22];
export function fitMixture(x, se, { grid = GRID, prior = { weight: 12, sd: 0.03 }, iters = 300 } = {}) {
  const K = grid.length, n = x.length;
  // 見本：sd のまわりに、対数で見て幅のある山
  const base = grid.map(s => Math.exp(-0.5 * (Math.log(s / prior.sd) / 0.55) ** 2)), bs = sum(base), a = base.map(b => prior.weight * b / bs);
  let w = base.map(b => b / bs);
  const lik = x.map((v, i) => grid.map(s => { const t = Math.hypot(s, se[i]); return Math.exp(-0.5 * (v / t) ** 2) / t; }));
  for (let it = 0; it < iters; it++) {
    const c = a.slice();
    for (let i = 0; i < n; i++) { let t = 0; for (let k = 0; k < K; k++) t += w[k] * lik[i][k]; if (!(t > 0)) { c[K - 1] += 1; continue; } for (let k = 0; k < K; k++) c[k] += w[k] * lik[i][k] / t; }
    const s = sum(c), nw = c.map(v => v / s);
    let d = 0;
    for (let k = 0; k < K; k++) d = Math.max(d, Math.abs(nw[k] - w[k]));
    w = nw;
    if (d < 1e-6) break;
  }
  return { grid, w, sd: Math.sqrt(sum(grid.map((s, k) => w[k] * s * s))) };
}
// 1枚ぶんの答え：平均・ばらつき・幅・±band の外／内にある見込み
export function posterior(mix, x, se) {
  const parts = [];
  let tot = 0;
  for (let k = 0; k < mix.grid.length; k++) {
    const s = mix.grid[k], t = Math.hypot(s, se), l = mix.w[k] * Math.exp(-0.5 * (x / t) ** 2) / t, r = s * s / (t * t);
    parts.push([l, x * r, s * se / t]);
    tot += l;
  }
  if (!(tot > 0)) { const s = mix.grid.at(-1), r = s * s / (s * s + se * se); parts.length = 0; parts.push([1, x * r, s * se / Math.hypot(s, se)]); tot = 1; }
  for (const p of parts) p[0] /= tot;
  const m = sum(parts.map(p => p[0] * p[1])), v = sum(parts.map(p => p[0] * (p[2] ** 2 + (p[1] - m) ** 2)));
  const cdf = t => sum(parts.map(p => p[0] * Phi((t - p[1]) / p[2])));
  const q = p => { let lo = m - 12 * Math.sqrt(v) - 1e-9, hi = m + 12 * Math.sqrt(v) + 1e-9; for (let i = 0; i < 60; i++) { const c = (lo + hi) / 2; if (cdf(c) < p) lo = c; else hi = c; } return (lo + hi) / 2; };
  // 幅 w を上へ・下へはみ出す量の見込み（直す順を決めるため）
  const above = w => sum(parts.map(([l, c, s]) => l * ((c - w) * Phi((c - w) / s) + s * phi((c - w) / s)))), below = w => sum(parts.map(([l, c, s]) => l * ((-c - w) * Phi((-c - w) / s) + s * phi((-c - w) / s))));
  return { mean: m, sd: Math.sqrt(v), cdf, q, above, below };
}
