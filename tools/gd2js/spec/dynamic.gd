extends RefCounted
## 種類が書いた時点で決まらない値（辞書や配列から取り出したもの）での計算と呼び出し。


static func pass_through(x):
	return x


static func truth(x) -> int:
	return 1 if x else 0


static func run() -> Array:
	var out: Array = []
	var box := {"a": [3, 1, 2], "d": {"k": 1, 7: "seven", "l": [1, {"m": 2.0}]}, "s": "a,b,c", "i": 7, "f": 2.0, "h": 2.5, "b": true, "n": null, "e": [], "o": {}, "z": ""}
	var ts: Array = []
	for k in box:
		ts.append([k, truth(box[k]), 1 if box[k] else 2, not box[k], bool(box[k]) if typeof(box[k]) in [1, 2, 3] else null, box[k] == null, box[k] != null, box[k] and true, box[k] or false])
	for v in [[], {}, "", 0, 0.0, -0.0, null, false, [0], {"a": 0}, "a", 1, 0.1, [[]]]:
		ts.append(truth(v))
		if v:
			ts.append("t")
		while not v:
			ts.append("f")
			break
	out.append(["truth", ts])
	var a = box.a
	var d = box.d
	var s = box.s
	out.append(["size", [a.size(), d.size(), s.length(), a.is_empty(), d.is_empty(), s.is_empty(), box.e.is_empty(), box.o.is_empty(), box.z.is_empty()]])
	out.append(["has", [a.has(3), a.has(3.0), d.has("k"), d.has(7), d.has("7"), 3 in a, 7 in d, "a" in s, "x" in d, a.has("k")]])
	out.append(["read", [a[0], a[-1], d["k"], d[7], d.l[1].m, d.get("k"), d.get("none", 5), d.get(7), s[2], d.l[-1]["m"], box["d"]["l"][0], box.get("a")[1]]])
	a.append(9)
	a.sort()
	a[0] = "first"
	a.insert(1, "ins")
	a.erase(2)
	d["new"] = 1
	d.k += 1
	d["k"] *= 2.5
	d.l[1].m -= 0.5
	d[7] += "!"
	d.erase("l")
	out.append(["write", [a, d, a.find("ins"), a.find("none"), a.count(9), d.keys(), d.values()]])
	var cp = a.duplicate()
	cp.reverse()
	var dc = d.duplicate(true)
	dc.clear()
	out.append(["copy", [cp, a, d, dc, a.slice(1, 3), cp.pop_back(), cp.pop_front(), cp.front(), cp.back(), cp, a.map(func(x): return str(x)), a.filter(func(x): return x is int), a.any(func(x): return x is String), a.hash() == a.duplicate().hash()]])
	out.append(["string", [s.split(","), s.begins_with("a"), s.contains("b"), s.substr(1, 2), s.replace(",", ""), s.find("b"), s.to_upper(), s + "d", "%s" % s, s == "a,b,c", s != "x", s.count(",")]])
	var i = box.i
	var f = box.f
	var h = box.h
	out.append(["calc", [i + 1, i - 1, i * 2, i / 2, i % 4, i + f, i * f, i / f, f + 1, f * f, f / 4, h - f, -i, -f, i << 1, i >> 1, i & 3, i | 8, i ^ 2, ~i, i ** 2, f ** 2]])
	out.append(["order", [i < 8, i > f, f <= 2, h >= 2.5, i == 7, i == 7.0, f == 2, f != 2.0, s < "b", [i] == [7], [f] == [2], [f] == [2.0], a == cp, d == d.duplicate()]])
	out.append(["convert", [int(i), int(f), int(h), float(i), str(i), str(f), str(h), str(box.n), bool(i), int(box.b), "%d %s" % [f, f], "%s" % h, "%.1f" % i, typeof(i), typeof(f), typeof(f * 1), typeof(i * 1.0), typeof(i / 2), typeof(f / 2)]])
	out.append(["math", [max(i, f), max(i, 3), min(i, f), min(f, 2), abs(-h), abs(-i), clamp(i, 1, 5), clamp(h, 0, 1), maxi(i, 3), maxf(f, 1), mini(i, 3), absi(-i), absf(-h), roundi(h), floori(h), ceili(h), lerpf(i, f, h), signi(-i), int(max(i, h))]])
	var fi: int = f
	var ff: float = i
	var fb: bool = i
	fi += h
	ff += i
	out.append(["typed", [fi, ff, fb, typeof(fi), typeof(ff), typeof(fb), [ff], {"x": ff}]])
	var fn = func(x, y = 2): return [x, y]
	var fs := {"f": fn, "g": func(): return 5}
	out.append(["callable", [fn.call(1), fn.call(1, 3), fs.f.call("q"), fs.g.call(), fn.callv([8, 9]), fn.bind(7).call(6), fs.g.is_valid(), fn == fn]])
	var acc: Array = []
	for x in pass_through([1, "b", null]):
		acc.append(x)
	for x in pass_through({"p": 1, 3: 2}):
		acc.append(x)
	for x in pass_through("añ"):
		acc.append(x)
	for x in pass_through(3):
		acc.append(x)
	out.append(["loop", acc])
	var nest = {"a": {"b": {"c": [0, 1]}}}
	nest.a.b.c[1] += 5
	nest["a"]["b"]["d"] = nest.a.b.c.size()
	nest.a.b.c.append(nest.a.b.d * 2)
	nest.a.b.merge({"c": "keep", "e": 1})
	out.append(["nest", [nest, nest.a.b.has("d"), nest.a.b.keys(), nest.a.has("zz"), nest.a.b.get_or_add("q", []), nest.a.b.q.is_empty()]])
	return out
