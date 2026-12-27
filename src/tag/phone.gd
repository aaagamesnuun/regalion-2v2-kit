extends RefCounted
## スマホ・タブレット（指で遊ぶ画面）のときだけ働く物。table.gd の ph（PC では null）。
## 持つ物：安全な幅（切り欠き）・対戦の配置・字の底上げ・指の操作・大きな見本・画面ごとの拡大・題の画面。ルールには触らない。
##
## 画面は横向き、高さ 1080 の座標のまま（844×390 のスマホで 1 単位＝0.36px）。だから字は 24〜48 で書く。
##   ・対戦：この版の配置（下の …_rect）。小さな 16 の字は、板を描く間だけ 22 に上がる（util.gd の up）。
##   ・ほかの画面：使っている所だけを大きく写す（roi → 画面全体の変形 canvas_transform。指の場所も同じ式で戻す）。
## ページ側（web/）が window.__phone = {on, l, t, r, b, w, h}（ゲームの向きの CSS px）を渡す。試験は引数 --phone か --phone=左,上,右,下（単位は座標）。

const U = preload("res://src/battle/util.gd")
const Lab = preload("lab.gd")
const Cards = preload("cards.gd")
const Patterns = preload("patterns.gd")
const RoomOpts = preload("room_opts.gd")
const Charm = preload("charm.gd")
const Charm3D = preload("charm3d.gd")
const MateView = preload("mate_view.gd")
const CoinTip = preload("coin_tip.gd")
const OFF := Vector2(-9999, -9999)
const HOLD := 0.35                 # 駒・小札を長押しして、見本が出るまでの秒
const TAP_MS := 380
const TAP_D := 30.0
const PEEK_H := 772.0              # 見本の高さ
const GLOSS_K := 1.8               # 見本のとなりの説明の倍率（16 → 29）

var b
var arg := ""
var ins := [0.0, 0.0, 0.0, 0.0]    # 安全な幅：左・上・右・下
var finger := false                # 指が付いている
var down_at := Vector2.ZERO
var down_ms := 0
var wait_a = null                  # 長押しを待っている駒
var was = null                     # 押す前に見本に出ていた札
var peek_r := Rect2()              # 見本の札の場所（出ていなければ大きさ 0）
var gloss_r := Rect2()
var on_peek := false               # 見本を押している
var view := Transform2D.IDENTITY   # いまの画面の拡大
var os_base := 1.0
var bld := {}                      # デッキ作りの指 {at, ms, drag, held}
var swipe := {}                    # 一覧を指で送っている {at, go}
var picker := false                # 題の画面で「ほかの箱」を開いている
var coins: Node2D                  # 題の画面の丸い札の層（油絵の絵なので、なめらかに縮めて描く）
var tip                            # 押した丸い札の説明（coin_tip.gd）


## 指で遊ぶ端末なら作る。
static func make(table, args: Array):
	var a := ""
	var on := false
	for s in args:
		if String(s) == "--phone" or String(s).begins_with("--phone="):
			on = true
			a = String(s).substr(8)
	if not on and OS.has_feature("web"):
		on = str(JavaScriptBridge.eval("(window.__phone&&window.__phone.on)?'1':''", true)) == "1"
	if not on:
		return null
	var p = new()
	p.b = table
	p.arg = a
	return p


func setup() -> void:
	# 縮めて写すので、ドットの字の角を立てたままだと線が欠ける：字だけ、なめらかにする
	U.soft(true)
	b.look.M.hand_w = 196.0
	b.look.M.hand_pitch = 204.0
	b.look.M.grab_slack = 54.0
	coins = b._layer(func(ci):
		if _coins_on():
			var ids := _coin_ids()
			for i in ids.size():
				Charm3D.coin(ci, ids[i], _coin_c(i, ids.size()), _coin_r(ids.size())))
	Charm3D.soft(coins)
	coins.z_index = 73      # 題の画面（lay_over）のすぐ上、重ねる画面（105〜）の下
	b.lay_over.draw.connect(coins.queue_redraw)
	tip = CoinTip.new()
	tip.z_index = 109       # 顔の札（shelf_view の 105）より上、重ねる画面（110〜）の下
	b.add_child(tip)
	tip.setup(b.look, _coins_on)
	b.lay_over.draw.connect(tip.queue_redraw)


func resized() -> void:
	ins = [0.0, 0.0, 0.0, 0.0]
	if arg != "":
		var q := arg.split(",")
		for i in mini(4, q.size()):
			ins[i] = float(q[i])
	elif OS.has_feature("web"):
		var s := str(JavaScriptBridge.eval("(()=>{const p=window.__phone||{};return [p.l||0,p.t||0,p.r||0,p.b||0,p.h||innerHeight].join(',')})()", true)).split(",")
		if s.size() == 5 and float(s[4]) > 0.0:
			for i in 4:
				ins[i] = roundf(float(s[i]) * b.sz.y / float(s[4]))
	os_base = float(DisplayServer.window_get_size().y) / maxf(1.0, b.sz.y)
	U.os_base = os_base
	b.look.M.hand_span = 2.0 * minf(cx() - (x0() + 364.0), (x1() - 384.0) - cx()) - float(b.look.M.hand_w)
	_view()


# ================================================================ 対戦の配置
func x0() -> float:
	return float(ins[0]) + 24.0


func x1() -> float:
	return b.sz.x - float(ins[2]) - 24.0


func cx() -> float:
	return roundf(b.sz.x * 0.5)


func by() -> float:
	return b.sz.y - 24.0


func king_rect(team: int) -> Rect2:
	if team == 1:
		return Rect2(cx() - 231.0, 9.0, 462.0, 111.0)
	return Rect2(x0(), by() - 126.0, 342.0, 126.0)


func seat_rect(seat: int) -> Rect2:
	match seat:
		1:
			return Rect2(x0(), by() - 126.0 - 21.0 - 174.0, 342.0, 174.0)
		2:
			return Rect2(cx() - 231.0 - 21.0 - 336.0, 9.0, 336.0, 111.0)
		3:
			return Rect2(cx() + 231.0 + 21.0, 9.0, 336.0, 111.0)
	return Rect2(cx() - 200.0, hand_y() - 100.0, 400.0, 200.0)


