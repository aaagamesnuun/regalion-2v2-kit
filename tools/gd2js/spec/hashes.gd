extends RefCounted
## hash() の値。ボットの指紋と、その値から作る乱数に使う。


static func run() -> Array:
	var out: Array = []
	for v in [[], [0], [1], [1, 2], [1.0], [0.0], [-1], [true], [null], ["a"], [""], [[]], [{}], {}, {"a": 1}, {1: "a"}, {"1": "a"}, {"a": {"b": [1, 2.5, "あ"]}}, [2147483648], [-2147483649], [1099511627776], [4096], [4095], [0.1], [-0.5], [1e300], ["日本語の文"], {"b": 1, "a": 2}, {"a": 2, "b": 1}]:
		out.append(["hash %s" % str(v), [v.hash(), hash(v), [v, v].hash()]])
	out.append(["hash mixed", [[1, "x", [2, {"k": -3}], 4.5, false].hash(), hash(5), hash("abc"), hash(1.5), hash(null), hash(true), [PackedInt32Array([1, 2, 3])].hash(), [PackedStringArray(["a", "b"])].hash(), [PackedInt32Array()].hash(), [PackedStringArray()].hash(), hash(PackedInt32Array([7]))]])
	var r := 5
	var big: Array = []
	for i in 300:
		r = (r * 1103515245 + 12345) & 0x7fffffff
		big.append(r if i % 3 else float(r) / 7.0)
	out.append(["hash big", [big.hash(), big.slice(0, 7).hash()]])
	return out
