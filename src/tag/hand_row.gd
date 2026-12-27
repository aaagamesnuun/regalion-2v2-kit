extends RefCounted
## 二番勝負の山づくりで、手元の札を大きく見せる列（12-27。12-26 の試遊「手元の札が小さくて読めない。一度に全部見せなくていいから、手札のように大きく」）。
## 文まで読める札を5枚ずつ横に並べ、ホイール・両はしの矢印・← →・見出しの目盛り・指の横なぞりで送る。
## 列に入りきらない札は、両はしに重なって見える（残りの枚数は矢印の下）。
## 前の小さい一覧には、見出しのボタン（LAB「手元の札」）で替えられる。山に色の決まりがある卓は、今までどおり小さい札の色の段。
## 呼ぶのは swap_view.gd（v）だけ。いちばん左の札の番号は v._scroll["hand"]。指で送っている間だけ slide（小数）を使う。

const Lab = preload("lab.gd")
const Cards = preload("cards.gd")

const R := Rect2(474, 498, 972, 300)          # 手元の板
const DECK := Rect2(474, 120, 972, 369)       # そのときの山の板（9 px 低い）
const W := 180.0                              # 札の幅（16 の字が1行に 10 字入る）
const N := 5                                  # 一度に読める枚数
const PX := 186.0
const X0 := 588.0                             # いちばん左の札の真ん中
const Y := 660.0
const BACK := 3.0                             # 両はしに重ねて見せる枚数
const BACK_X := 8.6
const BACK_SC := 0.04
const TOP := 534.0

var v                                          # swap_view.gd
var slide := -1.0                              # 指で送っている途中の位置（送っていなければ -1）
var scrub := false                             # 見出しの目盛りをつかんでいる
var _grab := 0.0
var _pips: Array = []                          # 目盛りの x（札の順）
var _pip_r := Rect2()
var _first := -1                               # 重なり順を並べ直したときの、いちばん左


static func reg() -> void:
	Lab.reg_pick("swap_hand", "手元の札", "big", ["big", "list"], "二番勝負", ["大きく（文まで読める）", "一覧（小さい札）"])
	Lab.reg("swap_hand_zoom", "手元の大きい札：見本が開くまで", 0.45, 0.0, 1.5, 0.05, "二番勝負", "秒")


func setup(view) -> void:
	v = view


func on() -> bool:
	return v.build != null and not v._colored() and String(Lab.val("swap_hand", "big")) == "big"


func toggle() -> void:
	Lab.set_val("swap_hand", "list" if on() else "big")
	v._scroll["hand"] = 0
	slide = -1.0
	v._sync(0.2)


# ---------------------------------------------------------------- 置き場
func _cards() -> Array:
	return v._by_cost_u(v.build.uids(v.vs, "hand"))


func over() -> int:
	return int(v._over.get("hand", 0))


func at() -> int:
	return int(v._scroll.get("hand", 0))


## 列の左から d 枚目の所（小数は、送っている途中）。はしを越えた札は、読める札の下へ重なる。
func _pos(d: float) -> Vector2:
	var x := X0 + clampf(d, 0.0, N - 1.0) * PX
	x -= BACK_X * minf(maxf(-d, 0.0), BACK)
	x += BACK_X * minf(maxf(d - (N - 1.0), 0.0), BACK)
	return Vector2(x, Y)


func _put(T: Dictionary, u: int, d: float) -> void:
	var k := maxf(maxf(-d, d - (N - 1.0)), 0.0)
	T[v._key(u)] = {"cid": String(v.build.s.cards[u].cid), "mid": true, "w": W, "pos": _pos(d) if slide >= 0.0 else v.look.snap(_pos(d)),
		"sc": 1.0 - BACK_SC * minf(k, BACK), "vis": k < BACK + 0.6, "tray": k > 0.5}      # tray＝触れない（重なっている札）


