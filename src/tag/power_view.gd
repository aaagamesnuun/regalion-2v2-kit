extends RefCounted
## 場の駒の能力を、字でなく形で見せる。
## 形で出す＝守護（駒の後ろに盾）・不屈（金の殻。使うと割れて無くなる）・吸血（上の縁に牙と血）・突撃／奇襲（敵へ向く穂先）・猛毒（攻撃力の札から緑の滴）・
## 連撃（攻撃力の札が2枚重ね）・飛行（両肩の翼）・眠りと準備（絵が沈んで Z）・石（灰色とひび）。ほかの言葉と、残っている効果（倒れたとき など）は絵の小札。
## LAB「場の能力の見せ方」で、今までの字の小札に戻せる。位置はどれも札の中心から、cp＝1ドットの大きさ。

const IDS := ["shape", "text"]
const NAMES := ["形と絵", "漢字1字（今まで）"]
const DEF := "shape"
const SHAPES := ["guard", "tough", "drain", "charge", "rush", "poison", "twin", "fly", "_sleep", "_sick", "_stone"]

const K := Color("0b0809")
const STEEL := Color("d6d2cc")
const STEEL2 := Color("8f8a88")
const STEEL3 := Color("55504f")
const GOLD := Color("ffd55e")
const GOLD2 := Color("c4801f")
const TOOTH := Color("f5ebd3")
const TOOTH2 := Color("bda67c")
const BLOOD := Color("e3202b")
const BLOOD2 := Color("7a0b12")
const AMBER := Color("f5b942")
const AMBER2 := Color("a8691a")
const VENOM := Color("8df05a")
const VENOM2 := Color("2f7d2a")
const FROST := Color("a9d8f2")

## 説明の欄での絵の色（場の形と同じ色）
const TINT := {"guard": STEEL, "tough": GOLD, "drain": Color("ff5a5a"), "charge": AMBER, "rush": AMBER, "poison": VENOM, "twin": AMBER, "fly": TOOTH, "_sleep": FROST, "!blood": Color("e8353b"), "!rise": Color("7fe0c4")}

