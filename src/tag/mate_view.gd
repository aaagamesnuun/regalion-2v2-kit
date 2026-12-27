extends RefCounted
## 相方チャームの山づくりでの見せ方（決まりは charm.gd の「相方チャーム」・配り方は swap.gd の _deal_mate。試合の卓は charm_view.gd）。
##   ・ガチャ：開封の前に、4人が1人1回ずつカプセルを引く（gacha_view.gd）。
##   ・チャームは丸い札。デッキに入る四角い札とは、形でも出どころでも別の物だと分かるように。中は背景なしの立体（charm3d.gd）。
##   ・開封の棚：左＝1戦目に組む人のチャーム・右＝2戦目に組む人のチャーム（どちらも「あなたの札」に効く）・まんなか＝あなたのチャーム（2人の札に効く）。
##   ・交換：柱と山の見出しに、同じ3つ。札には「左と組むと強い」「右と組むと強い」の印（丸に、向きの先を付けた形。色はそのチャームのカプセルの色）だけを付ける。
## どれを渡すと得かは、画面に書かない。swap_view.gd が、この形の卓でだけ作る。

const Charm = preload("charm.gd")
const Charm3D = preload("charm3d.gd")
const Gacha = preload("gacha_view.gd")
const Round = preload("charm_round.gd")
const Cards = preload("cards.gd")
const CharmView = preload("charm_view.gd")
const Lab = preload("lab.gd")
const U = preload("res://src/battle/util.gd")

const LINE_H := 48.0                            # 「丸い札＋名前＋文」の1つ分の高さ
const FLY := 0.42                               # 棚へ飛ぶ秒

var v                                           # swap_view
var L
var gacha                                       # 引いている間だけ（gacha_view）
var low: Node2D                                 # 丸い札の層（札の下）
var high: Node2D                                # 丸い札の層（いちばん上：説明の板・飛んでいる物）
var live                                        # 触れたチャームの、立体の丸い札（charm_round.gd）
var fly: Array = []                             # 棚へ飛んでいる [{id, from, to, r0, r1, t}]
var _n := {-1: -1, 1: -1}                       # 棚の「合う札」の数（増えたら弾む）


static func reg() -> void:
	Lab.reg_bool("mate_lot", "開封の前に、チャームのガチャを回す", true, "チャーム")
	Lab.reg("mate_lot_len", "ガチャの演出の長さ", 1.0, 0.4, 2.0, 0.1, "チャーム", "×")


func setup(view) -> void:
	v = view
	L = v.look
	low = Node2D.new()
	high = Node2D.new()
	for n in [low, high]:
		Charm3D.soft(n)
	v.add_child(low)
	v.move_child(low, 0)
	v.top.add_child(high)
	low.draw.connect(_draw_low)
	high.draw.connect(_draw_high)
	v.draw.connect(low.queue_redraw)
	v.top.draw.connect(high.queue_redraw)
	live = Round.new()
	high.add_child(live)
	Charm3D.warm(v)
	var b = v.build
	var fresh: bool = b.phase() == "open" and b.packs_left(v.vs) >= int(b.cfg.sealed_packs)
	var auto: bool = v.table.auto_me and v.table._mem_interval_ms <= 0      # 自動で遊ぶときは飛ばす（メモリを測る回だけは見せる）
	if not fresh or v.table.instant or auto or not bool(Lab.val("mate_lot", true)):
		return
	var list: Array = []
	for e in [["opp", v._opp()], ["left", v._lft()], ["right", v._rgt()], ["me", v.vs]]:
		list.append({"who": e[0], "seat": int(e[1]), "id": b.mate_charm(int(e[1]))})
	gacha = Gacha.new()
	v.add_child(gacha)
	v.move_child(gacha, v.insp.get_index())
	gacha.setup(v, self, list)


func lot_on() -> bool:
	return gacha != null


