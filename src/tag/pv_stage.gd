extends Node2D
## 札の動画の素材を撮る舞台（撮影用。引数 --pv=…。使う道具は tools/pv/shoot.mjs）。時刻は道具が1コマずつ進める。
##   --pv=hero:<札>[:傾きの型]   札1枚を大きく。左から［手前へ出た部分の色｜その濃さ｜札（上）と札の濃さ（下）］
##   --pv=wall:<札>,<札>…[:演技の秒/札ごとに…[:ゆれ]]   札を 5×2 に並べる（枠の手前には出さない）
const BuildView = preload("res://src/tag/build_view.gd")
const InkArt = preload("res://src/battle/ink_art.gd")
const CW := 560.0          # hero の札の幅
const FRONT := Rect2(-640, -680, 1280, 1400)      # hero：手前の層を撮る範囲（札の座標）
const WW := 344.0          # wall の札の幅
const PAD := 40.0          # 角の飾りが札の外へ出るぶんの余白（hero）
const CELL := Vector2(384, 534)      # wall の1マス

var table
var hero := false
var cards: Array = []
var act_at := 1.0
var act_ats: Array = []     # wall：札ごとの演技の秒
var sway := 1.0            # 覗く向きのゆれ（0＝正面のまま）
var t := -1.0              # 撮り始めてからの秒（負＝まだ）
var _acted: Array = []
var plan: Array = []
var _said := false
var _wait := 0.0
var _vp: SubViewport
var _vf: SubViewport
var _front: Sprite2D


func setup(tb, spec: String) -> void:
	table = tb
	z_index = 1000
	var p := spec.split(":")
	hero = p[0] == "hero"
	var ids := p[1].split(",")
	if p.size() > 2:
		act_ats = Array(p[2].split("/")).map(func(x): return float(x))
		act_at = act_ats[0]
	if p.size() > 3:
		sway = float(p[3])
	if p.size() > 4:      # 押し出しを試す：始まり/いちばん前/戻り始め/戻り終わり/強さ
		plan = Array(p[4].split("/")).map(func(x): return float(x))
	InkArt.views_max = ids.size()
	InkArt.front_ok = hero
	if hero:
		_vp = _view(Vector2i(int(CW + PAD * 2.0), int(CW * 1.4 + PAD * 2.0)), Transform2D(0.0, Vector2(CW, CW * 1.4) * 0.5 + Vector2(PAD, PAD)))
		_vf = _view(Vector2i(FRONT.size), Transform2D(0.0, -FRONT.position))
		_front = Sprite2D.new()
		_front.centered = false
		_front.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = "shader_type canvas_item; render_mode blend_disabled; void fragment() { COLOR = texture(TEXTURE, UV); }"
		_front.material = m
		_vf.add_child(_front)
		_show(_vf, Vector2.ZERO, false)
		_show(_vf, Vector2(FRONT.size.x, 0), true)
		_show(_vp, Vector2(FRONT.size.x * 2.0, 0), false)
		_show(_vp, Vector2(FRONT.size.x * 2.0, CW * 1.4 + PAD * 2.0), true)
	for i in ids.size():
		var a = BuildView.BCard.new()
		(_vp if hero else self).add_child(a)
		a.setup(table, ids[i], "hand", CW if hero else WW)
		a.t_paper = true
		a.apply_look()
		a.set_open(true)
		a.set_art_play(true)
		if not hero:
			a.position = (Vector2(i % 5, i / 5) + Vector2(0.5, 0.5)) * CELL
		a.set_art_sides(true)
		cards.append(a)


func _view(size: Vector2i, tr: Transform2D) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	vp.canvas_transform = tr
	return vp


func _show(vp: SubViewport, at: Vector2, alpha: bool) -> void:
	var s := Sprite2D.new()
	s.centered = false
	s.position = at
	s.texture = vp.get_texture()
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type canvas_item; render_mode blend_disabled; void fragment() { vec4 c = texture(TEXTURE, UV); COLOR = vec4(%s, 1.0); }" % ("vec3(c.a)" if alpha else "c.rgb")
	s.material = m
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(s)


func _process(delta: float) -> void:
	if t < 0.0:
		var ok := true
		_wait += delta
		if _wait > 0.5 and not _said:      # Web：絵と記録の一覧が届くまで、くり返し頼む
			_wait = 0.0
			for a in cards:
				a.redraw()
		for a in cards:
			var v = a.art._lv
			if v == null or not v.live or v.id != a.art.ink or not v.has_act() or a.art._live_k < 1.0:
				ok = false
			elif v != null:
				v.idle_t = 0.0
		if ok and not _said:
			_said = true
			print("PV READY")
		if ok and OS.has_feature("web") and bool(JavaScriptBridge.eval("!!window.pvGo", true)):
			t = 0.0
			for a in cards:
				a.art._lv.idle_t = 0.0
				a.art._lv._rig_age = 5.0
			print("PV GO len=%s" % [cards.map(func(a): return a.art._lv.rig.act_len)])
		return
	t += delta
	for i in cards.size():
		if not _acted.has(i) and t >= (act_ats[i] if i < act_ats.size() else act_at):
			_acted.append(i)
			cards[i].art.act(-80.0)
	if not plan.is_empty() and cards[0].art._lv != null:
		cards[0].art._lv.out_plan = plan
	for i in cards.size():
		var a = cards[i]
		a.art.orbit = Vector2(sin(t * 1.9 + i * 1.3) * 0.2, 0.03 - cos(t * 1.45 + i * 0.7) * 0.07) * sway
		a.art.set_depth(sway, table.look.wall_hue(a))
	if hero:
		var f: Array = cards[0].art.front_now()
		_front.visible = not f.is_empty()
		if _front.visible:
			var r: Rect2 = f[1]
			_front.texture = f[0]
			_front.position = r.position
			_front.scale = r.size / Vector2(f[0].get_size())


func _draw() -> void:
	draw_rect(Rect2(0, 0, 4000, 3000), Color.BLACK)
