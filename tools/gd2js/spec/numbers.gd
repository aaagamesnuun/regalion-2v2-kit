extends RefCounted
## 数の計算と書き方。Godot と JS で同じ答えになるか（check.mjs の spec の段が両方で動かして比べる）。
## どの spec も static func run() が [[名前, 値], …] を返す。足したいことは1行で足す。

const VALS := [0.0, 1.0, -1.0, 0.5, -0.5, 1.5, 2.5, -2.5, 0.1, 0.2, 0.30000000000000004, 1e-5, 1.0e-10, 123456789.0, 1e15, 1e16, 1e20, 3.14159265358979, -7.25, 99999.99999, 0.045, 1.005, 2.675, 1234567.891, 100.0, 33.3333333333333]
const INTS := [0, 1, -1, 2, 7, -7, 10, 255, 256, 65535, 65536, 2147483647, -2147483648, 2147483648, 4294967295, 4294967296, 1099511627776, -1099511627777, 9007199254740991]


static func seven() -> int:
	return 7


static func half() -> float:
	return 0.5


static func to_i(x: int) -> int:
	return x


static func to_f(x: float) -> float:
	return x


static func run() -> Array:
	var out: Array = []
	# 整数の割り算は 0 へ向けて切り捨て。小数が混ざれば小数
	for a in [7, -7, 0, 1, 100, -100]:
		for b in [2, -2, 3, -3, 7]:
			out.append(["div %d %d" % [a, b], [int(a) / int(b), a / b, float(a) / int(b), int(a) / float(b), int(a) % int(b), posmod(a, b)]])
	out.append(["div static", [seven() / 2, seven() / 2.0, seven() * half(), 5 / 2, 5 / 2.0, -5 / 2, 1 / 3 * 3]])
	var i := 9
	i /= 2
	var f := 9.0
	f /= 2
	var v = 9
	v /= 2
	var w = 9
	w /= 2.0
	out.append(["op=", [i, f, v, w]])
	i = 7
	i *= 1.5
	i += 0.9
	i -= 0.5
	out.append(["int op= float", i])
	var fi: float = 3
	var unk = fi
	out.append(["float keeps", [fi, unk, fi == 3, unk == 3, [fi] == [3], [fi] == [3.0], fi + 1, unk + 1, unk * 2, str(fi), typeof(fi), typeof(unk)]])
	out.append(["param conv", [to_i(3.99), to_i(-3.99), to_f(3), to_i(true), to_f(true)]])
	for n in INTS:
		var x := int(n)
		out.append(["int %d" % n, [x, str(x), x >> 1, x >> 3, x & 0xff, x & 0x7fffffff, x ^ 5, ~x, -x, absi(x), signi(x), float(x)]])
		if absi(x) < 4294967296:
			out.append(["int up %d" % n, [x << 1, x | 1024, x * 3, x + 1, x - 1, x * x if absi(x) < 65536 else 0]])
	# 線形合同の乱数（64bit の積の下位だけを使う）
	var r := 1
	var rs: Array = []
	for _k in 40:
		r = (r * 1103515245 + 12345) & 0x7fffffff
		rs.append((r >> 8) % 1000)
		r = (r * 69069 + 40503) & 0x7fffffff
		rs.append(r)
	out.append(["lcg", rs])
	var h := 5381
	for c in "こんにちは world":
		h = ((h << 5) + h + ord(c)) & 0xffffffff
	out.append(["lcg 32", [h, (h * 33) & 0xffff, (h ^ 0x55aa55aa) & 0x7fffffff, ((h & 0xffff) * 65537 + 3) & 0xffffffff, (-h * 7) & 0x7fffffff]])
	out.append(["pow", [2 ** 10, 3 ** 4, (-2) ** 3, 2.0 ** 0.5, 2 ** 0.5, 2 ** -1, 1 ** -5, pow(2, 3), pow(2.0, -1.0)]])
	for x in VALS:
		var y := float(x)
		out.append(["str %d" % out.size(), [str(y), "%s" % y, "%s" % [y], str([y, {"a": y}]), y, "%.1f|%.2f|%.3f|%.0f|%f" % [y, y, y, y, y], "%8.2f|%-8.1f|%08.3f|%+.1f" % [y, y, y, y]]])
		if absf(y) < 1e15:
			out.append(["round %d" % out.size(), [int(y), roundi(y), floori(y), ceili(y), round(y), floor(y), ceil(y), roundf(y), floorf(y), ceilf(y), "%d" % y, "%d|%5d|%-5d|%05d|%+d" % [y, y, y, y, y]]])
		out.append(["math %d" % out.size(), [absf(y), signf(y), sqrt(absf(y)), clampf(y, -1.0, 2.0), minf(y, 0.3), maxf(y, 0.3), fmod(y, 0.7), fposmod(y, 0.7), is_equal_approx(y, y + 0.000001), is_zero_approx(y), -y, y * y, y - 0.1]])
	out.append(["%d %s", ["%d%%" % 50, "%s と %s" % ["a", 3], "%x %X %o" % [255, 255, 8], "%c%c" % ["あ", 65], "%3d|%-3d|%03d|%+d" % [5, 5, 5, 5], "%5s|%-5s|" % ["ab", "ab"], "%*d" % [4, 7], "%s" % [[1, "b", 2.0]], "%s" % null, "%s %s" % [true, null], "%-3s." % "あ", "%d" % 3.99, "%d" % -3.99, "%.2f" % 2]])
	out.append(["mix math", [max(1, 2), max(1, 2.5), max(1.0, 1), min(3, 1, 2), min(2.0, 2), clamp(5, 1, 3), clamp(5.0, 1, 3), clamp(2, 1.0, 3.0), abs(-3), abs(-3.0), abs(-3.5), sign(-2), sign(-2.5), sign(0), floor(2), ceil(2.1), round(-2.5), maxi(3, -1), mini(3, -1), clampi(9, 0, 5), wrapi(7, 0, 5), wrapi(-1, 0, 5)]])
	var un = 2.5
	var ui = 2
	var ub = true
	out.append(["variant math", [un + ui, un * ui, ui / 2, ui / 4, un / ui, ui - un, -un, -ui, ui % 2, un < ui, un > ui, ui == 2.0, un == 2.5, int(un), float(ui), bool(ui), bool(0.0), int(ub), int("12"), int("-3x4"), float("2.5"), float("1e3"), float("abc"), int("1.9"), "7".to_int(), "7.5".to_float(), ui * 1.0, ui + 0.0]])
	var ls: Array = []
	var q := 777
	for _k in 200:
		q = (q * 1103515245 + 12345) & 0x7fffffff
		var a := float(q % 20011) / 777.0 - 12.0
		q = (q * 1103515245 + 12345) & 0x7fffffff
		var b := float(q % 20011) / 991.0 - 9.0
		q = (q * 1103515245 + 12345) & 0x7fffffff
		var t := float(q % 1000) / 1000.0
		ls.append([lerpf(a, b, t), lerp(a, b, t), a * t + b, a / b, sqrt(absf(a * b)), str(a * b), "%.1f" % a, roundi(a * 10.0), a - b * t])
	out.append(["lerp", ls])
	out.append(["compare", [1 == 1.0, 1 < 1.5, "a" < "b", "あ" < "い", "a" < "ab", "Z" < "a", [1, 2] < [1, 3], [1, 2] < [1, 2, 0], true == true, "1" == "1", 0.1 + 0.2 == 0.3, is_equal_approx(0.1 + 0.2, 0.3)]])
	out.append(["consts", [PI, TAU, INF > 1.0, -INF < 0.0, is_nan(NAN), is_inf(INF), is_finite(1.0)]])
	return out
