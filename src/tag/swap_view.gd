extends "build_view.gd"
## 二番勝負の山づくりの画面（交換シールド。設計書 design/formats/niban.md v1.1 §5〜§7.1）。ルールは swap.gd。
## build_view.gd を継ぐ：開封（S1）はそのまま使い（レアの「ため」だけ足す）、開け終えたら交換の場面 "swap" に替わる。
## 交換の場面の割りふり（1920×1080）：
##   左の柱（x 36〜456）  ＝1戦目の相方（左どなり）：見せ札・左の箱（相手の出し分／あなたの出し分・合意）
##   真ん中（x 474〜1446）＝あなたの山（20 枠・コスト順・10×2）とコストの図・手元・見せ札・「できた」
##   右の柱（x 1464〜1884）＝2戦目の相方（右どなり）：同じ
## 札は現物の番号で持つ（key＝"u"+uid）。開封の場面は build_view と同じく cid（ひとりの中で同じ札は重ならない）。
## 触れた札は、そのそばに大きい見本と言葉の説明を開く（画面の端からはみ出さない）。
## ほかの人の山の枚数は出さない（「できた」だけ）。見せ札・箱の札の位置は詰めない（ルールの slot）。

const Swap = preload("swap.gd")
const Colors = preload("colors.gd")
const Charm = preload("charm.gd")
const CharmView = preload("charm_view.gd")
const MateView = preload("mate_view.gd")
const HandRow = preload("hand_row.gd")

const COL_W := 420.0
const LX := 36.0
const RX := 1464.0
const CX0 := 474.0
const CW := 972.0
const PITCH := 90.0                 # 小札の間（84＋6）
const DECK_Y := 120.0
const DECK_ROWS := [300.0, 424.0]
const HAND_R := Rect2(474, 507, 972, 288)
const SHOW_R := Rect2(474, 807, 972, 168)
const SHOW_ROW_Y := 906.0
const READY_R := Rect2(810, 990, 300, 60)
# 山の色の決まりがある卓（colors.md §5）：手元を色の段に分ける。使う色が決まるまでは、山の板を低くして手元を広く取る
const PICK_DECK_R := Rect2(474, 120, 972, 183)
const PICK_HAND_R := Rect2(474, 315, 972, 480)
const PICK_DECK_Y := 231.0
const CELL_H := 126.0               # 段の高さ（札 118＋間）
const HEAD_W := 66.0                # 段の頭（紋と枚数）の幅
const POP_W := 280.0                # 触れた札の大きい見本

var pop_bg: Node2D                 # 見本の板（札の下・見本の上の間）
var _pop_side := 1.0
var _flyers: Array = []            # 交換で飛ばしている札 [{a, t}]
var _bubble: Dictionary = {}       # ボットのひとこと {seat, text, t}
var _myth_i := -1                 # 開封：光の筋を出している神話の札（rev の番号。無ければ -1）
var _myth_t := 0.0
var _omen := {}                   # 血盟の開封：レアより上の札の、赤い輪（rev の番号 → {t, t2, full, out}）
var _count_t := -1.0               # 4人そろった：3 秒数える
var _tick_last := -1               # 最後の 60 秒の音
var _trade_flash: Dictionary = {}  # 成立した箱の光 {seat: t}
var _last_trades := 0
var _filled_at := -10000           # おまかせで山を埋めた時刻
var _rest_open := false            # 使わない色の段を開いて見ている
var mate                           # 相方チャームの見せ方（mate_view.gd。その形の卓だけ。ほかは null）
var row = HandRow.new()             # 手元を大きい札で見せる列（hand_row.gd）
var _hover_age := 0.0               # 触れてからの秒（手元の大きい札は、少し待ってから見本を開く）
var _cells: Array = []             # 手元の色の段 [{c, rect, n, used}]（_targets が作る）
var _picked_once := false          # 一度でも使う色を選んだ（はじめの案内を消す）


static func _static_init() -> void:
	if Engine.get_main_loop() != null:
		_swap_lab_reg.call_deferred()
	else:
		_swap_lab_reg()


static func _swap_lab_reg() -> void:
	Lab.reg("swap_rare_tease", "レアの「ため」", 1.3, 0.4, 3.0, 0.1, "二番勝負", "秒")
	Lab.reg("swap_myth_tease", "神話の「ため」（レアの分に足す）", 1.6, 0.0, 4.0, 0.1, "二番勝負", "秒")
	Lab.reg("swap_trade_show", "交換が成立した見せ方", 1.2, 0.4, 2.5, 0.1, "二番勝負", "秒")
	Lab.reg("swap_warn_secs", "時計が赤くなる残り", 60.0, 10.0, 120.0, 5.0, "二番勝負", "秒")
	Lab.reg("swap_bot_wait", "ボットが合意するまでの間", 1.0, 0.0, 3.0, 0.1, "二番勝負", "秒")
	Lab.reg_bool("swap_names", "小さい札に名前を書く", true, "二番勝負")
	Lab.reg_bool("swap_point", "触れている札を両どなりと見せ合う", true, "二番勝負")
	Lab.reg("swap_ping", "押して指した印が残る長さ", 3.0, 1.0, 8.0, 0.5, "二番勝負", "秒")
	Lab.reg("swap_count", "そろってから1戦目までの数え", 3.0, 0.0, 6.0, 0.5, "二番勝負", "秒")
	Lab.reg_bool("pack_charm_wait", "袋から出たチャームは、押すまで待つ", true, "二番勝負")
	MateView.reg()
	HandRow.reg()
	Lab.reg("swap_charm_show", "袋から出たチャームを見せる間（待たないとき・前の開け方）", 1.1, 0.0, 3.0, 0.1, "二番勝負", "秒")


func setup(t, b, seat: int) -> void:
	if pop_bg == null:
		pop_bg = Node2D.new()
		pop_bg.draw.connect(_draw_pop_bg)
		ch_lay = Node2D.new()
		ch_lay.draw.connect(_draw_ch_board)
	row.setup(self)
	_ch_once = b.phase() != "open" and b.charm_ok(maxi(0, seat))      # つなぎ直し：もう選び終えているなら、板は開かない
	super(t, b, seat)
	if pop_bg.get_parent() == null:
		add_child(ch_lay)
		move_child(ch_lay, insp.get_index())
		add_child(pop_bg)
		move_child(pop_bg, insp.get_index())
		if table.ph != null:      # スマホの見本は大きいので、印とボタン（top）より手前に
			pop_bg.z_index = 20
			insp.z_index = 21
	insp.set_w(POP_W)
	_last_trades = int(build.s.trades)
	if build.is_mate():
		mate = MateView.new()
		mate.setup(self)


# ================================================================ 場面
func _scene() -> String:
	if build.phase() == "open" or (my_seat >= 0 and (build.packs_left(vs) > 0 or rev_state != "" or not _open_q.is_empty())):
		return "open"
	return "swap"


func _key(uid: int) -> String:
	return "u%d" % uid


func _uid(key: String) -> int:
	return int(key.substr(1)) if key.begins_with("u") else -1


func _lft() -> int:
	return Swap.left_of(vs)


func _rgt() -> int:
	return Swap.right_of(vs)


func _opp() -> int:
	return vs ^ 2


## 席の呼び名：結果の画面・成績の板と同じ名前（卓の pname）。卓の「相方・敵A」は1戦目の組の呼び名なので、ここでは使わない。
func _who(seat: int) -> String:
	if seat == my_seat:
		return "あなた"
	return String(table.pname(seat)) if table != null and table.has_method("pname") else super(seat)


func _col_x(nb: int) -> float:
	return LX if nb == _lft() else RX


## 開封の画面の下の列：開けてめくり終えた札（持ち札全部。コストの順）。
func _tray_cards() -> Array:
	var skip := {}
	for c in rev:
		skip[String(c)] = true
	for e in _open_q:
		for c2 in e.cards:
			skip[String(c2)] = true
	var out: Array = []
	for c3 in _sorted(build.cids_of(build.uids(vs))):
		if not skip.has(String(c3)):
			out.append(String(c3))
	return out


func _by_cost_u(list: Array) -> Array:
	var a := list.duplicate()
	a.sort_custom(func(x, y):
		var cx := String(build.s.cards[int(x)].cid)
		var cy := String(build.s.cards[int(y)].cid)
		if cx != cy:
			return Build.by_cost(cx, cy)
		return int(x) < int(y))
	return a


# ================================================================ 山の色（手元の段）
func _colored() -> bool:
	return build != null and build.color_cap(vs) > 0


## 使う色を選んでいる間（山の板を低く、手元を広く）。色が決まるか、山が 20 枚になったら、いつもの割りふり。
func _picking() -> bool:
	return _colored() and not build.color_full(vs) and build.count(vs) < build.deck_size()


func _deck_rect() -> Rect2:
	if row.on():
		return row.DECK
	return PICK_DECK_R if _picking() else Rect2(CX0, DECK_Y, CW, 375.0)


func _hand_rect() -> Rect2:
	if row.on():
		return row.R
	return PICK_HAND_R if _picking() else HAND_R


## 手元の段の並び：選んでいる間は 五色＋無色 の全部（使う色が先）。決まったら 使う色 → 無色。使わない色はたたむ（開いている間は、使わない色だけ）。
func _groups() -> Array:
	var mine: Array = build.cols(vs)
	var rest: Array = Colors.ORDER.filter(func(c): return not mine.has(c))
	if _picking():
		return mine + rest + [""]
	return rest if _rest_open else mine + [""]


## 使わない色の、手元の札の枚数 {色: 枚数}。
func _rest_counts() -> Dictionary:
	var out := {}
	if not _colored() or _picking():
		return out
	for u in build.uids(vs, "hand"):
		var c := Cards.color(String(build.s.cards[int(u)].cid))
		if c != "" and not build.cols(vs).has(c):
			out[c] = int(out.get(c, 0)) + 1
	return out


func _rest_btn() -> Rect2:
	var n := maxi(1, _rest_counts().size())
	var w := 126.0 + n * 63.0
	return Rect2(HAND_R.end.x - 12.0 - w, HAND_R.position.y + 6.0, w, 33.0)


## 段の割りつけ：選んでいる間は 2 列 × 3 段。決まったあとは、上に使う色（2 つなら半分ずつ）、下に無色（幅いっぱい）。
func _layout_cells() -> void:
	_cells = []
	var gs := _groups()
	var by := {}
	for u in _by_cost_u(build.uids(vs, "hand")):
		by.get_or_add(Cards.color(String(build.s.cards[int(u)].cid)), []).append(int(u))
	var hr := _hand_rect()
	var rows: Array = []
	if _picking() or _rest_open or gs.size() > 3:
		for i in range(0, gs.size(), 2):
			rows.append(gs.slice(i, i + 2))
	else:
		rows = [gs.slice(0, gs.size() - 1), gs.slice(gs.size() - 1)]
	if not _picking() and rows.size() > 2:      # 3 色以上使う人：2 段に収める
		var half := int(ceil(gs.size() / 2.0))
		rows = [gs.slice(0, half), gs.slice(half)]
	var ch := 144.0 if _picking() else CELL_H - 3.0
	var y0 := hr.position.y + 42.0
	for ri in rows.size():
		var row: Array = rows[ri]
		var w := floorf((hr.size.x - 24.0 - (row.size() - 1) * 12.0) / float(row.size()) / 3.0) * 3.0
		for ci in row.size():
			var c := String(row[ci])
			_cells.append({"c": c, "rect": Rect2(hr.position.x + 12.0 + ci * (w + 12.0), y0 + ri * ch, w, 118.0),
				"list": by.get(c, []), "used": c == "" or build.cols(vs).has(c)})


func _head_rect(cell: Dictionary) -> Rect2:
	var r: Rect2 = cell.rect
	return Rect2(r.position.x, r.position.y + 6.0, HEAD_W - 12.0, 106.0)


## 山の見出しの「山の色」の字が始まる所。
func _cap_x() -> float:
	var n: int = build.count(vs)
	var d: int = build.deck_size()
	var x: float = _deck_rect().position.x + 54.0 + look.tw16("あなたの山") + look.U.tsize(look.f_head, "%d / %d" % [n, d], 32).x + 24.0
	if n != d and not _picking():
		x += look.tw16("あと %d 枚" % absi(n - d)) + 24.0
	return x


## 山の見出しの「山の色」の i 番目の四角。使う色が入っている四角は、押すとその色を外す（段の頭と同じ働き）。
func _cap_rect(i: int) -> Rect2:
	return Rect2(_cap_x() + look.tw16("山の色") + 12.0 + i * 48.0, 132.0, 36.0, 36.0)


## 色の四角（山の見出し・段の頭）を押せるか。
func _color_on() -> bool:
	return my_seat >= 0 and not _done and not bool(build.s.timeup) and _can_act()


func _cap_at(q: Vector2) -> String:
	if _colored() and _scene() == "swap":
		var mine: Array = build.cols(vs)
		for i in mine.size():
			if _cap_rect(i).grow(6.0).has_point(q):
				return String(mine[i])
	return ""


func _head_at(q: Vector2) -> String:
	if _colored() and _scene() == "swap":
		for e in _cells:
			if String(e.c) != "" and _head_rect(e).has_point(q):
				return String(e.c)
	return ""


func _press_head(c: String) -> void:
	var on: bool = not build.cols(vs).has(c)
	if on and build.color_full(vs):
		table.sfx.play("deny", -6.0)
		table._toast("使う色は%dつまで。先に、上の「山の色」を押して外す" % build.color_cap(vs))
		return
	table.sfx.play("pick")
	act.emit({"k": "color", "seat": my_seat, "c": c, "on": on})


# ================================================================ 置き場
func _deck_pos(i: int) -> Vector2:
	if _picking():
		return look.snap(Vector2(CX0 + 12.0 + SMALL_W * 0.5 + i * 45.0, PICK_DECK_Y))
	return look.snap(Vector2(CX0 + (CW - 9.0 * PITCH) * 0.5 + (i % 10) * PITCH, DECK_ROWS[mini(1, i / 10)]))


func _show_pos(slot: int, n_max: int) -> Vector2:
	var pitch := PITCH
	if n_max > 10:
		pitch = floorf((CW - 24.0 - SMALL_W) / float(n_max - 1) / 3.0) * 3.0
	var x0 := CX0 + 12.0 + SMALL_W * 0.5 + (0.0 if n_max > 10 else (CW - 24.0 - (10 - 1) * PITCH - SMALL_W) * 0.5)
	return look.snap(Vector2(x0 + slot * pitch, SHOW_ROW_Y))


## 柱の見せ札：いつも2段。8枚までは4列、それより多いときは横に重ねる（前は下へ伸びて、9枚目から箱にはみ出していた。12-26 の試遊）。
func _col_show_pos(nb: int, slot: int, n_max: int) -> Vector2:
	var per := maxi(4, int(ceil(float(n_max) / 2.0)))
	var px := PITCH if per <= 4 else floorf((COL_W - 60.0 - SMALL_W) / float(per - 1) / 3.0) * 3.0
	return look.snap(Vector2(_col_x(nb) + 12.0 + 18.0 + SMALL_W * 0.5 + (slot % per) * px, 300.0 + (slot / per) * 124.0))


## 柱の見せ札が重なっているとき、右どなりに隠れる幅。
func _col_show_cover(slot: int, n_max: int) -> float:
	var per := maxi(4, int(ceil(float(n_max) / 2.0)))
	return 0.0 if per <= 4 or slot % per == per - 1 or slot == n_max - 1 else SMALL_W - floorf((COL_W - 60.0 - SMALL_W) / float(per - 1) / 3.0) * 3.0


