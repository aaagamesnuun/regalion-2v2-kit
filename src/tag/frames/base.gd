extends RefCounted
## 手札（閉じた札・開いた札）と見本の札の「枠」の土台。枠1つ＝このファイルを継いだ1ファイル（frames/<id>.gd）。look2.gd が呼ぶ。
## 決まり：
##   ・絵の窓の大きさは、文の量に関係なく、その枠ではいつも同じ。
##   ・効果の字の大きさは1つだけ（開いた札 24px＝PixelMplus12 の2倍／閉じた札 16px＝DotGothic16）。長い文は字を縮めず行送りを詰める。
##   ・絵の上には何も載せない（コスト・色・攻撃力・体力・言葉は、全部 絵の外）。
## 約束：札の中心が原点。draw_set_transform は使わない（傾きのシェーダーが頂点を動かす）。窓の所は塗らずに空ける（card()）。
## kind＝"closed"（閉じた手札。幅 184。右どなりに a.cover だけ隠れる）／"open"（開いた手札・見本。幅 280〜380）

const TagCards = preload("res://src/tag/cards.gd")
const Charm = preload("res://src/tag/charm.gd")
const Encore = preload("res://src/tag/ext/encore.gd")
const SD = preload("res://src/battle/skin_data.gd")
const U = preload("res://src/battle/util.gd")

var _reg: FontFile
var _bold: FontFile
var _look: WeakRef
var L:          # look2（色・階段の角・升目の数字などの道具を持つ）。look2 が枠を持つので、こちらは弱い参照（持ち合うと終了時に残る）
	get:
		return _look.get_ref()


func _init(look) -> void:
	_look = weakref(look)


# ---------------------------------------------------------------- 枠ごとに書く所
func title() -> String:
	return ""


func handles(a, kind: String) -> bool:
	return kind == "closed" or (kind == "open" and float(a.w) >= 280.0)


## 絵の窓（札の座標）。
func window(_a, _kind: String) -> Rect2:
	return Rect2()


## 触れて開いた手札の幅。
func open_w() -> float:
	return 320.0


## 窓が絵より横長・縦長のとき、絵の縦のどこを中心に見せるか（0 上〜1 下）。
func cy(_kind: String) -> float:
	return 0.54


func draw(_a, _kind: String, _s: Vector2, _cp: float, _r: Rect2) -> void:
	pass


# ---------------------------------------------------------------- 道具
static func _crisp(path: String) -> FontFile:
	var f: FontFile
	if ResourceLoader.exists(path):
		f = (load(path) as FontFile).duplicate() as FontFile
	else:      # まだ取りこんで（--import）いない作業フォルダでも、字を出す
		f = FontFile.new()
		f.load_dynamic_font(path)
	f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	f.hinting = TextServer.HINTING_NONE
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	U.keep_dot(f)
	return f


## 24px 用の字（12 ドットの字なので、24・36 でだけ くっきり出る）。
func font24(bold: bool = false) -> FontFile:
	if _reg == null:
		_reg = _crisp("res://fonts/PixelMplus12-Regular.ttf")
		_bold = _crisp("res://fonts/PixelMplus12-Bold.ttf")
	return _bold if bold else _reg


## 札の地と外の線。窓（win）は塗らずに空ける。
func card(a, r: Rect2, cp: float, win: Rect2) -> void:
	L._frame(a, r, cp, win)
	L._art(a, win, 0.18)


func col_of(a) -> String:
	return L.card_color(a)


## 札の色（無色と、色の決まりが無い箱は骨色）。
func hue(a) -> Color:
	var c: String = L.card_color(a)
	return TagCards.color_hue(c) if c != "" else L.BONE


func is_unit(a) -> bool:
	return String(a.card.get("kind", "m")) == "m"


## 使えない札の字は控えめに。
func fg(a) -> Color:
	return L.BONE_SOFT if float(a.dim) >= 0.2 else L.BONE


## 自分が動けない間の、閉じた手札か（コストを枠だけにする）。
func idle(a, kind: String) -> bool:
	return kind == "closed" and String(a.mode) == "hand" and L.battle != null and not (L.battle.my_turn() or L.battle.responding())


