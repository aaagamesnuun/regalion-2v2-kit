extends RefCounted
## 満潮のシミュレーションで、実際に引いた札と浮上の結果を数える。

const Cards = preload("res://src/tag/cards.gd")
const SHOWCASE := ["nu177", "nu178", "nu179", "nu180", "nu181", "nu182", "nu183", "nu184", "nu191"]

var turns: Array = []
var results: Array = []
var first_wins := 0
var draws := 0
var opening_wins := 0
var early_opening_wins := 0
var link_plays := 0
var links := 0
var rise := {}      # 札 → [場に出た、定時の浮上、先に倒れた、追加の浮上]
var hand := {}      # 札 → [勝った試合、手札に来た試合、出せた試合、出して勝った試合]（各チーム）
var rarity := {}
var showcase := {}  # 札 → [マナに届いた試合、そのうち出した、勝った、出して勝った]
var affordable := [{}, {}]


func watch_mana(g, seats: Array) -> void:
	for seat in seats:
		var mana: int = g.mana_for(seat)
		for raw in g.s.seats[seat].hand:
			var cid := Cards.base_of(String(raw))
			if SHOWCASE.has(cid) and mana >= int(Cards.get_card(String(raw)).cost):
				affordable[seat / 2][cid] = true


func collect(g, opening: Array, seed_v: int, game: int) -> void:
	var winner := int(g.s.winner)
	turns.append(int(g.s.turn_no))
	results.append([seed_v, game, int(g.s.first), winner])
	first_wins += int(winner == int(g.s.first))
	draws += int(winner < 0)
	opening_wins += int(winner == 0)
	early_opening_wins += int(winner == 0 and int(g.s.turn_no) <= 10)
	var pending := {}
	var seen := [{}, {}]
	var played := [{}, {}]
	for seat in 4:
		for cid in opening[seat]:
			_seen(seen[seat / 2], String(cid))
	for e in g.events:
		match String(e.t):
			"draw":
				_seen(seen[int(e.seat) / 2], String(e.cid))
			"play":
				var cid := Cards.base_of(String(e.cid))
				played[int(e.seat) / 2][cid] = true
				link_plays += int(Cards.has_link(Cards.get_card(cid)))
			"link":
				links += 1
			"summon":
				var cid := Cards.base_of(String(e.cid))
				if Cards.get_card(cid).has("rise"):
					pending[int(e.uid)] = cid
					var counts: Array = rise.get_or_add(cid, [0, 0, 0, 0])
					counts[0] += 1
			"rise":
				var cid := Cards.base_of(String(e.cid))
				var counts: Array = rise.get_or_add(cid, [0, 0, 0, 0])
				if bool(e.extra):
					counts[3] += 1
				elif pending.erase(int(e.uid)):
					counts[1] += 1
			"die":
				var uid := int(e.uid)
				if pending.has(uid):
					rise[pending[uid]][2] += 1
					pending.erase(uid)
			"bounce", "eat", "morph":
				pending.erase(int(e.uid))
	if winner < 0:
		return
	for team in 2:
		for cid in seen[team]:
			for counts in [hand.get_or_add(cid, [0, 0, 0, 0]), rarity.get_or_add(Cards.rarity(cid), [0, 0, 0, 0])]:
				counts[0] += int(winner == team)
				counts[1] += 1
				counts[2] += int(played[team].has(cid))
				counts[3] += int(played[team].has(cid) and winner == team)
			if affordable[team].has(cid):
				var counts: Array = showcase.get_or_add(cid, [0, 0, 0, 0])
				counts[0] += 1
				counts[1] += int(played[team].has(cid))
				counts[2] += int(winner == team)
				counts[3] += int(played[team].has(cid) and winner == team)


func _seen(seen: Dictionary, raw: String) -> void:
	var cid := Cards.base_of(raw)
	if not bool(Cards.get_card(cid).get("token", true)):
		seen[cid] = true


func data() -> Dictionary:
	turns.sort()
	var median := 0.0
	if not turns.is_empty():
		median = 0.5 * float(int(turns[(turns.size() - 1) / 2]) + int(turns[turns.size() / 2]))
	return {"games": turns.size(), "first": first_wins, "draws": draws, "median": median,
		"early5": turns.filter(func(turn): return turn <= 5).size(),
		"early10": turns.filter(func(turn): return turn <= 10).size(),
		"opening_wins": opening_wins, "early_opening_wins": early_opening_wins,
		"links": [links, link_plays], "rise": rise, "hand": hand, "rarity": rarity, "showcase": showcase, "results": results}
