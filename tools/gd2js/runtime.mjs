// 変換した GDScript が使う実行時の補助。Godot 4.7 の挙動（エンジンのソース）に合わせてある。
//
// 値の持ち方
//   int      … 素の数（2^53 を超えたら止める）
//   float    … 静的に float と分かる所では素の数。Variant（辞書・配列の中身、型なしの変数）へ入るとき、
//              ちょうど整数の値だけ GFloat に包む（1.0 と 1 を取り違えないため）
//   String   … JS の文字列／bool・null … そのまま
//   Array    … JS の配列。PackedXxxArray は配列の子クラス（種類の区別だけ）
//   Dictionary … 素のオブジェクト。鍵は $k() で文字列にする（整数 5 → "#5"、文字列はほぼそのまま）。
//                整数らしい文字列の鍵を作らないので、入れた順で回る
//   Callable … JS の関数／スクリプトの実体 … GObject の子／スクリプトそのもの … Script
import { createHash } from "node:crypto";

export class GdRuntimeError extends Error {
  constructor(message) { super(message); this.name = "GdRuntimeError"; }
}
export const $fail = (msg) => { throw new GdRuntimeError(msg); };

// 文字列に U+FFFF を超える文字が混ざると、JS の長さ・位置・大小が Godot とずれる。
// 混ざる可能性があるときだけ遅い道を通る（変換した束の中の文字列に無ければ false のまま）。
let astral = false;
export const $setAstral = (v) => { astral = v; };
const chars = (s) => Array.from(s);
const isAstral = (s) => /[\ud800-\udfff]/.test(s);

// ---------------------------------------------------------------- 値の種類

/** Variant に入った「ちょうど整数の float」。中身は変えない。 */
export class GFloat {
  constructor(v) { this.v = v; }
  valueOf() { return this.v; }
}
GFloat.prototype.$nd = 1; // 辞書ではない印（辞書の鍵は $ で始まらない）

const SMALL = [];
for (let i = -64; i <= 1024; i++) SMALL.push(new GFloat(i));
const box = (x) => (x >= -64 && x <= 1024 && !Object.is(x, -0) ? SMALL[x + 64] : new GFloat(x));
/** float → Variant */
export const $F = (x) => (Number.isInteger(x) ? box(x) : x);

export class $Packed extends Array {}
export class PackedInt32Array extends $Packed {}
export class PackedInt64Array extends $Packed {}
export class PackedByteArray extends $Packed {}
export class PackedFloat32Array extends $Packed {}
export class PackedFloat64Array extends $Packed {}
export class PackedStringArray extends $Packed {}
$Packed.prototype.$pk = 0;
PackedByteArray.prototype.$pk = 29;
PackedInt32Array.prototype.$pk = 30;
PackedInt64Array.prototype.$pk = 31;
PackedFloat32Array.prototype.$pk = 32;
PackedFloat64Array.prototype.$pk = 33;
PackedStringArray.prototype.$pk = 34;
for (const c of [$Packed, PackedByteArray, PackedInt32Array, PackedInt64Array, PackedFloat32Array, PackedFloat64Array, PackedStringArray]) {
  // 子クラスの map / filter などが素の配列を作らないように、種類を保つ
  Object.defineProperty(c.prototype, "$pk", { enumerable: false, writable: false, value: c.prototype.$pk });
}

/** スクリプトの実体の土台 */
export class GObject {}
GObject.prototype.$nd = 2;
GObject.prototype.$script = null;

/** スクリプトそのもの（preload / load の答え） */
export class Script {
  constructor(path) { this.$path = path; this.$cls = null; this.$consts = {}; this.$methods = new Set(); this.$statics = new Set(); this.$floats = new Set(); this.$base = null; }
}
Script.prototype.$nd = 3;

/** Godot では値（入れるたびに写す）なので、中身は書き替えられないようにしておく（色.r = 0.5 は JS のエラーで止まる） */
export class Color {
  constructor(r, g, b, a) { this.r = Math.fround(r); this.g = Math.fround(g); this.b = Math.fround(b); this.a = Math.fround(a); Object.freeze(this); }
}
Color.prototype.$nd = 4;

class Native {}
Native.prototype.$nd = 5;

export const $isDict = (v) => typeof v === "object" && v !== null && v.$nd === undefined && !Array.isArray(v);
export const $isArr = (v) => Array.isArray(v) && v.$pk === undefined;
export const $isInt = (v) => Number.isInteger(v);
export const $isFloat = (v) => (typeof v === "number" ? !Number.isInteger(v) : v instanceof GFloat);
export const $isStr = (v) => typeof v === "string";
export const $isCallable = (v) => typeof v === "function";
export const $isScript = (v) => v instanceof Script;
export const $isInst = (v, script) => v instanceof GObject && v instanceof script.$cls;

/** Variant::Type の番号 */
export function $typeof(v) {
  switch (typeof v) {
    case "boolean": return 1;
    case "number": return Number.isInteger(v) ? 2 : 3;
    case "string": return 4;
    case "function": return 25;
    case "object":
      if (v === null) return 0;
      if (Array.isArray(v)) return v.$pk ?? 28;
      if (v.$nd === undefined) return 27;
      if (v.$nd === 1) return 3;
      if (v.$nd === 4) return 20;
      return 24;
  }
  return $fail("値がない（undefined）。存在しない鍵か変数を読んでいる");
}
const TYPE_NAME = { 0: "Nil", 1: "bool", 2: "int", 3: "float", 4: "String", 20: "Color", 24: "Object", 25: "Callable", 27: "Dictionary", 28: "Array",
  29: "PackedByteArray", 30: "PackedInt32Array", 31: "PackedInt64Array", 32: "PackedFloat32Array", 33: "PackedFloat64Array", 34: "PackedStringArray" };
const tname = (v) => (v === undefined ? "undefined" : TYPE_NAME[$typeof(v)]);

// ---------------------------------------------------------------- 数の変換

/** float → int（0 へ向けて切り捨て） */
export const $f2i = (x) => { const i = x | 0; return i === x ? i : $f2i2(x); };
function $f2i2(x) {
  if (!(x > -9007199254740992 && x < 9007199254740992)) $fail(`整数にできない（または大きすぎる）数 ${x}`);
  return Math.trunc(x) + 0;
}

export const $int = (v) => { const i = v | 0; return i === v ? i : $int2(v); };
function $int2(v) {
  switch (typeof v) {
    case "number": return Number.isSafeInteger(v) ? v : $f2i2(v);
    case "boolean": return v ? 1 : 0;
    case "string": return $toInt(v);
    case "object": if (v instanceof GFloat) return $f2i2(v.v);
  }
  return $fail(`int() にできない値（${tname(v)}）`);
}

/** 型つきの int の変数・引数へ入れるとき（文字列は受けない） */
export const $toI = (v) => { const i = v | 0; return i === v ? i : $toI2(v); };
function $toI2(v) {
  if (typeof v === "string" || v === null || v === undefined) $fail(`int の所へ ${tname(v)} を入れている`);
  return $int2(v);
}

export const $flt = (v) => (typeof v === "number" ? v : $flt2(v));
function $flt2(v) {
  if (typeof v === "object" && v instanceof GFloat) return v.v;
  if (typeof v === "boolean") return v ? 1 : 0;
  if (typeof v === "string") return $toFloat(v);
  return $fail(`float() にできない値（${tname(v)}）`);
}
export const $toF = (v) => (typeof v === "number" ? v : $toF2(v));
function $toF2(v) {
  if (typeof v === "object" && v instanceof GFloat) return v.v;
  if (typeof v === "boolean") return v ? 1 : 0;
  return $fail(`float の所へ ${tname(v)} を入れている`);
}

/** bool(x)。bool / int / float だけを受ける */
export const $bool = (v) => (typeof v === "boolean" ? v : $bool2(v));
function $bool2(v) {
  if (typeof v === "number") return v !== 0;
  if (typeof v === "object" && v instanceof GFloat) return v.v !== 0;
  return $fail(`bool() にできない値（${tname(v)}）`);
}

/** 条件に置いた値の真偽（空の配列・辞書・文字列は偽） */
export const $t = (v) => (typeof v === "boolean" ? v : $t2(v));
function $t2(v) {
  switch (typeof v) {
    case "number": return v !== 0;
    case "string": return v !== "";
    case "function": return true;
    case "object":
      if (v === null) return false;
      if (Array.isArray(v)) return v.length !== 0;
      if (v.$nd === undefined) return !$dempty(v);
      if (v.$nd === 1) return v.v !== 0;
      return v.$nd === 4 ? $fail("Color を条件に使っている") : true;
  }
  return $fail("条件の値がない（undefined）");
}

export const $S = (v) => (typeof v === "string" ? v : $fail(`String() にできない値（${tname(v)}）`));

export function $toInt(s) { // String.to_int
  let v = 0n;
  let neg = false;
  const dot = s.indexOf(".");
  const n = dot >= 0 ? dot : s.length;
  for (let i = 0; i < n; i++) {
    const c = s.charCodeAt(i);
    if (c >= 48 && c <= 57) v = v * 10n + BigInt(c - 48); else if (c === 45 && v === 0n) neg = !neg;
  }
  const r = Number(neg ? -v : v);
  return Number.isSafeInteger(r) ? r + 0 : $fail(`大きすぎる整数の文字列 ${s}`);
}
const P10 = [10, 1e2, 1e4, 1e8, 1e16, 1e32, 1e64, 1e128, 1e256];
const isDigit = (c) => c >= 48 && c <= 57;
/**
 * String.to_float。.gd に書いた小数もこれで読む（字句解析が使う）。
 * エンジンの built_in_strtod と同じ手順：先頭 18 桁を整数2つに読み、10 の累乗を掛ける（割る）。桁の多い数は、正しく丸めた値と末尾が違うことがある。
 */
