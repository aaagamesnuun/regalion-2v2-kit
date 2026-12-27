// 型と、Godot の組み込み（関数・メソッド・クラス）を JS の何に変えるかの表。
// ここに無い名前は変換のときに「対応していない」と止まる。足すときは runtime.mjs の補助と
// spec/（Godot と答え合わせをする .gd）にも1行足す。

export const T = {
  VAR: { k: "var" }, INT: { k: "int" }, FLOAT: { k: "float" }, BOOL: { k: "bool" }, STR: { k: "str" },
  DICT: { k: "dict" }, CALL: { k: "call" }, NULL: { k: "null" }, VOID: { k: "void" }, COLOR: { k: "color" },
  OBJ: { k: "obj" }, // 何のクラスか分からない実体（RefCounted など）
  SCRIPT: { k: "anyscript" }, // どれか分からないスクリプト（Script 型、get_script()）
};
const arrCache = new Map();
/** 配列。e は中身の型（書いていなければ VAR） */
export const ARR = (e = T.VAR) => {
  const key = typeName(e);
  if (!arrCache.has(key)) arrCache.set(key, { k: "arr", e });
  return arrCache.get(key);
};
const packs = { PackedInt32Array: T.INT, PackedInt64Array: T.INT, PackedByteArray: T.INT, PackedStringArray: T.STR };
const packTypes = Object.fromEntries(Object.entries(packs).map(([n, e]) => [n, { k: "pack", n, e }]));
export const PACK = (n) => packTypes[n];
export const SCR = (s) => (s.tScr ??= { k: "script", s });
export const INST = (s) => (s.tInst ??= { k: "inst", s });
const natives = new Map();
export const NAT = (n) => { if (!natives.has(n)) natives.set(n, { k: "native", n }); return natives.get(n); };

export function typeName(t) {
  switch (t.k) {
    case "arr": return t.e.k === "var" ? "Array" : `Array[${typeName(t.e)}]`;
    case "pack": return t.n;
    case "script": return `Script(${t.s.rel})`;
    case "inst": return `Instance(${t.s.rel})`;
    case "native": return t.n;
    default: return { var: "Variant", int: "int", float: "float", bool: "bool", str: "String", dict: "Dictionary", call: "Callable", null: "null", void: "void", color: "Color", obj: "Object", anyscript: "Script" }[t.k];
  }
}
export const same = (a, b) => a === b || (a.k === b.k && a.k !== "arr" && a.k !== "pack" && a.k !== "script" && a.k !== "inst" && a.k !== "native") || typeName(a) === typeName(b);

/** 書いてある型の名前 → 型。無ければ null */
export const TYPE_NAMES = {
  int: T.INT, float: T.FLOAT, bool: T.BOOL, String: T.STR, Array: ARR(), Dictionary: T.DICT, Callable: T.CALL,
  Variant: T.VAR, void: T.VOID, Color: T.COLOR, Object: T.OBJ, RefCounted: T.OBJ, Resource: T.OBJ, Script: T.SCRIPT, GDScript: T.SCRIPT,
  PackedInt32Array: PACK("PackedInt32Array"), PackedInt64Array: PACK("PackedInt64Array"), PackedByteArray: PACK("PackedByteArray"),
  PackedStringArray: PACK("PackedStringArray"), RandomNumberGenerator: NAT("RandomNumberGenerator"), RegEx: NAT("RegEx"), RegExMatch: NAT("RegExMatch"),
  ConfigFile: NAT("ConfigFile"),
};

export const TYPE_CONSTS = {
  TYPE_NIL: 0, TYPE_BOOL: 1, TYPE_INT: 2, TYPE_FLOAT: 3, TYPE_STRING: 4, TYPE_COLOR: 20, TYPE_STRING_NAME: 21, TYPE_OBJECT: 24, TYPE_CALLABLE: 25,
  TYPE_DICTIONARY: 27, TYPE_ARRAY: 28, TYPE_PACKED_BYTE_ARRAY: 29, TYPE_PACKED_INT32_ARRAY: 30, TYPE_PACKED_INT64_ARRAY: 31, TYPE_PACKED_STRING_ARRAY: 34,
  OK: 0, FAILED: 1,
};

