// でたらめに作った GDScript（check.mjs の fuzz の段）。型つき・型なしの数、文字列、配列、辞書、内包の func、代入の順などを混ぜ、
// Godot と JS に同じ物を解かせて比べる。program(種, 関数の数) が .gd の中身を返す。同じ種なら、いつも同じ中身になる。
//
// 作る式には、「書いた時点で決まる型」（s＝決まる／v＝決まらない＝Variant）と、「実際に入っている種類」（int・float・bool・str・arr・dict）を持たせる。
// Godot が文の検査で断る式や、実行時に止まる式（0 での割り算、種類ちがいの比較など）は作らない。

const HEAD = `extends RefCounted
const C_INT := 7 / 2 + 3 * 4 - 10 % 4
const C_FLOAT := 7 / 2.0 + 1
const C_LIST := [4, 2, 9, 2]
const C_MAP := {"p": 3, "q": [1, 2], 5: "five", "m": {"x": 6}}
enum Kind { RED, BLUE = 5, GREEN }
static var total := 0
var mem := 3
var memf := 1.5
var bag: Array = [4, 5]


static func any(x):
	return x


static func hi(x: int) -> int:
	return x


static func hf(x: float) -> float:
	return x


static func hb(x: bool) -> bool:
	return x


static func hfi(x: float) -> int:
	return x


static func hif(x: int) -> float:
	return x


static func hv(x, y = 2, z: int = 5):
	return x if x else (y if y else z)


static func tick(x: int) -> int:
	total += x
	return total


func bump(x: int) -> int:
	mem = (mem + x) % 1009
	return mem


func bumpf(x: float) -> float:
	memf = fmod(memf + x, 97.0)
	return memf


static func tree(a: int, b: int, c: String) -> Dictionary:
	return {"n": a, "l": [b, 4], "m": {"x": 5, "y": [a, 6]}, "u": [{"hp": 7, "id": c}, {"hp": b, "id": "z"}]}


static func hurt(t: Dictionary, i: int, n: int) -> int:
	var u: Dictionary = t.u[i]
	u.hp = (u.hp - n) % 10007
	return u.hp


static func deflt(a: int, b := a + 1, c = [a]) -> Array:
	c.append(b)
	return c


static func first(x: Array, m: int):
	for e in x:
		if e % m == 0:
			return e
	return null


static func sorted(x: Array) -> Array:
	var y := x.duplicate()
	y.sort()
	return y


static func ranked(x: Array, m: int) -> Array:
	var y := x.duplicate()
	y.sort_custom(func(p, q): return int(p) % m < int(q) % m)
	return y

`;

const KINDS = ["int", "float", "bool", "str", "arr", "dict"];

class Gen {
  constructor(seed) { this.s = (seed * 2654435761 + 1) >>> 0; this.n = 0; }
  rnd(n) { this.s = (Math.imul(this.s, 1664525) + 1013904223) >>> 0; return Math.floor((this.s / 4294967296) * n); }
  pick(a) { return a[this.rnd(a.length)]; }
  yes(p) { return this.rnd(100) < p; }
  /**
   * かっこを付けない式（演算子の強さの確かめ）。中身は書いた時点で int と決まる変数と数だけ。
   * 止まる式を作らないように、/ と % の右は 0 でない数だけ、<< と >> の両側は負にならない式だけにする。
   */
  flatInt(depth = 0) {
    const digit = () => String(1 + this.rnd(9));
    const name = () => this.v("int", "s");
    const atom = () => { const n = name(); return (this.yes(12) ? this.pick(["-", "~", "- -", "-~"]) : "") + (n !== null && this.yes(70) ? n : digit()) + (this.yes(8) ? " ** 2" : ""); };
    const plus = () => { const n = name(); return n !== null && this.yes(60) ? `absi(${n})` : digit(); };
    const sum = () => {
      let s = atom();
      for (let i = this.rnd(4); i > 0; i--) { const op = this.pick(["+", "-", "+", "-", "*", "/", "%"]); s += ` ${op} ${"+-".includes(op) ? atom() : `${2 + this.rnd(7)}${op !== "*" && this.yes(15) ? " ** 2" : ""}`}`; }
      return s;
    };
    const shift = () => `${plus()}${this.pick(["", ` + ${plus()}`, ` * 3 + ${plus()}`, ` / 2`])} ${this.pick(["<<", ">>"])} ${this.pick(["1", "2", "3", "1 + 1", "2 * 1"])}`;
    let s = this.yes(20) ? shift() : sum();
    while (this.yes(25)) s += ` ${this.pick(["&", "|", "^"])} ${this.yes(30) ? shift() : sum()}`;
    if (depth < 1 && this.yes(15)) s = `${s} if ${this.flatBool(1)} else ${this.flatInt(1)}`;
    return s;
  }
  flatBool(depth = 0) {
    const term = () => this.pick([
      () => `${this.flatInt(1)} ${this.pick(["<", ">", "<=", ">=", "==", "!="])} ${this.flatInt(1)}`, () => `${this.flatInt(1)} ${this.pick(["in", "not in"])} ${this.v("arr", "s") ?? "C_LIST"}`, () => this.v("bool", "s") ?? "true",
      () => `${this.v("int", "v") ?? "C_INT"} is int`, () => `${this.v("float", "v") ?? "C_FLOAT"} is not float`,
    ])();
    let s = "";
    for (let i = 1 + this.rnd(3); i > 0; i--) s += (this.yes(25) ? this.pick(["not ", "!", "not not "]) : "") + term() + (i > 1 ? ` ${this.pick(["and", "or", "&&", "||"])} ` : "");
    if (depth < 1 && this.yes(10)) s = `${s} if ${this.flatBool(1)} else ${this.flatBool(1)}`;
    return s;
  }
  /** int か float か、動かすまで決まらない数 */
  num(d) {
    const A = (k) => this.any(k, d - 1);
    const N = () => (d > 0 && this.yes(60) ? this.num(d - 1) : this.pick([A("int"), A("float")]));
    return this.pick([() => `(${A("int")} if ${this.cond(d - 1)} else ${A("float")})`, () => `[${A("int")}, ${A("float")}][${this.S("int", d - 1)} % 2]`, () => `(${N()} ${this.pick(["+", "-"])} ${N()})`, () => `(${N()} * ${this.pick(["2", "0.5", "(-3)", "1.0"])})`, () => `(${N()} / ${this.pick(["2", "2.0", "-4"])})`,
      () => `${this.pick(["max", "min"])}(${A("int")}, ${A("float")})`, () => `${this.pick(["max", "min"])}(${N()}, ${N()}, ${this.pick(["1", "2.0"])})`, () => `abs(${N()})`, () => `(-${N()})`, () => `clamp(${N()}, ${this.pick(["0", "0.5"])}, ${this.pick(["9", "2.5"])})`, () => `{"a": ${A("float")}}.get(${this.pick(['"a"', '"b"'])}, ${A("int")})`,
      () => `${this.pick(["floor", "ceil", "round", "sign"])}(${this.pick([A("int"), A("float")])})`])();
  }
  /** tree() の辞書の中の、int が入っている所 */
  spot(name) {
    const i = () => this.pick(["0", "1", "-1", "bump(1) % 2", "tick(2) % 2"]);
    return this.pick([() => `${name}.n`, () => `${name}["n"]`, () => `${name}.l[${i()}]`, () => `${name}.m.x`, () => `${name}["m"].y[${i()}]`, () => `${name}.u[${i()}].hp`, () => `${name}["u"][${i()}]["hp"]`])();
  }

