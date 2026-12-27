extends Node2D
## 見届け帳：箱の札を1枚ずつ、大きな生の3Dの札と、その札の文だけで眺める画面（題の画面の「札を眺める」から）。
## 左＝大きな札（マウスで傾いて、奥が覗ける）／右＝番号・名前・札の文だけ／下＝前後の札の小さな絵。
## ← → ホイール＝めくる、↑ ↓＝次の色へ、Esc＝とじる。どの箱でも使える（文の無い箱は、効果の文を出す）。
## 「見た札だけ」にすると、まだ見ていない札は白い頁のまま。手札で自分だけが見た札は絵だけが載り、
## 場に出てほかの人と一緒に見た札で、はじめて文が入る（看取られた太陽の決まり「見ている者の数で、在り方が決まる」）。
## 見た記録は user://book.json に箱ごとに残る（全部見る設定のときも付けておく）。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const CardActor = preload("res://src/battle/card_actor.gd")
const U = preload("res://src/battle/util.gd")
const SplatPlay = preload("res://src/splat/splat_play.gd")
const FILE := "user://book.json"
static var file := FILE         # 試験では別の名前にする
const BIG_W := 480.0
const TILE_W := 84.0
const TILES := 17
const COLS := ["r", "u", "g", "p", "y", ""]
const COL_NAME := {"r": "赤", "u": "青", "g": "緑", "p": "紫", "y": "黄", "": "無"}

var t
var look
var on := false
var ids: Array = []
var at := 0
var big = null
var tiles: Array = []
var seen: Dictionary = {}        # 箱の id → { 札: 1（自分だけが見た）| 2（ほかの人と一緒に見た） }
var _dirty := 0.0
var _mp := Vector2.ZERO
var _still := 0.0                # マウスが止まっている時間（止まっていれば、ゆっくり揺らして見せる）
var _t := 0.0
var _k := 1.0                    # めくってからの 0→1（文がゆっくり出る）
var _zones: Dictionary = {}
var _hot := ""


static func reg() -> void:
	Lab.reg_bool("book_seen", "帳面（札を眺める）は、見た札だけ", false, "帳面")


func setup(table) -> void:
	t = table
	look = t.look
	z_index = 115                 # 題のパターン選び（110）より上、LAB（120）より下
	visible = false
	if not _hands_off() and FileAccess.file_exists(file):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
		if d is Dictionary:
			seen = d


# ================================================================ 見た記録
func _box() -> String:
	return String(t.pattern)


func _mark(cid: String, level: int) -> void:
	if cid == "" or cid.begins_with("_") or Cards.get_card(cid).is_empty():
		return
	var id := String(Cards.base_of(cid))
	if not seen.has(_box()):
		seen[_box()] = {}
	var d: Dictionary = seen[_box()]
	if int(d.get(id, 0)) < level:
		d[id] = level
		_dirty = 2.0


## 出来事から付ける。自分が引いた・もらった札＝1、だれかが表で出した札・場に出た駒＝2（伏せて出た札は付けない）。
func feed(e: Dictionary) -> void:
	match String(e.get("t", "")):
		"draw", "gain":
			if int(e.get("seat", -1)) == int(t.me) and not bool(t.spectator):
				_mark(String(e.get("cid", "")), 1)
		"play", "summon":
			_mark(String(e.get("cid", "")), 2)


func level(cid: String) -> int:
	if not bool(Lab.val("book_seen", false)):
		return 2
	return int((seen.get(_box(), {}) as Dictionary).get(cid, 0))


## 画面のない起動（試験・自動対戦）は、作者の帳面を読まないし、書かない。
static func _hands_off() -> bool:
	return file == FILE and DisplayServer.get_name() == "headless"


func _save() -> void:
	if _hands_off():
		return
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(seen))