## ガチャを終える。nice＝3つの丸い札が、下の棚へ飛ぶ
func gacha_done(nice: bool) -> void:
	if gacha == null:
		return
	if nice:
		v.table.sfx.play("slide", -4.0)
		var from := {}
		for s in gacha.slots:
			from[int(s.seat)] = s
		gacha.queue_free()
		gacha = null
		for e in boxes():
			var s: Dictionary = from[int(e.seat)]
			fly.append({"id": String(e.id), "seat": int(e.seat), "from": s.p, "to": _icon_c(e), "r0": float(s.R), "r1": _icon_r(e), "t": 0.0})
			v._ch_wait[String(e.id)] = true
	else:
		gacha.queue_free()
		gacha = null
	v._redraw()


func step(dt: float) -> void:
	if gacha != null:
		if String(v._scene()) != "open" or v._rev_quick or v.build.packs_left(v.vs) < int(v.build.cfg.sealed_packs):
			gacha_done(false)      # 開封の時間が切れた・ほかの画面で開いた
		else:
			gacha.step(dt)
			v.top.queue_redraw()
		return
	for f in fly.duplicate():
		f.t = float(f.t) + dt
		if float(f.t) >= FLY:
			fly.erase(f)
			v._charm_land(String(f.id))
			v._ch_pop["%d:%s" % [int(f.seat), String(f.id)]] = 0.22
	if not fly.is_empty():
		high.queue_redraw()
	_count(dt)
	_step_live(dt)


func down(p: Vector2) -> void:
	gacha.down(p)


func btns() -> Array:
	return gacha.btns() if gacha != null else []


func f24() -> Font:
	var f = L.cur_frame() if L.has_method("cur_frame") else null
	return f.font24(false) if f != null and f.has_method("font24") else L.f_body


# ================================================================ 丸い札
## 触れたチャームの、立体の丸い札（説明の板の左上）。ふれている間、向きが変わる
var _live_at: Array = []      # [id, 中心, 半径]


func _step_live(dt: float) -> void:
	var e: Dictionary = v._ch_hover
	_live_at = []
	if not e.is_empty() and not v._done:
		if String(v._scene()) == "open":      # 棚は、板そのものに説明が書いてある。中の丸い札が、その場で立体になる
			_live_at = [String(e.id), _icon_c(e), _icon_r(e) * 1.06]
		else:
			_live_at = [String(e.id), (_detail_of(e).at as Vector2) + DETAIL_C, DETAIL_R]
	if _live_at.is_empty():
		live.clear()
		return
	live.show_at(String(_live_at[0]), _live_at[1], float(_live_at[2]), dt)


func _draw_low() -> void:
	if v._done or gacha != null or v._ch_board:
		return
	if String(v._scene()) == "open":
		if v.stage.star >= 0:
			return
		for e in boxes():
			if not v._ch_wait.has(String(e.id)):
				var pop := _popping(int(e.seat), String(e.id))
				Charm3D.coin(low, String(e.id), _icon_c(e) - Vector2(0, 6.0 if pop else 0.0), _icon_r(e) * (1.06 if pop or _hov(e) else 1.0))
		return
	for e in plaques():
		if not e.has("n"):
			var hov: bool = String(v._ch_hover.get("id", "")) == String(e.id)
			Charm3D.coin(low, String(e.id), _line_c(e), 25.0 if hov or _popping(int(e.seat), String(e.id)) else 23.0)


func _draw_high() -> void:
	for f in fly:
		var k := clampf(float(f.t) / FLY, 0.0, 1.0)
		var e := k * k * (3.0 - 2.0 * k)
		Charm3D.coin(high, String(f.id), (f.from as Vector2).lerp(f.to, e) + Vector2(0, -70.0 * sin(PI * e)), lerpf(float(f.r0), float(f.r1), e))


