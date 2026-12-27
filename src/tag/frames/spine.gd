extends "base.gd"
## 背表紙：左の細い柱に コスト・色・言葉・攻撃力・体力 を縦に全部まとめる。手札が重なっても、左の柱はいつも見える。
## 右は上から 名前・絵・効果。絵は縦長になる。


func title() -> String:
	return "背表紙"


func _g(a, kind: String) -> Dictionary:
	var s: Vector2 = a.size()
	var cp: float = L._cp(a)
	var big := kind == "open"
	var sp := 56.0 if big else 34.0
	var hd := 44.0 if big else 27.0
	var tx := 122.0 if big else 58.0
	var x := -s.x * 0.5 + sp + cp
	return {"spine": sp, "head": hd, "text": tx, "x": x,
		"win": Rect2(x + cp, -s.y * 0.5 + hd + cp, s.x * 0.5 - x - cp * 3.0, roundf(s.y - hd - tx - cp * 3.0))}


func window(a, kind: String) -> Rect2:
	return _g(a, kind).win


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var g := _g(a, kind)
	var win: Rect2 = g.win
	var big := kind == "open"
	var vr := vis_r(a, kind, r, cp)
	card(a, r, cp, win)
	var sp: float = g.spine
	# 柱：札の色で塗る線を右の辺に
	a.draw_rect(Rect2(float(g.x) - cp, r.position.y + cp, cp, r.size.y - cp * 2.0), hue(a))
	var bw := sp - cp * 2.0
	var bh := 44.0 if big else 27.0
	var dc := 4.0 if big else 3.0
	var x := r.position.x + cp * 1.5
	x = roundf(x)
	num(a, Rect2(x, r.position.y + cp, bw, bh), "cost", cp, dc, idle(a, kind))
	var xc := roundf(x + bw * 0.5)
	var t := 24.0 if not big else 32.0
	var y := r.position.y + cp + bh + cp * 2.0 + t * 0.5
	if crest(a, Vector2(xc, y), t, cp) > 0.0:
		y += t + cp
	for k in L.kws_of(a):
		var tr := Rect2(xc - t * 0.5, y - t * 0.5, t, t)
		L.stair(a, tr, cp, 1, fg(a))
		L.tc(a, L.f_head, tr.get_center(), String(L.battle.kw_mark_of(k)), 16, L.INK2)
		y += t + cp
	if is_unit(a):
		var yb := r.end.y - cp * 2.0
		num(a, Rect2(x, yb - bh, bw, bh), "hp", cp, dc)
		num(a, Rect2(x, yb - bh * 2.0 - cp * 1.5, bw, bh), "atk", cp, dc)
	else:
		var kn := kind_name(a)
		for i in kn.length():
			L.tc(a, L.f_head, Vector2(xc, r.end.y - cp * 3.0 - 8.0 - (kn.length() - 1 - i) * 18.0), kn.substr(i, 1), 16, fg(a))
	name_l(a, Vector2(win.position.x + (cp if big else 0.0), r.position.y + cp + (float(g.head) - cp) * 0.5), vr - cp - win.position.x - cp, big)
	var tw := vr - cp * 2.0 - win.position.x
	if big:
		text(a, Rect2(win.position.x + cp, win.end.y + cp * 2.0, r.end.x - cp * 2.0 - win.position.x - cp, float(g.text) - cp * 2.0), paras(a, kind, false), true, 30.0, 24.0)
	else:
		text(a, Rect2(win.position.x, win.end.y + cp, tw, float(g.text) - cp), paras(a, kind, false), false, 18.0, 17.0)
