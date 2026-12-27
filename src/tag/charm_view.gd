extends RefCounted
## チャームの見せ方（決まりは charm.gd）。
##   前半＝絵・小札・板の描き方。山づくり（swap_view.gd）と試合の卓（table.gd）が同じ物を使う。
##   後半＝試合の卓の板・使い方・演出。ルールの状態は持たない（使うときは、卓の _submit へ行動を出す）。
## 絵は frames/charm/<升の数>.png（tools/charm_art.gd が作る。左から charm.gd の DECKS の順）。
## 見分け方：自分用＝塗りの札、相方用＝枠だけの札。

const Charm = preload("charm.gd")
const Cards = preload("cards.gd")
const DIR := "res://src/tag/frames/charm/"
const RED := Color("3a070b")          # 選んだ行の地

## 小さな印（11×11 升）：手・杭・塔・目・角のある頭骨・短剣／双子の兜・天秤・割れた心臓・山形・炎・鐘。小さい札の角に付ける
const MARK := {
	"plain": ["....#.#....", "..#.#.#....", "..#.#.#.#..", "..#.#.#.#..", "..#######..", "#.#######..", "##.######..", ".########..", "..#######..", "...#####...", "...#####..."],
	"small": [".....#.....", "....###....", "....###....", ".#..###..#.", "###.###.###", "###.###.###", "###.###.###", "###.###.###", "...........", "###########", "###.###.###"],
	"tough": ["##..###..##", "##..###..##", "###########", ".#########.", ".#########.", ".#########.", ".###...###.", ".###...###.", ".###...###.", "####...####", "####...####"],
	"spell": [".....#.....", ".#.......#.", "...#####...", ".##.....##.", "#...###...#", "#...###...#", "#...###...#", ".##.....##.", "...#####...", ".#.......#.", ".....#....."],
	"heavy": ["#.........#", "#.........#", "##.......##", "###.....###", ".#########.", "..#######..", "..#..#..#..", "..#..#..#..", "..#######..", "...#####...", "...#.#.#..."],
	"sharp": [".....#.....", "....###....", ".....#.....", ".#########.", ".#..###..#.", "....###....", "....###....", "....###....", "....###....", ".....#.....", ".....#....."],
	"twin": ["...........", ".###...###.", "#####.#####", "#####.#####", "#...#.#...#", "#####.#####", "##.##.##.##", "##.##.##.##", "#####.#####", "...........", "###########"],
	"even": [".....#.....", ".#########.", ".#...#...#.", "#.#..#..#.#", "#.#..#..#.#", "###..#..###", ".#...#...#.", ".....#.....", ".....#.....", "...#####...", "..#######.."],
	"blood": [".###...###.", "#####.#####", "####.######", "#####.#####", "####.######", ".####.####.", "..##.####..", "...##.##...", "....###....", "...........", ".....#....."],
	"mid": [".....#.....", "...#####...", ".####.####.", "##...#...##", "...#####...", ".####.####.", "##...#...##", "...#####...", ".####.####.", "##.......##", "..........."],
	"fire": [".....#.....", "....##.....", "....###..#.", ".#.####.##.", ".##########", "###########", "####.######", "###...#####", ".##...####.", "..##.####..", "...#####..."],
	"echo": [".....#.....", "....###....", "...#####...", "..#######..", "..#######..", "..#######..", ".#########.", ".#########.", "###########", "...........", "....###...."],
}

static var _tex := {}


static func sheet(n: int) -> Texture2D:
	if not _tex.has(n):
		var p := DIR + "%d.png" % n
		if ResourceLoader.exists(p):
			_tex[n] = load(p)
		elif FileAccess.file_exists(p):      # まだ取りこんでいない作業フォルダ
			_tex[n] = ImageTexture.create_from_image(Image.load_from_file(p))
		else:
			_tex[n] = null
	return _tex[n]


## ドットの角を立てる（スマホは縮めて写すので、なめらかなまま）。
static func _crisp(L, ci: CanvasItem) -> void:
	if L.battle.get("ph") == null and ci.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		ci.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## チャームの絵。c＝真ん中、n＝絵の升の数（24・32・48・64・96）、px＝1升の大きさ、sx＝横のつぶれ（切り替わりの途中）。
static func pic(L, ci: CanvasItem, id: String, c: Vector2, n: int, px: float, tint: Color = Color.WHITE, sx: float = 1.0) -> void:
	var t := sheet(n)
	var i := Charm.FIRST.find(Charm.deck_of(id))      # 帯の絵は、2つ持ちの卓で使う6つだけ（相方チャームは丸い札）
	if t == null or i < 0:
		return
	_crisp(L, ci)
	var w := roundf(n * px)
	var ws := maxf(px, roundf(w * sx))
	ci.draw_texture_rect_region(t, Rect2(roundf(c.x - ws * 0.5), roundf(c.y - w * 0.5), ws, w), Rect2(i * n, 0, n, n), tint)


## 11×11 の印を、白い絵にしておく（色は描くときに付ける）。
static func _mark_tex(d: String) -> Texture2D:
	if not _tex.has(d):
		var im := Image.create(44, 44, false, Image.FORMAT_RGBA8)
		for y in 11:
			for x in 11:
				if String(MARK[d][y])[x] == "#":
					im.fill_rect(Rect2i(x * 4, y * 4, 4, 4), Color.WHITE)
		_tex[d] = ImageTexture.create_from_image(im)
	return _tex[d]


## 小さい札に付ける印。自分用＝骨色の板に濃い印、相方用＝濃い板に骨色の印。一辺は 11 升＋まわり 1 升。
static func mark(L, ci: CanvasItem, c: Vector2, id: String, px: float = 2.0) -> void:
	var s := 13.0 * px
	var r := Rect2(roundf(c.x - s * 0.5), roundf(c.y - s * 0.5), s, s)
	var mate := Charm.for_mate(id)
	_crisp(L, ci)
	ci.draw_rect(r.grow(px), L.INK2)
	ci.draw_rect(r, L.INK2 if mate else L.BONE)
	ci.draw_texture_rect(_mark_tex(Charm.deck_of(id)), r.grow(-px), false, L.BONE if mate else L.INK2)


## 「自分用」「相方用」の小札。p＝左端・縦の真ん中。
static func kind_tag(L, ci: CanvasItem, p: Vector2, id: String, fs: int = 16) -> Rect2:
	return tag_as(L, ci, p, "相方用" if Charm.for_mate(id) else "自分用", not Charm.for_mate(id), fs)


## 塗り（fill）か枠だけの小札。p＝左端・縦の真ん中。
static func tag_as(L, ci: CanvasItem, p: Vector2, text: String, fill: bool, fs: int = 16) -> Rect2:
	var c := p + Vector2((L.U.tsize(L.f_head, text, fs).x + 18.0) * 0.5, 0.0)
	return L.col_tag(ci, c, text, fs, L.C_ALLY) if fill else L.line_tag(ci, c, text, L.BONE, false, fs)