## 丸い札を入れる板：左の端が丸い（四角い札の枠と見まちがえない形）
static func pill(L, ci: CanvasItem, r: Rect2, hov: bool, pop: bool) -> void:
	var g := r.grow(3.0) if pop else r
	for pass_i in 3:      # 縁 → 線 → 地
		var q := g.grow(3.0 - pass_i * 3.0)
		var col: Color = [L.INK2, L.BONE if hov or pop else Color(L.LINE, 1.0), L.INK][pass_i]
		var h := q.size.y
		var n := int(roundf(h / 3.0))
		for i in n:
			var y := (i + 0.5) / n * 2.0 - 1.0
			var x0 := roundf(h * 0.5 * (1.0 - sqrt(maxf(0.0, 1.0 - y * y))) / 3.0) * 3.0      # 左は半円
			var x1 := 6.0 if i == 0 or i == n - 1 else (3.0 if i == 1 or i == n - 2 else 0.0)
			ci.draw_rect(Rect2(q.position.x + x0, q.position.y + i * 3.0, q.size.x - x0 - x1, 3.0), col)


# ================================================================ 部品
const HOT := Color("f0752a")                    # 火攻めの板の色（攻撃力の黄と見分ける）


## 力の札：+攻撃力（黄）・+体力（赤）・コスト -n（青）・倒す（赤いどくろ）・突撃（黄の矢）・血（赤いしずく）・ダメージ（だいだいの火）・×回数（骨色）
static func _plate_list(L, id: String) -> Array:
	var d := Charm.deck_of(id)
	match d:
		"even":
			return [["^", L.C_ATK, L.INK2]]
		"blood":
			return [["d" if Charm.MATE_BLEED == 1 else "d*%d" % Charm.MATE_BLEED, L.C_HP, L.BONE]]
		"fire":
			return [["f+%d" % Charm.MATE_BURN, HOT, L.INK2]]
		"echo":
			return [["*%d" % Charm.MATE_TIMES, L.BONE, L.INK2]]
	if Charm.MATE_UP.has(d):
		return [["+%d" % int(Charm.MATE_UP[d][0]), L.C_ATK, L.INK2], ["+%d" % int(Charm.MATE_UP[d][1]), L.C_HP, L.BONE]].filter(func(q): return q[0] != "+0")
	if Charm.MATE_CUT.has(d):
		return [["-%d" % int(Charm.MATE_CUT[d]), L.C_MANA, L.INK2]]
	return [["x", L.C_HP, L.BONE]] if Charm.slays() else [["+%d" % Charm.MATE_HIT, L.C_ATK, L.INK2]]


func plates_w(id: String, px: float) -> float:
	return plates_w_as(L, id, px)


static func plates_w_as(L, id: String, px: float) -> float:
	var w := -px * 1.5
	for q in _plate_list(L, id):
		w += L.pnum_size(String(q[0]), px).x + px * 5.5
	return w


## 左の辺・縦の真ん中 p。dim＝いまは効いていない（枠だけ）
func plates(ci: CanvasItem, p: Vector2, id: String, px: float, dim: bool = false) -> void:
	plates_as(L, ci, p, id, px, dim)


static func plates_as(L, ci: CanvasItem, p: Vector2, id: String, px: float, dim: bool = false) -> void:
	var x := p.x
	for q in _plate_list(L, id):
		var ns: Vector2 = L.pnum_size(String(q[0]), px)
		var r := Rect2(x, roundf(p.y - ns.y * 0.5 - px * 2.0), ns.x + px * 4.0, ns.y + px * 4.0)
		L.stair(ci, r.grow(px), px, 1, L.INK2)
		if dim:
			L.stair_frame(ci, r, px, 1, Color(q[1], 0.75))
			L.pnum(ci, r.get_center(), String(q[0]), px, Color(q[1], 0.85))
		else:
			L.stair(ci, r, px, 1, q[1])
			L.pnum(ci, r.get_center(), String(q[0]), px, q[2])
		x += r.size.x + px * 1.5


## 札に付ける印：丸い札を小さくした形（色はそのチャームのカプセルの色）に、向きの先。左の人のチャームは左向き・右の人のは右向き。c＝丸の真ん中
const DISC := [4, 2, 1, 1, 0, 0, 0, 0, 0, 1, 1, 2, 4]      # 13段の、左右のあき


func sign_at(ci: CanvasItem, c: Vector2, id: String, side: int, px: float = 2.0) -> void:
	disc(L, ci, c, id, side, px)


