extends Node2D
## レガリア（王冠）。持ち主の名札にとまり、奪われると飛んでいく。描くのは look。

var battle
var holder := -1
var seals: Array = []
var glow := 0.0          # 0..1：誰かが倒れそうなとき強く光る
var size := 72.0
var clock := 0.0
var flying := false


func _process(delta: float) -> void:
	clock += delta
	queue_redraw()


func _draw() -> void:
	if battle != null and battle.look != null:
		battle.look.draw_crown(self)