  /** その種類の変数の名前（無ければ null） */
  v(kind, st) { const c = this.vars.filter((x) => x.kind === kind && x.st === st); return c.length ? this.pick(c).name : null; }

  /** 書いた時点で種類が決まる式 */
  S(kind, d) {
    const E = (k, dd = d - 1) => this.S(k, dd);
    const A = (k, dd = d - 1) => this.any(k, dd);
    const name = this.v(kind, "s");
    if (d <= 0 || this.yes(12)) {
      if (name !== null && this.yes(72)) return name;
      return { int: () => String(this.pick([0, 1, 2, 3, 5, 7, 10, 13, 100, -1, -2, -7, -30])).replace(/^(-.*)$/, "($1)"), float: () => this.pick(["0.5", "1.5", "2.0", "3.25", "0.1", "10.0", "(-0.75)", "(-4.0)", "1.0", "0.0"]),
        bool: () => this.pick(["true", "false"]), str: () => this.pick(['"a"', '"b7"', '""', '"x,y"', '"Zed"', '"12"', '"-3"']), arr: () => this.pick(["[1, 2, 3]", "[]", "[5]", "[3, 1, 3, 2]"]),
        dict: () => this.pick(['{"p": 1, "q": 2}', "{}", '{3: 1, "p": 4}', '{"q": 0, 1: 7, 0: 5}']) }[kind]();
    }
    const nz = () => this.pick(["2", "3", "-3", "7", `(absi(${E("int")}) + 1)`, "10"]);
    const cmp = () => this.pick(["<", ">", "<=", ">=", "==", "!="]);
    const nk = () => this.pick(["int", "float"]);
    const list = {
      int: [
        () => `(${E("int")} + ${E("int")})`, () => `(${E("int")} - ${E("int")})`, () => `(${E("int")} * ${this.pick([2, 3, -4, 9])})`, () => `(${E("int")} / ${nz()})`, () => `(${E("int")} % ${nz()})`,
        () => `(${E("int")} % 50 * (${E("int")} % 50))`, () => `(-${E("int")})`, () => `(~${E("int")})`, () => `(${E("int")} & ${this.pick([255, 7, 1023])})`, () => `(${E("int")} | ${this.pick([1, 64])})`,
        () => `(${E("int")} ^ ${E("int")})`, () => `(absi(${E("int")}) >> ${this.pick([1, 3])})`, () => `(absi(${E("int")}) << ${this.pick([1, 2])})`, () => `int(${A("float")})`, () => `int(${A("int")})`, () => `int(${A("bool")})`,
        () => `${this.pick(["roundi", "floori", "ceili"])}(${A("float")})`, () => `${this.pick(["maxi", "mini"])}(${A("int")}, ${A("int")})`, () => `clampi(${A("int")}, -5, ${this.pick([5, 20])})`, () => `absi(${A("int")})`,
        () => `signi(${E("int")})`, () => `posmod(${E("int")}, ${this.pick([3, 7])})`, () => `wrapi(${E("int")}, -3, 9)`, () => `${E("str")}.length()`, () => `${E("arr")}.size()`, () => `${E("dict")}.size()`,
        () => `${E("arr")}.find(${A("int")})`, () => `${E("arr")}.count(${A("int")})`, () => `${E("str")}.find(${E("str")})`, () => `(${E("int")} if ${this.cond(d - 1)} else ${E("int")})`, () => `typeof(${A(this.pick(KINDS))})`,
        () => `hi(${A(this.pick(["int", "int", "float", "bool"]))})`, () => `hfi(${A(nk())})`, () => `${this.pick(["int", "roundi", "hfi", "hi", "typeof", "floori"])}(${this.num(d - 1)})`, () => `tick(${E("int")} % 9)`, () => `bump(${E("int")} % 9)`, () => "mem", () => "total", () => `(mem + bump(${E("int")} % 5) + mem)`,
        () => `(total * 2 - tick(${E("int")} % 5))`, () => `str(${A(this.pick(KINDS))}).length()`, () => `(${E("str")}.to_int() % 1000)`,
        () => `(${E("int")} ** 2 % 997)`, () => `(${this.flatInt()})`, () => `(${this.flatInt()})`, () => this.pick(["C_INT", "Kind.GREEN", "C_LIST.size()", "C_LIST[2]", "Kind.BLUE * 2"]), () => `bump.call(${A("int")} % 5)`.replace(/^(.*)$/, "int($1)"),
        () => { const n = this.v("ints", "s"); return n === null ? "mem" : this.pick([`${n}[0]`, `${n}[-1]`, `(${n}[1] / 2)`, `${n}.size()`]); }, () => { const n = this.v("tree", "s"); return n === null ? "total" : `hurt(${n}, ${this.pick([0, 1, -1])}, ${E("int")})`; },
      ],
      float: [
        () => `(${E("float")} + ${E(nk())})`, () => `(${E(nk())} - ${E("float")})`, () => `(${E("float")} * ${E(nk())})`, () => `(${E(nk())} / (absf(${E("float")}) + 0.5))`, () => `(${E("float")} / ${nz()})`, () => `(-${E("float")})`,
        () => `float(${A(this.pick(["int", "float", "bool"]))})`, () => `hf(${A(this.pick(["int", "float", "bool"]))})`, () => `hif(${A("int")})`, () => `${this.pick(["float", "hf", "absf", "floorf"])}(${this.num(d - 1)})`, () => `(${E("float")} ${this.pick(["+", "-"])} float(${this.num(d - 1)}))`, () => `${this.pick(["floorf", "ceilf", "roundf", "absf"])}(${A("float")})`,
        () => `${this.pick(["maxf", "minf"])}(${A("float")}, ${A(nk())})`, () => `clampf(${A("float")}, -2.5, 7)`, () => `lerpf(${E("float")}, ${E(nk())}, 0.3)`, () => `sqrt(absf(${E("float")}))`, () => `fmod(${E("float")}, 3.5)`,
        () => `fposmod(${E("float")}, 2.25)`, () => `(${E("float")} if ${this.cond(d - 1)} else ${E("float")})`, () => `(memf + bumpf(${E("float")}) * memf)`, () => "memf", () => `signf(${E("float")})`, () => "C_FLOAT", () => `(${E("float")} + (${this.flatInt(1)}))`,
      ],
      bool: [
        () => `bool(${this.num(d - 1)})`,
        () => `(${E(nk())} ${cmp()} ${E(nk())})`, () => `(${E("str")} ${cmp()} ${E("str")})`, () => `(${E("bool")} and ${E("bool")})`, () => `(${E("bool")} or ${E("bool")})`,
        () => `(not ${E("bool")})`, () => `(${E("arr")} == ${E("arr")})`, () => `(${E("dict")} != ${E("dict")})`, () => `(${E("int")} in ${E("arr")})`, () => `("p" in ${E("dict")})`, () => `(${E("str")} in ${E("str")})`,
        () => `${E("arr")}.has(${A("int")})`, () => `${E("dict")}.has(${this.pick(['"p"', "3", '"zz"', "0"])})`, () => `${E("arr")}.is_empty()`, () => `${E("dict")}.is_empty()`, () => `${E("str")}.is_empty()`, () => `bool(${A(this.pick(["int", "float", "bool"]))})`,
        () => `hb(${A(this.pick(["int", "float", "bool"]))})`, () => `(any(${A(this.pick(KINDS))}) is ${this.pick(["int", "float", "String", "Array", "Dictionary", "bool"])})`, () => `${E("arr")}.any(func(e): return e > ${E("int")})`,
        () => `${E("arr")}.all(func(e): return e % 2 == ${this.pick([0, 1])})`, () => `${E("str")}.begins_with(${E("str")})`, () => `(${E("bool")} == ${E("bool")})`, () => `(${this.flatBool()})`, () => `(${this.flatBool()})`,
        () => `is_equal_approx(${E("float")}, ${E(nk())})`, () => `(str(${A(nk())}) == str(${A(nk())}))`,
      ],
      str: [
        () => `str(${this.num(d - 1)})`, () => `("%s" % ${this.num(d - 1)})`, () => `("%d/%.1f/%s" % [${this.num(d - 1)}, ${this.num(d - 1)}, ${this.num(d - 1)}])`, () => `JSON.stringify([${this.num(d - 1)}, ${this.num(d - 1)}])`,
        () => `(${E("str")} + ${E("str")})`, () => `str(${A(this.pick(KINDS))})`, () => `str(${A(this.pick(KINDS))}, ${E("str")}, ${A(nk())})`, () => `("%s|%s" % [${A(this.pick(KINDS))}, ${A(this.pick(KINDS))}])`, () => `("%d:%s" % [${A(nk())}, ${A(nk())}])`,
        () => `("%.2f" % ${A("float")})`, () => `("%5d,%-4d,%03d" % [${E("int")}, ${A("int")}, ${E("int")}])`, () => `("%s" % ${E("str")})`, () => `${E("str")}.substr(${this.pick([0, 1, 2])}, ${this.pick([1, 3, -1])})`, () => `${E("str")}.left(${this.pick([1, 2, -1])})`,
        () => `${E("str")}.right(${this.pick([1, 2])})`, () => `${E("str")}.to_upper()`, () => `${E("str")}.replace(${this.pick(['"a"', '"1"', '","'])}, ${E("str")})`, () => `${E("str")}.repeat(${this.pick([0, 2])})`, () => `${E("str")}.reverse()`,
        () => `(${E("str")} if ${this.cond(d - 1)} else ${E("str")})`, () => `",".join(${E("arr")}.map(func(e): return str(e)))`, () => `JSON.stringify(${A(this.pick(["arr", "dict", "int", "float", "str"]))})`, () => `${E("str")}.trim_prefix("a")`, () => `${E("str")}.lpad(4, "_")`,
        () => `${E("str")}.strip_edges()`, () => `${E("str")}.pad_zeros(3)`,
      ],
      arr: [
        () => `[${A("int")}, ${A("int")}]`, () => `[${A("int")}, ${A("int")}, ${A("int")}, ${A("int")}]`, () => `(${E("arr")} + ${E("arr")})`, () => `${E("arr")}.duplicate()`, () => `${E("arr")}.slice(${this.pick([0, 1])})`, () => `${E("arr")}.slice(0, ${this.pick([1, 2, 5])})`,
        () => `range(${this.pick([0, 3, 5])})`, () => `range(${this.pick([1, 6])}, ${this.pick([0, 9])}, ${this.pick([2, -2, 3])})`, () => `sorted(${E("arr")})`, () => `ranked(${E("arr")}, ${this.pick([2, 3, 10])})`, () => `${E("arr")}.map(func(e): return e * 2 + ${E("int")} % 7)`,
        () => `${E("arr")}.map(func(e): return int(e) / 2)`, () => `${E("arr")}.filter(func(e): return e % 3 != ${this.pick([0, 1])})`, () => `${E("dict")}.values()`, () => `(${E("arr")} if ${this.cond(d - 1)} else ${E("arr")})`, () => `Array(${A("arr")})`, () => "bag.duplicate()", () => "C_LIST.duplicate()", () => `deflt(${E("int")}${this.pick(["", `, ${E("int")}`, `, 3, [${E("int")}]`])})`, () => `${E("arr")}.map(hi)`, () => `${E("arr")}.filter(func(e): return e in C_LIST)`,
        () => { const n = this.v("ints", "s"); return n === null ? "[8]" : this.pick([`${n}.map(func(e): return e / 2)`, `Array(${n})`, `([] + ${n})`]); },
      ],
      dict: [
        () => `{"p": ${A("int")}, "q": ${A("int")}}`, () => `{"r": ${A("int")}, ${this.pick([3, 11])}: ${A("int")}}`, () => `${E("dict")}.duplicate()`, () => `${E("dict")}.merged(${E("dict")})`, () => `${E("dict")}.merged(${E("dict")}, true)`, () => `{${E("str")}: ${A("int")}}`,
        () => `(${E("dict")} if ${this.cond(d - 1)} else ${E("dict")})`,
      ],
    }[kind];
    return this.pick(list)();
  }

