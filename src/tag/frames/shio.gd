extends "res://src/tag/frames/chigiri.gd"
## 潮（満潮 night_u だけ）：希少度＝深さ。字と数字の置き場所は血盟の枠（chigiri.gd）と同じで、材質と印だけが違う。
##   ● 塩を吹いた流木　　　　　飾りなし
##   ◆ 水を吸った流木　　　　　絵と名前の間に、緑青の銅の帯が1本だけ
##   ★ 緑青の銅と、鯨の背骨　　上下の梁と名前の板が銅、左右が骨
##   ☀ 枠なし　　　　　　　　　絵が札の全面に広がる
## 素材は shio/<希少度>.png（tools/shio_frames.gd が計算で描く）。伸ばさずに要る長さだけ切るので、ドットの大きさがそろう。

const SHIO := "res://src/tag/frames/shio/"
const GLOW := Color8(0xb8, 0xff, 0x9e)      # 燐光（この弾の印の色）
const DEEP := Color(0.0, 0.025, 0.035)
const SALT := Color8(0xf6, 0xf2, 0xe6)
const WOOD_INK := Color8(0x1a, 0x13, 0x0e)
# 素材の並び（ドット）。tools/shio_frames.gd と同じ
const P_W := 224.0
const P_H := 300.0
const P_T := 11.0        # 梁の太さ
const P_OUT := 3.0       # そのうち、札の外へ出るぶん
const P_TOP := 0.0
const P_BOT := 13.0
const P_BAND := 26.0
const P_PLATE := 36.0
const P_GROUND := 68.0
const P_WIDE := 142.0     # ◆の帯の太い方（閉じた手札と場の駒）
const BAND_H := 8.0
const WIDE_H := 12.0
const PLATE_H := 30.0
const GROUND_H := 72.0
## 希少度の印。● 波1本／◆ 波の下に点／★ 丸窓／☀ 塗りつぶした丸
const WAVE := ["#....##....#", "##..####..##", ".####..####.", "..##....##.."]
const MARKS := {
	"C": WAVE,
	"U": ["#....##....#", "##..####..##", ".####..####.", "..##....##..", "............", ".....**.....", "....****....", ".....**....."],
	"R": ["..#####..", ".#######.", "###...###", "##.....##", "##.....##", "##.....##", "###...###", ".#######.", "..#####.."],
	"M": ["..*****..", ".*******.", "*********", "*********", "*********", "*********", "*********", ".*******.", "..*****.."],
}
static var _shio := {}


func title() -> String:
	return "潮"


static func stuff(k: String) -> Texture2D:
	if not _shio.has(k):
		var p := SHIO + k + ".png"
		if ResourceLoader.exists(p):
			_shio[k] = load(p)
		elif FileAccess.file_exists(p):      # まだ取りこんでいない作業フォルダ
			_shio[k] = ImageTexture.create_from_image(Image.load_from_file(p))
		else:
			_shio[k] = null
	return _shio[k]


func hue(a) -> Color:
	return {"C": Color8(0xc4, 0xbb, 0xa9), "U": Color8(0x69, 0x48, 0x30), "R": Color8(0x5c, 0xb2, 0x9b), "M": GLOW}[rar(a)]


## 名前の字の色：白い木の上は濃い焦げ茶、濡れた木・銅・絵の上は骨の白。
func _name_ink(k: String) -> Color:
	return WOOD_INK if k == "C" else SALT


## 絵と名前の間の1段の高さ（ドット）。◆の帯は、小さい札では太くする。
func _band(k: String, px: float) -> float:
	return WIDE_H if k == "U" and px < 2.0 else BAND_H


func pop(_a, _kind: String) -> bool:
	return false