## 試合の手札でも同じ形を使う（side 0＝向きの先なし）
static func disc(L, ci: CanvasItem, c: Vector2, id: String, side: int, px: float = 2.0) -> void:
	var t := Charm3D.tint(id)
	var face: Color = t.lightened(0.10) if t.get_luminance() > 0.4 else t
	var o := Vector2(roundf(c.x - 6.5 * px), roundf(c.y - 6.5 * px))
	CharmView._crisp(L, ci)
	for pass_i in 3:      # 外の縁 → 骨色の輪 → 面
		var g: float = px * [2.0, 1.0, 0.0][pass_i]
		var col: Color = [L.INK2, L.BONE, face][pass_i]
		for i in 13:
			ci.draw_rect(Rect2(o.x + DISC[i] * px - g, o.y + i * px - g, (13 - DISC[i] * 2) * px + g * 2.0, px + g * 2.0), col)
		if side != 0 and pass_i < 2:
			for i in 3:
				var h: float = (9.0 - i * 3.0) * px + (g * 2.0 if pass_i == 0 else 0.0)
				var x := o.x - (i + 2) * px if side < 0 else o.x + (13 + i + 1) * px
				ci.draw_rect(Rect2(x - (px if pass_i == 0 else 0.0), c.y - h * 0.5, px * (3.0 if pass_i == 0 else 1.0), h), col)
	ci.draw_texture_rect(CharmView._mark_tex(Charm.deck_of(id)), Rect2(o + Vector2(px, px), Vector2(11, 11) * px), false, L.INK2 if face.get_luminance() > 0.35 else L.BONE)


## 「丸い札＋名前＋力＋文」の1つ分（高さ LINE_H）。丸い札そのものは、別の層（_draw_low）が描く
func line(ci: CanvasItem, p: Vector2, id: String, text: String, side: int) -> void:
	var x := p.x + 57.0
	var nm := Charm.name_of(id)
	var y := p.y + (LINE_H * 0.5 if text == "" else 12.0)
	L.tl_bold(ci, L.f_head, Vector2(x, y), nm, 16, L.BONE)
	plates(ci, Vector2(x + L.tw16(nm) + 12.0, y), id, 2.0)
	if side != 0:
		sign_at(ci, Vector2(x + L.tw16(nm) + 12.0 + plates_w(id, 2.0) + (30.0 if side < 0 else 24.0), y), id, side)
	if text != "":
		L.tl(ci, L.f_body, Vector2(x, p.y + 36.0), text, 16, L.BONE)


## 1行の文（柱と山の見出し）。mine＝自分のチャーム（相方の札に効く）
func short(id: String, mine: bool) -> String:
	var to := "相方" if mine else "あなた"
	var own := "あなた" if mine else "この人"
	var up: bool = L.U.up      # スマホは字が大きい
	match Charm.deck_of(id):
		"spell":
			return "%sの呪文。%sが出すまで" % [to, own] if up else "%sの呪文。%sが札を出すまで" % [to, own]
		"heavy":
			return "コスト%d以上。駒が倒れたら" % Charm.BIG if up else "%sのコスト%d以上。%sの駒が倒れたら" % [to, Charm.BIG, own]
		"small":
			var end := "を倒す" if Charm.slays() else "へ"
			return "コスト%d以下が、傷ついた敵%s" % [Charm.LIGHT, end] if up else "%sのコスト%d以下が、傷ついた敵%s" % [to, Charm.LIGHT, end]
		"mid":
			return "コスト%d。札を%d枚出したら" % [Charm.MID, Charm.MID_NEED] if up else "%sのコスト%d。%sが札を%d枚出したら" % [to, Charm.MID, own, Charm.MID_NEED]
		"fire":
			return "ダメージ。駒が攻撃したら" if up else "%sのダメージ。%sの駒が攻撃したら" % [to, own]
		"echo":
			return "出たとき・連携。呪文のあと" if up else "%sの出たとき・連携。%sの呪文で" % [to, own]
		"blood":
			return "血を払うと、敵の王にも" if up else "%sが血を払うと、敵の王にも" % to
		"twin":
			return "%sの、山に2枚入れた駒" % to
		"even":
			return "%sの、攻撃＝体力の駒" % to if up else "%sの、攻撃力と体力が同じ駒" % to
		"plain":
			return "%sの、能力の無い駒" % to
		"tough":
			return "%sの、体力＞攻撃の駒" % to if up else "%sの、体力が攻撃力より大きい駒" % to
	return "%sの、攻撃＞体力の駒" % to if up else "%sの、攻撃力が体力より大きい駒" % to