const I = T.INT; const F = T.FLOAT; const B = T.BOOL; const S = T.STR; const V = T.VAR; const A = ARR(); const D = T.DICT; const C = T.CALL; const N = T.VOID;

// ---------------------------------------------------------------- 全体で使える関数
// a: 引数の型、min: 最低の数（書かなければ全部）、r: 答えの型、g: 引数の JS を受けて JS を返す
// ul: JS の数学関数が Godot（OS の libm）と末尾1桁ずれうる
export const FUNCS = {
  maxi: { a: [I, I], r: I, g: (x, y) => `$maxi(${x}, ${y})` },
  mini: { a: [I, I], r: I, g: (x, y) => `$mini(${x}, ${y})` },
  maxf: { a: [F, F], r: F, g: (x, y) => `$maxi(${x}, ${y})` },
  minf: { a: [F, F], r: F, g: (x, y) => `$mini(${x}, ${y})` },
  clampi: { a: [I, I, I], r: I, g: (x, y, z) => `$clamp(${x}, ${y}, ${z})` },
  clampf: { a: [F, F, F], r: F, g: (x, y, z) => `$clamp(${x}, ${y}, ${z})` },
  absi: { a: [I], r: I, g: (x) => `Math.abs(${x})` },
  absf: { a: [F], r: F, g: (x) => `Math.abs(${x})` },
  signi: { a: [I], r: I, g: (x) => `$signi(${x})` },
  signf: { a: [F], r: F, g: (x) => `$signi(${x})` },
  floorf: { a: [F], r: F, g: (x) => `Math.floor(${x})` },
  ceilf: { a: [F], r: F, g: (x) => `Math.ceil(${x})` },
  snappedf: { a: [F, F], r: F, g: (x, y) => `$snapf(${x}, ${y})` },
  roundf: { a: [F], r: F, g: (x) => `$round(${x})` },
  floori: { a: [F], r: I, g: (x) => `$floori(${x})` },
  ceili: { a: [F], r: I, g: (x) => `$ceili(${x})` },
  roundi: { a: [F], r: I, g: (x) => `$roundi(${x})` },
  posmod: { a: [I, I], r: I, g: (x, y) => `$posmod(${x}, ${y})` },
  fposmod: { a: [F, F], r: F, g: (x, y) => `$fposmod(${x}, ${y})` },
  fmod: { a: [F, F], r: F, g: (x, y) => `(${x}) % (${y})`, p: 13 },
  wrapi: { a: [I, I, I], r: I, g: (x, y, z) => `$wrapi(${x}, ${y}, ${z})` },
  lerpf: { a: [F, F, F], r: F, g: (x, y, z) => `$lerpf(${x}, ${y}, ${z})` },
  sqrt: { a: [F], r: F, g: (x) => `Math.sqrt(${x})` },
  tanh: { a: [F], r: F, g: (x) => `$tanh(${x})`, ul: true },
  exp: { a: [F], r: F, g: (x) => `$exp(${x})`, ul: true },
  log: { a: [F], r: F, g: (x) => `$log(${x})`, ul: true },
  sin: { a: [F], r: F, g: (x) => `Math.sin(${x})`, ul: true },
  cos: { a: [F], r: F, g: (x) => `Math.cos(${x})`, ul: true },
  tan: { a: [F], r: F, g: (x) => `Math.tan(${x})`, ul: true },
  atan: { a: [F], r: F, g: (x) => `Math.atan(${x})`, ul: true },
  atan2: { a: [F, F], r: F, g: (x, y) => `Math.atan2(${x}, ${y})`, ul: true },
  pow: { a: [F, F], r: F, g: (x, y) => `Math.pow(${x}, ${y})`, ul: true },
  is_equal_approx: { a: [F, F], r: B, g: (x, y) => `$isEqualApprox(${x}, ${y})` },
  is_zero_approx: { a: [F], r: B, g: (x) => `$isZeroApprox(${x})` },
  is_nan: { a: [F], r: B, g: (x) => `Number.isNaN(${x})` },
  is_inf: { a: [F], r: B, g: (x) => `(Math.abs(${x}) === Infinity)` },
  is_finite: { a: [F], r: B, g: (x) => `Number.isFinite(${x})` },
  typeof: { a: [V], r: I, g: (x) => `$typeof(${x})` },
  hash: { a: [V], r: I, g: (x) => `($hash(${x}) >>> 0)` },
  load: { a: [S], r: T.SCRIPT, g: (x) => `$load(${x})` },
  char: { a: [I], r: S, g: (x) => `$chr(${x})` },
  ord: { a: [S], r: I, g: (x) => `$ord(${x})` },
  len: { a: [V], r: I, g: (x) => `$size(${x})` },
};
/** 引数の数が決まらないもの・型で答えが変わるもの（compiler が個別に扱う） */
export const SPECIAL = new Set(["int", "float", "bool", "String", "str", "Array", "Dictionary", "Color", "range", "print", "printerr", "push_error", "push_warning",
  "prints", "max", "min", "abs", "sign", "clamp", "floor", "ceil", "round", "lerp", "PackedInt32Array", "PackedInt64Array", "PackedByteArray", "PackedStringArray", "get_script", "assert"]);
