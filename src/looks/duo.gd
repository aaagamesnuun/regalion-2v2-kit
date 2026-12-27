extends "res://src/battle/look.gd"
## 見た目⑤「二色のドット」：紺と骨色の二色だけで組んだ、細い線のドットの UI（目標の絵 design/targets/t01_J・t02_J*）。
## 色があるのは、札の窓の中と、王冠の金だけ。状態は色ではなく形で見せる（反転・点線と実線・角のかっこ・太さ・2段の点滅）。
## 卓・名札・ボタン・帯は 1升＝3px。札は札の幅で決まる升（相手の列 2px・自分の列と手札 3px・見本 5px）。線は1升。

static var INK := Color("0a0d2b")
static var INK2 := Color("05061c")
static var BONE := Color("f1ecd8")
static var GOLD := Color("f1b250")
static var GOLD_D := Color("b07a2a")
static var GOLD_L := Color("ffe6a3")
## 骨色の控えめな字（どうしても要る所だけ）。
static var LINE := Color("f1ecd8")      # 中立の線（ボタン・板）。いつもは骨色と同じ。2vs2 の「画面の調子」が替える
static var BONE_SOFT := Color(0.9451, 0.9255, 0.8471, 0.6)

const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

## 5×7 の数字（1＝点）。
const DIG := {
	"0": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
	"1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
	"2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
	"3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
	"4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
	"5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
	"6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
	"7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
	"8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
	"9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
	"+": ["00000", "00100", "00100", "11111", "00100", "00100", "00000"],
	"-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
	"x": ["01110", "11111", "10101", "11111", "11011", "01110", "01010"],      # どくろ（倒す）
	"*": ["00000", "10001", "01010", "00100", "01010", "10001", "00000"],      # ×（倍）
	"^": ["00100", "01110", "11011", "10001", "00100", "01110", "11011"],      # 突撃（言葉の印の矢を小さくした形）
	"d": ["00100", "00100", "01110", "01110", "11111", "11111", "01110"],      # 血のしずく
	"f": ["00100", "00110", "10110", "11111", "11011", "10001", "01110"],      # 火
}

## 升目で描いた王冠（G 金・D 暗い金・W 光・K 紺の石）。
const CROWN_PIX := [
	".W.....W.....W.",
	".G....GGG....G.",
	".GG...GWG...GG.",
	".GWG.GGGGG.GGG.",
	".GWGGGGGGGGGGG.",
	".GGGGGGGGGGGGG.",
	".GGGGGGGGGGGGD.",
	".DDDDDDDDDDDDD.",
	".DKDDGDKDGDDKD.",
	".DDDDDDDDDDDDD.",
]

## 卓の地：紺。四隅へ濃い紺が網（4×4・3px）で落ちる。粒・模様・光は置かない。
const BG_SHADER := """
shader_type canvas_item;
uniform vec2 res = vec2(1920.0, 1080.0);
uniform vec4 c0 : source_color;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
// 血盟：王の板から滲む血（blood_view.gd。0 なら何も変わらない）。seep＝味方・敵の量、seep_a/b＝王の板のまん中（px）
uniform vec2 seep = vec2(0.0);
uniform vec2 seep_a = vec2(0.0);
uniform vec2 seep_b = vec2(0.0);
uniform float seep_k = 1.0;      // 滲みの濃さ（画面の調子。1＝今まで）
float h1(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n1(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h1(i), h1(i + vec2(1.0, 0.0)), f.x), mix(h1(i + vec2(0.0, 1.0)), h1(i + vec2(1.0, 1.0)), f.x), f.y); }
float soak(vec2 p, vec2 k, float a) {
	if (a <= 0.0) { return 0.0; }
	vec2 d = p - k;
	float reach = mix(150.0, 640.0, a) * (0.55 + 0.75 * n1(p / 84.0) + 0.25 * n1(p / 21.0));
	reach *= 1.0 + 0.55 * smoothstep(0.62, 0.95, n1(vec2(p.x / 15.0, 7.0))) * step(0.0, d.y);      // 下へ垂れる筋
	return clamp(1.0 - length(d * vec2(0.62, 1.0)) / reach, 0.0, 1.0) * smoothstep(0.0, 0.25, a);
}
const int BY[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
void fragment() {
	vec2 p = UV * res;
	vec2 c = floor(p / 3.0);
	int i = int(mod(c.x, 4.0)) + int(mod(c.y, 4.0)) * 4;
	float b = (float(BY[i]) + 0.5) / 16.0;
	vec2 q = (UV - 0.5) * vec2(res.x / res.y, 1.0);
	float d = length(q * vec2(0.62, 1.0));
	float k = smoothstep(0.42, 0.98, d);
	float dark = step(b, k * 0.85);
	vec3 col = mix(c1.rgb, c0.rgb, dark);
	// 卓の点の格子：24px おきに 3px の点（画面の 3px の升にそろえる）
	vec2 g = mod(floor(p / 3.0), 8.0);
	float dotp = (1.0 - step(0.5, g.x)) * (1.0 - step(0.5, g.y)) * (1.0 - dark);
	col = mix(col, c2.rgb, dotp);
	float s = max(soak(c * 3.0, seep_a, seep.x), soak(c * 3.0, seep_b, seep.y));
	if (s > 0.0) {
		col = mix(col, vec3(0.085, 0.008, 0.022), step(b, s * 2.6 * seep_k) * mix(0.45, 1.0, seep_k));
		col = mix(col, vec3(0.20, 0.012, 0.03), step(b, (s * 1.5 - 0.35) * seep_k) * mix(0.45, 1.0, seep_k));
	}
	COLOR = vec4(col, 1.0);
}
"""

## 札の枠：骨色の線と紺の地。使えない札は外の線が点線、当たった瞬間は反転、倒れるときは四角の升で抜ける。
const DUO_CARD_SHADER := """
shader_type canvas_item;
uniform vec2 tilt = vec2(0.0);
uniform vec2 half = vec2(98.0, 137.0);
uniform float lift = 0.0;
uniform float flash = 0.0;
uniform float dim = 0.0;
uniform float dissolve = 0.0;
uniform float rest = 0.0;
varying vec2 lp;
void vertex() {
	// 触れた札は、マウスの位置で手元の札のように傾く
	lp = VERTEX;
	vec2 n = VERTEX / half;
	float z = n.x * tilt.x + n.y * tilt.y;
	// 2026-：形のゆがみを土台の1.6倍に（窓の絵は ink_style の skew = 1.6 で同じ形にそろえる）
	VERTEX = VERTEX * vec2(1.0 - abs(tilt.x) * 0.19, 1.0 - abs(tilt.y) * 0.19) / (1.0 - z * 0.32);
}
void fragment() {
	vec4 c = COLOR;
	vec3 ink = vec3(0.0392, 0.0510, 0.1686);
	vec3 bone = vec3(0.9451, 0.9255, 0.8471);
	float px = max(2.0, floor(half.x / 33.0 + 0.5));
	// 使えない札：外の線を点線に（2升おき）、字は少し沈める
	vec2 e = half - abs(lp);
	if (dim > 0.2 && min(e.x, e.y) < px * 1.5) {
		float along = e.x < e.y ? lp.y : lp.x;
		if (mod(floor(along / (px * 2.0)), 2.0) > 0.5) { c.rgb = ink; }
	}
	// 自分が動けない間の手札：骨色の線と字を控えめに（実線のまま薄く。絵は別の層なので掛からない）
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	c.rgb = mix(c.rgb, mix(ink, c.rgb, 0.6), rest * step(0.45, lum));
	// 当たった瞬間：骨色と紺が入れ替わる（2段）
	float f = step(0.34, flash);
	c.rgb = mix(c.rgb, bone + ink - c.rgb, f);
	if (dissolve > 0.0) {
		float cell = px * 2.0;
		float n = fract(sin(dot(floor(lp / cell), vec2(12.9898, 78.233))) * 43758.5453);
		n = n * 0.8 + 0.2 * (lp.y / half.y * 0.5 + 0.5);
		float k = dissolve * 1.2;
		if (n < k - 0.1) { c.a = 0.0; }
		else if (n < k) { c.rgb = bone; }
	}
	COLOR = c;
}
"""

## 窓の仕上げ：二色への寄せ（duo）と2値（bit）。当たった瞬間は、絵が骨色と紺の2値の影絵になって戻る。
const DUO_INK_POST := """
uniform float duo = 0.0;
uniform float bit = 0.0;
vec4 ink_post(vec3 col, vec2 p) {
	vec3 ink = vec3(0.0392, 0.0510, 0.1686);
	vec3 bone = vec3(0.9451, 0.9255, 0.8471);
	float g = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 two = mix(ink, bone, clamp((g - 0.08) * 1.25, 0.0, 1.0));
	col = mix(col, two, clamp(duo + step(0.2, dim) * 0.6, 0.0, 1.0));
	float b = max(bit, step(0.34, flash));
	col = mix(col, mix(ink, bone, step(0.36, g)), b);
	// てり：傾けると、骨色の網の帯が窓の上を斜めにすべる（札の表の光。二色のまま）
	float tl = length(tilt);
	if (tl > 0.04) {
		float spx = max(2.0, floor(half.x / 33.0 + 0.5));
		float sp = (p.x / half.x) * 0.5 + 0.5 + (p.y / half.y) * 0.22;
		float sc = 0.5 - tilt.x * 1.1 + tilt.y * 0.3;
		float sd = abs(sp - sc);
		vec2 sq = floor(p / spx);
		float chk = mod(sq.x + sq.y, 2.0);
		float band = step(sd, 0.05) * chk + step(sd, 0.018);
		col = mix(col, bone, clamp(band, 0.0, 1.0) * clamp(tl * 1.6, 0.0, 0.55));
	}
	float a = 1.0;
	if (dissolve > 0.0) {
		float px = max(2.0, floor(half.x / 33.0 + 0.5));
		float cell = px * 2.0;
		float n = fract(sin(dot(floor(p / cell), vec2(12.9898, 78.233))) * 43758.5453);
		n = n * 0.8 + 0.2 * (p.y / half.y * 0.5 + 0.5);
		float k = dissolve * 1.2;
		if (n < k - 0.1) { a = 0.0; }
		else if (n < k) { col = bone; }
	}
	return vec4(col, a);
}
"""

static var _runs: Dictionary = {}
static var _dither: Dictionary = {}
static var _font: FontFile


## ドットの字形を、にじませずに使う（縁の中間色なし・位置は画素にそろえる）。字の大きさは 16 の倍数で。
static func crisp_font() -> FontFile:
	if _font == null:
		_font = (load("res://fonts/DotGothic16-Regular.ttf") as FontFile).duplicate()
		_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		_font.hinting = TextServer.HINTING_NONE
		_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		U.keep_dot(_font)
	return _font

var bg: ColorRect
var _ban_ms := 0           # 帯・題字が出ている間（この時刻まで）は、案内を描かない
var _guide_hid := false
var _turn_pid := -2         # いまの手番の席（替わった瞬間を見つける）
var _turn_ms := -100000     # 手番が替わった時刻
var _turn_drawn := true
var _intro := false        # 始まりの演出の間（名札と題字だけを見せる）


func _init() -> void:
	super()
	id = "duo"
	title = "二色のドット"
	note = "紺と骨色の二色・細い線"
	art_set = "ink"
	music = "res://audio/duo/battle.wav"     # 矩形波と三角波の曲（tools/music_duo.py）
	var f: Font = crisp_font()
	f_head = f
	f_body = f
	f_num = f
	pal = {"bg": INK, "panel": INK, "panel2": INK2, "line": BONE, "text": BONE, "text_dim": BONE_SOFT, "ink": INK2, "paper": BONE,
		"accent": BONE, "gold": BONE, "good": BONE, "bad": BONE, "atk": BONE, "hp": BONE, "cost": BONE}
	seat_cols = [BONE, BONE, BONE, BONE, BONE]
	# タップ：縦のまま、少し斜めに傾く。眠っている印は、傾き＋絵が二色に寄ること
	M.tap_rot = 0.24
	M.tap_scale = 0.95
	M.tap_shift = Vector2(0, 10)
	M.hover_grow = true
	# 手札は重ならない列（目標の絵 J0）。開いた札は 256 のまま
	card_styles = []
	M.hand_w = 184.0
	M.hand_pitch = 176.0
	M.hand_span = 868.0
	M.hand_rest = 8.0       # 自分が動けない間（相手の手番など）は、手札を少し沈める（沈めても下端の文が画面に収まる幅）
	# 傾きの大きさ（土台の既定は 手札 0.5・場 0.3・見本 0.5/0.28）。形のゆがみも1.6倍なので、左右の傾きは見た目で約2倍。
	# 2倍・0.72 まで上げると、斜めの角で札が6割まで縮んで形が崩れた（ドラフトの見本は画面の外へ出た）ので、ここまで。
	M.tilt_hand = 0.62
	M.tilt_unit = 0.5
	M.tilt_show = 0.55
	M.tilt_show_y = 0.42
	M.tilt_drag = 1.3
	# 対戦では、触れただけでは大きく見せるだけ。押してつかむと、マウスの動きで傾く
	M.tilt_on_grab = true
	M.grab_slack = 70.0       # つかんでから、これだけ動かすと引っぱり（出す・攻撃）が始まる
	M.grab_reach = 70.0       # いっぱいまで傾くマウスのずれ（出せる札・攻撃できるユニット）
	M.grab_reach_look = 120.0 # 同じく、眺めるだけの札
	M.hand_lift = 16.0      # 手札の列を少し上げる（10枚の扇の端の札でも、下端の文が y ≤ 1068 に収まる）
	M.hand_push = 0.0       # 触れた札のとなりを寄せない（寄せると、開いた札が動いてマウスの下から外れ、となりへ移ってちらつく）
	M.hover_scale = 320.0 / 184.0     # 触れた手札は幅 320 の大きい札に開く（名前 32px・文も入れば 32px）
	M.draft_show_w = 380.0            # ドラフトの右の大きい札
	M.hit_stop = 0.07


# ================================================================ 背景
func tick(_delta: float) -> void:
	if battle == null:
		return
	_tick_places()
	# 帯・題字が消えたら、案内を戻す
	if _guide_hid and Time.get_ticks_msec() >= _ban_ms:
		_guide_hid = false
		if battle.w_guide != null:
			battle.w_guide.queue_redraw()
	# 自分が動けない間は、閉じた手札の線と字を控えめに（値はシェーダーへ送るだけ。変わったときだけ）
	var resting: bool = not (battle.my_turn() or battle.responding())
	for a in battle.hand:
		if not is_instance_valid(a) or a.mat == null:
			continue
		var v := 1.0 if (resting and not a.open) else 0.0
		if not is_equal_approx(float(a.mat.get_meta("rest", -1.0)), v):
			a.mat.set_meta("rest", v)
			a.mat.set_shader_parameter("rest", v)
			a.queue_redraw()     # コストの札を、沈んでいる間は枠だけに
	# 手番が替わった瞬間：その人の区画の線を 0.3 秒かけて描く（その間だけ卓を描き直す）
	var now := Time.get_ticks_msec()
	if battle.lay_table != null:
		if now - _turn_ms < 330:
			battle.lay_table.queue_redraw()
			_turn_drawn = false
		elif not _turn_drawn:
			# 描き終わりを必ず1回描く（途中のコマで止まらないように）
			_turn_drawn = true
			battle.lay_table.queue_redraw()


func make_bg(parent: Node) -> void:
	bg = full_rect(parent, BG_SHADER, {"c0": INK2, "c1": INK, "c2": INK.lightened(0.07)})


func resized(sz: Vector2) -> void:
	if bg != null:
		(bg.material as ShaderMaterial).set_shader_parameter("res", sz)


# ================================================================ ドットの道具
## 角を n 段の階段に欠いた四角を、帯（四角）で塗る。hole は塗らずに空ける所。
func stair(ci: CanvasItem, r: Rect2, s: float, n: int, col: Color, hole: Rect2 = Rect2()) -> void:
	for i in n:
		var ins := float(n - i) * s
		_rect_minus(ci, Rect2(r.position.x + ins, r.position.y + i * s, r.size.x - ins * 2.0, s), hole, col)
		_rect_minus(ci, Rect2(r.position.x + ins, r.end.y - (i + 1) * s, r.size.x - ins * 2.0, s), hole, col)
	_rect_minus(ci, Rect2(r.position.x, r.position.y + n * s, r.size.x, r.size.y - n * s * 2.0), hole, col)


func _rect_minus(ci: CanvasItem, r: Rect2, hole: Rect2, col: Color) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	if hole.size.x <= 0.0 or not r.intersects(hole):
		ci.draw_rect(r, col)
		return
	var h := r.intersection(hole)
	if h.position.y > r.position.y:
		ci.draw_rect(Rect2(r.position.x, r.position.y, r.size.x, h.position.y - r.position.y), col)
	if h.end.y < r.end.y:
		ci.draw_rect(Rect2(r.position.x, h.end.y, r.size.x, r.end.y - h.end.y), col)
	if h.position.x > r.position.x:
		ci.draw_rect(Rect2(r.position.x, h.position.y, h.position.x - r.position.x, h.size.y), col)
	if h.end.x < r.end.x:
		ci.draw_rect(Rect2(h.end.x, h.position.y, r.end.x - h.end.x, h.size.y), col)


## 階段の角の輪郭線（太さ s、段も s）。四角だけで描くので、重ねても濃くならない。
func stair_frame(ci: CanvasItem, r: Rect2, s: float, n: int, col: Color) -> void:
	var c := float(n) * s
	ci.draw_rect(Rect2(r.position.x + c, r.position.y, r.size.x - c * 2.0, s), col)
	ci.draw_rect(Rect2(r.position.x + c, r.end.y - s, r.size.x - c * 2.0, s), col)
	ci.draw_rect(Rect2(r.position.x, r.position.y + c, s, r.size.y - c * 2.0), col)
	ci.draw_rect(Rect2(r.end.x - s, r.position.y + c, s, r.size.y - c * 2.0), col)
	for i in range(1, n):
		var dx := float(i) * s
		var dy := float(n - i) * s
		ci.draw_rect(Rect2(r.position.x + dx, r.position.y + dy, s, s), col)
		ci.draw_rect(Rect2(r.end.x - dx - s, r.position.y + dy, s, s), col)
		ci.draw_rect(Rect2(r.position.x + dx, r.end.y - dy - s, s, s), col)
		ci.draw_rect(Rect2(r.end.x - dx - s, r.end.y - dy - s, s, s), col)


## 階段の角の外形（多角形）。影・縁の光・なめらかな縁取りに使う。
func stair_pts(r: Rect2, s: float, n: int) -> PackedVector2Array:
	var cs: Array = []
	for i in range(n, 0, -1):
		cs.append(Vector2(n - i, i))
		cs.append(Vector2(n - i + 1, i))
	cs.append(Vector2(n, 0))
	var pts := PackedVector2Array()
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.end.x
	var y1 := r.end.y
	for c in cs:
		pts.append(Vector2(x0 + c.x * s, y0 + c.y * s))
	for j in range(cs.size() - 1, -1, -1):
		pts.append(Vector2(x1 - cs[j].x * s, y0 + cs[j].y * s))
	for c in cs:
		pts.append(Vector2(x1 - c.x * s, y1 - c.y * s))
	for j in range(cs.size() - 1, -1, -1):
		pts.append(Vector2(x0 + cs[j].x * s, y1 - cs[j].y * s))
	return pts


## 四角の輪（r の外側に太さ t）。
func ring(ci: CanvasItem, r: Rect2, t: float, col: Color) -> void:
	ci.draw_rect(Rect2(r.position.x - t, r.position.y - t, r.size.x + t * 2.0, t), col)
	ci.draw_rect(Rect2(r.position.x - t, r.end.y, r.size.x + t * 2.0, t), col)
	ci.draw_rect(Rect2(r.position.x - t, r.position.y, t, r.size.y), col)
	ci.draw_rect(Rect2(r.end.x, r.position.y, t, r.size.y), col)


