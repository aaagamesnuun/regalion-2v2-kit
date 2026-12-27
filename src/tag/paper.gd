extends Node2D
## 手に持った札1枚。札の描き方（look）はそのまま小さな画面に写し、それを紙の板に貼って、本当の奥行きで傾け・しならせる。
## 前の「札の頂点を斜めにゆがめる」方式は、線や字ごとに歪むので紙に見えず、引っぱり始めると平らに戻していた。
## 動きはばね：向き（ang）・しなり（bend）・場所（position）。動かす人は holder.gd。

const CardActor = preload("res://src/battle/card_actor.gd")
const S := 2.0                 # 写しの細かさ
const PAD := 14.0
const NX := 14
const NY := 20

const SHAPE := """
shader_type canvas_item;
render_mode blend_mix;
uniform vec2 size = vec2(340.0, 476.0);   // 写しの大きさ（ふちの余白こみ）
uniform vec2 ang = vec2(0.0);             // x＝左右（正で右が奥）、y＝上下（正で下が奥）
uniform vec3 bend = vec3(0.0);            // しなり：左右・上下・ねじれ
uniform vec2 grab = vec2(0.0);            // つまんでいる所（ここは動かない）
uniform float back = 0.0;                 // 紙の厚みのぶん奥へ
uniform vec2 mid = vec2(0.0);             // 板の真ん中（札の座標）
uniform float sharp = 1.0;
varying vec3 nrm;
vec3 place(vec2 p) {
	vec2 d = (p - grab) / 476.0;
	float z = (bend.x * d.x * d.x + bend.y * d.y * d.y + bend.z * d.x * d.y) * 476.0 - back;
	vec3 v = vec3(p, z);
	float cy = cos(ang.x); float sy = sin(ang.x);
	v = vec3(v.x * cy + v.z * sy, v.y, -v.x * sy + v.z * cy);
	float cx = cos(ang.y); float sx = sin(ang.y);
	return vec3(v.x, v.y * cx + v.z * sx, -v.y * sx + v.z * cx);
}
void vertex() {
	vec2 p = VERTEX * size + mid;
	vec3 v = place(p);
	vec3 a = place(p + vec2(2.0, 0.0)) - v;
	vec3 b = place(p + vec2(0.0, 2.0)) - v;
	nrm = normalize(cross(a, b));
	VERTEX = v.xy * (1150.0 / (1150.0 - v.z));
}
"""
const FACE := SHAPE + """
uniform vec2 light = vec2(-0.35, -0.55);
uniform float gloss = 1.0;
void fragment() {
	vec2 dx = dFdx(UV) * 0.375;
	vec2 dy = dFdy(UV) * 0.375;
	vec4 c = texture(TEXTURE, UV + dx * 0.35 + dy) + texture(TEXTURE, UV - dx + dy * 0.35) + texture(TEXTURE, UV + dx - dy * 0.35) + texture(TEXTURE, UV - dx * 0.35 - dy);
	c *= 0.25;
	if (c.a > 0.001) { c.rgb /= c.a; }
	vec3 n = normalize(nrm);
	// 光は左上の手前から。向きとしなりで、面の明るさがなめらかに変わる
	vec3 l = normalize(vec3(light, 1.0));
	float d = dot(n, l) - l.z;
	c.rgb *= 1.0 + clamp(d * 0.95, -0.42, 0.3);
	// 紙の表の照り：傾けると、うすい帯がすべる
	vec3 h = normalize(l + vec3((UV - 0.5) * vec2(-0.9, -1.2), 1.0));
	float tilted = clamp(length(n.xy) * 5.0, 0.0, 1.0);
	float sp = pow(max(dot(n, h), 0.0), 90.0);
	c.rgb += vec3(1.0, 0.97, 0.88) * sp * 0.17 * gloss * tilted;
	// 紙の目
	vec2 g = floor(UV * size);
	float grain = fract(sin(dot(g, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
	c.rgb += grain * 0.022;
	COLOR = vec4(c.rgb, c.a * COLOR.a);
}
"""
const EDGE := SHAPE + """
uniform vec4 col : source_color = vec4(0.86, 0.82, 0.72, 1.0);
void fragment() {
	float a = texture(TEXTURE, UV).a;
	COLOR = vec4(col.rgb, step(0.5, a) * COLOR.a);
}
"""
const SHADE := SHAPE + """
uniform float soft = 10.0;
void fragment() {
	float a = 0.0;
	vec2 r = vec2(soft) / size;
	for (int i = -2; i <= 2; i++) { for (int j = -2; j <= 2; j++) {
		a += texture(TEXTURE, UV + vec2(float(i), float(j)) * 0.5 * r).a;
	} }
	COLOR = vec4(0.012, 0.018, 0.07, a / 25.0 * 0.5 * COLOR.a);
}
"""
# 枠の手前へ飛び出した部分（ink_art.gd の front_now）：札より手前の、もう1枚の板
const OVER := SHAPE + """
uniform vec2 drop = vec2(0.02, 0.03);
uniform float dark = 0.5;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float a = 0.0;
	for (int i = -2; i <= 2; i++) { for (int j = -2; j <= 2; j++) {
		a += min(texture(TEXTURE, UV - drop + vec2(float(i), float(j)) * drop.y * 0.28).a, 1.0);
	} }
	a = a / 25.0 * dark * (1.0 - min(c.a, 1.0));
	vec2 e = smoothstep(vec2(0.0), vec2(0.07), min(UV, 1.0 - UV));      // 層の端で、切り口を見せない
	COLOR = vec4(c.rgb, max(c.a, a)) * COLOR.a * e.x * e.y;
}
"""
static var _mesh: ArrayMesh
static var _sh: Dictionary = {}

