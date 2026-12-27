extends Node2D
## 凶星（pools/night_s.gd）の見せ方。めくる＝相方の山札の上の札が表に返って大きく出て、数が鳴る → 見えたまま、その人の欄の横に小さく残る。
## 卓（b＝src/tag/table.gd）とのつなぎ目は blood_view.gd・tide_view.gd と同じ。ルールの状態は持たない（v.open＝見えている札の id。table.gd の _sync が作る）。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const CardActor = preload("res://src/battle/card_actor.gd")
const GROUP := "凶星"
const STAR := Color8(0xff, 0xc4, 0x6b)      # 凶星の光（この箱の印の色）
const DOCK_W := 60.0
const BIG := 3.6

var b
var docks := ["", "", "", ""]      # いま欄の横に出している札
var acts := [null, null, null, null]


static func reg() -> void:
	Lab.reg_bool("st_flip", "めくった札を、真ん中に大きく出す", true, GROUP)
	Lab.reg_bool("st_lines", "凶星の、始まりと終わりの一言", true, GROUP)


static func on() -> bool:
	return Cards.pool_id() == "night_s"


static func open_line() -> String:
	return "明日は来ない。今夜、ぜんぶ使え。" if on() and bool(Lab.val("st_lines", true)) else ""


func setup(battle) -> void:
	b = battle
	z_index = 8
	b.add_child(self)
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--star_demo="):      # 撮影用：始まって3秒で、名前の札を相方の山の上に置き、手札の1枚でめくる
			b.get_tree().create_timer(3.0).timeout.connect(_demo.bind(String(a).substr(12)))


func _demo(top: String) -> void:
	while b.busy:
		await b.get_tree().process_frame
	var g = b.g
	g.s.turn_team = 0
	g.s.teams[0].mana = 9
	for c in Cards.box():
		if String(Cards.get_card(c).name) == top:
			g.s.seats[1].deck[g.s.seats[1].deck.size() - 1] = c
		if String(Cards.get_card(c).name) in ["二度見", "崩れる鐘楼", "辻の占い師"]:
			g.s.seats[0].hand.append(c)
	b._sync()
	for i in g.s.seats[0].hand.size():
		if String(Cards.get_card(String(g.s.seats[0].hand[i])).name) == "二度見":
			g.play(0, i)
			break
	b._pump()


func spot(seat: int) -> Vector2:
	if seat == 0:      # マナの板の左上（手札の上の辺より上）
		var m: Rect2 = b.mana_rect()
		return Vector2(m.position.x - DOCK_W * 0.5 - 12.0, m.position.y - 6.0)
	var r: Rect2 = b.seat_rect(seat)
	if b.ph != null:
		return Vector2(r.end.x - DOCK_W * 0.5 - 6.0, r.get_center().y)
	return Vector2(r.end.x - DOCK_W * 0.5 - 24.0, r.position.y + 84.0) if seat == 1 else Vector2(r.end.x - DOCK_W * 0.5, r.position.y + DOCK_W * 0.7)


func _actor(cid: String, at: Vector2, w: float):
	var a = CardActor.new()
	a.setup(b, cid, "hand", w)
	a.position = at
	a.set_art_play(false)
	add_child(a)
	return a


## いま見えている札に合わせる（出来事の再生が終わるたび。table.gd の _sync）。
func sync() -> void:
	var open: Array = b.v.get("open", ["", "", "", ""]) if on() else ["", "", "", ""]
	for i in 4:
		if String(open[i]) != String(docks[i]):
			_drop(i)
			if String(open[i]) != "":
				docks[i] = open[i]
				acts[i] = _actor(String(open[i]), spot(i), DOCK_W)
		elif acts[i] != null and is_instance_valid(acts[i]):
			acts[i].position = spot(i)


func _drop(i: int) -> void:
	if acts[i] != null and is_instance_valid(acts[i]):
		acts[i].queue_free()
	acts[i] = null
	docks[i] = ""


## その場所に出ている札（触れたときの拡大に使う）。
func at(p: Vector2):
	for a in acts:
		if a != null and is_instance_valid(a) and a.hit(p):
			return a
	return null


func feed(e: Dictionary) -> bool:
	if not on():
		return false
	match String(e.get("t", "")):
		"omen":
			await _omen(e)
			return true
		"draw", "summon":      # 見えていた札が、山札から離れた
			var i := int(e.seat)
			if docks[i] != "" and String(e.cid) == docks[i]:
				_drop(i)
	return false


func _omen(e: Dictionary) -> void:
	var i := int(e.seat)
	var cid := String(e.cid)
	var n := int(e.n)
	b._log("%sの山札をめくった：%s（%d）" % [b.seat_name(i), String(Cards.get_card(cid).name), n])
	if b.instant:
		_drop(i)
		docks[i] = cid
		acts[i] = _actor(cid, spot(i), DOCK_W)
		return
	var again: bool = docks[i] == cid      # もう見えている札：大きくは出さず、その場で光る
	var big := bool(Lab.val("st_flip", true)) and not again
	if not again:
		_drop(i)
		docks[i] = cid
		acts[i] = _actor(cid, spot(i), DOCK_W)
	var a = acts[i]
	if big:
		var mid := Vector2(b.sz.x * 0.5, b.mid_y())
		a.z_index = 5
		a.set_w(DOCK_W * BIG)      # 大きい間は、大きい札として描く（名前と文が読める）
		a.scale = Vector2.ONE / BIG
		a.set_face_down(true)
		b.sfx.play("draw")
		a.go(mid, 0.0, 1.0, 0.28)
		await b._wait(0.3)
		var tw := create_tween()
		tw.tween_property(a, "scale:x", 0.05, b.D(0.09))
		await b._wait(0.1)
		a.set_face_down(false)
		create_tween().tween_property(a, "scale:x", 1.0, b.D(0.12)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		b.sfx.play("place" if n < 5 else "glory", 0.0 if n < 5 else -4.0, 0.8 + 0.05 * n)
		await b._wait(0.14)
		if n >= 5:
			b.fx.add({"kind": "rays", "pos": mid, "col": STAR, "r": 160.0 + 22.0 * n, "dur": 0.7})
	else:
		a.go(spot(i), 0.0, 1.25, 0.08)
		await b._wait(0.1)
	b.look.ctag_fx(a.position + Vector2(0, -DOCK_W * (2.9 if big else 1.0)), str(n), STAR, 64 if big else 32, 0.9)
	await b._wait(0.62 if big else 0.25)
	if not is_instance_valid(a):
		return
	a.go(spot(i), 0.0, 1.0 / BIG if big else 1.0, 0.26)
	await b._wait(0.27)
	if is_instance_valid(a) and big:
		a.stop_move()
		a.set_w(DOCK_W)
		a.scale = Vector2.ONE
		a.position = spot(i)
		a.z_index = 0
