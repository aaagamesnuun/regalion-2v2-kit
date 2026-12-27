extends Node2D
## 場面の切りかわり：鉄の扉が左右から打ち合わさって、すぐ開く。題 → 対戦・構築、構築 → 対戦、対戦 → 題 だけ。
## 押した瞬間に次の場面は始まっている（扉は上に重なる絵だけ。操作は止めない）。読みこみで画面が止まる一瞬も、扉のうしろに隠れる。
## LAB「場面の切りかわりの扉」で切れる。

const SHUT := 0.05
const HOLD := 0.10
const OPEN := 0.26
const PAIRS := {"title>play": 1, "title>build": 1, "build>play": 1, "lobby>play": 1, "lobby>build": 1, "over>play": 1, "over>build": 1, "play>title": 1, "over>title": 1, "build>title": 1}

var b
var _t := -1.0


func moved(from: String, to: String) -> void:
	if b == null or b.instant or DisplayServer.get_name() == "headless" or not is_inside_tree() or not PAIRS.has(from + ">" + to):
		return
	if Time.get_ticks_msec() < 1500 or not bool(b.Lab.val("gate", true)):
		return
	_t = 0.0
	b.sfx.play("gate", -1.0)
	visible = true
	queue_redraw()


func _process(dt: float) -> void:
	if _t < 0.0:
		return
	_t += minf(dt, 1.0 / 30.0)      # 読みこみで止まったぶんは進めない
	if _t >= SHUT + HOLD + OPEN:
		_t = -1.0
		visible = false
	queue_redraw()


func _draw() -> void:
	if _t < 0.0 or b.look == null:
		return
	var L = b.look
	var sz: Vector2 = b.sz
	var gap := 0.0      # 扉の開き（0＝閉、1＝全開）
	if _t < SHUT:
		gap = 0.35 * (1.0 - _t / SHUT)
	elif _t > SHUT + HOLD:
		var k := (_t - SHUT - HOLD) / OPEN
		gap = k * k * (3.0 - 2.0 * k)
	var w := roundf(sz.x * 0.5)
	var dx := roundf(w * 1.06 * gap / 3.0) * 3.0
	var hit := clampf(1.0 - absf(_t - SHUT) / 0.06, 0.0, 1.0)
	for sx in 2:
		var r := Rect2(-dx if sx == 0 else w + dx, 0.0, w, sz.y)
		draw_rect(r.grow_individual(30, 0, 30, 0) if gap <= 0.0 else r, L.INK)
		# 扉の板：縦の板目と、横の帯
		for i in range(1, 6):
			var x := roundf(r.position.x + r.size.x * i / 6.0)
			draw_rect(Rect2(x - 3.0, 0, 3.0, sz.y), L.INK2)
			draw_rect(Rect2(x, 0, 3.0, sz.y), Color(L.LINE, 0.16))
		for fy in [0.2, 0.8]:
			var y := roundf(sz.y * fy / 3.0) * 3.0
			var band := Rect2(r.position.x, y - 33.0, r.size.x, 66.0)
			draw_rect(band.grow_individual(0, 3, 0, 3), L.INK2)
			draw_rect(band, Color("2b282a"))
			draw_rect(Rect2(band.position, Vector2(band.size.x, 3.0)), Color("6d696c"))
			for i in 7:
				var c := Vector2(roundf(r.position.x + r.size.x * (i + 0.5) / 7.0), y)
				draw_rect(Rect2(c - Vector2(9, 9), Vector2(18, 18)), L.INK2)
				draw_rect(Rect2(c - Vector2(6, 6), Vector2(12, 12)), Color("8b8789"))
				draw_rect(Rect2(c - Vector2(6, 6), Vector2(6, 3)), Color("d4d0cd"))
		if L.plate_kind == "frame":
			L._iron(self, Rect2(r.position + Vector2(12, 24), r.size - Vector2(24, 48)), "U", 3.0)
		else:
			L.stair_frame(self, r.grow(-18.0), 3.0, 3, L.LINE)
		# 合わせ目の王冠：左の扉に左半分、右の扉に右半分
		var pix: Array = L.CROWN_PIX
		var cell := 15.0
		var seam: float = r.end.x if sx == 0 else r.position.x
		var oy := roundf((sz.y - pix.size() * cell) * 0.5)
		for pass_i in 2:
			for y in pix.size():
				var row: String = pix[y]
				for x in row.length():
					if row[x] == "." or row[x] == "K":
						continue
					var x0 := (x - row.length() * 0.5) * cell
					var x1 := x0 + cell
					if sx == 0:
						x1 = minf(x1, 0.0)
					else:
						x0 = maxf(x0, 0.0)
					if x1 > x0:
						var q := Rect2(seam + x0, oy + y * cell, x1 - x0, cell)
						if pass_i == 0:
							draw_rect(q.grow(9.0), L.INK2)
						else:
							draw_rect(q, Color("c8a24a") if row[x] == "D" else Color("f3e3bd"))
	if gap <= 0.0:      # 合わせ目
		draw_rect(Rect2(w - 3.0, 0, 6.0, sz.y), L.INK2)
	if hit > 0.0:
		draw_rect(Rect2(w - 6.0 - 24.0 * hit, 0, 12.0 + 48.0 * hit, sz.y), Color(1.0, 0.86, 0.6, 0.5 * hit))
