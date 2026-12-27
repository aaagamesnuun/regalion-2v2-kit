extends RefCounted
## 五夜の箱（pools/night_a〜e）の出来事の見せ方：王冠が動く・札が重なる・姿が変わる・奪う・捧げる・さいころ・言葉がはがれる・手札に増える。
## 卓（b＝src/tag/table.gd）とのつなぎ目（どれも1行）：
##   ・_show(e)：割りこみ（react_view.feed）のあとに `if await night.feed(e): return`
##   ・_sync()：v を作ったあとに `v["night"] = night.state()`（王冠の持ち主・守られている王・この手番に出した数）
##   ・look2.gd：draw_hud の終わりに `b.night.draw_hud(ci)`、draw_fx の知らない種類は `b.night.draw_fx(ci, it)`
##   ・_gloss_of(a)：手札の札に `out.append_array(night.notes(a))`（「いまの数」と「最後に倒れた駒」）
##   ・騎乗の札を引っぱる：drag_ride(a)（味方の駒の上に来たら吸いつく）
## ルールの状態は持たない。ほかの箱では何も描かない。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const Crown = preload("ext/crown.gd")
const Night = preload("ext/night.gd")
const PIP := {1: [4], 2: [2, 6], 3: [2, 4, 6], 4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8]}
const DIE := 96.0

var b


func setup(battle) -> void:
	b = battle
	Lab.reg("night_dice", "さいころの「ため」", 1.0, 0.0, 3.0, 0.1, "演出", "×")
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--night_demo="):      # 撮影用：始まって3秒で、いまの盤の駒を使って出来事だけを流す（dice,take,morph,strip,offer,gain,crown,ward）
			b.get_tree().create_timer(3.0).timeout.connect(_demo.bind(String(a).substr(13).split(",")))


# ================================================================ 盤の外の状態
func state() -> Dictionary:
	var g = b.g
	if g == null:
		return {}
	var w := [false, false]
	var p := [false, false]
	for t in 2:
		w[t] = (g.s.teams[t] as Dictionary).has("ward")
		p[t] = (g.s.teams[t] as Dictionary).has("phoenix")
	return {"crown": Crown.holder(g), "open": Crown.in_play(g), "ward": w, "phoenix": p,
		"played": Night.count(g, "played", 0, 0, 0) if int(g.s.turn_team) == 0 else 0}


## 「この手番に出した札」の数が要る札（にぎわいN・出した札の数だけ）を、いま手札に持っているか。
func _counts_plays() -> bool:
	for a in b.hand:
		if not is_instance_valid(a) or a.card.is_empty():
			continue
		for t in a.card.get("trigs", []):
			if String(t).begins_with("busy"):
				return true
		for k in a.card.keys():
			if a.card[k] is Array and Cards.flat_ops(a.card[k]).any(func(o): return (o as Array).has("played")):
				return true
	return false


func _n() -> Dictionary:
	if not b.v.has("night"):
		b.v["night"] = state()
	return b.v.night


func _demo(list: Array) -> void:
	if b.g == null:
		return
	var foe: Dictionary = b.g.board(1)[0] if not (b.g.board(1) as Array).is_empty() else {}
	var ally: Dictionary = b.g.board(0)[0] if not (b.g.board(0) as Array).is_empty() else {}
	for x in list:
		var e := {}
		match String(x):
			"dice":
				e = {"t": "dice", "seat": 0, "uid": 0, "rolls": [2, 6, 4], "sum": 12}
			"take":
				e = {"t": "take", "uid": int(foe.get("uid", 0)), "seat": 0, "from": int(foe.get("owner", 2)), "cid": String(foe.get("cid", "")), "team": 0}
			"morph":
				e = {"t": "morph", "uid": int(foe.get("uid", 0)), "cid": String(ally.get("cid", "")), "atk": 1, "hp": 1, "seat": int(foe.get("owner", 2))}
			"strip", "offer":
				e = {"t": String(x), "uid": int(ally.get("uid", 0)), "seat": 0}
			"gain":
				e = {"t": "gain", "seat": 0, "cid": String(b.g.s.seats[0].hand[0])}
			_ when String(x).begins_with("hand:"):      # hand:札 … その札を手札に入れて見せる
				b.g.s.seats[0].hand.append(String(x).substr(5))
				e = {"t": "gain", "seat": 0, "cid": String(x).substr(5)}
			"crown":
				e = {"t": "crown", "seat": 0, "from": Crown.holder(b.g), "uid": int(ally.get("uid", 0))}
			"ward":
				e = {"t": "kwfx", "seat": 0, "kw": "ward", "text": "王を守る"}
			"phoenix":
				e = {"t": "kwfx", "seat": 0, "kw": "phoenix", "text": "命のろうそく"}
		if not e.is_empty():
			b.g.events.append(e)
	b._pump()