export const REFUSED = {
  randi: "再現できない乱数", randf: "再現できない乱数", randi_range: "再現できない乱数", randf_range: "再現できない乱数", randomize: "再現できない乱数",
  randfn: "再現できない乱数", seed: "再現できない乱数",
};

// ---------------------------------------------------------------- メソッド
// x: 受け手（JS）、残り: 引数。E は「中身の型」。fx: 受け手を書き換える・ほかの関数を呼ぶ
const E = { k: "elem" }; // 配列の中身の型
const SELF = { k: "selftype" }; // 受け手と同じ型

export const ARRAY = {
  size: { a: [], r: I, g: (x) => `${x}.length`, p: 18 },
  is_empty: { a: [], r: B, g: (x) => `${x}.length === 0`, p: 9 },
  append: { a: [E], r: N, g: (x, v) => `${x}.push(${v})`, fx: 1 },
  push_back: { a: [E], r: N, g: (x, v) => `${x}.push(${v})`, fx: 1 },
  push_front: { a: [E], r: N, g: (x, v) => `${x}.unshift(${v})`, fx: 1 },
  insert: { a: [I, E], r: I, g: (x, i, v) => `$ainsert(${x}, ${i}, ${v})`, fx: 1 },
  append_array: { a: [A], r: N, g: (x, b) => `$aappend(${x}, ${b})`, fx: 1 },
  erase: { a: [E], r: N, g: (x, v) => `$aerase(${x}, ${v})`, fx: 1 },
  remove_at: { a: [I], r: N, g: (x, i) => `$aremove(${x}, ${i})`, fx: 1 },
  has: { a: [E], r: B, g: (x, v) => `$ahas(${x}, ${v})` },
  find: { a: [E, I], min: 1, r: I, g: (x, v, f) => `$afind(${x}, ${v}${f === undefined ? "" : `, ${f}`})` },
  rfind: { a: [E, I], min: 1, r: I, g: (x, v, f) => `$arfind(${x}, ${v}${f === undefined ? "" : `, ${f}`})` },
  count: { a: [E], r: I, g: (x, v) => `$acount(${x}, ${v})` },
  clear: { a: [], r: N, g: (x) => `${x}.length = 0`, p: 2, fx: 1 },
  duplicate: { a: [B], min: 0, r: SELF, g: (x, d) => (d === undefined || d === "false" ? `${x}.slice()` : d === "true" ? `$deep(${x})` : `$dup(${x}, ${d})`) },
  sort: { a: [], r: N, g: (x) => `$asort(${x})`, fx: 1 },
  sort_custom: { a: [C], r: N, g: (x, f) => `$asortc(${x}, ${f})`, fx: 1 },
  reverse: { a: [], r: N, g: (x) => `$areverse(${x})`, fx: 1 },
  front: { a: [], r: E, g: (x) => `$afront(${x})` },
  back: { a: [], r: E, g: (x) => `$aback(${x})` },
  pop_back: { a: [], r: V, g: (x) => `$apopb(${x})`, fx: 1 },
  pop_front: { a: [], r: V, g: (x) => `$apopf(${x})`, fx: 1 },
  pop_at: { a: [I], r: V, g: (x, i) => `$apopat(${x}, ${i})`, fx: 1 },
  slice: { a: [I, I, I, B], min: 1, r: SELF, g: (x, ...a) => `$aslice(${[x, ...a.filter((v) => v !== undefined)].join(", ")})` },
  filter: { a: [C], r: A, g: (x, f) => `$afilter(${x}, ${f})`, fx: 1 },
  map: { a: [C], r: A, g: (x, f) => `$amap(${x}, ${f})`, fx: 1 },
  any: { a: [C], r: B, g: (x, f) => `$aany(${x}, ${f})`, fx: 1 },
  all: { a: [C], r: B, g: (x, f) => `$aall(${x}, ${f})`, fx: 1 },
  find_custom: { a: [C, I], min: 1, r: I, g: (x, f, i) => `$afindc(${x}, ${f}${i === undefined ? "" : `, ${i}`})`, fx: 1 },
  reduce: { a: [C, V], min: 1, r: V, g: (x, f, i) => `$areduce(${x}, ${f}${i === undefined ? "" : `, ${i}`})`, fx: 1 },
  max: { a: [], r: V, g: (x) => `$amax(${x})` },
  min: { a: [], r: V, g: (x) => `$amin(${x})` },
  fill: { a: [E], r: N, g: (x, v) => `$afill(${x}, ${v})`, fx: 1 },
  resize: { a: [I], r: I, g: (x, n) => `$aresize(${x}, ${n}, $ZERO$)`, fx: 1 },
  bsearch: { a: [E, B], min: 1, r: I, g: (x, v, b) => `$bsearch(${x}, ${v}${b === undefined ? "" : `, ${b}`})` },
  bsearch_custom: { a: [E, C, B], min: 2, r: I, g: (x, v, f, b) => `$bsearchc(${x}, ${v}, ${f}${b === undefined ? "" : `, ${b}`})`, fx: 1 },
  hash: { a: [], r: I, g: (x) => `($hash(${x}) >>> 0)` },
};
const packedBad = ["filter", "map", "any", "all", "find_custom", "reduce", "max", "min", "pop_back", "pop_front", "pop_at", "front", "back", "sort_custom"];
export const PACKED = Object.fromEntries(Object.entries(ARRAY).filter(([k]) => !packedBad.includes(k)));