# ================================================================ 開封の棚
## 棚の3つ [{seat, id, rect, side, k, row}]。side：-1 左・1 右・0 自分
func boxes() -> Array:
	if lot_on() or v._done or String(v._scene()) != "open":
		return []
	var b = v.build
	var out := [{"seat": v._lft(), "side": -1, "rect": Rect2(36, 660, 648, 243)}, {"seat": v._rgt(), "side": 1, "rect": Rect2(1236, 660, 648, 243)}]
	if String(v.rev_state) != "recap":      # 当たりを並べている間は、まんなかにボタンと字が出る
		out.append({"seat": v.vs, "side": 0, "rect": Rect2(702, 777, 516, 126)})
	for e in out:
		e["id"] = b.mate_charm(int(e.seat))
		e["k"] = -1
		e["row"] = true
	return out


## 棚の丸い札の、枠の半径と真ん中
func _icon_r(e: Dictionary) -> float:
	return 51.0 if int(e.side) == 0 else 87.0


func _icon_c(e: Dictionary) -> Vector2:
	var r: Rect2 = e.rect
	return Vector2(r.position.x + (63.0 if int(e.side) == 0 else 111.0), r.get_center().y)


func _hov(e: Dictionary) -> bool:
	return v._ch_hover.get("rect") == e.rect


func _popping(seat: int, id: String) -> bool:
	return float(v._ch_pop.get("%d:%s" % [seat, id], 0.0)) > 0.1


func draw_shelf(ci: CanvasItem) -> void:
	var cids: Array = v._ch_cards()
	for e in boxes():
		var id := String(e.id)
		var r: Rect2 = e.rect
		var pop := _popping(int(e.seat), id)
		pill(L, ci, r, _hov(e), pop)
		var nm: String = L.clip_chars(v._who(int(e.seat)), 6)
		if int(e.side) == 0:
			var x := r.position.x + 132.0
			L.col_tag(ci, Vector2(x + (L.tw16("あなたのチャーム") + 18.0) * 0.5, r.position.y + 24.0), "あなたのチャーム", 16, L.BONE)
			L.tl_bold(ci, L.f_head, Vector2(x, r.position.y + 60.0), Charm.name_of(id), 32, L.BONE)
			plates(ci, Vector2(x + L.U.tsize(L.f_head, Charm.name_of(id), 32).x + 18.0, r.position.y + 60.0), id, 3.0)
			L.tl(ci, L.f_body, Vector2(x, r.position.y + 99.0), short(id, true), 16, L.BONE)
			continue
		var x := r.position.x + 219.0
		var role := "1戦目の相方" if int(e.side) < 0 else "2戦目の相方"
		var tg: Rect2 = L.col_tag(ci, Vector2(x + (L.tw16(role) + 18.0) * 0.5, r.position.y + 30.0), role, 16, L.C_ALLY)
		L.tl(ci, L.f_head, Vector2(tg.end.x + 12.0, r.position.y + 30.0), nm, 16, L.BONE)
		L.tl_bold(ci, L.f_head, Vector2(x, r.position.y + 75.0), Charm.name_of(id), 32, L.BONE)
		plates(ci, Vector2(x + L.U.tsize(L.f_head, Charm.name_of(id), 32).x + 18.0, r.position.y + 75.0), id, 3.0)
		var y := r.position.y + 123.0
		for s in fold(f24(), 24, Charm.text_mate(id, nm, "あなた"), r.end.x - x - 21.0).slice(0, 3):
			L.tl(ci, f24(), Vector2(x, y), String(s), 24, L.BONE)
			y += 33.0
		# 合う札の数（右上）。双子の2枚目は開封では出ないので、数の代わりに一言
		var n: int = v._fit_n(id, cids)
		var xr := r.end.x - 24.0
		if n == 0 and Charm.by_deck(id):
			L.t_r(ci, L.f_body, Vector2(xr, r.position.y + 75.0), "2枚目は、交換で", 16, L.BONE_SOFT)
			continue
		var ns: float = L.U.tsize(L.f_head, str(n), 64 if pop else 32).x
		L.t_r(ci, L.f_head, Vector2(xr, r.position.y + 36.0), str(n), 64 if pop else 32, L.C_ACT if pop else L.BONE if n > 0 else L.BONE_SOFT)
		L.t_r(ci, L.f_body, Vector2(xr - ns - 12.0, r.position.y + 37.0), "合う札", 16, L.BONE_SOFT)


