extends Node2D
## 名札（席ごとの、体力・ゴールド・手札と山札の枚数）。描くのは look。
## 見た目が望めば、名札に「相棒の窓」（その人の看板ユニットの小さな Ink の絵）を出す（look.plate_window）。

const InkArt = preload("ink_art.gd")

var battle
var pid := 0
var is_me := false
var box := Vector2(432, 92)
var d: Dictionary = {}      # エンジンの ppub
var pname := ""
var active := false
var holder := false
var hl := ""                # ""｜target
var note := ""
var flash := 0.0
var buddy := ""             # 看板ユニットの札（cid）。battle.set_buddies が入れる
var art                     # 相棒の窓の絵（ink_art.gd）。使う見た目のときだけ作る
var _clock := 0.0
var _pulse := 0.0


func _draw() -> void:
	if battle != null and battle.look != null:
		battle.look.draw_plate(self)


## 相棒の窓を、いまの見た目・絵の組に合わせる。窓を使わない見た目（plate_window が {}）では隠す。
func sync_art() -> void:
	if battle == null or battle.look == null:
		return
	var wd: Dictionary = battle.look.plate_window(self)
	var id: String = "" if (buddy == "" or wd.is_empty()) else String(battle.ink_of(buddy))
	if id == "" and art == null:
		return
	if art == null:
		art = InkArt.new()
		add_child(art)
	art.show_behind_parent = not bool(wd.get("front", false))
	art.set_post(battle.look.ink_post_code())
	art.set_ink(id)
	if not art.visible:
		return
	var r: Rect2 = wd.rect
	var cyv := float(wd.get("cy", 0.56))
	art.set_window(r, r, cyv, r, cyv, false)
	art.set_zoom(float(wd.get("zoom", 1.8)))
	art.mat.set_shader_parameter("tilt", Vector2.ZERO)
	art.mat.set_shader_parameter("dim", 0.0)
	art.mat.set_shader_parameter("dissolve", 0.0)
	art.mat.set_shader_parameter("mosaic", 0.0)
	art.mat.set_shader_parameter("skew", 1.0)
	art.mat.set_shader_parameter("flash", flash)     # 隠れていた間に終わった当たりの色を残さない
	battle.look.plate_art_style(self, art.mat)
	art.set_play(active and alive())


func set_data(v: Dictionary) -> void:
	var was := alive()
	d = v
	queue_redraw()
	set_process(true)
	if art != null and art.visible and was != alive():
		# 脱落した・戻った：相棒の窓の色がけと動きを合わせ直す
		battle.look.plate_art_style(self, art.mat)
		art.set_play(active and alive())


func set_state(act: bool, hold: bool) -> void:
	if active != act or holder != hold:
		active = act
		holder = hold
		queue_redraw()
		if art != null and art.visible:
			# 相棒の窓は、手番の人だけ動く（だれの番かが、動きでも分かる）
			art.set_play(active and alive())
			battle.look.plate_art_style(self, art.mat)


func set_hl(v: String, n: String = "") -> void:
	if hl != v or note != n:
		hl = v
		note = n
		queue_redraw()
		set_process(true)


func hp() -> int:
	return int(d.get("hp", 0))


func alive() -> bool:
	return bool(d.get("alive", true))


func danger() -> bool:
	return alive() and hp() <= 7


func rect() -> Rect2:
	return Rect2(position - box * 0.5, box)


func hit(p: Vector2) -> bool:
	return rect().grow(6.0).has_point(p)


func pulse() -> float:
	return _pulse


func hurt(n: int) -> void:
	flash = 1.0
	set_process(true)
	if battle.instant or not is_inside_tree():
		return
	var home := position
	var amp := 6.0 + n * 1.5
	var tw := create_tween()
	for i in 5:
		tw.tween_property(self, "position", home + Vector2(randf_range(-amp, amp), randf_range(-amp, amp) * 0.5), battle.D(0.03))
	tw.tween_property(self, "position", home, battle.D(0.04))


func punch(amount: float = 0.1) -> void:
	if battle.instant or not is_inside_tree():
		return
	scale = Vector2.ONE * (1.0 + amount)
	create_tween().tween_property(self, "scale", Vector2.ONE, battle.D(0.26)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_clock += delta
	var busy := false
	if flash > 0.0:
		flash = maxf(0.0, flash - delta * 3.2)
		busy = true
		if art != null and art.visible:
			art.mat.set_shader_parameter("flash", flash)
	if danger() or hl != "" or active:
		_pulse = 0.5 + 0.5 * sin(_clock * (5.0 if danger() else 3.0))
		busy = true
	queue_redraw()
	if not busy:
		set_process(false)