  /** 種類が書いた時点で決まらない（Variant の）式。中身は kind */
  V(kind, d) {
    const name = this.v(kind, "v");
    if (name !== null && (d <= 0 || this.yes(40))) return name;
    const num = kind === "int" || kind === "float";
    const list = [() => `any(${this.S(kind, d - 1)})`];
    if (d > 0) {
      const V = (k) => this.V(k, d - 1);
      list.push(() => `[${this.S(kind, d - 1)}][0]`, () => `{"k": ${this.S(kind, d - 1)}}.k`, () => `{"k": ${this.S(kind, d - 1)}}["k"]`, () => `{}.get("k", ${this.S(kind, d - 1)})`, () => `(${V(kind)} if ${this.cond(d - 1)} else ${V(kind)})`, () => `(func(e): return e).call(${this.any(kind, d - 1)})`);
      const tr = this.v("tree", "s") ?? this.v("tree", "v");
      if (kind === "int" && tr !== null) list.push(() => this.spot(tr), () => this.spot(tr), () => `${tr}.get("n")`, () => `(${this.spot(tr)} + ${this.spot(tr)})`, () => `(${this.spot(tr)} / 2)`);
      if (kind === "str" && tr !== null) list.push(() => `${tr}.u[${this.pick([0, 1])}].id`);
      if (kind === "int") {
        list.push(() => `C_MAP.q[${this.pick([0, 1])}]`, () => "C_MAP.m.x", () => `tick.bind(${this.S("int", 0)} % 5).call()`, () => `bump.call(${this.any("int", d - 1)} % 5)`,() => `(${V("int")} + ${this.any("int", d - 1)})`, () => `(${this.any("int", d - 1)} - ${V("int")})`, () => `(${V("int")} * ${this.pick([2, -3])})`, () => `(${V("int")} / ${this.pick([2, 3, -7])})`, () => `(${V("int")} % ${this.pick([2, 5])})`, () => `(-${V("int")})`,
          () => `([7] + ${this.S("arr", d - 1)})[${this.pick([0, -1])}]`, () => `${this.S("dict", d - 1)}.get("p", ${this.any("int", d - 1)})`, () => `([0] + ${this.S("arr", d - 1)}).${this.pick(["max", "min"])}()`, () => `${this.S("arr", d - 1)}.reduce(func(p, q): return (p + q) % 1000, ${this.S("int", d - 1)})`,
          () => `max(${V("int")}, ${this.S("int", d - 1)})`, () => `max(${this.S("int", d - 1)}, ${this.S("int", d - 1)})`, () => `abs(${this.S("int", d - 1)})`, () => `clamp(${this.S("int", d - 1)}, 0, 9)`, () => `([4] + ${this.S("arr", d - 1)}).${this.pick(["front", "back"])}()`);
      }
      if (kind === "float") list.push(() => `(${V("float")} + ${this.any(this.pick(["int", "float"]), d - 1)})`, () => `(${V("int")} - ${V("float")})`, () => `(${V("float")} * ${V("int")})`, () => `(${V("float")} / ${this.pick(["2", "4.0", "(-3)"])})`, () => `(-${V("float")})`, () => `abs(${V("float")})`,
        () => `max(${this.S("float", d - 1)}, ${this.S("float", d - 1)})`, () => `floor(${this.S("float", d - 1)})`, () => `(${this.S("float", d - 1)} + ${V("float")})`, () => `(${V("int")} * ${this.S("float", d - 1)})`);
      if (kind === "str") list.push(() => `(${V("str")} + ${V("str")})`, () => `${V("str")}.left(2)`, () => `(${V("str")} + "_")[-1]`);
      if (kind === "arr") list.push(() => `(${V("arr")} + ${this.any("arr", d - 1)})`, () => `${V("arr")}.duplicate()`, () => `${V("dict")}.values()`, () => `${V("arr")}.slice(1)`);
      if (kind === "dict") list.push(() => `${V("dict")}.duplicate(true)`);
      if (kind === "bool") {
        const k2 = () => this.any(this.pick(["int", "float"]), d - 1);
        const cmp = () => this.pick(["<", ">", "<=", ">=", "==", "!="]);
        list.push(() => `(${this.num(d - 1)} ${cmp()} ${this.num(d - 1)})`, () => `(${this.num(d - 1)} ${cmp()} ${k2()})`, () => `([${this.num(d - 1)}] == [${k2()}])`, () => `(${this.num(d - 1)} in [1, 2.5, ${k2()}])`, () => `(any(${this.num(d - 1)}) is ${this.pick(["int", "float"])})`);
        list.push(() => `${V("arr")}.has(${this.any("int", d - 1)})`, () => `(${V("int")} ${cmp()} ${k2()})`, () => `(${k2()} ${cmp()} ${V("float")})`, () => `(${V("str")} ${cmp()} ${this.any("str", d - 1)})`, () => `(${V("arr")} == ${this.any("arr", d - 1)})`, () => `(${this.any("dict", d - 1)} != ${V("dict")})`,
          () => `(${V("int")} in ${this.any("arr", d - 1)})`, () => `("p" in ${V("dict")})`, () => `(${V("bool")} == ${this.any("bool", d - 1)})`, () => `(${V(this.pick(KINDS))} != null)`,
          () => `(${this.cond(d - 1)} and ${this.cond(d - 1)})`, () => `(${this.cond(d - 1)} or ${this.cond(d - 1)})`, () => `(not ${this.cond(d - 1)})`);
      }
      if (num) list.push(() => `hv(${this.any(kind, d - 1)}, ${kind === "int" ? "4" : "0.5"}${kind === "float" ? ", 1" : ""}) ${kind === "int" ? "+ 0" : "+ 0.0"}`.replace(/^(.*)$/, "($1)"));
    }
    return this.pick(list)();
  }
  any(kind, d) { return this.yes(55) ? this.S(kind, d) : this.V(kind, d); }
  /** 条件に置く式（数・文字列・配列・辞書も置ける）。直書きの文字列などは and / or に置けないので、変数か any() を通す */
  cond(d) {
    if (d > 0 && this.yes(4)) return this.num(d - 1);
    if (this.yes(60)) return this.S("bool", d);
    const kind = this.pick(KINDS);
    if (kind === "bool" || this.yes(50)) return this.V(kind, d);
    return this.v(kind, "s") ?? this.V(kind, d);
  }