export function $toFloat(s) {
  let i = 0;
  while (s[i] === " " || s[i] === "\t" || s[i] === "\n") i++;
  const neg = s[i] === "-";
  if (neg || s[i] === "+") i++;
  const start = i;
  let point = -1;
  let size = 0;
  for (;; size++, i++) {
    const c = s.charCodeAt(i);
    if (isDigit(c)) continue;
    if (c !== 46 || point >= 0) break;
    point = size;
  }
  if (point < 0) point = size; else size--;
  if (size === 0) return neg ? -0 : 0;
  const n = Math.min(size, 18);
  const digits = s.slice(start, i).replace(".", "").slice(0, n);
  const value = 1e9 * (n > 9 ? Number(digits.slice(0, n - 9)) : 0) + Number(digits.slice(Math.max(0, n - 9)));
  let exp = 0;
  if (s[i] === "e" || s[i] === "E") {
    i++;
    const down = s[i] === "-";
    if (down || s[i] === "+") i++;
    if (!isDigit(s.charCodeAt(i))) return neg ? -value : value; // e のあとに数がない：小数点の位置も見ずに返す（エンジンのまま）
    for (; isDigit(s.charCodeAt(i)); i++) exp = Math.min(exp * 10 + s.charCodeAt(i) - 48, 99999);
    if (down) exp = -exp;
  }
  exp += point - n;
  let scale = 1;
  for (let e = Math.min(Math.abs(exp), 511), k = 0; e !== 0; e >>= 1, k++) if (e & 1) scale *= P10[k];
  const r = exp < 0 ? value / scale : value * scale;
  return neg ? -r : r;
}

// ---------------------------------------------------------------- 整数の計算

/** 積・和が 2^53 を超えたら止める（Godot は 64bit で回り込むので、黙って進めると食い違う） */
export const $imul = (a, b) => { const r = a * b; const i = r | 0; return i === r ? i : $big(r); };
export const $big = (r) => (Number.isSafeInteger(r) ? r : $fail(`整数が 2^53 を超えた（${r}）。64bit の回り込みは、& で下位を取る形だけ変換できる`));
export const $idiv = (a, b) => {
  if (b === 0) $fail("0 での割り算");
  const r = a / b;
  const i = r | 0;
  return r < 2147483648 && r > -2147483649 ? i : Math.trunc(r);
};
export const $imod = (a, b) => {
  if (b === 0) $fail("0 での剰余");
  const r = a % b;
  return r === 0 ? 0 : r;
};
export const $ipow = (a, b) => {
  if (b < 0) return a === 1 ? 1 : a === -1 ? (b % 2 === 0 ? 1 : -1) : 0;
  return $big(a ** b);
};
const i32 = (a) => (a | 0) === a;
const bigOp = (a, b, f) => {
  const r = Number(BigInt.asIntN(64, f(BigInt(a), BigInt(b))));
  return $big(r);
};
export const $and = (a, b) => (i32(a) && i32(b) ? a & b : bigOp(a, b, (x, y) => x & y));
export const $or = (a, b) => (i32(a) && i32(b) ? a | b : bigOp(a, b, (x, y) => x | y));
export const $xor = (a, b) => (i32(a) && i32(b) ? a ^ b : bigOp(a, b, (x, y) => x ^ y));
export const $not = (a) => -a - 1;
export const $shl = (a, n) => {
  if (n < 0) $fail("負の数だけずらしている（<<）");
  const r = a * 2 ** n;
  return i32(r) ? r | 0 : $big(r);
};
export const $shr = (a, n) => {
  if (n < 0) $fail("負の数だけずらしている（>>）");
  return i32(a) ? a >> (n > 31 ? 31 : n) : Math.floor(a / 2 ** n);
};

// ---------------------------------------------------------------- 組み込みの数学（math_funcs.h と同じ式）

export const $maxi = (a, b) => (a > b ? a : b);
export const $mini = (a, b) => (a < b ? a : b);
export const $clamp = (x, lo, hi) => (x < lo ? lo : x > hi ? hi : x);
export const $snapf = (x, s) => (s !== 0 ? Math.floor(x / s + 0.5) * s : x);
export const $snap = (x, s) => (s !== 0 ? Math.floor(x / s + 0.5) * s : x);
export const $round = (x) => (x < 0 ? -Math.round(-x) : Math.round(x));
export const $roundi = (x) => $f2i($round(x));
export const $floori = (x) => $f2i(Math.floor(x));
export const $ceili = (x) => $f2i(Math.ceil(x));
export const $signi = (x) => (x > 0 ? 1 : x < 0 ? -1 : 0);
export const $posmod = (a, b) => { const r = $imod(a, b); return (r < 0 && b > 0) || (r > 0 && b < 0) ? r + b : r; };
export const $fposmod = (x, y) => { let v = x % y; if ((v < 0 && y > 0) || (v > 0 && y < 0)) v += y; return v + 0; };
export const $wrapi = (v, lo, hi) => { const r = hi - lo; return r === 0 ? lo : lo + ((((v - lo) % r) + r) % r); };
export const $isEqualApprox = (a, b) => {
  if (a === b) return true;
  let tol = 0.00001 * Math.abs(a);
  if (tol < 0.00001) tol = 0.00001;
  return Math.abs(a - b) < tol;
};
export const $isZeroApprox = (a) => Math.abs(a) < 0.00001;

const F64 = new Float64Array(1);
const U32 = new Uint32Array(F64.buffer);

// ---- 末尾の桁まで合わせる exp・log・tanh
// Godot は OS の数学ライブラリを使い、その答えはほぼ必ず「正しく丸めた値」（このPCでは 99.8%）。V8 の Math.tanh は2割で末尾の桁がずれる。
// そこで、倍の精度（double 2つの和）で計算してから1回だけ丸める。
let mh = 0; // 答えの上の桁
let ml = 0; // 下の桁
const mulErr = (a, b, p) => { // a*b - p（誤差なし）
  const s = 134217729 * a; const ah = s - (s - a); const al = a - ah;
  const t = 134217729 * b; const bh = t - (t - b); const bl = b - bh;
  return ah * bh - p + ah * bl + al * bh + al * bl;
};
const EXPC = [0.5, 0, 0.16666666666666666, 9.25185853854297e-18, 0.041666666666666664, 2.3129646346357427e-18, 0.008333333333333333, 1.1564823173178714e-19, 0.001388888888888889, -5.300543954373577e-20,
  0.0001984126984126984, 1.7209558293420705e-22, 2.48015873015873e-05, 2.1511947866775882e-23, 2.7557319223985893e-06, -1.858393274046472e-22];
/** e^x = 2^k・(1 + mh + ml)。k を返す */
function expm(x) {
  const k = Math.round(x * 1.4426950408889634);
  // r = x - k・ln2（ln2 は3つに分けて持つ）
  const a = x - k * 0.6931471803691238;
  const q = k * 1.9082149292705877e-10;
  const s = a - q;
  const z = s - a;
  let rl = a - (s - z) - (q + z) - mulErr(k, 1.9082149292705877e-10, q) - k * 1.1612227229362532e-26;
  let rh = s + rl;
  rl = (rl - (rh - s)) / 512;
  rh /= 512;
  // e^r - 1 = r + r²(1/2 + r(1/6 + …))
  let h = EXPC[14]; let l = EXPC[15];
  for (let i = 12; i >= 0; i -= 2) {
    const p = h * rh; const e = mulErr(h, rh, p) + h * rl + l * rh;
    const c = EXPC[i]; const t = c + p;
    l = c - t + p + e + EXPC[i + 1];
    h = t + l; l = l - (h - t);
  }
  for (let i = 0; i < 2; i++) { const p = h * rh; const e = mulErr(h, rh, p) + h * rl + l * rh; h = p + e; l = e - (h - p); }
  { const t = rh + h; const e = h - (t - rh) + rl + l; h = t + e; l = e - (h - t); }
  // 512 乗：(1 + m)² - 1 = 2m + m²
  for (let i = 0; i < 9; i++) {
    const p = h * h; const e = mulErr(h, h, p) + 2 * h * l;
    const h2 = 2 * h; const t = h2 + p;
    l = p - (t - h2) + e + 2 * l;
    h = t + l; l = l - (h - t);
  }
  mh = h; ml = l;
  return k;
}
export function $exp(x) {
  if (!(x > -708 && x < 709)) return Math.exp(x);
  const k = expm(x);
  const s = 1 + mh;
  return (s + (mh - (s - 1) + ml)) * 2 ** k;
}
export function $log(x) {
  const y = Math.log(x);
  if (!(x > 1e-290 && x < 1e290) || y === 0) return y;
  const X = x * 2 ** expm(-y);
  const p = X * mh; const e = mulErr(X, mh, p) + X * ml;
  return y + (X - 1 + p + e);
}
export function $tanh(x) {
  const a = Math.abs(x);
  if (!(a < 22)) return x > 0 ? 1 : x < 0 ? -1 : x;
  if (a < 1e-9) return x;
  // u = e^2a として (u - 1) / (u + 1)
  const g = 2 ** expm(2 * a);
  const s = 1 + mh;
  const uh = g * s; const ul = g * (mh - (s - 1) + ml);
  let nh = uh - 1; let nl = uh - nh - 1 + ul;
  let t = nh + nl; nl = nl - (t - nh); nh = t;
  let dh = uh + 1; let dl = uh - dh + 1 + ul;
  t = dh + dl; dl = dl - (t - dh); dh = t;
  const q = nh / dh;
  const p = q * dh;
  const r = q + (nh - p - mulErr(q, dh, p) + nl - q * dl) / dh;
  return x < 0 ? -r : r;
}
/** Godot の公式版は、積と和を別々に丸める（fmadd を使わない）。spec/math.gd で確かめている */
export const $lerpf = (a, b, w) => a + (b - a) * w;

// ---------------------------------------------------------------- 比べる

/** Variant どうしの == */
export const $eq = (a, b) => a === b || ((typeof a === "object" || typeof a !== typeof b) && $eq2(a, b));
function $eq2(a, b) {
  if (a === undefined || b === undefined) $fail("== の片方の値がない（undefined）");
  if (a === null || b === null) return false;
  if (typeof a === "object" && a.$nd === 1) a = a.v;
  if (typeof b === "object" && b.$nd === 1) b = b.v;
  if (typeof a !== typeof b) $fail(`== で比べられない種類（${tname(a)} と ${tname(b)}）`);
  if (typeof a !== "object") return a === b;
  const ta = $typeof(a);
  const tb = $typeof(b);
  if (ta !== tb) $fail(`== で比べられない種類（${tname(a)} と ${tname(b)}）`);
  return $same(a, b);
}