## 合う札が表になるたびに、棚のその側が弾む
func _count(_dt: float) -> void:
	if String(v._scene()) != "open" or v._done:
		return
	var cids: Array = v._ch_cards()
	for side in [-1, 1]:
		var seat: int = v._lft() if side < 0 else v._rgt()
		var id: String = v.build.mate_charm(seat)
		var n: int = v._fit_n(id, cids)
		if int(_n[side]) >= 0 and n > int(_n[side]):
			v._ch_pop["%d:%s" % [seat, id]] = 0.26
			v.table.sfx.play("armor", -9.0, 1.25 if side > 0 else 1.05)
			v._redraw()
		_n[side] = n


## めくった大きい札の右上に、合う側の印
func draw_rev_marks(ci: CanvasItem) -> void:
	if lot_on():
		return
	for i in v.rev.size():
		if v.stage.star == i or not bool(v.rev_up[i]):
			continue
		var f: Array = v.build.fits_mates(String(v.rev[i]), v.vs)
		var p: Vector2 = v._rev_pos(i, v.rev.size()) + Vector2(v.REV_W * 0.5 - 33.0, -v.REV_W * 0.7 + 30.0)
		for side in [1, -1]:
			if bool(f[0 if side < 0 else 1]):
				sign_at(ci, p, v.build.mate_charm(v._lft() if side < 0 else v._rgt()), side, 3.0)
				p.y += 48.0


# ================================================================ 交換の画面
## 見出しの3つ [{seat, id, rect, side, k, row, big}]。触れると、合う札だけが明るく残る
func plaques() -> Array:
	var b = v.build
	var out: Array = []
	for side in [-1, 1]:
		var seat: int = v._lft() if side < 0 else v._rgt()
		out.append({"seat": seat, "side": side, "rect": Rect2(v._col_x(seat) + 12.0, 156.0, v.COL_W - 24.0, LINE_H - 3.0)})
	out.append({"seat": v.vs, "side": 0, "rect": Rect2(738, 126, 411, 54)})
	# 「左と組むと強い n枚」も、その人のチャームに触れたのと同じ
	out.append({"seat": v._lft(), "side": -1, "rect": Rect2(738, 186, 204, 36), "n": true})
	out.append({"seat": v._rgt(), "side": 1, "rect": Rect2(945, 186, 204, 36), "n": true})
	for e in out:
		e["id"] = b.mate_charm(int(e.seat))
		e["k"] = 0
		e["row"] = false
		e["big"] = false
	return out


## 柱の見出し（名前の下の1つ分）
func draw_plaque(ci: CanvasItem, e: Dictionary) -> void:
	var r: Rect2 = e.rect
	var id := String(e.id)
	var side := int(e.side)
	var hov: bool = String(v._ch_hover.get("id", "")) == id
	if e.has("n"):
		var n: int = v._fit_n(id, v.build.deck(v.vs))
		sign_at(ci, Vector2(r.position.x + (30.0 if side < 0 else 21.0), r.get_center().y), id, side)
		var x := r.position.x + 57.0
		var lab := ("左と組むと" if side < 0 else "右と組むと") if L.U.up else ("左と組むと強い" if side < 0 else "右と組むと強い")
		L.tl(ci, L.f_body, Vector2(x, r.get_center().y), lab, 16, L.BONE if hov else L.BONE_SOFT)
		L.t_r(ci, L.f_head, Vector2(r.end.x - 3.0, r.get_center().y), str(n), 32 if n < 10 else 16, L.BONE if n > 0 else L.BONE_SOFT)
		return
	if hov:
		ci.draw_rect(r, Color(L.BONE, 0.08))
	# スマホの柱は字が大きく、2行だと下の枠に触れる。名前と力だけにして、文は触れたときの板で
	line(ci, r.position + Vector2(6.0, 0.0 if side != 0 else 3.0), id, "" if side != 0 and L.U.up else short(id, side == 0), side)


