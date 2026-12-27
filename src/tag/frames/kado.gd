extends "base.gd"
## かど：
## 左上にコスト、左下に攻撃力、右下に体力。札の色は枠と名前の帯の色で見せ、字では書かない。絵の大きさは全カード同じ。
## LAB「札」で2つを選ぶ。どの組でも絵の大きさは同じ：
##   カード名の位置：top＝絵の上／mid＝絵の下／low＝効果の下
##   攻撃力と体力：card＝札の下の角／art＝絵の下の角
## 名前の帯と数字が同じ段に来る組（mid＋art・low＋card）は、名前の両脇に数字が入り、効果の欄が全部使える。

const Lab = preload("res://src/tag/lab.gd")

var force_name := ""      # 撮影の引数 --fname=／--fstat=／--fsize=（保存した値は書きかえない）
var force_stat := ""
var force_size := ""
var overs := {}
var drawn := 0


func title() -> String:
	return "かど"


func open_w() -> float:
	return 340.0


func at_name() -> String:
	return force_name if force_name != "" else String(Lab.val("card_name_at", "mid"))


func at_stat() -> String:
	return force_stat if force_stat != "" else String(Lab.val("card_stat_at", "art"))


func body_size() -> int:
	return int(force_size if force_size != "" else Lab.val("card_body_size", "20"))


## 見本（幅280）では、大の字は中にする（入りきらない札が出るため。札ごとには変えない）。
func _size_at(w: float) -> int:
	return body_size() if w >= 330.0 else mini(20, body_size())


func cy(kind: String) -> float:
	return 0.5 if kind == "open" else 0.52


## kind "mid"＝山づくりの画面の、手元の大きい札（幅 180。swap_view.gd）：閉じた手札の名前の下に、効果の欄を足した形。欄の高さは全カード同じ（4行ぶん）。
## スマホでは 16 の字が読めないので、効果は書かずに名前を2行・数字を大きくする（文は長押しの見本で読む）。
const MID_BODY := 84.0
const MID_TEXT := 160.0      # 16 の字で 10 字
const MID_TEL := 54.0


func handles(a, kind: String) -> bool:
	return kind == "mid" or super(a, kind)


func tel() -> bool:
	return L.battle != null and L.battle.get("ph") != null


func hue(a) -> Color:
	return L.edge_hue(a)


## 段の寸法と、窓・名前の帯・効果の欄。
func _g(a, kind: String) -> Dictionary:
	var s: Vector2 = a.size()
	var cp: float = L._cp(a)
	var m := cp * 2.0
	var x := -s.x * 0.5 + m
	var w := s.x - m * 2.0
	var y0 := -s.y * 0.5 + m
	var y1 := s.y * 0.5 - m
	var nm := at_name()
	if kind == "mid":
		var nb := MID_TEL if tel() else 24.0
		var tb := 0.0 if tel() else MID_BODY
		return {"win": Rect2(x, y0, w, y1 - y0 - nb - tb), "bar": Rect2(x, y1 - nb - tb, w, nb), "body": Rect2(x, y1 - tb, w, tb)}
	if kind == "closed":
		var b := 24.0
		if nm == "top":
			return {"bar": Rect2(x, y0, w, b), "win": Rect2(x, y0 + b, w, y1 - y0 - b), "body": Rect2()}
		return {"bar": Rect2(x, y1 - b, w, b), "win": Rect2(x, y0, w, y1 - y0 - b), "body": Rect2()}
	var big: bool = s.x >= 330.0
	var bar := 44.0 if big else 38.0
	var th: float = {16: 84.0, 20: 106.0, 24: 116.0}.get(_size_at(s.x), 106.0)
	if not big and not ((nm == "mid" and at_stat() == "art") or (nm == "low" and at_stat() == "card")):
		th += 24.0      # 見本（幅280）で数字が効果の欄に掛かる組は、欄を全カード同じだけ広げる
	var ah := y1 - y0 - bar - th
	match nm:
		"top":
			return {"bar": Rect2(x, y0, w, bar), "win": Rect2(x, y0 + bar, w, ah), "body": Rect2(x, y0 + bar + ah, w, th)}
		"mid":
			return {"win": Rect2(x, y0, w, ah), "bar": Rect2(x, y0 + ah, w, bar), "body": Rect2(x, y0 + ah + bar, w, th)}
	return {"win": Rect2(x, y0, w, ah), "body": Rect2(x, y0 + ah, w, th), "bar": Rect2(x, y0 + ah + th, w, bar)}


