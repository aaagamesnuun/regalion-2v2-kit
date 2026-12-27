// 「黙って通さない」の確かめ（check.mjs の refuse の段。Godot は使わない）。
// CONVERT … 対応していない書き方。[名前, 止まるはずの行, 文に入るはずの言葉, 中身]。ファイル名と、その行を出して止まること
// RUN     … 変換はできるが、実行時に Godot でもエラーになる（か、数の持ち方の限りを超える）使い方。検査つきの変換が、その関数の中で必ず止まること

const F = (body) => `static func run():\n${body.split("\n").map((l) => "\t" + l).join("\n")}\n`;

export const CONVERT = [
  // ---- 画面・エンジンの書き方
  ["await", 2, "await", F("await foo()")],
  ["yield", 2, "yield", F("yield()")],
  ["signal", 1, "signal", "signal hit\n"],
  ["クラスの中のクラス", 1, "class", "class A:\n\tvar x = 1\n"],
  ["@export", 1, "@export", "@export var x = 1\n"],
  ["@onready", 1, "@onready", "@onready var a = 1\n"],
  ["@abstract", 1, "@abstract", "@abstract\nextends RefCounted\n"],
  ["Node を継承", 1, "Node を継承", "extends Node\n"],
  ["ノードの参照 $", 2, "ノードの参照", F("return $Node")],
  ["ノードの参照 %", 2, "ノードの参照", F("return %Node")],
  ["var の get", 1, "get / set", "var x: int:\n\tget: return 1\n"],
  ["breakpoint", 2, "breakpoint", F("breakpoint")],
  ["get_tree", 2, "get_tree", "func f():\n\treturn get_tree()\n"],
  ["Input", 2, "Input", F("return Input.is_key_pressed(1)")],
  ["Engine", 2, "Engine", F("return Engine.get_version_info()")],
  ["画像の preload", 1, "icon.png", "const X = preload(\"res://icon.png\")\n"],
  ["無いファイルの preload", 1, "nothing.gd", "const X = preload(\"nothing.gd\")\n"],
  ["Vector2 の値", 2, "Vector2", F("return Vector2(1, 2)")],
  ["Vector2 の型", 2, "Vector2", F("var a: Vector2\nreturn a")],
  // ---- 再現できないもの
  ["randi", 2, "再現できない乱数", F("return randi()")],
  ["randomize", 2, "再現できない乱数", F("randomize()")],
  // ---- 知らない名前・関数
  ["知らない関数", 2, "foo()", F("return foo(1)")],
  ["知らない変数へ代入", 2, "zz", F("zz = 1")],
  ["配列に無い関数", 3, "Array.foo()", F("var a := [1]\nreturn a.foo()")],
  ["文字列に無い関数", 3, "to_snake_case", F("var a := \"x\"\nreturn a.to_snake_case()")],
  ["辞書に無い関数", 3, "find_key", F("var a := {}\nreturn a.find_key(1)")],
  ["だれも持たない関数", 3, "queue_free", F("var a = null\nreturn a.queue_free()")],
  ["int の中身", 3, ".x", F("var a := 1\nreturn a.x")],
  ["super の先が無い", 2, "super", "func f():\n\treturn super()\n"],
  // ---- 型・数の合わないもの
  ["int へ文字列", 2, "String を int", F("var x: int = \"a\"\nreturn x")],
  ["Array[float]", 2, "Array[float]", F("var a: Array[float] = []\nreturn a")],
  ["Dictionary[String, float]", 2, "float の Dictionary", F("var a: Dictionary[String, float] = {}\nreturn a")],
  ["Array[int] に float", 3, "float を渡している", F("var a: Array[int] = []\na.append(1.5)\nreturn a")],
  ["is Array[int]", 3, "is Array", F("var a = [1]\nreturn a is Array[int]")],
  ["StringName", 2, "StringName", F("return &\"abc\"")],
  ["StringName の型", 2, "StringName", F("var a: StringName = \"abc\"\nreturn a")],
  ["書式の数", 2, "書式の差し込み", F("return \"%s %s\" % [1]")],
  ["引数の数", 4, "引数の数", "static func f(a: int) -> int:\n\treturn a\n" + F("return f()")],
  ["文字列＋数", 2, "「+」", F("return \"a\" + 1")],
  ["文字列と数の <", 2, "「<」", F("return \"a\" < 1")],
  ["文字列と数の ==", 2, "「==」", F("return \"a\" == 1")],
  ["bool＋数", 2, "「+」", F("return true + 1")],
  ["小数の &", 2, "「&」", F("return 1.5 & 1")],
  ["小数で回す for", 2, "for で回せない", F("for i in 2.5:\n\tprint(i)")],
  ["値を返さない関数の答え", 4, "値を返さない", "static func v() -> void:\n\tpass\n" + F("var x = v()\nreturn x")],
  // ---- 辞書の鍵は整数と文字列だけ
  ["小数の鍵", 2, "辞書の鍵", F("return {1.5: 2}")],
  ["bool の鍵", 2, "辞書の鍵", F("return {true: 2}")],
  ["同じ鍵が2つ", 2, "同じ鍵", F("return {\"a\": 1, \"a\": 2}")],
  // ---- 変数・関数の形
  ["定数へ代入", 3, "代入できない", "const A := 1\n" + F("A = 2")],
  ["定数の輪", 1, "輪", "const A = B\nconst B = A\n"],
  ["同じ名前の関数", 3, "2つある", "static func a():\n\treturn 1\nstatic func a():\n\treturn 2\n"],
  ["同じ名前の変数", 3, "2つある", F("var a = 1\nvar a = 2\nreturn a")],
  ["可変長の引数", 1, "可変長", "static func f(...args):\n\treturn args\n"],
  ["enum の式", 1, "enum", "enum { A = 1 + 1 }\n"],
  ["match の値と形のちがい", 3, "形が合わない", F("match 1:\n\t[1]:\n\t\treturn 1\nreturn 0")],
  ["match の並べた形に var", 3, "var 名前", F("match [1]:\n\t[var x], [1, 2]:\n\t\treturn 1\nreturn 0")],
  ["内包の func の既定値で前の引数", 2, "ほかの引数", F("var f := func(a, b = a): return b\nreturn f.call(1)")],
  ["既定値の式が複雑", 5, "複雑すぎる", "var m := 1\nfunc g() -> int:\n\tm += 1\n\treturn m\nfunc f(a = [m, m * 2, g()]):\n\treturn a\n"],
  ["Color を条件に", 2, "Color", F("if Color(1, 1, 1):\n\treturn 1\nreturn 0")],
  [":= の型が決まらない", 4, ":=", "static func g():\n\treturn 1\n" + F("var x := g()\nreturn x")],
  ["定数の表に無い鍵", 3, "定数の表", "const A := {\"a\": 1}\n" + F("return A.b")],
  ["字下げの混ざり", 3, "字下げ", "static func run():\n\tvar a = 1\n        return a\n"],
  ["1行の if のあとの else", 3, "else", F("if true: if false: print(1)\nelse: print(2)")],
  ["内包の func から外へ代入", 3, "外の変数", F("var n := 0\nvar f := func(): n = 1\nf.call()\nreturn n")],
  ["static の中の self", 2, "self", F("return self")],
  ["static の中のメンバー", 3, "メンバー変数", "var m := 1\n" + F("return m")],
  ["static からふつうの関数", 4, "static でない", "func a():\n\treturn 1\n" + F("return a()")],
  ["ほかの実体の関数を値に", 6, "関数を値として", "const S = preload(\"x.gd\")\nfunc a():\n\treturn 1\n" + F("var s = S.new()\nreturn [1].map(s.a)")],
];

