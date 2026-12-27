extends RefCounted
## 盤を見る「目」の口（ボットが呼ぶのはこの2つだけ）。中身は bot_eye.gd（Godot）と tools/botlab/eye.mjs（Node）。


## そのチームが勝つ見込み（対数オッズ）。end＝自分の手番を終える直前（false なら、自分の手番の途中＝まだ続けて打てる）。
func value(_g, _team: int, _end: bool) -> float:
	return 0.0


## 1手ずつ試して、いちばん見込みの高い手（終えるほうが良ければ {}）。
func move(_g, _team: int) -> Dictionary:
	return {}


## 箱ごとの目の置き場 {箱: 目}。Godot は bot_weights.gd、Node は tools/gd2js/play.mjs が入れる
static var all := {}


static func give(pool: String, e) -> void:
	all[pool] = e


static func has_eye(pool: String) -> bool:
	return all.get(pool) != null
