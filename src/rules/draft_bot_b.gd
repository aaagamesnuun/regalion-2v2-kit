extends RefCounted
## ルールB（プール05）のドラフトのボット。札の強さの目安（pw）に、取った札との噛み合いを足して選ぶ。
## 見るもの：系統の揃い／レガリア札は取りすぎない（持っていない間は使えない）／ユニットが足りているか／罠と刻印の持ちすぎ。

const Cards = preload("cards.gd")


static func pick(pack: Array, picked: Array, rng, total: int = 24) -> int:
	var best := 0
	var best_s := -INF
	for i in pack.size():
		var s: float = score(String(pack[i]), picked, total) + float(rng.unit()) * 0.5
		if s > best_s:
			best_s = s
			best = i
	return best


## deck から抜く札の位置を count 個返す（噛み合わない・弱い札から）。
static func cut(deck: Array, count: int) -> Array:
	var order: Array = []
	for i in deck.size():
		var rest := deck.duplicate()
		rest.remove_at(i)
		order.append([score(String(deck[i]), rest, deck.size()), i])
	order.sort_custom(func(a, b): return a[0] < b[0])
	var out: Array = []
	for k in mini(count, order.size()):
		out.append(order[k][1])
	return out


static func score(cid: String, picked: Array, total: int) -> float:
	var c: Dictionary = Cards.get_card(cid)
	var s: float = c.pw
	var lines := {}
	var kinds := {"m": 0, "s": 0, "t": 0, "e": 0}
	var reg := 0
	var same := 0
	for id in picked:
		var d: Dictionary = Cards.get_card(id)
		if String(d.line) != "":
			lines[d.line] = int(lines.get(d.line, 0)) + 1
		kinds[d.kind] = int(kinds[d.kind]) + 1
		if bool(d.get("reg", false)):
			reg += 1
		if id == cid:
			same += 1
	var n := picked.size()
	# 系統：同じ判を集めるほど欲しくなる（上位2系統まで）
	var line: String = c.line
	if line != "":
		var top: Array = lines.keys()
		top.sort_custom(func(a, b): return int(lines[a]) > int(lines[b]))
		var have := int(lines.get(line, 0))
		if top.size() <= 2 or top.find(line) < 2:
			s += minf(0.18 * have, 0.9)
		elif n > total / 3:
			s -= 0.3
	# レガリア札：デッキの3割ほどまで
	if bool(c.get("reg", false)):
		if reg >= total * 3 / 10:
			s -= 0.9
		elif reg < total / 6 and n > total / 3:
			s += 0.3
	# 種類の釣り合い
	match String(c.kind):
		"m":
			if n >= total / 2 and int(kinds.m) < n / 2:
				s += 0.6
		"t":
			if int(kinds.t) >= 4:
				s -= 0.8
		"e":
			if int(kinds.e) >= 3:
				s -= 0.8
		"s":
			if int(kinds.s) * 3 > n + 4:
				s -= 0.5
	if c.kind != "m" and n >= total / 2 and int(kinds.m) < n * 2 / 5:
		s -= 0.6
	# 同じ刻印・同じ罠の3枚目は要らない
	if same >= 2 and c.kind != "m":
		s -= 0.4
	return s
