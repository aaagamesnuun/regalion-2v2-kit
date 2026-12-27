extends Node2D
## 札を「手に持つ」。
## 見た目だけ：ルールの状態にも乱数の列にも触らない。table.gd が、つかんだ・動かした・離したを伝え、紙1枚（paper.gd）を動かす。
## シャカパチ：手札の上で右ボタン（押している間つづく）。つかんだまま左右に振っても出る。手札の順番は変わらない。

const Paper = preload("paper.gd")
const Lab = preload("lab.gd")
const InkArt = preload("res://src/battle/ink_art.gd")
const GROUP := "札をつかむ"
const OPEN_SCALE := 1.04
const DRAG_W := 216.0          # 引っぱっている間の札の幅

var b
var main: Node2D
var mate: Node2D
var shown: Node2D              # 出した札（まんなかで見せている間）
var _shown_t := 0.0
var _shown_w := 0.0
const TAP_MS := 350           # これより短く、動かさずに離したら「クリック」

var state := ""                # ""｜hold（その場でつかむ）｜act（クリック：絵が演じる）｜drag｜aim｜back（戻る）｜shaka
var mouse := Vector2.ZERO
var down_at := Vector2.ZERO
var reach := 90.0
var t := 0.0
var _down_ms := 0
var _turns: Array = []         # 左右に振った折り返しの時刻
var _dir := 0.0
var _far := 0.0
var _warm_t := 0.0
var _cyc := 0.0                # シャカパチの1回の中の位置（0〜1）
var _front := 0                # 前にある方（0＝main）
var _hit := false
var _shaking := false          # 右ボタンでなく、振って出している
var _stop := false             # 離した：いまの1回を終えたら戻る
var _c := Vector2.ZERO


static func reg() -> void:
	Lab.reg_pick("hold_style", "持った札の動き", "paper", ["paper", "old"], GROUP, ["紙（奥行き・しなり）", "前の形（引っぱると平ら）"])
	Lab.reg_bool("hold_motion", "持つと、絵の中が動く", true, GROUP)
	Lab.reg_bool("hold_show", "出したとき、絵の中を見せる", true, GROUP)
	Lab.reg_bool("act_click", "クリックすると、絵が演じる", true, GROUP)
	Lab.reg_bool("act_land", "場に出たとき、絵が演じる", true, GROUP)
	Lab.reg("hold_tilt", "傾きの大きさ", 1.0, 0.4, 1.6, 0.1, GROUP, "×")
	Lab.reg("hold_depth", "窓の深さ", 1.0, 0.0, 2.0, 0.1, GROUP, "×")
	Lab.reg("hold_bend", "紙のしなり", 1.0, 0.0, 2.0, 0.1, GROUP, "×")
	Lab.reg_pick("hold_dir", "傾く向き", "in", ["in", "out"], GROUP, ["マウスの側が沈む", "マウスの側が浮く"])
	Lab.reg_bool("shaka_on", "シャカパチ（右ボタン・振る）", true, GROUP)
	Lab.reg("shaka_rate", "シャカパチの速さ", 4.5, 2.0, 9.0, 0.5, GROUP, "回/秒")


func setup(table) -> void:
	b = table
	z_index = 70
	mate = Paper.new()
	add_child(mate)
	mate.setup(b)
	main = Paper.new()
	add_child(main)
	main.setup(b)
	shown = Paper.new()
	b.lay_top.add_child(shown)
	shown.setup(b)
	shown.z_index = 9           # 手札より前、演出（10〜）より後ろ


func paper_on() -> bool:
	return String(Lab.val("hold_style", "paper")) == "paper" and not b.instant


func busy() -> bool:
	return state != ""


func holds(a) -> bool:
	return main.on and main.src == a


func _prep(p) -> void:
	p.depth_k = float(Lab.val("hold_depth", 1.0))
	p.bend_k = float(Lab.val("hold_bend", 1.0))
	p.card.art.set_motion(bool(Lab.val("hold_motion", true)))


