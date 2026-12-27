extends RefCounted
## 描く道具（どの見た目も使う）。形・文字・折り返し。

const NO_HEAD := "、。，．・：；！？）」』】〉》ー…っゃゅょァィゥェォッャュョ％%)]}!?,."
const NO_TAIL := "（「『【〈《([{"
const KEEP := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-/.%"

static var _wrap_cache: Dictionary = {}
static var _pixel_fonts: Dictionary = {}
static var _dots: Array = []      # ドットの字形（縁の立て方をまとめて替える）
static var _soft := false


## ドットの字形を、にじませずに使う版（縁の中間色なし・字の位置は画素にそろう）。
## 大きさは 16 の倍数（16・32・48…）で使う。半端な大きさは線の太さがばらつく。
static func pixel_font(path: String = "res://fonts/DotGothic16-Regular.ttf") -> FontFile:
	if not _pixel_fonts.has(path):
		var f: FontFile = (load(path) as FontFile).duplicate()
		f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		f.hinting = TextServer.HINTING_NONE
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		_pixel_fonts[path] = f
		keep_dot(f)
	return _pixel_fonts[path]


## ドットの字形を覚えておく（soft で、まとめて替える）。
static func keep_dot(f: FontFile) -> void:
	_dots.append(f)
	if _soft:
		_soften(f, true)


## 縮めて写す画面（1080 より低い窓・スマホ）では、縁を立てたままだと細い線が欠けて「横線の無い字」になる：字だけ、なめらかにする。
static func soft(on: bool) -> void:
	if on == _soft:
		return
	_soft = on
	for f in _dots:
		_soften(f, on)


static func _soften(f: FontFile, on: bool) -> void:
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY if on else TextServer.FONT_ANTIALIASING_NONE
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO if on else TextServer.SUBPIXEL_POSITIONING_DISABLED


## 持っている字形と折り返しの控えを手放す（終わるとき）。
static func clear_static() -> void:
	_pixel_fonts.clear()
	_dots.clear()
	_wrap_cache.clear()


# ---------------------------------------------------------------- 形
## 角の丸い四角（多角形）。
static func rrect(r: Rect2, rad: float, seg: int = 4) -> PackedVector2Array:
	var pts := PackedVector2Array()
	rad = minf(rad, minf(r.size.x, r.size.y) * 0.5)
	if rad <= 0.5:
		return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var cs := [Vector2(r.end.x - rad, r.position.y + rad), Vector2(r.end.x - rad, r.end.y - rad),
		Vector2(r.position.x + rad, r.end.y - rad), Vector2(r.position.x + rad, r.position.y + rad)]
	for q in 4:
		var a0 := -PI * 0.5 + q * PI * 0.5
		for i in seg + 1:
			var a := a0 + PI * 0.5 * float(i) / seg
			pts.append((cs[q] as Vector2) + Vector2(cos(a), sin(a)) * rad)
	return pts


## 角を落とした四角。
static func chamfer(r: Rect2, c: float) -> PackedVector2Array:
	c = minf(c, minf(r.size.x, r.size.y) * 0.5)
	return PackedVector2Array([Vector2(r.position.x + c, r.position.y), Vector2(r.end.x - c, r.position.y),
		Vector2(r.end.x, r.position.y + c), Vector2(r.end.x, r.end.y - c), Vector2(r.end.x - c, r.end.y),
		Vector2(r.position.x + c, r.end.y), Vector2(r.position.x, r.end.y - c), Vector2(r.position.x, r.position.y + c)])


## 平行四辺形（上辺が sk だけ右へずれる）。
static func slant(r: Rect2, sk: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(r.position.x + sk, r.position.y), Vector2(r.end.x + sk, r.position.y),
		Vector2(r.end.x - sk, r.end.y), Vector2(r.position.x - sk, r.end.y)])