## 柱の箱の段（theirs＝相手の出し分の段）。位置は slot（詰めない）。
func _box_pos(nb: int, slot: int, n_max: int, theirs: bool) -> Vector2:
	var pitch := PITCH
	if n_max > 4:
		pitch = floorf((COL_W - 60.0 - SMALL_W) / float(n_max - 1) / 3.0) * 3.0
	return look.snap(Vector2(_col_x(nb) + 30.0 + SMALL_W * 0.5 + slot * pitch, 633.0 if theirs else 792.0))


func _max_slot(list: Array) -> int:
	var m := 0
	for u in list:
		m = maxi(m, build.slot_of(int(u)) + 1)
	return m


func _targets() -> Dictionary:
	if _scene() == "open":
		return super()
	var T := {}
	# あなたの山（コスト順）
	var dk := _by_cost_u(build.uids(vs, "deck"))
	for i in dk.size():
		var u := int(dk[i])
		T[_key(u)] = _t(u, _deck_pos(i))
		if _picking() and i < dk.size() - 1:
			T[_key(u)]["cover"] = SMALL_W - 45.0
	# 手元（コスト順。並べ方は build_view の _grid）
	if _colored():
		_layout_cells()
		for e in _cells:
			_cell_targets(T, e)
	if row.on():
		row.targets(T)
	var hd := _by_cost_u(build.uids(vs, "hand")) if not _colored() and not row.on() else []
	var g := _grid(Rect2(HAND_R.position + Vector2(36, 39), HAND_R.size - Vector2(72, 45)), hd.size(), SMALL_W, "hand") if not row.on() else []
	for i in hd.size():
		var u2 := int(hd[i])
		T[_key(u2)] = _t(u2, g[i].pos)
		T[_key(u2)]["cover"] = g[i].cover
		T[_key(u2)]["vis"] = g[i].vis
	# あなたの見せ札（位置は slot）
	var sh: Array = build.uids(vs, "show")
	var ms := _max_slot(sh)
	for u3 in sh:
		T[_key(int(u3))] = _t(int(u3), _show_pos(build.slot_of(int(u3)), ms))
	# 両どなり：見せ札と箱
	for nb in [_lft(), _rgt()]:
		var ns: Array = build.uids(nb, "show")
		var nm := _max_slot(ns)
		for u4 in ns:
			T[_key(int(u4))] = _t(int(u4), _col_show_pos(nb, build.slot_of(int(u4)), nm))
			T[_key(int(u4))]["cover"] = _col_show_cover(build.slot_of(int(u4)), nm)
		var bx: Array = build.box(vs, nb)
		var bm := maxi(_max_slot(bx[0]), _max_slot(bx[1]))
		for u5 in bx[1]:
			T[_key(int(u5))] = _t(int(u5), _box_pos(nb, build.slot_of(int(u5)), bm, true))
		for u6 in bx[0]:
			T[_key(int(u6))] = _t(int(u6), _box_pos(nb, build.slot_of(int(u6)), bm, false))
	return T


## 1つの段の札：頭の右から 1 列。入りきらなければ重ねる（コスト・紋・言葉・攻撃力が見える幅は残す）。
func _cell_targets(T: Dictionary, e: Dictionary) -> void:
	var r: Rect2 = e.rect
	var n: int = e.list.size()
	var px := PITCH
	if n > 1:
		px = minf(PITCH, floorf((r.size.x - HEAD_W - SMALL_W) / float(n - 1) / 3.0) * 3.0)
	for i in n:
		var k := _key(int(e.list[i]))
		T[k] = _t(int(e.list[i]), look.snap(Vector2(r.position.x + HEAD_W + SMALL_W * 0.5 + i * px, r.position.y + 59.0)))
		T[k]["cover"] = maxf(0.0, SMALL_W - px) if i < n - 1 else 0.0
		T[k]["dim"] = 0.0 if bool(e.used) or _picking() else 0.45


func _t(uid: int, pos: Vector2) -> Dictionary:
	return {"cid": String(build.s.cards[uid].cid), "own": int(build.s.cards[uid].own), "mini": true, "w": SMALL_W, "pos": pos, "named": bool(Lab.val("swap_names", true))}


func _apply_look(key: String, a, t: Dictionary) -> void:
	var nm := bool(t.get("named", false))
	var md := bool(t.get("mid", false))
	if a.named != nm or a.mid != md:
		a.named = nm
		a.mid = md
		a.redraw()
	var w0: float = a.w
	super(key, a, t)
	if not is_equal_approx(w0, a.w) and not table.instant:
		a.scale *= w0 / a.w      # 札の大きさが違う置き場へ移っても、見た目の大きさは途切れずに変わる


## 引っぱった札を落とせる先：[{to, with, rect}]。
func _drops() -> Array:
	var out := [] if _ch_board else [{"to": "deck", "with": -1, "rect": _deck_rect()}]      # 選ぶ板を開いている間は、山は板の下
	out += [{"to": "hand", "with": -1, "rect": _hand_rect()},
		{"to": "show", "with": -1, "rect": SHOW_R}]
	for nb in [_lft(), _rgt()]:
		out.append({"to": "box", "with": nb, "rect": Rect2(_col_x(nb), 504.0, COL_W, 540.0)})
	return out


func _drop_at(q: Vector2) -> Dictionary:
	for d in _drops():
		if (d.rect as Rect2).has_point(q):
			return d
	return {}


func _zone_at(_q: Vector2) -> int:
	return -1


func _scroll_zone_at(q: Vector2) -> String:
	if _scene() == "swap" and not _colored() and _hand_rect().has_point(q):
		return "hand"
	return ""


func _leg_at(_q: Vector2) -> String:
	return ""


# ================================================================ 卓との約束
func on_action(a: Dictionary, ok: bool, events: Array) -> void:
	if build == null or _done:
		return
	if int(a.get("seat", -2)) == my_seat:
		match String(a.get("k", "")):
			"open":
				_wait = ""
			"move":
				_pending.erase(_key(int(a.get("uid", -1))))
	var dur := 0.26
	var arcs: Array = []
	var cascade := false
	var phase_in := false
	for e in events:
		match String(e.t):
			"open":
				if int(e.seat) == vs and my_seat >= 0 and not table.instant:
					_open_q.append(e)
					if e.has("charm"):
						_ch_wait[String(e.charm)] = true      # 袋から出て、棚に収まるまで並べない
					if rev_state == "":
						_reveal(_open_q.pop_front())
				_redraw_t = maxf(_redraw_t, 0.2)
			"phase":
				if String(a.get("k", "")) == "clock" or not stage.on():
					if rev_state != "" or not _open_q.is_empty():
						_rev_quick = true      # 開封の時間が来た：残りは早送りで見せる
						stage.hurry()
				elif rev_state == "recap" and stage.recap_ok:
					_recap_leave.call_deferred()      # 先に見終えて待っていた
				table.sfx.play("bell", -4.0)
				dur = 0.45
				phase_in = true
			"move":
				var k := _key(int(e.uid))
				if int(e.seat) == my_seat and String(e.to) == "hand":
					row.show(int(e.uid))
				if int(e.seat) != my_seat:
					arcs.append(k)
					if Swap.is_neighbor(int(e.seat), vs) and String(e.to) in ["show", "box"]:
						_marks[k] = {"t": 1.1, "seat": int(e.seat)}
						if not bool(_humans()[int(e.seat)]):
							_point_at(int(e.seat), k, false, 2.0)      # ボットは、並べた札を少しの間だけ指す
						table.sfx.play("slide", -8.0)
			"trade":
				_on_trade(e)
				dur = 0.4
			"agree":
				if bool(e.on) and int(e.seat) != my_seat and (int(e.a) == vs or int(e.b) == vs):
					table.sfx.play("stamp", -6.0)
			"color":
				if int(e.seat) == vs:
					_picked_once = true
					_rest_open = false
					dur = 0.34
			"want":
				if int(e.own) == vs and bool(e.on):
					table.sfx.play("pick", -4.0)
			"auto":
				_pending.clear()
				if int(e.seat) == vs:
					cascade = true
					table.sfx.play("deal")
					dur = 0.4
					_ch_board = false      # おまかせは、チャームも選ぶ
					_ch_once = true
			"ready":
				if bool(e.on) and int(e.seat) != my_seat:
					table.sfx.play("stamp", -4.0)
				elif bool(e.on):
					_ch_board = false
			"charm":
				_on_charm(e)
			"say":
				if int(e.to) == vs:
					_bubble = {"seat": int(e.seat), "text": String(e.text), "t": 2.6}
					table.sfx.play("deny", -8.0)
			"cut":
				table.sfx.play("bell")
				table._toast("交換はここまで。あとは山を直すだけ")
				dur = 0.4
			"timeup":
				table.sfx.play("bell")
	_sync(dur, arcs, cascade)
	if phase_in:
		_hand_over_tray()


## 交換が成立した：出した札は相手の柱へ飛んで消え、もらった札は相手の柱から手元へ飛んでくる（交差して飛ぶ。長さは LAB）。
func _on_trade(e: Dictionary) -> void:
	var a := int(e.a)
	var b := int(e.b)
	if a != vs and b != vs:
		return
	var nb := b if a == vs else a
	var gave: Array = e.ga if a == vs else e.gb
	var got: Array = e.gb if a == vs else e.ga
	var T := clampf(float(Lab.val("swap_trade_show", 1.2)), 0.2, 3.0)
	var col_c := Vector2(_col_x(nb) + COL_W * 0.5, 150.0)
	table.sfx.play("deal")
	table.sfx.play("stamp", -4.0)
	_trade_flash[nb] = T
	if table.instant:
		return
	for i in gave.size():
		var k := _key(int(gave[i]))
		var ac = actors.get(k)
		if ac == null or not is_instance_valid(ac):
			continue
		actors.erase(k)
		if _hover_key == k:
			_hover_key = ""
		ac.set_meta("key", "")
		ac.set_lift(1.0)
		lay_cards.move_child(ac, -1)
		var tw: Tween = ac.create_tween()
		tw.tween_interval(table.D(i * 0.08))
		tw.tween_callback(func() -> void:
			if is_instance_valid(ac):
				_arc(ac, col_c, 0.5, T * 0.5, 90.0, func() -> void:
					if is_instance_valid(ac):
						ac.vanish(0.18)))
	for i in got.size():
		var k2 := _key(int(got[i]))
		row.show(int(got[i]))
		_from[k2] = {"pos": col_c, "sc": 0.5 * SMALL_W / _w_of(int(got[i])), "delay": T * 0.25 + i * 0.08, "dur": T * 0.5}
		var old = actors.get(k2)
		if old != null and is_instance_valid(old):
			actors.erase(k2)
			old.queue_free()


func send_failed(a: Dictionary) -> void:
	if build == null or _done or int(a.get("seat", -2)) != my_seat:
		return
	match String(a.get("k", "")):
		"open":
			_wait = ""
		"move":
			_pending.erase(_key(int(a.get("uid", -1))))
	_sync(0.15)


func finish() -> void:
	_bubble = {}
	_points = {}
	_flyers = []
	_ch_board = false
	_ch_show = {}
	_ch_fly = []
	_ch_wait = {}
	_ch_hover = {}
	super()


# ================================================================ 動かす
func mouse_down(p: Vector2) -> void:
	if build == null or _done:
		return
	if _scene() == "open":
		_mouse = p - position
		if _can_act() and not _help and not _help_hit():
			if _lot_on() and _btn_at(_mouse) < 0:
				mate.down(_mouse)
				return
			if not _ch_show.is_empty():
				if stage.on():
					stage.charm_next()
				else:
					_charm_skip()
				return
			var ce := _ch_at(_mouse)
			if not ce.is_empty():
				_press_charm(ce)
				return
		super(p)
		return
	_mouse = p - position
	if _help:
		_help = false
		_redraw()
		if HELP_BTN.has_point(_mouse):
			return
	elif HELP_BTN.has_point(_mouse):
		_help = true
		table.sfx.play("pick", -6.0)
		_redraw()
		return
	if not _can_act():
		return
	var bi := _btn_at(_mouse)
	if bi >= 0:
		var b: Dictionary = _btns()[bi]
		if bool(b.on):
			table.sfx.play("pick")
			(b.call as Callable).call()
		else:
			table.sfx.play("deny", -6.0)
			if String(b.get("why", "")) != "":
				table._toast(String(b.why))
		return
	var cp := _ch_at(_mouse)
	if not cp.is_empty():
		_press_charm(cp)
		return
	if not _ch_board and row.press(_mouse):
		return
	if _ch_board:
		if CH_BOARD.has_point(_mouse):
			return
		if build.charm_ok(my_seat):
			_close_board()      # 選び終えていれば、板の外を押すと閉じる（押した先の働きは、そのまま通す）
	var hc := _cap_at(_mouse)
	if hc == "":
		hc = _head_at(_mouse)
	if hc != "" and my_seat >= 0:
		_press_head(hc)
		return
	var k := _card_at(_mouse)
	var u := _uid(k)
	if u < 0 or _pending.has(k):
		return
	var c: Dictionary = build.card(u)
	_ping(k)
	if int(c.own) == my_seat:
		_press = {"key": k, "pos": _mouse}
		var a = actors[k]
		a.go(a.position, 0.0, 0.94, 0.06)
	elif String(c.at) == "show" and Swap.is_neighbor(int(c.own), my_seat):
		# 両どなりの見せ札：押すと「欲しい」（もう一度で消える）
		var on: bool = not build.wants(u).has(my_seat)
		if not build.is_cut() and build.phase() == "trade":
			table.sfx.play("pick", -2.0)
			act.emit({"k": "want", "seat": my_seat, "uid": u, "on": on})
		else:
			table.sfx.play("deny", -6.0)


func mouse_move(p: Vector2) -> void:
	var was := _mouse
	if row.scrub:
		_mouse = p - position
		row.scrub_to(_mouse)
		return
	super(p)
	if _lot_on():
		mate.gacha.move(_mouse, was)      # 取っ手を回す・出てきたチャームを回して眺める


func mouse_up(p: Vector2) -> void:
	if build == null or _done:
		return
	if _scene() == "open":
		if _lot_on():
			mate.gacha.up()
		super(p)
		return
	_mouse = p - position
	_tap_key = ""
	if row.scrub:
		row.scrub = false
		return
	if _drag_key != "":
		var k := _drag_key
		_drag_key = ""
		_press = {}
		var u := _uid(k)
		var d := _drop_at(_mouse)
		var c: Dictionary = build.card(u)
		var same: bool = not d.is_empty() and String(c.get("at", "")) == String(d.to) and (String(d.to) != "box" or int(c.get("to", -1)) == int(d.with))
		if not d.is_empty() and not same and build.can_put(my_seat, u, String(d.to), int(d.with)):
			_send_u(k, String(d.to), int(d.with))
		else:
			table.sfx.play("deny", -8.0)
			if not d.is_empty() and not same:
				var why := _put_why(u, String(d.to), int(d.with))
				if why != "":
					table._toast(why)
			var b = actors.get(k)
			if b != null:
				b.set_lift(0.0)
		_sync(0.2)
		return
	if not _press.is_empty():
		var k2 := String(_press.key)
		_press = {}
		var u2 := _uid(k2)
		var c2: Dictionary = build.card(u2)
		var to := "hand" if String(c2.at) != "hand" else "deck"
		if _ch_board and to == "deck":
			table.sfx.play("deny", -6.0)
			table._toast("先に、" + _ch_missing())
		elif build.can_put(my_seat, u2, to):
			_send_u(k2, to, -1)
		else:
			table.sfx.play("deny", -6.0)
			var why2 := _put_why(u2, to, -1)
			if why2 != "":
				table._toast(why2)
		_sync(0.12)