/** Variant::hash_compare。配列・辞書の中身と、has / find / erase の比較（1 と 1.0 は別物） */
export function $same(a, b) {
  if (a === b) return true;
  if (typeof a !== "object" || typeof b !== "object" || a === null || b === null) return false;
  if (Array.isArray(a)) {
    if (!Array.isArray(b) || a.length !== b.length || a.$pk !== b.$pk) return false;
    for (let i = 0; i < a.length; i++) if (a[i] !== b[i] && !$same(a[i], b[i])) return false;
    return true;
  }
  if (Array.isArray(b)) return false;
  if (a.$nd !== undefined || b.$nd !== undefined) {
    if (a.$nd !== b.$nd) return false;
    if (a.$nd === 1) return a.v === b.v;
    if (a.$nd === 4) return a.r === b.r && a.g === b.g && a.b === b.b && a.a === b.a;
    return false;
  }
  let n = 0;
  for (const k in a) {
    const y = b[k];
    if (y === undefined || (a[k] !== y && !$same(a[k], y))) return false;
    n++;
  }
  for (const _ in b) n--;
  return n === 0;
}

/** Variant の値と、型の決まった数の == */
export const $eqn = (v, n) => v === n || (typeof v === "object" && v !== null && v.$nd === 1 && v.v === n);
/** Variant の値を数として読む（数でなければ止まる） */
export const $N = (v) => (typeof v === "number" ? v : $N2(v));
function $N2(v) { return typeof v === "object" && v !== null && v.$nd === 1 ? v.v : $fail(`数の計算に ${tname(v)} を使っている`); }
const num = (v) => (typeof v === "number" ? v : typeof v === "object" && v !== null && v.$nd === 1 ? v.v : NaN);
const strLess = (a, b) => {
  if (!astral || (!isAstral(a) && !isAstral(b))) return a < b;
  const x = chars(a); const y = chars(b);
  for (let i = 0; i < x.length && i < y.length; i++) {
    const p = x[i].codePointAt(0); const q = y[i].codePointAt(0);
    if (p !== q) return p < q;
  }
  return x.length < y.length;
};
/** Variant の <。比べられない組は undefined */
function less(a, b) {
  if (typeof a === "number" && typeof b === "number") return a < b;
  if (typeof a === "string" && typeof b === "string") return strLess(a, b);
  if (Array.isArray(a) && Array.isArray(b) && a.$pk === undefined && b.$pk === undefined) {
    const n = Math.min(a.length, b.length);
    for (let i = 0; i < n; i++) { if (less(a[i], b[i])) return true; if (less(b[i], a[i])) return false; }
    return a.length < b.length;
  }
  if (typeof a === "boolean" && typeof b === "boolean") return a < b;
  const x = num(a); const y = num(b);
  if ((typeof a === "number" || a?.$nd === 1) && (typeof b === "number" || b?.$nd === 1)) return x < y;
  return undefined;
}
const cmp = (a, b, op) => { const r = less(a, b); return r === undefined ? $fail(`${op} で比べられない種類（${tname(a)} と ${tname(b)}）`) : r; };
const nn = (a, b) => typeof a === "number" && typeof b === "number";
export const $lt = (a, b) => (nn(a, b) ? a < b : cmp(a, b, "<"));
export const $gt = (a, b) => (nn(a, b) ? a > b : cmp(b, a, ">"));
export const $le = (a, b) => (nn(a, b) ? a <= b : !cmp(b, a, "<="));
export const $ge = (a, b) => (nn(a, b) ? a >= b : !cmp(a, b, ">="));

// ---------------------------------------------------------------- Variant の計算

const isF = (v) => (typeof v === "number" ? !Number.isInteger(v) : v !== null && typeof v === "object" && v.$nd === 1);
const isN = (v) => typeof v === "number" || (typeof v === "object" && v !== null && v.$nd === 1);
const bad = (op, a, b) => $fail(`「${op}」が使えない種類（${tname(a)} と ${tname(b)}）`);
/** 数どうしの答えを Variant にする */
const arith = (a, b, r) => (isF(a) || isF(b) ? $F(r) : $big(r) + 0); // + 0：0 * -3 は JS だと -0 になる。int に -0 は無い

export const $add = (a, b) => {
  if (i32(a) && i32(b)) return a + b;
  if (typeof a === "string" && typeof b === "string") return a + b;
  if (isN(a) && isN(b)) return arith(a, b, num(a) + num(b));
  if (Array.isArray(a) && Array.isArray(b) && a.$pk === b.$pk) return a.concat(b);
  return bad("+", a, b);
};
export const $sub = (a, b) => (i32(a) && i32(b) ? a - b : isN(a) && isN(b) ? arith(a, b, num(a) - num(b)) : bad("-", a, b));
export const $mul = (a, b) => (isN(a) && isN(b) ? arith(a, b, num(a) * num(b)) : bad("*", a, b));
export const $div = (a, b) => {
  if (!isN(a) || !isN(b)) return bad("/", a, b);
  return isF(a) || isF(b) ? $F(num(a) / num(b)) : $idiv(a, b);
};
export const $mod = (a, b) => {
  if (typeof a === "string") return $fmt(a, b);
  if (typeof a === "number" && typeof b === "number" && Number.isInteger(a) && Number.isInteger(b)) return $imod(a, b);
  return bad("%", a, b);
};
export const $neg = (a) => (isF(a) ? $F(-num(a)) : typeof a === "number" ? 0 - a : bad("-", a, 0));
export const $pow = (a, b) => (isF(a) || isF(b) ? $F(num(a) ** num(b)) : $ipow(a, b));
const needInt = (v, op) => (Number.isInteger(v) ? v : $fail(`「${op}」が使えない種類（${tname(v)}）`));
export const $vand = (a, b) => $and(needInt(a, "&"), needInt(b, "&"));
export const $vor = (a, b) => $or(needInt(a, "|"), needInt(b, "|"));
export const $vxor = (a, b) => $xor(needInt(a, "^"), needInt(b, "^"));
// Variant どうしのずらしは、負の数だと Godot（開発用の版）が止まる。型の決まった int どうしは負でも動く
const needPos = (v, op) => (needInt(v, op) >= 0 ? v : $fail(`負の数を「${op}」でずらしている`));
export const $vshl = (a, b) => $shl(needPos(a, "<<"), needPos(b, "<<"));
export const $vshr = (a, b) => $shr(needPos(a, ">>"), needPos(b, ">>"));
export const $vnot = (a) => $not(needInt(a, "~"));

/** int か float か分からない値の abs・floor など。int は int のまま、float は float のまま */
const vmath = (name, f, g = (x) => x) => (a) => (isF(a) ? $F(f(num(a))) : typeof a === "number" ? g(a) : $fail(`${name}() に ${tname(a)} を入れている`));
export const $vabs = vmath("abs", Math.abs, Math.abs);
export const $vfloor = vmath("floor", Math.floor);
export const $vceil = vmath("ceil", Math.ceil);
export const $vround = vmath("round", $round);
export const $vsign = vmath("sign", $signi, $signi);
export const $vmax = (...a) => a.reduce((x, y) => (cmp(x, y, "max") ? y : x));
export const $vmin = (...a) => a.reduce((x, y) => (cmp(y, x, "min") ? y : x));
export const $vclamp = (x, lo, hi) => { let v = x; if (cmp(v, lo, "clamp")) v = lo; if (cmp(hi, v, "clamp")) v = hi; return v; };

// ---------------------------------------------------------------- 辞書

const IKEY = [];
for (let i = 0; i < 4096; i++) IKEY.push("#" + i);
const kstr2 = (k) => {
  const c = k.charCodeAt(0);
  if ((c >= 48 && c <= 57) || c === 35 || c === 36 || k === "__proto__") return "$" + k;
  return k;
};
/** 文字列の鍵 → 持ち方の鍵 */
export const $ks = (k) => { const c = k.charCodeAt(0); return c > 57 && c !== 95 ? k : kstr2(k); };
/** 整数の鍵 → 持ち方の鍵 */
export const $ki = (k) => (k >= 0 && k < 4096 ? IKEY[k] : "#" + k);
export const $k = (k) => (typeof k === "string" ? $ks(k) : kother(k));
function kother(k) {
  if (typeof k === "number" && Number.isInteger(k)) return $ki(k);
  return $fail(`辞書の鍵にできない種類（${tname(k)}）。整数と文字列だけ変換できる`);
}
/** 持ち方の鍵 → もとの鍵 */
export const $uk = (s) => {
  const c = s.charCodeAt(0);
  return c === 35 ? Number(s.slice(1)) : c === 36 ? s.slice(1) : s;
};

/** 辞書から取る（無い鍵は止める）。k は持ち方の鍵 */
export const $dk = (d, k) => { const v = d[k]; return v === undefined || typeof v === "function" ? $dk2(d, k, v) : v; };
function $dk2(d, k, v) {
  if (typeof v === "function" && Object.hasOwn(d, k)) return v;
  return $fail(`辞書に無い鍵 ${JSON.stringify($uk(k))}`);
}
/** d.get(k, def)。k は持ち方の鍵 */
export const $dg = (d, k, def) => {
  const v = d[k];
  return v === undefined ? def : typeof v === "function" && !Object.hasOwn(d, k) ? def : v;
};
/** 読み出した値が無ければ def */
export const $or2 = (v, def) => (v === undefined ? def : v);
/** x.has("鍵")：x が配列か辞書か決まらないとき。v は x.鍵 を読んだもの */
export const $hasv = (x, v, raw) => (Array.isArray(x) ? $ahas(x, raw) : v !== undefined);
export const $dhasall = (d, ks) => { for (const k of ks) if (!$dhas(d, $k(k))) return false; return true; };
export const $dhas = (d, k) => { const v = d[k]; return v !== undefined && (typeof v !== "function" || Object.hasOwn(d, k)); };
export const $dempty = (d) => { for (const _ in d) return false; return true; };
/** 大きくなる辞書（static var）が空か。for-in は全部の鍵を並べてから回るので、前に見つけた鍵を1つ h.k に覚えておき、それがまだあるかを先に見る */
export const $dempty1 = (d, h) => {
  for (const k in d) { if (!(k in Object.prototype)) h.k = k; return false; }
  return true;
};
export const $dsize = (d) => { let n = 0; for (const _ in d) n++; return n; };
export const $dkeys = (d) => {
  const ks = Object.keys(d);
  for (let i = 0; i < ks.length; i++) {
    const c = ks[i].charCodeAt(0);
    if (c === 35 || c === 36) ks[i] = $uk(ks[i]);
  }
  return ks;
};
export const $derase = (d, k) => { if (!Object.hasOwn(d, k)) return false; delete d[k]; return true; };
export const $dclear = (d) => { for (const k of Object.keys(d)) delete d[k]; };
export const $dmerge = (d, o, over) => { for (const k of Object.keys(o)) if (over || !Object.hasOwn(d, k)) d[k] = o[k]; };
export const $dmerged = (d, o, over) => { const r = { ...d }; $dmerge(r, o, over); return r; };
export const $dgetadd = (d, k, def) => { if (Object.hasOwn(d, k)) return d[k]; d[k] = def; return def; };
/** 鍵が書いた時点で決まらない辞書の直書き。[鍵, 値, 鍵, 値, …] */
export const $dict = (...kv) => { const d = {}; for (let i = 0; i < kv.length; i += 2) d[$k(kv[i])] = kv[i + 1]; return d; };