export const DICTM = {
  size: { a: [], r: I, g: (x) => `$dsize(${x})` },
  is_empty: { a: [], r: B, g: (x) => `$dempty(${x})` },
  clear: { a: [], r: N, g: (x) => `$dclear(${x})`, fx: 1 },
  keys: { a: [], r: A, g: (x) => `$dkeys(${x})` },
  values: { a: [], r: A, g: (x) => `Object.values(${x})` },
  duplicate: { a: [B], min: 0, r: SELF, g: (x, d) => (d === undefined || d === "false" ? `{ ...${x} }` : d === "true" ? `$deep(${x})` : `$dup(${x}, ${d})`) },
  merge: { a: [D, B], min: 1, r: N, g: (x, o, w) => `$dmerge(${x}, ${o}, ${w ?? "false"})`, fx: 1 },
  merged: { a: [D, B], min: 1, r: D, g: (x, o, w) => `$dmerged(${x}, ${o}, ${w ?? "false"})` },
  hash: { a: [], r: I, g: (x) => `($hash(${x}) >>> 0)` },
  // has / get / erase / get_or_add / has_all は鍵の形で書き方が変わるので compiler が作る
};

const opt = (v) => (v === undefined ? "" : `, ${v}`);
export const STRING = {
  length: { a: [], r: I, g: (x) => `$slen(${x})` },
  is_empty: { a: [], r: B, g: (x) => `${x} === ""`, p: 9 },
  begins_with: { a: [S], r: B, g: (x, s) => `${x}.startsWith(${s})` },
  ends_with: { a: [S], r: B, g: (x, s) => `${x}.endsWith(${s})` },
  contains: { a: [S], r: B, g: (x, s) => `$shas(${x}, ${s})` },
  find: { a: [S, I], min: 1, r: I, g: (x, s, f) => `$sfind(${x}, ${s}${opt(f)})` },
  rfind: { a: [S, I], min: 1, r: I, g: (x, s, f) => `$srfind(${x}, ${s}${opt(f)})` },
  count: { a: [S], r: I, g: (x, s) => `$scount(${x}, ${s})` },
  substr: { a: [I, I], min: 1, r: S, g: (x, f, n) => `$ssub(${x}, ${f}${opt(n)})` },
  left: { a: [I], r: S, g: (x, n) => `$sleft(${x}, ${n})` },
  right: { a: [I], r: S, g: (x, n) => `$sright(${x}, ${n})` },
  split: { a: [S, B, I], min: 0, r: PACK("PackedStringArray"), g: (x, s, e, m) => `$ssplit(${x}${opt(s)}${opt(e)}${opt(m)})` },
  get_slice: { a: [S, I], r: S, g: (x, d, i) => `$sslice(${x}, ${d}, ${i})` },
  join: { a: [A], r: S, g: (x, l) => `$sjoin(${x}, ${l})` },
  replace: { a: [S, S], r: S, g: (x, a, b) => `$sreplace(${x}, ${a}, ${b})` },
  trim_prefix: { a: [S], r: S, g: (x, s) => `$strimp(${x}, ${s})` },
  trim_suffix: { a: [S], r: S, g: (x, s) => `$strims(${x}, ${s})` },
  strip_edges: { a: [B, B], min: 0, r: S, g: (x, l, r) => `$sstrip(${x}${opt(l)}${opt(r)})` },
  rstrip: { a: [S], r: S, g: (x, s) => `$srstrip(${x}, ${s})` },
  lstrip: { a: [S], r: S, g: (x, s) => `$slstrip(${x}, ${s})` },
  repeat: { a: [I], r: S, g: (x, n) => `$srepeat(${x}, ${n})` },
  reverse: { a: [], r: S, g: (x) => `$sreverse(${x})` },
  insert: { a: [I, S], r: S, g: (x, i, s) => `$sinsert(${x}, ${i}, ${s})` },
  lpad: { a: [I, S], min: 1, r: S, g: (x, n, c) => `$slpad(${x}, ${n}${opt(c)})` },
  rpad: { a: [I, S], min: 1, r: S, g: (x, n, c) => `$srpad(${x}, ${n}${opt(c)})` },
  pad_zeros: { a: [I], r: S, g: (x, n) => `$spadz(${x}, ${n})` },
  to_int: { a: [], r: I, g: (x) => `$toInt(${x})` },
  to_float: { a: [], r: F, g: (x) => `$toFloat(${x})` },
  to_upper: { a: [], r: S, g: (x) => `$supper(${x})` },
  to_lower: { a: [], r: S, g: (x) => `$slower(${x})` },
  is_valid_int: { a: [], r: B, g: (x) => `$sisint(${x})` },
  is_valid_float: { a: [], r: B, g: (x) => `$sisfloat(${x})` },
  md5_text: { a: [], r: S, g: (x) => `$md5(${x})` },
  hash: { a: [], r: I, g: (x) => `($hash(${x}) >>> 0)` },
};

