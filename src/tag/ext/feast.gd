extends RefCounted
## 捧げる・弔い・倒れた駒・吸血（五夜の箱 d「冥府の晩餐」。設計書 design/sets/README.md §5）。
##   ["offer", "pick_ally"|"pick_mate", [効果…]]：選んだ味方の駒を倒し（不屈でも残らない）、すぐ場から片づけてから、中の効果を行う。
##     選べる駒がいなければ何も起きない（呪文は出せない）。["offerall", "", [効果…]]：味方の駒すべて（この駒は除く）を捧げ、1体につき中の効果を1回。
##   弔い（mourn）＝この手番に、敵味方どちらかの駒が倒れていれば起きる。
##   倒れた駒の札：チームごとに g.s.teams[t].grave＝["席,手番,uid,札の id", …]（トークンは入れない）。数は g.s.teams[t].fallen_n（トークンも数える）。
##   この手番に倒れた数は、手番のチームの team_turn に "fell"。
##   ["regrave", だれの, "hand"|"field", "last"|"high"|"turn"|"all", n]／["rehand","self"] いま倒れた自分の札を手札に加える。
##   いま倒れた駒そのもの（g._dead）は regrave では選ばない（自分を戻し続けない）。
## 使わない箱では、状態を何も増やさない。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const WORDS := ["mourn", "fallen", "grave", "regrave", "rehand", "each_die", "each_ally_die", "each_offer"]


func kw_defs() -> Dictionary:
	return {
		"drain": {"name": "吸血", "desc": "この駒が与えたダメージぶん、味方の王を回復する。", "mark": "吸",
			"unit": [0.2, 0.35, 0.0], "rate": [0.2, 0.4, 0.0]},
	}


func trig_defs() -> Dictionary:
	return {"mourn": {"name": "弔い", "desc": "この手番に駒が倒れていれば起きる（敵の駒でも味方の駒でもよい）。", "mark": "弔"}}


func words() -> Dictionary:
	return {"ops": ["offer", "offerall", "regrave", "rehand"],
		"fx": ["each_die", "each_ally_die", "each_offer", "each_kill"], "fx_rate": 1.0}


static func fell(g) -> int:
	return int(g.s.teams[int(g.s.turn_team)].get("turn", {}).get("fell", 0))


func cond(g, name: String, _seat: int, _c: Dictionary, _ctx: Dictionary) -> int:
	if name == "mourn":
		return 1 if fell(g) > 0 else 0
	return -1


## この箱が、倒れた駒の数や札を使うか。
static func _tracks() -> bool:
	for w in WORDS:
		if Cards.uses(w):
			return true
	return false


func died(g, u: Dictionary, killer: int) -> void:
	if _tracks():
		var tt: Dictionary = g.team_turn(int(g.s.turn_team))
		tt["fell"] = int(tt.get("fell", 0)) + 1
		var tm: Dictionary = g.s.teams[F.team_of(int(u.owner))]
		tm["fallen_n"] = int(tm.get("fallen_n", 0)) + 1
		if Cards.uses("regrave"):
			var c: Dictionary = Cards.get_card(String(u.cid))
			if not c.is_empty() and (not bool(c.token) or Cards.flag("blood_rules") or Cards.pool_id() in ["night_u", "night_s"]):
				if not tm.has("grave"):
					tm["grave"] = []
				(tm.grave as Array).append("%d,%d,%d,%s" % [int(u.owner), int(g.s.turn_no), int(u.uid), String(u.cid)])
	var t := F.team_of(int(u.owner))
	if killer > 0 and Cards.uses("each_kill"):
		var k: Dictionary = g.find_unit(killer)
		if not k.is_empty():
			if F.team_of(int(k.owner)) != t:
				F.one(g, k, "each_kill")
		else:
			# 相打ち：一緒に倒れた駒の「敵の駒を倒すたび」も起きる（自分への効果は何も起きない）
			for x in g.tmp.get("reap", []):
				var xc: Dictionary = Cards.get_card(String(x.cid))
				if int(x.uid) == killer and F.team_of(int(x.owner)) != t and xc.has("each_kill"):
					g._ev({"t": "trigger", "cid": String(x.cid), "seat": int(x.owner)})
					g._run(xc.each_kill, int(x.owner), 0, 0)
	F.team(g, t, "each_ally_die")
	if Cards.uses("each_die"):
		# 敵味方とも、出た順（どの画面でも同じ順）
		var list: Array = (g.board(0) as Array) + (g.board(1) as Array)
		list.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
		for x in list:
			F.one(g, x, "each_die")


# ---------------------------------------------------------------- 吸血
func damaged(g, src: Dictionary, _u: Dictionary, n: int) -> void:
	if n > 0 and not src.is_empty() and (src.kw as Array).has("drain"):
		g._run([["heal", "me", n]], int(src.owner), int(src.uid), 0)


func face_damaged(g, src: Dictionary, _team: int, n: int) -> void:
	if n > 0 and not src.is_empty() and (src.kw as Array).has("drain"):
		g._run([["heal", "me", n]], int(src.owner), int(src.uid), 0)


# ---------------------------------------------------------------- 効果
func play_op(g, o: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary) -> bool:
	return String(o[0]) in ["offer", "offerall"] and op(g, o, seat, self_uid, picked, play_fx)