// ---------------------------------------------------------------- 配列

export const $at = (a, i) => { const v = a[i]; return v === undefined ? $at2(a, i) : v; };
function $at2(a, i) {
  if (i < 0) i += a.length;
  const v = a[i];
  return v === undefined ? $fail(`配列の外を読んでいる（位置 ${i}、長さ ${a.length}）`) : v;
}
export const $aset = (a, i, v) => {
  if (i < 0) i += a.length;
  if (i < 0 || i >= a.length) $fail(`配列の外へ書いている（位置 ${i}、長さ ${a.length}）`);
  a[i] = v;
};
export const $afind = (a, v, from = 0) => {
  if (from < 0) return -1;
  if (typeof v !== "object" || v === null) {
    for (let i = from; i < a.length; i++) if (a[i] === v) return i;
    return -1;
  }
  for (let i = from; i < a.length; i++) if ($same(a[i], v)) return i;
  return -1;
};
export const $ahas = (a, v) => {
  if (typeof v !== "object" || v === null) {
    for (let i = 0; i < a.length; i++) if (a[i] === v) return true;
    return false;
  }
  return $afind(a, v, 0) !== -1;
};
export const $arfind = (a, v, from = -1) => {
  if (a.length === 0) return -1;
  if (from < 0) from += a.length;
  if (from < 0 || from >= a.length) from = a.length - 1;
  for (let i = from; i >= 0; i--) if ($same(a[i], v)) return i;
  return -1;
};
export const $acount = (a, v) => { let n = 0; for (let i = 0; i < a.length; i++) if ($same(a[i], v)) n++; return n; };
export const $aremove = (a, i) => {
  if (i < 0) i += a.length;
  if (i < 0 || i >= a.length) $fail(`配列の外を消している（位置 ${i}、長さ ${a.length}）`);
  for (let j = i + 1; j < a.length; j++) a[j - 1] = a[j];
  a.length--;
};
export const $aerase = (a, v) => { const i = $afind(a, v, 0); if (i >= 0) $aremove(a, i); };
export const $apopb = (a) => (a.length === 0 ? null : a.pop());
export const $apopf = (a) => (a.length === 0 ? null : a.shift());
export const $apopat = (a, i) => { if (a.length === 0) return null; if (i < 0) i += a.length; const v = $at(a, i); $aremove(a, i); return v; };
export const $afront = (a) => (a.length === 0 ? $fail("空の配列の front()") : a[0]);
export const $aback = (a) => (a.length === 0 ? $fail("空の配列の back()") : a[a.length - 1]);
export const $ainsert = (a, i, v) => {
  if (i < 0) i += a.length;
  if (i < 0 || i > a.length) $fail(`配列の外へ挿している（位置 ${i}、長さ ${a.length}）`);
  a.splice(i, 0, v);
  return 0;
};
export const $aappend = (a, b) => { if (a === b) b = b.slice(); for (let i = 0; i < b.length; i++) a.push(b[i]); };
export const $afill = (a, v) => { for (let i = 0; i < a.length; i++) a[i] = v; };
export const $aresize = (a, n, zero = null) => {
  if (n < 0) $fail("配列の長さが負");
  if (n < a.length) a.length = n;
  while (a.length < n) a.push(zero);
  return 0;
};
export const $aslice = (a, begin, end = 2147483647, step = 1, deep = false) => {
  const s = a.length;
  const out = a.$pk === undefined ? [] : new a.constructor();
  if (step === 0) $fail("slice の歩幅が 0");
  if (s === 0 || (begin < -s && step < 0) || (begin >= s && step > 0)) return out;
  let b = $clamp(begin, -s, s - 1);
  if (b < 0) b += s;
  let e = $clamp(end, -s - 1, s);
  if (e < 0) e += s;
  if ((step > 0 && b > e) || (step < 0 && b < e)) $fail("slice の範囲が逆向き");
  const n = $idiv(e - b, step) + ((e - b) % step !== 0 ? 1 : 0);
  for (let i = 0, j = b; i < n; i++, j += step) out.push(deep ? $dup(a[j], true) : a[j]);
  return out;
};
export const $afilter = (a, f) => { const r = []; for (let i = 0; i < a.length; i++) { const x = a[i]; if ($t(f(x))) r.push(x); } return r; };
export const $amap = (a, f) => { const r = []; for (let i = 0; i < a.length; i++) r.push(f(a[i])); return r; };
export const $aany = (a, f) => { for (let i = 0; i < a.length; i++) if ($t(f(a[i]))) return true; return false; };
export const $aall = (a, f) => { for (let i = 0; i < a.length; i++) if (!$t(f(a[i]))) return false; return true; };
export const $afindc = (a, f, from = 0) => { if (from < 0) return -1; for (let i = from; i < a.length; i++) if ($t(f(a[i]))) return i; return -1; };
export const $areduce = (a, f, acc = null) => {
  let i = 0;
  if (acc === null && a.length > 0) { acc = a[0]; i = 1; }
  for (; i < a.length; i++) acc = f(acc, a[i]);
  return acc;
};
export const $amax = (a) => { if (a.length === 0) return null; let m = 0; for (let i = 1; i < a.length; i++) { const l = less(a[m], a[i]); if (l === undefined) return null; if (l) m = i; } return a[m]; };
export const $amin = (a) => { if (a.length === 0) return null; let m = 0; for (let i = 1; i < a.length; i++) { const l = less(a[i], a[m]); if (l === undefined) return null; if (l) m = i; } return a[m]; };
export const $range = (a, b, s) => {
  const r = [];
  if (s === 0) $fail("range の歩幅が 0");
  if (s > 0) for (let i = a; i < b; i += s) r.push(i);
  else for (let i = a; i > b; i += s) r.push(i);
  return r;
};
/** Array(x)：Packed の配列は写す。ふつうの配列は同じもの */
export const $toArr = (v) => (Array.isArray(v) ? (v.$pk === undefined ? v : Array.from(v)) : $fail(`Array にできない値（${tname(v)}）`));
export const $toPacked = (cls, v) => {
  if (!Array.isArray(v)) $fail(`${cls.name} にできない値（${tname(v)}）`);
  if (v.constructor === cls) return v;
  const r = new cls();
  for (const x of v) r.push(cls === PackedStringArray ? $S(x) : cls === PackedInt32Array ? $int(x) | 0 : cls === PackedFloat64Array ? $flt(x) : $int(x));
  return r;
};

// ---- 並べ替え（core/templates/sort_array.h の SortArray。安定ではないので、同じ手順で書く）

const badCompare = () => { throw new GdRuntimeError("並べ替えの比較関数が矛盾している（Godot は bad comparison function と出す）"); };

function pushHeap(a, first, hole, top, value, lessThan) {
  let parent = Math.trunc((hole - 1) / 2);
  while (hole > top && lessThan(a[first + parent], value)) {
    a[first + hole] = a[first + parent];
    hole = parent;
    parent = Math.trunc((hole - 1) / 2);
  }
  a[first + hole] = value;
}
function adjustHeap(a, first, hole, len, value, lessThan) {
  const top = hole;
  let second = 2 * hole + 2;
  while (second < len) {
    if (lessThan(a[first + second], a[first + (second - 1)])) second--;
    a[first + hole] = a[first + second];
    hole = second;
    second = 2 * (second + 1);
  }
  if (second === len) {
    a[first + hole] = a[first + (second - 1)];
    hole = second - 1;
  }
  pushHeap(a, first, hole, top, value, lessThan);
}
function heapSort(a, first, last, lessThan) { // partial_sort(first, last, last)
  const len = last - first;
  if (len >= 2) {
    for (let parent = Math.trunc((len - 2) / 2); ; parent--) {
      adjustHeap(a, first, parent, len, a[first + parent], lessThan);
      if (parent === 0) break;
    }
  }
  let end = last;
  while (end - first > 1) {
    const value = a[end - 1];
    a[end - 1] = a[first];
    adjustHeap(a, first, 0, end - 1 - first, value, lessThan);
    end--;
  }
}
function medianOf3(a, ia, ib, ic, lessThan) {
  const x = a[ia]; const y = a[ib]; const z = a[ic];
  if (lessThan(x, y)) {
    if (lessThan(y, z)) return ib;
    return lessThan(x, z) ? ic : ia;
  }
  if (lessThan(x, z)) return ia;
  return lessThan(y, z) ? ic : ib;
}
function partitioner(a, first, last, pivot, lessThan) {
  const lo = first;
  const hi = last;
  let loc = pivot; // 軸の要素が今いる位置（Godot は番地で追う）
  for (;;) {
    while (first !== pivot && lessThan(a[first], a[loc])) {
      if (first === hi - 1) badCompare();
      first++;
    }
    last--;
    while (last !== pivot && lessThan(a[loc], a[last])) {
      if (last === lo) badCompare();
      last--;
    }
    if (first >= last) return first;
    if (loc === first) loc = last; else if (loc === last) loc = first;
    const t = a[first]; a[first] = a[last]; a[last] = t;
    first++;
  }
}
function introsort(a, first, last, depth, lessThan) {
  while (last - first > 16) {
    if (depth === 0) { heapSort(a, first, last, lessThan); return; }
    depth--;
    const cut = partitioner(a, first, last, medianOf3(a, first, first + Math.trunc((last - first) / 2), last - 1, lessThan), lessThan);
    introsort(a, cut, last, depth, lessThan);
    last = cut;
  }
}
function unguarded(a, last, value, lessThan) {
  let next = last - 1;
  while (lessThan(value, a[next])) {
    if (next === 0) badCompare();
    a[last] = a[next];
    last = next;
    next--;
  }
  a[last] = value;
}
function insertion(a, first, last, lessThan) {
  for (let i = first + 1; i < last; i++) {
    const v = a[i];
    if (lessThan(v, a[first])) {
      for (let j = i; j > first; j--) a[j] = a[j - 1];
      a[first] = v;
    } else unguarded(a, i, v, lessThan);
  }
}
export function $sortWith(a, lessThan) {
  const n = a.length;
  if (n < 2) return;
  if (n > 16) {
    let k = 0;
    for (let m = n; m !== 1; m >>= 1) k++;
    introsort(a, 0, n, k * 2, lessThan);
    insertion(a, 0, 16, lessThan);
    for (let i = 16; i < n; i++) unguarded(a, i, a[i], lessThan);
  } else insertion(a, 0, n, lessThan);
}
const lessV = (a, b) => less(a, b) === true;
const lessN = (a, b) => a < b;
export const $asort = (a) => {
  for (let i = 0; i < a.length; i++) if (typeof a[i] !== "number") { $sortWith(a, lessV); return; }
  $sortWith(a, lessN);
};
export const $asortc = (a, f) => $sortWith(a, (x, y) => $t(f(x, y)));
export const $areverse = (a) => { a.reverse(); };
export const $bsearch = (a, v, before = true) => {
  let lo = 0; let hi = a.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (before) { if (lessV(a[mid], v)) lo = mid + 1; else hi = mid; } else if (lessV(v, a[mid])) hi = mid; else lo = mid + 1;
  }
  return lo;
};
export const $bsearchc = (a, v, f, before = true) => {
  let lo = 0; let hi = a.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (before) { if ($t(f(a[mid], v))) lo = mid + 1; else hi = mid; } else if ($t(f(v, a[mid]))) hi = mid; else lo = mid + 1;
  }
  return lo;
};