## 置けない理由（短い一言）。
func _put_why(uid: int, to: String, with: int) -> String:
	var c: Dictionary = build.card(uid)
	if to == "deck":
		return build.deck_why(my_seat, uid)
	if to in ["show", "box"]:
		if bool(c.get("got", false)):
			return "もらった札は、もう人に渡せない（山と手元だけ）"
		if build.is_cut():
			return "交換はここまで。あとは山を直すだけ"
		if build.is_retune():
			return "組み直しの間は、交換できない"
	if to == "box":
		if build.is_ready(with):
			return "%sは もう「できた」" % look.clip_chars(_who(with), 6)
		if build.recv_left(with, my_seat) == 0:
			return "%sは もう受け取れない" % look.clip_chars(_who(with), 6)
		var room: int = build.recv_left(with, my_seat)
		if room >= 0 and build.uids(my_seat, "box", with).size() >= room:
			return "%sが受け取れるのは あと %d 枚" % [look.clip_chars(_who(with), 6), room]
	return ""


func _send_u(key: String, to: String, with: int) -> void:
	_pending[key] = Time.get_ticks_msec()
	table.sfx.play("pick")
	var a := {"k": "move", "seat": my_seat, "uid": _uid(key), "to": to}
	if to == "box":
		a["with"] = with
	act.emit(a)


func _do_agree(nb: int, on: bool) -> void:
	act.emit({"k": "agree", "seat": my_seat, "with": nb, "on": on, "v": build.box_ver(my_seat, nb)})


## 使わない色の段を開く／たたむ。
func _toggle_rest() -> void:
	_rest_open = not _rest_open
	_sync(0.2)


func _do_auto() -> void:
	act.emit({"k": "auto", "seat": my_seat})


## いまの使う色のままで、山は何枚まで組めるか（箱に出している札は除く）。まだ使う色を選び終えていなければ -1。
func _reach() -> int:
	var cap: int = build.color_cap(my_seat)
	if cap > 0 and build.cols(my_seat).size() < cap:
		return -1
	return build.deck(my_seat).size() + _fill_uids(build.cols(my_seat)).size()


## 山の空きに足す札（点の高い順。手元 → 見せ札）。st＝使う色。山の札は動かさない。
func _fill_uids(st: Array) -> Array:
	var cids: Array = build.deck(my_seat)
	var out: Array = []
	for u in build._by_pct_u(build.uids(my_seat, "hand"), my_seat) + build._by_pct_u(build.uids(my_seat, "show"), my_seat):
		var cid := String(build.card(int(u)).cid)
		var c := Cards.color(cid)
		if (build.color_cap(my_seat) <= 0 or c == "" or st.has(c)) and build.can_add(cids, cid):
			cids.append(cid)
			out.append(int(u))
	return out


func _fill_label() -> String:
	var most := _reach()
	if build.count(my_seat) == 0 and (most < 0 or most >= build.deck_size()):
		return "おまかせで組む"
	if most < 0 or most >= build.deck_size():
		return "残りはおまかせ"
	var rest: Array = build.uids(my_seat, "deck") + build.uids(my_seat, "hand") + build.uids(my_seat, "show")
	if not build._formable(build.cids_of(rest), build.color_cap(my_seat)):
		return "箱から戻して組む"      # 交換の箱に出しすぎて、残りでは 20 枚に届かない（swap.gd の _auto_deck が箱の札を戻す）
	return "色ごと組み直す"


## おまかせの直後の連打（Space など）で、山を見ないまま「できた」にしない。
func _do_ready(on: bool) -> void:
	if on and Time.get_ticks_msec() - _filled_at < 900:
		return
	super(on)


## 「残りはおまかせ」：置いた札は残して、足りないぶんだけ足す。いまの色では 20 枚に届かないときは、色ごと組み直す。
## 使う行動は今までの move と auto だけ（オンラインの約束は変わらない）。
func _do_fill() -> void:
	_filled_at = Time.get_ticks_msec()
	var st: Array = build.cols(my_seat)
	if _reach() < 0 and build.count(my_seat) > 0:
		# 使う色がまだ足りない：いまの色を入れた組で、いちばん点の高い色を選ぶ
		var bc: Dictionary = build._best_colored(build.cids_of(build.uids(my_seat, "deck") + build.uids(my_seat, "hand") + build.uids(my_seat, "show")), build.color_cap(my_seat), st, my_seat)
		st = bc.get("cols", [])
	if build.deck(my_seat).size() + _fill_uids(st).size() < build.deck_size() or build.count(my_seat) == 0:
		_do_auto()
		return
	for u in _fill_uids(st):
		_send_u(_key(int(u)), "deck", -1)


# ================================================================ ボタン
func _btns() -> Array:
	if build == null or _done or not _can_act():
		return []
	if _scene() == "open":
		return super() if not _lot_on() else mate.btns()
	var out: Array = []
	if _ch_board:
		var miss := _ch_missing()
		out.append({"rect": CH_GO, "label": "この2つでいく", "go": true, "on": miss == "", "why": miss, "call": _close_board})
	var trading: bool = build.phase() == "trade" and not build.is_cut()
	if trading:
		for nb in [_lft(), _rgt()]:
			var r := Rect2(_col_x(nb) + 30.0, 864.0, COL_W - 60.0, 54.0)
			if build.box_empty(my_seat, nb):
				continue
			if build.agreed(my_seat, nb):
				out.append({"rect": r, "label": "合意を取り消す", "go": false, "on": true, "call": _do_agree.bind(nb, false)})
			else:
				var why: String = build.agree_why(my_seat, nb)
				out.append({"rect": r, "label": "合意する", "go": true, "on": why == "", "why": why, "call": _do_agree.bind(nb, true)})
	if build.is_ready(my_seat):
		out.append({"rect": READY_R, "label": "やり直す", "go": false, "on": true, "call": _do_ready.bind(false)})
	elif build.count(my_seat) < build.deck_size():
		# 山が足りない間も行き止まりにしない（2色の組の3〜5割は 20 枚に届かない）
		out.append({"rect": READY_R, "label": _fill_label(), "go": not _ch_board, "on": true, "call": _do_fill})
	else:
		var why3: String = build.deck_check(build.deck(my_seat), build.color_cap(my_seat))
		out.append({"rect": READY_R, "label": "できた", "go": not _ch_board, "on": build.can_ready(my_seat),
			"why": why3 if why3 != "" else _ch_missing(), "call": _do_ready.bind(true)})
	var rc := _rest_counts()
	if not rc.is_empty() or _rest_open:
		out.append({"rect": _rest_btn(), "label": "", "go": false, "on": true, "rest": rc, "call": _toggle_rest})
	if not _colored() and not _ch_board:
		out += row.btns()
	if build.count(my_seat) > 0:      # 0 枚のときは、まんなかのボタンが同じ働き
		out.append({"rect": Rect2(CX0 + 12.0, 993.0, 222.0, 54.0), "label": "おまかせで山を組む", "go": false, "on": true, "call": _do_auto})
	return out


# ================================================================ 触れた札の見本（札のそばに開く）
func _inspect_cid() -> Array:
	if _done or (_scene() == "open" and table.ph == null):
		return ["", null]
	var a = actors.get(_hover_key)
	if a != null and not a.face_down and _drag_key == "":
		if a.mid and table.ph == null and not _done and _hover_age < float(Lab.val("swap_hand_zoom", 0.45)):
			return ["", null]      # 手元の大きい札は、そのままで読める。もっと大きい見本は、少し待ってから
		return [String(a.cid), a]
	return ["", null]


## 触れた札が替わったら、見本までの間を数え直す。
func _set_hover(k: String) -> void:
	if k != _hover_key:
		_hover_age = 0.0
	super(k)


## 引っぱっている札の大きさ（手元の大きい札は、行き先が見えるように縮める）。
func _drag_sc(a) -> float:
	return lerpf(a.scale.x, 0.62, 0.4) if a.mid else super(a)


## 色は見本の頭の行に「色：赤（火）」と出すので、言葉の列には並べない。
func _gloss_of(cid: String) -> Array:
	var ct := Cards.color_text(cid)
	return super(cid).filter(func(e): return ct == "" or String(e[0]) != ct)


## 見本を、スマホでは大きく写す：[写す四角, 倍率]。触れた札の反対側に出す（指と札を隠さない）。
func _pop_fit(a) -> Array:
	var r := _pop_rect(a)
	if table.ph == null:
		return [r, 1.0]
	var k := minf(2.0, 1032.0 / r.size.y)
	var x0: float = table.ph.x0() - position.x
	var x1: float = table.ph.x1() - position.x
	var sz := r.size * k
	return [Rect2(Vector2(x1 - sz.x if a.position.x < (x0 + x1) * 0.5 else x0, roundf((1080.0 - sz.y) * 0.5)), sz), k]


func _pop_rect(a) -> Rect2:
	var up := U.up
	var gl := _gloss_of(String(a.cid))
	var gh := 0.0
	for e in gl:
		U.up = false      # スマホでは、板ごと拡大する（字の底上げはしない）
		gh += (3.0 if String(e[0]) == "" else 33.0) + look.U.wrap_text(look.f_body, 16, String(e[1]), 270.0).size() * 22.0 + 9.0
	U.up = up
	var ch := roundf(POP_W * 1.4)
	var w := POP_W + 24.0 + (294.0 if not gl.is_empty() else 0.0)
	var h := maxf(ch, gh) + 24.0 + 36.0
	if a.mid:
		return row.pop_rect(a, w, h)
	var right: bool = a.position.x + 42.0 + 18.0 + w <= 1902.0 - position.x * 0.0
	if a.position.x > 960.0 and a.position.x - 42.0 - 18.0 - w >= 18.0:
		right = false
	var x: float = a.position.x + 60.0 if right else a.position.x - 60.0 - w
	x = clampf(x, 18.0, 1902.0 - w)
	var y := clampf(a.position.y - h * 0.5, 18.0, (1062.0 if table.ph != null else 984.0) - h)      # 下のボタン（できた）に文を隠されない所まで
	return Rect2(look.snap(Vector2(x, y)), look.snap(Vector2(w, h)))


func _update_inspect() -> void:
	if insp == null:
		return
	var ic := _inspect_cid()
	var cid := String(ic[0])
	if cid == "":
		insp.visible = false
		insp.set_art_sides(false)
		if pop_bg != null:
			pop_bg.queue_redraw()
		return
	var src = ic[1]
	var fit := _pop_fit(src)
	var k: float = fit[1]
	var c: Vector2 = (fit[0] as Rect2).position + Vector2(12.0 + POP_W * 0.5, 48.0 + roundf(POP_W * 1.4) * 0.5) * k
	if table.ph != null:
		insp.scale = Vector2(k, k)
		insp.set_meta("os", table.ph.os_base * k)
	if String(insp.cid) != cid or not insp.visible:
		insp.cid = cid
		insp.card = Cards.get_card(cid)
		insp.pub = {}
		insp.face_down = false
		insp.visible = true
		insp.set_art_play(table.art_live)
		insp.redraw()
		insp.set_art_sides(true)
		if src != null and is_instance_valid(src):
			insp.art.sync_to(src.art)
		insp.set_hl("target" if _foil(cid) else "")
	insp.position = c
	if pop_bg != null:
		pop_bg.queue_redraw()


func _draw_pop_bg() -> void:
	if insp == null or not insp.visible or _done:
		return
	var a = actors.get(_hover_key)
	if a == null:
		return
	if table.ph == null:
		_paint_pop_bg(a, _pop_rect(a))
		return
	var fit := _pop_fit(a)
	table.ph.zoomed(pop_bg, (fit[0] as Rect2).position, fit[1], _paint_pop_bg.bind(a, Rect2(Vector2.ZERO, _pop_rect(a).size)))


func _paint_pop_bg(a, r: Rect2) -> void:
	var L = look
	var ci: CanvasItem = pop_bg
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.frame_box(ci, r, 3.0, 2, L.INK)
	var cid := String(a.cid)
	var u := _uid(_hover_key)
	var head := ""
	if Cards.has_rarity():
		head = "%s %s" % [Cards.rarity_mark(cid), Cards.rarity_name(cid)]
	if Cards.color_text(cid) != "":
		head += ("　" if head != "" else "") + Cards.color_text(cid)
	var c: Dictionary = build.card(u)
	if bool(c.get("got", false)):
		head += ("　" if head != "" else "") + "もらった札"
	if table.online and _touch_scene():      # いま指していることが、だれに見えているか
		var to := _touch_to(_hover_key)
		if not to.is_empty():
			head += ("　" if head != "" else "") + ("両どなりに見えている" if to.size() > 1 else "%sに見えている" % L.clip_chars(_who(int(to[0])), 6))
	if head != "":
		L.tl(ci, L.f_body, Vector2(r.position.x + 15.0, r.position.y + 24.0), head, 16, L.BONE_SOFT)
	var gl := _gloss_of(cid)
	if not gl.is_empty():
		_draw_gloss(ci, gl, r.position.x + POP_W + 30.0, r.position.y + 48.0, 270.0, r.end.y - 12.0)


# ================================================================ 開封（レアの「ため」を足す）
## 1パックぶんの出来事を再生する（build_view と同じ流れ。レアは箔つきと同じく持ち上げて一拍、長さは LAB「レアの『ため』」）。
func _reveal(e: Dictionary) -> void:
	if stage.on():
		stage.reveal(e)
		return
	rev = (e.cards as Array).duplicate()
	rev_taba = ""
	rev_up = []
	rev_glow = []
	for cid in rev:
		rev_up.append(false)
		rev_glow.append(false)
		_warm.append(String(table.ink_of(String(cid))))
	InkSheets.warm(_warm)      # 裏で読む（デスクトップ）。袋を破る間に終わる
	rev_state = "tear"
	_rev_at = Time.get_ticks_msec()
	_tear = 0.0
	_set_hover("")
	var quick := _rev_quick
	if _rev_tw != null and _rev_tw.is_valid():
		_rev_tw.kill()
	var ch := String(e.get("charm", ""))
	_ch_show = {}
	var tw := create_tween()
	_rev_tw = tw
	if quick:
		if ch != "":
			tw.tween_callback(_charm_land.bind(ch))
		tw.tween_callback(_deal_rev)
		tw.tween_interval(_od(0.2))
	else:
		table.sfx.play("stamp", -2.0)
		tw.tween_method(_set_tear, 0.0, 1.0, _od(0.36))
		if ch != "":      # チャームが先に出て、名前と力を見せてから、下の棚へ飛ぶ
			tw.tween_callback(_charm_out.bind(ch))
			tw.tween_interval(_od(clampf(float(Lab.val("swap_charm_show", 1.1)), 0.0, 3.0)))
			tw.tween_callback(_charm_go)
		tw.tween_callback(_deal_rev)
		tw.tween_interval(_od(0.6))
	_rev_rest(tw, quick)
	_redraw()


## 裏向きの5枚を、順に表にする（_reveal の後半）。
func _rev_rest(tw: Tween, quick: bool) -> void:
	var n := rev.size()
	var rare_t := clampf(float(Lab.val("swap_rare_tease", 1.3)), 0.2, 4.0)
	var myth_t := clampf(float(Lab.val("swap_myth_tease", 1.6)), 0.0, 4.0)
	_myth_i = -1
	_omen.clear()
	for i in n:
		var cid0 := String(rev[i])
		var foil := _foil(cid0)
		var rare := Cards.is_rare(cid0)
		var myth := rare and Cards.rarity(cid0) == "M"
		var last := i == n - 1
		if i > 0:
			tw.tween_interval(_od(0.06 if quick else 0.35))
		if rare and not quick:
			tw.tween_callback(_tease_rare.bind(i))
			tw.tween_interval(_od(rare_t))
			if myth and myth_t > 0.0:
				# レアだと思わせてから、もう一段（光の筋が伸びていく）
				tw.tween_callback(_tease_myth.bind(i))
				tw.tween_interval(_od(myth_t))
		elif myth:
			# 早送りでも、神話だけは一拍おく（見のがさないように）
			tw.tween_callback(_tease_myth.bind(i))
			tw.tween_interval(_od(0.9))
		elif foil or (last and not quick):
			tw.tween_callback(_tease.bind(i))
			tw.tween_interval(_od(0.3 if quick else (0.8 if foil else 0.5)))
		tw.tween_callback(_flip.bind(i))
	tw.tween_interval(_od(0.2 if quick else 0.5))
	tw.tween_callback(_rev_shown)


