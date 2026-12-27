extends Node
## regalion-ink の src/splat_view.gd の写し（描く所は同じ）。違い：node の描画係とつながず、tools/splat_record.js が記録した
## 粒の動き（art/splat/<id>.splat）を読んで再生する。カメラの回り込み（set_orbit）は毎フレーム変えられる。
## Ink Studio の場面を GPU で描く窓ひとつ。
## node の描画係（tools/splat_sidecar.js）は場面を動かして「粒」だけ送ってくる。こちらはそれを札ごとの解像度で描き、
## 仕上げ（陰・輪郭・網点・色数）をかけて、札に貼る絵（texture()）にする。カメラの回り込みはこちらで毎フレーム変えられる。

const Feed = preload("live_feed.gd")
const Rig = preload("rig.gd")

signal ready_scene(id: String)
signal failed(message: String)
signal act_over

const W := 150
const H := 210
const ROW := 256
const MAX_VOLUMES := 16
static var albedo_lut: ImageTexture

var vp_col: SubViewport
var vp_dep: SubViewport
var vp_post: SubViewport
var vp_clean: SubViewport
var post_rect: ColorRect
var clean_rect: ColorRect
var mm_static: MultiMesh
var mm_dyn: MultiMesh
var mm_blend: MultiMesh
var blend: ShaderMaterial
var mats_static: Array[ShaderMaterial] = []
var mats_dyn: Array[ShaderMaterial] = []
var glass_meshes: Array[MultiMeshInstance3D] = []
var fx_meshes: Array[MultiMeshInstance3D] = []
var post: ShaderMaterial
var clean: ShaderMaterial
var clean_enabled := false
var env_col: Environment
var tex_static: ImageTexture
var tex_dyn: ImageTexture
var tex_order: ImageTexture
var pal_tex: ImageTexture
var pal_out: ImageTexture

var id := ""
var info := {}
var pending_atmosphere: Variant = null
var has_static := false
var live := false          # いまの場面の粒が届いて、絵になっている
var cam_yaw := 0.0
var cam_pitch := 0.0
var sent_orbit := Vector2.ZERO
var fixed_frame := false
var frame_serial := 0
var count := 0
var dyn_count := 0
var tick_ms := 0.0
var scene_time := 0.0
var ticks: Array[float] = []
var bytes_in := 0
var debug := 0
var rate := 15
var holder = null          # この絵を使っている札の窓（ink_art.gd）
var claimed_ms := 0        # 使い始めた時刻（足りないときは、古い方をゆずる）
var feed: Node = null      # その場で動かす係（live_feed.gd）
var moving := false        # 係の粒が届いて、絵が動いている
var cam_pan := Vector2.ZERO


func _ready() -> void:
	if albedo_lut == null:
		albedo_lut = _make_albedo_lut()
	mm_static = _multimesh()
	mm_dyn = _multimesh()
	mm_blend = _multimesh()
	vp_clean = SubViewport.new()
	vp_clean.size = Vector2i(W, H)
	vp_clean.disable_3d = true
	vp_clean.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp_clean)
	vp_post = SubViewport.new()
	vp_post.size = Vector2i(W, H)
	vp_post.disable_3d = true
	vp_clean.add_child(vp_post)
	vp_col = _world([0, 1])
	vp_dep = _world([2, 3])
	env_col = vp_col.world_3d.environment
	_fx_nodes(vp_col, false)
	vp_dep.world_3d.environment.background_color = Color(1, 0, 0)
	post_rect = ColorRect.new()
	post_rect.size = Vector2(W, H)
	post = ShaderMaterial.new()
	post.shader = load("res://shaders/splat_post.gdshader")
	post.set_shader_parameter("col_tex", vp_col.get_texture())
	post.set_shader_parameter("dep_tex", vp_dep.get_texture())
	post_rect.material = post
	vp_post.add_child(post_rect)
	clean_rect = ColorRect.new()
	clean_rect.size = Vector2(W, H)
	clean = ShaderMaterial.new()
	clean.shader = load("res://shaders/splat_clean.gdshader")
	clean.set_shader_parameter("color_tex", vp_post.get_texture())
	clean.set_shader_parameter("depth_tex", vp_dep.get_texture())
	clean_rect.material = clean
	vp_clean.add_child(clean_rect)
	_pause(true)


func texture() -> Texture2D:
	return vp_clean.get_texture() if clean_enabled else vp_post.get_texture()


## Compatibility の3Dシェーダーは unshaded でも ALBEDO に近似の sRGB 往復変換をかける。
## その逆を色テクスチャの手前で引き、暗い色のずれが網点に化けるのを防ぐ。
static func _make_albedo_lut() -> ImageTexture:
	var values := PackedFloat32Array()
	values.resize(256)
	for i in values.size():
		var srgb := float(i) / 255.0
		var linear := pow((srgb + 0.055) / 1.055, 2.4)
		var lo := 0.0
		var hi := 1.0
		for step in 16:
			var x := (lo + hi) * 0.5
			if x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878) < linear:
				lo = x
			else:
				hi = x
		values[i] = (lo + hi) * 0.5
	var img := Image.create_from_data(256, 1, false, Image.FORMAT_RF, values.to_byte_array())
	if OS.has_feature("web"):
		img.convert(Image.FORMAT_RH)      # WebGL2 は 32 ビット浮動小数の絵を、なめらかに引けない端末がある（真っ黒になる）。半精度なら必ず引ける
	return ImageTexture.create_from_image(img)


func _multimesh() -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	mm.mesh = q
	mm.instance_count = ROW
	mm.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))
	return mm


