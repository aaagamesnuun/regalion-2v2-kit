extends Node2D
## 立体のチャーム1つ（背景なし）。カプセルから出てくるとき・丸い札の中で傾くときに使う。
## 形と絵は src/tag/frames/charm3d/（tools/charm3d/build.py と pack.gd が作る）。小さく並べる所は、1枚の絵にした丸い札 coin() を使う。
##   var c = Charm3D.new(); c.setup("m_spell", 384); add_child(c); c.px = 300; c.yaw = 0.4; c.lay()
## カプセルは charm_cap.gd、枠とチャームがいっしょに傾く丸い札は charm_round.gd。

const Charm = preload("charm.gd")
const DIR := "res://src/tag/frames/charm3d/"
const BODY := preload("res://src/tag/frames/charm3d/charm.gdshader")
const DIST := 3.5          # 見る距離（build.py と同じ）
const EXT := 1.42          # 窓の半分の広さ（絵の半分の幅＝1。回しても切れないだけの余白）
const COIN_W := 1.16       # coin_<id>.png の一辺は、枠の外側の何倍か（build.py と同じ）
const IN_COIN := 0.80 * 1.10      # 丸い枠の外側の幅に対する、チャームの絵の幅（build.py の HOLE×COIN）
## カプセルの色（build.py と同じ）。12とも違う
const TINT := {"plain": Color(0.80, 0.70, 0.52), "small": Color(0.24, 0.52, 0.36), "tough": Color(0.20, 0.38, 0.62), "spell": Color(0.48, 0.20, 0.60), "heavy": Color(0.86, 0.54, 0.10), "sharp": Color(0.74, 0.06, 0.06),
	"twin": Color(0.72, 0.76, 0.80), "even": Color(0.16, 0.62, 0.66), "blood": Color(0.78, 0.20, 0.45), "mid": Color(0.62, 0.66, 0.16), "fire": Color(0.93, 0.83, 0.25), "echo": Color(0.50, 0.32, 0.18)}

static var _res := {}

var id := ""
var px := 300.0            # 絵の幅（画面での長さ）
var yaw := 0.0
var pitch := 0.0
var roll := 0.0
var fade := 1.0
var flash := 0.0
var shade := 0.0           # 後ろへ落とす影の濃さ
var vp: SubViewport
var body: MeshInstance3D


static func tex(name: String) -> Texture2D:
	if not _res.has(name):
		_res[name] = load(DIR + name + ".png") if ResourceLoader.exists(DIR + name + ".png") else null
	return _res[name]


static func tint(cid: String) -> Color:
	return TINT.get(Charm.deck_of(cid), Color.WHITE)


## 丸い札（1枚の絵）。r＝枠の外側の半径。描く先は、なめらかに縮める層（soft()）で。
static func coin(ci: CanvasItem, cid: String, c: Vector2, r: float, a: Color = Color.WHITE) -> void:
	var t := tex("coin_" + Charm.deck_of(cid))
	if t != null:
		var w := r * COIN_W
		ci.draw_texture_rect(t, Rect2(c - Vector2(w, w), Vector2(w, w) * 2.0), false, a)


## 油絵の絵を、なめらかに縮めて描く層にする（ほかのドットの絵とは、描く層を分ける）。
static func soft(ci: CanvasItem) -> void:
	ci.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func setup(cid: String, size: int = 512, aa: int = Viewport.MSAA_4X) -> void:
	id = Charm.deck_of(cid)
	soft(self)
	material = CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	vp = SubViewport.new()
	vp.size = Vector2i(size, size)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = aa
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var cam := Camera3D.new()
	cam.fov = rad_to_deg(2.0 * atan(EXT / DIST))
	cam.near = 0.5
	cam.far = 8.0
	cam.position = Vector3(0, 0, DIST)
	vp.add_child(cam)
	body = MeshInstance3D.new()
	var path := DIR + id + ".res"
	if ResourceLoader.exists(path):
		body.mesh = load(path)
	var m := ShaderMaterial.new()
	m.shader = BODY
	m.set_shader_parameter("pic", tex(id))
	m.set_shader_parameter("hgt", tex(id + "_d"))
	m.set_shader_parameter("dist", DIST)
	body.material_override = m
	vp.add_child(body)
	cam.current = true
	visible = false


## 最初の1回だけ、立体の描き方の準備で画面が止まる（ブラウザで 0.8 秒ほど）。演出の途中で止まらないよう、画面が出る前に小さく1つ描いておく。
static var _warm := false
static func warm(on: Node) -> void:
	if _warm or DisplayServer.get_name() == "headless":
		return
	_warm = true
	var c = load("res://src/tag/charm3d.gd").new()
	c.setup("m_plain", 32, Viewport.MSAA_2X if on.table.ph != null else Viewport.MSAA_4X)
	c.px = 2.0
	c.fade = 0.01
	on.add_child(c)
	c.lay()
	on.get_tree().create_timer(0.5).timeout.connect(c.queue_free)


## 変えた値を絵に出す（毎コマ呼ぶ）。
func lay(on: bool = true) -> void:
	visible = on and fade > 0.003 and px > 1.0
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	if not visible:
		return
	body.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
	body.material_override.set_shader_parameter("flash", flash)
	body.material_override.set_shader_parameter("glow", 1.05 + 0.18 * sin(Time.get_ticks_msec() * 0.0026))
	queue_redraw()


func _draw() -> void:
	if vp == null:
		return
	var w := px * EXT
	var r := Rect2(-w * 0.5, -w * 0.5, w, w)
	for i in 3:      # 影（輪郭をずらして重ね、ふちをやわらげる）
		if shade > 0.0:
			draw_texture_rect(vp.get_texture(), Rect2(r.position + Vector2(5 + i * 3, 8 + i * 4) * px / 300.0, r.size), false, Color(0, 0, 0, shade * fade * 0.30))
	draw_texture_rect(vp.get_texture(), r, false, Color(fade, fade, fade, fade))


## 受け皿の口を、手前へ向けた姿（丸い札の枠）。a＝見る人の左右・上下へ少し傾ける
static func facing(a: Vector2 = Vector2.ZERO) -> Basis:
	return Basis(Vector3.UP, a.x) * Basis(Vector3.RIGHT, PI * 0.5 + a.y)