## 数字の升。k＝cost｜atk｜hp。r＝板、dc＝数字の1升（板は塗り、数字は紺。傷ついた体力は反転、上がっている数字は右肩に ▲）。
func num(a, r: Rect2, k: String, cp: float, dc: float, soft: bool = false) -> void:
	var st: Dictionary = L.stats_of(a) if k != "cost" else {}
	var v: int = L.cost_now(a) if k == "cost" else maxi(0, int(st.atk if k == "atk" else st.hp))
	var col: Color = (L.C_MANA if v == int(a.card.get("cost", 0)) else L.C_ACT) if k == "cost" else (L.C_ATK if k == "atk" else L.C_HP)
	var ink: Color = L.INK2
	if k == "hp":
		ink = L.BONE
	if soft or (k == "hp" and bool(st.hurt)):
		L.stair(a, r, cp, 1, L.INK)
		L.stair_frame(a, r, cp, 1, L.BONE_SOFT if soft else col)
		ink = L.BONE_SOFT if soft else L.C_HP_L
	elif k == "atk":
		var c := roundf(r.size.y * 0.34 / cp) * cp       # 攻撃力は右下を落とした旗（形でも見分ける）
		U.fill(a, PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y - c), Vector2(r.end.x - c, r.end.y), Vector2(r.position.x, r.end.y)]), col)
	else:
		L.stair(a, r, cp, 1, col)
	L.pnum(a, r.get_center() - Vector2(cp * 0.5 if k == "atk" else 0.0, 0), str(v), dc, ink)
	if (k == "atk" and int(st.atk_up) > 0) or (k == "hp" and bool(st.hp_up)):
		for i in 3:
			var w := cp * float(1 + i * 2)
			a.draw_rect(Rect2(r.end.x - cp - w * 0.5, r.position.y - cp * 2.0 + i * cp, w, cp), L.C_ACT)


## 名前。big＝24px の太字（11字まで入る幅 264 が目安）、そうでなければ 16px。
func name_l(a, p: Vector2, width: float, big: bool) -> void:
	var nm: String = L.name_of(a)
	if big:
		L.tl(a, font24(true), p, L.clip_n(nm, 24, width), 24, fg(a))
	else:
		L.tl(a, L.f_head, p, L.clip16(nm, width), 16, fg(a))


## 効果の段落：[{"s"（文）, "head"（「連携：」など、先頭の色を変える字数）, "col"（その色）}]。kw＝言葉（突撃など）を1段落目に入れるか。
## 条件つきの効果は、いま出したら起きる＝緑／起きない＝控えめ、を見出しの色で出す（絵の上に札を載せない）。
func paras(a, kind: String, kw: bool) -> Array:
	var out: Array = []
	if kw:
		var kn: Array = L._kw_names(a)
		if not kn.is_empty():
			out.append({"s": "・".join(kn), "head": 99, "col": fg(a)})
	var body: String = L.body_of(a)
	if L.battle != null and kind == "closed" and L.battle.has_method("line_live") and L.battle.line_live():
		body = Encore.text_now(L.battle.g, a.card, body)
	if body == "":
		return out
	var trigs: Array = a.get_meta("trigs") if a.has_meta("trigs") else []
	for s in body.split("\n"):
		var p := {"s": String(s), "head": 0, "col": fg(a)}
		var at := String(s).find("：")
		if at > 0 and at <= 6:
			p.head = at + 1
			p.col = L.C_ATK
			for t in trigs:
				if String(s).begins_with(String(TagCards.trig_tab(String(t[0])))):
					p.col = L.C_ACT if bool(t[1]) else L.BONE_SOFT
		out.append(p)
	return out


## 折り返し：[{"s", "from"（段落の中の何字目から）, "p"（段落）}]
func rows(ps: Array, font: Font, size: int, width: float) -> Array:
	var out: Array = []
	for p in ps:
		var at := 0
		for s in U.wrap_text(font, size, String(p.s), width):
			out.append({"s": String(s), "from": at, "p": p})
			at += String(s).length()
	return out


static func _cls(ch: String) -> int:
	var c := ch.unicode_at(0)
	if c >= 0x3041 and c <= 0x309f:
		return 1
	if (c >= 0x30a1 and c <= 0x30fa) or c == 0x30fc:
		return 2
	if c >= 0x4e00 and c <= 0x9fff:
		return 3
	return 4 if (c >= 0x30 and c <= 0x39) or ch == "+" else 0


## 段落の最後の行に「ジ。」「く。」だけが残るときは、その語の頭から次の行へ送る（行の数は増えない）。
func _keep_words(rs: Array) -> void:
	for i in range(1, rs.size()):
		var tail := String(rs[i].s)
		if tail.length() > 3 or tail == "" or rs[i].p != rs[i - 1].p or not (_cls(tail[0]) in [1, 2]):
			continue
		var prev := String(rs[i - 1].s)
		for n in range(1, mini(9, prev.length() - 3)):
			var at := prev.length() - n
			var c := _cls(prev[at])
			var b := _cls(prev[at - 1])
			if c >= 2 and c != b and b != 4:
				rs[i].s = prev.substr(at) + tail
				rs[i].from = int(rs[i].from) - n
				rs[i - 1].s = prev.left(at)
				break


