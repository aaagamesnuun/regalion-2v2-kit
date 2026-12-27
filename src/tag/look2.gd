extends "res://src/looks/duo.gd"
## 2vs2 の卓の見た目。「二色のドット」（duo）の札・字・演出をそのまま使い、卓まわり（王・相方・敵の手・マナ・案内）だけをここで描く。
## battle は src/tag/table.gd。

const TagCards = preload("res://src/tag/cards.gd")
const Tune = preload("res://src/battle/tune.gd")
const Encore = preload("res://src/tag/ext/encore.gd")
const TagLab = preload("res://src/tag/lab.gd")
const Hints = preload("res://src/tag/hints.gd")      # UI-F：次の手番のマナの見込み（Hints.next_mana）


func _init() -> void:
	super()
	id = "tag"
	title = "二色のドット（2vs2）"
	set_tone(String(TagLab.val("ui_tone", Tone.DEF)))


# ================================================================ 画面の調子（12-25。表は tone.gd）
const Tone = preload("res://src/tag/tone.gd")
const Power = preload("res://src/tag/power_view.gd")      # 場の駒の能力を形で見せる
const CHIGIRI := "res://src/tag/frames/chigiri/%s.png"
var tone := "kon"
var plate_kind := "old"
var _tone_set: Dictionary = Tone.SETS.kon


func set_tone(id: String) -> void:
	tone = id if Tone.has(id) else "kon"
	var t: Dictionary = Tone.SETS[tone]
	_tone_set = t
	plate_kind = String(t.plate)
	INK = Color(String(t.ink))
	INK2 = Color(String(t.ink2))
	BONE = Color(String(t.bone))
	BONE_SOFT = Color(BONE, 0.6 if tone == "kon" else 0.68)
	LINE = Color(String(t.line))
	C_ATK = Color(String(t.atk))
	C_HP = Color(String(t.hp))
	C_HP_L = Color(String(t.hp_l))
	C_MANA = Color(String(t.mana))
	C_ACT = Color(String(t.act))
	C_FOE = Color(String(t.foe))
	C_ALLY = Color(String(t.ally))
	for k in pal:
		pal[k] = {"bg": INK, "panel": INK, "panel2": INK2, "text_dim": BONE_SOFT, "ink": INK2}.get(k, BONE)
	seat_cols = [BONE, BONE, BONE, BONE, BONE]
	if _shader != null:
		_shader.code = card_shader_code()
	_bg_tone()


func make_bg(parent: Node) -> void:
	super(parent)
	_bg_tone()


## 札のシェーダーの中の紺と骨色（使えない札の点線・絵を二色へ寄せる所・当たった瞬間）も、調子の色にする。
func _tone_code(code: String) -> String:
	if tone == "kon":
		return code
	if plate_kind == "frame":      # 当たった瞬間：色をひっくり返さず、熱した鉄のように白く焼けて戻る（数字の札が青くならない）
		code = code.replace("float f = step(0.34, flash);\n\tc.rgb = mix(c.rgb, bone + ink - c.rgb, f);", "c.rgb = mix(c.rgb * (1.0 + flash * 0.9), vec3(1.0, 0.95, 0.86), flash * flash * 0.86);")
		code = code.replace("float b = max(bit, step(0.34, flash));", "float b = bit;\n\tcol = mix(col * (1.0 + flash * 1.6), vec3(1.0, 0.95, 0.86), flash * flash * 0.86);")
	return code.replace("vec3(0.0392, 0.0510, 0.1686)", "vec3(%.4f, %.4f, %.4f)" % [INK.r, INK.g, INK.b]).replace("vec3(0.9451, 0.9255, 0.8471)", "vec3(%.4f, %.4f, %.4f)" % [BONE.r, BONE.g, BONE.b])


func card_shader_code() -> String:
	return _tone_code(super())


func ink_post_code() -> String:
	return _tone_code(super())


func _bg_tone() -> void:
	if bg == null:
		return
	var m: ShaderMaterial = bg.material
	m.set_shader_parameter("c0", Color(String(_tone_set.g0)))
	m.set_shader_parameter("c1", Color(String(_tone_set.g1)))
	m.set_shader_parameter("c2", Color(String(_tone_set.g2)))
	m.set_shader_parameter("seep_k", float(_tone_set.seep))


## 画面いっぱいの重ね画面（題・LAB など）の地。新しい調子では、卓と同じ地。
func back_col() -> Color:
	return INK2 if plate_kind == "old" else Color(String(_tone_set.g1))


## 卓の板。side＝持ち主の色（今までの調子の線の色）、part＝どの板か（表は tone.gd の map）。戻り値は、字を置いてよい内側。
func plate(ci: CanvasItem, r: Rect2, side: Color, part: String = "sub") -> void:
	if plate_kind == "old":
		frame_box(ci, r, 3.0, 2)
		stair_frame(ci, r, 3.0, 2, side)
		return
	var o := r.grow(PLATE_OUT)
	ci.draw_rect(o.grow(-6.0), INK)
	_iron(ci, o, String((_tone_set.map as Dictionary).get(part, "C")), 2.0)


## 鉄の素材は暗い絵の上で沈むので、PV で見えていた明るさまで上げる（骨はそのまま）。
func iron_tint(k: String) -> Color:
	return Color(1.55, 1.5, 1.5) if plate_kind == "frame" and k != "R" else Color.WHITE


## 大きな板（重ねる画面）。part は plate と同じ。
func board(ci: CanvasItem, r: Rect2, part: String = "sub") -> void:
	if plate_kind == "old":
		frame_box(ci, r, 3.0, 3, INK2)
	else:
		plate(ci, r, LINE, part)


## 枠の箱。札の枠の調子では、大きい板（角を3段欠く物）は太い鉄、中くらいの板は細い鉄の枠。小さい箱は線のまま。
func frame_box(ci: CanvasItem, r: Rect2, s: float, n: int = 2, fill: Color = INK) -> void:
	if plate_kind != "frame" or n < 2 or r.size.x < 200.0 or r.size.y < 90.0:
		super(ci, r, s, n, fill)
		return
	var o := r.grow(PLATE_OUT) if n >= 3 else r
	ci.draw_rect(o.grow(-3.0 if n < 3 else -6.0), INK if fill.a > 0.0 else fill)
	_iron(ci, o, "C", 2.0 if n >= 3 else 1.0)


## 札の枠の素材（契り）を、板の大きさに合わせて貼る。角と留め具はそのまま、辺は伸ばさずに並べる（px＝1ドットの大きさ。2＝PV の開いた札と同じ太さ）。
## 牙（骨の枠）は、r の上へ 12 ドット出る。寸法は frames/chigiri.gd と同じ。
const PLATE_OUT := 6.0      # 枠が太いぶん、板の外へ出す幅（中の字の置き場を今までと同じにする）
static var _iron_tex: Dictionary = {}


func _iron(ci: CanvasItem, r: Rect2, k: String, px: float) -> void:
	if not _iron_tex.has(k):
		_iron_tex[k] = load(CHIGIRI % k) if ResourceLoader.exists(CHIGIRI % k) else null
	var t: Texture2D = _iron_tex[k]
	if t == null:
		stair_frame(ci, r, 3.0, 1, LINE)
		return
	var tint := iron_tint(k)
	if battle.get("ph") == null and ci.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		ci.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST      # ドットの角を立てる（スマホは縮めて写すので、なめらかなまま）
	var side := t.get_size().y - 12.0 - 30.0 - 22.0 - 2.0 - 17.0
	var low: bool = r.size.y < 58.0 * px      # 低い板：横の辺の金具を省いて、角だけにする
	var top := 26.0 if low else 42.0
	var ya := r.position.y - 12.0 * px
	var y0 := ya + top * px
	var y1 := r.end.y - 22.0 * px
	var cx := roundf(r.get_center().x)
	var xl := r.position.x - 2.0 * px
	var xr := r.end.x + 2.0 * px
	for sx in 2:      # 横の辺（角の下に敷く）
		_tile_v(ci, t, Rect2(xl if sx == 0 else r.end.x - 12.0 * px, y0, 14.0 * px, y1 - y0), Rect2(0.0 if sx == 0 else 160.0, 42.0, 14.0, side), px, tint)
	for q in [[ya, 0.0, top, false], [y1, 42.0 + side, 24.0, true]]:
		var y: float = q[0]
		var v: float = q[1]
		var vh: float = q[2]
		var mid: bool = q[3]
		ci.draw_texture_rect_region(t, Rect2(xl, y, 26.0 * px, vh * px), Rect2(0.0, v, 26.0, vh), tint)
		ci.draw_texture_rect_region(t, Rect2(xr - 26.0 * px, y, 26.0 * px, vh * px), Rect2(148.0, v, 26.0, vh), tint)
		var x0 := xl + 26.0 * px
		var x1 := xr - 26.0 * px
		if mid and x1 - x0 > 40.0 * px:      # 下の留め具
			ci.draw_texture_rect_region(t, Rect2(cx - 17.0 * px, y, 34.0 * px, vh * px), Rect2(70.0, v, 34.0, vh), tint)
			_tile_h(ci, t, x0, cx - 17.0 * px, y, Rect2(26.0, v, 44.0, vh), px, tint)
			_tile_h(ci, t, cx + 17.0 * px, x1, y, Rect2(104.0, v, 44.0, vh), px, tint)
		else:
			_tile_h(ci, t, x0, x1, y, Rect2(26.0, v, 44.0, vh), px, tint)


func cta_plate(ci: CanvasItem, r: Rect2, hov: bool) -> void:
	ci.draw_rect(r.grow(-6.0), Color("a3131a") if hov else Color("74090f"))
	_iron(ci, r, "U", 2.0)


func _tile_h(ci: CanvasItem, t: Texture2D, x0: float, x1: float, y: float, src: Rect2, px: float, tint: Color) -> void:
	var x := x0
	while x < x1:
		var w := minf(src.size.x * px, x1 - x)
		ci.draw_texture_rect_region(t, Rect2(x, y, w, src.size.y * px), Rect2(src.position, Vector2(w / px, src.size.y)), tint)
		x += w


func _tile_v(ci: CanvasItem, t: Texture2D, r: Rect2, src: Rect2, px: float, tint: Color) -> void:
	var y := r.position.y
	while y < r.end.y:
		var h := minf(src.size.y * px, r.end.y - y)
		ci.draw_texture_rect_region(t, Rect2(r.position.x, y, r.size.x, h), Rect2(src.position, Vector2(src.size.x, h / px)), tint)
		y += h


# ---------------------------------------------------------------- 場の駒の枠（PV の札と同じ形：枠・絵・下の名前の板）
## 札の枠で描く駒か。
func pv_unit(a) -> bool:
	return plate_kind == "frame" and String(a.mode) == "unit" and unit_tier(a) != null


## 攻撃力・言葉・体力の札の下の辺。今までは駒の下の辺、札の枠では名前の板の上の辺。
func _unit_foot(a, r: Rect2) -> float:
	return unit_tier(a)._g(a, "closed").bar.position.y - _cp(a) + 1.0 if pv_unit(a) else r.end.y


func _unit_frame(a, r: Rect2, win: Rect2) -> void:
	var f = unit_tier(a)
	var k: String = f.rar(a)
	var bar: Rect2 = f._g(a, "closed").bar
	var sea: bool = f.has_method("_name_ink")      # 満潮（frames/shio.gd）だけにある。_seal は血盟の枠にもある：印と縁の色は、赤でなく潮の物
	if k == "M":      # ☀：絵が全面。名前の下だけ暗く、縁は細い赤（満潮は燐光）
		for i in 5:
			var y := bar.position.y - 12.0 + i * 9.0
			a.draw_rect(Rect2(r.position.x, y, r.size.x, minf(9.0, r.end.y - y)), Color(f.DEEP if sea else Color(0.05, 0.005, 0.01), [0.35, 0.6, 0.75, 0.82, 0.86][i]))
		stair_frame(a, r, 2.0, 1, f.GLOW if sea else f.RED)
	else:
		f._ground(a, r, win)
		f._ring(a, k, r, 1.0, [bar.position.y])
	tl(a, f_head, Vector2(bar.position.x + 4.0, roundf(bar.get_center().y)), clip16(name_of(a), bar.size.x - 6.0 - (0.0 if k == "C" else 24.0)), 16, f._name_ink(k) if sea else BONE)
	var c := Vector2(bar.end.x - 12.0, roundf(bar.get_center().y))      # 希少度の印は、名前の板の右の端
	if sea:
		if k != "C":
			f._seal(a, k, c, 1.0)
		return
	match k:
		"U":
			f._drop(a, c, 2.0, f.RED)
		"R":
			f._arc(a, c + Vector2(0, 4), 1.5, true)
		"M":
			f._arc(a, c, 1.5, false)


func tick(_delta: float) -> void:
	pass


func name_of(a) -> String:
	return String(a.card.get("name", ""))


func body_of(a) -> String:
	var t := String(a.card.get("text", ""))
	var cv = battle.get("charm_view") if battle != null else null
	return cv.hand_text(t) if cv != null and String(a.mode) == "hand" and a.mine and battle.hand.has(a) else t


## 火攻めで、文の中のダメージの数が書きかわっている札か（数に色を付ける。frames/base.gd の hot）
func text_hot(a) -> bool:
	return body_of(a) != String(a.card.get("text", ""))


## 二戦の箱：対戦中の閉じた札には、いまの試合で働く行だけを出す（どの文を出すかは ext/encore.gd の text_now）。
func _closed_text(a) -> String:
	var t := super(a)
	return Encore.text_now(battle.g, a.card, t) if battle.line_live() else t


## 二戦の箱：対戦中に開いた札は2行とも出し、いまの試合で働かない行を暗くする。
func _body_cols(a, rows: Array) -> Array:
	var out: Array = []
	if not a.card.has("first") or not battle.line_live():
		return out
	var line := ""
	for r in rows:
		var k: String = Encore.row_line(String(r))
		line = k if k != "" else line
		out.append(BONE if line in ["", Encore.line_now(battle.g)] else BONE_SOFT)
	return out


func art_of(_a) -> Texture2D:
	return null


## 用意：土台（背景）のあと、卓の「対戦の演出」（LAB のつまみ・演出の進行・直前の数手の欄）を用意させる。
func setup(b) -> void:
	super(b)
	if b.has_method("battle_boot"):
		b.battle_boot()


## 手番の帯（col＝そのチームの色）。
func fx_banner(title_s: String, sub: String, col: Color = BONE, more: Dictionary = {}) -> void:
	var it := {"kind": "banner", "title": title_s, "sub": sub, "col": col, "dur": 1.2, "y": battle.mid_y()}
	it.merge(more, true)
	battle.fx_top.add(it)
	if plate_kind == "frame" and not battle.instant and String(TagLab.val("fx_turn", "plate")) == "plate":
		battle.get_tree().create_timer(0.13 / maxf(0.1, float(battle.speed))).timeout.connect(func():
			if is_instance_valid(battle):
				battle.sfx.play("stamp", -4.0, 0.8 if col == C_FOE else 1.0))


func _draw_pieces(ci: CanvasItem, it: Dictionary, k: float, sd: int) -> void:
	var t := float(it.t)
	var tex: Texture2D = it.get("tex")
	var rim: Color = it.rim
	const CRACK := 0.07      # 割れ目だけが白く走る間
	var i := 0
	for e in it.ps:
		i += 1
		var h := U.hash01(sd + i * 7)
		var h2 := U.hash01(sd + i * 19)
		var tt := maxf(0.0, t - CRACK - h * 0.05 - (0.5 - float(e.off.y)) * 0.05)
		var at: Vector2 = e.at + Vector2(float(e.off.x) * 330.0 + (h - 0.5) * 120.0, float(e.off.y) * 150.0 - 90.0 - h2 * 130.0) * tt + Vector2(0, 980.0 * tt * tt)
		var rot := (h2 - 0.5) * 7.0 * tt
		var sc := 1.0 - smoothstep(0.62, 1.0, k) * 0.75
		var x := Transform2D(rot, Vector2(sc, sc), 0.0, at)
		var v: PackedVector2Array = x * (e.v as PackedVector2Array)
		var lit := lerpf(1.9, 1.0, clampf(t / 0.16, 0.0, 1.0)) * lerpf(1.0, 0.35, smoothstep(0.35, 1.0, k))
		var sh := PackedVector2Array()
		for q in v:
			sh.append(q + Vector2(6, 6) * sc)
		if bool(it.get("glass", false)):
			ci.draw_colored_polygon(v, Color(Power.GOLD2 if h > 0.6 else Power.GOLD, lerpf(0.85, 0.3, clampf(t / 0.14, 0.0, 1.0)) * (1.0 - smoothstep(0.6, 1.0, k))))
		else:
			if tt > 0.0:
				ci.draw_colored_polygon(sh, Color(INK2, 0.6))
			if tex == null:
				var sol: Color = it.solid
				ci.draw_colored_polygon(v, Color(sol.r * lit, sol.g * lit, sol.b * lit))
			else:
				ci.draw_polygon(v, PackedColorArray([Color(lit, lit, lit)]), e.uv, tex)
		var crack: Color = Color.WHITE.lerp(INK2 if not it.has("glass") else Power.GOLD2, clampf((t - CRACK * 0.5) / 0.08, 0.0, 1.0))
		for j in v.size():
			var a: Vector2 = v[j]
			var b: Vector2 = v[(j + 1) % v.size()]
			if bool(e.edge[j]):
				ci.draw_line(a, b, INK2, 12.0 * sc)
				ci.draw_line(a, b, Color(rim.r * lit, rim.g * lit, rim.b * lit), 6.0 * sc)
			else:
				ci.draw_line(a, b, crack, 3.0)


## 帯：札と同じ枠の板が、自分たちの番なら下から、敵の番なら上から落ちてきて、卓に当たって止まる。
func draw_banner(ci: CanvasItem, it: Dictionary, k: float) -> void:
	if plate_kind != "frame" or String(TagLab.val("fx_turn", "plate")) != "plate":
		super(ci, it, k)
		return
	_hide_guide(150)
	var t := float(it.t)
	var left := float(it.dur) - t
	var col: Color = it.get("col", BONE)
	var foe: bool = col == C_FOE
	var ttl := String(it.title)
	var sub := String(it.get("sub", ""))
	var fs := int(it.get("tsize", 64))
	var sfs := 32 if U.tsize(f_body, sub, 32).x < 1000.0 else 16
	var w := maxf(maxf(U.tsize(f_head, ttl, fs).x + 180.0, U.tsize(f_body, sub, sfs).x + 150.0), 720.0)
	w = minf(roundf(w / 6.0) * 6.0, float(battle.sz.x) - 60.0)
	var h := 174.0 if sub != "" else 132.0 + maxf(0.0, fs - 64.0)
	var cy := float(it.get("y", battle.mid_y()))
	var from := -1.0 if foe else 1.0
	const IN := 0.13
	const OUT := 0.12
	var y := 0.0
	if t < IN:
		var q := t / IN
		y = from * 330.0 * (1.0 - q * q)
	elif t < IN + 0.16:      # 当たって、少しはね返る
		y = from * 15.0 * sin((t - IN) / 0.16 * PI)
	elif left < OUT:
		var q2 := 1.0 - left / OUT
		y = -from * 240.0 * q2 * q2
	var al := clampf(t / 0.06, 0.0, 1.0) * clampf(left / OUT, 0.0, 1.0)
	var r := Rect2(snap(Vector2(battle.sz.x * 0.5 - w * 0.5, cy - h * 0.5 + y)), Vector2(w, h))
	if t >= IN and t < IN + 0.22:      # 当たった所から、左右へ走る線
		var q3 := (t - IN) / 0.22
		var ln := roundf(90.0 + 420.0 * q3)
		for sx in [-1.0, 1.0]:
			var x0: float = r.get_center().x + sx * (w * 0.5 + 24.0 + 300.0 * q3)
			ci.draw_rect(Rect2(snap(Vector2(x0 if sx > 0 else x0 - ln * (1.0 - q3), cy - 3.0)), Vector2(roundf(ln * (1.0 - q3) / 3.0) * 3.0, 6.0)), col)
	if al < 0.35:
		return
	ci.draw_rect(Rect2(r.position + Vector2(9, 12), r.size), Color(INK2, 0.7))
	ci.draw_rect(r.grow(-3.0), INK2 if not foe else Color("24060a"))
	_iron(ci, r, "U" if foe else "R", 2.0)
	var c := r.get_center()
	var hot := clampf(1.0 - (t - IN) / 0.2, 0.0, 1.0) if t >= IN else 0.0
	tc_bold(ci, f_head, c + Vector2(0, -24.0 if sub != "" else 0.0), ttl, fs, col.lerp(Color.WHITE, hot * 0.8))
	if sub != "":
		tc(ci, f_body, c + Vector2(0, 42.0), sub, sfs, BONE)


# ================================================================ 演出の部品（出来事の再生 src/battle/stage.gd から呼ばれる）
## 当たった所の火花（四角のかけらと短い線）。
func hit_spark(pos: Vector2, n: int) -> void:
	var m := minf(float(n), 8.0)
	battle.fx.add({"kind": "burst", "pos": pos, "col": BONE, "n": 8 + int(m) * 2, "r": 54.0 + m * 10.0, "dur": 0.4})
	battle.fx.add({"kind": "lines", "pos": pos, "col": BONE, "n": 9, "r0": 30.0, "r": 64.0, "len": 26.0 + m * 3.0, "dur": 0.24})


## 色つきの名前の札がぽんと出る（条件つきの効果が乗った＝緑／だれの札か＝そのチームの色）。
## style＝""（色の板に紺の字）｜"line"（紺の板に色の細い線と字）｜"dash"（紺の板に色の点線と字）。
func ctag_fx(pos: Vector2, text: String, col: Color, size: int = 32, dur: float = 0.9, style: String = "") -> void:
	battle.fx.add({"kind": "ctag", "pos": pos, "text": text, "col": col, "size": size, "dur": dur, "style": style})


func who_fx(pos: Vector2, who: String, seat: int) -> void:
	ctag_fx(pos, who, C_ALLY if seat < 2 else C_FOE, 16, 1.15)


## 駒が落ちて止まった瞬間：細い輪・足もとの土ぼこり・絵が粗い升目から現れる。
func land_fx(a, at: Vector2) -> void:
	a.art_mosaic(16, 0, 0.4)
	power_land(a)
	var s: Vector2 = a.size()
	battle.fx.add({"kind": "landring", "rect": Rect2(at - s * 0.5, s), "col": BONE, "dur": 0.34})
	battle.fx_low.add({"kind": "dust", "pos": at + Vector2(0, s.y * 0.46), "col": BONE, "dur": 0.42})


