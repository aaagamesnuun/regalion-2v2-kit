extends Node2D
## ホーム。スマホのホーム（phone.gd）と同じ考え方：
## いまの箱と、選んだ山の顔の札5枚が主役。山を選ぶ → はじめる。二番勝負・みんなで遊ぶ・ほかの箱は右の3つ。
## 19 のパターンと作り方を選ぶ画面（menu_view.gd の並び）は「ほかの箱・作り方」の奥。LAB「ホームの形」で、前の形に戻せる。
## ボタンは卓の ui_btns（"home" の印つき。描くのは draw_btn）、札はここが持つ。

const Cards = preload("cards.gd")
const PoolVer = preload("pool_ver.gd")
const Patterns = preload("patterns.gd")
const Lab = preload("lab.gd")
const Shelf = preload("shelf_view.gd")
const Power = preload("power_view.gd")
const Duo = preload("duo_view.gd")
const SetRow = preload("set_row.gd")
const Charm = preload("charm.gd")
const Charm3D = preload("charm3d.gd")
const MateView = preload("mate_view.gd")
const CoinTip = preload("coin_tip.gd")
const CardActor = preload("res://src/battle/card_actor.gd")
const U = preload("res://src/battle/util.gd")
const RANK := {"M": 4, "R": 3, "U": 2, "C": 1}
const W := 204.0              # 両わきの札。まんなかの1枚は、開いた札の大きさ（文も読める）
const PITCH := 156.0
const ARC := [30.0, 12.0, 0.0, 12.0, 30.0]
const HERO := Rect2(132, 144, 1656, 531)
const COIN_R := 25.0          # 「チャームの試作」：言葉の代わりに、台に入っている丸い札を全部見せる（たての1列が1つの組：コスト・数字・枚数・文）

var t
var look
var picking := false          # 「ほかの箱・作り方」を開いている（menu_view.gd の画面）
var tiles: Array = []         # [{a, x, y, d（配られるまでの待ち）}]
var hot := -1
var _key := ""
var row                       # 弾選び（set_row.gd）
var coins: Node2D             # 丸い札の層（油絵の絵なので、なめらかに縮めて描く）
var tip                       # 触れている丸い札の説明（coin_tip.gd）


static func reg() -> void:
	Lab.reg_pick("home", "ホームの形", "new", ["new", "list"], "見た目", ["箱と山を大きく", "パターンの一覧（前の形）"])
	SetRow.reg()


func setup(table) -> void:
	t = table
	look = t.look
	z_index = 73          # 卓のボタン（lay_over）より上、重ねる画面（105〜110）より下
	visible = false
	row = SetRow.new()
	add_child(row)
	row.setup(self)
	coins = Node2D.new()
	Charm3D.soft(coins)
	coins.visible = false
	coins.draw.connect(func():
		var ids := _coin_ids()
		for i in ids.size():
			Charm3D.coin(coins, ids[i], _coin_c(i, ids.size()), COIN_R * (1.12 if tip.id == String(ids[i]) else 1.0)))
	add_child(coins)
	tip = CoinTip.new()
	tip.z_index = 8           # 顔の札より上
	add_child(tip)
	tip.setup(look, func(): return visible and _has_coins())


## いまホームを出しているか（スマホは phone.gd が自分の形を持つ）。
func on() -> bool:
	return t != null and t.ph == null and String(t.phase) == "title" and not picking and String(Lab.val("home", "new")) == "new"


func open_list() -> void:
	picking = true
	t.menu.refresh()
	_sync()


func back() -> void:
	picking = false
	_sync()


func _sync() -> void:
	t._ui_key = ""
	t.menu.queue_redraw()
	t.lay_over.queue_redraw()


func _o() -> Vector2:
	return Vector2(roundf((float(t.sz.x) - 1920.0) * 0.5), roundf((float(t.sz.y) - 1080.0) * 0.5))


