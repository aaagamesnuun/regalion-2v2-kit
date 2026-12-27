extends RefCounted
## とどめ専用の探し方（bot_max.gd が使う）。値打ちではなく「いま動ける駒が全部王を殴ったあとの、敵の命」が小さい順に局面を残す。
## begin → step（true まで）→ seq。見つからなければ seq は空。find は一度に全部。
## 山の順・乱数は知らないので、呼ぶ側が先に自分たちの山を切り直し、乱数を替えておくこと（bot_yomi.begin と同じ）。

const Game = preload("game.gd")
const Cards = preload("cards.gd")
const Ext = preload("ext.gd")
const Bot = preload("bot.gd")


## 駒の番号と並びを見ない指紋（攻撃済みか・マナの残りまで含めて同じ盤なら同じ数）。
static func canon(g) -> int:
	var h: Array = []
	for k in g.s:
		if not ["rng", "teams", "seats", "uid"].has(String(k)):
			h.append([k, g.s[k]])
	for t in 2:
		var tm: Dictionary = g.s.teams[t]
		for k in tm:
			if String(k) != "board":
				h.append([k, tm[k]])
		var us: Array = []
		for u in tm.board:
			var v: Dictionary = (u as Dictionary).duplicate()
			v.erase("uid")
			us.append(v.hash())
		us.sort()
		h.append(us)
	for st in g.s.seats:
		for k in st:
			match String(k):
				"hand":
					var c: Array = (st.hand as Array).duplicate()
					c.sort()
					h.append(c)
				"deck":
					h.append((st.deck as Array).size())
				_:
					h.append([k, st[k]])
	return h.hash()


static func _wall(u: Dictionary) -> bool:
	for k in Ext._kw_taunt:
		if (u.kw as Array).has(k):
			return true
	return false


## いま動ける駒が全部王を殴ったあとの敵の命の見積もり（守護は、弱い駒から順に当てて割る）。
static func left_after_swing(g, team: int) -> int:
	var foe := 1 - team
	var hits: Array = []
	for u in g.board(team):
		if int(u.atk) <= 0 or g.attack_targets(int(u.owner), int(u.uid)).is_empty():
			continue
		for _n in maxi(1, Ext.max_attacks(g, u, 1) + int(u.get("extra", 0)) - int(u.get("attacks", 0))):
			hits.append(int(u.atk))
	hits.sort()
	for u in g.board(foe):
		if not _wall(u):
			continue
		var need := int(u.hp)
		while need > 0 and not hits.is_empty():
			need -= int(hits.pop_front())
		if bool(u.tough) and not hits.is_empty():
			hits.pop_front()
	var sum := 0
	for n in hits:
		sum += int(n)
	return int(g.s.teams[foe].life) - sum


## 一度に全部探す（試験・道具用）。
static func find(g0, seats_: Array, width_: int = 40, limit_: int = 3000, depth_: int = 16) -> Dictionary:
	var me = load("res://src/tag/bot_lethal.gd").new()
	me.begin(g0, seats_, width_, limit_, depth_)
	while not me.step():
		pass
	return {"seq": me.seq, "tried": me.tried}


var seq: Array = []          # 見つけた手順（無ければ空）
var tried := 0
var _team := 0
var _seats: Array = []
var _width := 40
var _limit := 3000
var _depth := 16
var _layer: Array = []
var _next: Array = []
var _seen := {}
var _i := 0
var _si := 0


func begin(g0, seats_: Array, width_: int, limit_: int, depth_: int = 16) -> void:
	seq = []
	tried = 0
	_team = Game.team_of(int(seats_[0]))
	_seats = seats_
	_width = width_
	_limit = limit_
	_depth = depth_
	_layer = [{"g": g0, "seq": []}]
	_next = []
	_seen = {}
	_i = 0
	_si = 0


## 1つの局面の1席ぶん進める。終わったら true（画面を止めないように、少しずつ呼べる）。
func step() -> bool:
	if _i >= _layer.size():
		_depth -= 1
		if _next.is_empty() or tried >= _limit or _depth <= 0:
			return _end([])
		_next.sort_custom(func(x, y): return int(x.left) < int(y.left) if int(x.left) != int(y.left) else float(x.v) > float(y.v))
		_layer = _next.slice(0, _width)
		_next = []
		_i = 0
	var node: Dictionary = _layer[_i]
	var seat := int(_seats[_si])
	_si += 1
	if _si >= _seats.size():
		_si = 0
		_i += 1
	for a in Bot.actions(node.g, seat):
		if tried >= _limit:
			return _end([])
		var c = node.g.clone()
		if not Bot.apply(c, a):
			continue
		Bot.settle(c, false)
		tried += 1
		if bool(c.s.over):
			if int(c.s.winner) == _team:
				return _end(node.seq + [a])
			continue
		var k: int = canon(c)
		if _seen.has(k):
			continue
		_seen[k] = true
		_next.append({"g": c, "seq": node.seq + [a], "left": left_after_swing(c, _team), "v": Bot.evaluate(c, _team)})
	return false


func _end(found: Array) -> bool:
	seq = found
	_layer = []
	_next = []
	_seen = {}
	return true