## 選んだ印（✓）。
static func check(L, ci: CanvasItem, c: Vector2, col: Color, s: float = 3.0) -> void:
	for q in [Vector2(-2, 0), Vector2(-1, 1), Vector2(0, 0), Vector2(1, -1), Vector2(2, -2)]:
		ci.draw_rect(Rect2(L.snap(c + q * s, 1.0) - Vector2(s, s), Vector2(s * 2.0, s * 2.0)), L.INK2)
	for q in [Vector2(-2, 0), Vector2(-1, 1), Vector2(0, 0), Vector2(1, -1), Vector2(2, -2)]:
		ci.draw_rect(Rect2(L.snap(c + q * s, 1.0) - Vector2(s, s) * 0.5, Vector2(s, s)), col)


## 選べる枠：選んだ物は赤い溝の鉄、触れている物は骨色の線。
static func slot(L, ci: CanvasItem, r: Rect2, pick: bool, hov: bool) -> void:
	L.stair(ci, r, 3.0, 2, L.INK)
	if pick:
		ci.draw_rect(r.grow(-6.0), RED)
		if L.plate_kind == "frame":
			L._iron(ci, r, "U", 1.0)
		else:
			L.stair_frame(ci, r, 3.0, 2, L.C_ACT)
	else:
		L.stair_frame(ci, r, 3.0, 2, L.BONE if hov else Color(L.LINE, 0.55))
	if pick and hov:
		L.stair_frame(ci, r.grow(3.0), 3.0, 2, L.BONE)


## 1行：絵・名前・「表のとき」「使うと」・合う札の枚数（開封の棚と、2つを選ぶ板）。
## st＝{pick 選んだ, hov 触れている, n 合う札の枚数（-1 で出さない）, two 名前の下に、短い文を2行（選ぶ板）}
static func row(L, ci: CanvasItem, r: Rect2, id: String, st: Dictionary) -> void:
	var pick := bool(st.get("pick", false))
	slot(L, ci, r, pick, bool(st.get("hov", false)))
	var two := bool(st.get("two", false))
	var up: bool = L.U.up      # スマホは 16 の字が 22 になる：「表のとき」「使うと」を1字にして、文の幅をあける
	var k := 9.0 if up and two else 0.0
	pic(L, ci, id, Vector2(r.position.x + 48.0 - k * 0.5, r.get_center().y), 32, 2.0)
	var nm := Charm.name_of(id)
	var x := r.position.x + 93.0 - k
	var y := r.position.y + (20.0 if up else 23.0) if two else r.get_center().y
	L.tl_bold(ci, L.f_head, Vector2(x, y), nm, 32, L.BONE)
	if pick:
		var cx: float = x + L.U.tsize(L.f_head, nm, 32).x + 24.0
		check(L, ci, Vector2(cx, y + 1.0) if two else Vector2(r.position.x + 18.0, r.position.y + 18.0), L.C_ACT)
	var n := int(st.get("n", -1))
	if n >= 0:
		var xr := r.end.x - 15.0
		var yn := y if two else r.position.y + 24.0
		L.t_r(ci, L.f_head, Vector2(xr, yn), str(n), 32, L.BONE if n > 0 else L.BONE_SOFT)
		L.t_r(ci, L.f_body, Vector2(xr - L.U.tsize(L.f_head, str(n), 32).x - 9.0, yn + 1.0), "合う札", 16, L.BONE_SOFT)
	var lab: Array = ["表", "使"] if up else ["表のとき", "使うと"]
	var lw: float = L.tw16(String(lab[0])) + (9.0 if up else 12.0)
	if two:
		y += 28.0
	else:
		x += 117.0
		y -= 14.0
	L.tl(ci, L.f_body, Vector2(x, y), String(lab[0]), 16, L.BONE_SOFT)
	L.tl(ci, L.f_body, Vector2(x + lw, y), Charm.line_up(id), 16, L.BONE)
	y += (21.0 if up else 19.0) if two else 28.0
	L.tl(ci, L.f_body, Vector2(x, y), String(lab[1]), 16, L.BONE_SOFT)
	L.tl(ci, L.f_body, Vector2(x + lw, y), Charm.line_short(id, up and two) if up or two else Charm.line_use(id), 16, L.BONE)


## まだ来ていない行（開封の棚）・まだ選んでいない所。
static func hole(L, ci: CanvasItem, r: Rect2, text: String) -> void:
	L.dash_rect(ci, r, 3.0, 6.0, 6.0, Color(L.BONE, 0.25))
	if text != "":
		L.tc(ci, L.f_body, r.get_center(), text, 16, Color(L.BONE, 0.4))


## 説明の板（触れたチャーム）。左上 p・幅 w。head＝名前の上の1行、foot＝いちばん下の1文（空なら出さない）、who＝効く人の呼び名。
## 板の四角を返す（draw＝false なら測るだけ）。
static func detail(L, ci: CanvasItem, p: Vector2, w: float, id: String, who: String, head: String, foot: String, draw: bool = true) -> Rect2:
	var tw := w - 30.0
	var parts := [["表のとき", Charm.text_up(id, who)], ["使うと", Charm.text_use(id, who)]]
	var lh := 22.0 if not L.U.up else 28.0
	var h := 12.0 + 96.0 + 9.0
	for e in parts:
		e.append(L.wrap_nice(L.f_body, 16, String(e[1]), tw))
		h += 33.0 + (e[2] as Array).size() * lh + 6.0
	var fr: Array = [] if foot == "" else L.wrap_nice(L.f_body, 16, foot, tw)
	h += (fr.size() * lh + 12.0) if not fr.is_empty() else 6.0
	var r := Rect2(L.snap(p), L.snap(Vector2(w, h)))
	if not draw:
		return r
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.frame_box(ci, r, 3.0, 2, L.INK)
	pic(L, ci, id, r.position + Vector2(15.0 + 48.0, 12.0 + 48.0), 48, 2.0)
	var x := r.position.x + 126.0
	if head != "":
		L.tl(ci, L.f_body, Vector2(x, r.position.y + 24.0), L.clip_n(head, 16, r.end.x - x - 9.0), 16, L.BONE_SOFT)
	L.tl_bold(ci, L.f_head, Vector2(x, r.position.y + 54.0), Charm.name_of(id), 32, L.BONE)
	kind_tag(L, ci, Vector2(x, r.position.y + 87.0), id)
	var y := r.position.y + 117.0
	for e in parts:
		L.inv_tag(ci, Vector2(r.position.x + 15.0 + (L.tw16(String(e[0])) + 18.0) * 0.5, y + 12.0), String(e[0]), 16)
		y += 33.0 + lh * 0.5
		for t in e[2]:
			L.tl(ci, L.f_body, Vector2(r.position.x + 15.0, y), String(t), 16, L.BONE)
			y += lh
		y += 6.0 - lh * 0.5
	for t in fr:
		L.tl(ci, L.f_body, Vector2(r.position.x + 15.0, y + lh * 0.5), String(t), 16, L.BONE_SOFT)
		y += lh
	return r