## 手元の札の目当て。重なる札は、はしから遠いほど下（T の順が、そのまま重なりの順）。
func targets(T: Dictionary) -> void:
	var hd := _cards()
	var n := hd.size()
	v._over["hand"] = maxi(0, n - N)
	v._scroll["hand"] = clampi(at(), 0, over())
	var a := float(at()) if slide < 0.0 else slide
	for i in n:
		if i < a:
			_put(T, int(hd[i]), i - a)
	for i in range(n - 1, -1, -1):
		if i - a > N - 1.0:
			_put(T, int(hd[i]), i - a)
	for i in n:
		if i >= a and i - a <= N - 1.0:
			_put(T, int(hd[i]), i - a)


## 手元の札だけを置き直す（送っている間。ほかの札は動かない）。
func _place(dur: float) -> void:
	var T := {}
	targets(T)
	for k in T:
		v._tq.erase(k)      # 重なりの順を新しくする
		v._tq[k] = T[k]
		if v.actors.has(k):
			v._apply(k, v.actors[k], T[k], dur)
	var f := at() if slide < 0.0 else int(floorf(slide))
	if f != _first:
		_first = f
		v._reorder()
	v._rehover()
	v._redraw()


func step(n: int) -> void:
	slide = -1.0
	var to := clampi(at() + n, 0, over())
	if to == at():
		return
	v._scroll["hand"] = to
	_place(0.14 if absi(n) == 1 else 0.24)
	if absi(n) > 1:
		v.table.sfx.play("slide", -10.0)


## その札が読める所まで送る（手元へ戻した札・もらった札）。並べるのは、呼んだあとの _sync。
func show(u: int) -> void:
	var i := _cards().find(u)
	if i >= 0:
		v._scroll["hand"] = clampi(at(), i - (N - 1), i)


# ---------------------------------------------------------------- 指でなぞる（スマホ）
func wants(q: Vector2, d: Vector2) -> bool:
	return on() and v._scene() == "swap" and not v._ch_board and v._drag_key == "" and R.has_point(q) and q.y >= TOP and over() > 0 and absf(d.x) > absf(d.y) * 1.3


func grab() -> void:
	_grab = float(at())
	slide = _grab
	v._set_hover("")


func pull(dx: float) -> void:
	slide = clampf(_grab - dx / PX, 0.0, float(over()))
	_place(0.0)


## 離した：勢い（1秒あたりの px）のぶんだけ先の札で止まる。
func drop(speed: float) -> void:
	var to := clampi(roundi(slide - clampf(speed / PX * 0.16, -4.0, 4.0)), 0, over())
	slide = -1.0
	v._scroll["hand"] = to
	_first = -1
	_place(0.22)


# ---------------------------------------------------------------- 押す
func btns() -> Array:
	var r: Rect2 = v._hand_rect()
	var tel: bool = v.table.ph != null
	var bw := 84.0 if tel else 111.0
	var label := ("一覧" if tel else "一覧で見る") if on() else ("大きく" if tel else "大きく見る")
	var out: Array = [{"rect": Rect2(r.end.x - 12.0 - bw, r.position.y + 5.0, bw, 30.0), "label": label, "go": false, "on": true, "hand": "list", "call": toggle}]
	if not on():
		return out
	var g := 12.0 if tel else 0.0
	if at() > 0:
		out.append({"rect": Rect2(456.0 - g, TOP, 42.0 + g * 2.0, 252.0), "label": "", "go": false, "on": true, "hand": "nav", "dir": -1, "n": at(), "call": step.bind(1 - N)})
	if at() < over():
		out.append({"rect": Rect2(1422.0 - g, TOP, 42.0 + g * 2.0, 252.0), "label": "", "go": false, "on": true, "hand": "nav", "dir": 1, "n": over() - at(), "call": step.bind(N - 1)})
	return out


## 見出しの目盛りを押した・つかんだ。
func press(q: Vector2) -> bool:
	if not on() or _pips.is_empty() or over() <= 0 or not _pip_r.grow(9.0).has_point(q):
		return false
	scrub = true
	scrub_to(q)
	return true