# ================================================================ 出来事
func feed(e: Dictionary) -> bool:
	match String(e.get("t", "")):
		"turn":
			var n := _n()
			n["played"] = 0
			(n.ward as Array)[int(e.team)] = false
		"play":
			if int(e.seat) < 2:
				_n()["played"] = int(_n().played) + 1
		"kwfx":
			var kw := String(e.get("kw", ""))
			if kw == "ward" and not e.has("team"):
				(_n().ward as Array)[0 if int(e.seat) < 2 else 1] = true
			elif kw == "phoenix":
				(_n().phoenix as Array)[0 if int(e.seat) < 2 else 1] = true
			elif kw == "fight":
				await _fight(e)
				return true
		"oath_up", "oath_rise":
			(_n().phoenix as Array)[int(e.team)] = String(e.t) == "oath_up"
			b.lay_hud.queue_redraw()
		"heal":
			if String(e.get("why", "")) == "phoenix":
				(_n().phoenix as Array)[int(e.team)] = false
				b.look.ctag_fx((b.king_rect(int(e.team)) as Rect2).get_center() + Vector2(0, 78.0 if int(e.team) == 1 else -78.0), "立ち上がった", b.look.C_ATK, 32, 1.4)
				b.sfx.play("crown", -2.0)
				await b._wait(0.5)
		"crown":
			await _crown(e)
			return true
		"ride":
			await _ride(e)
			return true
		"morph":
			await _morph(e)
			return true
		"take":
			await _take(e)
			return true
		"offer":
			await _offer(e)
			return true
		"dice":
			await _dice(e)
			return true
		"strip":
			await _strip(e)
			return true
		"gain":
			await _gain(e)
			return true
	return false


func _unit(uid: int):
	return b.stage._unit(uid)


func _ok(a) -> bool:
	return b.stage._alive(a)


## 手札に札が増えた（飴玉・宝・墓から）。山の枚数は動かない。
func _gain(e: Dictionary) -> void:
	var seat := int(e.seat)
	b.v.hand_n[seat] = int(b.v.hand_n[seat]) + 1
	if seat == b.me:
		var from: Vector2 = b.stage.src.get("pos", (b.mana_rect() as Rect2).get_center())
		b.hand.append(b._make_my_hand(String(e.cid), from))
		b._mark_trigs(b.hand.back(), true)
		b._layout_hand(0.25)
		b.sfx.play("draw", 0.0, 1.12)
		await b._wait(0.2)
	b.lay_hud.queue_redraw()