## 効果が働いた駒：細い輪が1つ。
func pulse_fx(a) -> void:
	var s: Vector2 = a.size()
	battle.fx.add({"kind": "landring", "rect": Rect2(a.position - s * 0.5, s), "col": BONE, "grow": 15.0, "dur": 0.3})


## 倒れた駒の「倒れたとき」：倒れた所に、点線の札の形が一瞬（ここから効果の線が出る）。
func ghost_fx(at: Vector2, seat: int) -> void:
	var w: float = battle.row_w(0 if seat < 2 else 1)
	var s := Vector2(w, w * 1.4)
	battle.fx.add({"kind": "landring", "rect": Rect2(at - s * 0.5, s), "col": C_ALLY if seat < 2 else C_FOE, "grow": 9.0, "dash": true, "dur": 0.45})


## 倒れる：白く抜けた札が、大きなかけらに割れて落ちる。
func crumble_fx(a) -> void:
	var s: Vector2 = a.size() * a.scale.x
	var cols: Array = [BONE, BONE, BONE]
	for c in ink_palette(a, 6):
		if (c as Color).get_luminance() > 0.2:
			cols.append(c)
	var pc := _pieces_of(a)
	if not pc.is_empty():
		battle.fx.add(pc)
		battle.fx_low.add({"kind": "dust", "pos": a.position + Vector2(0, s.y * 0.46), "col": Color("8a8486"), "dur": 0.5})
		return
	battle.fx.add({"kind": "shards", "rect": Rect2(a.position - s * 0.5, s), "cols": cols, "nx": 4, "ny": 5, "dur": 0.62})


## 倒れた駒そのものの絵を、鉄の枠ごと不ぞろいに割る（12-25）。塗りの絵のときだけ。ほかは今までの四角のかけら。
func _pieces_of(a) -> Dictionary:
	if plate_kind != "frame" or String(TagLab.val("fx_break", "art")) != "art" or a.art == null or not a.ink() or not a.art.paint():
		return {}
	var s: Vector2 = a.size()
	var sc: float = a.scale.x
	var m: ShaderMaterial = a.art.mat
	var ac: Vector2 = m.get_shader_parameter("art_c")
	var asz: Vector2 = m.get_shader_parameter("art_size")
	var auv: Vector2 = m.get_shader_parameter("art_uv")
	var out := _split_up(s, 3, 4, a.position, sc, auv, asz, ac)
	var rim := Color("8f8a8c")
	match String(TagCards.rarity(String(a.cid))):
		"U":
			rim = Color("a0262c")
		"R", "M":
			rim = Color("d9b36a")
	out.merge({"kind": "pieces", "tex": a.art.sheet.col, "rim": rim, "dur": 0.78})
	return out


## 四角 s を、割れ目の点をずらして nx×ny に割る（三角も混ぜる）。at＝まんなか、sc＝大きさ、auv・asz・ac＝絵の写し方。
func _split_up(s: Vector2, nx: int, ny: int, at: Vector2, sc: float, auv: Vector2, asz: Vector2, ac: Vector2) -> Dictionary:
	var sd := randi() % 100000
	var pt: Array = []      # 割れ目の交わる点（内側だけ、ずらす）
	for gy in ny + 1:
		for gx in nx + 1:
			var q := Vector2(float(gx) / nx, float(gy) / ny)
			var i := gy * 7 + gx
			if gx > 0 and gx < nx:
				q.x += (U.hash01(sd + i * 3) - 0.5) * 0.72 / nx
			if gy > 0 and gy < ny:
				q.y += (U.hash01(sd + i * 5 + 1) - 0.5) * 0.72 / ny
			pt.append((q - Vector2(0.5, 0.5)) * s)
	var list: Array = []
	for gy in ny:
		for gx in nx:
			var i0 := gy * (nx + 1) + gx
			var c := [pt[i0], pt[i0 + 1], pt[i0 + nx + 2], pt[i0 + nx + 1]]
			var out := [gy == 0, gx == nx - 1, gy == ny - 1, gx == 0]      # 札の外の縁に当たる辺＝枠が付く
			var h := U.hash01(sd + gx * 13 + gy * 31)
			if h < 0.34:
				list.append([c, out])
			elif h < 0.67:
				list.append([[c[0], c[1], c[2]], [out[0], out[1], false]])
				list.append([[c[0], c[2], c[3]], [false, out[2], out[3]]])
			else:
				list.append([[c[0], c[1], c[3]], [out[0], false, out[3]]])
				list.append([[c[1], c[2], c[3]], [out[1], out[2], false]])
	var ps: Array = []
	for e in list:
		var mid := Vector2.ZERO
		for q in e[0]:
			mid += q
		mid /= float((e[0] as Array).size())
		var v := PackedVector2Array()
		var uv := PackedVector2Array()
		for q in e[0]:
			v.append((q - mid) * sc)
			uv.append((auv + (q - ac) / asz).clamp(Vector2.ZERO, Vector2.ONE))
		ps.append({"v": v, "uv": uv, "at": at + mid * sc, "off": mid / s, "edge": e[1]})
	return {"ps": ps, "seed": sd}


## とどめ：王の板が割れて落ちる。
func king_break_fx(r: Rect2) -> void:
	var c := r.get_center()
	if plate_kind == "frame":      # 王の板が、骨の縁ごと割れて落ちる
		var pc := _split_up(r.size, 6, 3, r.get_center(), 1.0, Vector2.ZERO, Vector2.ONE, Vector2.ZERO)
		pc.merge({"kind": "pieces", "solid": Color("6e141a"), "rim": Color("e6c98f"), "dur": 1.2})
		battle.fx.add(pc)
	else:
		battle.fx.add({"kind": "shards", "rect": r, "cols": [BONE, BONE, C_HP], "nx": 7, "ny": 3, "dur": 0.9})
	battle.fx.add({"kind": "rays", "pos": c, "col": BONE, "r": 300.0, "dur": 0.6})
	battle.fx.add({"kind": "burst", "pos": c, "col": BONE, "n": 28, "r": 220.0, "dur": 0.7})


## 強化・弱体：動いたぶんの数字が、攻撃力（琥珀）と体力（赤）の札の上へ上がる。
func delta_fx(a, da: int, dh: int) -> void:
	var s: Vector2 = a.size()
	if da != 0:
		battle.fx.add({"kind": "hop", "pos": a.position + Vector2(-s.x * 0.5 + 30.0, s.y * 0.5 - 66.0), "text": "%+d" % da, "rise": true, "c": 3.0, "plate": C_ATK, "fg": INK2, "dur": 0.7})
	if dh != 0:
		battle.fx.add({"kind": "hop", "pos": a.position + Vector2(s.x * 0.5 - 30.0, s.y * 0.5 - 66.0), "text": "%+d" % dh, "rise": true, "c": 3.0, "plate": C_HP, "fg": BONE, "dur": 0.7})


## 言葉を得た：小札が飛んできて、並ぶ所へ収まる。
func chip_fly_fx(a, k: String, from: Vector2, dur: float) -> void:
	battle.fx.add({"kind": "chipfly", "pos": from, "to": a.position + _chip_slot(a, k), "text": _chip_glyph(k), "dur": dur})


## 演出の絵（土台 duo に無いものだけ。ほかは土台へ）。
func draw_fx(ci: CanvasItem, it: Dictionary) -> void:
	var k := float(it.t) / float(it.dur)
	var p: Vector2 = it.get("pos", Vector2.ZERO)
	var col: Color = it.get("col", BONE)
	var sd := int(it.seed)
	match String(it.kind):
		"hop":
			# 数字の札：当たった所から跳ねて落ち、小さく1回はずんで止まり、点滅して消える（rise＝下から上がる：回復・強化）
			# hold＝当たりの止めの間は、出た所で大きいまま止まる。unit＝その駒に付いて動く（off＝駒からのずれ）
			var hold := float(it.get("hold", 0.0))
			var on_r := Rect2()      # 付いている駒の四角（数字の中心は、この内側に留める＝跳ねても隣の駒へ移らない）
			if it.has("unit"):
				var ua = it.unit
				if ua != null and is_instance_valid(ua) and not bool(ua.gone):
					p = (ua.position as Vector2) + (it.off as Vector2)
					it["pos"] = p
					var us: Vector2 = ua.size() * ua.scale
					on_r = Rect2((ua.position as Vector2) - us * 0.5, us).grow(-24.0)
			var t := maxf(0.0, float(it.t) - hold)
			var kh := t / maxf(0.01, float(it.dur) - hold)
			if kh > 0.8 and fmod(kh * 24.0, 1.0) < 0.5:
				return
			var c := float(it.get("c", 5.0))
			var q := p
			if bool(it.get("rise", false)):
				q = p + Vector2(0, 30.0 * pow(1.0 - minf(1.0, t / 0.3), 3.0))
			else:
				var vy := float(it.get("vy", 420.0))
				var gr := 2600.0
				var fl := float(it.get("floor", 26.0))
				var t_land := (vy + sqrt(vy * vy + 2.0 * gr * fl)) / gr
				var tt := minf(t, t_land)
				q = p + Vector2(float(it.get("vx", 0.0)) * tt, -vy * tt + 0.5 * gr * tt * tt)
				var tb := (t - t_land) / 0.14
				if tb > 0.0 and tb < 1.0:
					q.y -= 36.0 * tb * (1.0 - tb)
				if t < 0.07:
					c += 1.0
			var heal := bool(it.get("heal", false))
			var plate: Color = it.get("plate", BONE if heal else C_HP)
			var fg: Color = it.get("fg", C_HP if heal else BONE)
			var txt := String(it.text)
			var ns := pnum_size(txt, c) + Vector2(c * 4.0, c * 4.0)
			if on_r.size.x > 0.0 and on_r.size.y > 0.0:
				q = Vector2(clampf(q.x, on_r.position.x, on_r.end.x), clampf(q.y, on_r.position.y, on_r.end.y))
			q = snap(q)
			q.x = clampf(q.x, ns.x * 0.5 + 6.0, battle.sz.x - ns.x * 0.5 - 6.0)
			q.y = clampf(q.y, ns.y * 0.5 + 6.0, battle.sz.y - ns.y * 0.5 - 6.0)
			var nr := Rect2(q - ns * 0.5, ns)
			stair(ci, nr.grow(3.0), 3.0, 1, INK2)
			stair(ci, nr, 3.0, 1, plate)
			pnum(ci, q, txt, c, fg)
		"shot":
			# 対象へ走る線：四角の列が先へ伸び、うしろから消えていく。着いた所に小さな枠が開く
			var to: Vector2 = it.to
			var ln := p.distance_to(to)
			if ln < 1.0:
				return
			var dir := (to - p) / ln
			var head := clampf(k / 0.55, 0.0, 1.0) * ln
			var d := clampf((k - 0.3) / 0.6, 0.0, 1.0) * ln
			while d <= head:
				var q2 := snap(p + dir * d)
				ci.draw_rect(Rect2(q2 - Vector2(4.5, 4.5), Vector2(9, 9)), INK2)
				ci.draw_rect(Rect2(q2 - Vector2(3, 3), Vector2(6, 6)), col)
				d += 12.0
			if k >= 0.55:
				var g2 := 9.0 + floorf((k - 0.55) / 0.45 * 4.0) * 6.0
				stair_frame(ci, Rect2(snap(to) - Vector2(g2, g2), Vector2(g2, g2) * 2.0), 3.0, 1, col)
		"wire":
			# 細い線：出どころから先へ伸び、少し残って、まばらになって消える
			var to2: Vector2 = it.to
			var ln2 := p.distance_to(to2)
			if ln2 < 1.0:
				return
			var dir2 := (to2 - p) / ln2
			var reach := clampf(k / 0.3, 0.0, 1.0) * ln2
			var step := 6.0 if bool(it.get("thick", false)) else 9.0
			var thin := k > 0.72
			var d2 := 0.0
			var i2 := 0
			while d2 <= reach:
				if not (thin and i2 % 2 == 1):
					var q3 := snap(p + dir2 * d2, 1.0)
					ci.draw_rect(Rect2(q3 - Vector2(2.5, 2.5), Vector2(5, 5)), INK2)
					ci.draw_rect(Rect2(q3 - Vector2(1.5, 1.5), Vector2(3, 3)), col)
				d2 += step
				i2 += 1
			if reach >= ln2 and not thin:
				var q4 := snap(to2)
				ci.draw_rect(Rect2(q4 - Vector2(6, 6), Vector2(12, 12)), INK2)
				ci.draw_rect(Rect2(q4 - Vector2(4.5, 4.5), Vector2(9, 9)), col)
		"landring":
			# 細い輪：札の形の枠が、段を踏んで外へ広がり、点線になって消える
			var rr: Rect2 = it.rect
			var gmax := float(it.get("grow", 27.0))
			var gg := floorf((1.0 - pow(1.0 - k, 2.0)) * gmax / 3.0) * 3.0 + 3.0
			var r1 := Rect2(snap(rr.position), snap(rr.size)).grow(gg)
			if bool(it.get("dash", false)) or k > 0.6:
				dash_rect(ci, r1, 3.0, 6.0, 6.0, col)
			else:
				stair_frame(ci, r1, 3.0, 1, col)
		"chipfly":
			# 言葉の小札が飛んでくる
			var to3: Vector2 = it.to
			_chip_draw(ci, snap(p.lerp(to3, k * k)), String(it.text), "kw", 36.0, 3.0, 3.0 if k < 0.6 else 0.0)
		"pieces":
			_draw_pieces(ci, it, k, sd)
		"shards":
			# 割れて落ちる：大きなかけらが、下の段から少しずつずれて落ちていく（段を踏んで小さくなる）
			var sr: Rect2 = it.rect
			var nx := int(it.get("nx", 4))
			var ny := int(it.get("ny", 5))
			var cols: Array = it.get("cols", [BONE])
			var cw := sr.size.x / nx
			var ch := sr.size.y / ny
			var t2 := float(it.t)
			var mid := sr.get_center()
			for gx in nx:
				for gy in ny:
					var idx := gx * ny + gy
					if k > 0.82 and idx % 2 == 0:
						continue
					var home := sr.position + Vector2((gx + 0.5) * cw, (gy + 0.5) * ch)
					var tt2 := t2 - U.hash01(sd + idx * 5) * 0.07 - (ny - 1 - gy) * 0.014
					var q5 := home
					var sc := 1.0
					if tt2 > 0.0:
						var vx := (home.x - mid.x) / maxf(1.0, sr.size.x) * 260.0 + (U.hash01(sd + idx * 11) - 0.5) * 120.0
						var vy2 := -60.0 - U.hash01(sd + idx * 17) * 150.0
						q5 = home + Vector2(vx * tt2, vy2 * tt2 + 950.0 * tt2 * tt2)
						sc = 0.84 if k < 0.45 else (0.56 if k < 0.75 else 0.28)
					var ps := Vector2(maxf(3.0, roundf(cw * sc / 3.0) * 3.0), maxf(3.0, roundf(ch * sc / 3.0) * 3.0))
					var pr := Rect2(snap(q5 - ps * 0.5), ps)
					# 色はかけらごとにばらす（番号の順に回すと、横の縞の壁に見えた）
					var pc: Color = cols[int(U.hash01(sd + idx * 29) * cols.size()) % cols.size()]
					if ps.x > 9.0 and ps.y > 9.0:
						ci.draw_rect(pr, INK2)
						ci.draw_rect(pr.grow(-3.0), pc)
					else:
						ci.draw_rect(pr, pc)
		"ctag":
			# 色つきの名前の札がぽんと出て、点滅して消える
			if k > 0.82 and fmod(k * 24.0, 1.0) < 0.5:
				return
			var fs := _snap_font(int(it.get("size", 32)))
			var txt2 := String(it.text)
			var tsz := Vector2(U.tsize(f_head, txt2, fs).x + 18.0, fs + 9.0)
			var c0 := snap(Vector2(clampf(p.x, tsz.x * 0.5 + 9.0, battle.sz.x - tsz.x * 0.5 - 9.0), maxf(p.y, tsz.y * 0.5 + 9.0)))
			var cr := Rect2(c0 - tsz * 0.5, tsz).grow(3.0 if k < 0.07 else 0.0)
			stair(ci, cr.grow(3.0), 3.0, 1, INK2)
			match String(it.get("style", "")):
				"line":
					stair(ci, cr, 3.0, 1, INK)
					stair_frame(ci, cr, 3.0, 1, col)
					tc(ci, f_head, cr.get_center(), txt2, fs, col)
				"dash":
					stair(ci, cr, 3.0, 1, INK)
					dash_rect(ci, cr, 3.0, 6.0, 6.0, col)
					tc(ci, f_head, cr.get_center(), txt2, fs, col)
				_:
					stair(ci, cr, 3.0, 1, col)
					tc(ci, f_head, cr.get_center(), txt2, fs, INK2)
		_:
			var cv = battle.get("charm_view")
			if cv != null and cv.draw_fx(ci, it):
				return
			var nv = battle.get("night")
			var mv = battle.get("mitori")
			if mv != null and mv.draw_fx(ci, it):
				return
			var bv = battle.get("blood")
			if bv != null and bv.draw_fx(ci, it):
				return
			if nv == null or not nv.draw_fx(ci, it):
				super(ci, it)


# ================================================================ 色
## 土台は紺と骨色のまま。意味のある所にだけ色を置く：攻撃力＝琥珀／体力・敵＝赤／マナ・コスト・味方＝水色／いま動かせる＝緑。
static var C_ATK := Color("f5b942")
static var C_HP := Color("e5484d")
static var C_HP_L := Color("ff9a8f")
static var C_MANA := Color("4cc9f0")
## マナの三色：青＝自分だけ・白＝二人で共有・赤＝相方だけ。LAB「マナの色」で前の水色に戻る。
const MANA_IDS := ["rwb", "one"]
const MANA_NAMES := ["赤・白・青（相方・共有・自分）", "今まで（水色）"]
const C_MANA_OWN := Color("3d94ff")
const C_MANA_SHARE := Color("fbf8f0")
const C_MANA_MATE := Color("ff4545")


static func mana_rwb() -> bool:
	return String(TagLab.val("mana_col", MANA_IDS[0])) == "rwb"


## マナの色。who＝"own"（自分だけ）｜"share"（共有）｜"mate"（相方だけ）。
static func mana_col(who: String) -> Color:
	if not mana_rwb():
		return C_MANA
	return {"own": C_MANA_OWN, "mate": C_MANA_MATE}.get(who, C_MANA_SHARE)
static var C_ACT := Color("7be36b")
static var C_FOE := Color("ff6b6b")
static var C_ALLY := Color("4cc9f0")
## 手がかりの小札（UI-F の攻撃先の一言・出せない理由、kwfx の good／warn）の色と線は、ここ1か所：[色, 点線か]。
## astra r2（12-17）：00-common のまま＝得になる一言は緑の実線、注意・狙えない理由は琥珀の点線。色と線の形の両方で分ける。
const HINT_STYLE := {"good": ["act", false], "warn": ["atk", true]}


func hint_style(style: String) -> Array:
	var h: Array = HINT_STYLE.get(style, HINT_STYLE.warn)
	return [C_ACT if String(h[0]) == "act" else C_ATK, h[1]]


## 手がかりの小札（紺の板に、色の細い線か点線と同じ色の字。kwfx の "line"・"dash" の小札と同じ形）。c＝真ん中。
func note_tag(ci: CanvasItem, c: Vector2, text: String, style: String, fs: int = 16, s: float = 3.0) -> Rect2:
	var hs := hint_style(style)
	return line_tag(ci, c, text, hs[0], bool(hs[1]), fs, s)


func line_tag(ci: CanvasItem, c: Vector2, text: String, col: Color, dashed: bool, fs: int = 16, s: float = 3.0) -> Rect2:
	var tsz := Vector2(U.tsize(f_head, text, fs).x + s * 6.0, fs + s * 3.0)
	var r := Rect2(snap(c - tsz * 0.5, s), snap(tsz, s))
	stair(ci, r.grow(s), s, 1, INK2)
	stair(ci, r, s, 1, INK)
	if dashed:
		dash_rect(ci, r, s, s * 2.0, s * 2.0, col)
	else:
		stair_frame(ci, r, s, 1, col)
	tc(ci, f_head, r.get_center(), text, fs, col)
	return r


## UI-F：その駒・王に出す攻撃先の一言 {text, style}（卓の hints が無い・選んでいないときは {}）。
func _hint_note(a) -> Dictionary:
	var cv = battle.get("charm_view")
	if cv != null and cv.armed():
		return cv.note_for(a)      # チャームの使い道を選んでいる間：その駒がどうなるか
	var h = battle.get("hints")
	return h.note_for(a) if h != null else {}


func _hint_king(team: int) -> Dictionary:
	var cv = battle.get("charm_view")
	if cv != null and cv.armed():
		return cv.king_note(team)
	var h = battle.get("hints")
	return h.king_note(team) if h != null else {}


## UI-F：王への攻撃先の一言・狙えない理由（「奇襲：この手番は駒だけ」など）。狙える王なら「王を攻撃」の代わり、狙えない王なら理由。
## 卓の lay_top で、矢のあとに1回だけ描く（astra r3：矢の点線と × が上に重ならない。割りこみの板は z が上なので、その下になる）。
## 場所は王の板の下の辺のまんなか（王のライフの数字には掛からない）。
func draw_king_note(ci: CanvasItem) -> void:
	if battle.v.is_empty():
		return
	for team in 2:
		var kn := _hint_king(team)
		if not kn.is_empty():
			var r: Rect2 = battle.king_rect(team)
			note_tag(ci, Vector2(r.get_center().x, r.end.y), String(kn.text), String(kn.get("style", "warn")))


## 王の板の王冠の真ん中（_king と同じ所）。
func crown_at(team: int) -> Vector2:
	var r: Rect2 = battle.king_rect(team)
	return Vector2(r.position.x + 54.0, r.get_center().y)


