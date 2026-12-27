extends "res://src/tag/frames/kado.gd"
## 契り（血盟の箱だけ）：希少度を、枠の材質と絵の出方で一目で分ける。字と数字の置き場所は「かど」と同じ。
##   ● 黒い鉄　　　　　　　絵は窓の中に収まる
##   ◆ 黒い鉄＋赤い溝　　　下の縁から血が一滴
##   ★ 骨と古い金　　　　　絵は窓の中に収まる（LAB「★の主役が枠の上へ出る」で、前の突き抜ける形）
##   ☀ 枠なし　　　　　　　絵が札の全面に広がる
## 枠の素材は chigiri/<希少度>.png（tools/ketsumei_frames.py が、生成した絵を 1 ドット＝札の 2px にそろえて作る）。

const DIR := "res://src/tag/frames/chigiri/"
const RED := Color(0.78, 0.07, 0.09)
const RED_D := Color(0.36, 0.02, 0.05)
const IRON := Color(0.055, 0.05, 0.06)
const PAPER := Color(0.9, 0.86, 0.78)
static var _tex := {}


func title() -> String:
	return "契り"


static func tex(k: String) -> Texture2D:
	if not _tex.has(k):
		var p := DIR + k + ".png"
		if ResourceLoader.exists(p):
			_tex[k] = load(p)
		elif FileAccess.file_exists(p):      # まだ取りこんでいない作業フォルダ
			_tex[k] = ImageTexture.create_from_image(Image.load_from_file(p))
		else:
			_tex[k] = null
	return _tex[k]


func rar(a) -> String:
	return TagCards.rarity(String(a.card.get("id", "")))


func hue(a) -> Color:
	return {"C": Color(0.45, 0.45, 0.47), "U": Color(0.66, 0.14, 0.15), "R": Color(0.86, 0.75, 0.52), "M": RED}[rar(a)]


## 枠の太さ（札の px）。
func edge(kind: String) -> float:
	return 16.0 if kind == "open" else 8.0


func _g(a, kind: String) -> Dictionary:
	var g := super(a, kind)
	var s: Vector2 = a.size()
	var e := edge(kind) - float(L._cp(a)) * 2.0
	for k in ["bar", "win", "body"]:
		var q: Rect2 = g[k]
		if q.size.y > 0.0:
			g[k] = Rect2(q.position.x + e, q.position.y, q.size.x - e * 2.0, q.size.y)
	var w: Rect2 = g.win
	g.win = Rect2(w.position.x, w.position.y + e, w.size.x, w.size.y - e)
	if kind == "open":
		var b: Rect2 = g.body
		g.body = Rect2(b.position.x, b.position.y, b.size.x, b.size.y - e)
	else:
		var n: Rect2 = g.bar
		g.bar = Rect2(n.position.x, n.position.y - e, n.size.x, n.size.y)
		g.win.size.y -= e
		if kind == "mid":
			g.body.position.y -= e
	if rar(a) == "M":
		g["art"] = Rect2(-s * 0.5, s)
	return g


func window(a, kind: String) -> Rect2:
	var g := _g(a, kind)
	return g.get("art", g.win)