## 開封の速さ：パックが 6 より多い箱（色の箱は 8）は、そのぶん速く（全員の 45 秒に収める）。
func _od(x: float) -> float:
	return super(x) * 6.0 / maxf(6.0, float(build.cfg.get("sealed_packs", 6)))


## レアの「ため」：持ち上げて、ゆっくり震わせ、縁が光る。
func _tease_rare(i: int) -> void:
	if i >= rev.size():
		return
	var a = actors.get(String(rev[i]))
	if a == null:
		return
	a.set_lift(1.0)
	rev_glow[i] = true
	a.set_hl("target")
	a.shake(4.0)
	a.punch(0.08, 0.4)
	if BloodView.on():
		_omen[i] = {"t": 0.0, "t2": 0.0, "full": false, "out": -1.0}
		table.sfx.play("oath", -6.0)
	table.sfx.play("bell", -6.0)
	table.sfx.play("draw", -8.0)
	_redraw()


## 神話の「ため」：レアの光のあと、もう一度強く震えて、上下に光の筋が伸びる。
func _tease_myth(i: int) -> void:
	if i >= rev.size():
		return
	var a = actors.get(String(rev[i]))
	if a == null:
		return
	a.set_lift(1.0)
	rev_glow[i] = true
	a.set_hl("target")
	a.shake(7.0)
	a.punch(0.14, 0.6)
	_myth_i = i
	_myth_t = 0.0
	if BloodView.on():
		if not _omen.has(i):
			_omen[i] = {"t": 1.0, "t2": 0.0, "full": true, "out": -1.0}
		_omen[i].full = true
		_omen[i].t2 = 0.0
		table.sfx.play("rise", -5.0)
	table.sfx.play("bell", -2.0, 0.75)
	table.sfx.play("crown", -4.0)
	_redraw()


## 神話の光の筋（札の上と下。右左は隣の札にかかるので出さない）。k＝伸び具合 0〜1。
func _draw_rays(ci: CanvasItem, c: Vector2, k: float) -> void:
	var L = look
	var hw := roundf(REV_W * 0.5)
	var hh := roundf(REV_W * 0.7)
	for j in 13:
		var x := roundf((c.x - hw + (j + 0.5) * REV_W / 13.0) / 3.0) * 3.0
		var far := absf(j - 6.0) / 6.0
		for side in [-1.0, 1.0]:
			var ln := roundf((18.0 + 42.0 * (1.0 - far) + 12.0 * sin(_myth_t * 5.0 + j * 1.9 + side)) * k / 3.0) * 3.0
			if ln < 3.0:
				continue
			var y0: float = c.y + side * (hh + 12.0)
			ci.draw_rect(Rect2(x - 3.0, y0 if side > 0.0 else y0 - ln, 6.0 if j % 2 == 0 else 3.0, ln), L.BONE)


func _rev_next() -> void:
	_myth_i = -1
	_omen.clear()
	super()
	if rev_state == "" and _open_q.is_empty() and build.packs_left(vs) <= 0:
		# 開け終えた：交換の場面へ（同じ札は開封の小札から飛ばす）
		_hand_over_tray()


## 引いた当たりを見終えた。ほかの人がまだ開けている間は、並べたまま待つ。
func _recap_leave() -> void:
	if rev_state != "recap":
		return
	if build.phase() == "open":
		stage.recap_ok = true
		_redraw()
		return
	super()
	_hand_over_tray()


## 開封の下の列の札（cid の key）を、交換の場面の札（uid の key）の出どころにする。
func _hand_over_tray() -> void:
	if _scene() != "swap":
		return
	for u in build.uids(vs):
		var k := _key(int(u))
		var old = actors.get(String(build.s.cards[int(u)].cid))
		if old != null and is_instance_valid(old) and not actors.has(k):
			_from[k] = {"pos": old.position, "sc": float(old.w) / _w_of(int(u)), "delay": 0.0, "dur": 0.35}
	_sync(0.35)


## その札の、交換の場面での幅。
func _w_of(u: int) -> float:
	var c: Dictionary = build.card(u)
	return row.W if row.on() and int(c.get("own", -1)) == vs and String(c.get("at", "")) == "hand" else SMALL_W


func _help_key() -> String:
	return "swap_open" if _scene() == "open" else "swap_trade"


func _help_lines() -> Array:
	if mate != null:
		if _scene() == "open":
			return ["丸い札はチャーム。1人に1つ、ガチャで引く。山札には入らず、組んでいる相方の札だけを強くする（自分の札には効かない）。",
				"左の人のチャームは1戦目に、右の人のチャームは2戦目に、あなたの札に効く。",
				"切り口をなぞって（か「開ける」で）封を切り、札を押して1枚ずつめくる。%d パック・%d 枚。" % [int(build.cfg.sealed_packs), int(build.cfg.sealed_packs) * int(build.cfg.pack)],
				"開け終えたら、両どなりと札を交換して %d 枚の山を作る。" % build.deck_size()]
		return ["左向き・右向きの印：左の人・右の人と組む試合で、その人のチャームが効く札。チャームに触れると、合う札だけが明るく残る。",
			"山と手元は、あなただけに見える。札を押す：手元 ⇄ 山。",
			"見せ札は両どなりに見える。相手の見せ札を押すと「欲しい」。",
			"箱は、その相手にだけ見える。%s二人が合意すると成立。" % ("何枚でもよく、あげるだけでもよい。" if build.trade_max() == 0 else "同じ枚数を出して、")]
	if _scene() == "open":
		return ["切り口をなぞって（か「開ける」で）封を切り、札を押して1枚ずつめくる。%d パック・%d 枚。" % [int(build.cfg.sealed_packs), int(build.cfg.sealed_packs) * int(build.cfg.pack)],
			("開封は全員そろって最大 %d 分。時間が来たら、残りは自動で開く。" % (Swap.OPEN_SECS / 60)) if table.online else "ひとりのときは、開封に時間の制限はない。"] + (
			["チャームは1パックに1つ。開け終えたら、6つから2つを選ぶ。"] if _ch_on() else []) + [
			"開け終えたら、両どなりと札を交換して %d 枚の山を作る。" % build.deck_size()]
	return (["チャームは2つ持つ。試合では、1手番にチームでどちらか1人が、1回だけ使える。",
		"使うと裏返って、もう1つのチャームが表になる。表のチャームだけが働く。",
		"両どなりのチャームに触れると、その人が欲しい札だけが明るく残る。"] if _ch_on() else []) + ["山と手元は、あなただけに見える。札を押す：手元 ⇄ 山。",
		"見せ札は両どなりに見える。相手の見せ札を押すと「欲しい」。",
		"見せ札と箱の札は、触れると相手の画面でも枠が付く。押すと光る。",
		"箱は、その相手にだけ見える。同じ枚数を出して、二人が合意で交換。"] + ([] if not _colored() else [
		"使う色は%dつ。色を押して選ぶ・外す。使わない色の札は、隣に渡せる。" % build.color_cap(vs)])


func _headline() -> String:
	if _done:
		return "山が決まった"
	if _scene() == "open":
		return "パックを開ける" if not _lot_on() else "相方チャームのガチャ"
	if my_seat < 0:
		return "山づくりを見ている"
	if build.is_ready(my_seat):
		return "待っている"
	if build.is_retune():
		return "2戦目の前の組み直し"
	if build.is_cut():
		return "山を直す（交換はここまで）"
	return ""


# ================================================================ 触れている札（記録しない合図 build_touch。設計書 §5）
## 。
## 見せるのは、相手にも見えている札だけ：自分の見せ札＝両どなり／となりの見せ札＝その持ち主／箱の札＝その箱の二人。手元・山の札は誰にも出さない。
## 合図 {key, to, to2（二人目の宛先。居なければ -1）, n（押すたびに増える番号）}。全員へ届くので、受ける側が自分宛てだけを拾う。
## 触れている間は 2.5 秒ごとに送り直す（受けた印は 6 秒で消える）。押した札は、離れても LAB「押して指した印が残る長さ」だけ残る。
const TOUCH_RESEND := 2.5
const TOUCH_STALE := 6.0
var _points: Dictionary = {}      # となりの席 → {key, t（残りの秒）, hold（離れても残す秒）, pulse（押した直後の光。1→0）, n}
var _tap_key := ""                # いま押している札（指で押している間は、触れている札が無い）
var _ping_key := ""               # まだ送っていない「押した」札
var _ping_n := 0
var _touch_age := 0.0
var _touch_last: Array = []


func _touch_scene() -> bool:
	return my_seat >= 0 and _scene() == "swap" and bool(Lab.val("swap_point", true))


## 触れている札の宛先（共通の席の列。出さない札は空）。
func _touch_to(key: String) -> Array:
	var u := _uid(key)
	if u < 0:
		return []
	var c: Dictionary = build.card(u)
	var at := String(c.get("at", ""))
	var own := int(c.get("own", -1))
	if at == "box":
		if own == my_seat:
			return [int(c.get("to", -1))]
		return [own] if int(c.get("to", -1)) == my_seat else []
	if at == "show":
		if own == my_seat:
			return [_lft(), _rgt()]
		return [own] if Swap.is_neighbor(own, my_seat) else []
	return []


## 札を押した：相手にも見えている札なら、強く指す。
func _ping(key: String) -> void:
	_tap_key = key
	if _touch_scene() and not _touch_to(key).is_empty():
		_ping_key = key
		_ping_n += 1


func _touch_step(dt: float) -> void:
	for s in _points.keys():
		var e: Dictionary = _points[s]
		e.t = float(e.t) - dt
		e.hold = maxf(0.0, float(e.hold) - dt)
		e.pulse = maxf(0.0, float(e.pulse) - dt / 0.7)
		if float(e.t) <= 0.0:
			_points.erase(s)
		top.queue_redraw()
	_touch_t -= dt
	_touch_age += dt
	if _touch_t > 0.0 or not table.online or table.net == null or not table.net.has_method("send_soft"):
		return
	var want := ""
	var to: Array = []
	if _touch_scene() and not _done:
		want = _ping_key
		if want == "":
			want = _drag_key if _drag_key != "" else (_tap_key if _tap_key != "" else _hover_key)
		to = _touch_to(want)      # 送るときの置き場で決める（押して手元へ戻した札は、もう出さない）
		if to.is_empty():
			want = ""
	var ping := _ping_key != "" and want == _ping_key
	if _ping_key != "" and not ping:
		_ping_key = ""
	if not ping and want == _touch_sent and to == _touch_last and (want == "" or _touch_age < TOUCH_RESEND):
		return
	# 宛先から外れた人の印を消す（離した・別の人にだけ見える札へ移った）
	var gone: Array = _touch_last.filter(func(p): return not to.has(p))
	if not gone.is_empty():
		if not _send_touch("", gone):
			return
		_touch_last = to.filter(func(p): return _touch_last.has(p))
	if want != "" and not _send_touch(want, to):
		return
	_touch_sent = want
	_touch_last = to
	_touch_age = 0.0
	_touch_t = 0.25 if not gone.is_empty() and want != "" else 0.15      # 中継は毎秒 10 通まで
	_ping_key = ""


func _send_touch(key: String, to: Array) -> bool:
	return table.net.send_soft("build_touch", {"key": key, "to": int(to[0]), "to2": int(to[1]) if to.size() > 1 else -1, "n": _ping_n})


func soft(from_seat: int, kind: String, data: Dictionary) -> void:
	if kind != "build_touch" or build == null or _done or from_seat < 0 or not _touch_scene() or not Swap.is_neighbor(from_seat, my_seat):
		return
	if int(data.get("to", -1)) != my_seat and int(data.get("to2", -1)) != my_seat:
		return
	var key := String(data.get("key", ""))
	var n := int(data.get("n", 0))
	var old: Dictionary = _points.get(from_seat, {})
	if key == "":
		if not old.is_empty():
			old.t = minf(float(old.t), float(old.hold))      # 押して指した札は、離れても少し残す
			if float(old.t) <= 0.0:
				_points.erase(from_seat)
			top.queue_redraw()
		return
	_point_at(from_seat, key, n > int(_ping_seen.get(from_seat, 0)), TOUCH_STALE)
	_ping_seen[from_seat] = maxi(n, int(_ping_seen.get(from_seat, 0)))


var _ping_seen: Dictionary = {}      # となりの席 → 最後に受けた「押した」の番号


## となりの人が札を指した。strong＝押した（光って、音が鳴る）。
func _point_at(seat: int, key: String, strong: bool, secs: float) -> void:
	if not _touch_scene():
		return
	var old: Dictionary = _points.get(seat, {})
	var same: bool = String(old.get("key", "")) == key
	var hold := float(Lab.val("swap_ping", 3.0))
	_points[seat] = {"key": key, "t": maxf(secs, hold if strong else 0.0), "hold": hold if strong else (float(old.hold) if same else 0.0),
		"pulse": 1.0 if strong else (float(old.pulse) if same else 0.0)}
	if strong:
		table.sfx.play("pick", -2.0, 1.25)
		var a = actors.get(key)
		if a != null and is_instance_valid(a):
			a.punch(0.12, 0.22)
	top.queue_redraw()


## となりの人が指している札：太い枠と、「だれ」の小札。二人が同じ札を指していたら、小札を縦に並べる。
func _draw_mate_touch(ci: CanvasItem) -> void:
	if not _touch_scene():
		return
	var L = look
	var seen := {}
	for seat in [_lft(), _rgt()]:
		if not _points.has(seat):
			continue
		var e: Dictionary = _points[seat]
		var a = actors.get(String(e.key))
		if a == null or not is_instance_valid(a) or not a.visible:
			continue
		var hs: Vector2 = a.size() * 0.5 * a.scale.x
		var r := Rect2(a.position - hs, hs * 2.0)
		var i := int(seen.get(e.key, 0))
		seen[e.key] = i + 1
		if i == 0:
			L.stair_frame(ci, r.grow(6.0), 3.0, 2, L.INK2)
			L.stair_frame(ci, r.grow(3.0), 3.0, 1, L.C_MANA)
			L.stair_frame(ci, r.grow(6.0), 3.0, 1, L.C_MANA)
		var p := float(e.pulse)
		if p > 0.0:      # 押した：枠が外へ広がって消える
			L.stair_frame(ci, r.grow(6.0 + roundf((1.0 - p) * 8.0) * 3.0), 3.0, 2, Color(L.C_MANA, p))
		var nm: String = "%s" % L.clip_chars(_who(seat), 5)
		L.col_tag(ci, Vector2(r.get_center().x, r.position.y - 12.0 - i * 27.0), nm, 16, L.C_MANA)


# ================================================================ 時計
func _process(delta: float) -> void:
	super(delta)
	if build == null or _done:
		return
	_deck_feel(delta)
	if _hover_key != "":
		var wait := float(Lab.val("swap_hand_zoom", 0.45))
		if _hover_age < wait and _hover_age + delta >= wait:
			_hover_age += delta
			_update_inspect()
		_hover_age += delta
	if mate != null:
		mate.step(delta * float(table.speed))
	_ch_step(delta)
	for i in _omen:
		var o: Dictionary = _omen[i]
		o.t += delta
		if bool(o.full):
			o.t2 += delta
		if i < rev_up.size() and bool(rev_up[i]):
			o.out = 0.0 if float(o.out) < 0.0 else float(o.out) + delta
	if not _omen.is_empty() and top != null:
		top.queue_redraw()
	if _myth_i >= 0 and top != null:
		_myth_t += delta
		top.queue_redraw()
	if not _bubble.is_empty():
		_bubble.t = float(_bubble.t) - delta
		if float(_bubble.t) <= 0.0:
			_bubble = {}
	for k in _trade_flash.keys():
		_trade_flash[k] = float(_trade_flash[k]) - delta
		if float(_trade_flash[k]) <= 0.0:
			_trade_flash.erase(k)
	# 最後の 60 秒（LAB）：1 秒ごとの音
	var left := int(ceilf(float(table.swap_clock)))
	if build.secs() > 0 and build.phase() != "open" and left <= int(Lab.val("swap_warn_secs", 60.0)) and left > 0 and left != _tick_last:
		_tick_last = left
		table.sfx.play("pick", -10.0)


