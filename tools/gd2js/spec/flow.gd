extends RefCounted
## 文の流れ・評価の順・内包の func・クラス。

const Base = preload("_base.gd")
const Child = preload("_child.gd")
const Grand = preload("_grand.gd")

static var counter := 0
static var table: Dictionary = {}

var member := 10
var arr: Array = [1, 2, 3]
var trace: Array = []


static func _static_init() -> void:
	table["init"] = true


static func next() -> int:
	counter += 1
	return counter


func grow(by: int) -> int:
	member += by
	trace.append(by)
	return member


func say(x):
	trace.append(x)
	return x


## Godot は、裸のメンバー変数を「使う瞬間」に読む
func order() -> Array:
	var out: Array = []
	member = 10
	out.append(member + grow(5))
	member = 10
	out.append([member, grow(5), member])
	member = 10
	out.append({"a": member, "b": grow(1), "c": member})
	member = 10
	out.append(member * 2 + grow(1) * member)
	member = 10
	member += grow(3)
	out.append(member)
	member = 10
	var loc := member
	out.append(loc + grow(5) + loc)
	member = 10
	arr = [1, 2, 3]
	arr[grow(0) - 10] = grow(1)      # 値 → 鍵 の順に計算される
	out.append(arr.duplicate())
	member = 0
	arr = [10, 20, 30]
	arr[member] += grow(1)
	out.append(arr.duplicate())
	trace = []
	var d := {}
	d[say("k")] = say("v")
	out.append([d, trace.duplicate()])
	trace = []
	d = {"x": {"y": 1}}
	d[say("x")][say("y")] += say(5)
	out.append([d, trace.duplicate()])
	trace = []
	var z := [say(1), say(2)] + [say(3)]
	out.append([z, trace.duplicate()])
	trace = []
	var t = say(1) if say(false) else say(2)
	out.append([t, trace.duplicate()])
	trace = []
	var b := bool(say(false)) and bool(say(true)) or bool(say(true))
	out.append([b, trace.duplicate()])
	trace = []
	out.append([maxi(int(say(3)), int(say(4))), str(say("a"), say("b")), "%s%s" % [say("c"), say("d")], say(3) in [say(1), say(3)], trace.duplicate()])
	member = 1
	out.append([maxi(member, grow(1)), str(member, grow(1), member), mix(member, grow(1), member)])
	return out


func mix(a: int, b: int, c: int) -> Array:
	return [a, b, c]


static func matcher(x) -> String:
	match x:
		1: return "one"
		1.0: return "one point"
		"a", "b": return "ab"
		true: return "yes"
		null: return "nil"
		_: return "other"


static func matcher2(x: String) -> int:
	var n := 0
	for ch in x:
		match ch:
			"a":
				n += 1
				continue
			"z":
				break
			_:
				n += 10
		n += 100
	return n


static func loops() -> Array:
	var out: Array = []
	var i := 0
	while true:
		i += 1
		if i % 2 == 0:
			continue
		if i > 7:
			break
		out.append(i)
	for a in 3:
		for b in range(a, 3):
			if b == 2:
				break
			out.append([a, b])
	for x in [1, 2, 3]:
		x *= 2
		out.append(x)
	for k in {"p": 1, 2: 3}:
		out.append(k)
	for f in 2.0 if false else 2:
		out.append(f)
	return out


static func lambdas() -> Array:
	var out: Array = []
	var k := 1
	var fs: Array = []
	for i in 3:
		fs.append(func(x): return x + i * 10 + k)
	var add := func(x): return x + k
	k = 100
	out.append(add.call(1))
	for f in fs:
		out.append(f.call(1))
	var box := [0]
	var inc := func(): box[0] += 1
	inc.call()
	inc.call()
	out.append(box[0])
	var nested := func(a): return func(b): return a * b
	out.append(nested.call(3).call(4))
	var typed := func(a: int, b: float = 0.5) -> float: return a * b
	out.append(typed.call(3))
	out.append(typed.call(3.9, 2))
	out.append([3, 1, 2].map(Base.twice))
	var multi := func(x):
		if x > 1:
			return "big"
		return "small"
	out.append([multi.call(1), multi.call(2)])
	return out


