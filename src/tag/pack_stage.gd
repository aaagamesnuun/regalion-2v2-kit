extends RefCounted
## パック開封の舞台。
## build_view.gd（シールド）と swap_view.gd（二番勝負）の両方が使う。ルールの状態は持たない（開けた中身は build の出来事で届く）。
##
## 1パックの流れ（st）：
##   in   残りの束から、次のパックが飛んでくる
##   seal 封のまま。上の点線をなぞると、指についてきて切れる（ポケポケ）。押すだけ・「開ける」でも切れる
##   cut  切っている最中。中から光が漏れる：青白＝ふつう／金＝アツい（神話かも）／途中で赤＝神話確定（マスターデュエルの昇格）。割合は HOT_*
##   wait 切り終えて、行動が戻るのを待っている（オンライン）
##   charm （チャームが入ったパックだけ）先にチャームが1つ出る。名前と力を読んで、押すと下の棚へ飛ぶ（絵は swap_view.gd の _draw_charm_show）
##   rise 札が袋から舞い上がって、裏向きに並ぶ
##   flip 好きな順に押してめくる。触れると、裏から希少度の色が漏れる（ハースストーン）。めくるほど音が上がる（Balatro）
##   star レアと神話だけ：場が暗くなり、中央へ出て、ためてから表になる（FIFA のウォークアウト）。絵が演じる。神話は、レアと思わせてからもう一段
##   recap 全部開けたあと：引いたレアと神話を並べて見せる
##   （予兆）めくる直前、たまに札が騒ぐ：鼓動・震え・ひび・血・止まる。白＝もしかして（外れもある）／金＝レア以上／赤＝神話確定。
## 届いた札は低い順なので、見せる並びだけをここでまぜる（中身も確率も変えない。当たりが何枚目かは、めくるまで分からない）。
## どの段も、押せば先へ進む（待たされて作業になるのを避ける）。
## 前の形は LAB「デッキを作る → パックの開け方」。時間切れで残りが自動で開くときも、前の形の早送りを使う。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const Shelf = preload("shelf_view.gd")
const BloodView = preload("blood_view.gd")
const GLOW := preload("res://shaders/pack_glow.gdshader")
const FOIL := preload("res://shaders/pack_foil.gdshader")

const SIZE := Vector2(360, 504)
const HOME := Vector2(960, 396)
const N := 36                      # 切り口の細かさ（縦の列の数）
const SEAM := 0.142                # 切り口の高さ（パックの上からの割合）
const STAR_C := Vector2(960, 480)
const COL := {"C": Color(0.62, 0.72, 0.86), "U": Color(1.0, 0.36, 0.24), "R": Color(1.0, 0.76, 0.3), "M": Color(1.0, 0.1, 0.07)}
const HOT_PACK := {"R": [0.2, 0.0], "M": [0.4, 0.4]}      # 切り口の光：[金の割合, 赤の割合]。残りは青白のまま
const HOT_CARD := {"C": [0.05, 0.0, 0.0], "U": [0.13, 0.0, 0.0], "R": [0.45, 0.2, 0.0], "M": [0.15, 0.4, 0.33]}      # めくる直前の予兆：[白, 金, 赤]。残りは黙ってめくれる
const OMENS := ["heart", "shake", "crack", "blood", "freeze"]
const OMEN_LEN := {"heart": 1.05, "shake": 0.95, "crack": 1.0, "blood": 1.15, "freeze": 1.0}
const Z_VEIL := 4
const Z_STAR := 5
const Z_FRONT := 6
const Z_TOP := 7


## 光の板（pack_glow.gdshader）。
class Glow extends Node2D:
	var half := Vector2(300, 300)

	func _init(m: int, h: Vector2, reach: float) -> void:
		half = h
		material = ShaderMaterial.new()
		material.shader = GLOW
		material.set_shader_parameter("mode", m)
		material.set_shader_parameter("reach", reach)
		visible = false

	func lay(c: Vector2, col: Color, k: float, t: float) -> void:
		visible = k > 0.01
		if visible:
			position = c.round()
			material.set_shader_parameter("col", col)
			material.set_shader_parameter("k", k)
			material.set_shader_parameter("tt", t)

	func _draw() -> void:
		draw_rect(Rect2(-half, half * 2.0), Color.WHITE)


var v                              # build_view（か swap_view）
var L
var st := ""
var t := 0.0                       # いまの段に入ってからの秒
var clock := 0.0
var back: Node2D                   # 札のうしろ
var bag: Node2D                    # パックの本体（札の手前）
var leak: Node2D                   # 切り口から漏れる光
var veil: Node2D
var front: Node2D                  # 火の粉・輪・名前
var floor_glow: Glow
var auras: Array = []
var rays: Glow
var star_glow: Glow
var core: Glow                     # ためている間、札の裏の冠から漏れる光
var vp: SubViewport
var face                           # パックの表の絵の札
var parts: Array = []
var rings: Array = []
var prog := 0.0                    # 切れた割合
var goal := 0.0
var dir := 1.0
var grab := false
var grab_x := 0.0
var moved := false
var tick := 0
var tilt := Vector2.ZERO
var sweep := -1.0
var heat := 0.0
var hint := Color.WHITE            # 漏れる光の色
var redden := false                # このパックは、切っている途中で赤くなる
var strip: Dictionary = {}         # 切れて飛んでいる上の口
var fall := -1.0                   # 袋が落ちはじめてからの秒
var ready: Array = []              # 並び終えた札（rev の番号 → bool）
var hover := -1
var omen: Array = []               # 札ごとの予兆 {"k": 種類（""＝なし）, "lv": 0 白｜1 金｜2 赤, "fl": 途中で赤くちらつく, "hush": めくる前に一度まっ暗になる}
var force: PackedStringArray = []   # 撮影用：--omen=<種類>:<0〜2> で、全部の札にその予兆を付ける
var om := -1                       # いま騒いでいる札
var om_t := 0.0
var om_n := 0
var early := false                 # 切る前から脈を打つパック
var wake := -1                     # となりがめくれたとき、ぴくっと動いた札
var aura_k: Array = []
var flips := 0
var star := -1
var star_st := ""                  # tease｜tease2｜turn｜hold｜back
var star_t := 0.0
var star_tw: Tween
var dark := 0.0
var white := 0.0                   # 画面が白く抜ける量
var quake := 0.0
var beat := 0.0                    # 次の鼓動まで
var recap: Array = []              # 見せる札の id
var recap_ok := false
var _jag: PackedFloat32Array = []
var _ducked := false


static func reg() -> void:
	Lab.reg_pick("pack_open", "パックの開け方", "new", ["new", "old"], "デッキを作る", ["なぞって切り、1枚ずつ自分でめくる", "押すと順にめくれる（前の形）"])
	Lab.reg_bool("pack_hint", "切り口の光で、中身がにおう", true, "デッキを作る")
	Lab.reg_bool("pack_mix", "当たりが何枚目に入るか分からない（切ると最後の1枚）", true, "デッキを作る")
	Lab.reg("pack_omen", "めくる直前の予兆の多さ", 1.0, 0.0, 2.0, 0.1, "デッキを作る", "×")
	Lab.reg("pack_fake", "予兆の外れの多さ", 1.0, 0.0, 3.0, 0.1, "デッキを作る", "×")
	Lab.reg_bool("pack_recap", "開け終えたら、引いた当たりを並べる", true, "デッキを作る")
	Lab.reg("pack_quake", "神話で画面が揺れる強さ", 1.0, 0.0, 2.0, 0.1, "デッキを作る", "×")


func setup(view) -> void:
	v = view
	for x in OS.get_cmdline_user_args():
		if String(x).begins_with("--omen="):
			force = String(x).substr(7).split(":")
	L = v.look
	back = Node2D.new()
	v.add_child(back)
	v.move_child(back, 0)
	floor_glow = Glow.new(0, Vector2(900, 620), 620.0)
	back.add_child(floor_glow)
	for i in 8:
		var a := Glow.new(1, Vector2(270, 340), 105.0)
		a.material.set_shader_parameter("box", Vector2(150, 214))
		back.add_child(a)
		auras.append(a)
	leak = Node2D.new()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	leak.material = add
	bag = Node2D.new()
	bag.material = ShaderMaterial.new()
	bag.material.shader = FOIL
	veil = Node2D.new()
	veil.z_index = Z_VEIL
	front = Node2D.new()
	front.z_index = Z_FRONT
	for n in [leak, bag, veil, front]:
		v.add_child(n)
		v.move_child(n, v.insp.get_index())
	rays = Glow.new(2, Vector2(1000, 640), 1000.0)
	star_glow = Glow.new(1, Vector2(560, 640), 210.0)
	veil.add_child(rays)
	veil.add_child(star_glow)
	core = Glow.new(0, Vector2(222, 330), 300.0)
	core.z_index = Z_STAR
	v.add_child(core)
	v.move_child(core, front.get_index())
	leak.draw.connect(_draw_leak)
	bag.draw.connect(_draw_bag)
	veil.draw.connect(func(): if dark > 0.0: veil.draw_rect(Rect2(-v.position, v.table.sz), Color(0.012, 0.006, 0.01, 0.9 * dark)))
	front.draw.connect(_draw_front)
	_jag.resize(N + 1)
	for i in N + 1:
		_jag[i] = SEAM + (0.007 if i % 2 == 0 else -0.004) + (_h(i * 7 + 3) - 0.5) * 0.011