## UI-F（astra r3）：狙えない王に矢を重ねたら、点線は王の枠の外で止め、×は王冠の上に（王のライフ・名前・理由の小札を隠さない）。
## 判定は指した所のまま（卓の _aim_at・hints.hover_target）。描く矢だけ、行き先を王冠にして、王の枠の中には点を打たない。
func draw_arrow(ci: CanvasItem, ar: Dictionary) -> void:
	if not bool(ar.get("ok", true)) and ar.has("to"):
		for team in 2:
			var kr: Rect2 = battle.king_rect(team)
			if kr.grow(24.0).has_point(ar.to):
				var ar2 := ar.duplicate()
				ar2["to"] = crown_at(team)
				ar2["stop"] = kr.grow(12.0)
				_crown_dim(ci, team)
				super.draw_arrow(ci, ar2)
				return
	super.draw_arrow(ci, ar)


## 狙えない王の王冠：同じ骨色の×が王冠の粒に紛れて「市松の四角」に見えたので、王冠をいったん消して薄く描き直し、×をその上に置く。
func _crown_dim(ci: CanvasItem, team: int) -> void:
	var c := crown_at(team)
	var sz := Vector2(String(CROWN_PIX[0]).length(), CROWN_PIX.size()) * 4.0
	ci.draw_rect(Rect2(c - sz * 0.5, sz), INK)
	_crown_pix(ci, c, 4.0, 0.3, false, true)


func _arrow_avoid(ar: Dictionary) -> Array:
	var out: Array = super._arrow_avoid(ar)
	if ar.has("stop"):
		out.append(ar.stop)      # 狙えない王：枠の中に点を打たない（点線は枠で止まる）
	return out


## 色つきの小さな札（色の板に紺の字）。
func col_tag(ci: CanvasItem, c: Vector2, text: String, fs: int, col: Color, s: float = 3.0) -> Rect2:
	var tw := U.tsize(f_head, text, fs).x + s * 6.0
	var r := Rect2(snap(c - Vector2(tw, fs + s * 3.0) * 0.5, s), snap(Vector2(tw, fs + s * 3.0), s))
	stair(ci, r.grow(s), s, 1, INK2)
	stair(ci, r, s, 1, col)
	tc(ci, f_head, r.get_center(), text, fs, INK2)
	return r


## 数字の札。攻撃力＝琥珀の剣先（右下が欠けた五角形）に紺の数字／体力＝赤い丸みの板に骨色の数字／コスト＝水色の板に紺の数字。
## 傷ついた体力（inv）は、赤い枠だけになって数字が赤く光る。どれも紺の縁で絵から浮かせる。
func tag(ci: CanvasItem, c: Vector2, text: String, cp: float, dc: float, kind: String, inv: bool = false, up: bool = false, rot: float = 0.0) -> void:
	if not (kind in ["atk", "hp", "cost"]):
		super(ci, c, text, cp, dc, kind, inv, up, rot)
		return
	var sz := tag_size(text, cp, dc, kind)
	if rot != 0.0:
		ci.draw_set_transform(c, rot, Vector2.ONE)
		c = Vector2.ZERO
	var r := Rect2(c - sz * 0.5, sz)
	var dcen := c
	if kind == "atk":
		var k := roundf(minf(sz.x, sz.y) * 0.42 / cp) * cp
		var o := r.grow(cp)
		U.fill(ci, PackedVector2Array([o.position, Vector2(o.end.x, o.position.y), Vector2(o.end.x, o.end.y - k), Vector2(o.end.x - k, o.end.y), Vector2(o.position.x, o.end.y)]), INK2)
		U.fill(ci, PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y - k), Vector2(r.end.x - k, r.end.y), Vector2(r.position.x, r.end.y)]), C_ATK)
		dcen = c + Vector2(-cp, 0)
		pnum(ci, dcen, text, dc, INK2)
	elif kind == "hp":
		stair(ci, r.grow(cp), cp, 2, INK2)
		stair(ci, r, cp, 2, C_HP)
		if inv:
			stair(ci, r.grow(-cp), cp, 2, INK2)
			pnum(ci, dcen, text, dc, C_HP_L)
		else:
			pnum(ci, dcen, text, dc, BONE)
	else:
		stair(ci, r.grow(cp), cp, 1, INK2)
		stair(ci, r, cp, 1, C_MANA)
		pnum(ci, dcen, text, dc, INK2)
	if up:
		var tp := Vector2(r.end.x - cp, r.position.y - cp * 2.0)
		for i in 3:
			var wv := cp * float(1 + i * 2)
			ci.draw_rect(Rect2(tp.x - wv * 0.5 - cp, tp.y + i * cp - cp, wv + cp * 2.0, cp * 3.0), INK2)
		for i in 3:
			var wv2 := cp * float(1 + i * 2)
			ci.draw_rect(Rect2(tp.x - wv2 * 0.5, tp.y + i * cp, wv2, cp), C_ACT)
	if rot != 0.0:
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------------------------------------------------------- 場の能力の形（部品は power_view.gd）
func shapes_on() -> bool:
	return String(TagLab.val("unit_power", Power.DEF)) == "shape"


## 駒に形で出す能力 {言葉: 1}。使い終わった不屈は入らない（殻が割れて、もう無い）。
func _powers(a) -> Dictionary:
	var out := {}
	if String(a.mode) != "unit" or a.face_down or not shapes_on():
		return out
	var hide := String(a.fxv.get("chip_hide", ""))
	for q in _chip_keys(a):
		if Power.SHAPES.has(String(q[0])) and String(q[1]) != "used" and String(q[0]) != hide:
			out[String(q[0])] = 1
	return out


## 形の跳ね {言葉: 1→0}：出た瞬間（pw）は全部、言葉を得た・使った瞬間は、その言葉だけ。
func _power_pops(a, keys: Dictionary) -> Dictionary:
	var out := {}
	var pw := float(a.fxv.get("pw", 0.0))
	var k := String(a.fxv.get("chip_k", ""))
	for q in keys:
		out[q] = maxf(pw * pw, float(a.fxv.get("chip_pop", 0.0)) if String(q) == k else 0.0)
	return out


## 札のすぐ後ろの層（影と同じ所）。盾は札より大きいので、まわりに見える。
func draw_card_shadow(ci: CanvasItem, a) -> void:
	super(ci, a)
	if String(a.mode) != "unit":
		return
	var keys := _powers(a)
	if keys.has("guard"):
		Power.under(ci, a, _cp(a), float(_power_pops(a, keys).guard))


## 能力のある駒が場に着いた：形が外から締まる。音はいちばん強い1つだけ。
const POWER_SFX := [["guard", "metal", -7.0, 0.8], ["tough", "chime", -9.0, 1.0], ["drain", "bite", -7.0, 1.0], ["charge", "blade", -9.0, 1.1], ["fly", "wing", -7.0, 1.0], ["poison", "bubble", -8.0, 1.0], ["twin", "blade", -9.0, 1.3], ["rush", "blade", -9.0, 1.2]]


func power_land(a) -> void:
	var keys := _powers(a)
	keys.erase("_sick")
	if keys.is_empty() or battle.instant:
		return
	a.fx_run("pw", 1.0, 0.0, 0.3)
	power_sound(keys)


func power_sound(keys: Dictionary) -> void:
	for q in POWER_SFX:
		if keys.has(q[0]):
			battle.sfx.play_act(String(q[1]), float(q[2]), float(q[3]))
			return


## 不屈を使った：金の殻が割れて飛ぶ。
func shell_break(a) -> void:
	if not shapes_on() or battle.instant:
		return
	var s: Vector2 = a.size()
	var pc := _pieces_of(a)
	if not pc.is_empty():      # 殻は薄い金のガラス：割れても、下の札が見えている
		pc.merge({"glass": true, "rim": Power.GOLD, "dur": 0.7}, true)
		battle.fx.add(pc)
	else:
		battle.fx.add({"kind": "shards", "rect": Rect2(a.position - s * 0.5, s).grow(6.0), "cols": [Power.GOLD, Power.GOLD, Power.GOLD2, BONE], "nx": 5, "ny": 6, "dur": 0.55})
	battle.fx.add({"kind": "landring", "rect": Rect2(a.position - s * 0.5, s), "col": Power.GOLD, "grow": 24.0, "dur": 0.32})
	battle.sfx.play_act("glass", -4.0, 1.0)


## 札の縁：いま動かせる駒・出せる手札は緑／対象は琥珀。ほかは土台のまま。
func draw_card_rim(ci: CanvasItem, a) -> void:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	var pk := _powers(a)
	if pk.has("guard") or pk.has("tough"):      # 盾・殻の外まわりに出す
		r = r.grow(cp * (4.0 if pk.has("guard") else 2.0))
	match String(a.hl):
		"ready":
			if String(a.mode) == "unit":
				var g := cp * 2.0
				var o := r.grow(g)
				var arm := roundf(a.w * 0.2)
				for sx in [-1.0, 1.0]:
					for sy in [-1.0, 1.0]:
						var cx: float = o.position.x if sx < 0 else o.end.x - cp * 2.0
						var cy: float = o.position.y if sy < 0 else o.end.y - cp * 2.0
						var hx: float = cx if sx < 0 else cx - arm + cp * 2.0
						var vy: float = cy if sy < 0 else cy - arm + cp * 2.0
						ci.draw_rect(Rect2(hx, cy, arm, cp * 2.0), C_ACT)
						ci.draw_rect(Rect2(cx, vy, cp * 2.0, arm), C_ACT)
			else:
				stair_frame(ci, r.grow(cp * 2.0), cp, 1, C_ACT)
		"target":
			# 「対象」の札は、駒の中（名前の帯のすぐ下）に出す（_draw_unit）。外へ出すと、上の席の字や まんなかの線の札に掛かる
			stair_frame(ci, r.grow(cp * 2.0), cp, 1, C_ATK)
			dash_rect(ci, r.grow(cp * 4.0), cp, cp, cp * 2.0, C_ATK, float(int(a._clock * 8.0)) * cp)
		"select":
			stair_frame(ci, r.grow(cp * 2.0), cp * 2.0, 1, C_ACT)
		_:
			super(ci, a)


## 場の駒。絵が主役：上に名前の帯、下の縁に 攻撃力・言葉の小札・体力。敵の駒は赤い枠、味方は水色の枠。相方の駒には、下の外に小さな札。
## 演出の途中の値は a.fxv から読む：pop_atk／pop_hp（数字の札が一瞬大きい）・roll（数字が1つずつ動く）・chip_k＋chip_pop（小札の跳ね）・chip_hide（飛んでくる途中の小札）。
func _draw_unit(a, s: Vector2, _u: float, cp: float, r: Rect2) -> void:
	var win: Rect2 = ink_window(a).rect
	var pvu := pv_unit(a)
	if not pvu:
		_frame(a, r, cp, win)
	# 名前（いちばん上。左ぞろえ・1行。入らなければ「…」）と、その下の線
	var nh := _unit_name_h(a)
	var tier = unit_tier(a)
	if tier == null:
		a.draw_rect(Rect2(r.position.x + cp, win.position.y - cp, s.x - cp * 2.0, cp), BONE)
		tl(a, f_head, Vector2(r.position.x + cp * 3.0, r.position.y + cp * 2.0 + (nh - cp) * 0.5 - 1.0), clip16(name_of(a), s.x - cp * 6.0 - (0.0 if cur_frame() == null or card_color(a) == "" else 20.0)), 16, BONE)
	_art(a, win, 0.12)
	var pk := _powers(a)
	var pops := _power_pops(a, pk)
	var foe: bool = a.has_meta("team") and int(a.get_meta("team")) == 1
	Power.on_art(a, win, pk, cp)
	if pvu:
		_unit_frame(a, r, win)
	elif tier != null:
		tier.unit(a, r, cp)
	elif cur_frame() == null:
		_color_marks(a, r, win, cp, 0.0)
	else:
		_unit_color(a, r, win, cp)
	if pvu:
		pass      # 敵か味方かは、列（上・下）と名前の小札で分かる
	elif edge_on() and TagCards.color_limit > 0:
		# 枠の色＝札の色。敵か味方かは場所（上の列・下の列）で分かるので、外の細い線だけにする
		stair_frame(a, r, cp, 1, edge_hue(a))
		stair_frame(a, r.grow(-cp), cp, 0, edge_hue(a))
		stair_frame(a, r.grow(cp), cp, 1, INK2)
	else:
		stair_frame(a, r, cp, 1, C_FOE if foe else C_ALLY)
	if battle.hover == a:
		stair_frame(a, r.grow(cp * 2.0), cp, 1, BONE)     # 触れている駒：枠の外にもう1本の細い線
	if not pk.is_empty() or a.has_meta("pw_guard"):
		Power.over(a, self, r, win, pk, pops, cp, foe)
		if pk.has("guard") or a.has_meta("pw_guard"):      # 盾の層は札とは別の描き直しなので、ここで一緒に描き直す
			a.shadow.queue_redraw()
		if pk.has("guard"):
			a.set_meta("pw_guard", 1)
		elif a.has_meta("pw_guard"):
			a.remove_meta("pw_guard")
	# 言葉の小札（絵の下の縁に、左から）
	var chips := _unit_chips2(a, r, cp)
	var pop_k := String(a.fxv.get("chip_k", ""))
	var pop_v := float(a.fxv.get("chip_pop", 0.0))
	var hide := String(a.fxv.get("chip_hide", ""))
	for ch in chips:
		if String(ch.k) == hide:
			continue
		var grow := 0.0
		if String(ch.k) == pop_k and pop_v > 0.0:
			grow = 6.0 if pop_v > 0.6 else (3.0 if pop_v > 0.25 else 0.0)
		_chip_draw(a, ch.c, _chip_glyph(String(ch.k)), String(ch.style), float(ch.cs), cp, grow)
	if chips.is_empty() and body_of(a) != "" and not shapes_on():
		# 言葉は無いが、効果の文がある駒：下の辺のまんなかに小さな点
		var dr := Rect2(Vector2(-cp, _unit_foot(a, r) - cp * 4.0), Vector2(cp * 2.0, cp * 2.0))
		a.draw_rect(dr.grow(cp), INK)
		a.draw_rect(dr, BONE)
	var at_r := _atk_rect(a, r, cp)
	if pk.has("twin"):
		Power.twin_plate(a, self, at_r, cp, float(pops.twin))
	_unit_stats(a, r, cp)
	if pk.has("poison"):
		Power.venom(a, self, at_r, cp, float(pops.poison))
	var hn := _hint_note(a)
	if not hn.is_empty():
		# 攻撃先の一言（UI-F）：「対象」の札と同じ所に、代わりに出す（astra r2：予告のある駒に「対象」を重ねない。1駒1枚）
		note_tag(a, Vector2(0, roundf(_note_y(a, win))), String(hn.text), String(hn.style), 16, cp)
	elif String(a.hl) == "target" and _show_target_tags():
		col_tag(a, Vector2(0, roundf(_note_y(a, win))), "対象", 16, C_ATK, cp)
	if a.has_meta("mate") and bool(a.get_meta("mate")) and not _split_row(a):
		col_tag(a, Vector2(0, roundf(r.end.y + 12.0)), "相方", 16, C_ALLY, cp)     # 下の辺に掛けて、外へ（持ち主で分けた列では、仕切りの名前の札が代わり）


## 場の駒の色（新しい枠）：絵の上に紋を載せず、名前の帯の右端に色の四角と、帯の下の線の色で出す。
func _unit_color(a, r: Rect2, win: Rect2, cp: float) -> void:
	var col := card_color(a)
	if edge_on():
		if TagCards.color_limit > 0:
			var bar := Rect2(r.position.x + cp, r.position.y + cp, r.size.x - cp * 2.0, win.position.y - r.position.y - cp)
			a.draw_rect(bar, edge_hue(a))
			tl(a, f_head, Vector2(r.position.x + cp * 3.0, roundf(bar.get_center().y)), clip16(name_of(a), r.size.x - cp * 6.0), 16, INK2)
		return
	if col == "":
		return
	a.draw_rect(Rect2(r.position.x + cp, win.position.y - cp, r.size.x - cp * 2.0, cp), TagCards.color_hue(col))
	var c := Vector2(r.end.x - cp * 2.0 - 8.0, roundf((r.position.y + cp + win.position.y - cp) * 0.5))
	a.draw_rect(Rect2(c - Vector2(9, 9), Vector2(18, 18)), TagCards.color_hue(col))
	tc(a, f_head, c, TagCards.color_mark(col), 16, INK2)


## 駒の数字の升：幅 190 から 4、それより小さい駒は 3。
func _unit_dc(a) -> float:
	if battle.get("ph") != null:
		return 5.0 if float(a.w) >= 180.0 else 4.0
	return 4.0 if float(a.w) >= 190.0 else 3.0


## 駒のいまの数字。強化・弱体の途中（fxv.roll）は、前の数字から1つずつ動く。
func _unit_vals(a) -> Dictionary:
	var st := stats_of(a)
	var atk := maxi(0, int(st.atk))
	var hp := maxi(0, int(st.hp))
	if a.fxv.has("roll"):
		var k := clampf(float(a.fxv.roll), 0.0, 1.0)
		var fa := int(a.fxv.get("atk_from", atk))
		var fh := int(a.fxv.get("hp_from", hp))
		atk = maxi(0, fa + int(roundf((atk - fa) * k)))
		hp = maxi(0, fh + int(roundf((hp - fh) * k)))
	return {"atk": atk, "hp": hp, "st": st}


func _pop_dc(a, key: String, dc: float) -> float:
	var x := float(a.fxv.get(key, 0.0))
	return dc + (2.0 if x > 0.6 else (1.0 if x > 0.25 else 0.0))


func _atk_rect(a, r: Rect2, cp: float) -> Rect2:
	var sa := tag_size(str(int(_unit_vals(a).atk)), cp, _pop_dc(a, "pop_atk", _unit_dc(a)), "atk")
	return Rect2(r.position.x + cp * 2.0, _unit_foot(a, r) + cp - sa.y, sa.x, sa.y)


## 攻撃力と体力の札（下の左右の角。大きくなるときは、角を動かさずに内へ広がる）。
func _unit_stats(a, r: Rect2, cp: float) -> void:
	var dc := _unit_dc(a)
	var vv := _unit_vals(a)
	var st: Dictionary = vv.st
	var by := _unit_foot(a, r) + cp
	var da := _pop_dc(a, "pop_atk", dc)
	var dh := _pop_dc(a, "pop_hp", dc)
	var at := str(int(vv.atk))
	var ht := str(int(vv.hp))
	var sa := tag_size(at, cp, da, "atk")
	var sh := tag_size(ht, cp, dh, "hp")
	tag(a, Vector2(r.position.x + cp * 2.0 + sa.x * 0.5, by - sa.y * 0.5), at, cp, da, "atk", false, int(st.atk_up) > 0)
	tag(a, Vector2(r.end.x - cp * 2.0 - sh.x * 0.5, by - sh.y * 0.5), ht, cp, dh, "hp", bool(st.hurt), bool(st.hp_up))


## UI-E：伏せた駒（札は裏＝_draw_back のまま）に重ねる印。場の駒と同じ置き方で、チームの枠・触れている線・
## 言葉の小札（準備・眠り）・攻撃力と体力・攻撃先の一言か「対象」・「相方」を描く。ci は札の子（同じ変形・同じシェーダー）。
## 正体（表の札）には触れない：描くのは場に見えている数字だけ（2/2 と、受けたダメージ・強化）。
func draw_down_marks(ci: CanvasItem, a) -> void:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	var r := Rect2(-s * 0.5, s)
	var foe: bool = a.has_meta("team") and int(a.get_meta("team")) == 1
	stair_frame(ci, r, cp, 1, C_FOE if foe else C_ALLY)
	if battle.hover == a:
		stair_frame(ci, r.grow(cp * 2.0), cp, 1, BONE)
	for ch in _unit_chips2(a, r, cp):
		_chip_draw(ci, ch.c, _chip_glyph(String(ch.k)), String(ch.style), float(ch.cs), cp)
	var dc := _unit_dc(a)
	var vv := _unit_vals(a)
	var st: Dictionary = vv.st
	var by := r.end.y + cp
	var da := _pop_dc(a, "pop_atk", dc)
	var dh := _pop_dc(a, "pop_hp", dc)
	var at := str(int(vv.atk))
	var ht := str(int(vv.hp))
	var sa := tag_size(at, cp, da, "atk")
	var sh := tag_size(ht, cp, dh, "hp")
	tag(ci, Vector2(r.position.x + cp * 2.0 + sa.x * 0.5, by - sa.y * 0.5), at, cp, da, "atk", false, int(st.atk_up) > 0)
	tag(ci, Vector2(r.end.x - cp * 2.0 - sh.x * 0.5, by - sh.y * 0.5), ht, cp, dh, "hp", bool(st.hurt), bool(st.hp_up))
	var win: Rect2 = ink_window(a).rect
	var ty := roundf(_note_y(a, win))
	var hn := _hint_note(a)
	if not hn.is_empty():
		note_tag(ci, Vector2(0, ty), String(hn.text), String(hn.style), 16, cp)
	elif String(a.hl) == "target" and _show_target_tags():
		col_tag(ci, Vector2(0, ty), "対象", 16, C_ATK, cp)
	if a.has_meta("mate") and bool(a.get_meta("mate")) and not _split_row(a):
		col_tag(ci, Vector2(0, roundf(r.end.y + 12.0)), "相方", 16, C_ALLY, cp)


## 駒の小札の中身：[[キー, 形]]。キーワード全部（使い終わった不屈は used）＋いまの状態（_sleep＝眠っている／_sick＝出したばかり）。
func _chip_keys(a) -> Array:
	var out: Array = []
	var on_board: bool = not a.pub.is_empty()
	for k in kws_of(a):
		if on_board and String(k) == "ride":
			continue      # 騎乗は手札から出すときだけの言葉。場に出たあとは意味が無いので出さない
		var used: bool = String(k) == "tough" and on_board and not bool(a.pub.get("tough", true))
		out.append([String(k), "used" if used else "kw"])
	if on_board and a.pub.has("mount"):
		out.append(["ride", "state"])      # 騎乗の札が重なっている
	if on_board:
		var v: Dictionary = battle.v
		if bool(a.pub.get("stone", false)):
			out.append(["_stone", "state"])      # 看取られた太陽：石になっている
		elif bool(a.pub.get("asleep", false)):
			out.append(["_sleep", "state"])
		elif bool(a.pub.get("sick", false)) and a.has_meta("team") and not v.is_empty() and not bool(v.over) and int(a.get_meta("team")) == int(v.turn_team):
			out.append(["_sick", "state"])
	return out


## 言葉の印：絵があれば "@言葉"（mark_tile・_chip_draw が絵で描く）、無ければ漢字1字。
func kw_glyph(k: String) -> String:
	return "@" + k if shapes_on() and Power.has_icon(k) else String(TagCards.kw_mark(k))