static func ngon(c: Vector2, rad: float, n: int, rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := rot + TAU * float(i) / n
		pts.append(c + Vector2(cos(a), sin(a)) * rad)
	return pts


## 星・ギザギザ（外 r0・内 r1 を交互に）。
static func burst(c: Vector2, r0: float, r1: float, n: int, rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n * 2:
		var a := rot + PI * float(i) / n
		pts.append(c + Vector2(cos(a), sin(a)) * (r0 if i % 2 == 0 else r1))
	return pts


## 窓の空いた枠を塗る（外は角丸の r、中の hole を塗らない）。窓の中には、うしろの絵（Ink の札）が見える。
static func frame_fill(ci: CanvasItem, r: Rect2, rad: float, hole: Rect2, col: Color) -> void:
	hole = hole.intersection(r)
	if hole.size.x <= 0.0 or hole.size.y <= 0.0:
		fill(ci, rrect(r, rad), col)
		return
	rad = minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var seg := 4
	var full := rrect(r, rad, seg)
	if full.size() != (seg + 1) * 4:
		# 角が丸くない：帯4本
		ci.draw_rect(Rect2(r.position.x, r.position.y, r.size.x, hole.position.y - r.position.y), col)
		ci.draw_rect(Rect2(r.position.x, hole.end.y, r.size.x, r.end.y - hole.end.y), col)
	else:
		var n := seg + 1
		# rrect の点は 右上の弧 → 右下の弧 → 左下の弧 → 左上の弧 の順
		var top := PackedVector2Array()
		for i in range(3 * n, 4 * n):
			_push_clamped(top, full[i], -INF, hole.position.y)
		for i in range(0, n):
			_push_clamped(top, full[i], -INF, hole.position.y)
		if hole.position.y > r.position.y + rad:
			top.append(Vector2(r.end.x, hole.position.y))
			top.append(Vector2(r.position.x, hole.position.y))
		fill(ci, top, col)
		var bot := PackedVector2Array()
		for i in range(n, 3 * n):
			_push_clamped(bot, full[i], hole.end.y, INF)
		if hole.end.y < r.end.y - rad:
			bot.append(Vector2(r.position.x, hole.end.y))
			bot.append(Vector2(r.end.x, hole.end.y))
		fill(ci, bot, col)
	if hole.position.x > r.position.x:
		ci.draw_rect(Rect2(r.position.x, hole.position.y, hole.position.x - r.position.x, hole.size.y), col)
	if hole.end.x < r.end.x:
		ci.draw_rect(Rect2(hole.end.x, hole.position.y, r.end.x - hole.end.x, hole.size.y), col)


static func _push_clamped(pts: PackedVector2Array, p: Vector2, y_min: float, y_max: float) -> void:
	var q := Vector2(p.x, clampf(p.y, y_min, y_max))
	if pts.size() == 0 or pts[pts.size() - 1].distance_to(q) > 0.05:
		pts.append(q)


static func closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out


static func moved(pts: PackedVector2Array, off: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = pts[i] + off
	return out


static func fill(ci: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 3 or col.a <= 0.0:
		return
	if pts.size() <= 4:
		# 粒が消えぎわに点のように小さくなると、三角形に割れずに描画エラーになる。見えない大きさ（面積ほぼ0）は描かない
		var ar := absf((pts[1] - pts[0]).cross(pts[2] - pts[0]))
		if pts.size() == 4:
			ar += absf((pts[2] - pts[0]).cross(pts[3] - pts[0]))
		if ar < 0.02:
			return
	ci.draw_colored_polygon(pts, col)


static func stroke(ci: CanvasItem, pts: PackedVector2Array, col: Color, w: float) -> void:
	if pts.size() >= 2 and col.a > 0.0 and w > 0.0:
		ci.draw_polyline(closed(pts), col, w, true)


## 塗り＋縁（縁はなめらか）。
static func shape(ci: CanvasItem, pts: PackedVector2Array, col: Color, line: Color = Color(0, 0, 0, 0), w: float = 0.0) -> void:
	fill(ci, pts, col)
	if w > 0.0:
		stroke(ci, pts, line, w)


static func disc(ci: CanvasItem, c: Vector2, r: float, col: Color, line: Color = Color(0, 0, 0, 0), w: float = 0.0) -> void:
	ci.draw_circle(c, r, col)
	if w > 0.0 and line.a > 0.0:
		ci.draw_arc(c, r, 0.0, TAU, 40, line, w, true)
	elif col.a > 0.0:
		ci.draw_arc(c, r, 0.0, TAU, 40, col, 1.0, true)


# ---------------------------------------------------------------- 文字
## スマホ（src/tag/phone.gd）：板や画面を描く間だけ up＝真にすると、16 の字が 22 になる（測る・折り返す・書くが、そろって変わる）。
## os_base・os_k：字の細かさ（画面1単位の画素の数 × 拡大の倍率）。0 なら、描く先に任せる（PC は今までどおり）。
const UP_FS := 22
static var up := false
static var os_base := 0.0
static var os_k := 1.0


static func fz(size: int) -> int:
	return UP_FS if up and size == 16 else size


## 字の細かさ。札は拡大して見せるので、札に付けた印（meta "os"）を先に見る。
static func osv(ci: CanvasItem) -> float:
	if os_base <= 0.0:
		return 0.0
	if ci.has_meta("os"):
		return float(ci.get_meta("os"))
	return os_base * os_k if os_k != 1.0 else 0.0


static func tsize(font: Font, s: String, size: int) -> Vector2:
	size = fz(size)
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size)


## 中心ぞろえ（縦も中心）。ol_w > 0 で縁取り。
static func text_c(ci: CanvasItem, font: Font, c: Vector2, s: String, size: int, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	if s == "" or size <= 0:
		return
	size = fz(size)
	var w := tsize(font, s, size).x
	var base := c + Vector2(-w * 0.5, (font.get_ascent(size) - font.get_descent(size)) * 0.5)
	if ol_w > 0:
		ci.draw_string_outline(font, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, ol_w, ol_col)
	ci.draw_string(font, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col, 3, 0, 0, osv(ci))


## 左ぞろえ（p.y は文字の縦の中心）。
static func text_l(ci: CanvasItem, font: Font, p: Vector2, s: String, size: int, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	if s == "" or size <= 0:
		return
	size = fz(size)
	var base := p + Vector2(0, (font.get_ascent(size) - font.get_descent(size)) * 0.5)
	if ol_w > 0:
		ci.draw_string_outline(font, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, ol_w, ol_col)
	ci.draw_string(font, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col, 3, 0, 0, osv(ci))


## 右ぞろえ（p.x が右端、p.y は縦の中心）。
static func text_r(ci: CanvasItem, font: Font, p: Vector2, s: String, size: int, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	text_l(ci, font, p - Vector2(tsize(font, s, size).x, 0), s, size, col, ol_w, ol_col)


## 幅に収まる大きさ（size から min_size まで縮める）。
static func fit_size(font: Font, s: String, size: int, width: float, min_size: int = 8) -> int:
	var sz := size
	while sz > min_size and tsize(font, s, sz).x > width:
		sz -= 1
	return sz


## 幅に収めて中心に書く。
static func text_fit(ci: CanvasItem, font: Font, c: Vector2, s: String, size: int, width: float, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	text_c(ci, font, c, s, fit_size(font, s, size, width), col, ol_w, ol_col)


static func _tokens(s: String) -> PackedStringArray:
	var out := PackedStringArray()
	var run := ""
	for i in s.length():
		var ch := s.substr(i, 1)
		if KEEP.contains(ch):
			run += ch
		else:
			if run != "":
				out.append(run)
				run = ""
			out.append(ch)
	if run != "":
		out.append(run)
	return out


static func _wrap_once(font: Font, size: int, s: String, width: float) -> PackedStringArray:
	var lines := PackedStringArray()
	for para in s.split("\n"):
		var cur := ""
		for tok in _tokens(para):
			if cur == "":
				cur = tok
				continue
			if tsize(font, cur + tok, size).x <= width or NO_HEAD.contains(tok.substr(0, 1)):
				cur += tok
			else:
				var carry := ""
				while cur.length() > 1 and NO_TAIL.contains(cur.substr(cur.length() - 1, 1)):
					carry = cur.substr(cur.length() - 1, 1) + carry
					cur = cur.substr(0, cur.length() - 1)
				lines.append(cur)
				cur = carry + tok
		lines.append(cur)
	return lines


## 日本語の折り返し（行頭・行末の禁則、数字や +1/+1 を割らない、最後の行に1〜2文字だけ残さない）。
static func wrap_text(font: Font, size: int, s: String, width: float) -> PackedStringArray:
	size = fz(size)
	var key := "%d|%d|%d|%s" % [font.get_instance_id(), size, int(width), s]
	if _wrap_cache.has(key):
		return _wrap_cache[key]
	var lines := _wrap_once(font, size, s, width)
	if lines.size() >= 2 and lines[lines.size() - 1].length() <= 2:
		var alt := _wrap_once(font, size, s, width * 0.88)
		if alt.size() == lines.size():
			lines = alt
	if _wrap_cache.size() > 4000:
		_wrap_cache.clear()
	_wrap_cache[key] = lines
	return lines


## 箱の中に折り返して書く。入りきらなければ字を小さくする。戻り値は使った字の大きさ。
static func text_box(ci: CanvasItem, font: Font, r: Rect2, s: String, size: int, col: Color, center: bool = true, min_size: int = 9, gap: float = 1.22) -> int:
	if s == "":
		return size
	var sz := size
	var lines := wrap_text(font, sz, s, r.size.x)
	while sz > min_size and lines.size() * sz * gap > r.size.y:
		sz -= 1
		lines = wrap_text(font, sz, s, r.size.x)
	var lh := sz * gap
	var y := r.position.y + (r.size.y - lines.size() * lh) * 0.5 + lh * 0.5
	for ln in lines:
		if center:
			text_c(ci, font, Vector2(r.position.x + r.size.x * 0.5, y), ln, sz, col)
		else:
			text_l(ci, font, Vector2(r.position.x, y), ln, sz, col)
		y += lh
	return sz


## 絵の切り出し：dst の縦横比に合わせて、src（元の絵の中の使ってよい範囲）の中から切る。fy は縦の寄せ（0 上〜1 下）。
static func crop(src: Rect2, aspect: float, fy: float = 0.3) -> Rect2:
	var sa := src.size.x / src.size.y
	if sa > aspect:
		var w := src.size.y * aspect
		return Rect2(src.position.x + (src.size.x - w) * 0.5, src.position.y, w, src.size.y)
	var h := src.size.x / aspect
	return Rect2(src.position.x, src.position.y + (src.size.y - h) * fy, src.size.x, h)


static func ease_out_back(t: float, s: float = 1.70158) -> float:
	t -= 1.0
	return t * t * ((s + 1.0) * t + s) + 1.0


static func hash01(n: int) -> float:
	var x := (n * 1103515245 + 12345) & 0x7FFFFFFF
	x = (x ^ (x >> 13)) * 1274126177 & 0x7FFFFFFF
	return float(x % 100000) / 100000.0