## ★：主役が窓の上へ出る形。
func pop(a, _kind: String) -> bool:
	return rar(a) == "R" and bool(Lab.val("card_pop", false))


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var k := rar(a)
	var g := _g(a, kind)
	var win: Rect2 = g.win
	var bar: Rect2 = g.bar
	var body: Rect2 = g.body
	var big := kind == "open"
	var mid := kind == "mid"
	var more: bool = big or (mid and tel())
	var wide: bool = r.size.x >= 330.0
	var unit := is_unit(a)
	var e := edge(kind)
	var full := k == "M"
	var vr := vis_r(a, kind, r, cp)
	# 地。☀は絵が全面なので、字の下だけを、下へ向かって暗くする
	if full:
		var top := bar.position.y - (34.0 if big else 20.0)
		var n := 9
		var hh := (r.end.y - top) / float(n)
		for i in n:
			a.draw_rect(Rect2(r.position.x, roundf(top + i * hh), r.size.x, roundf(top + (i + 1) * hh) - roundf(top + i * hh)), Color(0.05, 0.005, 0.01, [0.22, 0.42, 0.6, 0.72, 0.78, 0.8, 0.82, 0.84, 0.86][i]))
		L._art(a, g.art, 0.18)
	else:
		_ground(a, r, win)
		L._art(a, win, 0.18)
		_ring(a, k, r, 2.0 if big else 1.0, [bar.position.y, bar.end.y] if big else [bar.position.y])
	if full:      # 細い赤い線だけ：ここが札の終わり
		L.stair_frame(a, r, maxf(2.0, cp - 1.0), 1, RED_D)
	# 数字の板
	var ps := Vector2(46, 44) if wide else (Vector2(40, 38) if more else Vector2(34, 33))
	var dc := 4.0 if more else 3.0
	var by: float = bar.end.y + 1.0 if big else bar.position.y - 1.0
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
	var f: Font = L.f_head
	if mid:
		if not full and body.size.y > 0.0:      # 名前と文の境目
			a.draw_rect(Rect2(bar.position.x + 6.0, bar.end.y - 1.0, bar.size.x - 12.0, 1.0), Color(hue(a), 0.55))
		_name_mid(a, bar, PAPER)
		_text_mid(a, body)
	elif big:
		L.tc_bold(a, f, Vector2((nx + xr) * 0.5, bar.get_center().y), L.clip_n(L.name_of(a), size, xr - nx), size, PAPER)
	elif not unit:
		L.tl(a, f, Vector2(nx, bar.get_center().y), L.clip_n(L.name_of(a), size, xr - nx), size, PAPER)
	else:      # 閉じた手札の駒：名前は数字の上の1行
		L.tl(a, f, Vector2(nx, bar.get_center().y), L.clip_n(L.name_of(a), size, xr - nx), size, PAPER)
	if unit:
		var sv: Dictionary = L.stats_of(a)
		_plate(a, pl, "atk", cp, dc - (1.0 if int(sv.atk) >= 10 else 0.0))
		_plate(a, pr, "hp", cp, dc - (1.0 if int(sv.hp) >= 10 else 0.0))
	if not big:
		if k != "C":
			_seal(a, k, Vector2(0, r.end.y - 3.0), 2.0)
		if unit:
			marks(a, pl.end.x + cp * 2.0, by - 13.0, 24.0, cp, pr.position.x - cp)
		_live_tab(a, win, vr, cp)
	else:
		# 輪は大きいので、2行の札の文に掛からない所まで下げて、下の縁にぶら下げる
		_seal(a, k, Vector2(0, r.end.y - e * 0.5 + (11.0 if k == "R" or full else 0.0)), cp)
	# 左上：コストと、その下に払う血
	var cs := Vector2(50, 50) if wide else (Vector2(44, 44) if more else Vector2(32, 32))
	_plate(a, Rect2(r.position, cs), "cost", cp, (4.0 if more else 3.0) - (1.0 if int(a.card.get("cost", 0)) >= 10 else 0.0), idle(a, kind))
	_blood(a, Vector2(r.position.x + cs.x * 0.5, r.position.y + cs.y + cp), cp, 3.0 if more else 2.0, 4.0 if more else 3.0)


## 札の地（窓は塗らない）。四隅は、枠の角の欠けに合わせて落とす。
func _ground(a, r: Rect2, win: Rect2) -> void:
	L.stair(a, r.grow(-1.0), 4.0, 3 if r.size.x > 250.0 else 2, IRON, win)


## 枠：四隅と下の留め具はそのまま、辺だけ伸ばして貼る。ys＝横に渡す棒の真ん中の高さ。素材の1ドット＝札の px。
func _ring(a, k: String, r: Rect2, px: float, ys: Array) -> void:
	var t := tex(k)
	if t == null:
		L.stair_frame(a, r, px * 4.0, 1, hue(a))
		return
	var h := t.get_size().y
	var tint: Color = L.iron_tint(k)
	var side := h - PADT - TOP - BOT - PADB - RAIL
	_strip(a, t, r, px, r.position.y - PADT * px, 0.0, PADT + TOP, tint)
	var y0 := r.position.y + TOP * px
	var y1 := r.end.y - BOT * px
	for sx in 2:      # 横の辺
		var ux: float = 0.0 if sx == 0 else MX + W - SIDE
		var x: float = r.position.x - MX * px if sx == 0 else r.end.x - SIDE * px
		a.draw_texture_rect_region(t, Rect2(x, y0, (MX + SIDE) * px, y1 - y0), Rect2(ux, PADT + TOP, MX + SIDE, side), tint)
	_strip(a, t, r, px, y1, PADT + TOP + side, BOT + PADB, tint)
	for y in ys:
		_strip(a, t, r, px, roundf(float(y) - RAIL * 0.5 * px), h - RAIL, RAIL, tint)