/** 受け手の種類が書いた時点で分からないとき。t: 受け手がそれしかないと分かる型（中身の確認だけして、その型の書き方を使う） */
export const DYN = {
  size: { a: [], r: I, g: (x) => `$size(${x})` },
  is_empty: { a: [], r: B, g: (x) => `$empty(${x})` },
  has: { a: [V], r: B, g: (x, k) => `$has(${x}, ${k})` },
  get: { a: [V, V], min: 1, r: V, g: (x, k, d) => `$get(${x}, ${k}${opt(d)})` },
  erase: { a: [V], r: V, g: (x, k) => `$erase(${x}, ${k})`, fx: 1 },
  clear: { a: [], r: N, g: (x) => `$clear(${x})`, fx: 1 },
  duplicate: { a: [B], min: 0, r: V, g: (x, d) => `$dup(${x}, ${d ?? "false"})` },
  find: { a: [V, I], min: 1, r: I, g: (x, v, f) => `$find(${x}, ${v}${opt(f)})` },
  rfind: { a: [V, I], min: 1, r: I, g: (x, v, f) => `$rfindv(${x}, ${v}${opt(f)})` },
  count: { a: [V], r: I, g: (x, v) => `$count(${x}, ${v})` },
  reverse: { a: [], r: V, g: (x) => `$reverse(${x})`, fx: 1 },
  insert: { a: [I, V], r: V, g: (x, i, v) => `$insert(${x}, ${i}, ${v})`, fx: 1 },
  hash: { a: [], r: I, g: (x) => `$hashv(${x})` },
  new: { a: null, r: V, g: (x, ...a) => `$new(${x}, [${a.join(", ")}])`, fx: 1 },
  call: { a: null, r: V, g: (x, ...a) => `$call(${[x, ...a].join(", ")})`, fx: 1 },
  callv: { a: [A], r: V, g: (x, l) => `$nC(${x}, "callv")(...${l})`, fx: 1 },
  bind: { a: null, r: C, g: (x, ...a) => `$bind(${[`$nC(${x}, "bind")`, ...a].join(", ")})` },
  is_valid: { a: [], r: B, g: (x) => `($nC(${x}, "is_valid") !== null)` },
  has_method: { a: [S], r: B, g: (x, n) => `$hasMethod(${x}, ${n})` },
  get_script_constant_map: { a: [], r: D, g: (x) => `$constMap(${x})` },
};
for (const [names, table, need] of [
  [["append", "push_back", "push_front", "append_array", "remove_at", "sort", "sort_custom", "front", "back", "pop_back", "pop_front", "pop_at", "slice", "filter", "map", "any", "all",
    "find_custom", "reduce", "max", "min", "fill", "resize", "bsearch", "bsearch_custom"], ARRAY, "$nA"],
  [["keys", "values", "merge", "merged"], DICTM, "$nD"],
  [["length", "begins_with", "ends_with", "contains", "substr", "left", "right", "split", "get_slice", "join", "replace", "trim_prefix", "trim_suffix", "strip_edges", "rstrip", "lstrip", "repeat", "lpad", "rpad",
    "pad_zeros", "to_int", "to_float", "to_upper", "to_lower", "is_valid_int", "is_valid_float", "md5_text"], STRING, "$nS"],
]) {
  for (const n of names) {
    const m = table[n];
    DYN[n] = { ...m, a: m.a.map((t) => (t === E ? V : t)), r: m.r === E ? V : m.r === SELF ? A : m.r, g: (x, ...a) => m.g(`${need}(${x}, "${n}")`, ...a) };
  }
}