# ================================================================ 開く・めくる
func open() -> void:
	ids = Cards.box().duplicate()
	for id in Cards.all_ids():                      # 出る駒（名なしの兵など）は、うしろに足す
		var c: Dictionary = Cards.get_card(String(id))
		if bool(c.get("token", false)) and int(c.get("plus", 0)) == 0 and not String(id).begins_with("_") and not ids.has(String(id)) and String(c.get("ink", "")) != "" and String(id) != Cards.COIN:
			ids.append(String(id))
	if ids.is_empty():
		return
	at = clampi(at, 0, ids.size() - 1)
	on = true
	visible = true
	_t = 0.0
	big = CardActor.new()
	add_child(big)
	big.setup(t, String(ids[at]), "show", BIG_W)
	big.set_meta("plain", true)
	big.position = _big_pos()
	big.apply_look()
	big.set_art_play(true)
	for i in TILES:
		var a = CardActor.new()
		add_child(a)
		a.setup(t, String(ids[0]), "show", TILE_W)
		a.set_meta("tile", true)
		a.set_art_play(false)
		a.apply_look()
		tiles.append(a)
	_go(at, true)


## その札の頁で開く（題の画面の、箱の顔の札から）。
func open_at(cid: String) -> void:
	at = maxi(0, Cards.box().find(cid))
	open()


func close() -> void:
	on = false
	visible = false
	for a in [big] + tiles:
		if a != null and is_instance_valid(a):
			a.queue_free()
	big = null
	tiles.clear()
	t.sfx.play("pick", -6.0, 0.8)


func _go(n: int, first := false) -> void:
	var was := at
	at = posmod(n, ids.size())
	if at == was and not first:
		return
	_k = 0.0
	var cid := String(ids[at])
	big.cid = cid
	big.card = Cards.get_card(cid)
	big.visible = level(cid) > 0
	big.apply_look()
	big.redraw()
	big.set_art_sides(true)
	big.set_art_play(true)
	if not first:
		big.art_mosaic(14.0, 0.0, 0.26)
		t.sfx.play("draw", -8.0, 1.0 + 0.02 * float(at % 5))
	for j in TILES:
		var a = tiles[j]
		var k := _first() + j
		a.visible = k < ids.size() and level(String(ids[mini(k, ids.size() - 1)])) > 0
		if k >= ids.size():
			continue
		var id := String(ids[k])
		if String(a.cid) != id or first:
			a.cid = id
			a.card = Cards.get_card(id)
			a.apply_look()
		a.dim = 0.0 if k == at else 0.12
		a.position = _tile_pos(j)
		a.redraw()
	for k in [at + 1, at - 1]:
		SplatPlay.warm(String(Cards.get_card(String(ids[posmod(k, ids.size())])).get("ink", "")))      # Web：となりの札の3Dの記録を先に取りに行く
	queue_redraw()


## 次の色（前の色）の、はじめの札へ。
func _jump(dir: int) -> void:
	var c := String(Cards.color(String(ids[at])))
	var n := at
	for _i in ids.size():
		n = posmod(n + dir, ids.size())
		if String(Cards.color(String(ids[n]))) != c:
			break
	if dir < 0:
		var c2 := String(Cards.color(String(ids[n])))
		while n > 0 and String(Cards.color(String(ids[n - 1]))) == c2:
			n -= 1
	_go(n)


func _to_color(c: String) -> void:
	for i in ids.size():
		if String(Cards.color(String(ids[i]))) == c:
			_go(i)
			return


# ================================================================ 場所
func _big_pos() -> Vector2:
	return Vector2(roundf(t.sz.x * 0.27), roundf(t.sz.y * 0.43))


## 帯の左端の札。
func _first() -> int:
	return clampi(at - TILES / 2, 0, maxi(0, ids.size() - TILES))


func _tile_pos(j: int) -> Vector2:
	return Vector2(roundf(t.sz.x * 0.5 + (j - TILES / 2) * (TILE_W + 15.0)), t.sz.y - 90.0 - (9.0 if _first() + j == at else 0.0))


