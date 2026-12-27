extends Node2D
## ホームの弾選び。
## ←→ を押すと：並んだ札が箱へ戻る → 4つの箱（MTG のブースターボックスの形。3D。絵は正面・側面・ふたに回りこむ）が回る → 正面に来た箱のふたが開いて、札が飛び出す。
## 選んだ弾はすぐ切り替わる（待たずに「はじめる」を押せる。続けて押せば、箱が回りつづける）。
## 弾を足すときは SETS に1行。art＝正面の絵・art2＝側面とふたの絵（Ink Studio の札の名前。変えたら tools/setbox_art.gd で焼き直す）、mark＝弾の印（11×11）、faces＝決まった顔の札（無ければ山から選ぶ）。

const Lab = preload("lab.gd")
const Patterns = preload("patterns.gd")
const ART := "res://src/tag/frames/setbox/"      # 箱に刷る絵（tools/setbox_art.gd が札の絵から焼く）
const Glow = preload("pack_stage.gd").Glow
const SETS := [
	{"id": "night_k", "no": "第一弾", "name": "血盟", "art": "b095", "art2": "b099", "mark": ["...........", ".....#.....", "....###....", "....###....", "...#####...", "..#######..", "..#######..", "..#######..", "...#####...", "....###....", "..........."], "body": Color("4a0a12"), "edge": Color("e3202b"), "snd": "heart"},
	{"id": "night_u", "no": "第二弾", "name": "満潮", "art": "u184", "art2": "u200", "mark": ["...........", "....####...", "..###..##..", ".##.....#..", ".##........", ".###....##.", "..#########", "...#####...", "...........", ".#########.", "..........."], "body": Color("0b2f3a"), "edge": Color("3fc1c9"), "snd": "wave"},
	{"id": "night_s", "no": "第三弾", "name": "凶星", "art": "u196", "art2": "u197", "mark": [".....#.....", ".....#.....", "..#..#..#..", "...#.#.#...", "....###....", "###########", "....###....", "...#.#.#...", "..#..#..#..", ".....#.....", ".....#....."], "body": Color("2a1744"), "edge": Color("f0b23c"), "snd": "chime", "faces": ["ns129", "ns133", "ns126", "ns122", "ns123"]},
	{"id": "charm", "no": "第四弾", "name": "チャーム", "art": "b100", "art2": "b096", "mark": ["....###....", "....#.#....", "....###....", "...#####...", "..#######..", ".###...###.", ".##..#..##.", ".###...###.", "..#######..", "...#####...", "....###...."], "body": Color("3a3024"), "edge": Color("efe3c8"), "snd": "coin", "faces": ["nk098", "nk090", "nk097", "nk096", "nk094"]},
]
const MOUTH := Vector2(1290, 300)      # 箱の口（札が出入りする所）
const HOLD := 0.3                      # 正面で一拍ためる秒

var h                     # home_view
var t
var L
var at := 0.0             # いま正面にある所（1.0＝となりの箱。端は輪につながる）
var goal := 0
var show := 0.0           # 箱が見えている割合
var st := ""              # ""｜in（札が戻る）｜spin｜hold（正面で一拍ためる）｜out（札が飛び出す）
var clock := 0.0
var glow: Glow
var _made := 0            # 先に作っておいた箱の数
static var _art := {}
var _wait := 30


static func reg() -> void:
	Lab.reg_pick("set_row", "弾の切り替え（←→）", "box", ["box", "cut"], "見た目", ["箱が並んで回る", "すぐ切り替わる"])
	Lab.reg("set_speed", "箱が回る速さ", 1.0, 0.5, 2.0, 0.1, "見た目", "×")


static func index(id: String) -> int:
	for i in SETS.size():
		if String(SETS[i].id) == id:
			return i
	return -1


static func faces(id: String) -> Array:
	var i := index(id)
	return SETS[i].get("faces", []) if i >= 0 else []


func setup(home) -> void:
	h = home
	t = home.t
	L = home.look
	z_index = 8
	visible = false
	glow = Glow.new(0, Vector2(420, 300), 300.0)
	glow.show_behind_parent = true
	add_child(glow)


func busy() -> bool:
	return st != ""


func step(d: int) -> void:
	var i := index(String(t.pattern))
	go(posmod(i + d, SETS.size()) if i >= 0 else (0 if d > 0 else SETS.size() - 1), d)