## 残りの秒の字（m:ss）。
func _clock_text(sec: float) -> String:
	var s := maxi(0, int(ceilf(sec)))
	return "%d:%02d" % [s / 60, s % 60]


# ================================================================ 描く（札の下）
func _paint() -> void:
	if table == null or build == null or look == null:
		return
	var L = look
	draw_rect(Rect2(-position, table.sz), L.back_col())
	_draw_header()
	if _scene() == "open":
		_draw_open()
		return
	_draw_swap()


func _draw_header() -> void:
	var L = look
	var y := HEAD_Y
	var title := "二番勝負　山づくり"
	var tw: float = L.tw16(title) + 24.0
	var tr := Rect2(570.0, y - 15.0, tw, 30.0)
	L.frame_box(self, tr, 3.0, 1, L.INK2)
	L.tc(self, L.f_head, tr.get_center(), title, 16, L.BONE)
	var x := tr.end.x + 21.0
	var head := _headline()
	if head != "":
		L.tl_bold(self, L.f_head, Vector2(x, y), head, 32, L.BONE)
	# 時計（右上。「？」の左）
	var secs: int = build.secs()
	if (secs > 0 or build.phase() == "open") and not table.solo_opening():
		var left := float(table.swap_clock)
		var warn: bool = build.phase() != "open" and left <= float(Lab.val("swap_warn_secs", 60.0))
		var lab := "開封 残り" if build.phase() == "open" else ("交換の締め切りまで" if (not build.is_cut() and not build.is_retune() and left > Swap.CUT_SECS) else "残り")
		var txt := _clock_text(left - (Swap.CUT_SECS if lab == "交換の締め切りまで" else 0.0))
		var tx := 1818.0
		L.t_r(self, L.f_head, Vector2(tx, y), txt, 32, L.C_HP if warn else L.BONE)
		L.t_r(self, L.f_body, Vector2(tx - L.U.tsize(L.f_head, txt, 32).x - 15.0, y), lab, 16, L.C_HP if warn else L.BONE_SOFT)
	var hov := HELP_BTN.has_point(_mouse)
	if hov or _help:
		L.stair(self, HELP_BTN, 3.0, 1, L.BONE)
	else:
		L.frame_box(self, HELP_BTN, 3.0, 1, L.INK2)
	L.tc(self, L.f_head, HELP_BTN.get_center(), "？", 16, L.INK2 if (hov or _help) else L.BONE)


## その席の夜（箱の SIDES。無い箱は {}）。
func _side(seat: int) -> Dictionary:
	return Cards.side(String(build.s.seats[seat].get("side", "")))


## 開封（build_view の S1 から、相方の進み具合を外した版）：だれが先に開け終えたかは出さない（§3【1.1】）。
func _draw_open() -> void:
	var L = look
	if _lot_on():
		return      # ガチャの場面（gacha_view.gd）が描く
	var left: int = build.packs_left(vs)
	if stage.on() and (left > 0 or rev_state != ""):
		pass      # パックと札は、舞台（pack_stage.gd）が描く
	elif rev_state == "":
		var pk: Dictionary = build.next_pack(vs)
		if not pk.is_empty():
			_pack_side = String(pk.get("side", ""))
			_draw_pack(_pack_rect(), "", left)
		elif my_seat >= 0:
			L.tc_bold(self, L.f_head, STAGE_C, "開け終えた", 32, L.BONE)
			L.tc(self, L.f_body, STAGE_C + Vector2(0, 48), "全員が開け終えるか、時間が来たら そろって交換へ", 16, L.BONE_SOFT)
	elif rev_state == "tear" and _ch_show.is_empty():
		_draw_pack(_pack_rect(), "", left + 1)
	if _ch_on():
		_draw_shelf()
	var n_mine := _tray_cards().size()
	var lab := "あなたの札"
	L.col_tag(self, Vector2(36.0 + (L.tw16(lab) + 18.0) * 0.5, 942.0), lab, 16, L.C_ALLY)
	L.tl_bold(self, L.f_head, Vector2(36.0, 990.0), "%d 枚" % n_mine, 32, L.BONE)
	if n_mine <= 0:
		var pr := Rect2(TRAY_X0, TRAY_Y - 51.0, TRAY_W, 102.0)
		L.dash_rect(self, pr, 3.0, 6.0, 6.0, Color(L.BONE, 0.3))
		L.tl(self, L.f_body, Vector2(pr.end.x + 18.0, TRAY_Y), "開けた札が ここに並ぶ", 16, L.BONE_SOFT)
	if stage.on():
		stage.draw_pile(self)
		return
	var total: int = int(build.cfg.sealed_packs)
	var opened: int = total - left
	_draw_pips(self, Vector2(1440.0, 942.0), total, opened, left > 0, L.BONE)
	L.tl(self, L.f_body, Vector2(1440.0, 987.0), "%d / %d パック" % [opened, total], 16, L.BONE_SOFT)


func _draw_swap() -> void:
	var L = look
	# 2行目：ひとこと と 向かいの人
	var sd := _side(vs)
	L.tl(self, L.f_body, Vector2(348.0, 93.0), ("" if sd.is_empty() else "あなたは「%s」。" % sd.name) + "左の人とは1戦目、右の人とは2戦目で組む。交換できるのは両どなりだけ。", 16, L.BONE_SOFT)
	var opp := _opp()
	var ot := "向かい：%s（2戦とも敵）" % L.clip_chars(_who(opp), 6)
	var ox := 1884.0
	if build.is_ready(opp):
		var rr: Rect2 = L.col_tag(self, Vector2(ox - (L.tw16("できた") + 18.0) * 0.5, 93.0), "できた", 16, L.C_FOE)
		ox = rr.position.x - 12.0
	L.t_r(self, L.f_body, Vector2(ox, 93.0), ot, 16, L.BONE_SOFT)
	for nb in [_lft(), _rgt()]:
		_draw_column(nb)
	_draw_center()


## 柱：相方の名前・見せ札・箱。
func _draw_column(nb: int) -> void:
	var L = look
	var x0 := _col_x(nb)
	var first := nb == _lft()
	var full := Rect2(x0, 117.0, COL_W, 930.0)
	_panel(full, false)
	if _trade_flash.has(nb):
		L.stair_frame(self, full.grow(6.0), 3.0, 2, Color(L.C_ACT, clampf(float(_trade_flash[nb]), 0.0, 1.0)))
	# 見出し
	var role := "← 1戦目の相方" if first else "2戦目の相方 →"
	var nm: String = L.clip_chars(_who(nb), 6)
	if mate != null:      # 名前の下に、その人のチャームの1行
		var tm: Rect2 = L.col_tag(self, Vector2(x0 + 18.0 + (L.tw16(role) + 18.0) * 0.5, 138.0), role, 16, L.C_ALLY)
		L.tl_bold(self, L.f_head, Vector2(tm.end.x + 15.0, 138.0), nm, 32, L.BONE)
	elif _ch_on():      # 右にその人のチャーム2つ。名前は小札の下へ
		L.col_tag(self, Vector2(x0 + 18.0 + (L.tw16(role) + 18.0) * 0.5, 144.0), role, 16, L.C_ALLY)
		L.tl_bold(self, L.f_head, Vector2(x0 + 18.0, 180.0), nm, 32, L.BONE)
	elif first:
		var tr: Rect2 = L.col_tag(self, Vector2(x0 + 18.0 + (L.tw16(role) + 18.0) * 0.5, 144.0), role, 16, L.C_ALLY)
		L.tl_bold(self, L.f_head, Vector2(tr.end.x + 15.0, 144.0), nm, 32, L.BONE)
	else:
		var tr2: Rect2 = L.col_tag(self, Vector2(x0 + COL_W - 18.0 - (L.tw16(role) + 18.0) * 0.5, 144.0), role, 16, L.C_ALLY)
		L.t_r(self, L.f_head, Vector2(tr2.position.x - 15.0, 144.0), nm, 32, L.BONE)
	var sub := "2戦目では敵" if first else "1戦目では敵"
	var ns := _side(nb)
	if not ns.is_empty():
		sub = "%s：%s" % [ns.name, ns.note]
	if _ch_on():
		if build.is_ready(nb):      # 柱の上の辺に
			var r0: Rect2 = L.col_tag(self, Vector2(x0 + COL_W - 30.0 - (L.tw16("できた") + 18.0) * 0.5, 114.0), "できた", 16, L.C_ALLY)
			_check(self, Vector2(r0.position.x - 15.0, 114.0), L.C_ALLY)
	else:
		L.tl(self, L.f_body, Vector2(x0 + 18.0, 180.0), sub, 16, L.BONE_SOFT)
	if _ch_on():
		pass
	elif build.is_ready(nb):
		var rr: Rect2 = L.col_tag(self, Vector2(x0 + COL_W - 18.0 - (L.tw16("できた") + 18.0) * 0.5, 180.0), "できた", 16, L.C_ALLY)
		_check(self, Vector2(rr.position.x - 15.0, 180.0), L.C_ALLY)
	elif not bool(_humans()[nb]):
		L.t_r(self, L.f_body, Vector2(x0 + COL_W - 18.0, 180.0), "ボット", 16, L.BONE_SOFT)
	# 見せ札
	var sr := Rect2(x0 + 12.0, 201.0, COL_W - 24.0, 291.0)
	L.dash_rect(self, sr, 3.0, 6.0, 6.0, Color(L.BONE, 0.25))
	L.tl(self, L.f_body, Vector2(sr.position.x + 12.0, sr.position.y + 18.0), "%sの見せ札（押すと「欲しい」）" % L.clip_chars(_who(nb), 6), 16, L.BONE_SOFT)
	if build.uids(nb, "show").is_empty():
		L.tc(self, L.f_body, sr.get_center() + Vector2(0, 12), "まだ何も並べていない", 16, Color(L.BONE, 0.4))
	# 箱
	var br := Rect2(x0 + 12.0, 504.0, COL_W - 24.0, 531.0)
	var lit := _drag_key != "" and not _drop_at(_mouse).is_empty() and String(_drop_at(_mouse).to) == "box" and int(_drop_at(_mouse).with) == nb
	L.stair(self, br, 3.0, 2, L.INK2)
	if lit:
		L.dither_rect(self, br, 2, L.C_ACT)
	L.stair_frame(self, br, 3.0, 2, L.C_ACT if lit else (L.LINE if L.plate_kind == "frame" else L.BONE))
	var bt := "左の箱" if first else "右の箱"
	L.tl_bold(self, L.f_head, Vector2(br.position.x + 15.0, 528.0), bt, 16, L.BONE)
	if not U.up:      # スマホの大きい字では、右の「受け取れる」と重なる
		L.tl(self, L.f_body, Vector2(br.position.x + 21.0 + L.tw16(bt), 528.0), "二人だけに見える", 16, L.BONE_SOFT)
	var room: int = build.recv_left(my_seat, nb) if my_seat >= 0 else -1
	if room >= 0 and not build.is_cut():
		L.t_r(self, L.f_head, Vector2(br.end.x - 15.0, 528.0), "受け取れる あと %d 枚" % room, 16, L.C_ATK if room == 0 else L.BONE)
	L.tl(self, L.f_body, Vector2(br.position.x + 15.0, 558.0), "%sが出した札" % L.clip_chars(_who(nb), 6), 16, L.BONE_SOFT)
	L.tl(self, L.f_body, Vector2(br.position.x + 15.0, 714.0), "あなたが出した札（ここへ引っぱる）", 16, L.BONE_SOFT)
	var bx: Array = build.box(vs, nb)
	if (bx[1] as Array).is_empty():
		L.dash_rect(self, Rect2(br.position.x + 18.0, 574.0, SMALL_W, 118.0), 3.0, 6.0, 6.0, Color(L.BONE, 0.25))
	if (bx[0] as Array).is_empty():
		L.dash_rect(self, Rect2(br.position.x + 18.0, 733.0, SMALL_W, 118.0), 3.0, 6.0, 6.0, Color(L.BONE, 0.25))
	if build.is_cut():
		L.tc(self, L.f_head, Vector2(br.get_center().x, 891.0), "交換はここまで", 16, L.BONE_SOFT)
		return
	# 合意のようす（ボタンの下）
	var y := 945.0
	if not build.box_empty(vs, nb):
		var their: bool = build.agreed(nb, vs)
		var mine: bool = build.agreed(vs, nb)
		var t1 := "%s：%s" % [L.clip_chars(_who(nb), 6), "合意" if their else "まだ"]
		if their:
			var r1: Rect2 = L.col_tag(self, Vector2(br.position.x + 18.0 + (L.tw16(t1) + 18.0) * 0.5, y), t1, 16, L.C_ACT)
			_check(self, Vector2(r1.end.x + 15.0, y), L.C_ACT)
		else:
			L.tl(self, L.f_body, Vector2(br.position.x + 18.0, y), t1, 16, L.BONE_SOFT)
		var t2 := "あなた：%s" % ("合意" if mine else "まだ")
		L.t_r(self, L.f_body, Vector2(br.end.x - 18.0, y), t2, 16, L.C_ACT if mine else L.BONE_SOFT)
		var why: String = build.agree_why(vs, nb) if my_seat >= 0 else ""
		if why != "" and not mine:
			var rows: PackedStringArray = L.U.wrap_text(L.f_body, 16, why, br.size.x - 36.0)
			var yy := y + 30.0
			for row in rows.slice(0, 2):
				L.tl(self, L.f_body, Vector2(br.position.x + 18.0, yy), row, 16, L.C_ATK)
				yy += 24.0
	else:
		L.tc(self, L.f_body, Vector2(br.get_center().x, 891.0), "何枚でも。あげるだけでもいい" if build.trade_max() == 0 else "同じ枚数を出しあって、二人が合意で交換", 16, Color(L.BONE, 0.5))


