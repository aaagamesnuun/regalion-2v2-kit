extends RefCounted
## 対戦中に「触っている札が分かる」（12-22 遊んだメモ「対戦中もハースストーンみたいに触ってるカードがわかるようにする」）。
## 見た目だけ：ルールの状態（g.s）にも乱数にも触らない。合図は中継の「記録しない合図」（net.send_soft / table._on_soft）に乗せる。
##
## 送るもの（変わったときだけ・0.12 秒に1回まで。止まっていても 3 秒ごとに送り直す＝取りこぼしても戻る）：kind "touch"
##   {"h": 手札の何枚目に触れているか（-1＝なし）, "u": 触れている駒の uid（0＝なし）,
##    "ah": 狙いをつけている手札の何枚目（-1）, "au": 狙いをつけている駒の uid（0）, "at": 矢の先（駒の uid・王は共通の向きの -1/-2。0＝なし）}
## 受けた画面（席はこの画面の向きに直す）：
##   ・手札：その人の手札の裏のその1枚が少し持ち上がる（look2 の _card_backs が lift(seat) を読む）
##   ・駒：その駒に、触れている人の小さな角印（相方・左の敵＝左上、右の敵＝右上。色は味方＝水色・敵＝赤）
##   ・狙い：元から先へ、細い点線の矢（その人の色）
## ボットは送らない（人の手の動きだけを読む）。LAB「触っている札を見せる」（既定：見せる）。切ると送りも受けもしない。
## 引数 --touch_demo（撮影用）：相方・敵A・敵B が触っている形を、いまの盤から作って出す。

const Game = preload("game.gd")
const Lab = preload("lab.gd")

const SEND_GAP := 0.12
const RESEND := 3.0
const STALE := 5.0               # 送り直しがこの秒来なければ消す（落ちた人の印を残さない）
const LIFT := 12.0

var b
var remote: Dictionary = {}      # この画面の席 → {"d": 合図, "t": 受けた時刻（秒）}
var demo := false
var _sent := ""
var _sent_t := -100.0
var _clock := 0.0


func setup(table) -> void:
	b = table
	Lab.reg_bool("touch_show", "触っている札を見せる", true, "対戦")
	for a in OS.get_cmdline_user_args():
		if String(a) == "--touch_demo":
			demo = true


func on() -> bool:
	return bool(Lab.val("touch_show", true))


func reset() -> void:
	remote = {}
	_sent = ""
	_sent_t = -100.0


## 毎コマ（卓の _battle_tick から）。自分の触れているものが変わっていたら送る。
func tick(delta: float) -> void:
	_clock += delta
	if demo:
		_demo()
	for s in remote.keys():
		if _clock - float(remote[s].t) > STALE:
			remote.erase(s)
			b.lay_hud.queue_redraw()
			b.lay_top.queue_redraw()
	if not b.online or b.spectator or b.auto_me or b.net == null or b.g == null or b.phase != "play" or not on():
		return
	var d := mine()
	var key := JSON.stringify(d)
	var idle: bool = d.h < 0 and d.u == 0 and d.ah < 0 and d.au == 0
	if key == _sent and (idle or _clock - _sent_t < RESEND):
		return
	if _clock - _sent_t < SEND_GAP:
		return
	if b.net.send_soft("touch", d):
		_sent = key
		_sent_t = _clock


## 自分がいま触れているもの（送る形）。
func mine() -> Dictionary:
	var d := {"h": -1, "u": 0, "ah": -1, "au": 0, "at": 0}
	var sel: Dictionary = b.sel
	if not sel.is_empty():
		var a = sel.get("actor")
		if String(sel.get("kind", "")) == "atk":
			if a != null and is_instance_valid(a):
				d.au = int(a.uid)
		else:
			d.ah = int(sel.get("hi", -1))
		var t: int = b._aim_at(b._mouse)
		d.at = b._flip_t(t) if t != 0 else 0
		return d
	var h = b.hover
	if h == null or not is_instance_valid(h):
		var pa = b.press.get("actor") if not b.press.is_empty() else null
		h = pa if pa != null and is_instance_valid(pa) else null
	if h == null:
		return d
	if b.hand.has(h):
		d.h = b.hand.find(h)
	elif b.units.get(int(h.uid)) == h:
		d.u = int(h.uid)
	return d


## 合図が届いた（卓の _on_soft から。from_seat は共通の席）。
func receive(from_seat: int, data: Dictionary) -> void:
	if from_seat < 0 or from_seat > 3 or not on():
		return
	var l: int = b._loc(from_seat)
	if l == 0:
		return
	var d := {"h": int(data.get("h", -1)), "u": int(data.get("u", 0)), "ah": int(data.get("ah", -1)), "au": int(data.get("au", 0)), "at": int(data.get("at", 0))}
	if d.at < 0:
		d.at = b._flip_t(d.at)
	remote[l] = {"d": d, "t": _clock}
	b.lay_hud.queue_redraw()
	b.lay_top.queue_redraw()


## その席の手札の裏の、持ち上げる1枚（-1＝なし）。狙いをつけている札も持ち上げる。
func lift(seat: int) -> int:
	if not on() or not remote.has(seat):
		return -1
	var d: Dictionary = remote[seat].d
	return int(d.h) if int(d.h) >= 0 else int(d.ah)