func _rect_pts(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


func snap(v: Vector2, g: float = 3.0) -> Vector2:
	return Vector2(roundf(v.x / g) * g, roundf(v.y / g) * g)


# ---------------------------------------------------------------- 数字（5×7）
static func _glyph_runs(ch: String) -> Array:
	if _runs.has(ch):
		return _runs[ch]
	var out: Array = []
	var rows: Array = DIG.get(ch, [])
	for y in rows.size():
		var row: String = rows[y]
		var x := 0
		while x < 5:
			if row[x] == "1":
				var x0 := x
				while x < 5 and row[x] == "1":
					x += 1
				out.append(Vector3i(x0, y, x - x0))
			else:
				x += 1
	_runs[ch] = out
	return out


func pnum_size(text: String, c: float) -> Vector2:
	var k := text.length()
	return Vector2(k * 5.0 * c + maxf(0.0, k - 1.0) * c, 7.0 * c)


## 升目の数字を描く。center は真ん中。ol は縁取り（1升）、sh は下へずらした影（1升）。
func pnum(ci: CanvasItem, center: Vector2, text: String, c: float, col: Color, ol: Color = Color(0, 0, 0, 0), sh: Color = Color(0, 0, 0, 0)) -> void:
	var o := center - pnum_size(text, c) * 0.5
	if sh.a > 0.0:
		_pnum_pass(ci, o + Vector2(0, c), text, c, sh, 0.0)
	if ol.a > 0.0:
		_pnum_pass(ci, o, text, c, ol, c)
	_pnum_pass(ci, o, text, c, col, 0.0)


func _pnum_pass(ci: CanvasItem, o: Vector2, text: String, c: float, col: Color, grow: float) -> void:
	var gx := 0.0
	for i in text.length():
		for rn in _glyph_runs(text.substr(i, 1)):
			var v: Vector3i = rn
			ci.draw_rect(Rect2(o.x + gx + v.x * c - grow, o.y + v.y * c - grow, v.z * c + grow * 2.0, c + grow * 2.0), col)
		gx += 6.0 * c


# ---------------------------------------------------------------- 網（ベイヤー）
## 網の帯の絵（幅 2048・高さ 12。3px の升で level/16 だけ点が立つ）。コードで作る。
static func dither_tex(level: int) -> ImageTexture:
	level = clampi(level, 0, 16)
	if _dither.has(level):
		return _dither[level]
	var tile := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	tile.fill(Color(1, 1, 1, 0))
	for cy in 4:
		for cx in 4:
			if int(BAYER[cy * 4 + cx]) < level:
				tile.fill_rect(Rect2i(cx * 3, cy * 3, 3, 3), Color.WHITE)
	var img := Image.create(2048, 12, false, Image.FORMAT_RGBA8)
	for x in range(0, 2048, 12):
		img.blit_rect(tile, Rect2i(0, 0, 12, 12), Vector2i(x, 0))
	var t := ImageTexture.create_from_image(img)
	_dither[level] = t
	return t


## 網の帯を横いっぱいに描く（y から高さ h。12 の倍数で）。
func dither_band(ci: CanvasItem, y: float, h: float, level: int, col: Color, holes: Array = []) -> void:
	if level <= 0 or h <= 0.0:
		return
	var w: float = battle.sz.x
	if level >= 16:
		ci.draw_rect(Rect2(0, y, w, h), col)
		return
	var t := dither_tex(level)
	var yy := floorf(y / 3.0) * 3.0
	var end := y + h
	while yy < end:
		var hh := minf(12.0, end - yy)
		# この帯の行で、穴を除いた横の区間（模様は画面の升目にそろえたまま）
		var segs: Array = [Vector2(0.0, w)]
		for hr in holes:
			var hole: Rect2 = hr
			if hole.position.y >= yy + hh or hole.end.y <= yy:
				continue
			var hx0 := floorf(hole.position.x / 12.0) * 12.0
			var hx1 := ceilf(hole.end.x / 12.0) * 12.0
			var nxt: Array = []
			for sg in segs:
				var v: Vector2 = sg
				if hx1 <= v.x or hx0 >= v.y:
					nxt.append(v)
					continue
				if hx0 > v.x:
					nxt.append(Vector2(v.x, hx0))
				if hx1 < v.y:
					nxt.append(Vector2(hx1, v.y))
			segs = nxt
		for sg2 in segs:
			var v2: Vector2 = sg2
			var x := v2.x
			while x < v2.y:
				# 絵（幅 2048）の外を切り出さないように、1536（12 の倍数）の境目で区切る
				var sx := fmod(x, 1536.0)
				var ww := minf(1536.0 - sx, v2.y - x)
				ci.draw_texture_rect_region(t, Rect2(x, yy, ww, hh), Rect2(sx, 0, ww, hh), col)
				x += ww
		yy += 12.0


# ---------------------------------------------------------------- 点線
## 点線（a→b の縦か横の線。太さ t、点の長さ dash、すき間 gap）。
func dash_line(ci: CanvasItem, a: Vector2, b: Vector2, t: float, dash: float, gap: float, col: Color, phase: float = 0.0) -> void:
	var horiz := absf(b.y - a.y) < 0.5
	var ln := absf(b.x - a.x) if horiz else absf(b.y - a.y)
	var per := dash + gap
	var d := -fposmod(phase, per)
	while d < ln - 0.5:
		var s0 := maxf(d, 0.0)
		var e := minf(d + dash, ln)
		if e > s0:
			if horiz:
				ci.draw_rect(Rect2(minf(a.x, b.x) + s0, a.y, e - s0, t), col)
			else:
				ci.draw_rect(Rect2(a.x, minf(a.y, b.y) + s0, t, e - s0), col)
		d += per


## 点線の四角（角は1升欠く）。phase で点を送る（一周を回るように、辺ごとに向きを合わせる）。
func dash_rect(ci: CanvasItem, r: Rect2, t: float, dash: float, gap: float, col: Color, phase: float = 0.0) -> void:
	dash_line(ci, Vector2(r.position.x + t, r.position.y), Vector2(r.end.x - t, r.position.y), t, dash, gap, col, -phase)
	dash_line(ci, Vector2(r.position.x + t, r.end.y - t), Vector2(r.end.x - t, r.end.y - t), t, dash, gap, col, phase)
	dash_line(ci, Vector2(r.position.x, r.position.y + t), Vector2(r.position.x, r.end.y - t), t, dash, gap, col, phase)
	dash_line(ci, Vector2(r.end.x - t, r.position.y + t), Vector2(r.end.x - t, r.end.y - t), t, dash, gap, col, -phase)


## 反転の小さな札（骨色の板に紺の字）。c は真ん中。
func inv_tag(ci: CanvasItem, c: Vector2, text: String, fs: int, s: float = 3.0) -> Rect2:
	var tw := U.tsize(f_head, text, fs).x + s * 6.0
	var r := Rect2(snap(c - Vector2(tw, fs + s * 3.0) * 0.5, s), snap(Vector2(tw, fs + s * 3.0), s))
	stair(ci, r, s, 1, BONE)
	tc(ci, f_head, r.get_center(), text, fs, INK)
	return r


## 細い枠の箱（紺の地・骨色の線・角を n 段欠く）。
func frame_box(ci: CanvasItem, r: Rect2, s: float, n: int = 2, fill: Color = INK) -> void:
	if fill.a > 0.0:
		stair(ci, r, s, n, fill)
	stair_frame(ci, r, s, n, LINE)


# ---------------------------------------------------------------- 字（にじませない。大きさは 16・32・48・64・96 だけ。位置は整数に）
## 見出しを太くする（同じ字を1字画素ずらして2度描く）。
const BOLD_HEAD := true


func _base(font: Font, p: Vector2, size: int) -> Vector2:
	return Vector2(roundf(p.x), roundf(p.y + (font.get_ascent(size) - font.get_descent(size)) * 0.5))


func tl(ci: CanvasItem, font: Font, p: Vector2, s: String, size: int, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	if s == "" or size <= 0:
		return
	size = U.fz(size)
	var b := _base(font, p, size)
	if ol_w > 0:
		ci.draw_string_outline(font, b, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, ol_w, ol_col)
	ci.draw_string(font, b, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col, 3, 0, 0, U.osv(ci))


func tc(ci: CanvasItem, font: Font, c: Vector2, s: String, size: int, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	tl(ci, font, c - Vector2(roundf(U.tsize(font, s, size).x * 0.5), 0), s, size, col, ol_w, ol_col)


func t_r(ci: CanvasItem, font: Font, p: Vector2, s: String, size: int, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	tl(ci, font, p - Vector2(U.tsize(font, s, size).x, 0), s, size, col, ol_w, ol_col)


## 太い見出し（32px 以上）：x を size/16 px ずらして2度描く。
func tc_bold(ci: CanvasItem, font: Font, c: Vector2, s: String, size: int, col: Color, ol_w: int = 0, ol_col: Color = Color.BLACK) -> void:
	var px := float(size / 16) if BOLD_HEAD else 0.0
	var w := U.tsize(font, s, size).x + px
	var p := c - Vector2(roundf(w * 0.5), 0)
	if ol_w > 0:
		tl(ci, font, p + Vector2(px, 0), s, size, col, ol_w, ol_col)
	tl(ci, font, p, s, size, col, ol_w, ol_col)
	if px > 0.0:
		tl(ci, font, p + Vector2(px, 0), s, size, col)


func tl_bold(ci: CanvasItem, font: Font, p: Vector2, s: String, size: int, col: Color) -> void:
	tl(ci, font, p, s, size, col)
	if BOLD_HEAD:
		tl(ci, font, p + Vector2(float(size / 16), 0), s, size, col)


func tw16(s: String) -> float:
	return U.tsize(f_head, s, 16).x


## 幅に入らなければ、切って「…」。
func clip_n(s: String, size: int, width: float) -> String:
	if U.tsize(f_head, s, size).x <= width:
		return s
	var t := s
	while t.length() > 1 and U.tsize(f_head, t + "…", size).x > width:
		t = t.substr(0, t.length() - 1)
	if U.tsize(f_head, t + "…", size).x <= width:
		return t + "…"
	# 1字と「…」も入らない幅：「…」だけ。それも入らなければ何も書かない
	return "…" if U.tsize(f_head, "…", size).x <= width else ""


func clip16(s: String, width: float) -> String:
	return clip_n(s, 16, width)


## n 字を超えたら n-1 字＋「…」。
func clip_chars(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n - 1) + "…"


## 32 で入らなければ 16、それでも入らなければ切る。
func tfit(ci: CanvasItem, font: Font, c: Vector2, s: String, size: int, width: float, col: Color) -> void:
	var sz := size
	while sz > 16 and U.tsize(font, s, sz).x > width:
		sz = 16 if sz <= 32 else sz - 16
	tc(ci, font, c, clip_n(s, sz, width), sz, col)


# ================================================================ 札の材料
func card_shader_code() -> String:
	return DUO_CARD_SHADER


func ink_post_code() -> String:
	return DUO_INK_POST


func _cp(a) -> float:
	var w: float = a.w
	return maxf(2.0, roundf(w / 196.0 * 3.0))


## 数字の升（見本は 5、ほかは 3）。
func _dc(a) -> float:
	return 5.0 if _cp(a) >= 5.0 else 3.0


func ink_window(a) -> Dictionary:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	var m := cp * 2.0
	match String(a.mode):
		"trap":
			var tl0 := _trap_layout(a)
			return {"rect": tl0.win, "upright": false, "cy": 0.56}
		"unit":
			# 窓は札いっぱい（下の帯を作らない）。タップは少し傾くだけなので、絵は札と一緒に傾く（follow＝false）
			# 場のユニットにも、いちばん上に名前の帯。その下が窓
			var nb := _unit_name_h(a)
			return {"rect": Rect2(r.position.x + m, r.position.y + m + nb, s.x - m * 2.0, s.y - m * 2.0 - nb), "upright": false, "cy": 0.56, "follow": false}
	match _full_kind(a):
		"small":
			return {"rect": r.grow(-m), "upright": false, "cy": 0.54}
		"closed":
			return {"rect": _closed_layout(a).win, "upright": false, "cy": 0.54}
	return {"rect": _open_layout(a).win, "upright": false, "cy": 0.54}


func ink_style(a, m: ShaderMaterial) -> void:
	m.set_shader_parameter("tint", Color.WHITE)
	m.set_shader_parameter("asleep", 0.0)
	m.set_shader_parameter("skew", 1.6)     # 枠のシェーダー（DUO_CARD_SHADER）の傾きの形と同じ倍率
	var mode := String(a.mode)
	var duo := 0.0
	if mode == "unit" and a.tapped:
		duo = 0.6
	elif mode == "trap":
		duo = 0.45
	m.set_shader_parameter("duo", duo)
	m.set_shader_parameter("bit", 0.0)
	ink_state(a, m)


func shadow_offset(a) -> Vector2:
	# 影は持ち上げた札だけ（置いてある札は 0 ずらし＝札の下に隠れる）
	var cp := _cp(a)
	var k := clampf(float(a.lift) * 3.0, 0.0, 1.0)
	if String(a.mode) == "show":
		k = 1.0
	return Vector2(cp, cp) * roundf(k * 2.0)


func draws_arrow_note() -> bool:
	return true


func rim_live(a) -> bool:
	return String(a.hl) in ["target", "block"]


func rim_alpha(a, t: float) -> float:
	# 点滅は2段で切り替える
	if a.hl == "ready":
		return 1.0 if fmod(t * 1.4, 1.0) < 0.72 else 0.45
	return 1.0 if fmod(t * 2.2, 1.0) < 0.62 else 0.5


# ================================================================ 札
func draw_card_shadow(ci: CanvasItem, a) -> void:
	var s: Vector2 = a.size()
	U.fill(ci, stair_pts(Rect2(-s * 0.5, s), _cp(a), 1), INK2)


func draw_card_rim(ci: CanvasItem, a) -> void:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	match String(a.hl):
		"ready":
			# 動かせる（場のユニット）：角の外に骨色のかっこを4つ。手札は何も足さない（出せない札が点線で沈む）
			if String(a.mode) != "unit":
				return
			var g := cp * 2.0
			var o := r.grow(g)
			var arm := roundf(a.w * 0.16)
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var cx: float = o.position.x if sx < 0 else o.end.x - cp
					var cy: float = o.position.y if sy < 0 else o.end.y - cp
					var hx: float = cx if sx < 0 else cx - arm + cp
					var vy: float = cy if sy < 0 else cy - arm + cp
					ci.draw_rect(Rect2(hx, cy, arm, cp), BONE)
					ci.draw_rect(Rect2(cx, vy, cp, arm), BONE)
		"target":
			# 対象：外にもう1本の線と、点の並び。選んでいる間は上の辺に反転の札「対象」（6つ以上なら点線だけ）
			stair_frame(ci, r.grow(cp * 2.0), cp, 1, BONE)
			dash_rect(ci, r.grow(cp * 4.0), cp, cp, cp * 2.0, BONE, float(int(a._clock * 8.0)) * cp)
			if _show_target_tags():
				inv_tag(ci, Vector2(0, roundf(r.position.y - cp * 4.0 - 12.0)), "対象", 16)
		"select":
			# 選択中：太い線
			stair_frame(ci, r.grow(cp * 2.0), cp * 2.0, 1, BONE)
		"block":
			dash_rect(ci, r.grow(cp * 2.0), cp, cp * 2.0, cp * 2.0, BONE, float(int(a._clock * 8.0)) * cp)
		_:
			stair_frame(ci, r.grow(cp * 2.0), cp, 1, BONE)


## 対象を選んでいる間で、狙える先が5つまでなら「対象」の札を出す。
func _show_target_tags() -> bool:
	if battle == null or battle.sel.is_empty():
		return false
	if not (String(battle.sel.get("kind", "")) in ["aim", "atk"]):
		return false
	return (battle.sel.get("aims", []) as Array).size() <= 5


func draw_card(a) -> void:
	var s: Vector2 = a.size()
	var u: float = a.w / 100.0
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	if a.face_down or a.cid == "":
		_draw_back(a, r, cp)
		return
	match String(a.mode):
		"unit":
			_draw_unit(a, s, u, cp, r)
		"trap":
			_draw_trap(a, s, u, cp, r)
		_:
			_draw_full(a, s, u, cp, r)
	if String(a.note) != "":
		# ブロックの見込み：札の下に反転の札
		var fs := 16
		inv_tag(a, Vector2(0, r.end.y + cp * 2.0 + fs * 0.5 + cp * 1.5), String(a.note), fs, cp)


## 札の地：骨色の細い線1本（角を1升欠く）、内側に紺の1升のすき間、その内側が窓。
func _frame(a, r: Rect2, cp: float, win: Rect2, dashed: bool = false) -> void:
	var hole := win if a.ink() else Rect2()
	stair(a, r, cp, 1, INK, hole)
	if dashed:
		dash_rect(a, r, cp, cp * 2.0, cp * 2.0, BONE)
	else:
		stair_frame(a, r, cp, 1, BONE)


func _art(a, win: Rect2, fy: float, tint: Color = Color.WHITE) -> void:
	if a.ink():
		return
	var t := art_of(a)
	if t != null:
		a.draw_texture_rect_region(t, win, art_src(a, win.size.x / win.size.y, fy), tint)
	else:
		a.draw_rect(win, INK2)


## 数字の札：攻撃＝右下を斜めに落とした旗の形、体力とコスト＝角を欠いた四角。色は付けず、形で見分ける。
func tag_size(text: String, cp: float, dc: float, kind: String) -> Vector2:
	var dw := pnum_size(text, dc)
	return Vector2(dw.x + cp * 5.0 + (cp * 2.0 if kind == "atk" else 0.0), dw.y + cp * 5.0)


## inv＝反転（骨色の板に紺の数字。傷ついた体力）、up＝右肩に小さな ▲。rot は横倒しの札で数字を立てるときだけ。
func tag(ci: CanvasItem, c: Vector2, text: String, cp: float, dc: float, kind: String, inv: bool = false, up: bool = false, rot: float = 0.0) -> void:
	var sz := tag_size(text, cp, dc, kind)
	if rot != 0.0:
		ci.draw_set_transform(c, rot, Vector2.ONE)
		c = Vector2.ZERO
	var r := Rect2(c - sz * 0.5, sz)
	var fg := INK if inv else BONE
	var dcen := c
	if kind == "atk":
		var k := roundf(minf(sz.x, sz.y) * 0.42 / cp) * cp
		var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y - k),
			Vector2(r.end.x - k, r.end.y), Vector2(r.position.x, r.end.y)])
		U.fill(ci, pts, BONE)
		if not inv:
			var ins: Array = Geometry2D.offset_polygon(pts, -cp, Geometry2D.JOIN_MITER)
			if ins.size() > 0:
				U.fill(ci, ins[0], INK)
		dcen = c + Vector2(-cp, 0)
	else:
		stair(ci, r, cp, 1, BONE)
		if not inv:
			stair(ci, r.grow(-cp), cp, 1, INK)
	pnum(ci, dcen, text, dc, fg)
	if up:
		var tp := Vector2(r.end.x - cp, r.position.y - cp * 2.0)
		for i in 3:
			var wv := cp * float(1 + i * 2)
			ci.draw_rect(Rect2(tp.x - wv * 0.5 - cp, tp.y + i * cp - cp, wv + cp * 2.0, cp * 3.0), INK)
		for i in 3:
			var wv2 := cp * float(1 + i * 2)
			ci.draw_rect(Rect2(tp.x - wv2 * 0.5, tp.y + i * cp, wv2, cp), BONE)
	if rot != 0.0:
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 攻撃と体力の札。既定の置き場は、下端 bottom の左右の角（下端から cp はみ出す）。
func _stat_tags(a, r: Rect2, cp: float, dc: float, rot: float = 0.0, atk_c: Vector2 = Vector2.INF, hp_c: Vector2 = Vector2.INF, bottom: float = INF, out: float = 1.0) -> void:
	var st := stats_of(a)
	var at := str(maxi(0, int(st.atk)))
	var ht := str(maxi(0, int(st.hp)))
	var sa := tag_size(at, cp, dc, "atk")
	var sh := tag_size(ht, cp, dc, "hp")
	var by: float = (r.end.y if bottom == INF else bottom) + cp * out
	if atk_c == Vector2.INF:
		atk_c = Vector2(r.position.x + cp * 2.0 + sa.x * 0.5, by - sa.y * 0.5)
	if hp_c == Vector2.INF:
		hp_c = Vector2(r.end.x - cp * 2.0 - sh.x * 0.5, by - sh.y * 0.5)
	tag(a, atk_c, at, cp, dc, "atk", false, int(st.atk_up) > 0, rot)
	tag(a, hp_c, ht, cp, dc, "hp", bool(st.hurt), bool(st.hp_up), rot)


## キーワードの1字の札（字は 16px。枠の線と字のあいだに1升ずつ空ける＝16＋4升。相手の列で 24、自分の列で 28）。
func _chip(a) -> float:
	return 16.0 + _cp(a) * 4.0


func kw_chips(ci: CanvasItem, a, first: Vector2, step: Vector2, sz: float, cp: float, rot: float = 0.0, limit: int = 99) -> void:
	var c := first
	var n := 0
	for k in kws_of(a):
		if n >= limit:
			break
		var used: bool = String(k) == "tough" and not a.pub.is_empty() and not bool(a.pub.get("tough", true))
		var r := Rect2(c - Vector2(sz, sz) * 0.5, Vector2(sz, sz))
		stair(ci, r, cp, 1, INK)
		if used:
			dash_rect(ci, r, cp, cp, cp, BONE)
		else:
			stair_frame(ci, r, cp, 1, BONE)
		var gl := SD.kw_glyph(String(k), battle.pool)
		var gc: Color = BONE_SOFT if used else BONE
		if rot == 0.0:
			tc(ci, f_head, c, gl, 16, gc)
		else:
			ci.draw_set_transform(c, rot, Vector2.ONE)
			tc(ci, f_head, Vector2.ZERO, gl, 16, gc)
			ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		c += step
		n += 1


## 戴冠で強くなっている札：右上の角に小さな金の王冠。
func _crowned_mark(a, r: Rect2, cp: float) -> void:
	var cell := maxf(1.0, cp * 0.67)
	_crown_pix(a, Vector2(r.end.x - cp * 2.0 - 7.5 * cell, r.position.y + cp * 2.0 + 5.0 * cell), cell)


## x0〜x1 のあいだに、キーワードの1字の札を入るぶんだけ並べる（入らなければ出さない）。y_bottom は札の下の辺。
func _chips_between(a, x0: float, x1: float, cp: float, y_bottom: float) -> void:
	var kws: Array = kws_of(a)
	if kws.is_empty():
		return
	var cs := _chip(a)
	var cnt := mini(kws.size(), int((x1 - x0 + cp) / (cs + cp)))
	if cnt <= 0:
		return
	var tot := cnt * cs + (cnt - 1) * cp
	var cx := roundf((x0 + x1) * 0.5 - tot * 0.5 + cs * 0.5)
	kw_chips(a, a, Vector2(cx, y_bottom - cp - cs * 0.5), Vector2(cs + cp, 0), cs, cp, 0.0, cnt)


## 窓の下の辺に、キーワードの札を数字の札のあいだに並べる。入りきらなければ入るぶん（2つまで）＋残りは「+」。
func _unit_chips(a, s: Vector2, cp: float, dc: float, y_bottom: float) -> void:
	var kws: Array = kws_of(a)
	if kws.is_empty():
		return
	var cs := _chip(a)
	var st := stats_of(a)
	var room := s.x - cp * 8.0 - tag_size(str(maxi(0, int(st.atk))), cp, dc, "atk").x - tag_size(str(maxi(0, int(st.hp))), cp, dc, "hp").x
	var cnt := mini(kws.size(), maxi(1, int((room + cp) / (cs + cp))))
	var plus := 0.0
	if cnt < kws.size():
		plus = 10.0 + cp
		cnt = clampi(int((room - plus + cp) / (cs + cp)), 1, 2)
	var tot := cnt * cs + (cnt - 1) * cp + plus
	var x0 := roundf(-tot * 0.5 + cs * 0.5)
	var cy := y_bottom - cp - cs * 0.5
	kw_chips(a, a, Vector2(x0, cy), Vector2(cs + cp, 0), cs, cp, 0.0, cnt)
	if plus > 0.0:
		# 残りがある印：紺の細い板に「+」
		var px := x0 + (cnt - 1) * (cs + cp) + cs * 0.5 + cp
		a.draw_rect(Rect2(px, cy - 8.0 - cp, 10.0, 16.0 + cp * 2.0), INK)
		tc(a, f_head, Vector2(px + 5.0, cy), "+", 16, BONE)


## 場のユニットの名前の帯の高さ（字 16＋上下のすき間＋線1本）。
func _unit_name_h(a) -> float:
	return 16.0 + _cp(a) * 3.0


func _draw_unit(a, s: Vector2, u: float, cp: float, r: Rect2) -> void:
	var crowned: bool = not a.pub.is_empty() and bool(a.pub.get("crowned", false))
	var win: Rect2 = ink_window(a).rect
	var dc := _dc(a)
	_frame(a, r, cp, win)
	# 名前（いちばん上。左ぞろえ・1行。入らなければ「…」）と、その下の線
	var nh := _unit_name_h(a)
	a.draw_rect(Rect2(r.position.x + cp, win.position.y - cp, s.x - cp * 2.0, cp), BONE)
	var ny := r.position.y + cp * 2.0 + (nh - cp) * 0.5 - 1.0
	var name_w := s.x - cp * 6.0
	var sick: bool = not a.pub.is_empty() and bool(a.pub.get("sick", false)) and a.mine and battle.v_turn == battle.me and not kws_of(a).has("charge") and not a.tapped
	if sick:
		# 出したばかり（まだ攻撃できない）：名前の帯の右端に、反転の小さな札「準備」
		var stw := tw16("準備") + cp * 4.0
		var sr := Rect2(snap(Vector2(r.end.x - cp * 2.0 - stw, ny - 8.0 - cp), 1.0), Vector2(stw, 16.0 + cp * 2.0))
		stair(a, sr, cp, 1, BONE)
		tc(a, f_body, sr.get_center(), "準備", 16, INK)
		name_w -= stw + cp * 2.0
	tl(a, f_head, Vector2(r.position.x + cp * 3.0, ny), clip16(name_of(a), name_w), 16, BONE)
	if battle.hover == a:
		# 触れている場のユニット：枠の外にもう1本の細い線
		stair_frame(a, r.grow(cp * 2.0), cp, 1, BONE)
	if a.tapped and float(M.tap_rot) > 1.0:
		# 横倒し（いまは使わない。タップを90°にする見た目へ戻したとき用）：数字と印だけ立てて、画面で見て下の左右の角に置く
		if not a.ink():
			var tt := art_of(a)
			if tt != null:
				a.draw_texture_rect_region(tt, win, art_src(a, win.size.x / win.size.y, 0.1), Color(0.62, 0.62, 0.66))
		var st := stats_of(a)
		var sa := tag_size(str(maxi(0, int(st.atk))), cp, dc, "atk")
		var sh := tag_size(str(maxi(0, int(st.hp))), cp, dc, "hp")
		var ca := Vector2(r.end.x + cp - sa.y * 0.5, r.end.y - cp * 2.0 - sa.x * 0.5)
		var ch := Vector2(r.end.x + cp - sh.y * 0.5, r.position.y + cp * 2.0 + sh.x * 0.5)
		_stat_tags(a, r, cp, dc, -PI * 0.5, ca, ch)
		var cs := _chip(a)
		kw_chips(a, a, Vector2(r.position.x + cp * 3.0 + cs * 0.5, r.end.y - cp * 3.0 - cs * 0.5), Vector2(0, -(cs + cp)), cs, cp, -PI * 0.5, 3)
		if crowned:
			_crowned_mark(a, r, cp)
		return
	_art(a, win, 0.12)
	_stat_tags(a, r, cp, dc)
	if kws_of(a).is_empty():
		if body_of(a) != "":
			var dr := Rect2(Vector2(-cp, r.end.y - cp * 4.0), Vector2(cp * 2.0, cp * 2.0))
			a.draw_rect(dr.grow(cp), INK)
			a.draw_rect(dr, BONE)
	else:
		_unit_chips(a, s, cp, dc, win.end.y)
	if crowned:
		_crowned_mark(a, Rect2(r.position.x, win.position.y - cp * 2.0, s.x, s.y), cp)     # 名前の帯の下（窓の右上）


## 罠の組み：いちばん上に名前の帯、骨色の線、その下に窓（残り全部）。
func _trap_layout(a) -> Dictionary:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	var head := 16.0 + cp * 3.0 if s.x >= 80.0 else 0.0
	var line_y := r.position.y + cp + head
	var top := line_y + (cp * 2.0 if head > 0.0 else cp)
	var win := Rect2(r.position.x + cp * 2.0, top, s.x - cp * 4.0, r.end.y - cp * 2.0 - top)
	return {"win": win, "line_y": line_y, "name_y": r.position.y + cp + head * 0.5, "head": head}


func _draw_trap(a, s: Vector2, u: float, cp: float, r: Rect2) -> void:
	var lo := _trap_layout(a)
	var win: Rect2 = lo.win
	_frame(a, r, cp, win, true)
	_art(a, win, 0.15, Color(0.62, 0.62, 0.66))
	if float(lo.head) > 0.0:
		a.draw_rect(Rect2(r.position.x + cp * 2.0, float(lo.line_y), s.x - cp * 4.0, cp), BONE)
		tl(a, f_head, Vector2(r.position.x + cp * 3.0, float(lo.name_y)), clip16(name_of(a), s.x - cp * 6.0), 16, BONE)


## 小さな札の行（細い枠に 16px の言葉）。names は言葉の並び。戻り値は使った高さ（入らなければ「・」でつないで1行）。
func _labels_row(ci: CanvasItem, names: Array, c: Vector2, cp: float, max_w: float) -> float:
	if names.is_empty():
		return 0.0
	var h := 16.0 + cp * 3.0
	var ws: Array = []
	var total := 0.0
	for nm in names:
		var w := tw16(String(nm)) + cp * 4.0
		ws.append(w)
		total += w
	total += cp * 2.0 * (names.size() - 1)
	if total > max_w:
		tc(ci, f_head, c, clip16("・".join(names), max_w), 16, BONE)
		return h
	var x := roundf(c.x - total * 0.5)
	for i in names.size():
		var rr := Rect2(x, roundf(c.y - h * 0.5), ws[i], h)
		frame_box(ci, rr, cp, 1)
		tc(ci, f_head, rr.get_center(), String(names[i]), 16, BONE)
		x += float(ws[i]) + cp * 2.0
	return h


func _kw_names(a) -> Array:
	var names: Array = []
	for k in kws_of(a):
		names.append(SD.kw_name(String(k), battle.pool))
	return names


## 上の名前の帯：コストの札の大きさ・名前の書き始め（左ぞろえ）・縦の中心。dc はコストの数字の升。
func _head(a, dc: float) -> Dictionary:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	var cost := str(int(a.card.get("cost", 0)))
	var cs := tag_size(cost, cp, dc, "cost")
	var nx := roundf(r.position.x - cp + cs.x + cp * 2.0)
	return {"cs": cs, "nx": nx, "nw": r.end.x - cp * 3.0 - nx, "cy": r.position.y - cp + cs.y * 0.5, "h": cs.y - cp}


## 開いた札・見本の札の組み（窓の高さは文の量の残りで決める）。ink_window と描く側の両方が使う。
##   戻り: win（窓）, name（行の配列）, nfs（名前の字）, name_y（名前の1行目の中心）, line_y（名前の下の線）,
##         row（キーワード／種類の札の言葉）, row_y, body（行の配列）, body_top, lh（行送り）, band（数字の帯。無ければ空）
const OPEN_WIN_MIN := 0.35      # 開いた札の窓の高さの下限（札の高さに対して）
func _open_layout(a) -> Dictionary:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	var kind := String(a.card.get("kind", "m"))
	var big: bool = a.w >= 300.0
	var nfs := 32 if big else 16
	var nm := name_of(a)
	var hd := _head(a, cp)
	var nw: float = hd.nw
	var name_lines: Array = []
	if big and U.tsize(f_head, nm, 32).x + 2.0 > nw:
		name_lines = split_name(nm, maxi(2, int(nw / 32.0)))
		name_lines[0] = clip_n(String(name_lines[0]), 32, nw)
		name_lines[1] = clip_n(String(name_lines[1]), 32, nw)
	else:
		name_lines = [clip_n(nm, nfs, nw)]
	var line_h := float(nfs) * 1.15
	var head_h := maxf(float(hd.h), name_lines.size() * line_h + cp * 2.0)
	var row: Array = _kw_names(a)
	if kind != "m":
		row = [SD.kind_name(kind, battle.art_set)] + row
	var row_h := (16.0 + cp * 3.0 + cp * 2.0) if not row.is_empty() else 0.0
	var band_h := 0.0
	if kind == "m":
		band_h = tag_size("0", cp, cp, "hp").y + cp * 2.0
	var bw := s.x - cp * 6.0 - 8.0
	var body: Array = Array(U.wrap_text(f_body, 16, body_of(a), bw)) if body_of(a) != "" else []
	var lh := 22.0
	var bfs := 16
	# 大きい札（開いた手札・見本）は、効果の文も大きい字で。4行に収まる文だけ
	if big and not body.is_empty():
		var body32: Array = Array(U.wrap_text(f_body, 32, body_of(a), bw))
		if body32.size() <= 4:
			body = body32
			bfs = 32
			lh = 38.0
	var line_y := roundf(r.position.y + head_h)
	var top := line_y + cp * 2.0
	var bottom := r.end.y - cp * 2.0 - band_h
	var fixed := row_h + cp * 2.0
	var avail := bottom - top - fixed - body.size() * lh - (cp * 2.0 if not body.is_empty() else 0.0)
	var min_win := roundf(s.y * 0.40)
	var min_big := roundf(s.y * OPEN_WIN_MIN)      # 大きい字で読めるなら、窓をここまで縮めてよい
	if avail < min_big and bfs == 32:
		# 大きい字では窓が小さくなりすぎる：小さい字に戻す
		body = Array(U.wrap_text(f_body, 16, body_of(a), bw))
		bfs = 16
		lh = 22.0
		avail = bottom - top - fixed - body.size() * lh - (cp * 2.0 if not body.is_empty() else 0.0)
	if avail < min_win and bfs == 16:
		lh = 18.0
		avail = bottom - top - fixed - body.size() * lh - (cp * 2.0 if not body.is_empty() else 0.0)
	if avail < min_win:
		min_win = min_big      # 文を「…」で切るより先に、窓を縮める
	var win_h := roundf(maxf(avail, min_win))
	if avail < min_win:
		# それでも入らない：入るだけの行にして、最後を「…」
		var fit := maxi(1, int(floorf((bottom - top - fixed - win_h - cp * 2.0) / lh)))
		if body.size() > fit:
			body = body.slice(0, fit)
			body[fit - 1] = clip_n(String(body[fit - 1]) + "…", 16, bw)
	var win := Rect2(r.position.x + cp * 2.0, top, s.x - cp * 4.0, win_h)
	var y := win.end.y + cp * 2.0
	# 名前は上の帯の中で、コストの札と同じ高さを中心に（2行なら帯の真ん中）
	var name_y := roundf(float(hd.cy)) if name_lines.size() == 1 else roundf(r.position.y + head_h * 0.5 - line_h * 0.5)
	var row_y := roundf(y + row_h * 0.5) if row_h > 0.0 else y
	y += row_h
	var band := Rect2()
	if band_h > 0.0:
		band = Rect2(r.position.x + cp, r.end.y - cp - band_h, s.x - cp * 2.0, band_h)
	return {"win": win, "name": name_lines, "nfs": nfs, "name_y": name_y, "name_x": hd.nx, "lh_name": line_h, "line_y": line_y, "row": row, "row_y": row_y,
		"body": body, "bfs": bfs, "body_top": y + cp, "body_bottom": bottom, "lh": lh, "band": band}


## 長い名前を2行に分ける：助詞（の・を・に…）や中黒のあとで、2行の長さがいちばん釣り合う所。無ければ真ん中。
## （幅だけで折ると「ネオンのヤドク／ガエル」のように言葉の途中で切れる）
func split_name(nm: String, per_line: int) -> Array:
	var n := nm.length()
	if n <= per_line:
		return [nm]
	var best := -1
	var best_d := 999
	for i in range(1, n):
		if i > per_line or n - i > per_line:
			continue
		if "のをとにでがは・".contains(nm.substr(i - 1, 1)):
			var d := absi(i - (n - i))
			if d < best_d:
				best_d = d
				best = i
	if best < 0:
		best = mini(per_line, int(ceil(n / 2.0)))
	return [nm.substr(0, best), nm.substr(best)]


## 閉じた手札の組み：窓は札のほぼ全部、下に名前の帯（高さ 28）、そのあいだに骨色の線1本。
func _closed_band(a) -> Rect2:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	return Rect2(-s.x * 0.5 + cp, s.y * 0.5 - cp - 28.0, s.x - cp * 2.0, 28.0)


## 開いた札の本文の、行ごとの字の色（[] なら全部 骨色）。
func _body_cols(_a, _rows: Array) -> Array:
	return []


## 閉じた手札の効果の文（キーワードの名前の行＋本文）。
func _closed_text(a) -> String:
	var parts: Array = []
	var kn: Array = _kw_names(a)
	if not kn.is_empty():
		parts.append("・".join(kn))
	if body_of(a) != "":
		parts.append(body_of(a))
	return "\n".join(parts)


## 閉じた手札の組み（上から：名前の帯 → 骨色の線 → 窓（残り全部。最低 40%）→ 骨色の線 → 効果の文）。ink_window と描く側の両方が使う。
## 窓の高さは右どなりに隠れる幅（cover）に左右されないように、文の行数は「よく隠れる幅」を引いた幅で見積もる。
##   戻り: win, top_y（上の線）, name_y, name_x, line_y（窓の下の線の上端）, text_top, lines（予約した行数）, lh
func _closed_layout(a) -> Dictionary:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	var hd := _head(a, 3.0)
	var top_y := roundf(r.position.y + float(hd.h))
	var txt := _closed_text(a)
	var lh := 18.0
	# 窓の高さは全部の手札で同じ（文の量によらず3行ぶんを取る。列がでこぼこにならないように）
	var lines := 3
	var bottom := r.end.y - cp * 2.0
	var top := top_y + cp * 2.0
	var text_h := (lines * lh + cp * 3.0) if lines > 0 else 0.0
	var win_h := bottom - top - text_h
	var min_win := roundf(s.y * 0.40)
	if win_h < min_win:
		var fit := maxi(1, int(floorf((bottom - top - min_win - cp * 3.0) / lh)))
		lines = mini(lines, fit)
		text_h = lines * lh + cp * 3.0
		win_h = bottom - top - text_h
	win_h = roundf(win_h)
	var win := Rect2(r.position.x + cp * 2.0, top, s.x - cp * 4.0, win_h)
	return {"win": win, "top_y": top_y, "name_y": roundf(float(hd.cy)), "name_x": hd.nx, "line_y": win.end.y,
		"text_top": win.end.y + cp * 2.0, "lines": lines, "lh": lh, "has_text": txt != ""}


func _full_kind(a) -> String:
	# closed＝閉じた手札／small＝字を描かない小さな札（出す途中・公開で飛ぶ札）／open＝開いた手札・見本
	if String(a.mode) == "hand" and not a.open:
		return "closed"
	if a.w < 180.0:
		return "small"
	return "open"


func _draw_full(a, s: Vector2, u: float, cp: float, r: Rect2) -> void:
	var kind := String(a.card.get("kind", "m"))
	var crowned: bool = not a.pub.is_empty() and bool(a.pub.get("crowned", false))
	var win: Rect2 = ink_window(a).rect
	var dc := cp
	var unusable: bool = float(a.dim) >= 0.2
	_frame(a, r, cp, win)
	_art(a, win, 0.18)
	var cost := str(int(a.card.get("cost", 0)))
	match _full_kind(a):
		"small":
			if kind == "m":
				_stat_tags(a, r, cp, _dc(a))
		"closed":
			# 右どなりの札に隠れている幅（a.cover）を除いた「見えている幅」の中に、中身を組む
			# 上から：窓 → 骨色の線 → 名前（16px・1行）→ 効果の文（16px・行送り 18・最大4行）
			var lo := _closed_layout(a)
			var vis_r: float = r.end.x - clampf(float(a.cover), 0.0, s.x - cp * 10.0)
			var vis_w: float = vis_r - r.position.x
			var fg: Color = BONE_SOFT if unusable else BONE
			var line_y: float = lo.line_y
			# いちばん上：コストの右どなりから名前（左ぞろえ）、その下に骨色の線
			a.draw_rect(Rect2(r.position.x + cp, float(lo.top_y), s.x - cp * 2.0, cp), BONE)
			var nx: float = lo.name_x
			tl(a, f_head, Vector2(nx, float(lo.name_y)), clip16(name_of(a), vis_r - cp * 3.0 - nx), 16, fg)
			var nlines: int = lo.lines if bool(lo.has_text) else 0
			a.draw_rect(Rect2(r.position.x + cp, line_y, s.x - cp * 2.0, cp), BONE)
			if nlines > 0:
				var tw: float = vis_w - cp * 6.0
				var rows: Array = Array(U.wrap_text(f_body, 16, _closed_text(a), tw))
				if rows.size() > nlines:
					rows = rows.slice(0, nlines)
					rows[nlines - 1] = clip16(String(rows[nlines - 1]) + "…", tw)
				var lh: float = lo.lh
				var y: float = float(lo.text_top) + lh * 0.5 - cp
				for row in rows:
					tl(a, f_body, Vector2(r.position.x + cp * 3.0, y), String(row), 16, fg)
					y += lh
			if kind == "m":
				var st := stats_of(a)
				var sh := tag_size(str(maxi(0, int(st.hp))), cp, 3.0, "hp")
				var sa := tag_size(str(maxi(0, int(st.atk))), cp, 3.0, "atk")
				var hpc := Vector2(vis_r - cp * 2.0 - sh.x * 0.5, line_y - sh.y * 0.5)
				_stat_tags(a, r, cp, 3.0, 0.0, Vector2.INF, hpc, line_y, 0.0)
				if nlines == 0:
					var x0 := r.position.x + cp * 2.0 + sa.x + cp
					var x1 := hpc.x - sh.x * 0.5 - cp
					_chips_between(a, x0, x1, cp, line_y)
			else:
				var kn := SD.kind_name(kind, battle.art_set)
				var kw := tw16(kn) + cp * 4.0
				var kr := Rect2(win.position.x + cp, line_y - cp * 2.0 - 16.0 - cp * 3.0, kw, 16.0 + cp * 3.0)
				frame_box(a, kr, cp, 1)
				tc(a, f_head, kr.get_center(), kn, 16, BONE)
		_:
			var lo := _open_layout(a)
			var nfs: int = lo.nfs
			var ny: float = lo.name_y
			var nx2: float = lo.name_x
			for ln in lo.name:
				if nfs >= 32:
					tl_bold(a, f_head, Vector2(nx2, ny), String(ln), nfs, BONE)
				else:
					tl(a, f_head, Vector2(nx2, ny), String(ln), nfs, BONE)
				ny += float(lo.lh_name)
			a.draw_rect(Rect2(r.position.x + cp, float(lo.line_y), s.x - cp * 2.0, cp), BONE)
			if not (lo.row as Array).is_empty():
				_labels_row(a, lo.row, Vector2(0, float(lo.row_y)), cp, s.x - cp * 6.0)
			var lh: float = lo.lh
			var y: float = float(lo.body_top) + lh * 0.5
			var bcols: Array = _body_cols(a, lo.body)
			for bi in (lo.body as Array).size():
				tc(a, f_body, Vector2(0, y), String(lo.body[bi]), int(lo.get("bfs", 16)), bcols[bi] if bi < bcols.size() else BONE)
				y += lh
			var band2: Rect2 = lo.band
			if band2.size.y > 0.0:
				a.draw_rect(Rect2(band2.position.x + cp, band2.position.y, band2.size.x - cp * 2.0, maxf(1.0, roundf(cp * 0.5))), BONE)
				_stat_tags(a, r, cp, cp, 0.0, Vector2.INF, Vector2.INF, r.end.y - cp * 2.0, 0.0)
	var cdc := dc if _full_kind(a) != "closed" else 3.0
	var cs := tag_size(cost, cp, cdc, "cost")
	var cc := r.position + cs * 0.5 - Vector2(cp, cp)
	if _full_kind(a) == "closed" and battle != null and not (battle.my_turn() or battle.responding()):
		# 自分が動けない間：コストは枠だけ（中の数字は控えめ）
		var cr := Rect2(cc - cs * 0.5, cs)
		stair(a, cr, cp, 1, INK)
		stair_frame(a, cr, cp, 1, BONE_SOFT)
		pnum(a, cc, cost, cdc, BONE_SOFT)
	else:
		tag(a, cc, cost, cp, cdc, "cost")
	if crowned:
		_crowned_mark(a, r, cp)


## 裏：紺の札に骨色の枠、まんなかに小さなドットの王冠（骨色）。
func _draw_back(a, r: Rect2, cp: float) -> void:
	stair(a, r, cp, 1, INK)
	stair_frame(a, r, cp, 1, BONE)
	stair_frame(a, r.grow(-cp * 3.0), cp, 1, Color(BONE, 0.35))
	var cell := maxf(1.0, roundf(r.size.x / 30.0))
	_crown_pix(a, Vector2.ZERO, cell, 1.0, false, true)


# ================================================================ 名札
func plate_window(pl) -> Dictionary:
	var r := Rect2(-pl.box * 0.5, pl.box)
	if pl.is_me:
		# 低い名札（高さ 120）：窓 84（枠の線の内側に 1升のすき間）
		return {"rect": Rect2(r.position.x + 15.0, -42.0, 84.0, 84.0), "cy": 0.5, "zoom": 1.8}
	return {"rect": Rect2(r.position.x + 15.0, -34.0, 68.0, 68.0), "cy": 0.5, "zoom": 1.8}


func plate_art_style(pl, m: ShaderMaterial) -> void:
	m.set_shader_parameter("tint", Color.WHITE)
	m.set_shader_parameter("asleep", 0.0)
	var alive: bool = pl.alive()
	m.set_shader_parameter("duo", 0.0 if (pl.active and alive) else (1.0 if not alive else 0.6))
	m.set_shader_parameter("bit", 0.0)
	m.set_shader_parameter("dim", 0.0 if alive else 0.6)


## 名札の小さな行の印（3px の升。X＝線、.＝地で塗る（後ろの札を隠す）、空白＝塗らない）。
##   金＝縦の切れ目の硬貨（塗りつぶし。数字の 0 と見分ける）と、うしろにもう1枚の縁／手札＝扇に開いた3枚（まんなかが高い）／山札＝ずらして重ねた札（上の札に印）
const ICONS := {
	"gold": [".XXXXX.  ", "XXXXXXXX ", "XXX.XXX.X", "XXX.XXX.X", "XXX.XXX.X", "XXXXXXXX ", ".XXXXX.  "],
	"hand": ["   XXX   ", "XXXX.XXXX", "X.XX.XX.X", "X.XX.XX.X", "X.XX.XX.X", "X.XXXXX.X", "XXX   XXX"],
	"deck": ["XXXXX  ", "X...X  ", "X.X.XXX", "X...X X", "XXXXX X", "  X   X", "  XXXXX"],
}
const ICON_CELL := 3.0


## 小さなドットの印。p.x は左端、p.y は縦の真ん中。戻り値は幅。
func _icon(ci: CanvasItem, p: Vector2, kind: String, col: Color, bg: Color = INK) -> float:
	var rows: Array = ICONS.get(kind, ICONS.deck)
	var c := ICON_CELL
	var o := snap(Vector2(p.x, p.y - rows.size() * c * 0.5), 1.0)
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var ch := row[x]
			if ch == "X":
				ci.draw_rect(Rect2(o + Vector2(x, y) * c, Vector2(c, c)), col)
			elif ch == ".":
				ci.draw_rect(Rect2(o + Vector2(x, y) * c, Vector2(c, c)), bg)
	return float(String(rows[0]).length()) * c


## 名札の小さな行：金・手札・山札を、印＋数字で（区切りの点は使わず、間隔で分ける）。
func _plate_row(ci: CanvasItem, p: Vector2, pl, col: Color, bg: Color = INK) -> void:
	var x := p.x
	var vals := [["gold", int(pl.d.get("mana", 0))], ["hand", int(pl.d.get("hand", 0))], ["deck", int(pl.d.get("deck", 0))]]
	for i in vals.size():
		x += _icon(ci, Vector2(x, p.y), String(vals[i][0]), col, bg) + 6.0
		var t := str(int(vals[i][1]))
		var w := pnum_size(t, 3.0).x
		pnum(ci, snap(Vector2(x + w * 0.5, p.y), 1.0), t, 3.0, col)
		x += w + 18.0


func draw_plate(pl) -> void:
	var r := Rect2(-pl.box * 0.5, pl.box)
	var alive: bool = pl.alive()
	var big: bool = pl.is_me
	var S := 3.0
	var inv: bool = float(pl.flash) > 0.5
	var fg := INK if inv else BONE
	if pl.hl == "target":
		var g := 9.0 if pl.pulse() > 0.5 else 6.0
		dash_rect(pl, r.grow(g), S, S * 2.0, S * 2.0, BONE, float(int(float(pl._clock) * 8.0)) * S)
		if _show_target_tags():
			inv_tag(pl, Vector2(r.end.x - 120.0, r.position.y + 1.0), "対象", 16)
	var wd := plate_window(pl)
	var win: Rect2 = wd.rect
	var has_art: bool = pl.art != null and pl.art.visible
	# 箱：地は塗らない（当たった瞬間だけ骨色に反転）。窓の所は空けておく
	if inv:
		stair(pl, r, S, 2, BONE, win if has_art else Rect2())
	if alive:
		stair_frame(pl, r, S, 2, BONE)
		if pl.active:
			stair_frame(pl, r.grow(-S * 2.0), S, 1, fg)
	else:
		dash_rect(pl, r, S, S * 2.0, S * 2.0, BONE_SOFT)
	# 相棒の窓（角を欠いた枠の四角）。Ink の絵が無ければ、頭の1文字
	ring(pl, win, S, INK if not inv else BONE)
	stair_frame(pl, win.grow(S * 2.0), S, 1, fg)
	if not has_art:
		var glyph := "我" if pl.pid == battle.me else String(pl.pname).substr(0, 1)
		tc(pl, f_head, win.get_center(), glyph, 48, fg if alive else BONE_SOFT)
	elif not alive:
		dither_rect(pl, win, 12, INK2)
	# 体力（大きな自前の数字）の場所を先に決める
	var hp: int = maxi(0, pl.hp())
	var c := 7.0 if big else 6.0
	var ht := str(hp)
	var hw := pnum_size(ht, c)
	var hc := snap(Vector2(r.end.x - 20.0 - hw.x * 0.5, -14.0 if big else 0.0), 1.0)
	# 名前（32px）と小さな行
	var nx := win.end.x + 20.0
	var name_y := (-22.0 if big else -15.0)
	var nroom := hc.x - hw.x * 0.5 - 6.0 - nx
	var nfs := 32 if U.tsize(f_head, String(pl.pname), 32).x <= nroom else 16
	tl(pl, f_head, Vector2(nx, name_y), clip_n(String(pl.pname), nfs, nroom), nfs, fg if alive else BONE_SOFT)
	if not alive:
		var nw := U.tsize(f_head, String(pl.pname), nfs).x
		pl.draw_rect(Rect2(snap(Vector2(nx - 3.0, name_y - 1.0)), Vector2(nw + 6.0, 3.0)), BONE)
	_plate_row(pl, Vector2(nx + 1.0, (28.0 if big else 22.0)), pl, fg if alive else BONE_SOFT, BONE if inv else INK)
	# 体力：7以下は反転で点滅（2段）
	# 7以下は反転したまま。点滅は3以下だけ（2段・1.2秒周期）
	var blink: bool = pl.danger() and (hp > 3 or fmod(float(pl._clock), 1.2) < 0.6)
	# 体力が変わった瞬間（0.25秒）：数字の所だけ反転して、1升弾む（名札ごと反転している間は重ねない）
	var clk := float(pl._clock)
	if int(pl.get_meta("hp_last", hp)) != hp:
		pl.set_meta("hp_t", clk)
	pl.set_meta("hp_last", hp)
	var since := clk - float(pl.get_meta("hp_t", -9.0))
	var pop := since >= 0.0 and since < 0.25
	if inv:
		pl.set_meta("fl_t", clk)
	# 顔に当たって名札ごと反転した直後（0.4秒）は、数字だけの反転を重ねない（弾むだけ）
	var after_flash := clk - float(pl.get_meta("fl_t", -9.0)) < 0.4
	if pop:
		pl.set_process(true)
		if inv or after_flash:
			if since < 0.12:
				hc.y -= c
		else:
			blink = not blink if since < 0.12 else blink
			if since < 0.12:
				hc.y -= c
	if blink:
		stair(pl, Rect2(hc - hw * 0.5 - Vector2(S * 2.0, S * 2.0), hw + Vector2(S * 4.0, S * 4.0)), S, 1, fg)
	pnum(pl, hc, ht, c, (BONE if inv else INK) if blink else fg)
	# 手番：反転の小さな札
	if pl.active and alive:
		var tc := Vector2(r.end.x - 56.0, r.position.y - 3.0) if big else Vector2(r.end.x - 56.0, r.position.y + 1.0)
		var since_t := float(Time.get_ticks_msec() - _turn_ms) / 1000.0
		if since_t >= 1.0 or fmod(since_t * 4.0, 1.0) < 0.55:
			inv_tag(pl, tc, "手番", 16)
	if alive and bool(pl.d.get("safe", false)):
		inv_tag(pl, Vector2(r.end.x - 56.0, r.end.y + 2.0), "休戦", 16)
	if String(pl.note) != "":
		inv_tag(pl, Vector2(0, r.end.y + 26.0), String(pl.note), 16)


## 網で沈める（4×4・3px）。
func dither_rect(ci: CanvasItem, r: Rect2, level: int, col: Color) -> void:
	var t := dither_tex(level)
	var y := r.position.y
	while y < r.end.y:
		var hh := minf(12.0, r.end.y - y)
		ci.draw_texture_rect_region(t, Rect2(r.position.x, y, r.size.x, hh), Rect2(0, 0, r.size.x, hh), col)
		y += 12.0


# ================================================================ レガリア
## 升目の王冠。c は真ん中、cell は1升の大きさ。bone＝骨色の一色（裏の王冠）。
func _crown_pix(ci: CanvasItem, c: Vector2, cell: float, a: float = 1.0, outline: bool = true, bone: bool = false) -> void:
	var rows := CROWN_PIX.size()
	var cols := String(CROWN_PIX[0]).length()
	var o := c - Vector2(cols, rows) * cell * 0.5
	if outline:
		for y in rows:
			var row: String = CROWN_PIX[y]
			for x in cols:
				if row[x] != ".":
					ci.draw_rect(Rect2(o + Vector2(x - 1, y - 1) * cell, Vector2(cell * 3.0, cell * 3.0)), Color(INK2, a))
	for y in rows:
		var row2: String = CROWN_PIX[y]
		for x in cols:
			var ch := row2[x]
			if ch == ".":
				continue
			var col := GOLD
			match ch:
				"D":
					col = GOLD_D
				"W":
					col = GOLD_L
				"K":
					col = INK2
			if bone:
				col = BONE if ch != "K" else INK
			ci.draw_rect(Rect2(o + Vector2(x, y) * cell, Vector2(cell, cell)), Color(col, a))


func draw_crown(cr) -> void:
	var s: float = cr.size
	var t: float = cr.clock
	var hot: float = cr.glow
	var cell := maxf(3.0, roundf(s / 24.0))
	if hot > 0.3:
		# 誰かが倒れそうなとき：金の小さな四角が4つ回る（3px ずつ段を踏む）
		for i in 4:
			var ang := t * 1.2 + TAU * float(i) / 4.0
			var p := snap(Vector2(cos(ang) * s * 0.72, sin(ang) * s * 0.44))
			if fmod(t * 2.0 + float(i) * 0.5, 1.0) < 0.7:
				cr.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), GOLD)
	_crown_pix(cr, Vector2.ZERO, cell)
	# 刻印：小さな金の四角
	var seals: Array = cr.seals
	for i in seals.size():
		var c2 := snap(Vector2(cell * 7.5 + 20.0 + i * 30.0, cell))
		var sr := Rect2(c2 - Vector2(12, 12), Vector2(24, 24))
		stair(cr, sr, 3.0, 1, GOLD)
		tc(cr, f_head, c2, SD.name_of(String(seals[i]), battle.art_set).substr(0, 1), 16, INK2)