func _chip_glyph(k: String) -> String:
	if shapes_on() and Power.has_icon(k):
		return "@" + k
	match k:
		"_sleep":
			return "眠"
		"_sick":
			return "準"
		"_stone":
			return "石"
	return String(battle.kw_mark_of(k))


## 駒の小札の並び：[{k, style, c（札の中心からの位置）, cs}]。攻撃力の札の右どなりから右へ。入りきらない分は、1段上の左から。
func _unit_chips2(a, r: Rect2, cp: float) -> Array:
	var keys := _chip_keys(a)
	if shapes_on() and not a.face_down:      # 形で出している能力は小札にしない。残っている効果（倒れたとき など）を絵で足す
		keys = keys.filter(func(q): return not Power.SHAPES.has(String(q[0])))
		if not a.pub.is_empty():
			for q in Power.lasting(a.card):
				keys.append([q, "trig"])
	var out: Array = []
	if keys.is_empty():
		return out
	var dc := _unit_dc(a)
	var st := stats_of(a)
	var sa := tag_size(str(maxi(0, int(st.atk))), cp, dc, "atk")
	var sh := tag_size(str(maxi(0, int(st.hp))), cp, dc, "hp")
	var cs := 36.0
	var pitch := cs + cp * 2.0
	var x := r.position.x + cp * 2.0 + sa.x + cp * 2.0 + cs * 0.5
	var x_max := r.end.x - cp * 2.0 - sh.x - cp * 2.0 - cs * 0.5
	var y := _unit_foot(a, r) - cp - cs * 0.5
	for kk in keys:
		if x > x_max + 0.5:
			# 次の段（攻撃力と体力の札の上。左の端から右の端まで）
			y -= pitch
			x = r.position.x + cp * 3.0 + cs * 0.5
			x_max = r.end.x - cp * 3.0 - cs * 0.5
		out.append({"k": kk[0], "style": kk[1], "c": Vector2(roundf(x), roundf(y)), "cs": cs})
		x += pitch
	return out


## その言葉の小札が並ぶ場所（札の中心から。並びに無ければ、下の辺のまんなか）。
func _chip_slot(a, k: String) -> Vector2:
	var s: Vector2 = a.size()
	var cp := _cp(a)
	for ch in _unit_chips2(a, Rect2(-s * 0.5, s), cp):
		if String(ch.k) == k:
			return ch.c
	if shapes_on() and Power.SHAPES.has(k):
		return Vector2.ZERO
	return Vector2(0, s.y * 0.5 - cp - 18.0)


## 言葉の小札（字は 32px）。kw＝骨色の板に紺の字（反転の小札）／used＝使い終わり：紺の板に点線の枠・字は控えめ／state＝いまの状態（準備・眠っている）：紺の板に角を落とした骨色の枠。
func _chip_draw(ci: CanvasItem, c: Vector2, glyph: String, style: String, cs: float, cp: float, grow: float = 0.0) -> void:
	var r := Rect2(c - Vector2(cs, cs) * 0.5, Vector2(cs, cs)).grow(grow)
	var fg := INK2
	match style:
		"used":
			stair(ci, r.grow(cp), cp, 1, INK)
			dash_rect(ci, r.grow(cp), cp, cp * 2.0, cp * 2.0, BONE)
			fg = BONE_SOFT
		"state":
			stair(ci, r.grow(cp), cp, 2, INK)
			stair_frame(ci, r.grow(cp), cp, 2, BONE)
			fg = BONE
		"trig":      # 残っている効果：暗い升に骨色の絵
			stair(ci, r.grow(cp), cp, 1, INK2)
			fg = BONE
		_:
			stair(ci, r.grow(cp), cp, 1, INK2)
			stair(ci, r, cp, 1, BONE)
	if glyph.begins_with("@"):
		Power.icon(ci, c, glyph.substr(1), maxf(2.0, floorf((cs + grow) / 12.0)), fg)
	else:
		tc(ci, f_head, c, glyph, 32, fg)


# ================================================================ 札の枠（12-22。LAB「札の枠」で本編のまま切り替える）
## 枠1つ＝frames/<id>.gd（土台は frames/base.gd）。"now"＝今までの枠。小さい札（mini・幅 180 未満）と場の駒の形は、どの枠でも同じ。
## LAB に出すのは kado（かど）と now。12-22 の5案（gaku・spine・polaroid・astra・neon）は --frame= でだけ出る。
const FRAME_IDS := ["kado", "now"]
const FRAME_NAMES := ["かど", "前の枠"]
const FRAME_OLD := ["chigiri", "gaku", "spine", "polaroid", "astra", "neon", "shio"]
const FRAME_DEF := "kado"
var _frames_on := {}
var force_frame := ""      # 撮影の引数 --frame=（保存した LAB の値は書きかえない）


func frame_id() -> String:
	return force_frame if force_frame != "" else String(TagLab.val("card_frame", FRAME_DEF))


## いまの枠（今までの枠なら null）。
func cur_frame():
	var k := frame_id()
	if k == "kado" and tiers_on():
		k = "chigiri"
	elif k == "kado" and tide_on():
		k = "shio"
	if k == "now" or not (FRAME_IDS.has(k) or FRAME_OLD.has(k)) or not ResourceLoader.exists("res://src/tag/frames/%s.gd" % k):
		return null
	if not _frames_on.has(k):
		_frames_on[k] = load("res://src/tag/frames/%s.gd" % k).new(self)
	return _frames_on[k]


## 手札の駒の数字は、表のチャームの力を足した「出したときの数字」（右肩に ▲）。コストと同じ考え方。
func stats_of(a) -> Dictionary:
	var out: Dictionary = super(a)
	var cv = battle.get("charm_view") if battle != null else null
	if cv != null and String(a.mode) == "hand" and a.mine and battle.hand.has(a):
		var q: Array = cv.hand_plus(a)
		if int(q[0]) + int(q[1]) > 0:
			out.atk = int(out.atk) + int(q[0])
			out.hp = int(out.hp) + int(q[1])
			out.atk_up = 1 if int(q[0]) > 0 else 0
			out.hp_up = int(q[1]) > 0
	return out


## 札に出すコスト。自分の手札は、いま出すときのコスト（なだれで下がったら、升の色も変わる）。
func cost_now(a) -> int:
	if String(a.mode) == "hand" and a.mine and battle != null and battle.get("g") != null and battle.hand.has(a):
		return battle.g.cost_of(battle.me, a.card)
	return int(a.card.get("cost", 0))


## 希少度を枠の材質で見せる箱か（血盟。LAB「希少度で枠を変える」で、いつもの枠に戻せる）。
func tiers_on() -> bool:
	return (TagCards.flag("blood_rules") or TagCards.pool_id() == "night_s") and bool(TagLab.val("card_tiers", true))      # 凶星は、自分の枠ができるまで血盟の枠を借りる


## 満潮（frames/shio.gd）。血盟の素材を使う所と混ざらないよう、tiers_on とは別にする。
func tide_on() -> bool:
	return TagCards.pool_id() == "night_u" and bool(TagLab.val("card_tiers", true))


## 札の色を「枠の色」で見せるか（かど）。前の枠では今までどおり紋の字。
func edge_on() -> bool:
	return frame_id() == "kado"


## 札の枠の色。色の決まりが無い卓は骨色、無色は灰。
func edge_hue(a) -> Color:
	if TagCards.color_limit <= 0 or a.face_down or a.card.is_empty():
		return BONE
	return TagCards.color_edge(card_color(a))


## 窓の厚み（持った札・出た駒）の色：札の枠の色を暗くしたもの。
func wall_hue(a) -> Color:
	var c := edge_hue(a) if edge_on() else BONE
	return INK2.lerp(c, 0.46)


## 絵のすぐ上（名前と数字の下）に、満潮の水を重ねる（tide_view.gd）。
func _art(a, win: Rect2, fy: float, tint: Color = Color.WHITE) -> void:
	super(a, win, fy, tint)
	var tv = battle.get("tide")
	if tv != null:
		tv.on_unit(a, win)


## 触れて開いた手札の幅。
func open_w() -> float:
	var f = cur_frame()
	return f.open_w() if f != null else roundf(float(M.hand_w) * float(M.hover_scale))


## 枠のどちらの形で描くか。自分が出した札（幅 200）は、効果を読む場面ではないので閉じた形。
func _frame_kind(a) -> String:
	if a.get("mid") == true:      # 山づくりの、手元の大きい札
		return "mid"
	var k := _full_kind(a)
	if k == "closed" and _hand_text(a):
		return "mid"
	return "closed" if k == "open" and float(a.w) <= 210.0 else k


## 対戦の手札：触れなくても効果が読める面で描くか（12-26 の試遊「触れないと効果が見えない」。LAB「対戦の手札の札」で前の形へ）。
func _hand_text(a) -> bool:
	if String(TagLab.val("hand_face", "text")) != "text" or battle == null or not (battle.get("hand") is Array) or not (battle.hand as Array).has(a):
		return false
	var f = cur_frame()
	return f != null and f.handles(a, "mid")


## 駒の中の一言（対象・攻撃先）の高さ：名前の帯のすぐ下。
func _note_y(a, win: Rect2) -> float:
	if pv_unit(a):
		return win.position.y + 21.0
	return maxf(win.position.y, -a.size().y * 0.5 + _cp(a) * 2.0 + _unit_name_h(a)) + 18.0


## 場の駒の希少度の枠（血盟）。ほかの箱では null。
func unit_tier(a):
	if not (tiers_on() or tide_on()) or a.face_down or a.card.is_empty():
		return null
	var f = cur_frame()
	return f if f != null and f.has_method("unit") else null


func ink_window(a) -> Dictionary:
	if String(a.mode) == "unit":
		var ut = unit_tier(a)
		if ut != null and pv_unit(a):
			var w := super(a)
			w["rect"] = Rect2(-a.size() * 0.5, a.size()).grow(-2.0) if ut.rar(a) == "M" else ut._g(a, "closed").win
			return w
		if ut != null:
			return ut.unit_window(a, super(a))
	if _pv_small(a):
		var sw := super(a)
		sw["rect"] = Rect2(-a.size() * 0.5, a.size()).grow(-3.0)
		return sw
	if not (String(a.mode) in ["unit", "trap", "mini"]):
		var f = cur_frame()
		var k := _frame_kind(a)
		if f != null and f.handles(a, k):
			return {"rect": f.window(a, k), "upright": false, "cy": f.cy(k), "follow": false, "pop": f.has_method("pop") and f.pop(a, k)}
	return super(a)


## 小さい札（絵と数字だけ）と、帯の札（絵と枠だけ）にも、希少度の枠を付けるか。
func _pv_small(a) -> bool:
	return plate_kind == "frame" and tiers_on() and not a.face_down and not a.card.is_empty() \
			and not (String(a.mode) in ["unit", "trap", "mini"]) and (a.has_meta("tile") or _full_kind(a) == "small")


func _frame(a, r: Rect2, cp: float, win: Rect2, dashed: bool = false) -> void:
	if dashed or not _pv_small(a):
		super(a, r, cp, win, dashed)
		return
	stair(a, r, cp, 1, INK, win if a.ink() else Rect2())
	var k := String(TagCards.rarity(String(a.card.get("id", ""))))
	if k == "M":
		stair_frame(a, r, cp, 1, Color(0.78, 0.07, 0.09))
	else:
		_iron(a, r.grow(3.0), k, 1.0)


## 札の裏：同じ鉄の枠に、王冠。
func _draw_back(a, r: Rect2, cp: float) -> void:
	if plate_kind != "frame":
		super(a, r, cp)
		return
	a.draw_rect(r.grow(-3.0), INK)
	_iron(a, r, "C", 2.0 if r.size.x > 250.0 else 1.0)
	_crown_mono(a, Vector2.ZERO, maxf(1.0, roundf(r.size.x / 36.0)), BONE)


## 手札・見せ札・見本：土台のまま。上に「条件つきの効果」の小札を足す。直前の数手の欄の小さな札（mini）は絵だけ。
func _draw_full(a, s: Vector2, u: float, cp: float, r: Rect2) -> void:
	if String(a.mode) == "mini":
		_draw_mini(a, cp, r)
		return
	if a.has_meta("tile"):      # 見届け帳の下の帯（book_view.gd）：絵と枠だけ
		var tw: Rect2 = ink_window(a).rect
		_frame(a, r, cp, tw)
		_art(a, tw, 0.18)
		return
	var f = cur_frame()
	var fk := _frame_kind(a)
	if f != null and f.handles(a, fk):
		f.draw(a, fk, s, cp, r)
		_charm_marks(a, r, fk)
		if not a.pub.is_empty() and bool(a.pub.get("crowned", false)):
			_crowned_mark(a, r, cp)
		return
	super(a, s, u, cp, r)
	var hd := _head(a, 3.0 if _full_kind(a) == "closed" else cp)
	var used := _color_marks(a, r, ink_window(a).rect, cp, hd.cs.x, float(hd.cs.y))
	if a.has_meta("trigs"):
		_trig_tabs(a, s, cp, r, used)


## いま効いているチャームの印（手札の札だけ。コストの板のすぐ右）
func _charm_marks(a, r: Rect2, kind: String) -> void:
	var cv = battle.get("charm_view") if battle != null else null
	if cv == null or String(a.mode) != "hand" or not a.mine or not battle.hand.has(a):
		return
	var x := r.position.x + (74.0 if kind == "open" else 52.0)
	for id in cv.hand_plus(a)[2]:
		cv.hand_mark(a, Vector2(x, r.position.y + (20.0 if kind == "open" else 17.0)), String(id))
		x += 32.0


# ================================================================ 山の色の紋（design/formats/colors.md §5）
## 色の決まりがある卓だけ（Cards.color_limit）。無色とトークンは何も出さない。
## 札の色（"" なら出さない）。
func card_color(a) -> String:
	if TagCards.color_limit <= 0 or a.face_down or a.card.is_empty():
		return ""
	return TagCards.color(String(a.card.get("id", "")))


## 紋の小札：色の板に紺の漢字1字（言葉の小札の「守」「不」と同じ、角を欠いた板と字）。fs＝字の大きさ（16 か 32）。
func color_tile(ci: CanvasItem, c: Vector2, col: String, sz: float, cp: float, fs: int = 16, soft: bool = false) -> void:
	var r := Rect2(c - Vector2(sz, sz) * 0.5, Vector2(sz, sz))
	stair(ci, r.grow(cp), cp, 1, INK2)
	if edge_on():      # 字は書かず、色の板だけ（選んでいない色は枠だけ）
		if soft:
			stair(ci, r, cp, 1, INK)
			stair_frame(ci, r, cp, 1, TagCards.color_edge(col))
			ci.draw_rect(r.grow(-cp * 3.0), TagCards.color_edge(col))
		else:
			stair(ci, r, cp, 1, TagCards.color_edge(col))
		return
	if soft:
		stair(ci, r, cp, 1, INK)
		stair_frame(ci, r, cp, 1, TagCards.color_hue(col))
		tc(ci, f_head, c, TagCards.color_mark(col), fs, TagCards.color_hue(col))
	else:
		stair(ci, r, cp, 1, TagCards.color_hue(col))
		tc(ci, f_head, c, TagCards.color_mark(col), fs, INK2)


## 札の上の縁の細い色の線（枠のすぐ内がわ。x0＝コストの札の幅だけ右から）と、窓の左上（コストの札 y0 の下）の紋。戻り＝紋が使った幅。
func _color_marks(a, r: Rect2, win: Rect2, cp: float, x0: float, y0: float = 0.0) -> float:
	var col := card_color(a)
	if edge_on():
		if TagCards.color_limit > 0 and not a.face_down:
			stair_frame(a, r, cp, 1, edge_hue(a))
		return 0.0
	if col == "":
		return 0.0
	a.draw_rect(Rect2(r.position.x + x0 + cp, r.position.y + cp, r.size.x - x0 - cp * 2.0, cp), TagCards.color_hue(col))
	var fs := 32 if cp >= 4.0 else 16
	var sz := float(fs) + cp * 3.0
	var top_y := maxf(win.position.y + cp, r.position.y + y0)
	color_tile(a, Vector2(win.position.x + cp + sz * 0.5, top_y + sz * 0.5), col, sz, cp, fs)
	return sz + cp * 3.0


## 条件つきの効果の小札：名前の帯のすぐ下（絵の左上）に、名前を並べる。
## いま出したら起きる＝緑の板（細い緑の線＋塗り）に紺の字／起きない＝紺の板に骨色の点線・字は控えめ。
## x_off＝左上の紋の幅（無ければ 0）。
func _trig_tabs(a, s: Vector2, cp: float, r: Rect2, x_off: float = 0.0) -> void:
	var trigs: Array = a.get_meta("trigs")
	if trigs.is_empty() or s.x < 120.0:
		return
	var win: Rect2 = ink_window(a).rect
	var big := cp >= 5.0
	var fs := 32 if big else 16
	var h := float(fs) + cp * 2.0
	var x := win.position.x + cp + x_off
	var y := win.position.y + cp
	var x_max := r.end.x - cp * 3.0 - clampf(float(a.cover), 0.0, s.x * 0.6) if String(a.mode) == "hand" and not a.open else r.end.x - cp * 3.0
	var pop := float(a.fxv.get("tab_pop", 0.0))
	for t in trigs:
		if not bool(t[1]) and Encore.is_line(String(t[0])) and String(a.mode) == "hand" and not a.open:
			continue      # 二戦の箱：閉じた手札には、いまの試合で働く行の印だけ
		var nm := String(TagCards.trig_tab(String(t[0])))
		var w := U.tsize(f_head, nm, fs).x + cp * 4.0
		if x + w > x_max and x > win.position.x + cp:
			break
		var tr := Rect2(snap(Vector2(x, y), 1.0), Vector2(roundf(w), h))
		if bool(t[1]):
			var g := 3.0 if pop > 0.5 else 0.0
			stair(a, tr.grow(cp + g), cp, 1, INK2)
			stair(a, tr.grow(g), cp, 1, C_ACT)
			tc(a, f_head, tr.get_center(), nm, fs, INK2)
		else:
			stair(a, tr.grow(cp), cp, 1, INK2)
			stair(a, tr, cp, 1, INK)
			dash_rect(a, tr, maxf(2.0, cp - 1.0), cp, cp, BONE_SOFT)
			tc(a, f_head, tr.get_center(), nm, fs, BONE_SOFT)
		x += w + cp * 3.0


## 直前の数手の欄の小さな札：枠と絵だけ（だれの駒かは枠の色。触れると、左に見本が出る）。
func _draw_mini(a, cp: float, r: Rect2) -> void:
	var win: Rect2 = ink_window(a).rect
	_frame(a, r, cp, win)
	_art(a, win, 0.18)
	if not a.ink():
		tc(a, f_head, Vector2.ZERO, "？", 16, BONE_SOFT)      # 伏せた札
	var team: int = int(a.get_meta("team")) if a.has_meta("team") else -1
	if team >= 0:
		stair_frame(a, r, cp, 1, C_ALLY if team == 0 else C_FOE)
	if battle.hover == a:
		stair_frame(a, r.grow(cp), cp, 1, BONE)


func _btn_plate(ci: CanvasItem, r: Rect2, S: float, go: bool) -> void:
	if plate_kind == "old":
		super(ci, r, S, go)
	else:
		plate(ci, r.grow(-PLATE_OUT), LINE, "go")


## 手番を終えるボタン：もう動かせるものが無いときは緑の枠で知らせる。
func draw_end_button(ci: CanvasItem) -> void:
	if plate_kind == "frame" and not _intro and (String(battle.btn.state) != "wait" or bool(battle.btn.get("down", false))):
		_end_plate(ci)
	else:
		super(ci)
	var b: Dictionary = battle.btn
	if bool(battle.done[0]) and String(b.label) == "終えた" and not bool(b.hover):
		var rd: Rect2 = b.rect
		stair_frame(ci, Rect2(snap(rd.position + Vector2(18, 16)), snap(rd.size - Vector2(18, 32))).grow(6.0), 3.0, 2, C_ACT)
	if String(b.state) == "go" and not bool(b.hover):
		var r0: Rect2 = b.rect
		var r := Rect2(snap(r0.position + Vector2(18, 16)), snap(r0.size - Vector2(18, 32)))
		stair_frame(ci, r.grow(6.0), 3.0, 2, C_ACT)


## 手番を終える：触れると血の色が満ちて浮き、押すと沈む（はじめる・次へと同じ手触り）。
func _end_plate(ci: CanvasItem) -> void:
	var b: Dictionary = battle.btn
	var r0: Rect2 = b.rect
	var down := bool(b.get("down", false))
	var r := Rect2(snap(r0.position + Vector2(18, 16)), snap(r0.size - Vector2(18, 32)))
	var f: Vector2 = battle.feel.st(ci, r, bool(b.hover) or down)
	if down:
		r.position.y += 6.0
	elif f.y > 0.35:
		r.position.y += 3.0
	elif f.x > 0.45:
		r.position.y -= 3.0
	var o := r.grow(-PLATE_OUT)
	_btn_fill(ci, o.grow(PLATE_OUT).grow(-6.0), INK, BLOOD_HOT.lerp(Color.WHITE, 0.25 * f.y) if not down else Color("e3202b"), 1.0 if down else f.x, 0)
	_iron(ci, r, "U", 2.0)
	var big := U.up
	var sub := String(b.sub)
	tc_bold(ci, f_head, r.get_center() + Vector2(0, (-18 if big else -10) if sub != "" else 0), clip_n(String(b.label), 48 if big else 32, r.size.x - 28.0), 48 if big else 32, BONE)
	if sub != "":
		tc(ci, f_body, r.get_center() + Vector2(0, 36 if big else 22), sub, 24 if big else 16, Color(BONE, 0.6 + 0.3 * f.x))