func mana_rect() -> Rect2:
	return Rect2(x1() - 360.0, by() - 180.0 - 18.0 - 150.0, 360.0, 150.0)


## 敵チームのゴールド：右上（自分たちの欄は、同じ列の下）。左右に余白の無い画面では、右上の敵の席に掛からない所から。
func foe_gold_rect() -> Rect2:
	var x := maxf(x1() - 360.0, cx() + 603.0)
	return Rect2(x, 24.0, x1() - x, 96.0)


func end_rect() -> Rect2:
	return Rect2(x1() - 378.0, by() - 196.0, 378.0, 212.0)      # 描く板は、左右 18・上下 16 内側


func recent_k() -> float:
	return clampf((x1() - cx() - 590.0) / 330.0, 1.0, 1.3)


## 直前の数手の欄（拡大する前の座標で返す。欄の節点が recent_k 倍に写す）。
func recent_rect() -> Rect2:
	var k := recent_k()
	if b.charm_view != null and b.charm_view.on():      # チャームの欄がマナのすぐ上に入るので、その上に4行まで
		return Rect2(x1() / k - 330.0, (charm_rect(0).position.y - 27.0) / k - 256.0, 330.0, 256.0)
	return Rect2(x1() / k - 330.0, (mana_rect().position.y - 24.0) / k - 320.0, 330.0, 320.0)


## チャーム（charm_view.gd）：自分たちの2つは共有マナのすぐ上（左＝相方・右＝自分）、敵のは手札の裏の右。
func charm_rect(seat: int) -> Rect2:
	if seat < 2:
		var w := roundf(maxf(360.0, 330.0 * recent_k()) * 0.5)
		return Rect2(x1() - w * (1.0 if seat == 0 else 2.0), mana_rect().position.y - 33.0 - 138.0, w, 138.0)
	var r := seat_rect(seat)
	return Rect2(r.end.x - 108.0, 0.0, 108.0, 92.0)


func menu_rect() -> Rect2:
	return Rect2(x0(), 15.0, 108.0, 96.0)


func emote_rect() -> Rect2:
	return Rect2(x0() + 123.0, 15.0, 168.0, 96.0)


func hold_rect() -> Rect2:
	var r := seat_rect(1)
	var d := 0.0 if b.look.plate_kind == "old" else 9.0      # 太い枠に掛けない
	return Rect2(r.end.x - 156.0 - d, r.end.y - 69.0, 144.0, 60.0 - d)


func hand_y() -> float:
	return b.sz.y - 134.0      # 2行の名前の下の行まで、画面に入る高さ（下の行の終わりが 1078）


func row_half() -> float:
	return x1() - 330.0 * recent_k() - 24.0 - cx()


func concede_rect() -> Rect2:
	return Rect2(cx() - 480.0, roundf(b.mid_y() - 150.0), 960.0, 300.0)


# ================================================================ 指（卓の _unhandled_input から、全部ここを通る）
func feed(ev: InputEvent) -> void:
	if not (ev is InputEventMouse) or b.throne != null:
		b.route(ev)
		return
	if view != Transform2D.IDENTITY:
		ev = ev.xformed_by(view.affine_inverse())
	var left: bool = ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT
	if left:
		finger = ev.pressed
		if ev.pressed:
			down_at = ev.position
			down_ms = Time.get_ticks_msec()
			if tip.id != "" and _coin_at(ev.position) < 0:
				_tip(-1)      # 丸い札の説明は、ほかの所を押すと消える（押した先は、そのまま働く）
	if String(b.phase) == "build" and not _modal() and b.bld_view != null and is_instance_valid(b.bld_view):
		_build(ev, left)
		return
	if String(b.phase) == "play" and not _modal():
		b.route(ev)
		if left and not ev.pressed:
			_lift_off()
		return
	if _swipe(ev, left):
		return
	if left and ev.pressed:
		_motion(ev.position)      # 触れた所を先に知らせる（マウスなら、押す前に必ず動く）
	b.route(ev)
	if left and not ev.pressed and String(b.phase) != "over":
		_motion(OFF)


## 一覧（LAB・ほかの箱・札を眺める）は、指で送れるように：なぞったぶんだけ、マウスのホイールの代わりにする。
## 押したことにするのは、なぞらずに離したとき（LAB の −／＋ は押しっぱなしで動くので、すぐ押す）。true＝ここで済んだ。
func _swipe(ev: InputEvent, left: bool) -> bool:
	var lab: bool = b.lab_view != null and b.lab_view.is_open()
	var book: bool = b.book != null and b.book.on
	if not (lab or book or (b.menu != null and String(b.menu.mode) in ["pick", "opts"]) or (String(b.phase) == "title" and picker)):
		swipe = {}
		return false
	if left and ev.pressed:
		_motion(ev.position)
		if lab and (String(b.lab_view.hot).begins_with("-:") or String(b.lab_view.hot).begins_with("+:")):
			return false
		swipe = {"at": ev.position, "go": false}
		return true
	if swipe.is_empty():
		return false
	if left:
		var tap: bool = not bool(swipe.go)
		var at: Vector2 = swipe.at
		swipe = {}
		if tap:
			_press(at, true)
			_press(at, false)
		_motion(OFF)
		return true
	if ev is InputEventMouseMotion:
		var d: float = ev.position.x - swipe.at.x if book else ev.position.y - swipe.at.y
		var step := 90.0 if book else (240.0 if lab else 84.0)
		if absf(d) >= step:
			swipe.go = true
			swipe.at = ev.position
			var w := InputEventMouseButton.new()
			w.button_index = MOUSE_BUTTON_WHEEL_UP if d > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
			w.position = b.sz * 0.5 if not picker else ev.position
			w.pressed = true
			b.route(w)
		return not book
	return true