## 見出しの丸い札の真ん中
func _line_c(e: Dictionary) -> Vector2:
	var r: Rect2 = e.rect
	return r.position + Vector2(29.0, LINE_H * 0.5 + (0.0 if int(e.side) != 0 else 3.0))


## 小さい札の印：左の人と組むと強い札は左の辺、右の人と組むと強い札は右の辺。コストの下・数字の上（どちらも隠さない高さ）。mine＝もう自分の札か（双子だけが見る）
func draw_marks(ci: CanvasItem, a, cid: String, hs: Vector2, pop: Rect2, mine: bool = true) -> void:
	var f: Array = v.build.fits_mates(cid, v.vs, mine)
	var y: float = a.position.y - hs.y + (36.0 if not a.mid else 87.0) * a.scale.x
	for side in [-1, 1]:
		if not bool(f[0 if side < 0 else 1]):
			continue
		var x: float = a.position.x - hs.x + 12.0 if side < 0 else a.position.x + hs.x - clampf(float(a.cover), 0.0, hs.x) * a.scale.x - 12.0
		if not pop.intersects(Rect2(x - 21.0, y - 15.0, 42.0, 30.0)):
			sign_at(ci, Vector2(x, y), v.build.mate_charm(v._lft() if side < 0 else v._rgt()), side)


## 触れたチャームの説明の板：左上に、立体の丸い札
const DETAIL_W := 429.0
const DETAIL_R := 75.0
const DETAIL_C := Vector2(96, 96)


## 板の中身 {id, at, head, text, foot}
func _detail_of(e: Dictionary) -> Dictionary:
	var seat := int(e.seat)
	var side := int(e.get("side", 0))
	var id := String(e.id)
	var nm: String = L.clip_chars(v._who(seat), 6)
	var at := Vector2(v.LX + v.COL_W + 21.0, 120.0)
	if side == 0:
		at = Vector2(738.0, 237.0)
	elif side > 0:
		at.x = v.RX - 21.0 - DETAIL_W
	return {"id": id, "at": at, "head": "あなたのチャーム" if side == 0 else "%sのチャーム" % nm,
		"text": Charm.text_mate(id, "あなた", "相方") if side == 0 else Charm.text_mate(id, nm, "あなた"),
		"foot": "1戦目は左の人の札に、2戦目は右の人の札に効く。あなたの札には効かない。" if side == 0 else "この人と組む、%sだけの力。" % ("1戦目" if side < 0 else "2戦目")}


func draw_detail(ci: CanvasItem) -> void:
	var e: Dictionary = v._ch_hover
	if e.is_empty() or v._done or gacha != null:
		return
	var d := _detail_of(e)
	detail(L, ci, d.at, DETAIL_W, d)


## チャームの文の折り返し。まず「、」で分け、それでも入らない分だけ、言葉の切れ目で折る（「コ／スト」「あな／た」と切らない）。
## 行の終わりの「、」「。」は点が左下にあるので、欄から少し出てよい
static func fold(font: Font, fs: int, s: String, width: float) -> Array:
	var out: Array = []
	var cur := ""
	for part in _clauses(s):
		if _fits(font, fs, cur + String(part), width):
			cur += String(part)
			continue
		if cur != "" and _fits(font, fs, String(part), width):      # 次の行にまるごと入る
			out.append(cur)
			cur = String(part)
			continue
		for q in words(String(part)):
			if cur != "" and not _fits(font, fs, cur + String(q), width):
				out.append(cur)
				cur = ""
			cur += String(q)
	if cur != "":
		out.append(cur)
	return out


