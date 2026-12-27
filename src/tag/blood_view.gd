extends RefCounted
## 血盟（pools/night_k.gd）の見せ方。血を払う・誓いが立つ・立ち上がる・半分・王の血が盤に滲む。
## 卓（b＝src/tag/table.gd）とのつなぎ目は mitori_view.gd と同じ：_show ／ _sync ／ look2 の draw_hud・draw_fx。
## ルールの状態は持たない。ほかの箱では何も描かない。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const GROUP := "血盟"
const RED := Color(1.0, 0.16, 0.12)
const BLOOD := Color(0.72, 0.05, 0.08)
const DARK := Color(0.34, 0.02, 0.05)
const PX := 3.0

var b
var seep := [0.0, 0.0]            # 滲みの量（味方・敵、0〜1）
var _tw: Tween = null


static func reg() -> void:
	Lab.reg_bool("bl_seep", "王の血が、盤に滲む", true, GROUP)
	Lab.reg_bool("bl_lines", "血盟の、始まりと終わりの一言", true, GROUP)


static func on() -> bool:
	return Cards.flag("blood_rules")


static func open_line() -> String:
	return "血で誓ったことは、死んでも終わらない。" if on() and bool(Lab.val("bl_lines", true)) else ""


## 決着の一言。引き分け（二人の王が同じ時に倒れる）だけは、誓いが終わる。
static func end_line(winner: int) -> Array:
	if not (on() and bool(Lab.val("bl_lines", true))):
		return []
	return ["敵の王は倒れた。", "朝には、また座っている。"] if winner == 0 else (["王は倒れた。", "朝には、また座っている。"] if winner == 1 else ["赤い輪が消えた。", "もう、だれも起き上がらない。"])


func setup(battle) -> void:
	b = battle
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--blood_demo="):      # 撮影用：始まって3秒で、出来事だけを流す（pay3,oath,rise,halve,low）
			b.get_tree().create_timer(3.0).timeout.connect(_demo.bind(String(a).substr(13).split(",")))


func _demo(list: Array) -> void:
	if b.g == null:
		return
	for x in list:
		match String(x):
			"board":      # 4つの希少度を、両方の列に並べる
				for t in 2:
					(b.g.board(t) as Array).clear()
				for i in 4:
					b.g._summon(i / 2, ["nk009", "nk052", "nk080", "nk095"][i])
					b.g._summon(2 + i / 2, ["nk095", "nk080", "nk052", "nk009"][i])
				b.g.events.clear()
				b._sync()
				b._redraw()
				return
			"oath":
				b.g.events.append({"t": "oath_up", "team": 0, "seat": 0})
			"rise":
				b.g.events.append({"t": "oath_rise", "team": 0, "n": 10, "life": 10})
			"halve":
				var l := int(b.v.life[1])
				b.g.events.append({"t": "halve", "team": 1, "n": l / 2, "life": l - l / 2})
			"low":
				b.v.life = [3, 6]
				sync()
			_ when String(x).begins_with("pay"):
				var n := int(String(x).substr(3))
				b.g.events.append({"t": "pay", "team": 0, "seat": 0, "n": n, "life": int(b.v.life[0]) - n})
	b._pump()


func _se(name: String, db: float, pitch: float, alt: String, alt_db: float, alt_pitch: float) -> void:
	if b.sfx.pack.has(name):
		b.sfx.play(name, db, pitch)
	else:
		b.sfx.play(alt, alt_db, alt_pitch)