## 絵の印（11×11）。# のところを塗る。
const ICON := {
	"guard": ["###.###.###", "###########", "##.......##", "##.......##", "##.......##", "##.......##", ".##.....##.", ".##.....##.", "..##...##..", "...#####...", ".....#....."],
	"tough": [".....#.....", "....###....", "...##.##...", "..##...##..", ".##..#..##.", "##..###..##", ".##..#..##.", "..##...##..", "...##.##...", "....###....", ".....#....."],
	"drain": ["###########", "###########", "###.###.###", "##...#...##", "##.......##", "##.......##", ".#.......#.", ".#.......#.", "...........", ".#.......#.", "###.....###"],
	"charge": [".....#.....", "....###....", "...#####...", "..###.###..", ".###...###.", "###..#..###", "....###....", "...#####...", "..###.###..", ".###...###.", "###.....###"],
	"rush": [".....#.....", "....###....", "...#####...", "..###.###..", ".###...###.", "###.....###", "...........", ".....#.....", ".....#.....", ".....#.....", ".....#....."],
	"poison": [".....#.....", ".....#.....", "....###....", "....###....", "...#####...", "..#######..", "..#.###.#..", "..#.###.#..", "..#######..", "...##.##...", "....###...."],
	"twin": ["##.......##", "###.....###", ".###...###.", "..###.###..", "...#####...", "....###....", "...#####...", ".####.####.", "###.....###", "####...####", "#..#...#..#"],
	"fly": ["##.......##", "###.....###", "####...####", "#####.#####", "###########", ".#########.", ".####.####.", "..###.###..", "...#...#...", "...........", "..........."],
	"pierce": [".....#.....", "....###....", "...#####...", "....###....", ".....#.....", "####.#.####", "####.#.####", ".....#.....", ".....#.....", ".....#.....", ".....#....."],
	"avenge": ["..#######..", ".#########.", "###########", "#...###...#", "#...###...#", "#####.#####", ".####.####.", "..#######..", "..#.#.#.#..", "..#.#.#.#..", "..........."],
	"ride": ["..#####....", ".#######...", "###...###..", "##.....##..", "##.....##..", "##.....##..", "##.....##..", "##.....##..", "###...###..", ".##...##...", ".##...##..."],
	"pincer": ["###.....###", "..##...##..", "...##.##...", "....#.#....", ".....#.....", "....#.#....", "...#...#...", ".###...###.", "#..#...#..#", "#..#...#..#", ".##.....##."],
	"morph": ["#########..", "#.......#..", "#.#.#.#.#..", "#..#.#..#..", "#.#.#.#.#..", "#..#.#..#..", "#.#.#.#.#..", "#..#.#..#..", "#.#.#.#.#..", "#.......#..", "#########.."],
	"whisper": ["...#####...", "..##...##..", ".##.....##.", ".#..###..#.", ".#.##.##.#.", ".#.#...#.#.", ".....##.##.", "....##.##..", "....#.##...", "....##.....", "....#......"],
	"assist": ["#.........#", "##.......##", ".##.....##.", "..##...##..", "...##.##...", "....###....", "...##.##...", "#.##...##.#", ".###...###.", ".####.####.", "#..#...#..#"],
	"cover": [".....###...", ".....###...", "......#....", "###..####..", "####.####.#", "#..#######.", "#..#.###...", "#..#.###...", "####.#.#...", ".##..#.#...", ".....#.#..."],
	"inherit": ["######.....", "#....#.....", "#.#######..", "#.#.....#..", "#.#..#..#..", "#.#.###.#..", "#.#..#..#..", "###..#..#..", "..#.....#..", "..#.....#..", "..#######.."],
	"aid": ["....###....", "....###....", "....###....", "....###....", "###########", "###########", "###########", "....###....", "....###....", "....###....", "....###...."],
	"paired": [".####......", "##..##.....", "#....#.....", "#...####...", "##.##.##...", ".####..#...", "...#...##..", "...##..#...", "....####...", "...........", "..........."],
	"dawn": [".....#.....", ".#...#...#.", "..#.....#..", "....###....", "...#####...", "#.#######.#", "..#######..", "###########", "...........", ".#########.", "..........."],
	"ember": [".....#.....", "....##.....", "....###..#.", ".#.####.##.", ".##########", "###########", "####.######", "###...#####", ".##...####.", "..##.####..", "...#####..."],
	"watch": ["....###....", "...#...#...", "..#######..", "..#..#..#..", "..#.###.#..", "..#.###.#..", "..#.###.#..", "..#..#..#..", "..#######..", ".#########.", "..........."],
	"_mount": ["..#####....", ".#######...", "###...###..", "##.....##..", "##.....##..", "##.....##..", "##.....##..", "##.....##..", "###...###..", ".##...##...", ".##...##..."],
	"_sleep": ["#######....", ".....##....", "....##.....", "...##......", "..##.......", ".######....", "......#####", ".........#.", "........#..", ".......#...", "......#####"],
	"_sick": ["###########", ".#.......#.", ".#.#####.#.", "..#.###.#..", "...#.#.#...", "....#.#....", "...#.#.#...", "..#..#..#..", ".#..###..#.", ".#.#####.#.", "###########"],
	"_stone": ["...#####...", ".####.####.", ".###.#####.", "####..#####", "#####.#####", "####.######", "###..#..###", "######.####", "###########", ".#########.", "..........."],
	"!die": ["..#######..", ".#########.", "###########", "#...###...#", "#...###...#", "#####.#####", ".####.####.", "..#######..", "..#.#.#.#..", "..#.#.#.#..", "..........."],
	"!turn": ["...#####.#.", "..#.....##.", ".#.....###.", "#..........", "#..........", "#.........#", "..........#", "..........#", ".###.....#.", ".##.....#..", ".#.#####..."],
	"!attack": ["#.........#", "##.......##", ".##.....##.", "..##...##..", "...##.##...", "....###....", "...##.##...", "#.##...##.#", ".###...###.", ".####.####.", "#..#...#..#"],
	"!link": [".####......", "##..##.....", "#....#.....", "#...####...", "##.##.##...", ".####..#...", "...#...##..", "...##..#...", "....####...", "...........", "..........."],
	"!blood": [".....#.....", "....###....", "....###....", "...#####...", "...#####...", "..#######..", "..#######..", "..#######..", "..#######..", "...#####...", "....###...."],
	"!rise": [".....#.....", "....###....", "...#####...", "..#######..", "....###....", "....###....", "....###....", "...........", "##..###..##", "###.#.#.###", ".####.####."],
	"!text": [".......#...", "......##...", ".....##....", "....##.....", "...#######.", "......###..", ".....###...", "....##.....", "...##......", "..##.......", ".#........."],
}