# ================================================================ 試合の卓（ここから下は、卓に1つ作る物。卓の charm_view）
## 自分たちの2人のチャームは、右の列のマナの欄のすぐ上に並べる（左＝相方・右＝自分。駒の列の左右と同じ）。敵のチャームは、それぞれの席の手札の右。
## 押す → 選ぶ（矢・各駒の上に「どうなるか」）→ 使う。選ぶ物が無いチャームは、もう一度押すと使う。
## 相方がボットのときは、ボットが使いたい手を先に読んで「使いたい」と出す。押すと、頼んで使ってもらえる。
const Bot = preload("bot.gd")
const Lab = preload("lab.gd")
const PANEL_H := 104.0
const FLIP := 0.4                # 切り替わりの秒
const SHOW := 1.15               # ほかの人が使ったとき、まんなかで見せる秒
const WANT := 1.0                # ボットの相方が「使いたい」と出す目安（評価の点）

var b
var face := [0, 0, 0, 0]         # 画面で表になっているほう（出来事の再生に合わせて進む）
var used := [false, false]       # チームごと：この手番に使った
var who_used := -1               # 味方で使った席
var arm := {}                    # 使おうとしているチャーム {seat, id, opts, uid, hi, ask, drag}
var hov := -1                    # 触れているチャームの席
var flips := {}                  # 席 → 切り替わり始めてからの秒
var wish := {}                   # ボットの相方の使い道 {sig, todo, base, gain, opt}


func setup(battle) -> void:
	b = battle
	Lab.reg("charm_show", "ほかの人がチャームを使ったときに見せる長さ", SHOW, 0.4, 2.0, 0.05, "チャーム", "秒")


func on() -> bool:
	return b != null and b.g != null and Charm.on(b.g) and String(b.phase) in ["play", "over"] and not b.v.is_empty()


## 見せ方を取りかえる（卓の _pick_charm_view）
func drop() -> void:
	pass


func reset() -> void:
	arm = {}
	hov = -1
	flips = {}
	wish = {}
	face = [0, 0, 0, 0]
	used = [false, false]
	who_used = -1


func now_id(seat: int) -> String:
	var a := Charm.two(b.g, seat)
	return String(a[int(face[seat]) % a.size()]) if not a.is_empty() else ""


func next_id(seat: int) -> String:
	var a := Charm.two(b.g, seat)
	return String(a[(int(face[seat]) + 1) % a.size()]) if a.size() > 1 else ""


# ---------------------------------------------------------------- 置き場
func panel() -> Rect2:
	if b.ph != null:
		return rect(1).merge(rect(0))
	var m: Rect2 = b.mana_rect()
	return Rect2(m.position.x, m.position.y - 21.0 - PANEL_H, m.size.x, PANEL_H)


func rect(seat: int) -> Rect2:
	if b.ph != null:
		return b.ph.charm_rect(seat)
	if seat < 2:
		var p := panel()
		var w := roundf(p.size.x * 0.5)
		return Rect2(p.position.x + (w if seat == 0 else 0.0), p.position.y, w, p.size.y)
	var r: Rect2 = b.seat_rect(seat)
	return Rect2(r.position.x + 270.0, 6.0, 90.0, 98.0)


## 絵の真ん中（線の始点にも使う）
func pos(seat: int) -> Vector2:
	var r := rect(seat)
	if b.ph != null:
		return r.position + (Vector2(57, 63) if seat < 2 else Vector2(r.size.x * 0.5, 33.0))
	return Vector2(r.position.x + 46.0, r.position.y + 48.0) if seat < 2 else Vector2(r.get_center().x, r.position.y + 38.0)


func at(p: Vector2) -> int:
	if not on():
		return -1
	for seat in 4:
		if rect(seat).has_point(p):
			return seat
	return -1


# ---------------------------------------------------------------- 使えるか
func duo_on() -> bool:
	return b.duo != null and b.duo.on()


## この画面から頼めるボットの相方の席か
func _ask_seat(seat: int) -> bool:
	return seat == 1 and not b.human[1] and not duo_on()


func usable(seat: int) -> bool:
	if not on() or seat < 0 or seat > 1 or not b.my_turn() or b.busy or b.net_wait or b.auto_me or b.spectator or bool(b.g.s.over) or b.g.s.has("pend"):
		return false
	if seat != int(b.me) and not duo_on() and not _ask_seat(seat):
		return false      # 人の相方のチャームは、作者だけが使える
	return Charm.used_by(b.g, 0) < 0 and Charm.up(b.g, seat) != ""


## 使えない理由（押したとき）
func _why_not(seat: int) -> String:
	if int(b.v.turn_team) != 0:
		return "チャームは、自分たちの手番に使う"
	if bool(used[0]):
		return "この手番は、もう使った（1手番にチームで1回）"
	if b.me_done:
		return "手番を終えたあとは使えない"
	if seat == 1 and b.human[1]:
		return "このチャームを使えるのは、持ち主の%sだけ" % b.seat_name(1)
	return ""


# ---------------------------------------------------------------- 使う流れ
func armed() -> bool:
	return not arm.is_empty()


## いままでに選んだ物と合う形
func _left() -> Array:
	return (arm.opts as Array).filter(func(o): return (int(arm.uid) == 0 or int(o[1]) == int(arm.uid)) and (int(arm.hi) < 0 or int(o[3]) == int(arm.hi)))


## 次に選ぶ物："sure" もう一度押すだけ／"hand" 捨てる手札／"unit" 味方の駒／"foe" 敵の駒
func step() -> String:
	if arm.is_empty():
		return ""
	var l := _left()
	if bool(arm.ask) or l.is_empty():
		return "sure"
	var o: Array = l[0]
	if int(o[3]) >= 0 and int(arm.hi) < 0:
		return "hand"
	if int(o[1]) > 0 and int(arm.uid) == 0:
		return "unit"
	if int(o[2]) > 0:
		return "foe"
	return "sure"


## いま選べる駒・手札
func aims() -> Array:
	var out: Array = []
	var k := {"unit": 1, "foe": 2, "hand": 3}
	var s := step()
	if k.has(s):
		for o in _left():
			if not out.has(int(o[k[s]])):
				out.append(int(o[k[s]]))
	return out


## 1枚引くだけになるか
func _draws() -> bool:
	return Charm.ways(b.g, int(arm.seat), String(arm.id)).is_empty()