func _g(a, kind: String) -> Dictionary:
	var g := super(a, kind)
	var px := 2.0 if kind == "open" else 1.0
	var b := _band(rar(a), px) * px
	if kind == "closed":      # 閉じた手札：名前の板が、そのまま下の梁になる
		g.bar = Rect2(g.bar.position + Vector2(0, 5), g.bar.size)
	g.win = Rect2(g.win.position, Vector2(g.win.size.x, g.bar.position.y - b - g.win.position.y))
	return g


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var k := rar(a)
	var g := _g(a, kind)
	var win: Rect2 = g.win
	var bar: Rect2 = g.bar
	var body: Rect2 = g.body
	var big := kind == "open"
	var mid := kind == "mid"
	var more: bool = big or (mid and tel())
	var text: bool = big or (mid and body.size.y > 0.0)
	var wide: bool = r.size.x >= 330.0
	var unit := is_unit(a)
	var e := edge(kind)
	var px := 2.0 if big else 1.0
	var vr := vis_r(a, kind, r, cp)
	if k == "M":      # 絵が全面。字の下だけ、深みへ沈むように暗くする
		L._art(a, g.art, 0.18)
		_sink(a, r, bar.position.y - (44.0 if big else 24.0), bar.position.y + 6.0)
		L.stair_frame(a, r, 2.0, 1, Color(GLOW.lerp(DEEP, 0.72), 0.9))      # 細い線だけ：ここが札の終わり
	else:
		_ground(a, r, win)
		if text:
			var gx := 12.0 if big else 6.0
			_texture_ground(a, k, Rect2(r.position.x + gx, bar.end.y, r.size.x - gx * 2.0, r.end.y - bar.end.y - (8.0 if big else 0.0)))
		L._art(a, win, 0.18)
		_ring(a, k, r, px, [bar.position.y - _band(k, px) * px * 0.5])
		_name_plate(a, k, Rect2(r.position.x, bar.position.y, r.size.x, (bar.end.y if text else r.end.y) - bar.position.y), px)
	# 数字の板
	var ps := Vector2(46, 44) if wide else (Vector2(40, 38) if more else Vector2(34, 33))
	var dc := 4.0 if more else 3.0
	var by: float = bar.end.y + 1.0 if big else bar.position.y - _band(k, px) - 1.0
	var inn := e - (cp if big else 2.0)
	var pl := Rect2(r.position.x + inn, by - ps.y, ps.x, ps.y)
	var pr := Rect2(vr - inn - ps.x, by - ps.y, ps.x, ps.y)
	if big:
		_body(a, body, cp, body.end.y + 99.0, ps.x + cp * 2.0, 0.0, false)
	# 名前
	var nx := bar.position.x + cp
	var xr := minf(bar.end.x, vr) - cp
	if unit and big:
		nx = pl.end.x + cp * 2.0
		xr = pr.position.x - cp * 2.0
	var size := 20 if wide else 16
	if size > 16 and L.f_head.get_string_size(L.name_of(a), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > xr - nx:
		size = 16      # 長い名前は切らずに、ひと回り小さい字で全部見せる（nu181・nu183）
	var nm: String = L.clip_n(L.name_of(a), size, xr - nx)
	if mid:
		_name_mid(a, bar, _name_ink(k))
		_text_mid(a, body)
	elif big:
		L.tc_bold(a, L.f_head, Vector2((nx + xr) * 0.5, bar.get_center().y), nm, size, _name_ink(k))
	else:
		L.tl(a, L.f_head, Vector2(nx, bar.get_center().y), nm, size, _name_ink(k))
	if unit:
		var sv: Dictionary = L.stats_of(a)
		_plate(a, pl, "atk", cp, dc - (1.0 if int(sv.atk) >= 10 else 0.0))
		_plate(a, pr, "hp", cp, dc - (1.0 if int(sv.hp) >= 10 else 0.0))
	if not big:
		if unit:
			marks(a, pl.end.x + cp * 2.0, by - 13.0, 24.0, cp, pr.position.x - cp)
		_live_tab(a, win, vr, cp)
	# 印は上の縁のまんなか（文にも名前にも掛からない所）。閉じた手札では、使えない札の縁が点線に欠けるぶん、少し下げる
	_seal(a, k, Vector2(0, r.position.y + (8.0 if big else 13.0)), 3.0 if big else 2.0)
	var cs := Vector2(50, 50) if wide else (Vector2(44, 44) if more else Vector2(32, 32))
	_plate(a, Rect2(r.position, cs), "cost", cp, (4.0 if more else 3.0) - (1.0 if int(a.card.get("cost", 0)) >= 10 else 0.0), idle(a, kind))


const SINK := 0.52      # ☀の下側の暗さ。濃くすると、絵の下にいる物（u177 の鉢など）が消える


## 絵の下側を、y0 から y1 へ向かって暗くする（y1 から下は、字が読める濃さのまま）。
func _sink(a, r: Rect2, y0: float, y1: float) -> void:
	var n := 12
	var h := (y1 - y0) / float(n)
	for i in n:
		var ya := roundf(y0 + i * h)
		a.draw_rect(Rect2(r.position.x, ya, r.size.x, roundf(y0 + (i + 1) * h) - ya), Color(DEEP, SINK * smoothstep(0.0, 1.0, (i + 1.0) / n)))
	var m := 4
	var h2 := (r.end.y - roundf(y1)) / float(m)
	for i in m:
		var yb := roundf(roundf(y1) + i * h2)
		a.draw_rect(Rect2(r.position.x, yb, r.size.x, roundf(roundf(y1) + (i + 1) * h2) - yb), Color(DEEP, SINK + 0.05 * i))


## 札の地（窓は塗らない）。
func _ground(a, r: Rect2, win: Rect2) -> void:
	L.stair(a, r.grow(-2.0), 4.0, 2, Color8(0x10, 0x0e, 0x0c) if rar(a) != "R" else Color8(0x08, 0x19, 0x1c), win)


func _texture_ground(a, k: String, r: Rect2) -> void:
	var t := stuff(k)
	if t != null:
		var h := minf(GROUND_H, floorf(r.size.y / 2.0))
		a.draw_texture_rect_region(t, Rect2(r.position, Vector2(r.size.x, h * 2.0)), Rect2(8, P_GROUND, r.size.x / 2.0, h))


## 枠：上下の梁 → 左右の柱 → 絵の下の1段（ys＝その真ん中の高さ）。
func _ring(a, k: String, r: Rect2, px: float, ys: Array) -> void:
	var t := stuff(k)
	if t == null:
		L.stair_frame(a, r, px * 4.0, 1, hue(a))
		return
	var o := P_OUT * px
	_run(a, t, r.position.x + px, r.end.x - px, r.position.y - o, P_TOP, P_T, px)
	if px > 1.0:      # 閉じた手札は、名前の板が下の梁を兼ねる
		_run(a, t, r.position.x + px, r.end.x - px, r.end.y + o - P_T * px, P_BOT, P_T, px)
	# 柱：上は素材の上から、下は素材の下から。つなぎ目は、絵の下の1段が隠す
	var over := 4.0 if k != "R" else 2.0      # 上へ突き出る折れ口
	var y0 := r.position.y - over * px
	var y1 := r.end.y + (2.0 * px if px > 1.0 else 0.0)
	var cut := float(ys[0]) if not ys.is_empty() else r.get_center().y
	cut = y0 + roundf((cut - y0) / px) * px
	for i in 2:
		var x := r.position.x - o if i == 0 else r.end.x + o - P_T * px
		var u := P_W + 2.0 + i * (P_T + 2.0)
		a.draw_texture_rect_region(t, Rect2(x, y0, P_T * px, cut - y0), Rect2(u, 0, P_T, (cut - y0) / px))
		a.draw_texture_rect_region(t, Rect2(x, cut, P_T * px, y1 - cut), Rect2(u, P_H - (y1 - cut) / px, P_T, (y1 - cut) / px))
	var hang := (2.0 if k != "C" else 0.0) * px      # 銅の帯は、柱の外へ巻いて出る
	var bh := _band(k, px)
	for y in ys:
		var ry := roundf(float(y) - bh * 0.5 * px)
		_run(a, t, r.position.x - hang, r.end.x + hang, ry, P_BAND if bh == BAND_H else P_WIDE, bh, px)
		_caps(a, r.position.x - hang, r.end.x + hang, ry, bh * px, px)


## 名前の板（柱の上に渡す）。
func _name_plate(a, k: String, r: Rect2, px: float) -> void:
	var t := stuff(k)
	if t == null:
		a.draw_rect(r, hue(a).darkened(0.6) if k == "R" else hue(a))
		return
	var h := roundf(r.size.y / px)
	_run(a, t, r.position.x, r.end.x, r.position.y, P_PLATE, h - 2.0, px)
	_run(a, t, r.position.x, r.end.x, r.position.y + (h - 2.0) * px, P_PLATE + PLATE_H - 2.0, 2.0, px)
	_caps(a, r.position.x, r.end.x, r.position.y, h * px, px)


## 横の部品を x0 から x1 まで、素材の左から切って貼る。
func _run(a, t: Texture2D, x0: float, x1: float, y: float, v: float, h: float, px: float) -> void:
	a.draw_texture_rect_region(t, Rect2(x0, y, x1 - x0, h * px), Rect2(0, v, (x1 - x0) / px, h))


## 板の切り口：左右に 1 ドットの濃い線。
func _caps(a, x0: float, x1: float, y: float, h: float, px: float) -> void:
	a.draw_rect(Rect2(x0, y, px, h), L.INK2)
	a.draw_rect(Rect2(x1 - px, y, px, h), L.INK2)


## 希少度の印。c＝まんなか、u＝1ドット。#＝塩の白（★は明るい銅）、*＝燐光。まわりに紺の縁。
func _seal(a, k: String, c: Vector2, u: float) -> void:
	var m: Array = MARKS[k]
	var o := (c - Vector2(String(m[0]).length(), m.size()) * u * 0.5).round()
	var w := String(m[0]).length()
	if k == "C" or k == "U":      # 波は細いので、白い木の上でも沈まないよう、紺の小さな板に載せる
		L.stair(a, Rect2(o, Vector2(w, m.size()) * u).grow(u * 2.0), u, 1, L.INK2)
	for y in m.size():
		for x in w:
			if m[y][x] != ".":
				a.draw_rect(Rect2(o + Vector2(x - 1, y - 1) * u, Vector2(u, u) * 3.0), L.INK2)
	if k == "R":      # 丸窓の中：遠い水面の光
		a.draw_rect(Rect2(o + Vector2(2, 2) * u, Vector2(u, u) * 5.0), Color8(0x15, 0x40, 0x3b))
		a.draw_rect(Rect2(o + Vector2(3, 3) * u, Vector2(u * 2.0, u)), GLOW)
	for y in m.size():
		for x in w:
			var ch: String = m[y][x]
			if ch != ".":
				var col := GLOW if ch == "*" else (Color8(0x93, 0xd6, 0xbb) if k == "R" else SALT)
				if k == "M" and x + y > 11:
					col = GLOW.darkened(0.22)
				elif k == "R" and x + y > 10:
					col = Color8(0x5c, 0xb2, 0x9b)
				a.draw_rect(Rect2(o + Vector2(x, y) * u, Vector2(u, u)), col)


# ================================================================ 場の駒（外の細い線は、今までどおり味方＝水色・敵＝赤）
func unit(a, r: Rect2, cp: float) -> void:
	var k := rar(a)
	var h: float = L._unit_name_h(a) + cp
	var bar := Rect2(r.position.x + cp, r.position.y + cp, r.size.x - cp * 2.0, h)
	var t := stuff(k)
	if k == "M":
		for i in 6:
			var y := roundf(bar.position.y + i * (h + 6.0) / 6.0)
			a.draw_rect(Rect2(bar.position.x, y, bar.size.x, roundf(bar.position.y + (i + 1) * (h + 6.0) / 6.0) - y), Color(DEEP, [0.86, 0.84, 0.8, 0.7, 0.46, 0.2][i]))
		_inner(a, r, cp, GLOW.lerp(DEEP, 0.72))
	else:
		_inner(a, r, cp, {"C": Color8(0xed, 0xea, 0xe1), "U": Color8(0x51, 0x36, 0x24), "R": Color8(0xe0, 0xdc, 0xce)}[k])
		_name_plate(a, k, bar, 1.0)
		if t != null and k != "C":      # ◆★：名前の板の下に、銅の帯
			_run(a, t, bar.position.x, bar.end.x, bar.end.y - 1.0, P_WIDE if k == "U" else P_BAND, _band(k, 1.0), 1.0)
	var w := String(MARKS[k][0]).length() * 2.0
	L.tl(a, L.f_head, Vector2(r.position.x + cp * 3.0, roundf(bar.get_center().y) - 1.0), L.clip16(L.name_of(a), r.size.x - cp * 6.0 - w - 8.0), 16, _name_ink(k))
	_seal(a, k, Vector2(r.end.x - cp * 2.0 - w * 0.5 - 4.0, roundf(bar.get_center().y)), 2.0)


## 折り返しで、数字と数え方（1枚・2体・2倍）や「2ダメージ」を割らず、行の終わりに次の文の頭（1枚／引く。）だけを残さない。
## 切れ目の語を、頭から次の行へ送る。次の行のほうが長くなるなら、そのまま。
func _keep_words(rs: Array) -> void:
	super(rs)
	for i in range(1, rs.size()):
		if String(rs[i].s) == "" or rs[i].p != rs[i - 1].p:
			continue
		var prev := String(rs[i - 1].s)
		var tail := String(rs[i].s)
		var n := 0
		if _cls(tail[0]) == 2:
			n = _run_back(prev, 0, 2)
		if n > 0 or "枚体倍回ダ".contains(tail[0]):
			n = _run_back(prev, n, 4)
		var dot := prev.rfind("。")
		if dot >= 0 and dot < prev.length() - 1 and prev.length() - 1 - dot <= 3:
			n = maxi(n, prev.length() - 1 - dot)
		if n == 0 or n > 6 or prev.length() - n < tail.length() + n - 1:
			continue
		rs[i].s = prev.right(n) + tail
		rs[i].from = int(rs[i].from) - n
		rs[i - 1].s = prev.left(prev.length() - n)


## 行の終わりから n 字めより前に、同じ種類の字が続くところまで数える。
func _run_back(s: String, n: int, cls: int) -> int:
	while n < s.length() and _cls(s[s.length() - 1 - n]) == cls:
		n += 1
	return n