static func has_icon(k: String) -> bool:
	return ICON.has(k)


## 絵の印。c＝真ん中、px＝1ドットの大きさ。
static func icon(ci: CanvasItem, c: Vector2, k: String, px: float, col: Color) -> void:
	var rows: Array = ICON.get(k, [])
	if rows.is_empty():
		return
	var o := Vector2(roundf(c.x - 5.5 * px), roundf(c.y - rows.size() * 0.5 * px))
	for y in rows.size():
		var row: String = rows[y]
		var x := 0
		while x < row.length():
			if row[x] != "#":
				x += 1
				continue
			var x0 := x
			while x < row.length() and row[x] == "#":
				x += 1
			ci.draw_rect(Rect2(o.x + x0 * px, o.y + y * px, (x - x0) * px, px), col)


## 場に出たあとも残っている効果の印（倒れたとき・手番の始め終わり・攻撃したとき・そのほか）。出たときに終わった効果は出さない。
static func lasting(card: Dictionary) -> Array:
	var out: Array = []
	if not (card.get("die", []) as Array).is_empty():
		out.append("!die")
	if not (card.get("start", []) as Array).is_empty() or not (card.get("end", []) as Array).is_empty():
		out.append("!turn")
	if not (card.get("attack", []) as Array).is_empty():
		out.append("!attack")
	return out


# ---------------------------------------------------------------- 札のすぐ後ろの層（盾）
## 盾の幅（札の中心の線から、高さ y のところ）。hh＝札の半分の高さ。
static func _shield_hw(y: float, hw: float, hh: float) -> float:
	var top := -hh - 6.0
	if y < top + 9.0:      # 肩：角を落とす
		return hw + 12.0 - (top + 9.0 - y)
	var bend := hh * 0.5
	if y <= bend:
		return hw + 12.0
	var t := (y - bend) / (hh + 27.0 - bend)
	return (hw + 12.0) * sqrt(maxf(0.0, 1.0 - t * t * 0.94)) * (1.0 - 0.35 * t * t) * (1.0 if t < 0.8 else (1.0 - (t - 0.8) * 3.2))


## 守護：駒の後ろに、駒より大きい鋼の盾。pop（1→0）＝出た瞬間に大きく、すっと収まる。
static func under(ci: CanvasItem, a, cp: float, pop: float) -> void:
	var s: Vector2 = a.size()
	var hw := s.x * 0.5 + pop * 12.0
	var hh := s.y * 0.5 + pop * 12.0
	var y := -hh - 6.0
	var end := hh + 27.0
	var run_y := y
	var run_w := -1.0
	var rows: Array = []
	while y < end:
		var w := floorf(_shield_hw(y + cp * 0.5, hw, hh) / cp) * cp
		if not is_equal_approx(w, run_w):
			if run_w > 0.0:
				rows.append([run_y, y, run_w])
			run_y = y
			run_w = w
		y += cp
	if run_w > 0.0:
		rows.append([run_y, y, run_w])
	for r in rows:      # 縁の影
		ci.draw_rect(Rect2(-float(r[2]) - cp, float(r[0]) - cp, float(r[2]) * 2.0 + cp * 2.0, float(r[1]) - float(r[0]) + cp * 2.0), K)
	var n := rows.size()
	for i in n:
		var r: Array = rows[i]
		var w: float = r[2]
		var h: float = float(r[1]) - float(r[0])
		var low: bool = i > n / 2
		ci.draw_rect(Rect2(-w, r[0], w * 2.0, h), STEEL2 if low else STEEL)
		if w > cp:
			ci.draw_rect(Rect2(-w + cp, float(r[0]) + (cp if i == 0 else 0.0), w * 2.0 - cp * 2.0, h), STEEL3 if low else STEEL2)


