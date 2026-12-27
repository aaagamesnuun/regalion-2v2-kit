extends RefCounted
## 最強ボットの目（eye.bin）と、前の版の重み（bot_weights.json）を読んで、bot_learned.gd に渡す（ファイルを読むのはここだけ。Node 版は自分で読む）。

const Learned = preload("bot_learned.gd")
const Eye = preload("bot_eye.gd")
const EyeBase = preload("eye_base.gd")
const Quick = preload("bot_quick.gd")
const Cards = preload("cards.gd")
const PATH := "res://src/tag/bot_weights.json"

static var _read := false


## いまの箱のぶんを用意する（箱を替えたら、また呼ぶ。同じ箱なら何もしない）
static func ready() -> void:
	var pool := Cards.pool_id()
	EyeBase.give(pool, Eye.of(pool))
	if _read:
		return
	_read = true
	var f := FileAccess.open(PATH, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text()) if f != null else null
	if d is Dictionary:
		Learned.fill(d)
	else:
		push_warning("bot_weights.json を読めない：目の無い箱の最強ボットは、いつもの値打ちで打つ")


static func make():
	ready()
	return Learned.new()


## 早指し：先読みせず、目で見ていちばん良い1手（1手番 0.01 秒）。目の無い箱では null
static func quick():
	ready()
	return Quick.new() if EyeBase.has_eye(Cards.pool_id()) else null