# ================================================================ ボタン（卓の ui_btns に足す）
func ui() -> void:
	var o := _o()
	_btn(Rect2(o.x + 1059, o.y + 60, 129, 42), "遊び方", "", "", KEY_H)
	_btn(Rect2(o.x + 1200, o.y + 60, 99, 42), "LAB", "", "", KEY_NONE, t.lab_open)
	_btn(Rect2(o.x + 1311, o.y + 60, 150, 42), "BGM：あり" if t.bgm_on else "BGM：なし", "", "", KEY_B)
	t.juke.ui(Rect2(o.x + 1311, o.y + 105, 150, 30), true)
	_btn(Rect2(o.x + 1473, o.y + 60, 216, 42), "時間制限：なし" if t.turn_limit <= 0 else "時間制限：%d秒" % t.turn_limit, "", "", KEY_G)
	_btn(Rect2(o.x + 1701, o.y + 60, 87, 42), "ルール", "", "", KEY_NONE, t.room_opt_open)
	_btn(Rect2(o.x + 180, o.y + 597, 192, 42), "この箱のことば", "", "", KEY_NONE, func(): t.menu.words_open(t.pattern, false, t.build_mode))
	if t.book != null and Shelf.has_book():
		_btn(Rect2(o.x + 384, o.y + 597, 156, 42), "札を眺める", "", "", KEY_NONE, t.book.open)
	for i in SetRow.SETS.size():
		_btn(Rect2(o.x + 702 + i * 84, o.y + 39, 72, 84), String(SetRow.SETS[i].name), "", "", KEY_NONE, row.go.bind(i))
		t.ui_btns[-1]["set"] = i
	for g in [-1, 1]:
		_btn(Rect2(o.x + (789 if g < 0 else 1731), o.y + 360, 36, 84), "前の弾" if g < 0 else "次の弾", "", "", KEY_NONE, row.step.bind(g))
		t.ui_btns[-1]["arrow"] = g
	var builds: Array = Patterns.builds_of(t.pattern)
	var x := o.x + 132.0
	var y := o.y + 732.0
	var h := 216.0
	if builds.has("preset"):
		var ps: Array = Cards.presets()
		var w := roundf((810.0 - 18.0 * (ps.size() - 1)) / maxi(1, ps.size()) / 3.0) * 3.0
		for i in ps.size():
			var k := String(ps[i])
			_btn(Rect2(x + i * (w + 18.0), y, w, h), Cards.preset_name(k), Cards.preset_note(k), "on" if k == t.menu.deck() else "tab", KEY_NONE, _deck.bind(k))
			t.ui_btns[-1]["keycap"] = str(i + 1)
			t.ui_btns[-1]["deck"] = k
		_btn(Rect2(o.x + 966, y, 408, h), "はじめる", "二人分を動かして、敵のボットと対戦" if Duo.want() else "ボット3人と、すぐ対戦", "cta", KEY_NONE, start)
	else:
		_btn(Rect2(x, y, 1242, h), "はじめる", String(t.BUILD_NAME[String(builds[0])]) + "から", "cta", KEY_NONE, start)
	_btn(Rect2(o.x + 966, o.y + 687, 408, 36), "相方：自分で動かす（時間制限なし）" if Duo.want() else "相方：ボットが動かす", "", "on" if Duo.want() else "", KEY_NONE, _mate)
	var rx := o.x + 1398.0
	if builds.has("swap") and builds.has("preset"):
		_btn(Rect2(rx, y, 390, 64), "二番勝負", "パックを開けて、交換して、2戦", "", KEY_NONE, func(): _go("swap"))
		_btn(Rect2(rx, y + 76, 390, 64), "みんなで遊ぶ", "オンライン・4人まで", "", KEY_O)
		_btn(Rect2(rx, y + 152, 390, 64), "ほかの箱・作り方", "%d のパターンと玉座戦" % Patterns.shown(bool(Lab.val("show_wip", false)), String(t.pattern)).size(), "", KEY_NONE, open_list)
	else:
		_btn(Rect2(rx, y, 390, 102), "みんなで遊ぶ", "オンライン・4人まで", "", KEY_O)
		_btn(Rect2(rx, y + 114, 390, 102), "ほかの箱・作り方", "%d のパターンと玉座戦" % Patterns.shown(bool(Lab.val("show_wip", false)), String(t.pattern)).size(), "", KEY_NONE, open_list)


func _btn(r: Rect2, label: String, sub: String, kind: String, key: int = KEY_NONE, call: Callable = Callable()) -> void:
	t._ui_add(r, label, key, kind, call)
	t.ui_btns[-1]["home"] = sub


func _deck(k: String) -> void:
	t.set_deck_pick(k)
	_sync()


func _mate() -> void:
	t.duo.flip_setting()
	_sync()