# ---------------------------------------------------------------- 駒の上の層
static func _tri(ci: CanvasItem, tip: Vector2, dir: float, n: int, cp: float, col: Color) -> void:
	for i in n:      # tip から dir の向き（+1＝下へ広がる）
		ci.draw_rect(Rect2(tip.x - (i + 0.5) * cp, tip.y + dir * i * cp - (cp if dir < 0.0 else 0.0), (i * 2 + 1) * cp, cp), col)


## 敵へ向く穂先。up＝上向き（自分たちの駒）。
static func _spear(ci: CanvasItem, y: float, up: bool, cp: float, hollow: bool, pop: float) -> void:
	var d := 1.0 if up else -1.0
	var tip := Vector2(0, y - d * (18.0 + pop * 24.0))      # 札の外に出しきる（敵の駒は、下の辺のすぐ内が名前）
	_tri(ci, tip - Vector2(0, d * cp * 2.0), d, 10, cp, K)
	_tri(ci, tip, d, 7, cp, AMBER)
	_tri(ci, tip + Vector2(0, d * cp * 2.0), d, 5, cp, AMBER2 if not hollow else K)
	if not hollow:
		_tri(ci, tip + Vector2(0, d * cp * 4.0), d, 3, cp, TOOTH)


## 盾の手前：上の二つの角の当て金と、下の尖り。
static func _guard_front(ci: CanvasItem, r: Rect2, cp: float, pop: float) -> void:
	var g := 6.0 + pop * 12.0
	for sx in [-1.0, 1.0]:
		var x0: float = r.position.x - g if sx < 0 else r.end.x + g
		var y0 := r.position.y - g
		var n := 11
		for i in n + 1:
			var w := (n + 1 - i) * cp
			ci.draw_rect(Rect2(x0 if sx < 0 else x0 - w, y0 + i * cp, w, cp), K)
		for i in n - 1:
			var w := (n - 1 - i) * cp
			ci.draw_rect(Rect2(x0 if sx < 0 else x0 - w, y0 + i * cp, w, cp), STEEL if i == 0 else STEEL2)
			ci.draw_rect(Rect2(x0 if sx < 0 else x0 - cp, y0 + i * cp, cp, cp), STEEL)
		var q := Vector2(x0 + sx * -3.0 * cp - (0.0 if sx < 0 else cp * 2.0), y0 + 3.0 * cp)
		ci.draw_rect(Rect2(q, Vector2(cp, cp) * 2.0), K)
		ci.draw_rect(Rect2(q, Vector2(cp, cp)), STEEL)
	# 下の尖り（名前の板には掛けない）
	for i in 7:
		var w2 := (13 - i * 2) * cp
		ci.draw_rect(Rect2(-w2 * 0.5 - cp, r.end.y + i * cp - cp, w2 + cp * 2.0, cp * 2.0), K)
	for i in 6:
		var w2 := (13 - i * 2) * cp
		ci.draw_rect(Rect2(-w2 * 0.5, r.end.y + i * cp - cp, w2, cp), STEEL if i == 0 else STEEL2)


## 吸血：絵の上の縁に、並んだ牙。先から血が垂れる。
static func _fangs(ci: CanvasItem, win: Rect2, cp: float, pop: float) -> void:
	var y := win.position.y
	var gum := 2.0 + roundf(pop * 3.0)
	ci.draw_rect(Rect2(win.position.x, y, win.size.x, gum * cp), BLOOD2)
	ci.draw_rect(Rect2(win.position.x, y + gum * cp, win.size.x, cp), K)
	y += gum * cp
	var cx := roundf(win.get_center().x)
	var u := win.size.x / 186.0
	for q in [[-46.0, 13, 4], [46.0, 13, 4], [-20.0, 6, 3], [20.0, 6, 3], [0.0, 5, 3], [-70.0, 6, 3], [70.0, 6, 3]]:
		var x := roundf((cx + float(q[0]) * u) / cp) * cp
		var n: int = q[1]
		var hw: int = q[2]
		for pass_i in 2:
			for i in n + (1 if pass_i == 0 else 0):
				var w := ceilf(float(hw) * (1.0 - float(i) / n)) if i < n else 0.0
				if pass_i == 0:
					ci.draw_rect(Rect2(x - (w + 1.0) * cp, y + i * cp, (w * 2.0 + 2.0) * cp, cp), K)
				else:
					var red: bool = n > 8 and i >= n - 5
					ci.draw_rect(Rect2(x - w * cp, y + i * cp, w * 2.0 * cp, cp), BLOOD if red else TOOTH)
					ci.draw_rect(Rect2(x + (w - 1.0) * cp, y + i * cp, cp, cp), BLOOD2 if red else TOOTH2)
		if n > 8:      # 滴
			ci.draw_rect(Rect2(x - cp, y + (n + 2) * cp, cp * 2.0, cp * 3.0), K)
			ci.draw_rect(Rect2(x - cp, y + (n + 2) * cp, cp * 2.0, cp * 2.0), BLOOD)


