extends Node2D
const U = preload("util.gd")
## 一時的な演出（数字・判子・輪・破片・帯）。中身は辞書で、描くのは look.draw_fx。
##   add({"kind": "num", "pos": Vector2, "text": "-3", "col": Color, "dur": 0.9})
## 共通の鍵：kind, pos, dur（秒）, t（経過。自動）, delay（始まるまで）。
## 数字の札（kind "hop"）は、あとから足した破片・輪より上に描く（倒した一撃の数字が、割れて落ちる破片に隠れないように）。
## 描き直しは、そのフレームで駒が動いたあと（Tween のあと）にする。_process から描き直すと、駒の位置が1コマ前のまま描かれ、
## 速く戻る駒に付いた数字（反撃の数字）が、駒の後ろへ 80px ほど離れて見えた。

var battle
var items: Array = []
var _late: Tween = null       # 毎フレーム、Tween の処理の中から描き直しを頼む（描くのはそのフレームの最後のまとめ）


func add(d: Dictionary) -> Dictionary:
	if battle.instant and String(d.get("kind", "")) != "banner":
		return d
	d["t"] = -float(d.get("delay", 0.0))
	if not d.has("dur"):
		d["dur"] = 0.8
	if not d.has("seed"):
		d["seed"] = randi() % 100000
	items.append(d)
	set_process(true)
	_late_on()
	queue_redraw()      # 足したそのフレームから描く（当たりの音・止め・数字を同じフレームにそろえる）
	return d


func clear() -> void:
	items.clear()
	_late_off()
	queue_redraw()


func _process(delta: float) -> void:
	var dt: float = delta * battle.speed
	var keep: Array = []
	for it in items:
		it.t += dt
		if it.t < float(it.dur):
			keep.append(it)
	items = keep
	if items.is_empty():
		set_process(false)
		_late_off()
		queue_redraw()      # 消えた所を消す


func _late_on() -> void:
	if (_late != null and _late.is_valid()) or not is_inside_tree():
		return
	_late = create_tween()
	_late.tween_method(_late_draw, 0.0, 1.0, 3600.0)


func _late_off() -> void:
	if _late != null and _late.is_valid():
		_late.kill()
	_late = null


func _late_draw(_v: float) -> void:
	queue_redraw()


func _draw() -> void:
	if battle == null or battle.look == null:
		return
	U.up = battle.get("ph") != null      # スマホ：小さな字を大きく
	_items()
	U.up = false


func _items() -> void:
	for top in [false, true]:
		for it in items:
			if float(it.t) >= 0.0 and (String(it.kind) == "hop") == top:
				battle.look.draw_fx(self, it)