func start() -> void:
	var builds: Array = Patterns.builds_of(t.pattern)
	_go("preset" if builds.has("preset") else String(builds[0]))


func _go(mode: String) -> void:
	if String(t.build_mode) != mode:
		t._set_build_mode(mode)
	t.menu_start()


## キー：←→＝弾（set_row.gd）、1・2 と ↑↓＝山、Enter＝はじめる。true＝ここで使った。
func key(k: int) -> bool:
	if picking and k == KEY_ESCAPE and t.ph == null and String(t.phase) == "title" and not t.menu.modal():
		back()
		return true
	if not on():
		return false
	var ps: Array = Cards.presets()
	if k >= KEY_1 and k <= KEY_4:
		if k - KEY_1 < ps.size():
			t.sfx.play("pick")
			_deck(String(ps[k - KEY_1]))
		return true
	if k == KEY_ENTER or k == KEY_KP_ENTER:
		start()
		return true
	if k in [KEY_LEFT, KEY_RIGHT]:
		row.step(1 if k == KEY_RIGHT else -1)
		return true
	if k in [KEY_UP, KEY_DOWN] and Patterns.builds_of(t.pattern).has("preset") and ps.size() > 1:
		t.sfx.play("pick")
		_deck(String(ps[posmod(ps.find(t.menu.deck()) + (1 if k == KEY_DOWN else -1), ps.size())]))
		return true
	return k in [KEY_UP, KEY_DOWN]


# ================================================================ 描く（卓の lay_over から）
func draw_back(ci: CanvasItem) -> void:
	var L = look
	var o := _o()
	ci.draw_rect(Rect2(Vector2.ZERO, t.sz), L.back_col())
	L.tl_bold(ci, L.f_head, o + Vector2(132, 81), "レガリオン　2vs2", 64, L.BONE)
	var r := Rect2(o + HERO.position, HERO.size)
	L.plate(ci, r, L.LINE, "main")
	t.menu._view(t.pattern)
	var d: Dictionary = Patterns.get_def(t.pattern)
	var x := r.position.x + 48.0
	var w := 612.0
	var nm := String(d.name)
	var fs := 128
	while fs > 32 and U.tsize(L.f_head, nm, fs).x > w:
		fs -= 32 if fs > 64 else 16
	L.tl_bold(ci, L.f_head, Vector2(x, r.position.y + 105.0), L.clip_n(nm, fs, w), fs, L.BONE)
	L.tl(ci, L.f_body, Vector2(x + minf(U.tsize(L.f_head, nm, fs).x, w) + 18.0, r.position.y + 135.0), PoolVer.tag(String(d.pool)), 32, L.BONE_SOFT)      # 箱の版（KM0103 など）
	var yy := r.position.y + 204.0
	for row in L.wrap_nice(L.f_body, 32, String(d.get("note", "")), w).slice(0, 2):
		L.tl(ci, L.f_body, Vector2(x, yy), String(row), 32, L.BONE)
		yy += 42.0
	yy = maxf(yy + 12.0, r.position.y + 276.0)
	if _has_coins():
		coins.queue_redraw()
		var ids := _coin_ids()
		for i in ids.size():
			var id := String(ids[i])
			var c := _coin_c(i, ids.size())
			L.tl_bold(ci, L.f_head, c + Vector2(COIN_R + 9.0, -12.0), Charm.name_of(id), 16, L.BONE)
			MateView.plates_as(L, ci, c + Vector2(COIN_R + 9.0, 12.0), id, 2.0)
	else:
		_words(ci, x, yy, w)
	L.tl(ci, L.f_head, Vector2(o.x + 135.0, o.y + 708.0), "あなたの山　相方は、もう片方を持つ" if Patterns.builds_of(t.pattern).has("preset") else "デッキは、はじめてから作る", 16, L.BONE_SOFT)
	L.tc(ci, L.f_body, Vector2(t.sz.x * 0.5, o.y + 1011.0), String(t.version_line), 16, L.BONE_SOFT)


func _has_coins() -> bool:
	return String(t.pattern) == "charm"


func _coin_ids() -> Array:
	return Charm.shown(Charm.mode_in(String(t.pattern), t.cur_room_opts()))


