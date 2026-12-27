extends "base.gd"
## 早見：手札の上端だけでコスト・攻撃力・体力を横に見比べ、絵の下の色つきの名札から効果を読む。


func title() -> String:
	return "早見"


func open_w() -> float:
	return 348.0


# 飛び上がる駒の顔を残すため、横長の窓では少し上を見せる。
func cy(kind: String) -> float:
	return 0.47 if kind == "open" else 0.5


func window(a, kind: String) -> Rect2:
	var s: Vector2 = a.size()
	var cp: float = L._cp(a)
	var big := kind == "open"
	var top := 55.0 if big else 36.0
	var foot := 152.0 if big else 30.0
	return Rect2(-s * 0.5 + Vector2(cp, top), Vector2(s.x - cp * 2.0, s.y - top - foot))


# 戻り値は、言葉を上段に書いたかどうか。
func _header(a, kind: String, win: Rect2, cp: float, right: float) -> bool:
	var big := kind == "open"
	var h := 40.0 if big else 27.0
	var w := 50.0 if big else 26.0
	var x := win.position.x + cp
	var y := win.position.y - cp - h
	var mid := y + h * 0.5
	var cost_dc := 2.0 if int(a.card.get("cost", 0)) >= 10 else 3.0
	num(a, Rect2(x, y, w, h), "cost", cp, 4.0 if big else cost_dc, idle(a, kind))
	x += w + cp * 2.0
	if is_unit(a):
		var st: Dictionary = L.stats_of(a)
		for k in ["atk", "hp"]:
			var dc := 4.0 if big else (2.0 if int(st[k]) >= 10 else 3.0)
			num(a, Rect2(x, y, w, h), k, cp, dc)
			x += w + cp
		if not big:
			x += marks(a, x, mid, 21.0, cp, right)
	else:
		var font: Font = font24(true) if big else L.f_head
		var size := 24 if big else 16
		L.tl(a, font, Vector2(x, mid), kind_name(a), size, fg(a))
		x += U.tsize(font, kind_name(a), size).x + cp * 2.0
	if big:
		# 王冠は枠を描いた後、右上に重なる。
		if a.pub.get("crowned", false):
			right -= 12.0 * cp
		right -= crest(a, Vector2(right - 15.0, mid), 30.0, cp) + cp
		var words := "・".join(L._kw_names(a))
		if _above(words, right - x, L.body_of(a)):
			L.tc(a, font24(true), Vector2((x + right) * 0.5, mid), words, 24, fg(a))
			return true
	elif a.has_meta("trigs"):
		for t in a.get_meta("trigs"):
			var key := String(t[0])
			var label := TagCards.trig_tab(key)
			if x + U.tsize(L.f_head, label, 16).x > right:
				# 「にぎわい3」は、場所があれば「賑3」まで出す。
				var mark := String(TagCards.Ext.trig_def(key).get("mark", L.trig_mark(key)))
				var tail := label.right(1)
				label = mark + tail if tail.is_valid_int() and x + 24.0 <= right else mark
			if x + 16.0 <= right:
				L.tl(a, L.f_head, Vector2(x, mid), label, 16, L.C_ACT if t[1] else L.BONE_SOFT)
			break
	return false


# 言葉だけの札と、上に収まらない長い組み合わせは本文の先頭で読む。
func _above(words: String, space: float, body: String) -> bool:
	return words != "" and body != "" and U.tsize(font24(true), words, 24).x <= space


# 句読点を前の字とまとめてから幅を判定し、右の枠へはみ出すのを防ぐ。
func rows(ps: Array, font: Font, size: int, width: float) -> Array:
	var out: Array = []
	for p in ps:
		var groups: Array[String] = []
		for token in U._tokens(p.s):
			if not groups.is_empty() and (U.NO_HEAD.contains(token[0]) or U.NO_TAIL.contains(groups[-1].right(1))):
				groups[-1] += token
			else:
				groups.append(token)
		var line := ""
		var start := 0
		for word in groups:
			if line != "" and U.tsize(font, line + word, size).x > width:
				out.append({"s": line, "from": start, "p": p})
				start += line.length()
				line = ""
			line += word
		if line != "":
			out.append({"s": line, "from": start, "p": p})
	return out


func _body(a, area: Rect2, with_kw: bool) -> void:
	var ps := paras(a, "open", with_kw)
	# 条件と結果がそれぞれ1行に収まるなら、条件の末尾で折る。
	if ps.size() == 1:
		var line := String(ps[0].s)
		var at := maxi(line.find("："), line.find("、")) + 1
		if at > 0 and U.tsize(font24(), line, 24).x > area.size.x \
				and U.tsize(font24(), line.left(at), 24).x <= area.size.x \
				and U.tsize(font24(), line.substr(at), 24).x <= area.size.x:
			ps[0].s = line.left(at)
			ps.append({"s": line.substr(at), "head": 0, "col": fg(a)})
	text(a, area, ps, true, 30.0, 24.0)


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var win := window(a, kind)
	var big := kind == "open"
	var right := vis_r(a, kind, r, cp) - cp * 2.0
	card(a, r, cp, win)
	var above := _header(a, kind, win, cp, right)
	var bar := Rect2(win.position.x, win.end.y, win.size.x, 36.0 if big else 27.0)
	a.draw_rect(bar, hue(a))
	var nm: String = L.name_of(a)
	if big:
		L.tc(a, font24(true), bar.get_center(), nm, 24, L.INK2)
		# 幅280の見本でも全角11字を確保する。
		var width := maxf(264.0, r.size.x - cp * 6.0)
		_body(a, Rect2(-width * 0.5, bar.end.y + cp, width, 104.0), not above)
	else:
		var nx := bar.position.x + cp
		var col := col_of(a)
		if col != "":
			var t := Rect2(bar.position + Vector2(cp, cp), Vector2.ONE * (bar.size.y - cp * 2.0))
			L.stair(a, t, cp, 1, L.INK2)
			L.tc(a, L.f_head, t.get_center(), TagCards.color_mark(col), 16, hue(a))
			nx += t.size.x + cp
		L.tl(a, L.f_head, Vector2(nx, bar.get_center().y), L.clip16(nm, right - nx), 16, L.INK2)