static func defaults(a: int, b := 2, c: Array = [], d = null) -> Array:
	c.append(a)
	return [a, b, c, d]


static func nothing():
	pass


static func classes() -> Array:
	var out: Array = []
	var b := Base.new()
	var c := Child.new()
	var u = c
	out.append([b.hello(), c.hello(), c.hello("z"), u.hello("q", 7), b.chain(), c.chain(), u.chain()])
	out.append([Base.kind(), Child.kind(), Base.KIND, Child.KIND, Child.EXTRA, Base.Mode.FAST, Base.Mode.LAST, Base.TABLE.b, Base.twice(4), Child.twice(5)])
	out.append([c is Base, b is Child, u is Child, u.has_method("only_child"), b.has_method("only_child"), u.has_method("twice"), u.only_child(), u.n, u.f, b.calc(3), u.calc(1.5)])
	u.n = 5
	u.f = 3
	u.items.append("i")
	out.append([c.n, c.f, u.f, c.bump(), u.bump(), b.n, c.items, b.items, u.calc(2)])
	var made = u.get_script().new()
	out.append([made is Child, made.name_, Base.made, Base.log.duplicate()])
	out.append([u.call("hello", "dyn"), u.call("calc", 2), c.get("n"), c.get("nope"), u.has_method("nope"), Child.new().get_script() == Child])
	var s: Script = Child
	out.append([s.get_script_constant_map().get("EXTRA"), s.new().only_child(), s == Child, s == Base])
	return out


static func supers() -> Array:
	var out: Array = []
	Base.log.clear()
	var g := Grand.new()
	var u = g
	out.append([Base.log.duplicate(), g.name_, g.hello(), u.hello("z"), g.chain(), g.calc(2.0), u.calc(0.25), g.plain()])
	out.append([Grand.kind(), g is Child, g is Base, Child.new() is Grand, u.get("n"), Grand.EXTRA, Grand.twice(6), u.has_method("only_child")])
	Base.log.clear()
	return out


static func types() -> Array:
	var out: Array = []
	for v in [1, 1.0, "s", true, null, [1], {"a": 1}, PackedInt32Array([1])]:
		out.append([v is int, v is float, v is String, v is bool, v is Array, v is Dictionary, typeof(v), v == null, v != null])
	var a = 5
	var b: float = a
	var c: int = 7.9
	var d = b
	a = "now string"
	out.append([a, b, c, d, (3 as float), (3.7 as int), [1, 2] as Array])
	return out


static func run() -> Array:
	var out: Array = []
	var me := new()
	out.append(["order", me.order()])
	out.append(["match", [1, 1.0, "a", "b", true, null, "zz", 2, [1]].map(func(x): return matcher(x))])
	out.append(["match loop", [matcher2("abc"), matcher2("zab"), matcher2("")]])
	out.append(["loops", loops()])
	out.append(["lambdas", lambdas()])
	out.append(["defaults", [defaults(1), defaults(2, 3), defaults(3, 4, [9]), defaults(4, 5, [], "x"), defaults(1)]])
	out.append(["nothing", [nothing(), nothing() == null]])
	out.append(["classes", classes()])
	out.append(["types", types()])
	out.append(["supers", supers()])
	out.append(["static", [next(), next(), counter, table]])
	var s = "x"
	s += "y"
	s += str(1)
	var arr2 = [1]
	arr2 += [2]
	out.append(["plus", [s, arr2, "a" + "b" + str(1 + 2), 1 + 2 * 3 - 4 % 3, (1 + 2) * 3, -2 * -3, not true or true, 5 - 3 - 1, 2 * 3 % 4, 1 << 2 + 1, 6 & 3 | 8, 7 ^ 2 & 3]])
	out.append(["ternary", [1 if true else 2.5, 1.5 if false else 2, "a" if 0 else ("b" if [] else "c")]])
	return out