## i 番目の丸い札の真ん中（12種類なら4列×3段、6種類なら3列×2段）
func _coin_c(i: int, n: int) -> Vector2:
	var rows := 3 if n > 6 else 2
	return _o() + HERO.position + Vector2(48.0 + COIN_R + 3.0 + (153.0 if n > 6 else 204.0) * (i / rows), (303.0 if n > 6 else 324.0) + (57.0 if n > 6 else 75.0) * (i % rows))


## その場所の丸い札（名前と力の板も含む）。無ければ -1
func _coin_at(p: Vector2) -> int:
	if not _has_coins():
		return -1
	var n := _coin_ids().size()
	for i in n:
		if Rect2(_coin_c(i, n) - Vector2(COIN_R, 27.0), Vector2(147.0, 54.0)).has_point(p):
			return i
	return -1


func _tip(i: int) -> void:
	if tip.put(String(_coin_ids()[i]) if i >= 0 else "", _o() + Vector2(774.0, 339.0), MateView.DETAIL_W):
		coins.queue_redraw()
		if i >= 0:
			t.sfx.play("draw", -10.0, 1.2)


## この箱の言葉を3つまで（絵・名前・意味）
func _words(ci: CanvasItem, x: float, yy: float, w: float) -> void:
	var L = look
	for e in Patterns.words(t.pattern, t.menu._over).slice(0, 3):
		var cw := word_head(ci, L, Vector2(x, yy), String(e.name))
		var rows: Array = t.menu._desc_rows(16, String(e.desc), w - cw)
		for i in mini(2, rows.size()):
			L.tl(ci, L.f_body, Vector2(x + cw, yy + (0.0 if rows.size() < 2 else -10.5 + 21.0 * i)), String(rows[i]), 16, L.BONE)
		yy += 48.0


## 言葉の見出し：場の形と同じ絵＋名前。戻り値は、説明を置く左端までの幅。
static func word_head(ci: CanvasItem, L, p: Vector2, name: String, fs: int = 16) -> float:
	var px := 3.0 if fs <= 16 else 4.0
	var k := key_of(name)
	if k != "":
		Power.icon(ci, p + Vector2(5.5 * px, 0), k, px, Power.TINT.get(k, L.BONE))
	else:
		ci.draw_rect(Rect2(p + Vector2(4.0, -1.5) * px, Vector2(3, 3) * px), L.C_HP)
	L.tl_bold(ci, L.f_head, p + Vector2(11.0 * px + 12.0, 0), name, fs, L.BONE)
	return maxf(11.0 * px + 12.0 + U.tsize(L.f_head, name, fs).x + 24.0, 144.0 if fs <= 16 else 0.0)


static func word_w(L, name: String, fs: int) -> float:
	return (33.0 if fs <= 16 else 44.0) + 12.0 + U.tsize(L.f_head, name, fs).x + 3.0


static func key_of(name: String) -> String:
	if name.begins_with("連携"):
		return "!link"
	if name.begins_with("血を"):
		return "!blood"
	if name == "浮上":
		return "!rise"
	for k in Power.ICON:
		if not String(k).begins_with("_") and not String(k).begins_with("!") and String(Cards.kw_name(String(k))) == name:
			return String(k)
	return ""