  // ---------------------------------------------------------------- 文

  declare(pad) {
    const kind = this.pick(["int", "int", "float", "float", "bool", "str", "arr", "dict"]);
    const st = this.yes(60) ? "s" : "v";
    const name = `${{ int: "i", float: "x", bool: "b", str: "s", arr: "a", dict: "d" }[kind]}${st === "v" ? "v" : ""}${this.n++}`;
    const T = { int: "int", float: "float", bool: "bool", str: "String", arr: "Array", dict: "Dictionary" }[kind];
    let line;
    if (this.yes(14)) {
      const tree = this.yes(65);
      const e = tree ? `tree(${this.S("int", 1)}, ${this.S("int", 1)}, ${this.S("str", 1)})` : `[${this.S("int", 1)}, ${this.S("int", 1)}, 3]`;
      const v = tree && this.yes(40) ? "v" : "s";
      const nm = `${tree ? "t" : "n"}${v === "v" ? "v" : ""}${this.n++}`;
      this.vars.push({ name: nm, kind: tree ? "tree" : "ints", st: v });
      return [`${pad}var ${nm}${tree ? (v === "v" ? " = " : this.pick([" := ", ": Dictionary = "])) : ": Array[int] = "}${e}`, ...(tree ? [`${pad}${nm}.n %= 10007`, `${pad}${nm}.u[1].hp %= 10007`] : [])];
    }
    if (this.yes(8)) { // 初めの値を書かない変数
      this.vars.push({ name, kind, st: "s" });
      return [`${pad}var ${name}: ${T}`, `${pad}acc.append(${name}${kind === "arr" || kind === "dict" ? ".size()" : ""})`, `${pad}${name} = ${this.S(kind, 1)}`, ...(kind === "int" ? [`${pad}${name} %= 10007`] : [])];
    }
    if (st === "v") line = `var ${name} = ${this.any(kind, 2)}`;
    else if (this.yes(50)) line = `var ${name} := ${this.S(kind, 2)}`;
    else line = `var ${name}: ${T} = ${kind === "int" || kind === "float" ? this.any(this.pick(["int", "float"]), 2) : this.any(kind, 2)}`;
    this.fixInt = null;
    const out = [pad + line];
    if (kind === "int") out.push(`${pad}${name} %= 10007`);
    if (kind === "str") out.push(`${pad}${name} = ${name}.left(9)`);
    if (kind === "arr") out.push(`${pad}${name} = ${name}.slice(0, 6)`);
    this.vars.push({ name, kind, st });
    return out;
  }