## 不屈：駒を包む金の殻。割れたら、何も残らない。
static func _shell(ci: CanvasItem, L, r: Rect2, win: Rect2, cp: float, pop: float) -> void:
	var g := pop * 12.0
	ci.draw_rect(win, Color(GOLD, 0.05 + pop * 0.5))
	for q in [[0.18, 5.0], [0.30, 2.0]]:      # 斜めの照り
		var x0: float = win.position.x + win.size.x * float(q[0])
		var w: float = float(q[1]) * cp
		var y := win.position.y
		while y < win.position.y + win.size.y * 0.62:
			var x := roundf((x0 + (win.position.y + win.size.y * 0.42 - y) * 0.6) / cp) * cp
			var xa := maxf(x, win.position.x)
			var xb := minf(x + w, win.end.x)
			if xb > xa:
				ci.draw_rect(Rect2(xa, y, xb - xa, cp), Color(1, 0.96, 0.75, 0.22))
			y += cp
	L.stair_frame(ci, r.grow(6.0 + g), cp, 3, K)
	L.stair_frame(ci, r.grow(3.0 + g), cp, 2, GOLD)
	L.stair_frame(ci, r.grow(g), cp, 1, GOLD2)
	L.stair_frame(ci, r.grow(-3.0 + g), cp, 1, Color(GOLD, 0.45))
	for sx in [-1.0, 1.0]:      # 四隅の留め
		for sy in [-1.0, 1.0]:
			var c := Vector2(r.position.x if sx < 0 else r.end.x, r.position.y if sy < 0 else r.end.y) + Vector2(-sx, -sy) * cp
			ci.draw_rect(Rect2(c - Vector2(3, 3) * cp, Vector2(6, 6) * cp), K)
			ci.draw_rect(Rect2(c - Vector2(2, 2) * cp, Vector2(4, 4) * cp), GOLD)
			ci.draw_rect(Rect2(c - Vector2(1, 1) * cp, Vector2(3, 3) * cp), GOLD2)


## 飛行：両肩に開いた翼。
const WING := ["..............##", "...........#####", "........########", "......##########", "....############", "..#############.", "##############..", "..###########...", "...#########....", "....#######.....", ".....####......."]
static func _wings(ci: CanvasItem, r: Rect2, cp: float, pop: float) -> void:
	var y0 := r.position.y + r.size.y * 0.16 - pop * 12.0
	for sx in [-1.0, 1.0]:
		for pass_i in 2:
			for y in WING.size():
				var row: String = WING[y]
				var a := row.find("#")
				var b := row.rfind("#") + 1
				# 外の端を札の外 9px に。左の翼はそのまま、右は裏返し
				var x0: float = (r.position.x - 9.0 + (16 - b) * cp) if sx < 0 else (r.end.x + 9.0 - (16 - a) * cp)
				var w := (b - a) * cp
				if pass_i == 0:
					ci.draw_rect(Rect2(x0 - cp, y0 + y * cp - cp, w + cp * 2.0, cp * 3.0), K)
				else:
					ci.draw_rect(Rect2(x0, y0 + y * cp, w, cp), TOOTH if y % 3 != 2 else TOOTH2)


## 数字の札より先に描く物（連撃：2枚目の攻撃力の札）。at＝攻撃力の札の四角。
static func twin_plate(ci: CanvasItem, L, at: Rect2, cp: float, pop: float) -> void:
	var o := Vector2(cp * 3.0, -cp * 3.0) * (1.0 + pop)
	L.stair(ci, Rect2(at.position + o, at.size).grow(cp), cp, 1, K)
	L.stair(ci, Rect2(at.position + o, at.size), cp, 1, AMBER)
	L.stair(ci, Rect2(at.position + o + Vector2(0, cp), at.size - Vector2(cp, cp)), cp, 1, AMBER2)


