extends Node
## 押せる物の手触り。ボタンは描くたびに st() を1回呼ぶだけ：
## 触れる→浮いて、色が左から走る／離す→すっと戻る／押す→沈んで光り、戻る。押した瞬間に実行する今の速さは変えない（ここは見た目と音だけ）。
## 止まっている間は何もしない（動いているボタンのある層だけを描き直す）。

const IN := 0.09       # 触れてから塗り終わるまで（秒）
const OUT := 0.14
const PRESS := 0.18

var b                  # 卓
var _e: Dictionary = {}      # "層:x:y:w" → {h, to, p, ci, seen}
var _quiet := 0.0      # 触れた音を続けて鳴らさない


## いまの様子 {h: 触れ具合 0〜1, p: 押した余韻 1→0}。
func st(ci: CanvasItem, r: Rect2, hov: bool) -> Vector2:
	if not _on():
		return Vector2(1.0 if hov else 0.0, 0.0)
	if b.ph != null and not _down:
		hov = false      # 指には「触れているだけ」が無い。離したあとの所を、選んだように見せない
	var k := "%d:%d:%d:%d" % [ci.get_instance_id(), int(r.position.x), int(r.position.y), int(r.size.x)]
	var now := Time.get_ticks_msec()
	if not _e.has(k):
		# 開いた画面に、はじめから触れている：色だけ付けて音は鳴らさない
		_e[k] = {"h": 1.0 if hov else 0.0, "to": hov, "p": 0.0, "ci": ci, "seen": now, "r": r}
	var e: Dictionary = _e[k]
	e.seen = now
	if bool(e.to) != hov:
		e.to = hov
		if hov and b.ph == null and _quiet <= 0.0:
			_quiet = 0.05
			b.sfx.play("tick", -9.0)
	return Vector2(e.h, e.p)


func _on() -> bool:
	return b != null and not b.instant and DisplayServer.get_name() != "headless"


var _down := false

func _input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_down = ev.pressed
		if b != null and b.ph != null and _on():
			for k in _e:
				if is_instance_valid(_e[k].ci) and (bool(_e[k].to) or _down):
					(_e[k].ci as CanvasItem).queue_redraw()
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and _on():
		# その層で最後に描いたボタンだけ（前の画面のボタンには反応しない）
		var last := {}
		for k in _e:
			if is_instance_valid(_e[k].ci):
				var id: int = _e[k].ci.get_instance_id()
				last[id] = maxi(int(last.get(id, 0)), int(_e[k].seen))
		for k in _e:
			var e: Dictionary = _e[k]
			if not is_instance_valid(e.ci):
				continue
			var ci := e.ci as CanvasItem
			if not ci.is_visible_in_tree() or int(last[ci.get_instance_id()]) - int(e.seen) > 40:
				continue
			var hit: bool = bool(e.to) if b.ph == null else (e.r as Rect2).has_point(ci.get_global_transform_with_canvas().affine_inverse() * ev.position)
			if hit:
				e.p = 1.0
				b.sfx.play("press", -5.0)
				ci.queue_redraw()
				return


func _process(dt: float) -> void:
	_quiet = maxf(0.0, _quiet - dt)
	var dead: Array = []
	for k in _e:
		var e: Dictionary = _e[k]
		if not is_instance_valid(e.ci):
			dead.append(k)
			continue
		var h: float = move_toward(float(e.h), 1.0 if bool(e.to) else 0.0, dt / (IN if bool(e.to) else OUT))
		var p: float = move_toward(float(e.p), 0.0, dt / PRESS)
		if h != float(e.h) or p != float(e.p):
			e.h = h
			e.p = p
			(e.ci as CanvasItem).queue_redraw()
		elif not bool(e.to) and h == 0.0 and Time.get_ticks_msec() - int(e.seen) > 4000 and _e.size() > 200:
			dead.append(k)
	for k in dead:
		_e.erase(k)
