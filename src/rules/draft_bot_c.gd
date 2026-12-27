extends RefCounted
## ルールC（プール06）のドラフトのボット。札の強さの目安（pw）に、取った札との噛み合いを足して選ぶ。
## 見るもの：系統の揃い／コスト2は取りすぎない（持っていない間は出しにくい。ゴールドの札があれば少し増やせる）
## ／ユニットが足りているか／罠と刻印の持ちすぎ／戴冠の札どうし。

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


## いま出すとゴールドが増える・毎手番増える札か。
static func is_gold(c: Dictionary) -> bool:
	for e in c.get("play", []):
		if String(e.do) == "gold" or String(e.do) == "next_gold":
			return true
	for kind in c.get("on", {}):
		for e in c.on[kind]:
			if String(e.do) == "gold":
				return true
	return false


static func score(cid: String, picked: Array, total: int) -> float:
	var c: Dictionary = Cards.get_card(cid)
	var s: float = c.pw
	if bool(c.get("no_block", false)):
		s -= 0.3
	var lines := {}
	var kinds := {"m": 0, "s": 0, "t": 0, "e": 0}
	var two := 0
	var gold := 0
	var crowned := 0
	for id in picked:
		var d: Dictionary = Cards.get_card(id)
		if String(d.line) != "":
			lines[d.line] = int(lines.get(d.line, 0)) + 1
		kinds[d.kind] = int(kinds[d.kind]) + 1
		if int(d.cost) >= 2:
			two += 1
		if is_gold(d):
			gold += 1
		if String(d.text).contains("戴冠"):
			crowned += 1
	if String(c.get("pool", "")) == "g":
		var sleepers := 0
		var bells := 0
		for id in picked:
			var d: Dictionary = Cards.get_card(id)
			if (d.kw as Array).has("slumber"):
				sleepers += 1
			if String(d.text).contains("起こす"):
				bells += 1
		if (c.kw as Array).has("slumber"):
			s += minf(0.2 * bells, 0.6) - 0.5
		if String(c.text).contains("起こす"):
			s += minf(0.2 * sleepers, 0.6)
	if String(c.get("pool", "")) == "i":
		var rats := 0
		var hunters := 0
		for id in picked:
			var d: Dictionary = Cards.get_card(id)
			if String(d.text).contains("鼠"):
				rats += 1
			if (d.kw as Array).has("hunt"):
				hunters += 1
		if c.has("aura") and (c.aura.has("rat_kw") or c.aura.has("rat_hp")):
			s += minf(0.12 * rats, 0.6)
		if (c.kw as Array).has("poison") or String(c.text).contains("猛毒を与える"):
			s += minf(0.1 * hunters, 0.4)
		if int(c.get("trap_limit", 0)) > 0:
			s += minf(0.15 * int(kinds.t), 0.5)
	var n := picked.size()
	# 系統：同じ判を集めるほど欲しくなる（上位2系統まで）
	var line: String = c.line
	if line != "":
		var top: Array = lines.keys()
		top.sort_custom(func(a, b): return int(lines[a]) > int(lines[b]))
		var have := int(lines.get(line, 0))
		if top.size() <= 2 or top.find(line) < 2:
			s += minf(0.16 * have, 0.8)
		elif n > total / 3:
			s -= 0.3
	# コスト2：デッキの2割ほどまで（ゴールドの札があれば1枚ずつ余分に持てる）
	if int(c.cost) >= 2:
		var room: int = total / 5 + mini(gold, 2)
		if two >= room:
			s -= 1.0
		elif two >= room - 1:
			s -= 0.3
	if is_gold(c):
		s += minf(0.2 * two, 0.6)
	if String(c.text).contains("戴冠"):
		s += minf(0.08 * crowned, 0.3)
	# 種類の釣り合い
	match String(c.kind):
		"m":
			if n >= total / 2 and int(kinds.m) < n * 11 / 20:
				s += 0.6
		"t":
			if int(kinds.t) >= 3:
				s -= 0.8
		"e":
			if int(kinds.e) >= 3:
				s -= 0.8
		"s":
			if int(kinds.s) * 3 > n + 4:
				s -= 0.5
	if c.kind != "m" and n >= total / 2 and int(kinds.m) < n * 9 / 20:
		s -= 0.6
	return s