static func _fits(font: Font, fs: int, s: String, width: float) -> bool:
	return U.tsize(font, s.rstrip("、。"), fs).x <= width


static func _clauses(s: String) -> Array:
	var out: Array = []
	var from := 0
	for i in s.length():
		if "、。".contains(s[i]):
			out.append(s.substr(from, i + 1 - from))
			from = i + 1
	if from < s.length():
		out.append(s.substr(from))
	return out


## 言葉の切れ目で分ける：漢字・カタカナ・数字の頭で切り、うしろに続くひらがな・記号は前に付ける（「コスト3の」「札の」「2枚出した」「ダメージは+4。」）
static func words(s: String) -> Array:
	var out: Array = []
	var cur := ""
	var last := ""
	for i in s.length():
		var ch := s[i]
		var u := s.unicode_at(i)
		var k := "kana"      # ひらがな・句読点・記号・閉じかっこ
		if u >= 0x30A1 and u <= 0x30FC:
			k = "kata"
		elif u >= 0x4E00 and u <= 0x9FFF:
			k = "kanji"
		elif u >= 0x30 and u <= 0x39:
			k = "num"
		elif "「（".contains(ch):
			k = "open"
		var cut := k == "open"
		if k == "num":
			cut = last == "kana" and not "+-/".contains(s[maxi(0, i - 1)])
		elif k in ["kanji", "kata"]:
			cut = last == "kana" or (last != k and last in ["kanji", "kata"])
		if cut and cur != "":
			out.append(cur)
			cur = ""
		cur += ch
		last = k
	if cur != "":
		out.append(cur)
	return out


## 説明の板。左上 p・幅 w。板の四角を返す（draw＝false なら測るだけ）。丸い札は呼ぶ側が DETAIL_C・DETAIL_R に置く
static func detail(L, ci: CanvasItem, p: Vector2, w: float, d: Dictionary, draw: bool = true) -> Rect2:
	var id := String(d.id)
	var up: bool = L.U.up
	var lh := 39.0 if up else 33.0
	var fnt = L.f_body
	var fs := 28 if up else 16
	if not up and L.has_method("cur_frame"):      # PC は 24 の字
		var fr0 = L.cur_frame()
		if fr0 != null and fr0.has_method("font24"):
			fnt = fr0.font24(false)
			fs = 24
	var rows: Array = fold(fnt, fs, String(d.text), w - 36.0)
	var fr: Array = [] if String(d.foot) == "" else L.wrap_nice(L.f_body, 16, String(d.foot), w - 36.0)
	var y0 := DETAIL_C.y * 2.0
	var h := y0 + rows.size() * lh + 12.0 + (fr.size() * (28.0 if up else 22.0) + 9.0 if not fr.is_empty() else 0.0)
	var r := Rect2(L.snap(p), L.snap(Vector2(w, h)))
	if not draw:
		return r
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.frame_box(ci, r, 3.0, 2, L.INK)
	var x := r.position.x + DETAIL_C.x + DETAIL_R + (24.0 if w > 400.0 else 18.0)
	L.tl(ci, L.f_body, Vector2(x, r.position.y + 45.0), L.clip_n(String(d.head), 16, r.end.x - x - 6.0), 16, L.BONE_SOFT)
	L.tl_bold(ci, L.f_head, Vector2(x, r.position.y + 81.0), Charm.name_of(id), 32, L.BONE)
	plates_as(L, ci, Vector2(x, r.position.y + 129.0), id, 4.0 if w > 400.0 else 3.0)
	var y := r.position.y + y0 - 3.0 + lh * 0.5
	for s in rows:
		L.tl(ci, fnt, Vector2(r.position.x + 18.0, y), String(s), fs, L.BONE)
		y += lh
	y += 6.0 - lh * 0.5
	for s in fr:
		y += 28.0 if up else 22.0
		L.tl(ci, L.f_body, Vector2(r.position.x + 18.0, y - (14.0 if up else 11.0)), String(s), 16, L.BONE_SOFT)
	return r