// ---------------------------------------------------------------- 写す

/** いまの深さ。$deep と $hash は、変換のときに深さごとの写しへ分かれ（convert.mjs の LEVELS）、そのときこの名前が数に置き換わる */
const LEVEL = 0;
/** duplicate(true)。卓の複製はボットがいちばん多く呼ぶ */
export function $deep(v) {
  if (Array.isArray(v)) {
    const r = v.slice();
    if (v.$pk !== undefined) return r;
    for (let i = 0; i < r.length; i++) { const e = r[i]; if (typeof e === "object" && e !== null) r[i] = $deep(e); }
    return r;
  }
  if (v.$nd !== undefined) return v;
  if (LEVEL === 2) { // 卓の「チーム」と「席」の段。鍵を erase した辞書が多く、V8 ではその { ...v } が遅いので、1つずつ写す
    const r = {};
    for (const k in v) { const e = v[k]; r[k] = typeof e === "object" && e !== null ? $deep(e) : e; }
    return r;
  }
  const r = { ...v };
  for (const k in r) { const e = r[k]; if (typeof e === "object" && e !== null) r[k] = $deep(e); }
  return r;
}
export const $dup = (v, deep) => {
  if (typeof v !== "object" || v === null) return $fail(`duplicate() が無い種類（${tname(v)}）`);
  if (deep) return $deep(v);
  return Array.isArray(v) ? v.slice() : v.$nd === undefined ? { ...v } : $fail("duplicate() が無い種類");
};

// ---------------------------------------------------------------- 種類が書いた時点で決まらない呼び出し

/** match の配列・辞書の形：種類と数 */
export const $marr = (x, n, rest) => Array.isArray(x) && x.$pk === undefined && (rest ? x.length >= n : x.length === n);
export const $mdict = (x, n, rest) => $isDict(x) && (rest ? $dsize(x) >= n : $dsize(x) === n);
export const $size = (x) => (Array.isArray(x) ? x.length : $isDict(x) ? $dsize(x) : $fail(`size() が無い種類（${tname(x)}）`));
export const $empty = (x) => (Array.isArray(x) ? x.length === 0 : typeof x === "string" ? x === "" : $isDict(x) ? $dempty(x) : $fail(`is_empty() が無い種類（${tname(x)}）`));
export const $has = (x, k) => (Array.isArray(x) ? $ahas(x, k) : $isDict(x) ? $dhas(x, $k(k)) : $fail(`has() が無い種類（${tname(x)}）`));
export const $erase = (x, k) => { if (Array.isArray(x)) $aerase(x, k); else if ($isDict(x)) return $derase(x, $k(k)); else $fail(`erase() が無い種類（${tname(x)}）`); return null; };
export const $clear = (x) => { if (Array.isArray(x)) x.length = 0; else if ($isDict(x)) $dclear(x); else $fail(`clear() が無い種類（${tname(x)}）`); };
export const $get = (x, k, def = null) => ($isDict(x) ? $dg(x, $k(k), def) : x instanceof GObject || x instanceof Script ? $oget(x, k) : $fail(`get() が無い種類（${tname(x)}）`));
export const $in = (k, x) => {
  if (Array.isArray(x)) return $ahas(x, k);
  if (typeof x === "string") return typeof k === "string" ? $shas(x, k) : $fail("in の左が文字列でない");
  if ($isDict(x)) return $dhas(x, $k(k));
  return $fail(`in の右に置けない種類（${tname(x)}）`);
};
export const $idx = (x, i) => {
  if (Array.isArray(x)) return $at(x, Number.isInteger(i) ? i : $int(i));
  if (typeof x === "string") return $sat(x, i);
  if ($isDict(x)) return $dk(x, $k(i));
  if (x instanceof GObject || x instanceof Script) return $oget(x, i);
  return $fail(`[ ] で読めない種類（${tname(x)}）`);
};
export const $idxi = (x, i) => (Array.isArray(x) ? $at(x, i) : $idx(x, i));
export const $iset = (x, i, v) => {
  if (Array.isArray(x)) $aset(x, Number.isInteger(i) ? i : $int(i), v);
  else if ($isDict(x)) x[$k(i)] = v;
  else $fail(`[ ] で書けない種類（${tname(x)}）`);
};
/** for で回せる並びにする。配列はそのもの（途中で伸びたら続きも回る） */
export const $iter = (x) => {
  if (Array.isArray(x)) return x;
  if ($isDict(x)) return $dkeys(x);
  if (typeof x === "string") return chars(x);
  if (typeof x === "number" && Number.isInteger(x)) return $range(0, x, 1);
  return $fail(`for で回せない種類（${tname(x)}）`);
};
export const $find = (x, v, from = 0) => (Array.isArray(x) ? $afind(x, v, from) : typeof x === "string" ? $sfind(x, v, from) : $fail(`find() が無い種類（${tname(x)}）`));
export const $rfindv = (x, v, from = -1) => (Array.isArray(x) ? $arfind(x, v, from) : typeof x === "string" ? $srfind(x, v, from) : $fail(`rfind() が無い種類（${tname(x)}）`));
export const $count = (x, v) => (Array.isArray(x) ? $acount(x, v) : typeof x === "string" ? $scount(x, v) : $fail(`count() が無い種類（${tname(x)}）`));
export const $reverse = (x) => { if (Array.isArray(x)) { x.reverse(); return null; } return typeof x === "string" ? $sreverse(x) : $fail(`reverse() が無い種類（${tname(x)}）`); };
export const $insert = (x, i, v) => (Array.isArray(x) ? $ainsert(x, i, v) : typeof x === "string" ? $sinsert(x, i, v) : $fail(`insert() が無い種類（${tname(x)}）`));
export const $hashv = (x) => (Array.isArray(x) && x.$pk === undefined) || $isDict(x) || typeof x === "string" ? $hash(x) >>> 0 : $fail(`hash() が無い種類（${tname(x)}）`);

const needArr = (x, m) => (Array.isArray(x) ? x : $fail(`${m}() が無い種類（${tname(x)}）`));
const needDict = (x, m) => ($isDict(x) ? x : $fail(`${m}() が無い種類（${tname(x)}）`));
const needStr = (x, m) => (typeof x === "string" ? x : $fail(`${m}() が無い種類（${tname(x)}）`));
export const $nA = needArr;
export const $nD = needDict;
export const $nS = needStr;
export const $nC = (x, m) => (typeof x === "function" ? x : $fail(`${m}() が無い種類（${tname(x)}）`));

// ---------------------------------------------------------------- スクリプトと実体

export const $oget = (o, name) => {
  const v = o[$ks(name)];
  if (typeof v === "function" && o.$script?.$methods.has(name)) $fail(`get("${name}") で関数を取り出す書き方は対応していない`);
  if (v === undefined) return null;
  return o.$nd === 2 && typeof v === "number" && o.$script.$floats.has(name) ? $F(v) : v;
};
export const $hasMethod = (o, name) => {
  if (o instanceof GObject) { for (let c = o.$script; c; c = c.$base) if (c.$methods.has(name)) return true; return false; }
  if (o instanceof Script) { for (let c = o; c; c = c.$base) if (c.$statics.has(name)) return true; return false; }
  return $fail(`has_method() が無い種類（${tname(o)}）`);
};
/** 変換した束が、スクリプトごとに1回呼ぶ。定数・static を、名前で引けるようにする */
export const $script = (S, cls, base, consts, fns, names, floats = [], vars = {}) => {
  S.$cls = cls;
  S.$base = base;
  S.$consts = consts;
  S.$methods = new Set(names);
  S.$statics = new Set(Object.keys(fns));
  S.$floats = new Set([...floats, ...(base === null ? [] : base.$floats)]);
  if (base !== null) Object.setPrototypeOf(S, base);
  Object.defineProperty(cls.prototype, "$script", { value: S });
  for (const o of [S, cls.prototype]) {
    for (const k in consts) Object.defineProperty(o, k, { value: consts[k] });
    for (const k in fns) Object.defineProperty(o, k, { value: fns[k] });
    for (const k in vars) Object.defineProperty(o, k, vars[k]);
  }
  $register(S.$path, S);
};
export const $vtable = (S, fns) => { for (const k in fns) for (const o of [S, S.$cls.prototype]) Object.defineProperty(o, k, { value: fns[k] }); };
export const $init = (o, args) => { o._init(...args); return o; };
export const $as = (v, s) => (v instanceof GObject && v instanceof s.$cls ? v : null);
/** 実体かスクリプトか（素の値・配列・辞書でない） */
export const $isO = (x) => typeof x === "object" && x !== null && x.$nd > 1;
/** 型つき float のメンバー変数を、種類の決まらない土台から読む・書く */
export const $gmf = (x, name) => { const v = x[name]; return x.$nd === 2 ? $F(v) : v; };
export const $setm = (x, name, v, kind) => { x[name] = x.$nd === 2 ? (kind === "int" ? $toI(v) : kind === "float" ? $toF(v) : $bool(v)) : v; };
export const $bind = (f, ...b) => (...a) => f(...a, ...b);
export const $step = (s) => (s === 0 ? $fail("range の歩幅が 0") : s);
export const $new = (s, args) => {
  if (!(s instanceof Script)) $fail(`new() が無い種類（${tname(s)}）`);
  const o = new s.$cls();
  if (o._init !== undefined) o._init(...args); else if (args.length) $fail("_init が無いのに new に引数がある");
  return o;
};
/** x.call(...)：Callable なら呼ぶ。実体・スクリプトなら最初の引数の名前の関数を呼ぶ */
export const $call = (f, ...args) => {
  if (typeof f === "function") return f(...args);
  if (f instanceof GObject || f instanceof Script) return $callm(f, args[0], args.slice(1));
  return $fail(`call() が無い種類（${tname(f)}）`);
};
export const $callm = (o, name, args) => {
  const m = o[$ks(name) + "$v"];
  if (typeof m !== "function") $fail(`無い関数 ${name}() を呼んでいる`);
  return m.apply(o, args);
};
export const $constMap = (s) => (s instanceof Script ? s.$consts : $fail("get_script_constant_map() はスクリプトだけ"));