/** エンジンのクラスの静的な関数と、その実体のメソッド */
export const CLASSES = {
  Time: { js: "TimeClass", statics: { get_ticks_usec: { a: [], r: I }, get_ticks_msec: { a: [], r: I } } },
  JSON: { js: "JSONClass", statics: { stringify: { a: [V, S, B, B], min: 1, r: S } } },
  RegEx: { js: "RegExClass", statics: { create_from_string: { a: [S], r: NAT("RegEx") } }, isNew: true },
  RandomNumberGenerator: { js: "RandomNumberGenerator", statics: {}, isNew: true },
  ConfigFile: { js: "ConfigFileClass", statics: {}, isNew: true }, // 保存した設定は読まない・書かない（いつも空）
};
export const NATIVE = {
  RegEx: { m: { search: { a: [S], r: NAT("RegExMatch") }, search_all: { a: [S], r: A }, compile: { a: [S], r: I } }, props: {} },
  RegExMatch: { m: { get_string: { a: [I], min: 0, r: S }, get_start: { a: [], r: I }, get_end: { a: [], r: I } }, props: {} },
  RandomNumberGenerator: { m: { randi: { a: [], r: I, fx: 1 }, randi_range: { a: [I, I], r: I, fx: 1 }, randf: { a: [], r: F, fx: 1 }, randf_range: { a: [F, F], r: F, fx: 1 } }, props: { seed: I } },
  ConfigFile: { m: { load: { a: [S], r: I, fx: 1 }, save: { a: [S], r: I, fx: 1 }, has_section: { a: [S], r: B }, get_section_keys: { a: [S], r: A }, get_value: { a: [S, S, V], min: 2, r: V }, set_value: { a: [S, S, V], r: T.VOID, fx: 1 }, erase_section: { a: [S], r: T.VOID, fx: 1 } }, props: {} },
};
export { E as ELEM, SELF };