## 粒を描く小さな画面。passes＝そこで使う描き方（0 不透明の色・1 半透明の色・2 奥行き・3 ガラス）
func _world(passes: Array) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(W, H)
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	vp.world_3d.environment = env
	vp_post.add_child(vp)
	var cam := Camera3D.new()
	cam.far = 4000.0
	vp.add_child(cam)
	for k in 2:
		for p in passes:
			# 半透明は静止粒と動く粒を混ぜたひとつの描画順を使う。
			if p == 1 and k == 1:
				continue
			var m := ShaderMaterial.new()
			match p:
				1: m.shader = preload("res://shaders/splat_blend.gdshader")
				3: m.shader = preload("res://shaders/splat_glass.gdshader")
				_: m.shader = preload("res://shaders/splat_opaque.gdshader")
			m.set_shader_parameter("pass_mode", p)
			if p == 0 or p == 1:
				m.set_shader_parameter("albedo_lut", albedo_lut)
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm_static if k == 0 else mm_dyn
			if p == 1:
				blend = m
				mi.multimesh = mm_blend
			mi.material_override = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			vp.add_child(mi)
			if p == 3:
				mi.visible = false
				glass_meshes.append(mi)
			(mats_static if k == 0 else mats_dyn).append(m)
	return vp


## 塗りの絵の粒（炎・水・羽…）を描く口：筆の跡・その縁・ぼけた光の3つ。粒のある札のときだけ見せる。
func _fx_nodes(vp: SubViewport, out: bool) -> void:
	for n in 3:
		var sh: String = ["splat_fx", "splat_fx_edge", "splat_fx_soft"][n]
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % sh)
		m.set_shader_parameter("albedo_lut", albedo_lut)
		m.set_shader_parameter("pass_mode", 1 if sh == "splat_fx_soft" else 0)      # ぼけた粒は半透明の口で
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = fx_meshes[n].multimesh if out else _multimesh()
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		vp.add_child(mi)
		mats_static.append(m)
		fx_meshes.append(mi)


# ───────── 枠の手前へ飛び出す（演技の間だけ）─────────
# 窓の面より手前へ来た部品と粒だけを、窓より広い絵に描く。札はそれを、枠と字の上に、影をつけて重ねる（ink_art.gd の front・paper.gd）。
const OUT_X := 0.8             # 窓の絵の外へ広げるぶん：左右（窓の絵の幅に対して）・上・下（窓の絵の幅に対して）
const OUT_UP := 0.5
const OUT_DOWN := 0.6
static var out_scale := 1.0    # 絵の細かさ（1＝窓の絵と同じ）
var vp_out: SubViewport
var mats_out: Array[ShaderMaterial] = []
var out_on := false
var out_want := false          # 札が、枠の手前へ出してよいと言っているか
var out_pivot := 0.2           # 窓の面の深さ（0＝主役の芯 〜 1＝カメラ）。札の絵の meta.pivot
var out_plan := [0.0, 0.0, 0.0, 0.0, 0.0]      # 押し出し：[始まり, いちばん前, 戻り始め, 戻り終わり（秒）, 強さ（窓の幅に対して）]


func _out_make() -> void:
	vp_out = SubViewport.new()
	vp_out.own_world_3d = true
	vp_out.world_3d = World3D.new()
	vp_out.transparent_bg = true
	vp_out.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	vp_out.world_3d.environment = env
	add_child(vp_out)
	var cam := Camera3D.new()
	cam.far = 4000.0
	vp_out.add_child(cam)
	var first := mats_static.size()
	for k in 2:
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/splat_opaque.gdshader") if k == 0 else preload("res://shaders/splat_blend.gdshader")
		m.set_shader_parameter("pass_mode", k)
		m.set_shader_parameter("albedo_lut", albedo_lut)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm_static if k == 0 else mm_blend
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vp_out.add_child(mi)
		mats_static.append(m)
	_fx_nodes(vp_out, true)
	for i in range(first, mats_static.size()):
		mats_out.append(mats_static[i])
	# いま出している場面の値を、そのまま写す
	for i in mats_out.size():
		var from: ShaderMaterial = [mats_static[0], blend, fx_meshes[0].material_override, fx_meshes[1].material_override, fx_meshes[2].material_override][i]
		for u in from.shader.get_shader_uniform_list():
			if not String(u.name) in ["albedo_lut", "pass_mode"]:
				mats_out[i].set_shader_parameter(u.name, from.get_shader_parameter(u.name))
	for i in 3:
		fx_meshes[3 + i].visible = fx_meshes[i].visible


## 枠の手前へ出す層を使うか。使うのは演技の間だけ。
func _out_step() -> void:
	var on: bool = out_want and act_t >= 0.0 and rig != null and bool(info.get("paint", false))
	if on != out_on:
		out_on = on
		if on and vp_out == null:
			_out_make()
		if on:
			mats_out[1].set_shader_parameter("order_tex", _seq)
			mats_out[1].set_shader_parameter("static_count", count)
		_set_all("front_on", 2 if on else 0)
		_set_all("push", 0.0)
		for m in mats_out:
			m.set_shader_parameter("front_on", 1)
	if not on:
		return
	var res := Vector2(float(info.size[0]), float(info.size[1]))
	var o := out_rect()
	vp_out.size = Vector2i((o.size * out_scale).round())
	var len: float = rig.act_len
	# 窓の面は、演技の入りと終わりだけ手前へ逃がす（何も出ていないところから始まり、何も残さず終わる）
	var k := smoothstep(0.02, 0.22, act_t) * (1.0 - smoothstep(len - 0.32, len - 0.06, act_t))
	var w: float = float(rig.note.w)
	var dist := float(info.cam.dist)
	_set_all("plane_t", Vector3(info.cam.target[0], info.cam.target[1], info.cam.target[2]))
	_set_all("rest_dist", dist)
	_set_all("plane_d", dist * out_pivot + w * (0.03 + 0.9 * (1.0 - k)))
	_set_all("push", w * out_push(act_t))
	for m in mats_out:
		m.set_shader_parameter("out_res", o.size)
		m.set_shader_parameter("out_off", Vector2(-o.position.x, o.end.y - res.y))


## 押し出す長さ（窓の幅に対して）。ためて、飛び出し、少し前へ流れてから戻る。
func out_push(t: float) -> float:
	var p: Array = out_plan
	var a := float(p[4])
	if a <= 0.0 or t <= float(p[0]) or t >= float(p[3]):
		return 0.0
	if t < float(p[1]):
		var x := (t - float(p[0])) / maxf(float(p[1]) - float(p[0]), 0.01)
		return a * (x * x * (2.2 * x - 1.2))      # 一度わずかに引いてから、加速して出る
	if t < float(p[2]):
		return a * (1.0 + 0.1 * sin((t - float(p[1])) / maxf(float(p[2]) - float(p[1]), 0.01) * PI))
	return a * (1.0 - smoothstep(float(p[2]), float(p[3]), t))


