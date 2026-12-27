extends RefCounted
## 戦いの箱（design/pools/clash.md）の言葉：奇襲 rush・貫通 pierce・道連れ avenge（どれも駒のキーワード。条件つきの効果は無い）。
## 奇襲：出た手番（または、出たばかりで動けない駒が奇襲を得た手番）を u.flags.rush_turn に g.s.turn_no で覚え、その手番は王を攻撃先から外す。
## 貫通・道連れ：after_attack で、通常の攻撃と反撃のあと → 貫通 → 道連れ の順（退場と「倒れたとき」は game.gd の _reap）。


func kw_defs() -> Dictionary:
	return {
		# 奇襲の盤の加点は 0（調整 第1回：未攻撃の +0.3 をやめた。攻撃を使い切っても評価を落とさない）。
		"rush": {"name": "奇襲", "desc": "出したその手番から攻撃できるが、その手番は駒しか攻撃できない。", "mark": "奇",
			"unit": [0.0, 0.0, 0.0], "rate": [0.3, 0.25, 0.0]},
		"pierce": {"name": "貫通", "desc": "駒を攻撃して倒したとき、余ったダメージは敵の王に入る。", "mark": "貫",
			"unit": [0.0, 0.12, 0.0], "rate": [0.0, 0.2, 0.0]},
		# 道連れ：守護もあるときの +0.3 は unit_value。
		"avenge": {"name": "道連れ", "desc": "戦闘で倒されたとき、倒した駒も倒れる。", "mark": "道",
			"unit": [1.2, 0.0, 0.0], "rate": [1.4, 0.0, 0.0]},
	}


func summoned(g, u: Dictionary, _c: Dictionary) -> void:
	if (u.kw as Array).has("rush"):
		u.sick = false
		u.flags["rush_turn"] = int(g.s.turn_no)


## 奇襲を効果で得たとき：今出たばかりで動けない駒だけ、この手番から（駒だけを）攻撃できる。
## もう動ける駒・攻撃を終えた駒には何も足さない。掛け直しは報告しない（false）。
func gain(g, u: Dictionary, k: String) -> bool:
	if k == "rush" and bool(u.sick):
		u.sick = false
		u.flags["rush_turn"] = int(g.s.turn_no)
	return false


func _rush_now(g, u: Dictionary) -> bool:
	return (u.kw as Array).has("rush") and int(u.flags.get("rush_turn", -1)) == int(g.s.turn_no)


func attack_targets(g, u: Dictionary, list: Array) -> Array:
	if not _rush_now(g, u):
		return list
	return list.filter(func(t): return int(t) > 0)


func before_attack(g, u: Dictionary, target: int) -> void:
	if target > 0 and _rush_now(g, u):
		g._ev({"t": "kwfx", "uid": int(u.uid), "kw": "rush", "text": "奇襲"})


func after_attack(g, u: Dictionary, target: int, killed: bool, excess: int) -> void:
	if target <= 0:
		return
	var d: Dictionary = g.find_unit(target)
	if d.is_empty():
		return
	# 貫通：攻撃した駒が倒した余り（ぶつかる直前の体力を引いた分）を、敵の王に1回。
	if killed and excess > 0 and (u.kw as Array).has("pierce"):
		g._ev({"t": "kwfx", "uid": int(u.uid), "kw": "pierce", "text": "貫通 %d" % excess, "n": excess})
		g._hit_king((1 if int(u.owner) < 2 else 0), excess, "effect", u)
	# 道連れ：戦闘の打点で片方だけが倒れ、その駒が道連れを持つなら、生きている相手を倒す（1回だけ）。
	var u_dead := int(u.hp) <= 0
	var d_dead := int(d.hp) <= 0
	if u_dead == d_dead:
		return
	var fell: Dictionary = u if u_dead else d
	var other: Dictionary = d if u_dead else u
	if not (fell.kw as Array).has("avenge"):
		return
	g._ev({"t": "kwfx", "uid": int(fell.uid), "kw": "avenge", "text": "道連れ", "victim": int(other.uid)})
	g._hit_unit(other, maxi(1, int(other.hp)), {}, true)


func unit_value(_g, u: Dictionary) -> float:
	var kw: Array = u.kw
	var v := 0.0
	if kw.has("avenge") and kw.has("guard"):
		v += 0.3
	return v


# ---------------------------------------------------------------- 画面の手がかり（W5。表示だけ・状態を変えない）
## 奇襲の王＝狙えない理由（注意）。貫通の余り＝得。道連れでこちらも倒れる＝注意。貫通と道連れが重なれば「貫通 2・道連れ」の注意1枚（王への点と失う駒を両方読ませる。astra r3）。
func attack_note(g, u: Dictionary, target: int, legal: bool) -> Dictionary:
	var team := 0 if int(u.owner) < 2 else 1
	if target <= 0:
		if not legal and (u.kw as Array).has("rush") and int(u.flags.get("rush_turn", -1)) == int(g.s.turn_no):
			return {"text": "奇襲：この手番は駒だけ", "style": "warn"}
		return {}
	if not legal:
		return {}
	var e: Dictionary = g.find_unit(target)
	if e.is_empty() or (0 if int(e.owner) < 2 else 1) == team:
		return {}
	var hit: int = g.strike(u, e)
	var over := hit - int(e.hp) if (u.kw as Array).has("pierce") else 0
	var dies: bool = (e.kw as Array).has("avenge") and hit >= int(e.hp) and int(e.atk) < int(u.hp)
	if over > 0 and dies:
		return {"text": "貫通 %d・道連れ" % over, "style": "warn"}
	if over > 0:
		return {"text": "貫通 %d" % over, "style": "good"}
	if dies:
		return {"text": "道連れ：この駒も倒れる", "style": "warn"}
	return {}


func mate_say(g, seat: int, _next: Dictionary) -> String:
	var CardsX = preload("../cards.gd")
	var team := 0 if seat < 2 else 1
	var mana: int = g.mana_for(seat)
	var foes: Array = g.board(1 - team)
	for u in g.board(team):
		if int(u.owner) != seat or not (u.kw as Array).has("pierce") or g.attack_targets(seat, int(u.uid)).is_empty():
			continue
		for e in foes:
			if int(e.hp) < int(u.atk):
				return "小さい敵は残して。踏んで王に通す。"
	if not foes.is_empty():
		for cid in g.s.seats[seat].hand:
			var c: Dictionary = CardsX.get_card(String(cid))
			if String(c.kind) == "m" and int(c.cost) <= mana and (c.kw as Array).has("rush"):
				return "駒はこっちで取る。王を頼む。"
	for u2 in g.board(team):
		if int(u2.owner) == seat and (u2.kw as Array).has("guard") and (u2.kw as Array).has("avenge"):
			return "大きいのは、こっちで受ける。"
	return ""