func window(a, kind: String) -> Rect2:
	return _g(a, kind).win


## 数字の板。色の帯や絵の上でも読めるように、紺の縁を付ける。
func _plate(a, r: Rect2, k: String, cp: float, dc: float, soft: bool = false) -> void:
	L.stair(a, r.grow(cp), cp, 1, L.INK2)
	num(a, r, k, cp, dc, soft)


func draw(a, kind: String, _s: Vector2, cp: float, r: Rect2) -> void:
	var g := _g(a, kind)
	var win: Rect2 = g.win
	var bar: Rect2 = g.bar
	var body: Rect2 = g.body
	var big := kind == "open"
	var wide: bool = r.size.x >= 330.0
	var col := hue(a)
	var vr := vis_r(a, kind, r, cp)
	var mid := kind == "mid"
	var nm := at_name() if not mid else "mid"
	var st := at_stat()
	var unit := is_unit(a)
	# 地と枠：札の色
	L.stair(a, r, cp, 1, L.INK2.lerp(col, 0.16), win)
	L._art(a, win, 0.18)
	L.stair_frame(a, r, cp, 1, col)
	L.stair_frame(a, r.grow(-cp), cp, 0, col)
	a.draw_rect(bar, col)
	# 数字の板の大きさと場所
	var more: bool = big or (mid and tel())      # スマホの手元の札は、数字も大きく
	var ps := Vector2(46, 44) if wide else (Vector2(40, 38) if more else Vector2(34, 33))
	var dc := 4.0 if more else 3.0
	var e := cp if big else 0.0
	var by: float = r.end.y - e
	if big and st == "art":
		by = bar.end.y + 1.0 if nm == "mid" else win.end.y + roundf(ps.y * 0.25)
	elif not big:
		by = win.end.y - cp
	var paired: bool = (nm == "mid" and st == "art") or (nm == "low" and st == "card")
	var flank := big and unit and paired
	var pl := Rect2(r.position.x + e + (cp if not big else 0.0), by - ps.y, ps.x, ps.y)
	var pr := Rect2(vr - e - (cp if not big else 0.0) - ps.x, by - ps.y, ps.x, ps.y)
	# 効果
	if big:
		var hit: bool = unit and by - ps.y < body.end.y and by > body.position.y + 1.0
		var top_cut: float = by + cp * 2.0 - body.position.y if hit and st == "art" else 0.0
		_body(a, body, cp, by - ps.y - cp if hit and st == "card" else body.end.y + 99.0, ps.x + cp * 2.0, top_cut, st == "card" and not paired)
	# 名前
	var cs := Vector2(50, 50) if wide else (Vector2(44, 44) if more else Vector2(32, 32))
	var nx := bar.position.x + cp
	var xr := minf(bar.end.x, vr) - cp
	if nm == "top":
		nx += cs.x
		if not big:
			nx += 1.0
	elif flank:
		nx = pl.end.x + cp * 2.0
		xr = pr.position.x - cp * 2.0
	var size := 20 if wide else 16
	var f: Font = L.f_head
	var t: String = L.clip_n(L.name_of(a), size, xr - nx)
	if mid:
		_name_mid(a, bar, L.INK2)
		_text_mid(a, body)
	elif big and nm != "top":
		L.tc_bold(a, f, Vector2((nx + xr) * 0.5, bar.get_center().y), t, size, L.INK2)
	elif big:
		L.tl_bold(a, f, Vector2(nx, bar.get_center().y), t, size, L.INK2)
	else:
		L.tl(a, f, Vector2(nx, bar.get_center().y), t, size, L.INK2)
	# 左下・右下
	if unit:
		var sv: Dictionary = L.stats_of(a)
		_plate(a, pl, "atk", cp, dc - (1.0 if int(sv.atk) >= 10 else 0.0))
		_plate(a, pr, "hp", cp, dc - (1.0 if int(sv.hp) >= 10 else 0.0))
	# 閉じた手札：言葉の1字は数字のあいだ（場の駒と同じ並び）。いま出したら起きる効果だけ、右上に緑で
	if not big:
		if unit:
			marks(a, pl.end.x + cp * 2.0, by - 13.0, 24.0, cp, pr.position.x - cp)
		if a.has_meta("trigs"):
			for q in a.get_meta("trigs"):
				if bool(q[1]):
					var lb := String(TagCards.trig_tab(String(q[0])))
					var lw: float = U.tsize(L.f_head, lb, 16).x + cp * 2.0
					var lr := Rect2(vr - cp * 3.0 - lw, win.position.y + cp, lw, 22.0)
					L.stair(a, lr.grow(cp), cp, 1, L.INK2)
					L.stair(a, lr, cp, 1, L.C_ACT)
					L.tc(a, L.f_head, lr.get_center(), lb, 16, L.INK2)
					break
	# 左上：コスト
	var cd := 4.0 if more else 3.0
	_plate(a, Rect2(r.position, cs), "cost", cp, cd - (1.0 if int(a.card.get("cost", 0)) >= 10 else 0.0), idle(a, kind))