## ホームのボタン（見出しと、その下の一言）。
func draw_btn(ci: CanvasItem, d: Dictionary) -> void:
	if d.has("set"):
		row.draw_mini(ci, d)
		return
	if d.has("arrow"):
		row.draw_arrow(ci, d)
		return
	var L = look
	var kind := String(d.kind)
	var bx: Array = L.btn_box(ci, d.rect, kind, bool(d.hover))
	var q: Rect2 = bx[0]
	var fg: Color = bx[1]
	var sub := String(d.home)
	var c := q.get_center()
	if kind == "cta":
		L.tc_bold(ci, L.f_head, c + Vector2(0, -15), String(d.label), 64, fg)
		L.tc(ci, L.f_body, c + Vector2(0, 45), sub, 16, Color(fg, 0.85))
	elif d.has("keycap"):      # 山：左ぞろえで、名前と一文
		var w := q.size.x - 48.0
		var fs := 48 if U.tsize(L.f_head, String(d.label), 48).x <= w else 32
		L.tl_bold(ci, L.f_head, q.position + Vector2(24, 51), L.clip_n(String(d.label), fs, w), fs, fg)
		var y := q.position.y + 105.0
		for row in L.wrap_nice(L.f_body, 16, sub, w).slice(0, 4):
			L.tl(ci, L.f_body, Vector2(q.position.x + 24.0, y), String(row), 16, Color(fg, 0.85))
			y += 27.0
		# この山の持ち味：多い能力を3つ、絵と枚数で
		var x := q.position.x + 24.0
		for e in _traits(String(d.deck)):
			var c2 := Vector2(x + 16.5, q.end.y - 36.0)
			Power.icon(ci, c2, String(e[0]), 3.0, fg if kind == "on" else Power.TINT.get(e[0], L.BONE))
			L.tl_bold(ci, L.f_head, c2 + Vector2(27, 0), str(e[1]), 32, fg)
			x += 108.0
	elif sub != "":
		L.tl_bold(ci, L.f_head, Vector2(q.position.x + 24.0, c.y - 11.0), String(d.label), 32 if q.size.y > 80.0 else 16, fg)
		L.tl(ci, L.f_body, Vector2(q.position.x + 24.0, c.y + (24.0 if q.size.y > 80.0 else 13.0)), sub, 16, Color(fg, 0.7))
	else:
		L.tc_bold(ci, L.f_head, c, String(d.label), 16, fg)


## 山に多い能力 [[言葉, 枚数], …]（多い順に3つ。連携・「血を払う」・浮上も数える）。
func _traits(k: String) -> Array:
	var n := {}
	for id in Cards.deck(k):
		var c: Dictionary = Cards.get_card(String(id))
		for q in c.get("kw", []):
			if Power.has_icon(String(q)):
				n[String(q)] = int(n.get(String(q), 0)) + 1
		if not (c.get("link", []) as Array).is_empty():
			n["!link"] = int(n.get("!link", 0)) + 1
		if String(c.get("text", "")).contains("血を") and String(c.get("text", "")).contains("払う"):
			n["!blood"] = int(n.get("!blood", 0)) + 1
		if c.has("rise"):
			n["!rise"] = int(n.get("!rise", 0)) + 1
	var out: Array = []
	for q in n:
		out.append([q, n[q]])
	out.sort_custom(func(a, b): return int(a[1]) > int(b[1]) if int(a[1]) != int(b[1]) else String(a[0]) < String(b[0]))
	return out.slice(0, 3)


# ================================================================ 顔の札
## 選んでいる山の顔：同じ札は1枚、希少度の高い順に5枚。山が無い箱は、箱の顔。並べるときは、まんなかがいちばん強い札。
func _faces() -> Array:
	var fixed: Array = SetRow.faces(String(t.pattern))
	if not fixed.is_empty():
		return fixed
	var ids: Array = []
	if Patterns.builds_of(t.pattern).has("preset") and String(t.menu.deck()) != "":
		for id in Cards.deck(t.menu.deck()):
			if not ids.has(String(id)):
				ids.append(String(id))
		var at := {}
		for i in ids.size():
			at[ids[i]] = i
		ids.sort_custom(func(p, q):
			var rp := int(RANK.get(String(Cards.rarity(p)), 0)) + (10 if String(Cards.get_card(p).get("kind", "m")) == "m" else 0)      # 顔は駒を先に
			var rq := int(RANK.get(String(Cards.rarity(q)), 0)) + (10 if String(Cards.get_card(q).get("kind", "m")) == "m" else 0)
			return rp > rq if rp != rq else int(at[p]) > int(at[q]))
	if ids.size() < 5:
		ids = Shelf.faces()
	ids = ids.slice(0, 5)
	if ids.size() < 5:
		return ids
	return [ids[3], ids[1], ids[0], ids[2], ids[4]]


