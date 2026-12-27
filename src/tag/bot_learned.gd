extends "bot_max.gd"
## 最強ボット：手番を読む bot_max.gd に、自己対戦で育てた「目」（bot_eye.gd・eye.bin）を持たせた物。new() すると、いまの箱の目を持って生まれる。
## 目の無い箱では、前の版の覚えた重み（bot_weights.json）、それも無ければいつもの値打ち（Bot.evaluate）で打つ。
## 目と重みは、先に渡しておく：Godot は bot_weights.gd、Node は tools/gd2js/play.mjs の learned()。作り方は tools/botlab/README.md。

static var _all := {}


static func fill(all: Dictionary) -> void:
	_all = all


static func knows(pool: String) -> bool:
	return EyeBase.has_eye(pool) or _all.has(pool)


func _init() -> void:
	eye = EyeBase.all.get(Cards.pool_id())
	var w: Dictionary = _all.get(Cards.pool_id(), {})
	ws = w.get("s", {})
	we = w.get("e", {})
	if eye != null:      # 目つきなら、これだけ読めば同じ強さ（直接対決 240戦で 49.6%±3.6）。考える時間は半分
		replies = 12
		worlds = 8
		first = 3
		finals = 4