func crown_offset(pl) -> Vector2:
	# 名札の左上の角の上（相棒の窓の上の辺に少しかかる）
	if pl.is_me:
		return Vector2(-pl.box.x * 0.5 + 66.0, -pl.box.y * 0.5 - 6.0)
	return Vector2(-pl.box.x * 0.5 + 49.0, -pl.box.y * 0.5 - 2.0)


# ================================================================ 卓
func draw_table(ci: CanvasItem) -> void:
	if _intro:
		return
	var sz: Vector2 = battle.sz
	var n: int = battle.n
	for k in n - 1:
		var z: Rect2 = L.zone(sz, n, k)
		var pid: int = (battle.me + 1 + k) % n
		var on: bool = pid == battle.v_turn
		var mat := Rect2(snap(Vector2(z.position.x + 3.0, 12.0)), snap(Vector2(z.size.x - 6.0, 315.0)))
		if on:
			_zone_on(ci, mat, BONE_SOFT, true)
		else:
			_zone_open(ci, mat, Color(BONE, 0.32))
	var my := L.my_units_y(sz)
	var mine := Rect2(snap(Vector2(sz.x * 0.5 - 519.0, my - 138.0)), Vector2(1038, 276))
	var on_me: bool = battle.v_turn == battle.me
	var dragging: bool = not battle.sel.is_empty() and String(battle.sel.get("kind", "")) == "card"
	if dragging:
		# つかんだ札の置き場：手札の中に、その札の形の点線を残す（どこから持ってきたかが分かるように）
		var si := int(battle.sel.get("i", -1))
		var slots: Array = battle._hand_slots(-1)
		if si >= 0 and si < slots.size():
			var hw: float = float(M.hand_w)
			var sp: Vector2 = slots[si].pos
			dash_rect(ci, Rect2(snap(sp - Vector2(hw, hw * L.RATIO) * 0.5), snap(Vector2(hw, hw * L.RATIO))), 3.0, 6.0, 6.0, BONE_SOFT)
		if battle.drop_hot:
			stair_frame(ci, mine, 3.0, 2, BONE)
			stair_frame(ci, mine.grow(-6.0), 3.0, 1, BONE)
		else:
			dash_rect(ci, mine, 3.0, 6.0, 6.0, BONE)
		tc(ci, f_head, Vector2(mine.get_center().x, mine.position.y + 30.0), "ここで放すと出る" if battle.drop_hot else "卓へ運ぶ", 32, BONE)
	elif on_me:
		_zone_on(ci, mine, BONE)
	else:
		dash_rect(ci, mine, 3.0, 6.0, 6.0, Color(BONE, 0.32))
	_draw_trap_slots(ci)