## 枠の上の層が覆う所（窓の絵の px。左上が 0,0）。
func out_rect() -> Rect2:
	var w := float(info.size[0])
	var h := float(info.size[1])
	return Rect2(-w * OUT_X, -w * OUT_UP, w * (1.0 + OUT_X * 2.0), h + w * (OUT_UP + OUT_DOWN))


func _pause(p: bool) -> void:
	if vp_col == null:
		return     # まだ木に入っていない（_ready の前）
	for vp in [vp_col, vp_dep, vp_post]:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED if p else SubViewport.UPDATE_ONCE
	if vp_out != null:
		vp_out.render_target_update_mode = SubViewport.UPDATE_ONCE if not p and out_on else SubViewport.UPDATE_DISABLED
	vp_clean.render_target_update_mode = SubViewport.UPDATE_ONCE if not p and clean_enabled else SubViewport.UPDATE_DISABLED


func _set_all(key: String, v) -> void:
	for m in mats_static:
		m.set_shader_parameter(key, v)
	for m in mats_dyn:
		m.set_shader_parameter(key, v)


# ───────── 記録の再生 ─────────
const DIR := "res://art/splat/"

var _frames: Array = []        # コマごとの [中身, 大気の変化（無ければ null）]
var _fi := -1
var _task := -1
var _loading := ""
var _loaded: Dictionary = {}   # 読み終えた記録（裏の糸 → 表）
var clock := 0.0               # 場面の時刻（秒）。set_time で外から合わせられる
var period := 8.0
var rec_fps := 10.0


## 止まった1コマの記録（tools/splat_still.js。1枚 約 0.4〜1.5MB）。Web はここだけを使う。デスクトップでも、絵を動かさないときはこちら（読むのが速い）。
const STILL := "res://art/still/"
const MOVE := "res://art/move/"            # 塗りの絵の動き（骨・ループ・演技・粒。1枚 約0.3MB）。無い札は、これまでどおり
const STILL_KEEP := 12         # 読み終えた記録を持っておく枚数（手札の分は、つかむ前に読んでおく。塗りの札で1枚 約7MB）

static var _still_ids: Dictionary = {}      # Web：サーバーにある記録の一覧（stills/index.json）。読めるまでは空
static var _still_done: Dictionary = {}     # id → {"note", "raw"}
static var _still_order: Array = []
static var _still_jobs: Dictionary = {}     # デスクトップ：裏で読んでいる記録（id → WorkerThreadPool の仕事の番号）
static var _still_box: Dictionary = {}      # 裏の糸が読み終えた物（id → {"note", "raw", "mot"}）。_still_mx で守る
static var _still_mx := Mutex.new()
var _wait := ""           # デスクトップ：この口が、読み終わりを待っている札
static var _seq: ImageTexture               # 描画順の表（0,1,2,…。止まった記録は、はじめから奥から順に並んでいる）


static func has_still(scene_id: String) -> bool:
	if scene_id == "":
		return false
	return _still_ids.has(scene_id) if OS.has_feature("web") else FileAccess.file_exists(STILL + scene_id + ".still")


static var _move_ids: Dictionary = {}       # 動きの記録がある札（Web：moves/index.json。デスクトップ：ファイルがあるかを、1度だけ見る）


static func has_move(scene_id: String) -> bool:
	if not _move_ids.has(scene_id) and not OS.has_feature("web"):
		_move_ids[scene_id] = scene_id != "" and FileAccess.file_exists(MOVE + scene_id + ".move")
	return bool(_move_ids.get(scene_id, false))


static func set_move_ids(ids: Array) -> void:
	for i in ids:
		_move_ids[String(i)] = true
	JavaScriptBridge.eval("window.r2v2Moves = new Set(%s)" % JSON.stringify(ids), true)


static func has_scene(scene_id: String) -> bool:
	return scene_id != "" and (has_still(scene_id) or FileAccess.file_exists(DIR + scene_id + ".splat"))


## 場面を出す。記録は裏の糸で読み、読み終えたコマから live になる。moving＝絵を動かしているか（動く記録があれば、それを使う）。
func show_scene(scene_id: String, moving: bool = false) -> void:
	if scene_id == id and (live or _loading == scene_id or _web != null or _wait == scene_id):
		return
	stop_scene()
	id = scene_id
	if not has_scene(scene_id):
		return
	var whole := FileAccess.file_exists(DIR + scene_id + ".splat")
	if has_still(scene_id) and not (moving and whole):
		_begin_still(scene_id)
		return
	_loading = scene_id
	# 高速に札を移ったときは進行中の読み込みを追い越さず、最後の札だけを次に読む。
	if _task<0:
		_task = WorkerThreadPool.add_task(_read.bind(scene_id))


