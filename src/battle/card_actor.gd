extends Node2D
## 札1枚（手札・場のユニット・罠・見本）。描くのは look（battle.look.draw_card ほか）。

const RATIO := 1.4
const InkArt = preload("ink_art.gd")

var battle
var mode := "hand"        # hand｜unit｜trap｜show
var cid := ""
var card: Dictionary = {}
var pub: Dictionary = {}  # 場のユニットのいまの姿（エンジンの pub）
var uid := 0
var pid := -1             # 持ち主の席
var mine := false
var w := 196.0
var face_down := false
var hl := ""              # ""｜ready｜target｜select｜block
var note := ""            # 見込みの印（"倒す" など）
var dim := 0.0
var tapped := false
var tilt := Vector2.ZERO
var tilt_to := Vector2.ZERO
var lift := 0.0
var open := false
var cover := 0.0             # 手札で、右どなりの札に隠れている幅（px）。見た目は、見えている部分に中身を寄せてよい
var lift_to := 0.0
var gone := false
var shadow: Node2D
var rim: Node2D
var under: Node2D         # 札の下の層（卓に落ちる光など。同じ層のほかの札より下に出る）。描くのは look.draw_card_under
var art                   # 窓の中の Ink の絵（ink_art.gd）。絵の組が ink のときだけ見える
var art_play := true
var art_sides := false    # 左右の視点の絵で回り込ませる（触れている手札）
var mat: ShaderMaterial
var _move: Tween
var _fx: Tween
var _clock := 0.0
var fxv: Dictionary = {}  # 演出の途中の値（見た目が描くときに読む。数字の札の跳ね・数字の転がり・小札の跳ね など）
var _fxt: Dictionary = {}
var t_paper := false      # 手に持った紙の写し（src/tag/paper.gd）。傾きは紙の側でやるので、札の形はゆがめない
var _show_t := -1.0       # 出たところを見せている（showoff）
var _show_d := 1.0


func _init() -> void:
	under = Node2D.new()
	under.show_behind_parent = true
	under.z_index = -1
	add_child(under)
	shadow = Node2D.new()
	shadow.show_behind_parent = true
	add_child(shadow)
	rim = Node2D.new()
	rim.show_behind_parent = true
	rim.visible = false
	add_child(rim)
	art = InkArt.new()
	art.actor = self
	art.visible = false
	add_child(art)
	set_notify_local_transform(true)


func _notification(what: int) -> void:
	# 札が回ったら、窓の中の絵の置き方を合わせる（場のユニットは、倒れても中の世界は立ったまま）
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED and art != null and art.visible:
		art.sync_rot()
	elif what == NOTIFICATION_PARENTED and under != null:
		# 札の下の層は、いまいる層（手札・場…）のどの札よりも下に出す（札ごとの重なり順に左右されない）
		var p := get_parent()
		under.z_as_relative = false
		under.z_index = (int(p.z_index) if p is CanvasItem else 0) - 1


func _ready() -> void:
	under.draw.connect(func(): battle.look.draw_card_under(under, self))
	shadow.draw.connect(func(): battle.look.draw_card_shadow(shadow, self))
	rim.draw.connect(func(): battle.look.draw_card_rim(rim, self))
	apply_look()


func setup(b, card_id: String, m: String, width: float) -> void:
	battle = b
	cid = card_id
	card = battle.Cards.get_card(card_id) if card_id != "" else {}
	mode = m
	w = width


func apply_look() -> void:
	if battle == null or battle.look == null:
		return
	mat = battle.look.card_material(self)
	material = mat
	under.material = battle.look.under_material(self)
	# 前の見た目が入れた一時の値は持ちこさない（飛んでいる途中に替えると、粗い絵のまま残る）
	if art != null and art.mat != null:
		art.mat.set_shader_parameter("mosaic", 0.0)
	_push()
	redraw()


## 窓の中が Ink の絵か。
func ink() -> bool:
	return art.visible