## 手番の人の区画：実線。手番が替わった直後の 0.3 秒は、点線の上に実線が左上から時計回りに描かれていく（升単位）。
func _zone_on(ci: CanvasItem, r: Rect2, col: Color, open_top: bool = false) -> void:
	var e := float(Time.get_ticks_msec() - _turn_ms) / 300.0
	if open_top:
		# 相手の区画：上は開けたまま、左右と下を実線に（替わった直後は下から順に描いていく）
		_zone_open(ci, r, Color(BONE, 0.32))
		var f := clampf(e, 0.0, 1.0)
		var t := 3.0
		var hgt := r.size.y
		var tot := hgt * 2.0 + r.size.x
		var left := floorf(tot * f / 3.0) * 3.0
		var lh := minf(left, hgt)
		ci.draw_rect(Rect2(r.position.x, r.end.y - lh, t, lh), col)
		left -= lh
		if left > 0.0:
			var bw := minf(left, r.size.x)
			ci.draw_rect(Rect2(r.position.x, r.end.y - t, bw, t), col)
			left -= bw
		if left > 0.0:
			var rh := minf(left, hgt)
			ci.draw_rect(Rect2(r.end.x - t, r.end.y - rh, t, rh), col)
		return
	if e >= 1.0:
		stair_frame(ci, r, 3.0, 2, col)
		return
	dash_rect(ci, r, 3.0, 6.0, 6.0, Color(BONE, 0.32))
	_trace_rect(ci, r, clampf(e, 0.0, 1.0), 3.0, col)