## 横1段：両はし C ドットと まんなか MID ドットは伸ばさない。
func _strip(a, t: Texture2D, r: Rect2, px: float, y: float, v: float, vh: float, tint: Color) -> void:
	var xs := [r.position.x - MX * px, r.position.x + C * px, -MID * px * 0.5, MID * px * 0.5, r.end.x - C * px, r.end.x + MX * px]
	var us := [0.0, MX + C, MX + (W - MID) * 0.5, MX + (W + MID) * 0.5, MX + W - C, MX * 2.0 + W]
	for i in 5:
		a.draw_texture_rect_region(t, Rect2(xs[i], y, xs[i + 1] - xs[i], vh * px), Rect2(us[i], v, us[i + 1] - us[i], vh), tint)


# 素材の寸法（ドット）。tools/ketsumei_frames.gd と同じ
const W := 170.0
const MX := 2.0
const PADT := 12.0
const TOP := 30.0
const BOT := 22.0
const PADB := 2.0
const RAIL := 17.0
const C := 24.0          # 伸ばさない角の幅
const MID := 34.0        # 伸ばさない、下の留め具の幅
const SIDE := 12.0       # 横の辺として写す幅


## 希少度の印：● 鋲／◆ 一滴／★ 半輪／☀ 満輪。下の縁のまんなか。
func _seal(a, k: String, c: Vector2, cp: float) -> void:
	c = c.round()
	match k:
		"C":
			pass
		"U":
			_drop(a, c + Vector2(0, cp * 1.5), cp, RED)
		"R":
			_arc(a, c, maxf(1.0, cp * 0.75), true)
		"M":
			_arc(a, c, maxf(1.0, cp * 0.75), false)


## ドットの一滴（u＝1ドット）。上がとがった 5×7。
func _drop(a, c: Vector2, u: float, col: Color, rim: bool = true) -> void:
	var rows := [1, 1, 3, 3, 5, 5, 3]
	var y0 := c.y - u * 3.5
	if rim:
		for i in rows.size():
			var w: float = (float(rows[i]) + 2.0) * u
			a.draw_rect(Rect2(c.x - w * 0.5, y0 + (i - (1 if i == 0 else 0)) * u, w, u * (2.0 if i == 0 or i == rows.size() - 1 else 1.0)), L.INK2)
	for i in rows.size():
		var w: float = float(rows[i]) * u
		a.draw_rect(Rect2(c.x - w * 0.5, y0 + i * u, w, u), col if i < 5 else col.darkened(0.3))
	a.draw_rect(Rect2(c.x - u * 1.5, y0 + 4.0 * u, u, u), col.lightened(0.55))


## 赤い輪（half＝上半分だけ）。11×11 のドット。
func _arc(a, c: Vector2, u: float, half: bool) -> void:
	for y in 11:
		for x in 11:
			var d := Vector2(x - 5, y - 5).length()
			if d > 3.6 and d < 5.5 and not (half and y > 5):
				var q := Vector2(c.x + (x - 5.5) * u, c.y + (y - 5.5) * u)
				a.draw_rect(Rect2(q - Vector2(u, u) * 0.5, Vector2(u, u) * 2.0), L.INK2)
	for y in 11:
		for x in 11:
			var d := Vector2(x - 5, y - 5).length()
			if d > 3.6 and d < 5.5 and not (half and y > 5):
				a.draw_rect(Rect2(c.x + (x - 5.5) * u, c.y + (y - 5.5) * u, u, u), Color(1.0, 0.16, 0.12))


## 血を払う札：コストの板の下に、払う数を書いた大きな赤いしずく。
## LAB「血を払う数」で、前の形（払う数だけの小さなしずく。6 以上は2列）に戻せる。
func _blood(a, top: Vector2, cp: float, u: float, dc: float) -> void:
	var n: int = TagCards.blood_cost(String(a.card.get("id", ""))) if TagCards.flag("blood_rules") else 0
	if n <= 0:
		return
	if String(Lab.val("card_blood", "num")) == "num":
		L.blood_drop(a, Vector2(top.x, top.y + dc + 1.0), n, dc)
		return
	var step := u * 9.0
	var rows := n if n <= 5 else ceili(n / 2.0)
	for i in n:
		_drop(a, Vector2(top.x + u * 8.0 * (i / rows), top.y + step * (i % rows + 0.5)).round(), u, RED)