const registry = new Map();
export const $register = (path, script) => { registry.set(path, script); };
export const $load = (path) => registry.get(path) ?? $fail(`load("${path}") は変換した束に入っていない（変換の入口に足す）`);

// ---------------------------------------------------------------- 文字列

export const $slen = (s) => (astral && isAstral(s) ? chars(s).length : s.length);
export const $sat = (s, i) => {
  const c = astral && isAstral(s) ? chars(s) : s;
  if (i < 0) i += c.length;
  return i >= 0 && i < c.length ? c[i] : $fail(`文字列の外を読んでいる（位置 ${i}）`);
};
export const $ssub = (s, from, n = -1) => {
  if (astral && isAstral(s)) {
    const c = chars(s);
    if (n === -1) n = c.length - from;
    return from < 0 || from >= c.length || n <= 0 ? "" : c.slice(from, from + n).join("");
  }
  if (n === -1) n = s.length - from;
  return from < 0 || from >= s.length || n <= 0 ? "" : s.slice(from, from + n);
};
export const $sfind = (s, t, from = 0) => {
  if (astral && (isAstral(s) || isAstral(t))) {
    const c = chars(s); const d = chars(t);
    if (from < 0) from = c.length - d.length + from + 1;
    if (from < 0 || d.length === 0) return -1;
    outer: for (let i = from; i <= c.length - d.length; i++) { for (let j = 0; j < d.length; j++) if (c[i + j] !== d[j]) continue outer; return i; }
    return -1;
  }
  if (from < 0) from = s.length - t.length + from + 1;
  return from < 0 || t === "" ? -1 : s.indexOf(t, from);
};
export const $srfind = (s, t, from = -1) => {
  if (astral && (isAstral(s) || isAstral(t))) $fail("rfind は U+FFFF を超える文字に対応していない");
  if (from < 0) from = s.length - t.length + from + 1;
  return from < 0 || from > s.length - t.length || t === "" ? -1 : s.lastIndexOf(t, from);
};
/** in と contains。空の文字列は「入っていない」（Godot の find("") は -1） */
export const $shas = (s, t) => t !== "" && s.includes(t);
export const $scount = (s, t) => { if (t === "") return 0; let n = 0; let i = 0; while ((i = s.indexOf(t, i)) !== -1) { n++; i += t.length; } return n; };
export const $ssplit = (s, sep = "", allowEmpty = true, max = 0) => {
  const r = new PackedStringArray();
  if (s === "") { if (allowEmpty) r.push(""); return r; }
  const step = sep.length;
  let from = 0;
  for (;;) {
    let end = sep === "" ? from + (s.codePointAt(from) > 0xffff ? 2 : 1) : s.indexOf(sep, from);
    if (end < 0) end = s.length;
    if (allowEmpty || end > from) {
      if (max > 0 && max === r.length) { r.push(s.slice(from)); break; }
      r.push(s.slice(from, end));
    }
    if (end === s.length) break;
    from = end + step;
  }
  return r;
};
export const $sjoin = (sep, arr) => { for (const x of needArr(arr, "join")) if (typeof x !== "string") $fail("join の中身が文字列でない"); return arr.join(sep); };
// 区切りが無ければ、番号が 0 以上なら文字列そのまま。番号が外れなら空（Godot と同じ）
export const $sslice = (s, d, i) => (i < 0 || s === "" ? "" : d === "" || !s.includes(d) ? s : (s.split(d)[i] ?? ""));
export const $strimp = (s, p) => (p !== "" && s.startsWith(p) ? s.slice(p.length) : s);
export const $strims = (s, p) => (p !== "" && s.endsWith(p) ? s.slice(0, s.length - p.length) : s);
export const $sstrip = (s, left = true, right = true) => {
  let b = 0; let e = s.length;
  if (left) while (b < s.length && s.charCodeAt(b) <= 32) b++;
  if (right) while (e > 0 && s.charCodeAt(e - 1) <= 32) e--;
  return b === 0 && e === s.length ? s : e <= b ? "" : s.slice(b, e);
};
export const $srstrip = (s, set) => { const c = chars(s); const k = new Set(chars(set)); let e = c.length; while (e > 0 && k.has(c[e - 1])) e--; return c.slice(0, e).join(""); };
export const $slstrip = (s, set) => { const c = chars(s); const k = new Set(chars(set)); let b = 0; while (b < c.length && k.has(c[b])) b++; return c.slice(b).join(""); };
export const $srepeat = (s, n) => (n < 0 ? $fail("repeat の回数が負") : s.repeat(n));
export const $sreverse = (s) => chars(s).reverse().join("");
export const $sinsert = (s, i, t) => { if (t === "" || i < 0) return s; const c = chars(s); if (i > c.length) i = c.length; return c.slice(0, i).join("") + t + c.slice(i).join(""); };
export const $sleft = (s, n) => { const c = chars(s); if (n < 0) n += c.length; return n <= 0 ? "" : c.slice(0, n).join(""); };
export const $sright = (s, n) => { const c = chars(s); if (n < 0) n += c.length; return n <= 0 ? "" : n >= c.length ? s : c.slice(c.length - n).join(""); };
export const $slpad = (s, n, c = " ") => { const p = n - $slen(s); return p > 0 ? c.repeat(p) + s : s; };
export const $srpad = (s, n, c = " ") => { const p = n - $slen(s); return p > 0 ? s + c.repeat(p) : s; };
export const $spadz = (s, digits) => {
  let end = s.indexOf(".");
  if (end === -1) end = s.length;
  if (end === 0) return s;
  let b = 0;
  while (b < end && !(s[b] >= "0" && s[b] <= "9")) b++;
  const z = digits - (end - b);
  return z <= 0 ? s : s.slice(0, b) + "0".repeat(z) + s.slice(b);
};
// Godot は1文字ずつ替える（ß のように2文字になる物は替えない）。JS は並び全体を見るので、ASCII だけの文字列のほかは1文字ずつ替える
const oneByOne = (s, f, what) => {
  let r = "";
  for (const c of s) { const u = f(c); if (u.length > 1 && chars(u).length > 1) $fail(`${what} は「${c}」に対応していない`); r += u; }
  return r;
};
const ASCII = /^[\x00-\x7f]*$/;
export const $supper = (s) => (ASCII.test(s) ? s.toUpperCase() : oneByOne(s, (c) => c.toUpperCase(), "to_upper"));
export const $slower = (s) => (ASCII.test(s) ? s.toLowerCase() : oneByOne(s, (c) => c.toLowerCase(), "to_lower"));
export const $sreplace = (s, a, b) => (a === "" ? s : s.split(a).join(b));
export const $sisint = (s) => /^[+-]?[0-9]+$/.test(s);
export const $sisfloat = (s) => /^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]*)?$/.test(s); // 「1e」も通る（エンジンのまま）
export const $md5 = (s) => createHash("md5").update(s, "utf8").digest("hex");
export const $chr = (n) => String.fromCodePoint(n);
export const $ord = (s) => ($slen(s) === 1 ? s.codePointAt(0) : $fail("ord は1文字だけ"));

// ---- 数の書き方

/** C の "%.<d>f"（ちょうど半分は偶数へ）。JS の toFixed は半分を大きい方へ丸めるので直す */
function cfixed(x, d) {
  if (Math.abs(x) >= 1e21) return BigInt(x).toString() + (d > 0 ? "." + "0".repeat(d) : "");
  const s = x.toFixed(d);
  const full = x.toFixed(100);
  const dot = full.indexOf(".");
  const rest = full.slice(dot + 1 + d);
  if (rest[0] !== "5" || /[1-9]/.test(rest.slice(1))) return s;
  // ちょうど半分：切り捨てた方と切り上げた方のうち、末尾が偶数の方
  const cut = d === 0 ? full.slice(0, dot) : full.slice(0, dot + 1 + d);
  return (cut.charCodeAt(cut.length - 1) - 48) % 2 === 0 ? cut : s === cut ? bump(cut) : s;
}
function bump(s) { // 末尾を1つ大きく（s は小数の文字列）
  const neg = s[0] === "-";
  const c = (neg ? s.slice(1) : s).split("");
  let i = c.length - 1;
  for (; i >= 0; i--) {
    if (c[i] === ".") continue;
    if (c[i] === "9") { c[i] = "0"; continue; }
    c[i] = String.fromCharCode(c[i].charCodeAt(0) + 1);
    break;
  }
  return (neg ? "-" : "") + (i < 0 ? "1" : "") + c.join("");
}
/** String::num */
export function $num(x, decimals = -1) {
  if (Number.isNaN(x)) return "nan";
  if (!Number.isFinite(x)) return x < 0 ? "-inf" : "inf";
  if (decimals < 0) {
    decimals = 14;
    const a = Math.abs(x);
    if (a > 10) decimals -= Math.floor(Math.log10(a));
  }
  if (decimals > 32) decimals = 32;
  let s = decimals < 0 ? cfixed(x, 6) : cfixed(x, decimals);
  if (Object.is(x, -0)) s = "-" + s;
  if (s.includes(".")) {
    s = s.replace(/0+$/, "");
    if (s.endsWith(".")) s += "0";
  }
  return s;
}
/** String::num_real */
function numReal(x) {
  if (!Number.isFinite(x)) return $num(x, 0);
  if (Number.isInteger(x)) return (Math.abs(x) < 1e21 ? (x + 0).toString() : BigInt(x).toString()) + ".0";
  let d = 14;
  const a = Math.abs(x);
  if (a > 10) d -= Math.floor(Math.log10(a));
  return $num(x, d);
}