## 新しい開け方を使うか（見るだけの人・自動で進む席・時間切れの早送りは、前の形）。
func on() -> bool:
	if v.has_method("_lot_on") and v._lot_on():
		return false      # 相方チャームのガチャを回している間は、まだ出てこない
	return String(Lab.val("pack_open", "new")) == "new" and v._can_act() and not v._rev_quick and not v.table.instant


## パックにチャームが1つずつ入っている卓か（二番勝負の画面だけ）。
func charms() -> bool:
	return v.has_method("_ch_on") and v._ch_on()


func busy() -> bool:
	return st != "" and st != "seal"


func _h(i: int) -> float:
	return v.U.hash01(i)


## 長さ（秒）。LAB「開封の速さ」が効く。
func _d(x: float) -> float:
	return v.table.D(x) / clampf(float(Lab.val("open_speed", 1.0)), 0.5, 3.0)


func _go(s: String) -> void:
	st = s
	t = 0.0
	v._redraw()


func _act(name: String, vol: float = 0.0, pitch: float = 1.0) -> void:
	v.table.sfx.play_act(name, vol, pitch)


func _snd(name: String, vol: float = 0.0, pitch: float = 1.0) -> void:
	v.table.sfx.play(name, vol, pitch)


# ================================================================ パックの表（1回だけ組んで、絵として使う）
func _make_face() -> void:
	if vp != null:
		return
	vp = SubViewport.new()
	vp.size = Vector2i(SIZE)
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	v.add_child(vp)
	var ids: Array = Shelf.faces()
	if ids.is_empty():
		ids = Cards.box()
	if not ids.is_empty():
		face = v.BCard.new()
		face.setup(v.table, String(ids[int(v.table.bld_seed) % ids.size()]), "show", SIZE.x)
		face.set_meta("tile", true)
		face.art_play = false
		face.position = SIZE * 0.5
		vp.add_child(face)
	var ink := Node2D.new()
	ink.draw.connect(_paint_face.bind(ink))
	vp.add_child(ink)


func _paint_face(ci: Node2D) -> void:
	var w := SIZE.x
	var h := SIZE.y
	var blood: bool = BloodView.on()
	var c1: Color = Color(0.30, 0.012, 0.03) if blood else Color("16141a")
	# 上下の口（熱でとじた所）。皺の筋は箔のシェーダーが足す
	var top := roundf(h * 0.135)
	ci.draw_rect(Rect2(0, 0, w, top), Color("8d8580") if not blood else Color(0.55, 0.045, 0.06))
	ci.draw_rect(Rect2(0, top - 3, w, 3), L.INK2)
	ci.draw_rect(Rect2(0, h * 0.94, w, h * 0.06), Color("8d8580") if not blood else Color(0.55, 0.045, 0.06))
	# 題のうしろを、下へ向かって沈める
	for i in 14:
		var y := roundf(h * 0.52 + i * h * 0.03)
		ci.draw_rect(Rect2(0, y, w, roundf(h * 0.03) + 1.0), Color(c1, minf(0.93, 0.08 + i * 0.105)))
	L.tc_bold(ci, L.f_head, Vector2(w * 0.5, top + 27.0), "REGALION", 32, L.INK2)
	L.tc_bold(ci, L.f_head, Vector2(w * 0.5 - 3.0, top + 24.0), "REGALION", 32, L.BONE)
	var nm := name()
	var fs := 96
	while fs > 32 and L.U.tsize(L.f_head, nm, fs).x > w - 48.0:
		fs -= 16
	var c := Vector2(w * 0.5, h * 0.755)
	if blood:
		BloodView._ring(ci, c + Vector2(0, -6), 93.0, 1.0, 6.0, BloodView.RED)
	for o in [Vector2(6, 6), Vector2(3, 3), Vector2(-3, 0), Vector2(0, -3), Vector2(3, 0), Vector2(0, 3)]:
		L.tc_bold(ci, L.f_head, c + o, nm, fs, L.INK2)
	L.tc_bold(ci, L.f_head, c, nm, fs, L.BONE)
	L.tc(ci, L.f_head, Vector2(w * 0.5, h * 0.905), v._pack_note(), 16, L.BONE)


## パックに書く名前：束なら束の名前、箱に名前があればそれ。
func name() -> String:
	var tb := String(v.build.next_pack(v.vs).get("taba", "")) if v.build.has_method("next_pack") else ""
	if tb != "":
		return v._taba_name(tb)
	var P = load("res://src/tag/patterns.gd")
	var s := String(P.get_def(String(v.table.pattern)).get("name", "パック"))
	return s if s != "" else "パック"


# ================================================================ 時間
func step(dt: float) -> void:
	clock += dt
	t += dt
	var open: bool = String(v._scene()) == "open" and not v._done
	if not open or not on():
		if st != "" and st != "off":
			if open:
				hurry()      # めくっている途中で早送りや前の形に変わった：いまのパックを表にして、前の流れへ渡す
			_clear()
		v.top.z_index = 0
		return
	_make_face()
	v.top.z_index = Z_TOP
	var left: int = v.build.packs_left(v.vs)
	if String(v.rev_state) == "" and left > 0 and not (st in ["in", "seal", "cut", "wait"]):
		_arrive()
	match st:
		"in":
			if t >= _d(0.42):
				_go("seal")
				_snd("place", -1.0, 0.8)
				quake = maxf(quake, 3.0)
				if early:
					quake = 9.0
					_act("thud", 0.0, 0.8)
				beat = 0.5
				sweep = 0.0
		"seal":
			if t > 2.6 and fmod(t, 3.2) < dt:
				sweep = 0.0      # 待っている間、ときどき照りが走る
			if early:
				beat -= dt
				if beat <= 0.0:      # 中で何かが脈を打っている
					beat = 1.05
					heat = 0.55
					quake = maxf(quake, 5.0)
					_act("heart", -1.0, 0.85)
		"cut":
			_step_cut(dt)
		"charm":
			if not bool(Lab.val("pack_charm_wait", true)) and t >= _d(clampf(float(Lab.val("swap_charm_show", 1.1)), 0.0, 3.0)):
				charm_go()
		"rise":
			fall += dt
	if fall >= 0.0 and st != "rise":
		fall += dt
	if sweep >= 0.0:
		sweep += dt * 1.9
		if sweep > 1.3:
			sweep = -1.0
	# 傾き：触れている間だけ、触れた側が沈む
	var want := Vector2.ZERO
	if st in ["seal", "cut"] and _rect().grow(30.0).has_point(v._mouse):
		want = ((v._mouse - HOME) / (SIZE * 0.5)).clamp(Vector2(-1, -1), Vector2.ONE) * 0.16
	tilt = tilt.lerp(want, 1.0 - exp(-dt * 11.0))
	if not strip.is_empty():
		strip.t += dt
		if strip.t > 1.1:
			strip = {}
	heat = move_toward(heat, _heat_goal(), dt * (4.0 if st == "cut" else 1.6))
	white = move_toward(white, 0.0, dt * 3.4)
	quake = maxf(0.0, quake - dt * 26.0)
	_step_flip(dt)
	_step_star(dt)
	_step_parts(dt)
	_lay()


func _heat_goal() -> float:
	if st == "cut":
		return prog
	if st in ["wait", "charm", "rise"]:
		return 1.0
	return 0.0