## 真ん中：あなたの山・手元・見せ札。
func _draw_center() -> void:
	var L = look
	var d: int = build.deck_size()
	var n: int = build.count(vs)
	var drop := _drop_at(_mouse) if _drag_key != "" else {}
	# 山
	var dr := _deck_rect()
	_panel(dr, not drop.is_empty() and String(drop.to) == "deck")
	var nm := "山" if U.up and _ch_on() and not _colored() else "あなたの山"      # スマホは字が大きいので、右に並ぶチャームに枚数が隠れる
	var tr: Rect2 = L.col_tag(self, Vector2(dr.position.x + 18.0 + (L.tw16(nm) + 18.0) * 0.5, 150.0), nm, 16, L.C_ALLY)
	L.tl_bold(self, L.f_head, Vector2(tr.end.x + 18.0, 150.0), "%d / %d" % [n, d], 48 if _count_pop > 0.35 and not _ch_on() else 32, L.C_ACT if n == d else L.C_ATK)
	for e in _ch_plaques():
		_draw_plaque(e)
	if _colored():
		_draw_color_center(dr, tr, n, d, drop)
		_draw_show_row(drop)
		return
	var hint := "そろった" if n == d else ("あと %d 枚 %s" % [absi(n - d), "抜く" if n > d else "入れる"])
	if _ch_on():      # 見出しの真ん中には、選んだチャームが並ぶ
		L.tl(self, L.f_body, Vector2(dr.position.x + 18.0, 186.0), hint, 16, L.BONE_SOFT)
		L.tl(self, L.f_body, Vector2(dr.position.x + 18.0, 210.0), "同じ名前は 2 枚まで", 16, L.BONE_SOFT)
	else:
		L.tl(self, L.f_body, Vector2(dr.position.x + 18.0, 192.0), hint + "　・　札を押す：山 ⇄ 手元　・　同じ名前は 2 枚まで", 16, L.BONE_SOFT)
	var cards: Array = build.deck(vs)
	if int(_ch_hover.get("seat", -1)) == vs and not _ch_board and mate == null:
		_draw_charm_lines(Vector2(dr.end.x - 18.0 - CURVE_W, dr.position.y + 15.0), String(_ch_hover.id))      # 触れている間だけ、コストの図の所に
	else:
		_draw_curve(self, Vector2(dr.end.x - 18.0 - CURVE_W, dr.position.y + 3.0), cards, d)
	for i in d:
		if i >= n:
			var p := _deck_pos(i)
			L.dash_rect(self, Rect2(p - Vector2(SMALL_W, 118.0) * 0.5, Vector2(SMALL_W, 118.0)), 3.0, 6.0, 6.0, Color(L.BONE, 0.22))
	# 手元
	_panel(_hand_rect(), not drop.is_empty() and String(drop.to) == "hand")
	if row.on():
		row.draw_head(self)
		_draw_show_row(drop)
		return
	var hn: int = build.uids(vs, "hand").size()
	var t2: Rect2 = L.col_tag(self, Vector2(HAND_R.position.x + 18.0 + (L.tw16("手元") + 18.0) * 0.5, HAND_R.position.y + 24.0), "手元", 16, L.BONE)
	L.tl(self, L.f_body, Vector2(t2.end.x + 15.0, HAND_R.position.y + 24.0), "あなただけ　%d 枚" % hn, 16, L.BONE_SOFT)
	if int(_over.get("hand", 0)) > 0:
		L.t_r(self, L.f_body, Vector2(HAND_R.end.x - 144.0, HAND_R.position.y + 24.0), "ホイールで送る", 16, L.BONE_SOFT)
	_draw_show_row(drop)


## 見せ札の段と、「できた」の横の待ち人数。
func _draw_show_row(drop: Dictionary) -> void:
	var L = look
	_panel(SHOW_R, not drop.is_empty() and String(drop.to) == "show")
	var t3: Rect2 = L.col_tag(self, Vector2(SHOW_R.position.x + 18.0 + (L.tw16("見せ札") + 18.0) * 0.5, SHOW_R.position.y + 24.0), "見せ札", 16, L.BONE)
	L.tl(self, L.f_body, Vector2(t3.end.x + 15.0, SHOW_R.position.y + 24.0), "両どなりに見える。「これ、いる？」と並べる売り場", 16, L.BONE_SOFT)
	if build.uids(vs, "show").is_empty():
		L.tc(self, L.f_body, Vector2(SHOW_R.get_center().x, SHOW_ROW_Y), "手元の札を ここへ引っぱる", 16, Color(L.BONE, 0.4))
	# 「できた」の横：いまの色では 20 枚に届かない
	if my_seat >= 0 and not build.is_ready(my_seat):
		var most := _reach()
		if most >= 0 and most < build.deck_size():
			L.tl(self, L.f_body, Vector2(READY_R.end.x + 24.0, READY_R.get_center().y), "この%s %d 枚まで" % ["色では" if _colored() else "札では", most], 16, L.C_ATK)
	# 「できた」の横：待っている人数
	if my_seat >= 0 and build.is_ready(my_seat):
		var rn: int = build.ready_n()
		L.tl(self, L.f_head, Vector2(READY_R.end.x + 24.0, READY_R.get_center().y), "待っている… %d/4" % rn, 16, L.BONE)
		_dots(self, Vector2(READY_R.end.x + 24.0 + L.tw16("待っている… %d/4" % rn) + 9.0, READY_R.get_center().y), L.BONE)


## 山の色の決まりがある卓の、山と手元（見出しの続き・コストの図・色の段の頭）。
func _draw_color_center(dr: Rect2, tr: Rect2, n: int, d: int, drop: Dictionary) -> void:
	var L = look
	var cap: int = build.color_cap(vs)
	var mine: Array = build.cols(vs)
	var picking := _picking()
	# 山の色：紋を cap 個ぶん（まだの所は点線の枠）
	var x := _cap_x()
	if n != d and not picking:
		var hint := "あと %d 枚" % absi(n - d)
		L.tl(self, L.f_body, Vector2(x - 24.0 - L.tw16(hint), 150.0), hint, 16, L.C_ATK)
	L.tl(self, L.f_body, Vector2(x, 150.0), "山の色", 16, L.BONE_SOFT)
	var touch := _cap_at(_mouse) if _color_on() and _drag_key == "" else ""
	for i in cap:
		var q := _cap_rect(i)
		if i < mine.size():
			L.color_tile(self, q.get_center(), String(mine[i]), 36.0, 3.0, 32)
			if touch == String(mine[i]):
				L.stair_frame(self, q.grow(6.0), 3.0, 2, L.BONE)
		else:
			L.dash_rect(self, q, 3.0, 3.0, 3.0, L.BONE_SOFT)
	x = _cap_rect(cap).position.x
	if cap > int(build.cfg.colors):
		L.tl(self, L.f_body, Vector2(x + 6.0, 150.0), "色が足りないので%d色まで" % cap, 16, L.C_ATK)
	if picking:
		if n == 0:
			L.tl(self, L.f_body, Vector2(dr.position.x + 18.0, PICK_DECK_Y), "札を押すと、その色が使う色に入って、山に入る。", 16, Color(L.BONE, 0.5))
	else:
		var note := Cards.pair_note(String(mine[0]), String(mine[1])) if mine.size() == 2 else ""
		if _ch_on():
			note = L.clip_n(note, 16, 450.0)
		L.tl(self, L.f_body, Vector2(dr.position.x + 18.0, 192.0), note if note != "" else "札を押す：山 ⇄ 手元", 16, L.BONE)
		_draw_curve(self, Vector2(dr.end.x - 18.0 - CURVE_W, dr.position.y + 3.0), build.deck(vs), d)
		for i in range(n, d):
			var p := _deck_pos(i)
			L.dash_rect(self, Rect2(p - Vector2(SMALL_W, 118.0) * 0.5, Vector2(SMALL_W, 118.0)), 3.0, 6.0, 6.0, Color(L.BONE, 0.22))
	# 手元
	var hr := _hand_rect()
	_panel(hr, not drop.is_empty() and String(drop.to) == "hand")
	var hy := hr.position.y + 24.0
	var t2: Rect2 = L.col_tag(self, Vector2(hr.position.x + 18.0 + (L.tw16("手元") + 18.0) * 0.5, hy), "手元", 16, L.BONE)
	var say := "あなただけ　%d 枚" % build.uids(vs, "hand").size()
	if _rest_open:
		say = "使わない色の札。隣に渡せる（見せ札・箱へ）"
	# はじめの一度だけ：使う色を選ぶことを知らせ、押す所（段の頭の紋）を緑の枠で指す
	var guide: bool = picking and my_seat >= 0 and not _picked_once and mine.is_empty()
	# 色えらびの途中で紋に触れている：その色のひとこと。1つ決めたあとは、いまの色との組のひとこと
	var hc := _head_at(_mouse) if picking and not mine.has(_head_at(_mouse)) else ""
	var tip := "" if hc == "" else (Cards.pair_note(String(mine[0]), hc) if mine.size() == 1 else Cards.color_note(hc))
	if tip != "":
		L.tl(self, L.f_body, Vector2(t2.end.x + 15.0, hy), tip, 16, L.BONE)
	elif guide:
		var gt := "左の色を押して、使う色を%dつ選ぶ（あとで替えられる）" % cap
		L.col_tag(self, Vector2(t2.end.x + 15.0 + (L.tw16(gt) + 18.0) * 0.5, hy), gt, 16, L.C_ACT)
	else:
		L.tl(self, L.f_body, Vector2(t2.end.x + 15.0, hy), say, 16, L.BONE_SOFT)
	if picking and my_seat >= 0 and (mine.size() > 0 or _picked_once):
		L.t_r(self, L.f_body, Vector2(hr.end.x - 18.0, hy), "使う色を あと%dつ" % (cap - mine.size()), 16, L.C_ATK)
	for e in _cells:
		_draw_head(e)
		if guide and String(e.c) != "":
			L.stair_frame(self, _head_rect(e), 3.0, 2, L.C_ACT)


## 段の頭：紋と枚数。使う色は塗り、まだ・使わない色は枠だけ。無色は紋が無いので字で。
func _draw_head(e: Dictionary) -> void:
	var L = look
	var c := String(e.c)
	var hr := _head_rect(e)
	var cx := hr.get_center().x
	var hov := c != "" and hr.has_point(_mouse) and _can_act()
	var off := c != "" and bool(e.used) and _color_on()      # 使っている色：押すと外れることを、いつも字で出す
	if hov:
		L.stair_frame(self, hr.grow_individual(3.0, 3.0, 3.0, 6.0) if off else hr, 3.0, 2, L.BONE)      # 字に枠を重ねない
	if c == "":
		L.tc(self, L.f_head, Vector2(cx, hr.position.y + 30.0), "無色", 16, L.BONE_SOFT)
	else:
		L.color_tile(self, Vector2(cx, hr.position.y + (21.0 if off else 30.0)), c, 42.0, 3.0, 32, not bool(e.used))
	if off:
		L.tc(self, L.f_body, Vector2(cx, hr.position.y + 81.0), "押すと", 16, L.BONE)
		L.tc(self, L.f_body, Vector2(cx, hr.position.y + 98.0), "外す", 16, L.BONE)
	L.pnum(self, Vector2(cx, hr.position.y + (59.0 if off else 78.0)), str((e.list as Array).size()), 3.0, L.BONE if bool(e.used) or _picking() else L.BONE_SOFT)


func _panel(r: Rect2, lit: bool, main: bool = false) -> void:
	var L = look
	var iron: bool = L.plate_kind == "frame"
	L.stair(self, r, 3.0, 2, L.INK)
	if lit:
		L.dither_rect(self, r, 2, L.C_ACT)
	if iron:
		L._iron(self, r.grow(3.0), "R" if main else "C", 1.0)
	else:
		L.stair_frame(self, r, 3.0, 2, L.BONE if not lit else L.C_ACT)
	if lit:
		L.stair_frame(self, r.grow(6.0), 3.0, 2, L.C_ACT)


# ---------------------------------------------------------------- 山が育つ手ごたえ
## 札が山に入るたびに、数字が跳ねて、音が少しずつ高くなる。20 枚そろうと、山の札が左から順に跳ねて光が走る。
var _last_n := -1
var _count_pop := 0.0
var _full_t := -1.0
var _full_i := 0
const FULL_T := 0.95


func _deck_feel(delta: float) -> void:
	var n: int = build.count(vs)
	var d: int = build.deck_size()
	if _last_n < 0 or table.instant or _scene() == "open":
		_last_n = n
		return
	if n != _last_n:
		_count_pop = 1.0
		if n > _last_n:
			table.sfx.play("place", -3.0, 0.85 + 0.5 * clampf(float(n) / maxf(1.0, d), 0.0, 1.0))
			if n == d:
				_full_t = 0.0
				_full_i = 0
				table.sfx.play("armor", -2.0, 0.9)
				table.sfx.play("crown", -1.0)
		else:
			table.sfx.play("slide", -8.0, 0.9)
		_last_n = n
		_redraw()
	if _count_pop > 0.0:
		_count_pop = maxf(0.0, _count_pop - delta / 0.22)
		_redraw()
	if _full_t >= 0.0:
		_full_t += delta
		var ids: Array = build.uids(vs, "deck")
		while _full_i < ids.size() and _full_t > 0.035 * _full_i:
			var a = actors.get(_key(int(ids[_full_i])))
			if a != null:
				a.punch(0.12, 0.2)
			_full_i += 1
		if _full_t > FULL_T:
			_full_t = -1.0
		_redraw()


func _draw_full(ci: CanvasItem) -> void:
	if _full_t < 0.0:
		return
	var L = look
	var k := _full_t / FULL_T
	var r := _deck_rect()
	for i in 3:
		var q := (k * 1.5 - i * 0.16)
		if q > 0.0 and q < 1.0:
			L.stair_frame(ci, r.grow(roundf(q * 14.0) * 3.0), 3.0, 2, Color(L.Power.GOLD, 1.0 - q))
	var x := roundf((r.position.x + r.size.x * k * 1.25) / 3.0) * 3.0      # 左から右へ走る光
	for i in 6:
		var x0 := x - i * 18.0
		if x0 > r.position.x and x0 + 18.0 < r.end.x:
			ci.draw_rect(Rect2(x0, r.position.y + 6.0, 18.0, r.size.y - 12.0), Color(1.0, 0.9, 0.6, 0.22 - i * 0.035))