## 効果の欄。字は1つの大きさ。cut_y より下の行は、左右の数字を避けて inset ずつ狭くする。
func _body(a, box: Rect2, cp: float, cut_y: float, inset: float, top_cut: float, center: bool) -> void:
	var size := _size_at(float(a.w))
	var font: Font = font24() if size == 24 else L.f_body
	var ps := paras(a, "open", true)
	if not is_unit(a) and kind_name(a) != "呪文":
		ps.push_front({"s": kind_name(a), "head": 99, "col": fg(a)})
	var pad := cp * 2.0
	var y0 := box.position.y + top_cut
	var hh := box.size.y - top_cut
	if ps.is_empty():
		_flavor(a, box, cp, y0, cut_y, false)
		return
	var fit := _fit(ps, font, size, box, cp, y0, cut_y, inset)
	var out: Array = fit[0]
	var lh: float = fit[1]
	if out.size() * lh > hh + 1.0:
		overs[String(a.card.get("id", ""))] = [out.size(), int(a.w)]      # 欄に入りきらない札（--fcards=all の検算で読む）
	drawn += 1
	var y := y0 + cp + lh * 0.5
	if not flavor_printed() and cut_y > box.end.y and out.size() * lh < hh:
		y += floorf((hh - out.size() * lh - cp) * 0.5)      # 札の文を書かないぶん、効果の文を欄の縦の真ん中に
	elif center and out.size() * lh < hh:
		y += roundf((minf(hh, cut_y - y0) - out.size() * lh - cp) * 0.35) if y0 + out.size() * lh < cut_y else 0.0
	for row in out:
		if y + size * 0.5 > box.end.y + cp:
			break
		var s := String(row.s)
		var w: float = U.tsize(font, s, size).x
		var x := roundf(-w * 0.5) if center else box.position.x + pad + float(row.inset)
		var h := clampi(int(row.p.head) - int(row.from), 0, s.length())
		if h > 0:
			L.tl(a, font24(true) if size == 24 else font, Vector2(x, roundf(y)), s.left(h), size, row.p.col)
			x += U.tsize(font, s.left(h), size).x
		L.tl(a, font, Vector2(x, roundf(y)), s.substr(h), size, fg(a))
		hot(a, font, Vector2(x, roundf(y)), s.substr(h), size)
		y += lh
	_flavor(a, box, cp, y - lh * 0.5, cut_y, true)