## つかんだ：a＝手札の札か、場の駒の見本。
func grab(a, at: Vector2, hand: bool) -> void:
	if not paper_on() or a == null or not a.ink() or a.face_down or spectating():
		return
	_clear()
	main.take(a, at, float(b.look.open_w()) if hand else a.w, hand)
	_prep(main)
	state = "hold"
	mouse = at
	down_at = at
	_down_ms = Time.get_ticks_msec()
	t = 0.0
	_turns = []
	_dir = 0.0
	_far = at.x
	# 手に取った瞬間、紙が少ししなる
	main.bend_v = Vector3(1.4, -3.0, 0.8) * main.bend_k


func spectating() -> bool:
	return bool(b.spectator)


func move(at: Vector2) -> void:
	if state == "hold" or state == "drag":
		_count_turns(at.x)
	mouse = at


## 左右に3回折り返したら「振った」。
func _count_turns(x: float) -> void:
	var now := Time.get_ticks_msec()
	var d := signf(x - _far)
	if d == 0.0:
		return
	if d == _dir:
		_far = x
	elif absf(x - _far) > 34.0:
		_dir = d
		_far = x
		_turns.append(now)
		_turns = _turns.filter(func(q): return now - int(q) < 620)
		if _turns.size() >= 4 and bool(Lab.val("shaka_on", true)) and main.on and b.hand.has(main.src):
			_shaking = true
			_shaka_begin()


## 引っぱりが始まった（出す・対象を選ぶ）。
func pull(aim: bool) -> void:
	if state == "hold":
		state = "aim" if aim else "drag"
		main.stiff = 1.6


## 離した・やめた：もとの場所へ戻る。
func release() -> void:
	if state == "shaka" and _shaking:
		_stop = true
	elif state == "hold" and tapped() and main.card.art.act():
		state = "act"
		t = 0.0
		main.stiff = 1.0
	elif state in ["hold", "drag", "aim"]:
		state = "back"
		t = 0.0
		main.stiff = 1.0


## いまの押しが、動かさずに短く離した「クリック」か。
func tapped() -> bool:
	return bool(Lab.val("act_click", true)) and Time.get_ticks_msec() - _down_ms < TAP_MS and mouse.distance_to(down_at) < 14.0


## 出した：紙から、本物の札へ渡す（stage.play が動かす）。
func played(a) -> void:
	if not holds(a):
		return
	var p := main.position
	var k: float = main.scale.x * main.w0
	a.set_meta("from_paper", [p, k])
	a.set_meta("paper_pose", [main.ang, main.bend, main.spin, main.lift])
	main.drop()
	_clear()


## 出した札を、紙のまま見せる：場所と大きさは stage の動きに付いていき、向きだけこちらで揺らす。場の駒に変わったら終わる。
func show_card(a) -> void:
	if a == null or not a.ink() or a.face_down:
		return
	shown.take(a, a.position, a.w, a.open)
	_prep(shown)
	shown.direct = true
	shown.grab = Vector2.ZERO
	_shown_t = 0.0
	_shown_w = a.w
	if a.has_meta("paper_pose"):
		var q: Array = a.get_meta("paper_pose")
		a.remove_meta("paper_pose")
		shown.ang = q[0]
		shown.bend = q[1]
		shown.lift = q[3]
	_show_follow(0.0)


## 見せ終わり：紙から本物の札へ。生の3Dも渡す。
func show_end(a) -> void:
	if shown.on and shown.src == a:
		a.set_art_sides(true)
		shown.drop()