## いま出したら起きる効果（閉じた手札の右上に緑で）。
func _live_tab(a, win: Rect2, vr: float, cp: float) -> void:
	if not a.has_meta("trigs"):
		return
	for q in a.get_meta("trigs"):
		if bool(q[1]):
			var lb := String(TagCards.trig_tab(String(q[0])))
			var lw: float = U.tsize(L.f_head, lb, 16).x + cp * 2.0
			var lr := Rect2(vr - cp * 3.0 - lw, win.position.y + cp, lw, 22.0)
			L.stair(a, lr.grow(cp), cp, 1, L.INK2)
			L.stair(a, lr, cp, 1, L.C_ACT)
			L.tc(a, L.f_head, lr.get_center(), lb, 16, L.INK2)
			return


# ================================================================ 場の駒（外の細い線は、今までどおり味方＝水色・敵＝赤）
## 名前の帯の材質と、線の内側の縁で希少度を見せる。★は主役が帯の上へ出る。☀は絵が駒の全面。
func unit_window(a, w: Dictionary) -> Dictionary:
	var k := rar(a)
	if k == "M":
		var cp: float = L._cp(a)
		var s: Vector2 = a.size()
		w["rect"] = Rect2(-s * 0.5, s).grow(-cp * 2.0)
	elif pop(a, "unit"):
		w["pop"] = true
	return w


func unit(a, r: Rect2, cp: float) -> void:
	var k := rar(a)
	var bar := Rect2(r.position.x + cp, r.position.y + cp, r.size.x - cp * 2.0, L._unit_name_h(a) + cp)
	var ink := PAPER
	match k:
		"C":
			a.draw_rect(bar, Color(0.17, 0.17, 0.185))
			a.draw_rect(Rect2(bar.position, Vector2(bar.size.x, cp)), Color(0.33, 0.33, 0.35))
			a.draw_rect(Rect2(bar.position.x, bar.end.y - cp, bar.size.x, cp), Color(0.06, 0.06, 0.07))
			ink = Color(0.86, 0.86, 0.86)
		"U":
			a.draw_rect(bar, Color(0.13, 0.075, 0.085))
			a.draw_rect(Rect2(bar.position.x, bar.end.y - cp, bar.size.x, cp), RED)
			_inner(a, r, cp, Color(0.62, 0.05, 0.08))
		"R":
			a.draw_rect(bar, Color(0.80, 0.66, 0.42))
			a.draw_rect(Rect2(bar.position, Vector2(bar.size.x, cp)), Color(0.98, 0.91, 0.72))
			a.draw_rect(Rect2(bar.position.x, bar.end.y - cp, bar.size.x, cp), Color(0.42, 0.28, 0.12))
			_inner(a, r, cp, Color(0.86, 0.72, 0.46))
			ink = Color(0.10, 0.05, 0.03)
		"M":
			for i in 4:
				a.draw_rect(Rect2(bar.position.x, bar.position.y + i * bar.size.y / 4.0, bar.size.x, bar.size.y / 4.0), Color(0.05, 0.005, 0.01, [0.86, 0.78, 0.66, 0.46][i]))
			_inner(a, r, cp, RED_D)
	var mw := 0.0 if k == "C" else 24.0
	L.tl(a, L.f_head, Vector2(r.position.x + cp * 3.0, roundf(bar.get_center().y) - 1.0), L.clip16(L.name_of(a), r.size.x - cp * 6.0 - mw), 16, ink)
	var c := Vector2(r.end.x - cp * 3.0 - 8.0, roundf(bar.get_center().y))
	match k:
		"U":
			_drop(a, c, 2.0, RED)
		"R":
			_arc(a, c + Vector2(0, 4), 1.5, true)
		"M":
			_arc(a, c, 1.5, false)


## 外の線のすぐ内側に、材質の線を1本。
func _inner(a, r: Rect2, cp: float, col: Color) -> void:
	L.stair_frame(a, r.grow(-cp), cp, 0, col)