func _motion(p: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	b.route(m)


## 指を離した：触れたままの色（ボタンの反転など）を残さない。
func _lift_off() -> void:
	b._mouse = OFF
	b._ui_hover()
	b.btn.hover = false
	b.hold_btn.hover = false
	b.lay_hud.queue_redraw()


## 上に重ねる画面が出ている（LAB・見届け帳・この箱のことば・つまみ）。
func _modal() -> bool:
	return (b.lab_view != null and b.lab_view.is_open()) or (b.menu != null and b.menu.modal()) or (b.book != null and b.book.on)


## デッキ作り：短く触れる＝押す／長押し＝大きな見本だけ／引っぱる＝札を動かす／手元の大きい札の列を横になぞる＝列を送る（hand_row.gd）。
func _build(ev: InputEvent, left: bool) -> void:
	if left and ev.pressed:
		bld = {"at": ev.position, "drag": false, "held": false, "btn": b._ui_at(ev.position)}
		b.route(_as_motion(ev.position))
		if not bool(bld.btn) and b.bld_view.stage.wants(ev.position - b.bld_view.position):
			bld.raw = true      # 封のパック：長押しの見本は無いので、指の動きをそのまま渡す（ひと呼吸おいてから切っても効くように）
			bld.held = true
			b.route(ev)
		elif bool(bld.btn):
			b.route(ev)
	elif bld.is_empty():
		return
	elif bld.has("row"):
		var now := Time.get_ticks_msec()
		if left:
			bld.row.drop(float(bld.v) if now - int(bld.ms) < 90 else 0.0)
			b.route(_as_motion(OFF))
			bld = {}
		elif ev is InputEventMouseMotion:
			var dt := maxf(0.004, (now - int(bld.ms)) / 1000.0)
			bld.v = lerpf(float(bld.v), (ev.position.x - float(bld.x)) / dt, 0.4)
			bld.x = ev.position.x
			bld.ms = now
			bld.row.pull(ev.position.x - bld.at.x)
	elif bld.has("raw"):
		b.route(ev)
		if left:
			b.route(_as_motion(OFF))
			bld = {}
	elif left:
		if bool(bld.btn):
			b.route(ev)
		elif bool(bld.drag):
			b.route(ev)
		elif not bool(bld.held):
			_press(bld.at, true)
			_press(bld.at, false)
		else:
			b.route(_as_motion(OFF))      # 長押しの見本は、離すと消える
		bld = {}
	elif ev is InputEventMouseMotion and not bool(bld.btn):
		if not bool(bld.drag) and not bool(bld.held) and ev.position.distance_to(bld.at) > TAP_D:
			var row = b.bld_view.get("row")
			if row != null and row.wants(bld.at - b.bld_view.position, ev.position - bld.at):
				row.grab()
				bld.merge({"row": row, "x": ev.position.x, "v": 0.0, "ms": Time.get_ticks_msec()})
				return
			bld.drag = true
			_press(bld.at, true)
		if bool(bld.drag):
			b.route(ev)


func _as_motion(p: Vector2) -> InputEventMouseMotion:
	var m := InputEventMouseMotion.new()
	m.position = p
	return m


func _press(p: Vector2, on: bool) -> void:
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT
	m.position = p
	m.pressed = on
	b.route(m)


## 毎コマ（卓の _battle_tick から）。
func tick() -> void:
	_view()
	if finger and not bld.is_empty() and not bool(bld.drag) and not bool(bld.held) and Time.get_ticks_msec() - down_ms > int(HOLD * 1000.0):
		bld.held = true
		b.route(_as_motion(bld.at))      # 押したあとで表になった札も読む
	if wait_a != null:
		if not finger or b.press.is_empty() or not b.sel.is_empty() or not is_instance_valid(wait_a):
			wait_a = null
		elif Time.get_ticks_msec() - down_ms > int(HOLD * 1000.0) and b._mouse.distance_to(down_at) < TAP_D:
			var a = wait_a
			wait_a = null
			was = null
			b._set_hover(a)


# ---------------------------------------------------------------- 対戦の指
## 手札：開いた札でなく、元の置き場で当てる（指の下の札）。
func hand_at(p: Vector2):
	var n: int = b.hand.size()
	if n == 0 or p.y < b.hand_top() - 12.0:
		return null
	var w: float = b.look.M.hand_w
	var best = null
	var bd := 1e9
	for i in n:
		var x: float = b._hand_slot(i, n).x
		var d := absf(p.x - x)
		if d < bd and d <= w * 0.5 + 12.0 and is_instance_valid(b.hand[i]):
			bd = d
			best = b.hand[i]
	return best


## 見本・説明の上を押したか。押したなら、ここで受ける。
func down(p: Vector2) -> bool:
	was = b.hover
	wait_a = null
	on_peek = false
	if peek_r.size.x <= 0.0:
		return false
	if peek_r.has_point(p):
		on_peek = true
		b.holder.grab(b.inspect, p, false)
		return true
	var g := gloss_r.has_point(p)
	b._set_hover(null)      # 見本の外を押した：閉じる（押した先は、そのまま働く。説明の上なら、閉じるだけ）
	return g


## 駒・小さな札を押した：見本は、短く離したときか、長押しで出す（引っぱれば矢）。
func touched(a) -> void:
	if b.hover != null and b.hover != a:
		b._set_hover(null)
	wait_a = a


## 指が動いた。true＝ここで済んだ。
func move(p: Vector2) -> bool:
	if on_peek:
		if peek_from_hand() and down_at.y - p.y > 60.0:
			_pull(b.hover, p)      # 見本をそのまま上へ引っぱっても、出せる
		else:
			b.inspect.set_tilt(((p - down_at) / 220.0).limit_length(1.0) * 0.5)
		return true
	if b.press.is_empty():
		return true
	var a = b.press.get("actor")
	if a == null or not is_instance_valid(a):
		return true
	if b.hand.has(a):
		if p.y < b.hand_top() - 36.0:
			if String(b.press.kind) == "hand":
				_pull(a, p)
			return true
		var o = hand_at(p)      # 手札の上を横へすべらせる：となりの札へ
		if o != null and o != a:
			b.press = {}
			b._press_card(o)
		return true
	if String(b.press.kind) == "unit" and p.distance_to(down_at) > float(b.look.M.grab_slack):
		wait_a = null
		var pr: Dictionary = b.press
		b._set_hover(null)
		b.press = pr
		b._begin_drag()
		b._drag()
	return true


func peek_from_hand() -> bool:
	return b.hover != null and is_instance_valid(b.hover) and b.hand.has(b.hover)


## 手札から引っぱり始める。
func _pull(a, p: Vector2) -> void:
	on_peek = false
	if b.press.is_empty() or b.press.get("actor") != a:
		b.press = {}
		b._press_card(a)
	if b.press.is_empty() or String(b.press.kind) != "hand":
		return
	var pr: Dictionary = b.press
	b._set_hover(null)
	b.press = pr
	b.holder.grab(a, a.position, true)
	b._begin_drag()
	b.holder.move(lifted(p))
	b._drag()


## 離した（引っぱっていないとき）。a＝押していた札。
func up(a) -> void:
	wait_a = null
	if on_peek:
		on_peek = false
		b.inspect.set_tilt(Vector2.ZERO)
		b.holder.release()      # 短いタップなら、見本の絵が演じる
		return
	if a == null or not is_instance_valid(a):
		return
	var quick: bool = Time.get_ticks_msec() - down_ms < TAP_MS and b._mouse.distance_to(down_at) < TAP_D
	if not quick:
		return
	if was == a:
		b._set_hover(null)      # 見ていた札をもう一度：閉じる
	else:
		b._set_hover(a)


## 持った札は、指に隠れないように少し上に出す。
func lifted(p: Vector2) -> Vector2:
	return p + Vector2(0, -110.0) if not b.sel.is_empty() and String(b.sel.kind) == "drag" else p


## 狙い：指の下に無ければ、いちばん近い相手（100 まで）。
func aim_near(p: Vector2) -> int:
	var best := 0
	var bd := 100.0
	for t in b.sel.get("aims", []):
		var r := Rect2()
		if int(t) < 0:
			r = b.king_rect(-1 - int(t))
		elif b.units.has(int(t)) and is_instance_valid(b.units[int(t)]):
			var u = b.units[int(t)]
			r = Rect2(u.position - u.size() * 0.5, u.size())
		else:
			continue
		var d := (p - p.clamp(r.position, r.end)).length()
		if d < bd:
			bd = d
			best = int(t)
	return best


# ================================================================ 大きな見本（手札・駒・直前の数手の小さな札）
func peek(a) -> void:
	b.lay_over.queue_redraw()      # 左の「≡」「エモート」を出し直す（見本の下に隠す）
	peek_r = Rect2()
	gloss_r = Rect2()
	var ins_c = b.inspect
	if a == null or not is_instance_valid(a) or String(a.cid) == "" or a.face_down:
		ins_c.visible = false
		ins_c.set_art_sides(false)
		b.gloss = []
		b.lay_ph.queue_redraw()
		b.recent.modulate.a = 1.0
		return
	var w: float = b.look.open_w()
	var k: float = minf(PEEK_H, b.hand_top() - 48.0) / (w * 1.4)
	var cw := w * k
	b.gloss = b._gloss_of(a)
	var gw := 330.0 * GLOSS_K
	var gh: float = b.look.gloss_h(b.gloss, 330.0) * GLOSS_K
	var full := cw + (18.0 + gw if not b.gloss.is_empty() else 0.0)
	var left := 0.0
	if b.hand.has(a):
		left = clampf(b._hand_slot(b.hand.find(a), b.hand.size()).x - cw * 0.5, x0(), x1() - full)
	elif a.position.x < cx() and not b.recent.owns(a):
		left = x1() - full
	else:
		left = x0()
	var y := 21.0
	peek_r = Rect2(left, y, cw, w * 1.4 * k)
	gloss_r = Rect2(left + cw + 18.0, y, gw, gh) if not b.gloss.is_empty() else Rect2()
	# 真ん中寄りの左の駒は、右に出した見本の下に入ってしまう：見本を右の端へ、説明を左へ入れ替える
	if not b.gloss.is_empty() and not b.hand.has(a) and not b.recent.owns(a) and peek_r.has_point(a.position):
		gloss_r.position.x = left
		peek_r.position.x = left + gw + 18.0
	ins_c.cid = a.cid
	ins_c.card = a.card
	ins_c.pub = a.pub
	ins_c.pid = a.pid
	ins_c.mine = a.mine
	ins_c.set_w(w)
	ins_c.set_meta("os", os_base * k)
	if a.has_meta("trigs"):
		ins_c.set_meta("trigs", a.get_meta("trigs"))
	elif ins_c.has_meta("trigs"):
		ins_c.remove_meta("trigs")
	ins_c.position = peek_r.get_center()
	ins_c.scale = Vector2(k, k)
	ins_c.z_index = 65
	ins_c.visible = true
	ins_c.set_art_play(b.art_touch())
	ins_c.set_art_sides(true)
	ins_c.set_tilt(Vector2.ZERO)
	ins_c.redraw()
	b.recent.modulate.a = 0.0 if Rect2(b.recent_rect().position * recent_k(), b.recent_rect().size * recent_k()).intersects(peek_r.merge(gloss_r) if gloss_r.size.x > 0.0 else peek_r) else 1.0
	b.lay_ph.queue_redraw()


## 見本のとなりの説明（卓の lay_top から）。
func draw_gloss(ci: CanvasItem) -> void:
	if gloss_r.size.x <= 0.0 or b.gloss.is_empty() or String(b.phase) != "play":
		return
	zoomed(ci, gloss_r.position, GLOSS_K, func(): b.look.draw_gloss2(ci, b.gloss, Rect2(0, 0, 330, 200)))


## 板を k 倍に拡大して描く（f の中の座標は、at を 0,0 とする）。字は、拡大した大きさで作り直すので、ぼけない。
func zoomed(ci: CanvasItem, at: Vector2, k: float, f: Callable) -> void:
	var keep := U.up
	U.up = false
	U.os_k = k
	ci.draw_set_transform(at, 0.0, Vector2(k, k))
	f.call()
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	U.os_k = 1.0
	U.up = keep


# ================================================================ 画面ごとの拡大
## いまの画面で、使っている所（卓の座標）。大きさ 0＝拡大しない。
func roi() -> Rect2:
	var c: Vector2 = b.sz * 0.5
	if b.lab_view != null and b.lab_view.is_open():
		return b.lab_view.roi()
	if b.book != null and b.book.on:
		return Rect2()
	if b.menu != null and b.menu.modal():
		return b.menu.roi()
	match String(b.phase):
		"title":
			return b.menu.roi() if picker and b.menu != null else Rect2()
		"code":
			return Rect2(c.x - 744.0, 96.0, 1488.0, 822.0)
		"lobby":
			return Rect2(c.x - 660.0, 192.0, 1320.0, 792.0)
		"over":
			return b.look.over_roi() if not b.busy else Rect2()
		"build":
			if b.bld_view != null and is_instance_valid(b.bld_view) and b.bld_view.has_method("roi"):
				return b.bld_view.roi()
	return Rect2()


func _view() -> void:
	var want := Transform2D.IDENTITY
	var k := 1.0
	if b.throne == null:
		var r := roi()
		if r.size.x > 0.0:
			var area := Rect2(float(ins[0]) + 9.0, 6.0, b.sz.x - float(ins[0]) - float(ins[2]) - 18.0, b.sz.y - 12.0)
			k = minf(area.size.x / r.size.x, area.size.y / r.size.y)
			if k > 1.01:
				want = Transform2D(0.0, Vector2(k, k), 0.0, (area.get_center() - r.get_center() * k).round())
			else:
				k = 1.0
	if want == view:
		return
	view = want
	var vp: Viewport = b.get_viewport()
	vp.canvas_transform = view
	vp.oversampling_override = os_base * k if k > 1.0 else 0.0
	U.os_base = os_base * k
	b._redraw()


# ================================================================ 押す所（題の画面・対戦・デッキ作り）。table._ui_check から
const FACE_W := 184.0
const BGM_ON := ["BGM：なし", "BGM：あり"]


func sig() -> String:
	return "%s|%s|%s|%s|%s|%s|%s|%.1f|%s" % [int(peek_r.position.x) if peek_r.size.x > 0.0 else -1, picker, b.deck_pick, b.pattern, b.menu_open, b.stand_open, Time.get_ticks_msec() - b.menu_sure < 3000, b.speed, Time.get_ticks_msec() - b.concede_sure < 3000] \
		+ ("|%s|%s|%s" % [b.g.conceding(0), b.g.conceding(1), b.g.concede_wait(0)] if b.g != null and b.phase == "play" else "")


func _add(r: Rect2, label: String, key: int = KEY_NONE, kind: String = "", call: Callable = Callable()) -> void:
	b._ui_add(r, label, key, kind, call)


## この画面の小さなボタンを、スマホ用に並べたか。
func ui() -> bool:
	match String(b.phase):
		"title":
			if picker:
				var o := Vector2(cx() - 960.0, roundf((b.sz.y - 1080.0) * 0.5))
				_add(Rect2(o + Vector2(180, 78), Vector2(222, 66)), "もどる", KEY_NONE, "", _picker.bind(false))
				_add(Rect2(o + Vector2(1440, 78), Vector2(300, 66)), "ルールのつまみ", KEY_NONE, "", b.room_opt_open)
			else:
				_title_ui()
			return true
		"play":
			_play_ui()
			return true
		"tut":
			var c: Rect2 = TUT[int(b.tut_i)].cap
			c.position.x += cx()
			var ty := c.end.y - 114.0
			if int(b.tut_i) > 0:
				_add(Rect2(c.position.x + 30.0, ty, 180.0, 84.0), "もどる", KEY_LEFT)
			_add(Rect2(c.position.x + 228.0, ty, 180.0, 84.0), "とばす", KEY_ESCAPE)
			_add(Rect2(c.end.x - 330.0, ty, 300.0, 84.0), "次へ" if int(b.tut_i) < TUT.size() - 1 else "はじめる", KEY_RIGHT, "go")
			return true
		"build":
			_add(Rect2(x0(), 12.0, 108.0, 66.0), "≡", KEY_NONE, "on" if b.menu_open else "", b._menu_toggle)
			if b.menu_open:
				_menu()
			return true
	return false


func _picker(on: bool) -> void:
	picker = on
	b.menu.refresh()
	b._ui_key = ""
	b._redraw()


# ---------------------------------------------------------------- 題の画面
func _tw() -> float:
	return minf((x1() - x0()) * 0.5, 930.0)


func box_l() -> Rect2:
	return Rect2(cx() - _tw(), 144.0, roundf(_tw() * 1.12), by() - 144.0)


func box_r() -> Rect2:
	var l := box_l()
	return Rect2(l.end.x + 24.0, l.position.y, cx() + _tw() - l.end.x - 24.0, l.size.y)


func face_pos(j: int, n: int) -> Vector2:
	var l := box_l()
	return Vector2(roundf(l.get_center().x + (j - (n - 1) * 0.5) * minf(FACE_W + 15.0, (l.size.x - 60.0 - FACE_W) / maxf(1.0, n - 1.0))), l.position.y + 348.0)


## 右上：用意された山が無い箱（チャームの試作）は、山の2つの代わりに、台に入っている丸い札を全部
func _coins_on() -> bool:
	return String(b.phase) == "title" and not picker and String(b.pattern) == "charm"


func _coin_ids() -> Array:
	return Charm.shown(Charm.mode_in(String(b.pattern), b.cur_room_opts()))


func _coin_r(n: int) -> float:
	return 41.0 if n > 6 else 60.0


## i 番目の丸い札の真ん中（12種類なら4列×3段、6種類なら3列×2段）
func _coin_c(i: int, n: int) -> Vector2:
	var r := box_r()
	if n > 6:
		return r.position + Vector2(roundf((r.size.x - 15.0) / 4.0 * (i / 3)) + 50.0, 60.0 + 105.0 * (i % 3))
	return r.position + Vector2(roundf(r.size.x / 3.0 * (i / 2)) + 78.0, 87.0 + 156.0 * (i % 2))


## その場所の丸い札（名前と力の板も含む）。無ければ -1
func _coin_at(p: Vector2) -> int:
	if not _coins_on():
		return -1
	var n := _coin_ids().size()
	for i in n:
		if _coin_rect(i, n).has_point(p):
			return i
	return -1


func _coin_rect(i: int, n: int) -> Rect2:
	var cr := _coin_r(n)
	return Rect2(_coin_c(i, n) - Vector2(cr, cr + 6.0), Vector2(roundf((box_r().size.x - 15.0) / (4.0 if n > 6 else 3.0)) - 6.0, cr * 2.0 + 12.0))


## 丸い札を押した：説明を左の箱の上に出す。同じ札なら消す
func _tip(i: int) -> void:
	var id := String(_coin_ids()[i]) if i >= 0 else ""
	var k := 1.4
	tip.put("" if id == tip.id else id, box_r().position - Vector2(24.0 + MateView.DETAIL_W * k, 0.0), MateView.DETAIL_W, k)


func _title_ui() -> void:
	if _coins_on():
		var ids := _coin_ids()
		for i in ids.size():
			_add(_coin_rect(i, ids.size()), "", KEY_NONE, "coin", _tip.bind(i))
			b.ui_btns[-1]["sub"] = ""
	var l := box_l()
	var r := box_r()
	var x := cx() + _tw()
	for d in [["LAB", 120.0, KEY_NONE, b.lab_open], [BGM_ON[int(b.bgm_on)], 234.0, KEY_B, Callable()], ["札を眺める", 246.0, KEY_NONE, b.book.open], ["遊び方", 186.0, KEY_H, Callable()]]:
		if String(d[0]) == "札を眺める" and not b.ShelfView.has_book():
			continue
		x -= float(d[1])
		_add(Rect2(x, 33.0, d[1], 84.0), d[0], d[2], "tab", d[3])
		x -= 15.0
	var hw := roundf((l.size.x - 60.0 - 18.0) * 0.5)
	_add(Rect2(l.position.x + 30.0, l.end.y - 30.0 - 96.0, hw, 96.0), "この箱のことば", KEY_NONE, "", _words)
	_add(Rect2(l.end.x - 30.0 - hw, l.end.y - 30.0 - 96.0, hw, 96.0), "ほかの箱・作り方", KEY_NONE, "", _picker.bind(true))
	# 右：山 → はじめる → 二番勝負 → みんなで遊ぶ
	b.menu._view(b.pattern)
	var builds: Array = Patterns.builds_of(b.pattern)
	var own := builds.has("preset")
	var ps: Array = Cards.presets() if own else []
	var n := maxi(1, ps.size())
	var w := floorf((r.size.x - 18.0 * (n - 1)) / n)
	for i in ps.size():
		var k := String(ps[i])
		_add(Rect2(r.position.x + i * (w + 18.0), r.position.y, w, 330.0), Cards.preset_name(k), KEY_NONE, "on" if k == b.menu.deck() else "tab", b.set_deck_pick.bind(k))
		b.ui_btns[-1]["sub"] = Cards.preset_note(k)
	var y := r.position.y + 354.0
	var h := floorf((r.end.y - y - 48.0) / 3.0)
	if own:
		_add(Rect2(r.position.x, y, r.size.x, h), "はじめる", KEY_NONE, "cta", _go.bind("preset"))
		b.ui_btns[-1]["sub"] = "ひとり＋ボット3人"
		y += h + 24.0
		if builds.has("swap"):
			_add(Rect2(r.position.x, y, r.size.x, h), "二番勝負", KEY_NONE, "", _go.bind("swap"))
			b.ui_btns[-1]["sub"] = "パックを開け、札を交換して山を作る"
		y += h + 24.0
	else:      # 作り方が1つの箱：大きな「はじめる」だけ
		var top := y if _coins_on() else r.position.y
		_add(Rect2(r.position.x, top, r.size.x, y + h * 2.0 + 24.0 - top), "はじめる", KEY_NONE, "cta", _go.bind(String(builds[0])))
		b.ui_btns[-1]["sub"] = String(b.BUILD_NAME[String(builds[0])]) + "から"
		y += h * 2.0 + 48.0
	_add(Rect2(r.position.x, y, r.size.x, h), "みんなで遊ぶ", KEY_O)
	b.ui_btns[-1]["sub"] = "友達とオンライン（4人まで）"


func _go(mode: String) -> void:
	if Patterns.builds_of(b.pattern).has(mode):
		b._set_build_mode(mode)
	b.menu_start()


func _words() -> void:
	b.menu.words_open(b.pattern, false, b.build_mode)


func draw_title(ci: CanvasItem) -> void:
	var L = b.look
	ci.draw_rect(Rect2(Vector2.ZERO, b.sz), L.back_col())
	if picker:
		L.tl_bold(ci, L.f_head, Vector2(cx() - 960.0 + 432.0, roundf((b.sz.y - 1080.0) * 0.5) + 111.0), "箱をえらぶ", 48, L.BONE)
		return
	var l := box_l()
	L.tl_bold(ci, L.f_head, Vector2(l.position.x, 60.0), "レガリオン　2vs2", 64, L.BONE)
	L.tl(ci, L.f_body, Vector2(l.position.x + 3.0, 114.0), String(b.version_line).split("／")[0], 16, L.BONE_SOFT)
	L.frame_box(ci, l, 3.0, 3)
	var d: Dictionary = Patterns.get_def(b.pattern)
	var x := l.position.x + 36.0
	var w := l.size.x - 72.0
	var nm := String(d.name)
	var fs := 96 if U.tsize(L.f_head, nm, 96).x < w else (64 if U.tsize(L.f_head, nm, 64).x < w else 48)
	L.tl_bold(ci, L.f_head, Vector2(x, l.position.y + 78.0), L.clip_n(nm, fs, w), fs, L.BONE)
	var yy := l.position.y + 162.0
	for row in L.wrap_nice(L.f_body, 32, String(d.get("note", "")), w).slice(0, 1):
		L.tl(ci, L.f_body, Vector2(x, yy), String(row), 32, L.BONE_SOFT)
	yy = l.position.y + 528.0
	for row in ["4人で2対2。王のライフとゴールドを、相方と分け合う。", "手札は見せ合えない。声で相談して、敵の王を 0 に。"]:
		var ts := 32 if U.tsize(L.f_body, row, 32).x <= w else 28
		L.tl(ci, L.f_body, Vector2(x, yy), row, ts, L.BONE)
		yy += 51.0
	var cx0 := x
	for kw in (d.get("kws", []) as Array).slice(0, 3):
		cx0 = L.m_chip(ci, Vector2(cx0, yy + 24.0), String(kw), true, false, false, 32).end.x + 18.0
	if _coins_on():
		var r := box_r()
		L.frame_box(ci, Rect2(r.position, Vector2(r.size.x, 330.0)), 3.0, 1)
		var ids := _coin_ids()
		var dx := _coin_r(ids.size()) + (9.0 if ids.size() > 6 else 15.0)
		for i in ids.size():
			var id := String(ids[i])
			var c := _coin_c(i, ids.size())
			L.tl_bold(ci, L.f_head, c + Vector2(dx, -24.0), Charm.name_of(id), 32, L.BONE)
			MateView.plates_as(L, ci, c + Vector2(dx, 27.0), id, 3.0)


## 見出しと一言の、大きなボタン。
func draw_btn(ci: CanvasItem, d: Dictionary, hov: bool) -> void:
	var L = b.look
	var r: Rect2 = d.rect
	var kind := String(d.kind)
	if kind == "coin":      # 丸い札は、押せるだけ（絵は coins の層）
		return
	var cta := kind == "cta"
	var bx: Array = L.btn_box(ci, r, kind, hov)      # 浮き沈みと色は、PC のボタンと同じ所で
	r = bx[0]
	var fg: Color = bx[1]
	var fs := 64 if cta else 48
	var w := r.size.x - 42.0
	while fs > 32 and U.tsize(L.f_head, String(d.label), fs).x > w:
		fs -= 16
	var rows: Array = L.wrap_nice(L.f_body, 28, String(d.sub), w)
	if kind in ["on", "tab"]:      # 山の札：左ぞろえで、上に名前・下に一文
		L.tl_bold(ci, L.f_head, Vector2(r.position.x + 24.0, r.position.y + 48.0), L.clip_n(String(d.label), fs, w), fs, fg)
		var y := r.position.y + 111.0
		for row in rows.slice(0, 5):
			L.tl(ci, L.f_body, Vector2(r.position.x + 24.0, y), String(row), 28, Color(fg, 0.8))
			y += 42.0
		return
	var c := r.get_center()
	L.tc_bold(ci, L.f_head, c + Vector2(0, -24.0), String(d.label), fs, fg)
	L.tc(ci, L.f_body, c + Vector2(0, 40.0 if cta else 33.0), L.clip_n(String(d.sub), 28, w), 28, Color(fg, 0.8))


# ---------------------------------------------------------------- 対戦
func _play_ui() -> void:
	if peek_r.size.x > 0.0 and peek_r.intersects(menu_rect().merge(emote_rect())):
		return      # 大きな見本が左に出ている間は、下に隠す
	_add(menu_rect(), "≡", KEY_NONE, "on" if b.menu_open or b.stand_open else "num", b._stand_toggle if b.stand_open else b._menu_toggle)
	if not b.spectator:
		_add(emote_rect(), "エモート", KEY_E, "on" if b.emo_open else "")
		if b.emo_open and not b.menu_open:
			for i in b.EMOTES.size():
				_add(Rect2(x0() + (i % 2) * 309.0, 126.0 + (i / 2) * 99.0, 300.0, 90.0), b.EMOTES[i], KEY_F1 + i, "emo")
	if b.menu_open:
		_menu()
		return
	if b.grave.on() and not b.emo_open and not b.stand_open:
		_add(b.grave.btn(), b.grave.label(), KEY_NONE, "on" if b.grave.open else "", b.grave.toggle)
	if not b._concede_can():
		return
	if b.g.conceding(0):
		_add(Rect2(x0(), 126.0, 432.0, 78.0), "投了を申し出中（取り消す）", KEY_NONE, "on", b._concede_send.bind(false))
	if b.g.conceding(1) and not b.g.conceding(0):
		var r := concede_rect()
		_add(Rect2(r.get_center().x - 378.0, r.end.y - 126.0, 360.0, 96.0), "投了する", KEY_NONE, "", b._concede_send.bind(true))
		_add(Rect2(r.get_center().x + 18.0, r.end.y - 126.0, 360.0, 96.0), "まだやる", KEY_NONE, "go", b._concede_send.bind(false))


func _menu_box() -> Rect2:
	return Rect2(cx() - 510.0, 141.0, 1020.0, 612.0)


## 「≡」の板：音・速さ・ことば・成績・LAB・投了・やめる。
func _menu() -> void:
	var r := _menu_box().grow(-30.0)
	var h := 96.0
	var hw := roundf((r.size.x - 18.0) * 0.5)
	var x2 := r.end.x - hw
	var y := r.position.y
	var vote: bool = b.juke.showing()
	_add(Rect2(r.position.x, y, 270.0 if vote else hw, h), BGM_ON[int(b.bgm_on)], KEY_B)
	if vote:      # いまの曲の Good・Bad（BGM のすぐ右）
		b.juke.ui(Rect2(r.position.x + 279.0, y, 192.0, h))
	_add(Rect2(x2, y, hw, h), "音：なし" if b.muted else "音：あり", KEY_M)
	y += h + 18.0
	_add(Rect2(r.position.x, y, 150.0, h), "−", KEY_MINUS, "num")
	_add(Rect2(r.position.x + 168.0, y, r.size.x - 336.0, h), "演出の速さ　×%.1f" % b.speed, KEY_NONE, "tab", b._menu_none)
	_add(Rect2(r.end.x - 150.0, y, 150.0, h), "＋", KEY_EQUAL, "num")
	y += h + 18.0
	_add(Rect2(r.position.x, y, hw, h), "この箱のことば", KEY_NONE, "", func(): b._menu_toggle(); b.words_show())
	if b.series.is_empty() or String(b.phase) != "play":
		_add(Rect2(x2, y, hw, h), "LAB（調整）", KEY_NONE, "", b._menu_lab)
	else:
		_add(Rect2(x2, y, hw, h), "成績", KEY_NONE, "", b._stand_toggle)
	y += h + 18.0
	if String(b.phase) == "play" and b._concede_can():
		var sure: bool = Time.get_ticks_msec() - b.concede_sure < 3000
		if b.g.conceding(0):
			_add(Rect2(r.position.x, y, hw, h), "投了を取り消す", KEY_NONE, "", b._concede_send.bind(false))
		elif b.g.concede_wait(0):
			_add(Rect2(r.position.x, y, hw, h), "投了（次の手番から）", KEY_NONE, "tab", b._menu_none)
		else:
			_add(Rect2(r.position.x, y, hw, h), "もう一度押すと申し出る" if sure else "投了", KEY_NONE, "on" if sure else "", b._concede_press)
	var out: bool = Time.get_ticks_msec() - b.menu_sure < 3000
	_add(Rect2(x2, y, hw, h), "もう一度押すと、やめる" if out else ("部屋を出る" if b.online else "対戦をやめる" if String(b.phase) == "play" else "題へ戻る"), KEY_NONE, "on" if out else "", b._menu_leave)
	y += h + 18.0
	_add(Rect2(r.position.x, y, r.size.x, h), "とじる", KEY_NONE, "go", b._menu_toggle)


## 「≡」の板の下地（ボタンの下に描く）。
func draw_under(ci: CanvasItem) -> void:
	if not b.menu_open or not (String(b.phase) in ["play", "build"]):
		return
	var L = b.look
	ci.draw_rect(Rect2(Vector2.ZERO, b.sz), Color(L.INK2, 0.72))
	L.frame_box(ci, _menu_box(), 3.0, 3, L.INK2)


# ================================================================ 遊び方（最初に見せる5枚）
## 絵は、スマホの配置で撮ったもの（2338×1080）。座標はその絵の上。cap の x は、画面の真ん中から。
## **札の見た目を変えたら、ここと table.gd の TUT の絵も撮り直す**（12-25：枠を直したのに、この絵だけ前の形が残っていた）。
## 撮り方：tools/shot_phone.mjs（view 1169×540・dpr 2・--phone=0,0,0,0 --pattern=night_k --deck=a --seed=470 --ff=9 --notut、8 秒）→ tools/png2webp.mjs。play は --do="down:635,480@8.6;move:610,300,300@8.8;move:584,150,300@9.2" の 9.9 秒。
const TUT := [
	{"img": "ph_board", "head": "2対2。となりの人が相方", "cap": Rect2(-500, 270, 1000, 420),
		"body": ["王のライフは、チームで1つ。", "敵チームの王を 0 にしたら勝ち。", "手番はチームごとに交代（時間制限あり）。"],
		"spots": [[Rect2(930, 3, 480, 123), "敵チームの王", "foe"], [Rect2(15, 912, 360, 153), "", "ally"], [Rect2(18, 723, 354, 186), "相方", "ally"]]},
	{"img": "ph_board", "head": "共有のゴールド＋自分の 1", "cap": Rect2(-500, 270, 1000, 420),
		"body": ["白＝共有。どちらが使うか声で相談。", "青＝自分だけ、赤＝相方だけ。毎手番 1。", "相方の手札は見えない。見せ合えない。"],
		"spots": [[Rect2(1947, 696, 372, 168), "共有のゴールドと、自分のゴールド", "mana"], [Rect2(752, 812, 834, 268), "あなたの手札", "act"], [Rect2(18, 723, 354, 186), "相方の手札", "ally"]]},
	{"img": "ph_play", "head": "札は上へ引っぱって出す", "cap": Rect2(-1000, 60, 860, 420),
		"body": ["短くタップすると、大きく見える。", "水色＝コスト、琥珀＝攻撃力、赤＝体力。", "緑の枠の札が、いま出せる札。"],
		"spots": [[Rect2(700, 700, 886, 380), "手札", "act"], [Rect2(1050, 122, 238, 316), "相手の上で離す", "atk", "dn"]]},
	{"img": "ph_board", "head": "駒から矢を引いて攻撃", "cap": Rect2(-1000, 300, 860, 420),
		"body": ["動かせるのは、自分が出した駒。", "出した手番は、まだ攻撃できない。", "大きな盾の敵（守護）がいたら、先に倒す。"],
		"spots": [[Rect2(1186, 472, 224, 306), "", "atk"], [Rect2(1050, 122, 238, 316), "「守護」＝大きな盾", "atk", "dn"]], "arrow": [Vector2(1298, 640), Vector2(1190, 300)]},
	{"img": "ph_board", "head": "連携：相方が先に出すと強い", "cap": Rect2(-430, 270, 1000, 420),
		"body": ["「連携」の札は、この手番に相方が", "先に札を出していれば、追加の効果。", "二人とも「手番を終える」で敵の番。"],
		"spots": [[Rect2(1950, 873, 366, 183), "二人とも押すと交代", "act"], [Rect2(964, 816, 206, 264), "「連携」と書いてある札", "atk"], [Rect2(18, 723, 354, 186), "相方ボットは「待って」で止まる", "ally"]]},
]


func tut_k() -> float:
	return minf((b.sz.x - float(ins[0]) - float(ins[2])) / 2338.0, b.sz.y / 1080.0)


func tut_o() -> Vector2:
	return Vector2(roundf(float(ins[0]) + (b.sz.x - float(ins[0]) - float(ins[2]) - 2338.0 * tut_k()) * 0.5), roundf((b.sz.y - 1080.0 * tut_k()) * 0.5))


## 光を当てた所の名札（画面の外へ出ないように寄せる）。
func tut_tag(ci: CanvasItem, r: Rect2, up: bool, text: String, col: Color) -> void:
	var L = b.look
	var k := tut_k()
	var w: float = U.tsize(L.f_head, text, 32).x + 24.0
	var p := Vector2(r.get_center().x, r.position.y - 27.0 if up else r.end.y + 27.0)
	p = Vector2(p.x, r.position.y if up else r.end.y) * k + tut_o() + Vector2(0, -30.0 if up else 30.0)
	p.x = clampf(p.x, x0() + w * 0.5, x1() - w * 0.5)
	p.y = minf(p.y, b.sz.y - 27.0)
	L.col_tag(ci, p, text, 32, col)


func tut_cap(ci: CanvasItem, c: Rect2, t: Dictionary, page: String) -> void:
	var L = b.look
	L.tc_bold(ci, L.f_head, Vector2(c.get_center().x, c.position.y + 63.0), String(t.head), 60, L.BONE)
	var yy := c.position.y + 144.0
	for line in t.body:
		L.tc(ci, L.f_body, Vector2(c.get_center().x, yy), String(line), 40, L.BONE)
		yy += 54.0
	L.tc(ci, L.f_body, Vector2(c.position.x + 470.0, c.end.y - 72.0), page, 28, L.BONE_SOFT)
