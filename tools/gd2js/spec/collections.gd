extends RefCounted
## 配列と辞書。中身の比較・入れた順・並べ替え（安定ではない）・写し。


static func key_sort(n: int, ks: int, sd: int) -> Array:
	var a: Array = []
	var r := sd
	for i in n:
		r = (r * 1103515245 + 12345) & 0x7fffffff
		a.append({"k": (r >> 8) % ks, "i": i})
	a.sort_custom(func(x, y): return int(x.k) < int(y.k))
	return a.map(func(e): return "%d:%d" % [e.k, e.i])


static func run() -> Array:
	var out: Array = []
	# 並べ替え：同点が多いほど、手順の違いが出る
	for n in [0, 1, 2, 3, 5, 8, 15, 16, 17, 18, 20, 31, 32, 33, 40, 64, 100, 257]:
		for ks in [1, 2, 3, 7, 1000]:
			out.append(["sort_custom %d/%d" % [n, ks], key_sort(n, ks, n * 31 + ks)])
	var r := 99
	var nums: Array = []
	var fl: Array = []
	var strs: Array = []
	for i in 60:
		r = (r * 1103515245 + 12345) & 0x7fffffff
		nums.append((r >> 8) % 50)
		fl.append(float((r >> 8) % 50) / 4.0)
		strs.append("x%d" % ((r >> 8) % 40))
	var s1 := nums.duplicate()
	s1.sort()
	var s2 := fl.duplicate()
	s2.sort()
	var s3 := strs.duplicate()
	s3.sort()
	var s4 := nums.duplicate()
	s4.sort_custom(func(a, b): return a > b)
	var mix: Array = [3, 1.0, 2, 0.5, 1, 2.0, -1, 3.0]
	mix.sort()
	var jp := ["い", "あ", "ab", "a", "", "Z", "が", "か"]
	jp.sort()
	var nested := [[2, "b"], [1, "z"], [2, "a"], [1]]
	nested.sort()
	out.append(["sort", [s1, s2, s3, s4, mix, jp, nested]])
	# 中身の比較
	var d1 := {"a": 1, "b": [1, 2, {"c": 3}]}
	var d2 := {"b": [1, 2, {"c": 3}], "a": 1}
	var list := [1, 1.0, "1", [1, 2], [1, 2.0], {"x": 1}, null, true, d1]
	out.append(["same", [d1 == d2, d1 != d2, d1.hash() == d2.hash(), [d1] == [d2], [1] == [1.0], {"a": 1} == {"a": 1.0}, [1, [2]] == [1, [2]], [] == [], {} == {}, [null] == [null]]])
	out.append(["find", [list.find(1), list.find(1.0), list.find("1"), list.find([1, 2]), list.find([1, 2.0]), list.find({"x": 1}), list.find(null), list.find(true), list.find(false), list.find(d2), list.has([1, 2]), list.has([2, 1]), list.rfind(1), list.count(1), list.find(1, 1), list.find("1", 3)]])
	out.append(["in", [1 in list, 2 in list, [1, 2] in list, "x" in {"x": 1}, "1" in {1: 2}, 1 in {1: 2}, "b" in "abc", 1.0 in [1], 3 in [1, 2, 3], not 3 in [1, 2]]])
	var er := [1, 2, [3], 2, {"q": [1]}, "a"]
	er.erase(2)
	er.erase([3])
	er.erase({"q": [1]})
	er.erase("zz")
	out.append(["erase", er])
	# 辞書：入れた順、消して入れ直すと後ろ、整数と文字列は別の鍵
	var d := {"z": 1, 5: "five", "5": "str5", "a": 2, 10: 10, 2: 2, -1: "neg"}
	d["m"] = 3
	d.erase("z")
	d["z"] = 9
	d[5] = "FIVE"
	d.erase(10)
	d[10] = "ten"
	var order: Array = []
	for k in d:
		order.append(k)
		order.append(typeof(k))
	out.append(["dict order", [order, d.keys(), d.values(), d.size(), d, d.has(5), d.has("5"), d.has("-1"), d.has(-1), d.get(2, "no"), d.get("2", "no"), d.get("nope"), str(d)]])
	var un = d
	un["later"] = {"n": 1}
	out.append(["dict variant", [un.has("later"), un.later.n, un.get("later").n, un.size(), un.keys().size(), un.is_empty(), un.erase("later"), un.erase("later"), un.has("later")]])
	var m := {"a": 1, "b": 2}
	var m2 := {"b": 20, "c": 30}
	var mm := m.merged(m2)
	var mo := m.merged(m2, true)
	m.merge(m2)
	out.append(["merge", [mm, mo, m, m.get_or_add("k", 7), m.get_or_add("a", 7), m, m.has_all(["a", "k"]), m.has_all(["a", "nope"])]])
	var weird := {"__proto__": 1, "constructor": 2, "toString": 3, "": 4, "#5": 5, "$x": 6, "0": 7, "9z": 8}
	out.append(["weird keys", [weird, weird.keys(), weird.has("hasOwnProperty"), weird.has("toString"), weird.get("valueOf", "none"), weird["constructor"], weird["__proto__"], weird[""], weird["0"], weird.size()]])
	# 写し：浅い・深い
	var src := {"l": [1, [2, 3]], "d": {"x": {"y": 1}}, "s": "t"}
	var sh := src.duplicate()
	var dp := src.duplicate(true)
	src.l[1].append(4)
	src.d.x.y = 2
	src["new"] = 1
	out.append(["duplicate", [src, sh, dp]])
	var al := [1, [2]]
	var al2 := al
	al2.append(3)
	var al3 := al.duplicate()
	(al3[1] as Array).append(9)
	al3.append(4)
	out.append(["alias", [al, al2, al3]])
	# 切り出し
	var z := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
	out.append(["slice", [z.slice(2), z.slice(2, 5), z.slice(-3), z.slice(0, -2), z.slice(1, 8, 3), z.slice(20), z.slice(3, 3), z.slice(8, 2, -2), z.slice(0, 100), [].slice(0, 3), z.slice(-100, 2)]])
	var e := z.duplicate()
	e.insert(3, "in")
	e.insert(e.size(), "end")
	e.remove_at(0)
	e.push_front("f")
	out.append(["edit", [e, e.pop_back(), e.pop_front(), e.pop_at(2), e, e.front(), e.back(), e[-1], e[-2], [].pop_back()]])
	var ap := [1]
	ap.append_array([2, 3])
	ap += [4]
	var ap2 := ap + [5, "x"]
	ap.resize(6)
	ap2.reverse()
	var fi := [0, 0, 0]
	fi.fill("q")
	out.append(["append", [ap, ap2, fi, [1, 5, 3].max(), [1, 5, 3].min(), [].max(), [2, 1.5].min(), ["b", "a"].max()]])
	out.append(["func", [z.filter(func(x): return x % 3 == 0), z.map(func(x): return x * 1.5), z.any(func(x): return x > 8), z.all(func(x): return x > 0), [].any(func(x): return true), [].all(func(x): return false), z.reduce(func(a, x): return a + x), z.reduce(func(a, x): return a + x, 100), [].reduce(func(a, x): return a + x), z.find_custom(func(x): return x > 4)]])
	# 回している間に伸びる配列
	var gr := [1, 2, 3]
	var seen := []
	for x in gr:
		seen.append(x)
		if x < 3 and gr.size() < 8:
			gr.append(x + 10)
	var cnt := 3
	var loops := 0
	for _x in cnt:
		cnt += 1
		loops += 1
	var back := []
	for x in range(10, 0, -3):
		back.append(x)
	for x in range(2, 4):
		back.append(x)
	for x in range(3):
		back.append(x)
	out.append(["loops", [seen, loops, cnt, back, range(5), range(1, 10, 4), range(5, 1), range(3, -3, -2)]])
	var typed: Array[int] = [1, 2, 3]
	var pk := PackedInt32Array([5, 3, 1])
	pk.append(4)
	pk.sort()
	pk[0] = 77
	var ps: PackedStringArray = ["b", "a"]
	ps.sort()
	out.append(["typed", [typed, pk, Array(pk), pk.size(), pk.has(4), ps, Array(ps), ",".join(ps), pk.duplicate() == pk, typeof(pk), typeof(typed), pk.find(77), pk.slice(1, 3)]])
	var b := [1, 3, 3, 5, 9]
	out.append(["bsearch", [b.bsearch(3), b.bsearch(3, false), b.bsearch(4), b.bsearch(10)]])
	out.append(["empty truth", [not [], not {}, not "", not 0, not 0.0, not null, not [0], not {"a": 0}, not "a", bool([1].size()), 1 if [] else 2, 1 if {} else 2, 1 if "x" else 2]])
	out.append(["get", [d1.get("b")[2].get("c"), d1.b[2].c, d1["b"][-1]["c"], list[4][1]]])
	return out