## 手元の大きい札の名前：帯のまんなか。スマホは大きい字で2行まで。
func _name_mid(a, bar: Rect2, ink: Color) -> void:
	var hide := clampf(float(a.cover), 0.0, bar.size.x * 0.5)      # 右どなりの札に隠れている幅
	var c := bar.get_center() - Vector2(roundf(hide * 0.5), 0)
	var bw := bar.size.x - hide
	if not tel():
		L.tc(a, L.f_head, Vector2(c.x, c.y), L.clip_n(L.name_of(a), 16, bw - 6.0), 16, ink)
		return
	var rs: Array = L._name_split(L.name_of(a), maxi(1, int(bw / 24.0)), 2)
	var lh := 25.0
	var y := roundf(c.y - (rs.size() - 1) * 12.5)
	if rs.size() > 1 and a.has_meta("low"):      # スマホの対戦の手札：札の下が画面の外へ出るので、2行の名前は詰めて上へ
		lh = 21.0
		y = roundf(bar.position.y + 12.0)
	for row in rs:
		L.tc(a, font24(), Vector2(c.x, y), L.clip_n(String(row), 24, bw), 24, ink)
		y += lh


## 手元の大きい札の効果：16 の字・1行10字。4行までは同じ行送り、5行の札だけ詰める。欄の縦のまんなかに置く。
func _text_mid(a, box: Rect2) -> void:
	if box.size.y <= 0.0:
		return
	var ps := paras(a, "open", true)
	if not is_unit(a) and kind_name(a) != "呪文":
		ps.push_front({"s": kind_name(a), "head": 99, "col": fg(a)})
	if ps.is_empty():
		return
	# 右どなりの札に隠れる手札（枚数が多いとき）は、見えている幅で折り返す。6枚までは少し左へ寄せるだけで、10字のまま入る
	var hide := clampf(float(a.cover), 0.0, box.size.x * 0.5)
	var tw := MID_TEXT if hide <= 11.0 else floorf((float(a.w) - hide - 10.0) / 16.0) * 16.0
	var out := _flow(ps, L.f_body, 16, tw, 0.0, 19.0, 9999.0, 0.0)
	var lh := clampf(floorf((box.size.y - 2.0) / out.size()), 16.0, 19.0)
	var most := int((box.size.y + 1.0) / lh)
	if out.size() > most:
		overs[String(a.card.get("id", ""))] = [out.size(), int(a.w)]
		out = out.slice(0, most)
		out[most - 1].s = L.clip_n(String(out[most - 1].s) + "…", 16, tw)
	drawn += 1
	var x := roundf(box.get_center().x - MID_TEXT * 0.5 - minf(hide, 4.0))
	var y := box.position.y + floorf((box.size.y - out.size() * lh) * 0.5) + lh * 0.5
	for row in out:
		var s := String(row.s)
		var h := clampi(int(row.p.head) - int(row.from), 0, s.length())
		var hx := 0.0
		if h > 0:
			L.tl(a, L.f_body, Vector2(x, roundf(y)), s.left(h), 16, row.p.col)
			hx = U.tsize(L.f_body, s.left(h), 16).x
		line(a, L.f_body, Vector2(x + hx, roundf(y)), s.substr(h), 16, x + tw)
		y += lh


## 効果の行と行送り。欄に入るまで、行送りだけを詰める。
func _fit(ps: Array, font: Font, size: int, box: Rect2, cp: float, y0: float, cut_y: float, inset: float) -> Array:
	var lh := {16: 22.0, 20: 26.0, 24: 28.0}.get(size, 26.0) as float
	var out: Array = []
	for pass_i in 6:
		out = _flow(ps, font, size, box.size.x - cp * 4.0, y0 + cp, lh, cut_y, inset)
		if out.size() * lh <= box.end.y - y0 - cp or lh <= size + 1.0:
			break
		lh -= 1.0
	return [out, lh]


# ---------------------------------------------------------------- 札の文（フレーバー）
const FL_LH := 21.0


## 札の文を札の上に書くか。
static func flavor_printed() -> bool:
	return String(Lab.val("card_flavor_at", "hover")) == "card"


## 札の文の行。箱に無い・札の上に書かない決まりなら []。
func _fl_rows(id: String, width: float) -> Array:
	var s: String = TagCards.flavor(id) if flavor_printed() else ""
	return Array(U.wrap_text(L.f_body, 16, s, width)) if s != "" else []


## y0 から下の空きに n 行が入るか。under＝上に効果の文がある（点線1本ぶん空ける）。
func _fl_room(n: int, box: Rect2, cp: float, y0: float, cut_y: float, under: bool) -> bool:
	return n * FL_LH + (cp * 3.0 if under else 0.0) <= minf(box.end.y, cut_y) - y0 + 1.0