## i＝選ぶ弾、d＝回る向き（0＝近いほう）。
func go(i: int, d: int = 0) -> void:
	var id := String(SETS[i].id)
	if id == String(t.pattern) or not Patterns.has(id):
		return
	var n := SETS.size()
	if st == "":
		goal = maxi(0, index(String(t.pattern)))
		at = goal
	var k := posmod(i - goal, n)
	if d < 0 or (d == 0 and k > n / 2):
		k -= n
	goal += k
	t.set_pattern(id)
	if not anim():
		t.sfx.play("pick")
		stop()
		return
	t.sfx.play("draw", -4.0, 0.9)
	t.sfx.play_act("wood", -12.0, 1.25)
	if st == "" or st == "out":
		_go("in")


func anim() -> bool:
	return String(Lab.val("set_row", "box")) == "box" and not t.instant and (force or DisplayServer.get_name() != "headless")


var force := false        # 試験用：画面なしでも動かす


func stop() -> void:
	st = ""
	show = 0.0
	visible = false


func _go(s: String) -> void:
	st = s
	clock = 0.0
	z_index = 0 if s == "out" else 8      # 飛び出した札は箱の手前へ（同じ高さなら、あとから足した札が上）


func _process(dt: float) -> void:
	if h == null:
		return
	if not h.on():
		if st != "":
			stop()
		return
	if st == "":
		# 止まっている間に、箱を1つずつ作っておく（回しはじめに引っかからない）
		if _wait > 0:
			_wait -= 1
		elif _made < SETS.size() and anim():
			_build(_made)
			_made += 1
			_wait = 3
			if _made == SETS.size():      # 見えない所で一度描いて、シェーダーの支度も済ませる
				goal = maxi(0, index(String(t.pattern)))
				at = goal
				_place()
		return
	dt = minf(dt, 0.05) * float(Lab.val("set_speed", 1.0))
	clock += dt
	visible = true
	match st:
		"in":
			show = minf(1.0, show + dt / 0.16)
			_turn(dt)
			if clock >= 0.17:
				h.gone()
				_go("spin")
		"spin":
			show = 1.0
			_turn(dt)
			if absf(at - goal) < 0.012:
				at = goal
				t.sfx.play("place", -2.0, 0.85)
				_go("hold")
		"hold":
			show = 1.0
			if at != float(goal):      # ためている間に、また押された
				_go("spin")
			elif clock >= HOLD:
				t.sfx.play_act("release", -5.0)
				t.sfx.play_act(String(_def(goal).snd), -7.0)
				h.burst()
				_go("out")
		"out":
			show = 1.0 - smoothstep(0.16, 0.42, clock)
			if clock >= 0.42:
				at = goal
				stop()
				return
	var lit := 0.0      # ためている間に口が光りはじめ、飛び出すと引く
	if st == "hold":
		lit = 0.6 * clampf(clock / HOLD, 0.0, 1.0)
	elif st == "out":
		lit = 0.6 + 0.4 * sin(clampf(clock / 0.12, 0.0, 1.0) * PI) - 0.6 * smoothstep(0.06, 0.42, clock)
	glow.lay(h._o() + MOUTH + Vector2(0, -30), _def(goal).edge, lit * 0.9, clock)
	_place()
	queue_redraw()


func _turn(dt: float) -> void:
	var was := roundi(at)
	at = lerpf(at, float(goal), 1.0 - exp(-dt * 11.0))
	if roundi(at) != was:
		t.sfx.play_act("wood", -9.0, 1.0)


func _def(i: int) -> Dictionary:
	return SETS[posmod(i, SETS.size())]


# ================================================================ 箱（3D。MTG のブースターボックスの形：絵が正面・側面・ふたに回りこんで印刷された厚紙の箱）
const PX := {"front": Rect2(0, 0, 544, 600), "side": Rect2(544, 0, 360, 600), "top": Rect2(0, 600, 544, 360)}      # 展開図（904×960）
const SZ := Vector3(1.36, 1.5, 0.9)
const VIEW := Rect2(792, 150, 984, 516)      # 描く窓（ホームの大きな板の右側）
const SHADER := preload("res://shaders/set_box.gdshader")
var vp: SubViewport
var boxes: Array = []      # 弾ごとに {root, lid, mats, on}


