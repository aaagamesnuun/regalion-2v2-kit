extends RefCounted
## にぎわい・飴玉・宝・「〜たび」（五夜の箱 a・c・e。設計書 design/sets/README.md §5）。
##   にぎわいN（busyN）＝この札が、この手番に味方が出した N 枚目以降の札なら起きる（飴玉・宝も1枚と数える）。
##   飴玉（candy）・宝（gold）は、箱にあるトークンの呪文（0 マナ）。["give", "me"|"mate"|"both", "candy"|"gold", n]（9＝手札がいっぱいになるまで）。
##   宝を使った数はチームごとに g.s.teams[t].loot（使ったときだけ出来るキー）。
##   「〜たび」は、手札から出した札だけで起きる（効果で出た駒・自分自身が出たときは数えない）。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const FX := ["each_play", "each_mate_play", "each_unit", "each_mate_unit", "each_spell", "each_mate_spell", "each_candy", "each_gold",
	"each_face", "each_hurt", "each_trap"]


func trig_defs() -> Dictionary:
	var out := {}
	for n in range(2, 7):
		out["busy%d" % n] = {"name": "にぎわい%d" % n, "desc": "この手番に味方が出した札が、これで%d枚目以上なら起きる。" % n, "mark": "賑"}
	return out


func words() -> Dictionary:
	return {"ops": ["give"], "fx": FX, "fx_rate": 1.4}


static func played_n(g, team: int) -> int:
	return int(g.s.teams[team].get("turn", {}).get("played", 0))


## 出す前に見る：いままでに出した数が N-1 以上。
func cond(g, name: String, seat: int, _c: Dictionary, _ctx: Dictionary) -> int:
	if not name.begins_with("busy"):
		return -1
	return 1 if played_n(g, F.team_of(seat)) + 1 >= int(name.substr(4)) else 0


func played(g, seat: int, c: Dictionary, uid: int) -> void:
	var t := F.team_of(seat)
	var base := Cards.base_of(String(c.id))
	if base == "gold":
		var tm: Dictionary = g.s.teams[t]
		tm["loot"] = int(tm.get("loot", 0)) + 1
	if not _listens():
		return
	var kind := String(c.kind)
	# 出たばかりの駒は、自分が出たことでは起きない（騎乗で乗られた駒は、前からいたので起きる）
	var skip := uid
	if uid > 0:
		var me: Dictionary = g.find_unit(uid)
		if not me.is_empty() and String(me.cid) != String(c.id):
			skip = 0
	var list: Array = (g.board(t) as Array).duplicate()
	list.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	for u in list:
		if int(u.uid) == skip:
			continue
		var mate: bool = int(u.owner) == (seat ^ 1)
		F.one(g, u, "each_play", uid)
		if mate:
			F.one(g, u, "each_mate_play", uid)
		if kind == "m":
			F.one(g, u, "each_unit", uid)
			if mate:
				F.one(g, u, "each_mate_unit", uid)
		elif kind == "s":
			F.one(g, u, "each_spell")
			if mate:
				F.one(g, u, "each_mate_spell")
		if base == "candy":
			F.one(g, u, "each_candy")
		elif base == "gold":
			F.one(g, u, "each_gold")


static func _listens() -> bool:
	for k in FX:
		if Cards.uses(k):
			return true
	return false


func face_damaged(g, src: Dictionary, team: int, n: int) -> void:
	if n > 0 and not src.is_empty() and F.team_of(int(src.owner)) != team and Cards.uses("each_face"):
		F.one(g, src, "each_face")


func damaged(g, _src: Dictionary, u: Dictionary, n: int) -> void:
	if n > 0 and int(u.hp) > 0 and Cards.uses("each_hurt"):
		F.one(g, u, "each_hurt")


func sprung(g, seat: int, _cid: String) -> void:
	F.team(g, F.team_of(seat), "each_trap")


func op(g, o: Array, seat: int, _self_uid: int, _picked: int) -> bool:
	if String(o[0]) != "give":
		return false
	var who := String(o[1])
	var seats: Array = [seat] if who == "me" else ([seat ^ 1] if who == "mate" else [seat, seat ^ 1])
	for i in seats:
		for _k in int(o[3]):
			if (g.s.seats[int(i)].hand as Array).size() >= int(g.cfg.hand_max):
				break
			F.gain(g, int(i), String(o[2]))
	return true


func op_value(o: Array) -> float:
	if String(o[0]) == "give":
		return minf(5.0, float(o[3])) * (2.0 if String(o[1]) == "both" else 1.0) * (1.5 if String(o[2]) == "gold" else 1.0)
	return 0.0


# ---------------------------------------------------------------- ボットの順番：にぎわいの札は、安い札を先に出してから
func before_best(g, seats: Array, a: Dictionary, evaluate: Callable) -> Dictionary:
	if String(a.k) != "play":
		return {}
	var c: Dictionary = Cards.get_card(String(a.cid))
	var seat := int(a.seat)
	var t := F.team_of(seat)
	var short := false
	for k in Cards.trigs_of(c):
		short = short or (String(k).begins_with("busy") and played_n(g, t) + 1 < int(String(k).substr(4)))
	if not short:
		return {}
	var base := float(evaluate.call(g, t))
	var pick := {}
	var pick_v := -0.8      # 少し損でも、数をつなぐために先に出す
	for i in seats:
		var hand: Array = g.s.seats[int(i)].hand
		for hi in hand.size():
			if int(i) == seat and hi == int(a.hi):
				continue
			var c2: Dictionary = Cards.get_card(String(hand[hi]))
			if int(c2.cost) > 2 or Cards.trigs_of(c2).any(func(k): return String(k).begins_with("busy") and played_n(g, t) + 1 < int(String(k).substr(4))):
				continue
			for x in g.play_targets(int(i), hi):
				var w = g.clone()
				if not w.play(int(i), hi, int(x)) or bool(w.s.over) or w.mana_for(seat) < int(c.cost):
					continue
				var v := float(evaluate.call(w, t)) - base - 0.3 * float(c2.cost)
				if v > pick_v:
					pick_v = v
					pick = {"k": "play", "seat": int(i), "hi": hi, "target": int(x), "cid": String(hand[hi])}
	return pick


# ---------------------------------------------------------------- 画面の手がかり（表示だけ）
## にぎわいを待っている札が手札にあって、あと何枚か足りないとき（いま払える札だけ）。
func mate_say(g, seat: int, _next: Dictionary) -> String:
	var n := played_n(g, F.team_of(seat))
	for cid in g.s.seats[seat].hand:
		var c: Dictionary = Cards.get_card(String(cid))
		if int(c.cost) > g.mana_for(seat):
			continue
		for t in Cards.trigs_of(c):
			if String(t).begins_with("busy"):
				var need := int(String(t).substr(4)) - 1 - n
				if need > 0:
					return "あと%d枚、先に出してくれる？" % need
	return ""
