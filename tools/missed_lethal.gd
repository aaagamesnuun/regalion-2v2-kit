extends SceneTree
## 旧ボットどうしの試合で、手番の頭に「この手番で勝てる」局面を探し、旧ボットがそれを取れたかを数える。
## 勝てるかどうかは、読むボットが同じ局面の写しを実際に最後まで動かして確かめる（引く札も本物）。
## godot --headless --path . --script res://tools/missed_lethal.gd -- <パターン> <試合数> <最初の種>
const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Yomi = preload("res://src/tag/bot_yomi.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var over := Patterns.apply(a[0])
	var chance := 0
	var took := 0
	var late := 0
	var lost := 0
	var ex := []
	for sd in range(int(a[2]), int(a[2]) + int(a[1])):
		var g := Game.new()
		g.log_on = false
		g.setup(sd, ["a", "b", "a", "b"], over)
		var missed := [false, false]
		var guard := 0
		while not bool(g.s.over) and guard < 200:
			guard += 1
			var t := int(g.s.turn_team)
			var c = g.clone()
			Yomi.new().run_turn(c, t)
			# 手番を終えたあとの疲労などで勝ったのは数えない
			var can := bool(c.s.over) and int(c.s.winner) == t and int(c.s.turn_no) == int(g.s.turn_no)
			var before = g.clone()
			Bot.run_turn(g, t)
			if can:
				chance += 1
				if bool(g.s.over) and int(g.s.winner) == t:
					took += 1
				else:
					missed[t] = true
					if ex.size() < 40:
						ex.append(_case(before, t, sd, g))
		for t in 2:
			if missed[t]:
				if int(g.s.winner) == t:
					late += 1
				else:
					lost += 1
	print("LETHAL pattern=%s n=%s chance=%d took=%d missed_then_won=%d missed_then_lost=%d" % [a[0], a[1], chance, took, late, lost])
	ex.sort_custom(func(x, y): return x.size < y.size)
	for e in ex.slice(0, 4):
		print("CASE ", JSON.stringify(e))
	quit(0)


func _name(cid: String) -> String:
	return String(Cards.get_card(cid).get("name", cid))


func _case(g, t: int, sd: int, after) -> Dictionary:
	var hands := []
	for i in [t * 2, t * 2 + 1]:
		hands.append((g.s.seats[i].hand as Array).map(func(c): return "%s(%d)" % [_name(c), int(Cards.get_card(c).cost)]))
	var f := func(tm): return g.board(tm).map(func(u): return "%s#%d %d/%d%s%s" % [_name(u.cid), u.uid, u.atk, u.hp, str(u.kw), " 出たて" if u.sick else ""])
	var out := {"seed": sd, "turn": g.s.turn_no, "mana": g.mana(), "life": [g.s.teams[t].life, g.s.teams[1 - t].life], "mine": f.call(t), "foe": f.call(1 - t), "hands": hands,
		"old_left": after.s.teams[1 - t].life, "yomi": _moves(g, t, true), "old": _moves(g, t, false)}
	out["size"] = g.board(0).size() + g.board(1).size() + hands[0].size() + hands[1].size()
	return out


func _moves(g0, t: int, smart: bool) -> Array:
	var g = g0.clone()
	var y := Yomi.new()
	var out := []
	for n in 40:
		var a: Dictionary = y.best(g, [t * 2, t * 2 + 1]) if smart else Bot.best(g, [t * 2, t * 2 + 1])
		if a.is_empty():
			break
		var who := _name(a.cid) if a.has("cid") else _name(String(g.find_unit(int(a.uid)).cid)) + "#%d" % int(a.uid)
		var tg := int(a.get("target", 0))
		var to := "" if tg == 0 else (" → 王" if tg < 0 else " → " + _name(String(g.find_unit(tg).cid)) + "#%d" % tg)
		out.append(("出す " if a.k == "play" else ("攻撃 " if a.k == "atk" else "表 ")) + who + to)
		Bot.apply(g, a)
		Bot.settle(g)
		if bool(g.s.over):
			out.append("勝ち")
			break
	return out
