extends "base.gd"
## 見出し：判断に要る情報（コスト・名前・攻撃力・体力・色・種類・言葉）を札の上部1か所の見出し板にすべて集約し、絵の下に帯を挟まず絵と効果文を直接つなぐ枠（閉じた手札は底まで絵を広げる）。


func title() -> String:
	return "見出し"


func open_w() -> float:
	return 320.0


func cy(kind: String) -> float:
	return 0.48 if kind == "open" else 0.54


func _g(a, kind: String) -> Dictionary:
	var s: Vector2 = a.size()
	var cp: float = L._cp(a)
	var x0 := -s.x * 0.5
	var y0 := -s.y * 0.5
	if kind == "closed":
		var row1 := 27.0
		var bh := 26.0
		var row2 := bh + cp * 2.0
		var row1_y := y0 + cp
		var strip_y := row1_y + row1 + cp
		var rule1_y := strip_y + row2
		var win_y := rule1_y + cp * 2.0
		var win_h := y0 + s.y - cp * 2.0 - win_y
		return {
			"row1_y": row1_y,
			"row1_h": row1,
			"strip_y": strip_y,
			"strip_h": row2,
			"badge_y": strip_y + cp,
			"badge_h": bh,
			"rule1_y": rule1_y,
			"win": Rect2(x0 + cp * 2.0, win_y, s.x - cp * 4.0, win_h),
		}
	var row1_o := maxf(35.0, cp * 7.0)
	var bh_o := 34.0
	var row2_o := bh_o + cp * 2.0
	var row1_yo := y0 + cp
	var strip_yo := row1_yo + row1_o + cp
	var rule1_yo := strip_yo + row2_o
	var win_yo := rule1_yo + cp * 2.0
	var bed_h := 130.0
	var win_ho := roundf(y0 + s.y - cp - bed_h - cp * 2.0 - win_yo)
	var rule2_yo := win_yo + win_ho + cp
	var bed_yo := rule2_yo + cp
	var bed_actual := y0 + s.y - cp - bed_yo
	return {
		"row1_y": row1_yo,
		"row1_h": row1_o,
		"strip_y": strip_yo,
		"strip_h": row2_o,
		"badge_y": strip_yo + cp,
		"badge_h": bh_o,
		"rule1_y": rule1_yo,
		"rule2_y": rule2_yo,
		"bed_y": bed_yo,
		"bed_h": bed_actual,
		"win": Rect2(x0 + cp * 2.0, win_yo, s.x - cp * 4.0, win_ho),
	}


func window(a, kind: String) -> Rect2:
	var g: Dictionary = _g(a, kind)
	var win: Rect2 = g.win
	return win


func _dc(v: int, big: bool) -> float:
	if big:
		return 3.0 if v >= 10 else 4.0
	return 2.0 if v >= 10 else 3.0


func _live_trig(a) -> String:
	if not a.has_meta("trigs"):
		return ""
	var trigs: Array = a.get_meta("trigs")
	for t in trigs:
		if bool(t[1]):
			var lbl: String = String(TagCards.trig_tab(String(t[0]))).trim_suffix("：")
			if lbl != "":
				return lbl
	return ""


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var g: Dictionary = _g(a, kind)
	var win: Rect2 = g.win
	var big := kind == "open"
	var vr := vis_r(a, kind, r, cp)
	var col_ink2: Color = L.INK2
	var col_soft: Color = L.BONE_SOFT
	var col_act: Color = L.C_ACT
	var f_head: Font = L.f_head
	var card_hue: Color = hue(a)
	var text_fg: Color = fg(a)

	card(a, r, cp, win)

	# 見出し1段目：左にコスト、右に名前（開いた札は幅265で11字まで切らない）
	var row1_y: float = g.row1_y
	var row1_h: float = g.row1_h
	var cost_v: int = int(a.card.get("cost", 0))
	var cost_r := Rect2(r.position.x + cp, row1_y, row1_h, row1_h)
	num(a, cost_r, "cost", cp, _dc(cost_v, big), idle(a, kind))
	var nx := cost_r.end.x + cp
	var nw := maxf(0.0, vr - cp * 2.0 - nx)
	name_l(a, Vector2(nx, roundf(row1_y + row1_h * 0.5)), nw, big)

	# 見出し2段目：濃い紺の計器帯に 攻撃力・体力（呪文は種類）・言葉小札・色の紋 をまとめる
	var strip_y: float = g.strip_y
	var strip_h: float = g.strip_h
	var badge_y: float = g.badge_y
	var badge_h: float = g.badge_h
	a.draw_rect(Rect2(r.position.x + cp, strip_y, r.size.x - cp * 2.0, strip_h), col_ink2)

	var yc := roundf(badge_y + badge_h * 0.5)
	var x := r.position.x + cp * 2.0
	var xr := vr - cp * 2.0
	var sz := 24.0 if big else 20.0

	if is_unit(a):
		var st: Dictionary = L.stats_of(a)
		var atk_v: int = maxi(0, int(st.atk))
		var hp_v: int = maxi(0, int(st.hp))
		var bw := 42.0 if big else 28.0
		num(a, Rect2(x, badge_y, bw, badge_h), "atk", cp, _dc(atk_v, big))
		x += bw + cp * 2.0
		num(a, Rect2(x, badge_y, bw, badge_h), "hp", cp, _dc(hp_v, big))
		x += bw + cp * 2.0
		if col_of(a) != "" and xr - sz >= x:
			var cw := crest(a, Vector2(xr - sz * 0.5, yc), sz, cp)
			if cw > 0.0:
				xr -= cw + cp
	else:
		if col_of(a) != "" and xr - sz >= x:
			var cw_s := crest(a, Vector2(xr - sz * 0.5, yc), sz, cp)
			if cw_s > 0.0:
				xr -= cw_s + cp
		var kn := kind_name(a)
		if kn != "" and xr > x:
			var clipped: String = L.clip16(kn, xr - x)
			L.tl(a, f_head, Vector2(x, yc), clipped, 16, text_fg)
			x += U.tsize(f_head, clipped, 16).x + cp * 2.0

	var mw := marks(a, x, yc, sz, cp, xr)
	x += mw

	# 閉じた手札で今まさに働く条件があれば、見出し帯の余白に緑で1語だけ出す
	if not big and not idle(a, kind):
		var lt := _live_trig(a)
		if lt != "":
			var lw: float = U.tsize(f_head, lt, 16).x
			if x + lw <= xr:
				L.tl(a, f_head, Vector2(x, yc), lt, 16, col_act)

	# 見出し板と絵を分ける札の色の線
	var rule1_y: float = g.rule1_y
	rule(a, r, rule1_y, cp, card_hue)

	# 開いた札のみ：絵のすぐ下に落ち着いた線と濃い紺の文面を置き、24px固定で5行（言葉1行＋文4行）まで収める
	if big:
		var rule2_y: float = g.rule2_y
		var bed_y: float = g.bed_y
		var bed_h: float = g.bed_h
		rule(a, r, rule2_y, cp, col_soft)
		a.draw_rect(Rect2(r.position.x + cp, bed_y, r.size.x - cp * 2.0, bed_h), col_ink2)
		var tx_r := Rect2(r.position.x + cp * 2.0, bed_y + 4.0, r.size.x - cp * 4.0, bed_h - 8.0)
		text(a, tx_r, paras(a, kind, true), true, 29.0, 24.0)
# END
