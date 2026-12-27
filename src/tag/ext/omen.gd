extends RefCounted
## 凶星（night_s・第三弾）の言葉。設計は design/kyousei/README.md。
##   めくる（効果 op "omen"）：相方の山札のいちばん上を全員に見せる。数＝そのコスト。札は上に残る（だから、次に引く札も全員が知る）。
##   なだれ（札のキーワード nadare）：この手番に味方が出した札1枚につき、コストが1下がる。計算は game.cost_of。
##   土壇場（条件 brink）：味方の王の体力が 10 以下。
## 状態：g.s.seats[i].open＝見えている山札の上の「コスト＋1」（見えていなければキーが無い。引く・山から出すと消える）。
##   g.tmp.omen＝いまの効果でめくった数。g.s.seats[i].turn.tilt＝この手番、その席の札がすべて「なだれ」になる（席ごとに持つ。4人の画面で席の向きが違うので、席の番号は書かない）。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const BRINK := 10
const OPS := ["omen", "omenif", "omenless", "omencast", "omendown", "tilt", "lifeto", "omenrain"]


func pool_word() -> String:
	return "_omen"


func words() -> Dictionary:
	return {"ops": OPS + ["omen_on"], "targets": [], "fx": ["each_omen", "omen_twice"], "fx_rate": 1.4}


func kw_defs() -> Dictionary:
	return {"nadare": {"name": "なだれ", "desc": "この手番に味方が出した札1枚につき、コストが1下がる。", "mark": "崩", "value": 0.0}}


func trig_defs() -> Dictionary:
	return {"brink": {"name": "土壇場", "desc": "出すとき、味方の王の体力が10以下なら起きる。"}}


func cond(g, name: String, seat: int, _c: Dictionary, _ctx: Dictionary) -> int:
	if name != "brink":
		return -1
	return 1 if int(g.s.teams[F.team_of(seat)].life) <= BRINK else 0


static func _seats(who: String, seat: int) -> Array:
	return [seat] if who == "me" else ([seat ^ 1] if who == "mate" else [seat ^ 1, seat])


func op(g, o: Array, seat: int, self_uid: int, picked: int) -> bool:
	var name := String(o[0])
	if not OPS.has(name):
		return false
	var who := String(o[1])
	var t := F.team_of(seat)
	match name:
		"omen":
			var n := 0
			for i in _seats(who, seat):
				var st: Dictionary = g.s.seats[int(i)]
				if (st.deck as Array).is_empty():
					g._ev({"t": "kwfx", "seat": int(i), "kw": "omen", "text": "山札が無い"})
					continue
				var cid := String(st.deck[-1])
				var cost := int(Cards.get_card(cid).cost)
				n += cost
				st["open"] = cost + 1
				g._ev({"t": "omen", "seat": int(i), "by": seat, "cid": cid, "n": cost})
			if Cards.uses("omen_twice"):
				for u in F.alive(g, t):
					if not (Cards.get_card(String(u.cid)).get("omen_twice", []) as Array).is_empty():
						n *= 2
			g.tmp["omen"] = n
			F.team(g, t, "each_omen", 0, self_uid)
			g.tmp["omen"] = n
		"omenif":
			if int(g.tmp.get("omen", 0)) >= int(o[2]):
				g._run(o[3], seat, self_uid, picked)
		"omenless":
			if int(g.tmp.get("omen", 0)) <= int(o[2]):
				g._run(o[3], seat, self_uid, picked)
		"omencast":
			for i in _seats(who, seat):
				var st: Dictionary = g.s.seats[int(i)]
				if not st.has("open") or (st.deck as Array).is_empty():
					continue
				var cid := String(st.deck[-1])
				if String(Cards.get_card(cid).kind) != "m" or (g.board(t) as Array).size() >= int(g.cfg.board_max):
					continue
				st.deck.pop_back()
				st.erase("open")
				g._summon(int(i), cid)
		"omendown":
			for i in _seats(who, seat):
				var st: Dictionary = g.s.seats[int(i)]
				if st.has("open") and (st.deck as Array).size() > 1:
					st.deck.push_front(st.deck.pop_back())
					st.erase("open")
					g._ev({"t": "kwfx", "seat": int(i), "kw": "omen", "text": "山札の下へ"})
		"omenrain":
			for _k in int(g.tmp.get("omen", 0)):
				g._run([["dmg", "rand_enemy", int(o[2])]], seat, self_uid, picked)
		"tilt":
			for i in ([seat ^ 1] if who == "mate" else [seat, seat ^ 1]):
				g.seat_turn(i)["tilt"] = 1
			g._ev({"t": "kwfx", "seat": seat ^ 1 if who == "mate" else seat, "kw": "nadare", "text": "すべて、なだれ"})
		"lifeto":
			var tm: Dictionary = g.s.teams[t]
			var lost := maxi(0, int(tm.life) - int(o[2]))
			if lost > 0:
				tm.life = int(tm.life) - lost
				g._ev({"t": "pay", "team": t, "seat": seat, "n": lost, "life": int(tm.life)})
	return true


func op_value(o: Array) -> float:
	match String(o[0]):
		"omenif":
			return Cards._fx_value(o[3]) * 0.45
		"omenless":
			return Cards._fx_value(o[3]) * 0.55
		"omencast":
			return 9.0
		"omenrain":
			return 6.0 * float(o[2])
		"tilt":
			return 6.0
		"lifeto":
			return -5.0
	return 0.0


func card_rate(c: Dictionary) -> float:
	return 2.4 if (c.kw as Array).has("nadare") else 0.0