const cEscape = (s) => s.replace(/[\\\x07\b\f\n\r\t\v'"]/g, (c) => ({ "\\": "\\\\", "\x07": "\\a", "\b": "\\b", "\f": "\\f", "\n": "\\n", "\r": "\\r", "\t": "\\t", "\v": "\\v", "'": "\\'", '"': '\\"' })[c]);
/** Variant::stringify */
export function $str1(v) {
  switch (typeof v) {
    case "string": return v;
    case "number": return Number.isInteger(v) ? (v + 0).toString() : numReal(v);
    case "boolean": return v ? "true" : "false";
    case "object":
      if (v === null) return "<null>";
      if (Array.isArray(v)) {
        const f = v.$pk === 32 || v.$pk === 33;
        return "[" + Array.from(v, (x) => (f ? numReal(x) : clean(x))).join(", ") + "]";
      }
      if (v.$nd === 1) return numReal(v.v);
      if (v.$nd === undefined) return "{ " + Object.keys(v).map((k) => clean($uk(k)) + ": " + clean(v[k])).join(", ") + " }";
      if (v.$nd === 4) return `(${[v.r, v.g, v.b, v.a].map((x) => $num(x, 4)).join(", ")})`;
      return $fail("実体を文字列にしようとしている（番号が毎回変わるので変換しない）");
    case "function": return $fail("関数を文字列にしようとしている");
  }
  return $fail("文字列にする値がない（undefined）");
}
/** %d に入れる値 */
export const $fmtd = (v) => (isN(v) ? $int(v) : $fail(`%d に ${tname(v)} を入れている`));
const clean = (v) => (typeof v === "string" ? '"' + cEscape(v) + '"' : $str1(v));
export const $str = (...a) => { let s = ""; for (const x of a) s += $str1(x); return s; };

/** 書式の %（String::sprintf）。よくある %s と %d だけの書式は、切り分けたものを覚えておく */
const fmtCache = new Map();
export function $fmt(f, v) {
  const vals = Array.isArray(v) && v.$pk === undefined ? v : [v];
  let p = fmtCache.get(f);
  if (p === undefined) {
    p = null;
    if (/^(?:[^%]|%s|%d|%%)*$/s.test(f)) {
      p = [[], []]; // 文の切れ端、差し込みの種類
      let cur = "";
      for (let i = 0; i < f.length; i++) {
        if (f[i] !== "%") { cur += f[i]; continue; }
        i++;
        if (f[i] === "%") cur += "%"; else { p[0].push(cur); p[1].push(f[i]); cur = ""; }
      }
      p[0].push(cur);
    }
    fmtCache.set(f, p);
  }
  if (p === null || p[1].length !== vals.length) return sprintf(f, vals);
  let s = p[0][0];
  for (let i = 0; i < vals.length; i++) {
    const x = vals[i];
    s += (p[1][i] === "s" ? $str1(x) : isN(x) ? $int(x) : sprintf(f, vals)) + p[0][i + 1];
  }
  return s;
}
function sprintf(f, vals) {
  const e = (m) => $fail(`書式「${f}」：${m}`);
  let out = "";
  let inf = false;
  let vi = 0; let sel = -1; let minc = 0; let mind = 0; let ind = false; let zeros = false; let left = false; let sign = false; let uns = false;
  const used = vals.map(() => false);
  const pad = (s, n, c) => (left ? $srpad(s, n, c) : $slpad(s, n, c));
  for (const c of chars(f)) {
    if (!inf) {
      if (c === "%") { inf = true; minc = 0; mind = 6; zeros = false; left = false; sign = false; ind = false; sel = -1; } else out += c;
      continue;
    }
    const at = sel >= 0 ? sel : vi;
    const need = () => { if (at >= vals.length) e("引数が足りない"); used[at] = true; if (sel === -1) vi++; return vals[at]; };
    switch (c) {
      case "%": out += c; inf = false; break;
      case "d": case "o": case "x": case "X": {
        const v = need();
        if (!isN(v)) e("数が要る");
        const n = $int(v);
        const base = c === "d" ? 10 : c === "o" ? 8 : 16;
        let s = Math.abs(n).toString(base);
        if (uns && n < 0) { let u = BigInt.asUintN(64, BigInt(n)); if (base === 16 && n >= -2147483648) u &= 0xffffffffn; s = u.toString(base); }
        if (c === "X") s = s.toUpperCase();
        const len = s.length;
        const neg = n < 0 && !uns;
        s = pad(s, neg || sign ? minc - 1 : minc, zeros ? "0" : " ");
        if (sign || neg) { const g = neg ? "-" : "+"; const p = left || zeros ? 0 : s.length - len; s = s.slice(0, p) + g + s.slice(p); }
        out += s; inf = false; break;
      }
      case "f": {
        const v = need();
        if (!isN(v)) e("数が要る");
        const x = num(v);
        const neg = x < 0 || Object.is(x, -0);
        const fin = Number.isFinite(x);
        let s = $num(Math.abs(x), mind);
        if (fin) s = padDec(s, mind);
        const len = s.length;
        s = pad(s, neg || sign ? minc - 1 : minc, zeros && fin ? "0" : " ");
        if (sign || neg) { const g = neg ? "-" : "+"; const p = left || zeros ? 0 : s.length - len; s = s.slice(0, p) + g + s.slice(p); }
        out += s; inf = false; break;
      }
      case "s": out += pad($str1(need()), minc, " "); inf = false; break;
      case "c": {
        const v = need();
        const s = isN(v) ? $chr($int(v)) : typeof v === "string" && $slen(v) === 1 ? v : e("%c には1文字か数が要る");
        out += pad(s, minc, " "); inf = false; break;
      }
      case "-": left = true; break;
      case "+": sign = true; break;
      case "u": uns = true; break;
      case ".": if (ind) e("小数点が2つある"); ind = true; mind = 0; break;
      case "$": if (minc > 0) sel = minc - 1; minc = 0; zeros = false; break;
      case "*": { const v = need(); if (!isN(v)) e("* には数が要る"); if (ind) mind = $int(v); else minc = $int(v); break; }
      default:
        if (c >= "0" && c <= "9") {
          const n = c.charCodeAt(0) - 48;
          if (ind) mind = mind * 10 + n;
          else if (n === 0 && minc === 0) { if (!left) zeros = true; } else minc = minc * 10 + n;
          break;
        }
        e(`「%${c}」は対応していない`);
    }
  }
  if (inf) e("途中で終わっている");
  if (used.includes(false)) e("使われない引数がある");
  return out;
}
function padDec(s, d) {
  let c = s.indexOf(".");
  if (c === -1) { if (d <= 0) return s; s += "."; c = s.length - 1; } else if (d <= 0) return s.slice(0, c);
  return s.length - (c + 1) > d ? s.slice(0, c + d + 1) : s + "0".repeat(d - s.length + (c + 1));
}

// ---------------------------------------------------------------- 指紋（hashfuncs.h）

const SEED = 0x7f07c65;
const mm = (x, h) => { // hash_murmur3_one_32
  x = Math.imul(x, 0xcc9e2d51);
  x = (x << 15) | (x >>> 17);
  x = Math.imul(x, 0x1b873593);
  h ^= x;
  h = (h << 13) | (h >>> 19);
  return (Math.imul(h, 5) + 0xe6546b64) | 0;
};
const fmix = (h) => {
  h ^= h >>> 16;
  h = Math.imul(h, 0x85ebca6b);
  h ^= h >>> 13;
  h = Math.imul(h, 0xc2b2ae35);
  return h ^ (h >>> 16);
};
const HARR = mm(28, SEED);
const HDIC = mm(27, SEED);
/** hash_one_uint64（64bit の計算を上下 32bit に分けて行う） */
function hashInt2(n) {
  let hi = Math.floor(n / 4294967296) | 0;
  let lo = n | 0;
  // v = ~v + (v << 18)
  let ah = (hi << 18) | (lo >>> 14);
  let al = lo << 18;
  let s = (~lo >>> 0) + (al >>> 0);
  hi = (~hi + ah + (s > 4294967295 ? 1 : 0)) | 0;
  lo = s | 0;
  // v ^= v >> 31
  let bl = (lo >>> 31) | (hi << 1);
  let bh = hi >>> 31;
  lo ^= bl; hi ^= bh;
  // v *= 21
  const l0 = (lo & 0xffff) * 21;
  const l1 = (lo >>> 16) * 21 + (l0 >>> 16);
  hi = (Math.imul(hi, 21) + (l1 >>> 16)) | 0;
  lo = ((l1 << 16) | (l0 & 0xffff)) | 0;
  // v ^= v >> 11
  bl = (lo >>> 11) | (hi << 21);
  bh = hi >>> 11;
  lo ^= bl; hi ^= bh;
  // v += v << 6
  ah = (hi << 6) | (lo >>> 26);
  al = lo << 6;
  s = (lo >>> 0) + (al >>> 0);
  hi = (hi + ah + (s > 4294967295 ? 1 : 0)) | 0;
  lo = s | 0;
  // v ^= v >> 22 の下位 32bit
  return lo ^ ((lo >>> 22) | (hi << 10));
}
const HINT = new Int32Array(4096);
for (let i = 0; i < 4096; i++) HINT[i] = hashInt2(i);
const hashInt = (n) => (n >= 0 && n < 4096 ? HINT[n] : hashInt2(n));
const hashStr = (s) => {
  let h = 5381;
  if (astral) { for (const c of s) h = (Math.imul(h, 33) + c.codePointAt(0)) | 0; return h; }
  for (let i = 0; i < s.length; i++) h = (Math.imul(h, 33) + s.charCodeAt(i)) | 0;
  return h;
};
const hashDouble = (x, seed = SEED) => {
  F64[0] = x === 0 ? 0 : x;
  return mm(U32[1], mm(U32[0], seed));
};
/** Variant::recursive_hash。符号つき 32bit で返す（GDScript へ渡すときは >>> 0） */
export function $hash(v) {
  switch (typeof v) {
    case "number": return Number.isInteger(v) ? hashInt(v) : hashDouble(v);
    case "string": return hashStr(v);
    case "boolean": return v ? 1 : 0;
    case "object": {
      if (v === null) return 0;
      if (Array.isArray(v)) {
        if (v.$pk !== undefined) return hashPacked(v);
        let h = HARR;
        for (let i = 0; i < v.length; i++) h = mm($hash(v[i]), h);
        return fmix(h);
      }
      if (v.$nd === undefined) {
        let h = HDIC;
        for (const k in v) {
          const c = k.charCodeAt(0);
          h = mm(c === 35 || c === 36 ? $hash($uk(k)) : hashStr(k), h);
          h = mm($hash(v[k]), h);
        }
        return fmix(h);
      }
      if (v.$nd === 1) return hashDouble(v.v);
    }
  }
  return $fail(`指紋を作れない種類（${tname(v)}）`);
}
function hashPacked(v) {
  if (v.$pk === 34) {
    if (v.length === 0) return SEED;
    let h = SEED;
    for (const s of v) h = mm(hashStr(s), h);
    return fmix(h);
  }
  if (v.$pk === 30) {
    if (v.length === 0) return mm(0, mm(0, SEED));
    let h = SEED;
    for (const x of v) { // hash_murmur3_buffer（4 バイトずつ）
      h = mm(x, h);
    }
    return fmix(h ^ (v.length * 4));
  }
  return $fail("この種類の Packed 配列の指紋は対応していない");
}

// ---------------------------------------------------------------- エンジンのクラス（使う分だけ）

const jsonEscape = (s) => s.replace(/[\\\b\f\n\r\t\v"]/g, (c) => ({ "\\": "\\\\", "\b": "\\b", "\f": "\\f", "\n": "\\n", "\r": "\\r", "\t": "\\t", "\v": "\\v", '"': '\\"' })[c]);
function jsonNum(x, full) {
  if (!Number.isFinite(x)) return x > 0 ? "1e99999" : x < 0 ? "-1e99999" : "null";
  if (x === 0) return "0.0";
  if (full) { const s = String(x); return /[.e]/.test(s) ? s : s + ".0"; }
  return $num(x, Math.max(1, 14 - Math.floor(Math.log10(Math.abs(x)))));
}
/** JSON.stringify（indent・sort_keys・full_precision の順） */
export function $json(v, indent = "", sort = true, full = false, depth = 0) {
  switch (typeof v) {
    case "number": return Number.isInteger(v) ? (v + 0).toString() : jsonNum(v, full);
    case "boolean": return v ? "true" : "false";
    case "string": return '"' + jsonEscape(v) + '"';
    case "object": {
      if (v === null) return "null";
      const nl = indent === "" ? "" : "\n";
      const pad = indent.repeat(depth + 1);
      const end = nl + indent.repeat(depth);
      if (Array.isArray(v)) {
        if (v.length === 0) return "[]";
        const f = v.$pk === 32 || v.$pk === 33;
        return "[" + nl + Array.from(v, (x) => pad + (f ? jsonNum(x, full) : $json(x, indent, sort, full, depth + 1))).join("," + nl) + end + "]";
      }
      if (v.$nd === 1) return jsonNum(v.v, full);
      if (v.$nd === undefined) {
        const ks = Object.keys(v).map((k) => [$uk(k), v[k]]);
        if (ks.length === 0) return "{}";
        if (sort) $sortWith(ks, (a, b) => (typeof a[0] === typeof b[0] ? less(a[0], b[0]) === true : typeof a[0] === "number")); // 種類が違う鍵は、整数が先
        const colon = indent === "" ? ":" : ": ";
        return "{" + nl + ks.map(([k, x]) => pad + '"' + jsonEscape(typeof k === "string" ? k : String(k)) + '"' + colon + $json(x, indent, sort, full, depth + 1)).join("," + nl) + end + "}";
      }
    }
  }
  return $fail(`JSON にできない種類（${tname(v)}）`);
}

export const JSONClass = { stringify: (v, indent = "", sort = true, full = false) => $json(v, indent, sort, full) };
const t0 = performance.now();
export const TimeClass = {
  get_ticks_usec: () => Math.floor((performance.now() - t0) * 1000),
  get_ticks_msec: () => Math.floor(performance.now() - t0),
};

/** Color("d9826a") / Color("#…") / Color(r, g, b[, a]) */
export function $color(...a) {
  if (a.length === 0) return new Color(0, 0, 0, 1);
  if (typeof a[0] === "string") {
    const h = a[0].replace(/^#/, "");
    if (!/^([0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(h)) $fail(`色の名前「${a[0]}」は対応していない（16進だけ）`);
    const w = h.length <= 4 ? [...h].map((c) => parseInt(c + c, 16)) : h.match(/../g).map((c) => parseInt(c, 16));
    return new Color(w[0] / 255, w[1] / 255, w[2] / 255, a.length > 1 ? $flt(a[1]) : w.length > 3 ? w[3] / 255 : 1);
  }
  if (a[0] instanceof Color) return new Color(a[0].r, a[0].g, a[0].b, a.length > 1 ? $flt(a[1]) : a[0].a);
  return new Color($flt(a[0]), $flt(a[1]), $flt(a[2]), a.length > 3 ? $flt(a[3]) : 1);
}

class RegExMatch extends Native {
  constructor(m) { super(); this.m = m; }
  get_string(i = 0) { return this.m[i] ?? ""; }
  get_start() { return [...this.m.input.slice(0, this.m.index)].length; }
  get_end() { return this.get_start() + [...this.m[0]].length; }
}
export class RegExClass extends Native {
  constructor() { super(); this.re = null; }
  static create_from_string(p) { const r = new RegExClass(); r.compile(p); return r; }
  compile(p) {
    if (/\(\?[<#PimsxURJ|&(]|\\[AZzGhHRKQEpPXC]|\[\[:|[*+?}]\+/.test(p.replace(/\(\?<[A-Za-z=!]/g, ""))) $fail(`正規表現「${p}」の書き方は変換できない`);
    this.re = new RegExp(p, "u");
    return 0;
  }
  search(s) { const m = this.re.exec(s); return m === null ? null : new RegExMatch(m); }
  search_all(s) { return [...s.matchAll(new RegExp(this.re.source, "gu"))].map((m) => new RegExMatch(m)); }
}

/** RandomNumberGenerator（PCG32。random_pcg.h と pcg.cpp と同じ）。種を入れるまでは Godot と同じく毎回違う */
const M64 = (1n << 64n) - 1n;
const PCG_INC = ((1442695040888963407n << 1n) | 1n) & M64;
export class RandomNumberGenerator extends Native {
  constructor() { super(); this.st = 0n; this.sd = 0n; this.$seed(BigInt(Math.floor(Math.random() * 2 ** 53))); }
  $seed(s) {
    this.sd = s;
    this.st = 0n;
    this.$next();
    this.st = (this.st + s) & M64;
    this.$next();
  }
  get seed() { return $big(Number(BigInt.asIntN(64, this.sd))); }
  set seed(v) { this.$seed(BigInt.asUintN(64, BigInt($int(v)))); }
  $next() {
    const old = this.st;
    this.st = (old * 6364136223846793005n + PCG_INC) & M64;
    const x = Number((((old >> 18n) ^ old) >> 27n) & 0xffffffffn);
    const rot = Number(old >> 59n);
    return ((x >>> rot) | (x << (-rot & 31))) >>> 0;
  }
  $bounded(b) {
    const th = (4294967296 - b) % b;
    for (;;) { const r = this.$next(); if (r >= th) return r % b; }
  }
  randi() { return this.$next(); }
  randi_range(a, b) {
    a |= 0; b |= 0;
    if (a === b) return a;
    const lo = Math.min(a, b);
    const d = Math.max(a, b) - lo;
    return d === 4294967295 ? this.$next() + lo : this.$bounded(d + 1) + lo;
  }
  randf() { // 単精度で作る
    const e = this.$next();
    if (e === 0) return 0;
    return Math.fround((this.$next() | 0x80000001) >>> 0) * 2 ** (-32 - Math.clz32(e));
  }
  randf_range(a, b) { return Math.fround(Math.fround(this.randf() * Math.fround(Math.fround(b) - Math.fround(a))) + Math.fround(a)); }
}

/** 本編の設定ファイル。計算だけの対戦では、本人の設定に左右されないよう、いつも空に見せる */
export class ConfigFileClass extends Native {
  load() { return 1; } save() { return 0; } has_section() { return false; } get_section_keys() { return []; } get_value(a, b, d = null) { return d; } set_value() {} erase_section() {}
}

export const $print = (...a) => { console.log($str(...a)); };
export const $prints = (...a) => { console.log(a.map($str1).join(" ")); };
export const $printerr = (...a) => { console.error($str(...a)); };

// ---------------------------------------------------------------- 検査つきの変換（--checked）だけが使う

export const $ck = (v, at) => (v === undefined || (typeof v === "number" && Number.isNaN(v)) ? $fail(`${at}: 値がない（無い鍵・変数を読んでいる）`) : v);
export const $ckT = (v, kind, at) => {
  let ok = false;
  switch (kind) {
    case "int": ok = Number.isSafeInteger(v); break;
    case "float": ok = typeof v === "number"; break;
    case "bool": ok = typeof v === "boolean"; break;
    case "String": ok = typeof v === "string"; break;
    case "Array": ok = $isArr(v); break;
    case "Dictionary": ok = $isDict(v); break;
    case "Callable": ok = typeof v === "function"; break;
    case "Packed": ok = Array.isArray(v) && v.$pk !== undefined; break;
    case "Object": ok = v === null || (typeof v === "object" && v.$nd !== undefined && v.$nd !== 1); break;
    case "Variant": ok = v !== undefined && !(typeof v === "number" && Number.isNaN(v)); break;
    default: ok = v !== undefined;
  }
  return ok ? v : $fail(`${at}: ${kind} のはずの値が ${tname(v)}`);
};
export const $ckArr = (v, kind, at) => {
  $ckT(v, "Array", at);
  for (const x of v) $ckT(x, { int: "int", str: "String", bool: "bool", dict: "Dictionary", arr: "Array" }[kind] ?? "Variant", at);
  return v;
};
/** 定数は書き替えられない（GDScript と同じ） */
export const $freeze = (v) => {
  if (typeof v !== "object" || v === null || v.$nd !== undefined || Object.isFrozen(v)) return v;
  if (Array.isArray(v)) v.forEach($freeze); else for (const k in v) $freeze(v[k]);
  return Object.freeze(v);
};
/** 回している間に辞書の鍵が変わっていないか（変わると Godot と順番が違いうる） */
export const $ckKeys = (d, keys, at) => {
  const now = $dkeys(d);
  if (now.length !== keys.length || now.some((k, i) => k !== keys[i])) $fail(`${at}: 辞書を回している間に鍵を変えている`);
};