## 効果の下の空きに、枠の色を混ぜた薄い字で書く。効果が無い札は、欄のまんなかに。
func _flavor(a, box: Rect2, cp: float, y0: float, cut_y: float, under: bool) -> void:
	if a.has_meta("plain"):
		return      # 見届け帳（book_view.gd）：文は右の頁に大きく出すので、札には書かない
	var rs := _fl_rows(String(a.card.get("id", "")), box.size.x - cp * 4.0)
	if rs.is_empty() or not (at_name() == "mid" and at_stat() == "art") or not _fl_room(rs.size(), box, cp, y0, cut_y, under):
		return
	var bottom := minf(box.end.y, cut_y)
	var h := rs.size() * FL_LH
	var y := roundf((y0 + bottom - h) * 0.5 if not under else bottom - h - (cp if bottom - h - cp >= y0 + cp * 2.0 else 0.0))
	var col: Color = L.BONE_SOFT.lerp(hue(a), 0.35).lightened(0.12)
	if under:
		L.dash_line(a, Vector2(box.position.x + cp * 2.0, y - cp), Vector2(box.end.x - cp * 2.0, y - cp), cp, cp, cp * 2.0, Color(col, 0.55))
	for row in rs:
		L.tl(a, L.f_body, Vector2(box.position.x + cp * 2.0, roundf(y + FL_LH * 0.5)), String(row), 16, col)
		y += FL_LH


## 札の代わりに寸法だけを量るための入れ物。
class Dummy extends RefCounted:
	var card := {}
	var pub := {}
	var w := 340.0
	var dim := 0.0
	var mode := "hand"
	var cover := 0.0
	var face_down := false
	func size() -> Vector2:
		return Vector2(w, w * 1.4)


## 幅 w で開いたとき、札の文が札の上に入るか（入らない札は、右の説明の板に出す）。
func flavor_on_card(card: Dictionary, w: float) -> bool:
	var a := Dummy.new()
	a.card = card
	a.w = w
	var cp: float = L._cp(a)
	var g := _g(a, "open")
	var box: Rect2 = g.body
	var rs := _fl_rows(String(card.get("id", "")), box.size.x - cp * 4.0)
	if rs.is_empty() or not (at_name() == "mid" and at_stat() == "art"):
		return false      # 数字が欄に掛かる組では、いつも板のほうに出す
	var ps := paras(a, "open", true)
	if ps.is_empty():
		return _fl_room(rs.size(), box, cp, box.position.y, 9999.0, false)
	var size := _size_at(w)
	var fit := _fit(ps, font24() if size == 24 else L.f_body, size, box, cp, box.position.y, 9999.0, 0.0)
	return _fl_room(rs.size(), box, cp, box.position.y + cp + (fit[0] as Array).size() * float(fit[1]), 9999.0, true)


func _flow(ps: Array, font: Font, size: int, width: float, y: float, lh: float, cut_y: float, inset: float) -> Array:
	var out: Array = []
	var paras2: Array = []
	for q in ps:
		# 「きっかけ：」の後ろが1行に収まるなら、そこで折る（行の数は増えない）
		var cut := String(q.s).find("：") + 1
		if cut > 7 and U.tsize(font, String(q.s), size).x > width and U.tsize(font, String(q.s).substr(cut), size).x <= width and U.tsize(font, String(q.s).left(cut), size).x <= width:
			paras2.append({"s": String(q.s).left(cut), "head": q.head, "col": q.col})
			paras2.append({"s": String(q.s).substr(cut), "head": 0, "col": q.col})
		else:
			paras2.append(q)
	for p in paras2:
		var rest := String(p.s)
		var from := 0
		while rest != "":
			var ins := inset if y + out.size() * lh + lh * 0.5 + size * 0.5 > cut_y else 0.0
			var line := String(U.wrap_text(font, size, rest, width - ins * 2.0)[0])
			if line == "":
				break
			out.append({"s": line, "from": from, "p": p, "inset": ins})
			from += line.length()
			rest = rest.substr(line.length())
	_keep_words(out)
	return out