# ================================================================ 操作
func input(ev: InputEvent) -> bool:
	if not on:
		return false
	if ev is InputEventMouseMotion:
		_mp = ev.position
		_still = 0.0
		var h := _zone_at(_mp)
		if h != _hot:
			_hot = h
			queue_redraw()
		return true
	if ev is InputEventMouseButton:
		if ev.pressed:
			_mp = ev.position
			match ev.button_index:
				MOUSE_BUTTON_WHEEL_UP:
					_go(at - 1)
				MOUSE_BUTTON_WHEEL_DOWN:
					_go(at + 1)
				MOUSE_BUTTON_LEFT:
					_click(_zone_at(_mp))
				MOUSE_BUTTON_RIGHT:
					close()
		return true
	if ev is InputEventKey:
		if ev.pressed:
			var k: int = ev.keycode if ev.keycode != KEY_NONE else ev.physical_keycode
			match k:
				KEY_LEFT:
					_go(at - 1)
				KEY_RIGHT, KEY_SPACE:
					_go(at + 1)
				KEY_UP:
					_jump(-1)
				KEY_DOWN:
					_jump(1)
				KEY_HOME:
					_go(0)
				KEY_END:
					_go(ids.size() - 1)
				KEY_ESCAPE, KEY_BACKSPACE:
					if not ev.echo:
						close()
		return true
	return false


func _click(id: String) -> void:
	if id == "close":
		close()
	elif id == "seen":
		Lab.set_val("book_seen", not bool(Lab.val("book_seen", false)))
		t.sfx.play("pick")
		_go(at, true)
	elif id.begins_with("c:"):
		_to_color(id.substr(2))
	elif id.begins_with("t:"):
		_go(_first() + int(id.substr(2)))
	elif id == "" and big != null and big.visible and Rect2(big.position - big.size() * 0.5, big.size()).has_point(_mp):
		big.art.act()      # 大きい札をクリック：その札ならではの演技


func _zone_at(p: Vector2) -> String:
	for id in _zones:
		if (_zones[id] as Rect2).has_point(p):
			return String(id)
	return ""


func _process(delta: float) -> void:
	if _dirty > 0.0:
		_dirty -= delta
		if _dirty <= 0.0:
			_save()
	if not on or big == null:
		return
	_t += delta
	_still += delta
	if _k < 1.0:
		_k = minf(1.0, _k + delta * 1.4)
		queue_redraw()
	var rel: Vector2 = ((_mp - big.position) / Vector2(620.0, 460.0)).limit_length(1.0)
	var sway := Vector2(sin(_t * 0.9) * 0.85, cos(_t * 0.63) * 0.5)
	rel = rel.lerp(sway, smoothstep(1.6, 3.2, _still))      # 触っていない間は、ゆっくり揺らす
	big.set_tilt(Vector2(rel.x * float(look.M.tilt_show), rel.y * float(look.M.tilt_show_y)))


# ================================================================ 描く
func _draw() -> void:
	U.up = t != null and t.ph != null
	_paint()
	U.up = false