## 数字の札のあとに描く物（猛毒：攻撃力の札が緑に濡れて、右どなりに毒の滴）。数字と名前には掛けない。
static func venom(ci: CanvasItem, L, at: Rect2, cp: float, pop: float) -> void:
	L.stair_frame(ci, at.grow(cp), cp, 1, VENOM)
	L.stair_frame(ci, at.grow(cp * 2.0), cp, 1, K)
	var x := at.position.x
	var i := 0
	while x + cp * 2.0 <= at.end.x:      # 上の縁から垂れる
		var n: float = [2.0, 1.0, 3.0, 1.0, 2.0][i % 5]
		ci.draw_rect(Rect2(x, at.position.y, cp * 2.0, n * cp), VENOM)
		ci.draw_rect(Rect2(x + cp, at.position.y + (n - 1.0) * cp, cp, cp), VENOM2)
		x += cp * 3.0
		i += 1
	var c := Vector2(at.end.x + cp * 8.0, at.get_center().y - pop * 9.0)
	for q in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		icon(ci, c + q * cp, "poison", cp, K)
	icon(ci, c, "poison", cp, VENOM)


## 絵のすぐ上（枠より下）に敷く：眠り・準備・石。
static func on_art(ci: CanvasItem, win: Rect2, keys: Dictionary, cp: float) -> void:
	if keys.has("_stone"):
		ci.draw_rect(win, Color(0.42, 0.41, 0.42, 0.72))
		var p := win.position + win.size * Vector2(0.62, 0.0)
		for i in int(win.size.y * 0.7 / cp):
			p += Vector2([-1.0, 0.0, 1.0, -1.0, -1.0, 1.0, 0.0][i * 5 % 7] * cp, cp)
			ci.draw_rect(Rect2(p.snapped(Vector2(cp, cp)), Vector2(cp * (2.0 if i % 9 < 4 else 1.0), cp)), K)
	elif keys.has("_sleep") or keys.has("_sick"):
		ci.draw_rect(win, Color(0.03, 0.03, 0.09, 0.6 if keys.has("_sleep") else 0.42))
		var deep: bool = keys.has("_sleep")
		var o := Vector2(win.end.x - cp * 5.0, win.position.y + win.size.y * 0.42)
		for q in ([[0.0, 0.0, 1.0], [-9.0, -9.0, 1.4], [-22.0, -21.0, 2.0]] if deep else [[0.0, 0.0, 1.0], [-9.0, -9.0, 1.4]]):
			_zed(ci, o + Vector2(float(q[0]), float(q[1])) * cp, roundf(cp * float(q[2])), FROST if deep else TOOTH)


static func _zed(ci: CanvasItem, br: Vector2, px: float, col: Color) -> void:
	var o := br - Vector2(6, 6) * px
	for q in [[K, px], [col, 0.0]]:
		var g: float = q[1]
		for e in [Rect2(0, 0, 6, 1), Rect2(4, 1, 1, 1), Rect2(3, 2, 1, 1), Rect2(2, 3, 1, 1), Rect2(1, 4, 1, 1), Rect2(0, 5, 6, 1)]:
			ci.draw_rect(Rect2(o + e.position * px, e.size * px).grow(g), q[0])


## 駒の上に重ねる形。keys＝{言葉: 1}、pops＝{言葉: 跳ね 0〜1}。
static func over(a, L, r: Rect2, win: Rect2, keys: Dictionary, pops: Dictionary, cp: float, foe: bool) -> void:
	if keys.has("drain"):
		_fangs(a, win, cp, float(pops.get("drain", 0.0)))
	if keys.has("fly"):
		_wings(a, r, cp, float(pops.get("fly", 0.0)))
	if keys.has("guard"):
		_guard_front(a, r, cp, float(pops.get("guard", 0.0)))
	if keys.has("tough"):
		_shell(a, L, r, win, cp, float(pops.get("tough", 0.0)))
	for k in ["charge", "rush"]:
		if keys.has(k):
			_spear(a, r.end.y if foe else r.position.y, not foe, cp, k == "rush", float(pops.get(k, 0.0)))