## 光・位置・描き直し。
func _lay() -> void:
	var q := Vector2(roundf(randf_range(-1, 1) * quake / 3.0) * 3.0, roundf(randf_range(-1, 1) * quake / 3.0) * 3.0) if quake > 1.0 else Vector2.ZERO
	v.lay_cards.position = q
	bag.position = q
	leak.position = q
	floor_glow.lay(HOME + Vector2(0, 30), hint if heat > 0.02 else Color(0.5, 0.36, 0.26), maxf(0.26 if st in ["in", "seal"] else 0.14, heat * 0.85), clock)
	for i in auras.size():
		var k: float = float(aura_k[i]) if i < aura_k.size() else 0.0
		if k > 0.01 and i < v.rev.size() and i != star:
			auras[i].lay(v._rev_pos(i, v.rev.size()) + Vector2(0, _bob(i)), aura_col(i), k, clock + i * 1.7)
		else:
			auras[i].visible = false
	var sc: Color = _star_col()
	var sk := dark if star >= 0 and not (star_st in ["back", "hush"]) else 0.0
	rays.lay(STAR_C, sc, sk * (0.75 if star_st == "hold" or star_st == "turn" else 0.34 + (0.4 if star_st == "tease2" else 0.0)), clock * (1.6 if star_st == "tease2" else 1.0))
	star_glow.material.set_shader_parameter("box", Vector2(150, 214) * _star_sc())
	star_glow.lay(STAR_C, sc, sk * (0.8 + 0.2 * sin(clock * 7.0)), clock * 1.2)
	# 冠の光：鼓動に合わせて脈を打ち、めくる直前へ向かって強くなる
	var ck := 0.0
	if star >= 0 and star_st in ["tease", "tease2"]:
		var top: bool = star_st == "tease2"
		ck = dark * clampf(star_t / _d(1.3), 0.0, 1.0) * (0.95 if top else 0.6) * (0.8 + 0.2 * sin(clock * (17.0 if top else 11.0)))
	if om >= 0 and String(omen[om].k) == "freeze":      # 立ったまま止まった札の、すきまの光
		core.lay(v._rev_pos(om, v.rev.size()) + Vector2(0, -30), _om_col(), 0.35 + 1.1 * _omen_u() * clampf(_omen_u() * 6.0, 0.0, 1.0), clock)
	elif st == "charm":      # 出てきたチャームのうしろの光（絵を暗い幕から浮かせる）
		core.lay(v._show_c(), COL.C, dark * (0.42 + 0.06 * sin(clock * 2.2)), clock)
	else:
		core.lay(STAR_C, sc, ck, clock)
	bag.visible = st in ["in", "seal", "cut", "wait", "charm", "rise"] or not strip.is_empty() or (fall >= 0.0 and fall < 0.8)
	if bag.visible:
		var m: ShaderMaterial = bag.material
		m.set_shader_parameter("tilt", tilt)
		m.set_shader_parameter("sweep", sweep)
		m.set_shader_parameter("lit", heat)
		m.set_shader_parameter("lit_col", hint)
		bag.queue_redraw()
	leak.queue_redraw()
	veil.queue_redraw()
	front.queue_redraw()


func _clear() -> void:
	_star_drop()
	st = "off"
	parts.clear()
	rings.clear()
	strip = {}
	fall = -1.0
	aura_k.clear()
	dark = 0.0
	white = 0.0
	quake = 0.0
	v.lay_cards.position = Vector2.ZERO
	for n in [floor_glow, rays, star_glow, core] + auras:
		n.visible = false
	bag.visible = false
	for n in [leak, veil, front]:
		n.queue_redraw()
	_duck(false)
	if vp != null:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


# ================================================================ 封のパック
func _arrive() -> void:
	_go("in")
	prog = 0.0
	goal = 0.0
	grab = false
	fall = -1.0
	strip = {}
	flips = 0
	hover = -1
	aura_k.clear()
	hint = COL.C
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_snd("slide", -3.0)
	# 次に開けるパックの中身：漏れる光の色を決めるためだけに見る（画面には色しか出さない）
	var best := "C"
	for cid in v.build.next_pack(v.vs).get("cards", []):
		var r := Cards.rarity(String(cid))
		if Cards.RARITY_ORDER.find(r) > Cards.RARITY_ORDER.find(best):
			best = r
	redden = false
	early = false
	if Cards.has_rarity() and bool(Lab.val("pack_hint", true)):
		var g := _rng(1)
		var h: Array = HOT_PACK.get(best, [0.0, 0.0])
		var x := g.randf()
		redden = x < float(h[1])
		hint = COL.R if x < float(h[0]) + float(h[1]) else COL.C
		early = hint == COL.R and g.randf() < 0.5
	else:
		hint = Color(1.0, 0.93, 0.78)


## 見せ方だけに使う乱数（ルールの乱数には触らない）。同じ卓の同じパックなら、いつも同じ。
func _rng(k: int) -> RandomNumberGenerator:
	var g := RandomNumberGenerator.new()
	g.seed = hash([int(v.table.bld_seed), int(v.vs), int(v.build.packs_left(v.vs)), k])
	return g


## 予兆を決める。
func _omens() -> void:
	omen = []
	om = -1
	wake = -1
	var g := _rng(3)
	var many := float(Lab.val("pack_omen", 1.0))
	var fake := float(Lab.val("pack_fake", 1.0))
	for cid in v.rev:
		var rr := Cards.rarity(String(cid)) if Cards.has_rarity() else "C"
		var h: Array = HOT_CARD.get(rr, [0.0, 0.0, 0.0])
		var x := g.randf()
		var kind := String(OMENS[g.randi() % OMENS.size()])
		var fl := g.randf()
		var hush := g.randf()
		var m := many * (fake if rr in ["C", "U"] else 1.0)
		var sum := float(h[0]) + float(h[1]) + float(h[2])
		if sum * m > 1.0:
			m = 1.0 / sum
		var lv := -1
		if Cards.has_rarity():
			lv = 2 if x < float(h[2]) * m else 1 if x < (float(h[2]) + float(h[1])) * m else 0 if x < sum * m else -1
		if kind == "blood" and not BloodView.on():
			kind = "crack"
		if force.size() == 2:
			kind = force[0]
			lv = int(force[1])
		omen.append({"k": kind if lv >= 0 else "", "lv": maxi(0, lv), "fl": fl < (0.55 if rr == "M" else 0.25) * many, "hush": hush < (0.7 if rr == "M" else 0.25) * many})


func _rect() -> Rect2:
	return Rect2(HOME - SIZE * 0.5, SIZE)


## 残りの束の i 番目（下の右）の場所。
func _pile(i: int, n: int) -> Rect2:
	var pitch := minf(66.0, 420.0 / maxf(1.0, float(n)))
	return Rect2(1440.0 + i * pitch, 936.0, 60, 84)


func tear() -> void:
	if st == "wait" and String(v._wait) == "":
		v._do_open(false)      # 届かなかった：もう一度出す
		return
	if st != "seal":
		return
	dir = 1.0
	goal = 1.0
	grab = false
	_go("cut")
	_snd("draw", -2.0, 0.9)


func _step_cut(dt: float) -> void:
	var was := prog
	prog = move_toward(prog, goal, dt * (3.6 if grab else (2.4 if goal > 0.5 else 5.0)) * clampf(float(Lab.val("open_speed", 1.0)), 0.5, 3.0) * float(v.table.speed))
	if prog > was:
		var k := int(prog * 16.0)
		if k > tick:
			_act("paper", -7.0 + prog * 6.0, 1.15 + prog * 0.55)
			var p := _p(_front_u(), SEAM)
			for i in 4:
				_part(p, Vector2(randf_range(-160, 160) - dir * 60.0, randf_range(-330, -60)), 0.5, L.BONE if i % 2 == 0 else hint, 6.0 if i == 0 else 3.0, 1100.0)
			quake = maxf(quake, 2.0 + prog * 3.0)
		tick = k
	if redden and prog > 0.52 and hint != COL.M:
		hint = COL.M      # 昇格：金の光が、途中で赤くなる
		_act("heart", 2.0, 0.9)
		_snd("bell", -2.0, 0.55)
		quake = 12.0
		white = 0.22
		_burst(_p(_front_u(), SEAM), 34, COL.M, 520.0)
	if prog <= 0.0 and goal <= 0.0 and not grab:
		_go("seal")
	elif prog >= 0.97:
		_cut_done()


func _cut_done() -> void:
	prog = 1.0
	grab = false
	strip = {"t": 0.0, "v": Vector2(dir * 380.0, -760.0), "w": dir * 7.0}
	_go("wait")
	_snd("stamp", 0.0, 0.8)
	_act("cloth", 0.0, 1.3)
	_act("light", -3.0, 1.0)
	quake = 9.0
	white = maxf(white, 0.3)
	for i in 5:
		_burst(_p(0.1 + i * 0.2, SEAM), 9, hint, 460.0)
	v._do_open(false)


## 届いた中身を並べ始める（build_view・swap_view の _reveal から）。
func reveal(e: Dictionary) -> void:
	v.rev = (e.cards as Array).duplicate()
	if bool(Lab.val("pack_mix", true)):
		var g := _rng(2)
		for i in range(v.rev.size() - 1, 0, -1):
			var j := g.randi() % (i + 1)
			var x = v.rev[i]
			v.rev[i] = v.rev[j]
			v.rev[j] = x
	_omens()
	v.rev_taba = String(e.get("taba", ""))
	v.rev_up = []
	v.rev_glow = []
	ready = []
	aura_k = []
	flips = 0
	star = -1
	for cid in v.rev:
		v.rev_up.append(false)
		v.rev_glow.append(false)
		ready.append(false)
		aura_k.append(0.0)
		v._warm.append(String(v.table.ink_of(String(cid))))
	v.InkSheets.warm(v._warm)
	if v._rev_tw != null and v._rev_tw.is_valid():
		v._rev_tw.kill()
	v._set_hover("")
	v._rev_at = Time.get_ticks_msec()
	fall = -1.0
	var ch := String(e.get("charm", ""))
	if ch == "":
		_rise()
		return
	v.rev_state = "tear"      # 札はまだ袋の中（並べない）
	_go("charm")
	quake = maxf(quake, 6.0)
	v._charm_out(ch)