func press(seat: int) -> void:
	b._cancel_sel()
	b._set_hover(null)
	if not usable(seat):
		var why := _why_not(seat)
		if why != "":
			b.sfx.play("deny", -4.0)
			b._toast(why)
		return
	var ask := _ask_seat(seat)
	if duo_on() and seat != int(b.me):
		b.duo.take(seat, true)      # 二人分を動かすとき：持ち主の手札を手に持つ（手札を捨てるチャームがある）
	var opts: Array = Charm.options(b.g, seat)
	if ask:
		opts = [_bot_way()]
	if opts.is_empty() or (opts[0] as Array).is_empty():
		return
	arm = {"seat": seat, "id": Charm.up(b.g, seat), "opts": opts, "uid": 0, "hi": -1, "ask": ask, "drag": true}
	b.sfx.play("pick", 0.0, 1.15)
	_changed()


func cancel() -> bool:
	if arm.is_empty():
		return false
	arm = {}
	b.arrow = {}
	_changed()
	return true


## 選んでいる物が変わった：印・矢・字を描き直す
func _changed() -> void:
	if b.g == null or b.v.is_empty():
		return
	_aim(b._mouse)
	_cover()
	b._mark()
	for uid in b.units:
		if is_instance_valid(b.units[uid]):
			b.units[uid].queue_redraw()
	b._redraw()


## スマホ：説明の板を出している間は、同じ所の「直前の数手」を隠す
func _cover() -> void:
	if b.ph != null:
		b.recent.modulate.a = 0.0 if armed() or hov >= 2 else 1.0


func _fire() -> void:
	var l := _left()
	if l.is_empty():
		cancel()
		return
	var o: Array = l[0]
	var seat := int(arm.seat)
	arm = {}
	b.arrow = {}
	_changed()
	b._submit({"k": "charm", "seat": seat, "n": int(o[0]), "uid": int(o[1]), "target": int(o[2]), "hi": int(o[3])}, false)


func _took() -> void:
	b.sfx.play("place", -2.0, 1.2)
	if step() == "sure":
		_fire()
	else:
		_changed()


## 押した所・離した所が、いま選べる物か。選べたら進める
func _try_pick(p: Vector2) -> bool:
	var list := aims()
	match step():
		"hand":
			var c = b._hand_at(p)
			var hi: int = b.hand.find(c) if c != null else -1
			if hi >= 0 and list.has(hi):
				arm.hi = hi
				_took()
				return true
		"unit", "foe":
			var t := _near(p, list)
			if t != 0:
				if step() == "unit":
					arm.uid = t
				else:
					arm.opts = _left().filter(func(o): return int(o[2]) == t)
					_fire()
					return true
				_took()
				return true
	return false


## その場所の、選べる駒（スマホは、近い駒も拾う）
func _near(p: Vector2, list: Array) -> int:
	var u = b._unit_at(p)
	if u != null and list.has(int(u.uid)):
		return int(u.uid)
	if b.ph != null and u == null:
		var top := 0
		var bd := 60.0
		for id in list:
			if b.units.has(id) and is_instance_valid(b.units[id]):
				var a = b.units[id]
				var r := Rect2(a.position - a.size() * 0.5, a.size())
				var d := (p - p.clamp(r.position, r.end)).length()
				if d < bd:
					bd = d
					top = id
		return top
	return 0


## 卓が押された。true＝ここで受けた
func down(p: Vector2) -> bool:
	if not on() or String(b.phase) != "play":
		return false
	var seat := at(p)
	if b.ph != null and (hov >= 2 or seat >= 2):      # スマホ：敵のチャームは、触れると説明が出て、どこかを触ると消える
		hov = seat if seat >= 2 and seat != hov else -1
		_cover()
		b.lay_hud.queue_redraw()
		if hov >= 2:
			cancel()
			b._set_hover(null)
			_cover()
			return true
	if arm.is_empty():
		if seat < 0:
			return false
		if seat < 2:
			press(seat)
		return true
	if seat == int(arm.seat):
		if step() == "sure":
			_fire()
		else:
			cancel()
		return true
	if seat == 0 or seat == 1:
		press(seat)
		return true
	if _try_pick(p):
		return true
	var s := step()
	if (s in ["unit", "foe"] and b._unit_at(p) != null) or (s == "hand" and b._hand_at(p) != null):
		b.sfx.play("deny", -4.0)      # 選べない物：選んでいる状態のまま、理由を言う
		b._toast(_cannot(s))
		return true
	cancel()
	return b._hand_at(p) == null and b._unit_at(p) == null and not (b.btn.rect as Rect2).has_point(p)      # 空いた所は、やめるだけ


func _cannot(s: String) -> String:
	if s == "foe":
		return "敵の駒を選ぶ"
	if s == "hand":
		return "捨てられるのは、コスト%d以上の札" % Charm.BIG
	return "選べるのは、%sの%s" % ["相方" if Charm.for_mate(String(arm.id)) != (int(arm.seat) != int(b.me)) else "自分", Charm.GROUP[Charm.deck_of(String(arm.id))]]


## 離した。チャームから引っぱって、選べる物の上で離したら、それを選ぶ
func up(p: Vector2) -> bool:
	if b.ph != null and not arm.is_empty():
		b.arrow = {}      # 指が離れた：矢は出さない
		b.lay_top.queue_redraw()
	if arm.is_empty() or not bool(arm.get("drag", false)):
		return false
	arm.drag = false
	if at(p) == int(arm.seat) or _try_pick(p):
		return true
	if p.distance_to(pos(int(arm.seat))) > 120.0 and step() != "sure":
		cancel()
	return true


## 触れている所が変わった。true＝チャームの上（卓は、札に触れたことにしない）
func move(p: Vector2) -> bool:
	if not on():
		return false
	if b.ph != null:
		_aim(p)
		return armed()
	var s := at(p) if String(b.phase) == "play" else -1
	if s != hov:
		hov = s
		b.recent.modulate.a = 0.0 if hov >= 0 and arm.is_empty() else 1.0      # 説明の板が重なる間だけ、直前の数手の欄を隠す
		b.lay_hud.queue_redraw()
		b._mark()
	if armed():
		_aim(p)
	if s >= 0:
		b._set_hover(null)
	return s >= 0


## 矢：選ぶ物がある間、チャーム（倒す駒・捨てる札を選んだあとは、そこ）からマウスへ
func _aim(p: Vector2) -> void:
	if arm.is_empty():
		return
	b.lay_top.queue_redraw()
	if step() == "sure" or at(p) == int(arm.seat) or (b.ph != null and not b.ph.finger):
		b.arrow = {}
		return
	var from := pos(int(arm.seat))
	if step() == "foe":
		if int(arm.uid) > 0:
			from = b.target_pos(int(arm.uid))
		elif int(arm.hi) >= 0 and int(arm.hi) < b.hand.size():
			from = b.hand[int(arm.hi)].position + Vector2(0, -float(b.look.M.hand_w) * 0.7)
	var ok := false
	if step() == "hand":
		var c = b._hand_at(p)
		ok = c != null and aims().has(b.hand.find(c))
	else:
		ok = _near(p, aims()) != 0
	b.arrow = {"from": from, "to": p, "ok": ok, "t": float(b.arrow.get("t", 0.0))}