# ================================================================ 描く（札の上）
func _paint_top() -> void:
	if table == null or build == null or look == null:
		return
	if _scene() == "open":
		super()
		_draw_rare_tags()
		if mate != null:
			mate.draw_rev_marks(top)
		_draw_charm_show(top)
		_draw_ch_fly(top)
		return
	var L = look
	var ci: CanvasItem = top
	if not _ch_board:
		_draw_full(ci)
	_draw_marks(ci)
	_draw_mate_touch(ci)
	# 見本（拡大した札）が出ている所には、印を重ねない
	var hv = actors.get(_hover_key)
	var pop := (_pop_fit(hv)[0] as Rect2).grow(6.0) if insp != null and insp.visible and hv != null else Rect2()
	for key in _tq:
		var a = actors.get(key)
		if a == null or not a.visible or _morph.has(key):
			continue
		var u := _uid(String(key))
		if u < 0:
			continue
		if _ch_board and CH_BOARD.has_point(a.position):
			continue      # 選ぶ板の下
		var c: Dictionary = build.card(u)
		var hs: Vector2 = a.size() * 0.5 * a.scale.x
		var tl_p: Vector2 = a.position - hs
		if _ch_on():
			_draw_ch_marks(ci, a, c, hs, pop)
		# レアリティの印（左下。攻撃力の札の上）
		# 相方チャームの卓では、そこに「左と組むと強い」の印が入る。希少度は縁の色で分かる
		if mate == null and not a.mid and Cards.has_rarity() and not (L.plate_kind == "frame" and Cards.rarity(String(c.cid)) == "C"):      # ● は出さない（縁の色が無い札がコモン）
			var mk := Cards.rarity_mark(String(c.cid))
			var mr := Rect2(L.snap(Vector2(tl_p.x + 3.0, a.position.y + hs.y - 54.0)), Vector2(21, 21))
			if a.named:
				# 名前の帯があるので、レアリティはコストの下へ。色の紋がそこにある箱では右上の角へ（隠れていれば、見えている所へ寄せる）
				mr = Rect2(L.snap(tl_p + Vector2(3.0, 28.0) * a.scale.x), Vector2(21, 21)) if not _colored() else Rect2(L.snap(Vector2(a.position.x + hs.x - clampf(float(a.cover), 0.0, hs.x) - 24.0, tl_p.y + 3.0)), Vector2(21, 21))
			elif _colored():
				# 紋が左の列に入るので、レアリティは紋の右どなりへ（言葉の小札を隠さない）
				mr = Rect2(L.snap(tl_p + Vector2(27.0, 33.0) * a.scale.x), Vector2(18, 21))
			if not pop.intersects(mr):
				L.stair(ci, mr, 3.0, 1, L.INK2)
				L.tc(ci, L.f_head, mr.get_center(), mk, 16, L.BONE)
		# もらった札：右上の角に折り返しの印（形）
		if bool(c.get("got", false)) and int(c.own) == vs:
			var q: Vector2 = L.snap(Vector2(a.position.x + hs.x - 3.0, tl_p.y + 3.0))
			if a.named and _colored() and Cards.has_rarity():      # 右上の角にはレアリティの印があるので、角の外がわに出す
				q += Vector2(6.0, -6.0)
			for j in 4:
				ci.draw_rect(Rect2(q.x - 15.0 + j * 3.0, q.y, 15.0 - j * 3.0, 3.0), L.BONE)
				ci.draw_rect(Rect2(q.x - 3.0, q.y + j * 3.0, 3.0, 3.0), L.BONE)
		# 「欲しい」の印
		var w: Array = build.wants(u)
		if String(c.at) == "show" and not w.is_empty():
			if int(c.own) == vs:
				# だれが欲しいかは向きで（名前を3字で切ると「ボッ…」のように、どちらの人か分からない）。2行の名前に掛からないよう、札の下へ出す
				L.col_tag(ci, Vector2(a.position.x, a.position.y + hs.y + (15.0 if a.named else 3.0)), ("← " if w.has(_lft()) else "") + "欲しい" + (" →" if w.has(_rgt()) else ""), 16, L.C_ALLY)
			elif w.has(vs):
				L.col_tag(ci, Vector2(a.position.x, a.position.y + hs.y + (9.0 if a.named else 3.0)), "欲しい", 16, L.C_ACT)
	# 引っぱっている札の行き先
	if _drag_key != "":
		var d := _drop_at(_mouse)
		var u2 := _uid(_drag_key)
		if not d.is_empty() and u2 >= 0:
			var ok: bool = build.can_put(my_seat, u2, String(d.to), int(d.with))
			var lab: String = {"deck": "山へ", "hand": "手元へ", "show": "見せ札へ", "box": "箱へ"}[String(d.to)]
			L.col_tag(ci, _mouse + Vector2(0, -84), lab if ok else _put_why(u2, String(d.to), int(d.with)).substr(0, 18), 16, L.C_ACT if ok else L.C_ATK)
	# ボットのひとこと（その人の柱の見出しのそば）
	if _bubble.has("charm"):
		_draw_charm_say(ci)
	elif not _bubble.is_empty() and Swap.is_neighbor(int(_bubble.seat), vs):
		var bx := _col_x(int(_bubble.seat)) + COL_W * 0.5
		var r: Rect2 = L.col_tag(ci, Vector2(bx, 633.0 - 96.0), "「%s」" % String(_bubble.text), 32, L.BONE)
		ci.draw_rect(Rect2(bx - 6.0, r.end.y, 12.0, 6.0), L.BONE)
	var bs := _btns()
	for i in bs.size():
		var bh: bool = _can_act() and (bs[i].rect as Rect2).has_point(_mouse)
		if bs[i].has("rest"):
			_draw_rest_btn(ci, bs[i], bh)
		elif bs[i].has("hand"):
			row.draw_btn(ci, bs[i], bh)
		else:
			_draw_btn(ci, bs[i], bh)
	_draw_ch_fly(ci)
	_draw_ch_detail(ci)
	if _help and not _done:
		_draw_help(ci)
	if not _done and build.ready_n() == 4:
		var rr := Rect2(L.snap(Vector2(960.0 - 300.0, 450.0)), Vector2(600, 150))
		L.frame_box(ci, rr, 3.0, 3, L.INK2)
		L.stair_frame(ci, rr.grow(6.0), 3.0, 3, L.C_ACT)
		L.tc_bold(ci, L.f_head, rr.get_center(), "4人そろった。1戦目へ", 32, L.BONE)
	if _done:
		var r2 := Rect2(L.snap(Vector2(960.0 - 360.0, 432.0)), Vector2(720, 216))
		L.dither_rect(ci, Rect2(-position, table.sz), 8, L.INK2)
		L.frame_box(ci, r2, 3.0, 3, L.INK2)
		L.stair_frame(ci, r2.grow(6.0), 3.0, 3, L.C_ACT)
		L.tc_bold(ci, L.f_head, Vector2(r2.get_center().x, r2.position.y + 81.0), "山が決まった", 64, L.BONE)
		var sub := "1戦目をはじめる"
		if table.g != null:
			sub = "先に動くのは %s" % ("あなたたち" if int(table.g.s.first) == 0 else "敵チーム")
		L.tc(ci, L.f_body, Vector2(r2.get_center().x, r2.position.y + 162.0), sub, 32, L.BONE)


## たたんだ「使わない色」：余りの枚数と、色ごとの紋・枚数。押すと開く／たたむ。
func _draw_rest_btn(ci: CanvasItem, b: Dictionary, hov: bool) -> void:
	var L = look
	var r: Rect2 = b.rect
	L.stair(ci, r, 3.0, 1, L.INK2)
	L.stair_frame(ci, r, 3.0, 1, L.BONE if hov or _rest_open else L.BONE_SOFT)
	var y := r.get_center().y
	if _rest_open:
		L.tc(ci, L.f_head, r.get_center(), "たたむ", 16, L.BONE)
		return
	var rc: Dictionary = b.rest
	var total := 0
	for c in rc:
		total += int(rc[c])
	L.tl(ci, L.f_head, Vector2(r.position.x + 12.0, y), "余り %d" % total, 16, L.BONE if hov else L.BONE_SOFT)
	var x := r.position.x + 90.0
	for c in Colors.ORDER:
		if rc.has(c):
			L.color_tile(ci, Vector2(x + 12.0, y), c, 24.0, 3.0, 16, true)
			L.pnum(ci, Vector2(x + 42.0, y), str(rc[c]), 2.0, L.BONE_SOFT)
			x += 63.0
	L.tc(ci, L.f_head, Vector2(r.end.x - 18.0, y), "▼", 16, L.BONE if hov else L.BONE_SOFT)


## 開封：めくったレアの下に「★ レア」、神話は大きく「☀ 神話」と光の筋。
func _draw_rare_tags() -> void:
	if not Cards.has_rarity():
		return
	var L = look
	for i in rev.size():
		if stage.star == i:
			continue
		var cid := String(rev[i])
		var p := _rev_pos(i, rev.size())
		if _omen.has(i):
			var o: Dictionary = _omen[i]
			BloodView.omen(top, p, float(o.t), float(o.t2), bool(o.full), float(o.out))
		elif i == _myth_i:
			_draw_rays(top, p, minf(1.0, _myth_t / 0.8) if not bool(rev_up[i]) else maxf(0.35, 1.0 - _myth_t * 0.4))
		if bool(rev_up[i]) and Cards.is_rare(cid):
			var myth := Cards.rarity(cid) == "M"
			L.col_tag(top, Vector2(p.x, p.y + roundf(REV_W * 0.7) + (36.0 if myth else 24.0)), "%s %s" % [Cards.rarity_mark(cid), Cards.rarity_name(cid)], 32 if myth else 16, L.BONE)


func _tag_drop(cid: String) -> float:
	return 0.0 if not Cards.has_rarity() or not Cards.is_rare(cid) else (54.0 if Cards.rarity(cid) == "M" else 30.0)


func _words_aside() -> bool:
	return _ch_on()


# ================================================================ チャーム（決まりは charm.gd・絵と板は charm_view.gd）
## 開封：袋から1つずつ出て、下の棚に収まる（左＝自分用・右＝相方用）。開け終えたら、山の板の所に「2つを選ぶ板」を開く。
## 選んだ2つは山の見出しに大きく、両どなりの2つは柱の見出しに小さく。触れると、合う札だけが明るく残る。
const CH_SHELF_Y := 666.0                       # 開封の棚の見出し
const CH_BOARD := Rect2(474, 117, 972, 378)     # 選ぶ板（山の板と同じ所）
const CH_GO := Rect2(1236, 129, 195, 51)

var ch_lay: Node2D                 # 選ぶ板の層（札の上・触れた札の見本の下）
var _ch_board := false             # 選ぶ板を開いている
var _ch_once := false              # もう一度は開いた（開け終えたときに、ひとりでに開くのは1回だけ）
var _ch_hover: Dictionary = {}     # 触れているチャーム {seat, id, k, rect, row}
var _ch_wait: Dictionary = {}      # 開けたが、まだ棚に収まっていない（id → true）
var _ch_show: Dictionary = {}      # 袋から出て、大きく見せている {id, t}
var _ch_fly: Array = []            # 飛んでいる絵 [{id, from, to, s0, s1, t, dur, land}]
var _ch_pop: Dictionary = {}       # 着いた・替わった所の弾み（"席:id" → 残りの秒）


func _ch_on() -> bool:
	return build != null and build.charm_mode() > 0


## 相方チャームのガチャを回している間。
func _lot_on() -> bool:
	return mate != null and mate.lot_on()


func _redraw() -> void:
	super()
	if ch_lay != null:
		ch_lay.queue_redraw()


## 棚に並んでいるチャーム（開けた順）。
func _ch_list(mate: bool) -> Array:
	return build.charms_of(vs).filter(func(id): return Charm.for_mate(String(id)) == mate and not _ch_wait.has(String(id)))


func _ch_row_rect(open: bool, side: int, i: int) -> Rect2:
	if open:
		return Rect2(36.0 if side == 0 else 1158.0, CH_SHELF_Y + 18.0 + i * 78.0, 726.0, 75.0)
	return Rect2(486.0 + side * 480.0, CH_BOARD.position.y + 96.0 + i * 93.0, 468.0, 90.0)


## 並んでいる行 [{seat, id, rect, k, row}]：開封の棚か、選ぶ板。
func _ch_rows() -> Array:
	var out: Array = []
	if mate != null:
		return mate.boxes()
	if not _ch_on() or _done or not (_ch_board or _scene() == "open"):
		return out
	for side in 2:
		var l := _ch_list(side == 1)
		for i in l.size():
			out.append({"seat": vs, "id": String(l[i]), "rect": _ch_row_rect(not _ch_board, side, i), "k": -1, "row": true})
	return out


## 選んだチャームの札 [{seat, id, rect, k, row, big}]：山の見出し（自分）と、両どなりの柱の見出し。
func _ch_plaques() -> Array:
	var out: Array = []
	if not _ch_on() or _done or _scene() != "swap":
		return out
	if mate != null:
		return mate.plaques()
	for p in ([] if _ch_board else [vs]) + [_lft(), _rgt()]:
		var big: bool = p == vs and not _colored()
		for k in 2:
			var r := Rect2(738.0 + k * 210.0, 123.0, 204.0, 105.0)
			if not big:
				r = Rect2((966.0 if p == vs else _col_x(int(p)) + 222.0) + k * 96.0, 123.0, 90.0, 75.0)
			out.append({"seat": int(p), "id": String(build.pick_of(int(p))[k]), "rect": r, "k": k, "row": false, "big": big})
	return out


func _ch_at(q: Vector2) -> Dictionary:
	if _scene() == "open" and stage.star >= 0:
		return {}      # レアが中央に出て、棚が幕の下にある間
	for e in _ch_rows() + _ch_plaques():
		if (e.rect as Rect2).has_point(q):
			return e
	return {}


## 触れているチャームがあれば、その組だけを明るく残す（build_view の「この箱のことば」の絞りこみと同じしくみ）。
func _filter() -> String:
	var id := String(_ch_hover.get("id", ""))
	return "c:" + id if id != "" else super()


var _dim_mine := true      # いま明るさを決めている札は、自分の札か（双子は、持ち主で答えが変わる）


func _dim_of(t: Dictionary) -> float:
	_dim_mine = int(t.get("own", vs)) == vs
	var d := super(t)
	_dim_mine = true
	return d


func _match(cid: String, id: String) -> bool:
	return build.suits(id.substr(2), cid, vs, _dim_mine) if id.begins_with("c:") else super(cid, id)


func _update_hover() -> void:
	var was := _ch_hover
	_ch_hover = _ch_at(_mouse) if _ch_on() and _drag_key == "" else {}
	if String(was.get("id", "")) != String(_ch_hover.get("id", "")) or was.get("rect") != _ch_hover.get("rect"):
		_refresh_dim()
		if String(_ch_hover.get("id", "")) != "":
			table.sfx.play("pick", -12.0)
		_redraw()
	super()


func _card_at(q: Vector2) -> String:
	if _ch_board and CH_BOARD.has_point(q):
		return ""
	return super(q)


func _rehover() -> void:
	if _ch_board and CH_BOARD.has_point(_mouse):
		_set_hover("")
		return
	super()


## 手元の大きい札は、ホイールを1つ回すと1枚送る（指で払うパッドでは、速くなりすぎないように間をあける）。
var _wheel_ms := 0


func wheel(p: Vector2, dir: float) -> void:
	if not row.on() or _scene() != "swap" or _done:
		super(p, dir)
		return
	_mouse = p - position
	var now := Time.get_ticks_msec()
	if not row.R.has_point(_mouse) or _drag_key != "" or now - _wheel_ms < 26:
		return
	_wheel_ms = now
	row.step(1 if dir > 0.0 else -1)


func key(k: int) -> bool:
	if k in [KEY_LEFT, KEY_RIGHT] and not _done and not _ch_board and _scene() == "swap" and row.on() and _drag_key == "":
		row.step(1 if k == KEY_RIGHT else -1)
		return true
	if k == KEY_ESCAPE and _ch_board and not _done and not _help and _drag_key == "" and _can_act() and build.charm_ok(my_seat):
		_close_board()
		return true
	return super(k)


# ---------------------------------------------------------------- 選ぶ
## まだ選んでいない物（一言。そろっていれば ""）。
func _ch_missing() -> String:
	if not _ch_on() or build.charm_ok(my_seat):
		return ""
	var now: Array = build.pick_of(my_seat)
	if build.charm_mode() == 2:
		return "チャームを2つ選ぶ" if now == ["", ""] else "チャームをもう1つ選ぶ"
	if now == ["", ""]:
		return "自分用と相方用を1つずつ選ぶ"
	return "自分用を1つ選ぶ" if String(now[0]) == "" else "相方用を1つ選ぶ"


func _press_charm(e: Dictionary) -> void:
	if not _can_act() or mate != null:      # 相方チャームは、ガチャで出た1つ（選び直せない）
		return
	if not bool(e.row):
		if int(e.seat) != my_seat:
			return
		if build.is_retune():
			table.sfx.play("deny", -6.0)
			table._toast("チャームは1戦目のまま。組み直せるのは山だけ")
			return
		_open_board()
		return
	var id := String(e.id)
	var on: bool = not build.pick_of(my_seat).has(id)
	if not on and build.charm_mode() == 1:
		table.sfx.play("pick", -8.0)      # 1つずつの決まり：同じ側のほかの物を押すと入れ替わる
		return
	if not build.can_charm(my_seat, id, on):
		table.sfx.play("deny", -6.0)
		if on and build.charm_mode() == 2:
			table._toast("2つまで。先に、選んだ1つを押して外す")
		return
	act.emit({"k": "charm", "seat": my_seat, "id": id, "on": on})


func _on_charm(e: Dictionary) -> void:
	var p := int(e.seat)
	if p != vs and not Swap.is_neighbor(p, vs):
		return
	if bool(e.on):
		_ch_pop["%d:%s" % [p, String(e.id)]] = 0.22
	if p == vs:
		table.sfx.play("stamp", -2.0 if bool(e.on) else -9.0)
	elif bool(e.on):
		table.sfx.play("slide", -8.0)
		if e.has("say"):
			_bubble = {"seat": p, "text": String(e.say), "t": 4.0, "charm": true}
			table.sfx.play("bell", -8.0)