## 上の辺のない点線の区画（左右と下）。
func _zone_open(ci: CanvasItem, r: Rect2, col: Color) -> void:
	dash_line(ci, Vector2(r.position.x, r.position.y + 60.0), Vector2(r.position.x, r.end.y), 3.0, 6.0, 6.0, col)
	dash_line(ci, Vector2(r.end.x - 3.0, r.position.y + 60.0), Vector2(r.end.x - 3.0, r.end.y), 3.0, 6.0, 6.0, col)
	dash_line(ci, Vector2(r.position.x, r.end.y - 3.0), Vector2(r.end.x, r.end.y - 3.0), 3.0, 6.0, 6.0, col)


## 四角の縁を、左上から時計回りに frac だけ描く（太さ t、升 3px にそろえる）。
func _trace_rect(ci: CanvasItem, r: Rect2, frac: float, t: float, col: Color) -> void:
	var per := (r.size.x + r.size.y) * 2.0
	var left := floorf(per * frac / 3.0) * 3.0
	var pts := [r.position, Vector2(r.end.x - t, r.position.y), Vector2(r.end.x - t, r.end.y - t), Vector2(r.position.x, r.end.y - t), r.position]
	for i in 4:
		var c0: Vector2 = pts[i]
		var c1: Vector2 = pts[i + 1]
		var sl := c0.distance_to(c1)
		var use := minf(sl, left)
		if use <= 0.0:
			break
		var e2 := c0 + (c1 - c0).normalized() * use
		ci.draw_rect(Rect2(Vector2(minf(c0.x, e2.x), minf(c0.y, e2.y)), Vector2(absf(e2.x - c0.x) + t, absf(e2.y - c0.y) + t)), col)
		left -= sl


# ================================================================ 案内・ボタン
## まんなかの見出し（題と下の1行）の字の四角。見出しが出ていなければ空。
func _guide_text_rect() -> Rect2:
	var gd: Dictionary = battle.guide
	var title := String(gd.get("title", ""))
	if title == "" or String(gd.get("kind", "")) == "block" or (_guide_hid and Time.get_ticks_msec() < _ban_ms):
		return Rect2()
	var c: Vector2 = L.guide_pos(battle.sz)
	var w := maxf(U.tsize(f_head, title, 48).x + 12.0, U.tsize(f_body, String(gd.get("sub", "")), 16).x)
	return Rect2(c.x - w * 0.5 - 6.0, c.y - 54.0, w + 12.0, 92.0)


## 帯・題字が出ている間は案内を描かない（ms 先まで）。
func _hide_guide(ms: int) -> void:
	_ban_ms = maxi(_ban_ms, Time.get_ticks_msec() + ms)
	if not _guide_hid:
		_guide_hid = true
		if battle.w_guide != null:
			battle.w_guide.queue_redraw()


func draw_guide(ci: CanvasItem) -> void:
	if _guide_hid and Time.get_ticks_msec() < _ban_ms:
		return
	var gd: Dictionary = battle.guide
	if String(gd.get("title", "")) == "":
		_draw_other_turn(ci)
		return
	var c: Vector2 = snap(L.guide_pos(battle.sz))
	var kind := String(gd.get("kind", ""))
	if kind == "block":
		var r: Rect2 = L.prompt_rect(battle.sz)
		var head := String(gd.get("head", ""))
		if head != "":
			# J1 の形：太い見出し（32）、だれが（16）、どうするか（16）
			r = Rect2(snap(r.position + Vector2(0, -12)), snap(r.size + Vector2(0, 24)))
			frame_box(ci, r, 3.0, 2)
			var cx := r.get_center().x
			tc_bold(ci, f_head, Vector2(cx, r.position.y + 34.0), clip_n(head, 32, r.size.x - 48.0), 32, BONE)
			tc(ci, f_body, Vector2(cx, r.position.y + 72.0), clip16(String(gd.get("who", "")), r.size.x - 48.0), 16, BONE)
			tc(ci, f_body, Vector2(cx, r.position.y + 100.0), clip16(String(gd.get("sub", "")), r.size.x - 48.0), 16, BONE_SOFT)
			return
		r = Rect2(snap(r.position), snap(r.size))
		frame_box(ci, r, 3.0, 2)
		tfit(ci, f_head, r.get_center() + Vector2(0, -18), String(gd.title), 32, r.size.x - 48.0, BONE)
		tfit(ci, f_body, r.get_center() + Vector2(0, 24), String(gd.get("sub", "")), 16, r.size.x - 48.0, BONE)
		return
	# 見出しは 48px（字の1画素＝3px。卓の線の升と同じ太さにそろう）。左右を細い線ではさむ
	var title := String(gd.title)
	var tw := U.tsize(f_head, title, 48).x
	tc_bold(ci, f_head, c + Vector2(0, -22), title, 48, BONE)
	for sgn in [-1.0, 1.0]:
		var x0: float = c.x + sgn * (tw * 0.5 + 36.0)
		var x1: float = x0 + sgn * 150.0
		ci.draw_rect(Rect2(snap(Vector2(minf(x0, x1), c.y - 23.0)), Vector2(150, 3)), BONE)
	tc(ci, f_body, c + Vector2(0, 28), String(gd.get("sub", "")), 16, BONE_SOFT)


## 相手の手番の間：まんなかに、だれの番か（自分の手番の 48px・実線と、32px・点線で形を分ける）。
func _draw_other_turn(ci: CanvasItem) -> void:
	if not battle.result.is_empty() or battle.g == null or bool(battle.g.get("over")):
		return
	var pid: int = battle.v_turn
	if pid < 0 or pid == battle.me:
		return
	if (battle.pending != null and is_instance_valid(battle.pending)) or not battle._atk.is_empty():
		return
	var c: Vector2 = snap(L.guide_pos(battle.sz))
	var title := "%sの手番" % String(battle._nm(pid))
	var tw := U.tsize(f_head, title, 32).x
	tc_bold(ci, f_head, c + Vector2(0, -16), title, 32, BONE)
	for sgn in [-1.0, 1.0]:
		var x0: float = c.x + sgn * (tw * 0.5 + 30.0)
		var x1: float = x0 + sgn * 120.0
		dash_line(ci, snap(Vector2(minf(x0, x1), c.y - 17.0)), snap(Vector2(maxf(x0, x1), c.y - 17.0)), 3.0, 6.0, 6.0, BONE)
	if int(battle.v_round) > 0:
		tc(ci, f_body, c + Vector2(0, 22), "%d 周目" % int(battle.v_round), 16, BONE_SOFT)


func _btn_plate(ci: CanvasItem, r: Rect2, S: float, go: bool) -> void:
	stair(ci, r, S, 2, INK)
	stair_frame(ci, r, S, 2, BONE)
	if go:
		stair_frame(ci, r.grow(-S * 2.0), S, 1, BONE)


func draw_end_button(ci: CanvasItem) -> void:
	if _intro:
		return
	var b: Dictionary = battle.btn
	var r0: Rect2 = b.rect
	var st := String(b.state)
	# 押した瞬間は、押した結果で「待ち」に替わっていても、押しこんだ姿を見せる
	var down: bool = bool(b.get("down", false))
	if down:
		st = "go"
	var hov: bool = (bool(b.hover) or down) and st != "wait"
	var S := 3.0
	var r := Rect2(snap(r0.position + Vector2(18, 16)), snap(r0.size - Vector2(18, 32)))
	var sub := String(b.sub)
	if st == "wait":
		dash_rect(ci, r, S, S * 2.0, S * 2.0, BONE_SOFT)
		tfit(ci, f_head, r.get_center() + Vector2(0, -10 if sub != "" else 0), String(b.label), 32, r.size.x - 24.0, BONE_SOFT)
		if sub != "":
			tc(ci, f_body, r.get_center() + Vector2(0, 22), sub, 16, BONE_SOFT)
		return
	if hov:
		# 触れている：1升沈んで反転。押した瞬間（down）はもう1升沈む
		r.position.y += S * (2.0 if down else 1.0)
		stair(ci, r, S, 2, BONE)
	else:
		_btn_plate(ci, r, S, st == "go")
	var fg := INK if hov else BONE
	var big := U.up      # スマホ：字を大きく
	tc_bold(ci, f_head, r.get_center() + Vector2(0, (-18 if big else -10) if sub != "" else 0), clip_n(String(b.label), 48 if big else 32, r.size.x - 28.0), 48 if big else 32, fg)
	if sub != "":
		tc(ci, f_body, r.get_center() + Vector2(0, 36 if big else 22), sub, 24 if big else 16, Color(fg, 0.6))


func draw_deck(ci: CanvasItem) -> void:
	if _intro:
		return
	var n := int(battle.vp[battle.me].get("deck", 0)) if battle.me < battle.vp.size() else 0
	_deck_stack(ci, L.deck_pos(battle.sz) + Vector2(0, 4), n)     # 4 下げる（左の見本の札の影と重ならない）


## 山札の形（札の裏を重ねて、下に枚数と「山札」）。対戦の山札と、ドラフトの終わりに集める山で同じ形。
func _deck_stack(ci: CanvasItem, at: Vector2, n: int) -> void:
	var p: Vector2 = snap(at)
	var s := Vector2(48, 66)
	var base := snap(p - s * 0.5 - Vector2(0, 18))
	if n <= 0:
		dash_rect(ci, Rect2(base, s), 3.0, 6.0, 6.0, BONE_SOFT)
	else:
		# 札の裏（細い枠＋小さな骨色の王冠）を、1升ずつずらして重ねる（残り5枚以下は2枚）
		var layers := 3 if n > 5 else 2
		for k in range(layers - 1, -1, -1):
			var rr := Rect2(base + Vector2(k * 3.0, -k * 3.0), s)
			frame_box(ci, rr, 3.0, 1)
			if k == 0:
				_crown_pix(ci, rr.get_center(), 2.0, 1.0, false, true)
	var ny := base.y + s.y + 16.0
	pnum(ci, snap(Vector2(p.x, ny + 3.0), 1.0), str(n), 3.0, BONE)
	tc(ci, f_body, Vector2(p.x, ny + 28.0), "山札", 16, BONE_SOFT)


func draw_log(ci: CanvasItem) -> void:
	if _intro:
		return
	var r: Rect2 = L.log_rect(battle.sz)
	var lines: Array = battle.log_lines
	if lines.is_empty():
		return     # 行が無いうちは、見出しも線も出さない
	# 下は自分の罠の置き場の上まで（罠と重ねない）
	r.size.y = minf(r.size.y, my_trap_top() - 18.0 - r.position.y)
	# 見出し：反転の小さな札「記録」と細い線1本
	var hr := inv_tag(ci, Vector2(r.position.x + 7.0 + (tw16("記録") + 18.0) * 0.5, r.position.y + 14.0), "記録", 16)
	ci.draw_rect(Rect2(snap(Vector2(hr.end.x + 9.0, hr.get_center().y - 1.0)), snap(Vector2(r.end.x - hr.end.x - 12.0, 3.0))), BONE_SOFT)
	var top := hr.end.y + 12.0
	# 新しい方から7件（入るだけ）を選んで、見出しのすぐ下から古い順に並べる（いちばん新しいのがいちばん下）
	var picked: Array = []
	var used := 0.0
	var i := lines.size() - 1
	while i >= 0 and picked.size() < 7:
		var ln: Dictionary = lines[i]
		var rows := U.wrap_text(f_body, 16, String(ln.text), r.size.x - 26.0)
		var h := rows.size() * 21.0 + 5.0
		if used + h > r.end.y - 14.0 - top:
			break
		picked.append([rows, picked.size()])
		used += h
		i -= 1
	var y := top + 8.0
	for k in range(picked.size() - 1, -1, -1):
		var rows2: PackedStringArray = picked[k][0]
		var shown: int = picked[k][1]
		# いちばん新しい1件は骨色、次の3件は控えめ、残りは薄く
		var a := 1.0 if shown < 1 else (0.6 if shown < 4 else 0.35)
		for j2 in rows2.size():
			tl(ci, f_body, Vector2(r.position.x + 20.0, y), rows2[j2], 16, Color(BONE, a))
			if j2 == 0:
				ci.draw_rect(Rect2(snap(Vector2(r.position.x + 7.0, y - 2.0)), Vector2(6, 6)), Color(BONE, a))
			y += 21.0
		y += 5.0


func draw_glossary(ci: CanvasItem, entries: Array, r: Rect2) -> void:
	var y := roundf(r.position.y)
	var more := 0
	if entries.size() > 2:
		# 2つまで。3つ目からは「ほか N」だけ
		more = entries.size() - 2
		entries = entries.slice(0, 2)
	for e in entries:
		var rows := U.wrap_text(f_body, 16, String(e[1]), r.size.x - 30.0)
		var h := 48.0 + rows.size() * 22.0
		var box := Rect2(snap(Vector2(r.position.x, y)), snap(Vector2(r.size.x, h)))
		frame_box(ci, box, 3.0, 1)
		# 吹き出しの題は反転の札
		var tw := U.tsize(f_head, String(e[0]), 16).x + 18.0
		inv_tag(ci, box.position + Vector2(15.0 + tw * 0.5, 22.0), String(e[0]), 16)
		var yy := box.position.y + 48.0
		for row in rows:
			tl(ci, f_body, Vector2(box.position.x + 15.0, yy), row, 16, BONE)
			yy += 22.0
		y += h + 9.0
	if more > 0:
		tl(ci, f_body, Vector2(roundf(r.position.x + 6.0), y + 8.0), "ほか %d" % more, 16, BONE_SOFT)


func draw_toast(ci: CanvasItem, text: String, alpha: float) -> void:
	if text == "" or alpha <= 0.0:
		return
	if alpha < 0.3 and fmod(alpha * 20.0, 1.0) < 0.5:
		return
	var c := snap(Vector2(battle.sz.x * 0.5, L.hand_y(battle.sz) - 200.0))
	var w := U.tsize(f_body, text, 16).x + 48.0
	var r := Rect2(snap(c - Vector2(w * 0.5, 22)), snap(Vector2(w, 45)))
	frame_box(ci, r, 3.0, 1)
	tc(ci, f_body, r.get_center(), text, 16, BONE)


## 矢印：四角の点が流れる点線＋四角を積んだ矢じり。狙えない先は点をまばらに。
func draw_arrow(ci: CanvasItem, ar: Dictionary) -> void:
	var a: Vector2 = ar.from
	var b: Vector2 = ar.to
	if a.distance_to(b) < 30.0:
		return
	var ok: bool = bool(ar.get("ok", true))
	var col: Color = BONE if ok else BONE_SOFT
	var mid := (a + b) * 0.5 + Vector2(0, -minf(130.0, a.distance_to(b) * 0.2))
	var pts := PackedVector2Array()
	var steps := 48
	for i in steps + 1:
		var t := float(i) / steps
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	var dir := (pts[steps] - pts[steps - 3]).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var total := 0.0
	var lens: Array = [0.0]
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
		lens.append(total)
	var gap := 15.0 if ok else 33.0
	var phase := floorf(fmod(float(ar.get("t", 0.0)) * 2.4, 1.0) * gap / 3.0) * 3.0 if ok else 0.0
	var d := 20.0 + phase
	var j := 1
	var sq := 6.0
	var avoid := _arrow_avoid(ar)
	while d < total - 34.0:
		while j < lens.size() - 1 and float(lens[j]) < d:
			j += 1
		var l0: float = lens[j - 1]
		var l1: float = lens[j]
		var p: Vector2 = snap(pts[j - 1].lerp(pts[j], (d - l0) / maxf(0.001, l1 - l0)))
		if not _in_any(avoid, p):
			ci.draw_rect(Rect2(p - Vector2(sq * 0.5 + 3.0, sq * 0.5 + 3.0), Vector2(sq + 6.0, sq + 6.0)), INK2)
			ci.draw_rect(Rect2(p - Vector2(sq * 0.5, sq * 0.5), Vector2(sq, sq)), col)
		d += gap
	# 見込みの字：反転の札にして、矢の先の近くで、狙う札・名札に重ならない側へ（土台は描かない＝draws_arrow_note）
	var nt := String(ar.get("note", ""))
	if nt != "":
		var at: Vector2 = ar.get("anchor", b)
		# 相手の側なら、相手のユニットの列のすぐ下のすき間。自分の側なら、狙う札の上
		var below: bool = at.y < battle.sz.y * 0.4
		var ty: float = L.opp_units_y(battle.sz) + L.OPP_W * L.RATIO * 0.5 + 18.0 if below else at.y - 132.0
		var tpos := Vector2(clampf(at.x, 160.0, battle.sz.x - 160.0), ty)
		inv_tag(ci, tpos, nt, 16)
	var hs := 6.0
	if not ok:
		# 狙えない先：矢じりのかわりに、四角で組んだ「×」（絵の上の灰色の塊に見えないように）
		var xs: Array = []
		for i in range(-3, 4):
			xs.append(snap(b + Vector2(i * hs, i * hs)))
			xs.append(snap(b + Vector2(i * hs, -i * hs)))
		for p0 in xs:
			ci.draw_rect(Rect2(p0 - Vector2(hs * 0.5 + 3.0, hs * 0.5 + 3.0), Vector2(hs + 6.0, hs + 6.0)), INK2)
		for p1 in xs:
			ci.draw_rect(Rect2(p1 - Vector2(hs * 0.5, hs * 0.5), Vector2(hs, hs)), BONE)
		return
	var head: Array = []
	for i in 5:
		for k in range(-i, i + 1):
			head.append(snap(b - dir * (float(i) * hs + 2.0) + nrm * (float(k) * hs)))
	for p2 in head:
		ci.draw_rect(Rect2(p2 - Vector2(hs * 0.5 + 3.0, hs * 0.5 + 3.0), Vector2(hs + 6.0, hs + 6.0)), INK2)
	for p3 in head:
		ci.draw_rect(Rect2(p3 - Vector2(hs * 0.5, hs * 0.5), Vector2(hs, hs)), col)