# ---------------------------------------------------------------- 卓が聞く（印・一言・案内）
## 駒の印。選んでいる間は、選べる駒だけを光らせる
func hl_of(uid: int, was: String) -> String:
	if arm.is_empty():
		return was
	if uid == int(arm.uid):
		return "select"
	if step() == "sure":
		return "target" if not note_for(b.units[uid]).is_empty() else ""
	return "target" if step() != "hand" and aims().has(uid) else ""


func hand_hl(i: int, was: String) -> String:
	if arm.is_empty():
		return was
	if i == int(arm.hi):
		return "select"
	return "target" if step() == "hand" and aims().has(i) else ""


## 駒の上の一言：これを選ぶと、その駒がどうなるか {text, style}
func note_for(a) -> Dictionary:
	if arm.is_empty() or a == null or not is_instance_valid(a) or String(a.mode) != "unit":
		return {}
	var uid := int(a.uid)
	var u: Dictionary = b.g.find_unit(uid)
	if u.is_empty():
		return {}
	var seat := int(arm.seat)
	var id := String(arm.id)
	var d := Charm.deck_of(id)
	var s := step()
	if s == "sure":
		if _draws():
			return {}
		if d == "small":
			var who := seat ^ 1 if Charm.for_mate(id) else seat
			return {"text": "+%d/+%d" % [Charm.USE_SMALL, Charm.USE_SMALL], "style": "good"} if int(u.owner) == who and Charm.fits_unit(id, u) else {}
		var o: Array = _left()[0]
		if uid == int(o[1]):
			return _own_note(d, u)
		if uid == int(o[2]):
			return _hit_note(d, u, o)
		return {}
	if s == "unit" and aims().has(uid):
		return _own_note(d, u)
	if s == "foe":
		if uid == int(arm.uid):
			return {"text": "倒す", "style": "warn"}
		if aims().has(uid):
			return _hit_note(d, u, [0, int(arm.uid), uid, int(arm.hi)])
	return {}


func _own_note(d: String, u: Dictionary) -> Dictionary:
	match d:
		"plain":
			return {"text": "攻撃できる" if bool(u.sick) else "もう一度攻撃", "style": "good"}
		"tough":
			return {"text": "攻撃力 %d→%d" % [int(u.atk), int(u.hp)], "style": "good"}
		"sharp":
			return {"text": "倒して%dダメージ" % int(u.atk), "style": "warn"}
	return {}


func _hit_note(d: String, u: Dictionary, o: Array) -> Dictionary:
	var n := _hit_n(d, o)
	if n <= 0:
		return {}
	return {"text": "倒せる" if n >= int(u.hp) and not bool(u.get("tough", false)) else "%dダメージ" % n, "style": "good" if n >= int(u.hp) else "warn"}


func _hit_n(d: String, o: Array) -> int:
	if d == "sharp" and int(o[1]) > 0:
		return int(b.g.find_unit(int(o[1])).get("atk", 0))
	return Charm.USE_THROW if d == "heavy" and int(o[3]) >= 0 else 0


## 敵の王の上の一言（呪文）
func king_note(team: int) -> Dictionary:
	if arm.is_empty() or team != 1 or Charm.deck_of(String(arm.id)) != "spell" or _draws():
		return {}
	var who := int(arm.seat) ^ (1 if Charm.for_mate(String(arm.id)) else 0)
	var n := Charm.USE_SPELL * int((b.g.s.seats[who].get("turn", {}) as Dictionary).get("sp", 0))
	return {"text": "%dダメージ" % n, "style": "good"} if n > 0 else {}


## 手札のすぐ上の案内
func guide() -> String:
	var nm := Charm.name_of(String(arm.id))
	var seat := int(arm.seat)
	var mate := _name(seat ^ 1 if Charm.for_mate(String(arm.id)) else seat)
	if b.ph != null:      # スマホ：くわしい説明は右の板に出ているので、次にすることだけ
		match step():
			"hand": return "捨てる札を選ぶ"
			"unit": return "%sの駒を選ぶ" % mate
			"foe": return "敵の駒を選ぶ"
		return "もう一度押すと使う" if bool(arm.ask) or not _draws() else "もう一度押すと、札を1枚引く"
	match step():
		"hand":
			return "「%s」：捨てる札を選ぶ（コスト%d以上。敵の駒1体に%dダメージ）" % [nm, Charm.BIG, Charm.USE_THROW]
		"unit":
			match Charm.deck_of(String(arm.id)):
				"plain": return "「%s」：もう一度攻撃させる、%sの能力の無い駒を選ぶ" % [nm, mate]
				"tough": return "「%s」：攻撃力を体力と同じにする、%sの駒を選ぶ" % [nm, mate]
			return "「%s」：倒す%sの駒を選ぶ（その攻撃力が、敵の駒へのダメージになる）" % [nm, mate]
		"foe":
			return "「%s」：ダメージを与える敵の駒を選ぶ" % nm
	if bool(arm.ask):
		return "もう一度押すと、%sが「%s」を使う ／ ほかの所を押すと、やめる" % [_name(seat), nm]
	if _draws():
		var why := "この手番に%sがまだ呪文を使っていない" % mate if Charm.deck_of(String(arm.id)) == "spell" else "効く相手がいまいない"
		return "「%s」：%sので、使うと代わりに札を1枚引く ／ もう一度押すと使う" % [nm, why]
	return "「%s」：%s ／ もう一度押すと使う" % [nm, Charm.text_use(String(arm.id), mate)]


func _name(seat: int) -> String:
	return "あなた" if seat == int(b.me) and not b.spectator and not duo_on() else String(b.seat_name(seat))


## 手札の札に付ける、効いているチャームの印
func hand_mark(ci: CanvasItem, p: Vector2, id: String) -> void:
	mark(b.look, ci, p, id, 2.0)


## 手札の札の文（書きかわるのは、相方チャームの火攻めだけ。mate_table.gd）
func hand_text(t: String) -> String:
	return t


## 手札の札に、いま乗る力 [+攻撃力, +体力, [効いているチャーム…]]（コストは game.gd の cost_of がもう引いている）
func hand_plus(a) -> Array:
	var out := [0, 0, []]
	if not on() or String(b.phase) != "play":
		return out
	var me := int(b.me)
	for q in [[me, false], [me ^ 1, true]]:
		var id := now_id(int(q[0]))
		if id == "" or Charm.for_mate(id) != bool(q[1]) or not Charm.fits(id, a.card):
			continue
		var d := Charm.deck_of(id)
		if Charm.UP.has(d):
			out[0] += int(Charm.UP[d][0])
			out[1] += int(Charm.UP[d][1])
		(out[2] as Array).append(id)
	return out


func _hands() -> void:
	for a in b.hand:
		if is_instance_valid(a):
			a.redraw()


# ---------------------------------------------------------------- 相方のボットの使い道
func _can_ask() -> bool:
	return usable(1) and _ask_seat(1)