# ───────── 止まった1コマ ─────────
## ブラウザの側で受け取って展開する。window.r2v2Still(id, now) → {state: 0 途中／1 できた／2 だめ, note, raw}。
## now＝触れた札・つかんだ札（待たずに取りに行く）。それ以外（手札の先読み。warm）は列に並べて1枚ずつ。
## 前は手札の分を全部同時に頼んでいた。遅い回線（10Mbps）では4枚とも最後まで届かず、最初の1枚が覗けるまで約11秒かかった（12-24 に tools/web_net.sh で測った）。
const STILL_JS := """window.r2v2Still = (function () {
	const have = new Map(), KEEP = 14, base = new URL('stills/', location.href).href;
	let line = [], busy = false;
	const move = async function (o) {      // 塗りの絵の動き（骨・ループ・演技）。記録のあとに取りに行く
		if (o.mon || !window.r2v2Moves || !window.r2v2Moves.has(o.id)) return;
		o.mon = true;
		const stop = new AbortController(), timer = setTimeout(function () { stop.abort(); }, 60000), td = new TextDecoder();
		try {
			const r = await fetch(new URL('moves/' + o.id + '.move', location.href).href, { signal: stop.signal });
			if (r.status !== 200) throw new Error('http=' + r.status);
			const b = await r.arrayBuffer(), v = new DataView(b), n = v.getUint32(6, true);
			if (td.decode(new Uint8Array(b, 0, 6)) !== 'RMOV1\\n') throw new Error('format');
			o.move = await new Response(new Blob([new Uint8Array(b, 18 + n, v.getUint32(10 + n, true))]).stream().pipeThrough(new DecompressionStream('deflate'))).arrayBuffer();
			o.mnote = td.decode(new Uint8Array(b, 10, n)); o.mstate = 1;
		} catch (e) { o.mstate = 2; }
		clearTimeout(timer);
	};
	const get = function (o) {
		const stop = new AbortController(), timer = setTimeout(function () { stop.abort(); }, 120000);
		o.on = true;
		return (async function () {
			const r = await fetch(base + o.id + '.still', { signal: stop.signal });
			if (r.status !== 200) throw new Error('http=' + r.status);
			const b = await r.arrayBuffer(), v = new DataView(b), td = new TextDecoder();
			if (td.decode(new Uint8Array(b, 0, 6)) !== 'RSTL1\\n') throw new Error('format');
			const n = v.getUint32(6, true), at = 10 + n, z = v.getUint32(at, true), len = v.getUint32(at + 4, true);
			const open = async function (from, size) { return await new Response(new Blob([new Uint8Array(b, from, size)]).stream().pipeThrough(new DecompressionStream('deflate'))).arrayBuffer(); };
			const raw = await open(at + 8, z), end = at + 8 + z;
			if (raw.byteLength !== len) throw new Error('length');
			if (b.byteLength > end + 8) { const m = await open(end + 8, v.getUint32(end, true)); if (m.byteLength !== v.getUint32(end + 4, true)) throw new Error('length'); o.mot = m; }
			o.note = td.decode(new Uint8Array(b, 10, n)); o.raw = raw; o.state = 1;
			await move(o);
		})().catch(function (e) { o.note = String((e && e.message) || e).slice(0, 80); o.state = 2; }).finally(function () { clearTimeout(timer); });
	};
	const next = function () {
		while (!busy && line.length) {
			const o = line.shift();
			if (o.on || have.get(o.id) !== o) continue;
			busy = true;
			get(o).finally(function () { busy = false; next(); });
		}
	};
	return function (id, now) {
		let o = have.get(id);
		if (!o || o.state === 2) o = { id: id, on: false, state: 0, note: '', raw: null, mot: null, mon: false, move: null, mnote: '', mstate: 0 };
		have.delete(id);
		have.set(id, o);
		while (have.size > KEEP) have.delete(have.keys().next().value);
		if (o.state === 1) move(o);
		else if (!o.on && now) get(o);
		else if (!o.on && !line.includes(o)) { line.push(o); next(); }
		return o;
	};
})();"""
static var _js_on := false
var _web = null            # 受け取っている途中の記録（ブラウザの側の物）
var _web_mv = null         # 記録は出したが、動きがまだ届いていない物


static func _grab(scene_id: String, now: bool = false):
	if not _js_on:
		JavaScriptBridge.eval(STILL_JS, true)
		_js_on = true
	return JavaScriptBridge.get_interface("window").r2v2Still(scene_id, now)


## Web：手札に来た札の記録を、触れる前に取りに行く。
## デスクトップ：裏の糸で読んで展開しておく（塗りの札は1枚 約40〜60ms。表で読むと、つかんだ瞬間に引っかかる）。
static func warm(scene_id: String) -> void:
	if _still_done.has(scene_id):
		_still_order.erase(scene_id)
		_still_order.append(scene_id)
		return
	if not has_still(scene_id):
		return
	if OS.has_feature("web"):
		_grab(scene_id)
	elif not _still_jobs.has(scene_id):
		_still_jobs[scene_id] = WorkerThreadPool.add_task(_read_still.bind(scene_id))


## 裏の糸：止まった1コマの記録を読んで展開する。
static func _read_still(scene_id: String) -> void:
	var out := {}
	var b := FileAccess.get_file_as_bytes(STILL + scene_id + ".still")
	if b.size() >= 18 and b.slice(0, 6).get_string_from_ascii() == "RSTL1\n":
		var n := b.decode_u32(6)
		var at := 10 + n
		var end := at + 8 + b.decode_u32(at)
		out = {"note": b.slice(10, at).get_string_from_utf8(), "raw": b.slice(at + 8, end).decompress(b.decode_u32(at + 4), FileAccess.COMPRESSION_DEFLATE), "mot": PackedByteArray()}
		if b.size() > end + 8:      # 塗りの絵の、粒ごとの動きの表
			out.mot = b.slice(end + 8, end + 8 + b.decode_u32(end)).decompress(b.decode_u32(end + 4), FileAccess.COMPRESSION_DEFLATE)
		if FileAccess.file_exists(MOVE + scene_id + ".move"):
			out.rig = Rig.parse(FileAccess.get_file_as_bytes(MOVE + scene_id + ".move"))
	_still_mx.lock()
	_still_box[scene_id] = out
	_still_mx.unlock()


## 裏で読み終えた記録を受け取る。
static func _collect() -> void:
	for k in _still_jobs.keys():
		if not WorkerThreadPool.is_task_completed(int(_still_jobs[k])):
			continue
		WorkerThreadPool.wait_for_task_completion(int(_still_jobs[k]))
		_still_jobs.erase(k)
		_still_mx.lock()
		var got: Dictionary = _still_box.get(k, {})
		_still_box.erase(k)
		_still_mx.unlock()
		if not got.is_empty():
			var kept := _store_still(k, String(got.note), got.raw, got.mot)
			if not kept.is_empty() and got.get("rig") != null:
				kept.rig = got.rig