# ================================================================ 盤に滲む血
## 王の体力が減るほど、王の板から盤へ赤いドットが広がる。
func sync() -> void:
	if b.look.bg == null:
		return
	var want := [0.0, 0.0]
	if on() and bool(Lab.val("bl_seep", true)) and String(b.phase) in ["play", "over"] and b.g != null:
		var full := maxf(1.0, float(b.g.cfg.get("life", 25)))
		for t in 2:
			want[t] = clampf(1.0 - float(b.v.life[t]) / full, 0.0, 1.0)
	if is_equal_approx(want[0], seep[0]) and is_equal_approx(want[1], seep[1]):
		return
	if _tw != null and _tw.is_valid():
		_tw.kill()
	var from: Array = seep.duplicate()
	seep = want
	if b.instant or want == [0.0, 0.0]:
		_seep_set(1.0, from, want)
		return
	_tw = b.create_tween()
	_tw.tween_method(_seep_set.bind(from, want), 0.0, 1.0, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _seep_set(k: float, from: Array, want: Array) -> void:
	var m: ShaderMaterial = b.look.bg.material
	var r0: Rect2 = b.king_rect(0)
	var r1: Rect2 = b.king_rect(1)
	m.set_shader_parameter("seep", Vector2(lerpf(from[0], want[0], k), lerpf(from[1], want[1], k)))
	m.set_shader_parameter("seep_a", r0.get_center())
	m.set_shader_parameter("seep_b", r1.get_center())


# ================================================================ 出来事
## true を返したら、卓は何もしない。
func feed(e: Dictionary) -> bool:
	if not on():
		return false
	match String(e.get("t", "")):
		"pay":
			await _pay(e)
			return true
		"oath_up":
			(b.v.night.phoenix as Array)[int(e.team)] = true
			await _oath_up(int(e.team))
			return true
		"oath_rise":
			(b.v.night.phoenix as Array)[int(e.team)] = false
			await _oath_rise(e)
			return true
		"halve":
			await _halve(e)
			return true
	return false


## 王の板の数字のあたり。
func _num_at(team: int) -> Vector2:
	var r: Rect2 = b.king_rect(team)
	return Vector2(r.position.x + 138.0, r.end.y - 42.0)


## 血を払う：王の数字から、払う数だけの大きなしずくが、出す札のほうへ飛ぶ。数字は、しずくが離れるたびに1つずつ減る。
func _pay(e: Dictionary) -> void:
	var team := int(e.team)
	var n := int(e.n)
	var to_life := int(e.life)
	if b.instant:
		b.v.life[team] = to_life
		return
	var from := _num_at(team)
	var to: Vector2 = b.stage.src.pos if b.stage.src.has("pos") else Vector2(b.sz.x * 0.5, b.mid_y() + (150.0 if team == 0 else -150.0))
	var shown := mini(n, 8)
	_se("pay", 0.0, 1.0, "poison", 1.0, 0.7)
	for i in shown:
		b.fx.add({"kind": "blooddrop", "pos": from + Vector2(randf_range(-16, 16), 0), "to": to + Vector2(randf_range(-46, 46), randf_range(-40, 40)), "bow": randf_range(-90.0, -30.0), "dur": 0.42 + i * 0.015})
		b.v.life[team] = to_life + int(round(float(n) * (1.0 - float(i + 1) / shown)))
		b.stage._king_fx(team, "hit", 0.2, 0.35)
		await b._wait(0.07)
	b.v.life[team] = to_life
	b.look.ctag_fx(Vector2(b.king_rect(team).get_center().x, b.king_rect(team).position.y - 30.0 if team == 0 else b.king_rect(team).end.y + 34.0), "血を%d払う" % n, RED, 32, 1.1)
	b.lay_hud.queue_redraw()
	sync()
	await b._wait(0.4)


## 誓いが立つ：王の板のうしろに、赤い輪が一周ひかれる。
func _oath_up(team: int) -> void:
	b.lay_hud.queue_redraw()
	if b.instant:
		return
	var c: Vector2 = b.king_rect(team).get_center()
	_se("oath", 0.0, 1.0, "crown", -1.0, 0.6)
	b.fx.add({"kind": "bloodring", "pos": c, "r": 210.0, "dur": 1.25})
	b.look.ctag_fx(c + Vector2(0, 92.0 if team == 1 else -96.0), "誓いが立つ", RED, 32, 1.3)
	await b._wait(0.8)


## 立ち上がる：盤が赤く沈み、輪がもう一度閉じて、王が立つ。1試合に1度あるかどうかの場面なので、長く見せる。
func _oath_rise(e: Dictionary) -> void:
	var team := int(e.team)
	var life := int(e.life)
	b.stage.king_out[team] = false
	if b.instant:
		b.v.life[team] = life
		return
	b.v.life[team] = 0
	b.lay_hud.queue_redraw()
	var c: Vector2 = b.king_rect(team).get_center()
	_se("rise", 1.0, 1.0, "hit_face", 2.0, 0.5)
	b.fx_top.add({"kind": "flash", "col": BLOOD, "a": 0.7, "dur": 1.1})
	b.fx.add({"kind": "bloodring", "pos": c, "r": 300.0, "dur": 1.7})
	await b._wait(0.55)
	b.fx.add({"kind": "rays", "pos": c, "col": RED, "r": 340.0, "dur": 0.8})
	for i in life:
		b.v.life[team] = i + 1
		b.stage._king_fx(team, "heal", 0.2)
		b.sfx.play("place", -8.0, 0.7 + i * 0.06)
		await b._wait(0.06)
	b.v.life[team] = life
	sync()
	b.look.fx_banner("まだ、死ねない。", "%sの王が、体力%dで立ち上がった" % ["味方" if team == 0 else "敵", life], RED if team == 0 else b.look.C_FOE, {"tsize": 72, "dur": 1.7})
	await b._wait(1.3)


## 半分：数字が半分に割れる。
func _halve(e: Dictionary) -> void:
	var team := int(e.team)
	b.v.life[team] = int(e.life)
	if b.instant:
		return
	var r: Rect2 = b.king_rect(team)
	_se("oath", -2.0, 0.8, "hit_face", 1.0, 0.6)
	b.fx.add({"kind": "slashline", "pos": r.get_center(), "len": r.size.x + 120.0, "dur": 0.4})
	b.stage._king_fx(team, "hit", 0.5, 2.0)
	b.stage._num(b.stage._king_num_pos(team), -int(e.n), 40.0, true, 0.12)
	b.look.ctag_fx(Vector2(r.get_center().x, r.end.y + 34.0 if team == 1 else r.position.y - 30.0), "半分", RED, 32, 1.1)
	b.lay_hud.queue_redraw()
	sync()
	await b._wait(0.7)


# ================================================================ 描く
## 誓いが立っている王：王冠のまわりに赤い輪。
func draw_hud(ci: CanvasItem) -> void:
	if not on() or b.v.is_empty() or not b.v.has("night"):
		return
	for t in 2:
		if bool((b.v.night.phoenix as Array)[t]):
			var r: Rect2 = b.king_rect(t)
			_ring(ci, Vector2(r.position.x + 54.0, r.get_center().y), 39.0, 1.0, 3.0, RED)


func draw_fx(ci: CanvasItem, it: Dictionary) -> bool:
	var k := clampf(float(it.t) / maxf(0.01, float(it.dur)), 0.0, 1.0)
	var p: Vector2 = it.get("pos", Vector2.ZERO)
	match String(it.kind):
		"blooddrop":
			for j in range(5, -1, -1):
				var kk := clampf(k * 1.12 - j * 0.045, 0.0, 1.0)
				if kk <= 0.0 or kk >= 1.0:
					continue
				var e := kk * kk * (3.0 - 2.0 * kk)
				var q: Vector2 = p.lerp(it.to, e) + Vector2(0, sin(e * PI) * float(it.bow))
				var s := (12.0 - j * 1.8) if j > 0 else 15.0
				_px(ci, q, s, RED if j == 0 else (BLOOD if j < 3 else DARK))
				if j == 0:
					_px(ci, q + Vector2(-3, -3), 3.0, Color(1.0, 0.7, 0.66))
			if k > 0.82:      # 届いた所で、はねる
				var h := (k - 0.82) / 0.18
				for i in 7:
					var a := i * 0.9 + float(int(it.seed) % 7)
					_px(ci, (it.to as Vector2) + Vector2(cos(a), sin(a) * 0.7) * (8.0 + 34.0 * h), 6.0 * (1.0 - h) + 2.0, BLOOD)
			return true
		"bloodring":
			var grow := 1.0 - pow(1.0 - minf(1.0, k / 0.55), 3.0)
			var out := clampf((k - 0.72) / 0.28, 0.0, 1.0)
			if out > 0.0 and fmod(k * 40.0, 1.0) < out * 0.8:
				return true
			_ring(ci, p, float(it.r) * (0.94 + 0.06 * grow), grow, 6.0, RED, out)
			return true
		"slashline":
			var w := float(it.len) * minf(1.0, k * 5.0)
			var d := Vector2(1.0, -0.34).normalized()
			var n := int(w / 6.0)
			for i in n:
				var u := float(i) / maxf(1.0, n - 1.0)
				var th := 12.0 * sin(u * PI) * (1.0 - k)
				_px(ci, p + d * (u - 0.5) * float(it.len), maxf(3.0, th), Color(1, 0.93, 0.88) if k < 0.4 else RED)
			return true
	return false


static func _px(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	var z := maxf(PX, roundf(s / PX) * PX)
	ci.draw_rect(Rect2(((c - Vector2(z, z) * 0.5) / PX).round() * PX, Vector2(z, z)), col)


## ドットの輪（k＝ひかれた割合。上から右まわり）。血で書いたように、太さにむらがあり、下へ少し垂れる。
static func _ring(ci: CanvasItem, c: Vector2, r: float, k: float, u: float, col: Color, thin: float = 0.0, start: float = -PI * 0.5) -> void:
	var n := int(TAU * r / u * 1.15)
	var m := int(n * k)
	var last := Vector2.INF
	for i in m:
		var a := start + TAU * float(i) / n
		var q := ((c + Vector2(cos(a), sin(a)) * r) / u).round() * u
		if q == last:
			continue
		last = q
		var w := u * (2.0 if sin(a * 3.0 + 1.0) + sin(a * 7.0) > 0.2 and thin < 0.5 else 1.0)
		ci.draw_rect(Rect2(q - Vector2(w, w) * 0.5, Vector2(w, w)), col)
	if k > 0.6:
		for j in 5:
			var a := 0.5 + j * 0.53
			if fposmod(a - start, TAU) / TAU > k:
				continue
			var q := ((c + Vector2(cos(a), sin(a)) * r) / u).round() * u
			var l := roundf(r * (0.08 + 0.13 * absf(sin(j * 2.3 + 0.7))) * clampf((k - 0.6) * 3.0, 0.0, 1.0) / u) * u
			ci.draw_rect(Rect2(q.x - u * 0.5, q.y, u, l), col.darkened(0.15))


# ================================================================ パック（swap_view.gd・build_view.gd から）
## 開封の「ため」：★は赤い輪が半分、☀は一周とじる。札の裏の上に描く。t＝秒、full＝神話、out＝めくったあとの秒（めくる前は負）。
static func omen(ci: CanvasItem, c: Vector2, t: float, t2: float, full: bool, out: float) -> void:
	var k := 0.5 * (1.0 - pow(1.0 - clampf(t / 0.9, 0.0, 1.0), 3.0))
	if full:
		k = 0.5 + 0.5 * (1.0 - pow(1.0 - clampf(t2 / 0.9, 0.0, 1.0), 2.0))
	if out < 0.0:
		_ring(ci, c, 111.0, k, 6.0, RED, 0.0, PI)
	elif out < 0.45 and fmod(out * 30.0, 1.0) > out:
		_ring(ci, c, 111.0 + 180.0 * out / 0.45, k, 6.0, BLOOD, 1.0, PI)


## 血盟のパックの表：王冠のかわりに赤い輪、封の帯は血の色で、下へ垂れる。
static func pack_face(ci: CanvasItem, c: Vector2) -> void:
	_ring(ci, c, 63.0, 1.0, 6.0, RED)


static func pack_drips(ci: CanvasItem, band: Rect2, off: float) -> void:
	for j in 9:
		var x := band.position.x + band.size.x * (0.06 + 0.11 * j) + (off if j > 4 else -off)
		var l := roundf((6.0 + 39.0 * absf(sin(j * 2.7 + 0.8))) / 3.0) * 3.0
		ci.draw_rect(Rect2(roundf(x / 3.0) * 3.0, band.end.y, 6.0 if j % 2 == 0 else 3.0, l), DARK.lerp(BLOOD, 0.45))