## 空いた時間で、1コマに2つずつ試す
func _wish_tick() -> void:
	if not _can_ask():
		if not wish.is_empty() and not b.busy:
			wish = {}
			b.lay_hud.queue_redraw()
		return
	var sig := "%d|%d" % [b.g.events.size(), int(b.g.s.turn_no)]
	if String(wish.get("sig", "")) != sig:
		wish = {"sig": sig, "todo": Charm.options(b.g, 1), "base": Bot.evaluate(b.g, 0), "gain": -INF, "opt": []}
	for _k in 2:
		if (wish.todo as Array).is_empty():
			return
		_wish_one()
		if (wish.todo as Array).is_empty():
			b.lay_hud.queue_redraw()


func _wish_one() -> void:
	var o: Array = (wish.todo as Array).pop_back()
	var c = Bot._try(b.g)
	if not c.charm(1, int(o[0]), int(o[1]), int(o[2]), int(o[3])):
		return
	var gain: float = Bot.evaluate(c, 0) - float(wish.base)
	if not bool(c.s.over):
		gain += Bot._follow(b.g, c, 0)
	if gain > float(wish.gain):
		wish.gain = gain
		wish.opt = o


## 頼まれたときの使い方（読み終わっていなければ、ここで読み切る）
func _bot_way() -> Array:
	_wish_tick()
	while not (wish.get("todo", []) as Array).is_empty():
		_wish_one()
	return wish.get("opt", [])


func wants() -> bool:
	return not wish.is_empty() and (wish.todo as Array).is_empty() and float(wish.gain) > WANT and _can_ask()


# ---------------------------------------------------------------- 進める
func tick(delta: float) -> void:
	if b.g == null or not Charm.on(b.g):
		return
	if armed() and (not usable(int(arm.seat)) or not b.sel.is_empty()):
		cancel()
	if not flips.is_empty():
		for s in flips.keys():
			flips[s] = float(flips[s]) + delta * float(b.speed)
			if float(flips[s]) >= FLIP:
				flips.erase(s)
		b.lay_hud.queue_redraw()
	_wish_tick()


func sync() -> void:
	if b.g == null or not Charm.on(b.g):
		return
	var was := face.duplicate()
	for i in 4:
		face[i] = Charm.side(b.g, i)
	for t in 2:
		used[t] = Charm.used_by(b.g, t) >= 0
	who_used = Charm.used_by(b.g, 0)
	if face != was:
		_hands()
	cancel()


## 出来事。true＝卓は何もしない
func feed(e: Dictionary) -> bool:
	if not on():
		return false
	match String(e.get("t", "")):
		"turn":
			used[int(e.team)] = false
			if int(e.team) == 0:
				who_used = -1
			return false
		"charm":
			await _use(e)
			return true
		"charm_flip":
			_flip(e)
			return true
		"charm_up":
			await _fly(e)
			return true
	return false


## 使った：まんなかへ絵が出て（ほかの人のときは、だれが・何を使ったかも）、そこから効果の線が出る
func _use(e: Dictionary) -> void:
	var seat := int(e.seat)
	var id := String(e.id)
	used[seat >> 1] = true
	if seat < 2:
		who_used = seat
	cancel()
	b.stage.settle(0.14)
	var spot := Vector2(b.sz.x * 0.5, b.mid_y() + (40.0 if seat < 2 else -40.0))
	var thrown = _throw(e, spot)
	b.stage.src = {"pos": spot, "uid": 0}
	b.lay_hud.queue_redraw()
	if b.instant:
		return
	var mine: bool = (seat == int(b.me) or duo_on()) and seat < 2 and not b.auto_me and not b.spectator
	var sec := 0.34 if mine else float(Lab.val("charm_show", SHOW))
	b.sfx.play("bell", -2.0, 0.86)
	b.fx.add({"kind": "charmshow", "pos": pos(seat), "to": spot, "id": id, "seat": seat, "mine": mine, "draw": bool(e.get("draw", false)), "cid": String(e.get("cid", "")), "dur": sec + 0.16})
	await b._wait(sec)
	if thrown != null and is_instance_valid(thrown):
		b.look.crumble_fx(thrown)
		thrown.vanish(0.12)
	var uid := int(e.uid)
	if uid > 0:      # 駒を選んだ使い方：その駒へ線が走る。捨て身は、その駒から敵へ
		var bad: bool = Charm.deck_of(id) == "sharp"
		b.fx.add({"kind": "shot", "pos": spot, "to": b.target_pos(uid), "col": b.look.C_HP if bad else b.look.C_ACT, "dur": 0.36})
		b.sfx.play("first", -6.0, 1.15)
		await b._wait(0.24)
		b.stage.src = {"pos": b.target_pos(uid), "uid": uid}


## 大物（自分用）：捨てた札が、まんなかへ出てから崩れる
func _throw(e: Dictionary, spot: Vector2):
	var hi := int(e.get("hi", -1))
	if hi < 0:
		return null
	var seat := int(e.seat)
	b.v.hand_n[seat] = maxi(0, int(b.v.hand_n[seat]) - 1)
	var a = null
	if seat == int(b.me):
		if hi >= b.hand.size():
			return null
		a = b.hand[hi]
		b.hand.remove_at(hi)
		if b.hover == a:
			b.hover = null
		b._layout_hand(0.2)
	elif not b.instant:
		a = b._make_hand(String(e.get("cid", "")), b.seat_spot(seat))
		a.set_w(60.0)
	if a == null or not is_instance_valid(a):
		return null
	if b.instant:
		a.queue_free()
		return null
	a.mode = "show"
	a.set_face_down(false)
	a.set_open(false)
	a.set_dim(0.0)
	a.set_hl("")
	a.set_tilt(Vector2.ZERO)
	a.z_index = 4
	a.set_w(160.0)
	a.redraw()
	a.go(spot + Vector2(420.0 if seat != int(b.me) else 170.0, 0.0), 0.0, 1.0, 0.22)
	return a


func _flip(e: Dictionary) -> void:
	var seat := int(e.seat)
	var i := Charm.two(b.g, seat).find(String(e.id))
	face[seat] = i if i >= 0 else 1 - int(face[seat])
	if not b.instant:
		flips[seat] = 0.0
		b.sfx.play("slide", -4.0, 1.2)
	b.stage.src = {}
	_hands()
	b.lay_hud.queue_redraw()


## 出した駒に、表のチャームの力が乗る：持ち主の所から、小さな絵が駒へ飛ぶ
func _fly(e: Dictionary) -> void:
	var a = b.units.get(int(e.uid))
	if b.instant or a == null or not is_instance_valid(a):
		return
	b.fx.add({"kind": "charmfly", "pos": pos(int(e.seat)), "to": a.position, "id": String(e.id), "dur": 0.28})
	b.sfx.play("pick", -4.0, 1.3)
	await b._wait(0.26)


# ---------------------------------------------------------------- 描く
func _font24() -> Font:
	var f = b.look.cur_frame() if b.look.has_method("cur_frame") else null
	return f.font24(true) if f != null and f.has_method("font24") else b.look.f_body


