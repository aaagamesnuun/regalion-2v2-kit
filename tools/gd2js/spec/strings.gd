extends RefCounted
## 文字列。


static func run() -> Array:
	var out: Array = []
	var s := "abcあいう,def,,x"
	out.append(["basic", [s.length(), s.is_empty(), "".is_empty(), s.begins_with("ab"), s.ends_with("x"), s.contains("あい"), s.find("い"), s.find("zz"), s.find("d", 8), s.find("d", 9), s.rfind(","), s.count(","), s[0], s[3], s[-1], "" == ""]])
	out.append(["cut", [s.substr(2), s.substr(2, 3), s.substr(0, 100), s.substr(50), s.left(4), s.left(-3), s.right(4), s.right(-3), s.left(0), s.right(100), s.substr(3, 0), s.substr(3, -1)]])
	out.append(["split", [s.split(","), s.split(",", false), s.split(",", true, 1), s.split(",", false, 2), "".split(","), "".split(",", false), "a".split(","), ",".split(","), ",a,".split(",", false), "a--b--".split("--"), "abc".split("")]])
	out.append(["join", ["、".join(["a", "b"]), "".join([]), "-".join(["x"]), ",".join("a b c".split(" "))]])
	out.append(["change", [s.replace(",", "、"), s.replace("zz", "y"), "aaa".replace("aa", "b"), "abc".trim_prefix("ab"), "abc".trim_suffix("bc"), "abc".trim_prefix("x"), "a:b:c".get_slice(":", 1), "a:b".get_slice(":", 5), "a:b".get_slice(":", -1), "ab".get_slice(":", 0), "ab".get_slice(":", 3), "::".get_slice(":", 1), "  a b \n".strip_edges(), " a ".strip_edges(true, false), " a ".strip_edges(false, true), "xxaxx".rstrip("x"), "xxaxx".lstrip("x"), "ab".repeat(3), "abc".reverse(), "ac".insert(1, "b"), "Ab".to_upper(), "Ab".to_lower()]])
	out.append(["pad", ["7".lpad(3, "0"), "7".lpad(3), "7".rpad(3, "."), "abc".lpad(2), "7".pad_zeros(3), "-7".pad_zeros(3), "3.5".pad_zeros(2), "あ".lpad(3, "い")]])
	out.append(["num", ["12".to_int(), "-12".to_int(), "a1b2".to_int(), "".to_int(), "1.5".to_float(), "-.5".to_float(), "12".is_valid_int(), "+3".is_valid_int(), "1.0".is_valid_int(), "".is_valid_int(), "1.5".is_valid_float(), "x".is_valid_float(), "-1".is_valid_int()]])
	out.append(["str", [str(1, "a", 2.0, null, true), str([1, "a", null, true, 2.0, [3]]), str({"a": "x", 1: [1], "n": {}}), str([]), str({}), str("a\"b"), str(["a\"b\n"]), str(PackedStringArray(["a"])), str(PackedInt32Array([1, 2])), str(-0.0), str(1e100), str(123456789012345678.0)]])
	out.append(["json", [JSON.stringify({"b": 1, "a": [1, 2.0, 0.1, "x\"y\n", null, true], 3: {"k": {}}}), JSON.stringify([]), JSON.stringify({"b": 1, "a": 2}, "", false), JSON.stringify({"b": [1, {"c": 2}], "a": {}}, "  "), JSON.stringify("あ\t/\\"), JSON.stringify([1.5, 100.0, 1e20, 1e-7, 123456.789, 1.0 / 3.0, 2.0 / 3.0 * 100.0, -0.1])]])
	out.append(["md5", ["".md5_text(), "abc".md5_text(), "あいう".md5_text(), JSON.stringify({"a": 1}).md5_text().substr(0, 8)]])
	out.append(["hash", ["".hash(), "abc".hash(), "あいう".hash(), "abc".hash() % 100]])
	out.append(["compare", ["a" == "a", "a" != "b", "b" > "a", "a" <= "a", "ab" < "abc", "あ" > "z", "a" + "b" == "ab"]])
	var cs: Array = []
	for c in "aあb":
		cs.append(c)
	out.append(["chars", [cs, char(12354), ord("あ"), "a" in "abc", "x" in "abc", "%s" % "い"]])
	# 空の文字列を探す・足す、範囲の外から探す
	var e := ""
	var ev = "" if out.size() > 0 else "x"
	out.append(["empty", [e in s, s.contains(e), e.contains(e), ev in s, e in ([s] as Array)[0], ev in ([s] as Array)[0], s.find(e), s.rfind(e), s.count(e), s.replace(e, "x"), s.begins_with(e), s.ends_with(e), "abc".trim_prefix(e), "abc".trim_suffix(e), "abc".trim_suffix("abc"), "abc".lstrip(e), "abc".rstrip(e), "abc".lpad(5, e), "abc".insert(1, e), "abc".insert(-1, "x"), "abc".insert(9, "x"), e.split(e), e.reverse(), e.repeat(3), e.left(2), e.right(-1), e.substr(0), e.strip_edges(), e.pad_zeros(3), e.lpad(2, "ab")]])
	out.append(["findat", ["abcabc".rfind("abc", 5), "abcabc".rfind("abc", 3), "abcabc".rfind("abc", 2), "abcabc".rfind("bc", -3), "abcabc".find("bc", -3), "abcabc".find("bc", 9), "abcabc".find("bc", 4), "abcabc".rfind("c", 5), "abcabc".rfind("c", 6), "aaaa".count("aa"), "ab".find("abc"), "ab".rfind("abc")]])
	out.append(["toint", ["0-5".to_int(), "--5".to_int(), "5-5".to_int(), "-0".to_int(), "1 2".to_int(), "あ3".to_int(), "-3.9".to_int(), ".5".to_int(), int("-7x"), int(""), "+4".to_int(), "1e3".to_int()]])
	var nums := ["1e3", "1.5e-3", "1.5e", "1.5e+", "-", "", " 7.25x", "1.2.3", ".5", "5.", "3.14159265358979323846", "0.1234567890123456789", "123456789012345678901234567890", "1e-310", "1E22", "1e23", "-0", "abc", "\t-2", "+.5e2", "0.1", "0.3", "1234.5678e-10", "9007199254740993", "e5", ".", "1e5.", "1e5+", "00012.50"]
	for x in nums:
		out.append(["float " + x, [x.to_float(), float(x), x.is_valid_float(), x.is_valid_int()]])
	out.append(["literal", [3.14159265358979323846, 0.12345678901234567891, 2.718281828459045, 1.7976931348623157e308, 123456789.123456789123, 0.1, 1e23, 1.0e-7, 9007199254740993.0, 0.30000000000000004, 1_000.5, .25, 4.]])
	out.append(["case", ["éωжa1ｚ".to_upper(), "ÉΩЖA1Ｚ".to_lower(), "ΑΣ".to_lower(), "あア漢".to_upper(), "ǅ".to_upper(), "ǅ".to_lower()]])
	var re := RegEx.create_from_string("(\\d+)体に(.+?)を")
	var m := re.search("敵2体に3ダメージを与える")
	out.append(["regex", [m.get_string(), m.get_string(1), m.get_string(2), m.get_start(), m.get_end(), re.search("なし") == null]])
	return out