func scrub_to(q: Vector2) -> void:
	var best := 0
	for i in _pips.size():
		if absf(float(_pips[i]) - q.x) < absf(float(_pips[best]) - q.x):
			best = i
	var to := clampi(best - (N - 1) / 2, 0, over())
	if to != at():
		v._scroll["hand"] = to
		_place(0.1)
		v.table.sfx.play("pick", -14.0)


# ---------------------------------------------------------------- 描く
## 見出し：手元・枚数・どのあたりを見ているか（1枚＝1本。コストの変わり目は少しあける）。
func draw_head(ci: CanvasItem) -> void:
	var L = v.look
	var y := R.position.y + 20.0
	var hd := _cards()
	var t: Rect2 = L.col_tag(ci, Vector2(R.position.x + 18.0 + (L.tw16("手元") + 18.0) * 0.5, y), "手元", 16, L.BONE)
	L.tl(ci, L.f_body, Vector2(t.end.x + 15.0, y), "あなただけ　%d 枚" % hd.size(), 16, L.BONE_SOFT)
	_pips.clear()
	if hd.size() <= N:
		return
	var right: float = (v._hand_rect() as Rect2).end.x - (117.0 if v.table.ph != null else 144.0)
	var w := 0.0
	var xs: Array = []
	var was := -1
	for u in hd:
		var c := int(Cards.get_card(String(v.build.s.cards[int(u)].cid)).cost)
		if was >= 0:
			w += 9.0 + (6.0 if c != was else 0.0)
		was = c
		xs.append(w)
	var x0 := roundf((right - w - 6.0) / 3.0) * 3.0
	var a := float(at()) if slide < 0.0 else slide
	for i in xs.size():
		var x: float = x0 + float(xs[i])
		_pips.append(x + 3.0)
		var lit: bool = i - a > -0.5 and i - a < N - 0.5
		ci.draw_rect(Rect2(x, y - (9.0 if lit else 6.0), 6.0, 18.0 if lit else 12.0), L.BONE if lit else Color(L.BONE, 0.32))
	_pip_r = Rect2(x0, y - 9.0, w + 6.0, 18.0)


func draw_btn(ci: CanvasItem, b: Dictionary, hov: bool) -> void:
	var L = v.look
	var r: Rect2 = b.rect
	if String(b.hand) == "list":
		L.stair(ci, r, 3.0, 1, L.BONE if hov else L.INK2)
		L.stair_frame(ci, r, 3.0, 1, L.BONE if hov else L.BONE_SOFT)
		L.tc(ci, L.f_head, r.get_center(), String(b.label), 16, L.INK2 if hov else L.BONE)
		return
	var c := Vector2(R.position.x + 6.0 if int(b.dir) < 0 else R.end.x - 6.0, Y + 60.0)      # 札の左右の印に重ならない高さ
	var p := Rect2(L.snap(c - Vector2(18, 39)), Vector2(36, 78))
	L.stair(ci, p.grow(3.0), 3.0, 2, L.INK2)
	L.stair(ci, p, 3.0, 2, L.BONE if hov else L.INK)
	L.stair_frame(ci, p, 3.0, 2, L.BONE)
	var col: Color = L.INK2 if hov else L.BONE
	for i in 6:      # 山形の矢印（ドット）
		var h := 3.0 * (i + 1)
		var x := c.x + (-9.0 + i * 3.0) * -float(b.dir)
		ci.draw_rect(Rect2(roundf(x) - (3.0 if int(b.dir) > 0 else 0.0), p.position.y + 27.0 - h, 3.0, h * 2.0), col)
	L.pnum(ci, Vector2(c.x, p.end.y - 18.0), str(int(b.n)), 2.0, col)


## 触れた札の見本は、手元の札を隠さないように上へ出す。
func pop_rect(a, w: float, h: float) -> Rect2:
	return Rect2(v.look.snap(Vector2(clampf(a.position.x - w * 0.5, 18.0, 1902.0 - w), maxf(18.0, R.position.y + 24.0 - h))), v.look.snap(Vector2(w, h)))
