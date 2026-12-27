extends Node2D
## 題の画面の右下に、その箱の顔の札を5枚だけ、絵だけの小さな札で並べる。押すと、見届け帳がその札で開く（book_view.gd）。
## 見届け帳が使える箱（文のある箱）だけ。LAB「題の画面に、箱の顔の札」で切れる（切ると「札を眺める」のボタンだけに戻る）。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const CardActor = preload("res://src/battle/card_actor.gd")
const GAP := 12.0
const COLS := ["r", "u", "g", "p", "y"]
const RANK := {"M": 4, "R": 3, "U": 2, "C": 1}
## 箱の顔。書いていない箱は、色ごとに、希少度のいちばん高い札を1枚ずつ。
const FACES := {"night_u": ["nu177", "nu179", "nu180", "nu182", "nu184"], "night_k": ["nk009", "nk052", "nk069", "nk080", "nk095"], "night_m": ["nm024", "nm050", "nm074", "nm099", "nm124"]}

var W := 84.0
var t
var look
var box := ""
var tiles: Array = []
var hot := -1


static func reg() -> void:
	Lab.reg_bool("title_faces", "題の画面に、箱の顔の札", true, "帳面")


## 題の画面で、いまの箱に見届け帳があるか。
static func has_book() -> bool:
	return String(Cards.flavor(String((Cards.box() + [""])[0]))) != ""


static func active() -> bool:
	return bool(Lab.val("title_faces", true)) and has_book()


static func faces() -> Array:
	var id := Cards.pool_id()
	if FACES.has(id):
		return FACES[id]
	var out := []
	for c in COLS:
		var best := ""
		var top := 0
		for cid in Cards.box():
			var rk := int(RANK.get(String(Cards.rarity(String(cid))), 0))
			if String(Cards.color(String(cid))) == c and rk > top:
				top = rk
				best = String(cid)
		if best != "":
			out.append(best)
	return out


func setup(table) -> void:
	t = table
	look = t.look
	if t.ph != null:
		W = t.ph.FACE_W
	z_index = 105                 # 題のパターン選び（110）の下＝重ねる画面が出たら、いっしょに沈む


func _process(_delta: float) -> void:
	var want := String(Cards.pool_id()) if String(t.phase) == "title" and active() and (not t.ph.picker if t.ph != null else t.home == null or not t.home.on()) else ""
	if want != box:
		box = want
		_build()
	visible = box != ""
	if visible:
		for j in tiles.size():
			tiles[j].position = _pos(j)
			var seen: bool = t.book.level(String(tiles[j].cid)) > 0      # 見届け帳が「見た札だけ」なら、まだ見ていない札は白いまま
			if tiles[j].visible != seen:
				tiles[j].visible = seen
				queue_redraw()


func _build() -> void:
	for a in tiles:
		a.queue_free()
	tiles.clear()
	hot = -1
	if box == "":
		return
	for id in faces():
		var a = CardActor.new()
		add_child(a)
		a.setup(t, String(id), "show", W)
		a.set_meta("tile", true)
		a.set_art_play(false)
		a.apply_look()
		tiles.append(a)
	queue_redraw()


## 右の「札を眺める」（幅 204）の左どなりに、右づめで並べる。
func _pos(j: int) -> Vector2:
	if t.ph != null:
		return t.ph.face_pos(j, tiles.size())
	var right := roundf(t.sz.x * 0.5) + 780.0 - 204.0 - GAP
	var y := roundf((t.sz.y - 1080.0) * 0.5) + 942.0
	return Vector2(right - (tiles.size() - 1 - j) * (W + GAP) - W * 0.5, y - (9.0 if j == hot else 0.0))


func _at(p: Vector2) -> int:
	for j in tiles.size():
		var c := _pos(j)
		if Rect2(c.x - W * 0.5, c.y - W * 0.7, W, W * 1.4).has_point(p):
			return j
	return -1


func input(ev: InputEvent) -> bool:
	if not visible or box == "":
		return false
	if ev is InputEventMouseMotion:
		var h := _at(ev.position)
		if h != hot:
			hot = h
			queue_redraw()
		return false
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var k := _at(ev.position)
		if k >= 0:
			t.sfx.play("pick")
			t.book.open_at(String(tiles[k].cid))
			return true
	return false


func _draw() -> void:
	for j in tiles.size():
		if not tiles[j].visible:
			var p := _pos(j)
			draw_rect(Rect2(p.x - W * 0.5, p.y - W * 0.7, W, roundf(W * 1.4)), Color(look.BONE, 0.55))
	if hot >= 0 and hot < tiles.size():
		var c := _pos(hot)
		draw_rect(Rect2(c.x - W * 0.5, c.y + W * 0.7 + 6.0, W, 3.0), look.BONE)