## 矢の点を打たない所：見出しの字・問いかけの箱・攻撃してきた札（攻撃の矢の元）・自分の場の札（名前と数字を横切らない）。
func _arrow_avoid(ar: Dictionary) -> Array:
	var out: Array = []
	var gr := _guide_text_rect()
	if gr.size.x > 0.0:
		out.append(gr)
	if String(battle.guide.get("kind", "")) == "block":
		out.append(L.prompt_rect(battle.sz).grow_individual(6, 18, 6, 18))
	if String(ar.get("kind", "")) == "threat":
		for u in battle.units:
			var a = battle.units[u]
			if not is_instance_valid(a) or a.gone:
				continue
			if a.mine or a.position.distance_to(ar.from) < 2.0:
				var cs: Vector2 = a.size() * a.scale.x
				out.append(Rect2(a.position - cs * 0.5, cs).grow(10.0))
	return out


func _in_any(rs: Array, p: Vector2) -> bool:
	for r in rs:
		if (r as Rect2).has_point(p):
			return true
	return false


# ================================================================ 演出
func _snap_font(size: int) -> int:
	if size >= 40:
		return 48
	if size >= 22:
		return 32
	return 16


func draw_fx(ci: CanvasItem, it: Dictionary) -> void:
	var k := float(it.t) / float(it.dur)
	var p: Vector2 = it.get("pos", Vector2.ZERO)
	var col: Color = it.get("col", BONE)
	var sd := int(it.seed)
	match String(it.kind):
		"num":
			# 大きなドットの数字：最初の一瞬だけ1段大きく、3px ずつ上がり、最後は点滅して消える
			var c := maxf(3.0, roundf(float(it.get("size", 46)) / 8.0))
			if k < 0.08:
				c += 2.0
			elif k < 0.14:
				c += 1.0
			if k > 0.8 and fmod(k * 24.0, 1.0) < 0.5:
				return
			var rise := floorf((1.0 - pow(1.0 - k, 2.0)) * 30.0 / 3.0) * 3.0
			var dir := float(it.get("dir", -1.0))
			var q := p + Vector2(0, rise * dir)
			# 画面の端で切れないように、数字の大きさのぶん内側へ
			var nsz := pnum_size(String(it.text), c) + Vector2(c * 2.0, c * 2.0)
			q.x = clampf(q.x, nsz.x * 0.5 + 6.0, battle.sz.x - nsz.x * 0.5 - 6.0)
			q.y = clampf(q.y, nsz.y * 0.5 + 6.0, battle.sz.y - nsz.y * 0.5 - 6.0)
			pnum(ci, snap(q), String(it.text), c, col, INK2)
		"numtag":
			# ユニットへの数字：骨色の板に紺の大きな数字。ぽんと出て 0.5 秒止まり、2段で点滅して消える
			if k > 0.72 and fmod(k * 20.0, 1.0) < 0.5:
				return
			var c4 := 5.0 if k < 0.08 else 4.0
			var tsz4 := pnum_size(String(it.text), c4) + Vector2(c4 * 4.0, c4 * 4.0)
			var ua = it.get("unit", null)
			if ua != null and is_instance_valid(ua) and not ua.gone:
				# 出ている間は、その札の右上に付いて動く
				p = _unit_corner(ua) + (it.get("off", Vector2.ZERO) as Vector2)
				it["pos"] = p
			var q4 := snap(p, 1.0)
			var tr4 := Rect2(q4 - tsz4 * 0.5, tsz4)
			stair(ci, tr4.grow(3.0), 3.0, 1, INK2)
			stair(ci, tr4, 3.0, 1, BONE)
			pnum(ci, q4, String(it.text), c4, INK)
		"stamp":
			# 反転の札がぽんと出る
			var fs := _snap_font(int(it.get("size", 24)))
			if k > 0.82 and fmod(k * 24.0, 1.0) < 0.5:
				return
			var tw := U.tsize(f_head, String(it.text), fs).x + 24.0 + (6.0 if k < 0.06 else 0.0)
			var th := fs + 18.0 + (6.0 if k < 0.06 else 0.0)
			var box := Rect2(snap(p - Vector2(tw, th) * 0.5), snap(Vector2(tw, th)))
			if col == GOLD:
				stair(ci, box, 3.0, 1, GOLD)
				tc(ci, f_head, box.get_center(), String(it.text), fs, INK2)
			else:
				stair(ci, box.grow(3.0), 3.0, 1, INK2)
				stair(ci, box, 3.0, 1, BONE)
				tc(ci, f_head, box.get_center(), String(it.text), fs, INK)
		"burst":
			# 四角のかけら（大きさは段を踏んで小さくなる）
			var cnt := int(it.get("n", 9))
			var e := 1.0 - pow(1.0 - k, 3.0)
			for i in cnt:
				var ang := TAU * (float(i) + U.hash01(sd + i)) / cnt
				var dd := Vector2(cos(ang), sin(ang))
				var dist := float(it.get("r", 70.0)) * (0.35 + 0.65 * U.hash01(sd * 3 + i)) * e
				var q := snap(p + dd * dist + Vector2(0, 40.0 * k * k))
				var lv := floorf((1.0 - k) * 3.0 + U.hash01(sd * 7 + i))
				var s2 := 3.0 * maxf(0.0, lv)
				if s2 <= 0.0:
					continue
				ci.draw_rect(Rect2(q - Vector2(s2, s2) * 0.5, Vector2(s2, s2)), col)
		"lines":
			# 当たった所から外へ、短い線（四角を並べた線）
			var cnt3 := int(it.get("n", 8))
			for i in cnt3:
				var ang5 := TAU * (float(i) + 0.3 * U.hash01(sd + i * 3)) / cnt3
				var dv := Vector2(cos(ang5), sin(ang5))
				var r0 := float(it.get("r0", 40.0)) + float(it.get("r", 80.0)) * k
				var ln := float(it.get("len", 36.0)) * (1.0 - k)
				var dd3 := 0.0
				while dd3 < ln:
					var q7 := snap(p + dv * (r0 + dd3))
					ci.draw_rect(Rect2(q7 - Vector2(1.5, 1.5), Vector2(3, 3)), col)
					dd3 += 3.0
		"ring":
			var rr := lerpf(float(it.get("r0", 10.0)), float(it.get("r", 80.0)), 1.0 - pow(1.0 - k, 3.0))
			var dots := 20
			var s3 := 3.0 * maxf(1.0, floorf((1.0 - k) * 2.0) + 1.0)
			for i in dots:
				var ang2 := TAU * float(i) / dots
				var q2 := snap(p + Vector2(cos(ang2), sin(ang2)) * rr)
				ci.draw_rect(Rect2(q2 - Vector2(s3, s3) * 0.5, Vector2(s3, s3)), col)
		"dust":
			for i in 8:
				var ang3 := TAU * U.hash01(sd + i * 7)
				var d2 := Vector2(cos(ang3), sin(ang3) * 0.4 - 0.25)
				var q3 := snap(p + d2 * (12.0 + 56.0 * (1.0 - pow(1.0 - k, 2.0))))
				if k > 0.7 and i % 2 == 1:
					continue
				ci.draw_rect(Rect2(q3, Vector2(3, 3)), col)
		"line":
			var to: Vector2 = it.to
			for i in 5:
				var t2 := clampf(smoothstep(0.0, 0.6, k) - i * 0.05, 0.0, 1.0)
				var q4 := snap(p.lerp(to, t2))
				var s5 := 9.0 - i * 1.5
				ci.draw_rect(Rect2(q4 - Vector2(s5, s5) * 0.5, Vector2(s5, s5)), col)
		"trace":
			# 着いた瞬間、札の枠の線が一周描かれる
			var rr2: Rect2 = it.rect
			var t3 := float(it.get("t3", 3.0))
			var per := (rr2.size.x + rr2.size.y) * 2.0
			var lenp := per * minf(1.0, k / 0.7)
			var a1 := 1.0 if k < 0.85 else 0.0
			if a1 <= 0.0:
				return
			var corners := [rr2.position, Vector2(rr2.end.x, rr2.position.y), rr2.end, Vector2(rr2.position.x, rr2.end.y), rr2.position]
			var left := lenp
			for i in 4:
				var c0: Vector2 = corners[i]
				var c1: Vector2 = corners[i + 1]
				var sl := c0.distance_to(c1)
				var use := minf(sl, left)
				if use <= 0.0:
					break
				var e2 := c0 + (c1 - c0).normalized() * use
				var rr3 := Rect2(Vector2(minf(c0.x, e2.x), minf(c0.y, e2.y)), Vector2(absf(e2.x - c0.x), absf(e2.y - c0.y))).grow(t3 * 0.5)
				ci.draw_rect(rr3, BONE)
				left -= sl
		"flash":
			var fa := float(it.get("a", 0.5)) * (1.0 - floorf(k * 3.0) / 3.0)
			ci.draw_rect(Rect2(Vector2.ZERO, battle.sz), Color(col, fa))
		"rays":
			var e4 := 1.0 - pow(1.0 - k, 2.0)
			var r1 := float(it.get("r", 260.0)) * e4
			for i in 8:
				var ang4 := TAU * float(i) / 8.0
				var dv2 := Vector2(cos(ang4), sin(ang4))
				var long := i % 2 == 0
				var reach := r1 * (1.0 if long else 0.6)
				var dd4 := reach * (0.25 + 0.6 * k)
				while dd4 < reach:
					var s6 := (6.0 if long else 3.0) * (1.0 if k < 0.6 else 0.5)
					var q5 := snap(p + dv2 * dd4)
					ci.draw_rect(Rect2(q5 - Vector2(s6, s6) * 0.5, Vector2(s6, s6)), col)
					dd4 += 12.0
		"dither":
			# 画面を網で暗くする（濃い紺の市松。4 段ずつ濃くなり、薄れる）
			var lv2 := float(it.get("level", 8))
			var env := minf(1.0, k / 0.18) * (1.0 - smoothstep(0.7, 1.0, k))
			var lvl := int(floorf(lv2 * env / 4.0) * 4.0)
			var holes: Array = []
			for pid in it.get("keep", []):
				if int(pid) >= 0 and int(pid) < battle.plates.size() and battle.plates[int(pid)].visible:
					holes.append((battle.plates[int(pid)].rect() as Rect2).grow(12.0))
			if bool(it.get("crown", false)) and battle.crown != null and battle.crown.visible:
				holes.append(Rect2(battle.crown.position - Vector2(60, 50), Vector2(120, 100)))
			dither_band(ci, 0.0, battle.sz.y, lvl, col, holes)
		"bigcrown":
			# 金の王冠だけが、升目のまま大きく横切る。金の四角の尾
			var cell := float(it.get("cell", 14.0))
			var a0: Vector2 = it.get("from", Vector2(-200, 540))
			var a2: Vector2 = it.get("to", Vector2(2120, 540))
			var e3 := k * k * (3.0 - 2.0 * k)
			var cpos := snap(a0.lerp(a2, e3), cell)
			for i in 7:
				var back := snap(a0.lerp(a2, maxf(0.0, e3 - 0.03 * (i + 1))), 6.0)
				var qs := 6.0 * maxf(1.0, 3.0 - i * 0.4)
				var off := Vector2(0, (U.hash01(sd + i) - 0.5) * cell * 6.0)
				ci.draw_rect(Rect2(back + off - Vector2(qs, qs) * 0.5, Vector2(qs, qs)), GOLD)
			_crown_pix(ci, cpos, cell)
		"trail":
			# 飛んでいる王冠のうしろに、金の四角の尾（王冠の通った所を覚えて並べる）
			var hist: Array = it.get("hist", [])
			if not it.has("hist"):
				it["hist"] = hist
			if battle.crown != null and k < 0.75:
				var cpz: Vector2 = snap(battle.crown.position, 6.0)
				if hist.is_empty() or (hist[hist.size() - 1] as Vector2).distance_to(cpz) > 17.0:
					hist.append(cpz)
			var nh := hist.size()
			for i in nh:
				var age := float(nh - 1 - i)
				var q8: Vector2 = hist[i]
				var s8 := 9.0 if age < 4.0 else (6.0 if age < 9.0 else 3.0)
				if age > 16.0 or (k > 0.75 and fmod(k * 20.0 + i, 2.0) < 1.0):
					continue
				ci.draw_rect(Rect2(q8 + Vector2(0, 18) - Vector2(s8, s8) * 0.5, Vector2(s8, s8)), GOLD)
		"shatter":
			# 倒れた札が四角のかけらになって散る（色は窓の中から出てくる物だけ）
			var w := float(it.get("w", 160.0))
			var h := w * 1.4
			var cols: Array = it.get("cols", [BONE, INK])
			var cs := maxf(6.0, roundf(w / 14.0 / 3.0) * 3.0)
			for gx in 6:
				for gy in 8:
					var idx := gx * 8 + gy
					if U.hash01(sd + idx * 5) < 0.45:
						continue
					var home := Vector2((gx + 0.5) / 6.0 - 0.5, (gy + 0.5) / 8.0 - 0.5) * Vector2(w, h)
					var vel := home.normalized() * (120.0 + 220.0 * U.hash01(sd + idx * 11)) + Vector2(0, -90.0)
					var tt := k * float(it.dur)
					var q6 := snap(p + home + vel * tt + Vector2(0, 520.0 * tt * tt))
					var s7 := cs * (1.0 if k < 0.5 else 0.5)
					if k > 0.8 and idx % 2 == 0:
						continue
					ci.draw_rect(Rect2(q6 - Vector2(s7, s7) * 0.5, Vector2(s7, s7)), cols[idx % cols.size()])
		_:
			super(ci, it)


## 帯：2本の細い線のあいだを濃い紺で塗り、字を1字ずつ打つ。
func draw_banner(ci: CanvasItem, it: Dictionary, k: float) -> void:
	_hide_guide(150)
	var sz: Vector2 = battle.sz
	var y: float = roundf(float(it.get("y", L.guide_pos(sz).y)) / 3.0) * 3.0     # y：置く高さ（既定は案内の高さ）
	var col: Color = it.get("col", BONE)
	var open := minf(1.0, k / 0.12)
	if k > 0.88:
		open = minf(open, (1.0 - k) / 0.12)
	open = floorf(open * 4.0) / 4.0
	if open <= 0.0:
		return
	if String(it.get("style", "")) == "flank":
		_banner_flank(ci, it, k, y, col)
		return
	if open < 0.5 and k > 0.5:
		return     # 閉じるとき：細い帯を一瞬残さずに消す
	var h := roundf(144.0 * maxf(open, 0.5) / 3.0) * 3.0
	var core := Rect2(0, y - h * 0.5, sz.x, h)
	ci.draw_rect(core, INK2)
	if open < 0.5:
		return
	ci.draw_rect(Rect2(0, core.position.y, sz.x, 3.0), BONE)
	ci.draw_rect(Rect2(0, core.end.y - 3.0, sz.x, 3.0), BONE)
	if open < 1.0:
		return
	var ttl := String(it.title)
	var shown := int(ceilf(ttl.length() * clampf((k - 0.1) / 0.16, 0.0, 1.0)))
	var sub := String(it.get("sub", ""))
	var ty := y - (18.0 if sub != "" else 0.0)
	var full_w := U.tsize(f_head, ttl, 64).x
	var part := ttl.substr(0, shown)
	tl_bold(ci, f_head, Vector2(roundf(sz.x * 0.5 - full_w * 0.5), ty), part, 64, col)
	if shown < ttl.length():
		var cx := sz.x * 0.5 - full_w * 0.5 + U.tsize(f_head, part, 64).x
		ci.draw_rect(Rect2(snap(Vector2(cx + 6.0, ty - 24.0)), Vector2(30, 48)), col)
	if sub != "" and shown >= ttl.length():
		var fs := 16 if U.tsize(f_body, sub, 32).x > sz.x * 0.7 else 32
		if fs == 16:
			tfit(ci, f_body, Vector2(sz.x * 0.5, y + 40.0), sub, 16, sz.x * 0.9, BONE)
		else:
			tc(ci, f_body, Vector2(sz.x * 0.5, y + 38.0), sub, 32, BONE)


## 王冠の帯：盤面を網で沈め、大きな字を左右の細い線ではさむ（目標の絵 J4）。
func _banner_flank(ci: CanvasItem, it: Dictionary, k: float, y: float, col: Color) -> void:
	var sz: Vector2 = battle.sz
	var env := minf(1.0, k / 0.1) * (1.0 - smoothstep(0.86, 1.0, k))
	dither_band(ci, y - 132.0, 264.0, int(floorf(env * 3.0) * 4.0), INK2)
	if env < 0.5:
		return
	var ttl := String(it.title)
	var shown := int(ceilf(ttl.length() * clampf((k - 0.06) / 0.14, 0.0, 1.0)))
	var tsz := int(it.get("tsize", 96))
	var ssz := int(it.get("ssize", 32))
	var full_w := U.tsize(f_head, ttl, tsz).x
	var ty := y - 16.0
	# 題字と1行の下は濃い紺で塗る（その下の案内の見出しと重ならないように）
	var bw := maxf(full_w + 420.0, U.tsize(f_body, String(it.get("sub", "")), ssz).x + 80.0)
	if bool(it.get("boxed", false)):
		# 決着の箱と同じ、角を欠いた細い枠の箱
		var bh := float(tsz) + float(ssz) + 72.0
		var br := Rect2(snap(Vector2(sz.x * 0.5 - bw * 0.5, ty - float(tsz) * 0.5 - 24.0)), snap(Vector2(bw, bh)))
		frame_box(ci, br, 3.0, 2, INK2)
		stair_frame(ci, br.grow(-6.0), 3.0, 1, BONE)
	else:
		ci.draw_rect(Rect2(snap(Vector2(sz.x * 0.5 - bw * 0.5, ty - 72.0)), snap(Vector2(bw, 186.0))), INK2)
	var fx0 := Vector2(roundf(sz.x * 0.5 - full_w * 0.5), ty)
	var bx := float(tsz / 16)
	tl(ci, f_head, fx0 + Vector2(bx, 0), ttl.substr(0, shown), tsz, col, 9, INK2)
	tl(ci, f_head, fx0, ttl.substr(0, shown), tsz, col, 9, INK2)
	if BOLD_HEAD:
		tl(ci, f_head, fx0 + Vector2(bx, 0), ttl.substr(0, shown), tsz, col)
	var ln := 150.0 * minf(1.0, k / 0.2)
	for sgn in [-1.0, 1.0]:
		var x0: float = sz.x * 0.5 + sgn * (full_w * 0.5 + 30.0)
		ci.draw_rect(Rect2(snap(Vector2(x0 if sgn > 0 else x0 - ln, ty - 2.0)), Vector2(roundf(ln / 3.0) * 3.0, 3.0)), col)
	var sub := String(it.get("sub", ""))
	if sub != "" and shown >= ttl.length():
		tc(ci, f_body, Vector2(sz.x * 0.5, ty + (72.0 if ssz >= 32 else float(tsz) * 0.5 + 26.0)), sub, ssz, BONE, 6, INK2)