func _show_follow(delta: float) -> void:
	var a = shown.src
	if a == null or not is_instance_valid(a) or a.gone or a.mode != "show" or a.w != _shown_w or a.face_down:
		shown.drop()
		return
	_shown_t += delta
	var k := smoothstep(0.0, 0.3, _shown_t)
	shown.to = a.position
	shown.scale_to = a.scale.x
	shown.scale = a.scale
	shown.spin_to = a.rotation
	var v: Vector2 = shown.vel
	shown.ang_to = Vector2(sin(_shown_t * 3.4) * 0.36, -cos(_shown_t * 2.5) * 0.16) * k * float(Lab.val("hold_tilt", 1.0)) + Vector2(clampf(v.x / 3200.0, -0.35, 0.35), clampf(v.y / 3200.0, -0.3, 0.3))
	shown.bend_to = Vector3(-clampf(absf(v.x) / 3000.0, 0.0, 0.5), -clampf(absf(v.y) / 3000.0, 0.0, 0.4), 0.0)
	shown.tick(delta)


## 全部やめる（場面が変わった・札が消えた）。
func _clear() -> void:
	main.drop()
	mate.drop()
	state = ""
	_shaking = false
	_stop = false


# ---------------------------------------------------------------- シャカパチ
## 右ボタン。押した＝始まり、離した＝いまの1回を終えて戻る。受けたら true。
func right(pressed: bool, at: Vector2) -> bool:
	mouse = at
	if not pressed:
		if state == "shaka" and not _shaking:
			_stop = true
			return true
		return false
	if not paper_on() or not bool(Lab.val("shaka_on", true)) or spectating() or not b.sel.is_empty() or state == "shaka":
		return false
	var a = main.src if state == "hold" else b._hand_at(at)
	if a == null or not b.hand.has(a) or not a.ink() or a.face_down:
		return false
	if state != "hold":
		_clear()
		main.take(a, at, float(b.look.open_w()), true)
		_prep(main)
	_shaking = false
	_shaka_begin()
	return true


func _shaka_begin() -> void:
	state = "shaka"
	_stop = false
	_cyc = 0.0
	_front = 0
	_hit = false
	_c = main.position
	var i: int = b.hand.find(main.src)
	var o = null
	for j in [i + 1, i - 1]:
		if j >= 0 and j < b.hand.size() and is_instance_valid(b.hand[j]) and b.hand[j].ink() and not b.hand[j].face_down:
			o = b.hand[j]
			break
	if o != null:
		mate.take(o, o.position, main.w0, true)
		_prep(mate)
		mate.direct = true
	main.direct = true
	b.sfx.play("shaka", -5.0)


func _shaka(delta: float) -> void:
	var rate := float(Lab.val("shaka_rate", 4.5))
	_cyc += delta * rate
	var center := mouse + Vector2(0, -20.0)
	_c = _c.lerp(center.clamp(Vector2(260, 330), b.sz - Vector2(260, 300)), 1.0 - exp(-delta * 13.0))
	var k := 0.86
	var w: float = main.w0 * k
	var f = main if (_front == 0 or not mate.on) else mate
	var r = mate if f == main else main
	main.scale_to = k
	mate.scale_to = k
	var u := clampf(_cyc, 0.0, 1.0)
	# 手首の返し：2枚まとめて小さく揺れる
	var sway := sin(u * TAU)
	var base := _c + Vector2(sway * 9.0, absf(sway) * -7.0)
	if mate.on:
		# 後ろの札が横へ抜けて（〜0.5）、前へ回って、叩きつける（〜0.82）
		var side := 1.0 if _front == 0 else -1.0
		var out := sin(clampf(u / 0.82, 0.0, 1.0) * PI)
		var fall := smoothstep(0.42, 0.82, u)
		var back_p := Vector2(20.0 * side, -9.0)
		r.to = base + back_p.lerp(Vector2.ZERO, fall) + Vector2(out * w * 0.5 * side, -out * 26.0)
		r.spin_to = lerpf(0.05 * side, 0.0, fall) + out * 0.24 * side
		r.ang_to = Vector2(-out * 0.5 * side, 0.1 * out)
		r.bend_to = Vector3(-0.5 * out, 0.12 * out, 0.0)
		f.to = base + Vector2.ZERO.lerp(Vector2(-20.0 * side, -9.0), fall)
		f.spin_to = lerpf(0.0, -0.05 * side, fall)
		f.ang_to = Vector2(0.14 * out * side, -0.05 * out)
		f.bend_to = Vector3(0.1 * out, 0.0, 0.0)
		r.z_index = 1 if u > 0.45 else 0
		f.z_index = 0 if u > 0.45 else 1
		r.lift_to = 1.0
		f.lift_to = 0.7
	else:
		# 1枚だけのとき：指で弾いて、しならせる
		var press := sin(clampf(u / 0.7, 0.0, 1.0) * PI * 0.5) * (1.0 if u < 0.7 else 0.0)
		main.to = base
		main.spin_to = 0.03 * sway
		main.ang_to = Vector2(0.1 * sway, -0.28 * press)
		main.bend_to = Vector3(0.0, -0.75 * press, 0.0)
	if not _hit and _cyc >= (0.82 if mate.on else 0.7):
		_hit = true
		b.sfx.play("pachi", -1.0, randf_range(0.94, 1.08))
		main.flick(0.75)
		if mate.on:
			mate.flick(0.55)
		_c += Vector2(randf_range(-3.0, 3.0), 6.0)
	if _cyc >= 1.0:
		_cyc = fmod(_cyc, 1.0)
		_hit = false
		if mate.on:
			_front = 1 - _front
		var quiet: bool = _shaking and (_turns.is_empty() or Time.get_ticks_msec() - int(_turns.back()) > 330)
		if _stop or quiet:
			_shaka_end(quiet)
		else:
			b.sfx.play("shaka", -9.0, randf_range(0.95, 1.12))