func _rig() -> void:
	if vp != null:
		return
	vp = SubViewport.new()
	vp.size = Vector2i(VIEW.size)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var cam := Camera3D.new()
	cam.fov = 23.5
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0, 2.5, 6.3), Vector3(0, 0.82, 0))
	for s in SETS:
		boxes.append({})


## 展開図を1枚に刷る（1回だけ）。
func _print_box(s: Dictionary) -> ViewportTexture:
	var sv := SubViewport.new()
	sv.size = Vector2i(904, 960)
	sv.disable_3d = true
	sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(sv)
	var n := Node2D.new()
	n.draw.connect(_paint.bind(n, s))
	sv.add_child(n)
	return sv.get_texture()


func _quad(at_: Vector3, rot: Vector3, size_: Vector2, part: String, tex: Texture2D, s: Dictionary, to: Node3D, mats: Array) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size_
	m.mesh = q
	m.position = at_
	m.rotation = rot
	var mt := ShaderMaterial.new()
	mt.shader = SHADER
	mt.set_shader_parameter("tex", tex)
	mt.set_shader_parameter("edge", s.edge)
	if part == "":
		mt.set_shader_parameter("plain", 1.0)
	else:
		var r: Rect2 = PX[part]
		mt.set_shader_parameter("region", Vector4(r.position.x / 904.0, r.position.y / 960.0, r.size.x / 904.0, r.size.y / 960.0))
	m.material_override = mt
	to.add_child(m)
	mats.append(mt)
	return m


func _build(i: int) -> void:
	_rig()
	if not (boxes[i] as Dictionary).is_empty():
		return
	var s: Dictionary = SETS[i]
	var tex := _print_box(s)
	var root := Node3D.new()
	vp.add_child(root)
	var mats: Array = []
	var x := SZ.x * 0.5
	var z := SZ.z * 0.5
	var h2 := SZ.y * 0.5
	var side := Vector2(SZ.z, SZ.y)
	_quad(Vector3(0, h2, z), Vector3.ZERO, Vector2(SZ.x, SZ.y), "front", tex, s, root, mats)
	_quad(Vector3(x, h2, 0), Vector3(0, PI / 2, 0), side, "side", tex, s, root, mats)
	_quad(Vector3(-x, h2, 0), Vector3(0, -PI / 2, 0), side, "side", tex, s, root, mats)
	# 内側（ふたが開くと見える）
	_quad(Vector3(0, h2, -z), Vector3.ZERO, Vector2(SZ.x, SZ.y), "", tex, s, root, mats)
	_quad(Vector3(x, h2, 0), Vector3(0, -PI / 2, 0), side, "", tex, s, root, mats)
	_quad(Vector3(-x, h2, 0), Vector3(0, PI / 2, 0), side, "", tex, s, root, mats)
	# 中のパック：正面の絵を刷った袋が、奥から手前へ立って並ぶ
	for j in 6:
		for k in 2:
			_quad(Vector3((k - 0.5) * SZ.x * 0.48, SZ.y - 0.72 - 0.02 * ((j + k) % 2), -z + 0.12 + j * 0.13), Vector3(-0.12, 0, 0), Vector2(SZ.x * 0.45, 1.3), "front", tex, s, root, mats)
	# ふた：奥の辺でひらく
	var lid := Node3D.new()
	lid.position = Vector3(0, SZ.y, -z)
	root.add_child(lid)
	_quad(Vector3(0, 0.002, z), Vector3(-PI / 2, 0, 0), Vector2(SZ.x, SZ.z), "top", tex, s, lid, mats)
	_quad(Vector3(0, -0.002, z), Vector3(PI / 2, 0, 0), Vector2(SZ.x, SZ.z), "", tex, s, lid, mats)
	# 床の影
	var sh := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(SZ.x + 0.9, SZ.z + 0.9)
	sh.mesh = q
	sh.rotation = Vector3(-PI / 2, 0, 0)
	sh.position = Vector3(0, -0.01, 0.05)
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.gradient = Gradient.new()
	g.gradient.colors = PackedColorArray([Color(0, 0, 0, 0.95), Color(0, 0, 0, 0)])
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_texture = g
	sh.material_override = sm
	root.add_child(sh)
	boxes[i] = {"root": root, "lid": lid, "mats": mats}