## 捧げる：選ばれた駒に印。倒れるのは、このあとの die。
func _offer(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	b.look.stamp(a.position + Vector2(0, -a.w * 0.42), "捧げる", b.look.BONE, 32, 0.9)
	a.flash(1.0, 0.5)
	a.shake(4.0)
	b.sfx.play("bell", -4.0, 0.6)
	await b._wait(0.1 if String(b.stage._next().get("t", "")) == "offer" else 0.45)


## 言葉がはがれる。
func _strip(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	if (a.pub.get("kw", []) as Array).is_empty():
		return
	a.pub["kw"] = []
	a.pub["tough"] = false
	a.shake(4.0)
	a.queue_redraw()
	b.look.ctag_fx(a.position + Vector2(0, -a.w * 0.42), "言葉が消えた", b.look.C_ATK, 16, 0.9, "dash")
	b.sfx.play("burn", -8.0, 1.3)
	await b._wait(0.06 if String(b.stage._next().get("t", "")) == "strip" else 0.3)


## 姿が変わる：白く抜けて、別の札になる（場所と持ち主はそのまま）。
func _morph(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	a.flash(1.0, 0.4)
	a.punch(0.12, 0.3)
	b.sfx.play("play", 0.0, 1.2)
	await b._wait(0.12)
	if not _ok(a):
		return
	a.cid = String(e.cid)
	a.card = Cards.get_card(a.cid)
	var kw: Array = (a.card.get("kw", []) as Array).duplicate()
	a.pub["kw"] = kw
	a.pub["atk"] = int(e.atk)
	a.pub["hp"] = int(e.hp)
	a.pub["max_hp"] = int(e.hp)
	a.pub["tough"] = kw.has("tough")
	a.pub.erase("mount")
	a.redraw()
	b.look.land_fx(a, a.position)
	await b._wait(0.1 if String(b.stage._next().get("t", "")) == "morph" else 0.4)


## 奪う：印が出て、列を移る。
func _take(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	var seat := int(e.seat)
	var team := int(e.team)
	if b.stage.holds(a):
		b.stage.atk = {}
	b.look.ctag_fx(a.position + Vector2(0, -a.w * 0.42), "奪う", b.look.C_ALLY if seat < 2 else b.look.C_FOE, 32, 1.1)
	a.punch(0.12, 0.3)
	b.sfx.play("stamp", 0.0, 0.8)
	await b._wait(0.4)
	if not _ok(a):
		return
	a.pid = seat
	a.mine = team == 0
	a.set_meta("mate", seat == 1)
	a.set_meta("team", team)
	a.pub["sick"] = not (a.pub.get("kw", []) as Array).has("charge")
	a.set_hl("")
	a.redraw()
	b._layout_row(1 - team, 0.25)
	b._layout_row(team, 0.35)
	a.z_index = 3
	b.sfx.play("slide")
	await b._wait(0.38)
	if _ok(a):
		a.z_index = 0
		b.look.land_fx(a, b.slot_of(a))
		b.sfx.play("place")
	await b._wait(0.15)


## 騎乗：出した札が味方の駒の上へ飛んで、1体になる。
func _ride(e: Dictionary) -> void:
	var u = _unit(int(e.uid))
	var m = b.pending
	b.pending = null
	if m != null and is_instance_valid(m):
		if u == null:
			m.vanish(0.2)
			return
		var k: float = float(u.w) / maxf(1.0, float(m.w))
		m.z_index = 5
		m.go(u.position + Vector2(0, -float(u.w) * 0.62), 0.0, 0.8 * k, 0.24)
		await b._wait(0.26)
		if is_instance_valid(m) and _ok(u):
			m.go(u.position, 0.0, 0.7 * k, 0.1, Tween.TRANS_QUAD, Tween.EASE_IN)
		await b._wait(0.1)
		if is_instance_valid(m):
			m.vanish(0.1)
	if not _ok(u):
		return
	u.fxv["atk_from"] = int(u.pub.atk)
	u.fxv["hp_from"] = int(u.pub.hp)
	u.pub["atk"] = int(e.atk)
	u.pub["hp"] = int(e.hp)
	u.pub["max_hp"] = int(u.pub.max_hp) + int(e.dh)
	for x in e.kw:
		if not (u.pub.kw as Array).has(String(x)):
			(u.pub.kw as Array).append(String(x))
	if (e.kw as Array).has("tough"):
		u.pub["tough"] = true
	if (Cards.get_card(String(e.cid)).get("kw", []) as Array).has("charge"):
		u.pub["sick"] = false
	u.pub["mount"] = String(e.cid)
	u.fx_run("roll", 0.0, 1.0, 0.3)
	u.fx_run("pop_atk", 1.0, 0.0, 0.46)
	u.fx_run("pop_hp", 1.0, 0.0, 0.46)
	u.redraw()
	b.look.land_fx(u, u.position)
	b.look.delta_fx(u, int(e.da), int(e.dh))
	b.stage.kw_chip("ride", "", u)
	b.sfx.play("place", 0.0, 0.8)
	b.stage.src = {"pos": u.position, "uid": int(e.uid)}
	b._mark()
	await b._wait(0.45)


## 戦う：印と、相手へ走る線。
func _fight(e: Dictionary) -> void:
	var a = _unit(int(e.get("uid", 0)))
	var t = _unit(int(e.get("target", 0)))
	b.stage.kw_chip("", String(e.get("text", "戦う")), a, Vector2.INF, true, "", 0.9)
	if a != null and t != null:
		b.stage.src = {"pos": a.position, "uid": int(e.uid)}
		if not b.instant:
			b.fx.add({"kind": "shot", "pos": a.position, "to": t.position, "col": b.look.C_ATK, "dur": 0.36})
	await b._wait(0.35)


# ================================================================ 王冠
## 王冠の置き場：持っている人のとなり（敵二人は王の板とのあいだ、相方と自分は板と手札のあいだ）。まだ誰も持っていなければ、盤のまんなかの線の左。
func spot(seat: int) -> Vector2:
	match b.vseat(seat):
		0:
			return Vector2((b.mana_rect() as Rect2).position.x - 33.0, (b.mana_rect() as Rect2).get_center().y)
		1:
			return Vector2((b.mate_rect() as Rect2).end.x + 33.0, (b.mate_rect() as Rect2).get_center().y)
		2:
			return Vector2((b.seat_rect(2) as Rect2).end.x + 30.0, 57.0)
		3:
			return Vector2((b.seat_rect(3) as Rect2).position.x - 30.0, 57.0)
	return Vector2(444.0, b.mid_y())


## 王冠が動く：前の持ち主（無ければ、取った駒か盤のまんなか）から、新しい持ち主へ飛ぶ。
func _crown(e: Dictionary) -> void:
	var seat := int(e.seat)
	var n := _n()
	var was := int(e.get("from", -1))
	var from := spot(was)
	if was < 0:
		var a = _unit(int(e.get("uid", 0)))
		if not bool(n.open) and a != null:
			from = a.position
	n["open"] = true
	n["crown"] = -2      # 飛んでいる間は、置き場に描かない
	b.lay_hud.queue_redraw()
	var to := spot(seat)
	if not b.instant:
		b.fx_top.add({"kind": "crownfly", "pos": from, "to": to, "dur": 0.62})
		b.sfx.play("crown", -3.0)
	await b._wait(0.6)
	n["crown"] = seat
	b.lay_hud.queue_redraw()
	if not b.instant:
		var col: Color = b.look.C_ALLY if seat < 2 else b.look.C_FOE
		b.fx.add({"kind": "landring", "rect": Rect2(to - Vector2(27, 27), Vector2(54, 54)), "col": b.look.BONE, "dur": 0.4})
		b.look.ctag_fx(to + Vector2(0, -66.0 if seat < 2 else 78.0), "王冠は%s" % ("あなた" if seat == int(b.me) and not b.spectator else String(b.seat_name(seat))), col, 32, 1.3)
		b.sfx.play("stamp", -3.0)
	await b._wait(0.35)


# ================================================================ さいころ
## 転がる速さがだんだん落ちて、1個ずつ止まる。最後の1個がいちばん長い（「ため」は LAB「さいころの『ため』」）。止まったら合計。
func _dice(e: Dictionary) -> void:
	var rolls: Array = e.rolls
	if b.instant or rolls.is_empty():
		return
	var k := clampf(float(Lab.val("night_dice", 1.0)), 0.0, 3.0)
	var stops: Array = []
	var t := 0.0
	for i in rolls.size():
		t += k * (0.8 if i == 0 else (0.6 if i < rolls.size() - 1 else 1.2))
		stops.append(maxf(0.05, t))
	var end: float = stops.back()
	b.fx_top.add({"kind": "dice", "pos": Vector2(b.sz.x * 0.5, b.mid_y()), "rolls": rolls, "stops": stops, "sum": int(e.sum), "dur": end + 1.05})
	var now := 0.0
	var gap := 0.07
	for i in stops.size():
		gap = 0.07
		while now + gap < float(stops[i]):
			b.sfx.play("pick", -10.0, 0.9 + 0.1 * i)
			await b._wait(gap)
			now += gap
			gap *= 1.13
		await b._wait(maxf(0.0, float(stops[i]) - now))
		now = float(stops[i])
		b.sfx.play("stamp", -2.0, 1.0 + 0.12 * i)
	await b._wait(0.18)
	b.sfx.play("bell", -2.0, 1.26)
	await b._wait(0.6)


# ================================================================ 描く
func draw_hud(ci: CanvasItem) -> void:
	var L = b.look
	if b.g == null or not b.v.has("night") or (b.v.night as Dictionary).is_empty():
		return
	var n: Dictionary = b.v.night
	if bool(n.open):
		var h := int(n.crown)
		if h >= 0:
			_plate(ci, spot(h), L.C_ALLY if h < 2 else L.C_FOE)
		elif h == -1:
			var c := spot(-1)
			var r: Rect2 = L.line_tag(ci, c + Vector2(180.0, 0), "王冠：敵の王に駒を当てた人が取る", L.GOLD, true)
			L._crown_pix(ci, Vector2(r.position.x - 27.0, c.y), 2.0)
	for t in 2:
		var kr: Rect2 = b.king_rect(t)
		var x: float = kr.position.x + 66.0
		var y: float = kr.end.y if t == 1 else kr.position.y
		if bool((n.ward as Array)[t]):
			var r1: Rect2 = L.line_tag(ci, Vector2(x, y), "守られている", L.C_ACT, false)
			x = r1.end.x + 90.0
		if bool((n.phoenix as Array)[t]):
			L.line_tag(ci, Vector2(x + 21.0, y), "倒れても体力10", L.C_ATK, false)
	if int(b.v.turn_team) == 0 and not bool(b.v.over) and _counts_plays():
		var mr: Rect2 = b.mana_rect()
		var p := int(n.played)
		L.t_r(ci, L.f_body, Vector2(mr.end.x - 18.0, mr.end.y - 18.0), "この手番に出した札 %d" % p, 16, L.C_ACT if p > 0 else L.BONE_SOFT)


func _plate(ci: CanvasItem, c: Vector2, side: Color) -> void:
	var L = b.look
	var r := Rect2(L.snap(c - Vector2(27, 24)), Vector2(54, 48))
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.stair(ci, r, 3.0, 2, L.INK)
	L.stair_frame(ci, r, 3.0, 2, side)
	L._crown_pix(ci, r.get_center(), 3.0, 1.0, false)
	L.tc(ci, L.f_head, Vector2(c.x, r.end.y + 15.0), "王冠", 16, L.GOLD)


func draw_fx(ci: CanvasItem, it: Dictionary) -> bool:
	var L = b.look
	var k := clampf(float(it.t) / maxf(0.01, float(it.dur)), 0.0, 1.0)
	match String(it.kind):
		"crownfly":
			var p: Vector2 = it.pos
			var to: Vector2 = it.to
			for j in 5:
				var kk := clampf(k - j * 0.045, 0.0, 1.0)
				var q := _arc(p, to, kk)
				if j == 0:
					L._crown_pix(ci, L.snap(q), 4.0 if k < 0.85 else 3.0)
				elif k > j * 0.045:
					var s := 9.0 - j * 1.5
					ci.draw_rect(Rect2(L.snap(q) - Vector2(s, s) * 0.5, Vector2(s, s)), Color(L.GOLD, 0.8 - j * 0.15))
			return true
		"dice":
			_draw_dice(ci, it)
			return true
	return false


static func _arc(p: Vector2, to: Vector2, k: float) -> Vector2:
	var e := k * k * (3.0 - 2.0 * k)
	return p.lerp(to, e) + Vector2(0, -120.0 * 4.0 * e * (1.0 - e))


func _draw_dice(ci: CanvasItem, it: Dictionary) -> void:
	var L = b.look
	var rolls: Array = it.rolls
	var stops: Array = it.stops
	var t := float(it.t)
	var c: Vector2 = it.pos
	var n := rolls.size()
	var w := n * DIE + (n - 1) * 24.0
	var last: float = stops.back()
	var done := t >= last + 0.18
	var sum_w := 150.0
	var box := Rect2(L.snap(Vector2(c.x - (w + sum_w + 72.0) * 0.5, c.y - DIE * 0.5 - 36.0)), L.snap(Vector2(w + sum_w + 72.0, DIE + 72.0)))
	L.stair(ci, box.grow(3.0), 3.0, 3, L.INK2)
	L.stair(ci, box, 3.0, 3, L.INK)
	L.stair_frame(ci, box, 3.0, 3, L.C_ATK if done else L.BONE)
	for i in n:
		var stop := float(stops[i])
		var from := 0.0 if i == 0 else float(stops[i - 1])
		var face := int(rolls[i])
		var off := Vector2.ZERO
		var g := 0.0
		if t < stop:
			# 前の1個が止まるまでは速く、自分の番になったら、だんだん遅く
			var phase := t * 13.0
			if t > from:
				var u := clampf((t - from) / maxf(0.01, stop - from), 0.0, 1.0)
				phase = from * 13.0 + (stop - from) * 13.0 * (1.0 - pow(1.0 - u, 2.4)) / 2.4
				off = Vector2(0, -absf(sin(phase * PI)) * 18.0 * (1.0 - u * 0.7))
			else:
				off = Vector2(0, -absf(sin(phase * PI)) * 18.0)
			face = (int(phase) * 5 + i * 3 + int(it.seed)) % 6 + 1
			if t > stop - 0.02:
				face = int(rolls[i])
		elif t < stop + 0.12:
			g = 6.0
		var r := Rect2(L.snap(Vector2(box.position.x + 36.0 + i * (DIE + 24.0), c.y - DIE * 0.5) + off), Vector2(DIE, DIE)).grow(g)
		L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
		L.stair(ci, r, 3.0, 2, L.BONE if t >= stop else L.BONE_SOFT)
		for q in PIP[clampi(face, 1, 6)]:
			var pc := r.get_center() + Vector2((int(q) % 3 - 1) * 27.0, (int(q) / 3 - 1) * 27.0)
			ci.draw_rect(Rect2(pc - Vector2(9, 9), Vector2(18, 18)), L.INK)
	var sx := box.end.x - 36.0 - sum_w * 0.5
	if done:
		L.pnum(ci, Vector2(sx, c.y), str(int(it.sum)), 12.0 if t < last + 0.28 else 10.0, L.C_ATK)
	else:
		var so := 0
		for i in n:
			if t >= float(stops[i]):
				so += int(rolls[i])
		L.pnum(ci, Vector2(sx, c.y), str(so) if so > 0 else "?", 7.0, L.BONE_SOFT)


# ================================================================ 手札の説明に足す「いまの数」
const COUNT_TEXT := {"played": "この手番に出した札（この札も入れて）", "allies": "味方の駒（いま）", "fallen": "この手番に倒れた駒",
	"top_atk": "味方のいちばん高い攻撃力", "grave": "この対戦で倒れた味方の駒", "traps": "味方の罠", "loot": "この対戦で使った宝"}


func notes(a) -> Array:
	var out: Array = []
	if b.g == null or not (b.hand as Array).has(a) or a.card.is_empty():
		return out
	var seen := {}
	for key in a.card.keys():
		if not (a.card[key] is Array):
			continue
		for o in Cards.flat_ops(a.card[key]):
			if (o as Array).is_empty():
				continue
			var name := String(o[0])
			if name in ["dmgx", "buffx", "healx", "drawx", "summonx"] and COUNT_TEXT.has(String(o[2])) and not seen.has(String(o[2])):
				var what := String(o[2])
				seen[what] = true
				var n: int = Night.count(b.g, what, int(b.me), 0, 0) + (1 if what == "played" else 0)
				out.append({"mark": "", "name": "いま %d" % n, "desc": String(COUNT_TEXT[what]), "style": "note"})
			elif name == "regrave" and String(o[3]) == "last" and not seen.has("last"):
				seen["last"] = true
				var who := _fallen(String(o[1]), "last", 1)
				out.append({"mark": "", "name": "最後に倒れた駒", "desc": who if who != "" else "まだいない", "style": "note"})
			elif name == "regrave" and String(o[3]) == "high" and not seen.has("high"):
				seen["high"] = true
				var whos := _fallen(String(o[1]), "high", int(o[4]))
				out.append({"mark": "", "name": "いま戻る駒", "desc": whos if whos != "" else "まだいない", "style": "note"})
	return out


## いまその札で戻る駒の名前（ルールの側 ext/feast.gd と同じ並べ方。無ければ ""）。order＝"last" 倒れた順の新しい方から｜"high" コストの高い方から。
func _fallen(who: String, order: String, n: int) -> String:
	var got: Array = []
	for t in ([0] if who in ["mine", "mate", "me"] else ([1] if who == "foe" else [0, 1])):
		var i := 0
		for x in b.g.s.teams[t].get("grave", []):
			var p := String(x).split(",")
			var own := int(p[0])
			i += 1
			if (who == "mate" and own != (int(b.me) ^ 1)) or (who == "me" and own != int(b.me)):
				continue
			var c: Dictionary = Cards.get_card(p[3])
			got.append({"c": c, "at": int(p[1]) * 1000 + i, "cost": int(c.get("cost", 0)), "tie": int(p[1]) * 1000 + i if Cards.flag("blood_rules") else int(p[2])})
	if order == "high":
		got.sort_custom(func(a, d): return int(a.cost) > int(d.cost) if int(a.cost) != int(d.cost) else int(a.tie) > int(d.tie))
	else:
		got.sort_custom(func(a, d): return int(a.at) > int(d.at))
	got = got.slice(0, n)
	if got.size() == 1:
		var o: Dictionary = got[0].c
		return "%s（%dゴールド %d/%d）" % [String(o.get("name", "")), int(o.get("cost", 0)), int(o.get("atk", 0)), int(o.get("hp", 0))]
	return "・".join(got.map(func(e): return String(e.c.get("name", ""))))


# ================================================================ 騎乗の札を引っぱる
## その札は、味方の駒に重ねて出せるか（引っぱる動きを「札がついてくる」形にする）。
static func rides(a) -> bool:
	return a != null and (a.card.get("kw", []) as Array).has("ride")


## 引っぱっている間：味方の駒の上に来たら、その駒の頭の上へ吸いついて「乗せる」。戻り値＝吸いついた駒の uid（無ければ 0）。
func drag_ride(a, p: Vector2) -> int:
	var uid: int = b._aim_at(p)
	var u = _unit(uid) if uid > 0 else null
	if u == null:
		a.go(p, 0.0, 1.0, 0.0)
		return 0
	a.go(u.position + Vector2(0, -float(u.w) * 0.72), 0.0, 0.62 * float(u.w) / maxf(1.0, float(a.w)), 0.1)
	return uid


func draw_ride(ci: CanvasItem) -> void:
	if b.sel.is_empty() or not bool(b.sel.get("ride", false)):
		return
	var u = _unit(int(b.sel.get("on", 0)))
	var L = b.look
	if u != null:
		L.col_tag(ci, u.position + Vector2(0, float(u.w) * 0.2), "この駒に重ねる", 16, L.C_ACT)
	elif b._mouse.y < b.hand_top() - 10.0:
		L.col_tag(ci, b._mouse + Vector2(0, float(b.look.M.hand_w) * 0.7 + 21.0), "1体で出す" if bool(b.sel.get("free", true)) else "場がいっぱい。味方の駒に重ねる", 16, L.BONE)