func col(seat: int) -> Color:
	return b.look.C_ALLY if seat < 2 else b.look.C_FOE


## 手札の裏の、その1枚の真ん中（矢の元）。look2 の _mate・_foe_seat と同じ並べ方。
func back_pos(seat: int, i: int) -> Vector2:
	var n := int(b.v.hand_n[seat]) if not b.v.is_empty() else 0
	var r: Rect2 = b.seat_rect(seat)
	var p: Vector2
	var w: float
	var h: float
	var span: float
	if seat == 1:
		p = Vector2(r.position.x + 18.0, r.position.y + 42.0)
		w = 54.0
		h = 78.0
		span = r.size.x - 36.0
	else:
		p = Vector2(r.position.x, 6.0)
		w = 60.0
		h = 84.0
		span = b.foe_span(r)
	var pitch := minf(roundf(w * 0.66), (span - w) / maxf(1.0, n - 1.0))
	return p + Vector2(clampi(i, 0, maxi(0, n - 1)) * pitch + w * 0.5, h * 0.5 + (-LIFT if seat == 1 else LIFT))


## 上の層（駒より上）：駒の角印と、狙いの点線の矢。
func draw_top(ci: CanvasItem) -> void:
	if not on() or remote.is_empty() or b.phase != "play" or b.g == null:
		return
	var lk = b.look
	for seat in remote:
		var d: Dictionary = remote[seat].d
		var c := col(int(seat))
		if int(d.u) != 0:
			_corner(ci, int(d.u), int(seat), c)
		var from := Vector2.INF
		if int(d.au) != 0:
			var a = b.units.get(int(d.au))
			if a != null and is_instance_valid(a):
				from = a.position
				_corner(ci, int(d.au), int(seat), c)
		elif int(d.ah) >= 0:
			from = back_pos(int(seat), int(d.ah))
		if from == Vector2.INF:
			continue
		var to: Vector2 = b.target_pos(int(d.at)) if int(d.at) != 0 else Vector2.INF
		if to == Vector2.INF:
			continue
		_arrow(ci, lk, from, to, c)


func _corner(ci: CanvasItem, uid: int, seat: int, c: Color) -> void:
	var a = b.units.get(uid)
	if a == null or not is_instance_valid(a) or a.gone:
		return
	var s: Vector2 = a.size() * a.scale
	var r := Rect2(a.position - s * 0.5, s).grow(9.0)
	var arm := roundf(s.x * 0.22 / 3.0) * 3.0
	var t := 6.0
	var right := seat == 3
	var x0 := r.end.x - arm if right else r.position.x
	var xv := r.end.x - t if right else r.position.x
	var ink: Color = b.look.INK2
	ci.draw_rect(Rect2(x0 - 3.0, r.position.y - 3.0, arm + 6.0, t + 6.0), ink)
	ci.draw_rect(Rect2(xv - 3.0, r.position.y - 3.0, t + 6.0, arm + 6.0), ink)
	ci.draw_rect(Rect2(x0, r.position.y, arm, t), c)
	ci.draw_rect(Rect2(xv, r.position.y, t, arm), c)


func _arrow(ci: CanvasItem, lk, from: Vector2, to: Vector2, c: Color) -> void:
	var dir := (to - from).normalized()
	var ln := from.distance_to(to)
	if ln < 40.0:
		return
	# 細い点線（自分の矢より小さな点・広い間）。点は時間で先へ送る
	var sq := 4.0
	var gap := 15.0
	var d := 12.0 + fmod(_clock * 36.0, gap)
	var ink: Color = lk.INK2
	while d < ln - 24.0:
		var p: Vector2 = (from + dir * d).snapped(Vector2(3, 3))
		ci.draw_rect(Rect2(p - Vector2(sq * 0.5 + 3.0, sq * 0.5 + 3.0), Vector2(sq + 6.0, sq + 6.0)), ink)
		ci.draw_rect(Rect2(p - Vector2(sq * 0.5, sq * 0.5), Vector2(sq, sq)), c)
		d += gap
	var nrm := Vector2(-dir.y, dir.x)
	var tip := to - dir * 12.0
	ci.draw_colored_polygon(PackedVector2Array([tip + dir * 4.0, tip - dir * 17.0 + nrm * 10.0, tip - dir * 17.0 - nrm * 10.0]), ink)
	ci.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 12.0 + nrm * 6.0, tip - dir * 12.0 - nrm * 6.0]), c)


## 撮影用：相方が手札の2枚目に触れ、敵Aが味方の駒に触れ、敵Bが駒から味方の王へ狙いをつけている形。
func _demo() -> void:
	if b.g == null or b.phase != "play" or b.v.is_empty():
		return
	var mine_u := 0
	for u in b.g.board(0):
		if b.units.has(int(u.uid)):
			mine_u = int(u.uid)
	var foe_u := 0
	for u in b.g.board(1):
		if b.units.has(int(u.uid)):
			foe_u = int(u.uid)
	remote[1] = {"d": {"h": 1, "u": 0, "ah": -1, "au": 0, "at": 0}, "t": _clock}
	remote[2] = {"d": {"h": -1, "u": mine_u, "ah": -1, "au": 0, "at": 0}, "t": _clock}
	remote[3] = {"d": {"h": -1, "u": 0, "ah": -1, "au": foe_u, "at": Game.king_of(0)}, "t": _clock}