# ================================================================ 卓
func draw_hud(ci: CanvasItem) -> void:
	var b = battle
	var sz: Vector2 = b.sz
	var v: Dictionary = b.v
	if v.is_empty():
		return
	# まんなかの線と手番の札
	var my: float = b.mid_y()
	var ph = b.get("ph")
	var lx := 400.0 if ph == null else maxf(ph.x0(), ph.cx() - ph.row_half())
	dash_line(ci, Vector2(lx, my), Vector2(sz.x - lx, my), 3.0, 6.0, 9.0, BONE_SOFT)
	var mine: bool = int(v.turn_team) == 0
	var over: bool = bool(v.over)
	# 導火線：残り20秒で火がつき、右から燃えていく。燃えつきたら手番が終わる
	var burning: bool = bool(b.rope_on) and not over and float(b.turn_left) > 0.0
	if burning:
		var fr := clampf(float(b.turn_left) / float(b.ROPE_SEC), 0.0, 1.0)
		var x0 := lx
		var x1 := roundf(x0 + (sz.x - lx * 2.0) * fr)
		ci.draw_rect(Rect2(x0, my - 6.0, x1 - x0, 12.0), INK2)
		ci.draw_rect(Rect2(x0, my - 3.0, x1 - x0, 6.0), C_ATK)
		var fl := 3.0 if int(Time.get_ticks_msec() / 90) % 2 == 0 else 0.0
		stair(ci, Rect2(x1 - 9.0, my - 12.0 - fl, 18.0, 24.0 + fl * 2.0), 3.0, 1, C_HP)
		ci.draw_rect(Rect2(x1 - 3.0, my - 6.0, 6.0, 12.0), BONE)
	_split_marks(ci)
	# 王
	_king(ci, 1, "敵チームの王", C_FOE)
	_king(ci, 0, "味方の王", C_ALLY)
	# 敵の二人
	for seat in [2, 3]:
		_foe_seat(ci, b.seat_rect(seat), seat, v)
	# 相方
	_mate(ci, b.mate_rect(), v)
	# マナと山
	_mana_panel(ci, b.mana_rect(), v, mine)
	if b.get("throne") == null:
		_foe_gold(ci, b.foe_gold_rect(), v)
	# エモート（出した席のそばに、少しの間）
	var my_emo := false
	for seat in b.emos:
		var ec := Vector2(sz.x * 0.5, b.hand_top() - 27.0)     # 自分：案内の行の所
		if int(seat) == 0:
			my_emo = true
		elif int(seat) == 1:
			ec = Vector2(b.mate_rect().end.x + 150.0, b.mate_rect().position.y + 60.0)
		else:
			ec = Vector2(b.seat_rect(int(seat)).get_center().x, 48.0)     # 敵：手札の裏の上
		var er := col_tag(ci, ec, String(b.emos[seat].text), 32, BONE)
		stair_frame(ci, er.grow(3.0), 3.0, 1, C_ALLY if int(seat) < 2 else C_FOE)
	# 案内の1行（手札のすぐ上）
	var gt: String = b.guide_text()
	if gt != "" and not my_emo and ph == null:
		tc(ci, f_body, Vector2(sz.x * 0.5, b.hand_top() - 15.0), gt, 16, BONE_SOFT)
	if b.night != null:
		b.night.draw_hud(ci)      # 五夜の箱：王冠の持ち主・守られている王・この手番に出した数
	if b.mitori != null:
		b.mitori.draw_hud(ci)     # 看取られた太陽：数え唄の灯
	if b.get("blood") != null:
		b.blood.draw_hud(ci)      # 血盟：誓いの輪
	if b.get("charm_view") != null:
		b.charm_view.draw_hud(ci)      # チャーム：右の列の欄と、敵の席の右


## 王の板。ダメージを受けた瞬間は白く抜けて止まり、そのあと揺れて数字が大きくなる（揺れの量は LAB「王の揺れ」）。
## とどめを受けた王は、枠が点線になって王冠が消える。敵の王の板には、敵チームのマナも出す。
func _king(ci: CanvasItem, team: int, label: String, side: Color) -> void:
	var b = battle
	var v: Dictionary = b.v
	var r: Rect2 = b.king_rect(team)
	var life := maxi(0, int(v.life[team]))
	var kf: Dictionary = b.stage.king[team]
	var t := float(kf.t)
	var kind := String(kf.kind) if t >= 0.0 else ""
	var out: bool = bool(b.stage.king_out[team])
	var ph = b.get("ph")
	var c := 6.0 if ph == null else 9.0
	match kind:
		"hit", "final":
			var kk := 1.0 - t / maxf(0.01, float(kf.dur))
			var amp := 9.0 * float(kf.amp) * Tune.king_shake() * kk
			r.position += Vector2(roundf(sin(t * 70.0) * amp / 3.0) * 3.0, roundf(cos(t * 53.0) * amp * 0.4 / 3.0) * 3.0)
			c += 3.0 if t < 0.1 else (2.0 if t < 0.2 else (1.0 if t < 0.3 else 0.0))
		"heal":
			c += 1.0 if t < 0.2 else 0.0
	var txt := str(life)
	var ns := pnum_size(txt, c)
	var nc := Vector2(r.position.x + 108.0 + ns.x * 0.5, r.end.y - 18.0 - ns.y * 0.5 if ph == null else r.get_center().y)
	if kind == "hold":
		# 当たった瞬間：板が白く抜ける
		stair(ci, r.grow(3.0), 3.0, 2, INK2)
		stair(ci, r, 3.0, 2, BONE)
		if ph == null:
			tl(ci, f_body, Vector2(r.position.x + 108.0, r.position.y + 26.0), label, 16, INK2)
		pnum(ci, nc, txt, c, INK2)
		return
	if plate_kind != "old" and ph == null:
		_king2(ci, team, r, label, side, txt, c, life, out)
		return
	frame_box(ci, r, 3.0, 2)
	if out:
		ci.draw_rect(r.grow(-3.0), INK)
		dash_rect(ci, r, 3.0, 6.0, 6.0, side)
	elif plate_kind != "old":
		plate(ci, r, side, "foe" if team == 1 else "king")
		_crown_mono(ci, Vector2(r.position.x + 54.0, r.get_center().y), 4.0, side)
	else:
		stair_frame(ci, r, 3.0, 2, side)
		_crown_pix(ci, Vector2(r.position.x + 54.0, r.get_center().y), 4.0, 1.0, false, true)
	if team == 1 and b.aim_king(1):
		dash_rect(ci, r.grow(9.0), 3.0, 6.0, 6.0, C_ATK, float(int(Time.get_ticks_msec() / 120)) * 3.0)
		if _hint_king(team).is_empty():
			col_tag(ci, Vector2(r.get_center().x, r.end.y), "王を攻撃", 16, C_ATK)
	# 攻撃先の一言（UI-F）は、ここでは描かない：卓の lay_top で矢のあとに draw_king_note（astra r3）
	if ph == null:
		tl(ci, f_body, Vector2(r.position.x + 108.0, r.position.y + 26.0), label, 16, side)
	if life <= 10:
		stair(ci, Rect2(nc - ns * 0.5 - Vector2(9, 9), ns + Vector2(18, 18)), 3.0, 1, C_HP)
	pnum(ci, nc, txt, c, BONE)
	if ph == null:
		t_r(ci, f_body, Vector2(r.end.x - 18.0, r.end.y - 28.0), "ライフ", 16, BONE_SOFT)
	else:
		var in_x := 18.0 if plate_kind == "old" else 39.0      # 骨の枠の金具に掛けない
		t_r(ci, f_body, Vector2(r.end.x - in_x, r.end.y - (24.0 if plate_kind == "old" else 36.0)), "味方の王" if team == 0 else "敵の王", 16, side)


## 王の板（新しい調子）：王冠・ライフの数字・右に名前と言葉。数字と名前が重ならないように、置き場を分ける。
func _king2(ci: CanvasItem, team: int, r: Rect2, label: String, side: Color, txt: String, c: float, life: int, out: bool) -> void:
	var b = battle
	var v: Dictionary = b.v
	r = Rect2(r.position + Vector2(0, 12), r.size - Vector2(0, 12 if team == 1 else 0))      # 牙が上に出るぶん、下げる
	var cy := r.get_center().y
	if out:
		stair(ci, r, 3.0, 2, INK)
		dash_rect(ci, r, 3.0, 6.0, 6.0, side)
	else:
		plate(ci, r, side, "foe" if team == 1 else "king")
		_crown_mono(ci, Vector2(r.position.x + 54.0, cy), 4.0, side)
	if team == 1 and b.aim_king(1):
		dash_rect(ci, r.grow(9.0), 3.0, 6.0, 6.0, C_ATK, float(int(Time.get_ticks_msec() / 120)) * 3.0)
		if _hint_king(team).is_empty():
			col_tag(ci, Vector2(r.get_center().x, r.end.y), "王を攻撃", 16, C_ATK)
	c += 1.0
	var ns := pnum_size(txt, c)
	var nc := Vector2(r.position.x + 114.0 + ns.x * 0.5, cy)
	if life <= 10:
		stair(ci, Rect2(nc - ns * 0.5 - Vector2(9, 6), ns + Vector2(18, 12)), 3.0, 1, C_HP)
	pnum(ci, nc, txt, c, BONE)
	var x := r.end.x - 30.0
	t_r(ci, f_body, Vector2(x, cy - 15.0), label, 16, side)
	t_r(ci, f_body, Vector2(x, cy + 15.0), "ライフ", 16, BONE_SOFT)


func _backs(ci: CanvasItem, p: Vector2, n: int, w: float, pitch: float) -> void:
	for i in n:
		var r := Rect2(snap(p + Vector2(i * pitch, 0)), Vector2(w, roundf(w * 1.4)))
		stair(ci, r, 3.0, 1, INK)
		stair_frame(ci, r, 3.0, 1, BONE)
		ci.draw_rect(Rect2(r.get_center() - Vector2(3, 3), Vector2(6, 6)), BONE)


## 手札の裏面。重ねて横に並べる。
## lift＝持ち上げる1枚（触っている札。touch.gd）、dy＝その向き（相方は上・敵は盤の側＝下）。
func _card_backs(ci: CanvasItem, p: Vector2, n: int, w: float, h: float, span: float, col: Color, lift: int = -1, dy: float = 0.0) -> void:
	var pitch := minf(roundf(w * 0.66), (span - w) / maxf(1.0, n - 1.0))
	if plate_kind != "old":
		for i in n:      # 札の枠と同じ鉄の裏。印は、重なりで切れない一番上の1枚にだけ
			var q := Rect2(snap(p + Vector2(i * pitch, dy if i == lift else 0.0)), Vector2(w, h))
			stair(ci, q.grow(2.0), 3.0, 1, INK2)
			ci.draw_rect(q.grow(-4.0), INK)
			_iron(ci, q, "C", 1.0)
			if i == n - 1:
				_crown_mono(ci, q.get_center(), 2.0, col)
		return
	for i in n:
		var r := Rect2(snap(p + Vector2(i * pitch, dy if i == lift else 0.0)), Vector2(w, h))
		stair(ci, r.grow(3.0), 3.0, 1, INK2)
		stair(ci, r, 3.0, 1, BONE)
		var inr := r.grow(-6.0)
		ci.draw_rect(inr, INK)
		ci.draw_rect(inr.grow(-3.0), col, false, 3.0)
		var c := r.get_center()
		var d := roundf(w * 0.2)
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -d * 1.4), c + Vector2(d, 0), c + Vector2(0, d * 1.4), c + Vector2(-d, 0)]), col)
		ci.draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), INK)


## 一色の王冠（札の裏・王の板）。
func _crown_mono(ci: CanvasItem, c: Vector2, cell: float, col: Color) -> void:
	var o := (c - Vector2(String(CROWN_PIX[0]).length(), CROWN_PIX.size()) * cell * 0.5).round()
	for y in CROWN_PIX.size():
		var row: String = CROWN_PIX[y]
		for x in row.length():
			if row[x] != "." and row[x] != "K":
				ci.draw_rect(Rect2(o + Vector2(x, y) * cell, Vector2(cell, cell)), col)


## その駒が、持ち主で分けた盤の列にいるか（直前の数手の欄の小さな札などは別）。
func _split_row(a) -> bool:
	return battle.has_method("split_on") and battle.split_on() and battle.units.get(int(a.uid)) == a


func _lift(seat: int) -> int:
	var t = battle.get("touch")
	return -1 if t == null else int(t.lift(seat))


## 駒を持ち主で分ける（12-22）：列の左の人の駒と右の人の駒のあいだに細い点線、点線の外の端に二人の名前の小札。
## 自陣＝相方（左）｜あなた（右）、敵陣＝左上の敵｜右上の敵。駒の数のかたよりで仕切りは動く（table.split_x）。
func _split_marks(ci: CanvasItem) -> void:
	_split_each(ci, false)


## 手番の札。突撃の穂先・守護の盾の先が線の上まで伸びるので、駒より上の層に描く（字を読めるように）。
func _turn_tag(ci: CanvasItem) -> void:
	var b = battle
	var v: Dictionary = b.v
	var ph = b.get("ph")
	var my: float = b.mid_y()
	var mine: bool = int(v.turn_team) == 0
	var over: bool = bool(v.over)
	var burning: bool = bool(b.rope_on) and not over and float(b.turn_left) > 0.0
	if not over:
		var tt := "あなたたちの手番" if mine else "敵チームの手番"
		if ph != null and (not b.sel.is_empty() or (b.get("charm_view") != null and b.charm_view.armed())):
			tt = String(b.guide_text())      # スマホ：引っぱっている間・チャームの使い道を選ぶ間の案内は、手番の札の所に
		var tr := col_tag(ci, Vector2(float(b.sz.x) * 0.5, my), tt, 16 if ph == null else 32, C_ALLY if mine else C_FOE)
		if burning:
			# 残りの秒は、手番の札の左どなりに（駒の列に掛からない、線の上）
			var ct := "%d" % int(ceilf(float(b.turn_left)))
			col_tag(ci, Vector2(tr.position.x - 15.0 - (U.tsize(f_head, ct, 32).x + 18.0) * 0.5, my), ct, 32, C_ATK)
		elif ph == null:
			var nth := "%d 手番目" % int(v.turns)
			ci.draw_rect(Rect2(snap(Vector2(tr.end.x + 3.0, my - 12.0)), Vector2(U.tsize(f_body, nth, 16).x + 18.0, 24.0)), Color(String(_tone_set.g1)))      # 字に点線を通さない
			tl(ci, f_body, Vector2(tr.end.x + 12.0, my), nth, 16, BONE_SOFT)


## 二人の名前の小札だけ（駒より上の層）。
func draw_split_tags(ci: CanvasItem) -> void:
	if not (battle.phase in ["play", "over"]) or battle.v.is_empty():
		return
	_turn_tag(ci)
	_split_each(ci, true)


func _split_each(ci: CanvasItem, tags: bool) -> void:
	var b = battle
	for team in 2:
		var x: float = b.split_x(team)
		if is_nan(x):
			continue
		var y: float = b.row_y(team)
		var h: float = roundf(float(b.row_w(team)) * 0.7)
		var col: Color = C_ALLY if team == 0 else C_FOE
		x = roundf(x / 3.0) * 3.0
		if not tags:
			dash_line(ci, Vector2(x, y - h), Vector2(x, y + h), 3.0, 6.0, 6.0, Color(col, 0.55))
			continue
		if b.get("ph") != null and team == 1:
			continue      # スマホ：上の列の名前は、敵の王の板に隠れる（左右は、上の席と同じ並び）
		var ty := y + h + 18.0 if team == 0 else y - h - 10.0      # 敵の列は、上の「手札 N・山 N」の字に重ならない高さ（12-24）
		var ln := String(b.seat_name(1 if team == 0 else 2)).substr(0, 8)
		var rn := String(b.seat_name(0 if team == 0 else 3)).substr(0, 8)
		var lw := U.tsize(f_head, ln, 16).x + 18.0
		var rw := U.tsize(f_head, rn, 16).x + 18.0
		line_tag(ci, Vector2(x - 9.0 - lw * 0.5, ty), ln, col, false)
		line_tag(ci, Vector2(x + 9.0 + rw * 0.5, ty), rn, col, false)


func _foe_seat(ci: CanvasItem, r: Rect2, seat: int, v: Dictionary) -> void:
	var nm: String = battle.seat_name(seat)
	var n := int(v.hand_n[seat])
	var ph = battle.get("ph")
	_card_backs(ci, Vector2(r.position.x, 6.0 if ph == null else -9.0), n, 60.0, 84.0, battle.foe_span(r), C_FOE, _lift(seat), 12.0)
	var ty := 108.0 if ph == null else 102.0
	var fs := 16 if ph == null else 24
	nm = clip_n(nm, fs, r.size.x * 0.4)
	tl(ci, f_head, Vector2(r.position.x, ty), nm, fs, C_FOE)
	tl(ci, f_body, Vector2(r.position.x + U.tsize(f_head, nm, fs).x + 12.0, ty), "手札 %d" % n, fs, BONE_SOFT)
	if plate_kind == "old" or ph != null:
		t_r(ci, f_body, Vector2(r.end.x, ty), "山 %d" % int(v.deck_n[seat]), fs, BONE_SOFT)
	else:      # 手札のすぐ右に並べる（離れた右の端に1つだけ浮かせない）
		tl(ci, f_body, Vector2(r.position.x + U.tsize(f_head, nm, fs).x + 24.0 + U.tsize(f_body, "手札 %d" % n, fs).x, ty), "山 %d" % int(v.deck_n[seat]), fs, BONE_SOFT)
	if has_coin(seat):
		coin_tag(ci, Vector2(r.position.x + _backs_w(n, 60.0, battle.foe_span(r)) * 0.5, 78.0 if ph == null else 60.0))
	if bool(battle.done[seat]) and int(v.turn_team) == 1 and not bool(v.over):
		col_tag(ci, Vector2(r.get_center().x, ty), "終えた", 16, C_ACT)


## 重ねた裏の札の、全体の幅（_card_backs と同じ並び）。
func _backs_w(n: int, w: float, span: float) -> float:
	return w + maxf(0.0, n - 1.0) * minf(roundf(w * 0.66), (span - w) / maxf(1.0, n - 1.0))


## その席の手札に、後攻のコインが残っているか。配られる所は全員が見ているので、だれが持っているかは4人に見せる（12-26 の試遊「コイン味方にあるの忘れてた」）。
func has_coin(seat: int) -> bool:
	var g = battle.g
	return g != null and seat < (g.s.seats as Array).size() and (g.s.seats[seat].hand as Array).has(TagCards.COIN)


func coin_tag(ci: CanvasItem, c: Vector2) -> void:
	col_tag(ci, c, "コイン", 16, C_ATK)


## 敵のゴールドの欄に書く名前。スマホの字では、長い名前が2字と「…」だけになって、どちらの敵か分からない。そのときは右の記録と同じ「敵A」「敵B」。
func _foe_name(seat: int, big: bool) -> String:
	var nm := String(battle.seat_name(seat))
	if big and U.tsize(f_body, nm, 16).x > 66.0:
		return "敵A" if seat == 2 else "敵B"
	return clip_n(nm, 16, 66.0)


## 敵チームのゴールド（右の列のいちばん上）。自分たちの欄と同じ並びで、左＝左上の敵だけ・まんなか＝共有・右＝右上の敵だけ。
## 敵の手番の間は、いま残っているぶんを塗りで。自分たちの手番の間は、次の敵の手番に使えるぶんを枠だけで（12-26 の試遊「相手のマナも、自分と同じように出して」）。
func _foe_gold(ci: CanvasItem, r: Rect2, v: Dictionary) -> void:
	var g = battle.g
	if g == null or (g.s.seats as Array).size() < 4:
		return
	var big: bool = battle.get("ph") != null
	var now: bool = int(v.turn_team) == 1 and not bool(v.over)
	var own := int(g.cfg.get("personal_mana", 0))
	var a: Array = mana_private(2) if now else [own, own]
	var c: Array = mana_private(3) if now else [own, own]
	var mx := int(v.mana_max[1]) if now else int((Hints.next_mana(g, 1, 0, false) as Array)[1])
	var left := int(v.mana) if now else mx
	plate(ci, r, LINE, "mana")
	var head := "敵のゴールド" if now else "敵の次の手番"
	line_tag(ci, Vector2(r.position.x + 15.0 + (U.tsize(f_head, head, 16).x + 18.0) * 0.5, r.position.y), head, C_FOE, false)
	var x0 := r.position.x + 18.0
	var x1 := r.end.x - 18.0
	var ny := r.position.y + (31.0 if not big else 39.0)
	if int(a[1]) > 0:
		var na := _foe_name(2, big)
		tl(ci, f_body, Vector2(x0, ny), na, 16, C_FOE)
		_mana_num(ci, Vector2(x0 + U.tsize(f_body, na, 16).x + 6.0, ny), str(a[0]), C_FOE, now and int(a[0]) > 0, false)
	if int(c[1]) > 0:
		var nw := _mana_num(ci, Vector2(x1, ny), str(c[0]), C_FOE, now and int(c[0]) > 0, true)
		t_r(ci, f_body, Vector2(x1 - nw - 6.0, ny), _foe_name(3, big), 16, C_FOE)
	var lw := U.tsize(f_body, "共有", 16).x + 6.0
	var fw := pnum_size(str(left), 4.0).x + (pnum_size(str(mx), 3.0).x + 27.0 if now else 0.0)
	var sx := roundf(r.get_center().x - (lw + fw) * 0.5)
	tl(ci, f_body, Vector2(sx, ny), "共有", 16, C_MANA_SHARE)
	if now:
		_mana_frac(ci, Vector2(sx + lw + fw, ny), left, mx, C_MANA_SHARE, 4.0)
	else:
		_mana_num(ci, Vector2(sx + lw, ny), str(mx), C_MANA_SHARE, false, false)
	# 升
	var top := maxi(10, left)
	var priv := int(a[1]) + int(c[1])
	var gaps := (12.0 if int(a[1]) > 0 else 0.0) + (12.0 if int(c[1]) > 0 else 0.0)
	var room := x1 - x0 + 6.0 - gaps
	var pw := 30.0 if priv <= 2 else floorf(room / (top + priv))
	var cw := floorf((room - pw * priv) / top)
	var x := x0
	for gr in [[int(a[0]), int(a[1]), int(a[1]), C_FOE, pw], [left, mx, top, C_MANA_SHARE, cw], [int(c[0]), int(c[1]), int(c[1]), C_FOE, pw]]:
		for i in int(gr[2]):
			var cr := Rect2(snap(Vector2(x, r.position.y + (51.0 if not big else 63.0))), Vector2(float(gr[4]) - 6.0, 12.0 if not big else 15.0))
			x += float(gr[4])
			if now and i < int(gr[0]):
				ci.draw_rect(cr, gr[3])
			elif i < int(gr[1]):
				ci.draw_rect(cr, Color(gr[3], 0.16))
				ci.draw_rect(cr.grow(-1.5), Color(gr[3], 0.6), false, 3.0)
			else:
				dash_rect(ci, cr, 3.0, 3.0, 6.0, Color(BONE, 0.3))
		if int(gr[2]) > 0:
			x += 12.0