var table
var src = null                 # もとの札（手札・見本）。持っている間は隠す
var card                       # 写しの札
var vp: SubViewport
var faces: Array = []          # [影, 厚み, 表]
var over: MeshInstance2D       # 枠の手前へ飛び出した部分
var on := false
var w0 := 340.0
var grab := Vector2.ZERO       # つまんだ所（写しの札の座標）
var to := Vector2.ZERO         # 行き先
var scale_to := 1.0
var ang := Vector2.ZERO
var ang_v := Vector2.ZERO
var ang_to := Vector2.ZERO
var bend := Vector3.ZERO
var bend_v := Vector3.ZERO
var bend_to := Vector3.ZERO
var vel := Vector2.ZERO
var spin := 0.0                # 面の中での回り（rad）
var spin_v := 0.0
var spin_to := 0.0
var lift := 0.0
var lift_to := 0.0
var stiff := 1.0               # 場所のついてくる速さ（1＝ふつう）
var direct := false            # 場所と回りを、そのまま行き先に置く（シャカパチ）
var look_off := Vector2.ZERO   # 画面のどこにあるかで変わる、覗く向き（-1〜1）
var depth_k := 1.0
var bend_k := 1.0
var fade := 1.0


static func _shader(code: String) -> Shader:
	if not _sh.has(code):
		var s := Shader.new()
		s.code = code
		_sh[code] = s
	return _sh[code]