func draw_hud(ci: CanvasItem) -> void:
	if not on():
		return
	var L = b.look
	var p := panel()
	if b.ph == null:
		L.tl(ci, L.f_body, Vector2(p.position.x, p.position.y - 33.0), head_line(), 16, L.BONE_SOFT)
	L.plate(ci, p, L.LINE, "mana")
	for seat in [1, 0]:
		_draw_half(L, ci, seat)
	L.dash_line(ci, Vector2(p.get_center().x, p.position.y + 18.0), Vector2(p.get_center().x, p.end.y - 9.0), 3.0, 6.0, 6.0, Color(L.BONE, 0.3))
	for seat in [1, 0]:
		_draw_tags(L, ci, seat)
	for seat in [2, 3]:
		_draw_foe(L, ci, seat)
	if String(b.phase) != "play":
		return
	if b.ph != null:
		var s := int(arm.seat) if armed() else hov
		if s >= 0:
			var w: float = 330.0 * b.ph.recent_k()
			var a := [now_id(s), _name(_benef(s)), "%sのチャーム" % _name(s), _foot(s) if s > 1 else ""]
			var h := detail(L, ci, Vector2.ZERO, w, a[0], a[1], a[2], a[3], false).size.y
			detail(L, ci, Vector2(b.ph.x1() - w, maxf(9.0, p.position.y - 27.0 - h)), w, a[0], a[1], a[2], a[3])
	elif hov >= 0 and arm.is_empty():
		var g: Rect2 = b.gloss_rect()
		detail(L, ci, g.position, g.size.x, now_id(hov), _name(_benef(hov)), "%sのチャーム" % _name(hov), _foot(hov))


## 欄の上の1行
func head_line() -> String:
	if String(b.phase) != "play":
		return "チャーム"
	if bool(used[0]) and int(b.v.turn_team) == 0:
		return "チャーム　この手番は使った"
	if int(b.v.turn_team) == 0:
		return "チャーム　この手番、どちらか1つ使える"
	return "チャーム　次の手番に、どちらか1つ使える"


## そのチャームが効く席
func _benef(seat: int) -> int:
	return seat ^ 1 if Charm.for_mate(now_id(seat)) else seat


## 絵の横のことば：だれの札に効くか
func _for_text(seat: int, id: String) -> String:
	if seat == int(b.me) or seat > 1 or duo_on() or b.spectator:
		return "相方用" if Charm.for_mate(id) else "自分用"
	return "あなた用" if Charm.for_mate(id) else "本人用"


func _foot(seat: int) -> String:
	var nx := next_id(seat)
	var turn := "使うと裏返って、次は「%s」が表になる。" % Charm.name_of(nx) if nx != "" else ""
	if seat > 1:
		return turn
	if usable(seat):
		if _ask_seat(seat):
			return "押すと、%sに使ってもらう。%s" % [_name(seat), turn]
		return "押すと使う。%s" % turn
	return turn


## 切り替わりの途中の絵 [id, 横のつぶれ]
func _face_now(seat: int) -> Array:
	if not flips.has(seat):
		return [now_id(seat), 1.0]
	var k := clampf(float(flips[seat]) / FLIP, 0.0, 1.0)
	return [next_id(seat) if k < 0.5 else now_id(seat), absf(1.0 - 2.0 * k)]


func _draw_half(L, ci: CanvasItem, seat: int) -> void:
	var r := rect(seat)
	var f := _face_now(seat)
	var id := String(f[0])
	if id == "":
		return
	var can := usable(seat)
	var is_armed := armed() and int(arm.seat) == seat
	var inr := Rect2(r.position + Vector2(9.0 if seat == 1 else 6.0, 9.0), r.size - Vector2(15.0, 15.0))
	if is_armed:
		ci.draw_rect(inr, RED)
	elif hov == seat:
		ci.draw_rect(inr, Color(L.BONE, 0.08))
	if can and not is_armed:
		L.stair_frame(ci, inr, 3.0, 1, L.C_ACT)      # 使える（出せる札・動かせる駒と同じ緑）
	var c := pos(seat)
	var x := r.position.x + 92.0
	var y := r.position.y
	var tone: Color = L.BONE if _benef(seat) == int(b.me) or seat == int(b.me) else L.BONE_SOFT
	var nx := next_id(seat)
	if b.ph != null:      # スマホ：絵 96・字 22
		pic(L, ci, id, c, 48, 2.0, Color.WHITE, float(f[1]))
		x = r.position.x + 111.0
		var wide := r.size.x > 200.0
		if wide:
			L.tl(ci, L.f_body, Vector2(x, y + 33.0), _for_text(seat, id), 16, tone)
		_power(L, ci, Vector2(x, y + (67.0 if wide else 45.0)), id, 3.0 if wide else 2.0)
		if nx != "" and not is_armed:
			L.tl(ci, L.f_body, Vector2(x, y + 105.0), "次", 16, L.BONE_SOFT)
			mark(L, ci, Vector2(x + (48.0 if wide else 42.0), y + 105.0), nx, 3.0 if wide else 2.0)
		return
	pic(L, ci, id, c + Vector2(0, -3.0 if is_armed or (hov == seat and can) else 0.0), 24, 3.0, Color.WHITE, float(f[1]))
	L.tl(ci, L.f_body, Vector2(x, y + 27.0), _for_text(seat, id), 16, tone)
	_power(L, ci, Vector2(x, y + 53.0), id)
	if nx != "" and not is_armed:
		L.tl(ci, L.f_body, Vector2(x, y + 82.0), "次", 16, L.BONE_SOFT)
		mark(L, ci, Vector2(x + 37.0, y + 82.0), nx, 2.0)


## 表のときの力を、札の数字と同じ色の板で：攻撃力・体力の +n、コストの -n。左の辺・縦の真ん中 p
func _power(L, ci: CanvasItem, p: Vector2, id: String, px: float = 2.0) -> void:
	var d := Charm.deck_of(id)
	var list: Array = []
	if Charm.UP.has(d):
		list = [["+%d" % int(Charm.UP[d][0]), L.C_ATK, L.INK2], ["+%d" % int(Charm.UP[d][1]), L.C_HP, L.BONE]].filter(func(q): return q[0] != "+0")
	elif Charm.CUT.has(d):
		list = [["-%d" % int(Charm.CUT[d]), L.C_MANA, L.INK2]]
	var x := p.x
	for q in list:
		var ns: Vector2 = L.pnum_size(String(q[0]), px)
		var r := Rect2(x, roundf(p.y - ns.y * 0.5 - px * 2.0), ns.x + px * 4.0, ns.y + px * 4.0)
		L.stair(ci, r.grow(2.0), 2.0, 1, L.INK2)
		L.stair(ci, r, 2.0, 1, q[1])
		L.pnum(ci, r.get_center(), String(q[0]), px, q[2])
		x += r.size.x + 3.0


