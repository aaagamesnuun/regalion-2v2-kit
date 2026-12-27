extends RefCounted
## ドラフトのボット。札の強さの目安（pw）に、取った札との噛み合い（系統・キーワード・マナの山）を足して選ぶ。

const Cards = preload("cards.gd")

## キーワードを数える札・強める札：その札 → 欲しいキーワード
const WANTS := {"ks05": "guard", "ks07": "guard", "yu05": "snipe", "yu09": "snipe", "dk07": "poison",
	"ki08": "charge", "ky07": "frenzy"}


## pack から1枚選んで位置を返す。picked＝これまでに取った札、total＝最終的に取る枚数。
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
	var kws := {}
	var spells := 0
	var heavy := 0
	var cheap := 0
	for id in picked:
		var d: Dictionary = Cards.get_card(id)
		if String(d.line) != "":
			lines[d.line] = int(lines.get(d.line, 0)) + 1
		for k in d.kw:
			kws[k] = int(kws.get(k, 0)) + 1
		if d.kind == "s":
			spells += 1
		if int(d.cost) >= 5:
			heavy += 1
		if d.kind == "m" and int(d.cost) <= 3:
			cheap += 1
	# 系統：同じ判を集めるほど欲しくなる（上位2系統まで）
	var line: String = c.line
	if line != "":
		var top: Array = lines.keys()
		top.sort_custom(func(a, b): return int(lines[a]) > int(lines[b]))
		var have := int(lines.get(line, 0))
		if top.size() <= 2 or top.find(line) < 2:
			s += minf(0.2 * have, 1.0)
		elif picked.size() > total / 3:
			s -= 0.35
	# キーワードの揃い
	for k in c.kw:
		if int(kws.get(k, 0)) >= 2:
			s += 0.15
	if WANTS.has(cid):
		s += minf(0.3 * int(kws.get(WANTS[cid], 0)), 1.2) - 0.3
	# マナの山と手下の数
	var n := picked.size()
	if c.kind == "s" and spells * 3 > n + 3:
		s -= 0.6
	if int(c.cost) >= 5 and heavy >= maxi(3, total / 5):
		s -= 0.7
	if c.kind == "m" and int(c.cost) <= 3 and n >= total / 2 and cheap < total / 4:
		s += 0.5
	return s