## 窓の中の絵を、いまの札・向き・見た目に合わせる。
func sync_art() -> void:
	if battle == null or battle.look == null:
		return
	var id: String = "" if (face_down or cid == "") else String(battle.ink_of(cid))
	art.set_post(battle.look.ink_post_code())
	art.set_ink(id)
	if not art.visible:
		return
	var wd: Dictionary = battle.look.ink_window(self)
	art.pop_on = bool(wd.get("pop", false))
	if mode == "unit":
		# 場のユニット：立っているときと倒れたとき（タップ）の両方の窓を渡す。札が回る途中も、中の世界は立ったまま
		var keep: bool = tapped
		tapped = false
		var w0: Dictionary = battle.look.ink_window(self)
		tapped = true
		var w1: Dictionary = battle.look.ink_window(self)
		tapped = keep
		# follow：札の回転を打ち消して中の世界を立てたままにするか（見た目が "follow": false を返せば、絵は札と一緒に回る）
		art.set_window(wd.rect, w0.rect, float(w0.get("cy", 0.5)), w1.rect, float(w1.get("cy", 0.5)), bool(wd.get("follow", true)))
	else:
		var cyv := float(wd.get("cy", 0.5))
		art.set_window(wd.rect, wd.rect, cyv, wd.rect, cyv, false)
	art.mat.set_shader_parameter("skew", 1.0)     # 既定に戻してから、見た目の色がけ（⑤は 0 にする）
	battle.look.ink_style(self, art.mat)
	art.set_play(art_play)
	art.use_sides(self == battle.inspect or art_sides)
	_push()


## 窓の中を動かすか（止めると止め絵）。
func set_art_play(on: bool) -> void:
	if art_play != on:
		art_play = on
		if art.visible:
			art.set_play(on)


## 左右の視点の絵で、傾きに合わせて回り込ませるか（触れている手札。見本の札はいつも）。
func set_art_sides(on: bool) -> void:
	if art_sides != on:
		art_sides = on
		if art.visible:
			art.use_sides(on or self == battle.inspect)
			art.set_view_tilt(tilt.x, tilt.y)


func size() -> Vector2:
	return Vector2(w, w * RATIO)


func redraw() -> void:
	sync_art()
	queue_redraw()
	under.queue_redraw()
	shadow.queue_redraw()
	rim.queue_redraw()


func _draw() -> void:
	if battle != null and battle.look != null:
		battle.look.draw_card(self)


func set_w(v: float) -> void:
	if not is_equal_approx(v, w):
		w = v
		_push()
		redraw()


func set_pub(d: Dictionary) -> void:
	pub = d
	queue_redraw()


## タップ（横倒し）を切り替える。窓の中の向きも合わせる。
func set_tapped(v: bool) -> void:
	if tapped != v:
		tapped = v
		set_tilt(Vector2.ZERO)
		redraw()


func set_hl(v: String, n: String = "") -> void:
	if hl == v and note == n:
		return
	hl = v
	note = n
	rim.visible = hl != ""
	rim.queue_redraw()
	queue_redraw()
	_wake()


func set_dim(v: float) -> void:
	if not is_equal_approx(dim, v):
		dim = v
		_push()
		queue_redraw()     # 使えない札の字の色を、描くときに変える見た目がある


func set_face_down(v: bool) -> void:
	if face_down != v:
		face_down = v
		redraw()


## p は battle の座標。
func hit(p: Vector2) -> bool:
	if gone or not visible:
		return false
	var q := (p - position).rotated(-rotation) / maxf(0.01, scale.x)
	return absf(q.x) <= w * 0.5 and absf(q.y) <= w * RATIO * 0.5


func _push() -> void:
	if mat != null:
		mat.set_shader_parameter("tilt", tilt)
		mat.set_shader_parameter("dim", dim)
		mat.set_shader_parameter("half", size() * 0.5)
		mat.set_shader_parameter("lift", lift)
	if art.visible:
		art.mat.set_shader_parameter("tilt", tilt)
		art.mat.set_shader_parameter("dim", dim)
		art.mat.set_shader_parameter("half", size() * 0.5)
		art.set_view_tilt(tilt.x, tilt.y)


func _wake() -> void:
	set_process(true)


## 場に出た駒の絵の中を見せる：枠は平らなまま、左右からゆっくり覗いて、もとに戻る（出した札そのものは holder.gd の show_card）。途中で呼び直すと、続きから延びる。
func showoff(dur: float) -> void:
	if not ink() or face_down or battle.instant:
		return
	if _show_t < 0.0:
		_show_t = 0.0
		_show_d = dur
	else:
		_show_d = _show_t + dur
	set_art_sides(true)
	art.set_motion(true)
	_wake()


