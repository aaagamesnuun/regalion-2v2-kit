extends RefCounted
## 看取られた太陽の条件と効果。手番の覚えは team_turn、石は駒の flags に置く。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const COUNTS := {"count1": 1, "count2": 2, "count3": 3, "count4": 4, "count5": 5}
const OPS := ["stone", "vanish", "countplus", "always", "toss", "rampage", "swaphands"]
const WORDS := {
	"捧げる": "自分か相方の駒1体を選んで倒す。",
	"石にする": "場と守護に残る。起こしても攻撃できず、手札に戻ると元に戻る。",
	"居なかったことにする": "場から消す。倒れたときは起きず、墓にも入らない。",
	"味方の目配せが起きるたび": "味方の目配せの効果が終わるたびに起きる。",
	"この札を相方の手札に加える": "呪文を使い終わると相方の手札に入る。",
}


func pool_word() -> String:
	return "_mitori"


func trig_defs() -> Dictionary:
	var out := {"gaze": {"name": "目配せ", "mark": "目", "snapshot": true,
		"desc": "この手番に相方がすぐ前に手札から札を出していれば起きる。攻撃や効果で出た駒は関係ない。"}}
	for key in COUNTS:
		var n := int(COUNTS[key])
		var size := "%d体以上" % n if n == 5 else "ちょうど%d体" % n
		out[key] = {"name": "数え%d" % n, "mark": "一二三四五".substr(n - 1, 1), "snapshot": true,
			"desc": "出すとき、味方の駒が%sなら起きる。駒はこの札も含め、効果による増減の前に数える。" % size}
	return out


func words() -> Dictionary:
	return {"ops": OPS, "fx": ["each_gaze"]}


static func count_for(c: Dictionary, board_size: int, turn: Dictionary) -> int:
	# _active と途中の条件の覚えは、どちらも手札を出す直前に取る。
	return board_size + int(turn.get("countplus", 0)) + (1 if String(c.kind) == "m" else 0)


func cond(g, name: String, seat: int, c: Dictionary, _ctx: Dictionary) -> int:
	if name != "gaze" and not COUNTS.has(name):
		return -1
	if c.is_empty():
		return 0
	var team := F.team_of(seat)
	var turn: Dictionary = g.s.teams[team].get("turn", {}) if team == int(g.s.turn_team) else {}
	if bool(turn.get("always", false)):
		return 1
	if name == "gaze":
		return int(int(turn.get("last", -1)) == (seat ^ 1))
	var n := count_for(c, g.board(team).size(), turn)
	var want := int(COUNTS[name])
	return int(n >= want if want == 5 else n == want)


func played(g, seat: int, _c: Dictionary, _uid: int) -> void:
	if Cards.uses("gaze"):
		g.team_turn(F.team_of(seat))["last"] = seat


func triggered(g, name: String, seat: int, uid: int) -> void:
	if name != "gaze":
		return
	var team := F.team_of(seat)
	var turn: Dictionary = g.team_turn(team)
	turn["gazes"] = int(turn.get("gazes", 0)) + 1
	F.team(g, team, "each_gaze", uid)


func can_attack(_g, u: Dictionary) -> bool:
	return not bool(u.flags.get("stone", false))


func max_attacks(_g, u: Dictionary, n: int) -> int:
	return 0 if bool(u.flags.get("stone", false)) else n


func after_attack(g, u: Dictionary, target: int, killed: bool, _excess: int) -> void:
	var team := int(g.s.turn_team)
	if not killed or team != F.team_of(int(u.owner)) or not bool(g.s.teams[team].get("turn", {}).get("rampage", false)):
		return
	var victim: Dictionary = g.find_unit(target)
	if not victim.is_empty():
		victim["rampage_hit"] = int(u.uid)
		if victim.flags.has("real"):
			# 裏の駒は _reap が倒れたときの口を飛ばす。攻撃側の起きる効果は通す。
			died(g, victim, int(victim.get("last_hit", 0)))


func died(g, u: Dictionary, killer: int) -> void:
	# 撃破者は効果のダメージでも付く。通常攻撃で倒した相手だけを数える。
	if killer <= 0 or int(u.get("rampage_hit", 0)) != killer:
		return
	var attacker: Dictionary = g.find_unit(killer)
	if attacker.is_empty() or int(attacker.hp) <= 0:
		return
	var seat := int(attacker.owner)
	if F.team_of(seat) == int(g.s.turn_team) and F.team_of(int(u.owner)) != F.team_of(seat):
		g._run([["ready", "self"]], seat, killer, 0)


static func _hand_value(hand: Array) -> float:
	var total := 0.0
	for cid in hand:
		total += Cards.rate(String(cid))
	return total


func op(g, o: Array, seat: int, self_uid: int, picked: int) -> bool:
	match String(o[0]):
		"stone", "vanish":
			for uid in g._targets(String(o[1]), seat, self_uid, picked):
				var u: Dictionary = g.find_unit(int(uid))
				if u.is_empty():
					continue
				if String(o[0]) == "stone":
					u.flags["stone"] = true
					g._ev({"t": "kwfx", "uid": int(uid), "kw": "stone", "text": "石にする"})
				else:
					g.board(F.team_of(int(u.owner))).erase(u)
					g._ev({"t": "vanish", "uid": int(uid)})
					if g.tmp.has("vanished"):
						# ボットの写しで、倒した駒と消した駒を区別するための一手分。
						g.tmp.vanished.append(u)
		"countplus":
			var turn: Dictionary = g.team_turn(F.team_of(seat))
			turn["countplus"] = int(turn.get("countplus", 0)) + int(o[2])
		"always":
			g.team_turn(F.team_of(seat))["always"] = true
		"rampage":
			g.team_turn(F.team_of(seat))["rampage"] = true
		"swaphands":
			var mate := seat ^ 1
			var own: Array = g.s.seats[seat].hand
			var other: Array = g.s.seats[mate].hand
			g.s.seats[seat].hand = other
			g.s.seats[mate].hand = own
			if g.log_on:
				var viewer := int(g.tmp.get("hand_viewer", -1))
				if viewer == seat or viewer == mate:
					# この出来事の直後に見える自分の手札だけを卓の再生用に控える。
					var swaps: Dictionary = g.tmp.get_or_add("hand_swaps", {})
					swaps[g.events.size()] = (g.s.seats[viewer].hand as Array).duplicate()
			elif other.size() >= own.size() + 2 or _hand_value(other) > _hand_value(own):
				g.tmp["swaphands_value"] = seat
			g._ev({"t": "swaphands", "seat": seat})
		_:
			return false
	return true


func play_op(_g, o: Array, _seat: int, _uid: int, _picked: int, play_fx: Dictionary) -> bool:
	if String(o[0]) != "toss":
		return false
	if String(o[1]) == "mate" and String(Cards.get_card(String(play_fx.cid)).kind) == "s":
		play_fx["toss"] = true
	return true


func after_play(g, seat: int, play_fx: Dictionary) -> void:
	if bool(play_fx.get("toss", false)):
		F.gain(g, seat ^ 1, String(play_fx.cid))


func op_value(o: Array) -> float:
	match String(o[0]):
		"stone":
			return 3.0
		"vanish":
			return 1.1 * Cards._fx_value([["destroy", o[1]]])
		"countplus", "always":
			return 1.5 if String(o[0]) == "countplus" else 3.0
		"toss", "swaphands":
			return 1.0
		"rampage":
			return 2.0
	return 0.0