## 枠の上下の小札：持ち主・名前・「使いたい」・次にすること
func _draw_tags(L, ci: CanvasItem, seat: int) -> void:
	var r := rect(seat)
	var id := String(_face_now(seat)[0])
	var is_armed := armed() and int(arm.seat) == seat
	var big: bool = b.ph != null
	var nm: String = L.clip_n(_name(seat), 16, 64.0 if not big else 72.0)
	var tw: float = L.tw16(nm) + 18.0
	L.col_tag(ci, Vector2(r.position.x + (12.0 if not big else 6.0) + tw * 0.5, r.position.y), nm, 16, L.C_ALLY)
	if seat == 1 and wants() and not is_armed:
		L.line_tag(ci, Vector2(r.end.x - (45.0 if not big else 54.0), r.position.y), "使いたい", L.C_ACT, false)
	elif who_used == seat and bool(used[0]) and int(b.v.turn_team) == 0:
		L.line_tag(ci, Vector2(r.end.x - (40.0 if not big else 48.0), r.position.y), "使った", L.BONE_SOFT, false)
	if is_armed:
		var t: String = {"hand": "捨てる札を選ぶ", "unit": "駒を選ぶ", "foe": "敵の駒を選ぶ"}.get(step(), ("もう一度押すと使う" if not big else "もう一度押す") if bool(arm.ask) or not _draws() else "押すと1枚引く")
		L.col_tag(ci, Vector2(r.get_center().x, r.end.y - 9.0), t, 16, L.C_ACT)
		return
	var nn := Charm.name_of(id)
	tag_as(L, ci, Vector2(pos(seat).x - (L.tw16(nn) + 18.0) * 0.5, r.end.y - 9.0), nn, not Charm.for_mate(id))


## 敵のチャーム：手札の右に、絵と名前
func _draw_foe(L, ci: CanvasItem, seat: int) -> void:
	var f := _face_now(seat)
	var id := String(f[0])
	if id == "":
		return
	var c := pos(seat)
	if hov == seat:
		L.stair_frame(ci, rect(seat), 3.0, 1, L.BONE_SOFT)
	pic(L, ci, id, c, 32, 2.0, Color.WHITE, float(f[1]))
	var nn := Charm.name_of(id)
	tag_as(L, ci, Vector2(c.x - (L.tw16(nn) + 18.0) * 0.5, c.y + (45.0 if b.ph == null else 41.0)), nn, not Charm.for_mate(id))


## 上の層：捨てる札を選ぶ間、手札の上に、その札を捨てたときのダメージ
func draw_top(ci: CanvasItem) -> void:
	if arm.is_empty() or step() != "hand":
		return
	var L = b.look
	for hi in aims():
		if hi >= b.hand.size() or not is_instance_valid(b.hand[hi]):
			continue
		var a = b.hand[hi]
		var w: float = a.size().x * a.scale.x
		var seen := w      # 右どなりの札に隠れていない幅
		if hi + 1 < b.hand.size() and is_instance_valid(b.hand[hi + 1]) and b.hover != a:
			seen = clampf(b.hand[hi + 1].position.x - b.hand[hi + 1].size().x * b.hand[hi + 1].scale.x * 0.5 - (a.position.x - w * 0.5), 40.0, w)
		var txt := "-%d" % _hit_n("heavy", [0, 0, 0, hi])
		var ns: Vector2 = L.pnum_size(txt, 5.0) + Vector2(20, 20)
		var r := Rect2(L.snap(Vector2(a.position.x - w * 0.5 + seen * 0.5, a.position.y - 9.0) - ns * 0.5), ns)
		L.stair(ci, r.grow(3.0), 3.0, 1, L.INK2)
		L.stair(ci, r, 3.0, 1, L.C_HP)
		L.pnum(ci, r.get_center(), txt, 5.0, L.BONE)


func draw_fx(ci: CanvasItem, it: Dictionary) -> bool:
	match String(it.kind):
		"charmfly":
			var k := clampf(float(it.t) / maxf(0.01, float(it.dur)), 0.0, 1.0)
			var q: Vector2 = (it.pos as Vector2).lerp(it.to, k * k * (3.0 - 2.0 * k)) + Vector2(0, -sin(k * PI) * 60.0)
			pic(b.look, ci, String(it.id), b.look.snap(q), 24, 2.0 if k > 0.7 else 3.0)
			return true
		"charmshow":
			_draw_show(ci, it)
			return true
	return false


## まんなかへ出る絵。ほかの人が使ったときは、名前と効果の板つき
func _draw_show(ci: CanvasItem, it: Dictionary) -> void:
	var L = b.look
	var t := float(it.t)
	var left := float(it.dur) - t
	var k := clampf(t / 0.2, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - k, 3.0)
	if left < 0.12 and fmod(left * 40.0, 1.0) < 0.5:
		return
	var to: Vector2 = it.to
	var id := String(it.id)
	if bool(it.mine):
		pic(L, ci, id, L.snap((it.pos as Vector2).lerp(to, e)), 48, 2.0 if k < 0.6 else 3.0)
		return
	var seat := int(it.seat)
	var side: Color = L.C_ALLY if seat < 2 else L.C_FOE
	var f := _font24()
	var text := "効く相手がいないので、代わりに1枚引く" if bool(it.draw) else Charm.text_use(id, _name(seat ^ 1 if Charm.for_mate(id) else seat))
	var rows: Array = L.wrap_nice(f, 24, text, 420.0)
	var h := maxf(150.0, 84.0 + rows.size() * 33.0)
	var r := Rect2(L.snap(to - Vector2(309.0, h * 0.5)), Vector2(618.0, L.snap(Vector2(0, h)).y))
	if k < 1.0:      # 席から飛んでくる間は、絵だけ
		pic(L, ci, id, L.snap((it.pos as Vector2).lerp(Vector2(r.position.x + 87.0, r.get_center().y), e)), 48, 2.0)
		return
	L.stair(ci, r.grow(9.0), 3.0, 2, L.INK2)
	L.plate(ci, r, side, "sub")
	pic(L, ci, id, Vector2(r.position.x + 87.0, r.get_center().y), 48, 3.0 if t > 0.26 else 4.0)
	var x := r.position.x + 171.0
	L.tl_bold(ci, L.f_head, Vector2(x, r.position.y + 39.0), Charm.name_of(id), 32, L.BONE)
	L.tl(ci, L.f_body, Vector2(x + L.U.tsize(L.f_head, Charm.name_of(id), 32).x + 15.0, r.position.y + 42.0), "を使った", 16, L.BONE_SOFT)
	var y := r.position.y + 84.0
	for s in rows:
		L.tl(ci, f, Vector2(x, y), String(s), 24, L.BONE)
		y += 33.0
	L.col_tag(ci, Vector2(r.position.x + 24.0 + (L.tw16(b.seat_name(seat)) + 18.0) * 0.5, r.position.y), b.seat_name(seat), 16, side)