## 読み終えた記録を持っておく（古い順に手放す）。読めない記録なら {}。
static func _store_still(scene_id: String, note: String, raw: PackedByteArray, mot: PackedByteArray) -> Dictionary:
	var m: Variant = JSON.parse_string(note)
	if not m is Dictionary or raw.is_empty() or raw.size() % (ROW * 32) != 0:
		return {}
	var got := {"note": m, "raw": raw, "mot": mot}
	_still_done[scene_id] = got
	_still_order.erase(scene_id)
	_still_order.append(scene_id)
	while _still_order.size() > STILL_KEEP:
		_still_done.erase(_still_order.pop_front())
	return got


static func set_still_ids(ids: Array) -> void:
	for i in ids:
		_still_ids[String(i)] = true


func _begin_still(scene_id: String) -> void:
	if not _still_done.has(scene_id):
		_collect()
	if _still_done.has(scene_id):
		warm(scene_id)      # 使ったばかりの記録は、手放す順のいちばん後ろへ
		_open_still(_still_done[scene_id])
		if OS.has_feature("web") and rig == null and has_move(scene_id):
			_web_mv = _grab(scene_id, true)
	elif OS.has_feature("web"):
		_web = _grab(scene_id, true)
	else:
		_wait = scene_id
		warm(scene_id)      # 読み終えたコマで出す（_process）。それまでは、焼いた絵のまま傾く


func _got_still(scene_id: String, note: String, raw: PackedByteArray, mot: PackedByteArray = PackedByteArray()) -> void:
	var got := _store_still(scene_id, note, raw, mot)
	if got.is_empty():
		failed.emit("記録を読めません: " + scene_id)
		return
	_open_still(got)


## Web：動きの記録が届いたら、いま出している絵に付ける。
func _take_move() -> void:
	var w = _web_mv
	if String(w.id) != id or not live or int(w.mstate) == 2:
		_web_mv = null
	elif int(w.mstate) == 1:
		_web_mv = null
		var r = Rig.build(String(w.mnote), JavaScriptBridge.js_buffer_to_packed_byte_array(w.move))
		if r != null:
			if _still_done.has(id):
				_still_done[id].rig = r
			_set_rig(r)


## デスクトップ：頼んだ記録が読み終わったら出す。
func _take_still() -> void:
	_collect()
	var w := _wait
	if _still_done.has(w):
		_wait = ""
		_open_still(_still_done[w])
	elif not _still_jobs.has(w):
		_wait = ""
		failed.emit("記録を読めません: " + w)


## ★の主役を窓の上へ出すとき：上の帯は札の枠の外へ出るので、背景を透かす。出さないときは、帯の中も背景ごと描く。
func set_pop(on: bool) -> void:
	if on != pop_ok:
		pop_ok = on
		if live:
			_pop_put()


func _pop_put() -> void:
	var pop := float(info.get("pop", 0.0)) if pop_ok else 0.0
	_set_all("pop_v", pop)
	post.set_shader_parameter("pop_v", pop)
	vp_col.transparent_bg = pop > 0.0
	vp_post.transparent_bg = pop > 0.0


func _open_still(got: Dictionary) -> void:
	_on_note(got.note)
	_pop_put()
	_on_static(got.raw)
	_set_motion(got.get("mot", PackedByteArray()))
	_set_rig(got.get("rig"))
	if _seq == null:
		var f := PackedFloat32Array()
		f.resize(ROW * 1024)
		for i in f.size():
			f[i] = float(i)
		_seq = ImageTexture.create_from_image(Image.create_from_data(ROW, 1024, false, Image.FORMAT_RF, f.to_byte_array()))
	tex_order = null           # 動く記録に戻ったときは、作り直す
	blend.set_shader_parameter("order_tex", _seq)
	mm_blend.instance_count = tex_static.get_height() * ROW
	mm_blend.visible_instance_count = count
	mm_dyn.visible_instance_count = 0
	if info.get("pal_out") is Array:
		var rgb := PackedByteArray()
		rgb.resize(96 * 3)
		var po: Array = info.pal_out
		for i in mini(po.size(), 96):
			for c in 3:
				rgb[i * 3 + c] = clampi(roundi(float(po[i][c]) * 255.0), 0, 255)
		pal_out.update(Image.create_from_data(96, 1, false, Image.FORMAT_RGB8, rgb))
	if not (info.atmosphere as Array).is_empty() and debug == 0:
		var dist := float(info.cam.dist)
		var eye := dist + (2.0 * float(info.R) + 4.0 if bool(info.ortho) else 0.0)
		post.set_shader_parameter("camera_target", Vector3(info.cam.target[0], info.cam.target[1], info.cam.target[2]))
		post.set_shader_parameter("camera_dist", dist)
		post.set_shader_parameter("eye_depth", eye)
		clean.set_shader_parameter("eye_depth", eye)
	live = true
	frame_serial += 1
	_pause(false)


## 塗りの絵の動き：粒ごとの動きの値（種類と位相・速さ・幅・もう1つ）を表にして渡し、炎・布・霧をシェーダーの中で動かす。
var _mot_on := false
var _mot_t := 0.0


func _set_motion(mot: PackedByteArray) -> void:
	_mot_on = not mot.is_empty() and mot.size() % (ROW * 8) == 0
	_mot_t = 0.0
	if _mot_on:
		_set_all("mot_tex", ImageTexture.create_from_image(Image.create_from_data(ROW, mot.size() / (ROW * 8), false, Image.FORMAT_RGBAH, mot)))
	_set_all("mot_on", 1.0 if _mot_on else 0.0)
	_set_all("flick", 0.0)
	_set_all("mot_t", 0.0)


# ───────── 骨の動き（ループと、クリックしたときの演技）─────────
var rig = null                 # rig.gd。無い札は null
var pop_ok := false            # ★の主役を窓の上へ出すか（ink_art.gd の pop_on と同じ）
var rig_run := true            # 止めておくと、もとの姿のまま
var idle_t := 0.0
var act_t := -1.0              # 演技の秒（演じていなければ負）
var _rig_age := 0.0


