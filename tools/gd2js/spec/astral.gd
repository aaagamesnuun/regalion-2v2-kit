extends RefCounted
## U+FFFF を超える文字（絵文字や一部の漢字）。JS の文字列は2つ分に数えるので、別の道を通る。


static func run() -> Array:
	var out: Array = []
	var s := "a😀b𠮟c"
	var cs: Array = []
	for c in s:
		cs.append(c)
	out.append(["astral", [s.length(), s[1], s[3], s.substr(1, 2), s.left(2), s.right(2), s.find("b"), s.find("𠮟"), s.reverse(), cs, ord(s[1]), s.hash(), s.md5_text(), s.lpad(8, "."), s.split("b"), s.split(""), s.insert(2, "x"), "😀" < "ｱ", ["ｱ", "😀", "a"].max(), JSON.stringify(s), s.to_upper()]])
	return out