func _mate(ci: CanvasItem, r: Rect2, v: Dictionary) -> void:
	var m := int(battle.me) ^ 1
	var both: bool = battle.duo != null and battle.duo.on()      # 二人分を動かす：手札は duo_view.gd が表で並べる
	plate(ci, r, C_ALLY, "mate")
	col_tag(ci, Vector2(r.position.x + 48.0, r.position.y), String(battle.seat_name(m)).substr(0, 8), 16, C_ALLY)
	if battle.get("ph") == null:
		tl(ci, f_body, Vector2(r.position.x + 96.0, r.position.y + 24.0), TagCards.preset_name(String(v.deck[m])), 16, BONE)
	t_r(ci, f_body, Vector2(r.end.x - 18.0, r.position.y + 24.0 + (6.0 if battle.get("ph") != null else 0.0)), "山 %d" % int(v.deck_n[m]), 16, BONE_SOFT)
	var n := int(v.hand_n[m])
	if not both: _card_backs(ci, Vector2(r.position.x + 18.0, r.position.y + 42.0), n, 54.0, 78.0, r.size.x - 36.0 if plate_kind == "old" or battle.get("ph") == null else 150.0, C_ALLY, _lift(1), -12.0)      # スマホ：「待って」に掛からない幅
	if not both and has_coin(m):
		coin_tag(ci, Vector2(r.position.x + 18.0 + _backs_w(n, 54.0, r.size.x - 36.0 if plate_kind == "old" or battle.get("ph") == null else 150.0) * 0.5, r.position.y + 108.0))
	tl(ci, f_body, Vector2(r.position.x + 18.0, r.end.y - (33.0 if not both else 21.0)), "手札 %d" % n if not both else "押すと持ちかえる（Tab）" if battle.get("ph") == null else "押すと持ちかえる", 16, BONE_SOFT)
	# 相方が手番を終えたか
	if int(v.turn_team) == 0 and not bool(v.over) and not both:
		if bool(battle.done[1]):
			var dr := col_tag(ci, Vector2(r.end.x - 84.0, r.position.y), "手番を終えた", 16, C_ACT)
			stair_frame(ci, r.grow(6.0), 3.0, 2, C_ACT)
		else:
			col_tag(ci, Vector2(r.end.x - 66.0, r.position.y), "動いている", 16, BONE)
	# 「待って」
	var hb: Dictionary = battle.hold_btn
	var hr: Rect2 = hb.rect
	if bool(hb.show):
		if bool(hb.on) or bool(hb.hover):
			stair(ci, hr, 3.0, 1, BONE)
			tc(ci, f_head, hr.get_center(), String(hb.label), 16, INK)
		else:
			frame_box(ci, hr, 3.0, 1)
			tc(ci, f_head, hr.get_center(), String(hb.label), 16, BONE)
	# 吹き出し
	var say := String(v.say)
	if say != "":
		var rows := U.wrap_text(f_body, 16, say, r.size.x - 36.0)
		var h := 30.0 + rows.size() * 24.0
		var br := Rect2(snap(Vector2(r.position.x, r.position.y - h - 21.0)), Vector2(r.size.x, h))
		stair(ci, br, 3.0, 2, BONE)
		ci.draw_rect(Rect2(br.position.x + 36.0, br.end.y, 12.0, 6.0), BONE)
		ci.draw_rect(Rect2(br.position.x + 39.0, br.end.y + 6.0, 6.0, 6.0), BONE)
		var yy := br.position.y + 27.0
		for row in rows:
			tl(ci, f_body, Vector2(br.position.x + 18.0, yy), row, 16, INK)
			yy += 24.0


func _mana_panel(ci: CanvasItem, r: Rect2, v: Dictionary, mine: bool) -> void:
	var gain_t: float = battle.stage.mana_t
	var gain_n: int = battle.stage.mana_n
	plate(ci, r if plate_kind == "old" else r.grow_side(SIDE_BOTTOM, 6.0), LINE, "mana")
	if mana_rwb():
		_mana_three(ci, r, v, mine, gain_t, gain_n)
		_mana_foot(ci, r, v, mine)
		return
	tl(ci, f_body, Vector2(r.position.x + 18.0, r.position.y + 24.0), "ゴールド（二人で共有）", 16, BONE_SOFT)
	var mx := int(v.mana_max[0])
	var now := int(v.mana) if mine else 0
	var ny := r.position.y + (30.0 if plate_kind == "old" else 36.0)      # 上の辺の小札に、数字が掛からない高さ
	if mine:
		_mana_frac(ci, Vector2(r.end.x - 18.0, ny), now, mx)
	else:
		var txt := "%d" % mx
		var ns := pnum_size(txt, 5.0)
		pnum(ci, Vector2(r.end.x - 18.0 - ns.x * 0.5, ny), txt, 5.0, Color(C_MANA, 0.5))
	var x0 := r.position.x + 18.0
	var cw := floorf((r.size.x - 36.0 + 6.0) / 10.0)
	for i in 10:
		var cr := Rect2(snap(Vector2(x0 + i * cw, r.position.y + 60.0)), Vector2(cw - 6.0, 30.0))
		if i < now:
			stair(ci, cr, 3.0, 1, C_MANA)
			if mine and gain_t >= 0.0 and i >= now - gain_n and int(gain_t * 14.0) % 2 == 0:
				stair(ci, cr.grow(3.0), 3.0, 1, BONE)      # マナが増えた瞬間：増えた升が光る
		elif i < mx:
			stair_frame(ci, cr, 3.0, 1, Color(C_MANA, 0.7))
		else:
			dash_rect(ci, cr, 3.0, 3.0, 6.0, Color(BONE, 0.3))
	_mana_foot(ci, r, v, mine)


## 席だけが使えるマナ [いま残っている数, 升の数]。差し入れ（贈りマナ）も、受け取った人だけの物なのでここに入る。
func mana_private(seat: int) -> Array:
	var g = battle.g
	if g == null or seat >= (g.s.seats as Array).size():
		return [0, 0]
	var st: Dictionary = g.s.seats[seat]
	var now := int(st.get("pmana", 0)) + int(st.get("gift", 0))
	return [now, maxi(now, int(g.cfg.get("personal_mana", 0)))]


## マナの欄（三色）：左から 赤＝相方だけ・白＝共有・青＝自分だけ（相方の板は画面の左、自分は右）。上に名前と数字、下に升。
func _mana_three(ci: CanvasItem, r: Rect2, v: Dictionary, mine: bool, gain_t: float, gain_n: int) -> void:
	var me := int(battle.me)
	var mate := mana_private(me ^ 1)
	var own := mana_private(me)
	var mx := int(v.mana_max[0])
	var now := int(v.mana) if mine else 0
	var x0 := r.position.x + 18.0
	var x1 := r.end.x - 18.0
	var ny := r.position.y + 36.0
	var lw := U.tsize(f_body, "相方", 16).x + 6.0      # 字の幅は、スマホでは広くなる
	# 名前と数字
	if int(mate[1]) > 0:
		tl(ci, f_body, Vector2(x0, ny), "相方", 16, C_MANA_MATE)
		_mana_num(ci, Vector2(x0 + lw, ny), str(mate[0]) if mine else str(mate[1]), C_MANA_MATE, mine and int(mate[0]) > 0, false)
	if int(own[1]) > 0:
		var nw := _mana_num(ci, Vector2(x1, ny), str(own[0]) if mine else str(own[1]), C_MANA_OWN, mine and int(own[0]) > 0, true)
		t_r(ci, f_body, Vector2(x1 - nw - 6.0, ny), "自分", 16, C_MANA_OWN)
	var fw := pnum_size(str(now), 4.0).x + pnum_size(str(mx), 3.0).x + 27.0 if mine else pnum_size(str(mx), 4.0).x
	var left := roundf(r.get_center().x - (lw + fw) * 0.5)
	tl(ci, f_body, Vector2(left, ny), "共有", 16, C_MANA_SHARE)
	if mine:
		_mana_frac(ci, Vector2(left + lw + fw, ny), now, mx, C_MANA_SHARE, 4.0)
	else:
		_mana_num(ci, Vector2(left + lw, ny), str(mx), C_MANA_SHARE, false, false)
	# 升。組の間は少し空ける
	var top := maxi(10, now)
	var groups := [[mate, "mate"], [[now, mx, top], "share"], [own, "own"]]
	var priv := int(mate[1]) + int(own[1])
	var gaps := (12.0 if int(mate[1]) > 0 else 0.0) + (12.0 if int(own[1]) > 0 else 0.0)
	var room := x1 - x0 + 6.0 - gaps
	var pw := 30.0 if priv <= 2 else floorf(room / (top + priv))      # ひとりだけの升は少し大きく。差し入れで増えたら共有と同じ幅
	var cw := floorf((room - pw * priv) / top)
	var x := x0
	var hh := 18.0      # 細長い・角が丸いと、空の升が数字の「0」に見えるので、角ばった低い升
	for gr in groups:
		var n: Array = gr[0]
		var col := mana_col(String(gr[1]))
		var share: bool = String(gr[1]) == "share"
		var cnt := int(n[2]) if share else int(n[1])
		var w := cw if share else pw
		for i in cnt:
			var cr := Rect2(snap(Vector2(x, r.position.y + 63.0)), Vector2(w - 6.0, hh))
			x += w
			if mine and i < int(n[0]):
				ci.draw_rect(cr, col)
				if share and gain_t >= 0.0 and i >= now - gain_n and int(gain_t * 14.0) % 2 == 0:
					ci.draw_rect(cr.grow(3.0), C_ATK)      # 増えた升が光る（白の升なので琥珀で）
			elif i < int(n[1]):
				ci.draw_rect(cr, Color(col, 0.16))
				ci.draw_rect(cr.grow(-1.5), Color(col, 0.6), false, 3.0)
			else:
				dash_rect(ci, cr, 3.0, 3.0, 6.0, Color(BONE, 0.3))
		if cnt > 0:
			x += 12.0


## 数字1つ。x＝左の端（right なら右の端）。幅を返す。
func _mana_num(ci: CanvasItem, p: Vector2, txt: String, col: Color, lit: bool, right: bool) -> float:
	var w := pnum_size(txt, 4.0).x
	pnum(ci, p + Vector2(-w * 0.5 if right else w * 0.5, 0), txt, 4.0, col if lit else Color(col, 0.5))
	return w


## マナの欄の下の行（山の枚数）と、上の辺の小札。
func _mana_foot(ci: CanvasItem, r: Rect2, v: Dictionary, mine: bool) -> void:
	var now := int(v.mana) if mine else 0
	var deck_t := "%sの山 %d" % [String(battle.seat_name(battle.me)).substr(0, 8) if int(battle.me) == 1 else "あなた", int(v.deck_n[int(battle.me)])]
	tl(ci, f_body, Vector2(r.position.x + 18.0, r.end.y - 18.0), deck_t, 16, BONE_SOFT)
	# 足しの行（あるときだけ。板の上の辺に小さな札で）：自分だけのマナ・相方からの差し入れ・次の手番に増減するぶん
	# 次の手番のぶん（前借り・持ち越し）は「次の手番 −2（マナ 4）」＝増減と、次の手番のマナの見込み。減るなら注意の点線、増えるなら水色の線
	# 上の辺に並びきらない（板の幅を超える）ときは、次の手番の見込みだけを山の枚数の右へ（astra r3）
	var notes := _mana_notes(mine, now)
	var ws: Array = []
	var total := -9.0
	for n in notes:
		ws.append(U.tsize(f_head, String(n[0]), 16).x + 18.0)
		total += float(ws.back()) + 9.0
	var nx := r.end.x - 12.0
	for i in range(notes.size() - 1, -1, -1):
		var nt: String = notes[i][0]
		var nw: float = ws[i]
		var nc := Vector2(nx - nw * 0.5, r.position.y)
		var kind := String(notes[i][1])
		if kind in ["less", "more"] and total > r.size.x - 18.0:      # 左の端が板の枠の内側（6px）に収まらない
			nc = Vector2(r.position.x + 18.0 + U.tsize(f_body, deck_t, 16).x + 15.0 + nw * 0.5, r.end.y - 18.0)
		else:
			nx -= nw + 9.0
		match kind:
			"less":
				note_tag(ci, nc, nt, "warn")
			"more":
				line_tag(ci, nc, nt, mana_col("share"), false)      # 増えるぶんは共有マナの色の線
			_:
				col_tag(ci, nc, nt, 16, C_MANA)


## 共有マナの数字：残り（大きい・水色）と上限（小さい・薄い水色）を、升目の「／」で分けて右ぞろえに描く。
## 升目の数字（duo の DIG）には「/」の字形が無く、「6/6」が「6　6」に読めた（astra r2 ②）。右の端＝right.x、真ん中の高さ＝right.y。
const SLASH := ["00001", "00010", "00010", "00100", "01000", "01000", "10000"]


func _mana_frac(ci: CanvasItem, right: Vector2, now: int, mx: int, col: Color = C_MANA, big: float = 5.0) -> void:
	var sm := 3.0
	var bt := str(now)
	var st := str(mx)
	var bs := pnum_size(bt, big)
	var ss := pnum_size(st, sm)
	var bottom := right.y + bs.y * 0.5      # 小さい上限と「／」は、残りの数字の下の辺にそろえる
	var x := right.x - ss.x
	pnum(ci, Vector2(x + ss.x * 0.5, bottom - ss.y * 0.5), st, sm, Color(col, 0.75))
	x -= sm * 2.0 + 5.0 * sm
	for ry in SLASH.size():
		for rx in 5:
			if String(SLASH[ry])[rx] == "1":
				ci.draw_rect(Rect2(x + rx * sm, bottom - 7.0 * sm + ry * sm, sm, sm), Color(col, 0.75))
	x -= sm * 2.0 + bs.x
	pnum(ci, Vector2(x + bs.x * 0.5, right.y), bt, big, col)


## マナの足しの行 [文, 形]（0 のものは出さない）。形＝"fill"（水色の板）｜"less"（次の手番に減る）｜"more"（次の手番に増える）。
## 鍵は、箱によって無いこともある。次の手番の見込み＝基本（上限まで1ずつ増える）＋持ち越し−前借り（0 より下にはしない）。
func _mana_notes(mine: bool, now: int) -> Array:
	var out: Array = []
	var g = battle.g
	if g == null or (g.s.seats as Array).size() <= int(battle.me):
		return out
	var st: Dictionary = g.s.seats[int(battle.me)]
	var three := mana_rwb()      # 三色では、自分のマナも差し入れも青い升に入っている
	if not three and int(st.get("pmana", 0)) > 0:
		out.append(["自分のゴールド %d" % int(st.get("pmana", 0)), "fill"])
	if not three and int(st.get("gift", 0)) > 0:
		out.append(["差し入れ %d" % int(st.get("gift", 0)), "fill"])      # astra r3：言葉は「差し入れ」にそろえる（残り 0 は出さない）
	var nm: Array = Hints.next_mana(g, 0, now, mine)
	var nxt: int = nm[0]
	if nxt != 0:
		var sign := ("−%d" % -nxt) if nxt < 0 else ("+%d" % nxt)
		out.append(["次の手番 %s（ゴールド %d）" % [sign, int(nm[1])], "less" if nxt < 0 else "more"])
	return out


## 触れている札の言葉の説明（右上の欄）。1つの箱に全部を並べる：小札＋名前、その下に説明。
## entries＝卓の _gloss_of（{mark, name, desc, style: kw｜used｜state｜trig｜trig_on｜trig_off｜note}）。
func gloss_h(entries: Array, w: float) -> float:
	if entries.is_empty():
		return 0.0
	var h := 12.0
	for e in entries:
		h += (0.0 if String(e.style) == "flavor" else 30.0) + U.wrap_text(f_body, 16, String(e.desc), w - 30.0).size() * 21.0 + 12.0
	return h


## 札の文（フレーバー）のうち、幅 w の札の上に入りきらず、説明の板に出すもの（札の上に出ているなら ""）。
func flavor_aside(card: Dictionary, w: float) -> String:
	var f = cur_frame()
	var s: String = TagCards.flavor(String(card.get("id", ""))) if String(TagLab.val("card_flavor_at", "hover")) != "off" else ""
	return "" if s == "" or (f != null and f.has_method("flavor_on_card") and f.flavor_on_card(card, w)) else s


func draw_gloss2(ci: CanvasItem, entries: Array, r: Rect2) -> void:
	if entries.is_empty():
		return
	var box := Rect2(snap(r.position), snap(Vector2(r.size.x, gloss_h(entries, r.size.x))))
	frame_box(ci, box, 3.0, 2)
	var y := box.position.y + 12.0
	for i in entries.size():
		var e: Dictionary = entries[i]
		if i > 0:
			dash_line(ci, Vector2(box.position.x + 15.0, y - 7.5), Vector2(box.end.x - 15.0, y - 7.5), 3.0, 3.0, 6.0, BONE_SOFT)
		var x := box.position.x + 15.0
		var cy := y + 15.0
		var style := String(e.style)
		var nm := String(e.name)
		match style:
			"kw", "used", "state":
				# 駒に出ている小札と同じ形（小さく）＋名前。形で見せているときは、その絵と、手札の字の両方
				var cr := Rect2(x, cy - 12.0, 24.0, 24.0)
				var ik := String(e.get("k", ""))
				if shapes_on() and Power.has_icon(ik):
					var ic: Color = Power.TINT.get(ik, BONE)
					Power.icon(ci, cr.get_center(), ik, 2.0, BONE_SOFT if style == "used" else ic)
				elif style == "kw":
					stair(ci, cr, 3.0, 1, BONE)
					tc(ci, f_head, cr.get_center(), String(e.mark), 16, INK2)
				elif style == "used":
					dash_rect(ci, cr, 3.0, 3.0, 3.0, BONE)
					tc(ci, f_head, cr.get_center(), String(e.mark), 16, BONE_SOFT)
				else:
					stair_frame(ci, cr, 3.0, 2, BONE)
					tc(ci, f_head, cr.get_center(), String(e.mark), 16, BONE)
				tl(ci, f_head, Vector2(x + 33.0, cy), nm, 16, BONE_SOFT if style == "used" else BONE)
			"flavor":
				pass      # 札の文：見出しは付けない
			"trig_on":
				# 条件つきの効果：いま出したら起きる
				var tw := U.tsize(f_head, nm, 16).x + 18.0
				var tr := col_tag(ci, Vector2(x + tw * 0.5, cy), nm, 16, C_ACT)
				tl(ci, f_body, Vector2(tr.end.x + 12.0, cy), String(e.get("note", "いま出すと起きる")), 16, C_ACT)
			"trig_off", "trig":
				var tw2 := U.tsize(f_head, nm, 16).x + 18.0
				var tr2 := Rect2(snap(Vector2(x, cy - 12.5)), snap(Vector2(tw2, 25.0)))
				dash_rect(ci, tr2, 3.0, 3.0, 3.0, BONE_SOFT)
				tc(ci, f_head, tr2.get_center(), nm, 16, BONE)
				if style == "trig_off":
					tl(ci, f_body, Vector2(tr2.end.x + 12.0, cy), String(e.get("note", "いまは起きない")), 16, BONE_SOFT)
			_:
				var tw3 := U.tsize(f_head, nm, 16).x + 18.0
				inv_tag(ci, Vector2(x + tw3 * 0.5, cy), nm, 16)
		var yy := y + (0.0 if style == "flavor" else 30.0) + 10.5
		for row in U.wrap_text(f_body, 16, String(e.desc), box.size.x - 30.0):
			tl(ci, f_body, Vector2(box.position.x + 15.0, yy), row, 16, BONE_SOFT.lightened(0.15) if style == "flavor" else BONE)
			yy += 21.0
		y = yy - 10.5 + 12.0


## 知らせの1行：対戦中は、案内の行の所（手札のすぐ上）に細い箱で出す。駒の列には掛けない。ほかの画面は土台のまま。
func draw_toast(ci: CanvasItem, text: String, alpha: float) -> void:
	if String(battle.phase) != "play":
		super(ci, text, alpha)
		return
	if text == "" or alpha <= 0.0:
		return
	if alpha < 0.3 and fmod(alpha * 20.0, 1.0) < 0.5:
		return
	var c := Vector2(battle.sz.x * 0.5, battle.hand_top() - 18.0)
	var fs := 16
	if battle.get("ph") != null:
		fs = 32 if U.tsize(f_body, text, 32).x < battle.sz.x * 0.6 else 24
		c.y -= 12.0
	var w := U.tsize(f_body, text, fs).x + 48.0
	var r := Rect2(snap(c - Vector2(w * 0.5, fs * 0.5 + 8.5)), snap(Vector2(w, fs + 17.0)))
	frame_box(ci, r, 3.0, 1)
	tc(ci, f_body, r.get_center(), text, fs, BONE)


# ================================================================ 重ねる画面
func draw_title(ci: CanvasItem) -> void:
	# 題字と版だけ。まんなかのパターン選び（① パターン → ② デッキの作り方 → ③ 山 → はじめる）は menu_view.gd、端の小さなボタンは卓の ui_btns
	var b = battle
	var sz: Vector2 = b.sz
	var o := Vector2(roundf((sz.x - 1920.0) * 0.5), roundf((sz.y - 1080.0) * 0.5))
	if b.home != null and b.home.on():
		b.home.draw_back(ci)
		return
	ci.draw_rect(Rect2(Vector2.ZERO, sz), back_col())
	tl_bold(ci, f_head, o + Vector2(180, 84), "レガリオン　2vs2", 64, BONE)
	tl(ci, f_body, o + Vector2(183, 141), "盤とゴールドとライフを、相方と分け合う。手札は見せ合えない。", 16, BONE)
	# 下の端のボタンに触れている間だけ、その一言
	for d in b.ui_btns:
		if bool(d.hover) and d.has("tip"):
			tl(ci, f_body, o + Vector2(1068, 936), String(d.tip), 16, BONE_SOFT)
	tc(ci, f_body, Vector2(sz.x * 0.5, o.y + 1026.0), String(b.version_line), 16, BONE_SOFT)


## 試合のあとの画面（結果・ふり返り・総当たりの順位・次の一手）は over_view.gd が自分で描く（卓の子。手札より上に重なる）。
## ここは仲立ちだけ：決着して出来事の再生が終わったら板を開く／マウスを渡す（受けたら true）。
const OverView = preload("res://src/tag/over_view.gd")