## 駒の窓の中の主役が、その札の演技をする（クリックしたとき・場に出たとき）。演じられない札なら false。
func act_show(vol: float) -> bool:
	if not ink() or face_down or battle.instant:
		return false
	set_art_sides(true)
	if not art.act(vol):
		if battle.hover != self and _show_t < 0.0:
			set_art_sides(false)
		return false
	showoff(maxf(1.9, art.act_len() + 0.35))
	return true


func showoff_end() -> void:
	if _show_t < 0.0:
		return
	_show_t = -1.0
	art.orbit = Vector2.INF
	art.set_motion(false)
	art.set_depth(0.0)
	if battle.hover != self:
		set_art_sides(false)


func _process(delta: float) -> void:
	_clock += delta
	var busy := false
	if _show_t >= 0.0:
		_show_t += delta
		busy = true
		var k := clampf(_show_t / 0.15, 0.0, 1.0) * smoothstep(0.0, 0.45, _show_d - _show_t)
		# 場の駒は枠を平らなまま、窓の中だけを左右から覗く
		art.orbit = Vector2(sin(_show_t * 3.6) * 0.34, 0.02 - cos(_show_t * 2.6) * 0.1) * k
		art.set_depth(k, battle.look.wall_hue(self))
		if _show_t >= _show_d:
			showoff_end()
	if tilt.distance_to(tilt_to) > 0.002:
		tilt = tilt.lerp(tilt_to, 1.0 - exp(-delta * 16.0))
		busy = true
	elif tilt != tilt_to:
		tilt = tilt_to
	if absf(lift - lift_to) > 0.004:
		lift = lerpf(lift, lift_to, 1.0 - exp(-delta * 18.0))
		busy = true
	elif lift != lift_to:
		lift = lift_to
	shadow.position = battle.look.shadow_offset(self) if battle != null and battle.look != null else Vector2.ZERO
	if mat != null:
		mat.set_shader_parameter("tilt", tilt)
		mat.set_shader_parameter("lift", lift)
	if art.visible:
		art.mat.set_shader_parameter("tilt", tilt)
		art.set_view_tilt(tilt.x, tilt.y)
	if hl != "":
		rim.modulate.a = battle.look.rim_alpha(self, _clock)
		if battle.look.rim_live(self):
			rim.queue_redraw()    # 流れる点線など、縁を毎フレーム描く見た目のとき
		busy = true
	if not busy:
		set_process(false)


func set_tilt(v: Vector2) -> void:
	tilt_to = v
	_wake()


func set_lift(v: float) -> void:
	lift_to = v
	_wake()


## 手札に触れている間だけ true（引っぱり始めたら false）。見た目は、これで中身の組みを描き分けてよい
## （閉じている＝絵が主役／開いている＝名前・文・数字まで読める）。切り替わるたびに描き直す。
func set_open(v: bool) -> void:
	if open != v:
		open = v
		redraw()


func set_cover(v: float) -> void:
	if absf(cover - v) >= 1.0:
		cover = v
		queue_redraw()


# ---------------------------------------------------------------- 動き
func stop_move() -> void:
	if _move != null and _move.is_valid():
		_move.kill()


## 置き場へ動く（dur 0 で即）。
func go(pos: Vector2, rot: float, sc: float, dur: float, trans: int = Tween.TRANS_CUBIC, ease: int = Tween.EASE_OUT) -> Tween:
	stop_move()
	if dur <= 0.0 or battle.instant or not is_inside_tree():
		position = pos
		rotation = rot
		scale = Vector2(sc, sc)
		return null
	dur = battle.D(dur)
	_move = create_tween().set_parallel(true)
	_move.tween_property(self, "position", pos, dur).set_trans(trans).set_ease(ease)
	_move.tween_property(self, "rotation", rot, dur).set_trans(trans).set_ease(ease)
	_move.tween_property(self, "scale", Vector2(sc, sc), dur).set_trans(trans).set_ease(ease)
	return _move