# ---------------------------------------------------------------- チャーム
## 押した：読み終えた（出た瞬間の押し間違いは拾わない）。
func charm_next() -> void:
	if st == "charm" and t > 0.25:
		charm_go()


## チャームを棚へ飛ばして、残りの札を袋から出す。
func charm_go() -> void:
	if st != "charm":
		return
	v._charm_go()
	_rise()


# ---------------------------------------------------------------- 札
## 札が袋から舞い上がって、裏向きに並ぶ。
func _rise() -> void:
	v.rev_state = "flip"
	_go("rise")
	fall = -_d(0.30)      # 札が出きってから、袋が落ちる
	var n: int = v.rev.size()
	v._tq = v._targets()
	for i in range(n - 1, -1, -1):
		var k := String(v.rev[i])
		v._queue.erase(k)
		v._busy[k] = true
		var a = v.actors.get(k)
		if a == null:
			a = v._make(k, v._tq[k])
		a.stop_move()
		a.visible = true
		a.set_face_down(true)
		a.position = HOME + Vector2(0, 24)
		a.scale = Vector2.ONE * 0.96
		a.rotation = 0.0
		a.z_index = 0
	v._reorder()
	for i in n:
		var k := String(v.rev[i])
		var a = v.actors[k]
		var off := i - (n - 1) * 0.5
		var tw: Tween = a.create_tween()
		a._move = tw
		tw.tween_interval(_d(0.05 + 0.035 * i))
		tw.tween_callback(_act.bind("paper", -8.0, 1.2 + i * 0.08))
		tw.tween_property(a, "position", HOME + Vector2(off * 54.0, -118.0 + absf(off) * 15.0), _d(0.26)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(a, "rotation", off * 0.1, _d(0.26)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_interval(_d(0.16 + 0.055 * i))
		tw.tween_property(a, "position", v._rev_pos(i, n), _d(0.26)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(a, "rotation", 0.0, _d(0.24))
		tw.parallel().tween_property(a, "scale", Vector2.ONE, _d(0.24))
		tw.tween_callback(_landed.bind(i))
	v._redraw()


func _landed(i: int) -> void:
	if i >= ready.size():
		return
	ready[i] = true
	v._busy.erase(String(v.rev[i]))
	var a = v.actors.get(String(v.rev[i]))
	if a != null:
		a.punch(0.05, 0.16)
	_snd("place", -5.0, 0.95 + i * 0.05)
	var p: Vector2 = v._rev_pos(i, v.rev.size()) + Vector2(0, 216)
	for j in 6:
		_part(p + Vector2(randf_range(-140, 140), 0), Vector2(randf_range(-90, 90), randf_range(-70, -10)), 0.35, Color(0.45, 0.4, 0.38), 3.0, 200.0)
	if not ready.has(false):
		_go("flip")


# ================================================================ めくる
func aura_col(i: int) -> Color:
	if not Cards.has_rarity():
		return Color(1.0, 0.93, 0.78)
	var r := Cards.rarity(String(v.rev[i]))
	if i == om:
		return _om_col()
	return COL[r] if bool(v.rev_up[i]) else Color(0.95, 0.9, 0.8)      # 伏せている間は、どれも同じ色（当たりの場所は、予兆だけが教える）


func _om_col() -> Color:
	return [Color(0.95, 0.9, 0.8), COL.R, COL.M][int(omen[om].lv)]


func _bob(i: int) -> float:
	return 0.0


## まだ伏せてある札の数。
func downs() -> int:
	var n := 0
	for u in v.rev_up:
		n += 0 if bool(u) else 1
	return n


func _card_under() -> int:
	if st != "flip" or star >= 0 or om >= 0:
		return -1
	for i in v.rev.size():
		if not bool(v.rev_up[i]) and bool(ready[i]) and Rect2(v._rev_pos(i, v.rev.size()) - Vector2(159, 223), Vector2(318, 446)).has_point(v._mouse):
			return i
	return -1


func _step_flip(dt: float) -> void:
	if st != "flip" or star >= 0:
		return
	if om >= 0:
		_step_omen(dt)
		return
	var h := _card_under()
	if h != hover:
		if hover >= 0 and hover < v.rev.size() and not bool(v.rev_up[hover]):
			var o = v.actors.get(String(v.rev[hover]))
			if o != null and not v._busy.has(String(v.rev[hover])):
				o.set_lift(0.0)
				o.go(v._rev_pos(hover, v.rev.size()), 0.0, 1.0, 0.1)
		hover = h
		if h >= 0:
			var a = v.actors.get(String(v.rev[h]))
			if a != null and not v._busy.has(String(v.rev[h])):
				a.set_lift(1.0)
				a.go(v._rev_pos(h, v.rev.size()) + Vector2(0, -12), 0.0, 1.03, 0.1)
			_snd("pick", -10.0)
	# 触れた札だけ、縁がほのかに光る。ぴくっと動いた札は、少しの間だけ強く
	for i in v.rev.size():
		var w := 0.0
		if not bool(v.rev_up[i]) and bool(ready[i]):
			var rare: bool = Cards.is_rare(String(v.rev[i]))
			if i == hover:
				w = 0.5
			if i == wake and t < 0.9:
				w = maxf(w, 1.0 - t)
			if downs() == 1 and rare:
				w = maxf(w, 0.62 + 0.2 * sin(clock * 5.0))
		elif bool(v.rev_up[i]) and Cards.is_rare(String(v.rev[i])):
			w = 0.4
		aura_k[i] = lerpf(float(aura_k[i]), w, 1.0 - exp(-dt * 10.0))
	# 最後の1枚が当たりなら、鼓動
	if downs() == 1:
		beat -= dt
		var i: int = v.rev_up.find(false)
		if beat <= 0.0 and Cards.is_rare(String(v.rev[i])) and not v._busy.has(String(v.rev[i])):
			beat = 1.0
			_act("heart", 0.0, 1.05)
			var a = v.actors.get(String(v.rev[i]))
			if a != null and hover != i:
				a.punch(0.035, 0.3)


func next() -> void:
	for i in v.rev.size():
		if not bool(v.rev_up[i]) and bool(ready[i]) and not v._busy.has(String(v.rev[i])):
			flip(i)
			return


func flip(i: int) -> void:
	if st != "flip" or star >= 0 or om >= 0 or i < 0 or bool(v.rev_up[i]) or not bool(ready[i]):
		return
	var cid := String(v.rev[i])
	if v._busy.has(cid):
		return
	var a = v.actors.get(cid)
	if a == null:
		return
	hover = -1
	v._busy[cid] = true
	a.stop_move()
	if i < omen.size() and String(omen[i].k) != "":
		_omen_go(i, a)
		return
	_flip_go(i, a)


## 予兆が済んだ（か、無い）：レアと神話は中央へ、ほかはその場でめくる。
func _flip_go(i: int, a) -> void:
	var cid := String(v.rev[i])
	if Cards.is_rare(cid):
		_star_go(i, a)
		return
	var p: Vector2 = v._rev_pos(i, v.rev.size())
	a.z_index = 1
	var up := 1.0 + 0.09 * flips
	flips += 1
	_snd("draw", -1.0, up)
	var tw: Tween = a.create_tween()
	a._move = tw
	tw.tween_property(a, "position", p + Vector2(0, -36), _d(0.10)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(a, "scale", Vector2(0.03, 1.09), _d(0.10)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(a, "rotation", 0.045, _d(0.10))
	tw.tween_callback(_turned.bind(i, up))
	tw.tween_property(a, "scale", Vector2(1.09, 1.09), _d(0.13)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(a, "rotation", -0.02, _d(0.13))
	tw.tween_property(a, "position", p, _d(0.10)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(a, "scale", Vector2.ONE, _d(0.10)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(a, "rotation", 0.0, _d(0.10))
	tw.tween_callback(_down.bind(i))


# ================================================================ 予兆（めくる直前に、札が騒ぐ）
func _omen_go(i: int, a) -> void:
	om = i
	om_t = 0.0
	om_n = 0
	a.z_index = 1
	a.set_lift(1.0)
	a.position = v._rev_pos(i, v.rev.size())
	a.scale = Vector2.ONE
	a.rotation = 0.0
	if String(omen[i].k) == "freeze":
		_snd("draw", -1.0, 0.8)
	v._redraw()


func _omen_u() -> float:
	return clampf(om_t / _d(float(OMEN_LEN[omen[om].k])), 0.0, 1.0)


func _step_omen(dt: float) -> void:
	om_t += dt
	var a = v.actors.get(String(v.rev[om]))
	if a == null:
		om = -1
		return
	var lv: int = omen[om].lv
	var hot := 0.85 + 0.15 * lv
	var p: Vector2 = v._rev_pos(om, v.rev.size())
	var u := _omen_u()
	var n := 0
	for i in v.rev.size():
		if i != om:
			aura_k[i] = lerpf(float(aura_k[i]), 0.0, 1.0 - exp(-dt * 10.0))
	match String(omen[om].k):
		"heart":      # ドクン、ドクン、ドクン
			n = 1 + int(u * 3.0)
			var q := fmod(u * 3.0, 1.0)
			a.scale = Vector2.ONE * (1.0 + (0.05 + 0.02 * n) * pow(1.0 - q, 3.0))
			aura_k[om] = hot * (0.35 + 0.65 * pow(1.0 - q, 2.0))
			if n > om_n and n <= 3:
				_act("heart", -2.0 + n * 1.5, 0.9 + n * 0.07)
				quake = maxf(quake, 2.0 + 2.0 * n)
		"shake":      # だんだん強く震えて、浮き上がる
			var amp := 1.0 + 8.0 * u * u * (0.7 + 0.3 * lv)
			a.position = p + Vector2(randf_range(-amp, amp), randf_range(-amp, amp) * 0.5 - 40.0 * u)
			a.rotation = randf_range(-1, 1) * amp * 0.003
			aura_k[om] = hot * u
			n = 1 + int(u * 7.0)
			if n > om_n and n <= 7:
				_act("bone", -9.0 + n, 0.9 + n * 0.06)
		"crack":      # 裏にひびが入って、光が漏れる
			n = 1 + int(u * 3.0)
			aura_k[om] = hot * (0.25 + 0.25 * mini(n, 3))
			if n > om_n and n <= 3:
				_act("glass", -4.0 + n, 0.8 + n * 0.1)
				a.punch(0.03, 0.14)
				quake = maxf(quake, 2.0 + n * 1.5)
				_burst(p, 7 + n * 4, _om_col(), 380.0)
		"blood":      # 冠から血が垂れる
			n = 1 + int(u * 4.0)
			aura_k[om] = hot * u
			if n > om_n and n <= 4:
				_act("drip", -1.0 + n, 1.05 - n * 0.06)
		"freeze":      # めくれかけて、立ったまま止まる。すきまから光
			var e := clampf(u * 6.0, 0.0, 1.0)
			a.scale = Vector2(lerpf(1.0, 0.07, e), 1.0 + 0.08 * e)
			a.position = p + Vector2(randf_range(-1, 1) * 3.0 * u, -30.0 * e)
			aura_k[om] = 0.0
			n = 1 if u >= 0.17 else 0
			if n > om_n:
				_act("light", -1.0, 0.8 + 0.1 * lv)
				quake = maxf(quake, 5.0)
	om_n = maxi(om_n, n)
	if u >= 1.0:
		_omen_end()


func _omen_end() -> void:
	var i := om
	om = -1
	var a = v.actors.get(String(v.rev[i]))
	if a == null:
		return
	a.rotation = 0.0
	if not Cards.is_rare(String(v.rev[i])):
		_act("release", -5.0, 1.0)      # 外れ：気が抜けて、ふつうにめくれる
	_flip_go(i, a)


func _draw_omen() -> void:
	var k := String(omen[om].k)
	var c: Vector2 = v._rev_pos(om, v.rev.size())
	var u := _omen_u()
	var col := _om_col()
	match k:
		"crack":
			var g := RandomNumberGenerator.new()
			g.seed = om * 77 + 5
			var grow := (1.0 + floorf(minf(u * 3.0, 2.0))) / 3.0
			for j in 9:
				var q := c + Vector2(0, 0)
				var an := TAU * j / 9.0 + g.randf_range(-0.25, 0.25)
				for m in int(ceilf(7.0 * grow)):
					an += g.randf_range(-0.55, 0.55)
					var w := q + Vector2.from_angle(an) * g.randf_range(22.0, 40.0)
					w = Vector2(clampf(w.x, c.x - 141.0, c.x + 141.0), clampf(w.y, c.y - 205.0, c.y + 205.0))
					_dots(q, w, 9.0 if m < 2 else 6.0, Color(col, 0.55))
					_dots(q, w, 3.0, Color(1.0, 0.97, 0.88))
					q = w
		"blood":
			var g := RandomNumberGenerator.new()
			g.seed = om * 31 + 9
			var red: Color = BloodView.RED if int(omen[om].lv) != 1 else COL.R
			for j in 13:
				var x := roundf((c.x - 54.0 + j * 9.0) / 3.0) * 3.0
				var go := g.randf_range(0.0, 0.45)
				var h := clampf((u - go) / 0.55, 0.0, 1.0) * g.randf_range(50.0, 158.0)
				if h >= 3.0:
					h = roundf(h / 3.0) * 3.0
					front.draw_rect(Rect2(x, c.y + 42.0, 6 if j % 3 else 9, h), red)
					front.draw_rect(Rect2(x - 3.0, c.y + 42.0 + h, 12 if j % 3 else 15, 9), red)
		"freeze":
			var e := clampf(u * 6.0 - 0.8, 0.0, 1.0)
			if e > 0.0:
				var w := roundf((12.0 + 60.0 * u * u + 6.0 * sin(clock * 30.0)) / 3.0) * 3.0
				front.draw_rect(Rect2(L.snap(Vector2(c.x - w * 0.2, c.y - 262.0)), Vector2(roundf(w * 0.4 / 3.0) * 3.0, 464)), Color(col, 0.5 * e))
				front.draw_rect(Rect2(L.snap(Vector2(c.x - 6.0, c.y - 262.0)), Vector2(12, 464)), Color(1.0, 0.97, 0.88, e))


## 3px のドットの線。
func _dots(a: Vector2, b: Vector2, w: float, col: Color) -> void:
	var n := int(ceilf(a.distance_to(b) / w))
	for i in n:
		front.draw_rect(Rect2(L.snap(a.lerp(b, float(i) / n) - Vector2(w, w) * 0.5), Vector2(w, w)), col)


## 1枚めくれたあと：残りの伏せ札のどれかが、ときどきぴくっと動く（当たりのことが多いが、外れもある）。
func _stir(from: int) -> void:
	wake = -1
	if downs() < 2 or not Cards.has_rarity():
		return
	var g := _rng(20 + from)
	if g.randf() > 0.3 * float(Lab.val("pack_omen", 1.0)):
		return
	var rest := []
	var hit := -1
	for i in v.rev.size():
		if not bool(v.rev_up[i]):
			rest.append(i)
			if Cards.is_rare(String(v.rev[i])):
				hit = i
	if hit < 0 and g.randf() > 0.3 * float(Lab.val("pack_fake", 1.0)):
		return
	wake = hit if hit >= 0 and g.randf() < 0.75 else int(rest[g.randi() % rest.size()])
	t = 0.0
	var a = v.actors.get(String(v.rev[wake]))
	if a == null or v._busy.has(String(v.rev[wake])):
		return
	_act("bone", -5.0, 0.8)
	var tw: Tween = a.create_tween()
	a._move = tw
	for r in [0.05, -0.045, 0.03, -0.015, 0.0]:
		tw.tween_property(a, "rotation", r, _d(0.055))


func _turned(i: int, up: float) -> void:
	v._flip_face(i)
	var a = v.actors.get(String(v.rev[i]))
	if a != null:
		a.flash(0.8, 0.22)
	if Cards.rarity(String(v.rev[i])) == "U":
		_snd("bell", -9.0, up)
		aura_k[i] = 1.4
		_burst(v._rev_pos(i, v.rev.size()), 22, COL.U, 430.0)


func _down(i: int) -> void:
	if i >= v.rev.size():
		return
	var cid := String(v.rev[i])
	v._busy.erase(cid)
	var a = v.actors.get(cid)
	if a != null:
		a.z_index = 0
	_snd("place", -3.0, 1.0)
	quake = maxf(quake, 3.0)
	_stir(i)
	_check_all()


func _check_all() -> void:
	if star < 0 and not v.rev_up.has(false) and not v.rev.is_empty() and st == "flip":
		for c in v.rev:
			if v._busy.has(String(c)):
				return
		_go("shown")
		v._rev_shown()


# ================================================================ レアと神話：中央へ
func _star_myth() -> bool:
	return star >= 0 and star < v.rev.size() and Cards.rarity(String(v.rev[star])) == "M"


func _star_sc() -> float:
	return 1.75 if _star_myth() and star_st in ["turn", "hold"] else 1.5


func _star_col() -> Color:
	if star_st == "tease" and (_flick() or _sure()):
		return COL.M
	return COL.M if _star_myth() and star_st in ["tease2", "hush", "turn", "hold", "back"] else COL.R


## 赤い予兆が出た札（神話確定）：中央へ出てからも赤いまま、短いためで次の段へ。
func _sure() -> bool:
	return star >= 0 and star < omen.size() and String(omen[star].k) != "" and int(omen[star].lv) == 2


## ためている途中で、光が一瞬だけ赤くちらつく（神話かもしれない、の合図。レアでも起きる）。
func _flick() -> bool:
	if star >= omen.size() or star < 0 or not bool(omen[star].fl):
		return false
	var x := star_t / _d(1.0)
	return (x > 0.72 and x < 0.80) or (x > 0.88 and x < 1.02)


func _star_go(i: int, a) -> void:
	star = i
	star_st = "tease"
	star_t = 0.0
	beat = 0.35
	a.z_index = Z_STAR
	a.set_lift(1.0)
	_duck(true)
	_snd("slide", 0.0, 0.8)
	var tw: Tween = a.create_tween()
	a._move = tw
	tw.tween_property(a, "position", STAR_C, _d(0.34)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(a, "scale", Vector2.ONE * 1.5, _d(0.34)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	v._redraw()


func _step_star(dt: float) -> void:
	dark = move_toward(dark, 1.0 if (star >= 0 and star_st != "back") or st == "charm" else 0.0, dt * 4.5)
	if star < 0:
		return
	star_t += dt
	var a = v.actors.get(String(v.rev[star])) if star < v.rev.size() else null
	if a == null:
		star = -1
		return
	match star_st:
		"tease", "tease2":
			var second := star_st == "tease2"
			var len := _d(clampf(float(Lab.val("swap_myth_tease" if second else "swap_rare_tease", 1.3)), 0.2, 4.0) * (0.35 if _sure() and not second else 1.0))
			var k := clampf(star_t / len, 0.0, 1.0)
			if star_t > _d(0.36):      # 中から押されているように、だんだん強く震える
				var amp := (3.0 + 9.0 * k) if second else (1.0 + 4.0 * k)
				a.position = STAR_C + Vector2(randf_range(-amp, amp), randf_range(-amp, amp) * 0.6)
				a.rotation = randf_range(-1, 1) * amp * 0.0016
			beat -= dt
			if beat <= 0.0:
				beat = lerpf(0.52, 0.2, k) if second else 0.55
				_act("heart", 3.0 if second else 0.0, 0.9 + k * 0.25)
			if randf() < dt * (90.0 if second else 40.0):
				var s := Vector2(randf_range(-240, 240), 335.0)
				_part(STAR_C + s, Vector2(0, randf_range(-420, -160)), 0.9, _star_col(), 6.0 if randf() < 0.3 else 3.0, -120.0)
			if star_t >= len + (0.0 if second else _d(0.36)):
				if _star_myth() and not second:
					_star_up()
				else:
					_star_hush()
		"hush":      # 音も光も消えて、ひと呼吸
			a.position = STAR_C
			a.rotation = 0.0
			if star_t >= _d(0.42 if _star_myth() else 0.3):
				_star_turn()
		"hold":
			if randf() < dt * 26.0:
				_part(STAR_C + Vector2(randf_range(-520, 520), 420.0), Vector2(randf_range(-30, 30), randf_range(-260, -90)), 1.8, _star_col(), 6.0 if randf() < 0.3 else 3.0, -20.0)


## 神話：レアだと思わせてから、もう一段。
func _star_up() -> void:
	star_st = "tease2"
	star_t = 0.0
	beat = 0.1
	white = 0.5
	quake = 15.0 * float(Lab.val("pack_quake", 1.0))
	_snd("bell", 0.0, 0.5)
	_act("thunder", 0.0, 0.9)
	rings.append({"t": 0.0, "col": COL.M, "r": 560.0})
	_burst(STAR_C, 60, COL.M, 900.0)


func _star_hush() -> void:
	if star >= omen.size() or not bool(omen[star].hush):
		_star_turn()
		return
	star_st = "hush"
	star_t = 0.0
	parts.clear()
	_act("whisper", -4.0, 0.8)


func _star_turn() -> void:
	var a = v.actors.get(String(v.rev[star]))
	star_st = "turn"
	star_t = 0.0
	var myth := _star_myth()
	var s := 1.75 if myth else 1.5
	a.stop_move()
	a.rotation = 0.0
	a.position = STAR_C
	_snd("draw", 2.0, 0.8)
	var tw: Tween = a.create_tween()
	a._move = tw
	tw.tween_property(a, "scale", Vector2(0.03, s * 1.12), _d(0.13)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(_star_face)
	tw.tween_property(a, "scale", Vector2(s * 1.12, s * 1.12), _d(0.12)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(a, "scale", Vector2(s, s), _d(0.20)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(_star_hold)


func _star_face() -> void:
	if star < 0:
		return
	var myth := _star_myth()
	v._flip_face(star)
	var a = v.actors.get(String(v.rev[star]))
	a.flash(1.0, 0.5 if myth else 0.35, 0.05)
	white = 1.0 if myth else 0.45
	quake = (30.0 if myth else 10.0) * (float(Lab.val("pack_quake", 1.0)) if myth else 1.0)
	rings.append({"t": 0.0, "col": _star_col(), "r": 760.0 if myth else 480.0})
	_burst(STAR_C, 130 if myth else 64, _star_col(), 1250.0 if myth else 820.0)
	_snd("stamp", 2.0, 0.7)
	_snd("crown", -1.0, 0.8 if myth else 1.0)
	if myth:
		rings.append({"t": -0.12, "col": L.BONE, "r": 980.0})
		_snd("glory", 1.0, 0.75)
		_act("gong", 3.0, 0.8)
		_act("quake", 2.0, 1.0)
	else:
		_act("chime", 0.0, 1.0)


func _star_hold() -> void:
	if star < 0:
		return
	star_st = "hold"
	star_t = 0.0
	var a = v.actors.get(String(v.rev[star]))
	if a != null and not a.act_show(0.0):
		a.showoff(2.6)      # 演じない絵は、窓の中を左右から覗く
	v._update_hover()
	v._redraw()


## 押した：ためを飛ばす／見終えて列へ戻す。
func star_click() -> void:
	match star_st:
		"tease":
			if star_t > 0.3:
				if _star_myth():
					_star_up()
				else:
					_star_turn()
		"tease2":
			if star_t > 0.35:
				_star_turn()
		"hush":
			_star_turn()
		"hold":
			if star_t > 0.25:
				_star_back()


func _star_back() -> void:
	var i := star
	var a = v.actors.get(String(v.rev[i]))
	star_st = "back"
	flips += 1
	_duck(false)
	_snd("slide", -3.0)
	a.showoff_end()
	a.set_art_sides(false)
	var tw: Tween = a.go(v._rev_pos(i, v.rev.size()), 0.0, 1.0, _d(0.28))
	if tw == null:
		_star_end(i)
	else:
		tw.chain().tween_callback(_star_end.bind(i))


func _star_end(i: int) -> void:
	star = -1
	star_st = ""
	t = 0.0
	if i < v.rev.size():
		_down(i)
	v._update_hover()      # 札が動いたので、マウスの下を見直す


## 途中でやめる（時間切れ・画面が閉じる）。
func _star_drop() -> void:
	_duck(false)
	om = -1
	wake = -1
	if star < 0:
		return
	var a = v.actors.get(String(v.rev[star])) if star < v.rev.size() else null
	if a != null and is_instance_valid(a):
		a.stop_move()
		a.showoff_end()
		a.set_art_sides(false)
		a.z_index = 0
		a.rotation = 0.0
	star = -1
	star_st = ""


## 時間切れ：いまのパックを全部表にする（残りは前の形の早送りで見せる）。
func hurry() -> void:
	if String(v.rev_state) == "recap":
		v._recap_leave()
		return
	if String(v.rev_state) == "shown":      # めくり終えて「次のパック」を待っていた：早送りの流れへ渡す（ここで返すと、開封の画面のまま止まる。12-26 の試遊）
		if v._rev_tw != null and v._rev_tw.is_valid():
			v._rev_tw.kill()
		v._rev_shown()
		return
	charm_go()
	if String(v.rev_state) != "flip":
		return
	_star_drop()
	for i in v.rev.size():
		var k := String(v.rev[i])
		v._busy.erase(k)
		if not bool(v.rev_up[i]):
			v._flip_face(i)
		var a = v.actors.get(k)
		if a != null:
			a.z_index = 0
			a.go(v._rev_pos(i, v.rev.size()), 0.0, 1.0, 0.0)
	v._rev_shown()


## 当たりをめくる間、BGM を引く。
func _duck(on_: bool) -> void:
	if _ducked == on_:
		return
	_ducked = on_
	v.table.create_tween().tween_property(v.table, "_bgm_fade", -16.0 if on_ else 0.0, 0.2 if on_ else 0.9)


# ================================================================ 引いた当たりを並べる
func recap_start() -> bool:
	if not on() or not bool(Lab.val("pack_recap", true)) or not Cards.has_rarity():
		return false
	recap = []
	for cid in v._sorted(v._tray_cards()):
		if Cards.is_rare(String(cid)):
			recap.append(String(cid))
	if recap.is_empty():
		return false
	recap.sort_custom(func(a, b): return Cards.RARITY_ORDER.find(Cards.rarity(a)) > Cards.RARITY_ORDER.find(Cards.rarity(b)) if Cards.rarity(a) != Cards.rarity(b) else v.Build.by_cost(a, b))
	recap_ok = false
	_go("recap")
	_snd("crown", -2.0)
	_act("light", -4.0, 1.0)
	return true


func recap_target(i: int) -> Dictionary:
	var n := recap.size()
	var w := minf(276.0 if charms() else 300.0, floorf((1800.0 - 18.0 * (n - 1)) / maxf(1.0, n) / 3.0) * 3.0)      # 下にチャームの棚がある卓は、少し小さく
	return {"cid": recap[i], "w": w, "pos": L.snap(Vector2(960.0 + (i - (n - 1) * 0.5) * (w + 18.0), 450.0)), "hl": ""}


func _draw_recap() -> void:
	var cnt := {"C": 0, "U": 0, "R": 0, "M": 0}
	for c in v._tray_cards():
		cnt[Cards.rarity(String(c))] += 1
	L.tc_bold(front, L.f_head, Vector2(960, 150), "引いた当たり", 64, L.BONE)
	var line := ""
	for r in ["M", "R", "U", "C"]:
		if r == "M" and cnt[r] == 0:
			continue
		line += "%s %s %d　　" % [Cards.RARITY_MARK[r], Cards.RARITY_NAME[r], cnt[r]]
	var ch := charms()      # チャームの棚が下の左右にある卓は、まんなかの幅に収める
	L.tc(front, L.f_body, Vector2(960, 213 if ch else 750), line.strip_edges(), 32, L.BONE_SOFT)
	if recap_ok:
		if ch:
			L.tc_bold(front, L.f_head, Vector2(960, 795), "ほかの人が", 32, L.BONE)
			L.tc_bold(front, L.f_head, Vector2(960, 837), "開けるのを待つ", 32, L.BONE)
		else:
			L.tc_bold(front, L.f_head, Vector2(960, 834), "ほかの人が開け終えるのを待っている", 32, L.BONE)


# ================================================================ 操作
## 封のパックを切り始められる場所か（指は、パックの外からなぞり始めることも多い。下はボタンなので広げない）。
func wants(p: Vector2) -> bool:
	return st == "seal" and on() and _rect().grow_individual(150.0, 60.0, 150.0, 0.0).has_point(p)


## 押した。ここで使ったら true。
func down() -> bool:
	match st:
		"seal":
			if wants(v._mouse):
				grab = true
				moved = false
				grab_x = v._mouse.x
				tick = 0
				return true
		"wait":
			tear()
			return true
		"flip":
			if star >= 0:
				star_click()
				return true
			if om >= 0:
				if om_t > 0.2:
					_omen_end()
				return true
			var i := _card_under()
			if i >= 0:
				flip(i)
				return true
	return false


func move() -> void:
	if not grab:
		return
	if not moved and absf(v._mouse.x - grab_x) > 10.0:
		moved = true
		dir = signf(v._mouse.x - grab_x)
		_go("cut")
		_snd("pick", 0.0)
	if moved:
		var r := _rect()
		goal = clampf((v._mouse.x - r.position.x) / r.size.x if dir > 0.0 else (r.end.x - v._mouse.x) / r.size.x, 0.0, 1.0)
		if goal < prog:
			goal = prog      # 切れた所は、もどらない


func up() -> void:
	if not grab:
		return
	grab = false
	if not moved:
		if _rect().has_point(v._mouse):
			tear()
	elif st == "cut":
		if prog > 0.45 or goal > 0.6:
			goal = 1.0
		else:
			goal = 0.0      # 少しだけなら、口が閉じる
			tick = 0


func btns() -> Array:
	var r1 := Rect2(780, 690, 360, 66)
	match String(v.rev_state):
		"":
			if st == "seal" or (st == "wait" and String(v._wait) == ""):
				return [{"rect": r1, "label": "開ける", "go": true, "on": true, "call": tear}]
		"tear":
			if st == "charm":
				return [{"rect": r1, "label": "つづける", "go": true, "on": true, "call": charm_next}]
		"flip":
			if star >= 0:
				if star_st == "hold":
					return [{"rect": Rect2(1500, 936, 330, 66), "label": "つづける", "go": true, "on": true, "call": star_click}]
			elif st == "flip" and downs() > 0:
				return [{"rect": r1, "label": "1枚めくる", "go": true, "on": true, "call": next if om < 0 else down}]
		"shown":
			var left: int = v.build.packs_left(v.my_seat)
			return [{"rect": r1, "label": "次のパック" if left > 0 else "引いた当たりを見る" if bool(Lab.val("pack_recap", true)) and Cards.has_rarity() else "つぎへ", "go": true, "on": true, "call": v._next_pack}]
		"recap":
			if not recap_ok:
				return [{"rect": Rect2(780, 801, 360, 66), "label": "山づくりへ" if v.build.mode() == "swap" else "相方と分け合う", "go": true, "on": t > 0.4, "call": v._recap_leave}]
	return []


# ================================================================ 火の粉と輪
func _part(p: Vector2, vel: Vector2, life: float, col: Color, s: float, g: float) -> void:
	if parts.size() < 420:
		parts.append({"p": p, "v": vel, "t": 0.0, "l": life * randf_range(0.7, 1.2), "c": col, "s": s, "g": g})


func _burst(p: Vector2, n: int, col: Color, sp: float) -> void:
	for i in n:
		var a := randf() * TAU
		_part(p, Vector2(cos(a), sin(a)) * sp * randf_range(0.25, 1.0), 0.7, L.BONE if i % 5 == 0 else col, [3.0, 6.0, 6.0, 9.0][i % 4], 500.0)


func _step_parts(dt: float) -> void:
	var keep: Array = []
	for q in parts:
		q.t += dt
		if q.t < q.l:
			q.v = (q.v as Vector2) * exp(-dt * 1.8) + Vector2(0, float(q.g) * dt)
			q.p += (q.v as Vector2) * dt
			keep.append(q)
	parts = keep
	for r in rings:
		r.t += dt
	rings = rings.filter(func(r): return r.t < 0.6)


# ================================================================ パックを描く
## 切れ目の先の位置（左から 0〜1）。
func _front_u() -> float:
	return prog if dir > 0.0 else 1.0 - prog


func _base() -> Array:      # [中心, 大きさ, 回転]
	if st == "in":
		var n: int = int(v.build.cfg.sealed_packs)
		var from := _pile(n - v.build.packs_left(v.vs), n).get_center()
		var k := clampf(t / _d(0.42), 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		return [from.lerp(HOME, e) + Vector2(0, -90.0 * sin(PI * e)), lerpf(0.17, 1.0, e) + 0.06 * sin(PI * k), (1.0 - e) * -0.5]
	if fall > 0.0:
		return [HOME + Vector2(0, 260.0 * fall + 2300.0 * fall * fall), 1.0, fall * 0.35]
	if st == "wait":
		return [HOME + Vector2(0, 9.0 * sin(minf(t * 9.0, PI))), 1.0, 0.0]
	return [HOME, 1.0, 0.0]


func _p(u: float, w: float) -> Vector2:
	var b := _base()
	var q := Vector2(u - 0.5, w - 0.5) * SIZE
	var z := (u - 0.5) * tilt.x * 2.0 + (w - 0.5) * tilt.y * 2.0
	q = q * Vector2(1.0 - absf(tilt.x) * 0.25, 1.0 - absf(tilt.y) * 0.25) * (1.0 - z * 0.3)
	return (b[0] as Vector2) + (q * float(b[1])).rotated(float(b[2]))


## 上の口の点。切れた所は、切れ目の先を軸に、上へ反り返る。
func _sp(u: float, w: float) -> Vector2:
	var f := _front_u()
	var s := (f - u) * dir
	if s <= 0.0:
		return _p(u, w)
	var o := _p(f, SEAM)
	var th := minf(2.3, s * 2.7)
	var rad := SIZE.x / 2.7
	var len := s * SIZE.x
	var x := rad * sin(th)
	var y := rad * (1.0 - cos(th))
	if s * 2.7 > 2.3:
		var rest := len - 2.3 * rad
		x += cos(th) * rest
		y += sin(th) * rest
	var h := (SEAM - w) * SIZE.y
	return o + Vector2(-dir * x + dir * sin(th) * h, -y - cos(th) * h)


func _mesh(ci: CanvasItem, pts: PackedVector2Array, uvs: PackedVector2Array, cols: PackedColorArray) -> void:
	var idx := PackedInt32Array()
	for i in pts.size() / 2 - 1:
		idx.append_array([i * 2, i * 2 + 1, i * 2 + 2, i * 2 + 1, i * 2 + 3, i * 2 + 2])
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), vp.get_texture().get_rid())


func _draw_bag() -> void:
	if vp == null:
		return
	if fall < 0.8 and (st in ["in", "seal", "cut", "wait", "charm", "rise"] or fall >= 0.0):
		var fade := 1.0 - clampf((fall - 0.35) / 0.4, 0.0, 1.0)
		# 影
		var sh := PackedVector2Array()
		for q in [Vector2(0, SEAM), Vector2(1, SEAM), Vector2(1, 1), Vector2(0, 1)]:
			sh.append(_p(q.x, q.y))
		for row in 6:
			var pts := PackedVector2Array()
			var uvs := PackedVector2Array()
			var cols := PackedColorArray()
			for i in N + 1:
				var u := float(i) / N
				var top: float = _jag[i]
				for w in [lerpf(top, 1.0, row / 6.0), lerpf(top, 1.0, (row + 1) / 6.0)]:
					pts.append(_p(u, w))
					uvs.append(Vector2(u, w))
					cols.append(Color(1, 1, 1, fade))
			_mesh(bag, pts, uvs, cols)
	# 上の口
	var gone: bool = prog >= 1.0
	if gone and strip.is_empty():
		return
	var pts2 := PackedVector2Array()
	var uvs2 := PackedVector2Array()
	var cols2 := PackedColorArray()
	var o := _p(0.5, SEAM)
	for i in N + 1:
		var u := float(i) / N
		for w in [0.0, _jag[i]]:
			var p := _sp(u, w)
			var a := 1.0
			if gone:
				var tt := float(strip.t)
				p = o + (p - o).rotated(float(strip.w) * tt) + (strip.v as Vector2) * tt + Vector2(0, 1500.0 * tt * tt)
				a = 1.0 - clampf((tt - 0.5) / 0.5, 0.0, 1.0)
			var s := maxf(0.0, (_front_u() - u) * dir)
			var sd := 1.0 - 0.45 * clampf(s * 2.2, 0.0, 1.0)      # 反り返った所は裏が見えて暗い
			pts2.append(p)
			uvs2.append(Vector2(u, w))
			cols2.append(Color(sd, sd, sd, a))
	_mesh(bag, pts2, uvs2, cols2)


## 切り口から上へ漏れる光。
func _draw_leak() -> void:
	if prog <= 0.0 or not (st in ["cut", "wait", "charm", "rise"]) or fall > 0.1:
		return
	var f := _front_u()
	var pow_ := 1.0 if st == "cut" else 1.7
	for i in N:
		var u0 := float(i) / N
		var u1 := float(i + 1) / N
		if (f - (u0 + u1) * 0.5) * dir <= 0.0:
			continue
		var h0 := _ray(u0) * pow_
		var h1 := _ray(u1) * pow_
		var a := _p(u0, _jag[i] + 0.03)
		var b := _p(u1, _jag[i + 1] + 0.03)
		var lean0 := (u0 - 0.5) * 0.9
		var lean1 := (u1 - 0.5) * 0.9
		var c0 := Color(hint, 0.85 * heat)
		var c1 := Color(hint, 0.0)
		leak.draw_polygon(PackedVector2Array([a, b, b + Vector2(lean1 * h1, -h1), a + Vector2(lean0 * h0, -h0)]), PackedColorArray([c0, c0, c1, c1]))
		leak.draw_polygon(PackedVector2Array([a, b, b + Vector2(lean1 * 36.0, -36.0), a + Vector2(lean0 * 36.0, -36.0)]), PackedColorArray([Color(1, 0.96, 0.86, heat), Color(1, 0.96, 0.86, heat), c1, c1]))


func _ray(u: float) -> float:
	return (120.0 + 130.0 * absf(sin(u * 21.0 + clock * 2.3)) * absf(sin(u * 8.0 - clock * 1.7)) + 60.0 * sin(u * 47.0 + clock * 5.0)) * heat


## 残りの束（下の右）。開けたパックは、空の枠。
func draw_pile(ci: CanvasItem) -> void:
	var n: int = int(v.build.cfg.sealed_packs)
	var left: int = v.build.packs_left(v.vs)
	var used := n - left + (1 if String(v.rev_state) == "" and left > 0 else 0)
	for i in n:
		var r := _pile(i, n)
		if i < used:
			L.dash_rect(ci, r, 3.0, 6.0, 6.0, Color(L.BONE, 0.22))
		elif vp != null:
			ci.draw_rect(r.grow(3.0), L.INK2)
			ci.draw_texture_rect(vp.get_texture(), r, false)
	L.tl(ci, L.f_body, Vector2(1440.0, 1044.0), "残り %d パック" % (n - used), 16, L.BONE_SOFT)


# ================================================================ 手前
func _draw_front() -> void:
	if st == "" or st == "off":
		return
	var seal := st == "seal" or (st == "cut" and not redden and prog < 0.3 and grab)
	if seal:
		# 切り取り線と、なぞる向き
		var y := _p(0.5, SEAM).y
		var a := 0.55 + 0.35 * sin(clock * 4.0)
		for i in 24:
			var u := (i + 0.5) / 24.0
			if (_front_u() - u) * dir > 0.0 and prog > 0.0:
				continue
			front.draw_rect(Rect2(L.snap(_p(u, SEAM) - Vector2(4.5, 1.5)), Vector2(9, 3)), Color(L.BONE, a))
		if st == "seal":
			var k := fmod(clock * 0.55, 1.0)
			var x := lerpf(HOME.x - 210.0, HOME.x + 210.0, minf(1.0, k * 1.5))
			var al := (1.0 - clampf((k - 0.6) * 4.0, 0.0, 1.0)) * minf(1.0, k * 8.0)
			for j in 9:
				front.draw_rect(Rect2(L.snap(Vector2(x - j * 12.0, y - 3.0)), Vector2(12, 6)), Color(L.C_ACT, al * (1.0 - j / 9.0)))
			L.tc(front, L.f_body, Vector2(HOME.x, HOME.y + SIZE.y * 0.5 + 24.0), "切り口をなぞって切る", 32 if v.table.ph != null else 16, L.BONE)
	for r in rings:
		if r.t < 0.0:
			continue
		var k: float = r.t / 0.6
		var e := 1.0 - pow(1.0 - k, 3.0)
		if k > 0.55 and fmod(k * 30.0, 1.0) < 0.5:
			continue
		BloodView._ring(front, STAR_C, float(r.r) * e, 1.0, 9.0 if k < 0.4 else 6.0, r.col, 1.0)
	if om >= 0:
		_draw_omen()
	if star >= 0:
		_draw_star()
	for q in parts:
		var k: float = q.t / q.l
		var s := maxf(3.0, roundf(float(q.s) * (1.0 - k * 0.7) / 3.0) * 3.0)
		front.draw_rect(Rect2(L.snap(q.p), Vector2(s, s)), Color(q.c, 1.0 if k < 0.7 else (1.0 - k) / 0.3))
	if st == "recap":
		_draw_recap()
	if white > 0.0:
		front.draw_rect(Rect2(-v.position, v.table.sz), Color(1.0, 0.96, 0.9, minf(1.0, white) * 0.75))


func _draw_star() -> void:
	var myth := _star_myth()
	if star_st in ["tease", "tease2"]:
		# 札をかこむ輪：レアは半分、神話は一周とじる
		var len := clampf(float(Lab.val("swap_rare_tease", 1.3)), 0.2, 4.0)
		var k := 0.5 * (1.0 - pow(1.0 - clampf(star_t / _d(len), 0.0, 1.0), 2.0))
		if star_st == "tease2":
			k = 0.5 + 0.5 * clampf(star_t / _d(clampf(float(Lab.val("swap_myth_tease", 1.6)), 0.2, 4.0)), 0.0, 1.0)
		BloodView._ring(front, STAR_C, 426.0, k, 6.0, _star_col(), 0.0, PI)
	elif star_st == "hold" or (star_st == "turn" and bool(v.rev_up[star])):
		# 希少度の名札が、左右から打ちつけられる
		var cid := String(v.rev[star])
		var k := clampf(star_t / 0.16, 0.0, 1.0) if star_st == "hold" else 0.0
		if k <= 0.0:
			return
		var g := (1.0 - k) * 60.0
		var c := Vector2(960.0, 969.0)
		var nm := String(Cards.get_card(cid).name)
		var tag := "%s %s" % [Cards.rarity_mark(cid), Cards.rarity_name(cid)]
		var w := maxf(L.U.tsize(L.f_head, nm, 64).x + 120.0, 480.0) + g * 2.0
		var r := Rect2(L.snap(Vector2(c.x - w * 0.5, c.y - 54.0)), L.snap(Vector2(w, 108.0)))
		L.stair(front, r.grow(6.0), 3.0, 3, L.INK2)
		L.stair(front, r, 3.0, 3, BloodView.DARK if myth else L.INK)
		if L.plate_kind == "frame":
			L._iron(front, r, "U" if myth else "R", 2.0)
		else:
			L.stair_frame(front, r, 3.0, 3, _star_col())
		L.tc_bold(front, L.f_head, c, nm, 64, L.BONE)
		L.col_tag(front, Vector2(960.0, r.position.y - 9.0), tag, 32, _star_col() if not myth else L.BONE)