func _set_rig(r) -> void:
	rig = r
	idle_t = 0.0
	act_t = -1.0
	_rig_age = 0.0
	_set_all("skin_rows", int(rig.note.rows) if rig != null else 0)
	post.set_shader_parameter("expo", 1.0)
	for i in fx_meshes.size():
		fx_meshes[i].visible = rig != null and (rig.soft if i % 3 == 2 else rig.solid) > 0
	if rig == null:
		return
	_set_all("skin_tex", ImageTexture.create_from_image(rig.skin))
	_set_all("rig_w", float(rig.note.w))
	_set_all("lit_on", int(rig.note.get("lit", 0)))
	_sway_on()
	var fx := ImageTexture.create_from_image(rig.fx)
	var ramp := ImageTexture.create_from_image(rig.ramp)
	for i in fx_meshes.size():
		var m: ShaderMaterial = fx_meshes[i].material_override
		m.set_shader_parameter("fx_tex", fx)
		m.set_shader_parameter("ramp_tex", ramp)
		m.set_shader_parameter("fx_rows", int(rig.note.fx.rows))
		m.set_shader_parameter("fx_ramps", int(rig.note.ramps))
		m.set_shader_parameter("fx_len", rig.idle_len)
		m.set_shader_parameter("fx_first", rig.solid if i % 3 == 2 else 0)
		if i < 3:
			fx_meshes[i].multimesh.instance_count = maxi(1, rig.soft if i == 2 else rig.solid)
	_rig_pose()


## そよぎ（草・水面・葉・布の波）の、変わらない値。
func _sway_on() -> void:
	var k := PackedVector4Array()
	var c := PackedVector4Array()
	for w in rig.sway:
		k.append(Vector4(w.k[0], w.k[1], w.k[2], w.j))
		c.append(Vector4(w.c[0], w.c[1], w.c[2], 0.0))
	k.resize(4)
	c.resize(4)
	_set_all("sway_n", rig.sway.size())
	_set_all("sway_k", k)
	_set_all("sway_c", c)


## いまの時刻の姿を、GPU へ渡す。
func _rig_pose() -> void:
	var q: PackedVector4Array = rig.pose(idle_t, act_t, smoothstep(0.0, 0.7, _rig_age))
	var n: int = rig.bones * 3
	var g := q.slice(n)
	q.resize(96)
	_set_all("bones", q)
	_set_all("glob", g)
	if not rig.sway.is_empty():
		var d := PackedVector4Array()
		var ph: Array = rig.sway_phase(idle_t, g)
		for i in ph.size():
			d.append(Vector4(rig.sway[i].d[0], rig.sway[i].d[1], rig.sway[i].d[2], ph[i]))
		d.resize(4)
		_set_all("sway_d", d)
	for mi in fx_meshes:
		mi.material_override.set_shader_parameter("fx_t", act_t)
		mi.material_override.set_shader_parameter("fx_loop", idle_t)
	post.set_shader_parameter("expo", g[1].x)
	# カメラのゆれと寄り（演技の間だけ）
	var ya: float = float(info.cam.yaw) + cam_yaw
	var pi: float = float(info.cam.pitch) + cam_pitch
	var z := Vector3(cos(pi) * sin(ya), sin(pi), cos(pi) * cos(ya))
	var x := Vector3(z.z, 0.0, -z.x).normalized()
	_set_all("target", Vector3(info.cam.target[0], info.cam.target[1], info.cam.target[2]) + x * g[0].x + z.cross(x) * g[0].y + z * g[0].z)
	_set_all("cam_dist", float(info.cam.dist) / maxf(g[0].w, 0.1))


func has_act() -> bool:
	return live and rig != null and rig.act_len > 0.0


## クリックしたときの演技。長さ（秒）を返す。演じている途中なら 0（つづけて演じる）。
func act() -> float:
	if not has_act() or (act_t >= 0.0 and act_t < rig.act_len * 0.8):
		return 0.0
	act_t = 0.0
	return rig.act_len


func _rig_step(dt: float) -> void:
	if not rig_run and act_t < 0.0:
		return
	idle_t = fposmod(idle_t + dt, rig.idle_len)
	_rig_age += dt
	if act_t >= 0.0:
		act_t += dt
		if act_t >= rig.act_len:
			act_t = -1.0
			act_over.emit()
	_out_step()
	_rig_pose()
	_pause(false)


func set_flick(v: float) -> void:
	if live and bool(info.get("paint", false)):
		_set_all("flick", v)
		_pause(false)


func _exit_tree() -> void:
	if _task>=0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task=-1
	for k in _still_jobs:
		WorkerThreadPool.wait_for_task_completion(int(_still_jobs[k]))
	_still_jobs.clear()


## 裏の糸：記録を読んで、知らせごとに展開しておく（表では絵に入れるだけ）。
func _read(scene_id: String) -> void:
	var t0 := Time.get_ticks_msec()
	var bytes := FileAccess.get_file_as_bytes(DIR + scene_id + ".splat")
	var out := {"id": scene_id, "ok": false, "note": null, "static": PackedByteArray(), "frames": []}
	if bytes.size() >= 16 and bytes.slice(0, 6).get_string_from_ascii() == "RSPL2\n":
		var pos := 6
		var atmo: Variant = null
		while bytes.size() - pos >= 9:
			var clen := bytes.decode_u32(pos)
			var kind := bytes[pos + 4]
			var rlen := bytes.decode_u32(pos + 5)
			var raw := bytes.slice(pos + 9, pos + 9 + clen).decompress(rlen, FileAccess.COMPRESSION_DEFLATE)
			pos += 9 + clen
			if raw.size() != rlen:
				break
			if kind == 2:
				out.note = JSON.parse_string(raw.get_string_from_utf8())
			elif kind == 3:
				out["static"] = raw
			elif kind == 5:
				var v = JSON.parse_string(raw.get_string_from_utf8())
				if v is Dictionary:
					atmo = v.volumes
			elif kind == 4:
				(out.frames as Array).append([raw, atmo])
				atmo = null
		out.ok = out.note is Dictionary and not (out.frames as Array).is_empty()
	if OS.has_environment("SPLAT_LOG"):
		print("SPLAT read %s %dms frames=%d" % [scene_id, Time.get_ticks_msec() - t0, (out.frames as Array).size()])
	_loaded = out