## 効果の文を r の中に左ぞろえで書く。字の大きさは変えない：入りきらないときは行送りだけ詰め、それでも余れば最後を「…」。
func text(a, r: Rect2, ps: Array, big: bool, lh: float, lh_min: float) -> void:
	var font: Font = font24() if big else L.f_body
	var size := 24 if big else 16
	var rs := rows(ps, font, size, r.size.x)
	if rs.is_empty():
		return
	_keep_words(rs)
	var pitch := maxf(lh_min, minf(lh, floorf(r.size.y / rs.size())))
	var fit := maxi(1, int(floorf((r.size.y + 2.0) / pitch)))
	if rs.size() > fit:
		rs = rs.slice(0, fit)
		rs[fit - 1].s = L.clip_n(String(rs[fit - 1].s) + "…", size, r.size.x)
	var y := r.position.y + pitch * 0.5
	for row in rs:
		var h: int = clampi(int(row.p.head) - int(row.from), 0, String(row.s).length())
		var x := r.position.x
		if h > 0:
			var hs := String(row.s).substr(0, h)
			var hf: Font = font24(true) if big else font
			L.tl(a, hf, Vector2(x, roundf(y)), hs, size, row.p.col)
			x += U.tsize(font, hs, size).x
		line(a, font, Vector2(x, roundf(y)), String(row.s).substr(h), size, r.end.x)
		y += pitch


## 札の文の1行（色の付かない所）。x_max＝欄の右の端。
## 行の終わりにぶら下がる「：」は、点が字のまんなかにあるので枠に重なる。前の字に寄せる（「。」「、」は点が左下にあるので、そのままで掛からない）。
func line(a, font: Font, p: Vector2, s: String, size: int, x_max: float) -> void:
	if s.ends_with("：") and p.x + U.tsize(font, s, size).x > x_max + 0.5:
		s = s.left(-1)
		L.tl(a, font, p + Vector2(U.tsize(font, s, size).x - roundf(size * 0.375), 0), "：", size, fg(a))
	L.tl(a, font, p, s, size, fg(a))
	hot(a, font, p, s, size)


## 書きかわったダメージの数（火攻め）だけ、だいだいで上からなぞる
func hot(a, font: Font, p: Vector2, s: String, size: int) -> void:
	if not s.contains("ダメージ") or not L.text_hot(a):
		return
	for q in Charm.nums(s):
		L.tl(a, font, p + Vector2(U.tsize(font, s.left(q[0]), size).x, 0), s.substr(q[0], q[1]), size, Color("ff8a2e") if fg(a).get_luminance() > 0.4 else Color("c43a00"))


## 言葉の1字の小札（守・飛…）を左から並べる。戻り＝使った幅。
func marks(a, x: float, yc: float, sz: float, cp: float, x_max: float) -> float:
	var x0 := x
	for k in L.kws_of(a):
		if x + sz > x_max:
			break
		var t := Rect2(x, roundf(yc - sz * 0.5), sz, sz)
		L.stair(a, t, cp, 1, L.BONE_SOFT if float(a.dim) >= 0.2 else L.BONE)
		if L.shapes_on() and L.Power.has_icon(String(k)):
			L.Power.icon(a, t.get_center(), String(k), 2.0, L.INK2)
		else:
			L.tc(a, L.f_head, t.get_center(), String(L.battle.kw_mark_of(k)), 16, L.INK2)
		x += sz + cp
	return x - x0


## 色の紋（火・水…）。無色は何も描かない。戻り＝使った幅。
func crest(a, c: Vector2, sz: float, cp: float) -> float:
	var col := col_of(a)
	if col == "":
		return 0.0
	var t := Rect2(c - Vector2(sz, sz) * 0.5, Vector2(sz, sz))
	L.stair(a, t, cp, 1, TagCards.color_hue(col))
	L.tc(a, L.f_head, c, TagCards.color_mark(col), 16, L.INK2)
	return sz


## 横の線（札の内がわの端から端まで）。
func rule(a, r: Rect2, y: float, cp: float, col: Color) -> void:
	a.draw_rect(Rect2(r.position.x + cp, y, r.size.x - cp * 2.0, cp), col)


## 種類の名前（駒は ""）。
func kind_name(a) -> String:
	return "" if is_unit(a) else String(SD.kind_name(String(a.card.get("kind", "m")), L.battle.art_set))


## 見えている右端（閉じた手札は、右どなりに隠れる分を引く）。
func vis_r(a, kind: String, r: Rect2, cp: float) -> float:
	return r.end.x - (clampf(float(a.cover), 0.0, r.size.x - cp * 10.0) if kind in ["closed", "mid"] else 0.0)
