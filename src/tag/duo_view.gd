extends Node2D
## ひとりで味方の二人分を動かす。
## 卓の me（この画面が手に持つ席）を 0 と 1 で切り替える。ルールの席は動かさない＝場の並び・名前・記録はそのまま。
## もう一人の手札は、相方の板に小さな札で表向きに並べる。板を押すか Tab で持ちかえる。攻撃は、持ちかえなくても二人のどちらの駒でもできる（卓の atk_seat）。
## ひとり用だけ。デッキ作りの間はボットが相方のぶんを作り、試合の頭（_begin_game）で human[1] を立てる。

const CardActor = preload("res://src/battle/card_actor.gd")
const Lab = preload("lab.gd")
const W := 54.0

var b
var minis: Array = []
var top: Node2D          # 小さな札の上に描く層
var _sig := ""
var _next := -1          # 演出の途中に頼まれた持ちかえ（終わったら行う）


static func reg() -> void:
	Lab.reg_pick("mate_ctl", "相方（ひとり用）", "bot", ["bot", "me"], "対戦", ["ボットが動かす", "自分で動かす（時間制限なし）"])


static func want() -> bool:
	return String(Lab.val("mate_ctl", "bot")) == "me"


func setup(table) -> void:
	b = table
	top = Node2D.new()
	top.z_index = 1
	add_child(top)
	top.draw.connect(_draw_top.bind(top))


## いま二人分を動かしているか。
func on() -> bool:
	return b != null and b.g != null and not b.online and not b.spectator and not b.auto_me and b.throne == null and bool(b.human[1]) and String(b.phase) in ["play", "over"]


func other() -> int:
	return int(b.me) ^ 1


## 試合の頭（ひとり用）。
func begin() -> void:
	b.human[1] = want() and not b.auto_me
	if b.human[1]:
		b.game_limit = 0


func flip_setting() -> void:
	Lab.set_val("mate_ctl", "bot" if want() else "me")
	b._lab_apply("mate_ctl")


## LAB・「≡」・ホームで切り替えた。試合中ならその場で効く。
func apply() -> void:
	if b.online or b.spectator or b.auto_me or b.throne != null or b.g == null or String(b.phase) != "play" or bool(b.human[1]) == want():
		return
	if not want():
		take(0, true)
	b.human[1] = want()
	b.done[1] = b.done[0]
	b.hold[0] = false
	b.yomi_hint = false
	b.game_limit = 0 if want() else b.turn_limit
	b.turn_left = float(b.game_limit)
	b.rope_on = false
	b._say("")
	b.think = 1.0


## 持ちかえを頼む（演出の途中なら、終わってから）。
func swap() -> void:
	if not on() or String(b.phase) != "play":
		return
	if b.busy:
		_next = other() if _next < 0 else -1
		return
	take(other())


func take(seat: int, quiet: bool = false) -> void:
	_next = -1
	if seat == int(b.me) or b.g == null:
		return
	b._cancel_sel()
	b.press = {}
	b._set_hover(null)
	if b.holder != null:
		b.holder._clear()
	if b.g.s.has("pend"):
		b.react_view._drop_q()      # 割りこみの問いは、持ちかえた席のぶんを開き直す
	var from: Array = minis.map(func(a): return a.position)
	for a in b.hand:
		if is_instance_valid(a):
			a.queue_free()
	b.hand.clear()
	b.me = seat
	b.g.tmp["hand_viewer"] = seat
	b.v_turn = seat if int(b.v.turn_team) == 0 else -1
	var hs: Array = b.g.s.seats[seat].hand
	for i in hs.size():
		var a = b._make_my_hand(String(hs[i]), from[i] if i < from.size() else b.mate_rect().get_center())
		if not b.instant:
			a.scale = Vector2.ONE * (W / float(a.w))
		b.hand.append(a)
	_sig = ""
	_sync()
	b.mark_trigs_hand()
	b._layout_hand(0.18)
	b._mark()
	if not quiet and not b.instant:
		b.sfx.play("draw")
		b.look.ctag_fx(Vector2(b.sz.x * 0.5, b.hand_top() - 60.0), "%sの手札" % b.seat_name(seat), b.look.C_ALLY, 32, 0.9)
	b._redraw()


## 毎コマ（卓の _battle_tick から）。
func tick() -> void:
	if not on():
		_next = -1
		if not minis.is_empty():
			_clear()
		return
	if b.busy:
		return      # 演出の間は、小さな手札を先に進めない（引く前の札を見せない）
	if _next >= 0:
		take(_next)
	elif String(b.phase) == "play" and b.g.s.has("pend") and (b.g.asks_for(b.me) as Array).is_empty() and not (b.g.asks_for(other()) as Array).is_empty():
		take(other())      # 聞かれているのは、もう一人のほう
	_sync()


func _clear() -> void:
	for a in minis:
		if is_instance_valid(a):
			if b.hover == a:
				b._set_hover(null)
			a.queue_free()
	minis.clear()
	_sig = ""
	top.queue_redraw()


func _sync() -> void:
	if not on():
		return
	var r: Rect2 = b.mate_rect()
	var hs: Array = b.g.s.seats[other()].hand
	var s := "%s|%s|%s" % [other(), hs, r]
	if s != _sig:
		_clear()
		_sig = s
		var n := hs.size()
		var pitch := minf(W + 3.0, floorf((r.size.x - 36.0 - W) / maxf(1.0, n - 1.0)))
		for i in n:
			var a = CardActor.new()
			a.setup(b, String(hs[i]), "mini", W)
			a.pid = other()
			a.mine = true
			a.set_meta("team", 0)
			a.set_art_play(false)
			a.position = Vector2(roundf(r.position.x + 18.0 + W * 0.5 + i * pitch), roundf(r.position.y + 45.0 + W * 0.7))
			add_child(a)
			minis.append(a)
	top.queue_redraw()


## いま出せる札か（もう一人の手札の i 枚目）。
func playable(i: int) -> bool:
	return b.my_turn() and not (b.g.play_targets(other(), i) as Array).is_empty()


## もう一人が、まだ何か出せるか。
func more() -> bool:
	if not on():
		return false
	for i in (b.g.s.seats[other()].hand as Array).size():
		if not (b.g.play_targets(other(), i) as Array).is_empty() or not (b.g.play_targets(other(), i, {"down": true}) as Array).is_empty():
			return true
	return false


## p にある小さな札（触れると見本が出る）。
func pick(p: Vector2):
	if not on():
		return null
	for i in range(minis.size() - 1, -1, -1):
		if is_instance_valid(minis[i]) and minis[i].hit(p):
			return minis[i]
	return null


## 相方の板を押した：持ちかえる。
func down(p: Vector2) -> bool:
	if not on() or String(b.phase) != "play" or not (b.mate_rect() as Rect2).has_point(p):
		return false
	swap()
	return true


## 小さな札の下の角に、使うマナ（いま出せる札は緑）。
func _draw_top(ci: CanvasItem) -> void:
	if not on() or minis.is_empty():
		return
	var L = b.look
	for i in minis.size():
		var a = minis[i]
		if not is_instance_valid(a) or a.gone:
			continue
		var ok := playable(i)
		var p: Vector2 = a.position + Vector2(-W * 0.5 + 12.0, W * 0.7 + 12.0)
		L.col_tag(ci, p, str(int(b.g.cost_of(other(), a.card)) if b.g.has_method("cost_of") else int(a.card.get("cost", 0))), 16, L.C_ACT if ok else L.C_MANA)