func draw_over(_ci: CanvasItem) -> void:
	OverView.ensure(battle)


## 卓の _show(e) の頭から、出来事ごとに1回（決着の出来事で、結果の画面が開く用意をする）。
func over_feed(e: Dictionary) -> void:
	OverView.feed(battle, e)


func over_roi() -> Rect2:
	var ov = OverView._find(battle)
	return ov.roi() if ov != null else Rect2()


func over_move(p: Vector2) -> bool:
	return OverView.mouse_move(battle, p)


func over_down(p: Vector2) -> bool:
	return OverView.mouse_down(battle, p)


## オンラインの待ち合わせ（部屋の番号を打つ → 席を選ぶ → はじめる）。
func draw_lobby(ci: CanvasItem) -> void:
	var b = battle
	var sz: Vector2 = b.sz
	var cx := sz.x * 0.5
	ci.draw_rect(Rect2(Vector2.ZERO, sz), back_col())
	if String(b.phase) == "code" and plate_kind == "frame" and b.get("ph") == null:
		plate(ci, Rect2(cx - 762, 174, 516, 744), LINE, "sub")
		plate(ci, Rect2(cx - 210, 174, 972, 744), LINE, "main")
	tc_bold(ci, f_head, Vector2(cx, 105 if plate_kind == "frame" else 130), "みんなで遊ぶ", 48, BONE)
	if String(b.phase) == "code":
		tc(ci, f_body, Vector2(cx - 504, 324), "一覧に「%s」と表示されます" % b.my_name, 16, BONE_SOFT)
		tc(ci, f_body, Vector2(cx - 504, 465), "番号で入る", 32, BONE_SOFT)
		tc_bold(ci, f_head, Vector2(cx - 504, 525), (String(b.room_typed) + "____").substr(0, 4), 48, BONE)
		tc_bold(ci, f_head, Vector2(cx + 135, 237), "部屋一覧　%d件" % b.rooms.size(), 32, BONE if plate_kind == "frame" else C_MANA)
		tc(ci, f_body, Vector2(cx + 135, 282), "部屋を作った人の名前を選ぶ　／　5秒ごとに更新", 16, BONE_SOFT)
		if b.rooms.is_empty():
			tc(ci, f_body, Vector2(cx + 276, 525), b.rooms_note, 32, BONE)
			tc(ci, f_body, Vector2(cx + 276, 591), "友達が公開の部屋を作ると、ここに表示されます", 16, BONE_SOFT)
		tc(ci, f_body, Vector2(cx, sz.y - 96.0), String(b.version_line), 16, BONE_SOFT)
		return
	tc_bold(ci, f_head, Vector2(cx, 222), "部屋 %s" % String(b.room), 32, BONE)
	tc(ci, f_body, Vector2(cx, 282), String(b.share_line), 16, BONE_SOFT)
	var st := String(b.net_status)
	if st != "open":
		tc(ci, f_body, Vector2(cx, 330), "中継につないでいる…" if st == "connecting" else ("部屋がいっぱい" if st == "full" else "つながっていない。つなぎ直している…"), 16, BONE)
	else:
		var bm := String(b.lob.get("build", "preset"))
		var how := "どの山を持つかも、席で決まる" if bm == "preset" else ("デッキは、はじめてから作る：%s" % String(b.BUILD_NAME[bm]))
		tc(ci, f_body, Vector2(cx, 330), "玉座戦　1 vs 1 vs 1 vs 1　席を選ぶ。空席にはボットが入る。" if bm=="throne" else "席をクリックして座る（同じチームの2人が相方。%s）" % how, 16, BONE)
	for c in 4:
		var d: Dictionary = b.lobby_btns[c]
		var r: Rect2 = d.rect
		var tx: Array = b.lobby_text(c)
		var fill: bool = bool(tx[2]) or bool(d.hover)
		if fill:
			stair(ci, r, 3.0, 2, BONE)
		else:
			frame_box(ci, r, 3.0, 2)
		var fg := INK if fill else BONE
		tc(ci, f_body, Vector2(r.get_center().x, r.position.y + 36.0), String(tx[0]), 16, fg)
		tc_bold(ci, f_head, Vector2(r.get_center().x, r.position.y + 90.0), String(tx[1]), 32, fg)
		if b.get("ph") == null:
			tc(ci, f_body, Vector2(r.get_center().x, r.end.y - 21.0), "キー %d" % (c + 1), 16, Color(fg, 0.7))
	# この部屋の決まり（パターン。選ぶのは親＝座っている中でいちばん若い席）と、はじめる
	_lobby_rule(ci, Rect2(roundf(cx - 630.0), 734.0, 840.0, 126.0))
	var sb: Dictionary = b.lobby_start
	m_btn(ci, sb.rect, "はじめる", "cta", bool(sb.hover), 32)
	tc(ci, f_body, Vector2(cx, sz.y - 60.0), "全員が座ってから「はじめる」。空席はボット。対戦中に切れたら同じタブで再読み込み。", 16, BONE_SOFT)
	tc(ci, f_body, Vector2(cx, sz.y - 96.0), String(b.version_line), 16, BONE_SOFT)


## 待ち合わせの「この部屋の決まり」：パターンの名前と、新しく試す言葉の小札。右の「？」「選ぶ」は卓の ui_btns。
func _lobby_rule(ci: CanvasItem, r: Rect2) -> void:
	var b = battle
	frame_box(ci, r, 3.0, 2)
	var x := r.position.x + 24.0
	var w := r.size.x - 48.0 - 174.0      # 右のボタンのぶんを空ける
	if String(b.lob.get("build", "preset")) == "throne":
		tl(ci, f_body, Vector2(x, r.position.y + 24.0), "個人戦", 16, BONE_SOFT)
		tl_bold(ci, f_head, Vector2(x, r.position.y + 63.0), "玉座戦", 32, BONE)
		tl(ci, f_body, Vector2(x, r.position.y + 102.0), "1 vs 1 vs 1 vs 1。専用の30枚を全員が使う（パターンは使わない）。", 16, BONE_SOFT)
		return
	var d: Dictionary = b.Patterns.get_def(String(b.lob.get("pattern", "")))
	var host: String = b.host_name()
	var who := "この部屋のパターン"
	if host != "":
		who += "　選ぶのは%s" % ("あなた（いちばん若い席）" if bool(b.can_pick()) else "%s（いちばん若い席）" % host)
	tl(ci, f_body, Vector2(x, r.position.y + 24.0), who, 16, BONE_SOFT)
	var nm := String(d.get("name", ""))
	var fs := 32 if U.tsize(f_head, nm, 32).x <= w else 16
	tl_bold(ci, f_head, Vector2(x, r.position.y + 63.0), clip_n(nm, fs, w), fs, BONE)
	# 名前の右の空きに、そのパターンの一文（1行に入らなければ2行。それでも余れば「…」）
	var nw: float = U.tsize(f_head, nm, fs).x + 30.0
	if w - nw >= 160.0:
		var rows: Array = wrap_nice(f_body, 16, String(d.get("note", "")), w - nw)
		if rows.size() <= 1:
			tl(ci, f_body, Vector2(x + nw, r.position.y + 66.0), String(d.get("note", "")), 16, BONE_SOFT)
		else:
			tl(ci, f_body, Vector2(x + nw, r.position.y + 54.0), String(rows[0]), 16, BONE_SOFT)
			tl(ci, f_body, Vector2(x + nw, r.position.y + 75.0), String(rows[1]) if rows.size() == 2 else clip16(String(rows[1]) + "…", w - nw), 16, BONE_SOFT)
	var cx := x
	for kw in (d.get("kws", []) as Array).slice(0, 3):
		cx = m_chip(ci, Vector2(cx, r.position.y + 102.0), String(kw), true).end.x + 9.0
	var by := String(d.get("by", ""))
	if by != "":
		t_r(ci, f_body, Vector2(x + w, r.position.y + 102.0), "作：" + by, 16, BONE_SOFT)


# ---------------------------------------------------------------- 題・待ち合わせ・LAB の部品（menu_view.gd・lab_view.gd も使う）
## 押せる箱。kind：""＝枠／"go"＝進む（緑の枠）／"cta"＝いちばん大事な「進む」（緑の塗り）／"on"＝選んでいる（塗り）／"tab"＝選んでいない（薄い枠）
##           ／"off"＝いまは選べない（点線・薄い字。触れても変わらない）。
## 大事な「進む」（はじめる・次へ・合意）は、手番を終えると同じ血の色の板。ほかは鉄の線の箱で、触れると骨色が左から走る。
func m_btn(ci: CanvasItem, r: Rect2, label: String, kind: String = "", hov: bool = false, fs: int = 16) -> void:
	var s := label if label.length() <= 1 else clip_n(label, fs, r.size.x - 18.0)
	var q := btn_box(ci, r, kind, hov)
	if s == "":
		return
	if kind == "off":
		tc(ci, f_head, r.get_center(), s, fs, q[1])
	else:
		tc_bold(ci, f_head, (q[0] as Rect2).get_center(), s, fs, q[1])


const BLOOD_BTN := Color("74090f")
const BLOOD_HOT := Color("b3151f")


## ボタンの箱だけ描く。戻り値 [いまの箱（浮き沈みのぶん動いている）, 字の色]。手触りは feel.gd。
func btn_box(ci: CanvasItem, r: Rect2, kind: String, hov: bool, cut: int = 2) -> Array:
	if kind == "off":
		stair(ci, r, 3.0, cut, INK2)
		dash_rect(ci, r, 3.0, 6.0, 6.0, Color(BONE, 0.3))
		return [r, Color(BONE, 0.4)]
	var f: Vector2 = battle.feel.st(ci, r, hov) if battle.get("feel") != null else Vector2(1.0 if hov else 0.0, 0.0)
	var h := f.x
	var q := r
	if f.y > 0.35:
		q.position.y += 3.0      # 押した：沈む
	elif h > 0.45:
		q.position.y -= 3.0      # 触れた：浮いて、下に影
		stair(ci, Rect2(r.position + Vector2(0, 3), r.size), 3.0, cut, INK2)
	var go: bool = kind == "go" or kind == "cta"
	if plate_kind != "frame":
		if kind == "cta":
			if hov:
				stair_frame(ci, q.grow(6.0), 3.0, cut, C_ACT)
			stair(ci, q, 3.0, cut, C_ACT)
			return [q, INK2]
		_btn_fill(ci, q, INK2, C_ACT if go else BONE, 1.0 if kind == "on" else h, cut)
		if kind != "on" and h < 1.0:
			stair_frame(ci, q, 3.0, cut, C_ACT if go else (Color(LINE, 0.6) if kind == "tab" else LINE))
		return [q, INK2 if (kind == "on" or h > 0.5) else (C_ACT if go else BONE)]
	if go:
		var a := BLOOD_BTN.lerp(Color.WHITE, f.y * 0.3)
		var b := BLOOD_HOT.lerp(Color.WHITE, f.y * 0.3)
		if r.size.y >= 50.0 and r.size.x >= 120.0:
			var px := 2.0 if r.size.y >= 72.0 else 1.0
			_btn_fill(ci, q.grow(-3.0 * px), a, b, h, 0)
			_iron(ci, q, "U", px)
		else:
			_btn_fill(ci, q, a, b, h, cut)
			stair_frame(ci, q, 3.0, cut, Color("e3202b").lerp(BONE, h))
		return [q, BONE]
	if kind == "tab":      # 選んでいない側：触れても「選んだ」色にはしない（浮いて、明るくなるだけ）
		_btn_fill(ci, q, INK2, Color(String(_tone_set.g2)).lightened(0.08 + f.y * 0.3), h, cut)
		stair_frame(ci, q, 3.0, cut, Color(LINE, 0.6).lerp(BONE, h))
		return [q, BONE]
	var on: bool = kind == "on"
	_btn_fill(ci, q, INK2, BONE if f.y <= 0.0 else BONE.lerp(Color.WHITE, f.y), 1.0 if on else h, cut)
	if not on:
		stair_frame(ci, q, 3.0, cut, LINE.lerp(BONE, h))
	return [q, INK2 if (on or h > 0.5) else BONE]


## 地の色 a の上を、色 b が左から h のぶん走る。
func _btn_fill(ci: CanvasItem, r: Rect2, a: Color, b: Color, h: float, cut: int) -> void:
	if h >= 1.0:
		stair(ci, r, 3.0, cut, b)
		return
	stair(ci, r, 3.0, cut, a)
	if h > 0.0:
		var w := roundf((r.size.x - 6.0) * (1.0 - (1.0 - h) * (1.0 - h)) / 3.0) * 3.0
		ci.draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(w, r.size.y - 6.0)), b)


## 折り返し。2行になるときは、句読点の後ろで切れるなら、そこで切る（「押し／切る側。」のように語の途中で切れるのをさける）。
## 句読点で切れない・3行以上になる文は、U.wrap_text のまま。
func wrap_nice(font: Font, size: int, s: String, width: float) -> Array:
	var rows: Array = Array(U.wrap_text(font, size, s, width))
	if rows.size() != 2:
		return rows
	var best := -1
	var best_d := 9999
	for i in range(1, s.length() - 1):
		if not "、。：）」".contains(s[i - 1]) or "、。：）」".contains(s[i]):
			continue
		var d: int = absi(i - (s.length() - i))
		if d < best_d and U.tsize(font, s.substr(0, i), size).x <= width and U.tsize(font, s.substr(i).strip_edges(), size).x <= width:
			best = i
			best_d = d
	if best < 0:
		return rows
	return [s.substr(0, best), s.substr(best).strip_edges()]


func m_chip_w(text: String, fs: int = 16) -> float:
	return snap(Vector2(U.tsize(f_head, text, fs).x + 18.0, 0.0), 3.0).x


## 言葉の小札。p は左端・縦の真ん中。fresh＝新しく試す言葉（塗り）／ほかは枠だけ。hov＝触れている（外に輪）。
## on_bone＝骨色の板の上に置く（色を入れ替える）。戻り値は札の四角。
func m_chip(ci: CanvasItem, p: Vector2, text: String, fresh: bool, hov: bool = false, on_bone: bool = false, fs: int = 16) -> Rect2:
	var h := snap(Vector2(0.0, float(fs) + 9.0), 3.0).y
	var r := Rect2(Vector2(roundf(p.x), roundf(p.y - h * 0.5)), Vector2(m_chip_w(text, fs), h))
	var fg := INK2 if on_bone else BONE
	var bg := BONE if on_bone else INK2
	if hov:
		stair_frame(ci, r.grow(6.0), 3.0, 1, fg)
	if fresh:
		stair(ci, r, 3.0, 1, fg)
		tc(ci, f_head, r.get_center(), text, fs, bg)
	else:
		stair(ci, r, 3.0, 1, bg)
		stair_frame(ci, r, 3.0, 1, Color(fg, 0.6))
		tc(ci, f_head, r.get_center(), text, fs, fg)
	return r


## 見出し：番号の小札（"" なら無し）＋名前、右へ点線。p は左端・縦の真ん中、w は点線の終わりまでの幅。
func m_head(ci: CanvasItem, p: Vector2, num: String, text: String, w: float) -> void:
	var x := roundf(p.x)
	if num != "":
		x = inv_tag(ci, Vector2(x + 15.0, p.y), num, 16).end.x + 12.0
	tl(ci, f_head, Vector2(x, p.y), text, 16, BONE)
	var tx := x + U.tsize(f_head, text, 16).x + 15.0
	if p.x + w > tx + 12.0:
		dash_line(ci, Vector2(tx, roundf(p.y)), Vector2(roundf(p.x + w), roundf(p.y)), 3.0, 3.0, 9.0, Color(BONE, 0.3))


## 重ねる画面の下じき（下の画面を網で暗くする）。
func m_dim(ci: CanvasItem, solid: bool = false) -> void:
	if solid:
		ci.draw_rect(Rect2(Vector2.ZERO, battle.sz), back_col())      # 画面いっぱいの重ね画面：うしろの字を残さない
	else:
		dither_rect(ci, Rect2(Vector2.ZERO, battle.sz), 13, INK2)


## 押せるボタン（卓の ui_btns）。go＝緑の枠、num＝大きい数字、big＝大きい見出し、on／tab＝選んでいる／選んでいない切り替え。
func draw_ui_btns(ci: CanvasItem) -> void:
	draw_concede(ci)
	if battle.get("ph") != null:
		battle.ph.draw_under(ci)      # スマホ：「≡」の板の下地
	for d in battle.ui_btns:
		var r: Rect2 = d.rect
		var hov: bool = bool(d.hover)
		var kind := String(d.kind)
		if d.has("home"):      # PC のホーム
			battle.home.draw_btn(ci, d)
			continue
		if d.has("sub"):      # スマホの大きなボタン（見出しと、その下の一言）
			battle.ph.draw_btn(ci, d, hov)
			continue
		var fs := 48 if kind == "num" else (32 if (kind == "big" or (r.size.y >= 54.0 and r.size.x > (130.0 if battle.get("ph") == null else 90.0))) else 16)
		if U.tsize(f_head, String(d.label), fs).x > r.size.x - 24.0:
			fs = 16
		m_btn(ci, r, String(d.label), "" if kind in ["num", "big"] else kind, hov, fs)


func draw_concede(ci: CanvasItem) -> void:
	var b = battle
	if b.phase != "play" or b.g == null or bool(b.g.s.over) or b.spectator or not b.g.conceding(1) or b.g.conceding(0):
		return
	var r: Rect2 = b.concede_rect()
	frame_box(ci, r, 3.0, 2)
	stair_frame(ci, r, 3.0, 2, C_ALLY)
	if b.get("ph") != null:
		tc(ci, f_head, Vector2(r.get_center().x, r.position.y + 60.0), "%sが投了を申し出た。" % String(b.seat_name(1)).substr(0, 8), 48, C_ALLY)
		tc(ci, f_body, Vector2(r.get_center().x, r.position.y + 126.0), "二人とも投了すると、あなたたちの負け。", 32, BONE)
		return
	tc(ci, f_head, Vector2(r.get_center().x, r.position.y + 39.0), "%sが投了を申し出た。" % String(b.seat_name(1)).substr(0, 8), 32, C_ALLY)
	tc(ci, f_body, Vector2(r.get_center().x, r.position.y + 78.0), "あなたも投了する？　二人とも投了すると、あなたたちの負け。", 16, BONE)


## 最初のルール説明：本物の画面の絵を暗くして、話している所だけ明るく残す。
## 対戦中の「成績」の板（総当たり）。左上の「成績」のボタンの下に開く。順位・3戦の勝ち負け・勝ち数・勝った試合の残りライフの合計と、終えた試合の結果。
func draw_series_panel(ci: CanvasItem) -> void:
	if battle.get("ph") != null:
		var k := 1.55
		battle.ph.zoomed(ci, Vector2(battle.sz.x * 0.5 - 372.0 * k, 540.0 - 410.0 * k).max(Vector2(-900, -230)), k, _series_panel.bind(ci))
		return
	_series_panel(ci)


func _series_panel(ci: CanvasItem) -> void:
	var b = battle
	var d: Dictionary = b.series_board()
	var games: Array = d.games
	var h := 402.0 + maxf(1.0, float(games.size())) * 30.0
	var P := Rect2(42.0, 156.0, 660.0, h)
	frame_box(ci, P, 3.0, 3, INK2)
	var x := P.position.x
	var y := P.position.y
	var right := P.end.x - 30.0
	var two := bool(d.get("two", false))      # 二番勝負（12-22）：2戦・順位は 勝ち勝ち＞勝ち負け＞負け勝ち＞負け負け
	var ng := int(d.get("ng", 3))
	tl_bold(ci, f_head, Vector2(x + 30.0, y + 42.0), "二番勝負の成績" if two else "総当たりの成績", 32, BONE)
	t_r(ci, f_body, Vector2(right, y + 42.0), ("いま %d戦目" if two else "いま 第%d戦") % (int(d.i) + 1), 16, BONE_SOFT)
	var rule := "勝ち数 → 勝った試合の残りライフの合計 → 後の勝ち" if String(d.rule) == "wins" else "勝ち点（1戦目 1・2戦目 2・3戦目 3）"
	if two:
		rule = "勝ち勝ち 1位・勝ち負け 2位・負け勝ち 3位・負け負け 4位"
	tl(ci, f_body, Vector2(x + 30.0, y + 78.0), "順位の決め方：" + rule, 16, Color(BONE, 0.5))
	# 列の見出し
	var cy := y + 111.0
	var mx := [x + 366.0, x + 414.0, x + 462.0]      # 1戦・2戦・3戦
	var wx := x + 528.0                               # 勝ち数
	tl(ci, f_body, Vector2(x + 30.0, cy), "順位", 16, BONE_SOFT)
	tl(ci, f_body, Vector2(x + 96.0, cy), "名前", 16, BONE_SOFT)
	for gi in ng:
		tc(ci, f_body, Vector2(mx[gi], cy), "%d戦" % (gi + 1), 16, BONE_SOFT)
	tc(ci, f_body, Vector2(wx, cy), "勝ち", 16, BONE_SOFT)
	if not two:
		t_r(ci, f_body, Vector2(right, cy), "残りライフ", 16, BONE_SOFT)
	ci.draw_rect(Rect2(x + 30.0, cy + 15.0, P.size.x - 60.0, 3.0), Color(BONE, 0.25))
	var ry := cy + 48.0
	for r in d.rows:
		var me: bool = bool(r.me)
		if me:
			ci.draw_rect(Rect2(x + 12.0, ry - 18.0, 6.0, 36.0), BONE)      # 自分の行の目印
		tl_bold(ci, f_head, Vector2(x + 36.0, ry), ("%d" % int(r.rank)) if int(r.rank) > 0 else "-", 32, BONE)
		tl(ci, f_head, Vector2(x + 96.0, ry), clip_n(String(r.name), 32, mx[0] - 30.0 - (x + 96.0)), 32, BONE if me else BONE_SOFT)
		for gi in ng:
			var m := String(r.marks[gi])
			var box := Rect2(snap(Vector2(mx[gi] - 18.0, ry - 18.0)), Vector2(36.0, 36.0))
			if m == "勝":
				ci.draw_rect(box, BONE)
				tc(ci, f_body, box.get_center(), m, 16, INK2)
			elif m == "負" or m == "分":
				stair_frame(ci, box, 3.0, 0, Color(BONE, 0.6))
				tc(ci, f_body, box.get_center(), m, 16, BONE_SOFT)
			elif m == "今":
				dash_line(ci, box.position, Vector2(box.end.x, box.position.y), 3.0, 6.0, 6.0, C_ALLY)
				dash_line(ci, Vector2(box.position.x, box.end.y - 3.0), Vector2(box.end.x, box.end.y - 3.0), 3.0, 6.0, 6.0, C_ALLY)
				tc(ci, f_body, box.get_center(), m, 16, C_ALLY)
			else:
				tc(ci, f_body, box.get_center(), "・", 16, Color(BONE, 0.35))
		tc_bold(ci, f_head, Vector2(wx, ry), str(int(r.wins)), 32, BONE)
		if not two:
			t_r(ci, f_head, Vector2(right, ry), str(int(r.life)), 32, BONE if int(r.life) > 0 else Color(BONE, 0.4))
		ry += 48.0
	# 終えた試合
	var gy := ry - 6.0
	ci.draw_rect(Rect2(x + 30.0, gy, P.size.x - 60.0, 3.0), Color(BONE, 0.25))
	gy += 27.0
	tl(ci, f_body, Vector2(x + 30.0, gy), "終えた試合", 16, BONE_SOFT)
	gy += 30.0
	if games.is_empty():
		tl(ci, f_body, Vector2(x + 30.0, gy), "まだ無い（この試合が第1戦）", 16, Color(BONE, 0.5))
	for gm in games:
		var w := int(gm.winner)
		var line := ""
		if w < 0:
			line = "第%d戦　%s 対 %s　引き分け" % [int(gm.i) + 1, String(gm.teams[0]), String(gm.teams[1])]
		else:
			line = "第%d戦　%s の勝ち（残りライフ %d）　対 %s" % [int(gm.i) + 1, String(gm.teams[w]), int(gm.life), String(gm.teams[1 - w])]
		tl(ci, f_body, Vector2(x + 30.0, gy), clip_n(line, 16, P.size.x - 60.0), 16, BONE)
		gy += 30.0