  stmt(pad, depth, loop) {
    const x = this.pick(this.vars);
    const small = { int: `${x.name} %= 10007`, str: `${x.name} = ${x.name}.right(9)`, float: `${x.name} = fmod(${x.name}, 1000.0)` }[x.kind];
    const set = [];
    const nk = () => this.pick(["int", "float"]);
    if (x.kind === "int") {
      const rhs = x.st === "s" ? nk() : "int";
      if (x.st === "s") set.push([`${x.name} = ${this.num(2)}`], [`${x.name} ${this.pick(["+=", "-="])} ${this.num(2)}`]);
      set.push([`${x.name} = ${this.any(rhs, 2)}`], [`${x.name} ${this.pick(["+=", "-="])} ${this.any(rhs, 2)}`], [`${x.name} *= ${this.pick([2, 3, -1])}`], [`${x.name} /= ${this.pick([2, 3, -3])}`], [`${x.name} = ${this.S("int", 2)}`]);
      if (x.st === "s") set.push([`${x.name} *= 1.5`], [`${x.name} /= 2.0`]);
    }
    if (x.kind === "float" && x.st === "s") set.push([`${x.name} = ${this.num(2)}`], [`${x.name} += ${this.num(2)}`]);
    if (x.kind === "float") set.push([`${x.name} = ${x.st === "s" ? this.any(nk(), 2) : this.S("float", 2)}`], [`${x.name} ${this.pick(["+=", "-=", "*="])} ${this.any(nk(), 2)}`], [`${x.name} /= ${this.pick(["2", "4.0", "-3"])}`]);
    if (x.kind === "bool") set.push([`${x.name} = ${this.any("bool", 2)}`], [`${x.name} = not ${x.name}`]);
    if (x.kind === "str") set.push([`${x.name} += ${this.any("str", 2)}`], [`${x.name} = ${this.any("str", 2)}`]);
    if (x.kind === "arr") {
      set.push([`${x.name}.append(${this.any("int", 2)})`], [`${x.name}.insert(0, ${this.any("int", 2)})`], [`${x.name}.erase(${this.any("int", 2)})`], [`${x.name}.sort()`], [`${x.name}.reverse()`], [`if not ${x.name}.is_empty():`, `\t${x.name}[${this.pick([0, -1])}] ${this.pick(["=", "+=", "-="])} ${this.any("int", 2)}`],
        [`if ${x.name}.size() > 2:`, `\t${x.name}.remove_at(1)`], [`${x.name} = ${this.any("arr", 2)}.slice(0, 7)`], [`${x.name}.append(${x.name}.size())`], [`${x.name}.sort_custom(func(p, q): return p > q)`], [`${x.name}.pop_back()`], [`${x.name}.push_front(${x.name}.pop_back() if ${x.name} else 1)`]);
    }
    if (x.kind === "tree") {
      const p = this.spot(x.name).replace(/(bump|tick)\(\d\) % 2/, "1");
      const q = this.spot(x.name);
      const op = () => this.pick(["=", "+=", "-="]);
      set.push([`${p} ${op()} ${this.any("int", 2)}`, `${p} %= 10007`], [`${q} ${op()} ${this.any("int", 1)} % 100`], [`${x.name}.m = {"x": ${this.S("int", 1)}, "y": [1, ${this.S("int", 1)}]}`], [`${x.name}.u[0] = ${x.name}.u[1]`], [`${x.name} = ${x.name}.duplicate(true)`], [`acc.append(hurt(${x.name}, ${this.pick([0, 1])}, ${this.S("int", 1)}))`],
        [`for q in ${x.name}.u:`, `\tq.hp = (q.hp + ${this.any("int", 1)}) % 10007`, "\tacc.append(q.hp)"], [`${x.name}.u.reverse()`], [`${x.name}.u.sort_custom(func(p, q): return p.hp < q.hp)`], [`var al${this.n} = ${x.name}.u[${this.pick([0, 1])}]`, `al${this.n}.hp += 1`, `al${this.n}.id += "k"`, `al${this.n++}.id = ${x.name}.u[0].id.right(6)`]);
    }
    if (x.kind === "ints") set.push([`${x.name}[${this.pick([0, 1, -1, "bump(1) % 2"])}] ${this.pick(["=", "="])} ${this.pick([this.any("int", 2), "mem", "mem * 2", "bump(1) + mem", "total - 1"])}`], [`${x.name}[${this.pick([0, -1])}] ${this.pick(["+=", "-="])} ${this.S("int", 2)} % 1000`], [`${x.name}.sort()`], [`${x.name}.reverse()`], [`for q in ${x.name}:`, `\tacc.append(q / ${this.pick([2, 3])})`], [`${x.name} = ${x.name}.duplicate()`]);
    set.push(...this.pick([[], [], [], [[`mem ${this.pick(["+=", "-="])} bump(${this.any("int", 1)} % 9)`, "mem %= 1009"]], [[`self.mem = bump(${this.S("int", 1)} % 9) + mem`, "mem %= 1009"]], [[`total ${this.pick(["+=", "-="])} tick(${this.S("int", 1)} % 9)`, "total %= 10007"]],
      [[`bag[${this.pick([0, -1, "bump(1) % 2", "mem % 2", "total % 2"])}] ${this.pick(["=", "+=", "-="])} ${this.pick([`bump(${this.S("int", 1)} % 7)`, "mem", "mem % 9", "total + mem", "bag[0] % 50", "tick(1) + total", "bump(2) + mem"])}`, "bag[0] %= 10007", "bag[1] %= 10007"]], [["memf += bumpf(1.5) * memf", "memf = fmod(memf, 97.0)"]], [[`acc.append(first(${this.any("arr", 1)}, ${this.pick([2, 3])}))`]]]));
    if (x.kind === "dict") {
      const k = this.pick(['"p"', '"q"', "3", '"r"', "0", '"3"']);
      set.push([`${x.name}[${k}] = ${this.any("int", 2)}`], [`${x.name}.p = ${this.any("int", 2)}`], [`${x.name}.erase(${k})`], [`${x.name}[${k}] = ${x.name}.get(${k}, 0) + ${this.any("int", 2)}`], [`if ${x.name}.has("q"):`, `\t${x.name}.q ${this.pick(["+=", "-="])} ${this.any("int", 2)}`], [`${x.name}.merge(${this.any("dict", 2)}${this.pick(["", ", true"])})`], [`${x.name} = ${this.any("dict", 2)}`], [`for q in ${x.name}:`, `\t${x.name}[q] = (int(${x.name}[q]) + ${this.any("int", 1)}) % 10007`]);
    }
    const plain = () => [...this.pick(set), ...(small && this.yes(100) ? [small] : [])].map((l) => pad + l);
    if (depth <= 0 || this.yes(62)) return plain();
    const body = (l = loop) => { const keep = this.vars.length; const o = []; const n = 1 + this.rnd(3); for (let i = 0; i < n; i++) o.push(...(this.yes(25) ? this.declare(pad + "\t") : this.stmt(pad + "\t", depth - 1, l))); this.vars.length = keep; return o; };
    const with1 = (v, f) => { this.vars.push(v); const o = f(); this.vars.splice(this.vars.indexOf(v), 1); return o; };
    const k = `k${this.n++}`;
    // 中身が1行なら、ときどき同じ行に書く
    const join = (head, b) => (b.length === 1 && this.yes(60) ? [`${head} ${b[0].trim()}`] : [head, ...b]);
    return this.pick([
      () => join(`${pad}if ${this.cond(2)}:`, body()),
      () => [...join(`${pad}if ${this.cond(2)}:`, body()), ...join(`${pad}elif ${this.cond(2)}:`, body()), ...join(`${pad}else:`, body())],
      () => join(`${pad}if ${this.flatBool()}:`, body()),
      () => [`${pad}acc.append(${this.flatInt()})`, `${pad}acc.append(${this.flatBool()})`],
      () => [`${pad}match ${this.any("arr", 1)}:`, `${pad}\t[]:`, `${pad}\t\tacc.append("empty")`, `${pad}\t[var p] when p > ${this.S("int", 0)}:`, `${pad}\t\tacc.append(p)`, `${pad}\t[1, ..], [_, 4]:`, `${pad}\t\tacc.append("one")`, `${pad}\t[var p, var q, ..]:`, `${pad}\t\tacc.append(p * 3 - q)`, `${pad}\t_:`, `${pad}\t\tacc.append("other")`],
      () => [`${pad}match ${this.any("dict", 1)}:`, `${pad}\t{"p": 1, ..}:`, `${pad}\t\tacc.append("p1")`, `${pad}\t{"p": var w, "q": _}:`, `${pad}\t\tacc.append(w)`, `${pad}\t{}:`, `${pad}\t\tacc.append("none")`, `${pad}\tvar all:`, `${pad}\t\tacc.append(all.size())`],
      () => [`${pad}for ${k} in ${this.pick([2, 3])}:`, ...with1({ name: k, kind: "int", st: "s" }, () => body(true))],
      () => [`${pad}for ${k} in range(${this.pick([4, 1])}, ${this.pick([0, 6])}, ${this.pick([2, -1])}):`, ...with1({ name: k, kind: "int", st: "s" }, () => body(true))],
      () => [`${pad}for ${k} in ${this.any("arr", 1)}.slice(0, 4):`, ...with1({ name: k, kind: "int", st: "v" }, () => body(true))],
      () => [`${pad}for ${k} in ${this.any("dict", 1)}.duplicate():`, `${pad}\tacc.append(${k})`, ...body(true)],
      () => [`${pad}for ${k} in ${this.S("str", 1)}.left(3):`, ...with1({ name: k, kind: "str", st: "s" }, () => body(true))],
      () => [`${pad}for ${k}: ${this.pick(["int", "float"])} in [1, 2, ${this.S("int", 1)}]:`, `${pad}\tacc.append(${k})`],
      () => { const c = `w${this.n++}`; return [`${pad}var ${c} := 0`, `${pad}while ${c} < ${this.pick([2, 4])}:`, `${pad}\t${c} += 1`, ...(this.yes(40) ? [`${pad}\tif ${this.cond(1)}:`, `${pad}\t\t${this.pick(["break", "continue"])}`] : []), ...body(true)]; },
      () => { const e = this.any(this.pick(["int", "str"]), 1); return [`${pad}match ${e}:`, `${pad}\t1, 2, "a":`, ...body().map((l) => "\t" + l), `${pad}\t${this.pick(["0", '""', "7"])}:`, ...body().map((l) => "\t" + l), `${pad}\t_:`, ...body().map((l) => "\t" + l)]; },
      () => [`${pad}acc.append(${this.any(this.pick(KINDS), 3)})`],
      () => [`${pad}acc.append([${this.num(2)}, ${this.num(2)}])`],
      () => { // 定数の表：中身の型が、書いた時点で決まる
        const l = `L${this.n++}`; const q = `q${this.n++}`;
        return [`${pad}const ${l} := [7, 2.5, "s", {"z": 9, "w": [4, 1.0]}]`, `${pad}var ${q} := ${this.pick([`${l}[0]`, `${l}[-1].z`, `${l}[3]["w"][0]`, "C_MAP.p", "C_MAP.m.x", "C_LIST[1]", "C_MAP[\"q\"][1]"])}`, `${pad}${q} *= ${this.pick(["1.5", "0.4", "3"])}`, `${pad}${q} += ${this.any(this.pick(["int", "float"]), 1)}`, `${pad}acc.append([${q}, ${q} / 2, ${l}[1] * 2, ${l}[3].w[1], ${l}[3].w])`];
      },
      () => { // 何行もある内包の func
        const f = `f${this.n++}`; const cap = this.v("int", "s") ?? "3";
        return [`${pad}var ${f} := func(e: ${this.pick(["int", "float"])}, g = ${cap})${this.pick(["", " -> int", " -> float"])}:`, `${pad}\tvar r := e * 2`, `${pad}\tfor h in 2:`, `${pad}\t\tif r > ${this.S("int", 0)} + h:`, `${pad}\t\t\treturn r`, `${pad}\treturn r + ${cap} + g`, `${pad}acc.append([${f}.call(${this.num(1)}), ${f}.call(${this.any("int", 1)}, 2)])`];
      },
      () => { const e = this.S("int", 0); return [`${pad}acc.append(${this.any("arr", 1)}.${this.pick(["map", "filter"])}(func(e):`, `${pad}\tif e > ${e}:`, `${pad}\t\treturn e - ${this.v("int", "s") ?? "1"}`, `${pad}\tacc.append(e)`, `${pad}\treturn e))`]; },
      () => { const f = `f${this.n++}`; const cap = this.pick(this.vars); return [`${pad}var ${f} := func(e, g := 2): return [e, g, ${cap.name}]`, ...this.stmtFor(cap, pad), `${pad}acc.append(${f}.call(${this.any("int", 1)}))`]; },
      ...(loop ? [() => [`${pad}if ${this.cond(1)}:`, `${pad}\t${this.pick(["break", "continue"])}`]] : []),
    ])();
  }
  /** 捕まえた変数を、あとで入れ直す（内包の func は、作った時の値を持つ） */
  stmtFor(x, pad) { return { int: [`${pad}${x.name} = 77`], float: [`${pad}${x.name} = 7.5`], bool: [`${pad}${x.name} = not ${x.name}`], str: [`${pad}${x.name} = "new"`], arr: [`${pad}${x.name} = [9]`], dict: [`${pad}${x.name}["p"] = 9`], tree: [`${pad}${x.name}.n = 9`], ints: [`${pad}${x.name}[0] = 9`] }[x.kind]; }