## 決着：網で暗くして、まんなかに角を欠いた箱。上に金の王冠、96px の「勝利／敗北」、名前と体力の表、ボタン。
func draw_result(ci: CanvasItem, info: Dictionary, r: Rect2) -> void:
	dither_band(ci, 0.0, battle.sz.y, 8, INK2)
	var won: bool = info.won
	r = Rect2(snap(r.position), snap(r.size))
	frame_box(ci, r, 3.0, 2)
	stair_frame(ci, r.grow(-6.0), 3.0, 1, BONE)
	if won:
		_crown_pix(ci, Vector2(r.get_center().x, r.position.y + 6.0), 6.0)
	var rt := "勝利" if won else "敗北"
	var rw := U.tsize(f_head, rt, 96).x
	tc_bold(ci, f_head, Vector2(r.get_center().x, r.position.y + 96.0), rt, 96, BONE)
	for sgn in [-1.0, 1.0]:
		var lx: float = r.get_center().x + sgn * (rw * 0.5 + 24.0)
		ci.draw_rect(Rect2(snap(Vector2(lx if sgn > 0 else lx - 90.0, r.position.y + 94.0)), Vector2(90, 3)), BONE)
	# 表：細い枠で囲い、行は点線で区切る
	var tb := Rect2(snap(Vector2(r.position.x + 36.0, r.position.y + 168.0)), snap(Vector2(r.size.x - 72.0, info.rows.size() * 44.0 + 12.0)))
	frame_box(ci, tb, 3.0, 1)
	# 並び：勝った人がいちばん上、あとは体力の多い順（脱落した人は下）
	var rows: Array = (info.rows as Array).duplicate()
	rows.sort_custom(func(p, q):
		if bool(p.win) != bool(q.win):
			return bool(p.win)
		if bool(p.alive) != bool(q.alive):
			return bool(p.alive)
		return int(p.hp) > int(q.hp))
	var y := r.position.y + 196.0
	for i in rows.size():
		var row: Dictionary = rows[i]
		var win: bool = row.win
		var alive: bool = row.alive
		var nc: Color = BONE if alive else BONE_SOFT
		if win:
			# 勝った人の行：反転（骨色の板に紺の字。王冠は金のまま）
			stair(ci, Rect2(snap(Vector2(tb.position.x + 6.0, y - 19.0)), snap(Vector2(tb.size.x - 12.0, 39.0))), 3.0, 1, BONE)
			nc = INK
			_crown_pix(ci, Vector2(r.position.x + 58.0, y), 2.0)
		tl(ci, f_head, Vector2(r.position.x + 76.0, y), String(row.name), 32, nc)
		if not alive:
			# 脱落：取り消し線
			var nw := U.tsize(f_head, String(row.name), 32).x
			ci.draw_rect(Rect2(snap(Vector2(r.position.x + 73.0, y - 1.0)), Vector2(nw + 6.0, 3.0)), BONE)
		var hp := maxi(0, int(row.hp))
		var ht := str(hp)
		var hw := pnum_size(ht, 4.0)
		pnum(ci, snap(Vector2(r.end.x - 70.0 - hw.x * 0.5, y), 1.0), ht, 4.0, nc)
		if i < rows.size() - 1 and not win:
			dash_line(ci, Vector2(tb.position.x + 12.0, y + 21.0), Vector2(tb.end.x - 12.0, y + 21.0), 3.0, 3.0, 6.0, Color(BONE, 0.4))
		y += 44.0
	var br: Rect2 = battle.result_btn()
	br = Rect2(snap(br.position), snap(br.size))
	var hov: bool = info.get("hover", false)
	if hov:
		stair(ci, br, 3.0, 2, BONE)
	else:
		frame_box(ci, br, 3.0, 2)
	tc(ci, f_head, br.get_center(), "もう一戦（R）", 32, INK if hov else BONE)
	# 箱の下：ドラフトから組み直す道（main がドラフトを使える時だけ印をつける）
	if battle.has_meta("draft_ok") and bool(battle.get_meta("draft_ok")):
		# 下の手札に重なっても読めるように、紺の小箱に入れる
		var nt := "N：新しくドラフト"
		var nw := U.tsize(f_body, nt, 16).x + 36.0
		var nb := Rect2(snap(Vector2(r.get_center().x - nw * 0.5, r.end.y + 12.0)), snap(Vector2(nw, 36.0)))
		frame_box(ci, nb, 3.0, 1)
		tc(ci, f_body, nb.get_center(), nt, 16, BONE)


# ================================================================ 置き場（battle.gd が聞く。⑤だけ）
const DOCK_X := 40.0         # 見本の札の左端（画面の左の空き。目標の絵 J2）
const GLOSS_W := 240.0       # 言葉の説明の箱の幅（見本の右どなり。見出しの線に掛からない幅）
const ATK_W := 112.0         # 自分を攻撃して前線で止まっている札の幅（相手の列と自分の列のすき間に収める。縮めずに描き直す）
const TRAP_PITCH := 100.0
var _atk_actor = null        # 幅を変えた攻撃の札（攻撃が終わったら戻す）
var _trap_n := -1            # 自分の罠の数（変わったら卓を描き直して、置き場の枠を合わせる）


## 場の札・罠に触れたときの見本：画面の左の空き（相手の列の下〜手札の上）に固定。説明はその右どなり。
func inspect_place(a, s: Vector2) -> Dictionary:
	var sz: Vector2 = battle.sz
	var top := L.opp_units_y(sz) + L.OPP_W * L.RATIO * 0.5 + 2.0
	var pos := Vector2(roundf(DOCK_X + s.x * 0.5), roundf(top + s.y * 0.5))
	var g := Rect2(pos.x + s.x * 0.5 + 12.0, top + 4.0, GLOSS_W, _gloss_h(battle.gloss))
	# 触れている札を隠さない：重なるなら、その札の上へ。それでも入らなければ札の右どなりへ
	var cs: Vector2 = a.size() * a.scale.x
	var card := Rect2(a.position - cs * 0.5, cs).grow(14.0)
	if g.intersects(card):
		var up := card.position.y - 6.0 - g.size.y
		if up >= top - 4.0:
			g.position.y = up
		else:
			g.position = Vector2(card.end.x + 4.0, maxf(top + 4.0, card.position.y))
	return {"pos": pos, "gloss": Rect2(snap(g.position), g.size)}


## 説明の箱の高さ（draw_glossary と同じ数え方）。
func _gloss_h(entries: Array) -> float:
	var h := 0.0
	for i in mini(2, entries.size()):
		h += 48.0 + U.wrap_text(f_body, 16, String(entries[i][1]), GLOSS_W - 30.0).size() * 22.0 + 9.0
	if entries.size() > 2:
		h += 30.0
	return h


## 自分の罠：手番を終えるボタンの上（右下の角。見本の札の置き場・攻撃の矢と重ならない）。傾けない。
func my_trap_pose(i: int, cnt: int) -> Dictionary:
	var sz: Vector2 = battle.sz
	var b: Rect2 = L.end_btn(sz)
	var cx := b.position.x + 18.0 + (b.size.x - 18.0) * 0.5
	var h := L.TRAP_W * L.RATIO
	var y := b.position.y + 16.0 - 36.0 - h * 0.5
	return {"pos": snap(Vector2(cx + (float(i) - (cnt - 1) * 0.5) * TRAP_PITCH, y), 1.0), "rot": 0.0}


## 罠の置き場の上の辺（記録はここより上に収める）。
func my_trap_top() -> float:
	var p: Vector2 = my_trap_pose(0, 1).pos
	return p.y - L.TRAP_W * L.RATIO * 0.5 - 30.0


## 罠の置き場：角を欠いた点線の枠と、左上に反転の小さな札「罠」。罠が無いときは描かない。
func _draw_trap_slots(ci: CanvasItem) -> void:
	var cnt: int = (battle.traps[battle.me] as Array).size() if battle.me < battle.traps.size() else 0
	if cnt <= 0:
		return
	var w := L.TRAP_W
	var h := L.TRAP_W * L.RATIO
	var c0: Vector2 = my_trap_pose(0, cnt).pos
	var c1: Vector2 = my_trap_pose(cnt - 1, cnt).pos
	var r := Rect2(snap(Vector2(c0.x - w * 0.5 - 12.0, c0.y - h * 0.5 - 12.0)), snap(Vector2(c1.x - c0.x + w + 24.0, h + 24.0)))
	_dash_stair(ci, r, 3.0, BONE_SOFT)
	inv_tag(ci, Vector2(r.position.x + 30.0, r.position.y + 1.0), "罠", 16)


## 角を1升欠いた点線の枠（辺ごとに点線、角は空ける）。
func _dash_stair(ci: CanvasItem, r: Rect2, t: float, col: Color) -> void:
	var k := t * 2.0
	dash_line(ci, Vector2(r.position.x + k, r.position.y), Vector2(r.end.x - k, r.position.y), t, t * 2.0, t * 2.0, col)
	dash_line(ci, Vector2(r.position.x + k, r.end.y - t), Vector2(r.end.x - k, r.end.y - t), t, t * 2.0, t * 2.0, col)
	dash_line(ci, Vector2(r.position.x, r.position.y + k), Vector2(r.position.x, r.end.y - k), t, t * 2.0, t * 2.0, col)
	dash_line(ci, Vector2(r.end.x - t, r.position.y + k), Vector2(r.end.x - t, r.end.y - k), t, t * 2.0, t * 2.0, col)
	# 欠いた角の内側の1升
	for p in [Vector2(r.position.x + t, r.position.y + t), Vector2(r.end.x - t * 2.0, r.position.y + t),
			Vector2(r.position.x + t, r.end.y - t * 2.0), Vector2(r.end.x - t * 2.0, r.end.y - t * 2.0)]:
		ci.draw_rect(Rect2(p, Vector2(t, t)), col)


## 自分を攻撃してきた札の止まる所：自分の区画の上・問いかけの箱の左（目標の絵 J1）。
## 相手の列と自分の列のすき間に収まるように、札の幅を ATK_W にして描き直す（scale で縮めると線と字がにじむ）。
func atk_stop(a, pid: int, stop: Vector2) -> Dictionary:
	if pid != battle.me:
		return {"pos": stop, "scale": 1.08}
	var sz: Vector2 = battle.sz
	a.set_w(ATK_W)
	_atk_actor = a
	var pr: Rect2 = L.prompt_rect(sz)
	var y0 := L.opp_units_y(sz) + L.OPP_W * L.RATIO * 0.5
	var y1 := L.my_units_y(sz) - L.MY_W * L.RATIO * 0.5
	# 横は、問いかけの箱の左で、自分の場のいちばん左の札よりさらに左（上下のすき間が細いので、真上に重ねない）
	var x := pr.position.x - 36.0 - ATK_W * 0.5
	for u in battle.units:
		var b = battle.units[u]
		if is_instance_valid(b) and b.mine and not b.gone and b != a:
			x = minf(x, b.position.x - b.w * 0.5 - 30.0 - ATK_W * 0.5)
	x = maxf(x, DOCK_X + ATK_W * 0.5)
	return {"pos": snap(Vector2(x, (y0 + y1) * 0.5), 1.0), "scale": 1.0}


## 毎フレーム：攻撃が終わった札の幅を戻す・罠の数が変わったら置き場の枠を描き直す。
func _tick_places() -> void:
	if not ("traps" in battle) or not ("_atk" in battle):
		return     # ドラフトの画面（draft_view）から呼ばれたとき
	if _atk_actor != null:
		var keep: bool = is_instance_valid(_atk_actor) and not battle._atk.is_empty() and battle.units.has(int(battle._atk.u)) and battle.units[int(battle._atk.u)] == _atk_actor
		if not keep:
			if is_instance_valid(_atk_actor):
				_atk_actor.set_w(battle._unit_w(_atk_actor.pid))
			_atk_actor = null
	var cnt: int = (battle.traps[battle.me] as Array).size() if battle.me < battle.traps.size() else 0
	if cnt != _trap_n:
		_trap_n = cnt
		if battle.lay_table != null:
			battle.lay_table.queue_redraw()
		if battle.w_log != null:
			battle.w_log.queue_redraw()


# ================================================================ ドラフト（src/draft/draft_view.gd が呼ぶ）
## 題と進み具合・席の札・左の柱（数と形）・右の柱（見本）・下の帯（取った札）。札そのものは CardActor。
## 始まり：題（0秒）→ 席の札（0.25秒から1枚ずつ）→ 柱と帯（0.6秒）。束は draft_view が 0.9 秒からめくる。
const DRAFT_KINDS := ["m", "s", "t", "e"]


func draw_draft(ci: CanvasItem, dv, front: bool) -> void:
	var info: Dictionary = dv.info()
	if front:
		_draft_front(ci, dv, info)
	else:
		_draft_back(ci, dv, info)


func _draft_back(ci: CanvasItem, dv, info: Dictionary) -> void:
	var t: float = info.intro
	var S := 3.0
	# ---- 上の帯：題・何束目の何枚目・回す向き
	tl_bold(ci, f_head, Vector2(40, 58), "ドラフト", 48, BONE)
	var x := 40.0 + U.tsize(f_head, "ドラフト", 48).x + 48.0
	if t >= 0.15:
		if bool(info.done):
			tl(ci, f_head, Vector2(x, 60), "取り終わり", 32, BONE)
		else:
			var r1 := "%d束目" % int(info.round)
			tl_bold(ci, f_head, Vector2(x, 60), r1, 32, BONE)
			x += U.tsize(f_head, r1, 32).x + 30.0
			var p1 := str(int(info.pick_in))
			pnum(ci, snap(Vector2(x + pnum_size(p1, 4.0).x * 0.5, 60.0), 1.0), p1, 4.0, BONE)
			x += pnum_size(p1, 4.0).x + 12.0
			var p2 := "/ %d 枚目" % int(info.pack)
			tl(ci, f_head, Vector2(x, 60), p2, 32, BONE_SOFT)
			x += U.tsize(f_head, p2, 32).x + 42.0
			var way := "← 左の人へ回す" if int(info.dir) > 0 else "右の人へ回す →"
			tl(ci, f_body, Vector2(x, 62), way, 32, BONE_SOFT)
	# 帯の下の線：左から4段で伸びる
	var grow := floorf(clampf(t / 0.3, 0.0, 1.0) * 4.0) / 4.0
	if grow > 0.0:
		ci.draw_rect(Rect2(30, 102, roundf(1860.0 * grow / 3.0) * 3.0, S), BONE)
	# ---- 席の札（右上）
	var seats: Array = info.seats
	var tw := 176.0
	var gap := 12.0
	var x0 := 1890.0 - seats.size() * tw - (seats.size() - 1) * gap
	for i in seats.size():
		if t < 0.25 + i * 0.08:
			continue
		_draft_seat(ci, seats[i], Rect2(x0 + i * (tw + gap), 18, tw, 72))
	if t < 0.6:
		return
	# ---- 左の柱
	_draft_left(ci, dv, info)
	# ---- 右の柱：触れていない時の置き場
	var rr: Rect2 = info.right
	if not bool(info.hover):
		var card := Rect2(snap(rr.position + Vector2(0, 8)), snap(Vector2(rr.size.x, rr.size.x * 1.4)))
		dash_rect(ci, card, S, S * 2.0, S * 3.0, BONE_SOFT)
		var c := card.get_center()
		tc(ci, f_body, c - Vector2(0, 16), "札に触れると、", 16, BONE_SOFT)
		tc(ci, f_body, c + Vector2(0, 14), "ここに大きく出ます", 16, BONE_SOFT)
	# ---- 下の帯：取った札（コスト順）
	var st: Rect2 = info.strip
	ci.draw_rect(Rect2(snap(st.position), Vector2(st.size.x, S)), BONE)
	inv_tag(ci, st.position + Vector2(64, 3), "デッキ", 16)
	# 「コストの順」は線の右の端に、線を切って置く（2段の札とぶつからないように）
	var lw := U.tsize(f_body, "コストの順", 16).x
	ci.draw_rect(Rect2(snap(Vector2(st.end.x - lw - 24.0, st.position.y - 6.0)), snap(Vector2(lw + 24.0, 15.0))), INK)
	t_r(ci, f_body, Vector2(st.end.x - 6.0, st.position.y + 1.0), "コストの順", 16, BONE_SOFT)
	if (info.picked as Array).is_empty():
		tc(ci, f_body, st.get_center() + Vector2(0, 12), "取った札が、ここに並びます", 16, BONE_SOFT)


## 席の札：名前・取った数・届いている束（裏向きの札を重ねて）。自分の席は二重の枠。
func _draft_seat(ci: CanvasItem, s: Dictionary, r: Rect2) -> void:
	var S := 3.0
	r = Rect2(snap(r.position), snap(r.size))
	frame_box(ci, r, S, 2)
	if bool(s.me):
		stair_frame(ci, r.grow(-6.0), S, 1, BONE)
	var picks := str(int(s.picks))
	var pw := pnum_size(picks, 3.0)
	pnum(ci, snap(Vector2(r.end.x - 15.0 - pw.x * 0.5, r.position.y + 22.0), 1.0), picks, 3.0, BONE)
	tl(ci, f_head, r.position + Vector2(15, 22), clip16(String(s.name), r.size.x - pw.x - 42.0), 16, BONE)
	# 届いている束：小さな裏向きの札を重ねる（4つまで。多ければ数）
	var q := int(s.wait)
	var bx := r.position.x + 15.0
	var by := r.position.y + 39.0
	if q <= 0:
		dash_line(ci, Vector2(bx, by + 12.0), Vector2(bx + 30.0, by + 12.0), S, S, S * 2.0, BONE_SOFT)
		return
	for k in mini(q, 4):
		var cr := Rect2(snap(Vector2(bx + k * 9.0, by - k * 3.0 + 9.0)), Vector2(15, 18))
		ci.draw_rect(cr, INK)
		ci.draw_rect(Rect2(cr.position, Vector2(cr.size.x, S)), BONE)
		ci.draw_rect(Rect2(cr.position, Vector2(S, cr.size.y)), BONE)
		ci.draw_rect(Rect2(cr.end.x - S, cr.position.y, S, cr.size.y), BONE)
		ci.draw_rect(Rect2(cr.position.x, cr.end.y - S, cr.size.x, S), BONE)
		ci.draw_rect(Rect2(cr.position + Vector2(6, 6), Vector2(S, S * 2.0)), BONE)
	if q > 4:
		tl(ci, f_body, Vector2(bx + 4 * 9.0 + 24.0, by + 12.0), "×%d" % q, 16, BONE)