func op(g, o: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary = {}) -> bool:
	match String(o[0]):
		"offer":
			var u: Dictionary = g.find_unit(picked) if picked > 0 else {}
			if u.is_empty() or F.team_of(int(u.owner)) != F.team_of(seat) or int(u.uid) == self_uid:
				return true
			_offer(g, seat, [u])
			g._run(o[2], seat, self_uid, picked, play_fx)
			return true
		"offerall":
			var list: Array = F.alive(g, F.team_of(seat)).filter(func(x): return int(x.uid) != self_uid)
			if list.is_empty():
				return true
			list.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
			_offer(g, seat, list)
			for _k in list.size():
				g._run(o[2], seat, self_uid, 0, play_fx)
			return true
		"regrave":
			_regrave(g, seat, String(o[1]), String(o[2]), String(o[3]), int(o[4]))
			return true
		"rehand":
			var d: Dictionary = g._dead
			var to := int(d.get("owner", seat)) ^ int(String(o[1]) == "mate")
			if not d.is_empty() and not bool(Cards.get_card(String(d.cid)).token) and F.gain(g, to, String(d.cid)):
				_forget(g, int(d.uid))
			return true
	return false


## 捧げる：不屈・「倒されない」を通さずに倒し、すぐ片づける（場の空きができる・倒れたときが起きる）。
func _offer(g, seat: int, list: Array) -> void:
	for u in list:
		g.tmp["gone_atk"] = int(u.atk)      # 「その駒の攻撃力」は、捧げる前の数
		u.hp = 0
		u["last_hit"] = 0
		g._ev({"t": "offer", "uid": int(u.uid), "seat": seat})
	g._reap()
	for _u in list:
		F.team(g, F.team_of(seat), "each_offer")


## 倒れた駒の札を、手札か場へ。who＝mine 味方（二人）・mate 相方・me 自分・foe 敵・any 敵味方。
func _regrave(g, seat: int, who: String, to: String, order: String, n: int) -> void:
	var t := F.team_of(seat)
	var teams: Array = [t] if who in ["mine", "mate", "me"] else ([1 - t] if who == "foe" else [t, 1 - t])
	var got: Array = []      # [チーム, uid, 手番, 札, 席]
	var skip := int(g._dead.get("uid", 0))
	for x in teams:
		for e in g.s.teams[int(x)].get("grave", []):
			var p: PackedStringArray = String(e).split(",")
			var own := int(p[0])
			if int(p[2]) == skip or (who == "mate" and own != (seat ^ 1)) or (who == "me" and own != seat):
				continue
			if order == "turn" and int(p[1]) != int(g.s.turn_no):
				continue
			if to == "hand" and Cards.pool_id() in ["night_u", "night_s"] and bool(Cards.get_card(p[3]).token):
				continue
			got.append({"team": int(x), "uid": int(p[2]), "cid": p[3]})
	match order:
		"last":
			got.sort_custom(func(a, b): return int(a.uid) < int(b.uid))      # 仮の並び（下で墓に入った順に直す）
			got = _by_fall(g, got)
			got.reverse()
		"high":
			var fall := {}
			if Cards.flag("blood_rules"):
				for i in got.size():
					fall[int(got[i].uid)] = i
			got.sort_custom(func(a, b):
				var ca := int(Cards.get_card(String(a.cid)).cost)
				var cb := int(Cards.get_card(String(b.cid)).cost)
				if ca != cb:
					return ca > cb
				return int(fall.get(int(a.uid), a.uid)) > int(fall.get(int(b.uid), b.uid)))
		_:
			got.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	var done := 0
	for x in got:
		if done >= n:
			break
		if to == "hand":
			if (g.s.seats[seat].hand as Array).size() >= int(g.cfg.hand_max):
				break
			_forget(g, int(x.uid))
			F.gain(g, seat, String(x.cid))
		else:
			if F.put(g, seat, String(x.cid)) == 0:
				g._ev({"t": "fizzle", "why": "full", "n": mini(n, got.size()) - done, "seat": seat, "team": t})
				break
			_forget(g, int(x.uid))
		done += 1


## 墓に入った順に並べ直す（チームごとの並びは倒れた順。両方のチームを混ぜるときは、手番 → uid の順）。
func _by_fall(g, got: Array) -> Array:
	var at := {}
	for t in 2:
		var i := 0
		for e in g.s.teams[t].get("grave", []):
			var p: PackedStringArray = String(e).split(",")
			at[int(p[2])] = int(p[1]) * 1000 + i
			i += 1
	got.sort_custom(func(a, b): return int(at[int(a.uid)]) < int(at[int(b.uid)]) if int(at[int(a.uid)]) != int(at[int(b.uid)]) else int(a.uid) < int(b.uid))
	return got


## 墓から1枚消す（手札・場に戻した札）。
func _forget(g, uid: int) -> void:
	for t in 2:
		var gr: Array = g.s.teams[t].get("grave", [])
		for i in gr.size():
			if int(String(gr[i]).split(",")[2]) == uid:
				gr.remove_at(i)
				return


func op_value(o: Array) -> float:
	match String(o[0]):
		"offer":
			return Cards._fx_value(o[2]) - 2.6
		"offerall":
			return Cards._fx_value(o[2]) * 2.5 - 5.0
		"regrave":
			if String(o[2]) == "hand":
				return 2.8 * minf(3.0, float(o[4]))
			return (7.5 if String(o[3]) == "high" else 5.0) * minf(3.0, float(o[4]))
		"rehand":
			return 2.6
	return 0.0


# ---------------------------------------------------------------- 画面の手がかり（表示だけ）
func mate_say(g, seat: int, next: Dictionary) -> String:
	if String(next.get("k", "")) != "play" or int(next.get("target", 0)) <= 0:
		return ""
	var c: Dictionary = Cards.get_card(String(next.get("cid", "")))
	for o in c.get("on", []):
		if String(o[0]) == "offer":
			var u: Dictionary = g.find_unit(int(next.target))
			if not u.is_empty() and int(u.owner) != seat:
				return "その駒、捧げてもいい？"
			return "捧げる駒はこっちで出す。"
	return ""