func _open_board() -> void:
	_ch_board = true
	_ch_once = true
	_ch_fly.clear()
	_ch_wait.clear()
	_ch_show = {}
	_set_hover("")
	table.sfx.play("slide", -4.0)
	_update_hover()
	_redraw()


## 板を閉じる：選んだ2つの絵が、行から山の見出しへ飛ぶ。
func _close_board() -> void:
	if not _ch_board:
		return
	var from := {}
	for e in _ch_rows():
		from[String(e.id)] = Vector2((e.rect as Rect2).position.x + 48.0, (e.rect as Rect2).get_center().y)
	_ch_board = false
	if not table.instant:
		for e in _ch_plaques():
			if int(e.seat) == vs and from.has(String(e.id)):
				_ch_fly.append({"id": String(e.id), "from": from[String(e.id)], "to": _plaque_c(e), "s0": 0.667, "s1": 1.0 if bool(e.big) else 0.5, "t": 0.0, "dur": 0.26, "land": false})
	table.sfx.play("place", -2.0)
	_update_hover()
	_sync(0.2)


# ---------------------------------------------------------------- 袋から出る
func _charm_out(id: String) -> void:
	_ch_show = {"id": id, "t": 0.0}
	table.sfx.play("armor", -4.0)
	table.sfx.play("bell", -8.0)
	_redraw()


## 見せ終えた：棚の空いている行へ飛ぶ。
func _charm_go() -> void:
	if _ch_show.is_empty():
		return
	var id := String(_ch_show.id)
	_ch_show = {}
	var side := int(Charm.for_mate(id))
	var r := _ch_row_rect(true, side, _ch_list(side == 1).size())
	_ch_fly.append({"id": id, "from": _show_c(), "to": Vector2(r.position.x + 48.0, r.get_center().y), "s0": 3.0, "s1": 0.667, "t": 0.0, "dur": 0.34, "land": true})
	table.sfx.play("slide", -6.0)
	_redraw()


func _charm_land(id: String) -> void:
	_ch_wait.erase(id)
	_ch_pop["%d:%s" % [vs, id]] = 0.22
	table.sfx.play("place", -5.0)
	_redraw()


## 見せている間に押した：すぐ棚へ送って、札を配る。
func _charm_skip() -> void:
	if float(_ch_show.t) < 0.2:
		return
	if _rev_tw != null and _rev_tw.is_valid():
		_rev_tw.kill()
	_charm_go()
	var tw := create_tween()
	_rev_tw = tw
	tw.tween_callback(_deal_rev)
	tw.tween_interval(_od(0.6))
	_rev_rest(tw, false)


func _ch_step(delta: float) -> void:
	if not _ch_on():
		return
	var dt: float = delta * float(table.speed)
	if not _ch_once and mate == null and _scene() == "swap" and _can_act() and not build.is_retune():
		_open_board()
	if not _ch_show.is_empty():
		_ch_show.t = float(_ch_show.t) + dt
		top.queue_redraw()
	if not _ch_fly.is_empty():
		for f in _ch_fly.duplicate():
			f.t = float(f.t) + dt
			if float(f.t) >= float(f.dur):
				_ch_fly.erase(f)
				if bool(f.land):
					_charm_land(String(f.id))
				_redraw()
		top.queue_redraw()
	for k in _ch_pop.keys():
		_ch_pop[k] = float(_ch_pop[k]) - dt
		if float(_ch_pop[k]) <= 0.0:
			_ch_pop.erase(k)
			_redraw()


# ---------------------------------------------------------------- 数える
## いま見えている自分の札（開封の間は、表になった物だけ）。
func _ch_cards() -> Array:
	if _scene() != "open":
		return build.cids_of(build.uids(vs))
	var out := _tray_cards()
	for i in rev.size():
		if i < rev_up.size() and bool(rev_up[i]):
			out.append(String(rev[i]))
	return out


func _fit_n(id: String, cids: Array) -> int:
	return build.fit_n(id, cids)


## 山の見出しの1行：自分用は山に何枚入ったか、相方用は人に渡せる札が何枚あるか。
func _plaque_note(id: String) -> String:
	if not Charm.for_mate(id):
		return "山に %d枚" % _fit_n(id, build.deck(vs))
	var free: Array = build.uids(vs).filter(func(u): return String(build.card(int(u)).at) != "deck" and not bool(build.card(int(u)).get("got", false)))
	return "%s %d枚" % ["渡す" if U.up else "渡せる", _fit_n(id, build.cids_of(free))]


# ---------------------------------------------------------------- 描く
func _pack_note() -> String:
	return super() if not _ch_on() or mate != null else "%d 枚とチャーム1つ" % int(build.cfg.pack)


func _ch_head(ci: CanvasItem, p: Vector2, mate: bool, more: String) -> void:
	var tr: Rect2 = CharmView.tag_as(look, ci, p, "相方用" if mate else "自分用", not mate)
	look.tl(ci, look.f_body, Vector2(tr.end.x + 12.0, p.y), ("相方が出す札に効く" if mate else "自分が出す札に効く") + ("" if U.up else more), 16, look.BONE_SOFT)      # スマホは字が大きいので、前半だけ


func _row_st(e: Dictionary, cids: Array) -> Dictionary:
	var id := String(e.id)
	return {"pick": build.pick_of(vs).has(id), "hov": String(_ch_hover.get("id", "")) == id and bool(_ch_hover.get("row", false)), "n": _fit_n(id, cids)}


## 開封の棚。
func _draw_shelf() -> void:
	if mate != null:
		mate.draw_shelf(self)
		return
	var cids := _ch_cards()
	for side in 2:
		_ch_head(self, Vector2(36.0 if side == 0 else 1158.0, CH_SHELF_Y), side == 1, "")
		for i in range(_ch_list(side == 1).size(), 3):
			CharmView.hole(look, self, _ch_row_rect(true, side, i), "")
	for e in _ch_rows():
		var r: Rect2 = e.rect
		if float(_ch_pop.get("%d:%s" % [vs, String(e.id)], 0.0)) > 0.1:
			r = r.grow(3.0)
		CharmView.row(look, self, r, String(e.id), _row_st(e, cids))


## 袋から出たチャーム：真ん中に大きく。
func _show_c() -> Vector2:
	return STAGE_C + Vector2(0, -93)


func _draw_charm_show(ci: CanvasItem) -> void:
	if _ch_show.is_empty():
		return
	var L = look
	var t := float(_ch_show.t)
	var id := String(_ch_show.id)
	var c := _show_c()
	var k := minf(1.0, t / 0.45)
	if k < 1.0:
		for j in 2:
			var h := roundf((96.0 + 150.0 * k * (1.0 + j * 0.35)) / 3.0) * 3.0
			L.stair_frame(ci, Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0), 3.0, 3, Color(L.BONE, (1.0 - k) * (0.8 - j * 0.4)))
	CharmView.pic(L, ci, id, c, 96, 1.5 if t < 0.05 else (2.5 if t < 0.1 else (3.25 if t < 0.17 else 3.0)))
	if t < 0.1:
		return
	var nm := Charm.name_of(id)
	var kd := "相方用" if Charm.for_mate(id) else "自分用"
	var w1: float = L.U.tsize(L.f_head, kd, 32).x + 18.0
	var w2: float = L.U.tsize(L.f_head, nm, 64).x + 4.0
	var x := roundf(c.x - (w1 + 24.0 + w2) * 0.5)
	CharmView.tag_as(L, ci, Vector2(x, c.y + 195.0), kd, not Charm.for_mate(id), 32)
	L.tl_bold(ci, L.f_head, Vector2(x + w1 + 24.0, c.y + 195.0), nm, 64, L.BONE)
	var y := c.y + 261.0
	for e in [["表のとき", Charm.line_up(id)], ["使うと", Charm.line_use(id)]]:
		var lw: float = L.U.tsize(L.f_body, String(e[0]), 32).x + 24.0
		var tw: float = L.U.tsize(L.f_body, String(e[1]), 32).x
		var x0 := roundf(c.x - (lw + tw) * 0.5)
		L.tl(ci, L.f_body, Vector2(x0, y), String(e[0]), 32, L.BONE_SOFT)
		L.tl(ci, L.f_body, Vector2(x0 + lw, y), String(e[1]), 32, L.BONE)
		y += 45.0


func _draw_ch_fly(ci: CanvasItem) -> void:
	for f in _ch_fly:
		var k := clampf(float(f.t) / float(f.dur), 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		var p: Vector2 = (f.from as Vector2).lerp(f.to, k) + Vector2(0, -90.0 * k * (1.0 - k) * 4.0 * 0.4)
		CharmView.pic(look, ci, String(f.id), p, 96, lerpf(float(f.s0), float(f.s1), k))


## 2つを選ぶ板（山の板の所。札より上・触れた札の見本より下）。
func _draw_ch_board() -> void:
	if not _ch_board or table == null or build == null or look == null or _done or _scene() != "swap":
		return
	U.up = table.ph != null
	var L = look
	var ci: CanvasItem = ch_lay
	L.stair(ci, CH_BOARD, 3.0, 2, L.INK)
	if L.plate_kind == "frame":
		L._iron(ci, CH_BOARD.grow(3.0), "R", 1.0)
	else:
		L.stair_frame(ci, CH_BOARD, 3.0, 2, L.C_ACT)
	L.tl_bold(ci, L.f_head, Vector2(492.0, 153.0), "チャームを2つ選ぶ", 32, L.BONE)
	var x := 780.0 if U.up else 804.0
	L.tl(ci, L.f_body, Vector2(x, 143.0 - (3.0 if U.up else 0.0)), "試合では、1手番にチームで1回だけ使える。", 16, L.BONE_SOFT)
	L.tl(ci, L.f_body, Vector2(x, 164.0), "使うと裏返って、もう1つが表になる。", 16, L.BONE_SOFT)
	_ch_head(ci, Vector2(489.0, 195.0), false, "。山に入れたい札を決める")
	_ch_head(ci, Vector2(969.0, 195.0), true, "。渡したい札を決める")
	var cids := _ch_cards()
	for e in _ch_rows():
		var st := _row_st(e, cids)
		st["two"] = true
		var r: Rect2 = e.rect
		if float(_ch_pop.get("%d:%s" % [vs, String(e.id)], 0.0)) > 0.1:
			r = r.grow(3.0)
		CharmView.row(L, ci, r, String(e.id), st)
	U.up = false


func _plaque_c(e: Dictionary) -> Vector2:
	var r: Rect2 = e.rect
	return Vector2(r.position.x + 51.0, r.get_center().y) if bool(e.big) else Vector2(r.get_center().x, r.position.y + 25.0)


func _draw_plaque(e: Dictionary) -> void:
	var L = look
	if mate != null:
		mate.draw_plaque(self, e)
		return
	var r: Rect2 = e.rect
	var id := String(e.id)
	var hov: bool = _ch_hover.get("rect") == r
	if id == "":
		CharmView.hole(L, self, r.grow(-3.0), "まだ")
		return
	if float(_ch_pop.get("%d:%s" % [int(e.seat), id], 0.0)) > 0.1:
		r = r.grow(3.0)
	var flying := _ch_fly.any(func(f): return String(f.id) == id) and int(e.seat) == vs
	if bool(e.big):
		CharmView.slot(L, self, r, false, hov)
		if not flying:
			CharmView.pic(L, self, id, _plaque_c(e), 48, 2.0)
		var x := (e.rect as Rect2).position.x + 102.0
		var y := (e.rect as Rect2).position.y
		CharmView.kind_tag(L, self, Vector2(x, y + 24.0), id)
		L.tl_bold(self, L.f_head, Vector2(x, y + 54.0), Charm.name_of(id), 32, L.BONE)
		L.tl(self, L.f_body, Vector2(x, y + 84.0), _plaque_note(id), 16, L.BONE_SOFT)
		return
	if hov:
		L.stair_frame(self, r.grow(3.0), 3.0, 1, L.BONE)
	if not flying:
		CharmView.pic(L, self, id, _plaque_c(e), 24, 2.0)
	var nm := Charm.name_of(id)
	CharmView.tag_as(L, self, Vector2(r.get_center().x - (L.tw16(nm) + 18.0) * 0.5, r.end.y - 13.0), nm, not Charm.for_mate(id))


## 山の見出しの札に触れている間：コストの図の所に、力を2つ。
func _draw_charm_lines(p: Vector2, id: String) -> void:
	var L = look
	L.tl(self, L.f_body, p, "表のとき", 16, L.BONE_SOFT)
	L.tl(self, L.f_body, p + Vector2(0, 20), Charm.line_up(id), 16, L.BONE)
	L.tl(self, L.f_body, p + Vector2(0, 46), "使うと", 16, L.BONE_SOFT)
	var y := 66.0
	for t in L.wrap_nice(L.f_body, 16, Charm.line_use(id), CURVE_W + 6.0).slice(0, 2):
		L.tl(self, L.f_body, p + Vector2(0, y), String(t), 16, L.BONE)
		y += 20.0


## 小さい札の右下（体力の上）に、選んだチャームに合う印。人の札には、自分用の印だけ（欲しい札の目印）。
func _draw_ch_marks(ci: CanvasItem, a, c: Dictionary, hs: Vector2, pop: Rect2) -> void:
	if mate != null:
		mate.draw_marks(ci, a, String(c.cid), hs, pop, int(c.own) == vs)
		return
	var card: Dictionary = Cards.get_card(String(c.cid))
	var x: float = a.position.x + hs.x - clampf(float(a.cover), 0.0, hs.x) * a.scale.x - 18.0
	var y: float = a.position.y + hs.y - 48.0
	for id in build.pick_of(vs):
		if String(id) == "" or not Charm.fits(String(id), card) or (int(c.own) != vs and Charm.for_mate(String(id))):
			continue
		if not pop.intersects(Rect2(x - 15.0, y - 15.0, 30.0, 30.0)):
			CharmView.mark(look, ci, Vector2(x, y), String(id))
		y -= 30.0


## 両どなりのチャームに触れている間：柱のわきに説明の板。
func _draw_ch_detail(ci: CanvasItem) -> void:
	if mate != null:
		mate.draw_detail(ci)
		return
	var p := int(_ch_hover.get("seat", vs))
	var id := String(_ch_hover.get("id", ""))
	if p == vs or id == "" or _done:
		return
	var first := p == _lft()
	var nm: String = look.clip_chars(_who(p), 6)
	var foot := "%sで組むとき、あなたの札に効く。合う札を山に入れておくと強い。" % ("1戦目" if first else "2戦目")
	if not Charm.for_mate(id):
		foot = "%sが集めている札。渡すと喜ばれる。" % nm
	CharmView.detail(look, ci, Vector2(LX + COL_W + 21.0 if first else RX - 21.0 - 372.0, 120.0), 372.0, id, "あなた" if Charm.for_mate(id) else nm, "%sのチャーム" % nm, foot)


## ボットがチャームを替えたときのひとこと（柱の見出しの下）。
func _draw_charm_say(ci: CanvasItem) -> void:
	var L = look
	var x0 := _col_x(int(_bubble.seat))
	var rows: Array = L.wrap_nice(L.f_head, 32, String(_bubble.text), COL_W - 72.0)
	var h := rows.size() * 39.0 + 21.0
	var r := Rect2(x0 + 18.0, 216.0, COL_W - 36.0, h)
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.stair(ci, r, 3.0, 2, L.BONE)
	ci.draw_rect(Rect2(x0 + 354.0, r.position.y - 9.0, 18.0, 9.0), L.BONE)
	ci.draw_rect(Rect2(x0 + 360.0, r.position.y - 15.0, 6.0, 6.0), L.BONE)
	for i in rows.size():
		L.tc(ci, L.f_head, Vector2(r.get_center().x, r.position.y + 30.0 + i * 39.0), String(rows[i]), 32, L.INK2)