func draw_tut(ci: CanvasItem) -> void:
	var b = battle
	var sz: Vector2 = b.sz
	var ph = b.get("ph")
	var T: Array = b.tut_list()
	var t: Dictionary = T[int(b.tut_i)]
	var o := Vector2(roundf((sz.x - 1920.0) * 0.5), 0)
	var k := 1.0
	if ph != null:      # スマホ：スマホの配置で撮った絵を、安全な幅に縮めて置く
		k = ph.tut_k()
		o = ph.tut_o()
	var tex: Texture2D = b.tut_tex.get(String(t.img))
	var cols := {"foe": C_FOE, "ally": C_ALLY, "mana": C_MANA, "act": C_ACT, "atk": C_ATK}
	ci.draw_rect(Rect2(Vector2.ZERO, sz), INK2)
	if tex != null:
		ci.draw_texture_rect(tex, Rect2(o, tex.get_size() * k), false)
	ci.draw_rect(Rect2(Vector2.ZERO, sz), Color(INK2, 0.8))
	for s in t.spots:
		var r: Rect2 = s[0]
		var col: Color = cols[String(s[2])]
		if tex != null:
			ci.draw_texture_rect_region(tex, Rect2(r.position * k + o, r.size * k), r)
		stair_frame(ci, Rect2(r.position * k + o, r.size * k).grow(3.0), 3.0, 2, col)
	if t.has("arrow"):
		var a: Vector2 = t.arrow[0] * k + o
		var e: Vector2 = t.arrow[1] * k + o
		var dir := (e - a).normalized()
		var nrm := Vector2(-dir.y, dir.x)
		ci.draw_line(a, e - dir * 24.0, INK2, 18.0)
		ci.draw_line(a, e - dir * 24.0, C_ATK, 9.0)
		ci.draw_colored_polygon(PackedVector2Array([e, e - dir * 42.0 + nrm * 27.0, e - dir * 42.0 - nrm * 27.0]), C_ATK)
	for s in t.spots:
		if String(s[1]) != "":
			var r2: Rect2 = s[0]
			var up: bool = r2.position.y > 60.0 and s.size() < 4
			if ph != null:
				ph.tut_tag(ci, r2, up, String(s[1]), cols[String(s[2])])
				continue
			col_tag(ci, Vector2(r2.get_center().x, r2.position.y - 21.0 if up else r2.end.y + 21.0) + o, String(s[1]), 16, cols[String(s[2])])
	var c: Rect2 = t.cap
	c.position += o if ph == null else Vector2(ph.cx(), 0)
	frame_box(ci, c, 3.0, 3, INK2)
	if ph != null:
		ph.tut_cap(ci, c, t, "%d / %d" % [int(b.tut_i) + 1, T.size()])
		return
	tc_bold(ci, f_head, Vector2(c.get_center().x, c.position.y + 63.0), String(t.head), 48, BONE)
	var yy := c.position.y + 135.0
	for line in t.body:
		tc(ci, f_body, Vector2(c.get_center().x, yy), String(line), 32, BONE)
		yy += 45.0
	tc(ci, f_body, Vector2(c.position.x + 396.0, c.end.y - 51.0), "%d / %d" % [int(b.tut_i) + 1, T.size()], 16, BONE_SOFT)


# ================================================================ デッキを作る画面の小さい札（build_view.gd が呼ぶ。UI-B が足した関数）
## 小さい札の面：絵・コスト（水色）・攻撃力/体力（琥珀/赤）・キーワードの1字の小札・条件つきの効果の印だけ。名前と文は描かない（触れると見本の札に出る）。
## 呪文は形で分ける：下の辺が波で、数字の札が無い。箔つき（＋）は枠が琥珀で、上の辺に小さな「+」。
## a.cover（右どなりの札に隠れている幅）があれば、体力と右上の印を、見えている所へ寄せる。

## 呪文の下の辺の波の深さ（0＝波なし＝駒）。
func mini_wave(a) -> float:
	return 0.0 if String(a.card.get("kind", "m")) == "m" else _cp(a) * 3.0


func _mini_rect(a) -> Rect2:
	var s: Vector2 = a.size()
	return Rect2(roundf(-s.x * 0.5), roundf(-s.y * 0.5), roundf(s.x), roundf(s.y))


## 小さい札の窓（絵の場所）。
func mini_window(a) -> Dictionary:
	var r := _mini_rect(a)
	var m := _cp(a) * 2.0
	return {"rect": Rect2(r.position.x + m, r.position.y + m, r.size.x - m * 2.0, r.size.y - m * 2.0 - mini_wave(a) - mini_band(a)), "upright": false, "cy": 0.5}


## 名前の帯の高さ（0＝帯なし）。交換の画面の札（a.named）だけ、絵の窓を縮めて、下に名前を2行ぶん書く。
const NAME_BAND := 36.0


func mini_band(a) -> float:
	return NAME_BAND if a.get("named") == true and not a.face_down else 0.0


static var _name12: FontFile


## 名前を帯に収める：[字形, 大きさ, 行]。16 の 2 行に入らない長い名前と、重ねて幅の狭い札は、12 の字（3 行まで）。
func name_rows(nm: String, w: float) -> Array:
	var m := int(w / 16.0)
	if nm.length() <= m * 2:
		return [f_head, 16, _name_split(nm, m, 2)]
	if _name12 == null:
		_name12 = U.pixel_font("res://fonts/PixelMplus12-Regular.ttf")
	m = maxi(1, int(w / 12.0))
	var n := 2 if nm.length() <= m * 2 else 3
	if nm.length() > m * n:
		nm = nm.substr(0, m * n - 1) + "…"
	return [_name12, 12, _name_split(nm, m, n)]


## 1 行 m 字・n 行まで。切れ目は「の」「を」のうしろか、ひらがなから漢字へ変わる所を選び、「ー」や小さい「っ」を行の頭に置かない。なるべく同じ長さに。
func _name_split(nm: String, m: int, n: int) -> Array:
	if nm.length() <= m or n <= 1:
		return [nm]
	var best := -1
	var top := -1e9
	for i in range(1, mini(m, nm.length() - 1) + 1):
		var rest := nm.length() - i
		if rest > m * (n - 1):
			continue
		var sc := -absf(float(i) - float(nm.length()) / ceilf(float(nm.length()) / float(m)))
		var l := nm.unicode_at(i - 1)
		var h := nm.unicode_at(i)
		var lh: bool = l >= 0x3041 and l <= 0x309F      # ひらがな
		var hh: bool = h >= 0x3041 and h <= 0x309F
		if nm.substr(i - 1, 1) == "の":
			sc += 2.5
		elif lh and not hh:      # 「放たれた｜猟犬」
			sc += 1.5
		elif nm.substr(i - 1, 1) == "を":
			sc += 2.0
		elif hh:      # 送りがなや、ひらがなの途中で切らない
			sc -= 1.5 if not lh else 1.0
		if U.NO_HEAD.contains(nm.substr(i, 1)) or nm.substr(i, 1) == "の":
			sc -= 6.0
		if sc > top:
			top = sc
			best = i
	return [nm.substr(0, best)] + _name_split(nm.substr(best), m, n - 1)


func _draw_name_band(a, r: Rect2, cp: float, wave: float, vis_r: float) -> void:
	var x0 := r.position.x + cp
	var w := vis_r - cp - x0
	var nr := name_rows(name_of(a), w)
	var fs: int = nr[1]
	var pitch := float(fs) + (1.0 if fs == 16 else 0.0)
	var rows: Array = nr[2]
	var y := r.end.y - wave - cp - NAME_BAND * 0.5 - (rows.size() - 1) * pitch * 0.5
	for row in rows:
		tl(a, nr[0], Vector2(roundf(x0 + (w - U.tsize(nr[0], String(row), fs).x) * 0.5), roundf(y)), String(row), fs, BONE)
		y += pitch


## 条件つきの効果の1字（「連携」→ 携）。キーワードの1字（連撃の「連」など）や、ほかの条件つきの効果と重ならない字を、名前の頭から選ぶ。
var _trig_marks: Dictionary = {}
var _trig_marks_pool := ""


func trig_mark(t: String) -> String:
	if _trig_marks_pool != TagCards.pool_id() or _trig_marks.is_empty():
		_trig_marks_pool = TagCards.pool_id()
		_trig_marks = {}
		var used := {}
		for k in TagCards.pool_kws():
			used[TagCards.kw_mark(String(k))] = true
		for tg in TagCards.pool_trigs():
			var nm := TagCards.trig_name(String(tg))
			var ch := nm.substr(0, 1)
			var def: Dictionary = TagCards.Ext.trig_def(String(tg))
			if bool(def.get("snapshot", false)):
				ch = String(def.mark)
			else:
				for i in nm.length():
					if not used.has(nm.substr(i, 1)):
						ch = nm.substr(i, 1)
						break
			used[ch] = true
			_trig_marks[String(tg)] = ch
	if _trig_marks.has(t):
		return String(_trig_marks[t])
	return TagCards.trig_name(t).substr(0, 1)


## 1字の小札（一辺 sz）。kind："kw"＝紺の板に骨色の枠と字（盤の駒の上と同じ）／"trig"＝骨色の丸い板に紺の字。
## inv＝反転（凡例で選んでいる・触れた札が持っている）。soft＝控えめ（いまは関係ない）。
func mark_tile(ci: CanvasItem, c: Vector2, glyph: String, sz: float, cp: float, kind: String, inv: bool = false, soft: bool = false) -> void:
	var r := Rect2(c - Vector2(sz, sz) * 0.5, Vector2(sz, sz))
	if glyph.begins_with("@"):      # 場の形と同じ絵（power_view.gd）
		var k := glyph.substr(1)
		stair(ci, r.grow(cp * 0.5), cp, 1, BONE if inv else INK2)
		Power.icon(ci, c, k, maxf(1.0, floorf((sz + cp) / 11.0)), INK2 if inv else (BONE_SOFT if soft else Power.TINT.get(k, BONE)))
		return
	if kind == "trig":
		stair(ci, r.grow(cp), cp, 2, INK2)
		if inv:
			stair(ci, r, cp, 2, C_ALLY)
		else:
			stair(ci, r, cp, 2, BONE_SOFT if soft else BONE)
		tc(ci, f_head, c, glyph, 16, INK2)
	else:
		stair(ci, r, cp, 1, BONE if inv else INK)
		stair_frame(ci, r, cp, 1, BONE_SOFT if soft else BONE)
		tc(ci, f_head, c, glyph, 16, INK if inv else (BONE_SOFT if soft else BONE))


## 呪文の地と枠：上と左右はまっすぐ、下は波（1升ずつの段で、三角の山が並ぶ）。
func _mini_wave_body(a, r: Rect2, cp: float, wave: float, hole: Rect2, line: Color) -> void:
	var yb := r.end.y - wave      # 波の谷の下端
	var n := maxi(1, int(roundf(wave / cp)))
	var cols := int(roundf(r.size.x / cp))
	_rect_minus(a, Rect2(r.position.x + cp, r.position.y, r.size.x - cp * 2.0, cp), hole, INK)
	_rect_minus(a, Rect2(r.position.x, r.position.y + cp, r.size.x, yb - r.position.y - cp), hole, INK)
	a.draw_rect(Rect2(r.position.x + cp, r.position.y, r.size.x - cp * 2.0, cp), line)
	var h_first := 0.0
	var h_last := 0.0
	for j in cols:
		var ph := j % (n * 2)
		var hgt := float(ph if ph <= n else n * 2 - ph) * cp
		var x := r.position.x + j * cp
		if hgt > 0.0:
			a.draw_rect(Rect2(x, yb, cp, hgt), INK)
		a.draw_rect(Rect2(x, yb + hgt - cp, cp, cp), line)
		if j == 0:
			h_first = hgt
		h_last = hgt
	a.draw_rect(Rect2(r.position.x, r.position.y + cp, cp, yb + h_first - cp - (r.position.y + cp)), line)
	a.draw_rect(Rect2(r.end.x - cp, r.position.y + cp, cp, yb + h_last - cp - (r.position.y + cp)), line)


## 払う血の数を書いた、大きな赤いしずく。top＝とがった先、dc＝数字の1升（コストの数字と同じ大きさにする）。幅は (dc+1)×9。
func blood_drop(ci: CanvasItem, top: Vector2, n: int, dc: float) -> void:
	var rs := [1, 3, 3, 5, 7, 9, 9, 9, 9, 7, 5]
	var q := dc + 1.0
	var red := Color(0.78, 0.07, 0.09)
	top = top.round()
	for i in rs.size():      # 縁
		var w: float = (float(rs[i]) + 2.0) * q
		ci.draw_rect(Rect2(top.x - w * 0.5, top.y + (i - (1 if i == 0 else 0)) * q, w, q * (2.0 if i == 0 or i == rs.size() - 1 else 1.0)), INK2)
	for i in rs.size():
		var w: float = float(rs[i]) * q
		ci.draw_rect(Rect2(top.x - w * 0.5, top.y + i * q, w, q), red if i < 9 else red.darkened(0.3))
	pnum(ci, Vector2(top.x, top.y + q * 6.5), str(n), dc, BONE)


func draw_mini(a) -> void:
	var cp := _cp(a)
	var r := _mini_rect(a)
	if a.face_down or a.cid == "":
		_draw_back(a, r, cp)
		return
	var c: Dictionary = a.card
	var unit := String(c.get("kind", "m")) == "m"
	var win: Rect2 = mini_window(a).rect
	var plus := int(c.get("plus", 0))
	var edge: bool = edge_on() and TagCards.color_limit > 0
	var line: Color = edge_hue(a) if edge else (C_ATK if plus > 0 else BONE)
	if plate_kind == "frame" and tiers_on() and plus <= 0:      # 枠を付けるには小さいので、縁の線の色だけ希少度に合わせる
		line = {"C": Color("9a969a"), "U": Color("d8262c"), "R": Color("e0b466"), "M": Color("d8262c")}.get(String(TagCards.rarity(String(a.cid))), BONE)
	var hole := win if a.ink() else Rect2()
	var wave := mini_wave(a)
	if wave <= 0.0:
		stair(a, r, cp, 1, INK, hole)
		stair_frame(a, r, cp, 1, line)
	else:
		_mini_wave_body(a, r, cp, wave, hole, line)
	if not a.ink():
		a.draw_rect(win, INK2)
	var vis_r: float = r.end.x - clampf(float(a.cover), 0.0, r.size.x * 0.5)
	# 数字の升：置き場の札（幅 130 未満）は 3、パックの札は幅に合わせて 4〜5（見くらべる数字を大きく）
	var dc0 := 3.0 if float(a.w) < 130.0 else (4.0 if float(a.w) < 200.0 else 5.0)
	# コスト：左上の角
	var cost := str(int(c.get("cost", 0)))
	var cs := tag_size(cost, cp, dc0, "cost")
	tag(a, r.position + cs * 0.5 - Vector2(cp, cp), cost, cp, dc0, "cost")
	# 払う血：コストの右どなり（左の辺はキーワードの列）
	var bl: int = TagCards.blood_cost(String(a.cid)) if TagCards.flag("blood_rules") else 0
	if bl > 0:
		blood_drop(a, Vector2(r.position.x + cs.x + (dc0 + 1.0) * 5.0 - cp, r.position.y - cp), bl, dc0)
	# 攻撃力と体力（駒だけ）：下の左右の角。右が隠れているときは、体力を見えている所へ寄せる
	var band := mini_band(a)
	if band > 0.0:
		_draw_name_band(a, r, cp, wave, vis_r)
	var stat_top := r.end.y - wave - cp * 2.0 - band
	if unit:
		var at := str(maxi(0, int(c.get("atk", 0))))
		var ht := str(maxi(0, int(c.get("hp", 0))))
		var dc := dc0
		if tag_size(at, cp, dc, "atk").x + tag_size(ht, cp, dc, "hp").x + cp * 5.0 > r.size.x:
			dc = dc0 - 1.0
		var pad := cp * 2.0
		# 色の段で深く重ねた札：数字を小さくして、見えている幅に攻撃力と体力を並べる
		var tight: bool = TagCards.color_limit > 0 and float(a.cover) > 0.0 and tag_size(at, cp, dc, "atk").x + tag_size(ht, cp, dc, "hp").x + cp * 4.0 > vis_r - r.position.x
		if tight:
			dc = 2.0
			pad = 0.0
		var sa := tag_size(at, cp, dc, "atk")
		var sh := tag_size(ht, cp, dc, "hp")
		var by := r.end.y + cp if band <= 0.0 else win.end.y + cp
		var ac := Vector2(r.position.x + pad + sa.x * 0.5, by - sa.y * 0.5)
		var hx := minf(r.end.x - cp * 2.0 - sh.x * 0.5, vis_r - cp - sh.x * 0.5)
		hx = maxf(hx, ac.x + sa.x * 0.5 + (0.0 if tight else cp) + sh.x * 0.5)
		tag(a, ac, at, cp, dc, "atk")
		tag(a, Vector2(hx, by - sh.y * 0.5), ht, cp, dc, "hp")
		stat_top = by - sa.y - cp
	# キーワードの1字の小札：コストの下、左の辺に縦に並べる（入りきらなければ右どなりの列へ）
	var tsz := 16.0 + cp * 4.0
	var x0 := r.position.x + cp + tsz * 0.5
	var y0 := r.position.y + cs.y + tsz * 0.5
	# 山の色の紋：コストのすぐ下（言葉の小札の列のいちばん上）と、上の縁の線
	var mc := card_color(a)
	if edge:
		# 色は枠：外の線と、すぐ内がわのもう1本（上と左右）
		a.draw_rect(Rect2(r.position.x + cs.x, r.position.y + cp, r.size.x - cs.x - cp, cp), line)
		for ex in [r.position.x + cp, r.end.x - cp * 2.0]:
			a.draw_rect(Rect2(ex, r.position.y + cp, cp, win.end.y - r.position.y - cp), line)
	elif mc != "":
		a.draw_rect(Rect2(r.position.x + cs.x, r.position.y + cp, r.size.x - cs.x - cp, cp), TagCards.color_hue(mc))
		color_tile(a, Vector2(x0, y0), mc, tsz, cp)
		y0 += tsz + cp * 2.0
	var col := 0
	if band > 0.0:      # 名前の帯があると窓が低いので、言葉の小札はコストの右どなりから（攻撃力の数字と重ねない）
		x0 = r.position.x + cs.x + tsz * 0.5
		y0 = r.position.y + cp + tsz * 0.5
	var y := y0
	for k in c.get("kw", []):
		if band <= 0.0 and y > y0 and y + tsz * 0.5 > stat_top + cp * 2.0:
			col += 1
			y = y0
		mark_tile(a, Vector2(x0 + col * (tsz + cp), y), kw_glyph(String(k)), tsz, cp, "kw")
		y += tsz + cp
	# 条件つきの効果（連携 など）：右上の角の内がわに、骨色の丸い印（右どなりの札のコストと紛れないように、枠からはみ出さない）
	var ty := r.position.y + cp * 2.0 + tsz * 0.5
	if band > 0.0 and mc != "" and TagCards.has_rarity():
		ty += 21.0      # 色の紋がある箱では、右上の角はレアリティの印（swap_view.gd）
	for t in TagCards.trigs_of(c):
		mark_tile(a, Vector2(vis_r - cp * 2.0 - tsz * 0.5, ty), "@!link" if shapes_on() and String(t) == "link" else trig_mark(String(t)), tsz, cp, "trig")
		ty += tsz + cp * 2.0
	# 箔つき：上の辺に、琥珀の小さな板と「+」（箔の数だけ）
	if plus > 0:
		var pw := plus * cp * 3.0 + (plus + 1) * cp
		var pr := Rect2(roundf(-pw * 0.5) + cp, r.position.y - cp, pw, cp * 5.0)
		a.draw_rect(pr.grow(cp), INK2)
		a.draw_rect(pr, C_ATK)
		for i in plus:
			var px := pr.position.x + cp + i * cp * 4.0
			a.draw_rect(Rect2(px, pr.position.y + cp * 2.0, cp * 3.0, cp), INK2)
			a.draw_rect(Rect2(px + cp, pr.position.y + cp, cp, cp * 3.0), INK2)
	# いまは関係ない札（絞りこみで外れた・もう選べない）は、札のシェーダーの dim が外の線を点線にし、窓の絵を二色へ寄せる。
	# 網は重ねない（パックの札が全部沈むと画面がざらつく。状態は線の形で見せる）
