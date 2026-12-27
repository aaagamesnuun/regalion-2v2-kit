extends RefCounted
## OS の数学ライブラリに任せている関数。Godot（このPC）と最後の桁まで同じか。


static func run() -> Array:
	var out: Array = []
	var q := 4242
	for k in 40:
		var row: Array = []
		for _i in 50:
			q = (q * 1103515245 + 12345) & 0x7fffffff
			var x := (float(q) / 2147483647.0 - 0.5) * (0.1 if k < 5 else (4.0 if k < 25 else 60.0))
			row.append(tanh(x))
			row.append(exp(x * 0.5))
			row.append(log(absf(x) + 0.0001))
			row.append(pow(absf(x), 0.37))
		out.append(["ul %d" % k, row])
	out.append(["edge", [tanh(0.0), tanh(1e-9), tanh(-1e-20), tanh(25.0), tanh(-400.0), exp(0.0), exp(1.0), exp(-745.0), exp(-800.0), exp(709.0), exp(1000.0), log(1.0), log(2.0), log(10.0), log(0.0), log(1e-300), log(0.9999999), log(1.0000001)]])
	return out