  /** 書き方のゆれ：かっこの中の改行、行の終わりの注釈 */
  layout(l) {
    if (this.yes(6)) {
      const at = [];
      let quote = false;
      for (let i = 0; i < l.length; i++) { if (l[i] === '"') quote = !quote; else if (!quote && "([,".includes(l[i]) && !l.slice(0, i).endsWith("Array") && (l[i] !== "," || /[(\[]/.test(l.slice(0, i)))) at.push(i + 1); }
      const inside = at.filter((i) => { let n = 0; let q = false; for (let j = 0; j < i; j++) { if (l[j] === '"') q = !q; else if (!q) n += "([{".includes(l[j]) ? 1 : ")]}".includes(l[j]) ? -1 : 0; } return n > 0; });
      if (inside.length) { const i = this.pick(inside); return `${l.slice(0, i)}${this.pick(["", " # 途中"])}\n${"\t".repeat(this.rnd(6))}${l.slice(i)}`; }
    }
    return this.yes(4) ? `${l} # "注釈: (` : l;
  }

  func(name) {
    this.vars = [];
    this.n = 0;
    const out = [`func ${name}() -> Array:`, "\tvar acc: Array = []"];
    for (let i = 0; i < 4; i++) out.push(...this.declare("\t"));
    const n = 3 + this.rnd(5);
    for (let i = 0; i < n; i++) out.push(...(this.yes(20) ? this.declare("\t") : this.stmt("\t", 2, false)));
    out.push(`\treturn [${this.vars.map((v) => v.name).join(", ")}, acc, mem, memf, bag, total]`);
    return out.map((l) => this.layout(l)).join("\n") + "\n";
  }
}

export function program(seed, count) {
  const g = new Gen(seed);
  const fs = Array.from({ length: count }, (_, i) => g.func(`f${i}`));
  return `${HEAD}\n${fs.join("\n\n")}\n\nstatic func run() -> Array:\n\tvar out: Array = []\n${Array.from({ length: count }, (_, i) => `\ttotal = 0\n\tout.append(["f${i}", new().f${i}()])`).join("\n")}\n\treturn out\n`;
}