func _process(dt: float) -> void:
	if t == null:
		return
	if picking and String(t.phase) != "title":
		picking = false
	var want: bool = on()
	coins.visible = want and _has_coins()
	if tip.id != "" and not coins.visible:
		_tip(-1)
	if visible != want:
		visible = want
		_key = ""
		t.menu.refresh()
		_sync()
	if not want:
		if not tiles.is_empty():
			_clear()
		return
	var k := "%s|%s|%s" % [t.pattern, Cards.pool_id(), t.menu.deck()]
	if k != _key and not row.busy():
		_key = k
		_deal()
	for j in tiles.size():
		var e: Dictionary = tiles[j]
		e.d = float(e.d) - dt
		var to := _rest(j)
		if row.st == "in":      # 弾の切り替え：札が箱へ戻る
			var g := 1.0 - exp(-dt * 20.0)
			e.a.visible = true
			e.a.position = e.a.position.lerp(_o() + SetRow.MOUTH, g)
			e.a.scale = e.a.scale.lerp(Vector2.ONE * 0.3, g)
			continue
		var a = e.a
		if float(e.d) > 0.0:
			continue
		if not a.visible:
			a.visible = true
			if j == 0 or j == 2:
				t.sfx.play("deal" if j == 0 else "place", -8.0)
		if a.position.distance_to(to) > 0.5 or not is_equal_approx(a.scale.x, 1.06 if j == hot else 1.0):
			var f := 1.0 - exp(-dt * (16.0 if hot < 0 else 22.0))
			a.position = a.position.lerp(to, f) if a.position.distance_to(to) > 1.0 else to
			var s: float = lerpf(a.scale.x, 1.06 if j == hot else 1.0, f)
			a.scale = Vector2.ONE * (s if absf(s - (1.06 if j == hot else 1.0)) > 0.004 else (1.06 if j == hot else 1.0))


func _rest(j: int) -> Vector2:
	var o := _o()
	var n := tiles.size()
	var cx := o.x + 1284.0
	var x := cx + (j - (n - 1) * 0.5) * PITCH
	if hot >= 0 and j != hot:      # 触れた札が見えるように、となりがよける
		x += (30.0 if j > hot else -30.0) / maxf(1.0, absf(j - hot))
	if n == 5 and j != 2:      # まんなかが大きいぶん、わきへ寄せる
		x += 21.0 if j > 2 else -21.0
	return Vector2(roundf(x), roundf(o.y + 402.0 + (float(ARC[j]) if n == 5 else 0.0) - (24.0 if j == hot else 0.0)))


## 弾の切り替え（set_row.gd から）：札が箱に入りきった。
func gone() -> void:
	_clear()


## 弾の切り替え：箱から札が飛び出す。
func burst() -> void:
	_key = "%s|%s|%s" % [t.pattern, Cards.pool_id(), t.menu.deck()]
	_deal()
	for j in tiles.size():
		tiles[j].a.position = _o() + SetRow.MOUTH
		tiles[j].a.scale = Vector2.ONE * 0.3
		tiles[j].d = 0.03 * absf(j - (tiles.size() - 1) * 0.5)      # まんなかの札から


func _clear() -> void:
	for e in tiles:
		e.a.queue_free()
	tiles.clear()
	hot = -1


func _deal() -> void:
	_clear()
	var ids := _faces()
	for j in ids.size():
		var a = CardActor.new()
		add_child(a)
		a.setup(t, String(ids[j]), "show", float(look.open_w()) if j == 2 and ids.size() == 5 else W)
		a.set_art_play(false)
		a.apply_look()
		a.z_index = [0, 1, 2, 1, 0][j] if ids.size() == 5 else 0
		tiles.append({"a": a, "d": 0.045 * j})
		a.position = _rest(j) + Vector2(0, 120)
		a.visible = t.instant or DisplayServer.get_name() == "headless"
		if a.visible:
			a.position = _rest(j)


func _at(p: Vector2) -> int:
	var best := -1
	var z := -1
	for j in tiles.size():
		var a = tiles[j].a
		if a.visible and Rect2(_rest(j) - a.size() * 0.5, a.size()).has_point(p) and int(a.z_index) > z:
			best = j
			z = int(a.z_index)
	return best


func input(ev: InputEvent) -> bool:
	if not visible or not on() or t.menu.modal() or row.busy():
		return false
	if ev is InputEventMouseMotion:
		_tip(_coin_at(ev.position))
		var h := _at(ev.position)
		if h != hot:
			if hot >= 0 and hot < tiles.size():
				tiles[hot].a.z_index = [0, 1, 2, 1, 0][hot] if tiles.size() == 5 else 0
			hot = h
			if hot >= 0:
				tiles[hot].a.z_index = 5
				t.sfx.play("draw", -10.0, 1.2)
		return false
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var k := _at(ev.position)
		if k >= 0 and t.book != null and Shelf.has_book():
			t.sfx.play("pick")
			t.book.open_at(String(tiles[k].a.cid))
			return true
	return false