func _shaka_end(still_held: bool) -> void:
	for p in [main, mate]:
		p.direct = false
		p.spin_to = 0.0
		p.ang_to = Vector2.ZERO
		p.bend_to = Vector3.ZERO
	main.z_index = 1
	mate.z_index = 0
	mate.lift_to = 0.0
	var held: bool = still_held and (not b.press.is_empty() or not b.sel.is_empty())
	_shaking = false
	_stop = false
	_turns = []
	if held:
		state = "hold" if not b.press.is_empty() else ("drag" if String(b.sel.get("kind", "")) == "drag" else "aim")
	else:
		state = "back"
		t = 0.0


# ---------------------------------------------------------------- 毎コマ
func tick(delta: float) -> void:
	_warm_t -= delta
	if _warm_t <= 0.0:
		_warm_t = 0.4
		_warm()
	if shown.on:
		_show_follow(delta)
	if state == "":
		if mate.on:
			_home(mate, delta)
			mate.tick(delta)
		return
	if not main.on or main.src == null or not is_instance_valid(main.src) or main.src.gone or b.phase != "play":
		_clear()
		return
	t += delta
	var k_tilt := float(Lab.val("hold_tilt", 1.0))
	var dir := 1.0 if String(Lab.val("hold_dir", "in")) == "in" else -1.0
	var a = main.src
	var half: Vector2 = b.sz * 0.5
	main.look_off = ((main.position - half) / half).limit_length(1.0)
	match state:
		"hold":
			# その場で持っている：つまんだ所からのずれで傾く。いっぱいまで約 23°
			var rel := ((mouse - down_at) / reach).limit_length(1.0)
			main.ang_to = Vector2(rel.x * 0.42, rel.y * 0.34) * k_tilt * dir
			main.to = _spot(a) + (mouse - down_at).limit_length(120.0) * 0.16
			main.scale_to = OPEN_SCALE if a != b.inspect else 1.06 * (1.0 if b.ph == null else a.scale.x)
			main.bend_to = Vector3(-0.10 * absf(rel.x), 0.05, 0.10 * rel.x * rel.y)
			main.spin_to = 0.0
		"act":
			# クリックした：演じ終わるまで手元に浮かせておく。マウスで覗く向きが変わる。ほかの手札に触れたら、もとへ戻る
			var see: Vector2 = ((mouse - main.position) / (reach * 2.2)).limit_length(1.0)
			main.ang_to = Vector2(see.x * 0.3, see.y * 0.22) * k_tilt * dir
			main.to = _spot(a)
			main.scale_to = OPEN_SCALE if a != b.inspect else 1.06 * (1.0 if b.ph == null else a.scale.x)
			main.bend_to = Vector3.ZERO
			main.spin_to = 0.0
			if not main.card.art.acting() or (b.hover != null and b.hover != a and b.hand.has(b.hover)):
				state = "back"
				t = 0.0
		"drag":
			var k := DRAG_W / float(main.w0)
			main.scale_to = k
			main.to = mouse - main.grab * main.scale.x * 0.85
			_trail(k_tilt)
		"aim":
			# 対象を選んでいる：手元に浮かせて、狙う先を向く
			var aim: Vector2 = ((mouse - main.position) / Vector2(700.0, 600.0)).limit_length(1.0)
			main.scale_to = 232.0 / float(main.w0)
			main.to = a.position + Vector2(0, -26.0)
			main.ang_to = Vector2(aim.x * 0.38, aim.y * 0.32) * k_tilt * dir
			main.bend_to = Vector3(-0.08, 0.08, 0.0)
			main.spin_to = aim.x * 0.05
		"back":
			_home(main, delta)
			if not main.on:
				state = ""
				if mate.on:
					mate.tick(delta)
				return
		"shaka":
			_shaka(delta)
	if mate.on:
		if state != "shaka":
			_home(mate, delta)
		mate.tick(delta)
	main.tick(delta)