## 当たってのけぞる：置き場 home から off だけ押されて、戻る（off が 0 なら小さく震えるだけ）。
func knock(home: Vector2, off: Vector2, out: float = 0.05, back: float = 0.22) -> void:
	stop_move()
	if battle.instant or not is_inside_tree():
		position = home
		return
	_move = create_tween()
	if off.length() < 1.0:
		for i in 4:
			_move.tween_property(self, "position", home + Vector2(randf_range(-6.0, 6.0), randf_range(-4.0, 4.0)), battle.D(0.03))
		_move.tween_property(self, "position", home, battle.D(0.05))
		return
	_move.tween_property(self, "position", home + off, battle.D(out)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move.tween_property(self, "position", home + off * 0.4, battle.D(0.05))
	_move.tween_property(self, "position", home, battle.D(back)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 演出の値 fxv[key] を from → to へ動かす（動いている間は毎コマ描き直す）。終わったら消す（keep なら to のまま残す）。
func fx_run(key: String, from: float, to: float, dur: float, keep: bool = false) -> void:
	if _fxt.has(key) and (_fxt[key] as Tween).is_valid():
		(_fxt[key] as Tween).kill()
	_fxt.erase(key)
	if battle.instant or not is_inside_tree() or dur <= 0.0:
		if keep:
			fxv[key] = to
		else:
			fxv.erase(key)
		queue_redraw()
		return
	fxv[key] = from
	queue_redraw()
	var tw := create_tween()
	_fxt[key] = tw
	tw.tween_method(func(x: float) -> void:
		fxv[key] = x
		queue_redraw(), from, to, battle.D(dur))
	tw.tween_callback(func() -> void:
		if not keep:
			fxv.erase(key)
		_fxt.erase(key)
		queue_redraw())


func punch(amount: float = 0.14, dur: float = 0.24) -> void:
	if battle.instant or not is_inside_tree():
		return
	if _fx != null and _fx.is_valid():
		_fx.kill()
	var s := scale
	scale = s * (1.0 + amount)
	_fx = create_tween()
	_fx.tween_property(self, "scale", s, battle.D(dur)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func shake(amp: float = 7.0) -> void:
	if battle.instant or not is_inside_tree():
		return
	var home := position
	var tw := create_tween()
	for i in 5:
		tw.tween_property(self, "position", home + Vector2(randf_range(-amp, amp), randf_range(-amp, amp) * 0.6), battle.D(0.03))
	tw.tween_property(self, "position", home, battle.D(0.04))


## 白く抜ける。hold＝その秒のあいだは抜けたまま（当たりの止め）、そのあと dur で戻る。
func flash(v: float = 1.0, dur: float = 0.28, hold: float = 0.0) -> void:
	if mat == null or battle.instant or not is_inside_tree():
		return
	_set_both(v, "flash")
	var tw := create_tween()
	if hold > 0.0:
		tw.tween_interval(battle.D(hold))
	tw.tween_method(_set_both.bind("flash"), v, 0.0, battle.D(dur))


## 消える（焼ける・刷りが抜ける など、見た目は look のシェーダー）。
func vanish(dur: float = 0.5) -> void:
	gone = true
	set_hl("")
	z_index -= 1
	if battle.instant or not is_inside_tree() or mat == null:
		queue_free()
		return
	shadow.visible = false
	var tw := create_tween()
	tw.tween_method(_set_both.bind("dissolve"), 0.0, 1.0, battle.D(dur))
	tw.tween_callback(queue_free)


## 窓の中の絵を、粗い升目から細かくして現す（from 16 → to 0）／細かい絵を粗くしていく（from 0 → to 16）。見た目の演出用。
## 升目は 2 の刻みで段を踏む（なめらかに変えない）。Ink の絵でなければ何もしない。
func art_mosaic(from: float, to: float, dur: float) -> void:
	if not art.visible:
		return
	var fin := to if to > 1.5 else 0.0
	if battle.instant or not is_inside_tree() or dur <= 0.0:
		art.mat.set_shader_parameter("mosaic", fin)
		return
	art.mat.set_shader_parameter("mosaic", from)
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: art.mat.set_shader_parameter("mosaic", floorf(v * 0.5) * 2.0), from, to, battle.D(dur))
	tw.tween_callback(func() -> void: art.mat.set_shader_parameter("mosaic", fin))


## 札と、窓の中の絵の両方のシェーダーへ同じ値を送る（tween_method からは 値, 名前 の順で届く）。
func _set_both(x: float, param: String) -> void:
	if mat != null:
		mat.set_shader_parameter(param, x)
	# 絵を隠している間（絵の組が Ink でないとき）も送っておく（途中の値が残ったまま Ink に戻らないように）
	art.mat.set_shader_parameter(param, x)