static func _grid() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var v := PackedVector2Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	for j in NY + 1:
		for i in NX + 1:
			var q := Vector2(float(i) / NX, float(j) / NY)
			v.append(q - Vector2(0.5, 0.5))
			uv.append(q)
	for j in NY:
		for i in NX:
			var a := j * (NX + 1) + i
			ix.append_array([a, a + 1, a + NX + 1, a + 1, a + NX + 2, a + NX + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = ix
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return _mesh


func setup(t) -> void:
	table = t
	visible = false
	vp = SubViewport.new()
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	for code in [SHADE, EDGE, FACE]:
		var m := MeshInstance2D.new()
		m.mesh = _grid()
		m.texture = vp.get_texture()
		m.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var mt := ShaderMaterial.new()
		mt.shader = _shader(code)
		m.material = mt
		add_child(m)
		RenderingServer.canvas_item_set_custom_rect(m.get_canvas_item(), true, Rect2(-900, -900, 1800, 1800))
		faces.append(m)
	faces[1].material.set_shader_parameter("back", 3.5)
	over = MeshInstance2D.new()
	over.mesh = _grid()
	over.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var om := ShaderMaterial.new()
	om.shader = _shader(OVER.replace("blend_mix", "blend_premul_alpha"))
	om.set_shader_parameter("back", -14.0)
	over.material = om
	over.visible = false
	add_child(over)
	RenderingServer.canvas_item_set_custom_rect(over.get_canvas_item(), true, Rect2(-1600, -1600, 3200, 3200))


## 札を手に取る。at＝つまんだ所（画面の座標）。
func take(a, at: Vector2, width: float, open: bool) -> void:
	if on:
		drop()
	src = a
	on = true
	w0 = width
	card = CardActor.new()
	card.setup(table, String(a.cid), String(a.mode), width)
	card.open = open
	card.pub = a.pub
	card.pid = a.pid
	card.mine = a.mine
	card.uid = a.uid
	card.art_play = a.art_play
	card.art_sides = true
	card.t_paper = true
	for k in a.get_meta_list():
		card.set_meta(k, a.get_meta(k))
	card.set_meta("os", S)         # 字の細かさ（スマホのときだけ使う。util.gd の osv）
	var sz := Vector2(width, width * 1.4) + Vector2(PAD, PAD) * 2.0
	vp.size = Vector2i(sz * S)
	vp.canvas_transform = Transform2D(0.0, Vector2(S, S), 0.0, sz * S * 0.5)
	vp.add_child(card)
	card.shadow.visible = false
	a.art.hand_to(card.art)
	card.art.sync_to(a.art)
	for m in faces:
		m.material.set_shader_parameter("size", sz)
	var k0: float = a.w * a.scale.x / width
	position = a.position
	scale = Vector2(k0, k0)
	scale_to = k0
	to = position
	grab = ((at - a.position) / maxf(k0, 0.01)).clamp(-sz * 0.5, sz * 0.5)
	ang = Vector2.ZERO
	ang_v = Vector2.ZERO
	ang_to = Vector2.ZERO
	bend = Vector3.ZERO
	bend_v = Vector3.ZERO
	bend_to = Vector3.ZERO
	vel = Vector2.ZERO
	spin = 0.0
	spin_v = 0.0
	spin_to = 0.0
	lift = 0.0
	lift_to = 1.0
	stiff = 1.0
	direct = false
	fade = 1.0
	look_off = Vector2.ZERO
	a.modulate.a = 0.0
	visible = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_push()


## もとの札へ戻す（その場で入れ替わる）。
func drop() -> void:
	if not on:
		return
	on = false
	visible = false
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if src != null and is_instance_valid(src):
		src.modulate.a = 1.0
		card.art.set_motion(false)
		card.art.set_depth(0.0)
		if src.art_sides or src == table.inspect:
			card.art.hand_to(src.art)
			src.art.orbit = Vector2.INF
	src = null
	if card != null and is_instance_valid(card):
		card.queue_free()
	card = null


## 紙を弾く：しなって、戻る。
func flick(k: float = 1.0) -> void:
	bend_v += Vector3(2.2, -5.5, 1.4) * k * bend_k
	ang_v += Vector2(randf_range(-0.7, 0.7), -1.6) * k


func tick(delta: float) -> void:
	if not on:
		return
	if src == null or not is_instance_valid(src):
		drop()
		return
	var left := minf(delta, 0.1)
	while left > 0.0:
		var dt := minf(left, 1.0 / 120.0)
		left -= dt
		var p0 := position
		if direct:
			position = to
			spin = spin_to
		else:
			position = position.lerp(to, 1.0 - exp(-dt * 26.0 * stiff))
			spin_v += (150.0 * (spin_to - spin) - 13.0 * spin_v) * dt
			spin += spin_v * dt
		vel = vel.lerp((position - p0) / dt, 1.0 - exp(-dt * 22.0))
		ang_v += (210.0 * (ang_to - ang) - 17.0 * ang_v) * dt
		ang += ang_v * dt
		bend_v += (520.0 * (bend_to * bend_k - bend) - 13.0 * bend_v) * dt
		bend += bend_v * dt
	ang = ang.clamp(Vector2(-0.72, -0.6), Vector2(0.72, 0.6))
	bend = bend.clamp(Vector3(-0.9, -0.9, -0.9), Vector3(0.9, 0.9, 0.9))
	var k := lerpf(scale.x, scale_to, 1.0 - exp(-delta * 18.0))
	scale = Vector2(k, k)
	lift = lerpf(lift, lift_to, 1.0 - exp(-delta * 14.0))
	rotation = spin
	_push()


func _push() -> void:
	modulate.a = fade
	for m in faces:
		var mt: ShaderMaterial = m.material
		mt.set_shader_parameter("ang", ang)
		mt.set_shader_parameter("bend", bend)
		mt.set_shader_parameter("grab", grab)
	# 影：持ち上げるほど離れて、ぼける
	faces[0].position = (Vector2(10.0, 26.0) * lift / maxf(scale.x, 0.2)).rotated(-rotation)
	faces[0].material.set_shader_parameter("soft", 5.0 + 20.0 * lift)
	var f: Array = card.art.front_now() if card != null else []
	over.visible = not f.is_empty()
	if over.visible:
		var r: Rect2 = f[1]
		over.texture = f[0]
		over.material.set_shader_parameter("size", r.size)
		over.material.set_shader_parameter("mid", r.get_center())
		over.material.set_shader_parameter("ang", ang)
		over.material.set_shader_parameter("grab", grab)
	if card == null:
		return
	# 札の本当の向き → 窓の奥を見る向き（左が手前に来れば、左から覗いている）
	card.art.orbit = Vector2(clampf(-ang.x * 0.95 - look_off.x * 0.16, -0.36, 0.36), clampf(ang.y * 0.6 + look_off.y * 0.05, -0.15, 0.19))
	card.art.set_depth(depth_k * lift, table.look.wall_hue(card))
	# 点け替わった条件の札など、もとの札の変化を写す
	if src != null and is_instance_valid(src):
		if card.pub != src.pub or not is_equal_approx(card.dim, src.dim):
			card.pub = src.pub
			card.set_dim(src.dim)
			card.redraw()