## 絵をその場で動かす用意（場面を作っておく）。run＝動かす。止めておくと、最初の姿のまま待つ。
func live_start(run: bool) -> void:
	if id == "" or not has_still(id):
		return
	if feed == null:
		feed = Feed.new()
		add_child(feed)
	if feed.id != id:
		moving = false
		feed.start(id, run)
	else:
		feed.set_run(run)


func poke(u: float = 0.0, v: float = 0.15) -> void:
	if feed != null and moving:
		feed.poke(u, v)


func _live_take() -> void:
	if feed == null or feed.id == "" or feed.id != id:
		return
	var got: Dictionary = feed.take()
	if got.is_empty():
		return
	if got.has("note"):
		var m: Variant = JSON.parse_string(String(got.note))
		if not m is Dictionary:
			return
		_on_note(m)
	if got.has("stat"):
		_on_static(got["stat"])
	if got.has("atmo"):
		var a: Variant = JSON.parse_string(String(got.atmo))
		if a is Array:
			info.atmosphere = a
			_set_atmosphere(a)
	if not moving:
		if OS.has_feature("web") or OS.has_environment("SPLAT_LOG"):
			print("LIVE move %s 粒%d 作る%dms t=%d" % [id, count, int(info.get("buildMs", 0)), Time.get_ticks_msec()])
	moving = true
	_on_tick(got.frame)


func stop_scene() -> void:
	if feed != null:
		feed.stop()
	moving = false
	_mot_on = false
	rig = null
	act_t = -1.0
	id = ""
	_web = null
	_web_mv = null
	_wait = ""
	live = false
	has_static = false
	info = {}
	_frames = []
	_fi = -1
	_loading = ""
	_pause(true)


func set_time(t: float) -> void:
	clock = t


## 場面のカメラからの回り込み（ラジアン）。毎フレーム呼んでよい
func set_orbit(dyaw: float, dpitch: float) -> void:
	if cam_yaw == dyaw and cam_pitch == dpitch:
		return
	cam_yaw = dyaw
	cam_pitch = dpitch
	_sync_orbit()
	if feed != null:
		feed.set_orbit(dyaw, dpitch)
	if live:
		_pause(false)


## 窓を斜めから覗くぶんの絵のずれ（割合。右と上が正）。主役も窓より奥にあるように見せる。
func set_pan(v: Vector2) -> void:
	if cam_pan.is_equal_approx(v):
		return
	cam_pan = v
	_set_all("pan", v)
	post.set_shader_parameter("pan", v)
	if live:
		_pause(false)


func _sync_orbit() -> void:
	if info.is_empty():
		return
	_set_all("yaw", float(info.cam.yaw) + cam_yaw)
	_set_all("pitch", float(info.cam.pitch) + cam_pitch)
	post.set_shader_parameter("camera_yaw", float(info.cam.yaw) + cam_yaw)
	post.set_shader_parameter("camera_pitch", float(info.cam.pitch) + cam_pitch)


func _process(_dt: float) -> void:
	if _mot_on and live:
		_mot_t += _dt
		_set_all("mot_t", _mot_t)
		_pause(false)
	if rig != null and live:
		_rig_step(_dt)
	_live_take()
	if _wait != "":
		_take_still()
	if _web_mv != null:
		_take_move()
	if _web != null and int(_web.state) != 0:
		var w = _web
		_web = null
		if int(w.state) == 1:
			_got_still(id, String(w.note), JavaScriptBridge.js_buffer_to_packed_byte_array(w.raw), JavaScriptBridge.js_buffer_to_packed_byte_array(w.mot) if w.mot != null else PackedByteArray())
			if has_move(id):
				_web_mv = w
				_take_move()
		else:
			print("STILL fail %s %s" % [id, String(w.note)])
			_still_ids.erase(id)      # この札は、焼いた絵のまま
	if _task>=0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task=-1
		var got=_loaded
		_loaded={}
		if _loading=="": return
		if String(got.id)!=_loading:
			_task=WorkerThreadPool.add_task(_read.bind(_loading))
			return
		_loading=""
		_open(got)
	if _frames.is_empty():
		return
	var f := int(floor(fposmod(clock, period) * rec_fps)) % _frames.size()
	if f != _fi:
		_fi = f
		var fr: Array = _frames[f]
		if fr[1] != null:
			info.atmosphere = fr[1]
			_set_atmosphere(fr[1])
		_on_tick(fr[0])


## 展開した記録を入れる：知らせ（ready）と動かない粒。コマは再生しながら入れる。
func _open(got: Dictionary) -> void:
	if not bool(got.ok):
		failed.emit("記録を読めません: " + id)
		return
	var note: Dictionary = got.note
	note.id = id
	period = float(note.get("period", 8.0))
	rec_fps = float(note.get("fps", 10.0))
	_on_note(note)
	_on_static(got["static"])
	_frames = got.frames
	_fi = -1


