extends "base.gd"
## 写真：絵を札のいちばん上から縁まで置き、読む物は全部その下にまとめる（コスト・名前 → 数字 → 効果）。目が上下に飛ばない。
## 開いた札はひとまわり大きい（幅 352）。


func title() -> String:
	return "写真"


func open_w() -> float:
	return 352.0


func _g(a, kind: String) -> Dictionary:
	var s: Vector2 = a.size()
	var cp: float = L._cp(a)
	var big := kind == "open"
	var nm := 42.0 if big else 27.0
	var st := 38.0 if big else 27.0
	var tx := 96.0 if big else 38.0
	return {"name": nm, "strip": st, "text": tx, "win": Rect2(-s.x * 0.5 + cp, -s.y * 0.5 + cp, s.x - cp * 2.0, roundf(s.y - nm - st - tx - cp * 4.0))}


func window(a, kind: String) -> Rect2:
	return _g(a, kind).win


func cy(_kind: String) -> float:
	return 0.5


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var g := _g(a, kind)
	var win: Rect2 = g.win
	var big := kind == "open"
	var vr := vis_r(a, kind, r, cp)
	card(a, r, cp, win)
	rule(a, r, win.end.y, cp, hue(a))
	var dc := 4.0 if big else 3.0
	var nm: float = g.name
	var y := win.end.y + cp + (cp if big else 1.0)
	var c := nm - cp
	var x := r.position.x + cp * 2.0
	num(a, Rect2(x, y, c, c), "cost", cp, dc, idle(a, kind))
	name_l(a, Vector2(x + c + cp * 2.0, y + c * 0.5), vr - cp * 2.0 - (x + c + cp * 2.0), big)
	y += nm
	var bh: float = float(g.strip) - cp
	var yc := roundf(y + bh * 0.5)
	var xr := vr - cp * 2.0
	if is_unit(a):
		num(a, Rect2(x, y, c, bh), "atk", cp, dc)
		num(a, Rect2(x + c + cp, y, c, bh), "hp", cp, dc)
		var xm := x + c * 2.0 + cp * 3.0
		xr -= crest(a, Vector2(xr - 12.0, yc), 24.0, cp)
		marks(a, xm, yc, 24.0, cp, xr)
	else:
		L.tl(a, L.f_head, Vector2(x, yc), kind_name(a), 16, fg(a))
		crest(a, Vector2(xr - 12.0, yc), 24.0, cp)
	y += float(g.strip)
	text(a, Rect2(x + (cp if big else 0.0), y, (r.end.x if big else vr) - cp * 2.0 - x - (cp if big else 0.0), float(g.text)), paras(a, kind, false), big, 30.0 if big else 18.0, 23.0 if big else 17.0)
