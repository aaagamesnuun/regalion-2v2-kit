extends RefCounted
## 局面の値打ち（学習した物）：公開の情報と自分たちの手札から、そのチームが勝つ見込みを出す。
## 箱の名前を直書きしない。特徴は、盤・手札・キーワード・札の id から自動で作る（新しい箱は tools/botlab で覚え直すだけ）。
## at＝"s" 自分の手番の頭／"e" 自分の手番を終える直前。重みは Dictionary（形は logit を見る）。

const Game = preload("game.gd")
const Cards = preload("cards.gd")
const Ext = preload("ext.gd")
const Bot = preload("bot.gd")


static func _add(f: Dictionary, k: String, v: float) -> void:
	f[k] = float(f.get(k, 0.0)) + v


## 特徴の表。相手の手札は枚数だけ。
static func feats(g, team: int) -> Dictionary:
	var f := {"one": 1.0}
	f["e"] = clampf(Bot.evaluate(g, team), -80.0, 80.0) * 0.05
	for side in 2:
		var t := team if side == 0 else 1 - team
		var p := "m" if side == 0 else "f"
		var sg := 1.0 if side == 0 else -1.0
		var tm: Dictionary = g.s.teams[t]
		for k in [3, 6, 10, 15]:
			f["%sl%d" % [p, k]] = float(clampi(int(tm.life), 0, k)) / float(k)
		f[p + "l"] = float(tm.life) * 0.04
		var atk := 0
		var big := 0
		var hp := 0
		var wall := 0
		var n := 0
		for u in tm.board:
			n += 1
			hp += int(u.hp)
			big = maxi(big, int(u.atk))
			if int(u.get("sleep", 0)) <= 0:
				atk += int(u.atk)
			for kw in u.kw:
				_add(f, "%sk_%s" % [p, kw], 1.0)
				_add(f, "%ska_%s" % [p, kw], float(u.atk) * 0.2)
				_add(f, "%skh_%s" % [p, kw], float(u.hp) * 0.2)
				if Ext._kw_taunt.has(kw):
					wall += int(u.hp)
			var cid := "_down" if (u.flags as Dictionary).has("real") else Cards.base_of(String(u.cid))
			_add(f, "u_" + cid, sg)
		f[p + "n"] = float(n) * 0.2
		f[p + "n5"] = float(maxi(0, n - 4)) * 0.3
		f[p + "a"] = float(atk) * 0.1
		f[p + "h"] = float(hp) * 0.1
		f[p + "b"] = float(big) * 0.1
		var foe: Dictionary = g.s.teams[1 - t]
		var gate := 0
		for u in foe.board:
			for kw in u.kw:
				if Ext._kw_taunt.has(kw):
					gate += int(u.hp)
		var left := int(foe.life) - maxi(0, atk - gate)      # 殴り切ったあとに残る王の体力のめやす
		f[p + "k0"] = 1.0 if left <= 0 else 0.0
		f[p + "k4"] = 1.0 if left <= 4 else 0.0
		f[p + "k8"] = 1.0 if left <= 8 else 0.0
		for seat in [t * 2, t * 2 + 1]:
			var st: Dictionary = g.s.seats[seat]
			var c: int = (st.hand as Array).size()
			_add(f, p + "c1", 1.0 if c >= 1 else 0.0)
			_add(f, p + "c3", float(clampi(c - 1, 0, 2)) * 0.5)
			_add(f, p + "c9", float(maxi(0, c - 3)) * 0.3)
			_add(f, p + "d", float(clampi((st.deck as Array).size(), 0, 5)) * 0.1)
			_add(f, p + "t", float(st.fatigue) * 0.2)
			if side == 0:
				for cid in st.hand:
					_add(f, "h_" + Cards.base_of(String(cid)), 1.0)
					var cost := int(Cards.get_card(String(cid)).cost)
					_add(f, "ho", 0.3 if cost <= int(tm.mana_max) + int(g.cfg.personal_mana) else 0.0)
	var turn := int(g.s.teams[team].turns)
	f["r"] = 1.0 if team == int(g.s.first) else 0.0
	for k in [2, 4, 6, 8]:
		f["t%d" % k] = 1.0 if turn >= k else 0.0
	f["e_t"] = float(f.e) * clampf(float(turn) * 0.1, 0.0, 1.0)
	return f


## 勝つ見込みの対数オッズ。重みは2通り：{特徴: 数}（足し算だけ）／{特徴: [数, h1, h2, …], "_b": ずれ, "_o": 出口}（小さな網。tools/botlab/net.py）。
static func logit(g, team: int, w: Dictionary) -> float:
	var f := feats(g, team)
	var x := 0.0
	if not w.has("_o"):
		for k in f:
			x += float(f[k]) * float(w.get(k, 0.0))
		return x
	var o: Array = w["_o"]
	var h: Array = (w["_b"] as Array).duplicate()
	var n := h.size()
	for k in f:
		var v := float(f[k])
		if v == 0.0 or not w.has(k):
			continue
		var r: Array = w[k]
		x += v * float(r[0])
		for i in n:
			h[i] = float(h[i]) + v * float(r[i + 1])
	for i in n:
		if float(h[i]) > 0.0:
			x += float(h[i]) * float(o[i])
	return x
