extends "base.gd"
## 額縁：上に名前、まんなかに絵、絵のすぐ下に数字の帯（攻撃力・言葉・体力）、いちばん下に効果。
## 閉じた手札は文を出さず、絵をできるだけ大きく（文は触れたときに 24px で読む）。


func title() -> String:
	return "額縁"


func _g(a, kind: String) -> Dictionary:
	var s: Vector2 = a.size()
	var cp: float = L._cp(a)
	var y := -s.y * 0.5
	if kind == "closed":
		var hd := 31.0
		var st := 33.0
		return {"head": hd, "strip": st, "win": Rect2(-s.x * 0.5 + cp * 2.0, y + hd + cp * 2.0, s.x - cp * 4.0, s.y - hd - st - cp * 5.0)}
	var hd2 := 48.0
	var tx := 96.0
	var st2 := 40.0
	return {"head": hd2, "strip": st2, "text": tx, "win": Rect2(-s.x * 0.5 + cp * 2.0, y + hd2 + cp * 2.0, s.x - cp * 4.0, roundf(s.y - hd2 - tx - st2 - cp * 6.0))}


func window(a, kind: String) -> Rect2:
	return _g(a, kind).win


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var g := _g(a, kind)
	var win: Rect2 = g.win
	var big := kind == "open"
	var vr := vis_r(a, kind, r, cp)
	card(a, r, cp, win)
	# 上：コストと名前。下の線は札の色
	var hh: float = g.head
	var c := hh - cp * (2.0 if big else 1.0)
	num(a, Rect2(r.position + Vector2(cp, cp), Vector2(c, c)), "cost", cp, 4.0 if big else 3.0, idle(a, kind))
	var nx := r.position.x + cp + c + cp * 2.0
	name_l(a, Vector2(nx, r.position.y + cp + c * 0.5), vr - cp * 2.0 - nx, big)
	rule(a, r, r.position.y + hh, cp, hue(a))
	# 絵の下の帯：左に攻撃力、右に体力、あいだに言葉（呪文は種類の名前）と色の紋
	var y := win.end.y + cp
	rule(a, r, win.end.y, cp, hue(a))
	var sh: float = g.strip
	var bh := sh - cp
	var bw := roundf(bh * 1.2)
	var yc := roundf(y + cp + bh * 0.5) if big else roundf(y + bh * 0.5 + 1.0)
	var x := r.position.x + cp * 2.0
	var xr := vr - cp * 2.0
	if is_unit(a):
		num(a, Rect2(x, yc - bh * 0.5, bw, bh), "atk", cp, 4.0 if big else 3.0)
		num(a, Rect2(xr - bw, yc - bh * 0.5, bw, bh), "hp", cp, 4.0 if big else 3.0)
		x += bw + cp * 2.0
		xr -= bw + cp * 2.0
	else:
		L.tl(a, L.f_head, Vector2(x + cp, yc), kind_name(a), 16, fg(a))
	var t := 24.0
	xr -= crest(a, Vector2(xr - t * 0.5, yc), t, cp)
	if is_unit(a):
		marks(a, x, yc, t, cp, xr)
	if big:
		text(a, Rect2(r.position.x + cp * 3.0, y + sh + cp, r.size.x - cp * 6.0, float(g.text) - cp), paras(a, kind, true), true, 30.0, 23.0)