## 左の柱：取った数・コストの山（升を積む）・種類の数・キーワードの数。
func _draft_left(ci: CanvasItem, dv, info: Dictionary) -> void:
	var lr: Rect2 = info.left
	var S := 3.0
	var picked: Array = info.picked
	var x := lr.position.x
	var y := lr.position.y + 26.0
	tl_bold(ci, f_head, Vector2(x, y), "取った札", 32, BONE)
	var cnt := str(picked.size())
	var cw := pnum_size(cnt, 5.0)
	var tot := "/ %d" % int(info.total)
	var tw := U.tsize(f_head, tot, 32).x
	pnum(ci, snap(Vector2(lr.end.x - tw - 12.0 - cw.x * 0.5, y), 1.0), cnt, 5.0, BONE)
	tl(ci, f_head, Vector2(lr.end.x - tw, y), tot, 32, BONE_SOFT)
	# ---- コストの山：0〜6 と 7+。1枚＝1升
	y += 48.0
	tl(ci, f_body, Vector2(x, y), "コスト", 16, BONE_SOFT)
	var cols := 8
	var counts: Array = []
	counts.resize(cols)
	counts.fill(0)
	var kinds := {}
	var kw := {}
	var flash := String(info.get("flash", ""))
	var flash_cost := -1
	for cid in picked:
		var c: Dictionary = dv.Cards.get_card(String(cid))
		var ci_ := clampi(int(c.get("cost", 0)), 0, cols - 1)
		counts[ci_] += 1
		var k := String(c.get("kind", "m"))
		kinds[k] = int(kinds.get(k, 0)) + 1
		for w in c.get("kw", []):
			kw[String(w)] = int(kw.get(String(w), 0)) + 1
		if String(cid) == flash:
			flash_cost = ci_
	var base := y + 174.0
	var colw := 30.0
	var cgap := 6.0
	var mx := 1
	for v in counts:
		mx = maxi(mx, int(v))
	var pitch := minf(9.0, floorf(150.0 / mx / S) * S)
	var blk := maxf(S, pitch - S)
	for i in cols:
		var cx := x + i * (colw + cgap)
		ci.draw_rect(Rect2(cx, base + 3.0, colw, S), BONE_SOFT)
		for j in int(counts[i]):
			var col := BONE
			if i == flash_cost and j == int(counts[i]) - 1:
				col = GOLD
			ci.draw_rect(Rect2(cx, base - (j + 1) * pitch + S, colw, blk), col)
		if int(counts[i]) > 0:
			var nt := str(int(counts[i]))
			pnum(ci, snap(Vector2(cx + colw * 0.5, base - int(counts[i]) * pitch - 9.0), 1.0), nt, 2.0, BONE_SOFT)
		var lab := ("%d" % i) if i < cols - 1 else "7+"
		if i < cols - 1:
			pnum(ci, snap(Vector2(cx + colw * 0.5, base + 21.0), 1.0), lab, 2.0, BONE)
		else:
			tc(ci, f_body, Vector2(cx + colw * 0.5, base + 21.0), lab, 16, BONE)
	# ---- 種類
	y = base + 54.0
	for k in DRAFT_KINDS:
		var v := int(kinds.get(k, 0))
		_draft_row(ci, Vector2(x, y), lr.size.x, SD.kind_name(k, dv.art_set), v, v > 0)
		y += 30.0
	# ---- キーワード（ある分だけ。多い順）
	y += 18.0
	tl(ci, f_body, Vector2(x, y), "キーワード", 16, BONE_SOFT)
	y += 30.0
	var keys: Array = kw.keys()
	keys.sort_custom(func(a, b): return int(kw[a]) > int(kw[b]) if int(kw[a]) != int(kw[b]) else String(a) < String(b))
	if keys.is_empty():
		tl(ci, f_body, Vector2(x, y), "まだない", 16, BONE_SOFT)
	for i in mini(keys.size(), 6):
		_draft_row(ci, Vector2(x, y), lr.size.x, SD.kw_name(String(keys[i]), dv.pool), int(kw[keys[i]]), true)
		y += 30.0
	# ---- 手がかり（当たる条件がある時だけ。山札の形に集めている間は出さない）
	var hint := String(info.get("hint", ""))
	if hint != "" and not bool(info.get("leaving", false)):
		var rows := U.wrap_text(f_body, 16, hint, lr.size.x - 30.0)
		rows = rows.slice(0, 2)
		var hb := Rect2(snap(Vector2(x, 786.0)), snap(Vector2(lr.size.x, 36.0 + rows.size() * 24.0)))
		frame_box(ci, hb, 3.0, 1)
		inv_tag(ci, hb.position + Vector2(15.0 + (tw16("手がかり") + 18.0) * 0.5, 0.0), "手がかり", 16)
		var yy := hb.position.y + 27.0
		for row in rows:
			tl(ci, f_body, Vector2(hb.position.x + 15.0, yy), row, 16, BONE)
			yy += 24.0


## 左の柱の1行：名前 …点線… 数。
func _draft_row(ci: CanvasItem, p: Vector2, w: float, label: String, v: int, on: bool) -> void:
	var col := BONE if on else BONE_SOFT
	tl(ci, f_head, p, label, 16, col)
	var nt := str(v)
	var nw := pnum_size(nt, 2.0).x
	pnum(ci, snap(Vector2(p.x + w - nw * 0.5, p.y), 1.0), nt, 2.0, col)
	var lx := p.x + U.tsize(f_head, label, 16).x + 12.0
	var rx := p.x + w - nw - 12.0
	if rx > lx + 6.0:
		dash_line(ci, Vector2(lx, roundf(p.y / 3.0) * 3.0), Vector2(rx, roundf(p.y / 3.0) * 3.0), 3.0, 3.0, 6.0, Color(BONE, 0.3))


func _draft_front(ci: CanvasItem, dv, info: Dictionary) -> void:
	var t: float = info.intro
	var pa: Rect2 = info.pack_area
	var clock: float = info.clock
	# 束を待っている：点滅（2.5 拍）
	if bool(info.waiting) and fmod(clock * 2.5, 2.0) < 1.3:
		tc(ci, f_head, pa.get_center(), "束を待っています…", 32, BONE_SOFT)
	# 下の帯：同じ札をまとめた枚数（×2）。札の右上の角の内側に反転の小札（左上はコスト、下は数字なので空いている所）
	if not bool(info.get("leaving", false)):
		for a in dv.small:
			if not is_instance_valid(a) or not a.visible:
				continue
			var cnt := int(a.get_meta("n", 1))
			if cnt < 2:
				continue
			var hs: Vector2 = Vector2(a.w, a.w * 1.4) * a.scale * 0.5
			inv_tag(ci, a.position + Vector2(hs.x - 18.0, -hs.y + 16.0), "×%d" % cnt, 16)
	# 対戦へ移るとき：集まった札の山（対戦の山札と同じ場所・同じ形。枚数は取った札の数まで数える）
	if int(info.get("pile", 0)) > 0:
		var tot := (info.picked as Array).size()
		var shown := mini(tot, int(roundf(float(info.pile) / maxf(1.0, dv.small.size()) * tot)))
		_deck_stack(ci, info.pile_at, shown)
	# 取り終わり（山札の形に集めている間は出さない）
	if bool(info.done) and not bool(info.get("leaving", false)):
		var c := snap(pa.get_center())
		var ttl := "デッキ完成"
		var w := U.tsize(f_head, ttl, 64).x
		var box := Rect2(snap(c - Vector2(w * 0.5 + 72.0, 78.0)), snap(Vector2(w + 144.0, 168.0)))
		frame_box(ci, box, 3.0, 2)
		stair_frame(ci, box.grow(-6.0), 3.0, 1, BONE)
		_crown_pix(ci, Vector2(c.x, box.position.y + 6.0), 4.0)
		tc_bold(ci, f_head, c + Vector2(0, -12), ttl, 64, BONE)
		tc(ci, f_body, c + Vector2(0, 48), "%d 枚　Space で対戦へ" % (info.picked as Array).size(), 16, BONE_SOFT)
	# 取ったばかりの札：反転して光る（0.3 秒、3コマで）
	var fl := String(info.get("flash", ""))
	if fl != "":
		for a in dv.small:
			if is_instance_valid(a) and a.cid == fl:
				var k := int(fmod(clock * 10.0, 2.0))
				var s: Vector2 = a.size() * a.scale
				var r := Rect2(snap(a.position - s * 0.5), snap(s))
				if k == 0:
					stair(ci, r, 3.0, 1, BONE)
				else:
					stair_frame(ci, r.grow(6.0), 3.0, 1, BONE)
				break
	if t < 0.6:
		return
	var rr: Rect2 = info.right
	draw_glossary(ci, info.gloss, Rect2(rr.position.x, rr.position.y + rr.size.x * 1.4 + 26.0, rr.size.x, 300))
	draw_end_button(ci)


# ================================================================ 山場
## 数字の出る所と向き：画面の上の方（相手の名札）なら、名札の下・体力のそばに出して下へ。ほかは上へ。
func _num_at(pos: Vector2, face: bool) -> Dictionary:
	if face and pos.y < battle.sz.y * 0.3:
		return {"pos": pos + Vector2(L.PLATE.x * 0.5 - 70.0, L.PLATE.y * 0.5 + 40.0), "dir": 1.0}
	if face and pos.y > battle.sz.y * 0.7:
		# 自分の名札：名札の上（名前に重ねない）
		return {"pos": pos + Vector2(60.0, -L.my_plate(battle.sz).size.y * 0.5 - 48.0), "dir": -1.0}
	return {"pos": pos + Vector2(12, -34), "dir": -1.0}


## ほとんど同時に近くへ出た数字があれば、重ならないように1段ずらす。
func _num_free(p: Vector2) -> Vector2:
	var q := p
	for it in battle.fx.items:
		if not (String(it.get("kind", "")) in ["num", "numtag"]) or float(it.get("t", 1.0)) > 0.2:
			continue
		var o: Vector2 = it.get("pos", Vector2.INF)
		if absf(o.x - q.x) < 96.0 and absf(o.y - q.y) < 60.0:
			q = Vector2(q.x + (48.0 if q.x >= o.x else -48.0), q.y + 36.0)
	return q


## pos にいる場のユニット（いなければ null）。
func _unit_at(pos: Vector2):
	var best = null
	var bd := 24.0
	for u in battle.units:
		var a = battle.units[u]
		if is_instance_valid(a) and (a.position as Vector2).distance_to(pos) < bd:
			bd = (a.position as Vector2).distance_to(pos)
			best = a
	return best


## 札の右上の角（画面の端では内側へ）。
func _unit_corner(a) -> Vector2:
	var w: float = float(a.w) * float(a.scale.x)
	var c: Vector2 = (a.position as Vector2) + Vector2(w * 0.5, -w * L.RATIO * 0.5)
	return Vector2(clampf(c.x, 50.0, battle.sz.x - 50.0), clampf(c.y, 40.0, battle.sz.y - 40.0))


## ユニットへの数字の札の置き場：札の右上の外（札に半分掛かる）。画面の端では内側へ。
func _unit_num_pos(pos: Vector2) -> Vector2:
	var a = _unit_at(pos)
	var w: float = L.OPP_W if pos.y < battle.sz.y * 0.4 else L.MY_W
	if a != null:
		w = float(a.w) * float(a.scale.x)
	var c := pos + Vector2(w * 0.5, -w * L.RATIO * 0.5)
	return Vector2(clampf(c.x, 50.0, battle.sz.x - 50.0), clampf(c.y, 40.0, battle.sz.y - 40.0))


func hit_fx(pos: Vector2, n: int, face: bool) -> void:
	battle.fx.add({"kind": "burst", "pos": pos, "col": BONE, "n": 10 + n * 2, "r": 60.0 + n * 12.0, "dur": 0.45})
	battle.fx.add({"kind": "lines", "pos": pos, "col": BONE, "n": 9, "r0": 36.0, "r": 70.0, "len": 30.0 + n * 3.0, "dur": 0.26})
	if not face:
		var np := _num_free(_unit_num_pos(pos))
		battle.fx.add({"kind": "numtag", "pos": np, "unit": _unit_at(pos), "off": np - _unit_num_pos(pos), "text": "-%d" % n, "dur": 0.9})
		return
	var na := _num_at(pos, face)
	battle.fx.add({"kind": "num", "pos": _num_free(na.pos), "dir": na.dir, "text": "-%d" % n, "col": BONE, "size": 64, "dur": 1.0})


func heal_fx(pos: Vector2, n: int) -> void:
	battle.fx.add({"kind": "dust", "pos": pos, "col": BONE, "dur": 0.6})
	if _unit_at(pos) != null:
		var np2 := _num_free(_unit_num_pos(pos))
		battle.fx.add({"kind": "numtag", "pos": np2, "unit": _unit_at(pos), "off": np2 - _unit_num_pos(pos), "text": "+%d" % n, "dur": 0.9})
		return
	var na := _num_at(pos, pos.y < battle.sz.y * 0.3)
	battle.fx.add({"kind": "num", "pos": na.pos, "dir": na.dir, "text": "+%d" % n, "col": BONE, "size": 44, "dur": 0.9})


## 場へ飛んでいく間は、窓の中を粗い升目のままにしておく（着いてから細かくなって現れる）。
func summon_begin(a) -> void:
	if a.ink():
		a.art.mat.set_shader_parameter("mosaic", 16.0)


func summon_fx(a) -> void:
	a.art_mosaic(16, 0, 0.45)
	var s: Vector2 = a.size() * a.scale.x
	var cp := _cp(a)
	battle.fx.add({"kind": "trace", "rect": Rect2(a.position - s * 0.5, s).grow(cp * 2.0), "t3": cp, "dur": 0.4})
	battle.fx_low.add({"kind": "dust", "pos": a.position + Vector2(0, s.y * 0.45), "col": BONE, "dur": 0.42})


func attack_fx(a, _to: Vector2) -> void:
	battle.fx_low.add({"kind": "dust", "pos": a.position + Vector2(0, a.w * 0.5), "col": BONE, "dur": 0.32})


func death_fx(a) -> void:
	# かけらの色は窓の中の絵の色。暗い色ばかりなら、窓の光の色を混ぜる
	var cols: Array = []
	for c in ink_palette(a, 12):
		var cc: Color = c
		if cc.get_luminance() > 0.14:
			cols.append(cc)
	if cols.size() < 4:
		var g := ink_color(a, "glow", BONE)
		cols.append(g)
		cols.append(g.darkened(0.3))
	if cols.size() < 2:
		cols = [BONE, INK2]
	cols.append(INK2)
	battle.fx.add({"kind": "shatter", "pos": a.position, "w": a.w, "cols": cols, "dur": 0.6})
	a.art_mosaic(0, 16, 0.3)


## 試合の始まり（約 1.6 秒）：画面を網で暗く → 名札が相手は左から・最後に自分の順で、枠の線が一周描かれて現れる
## → まんなかに「対戦開始」と「最初は〈名前〉」→ 網が晴れて、札が配られる。途中で試合が替わったら黙って抜ける。
func start_moment(first: int) -> void:
	var b = battle
	if b == null or b.plates.is_empty():
		return
	var plates: Array = b.plates.duplicate()
	var sp := maxf(0.1, float(b.speed))
	for pl in plates:
		if is_instance_valid(pl):
			pl.visible = false
	_set_intro(true)
	var order: Array = L.opp_order(int(b.n), int(b.me))
	order.append(int(b.me))
	b.fx_top.add({"kind": "dither", "col": INK2, "level": 12, "dur": 1.7, "keep": order.duplicate()})
	_hide_guide(int(1700.0 / sp))
	await b.wait(0.18)
	for pid in order:
		if not _same_match(b, plates):
			_show_all(plates)
			_set_intro(false)
			return
		var pl = plates[int(pid)]
		pl.visible = true
		b.fx_top.add({"kind": "trace", "rect": (pl.rect() as Rect2).grow(6.0), "t3": 3.0, "dur": 0.4})
		await b.wait(0.12)
	if not _same_match(b, plates):
		_show_all(plates)
		_set_intro(false)
		return
	b.fx_top.add({"kind": "banner", "style": "flank", "boxed": true, "title": "対戦開始", "sub": "最初は%s" % String(b._nm(first)), "col": BONE, "tsize": 64, "ssize": 16, "dur": 1.0})
	await b.wait(0.85)
	_show_all(plates)
	_set_intro(false)


## 始まりの演出の間は、卓の区画・山札・ボタン・記録を描かない（名札と題字だけ）。終わったら描き直す。
func _set_intro(on: bool) -> void:
	_intro = on
	if battle == null or not is_instance_valid(battle):
		return
	for w in [battle.lay_table, battle.w_deck, battle.w_btn, battle.w_log, battle.w_guide]:
		if w != null and is_instance_valid(w):
			w.queue_redraw()


func _same_match(b, plates: Array) -> bool:
	if not is_instance_valid(b) or b.look != self:
		return false
	if b.plates.size() != plates.size():
		return false
	for i in plates.size():
		if not is_instance_valid(plates[i]) or b.plates[i] != plates[i]:
			return false
	return true


func _show_all(plates: Array) -> void:
	for pl in plates:
		if is_instance_valid(pl):
			pl.visible = true


## 手番が替わった瞬間（土台が出来事の再生の中で呼ぶ）。区画の線を描きはじめ、「手番」の札を点滅させる。
func turn_changed(pid: int) -> void:
	_turn_pid = pid
	_turn_ms = Time.get_ticks_msec()
	_turn_drawn = false
	if battle != null and battle.lay_table != null:
		battle.lay_table.queue_redraw()


func turn_banner(pid: int) -> void:
	if pid == battle.me:
		_hide_guide(int(1200.0 / maxf(0.1, float(battle.speed))) + 150)
		battle.fx_top.add({"kind": "banner", "title": "あなたの手番", "sub": "%d 周目" % battle.v_round, "col": BONE, "dur": 1.2})
		await battle.wait(0.8)
	else:
		await battle.wait(0.22)


## 名札を反転させて戻す（2段）。
func _plate_pop(pid: int) -> void:
	if pid < 0 or pid >= battle.plates.size():
		return
	var pl = battle.plates[pid]
	pl.flash = 1.0
	pl.set_process(true)
	pl.punch(0.12)


## 王冠の山場：画面を網で暗くし、金の王冠だけが大きく横切る → 持ち主の席へ飛ぶ → 着いた名札が反転して戻る。
func crown_moment(from: int, to: int) -> void:
	var dst: Vector2 = battle.crown_spot(to)
	var sz: Vector2 = battle.sz
	var y: float = L.guide_pos(sz).y
	var ltr: bool = dst.x >= battle.crown.position.x
	battle.fx_top.add({"kind": "dither", "col": INK2, "level": 12, "dur": 1.05, "keep": [from, to], "crown": true})
	await battle.wait(0.12)
	battle.fx_top.add({"kind": "bigcrown", "cell": 15.0, "from": Vector2(-180.0 if ltr else sz.x + 180.0, y), "to": Vector2(sz.x + 180.0 if ltr else -180.0, y), "dur": 0.7})
	await battle.wait(0.5)
	battle.fx_top.add({"kind": "trail", "dur": 0.9})
	await battle.fly_crown(dst, 0.45)
	battle.shake(0.3)
	battle.fx.add({"kind": "burst", "pos": dst, "col": GOLD, "n": 18, "r": 150.0, "dur": 0.5})
	if to >= 0:
		_plate_pop(to)
		var mine: bool = to == battle.me
		var who: String = "あなた" if mine else String(battle.names[to])
		_hide_guide(int(1400.0 / maxf(0.1, float(battle.speed))) + 150)
		battle.fx_top.add({"kind": "banner", "style": "flank", "title": "戴冠" if mine else "簒奪", "sub": "%s がレガリアを%s" % [who, "奪った" if from >= 0 else "手にした"], "col": GOLD, "dur": 1.4})
	await battle.wait(0.85)


func trap_moment(pid: int, card_id: String, manual: bool) -> void:
	var who: String = "あなた" if pid == battle.me else String(battle.names[pid])
	_hide_guide(int(1900.0 / maxf(0.1, float(battle.speed))) + 150)
	battle.fx_top.add({"kind": "banner", "title": "罠：%s" % SD.name_of(card_id, battle.art_set), "sub": who + ("が開いた" if manual else "の罠が開いた"), "col": BONE, "dur": 1.9})
	await battle.wait(0.3)


func out_moment(pid: int) -> void:
	battle.shake(0.6)
	var p: Vector2 = battle.plates[pid].position
	_plate_pop(pid)
	battle.fx.add({"kind": "burst", "pos": p, "col": BONE, "n": 24, "r": 200.0, "dur": 0.7})
	stamp(p, "脱落", BONE, 48, 1.6)
	await battle.wait(0.8)


func over_moment(won: bool, winner: int) -> void:
	# 網は決着の紙が出るまで重ねて残す（紙の網に切れ目なくつなぐ）
	battle.fx_top.add({"kind": "dither", "col": INK2, "level": 8, "dur": 1.9})
	battle.shake(0.4)
	if winner >= 0:
		var wp: Vector2 = battle.plates[winner].position
		_plate_pop(winner)
		battle.fx.add({"kind": "burst", "pos": wp, "col": GOLD if won else BONE, "n": 28, "r": 280.0, "dur": 1.0})
	await battle.wait(1.2)