## 箱を並べる。d＝正面からのずれ（輪につながっているので、近いほうの側に置く）。
func _place() -> void:
	_rig()
	var n := SETS.size()
	for i in n:
		if (boxes[i] as Dictionary).is_empty():
			_build(i)
		var d := fposmod(float(i) - at + n * 0.5, float(n)) - n * 0.5
		var a := minf(1.0, absf(d))
		var b: Dictionary = boxes[i]
		var front: bool = i == posmod(goal, n)
		var open := 0.0
		var y := (1.0 - show) * -0.5
		if front and st == "hold":      # ためて、わずかに震える
			open = 0.05 * smoothstep(0.0, 0.1, clock) + 0.5 * smoothstep(0.12, HOLD, clock)
			y += 0.012 * sin(clock * 90.0)
		elif front and st == "out":
			open = 1.0 - 0.45 * pow(1.0 - clampf(clock / 0.12, 0.0, 1.0), 3.0)
			y -= 0.10 * sin(clampf(clock / 0.2, 0.0, 1.0) * PI)
		b.root.visible = absf(d) < 1.95
		b.root.position = Vector3(d * 1.70, y, -0.75 * a)
		b.root.rotation.y = -0.42 - d * 0.5 + (0.0 if st != "hold" or not front else 0.02 * sin(clock * 70.0))
		b.lid.rotation.x = -open * 1.95
		var dim := (1.0 - 0.52 * a) * clampf((1.95 - absf(d)) / 0.4, 0.0, 1.0)
		for m in b.mats:
			m.set_shader_parameter("dim", dim)
			m.set_shader_parameter("lamp", open * 0.55)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _draw() -> void:
	if show > 0.0 and vp != null:
		draw_texture_rect(vp.get_texture(), Rect2(h._o() + VIEW.position, VIEW.size), false, Color(1, 1, 1, show))


# ================================================================ 印刷の絵
static func crop(tex: Texture2D, asp: float, f: float) -> Rect2:
	var z := tex.get_size()
	var hh := minf(z.y, z.x / asp)
	var ww := minf(z.x, z.y * asp)
	return Rect2((z.x - ww) * 0.5, (z.y - hh) * f, ww, hh)


static func art(s: Dictionary, k: String = "art") -> Texture2D:
	var id := String(s[k])
	if not _art.has(id):
		var p := ART + id + ".webp"
		_art[id] = load(p) if ResourceLoader.exists(p) else (ImageTexture.create_from_image(Image.load_from_file(p)) if FileAccess.file_exists(p) else null)
	return _art[id]


func _word(ci: CanvasItem, c: Vector2, s: String, fs: int, col: Color, o: float) -> void:
	for v in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1), Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(1, 2), Vector2(0, 2)]:
		L.tc_bold(ci, L.f_head, c + v * o, s, fs, L.INK2)
	L.tc_bold(ci, L.f_head, c, s, fs, col)


## 弾の印（箱の角と側面に刷る）。
func mark(ci: CanvasItem, c: Vector2, s: Dictionary, px: float) -> void:
	var rows: Array = s.mark
	for y in rows.size():
		for x in String(rows[y]).length():
			if String(rows[y])[x] == "#":
				ci.draw_rect(Rect2(c + (Vector2(x, y) - Vector2(5.5, 5.5)) * px, Vector2(px, px)), s.edge)