func _spot(a) -> Vector2:
	return a.position


## 引っぱっている間：速さで傾き、進む側が沈んで、後ろがひらひら遅れる。止まると、紙がふるえて止まる。
func _trail(k_tilt: float) -> void:
	var v: Vector2 = main.vel
	main.ang_to = Vector2(clampf(v.x / 2300.0, -0.5, 0.5), clampf(v.y / 2300.0, -0.42, 0.42)) * k_tilt
	main.bend_to = Vector3(-clampf(absf(v.x) / 2600.0, 0.0, 0.55), -clampf(absf(v.y) / 2600.0, 0.0, 0.5), clampf(v.x * v.y / 3.0e6, -0.35, 0.35))
	var arm: float = clampf(-main.grab.y / 240.0, -1.0, 1.0)      # 上をつまめば、下が遅れて振れる
	main.spin_to = clampf(v.x / 9000.0, -0.16, 0.16) * (arm if absf(arm) > 0.25 else 0.25)


## もとの札の場所と大きさへ戻って、入れ替わる。
func _home(p, delta: float) -> void:
	var a = p.src
	if a == null or not is_instance_valid(a):
		p.drop()
		return
	p.to = a.position
	p.scale_to = a.w * a.scale.x / float(p.w0)
	p.ang_to = Vector2.ZERO
	p.bend_to = Vector3.ZERO
	p.spin_to = 0.0
	p.lift_to = 0.0
	var near: bool = p.position.distance_to(p.to) < 5.0 and absf(p.scale.x - p.scale_to) < 0.03 and p.ang.length() < 0.05
	if near:
		# 閉じた札の形へ、短く溶ける
		a.modulate.a = 1.0
		p.fade -= delta / 0.09
		if p.fade <= 0.0 or a.w >= p.w0 - 1.0:
			p.drop()


## 手札の札の絵を、つかむ前に用意しておく。触れている札が先。
func _warm() -> void:
	if b.phase != "play" or not bool(Lab.val("hold_motion", true)) or not paper_on() or spectating():
		return
	var ids: Array = []
	if b.hover != null and is_instance_valid(b.hover) and b.hover.ink():
		ids.append(String(b.hover.art.ink))
	for a in b.hand:
		if is_instance_valid(a) and a.ink() and not ids.has(String(a.art.ink)):
			ids.append(String(a.art.ink))
	InkArt.warm(ids)