/** 名前が fast_ で始まるものは、ふつうの（速い）変換でも必ず止まる。ほかは検査つきだけが約束する */
export const RUN = `extends RefCounted
const LIST := [1, 2, 3]
const DICT := {"a": [1]}


static func any(v):
	return v


static func only_checked_missing_key() -> int:
	var d := {"a": 1}
	var x = d["b"]
	return 1 if x == "zz" else 0


static func only_checked_missing_member() -> int:
	var d = any({"a": 1})
	var x = d.b
	return 1 if x == "zz" else 0


static func only_checked_add_over() -> int:
	var a := 9007199254740991
	return a + 2


static func only_checked_const_write() -> int:
	var a: Array = any(LIST)
	a.append(4)
	return a.size()


static func only_checked_const_deep_write() -> int:
	var d: Dictionary = any(DICT)
	d.a.append(4)
	return d.a.size()


static func only_checked_wrong_type() -> int:
	var a: Array = any({"x": 1})
	return a.size()


static func only_checked_erase_in_loop() -> int:
	var d := {"a": 1, "b": 2, "c": 3}
	var n := 0
	for k in d:
		n += 1
		d.erase("b")
	return n


static func fast_missing_key_var() -> int:
	var d := {"a": 1}
	var k: String = any("b")
	return int(d[k])


static func fast_out_of_range() -> int:
	return LIST[any(3)]


static func fast_out_of_range_write() -> int:
	var a := [1]
	a[any(1)] = 2
	return a.size()


static func fast_div_zero() -> int:
	return 1 / int(any(0))


static func fast_mod_zero() -> int:
	return 1 % int(any(0))


static func fast_mul_over() -> int:
	var a := 3037000500
	return a * a


static func fast_compare_types() -> bool:
	return any("a") < any(1)


static func fast_equal_types() -> bool:
	return any("a") == any(1)


static func fast_add_types():
	return any("a") + any(1)


static func fast_no_method():
	return any([1]).keys()


static func fast_not_callable():
	return any(1).call()


static func fast_format_type() -> String:
	return "%d" % [any("x")]


static func fast_format_count() -> String:
	return any("%s %s") % [1]


static func fast_key_type():
	var d := {}
	d[any(1.5)] = 1
	return d


static func fast_key_null():
	return {}.get(any(null))


static func fast_int_of_array() -> int:
	return int(any([1]))


static func fast_int_from_string() -> int:
	var x: int = any("5")
	return x


static func fast_bad_compare():
	var a := []
	for i in 40:
		a.append(i % 7)
	a.sort_custom(func(_x, _y): return true)
	return a


static func fast_huge_int() -> int:
	return int(any(1e300))


static func fast_color_write() -> int:
	var d := {"c": Color(1, 0, 0)}
	d.c.r = 0.5
	return 1


static func fast_empty_front():
	return ([] as Array).front()


static func fast_range_step_zero() -> int:
	var n := 0
	for i in range(0, 5, int(any(0))):
		n += 1
	return n
`;