func _on_note(m: Dictionary) -> void:
	if m.get("type") != "ready":
		failed.emit(str(m.get("message", "描画係のエラー")).split("\n")[0])
		return
	if m.id != id:
		return
	info = m
	count = int(m.count)
	blend.set_shader_parameter("static_count", count)
	var res := Vector2i(int(m.size[0]), int(m.size[1]))
	for vp in [vp_col, vp_dep, vp_post, vp_clean]:
		vp.size = res
	post_rect.size = Vector2(res)
	clean_rect.size = Vector2(res)
	_set_all("res", Vector2(res))
	_set_all("ortho", bool(m.ortho))
	post.set_shader_parameter("res", Vector2(res))
	post.set_shader_parameter("raw", bool(m.raw) or debug > 0)
	post.set_shader_parameter("col_tex", vp_dep.get_texture() if debug == 2 else vp_col.get_texture())
	clean_enabled = bool(m.clean) and debug == 0
	clean.set_shader_parameter("keep", float(m.cleanKeep))
	var volumes: Array = m.atmosphere if debug == 0 else []
	_set_atmosphere(volumes)
	post.set_shader_parameter("ortho", bool(m.ortho))
	var glass := bool(m.glass) and debug == 0
	var glint := bool(m.surface) and not glass and debug == 0
	for mesh in glass_meshes:
		mesh.visible = glass
	post.set_shader_parameter("refract", float(m.refract) if glass else 0.0)
	post.set_shader_parameter("use_glint", glint)
	clean.set_shader_parameter("use_glint", glint)
	_set_all("use_glint", glint)
	var pal: Array = m.pal
	var rgb := PackedByteArray()
	rgb.resize(96 * 3)
	for i in mini(pal.size(), 96):
		for c in 3:
			rgb[i * 3 + c] = roundi(float(pal[i][c]) * 255.0)
	var img := Image.create_from_data(96, 1, false, Image.FORMAT_RGB8, rgb)
	pal_tex = ImageTexture.create_from_image(img)
	pal_out = ImageTexture.create_from_image(img)
	post.set_shader_parameter("pal_tex", pal_tex)
	post.set_shader_parameter("pal_out", pal_out)
	post.set_shader_parameter("np", mini(pal.size(), 96))
	post.set_shader_parameter("dith", float(m.dither))
	var r := float(m.R)
	post.set_shader_parameter("scene_radius", r)
	clean.set_shader_parameter("scene_radius", r)
	var ol = m.get("outline")
	post.set_shader_parameter("edge", float(ol.edge) / (2.0 * r) if ol else 0.0)
	post.set_shader_parameter("line_col", Vector3(ol.c[0], ol.c[1], ol.c[2]) if ol else Vector3.ZERO)
	var ao = m.get("ao")
	post.set_shader_parameter("ao_k", float(ao.k) if ao else 0.0)
	post.set_shader_parameter("ao_r", float(ao.range) / (2.0 * r) if ao else 1.0)
	env_col.background_color = Color(pal[0][0], pal[0][1], pal[0][2])
	_set_all("radius", r)
	_set_all("fog_col", Vector3(m.fog.c[0], m.fog.c[1], m.fog.c[2]))
	_set_all("fog_start", float(m.fog.start))
	_set_all("fog_max", float(m.fog.max))
	_set_all("target", Vector3(m.cam.target[0], m.cam.target[1], m.cam.target[2]))
	_set_all("cam_dist", float(m.cam.dist))
	_sync_orbit()
	ready_scene.emit(id)


func _set_atmosphere(volumes: Array) -> void:
	var n := volumes.size()
	post.set_shader_parameter("volume_count", n)
	post.set_shader_parameter("axial_depth", n > 0)
	clean.set_shader_parameter("axial_depth", n > 0)
	_set_all("axial_depth", n > 0)
	if n == 0:
		return
	var keys := ["volume_shape", "volume_light", "volume_a", "volume_b"]
	for i in keys.size():
		var values := PackedVector4Array()
		values.resize(MAX_VOLUMES)
		for j in n:
			var v: Array = volumes[j][i]
			values[j] = Vector4(v[0], v[1], v[2], v[3])
		post.set_shader_parameter(keys[i], values)


func _data_tex(bytes: PackedByteArray, old: ImageTexture) -> ImageTexture:
	var rows := bytes.size() / (ROW * 4 * 8)
	var img := Image.create_from_data(ROW * 4, rows, false, Image.FORMAT_RGBAH, bytes)
	if old and old.get_height() == rows:
		old.update(img)
		return old
	return ImageTexture.create_from_image(img)


func _on_static(p: PackedByteArray) -> void:
	if info.is_empty():
		return
	var t := _data_tex(p, tex_static)
	if t != tex_static:
		tex_static = t
		mm_static.instance_count = t.get_height() * ROW
		for m in mats_static:
			m.set_shader_parameter("data_tex", t)
	has_static = true


func _on_tick(p: PackedByteArray) -> void:
	if info.is_empty() or not has_static:
		return
	var np := p.decode_u32(28)
	var draw_count := p.decode_u32(32)
	scene_time = p.decode_float(0)
	dyn_count = p.decode_u32(24)
	tick_ms = p.decode_float(20)
	var target := Vector3(p.decode_float(4), p.decode_float(8), p.decode_float(12))
	var dist := p.decode_float(16)
	_set_all("target", target)
	_set_all("cam_dist", dist)
	if not info.atmosphere.is_empty() and debug == 0:
		var eye := dist + (2.0 * float(info.R) + 4.0 if bool(info.ortho) else 0.0)
		post.set_shader_parameter("camera_target", target)
		post.set_shader_parameter("camera_dist", dist)
		post.set_shader_parameter("eye_depth", eye)
		clean.set_shader_parameter("eye_depth", eye)
	if np > 0:
		# 色の表がめぐる場面：出す色だけ差し替える（近い色を探すのは元の表で）
		var rgb := p.slice(36, 36 + mini(np, 96) * 3)
		rgb.resize(96 * 3)
		pal_out.update(Image.create_from_data(96, 1, false, Image.FORMAT_RGB8, rgb))
	var dyn_start := 36 + np * 3
	var order_start := dyn_start + maxi(1, ceili(float(dyn_count) / ROW)) * ROW * 32
	var t := _data_tex(p.slice(dyn_start, order_start), tex_dyn)
	if t != tex_dyn:
		tex_dyn = t
		mm_dyn.instance_count = t.get_height() * ROW
		for m in mats_dyn:
			m.set_shader_parameter("data_tex", t)
		blend.set_shader_parameter("dyn_data_tex", t)
	var order_size := Vector2i(ROW, maxi(1, ceili(float(draw_count) / ROW)))
	var order_img := Image.create_from_data(order_size.x, order_size.y, false, Image.FORMAT_RF, p.slice(order_start))
	if tex_order and tex_order.get_size() == Vector2(order_size):
		tex_order.update(order_img)
	else:
		tex_order = ImageTexture.create_from_image(order_img)
		blend.set_shader_parameter("order_tex", tex_order)
		mm_blend.instance_count = order_size.x * order_size.y
	mm_blend.visible_instance_count = draw_count
	mm_dyn.visible_instance_count = -1
	live = true
	frame_serial += 1
	_pause(false)
	var now := Time.get_ticks_msec() / 1000.0
	ticks.append(now)
	while ticks.size() > 0 and ticks[0] < now - 2.0:
		ticks.pop_front()