func _paint(ci: Node2D, s: Dictionary) -> void:
	var body: Color = s.body
	var edge: Color = s.edge
	var a := art(s)
	var a2 := art(s, "art2")
	for part in PX:
		var r: Rect2 = PX[part]
		ci.draw_rect(r, body)
		var tx := a if part == "front" else a2
		if tx != null:
			ci.draw_texture_rect_region(tx, r, crop(tx, r.size.x / r.size.y, 0.12 if part == "front" else 0.35))
		# 下（ふたは手前）へ向かって、弾の色に沈める
		var n := 24
		var from := 0.62 if part == "front" else 0.5
		for i in n:
			var y := r.position.y + r.size.y * (from + (1.0 - from) * i / n)
			ci.draw_rect(Rect2(r.position.x, y, r.size.x, r.size.y * (1.0 - from) / n + 1.0), Color(body.darkened(0.45), 0.92 * pow(float(i) / n, 0.8)))
	# 正面
	var f: Rect2 = PX.front
	ci.draw_rect(Rect2(0, 0, f.size.x, 66), Color(L.INK2, 0.72))
	ci.draw_rect(Rect2(0, 66, f.size.x, 4), edge)
	_word(ci, Vector2(f.size.x * 0.5, 34), "REGALION", 48, L.BONE, 3.0)
	var fs := 128 if String(s.name).length() <= 2 else 96
	_word(ci, Vector2(f.size.x * 0.5, 474), String(s.name), fs, L.BONE, 6.0)
	ci.draw_rect(Rect2(0, 552, f.size.x, 48), edge)
	L.tc_bold(ci, L.f_head, Vector2(f.size.x * 0.5, 577), String(s.no) + "　ブースター", 32, L.INK2)
	# 側面
	var d: Rect2 = PX.side
	var cx := d.get_center().x
	ci.draw_circle(Vector2(cx, 372), 84.0, Color(L.INK2, 0.8))
	mark(ci, Vector2(cx, 372), s, 12.0)
	_word(ci, Vector2(cx, 502), String(s.name), 96 if String(s.name).length() <= 2 else 64, L.BONE, 4.0)
	ci.draw_rect(Rect2(d.position.x, 552, d.size.x, 48), edge)
	L.tc_bold(ci, L.f_head, Vector2(cx, 577), "REGALION", 32, L.INK2)
	# ふた
	var u: Rect2 = PX.top
	_word(ci, u.position + Vector2(u.size.x * 0.5, 190), "REGALION", 96, L.BONE, 5.0)
	_word(ci, u.position + Vector2(u.size.x * 0.5, 290), String(s.no) + "　" + String(s.name), 48, edge, 3.0)
	ci.draw_rect(Rect2(u.position + Vector2(0, u.size.y - 12), Vector2(u.size.x, 12)), edge)


## 上の段の小さな箱（いつも4つ見えていて、押しても選べる）。
func draw_mini(ci: CanvasItem, d: Dictionary) -> void:
	var s: Dictionary = SETS[int(d.set)]
	var on: bool = String(s.id) == String(t.pattern)
	var r: Rect2 = d.rect
	if on or bool(d.hover):
		r.position.y -= 6.0
	var m := 1.0 if on else (0.85 if bool(d.hover) else 0.5)
	var c := func(x: Color) -> Color: return Color(x.r * m, x.g * m, x.b * m)
	# 斜めから見た箱：正面・右の側面・ふた
	var f := Rect2(r.position + Vector2(0, 12), r.size - Vector2(12, 12))
	var up := Vector2(12, -12)
	var tr := Vector2(f.end.x, f.position.y)
	var lidp := PackedVector2Array([f.position, tr, tr + up, f.position + up])
	var sidep := PackedVector2Array([tr, f.end, f.end + up, tr + up])
	var ring := PackedVector2Array([f.position, f.position + up, tr + up, f.end + up, f.end, Vector2(f.position.x, f.end.y), f.position])
	ci.draw_colored_polygon(lidp, c.call((s.edge as Color).lerp(s.body, 0.35)))
	ci.draw_colored_polygon(sidep, c.call((s.body as Color).darkened(0.35)))
	ci.draw_rect(f, c.call(s.body))
	var tex := art(s)
	if tex != null:
		ci.draw_texture_rect_region(tex, Rect2(f.position, f.size - Vector2(0, 21)), crop(tex, f.size.x / (f.size.y - 21.0), 0.12), Color(m, m, m))
	ci.draw_rect(Rect2(f.position.x, f.end.y - 21, f.size.x, 21), s.edge if on else L.INK2)
	L.tc_bold(ci, L.f_head, Vector2(f.get_center().x, f.end.y - 10), String(s.no), 16, L.INK2 if on else Color(L.BONE, 0.8))
	ci.draw_polyline(ring, L.BONE if on else L.INK2, 3.0)


## 札の両わきの矢印。
func draw_arrow(ci: CanvasItem, d: Dictionary) -> void:
	var bx: Array = L.btn_box(ci, d.rect, "", bool(d.hover))
	var c: Vector2 = bx[0].get_center()
	var g := int(d.arrow)
	for i in 5:      # ドットの三角
		ci.draw_rect(Rect2(c.x + g * (6 - i * 3) - 1.5, c.y - 1.5 - i * 3, 3, 3 + i * 6), bx[1])