func _paint() -> void:
	if not on:
		return
	var L = look
	var sz: Vector2 = t.sz
	var cid := String(ids[at])
	var lv := level(cid)
	var c: Dictionary = Cards.get_card(cid)
	_zones.clear()
	draw_rect(Rect2(Vector2.ZERO, sz), L.back_col())
	var page := Rect2(30.0, 30.0, sz.x - 60.0, sz.y - 210.0)
	L.frame_box(self, page, 3.0, 2, L.INK)
	# 右上：とじる・見た札だけ／左上：色
	var x1 := page.end.x - 30.0
	var big_b: bool = t.ph != null      # スマホ：指で押せる大きさに
	if big_b:
		x1 = minf(x1, t.ph.x1())
	var bs := [120.0, 180.0, 42.0, 48.0] if not big_b else [186.0, 249.0, 84.0, 72.0]
	_btn("close", Rect2(x1 - bs[0], page.position.y + 24.0, bs[0], bs[2]), "とじる", "")
	_btn("seen", Rect2(x1 - bs[0] - 12.0 - bs[1], page.position.y + 24.0, bs[1], bs[2]), "見た札だけ", "on" if bool(Lab.val("book_seen", false)) else "")
	var cx := roundf(sz.x * 0.52)
	var cur := String(Cards.color(cid))
	var many := {}
	for id in ids:
		many[String(Cards.color(String(id)))] = true
	if many.size() > 1:
		for k in COLS:
			if many.has(k):
				_btn("c:" + String(k), Rect2(cx, page.position.y + 24.0, bs[3], bs[2]), String(COL_NAME[k]), "on" if k == cur else "")
				cx += bs[3] + 6.0
	# 白い頁（まだ見ていない札）
	var bw := roundf(BIG_W)
	var bh := roundf(BIG_W * 1.4)
	if lv == 0:
		draw_rect(Rect2(_big_pos() - Vector2(bw, bh) * 0.5, Vector2(bw, bh)), L.BONE)
	# 右の頁
	var x := roundf(sz.x * 0.52)
	var w := page.end.x - 90.0 - x
	var y := roundf(page.position.y + page.size.y * 0.33)
	var ink: Color = L.INK.lerp(L.BONE, _k)      # 透かしでなく色で出す（太字は2度描くので、透かすと縞になる）
	L.tl(self, L.f_body, Vector2(x, y - 63.0), "%d ／ %d" % [at + 1, ids.size()], 16, Color(L.BONE, 0.5))
	if lv == 0:
		L.tl(self, L.f_body, Vector2(x, y), "まだ、だれも見ていない。", 32, L.INK.lerp(L.BONE, 0.5 * _k))
	else:
		L.tl_bold(self, L.f_head, Vector2(x, y), String(c.get("name", "")), 64 if U.tsize(L.f_head, String(c.get("name", "")), 64).x <= w else 48, ink)
		draw_rect(Rect2(x, y + 51.0, roundf(w * minf(1.0, _k * 1.6)), 3.0), Color(L.BONE, 0.35))
		var fl := String(Cards.flavor(cid))
		var col := ink
		if lv == 1:
			fl = "ひとりで見たものは、まだ書けない。"
			col = L.INK.lerp(L.BONE, 0.5)
		elif fl == "":
			fl = String(c.get("text", ""))
		# 一文ずつ行を分けて、ゆっくり出す
		var yy := y + 117.0
		var n := 0
		for one in fl.replace("。", "。\n").split("\n", false):
			var show: Color = L.INK.lerp(col, clampf(_k * 2.6 - n * 0.7, 0.0, 1.0))
			for row in L.wrap_nice(L.f_body, 32, String(one).strip_edges(), w):
				L.tl(self, L.f_body, Vector2(x, yy), String(row), 32, show)
				yy += 54.0
			yy += 12.0
			n += 1
	L.tl(self, L.f_body, Vector2(x, page.end.y - 33.0), ("← →　めくる　　↑ ↓　次の色　　Esc　とじる" if not big_b else "横になぞる　めくる") + (("　　札をクリック　動く" if not big_b else "　　札をタップ　動く") if lv > 0 and SplatPlay.has_move(String(c.get("ink", ""))) else ""), 16, Color(L.BONE, 0.35))
	# 下の帯
	for j in TILES:
		var k2 := _first() + j
		if k2 >= ids.size():
			continue
		var r := Rect2(_tile_pos(j) - Vector2(TILE_W, TILE_W * 1.4) * 0.5, Vector2(TILE_W, roundf(TILE_W * 1.4)))
		_zones["t:%d" % j] = r
		if level(String(ids[k2])) == 0:
			draw_rect(r, Color(L.BONE, 0.9 if k2 == at else 0.55))
		if k2 == at:
			draw_rect(Rect2(r.position.x, r.end.y + 9.0, r.size.x, 3.0), L.BONE)
		elif _hot == "t:%d" % j:
			draw_rect(Rect2(r.position.x, r.end.y + 6.0, r.size.x, 3.0), Color(L.BONE, 0.5))


func _btn(id: String, r: Rect2, label: String, kind: String) -> void:
	_zones[id] = r
	if t.ph != null:
		look.stair(self, r, 3.0, 2, look.BONE if kind == "on" else look.INK2)
		look.stair_frame(self, r, 3.0, 2, look.BONE)
		look.tc_bold(self, look.f_head, r.get_center(), label, 32, look.INK2 if kind == "on" else look.BONE)
		return
	look.m_btn(self, r, label, kind, _hot == id)
