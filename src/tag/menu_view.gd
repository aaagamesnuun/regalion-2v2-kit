extends Node2D
## 題の画面のパターン選び（① パターン → ② デッキの作り方 → ③ 山 → はじめる）、待ち合わせで親が開く同じ選び画面、
## 試合の前に1枚出す「この箱のことば」。卓（table.gd）は呼ぶだけで、当たり判定・描画・キーはここが持つ。
## 部品の描き方は look2.gd の m_…。座標は 1920×1080 の枠で書き、広い・高い画面ではまんなかへ寄せる（_o）。
##
## パターンは Patterns.LIST の行だけを並べる（箱の一覧は読まない）。数が増えても、一覧は縦に送れる（ホイール・▲▼・上下のキー）。
## 一覧の1つぶん＝名前と、新しく試す言葉の小札（3つまで）だけ。一文・作った人・言葉の説明は、選んだ1つぶんだけ右に出す
## （12-17 astra-lead r1「左の一覧は箱の名前と印だけ。紹介の文は右の板にだけ」）。

const Cards = preload("cards.gd")
const PoolVer = preload("pool_ver.gd")
const Patterns = preload("patterns.gd")
const Lab = preload("lab.gd")
const U = preload("res://src/battle/util.gd")

const ROWS := 7                  # 一覧に一度に見える数
const ROW_H := 81.0
const ROW_PITCH := 93.0
const LIST_X := 180.0
const LIST_Y := 210.0
const LIST_W := 600.0
const BOX_X := 816.0
const BOX_W := 924.0
const DECK_H := 117.0            # ③ 山の札と「はじめる」の高さ（山の一文が3行入る）
## 一文の折り返し（_wrap_note）で使う字の組。
const CUT_PUNCT := "、。，．：；！？）」』】"                                   # このあとで切るのが、いちばん良い
const CUT_NO_HEAD := "、。，．：；！？）」』】ー…・ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵヶ"   # 行の頭に来てはいけない
const CUT_NO_TAIL := "（「『【"                                             # 行の終わりに残してはいけない
const CUT_PARTICLE := "にでのとがはもへや"                                  # 次が漢字・カタカナ・数なら、このあとで切れる（「を」はいつも）
const CUT_HANG := "、。，．"                                               # ぶら下げてよい（行の終わりで幅の外へ出してよい）
const MODES := ["preset", "sealed", "taba", "draft", "round", "swap"]
const TAB_NAME := {"swap": "二番勝負"}   # 作り方の札に入りきらない名前の短い形（二番勝負・12-22）
const RoomOpts = preload("room_opts.gd")
const HomeView = preload("home_view.gd")
## デッキの作り方の一言（題の画面用。くわしい流れは、はじめてからの画面が案内する）。
const BUILD_LINE := {
	"preset": "山を選んで、すぐ対戦。相方は、もう片方を持つ。敵チームも同じ組み合わせ。",
	"sealed": "1人 6 パックを開け、開けた 60 枚を相方と分け合って、20 枚の山を2つ作る。",
	"taba": "中身が「束」（同じ狙いの5枚）になったシールド。束ごとに分けやすい。",
	"draft": "10 枚のパックを相方と見て1枚ずつ取り、残りを敵チームへ回す。4巡で山ができる。",
	"round": "ひとりずつドラフトで山を作り、相方を替えて3戦。勝ち数で順位、同じなら残りライフの合計。",
	"swap": "1人 6 パックをむき、両どなりと札を交換して山を作る。左と1戦目、右と2戦目。2戦で順位。",
}
const WORDS_AUTO := 10.0         # オンライン：親が押さなくても、この秒数で進む
const WORDS_SELF := 13.0         # オンライン：親から何も届かなければ、自分の画面だけ閉じる

var t                             # 卓（table.gd）
var look
var mode := ""                    # ""＝題の画面に埋めこみ｜"pick"＝待ち合わせで親が選ぶ｜"words"＝この箱のことば
var pk_id := ""                   # pick：選んでいる途中のパターン
var pk_build := ""                # pick：選んでいる途中の作り方
var scroll := 0                   # 一覧の先頭に見えている行
var hot := ""                     # 触れている物の印
var _hits: Array = []             # 描いたときに並べる当たり [[印, 四角], …]
var _mp := Vector2(-1.0, -1.0)    # 最後に見たマウスの場所（一覧を送ったあと、触れている物を合わせ直す）
var _view_id := ""                # いま箱を切り替えて見ているパターン
var _over: Dictionary = {}        # そのルールの上書き（Patterns.apply の戻り）
var _gloss: Array = []            # その箱の言葉ぜんぶ
var _rest: Array = []             # 「ほかの言葉」に並べた名前（描いた順）
var _pin := ""                    # 押して説明を出したままにしている言葉（触れられない端末でも読める）
var _last_phase := ""
var _frame := Rect2()             # 重ねた板の場所（スマホの拡大が読む）
var _wrap_memo := {}              # 折り返しの答えの控え（文・字の大きさ・幅 → 行。_wrap_note）
# ---- この箱のことば
var w_id := ""
var w_gate := false               # 試合の前の1枚（進めるまで、卓の時計とボットを止める）
var w_rows: Array = []
var w_rules: Array = []           # 3つに入らなかった決まりの上書き（後攻の最初のマナなど）。札の下に小さく出す
var w_t := 0.0
var w_shown := 0                  # 出し終えた行の数（1つずつ出る）
var w_sent := false


func setup(table) -> void:
	t = table
	look = table.look
	z_index = 110                 # 閉じかけのデッキ作りの画面（100）より上
	set_process(true)
	_keep_visible(true)           # 開いたとき、選ばれている行（保存した箱・新しい版で選んでおいた箱）まで一覧を送る


# ================================================================ 卓から呼ぶ
## 題の画面：選びなおした・LAB で出し分けが変わった。
func refresh() -> void:
	_view_id = ""
	_keep_visible()
	queue_redraw()


## 待ち合わせ：親がパターンを選ぶ画面を開く。
func pick_open(id: String, build: String) -> void:
	mode = "pick"
	pk_id = id
	pk_build = build if MODES.has(build) else String(Patterns.builds_of(id)[0])
	hot = ""
	_view_id = ""
	_keep_visible(true)
	queue_redraw()


func pick_close() -> void:
	if mode != "pick":
		return
	mode = ""
	hot = ""
	_view_id = ""
	t.pattern_restore()           # 見ていた箱から、この部屋のパターンの箱へ戻す
	queue_redraw()


## 「この箱のことば」を開く。gate＝試合（かデッキ作り）の前の1枚。
func words_open(id: String, gate: bool, build: String = "preset") -> void:
	mode = "words"
	_frame = Rect2()
	w_id = id
	w_gate = gate
	var over := Patterns.apply(id, build)
	w_rows = Patterns.words(id, over)
	w_rules = Patterns.rules_extra(id, over)
	w_t = 0.0
	w_sent = false
	w_shown = 0 if gate else w_rows.size()
	hot = ""
	queue_redraw()


func words_close() -> void:
	if mode != "words":
		return
	mode = ""
	w_gate = false
	hot = ""
	queue_redraw()


## 試合の前の1枚を出している間は、卓の時計とボットを止める。
func hold() -> bool:
	return mode == "words" and w_gate


## 「ルールのつまみ」の板を開く（題の画面・待ち合わせ。変えられるのは親だけ。ほかの人は見るだけ）。
func opts_open() -> void:
	mode = "opts"
	_frame = Rect2()
	hot = ""
	queue_redraw()


## 重ねる画面（選び画面・この箱のことば・ルールのつまみ）を出しているか。
func modal() -> bool:
	return mode != ""


## 用意された山で、いま選んでいる山。
func deck() -> String:
	var ps: Array = Cards.presets()
	if ps.is_empty():
		return ""
	return String(t.deck_pick) if ps.has(String(t.deck_pick)) else String(ps[0])


# ================================================================ 進行
func _process(delta: float) -> void:
	if t == null:
		return
	var ph := String(t.phase)
	if ph != _last_phase:
		_last_phase = ph
		hot = ""
		_mp = Vector2(-1.0, -1.0)
		_view_id = ""
		if mode == "pick" and ph != "lobby":
			pick_close()
		if mode == "words" and not (ph in ["play", "build", "over", "lobby"]):
			words_close()
		if ph == "title":
			t.title_enter()
		queue_redraw()
	if mode == "pick" and bool(t.lob.get("started", false)):
		pick_close()
	if mode != "words":
		return
	w_t += delta
	if w_shown < w_rows.size() and w_t >= (0.35 + 0.45 * w_shown) / maxf(0.5, float(t.speed)):
		w_shown += 1
		t.sfx.play("pick")
		queue_redraw()
	if not w_gate or not bool(t.online):
		return
	# オンライン：親が押すか、10 秒で親の画面が進める。親から届かないときは、自分の画面だけ閉じる
	if w_t >= WORDS_AUTO and not w_sent and bool(t._is_host()):
		w_sent = true
		t.words_go()
	if w_t >= WORDS_SELF:
		t.words_timeout()
	elif int(w_t) != int(w_t - delta):
		queue_redraw()


# ================================================================ 操作（卓の _unhandled_input が先に渡す。true＝ここで使った）
func input(ev: InputEvent) -> bool:
	if t == null:
		return false
	var embedded: bool = mode == "" and _embedded()
	if mode == "" and not embedded:
		return false
	if ev is InputEventMouseMotion:
		_hover(ev.position)
		return mode != ""
	if ev is InputEventMouseButton and ev.pressed:
		_hover(ev.position)
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP or ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mode != "words" and _list_rect().has_point(ev.position):
				_scroll_by(-1 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
				return true
			return mode != ""
		if ev.button_index == MOUSE_BUTTON_LEFT:
			if hot != "":
				_click(hot)
				return true
			if mode == "words":
				# 札のどこを押しても進む：1回目で言葉を全部出し、次で進む（見るだけの札は、とじる）
				if w_shown < w_rows.size():
					w_shown = w_rows.size()
					queue_redraw()
				elif not w_gate:
					_click("wclose")
				elif not bool(t.online) or bool(t._is_host()):
					_click("wgo")
			return mode != ""
		return mode != ""
	if ev is InputEventMouseButton:
		return mode != ""
	if ev is InputEventKey and ev.pressed and not ev.echo and mode != "":
		var k: int = ev.keycode
		if k == KEY_NONE or k == KEY_UNKNOWN:
			k = ev.physical_keycode
		key(k)
		return true
	return mode != "" and ev is InputEventKey


## キー。題の画面では卓の _key から、重ねる画面では input から来る。true＝ここで使った。
func key(k: int) -> bool:
	if mode == "words":
		if k in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			_click("wgo" if w_gate else "wclose")
		elif k == KEY_ESCAPE and not w_gate:
			_click("wclose")
		return true
	if mode == "" and not _embedded():
		return false
	match k:
		KEY_UP, KEY_DOWN:
			var list := _list()
			var i := _index_of(list, _cur_id())
			var j := clampi(i + (1 if k == KEY_DOWN else -1), 0, list.size() - 1)
			if j != i:
				_pick_pattern(String(list[j].id))
			return true
		KEY_LEFT, KEY_RIGHT, KEY_D:
			var allowed: Array = Patterns.builds_of(_cur_id())
			var bi := allowed.find(_cur_build())
			var bj := posmod(bi + (-1 if k == KEY_LEFT else 1), allowed.size())
			_pick_build(String(allowed[bj]))
			return true
		KEY_1, KEY_2, KEY_3, KEY_4:
			var ps: Array = Cards.presets()
			if mode == "" and _cur_build() == "preset" and k - KEY_1 < ps.size():
				t.set_deck_pick(String(ps[k - KEY_1]))
				queue_redraw()
			return true
		KEY_ENTER, KEY_KP_ENTER:
			_click("go")
			return true
		KEY_ESCAPE:
			if mode == "pick":
				_click("close")
				return true
			if mode == "opts":
				_click("oclose")
				return true
	return mode == "pick"


func _hover(p: Vector2) -> void:
	_mp = p
	var h := _hot_at(p)
	if h != hot:
		hot = h
		queue_redraw()


func _hot_at(p: Vector2) -> String:
	for i in range(_hits.size() - 1, -1, -1):
		if (_hits[i][1] as Rect2).has_point(p):
			return String(_hits[i][0])
	return ""


func _click(id: String) -> void:
	if id.begins_with("x:"):
		return
	if id.begins_with("w:"):
		# ほかの言葉：押すと説明を出したままにする（もう一度押すと消す）
		var wi := int(id.substr(2))
		var wn := String(_rest[wi]) if wi < _rest.size() else ""
		_pin = "" if _pin == wn else wn
		queue_redraw()
		return
	if not id.begins_with("b:"):
		t.sfx.play("pick")        # 作り方の切り替えは、卓の _set_build_mode が鳴らす
	if id.begins_with("p:"):
		_pick_pattern(id.substr(2))
	elif id.begins_with("b:"):
		_pick_build(id.substr(2))
	elif id.begins_with("d:"):
		t.set_deck_pick(id.substr(2))
	elif id == "up":
		_scroll_by(-3)
	elif id == "dn":
		_scroll_by(3)
	elif id == "go":
		if mode == "pick":
			var id2 := pk_id
			var b2 := pk_build
			pick_close()
			t.net_pick(id2, b2)
		else:
			t.menu_start()
	elif id == "close":
		pick_close()
	elif id.begins_with("o:"):
		var oid := id.substr(2)
		if t.room_opt_can():
			t.room_opt_set(oid, RoomOpts.cycle(t.cur_room_opts(), oid)[oid])
	elif id == "oclose":
		mode = ""
		hot = ""
	elif id == "wgo":
		w_shown = w_rows.size()
		t.words_go()
	elif id == "wclose":
		words_close()
	elif id == "wlab":
		t.lab_open()
	queue_redraw()


func _pick_pattern(id: String) -> void:
	if mode == "pick":
		pk_id = id
		if not Patterns.builds_of(id).has(pk_build):
			pk_build = String(Patterns.builds_of(id)[0])
	else:
		t.set_pattern(id)
	_keep_visible()
	queue_redraw()


func _pick_build(m: String) -> void:
	if mode == "pick":
		if m != pk_build:
			t.sfx.play("pick")
		pk_build = m
	else:
		t._set_build_mode(m)
	queue_redraw()


func _scroll_by(n: int) -> void:
	var s := clampi(scroll + n, 0, maxi(0, _list().size() - ROWS))
	if s != scroll:
		scroll = s
		queue_redraw()


## 選ばれている行が見えるように一覧を送る。opened＝画面を開いたとき：見えていなければ上から2行目に置く（続きの箱も一緒に見える）。
func _keep_visible(opened := false) -> void:
	var list := _list()
	var i := _index_of(list, _cur_id())
	if opened and (i < scroll or i >= scroll + ROWS):
		scroll = maxi(0, i - 1)
	if i < scroll:
		scroll = i
	elif i >= scroll + ROWS:
		scroll = i - ROWS + 1
	scroll = clampi(scroll, 0, maxi(0, list.size() - ROWS))


# ================================================================ 読むもの
func _o() -> Vector2:
	return Vector2(roundf((float(t.sz.x) - 1920.0) * 0.5), roundf((float(t.sz.y) - 1080.0) * 0.5))


## 選び画面の原点。待ち合わせに重ねるときは、枠（高さ 846）が画面の縦のまんなかに来るよう下げる。
func _po() -> Vector2:
	return _o() + (Vector2(0.0, 57.0) if mode == "pick" else Vector2.ZERO)


func _cur_id() -> String:
	return pk_id if mode == "pick" else String(t.pattern)


func _cur_build() -> String:
	return pk_build if mode == "pick" else String(t.build_mode)


func _list() -> Array:
	return Patterns.shown(bool(Lab.val("show_wip", false)), _cur_id())


func _index_of(list: Array, id: String) -> int:
	for i in list.size():
		if String(list[i].id) == id:
			return i
	return 0


func _list_rect() -> Rect2:
	return Rect2(_po() + Vector2(LIST_X, LIST_Y), Vector2(LIST_W, (ROWS - 1) * ROW_PITCH + ROW_H))


## 見ているパターンの箱へ切り替える（題の画面と、始まる前の待ち合わせでだけ呼ぶ＝試合の最中に箱は変えない）。
func _view(id: String) -> void:
	var key := id + "/" + _cur_build()
	if key == _view_id and Cards.pool_id() == String(Patterns.get_def(id).pool):
		return
	_view_id = key
	_pin = ""
	_over = Patterns.apply(id, _cur_build())
	_gloss = Patterns.glossary(id, _over)


func _add(id: String, r: Rect2) -> bool:
	_hits.append([id, r])
	return hot == id


## 当たりの印から四角を引く（試験が、押す場所を知るために使う）。
func rect_of(id: String) -> Rect2:
	for h in _hits:
		if String(h[0]) == id:
			return h[1]
	return Rect2()


# ================================================================ 描く
func _draw() -> void:
	if t == null or look == null:
		return
	_hits = []
	U.up = t.ph != null
	_paint()
	U.up = false
	# 並びが動いた（送った・選びなおした）あとは、同じ場所のマウスが別の物に触れている
	var h := _hot_at(_mp)
	if h != hot:
		hot = h
		queue_redraw()


## スマホ：いま描いている画面で、使っている所（phone.gd が、ここを大きく写す）。
func roi() -> Rect2:
	match mode:
		"pick":
			return Rect2(_po() + Vector2(144, 60), Vector2(1632, 846))
		"words", "opts":
			return _frame.grow(6.0) if _frame.size.x > 0.0 else Rect2()
	return Rect2(_o() + Vector2(162, 72), Vector2(1596, 822))


func _paint() -> void:
	if mode == "pick":
		look.m_dim(self, true)
		_draw_picker(true)
	elif mode == "words":
		look.m_dim(self)
		_draw_words()
	elif mode == "opts":
		look.m_dim(self, true)
		_draw_opts()
	elif _embedded():
		_draw_picker(false)


## 題の画面に、選び画面を埋めこんで出すか（スマホは「箱をえらぶ」、PC はホームの「ほかの箱・作り方」を開いたとき）。
func _embedded() -> bool:
	if String(t.phase) != "title":
		return false
	if t.ph != null:
		return t.ph.picker
	return t.home == null or not t.home.on()


func _draw_picker(pick: bool) -> void:
	var L = look
	var o := _po()
	var cur := _cur_id()
	_view(cur)
	var d := Patterns.get_def(cur)
	var list := _list()
	var n := list.size()
	var many := n > ROWS
	scroll = clampi(scroll, 0, maxi(0, n - ROWS))
	if pick:
		var pr := Rect2(o + Vector2(144, 60), Vector2(1632, 846))
		L.frame_box(self, pr, 3.0, 3, L.INK2)
		L.tl_bold(self, L.f_head, o + Vector2(180, 114), "パターンを選ぶ", 48, L.BONE)
		L.tl(self, L.f_body, o + Vector2(540, 123), "決めると、この部屋の全員に同じパターンが届く。", 16, L.BONE_SOFT)
		var cr := Rect2(o + Vector2(1590, 90), Vector2(150, 48))
		L.m_btn(self, cr, "とじる", "", _add("close", cr))
	# ---- ① パターン（縦の並び）
	L.m_head(self, o + Vector2(LIST_X, 186), "①", "パターン　%d" % n, LIST_W)
	var row_w := LIST_W - (48.0 if many else 0.0)
	for i in mini(ROWS, n - scroll):
		var p: Dictionary = list[scroll + i]
		var r := Rect2(o + Vector2(LIST_X, LIST_Y + i * ROW_PITCH), Vector2(row_w, ROW_H))
		_row(r, p, String(p.id) == cur, _add("p:" + String(p.id), r))
	if many:
		var sx := o.x + LIST_X + LIST_W - 36.0
		var top := Rect2(sx, o.y + LIST_Y, 36.0, 42.0)
		var bot := Rect2(sx, o.y + LIST_Y + (ROWS - 1) * ROW_PITCH + ROW_H - 42.0, 36.0, 42.0)
		L.m_btn(self, top, "▲", "" if scroll > 0 else "off", _add("up", top if t.ph == null else top.grow(24.0)))
		L.m_btn(self, bot, "▼", "" if scroll < n - ROWS else "off", _add("dn", bot if t.ph == null else bot.grow(24.0)))
		# いま見えている範囲
		var tr := Rect2(sx + 15.0, top.end.y + 9.0, 6.0, bot.position.y - top.end.y - 18.0)
		draw_rect(tr, Color(L.BONE, 0.2))
		var th := maxf(24.0, roundf(tr.size.y * ROWS / n))
		var ty := tr.position.y + roundf((tr.size.y - th) * float(scroll) / maxf(1.0, float(n - ROWS)))
		draw_rect(Rect2(tr.position.x, ty, 6.0, th), L.BONE)
	# ---- 選んだパターン（右上）：名前・作った人・一文・新しく試す言葉の説明・ほかの言葉
	var b1 := Rect2(o + Vector2(BOX_X, 180), Vector2(BOX_W, 336))
	L.plate(self, b1, L.LINE, "main")
	if L.plate_kind != "old":
		b1.position.y -= 6.0      # 太い枠の下の辺に、最後の行を掛けない
	var x := b1.position.x + 30.0
	var w := b1.size.x - 60.0
	var side := ""
	if String(d.get("by", "")) != "":
		side = "作：" + String(d.by)
	if String(d.get("status", "ok")) == "wip":
		side = "作りかけ" + ("　" + side if side != "" else "")
	side = (side + "　" if side != "" else "") + PoolVer.tag(String(d.pool))
	var side_w: float = U.tsize(L.f_body, side, 16).x + (24.0 if side != "" else 0.0)
	L.t_r(self, L.f_body, Vector2(b1.end.x - 30.0, b1.position.y + 51.0), side, 16, L.BONE_SOFT)
	var nm := String(d.name)
	var nfs := 48 if U.tsize(L.f_head, nm, 48).x + 3.0 <= w - side_w else 32
	L.tl_bold(self, L.f_head, Vector2(x, b1.position.y + 45.0), L.clip_n(nm, nfs, w - side_w), nfs, L.BONE)
	var yy := b1.position.y + 96.0
	for row in L.wrap_nice(L.f_body, 16, String(d.get("note", "")), w).slice(0, 2):
		L.tl(self, L.f_body, Vector2(x, yy), String(row), 16, L.BONE)
		yy += 24.0
	yy += 18.0
	var fresh: Array = Patterns.words(cur, _over)
	var names: Array = []
	var col := 0.0
	for e in fresh:
		names.append(Patterns.bare(String(e.name)))
		col = maxf(col, L.m_chip_w(String(e.name)))
	var rest: Array = []
	var rule_tip: Array = []
	for e in _gloss:
		if names.has(Patterns.bare(String(e.name))):
			continue
		rest.append(e)
		if String(e.kind) == "rule":
			rule_tip.append("%s：%s" % [String(e.name), String(e.desc)])
	if fresh.is_empty():
		L.tl(self, L.f_body, Vector2(x, yy), "新しく試す言葉は無い。", 16, L.BONE_SOFT)
		yy += 36.0
	# 言葉の説明は1行。長い説明（横取り権など）は、下の「ほかの言葉」と決まりの行が今までどおり入るだけの空きがあれば2行
	var desc_w := w - col - 15.0
	var tail := 0.0 if rest.is_empty() else 42.0 + 24.0 * float(clampi(rule_tip.size(), 1, 2) - 1)
	var spare := floori((b1.end.y - 18.0 - tail - (yy + 36.0 * fresh.size())) / 24.0)
	for e in fresh:
		L.m_chip(self, Vector2(x, yy), String(e.name), true)
		var rows: Array = _desc_rows(16, String(e.desc), desc_w)
		if rows.size() > 1 and spare > 0:
			spare -= 1
			if rows.size() > 2:
				rows = [rows[0], L.clip16("".join(PackedStringArray(rows.slice(1))), desc_w)]
		else:
			rows = [L.clip16(String(e.desc), desc_w)]
		for i in rows.size():
			L.tl(self, L.f_body, Vector2(x + col + 15.0, yy + 24.0 * i), String(rows[i]), 16, L.BONE)
		yy += 36.0 + 24.0 * (rows.size() - 1)
	if not rest.is_empty():
		yy += 6.0
		L.tl(self, L.f_body, Vector2(x, yy), "ほかの言葉", 16, L.BONE_SOFT)
		var cx := x + (99.0 if not U.up else U.tsize(L.f_body, "ほかの言葉", 16).x + 15.0)
		var tip := ""
		var pinned := ""
		_rest = []
		for i in rest.size():
			var e: Dictionary = rest[i]
			_rest.append(String(e.name))
			var cw: float = L.m_chip_w(String(e.name))
			if cx + cw > x + w:
				L.tl(self, L.f_body, Vector2(cx, yy), "…", 16, L.BONE_SOFT)      # 入りきらない言葉（いまの箱には無い）
				break
			var hov := _add("w:%d" % i, Rect2(cx - 3.0, yy - 15.0, cw + 6.0, 30.0))
			var pin := _pin == String(e.name)
			L.m_chip(self, Vector2(cx, yy), String(e.name), false, hov or pin)
			if hov:
				tip = "%s：%s" % [String(e.name), String(e.desc)]
			if pin:
				pinned = "%s：%s" % [String(e.name), String(e.desc)]
			cx += cw + 12.0
		yy += 36.0
		if tip == "":
			tip = pinned
		# 説明は2行まで（箱の残りが1行ぶんなら1行）。入りきらないぶんは「…」で切る
		var room := 2 if yy + 24.0 <= b1.end.y - 18.0 else 1
		if tip != "":
			var rows: Array = Array(U.wrap_text(L.f_body, 16, tip, w))
			if rows.size() > room:
				var last := "".join(PackedStringArray(rows.slice(room - 1)))
				rows = rows.slice(0, room - 1)
				rows.append(L.clip16(last, w))
			for row in rows:
				L.tl(self, L.f_body, Vector2(x, yy), String(row), 16, L.BONE)
				yy += 24.0
		elif not rule_tip.is_empty():
			# 決まりの上書き（後攻の最初のマナなど）は、触れなくても読めるように最初から出す（1つ1行）
			for i in mini(room, rule_tip.size()):
				var line := String(rule_tip[i])
				if i == room - 1 and rule_tip.size() > room:
					line = "　".join(PackedStringArray(rule_tip.slice(i)))
				L.tl(self, L.f_body, Vector2(x, yy), L.clip16(line, w), 16, L.BONE)
				yy += 24.0
		else:
			L.tl(self, L.f_body, Vector2(x, yy), "言葉に触れるか押すと、説明が出る。", 16, Color(L.BONE, 0.35))
	# ---- ② デッキの作り方 → ③ 山 → はじめる（右下）
	var b2 := Rect2(o + Vector2(BOX_X, 534), Vector2(BOX_W, 336))
	L.plate(self, b2.grow_side(SIDE_TOP, -6.0) if L.plate_kind != "old" else b2, L.LINE, "sub")
	L.m_head(self, Vector2(x, b2.position.y + 30.0), "②", "デッキの作り方", w)
	var allowed: Array = Patterns.builds_of(cur)
	var bm := _cur_build()
	var tw := roundf((w + 12.0) / MODES.size())
	for i in MODES.size():
		var m := String(MODES[i])
		var tr2 := Rect2(x + i * tw, b2.position.y + 51.0, tw - 12.0, 42.0)
		var ok := allowed.has(m)
		var hov2 := _add(("b:" if ok else "x:") + m, tr2)
		L.m_btn(self, tr2, String(TAB_NAME.get(m, t.BUILD_NAME[m])), ("on" if m == bm else "tab") if ok else "off", hov2)
		if ok and Patterns.build_is_new(m):
			_new_mark(Vector2(tr2.end.x - 6.0, tr2.position.y))
	L.tl(self, L.f_body, Vector2(x, b2.position.y + 117.0), _build_line(bm), 16, L.BONE)
	if allowed.size() < MODES.size():
		# 選べない作り方は薄くして、理由を一言
		var why := "このパターンで選べるのは、明るい作り方だけ。"
		if allowed.size() == 1 and not Cards.can_build():
			why = "この箱は %d 枚。用意された山で遊ぶ。" % Cards.box().size()
		L.tl(self, L.f_body, Vector2(x, b2.position.y + 141.0), why, 16, L.BONE_SOFT)
	var hy := b2.position.y + 180.0
	var cy := b2.position.y + 201.0
	var go := Rect2(b2.end.x - 30.0 - 294.0, cy, 294.0, DECK_H)
	var dw := w - 294.0 - 24.0
	if pick:
		L.m_head(self, Vector2(x, hy), "③", "山", dw)
		var s3 := "山は席で決まる。席の札に、持つ山の名前が出る。" if bm == "preset" else "山は、はじめてから全員で作る。"
		L.tl(self, L.f_body, Vector2(x, cy + 24.0), s3, 16, L.BONE)
		L.tl(self, L.f_body, Vector2(x, cy + 48.0), "玉座戦（個人戦）にするときは、待ち合わせの「デッキの作り方」で。", 16, L.BONE_SOFT)
	elif bm == "preset":
		L.m_head(self, Vector2(x, hy), "③", "あなたの山", dw)
		var ps: Array = Cards.presets()
		var pn := maxi(1, ps.size())
		var cw2 := floorf((dw - 18.0 * (pn - 1)) / pn)
		for i in ps.size():
			var k := String(ps[i])
			var r3 := Rect2(x + i * (cw2 + 18.0), cy, cw2, DECK_H)
			_deck_card(r3, k, k == deck(), _add("d:" + k, r3))
	else:
		L.m_head(self, Vector2(x, hy), "③", "山は、はじめてから作る", dw)
		var y3 := cy + 24.0
		for row in Array(U.wrap_text(L.f_body, 16, String(t.BUILD_SOLO.get(bm, "")), dw)).slice(0, 3):
			L.tl(self, L.f_body, Vector2(x, y3), String(row), 16, L.BONE_SOFT)
			y3 += 24.0
	L.m_btn(self, go, "これにする" if pick else "はじめる", "cta", _add("go", go), 32)
	# 部屋のつまみ：ふだんと違う項目だけを1行で（無ければ出さない）
	var opts: Dictionary = t.cur_room_opts()
	if Cards.uncolored():
		opts.erase("colors")
		opts.erase("pack_mode")
	var ot := RoomOpts.text(opts)
	if ot != "" and not pick:
		L.tl(self, L.f_body, Vector2(x, b2.end.y + 27.0), L.clip16(ot, w), 16, L.C_ATK)


## 「ルールのつまみ」の板：1つまみ1行。値を押すと次の値へ（親だけ）。二番勝負だけの項目は、ほかの作り方では薄く。
func _draw_opts() -> void:
	var L = look
	var o := _po()
	var rows: Array = RoomOpts.LIST
	if Cards.uncolored():
		rows = rows.filter(func(d): return String(d.id) not in ["colors", "pack_mode"])
	var h := 192.0 + rows.size() * 66.0
	var pr := Rect2(L.snap(o + Vector2(960.0 - 480.0, 540.0 - h * 0.5)), Vector2(960, h))
	_frame = pr
	L.frame_box(self, pr, 3.0, 3, L.INK2)
	L.tl_bold(self, L.f_head, pr.position + Vector2(36, 54), "ルールのつまみ", 48, L.BONE)
	var can: bool = t.room_opt_can()
	L.tl(self, L.f_body, pr.position + Vector2(36, 102), "この部屋の遊び方を調整する。" + ("押すと次の値へ。" if can else "変えられるのは、いちばん若い席の人。"), 16, L.BONE_SOFT)
	var cr := Rect2(pr.end.x - 186.0, pr.position.y + 30.0, 150.0, 48.0)
	L.m_btn(self, cr, "とじる", "", _add("oclose", cr))
	var cur: Dictionary = t.cur_room_opts()
	var bm := String(t.lob.get("build", "preset")) if bool(t.online) else String(t.build_mode)
	var y := pr.position.y + 150.0
	for d in rows:
		var id := String(d.id)
		var only := String(d.get("only", ""))
		var dim := only != "" and only != bm
		var differs := RoomOpts.index_of(id, cur[id]) != RoomOpts.index_of(id, d.def)
		L.tl(self, L.f_head, Vector2(pr.position.x + 36.0, y + 24.0), String(d.name), 16, Color(L.BONE, 0.4) if dim else L.BONE)
		if only != "":
			L.tl(self, L.f_body, Vector2(pr.position.x + 36.0, y + 48.0), "二番勝負だけ", 16, Color(L.BONE, 0.35))
		var vr := Rect2(pr.position.x + 330.0, y, 594.0, 48.0)
		var label := RoomOpts.value_name(id, cur[id])
		if id == "build_min" and int(cur[id]) < 0:
			label = "既定（二番勝負 10分・チャーム 13分・ほか なし）"
		L.m_btn(self, vr, label, "on" if differs else "tab", _add("o:" + id, vr) if can else false)
		y += 66.0

## 一覧の1つぶん：名前と、新しく試す言葉の小札（印）だけ。選んでいるものは塗り、作りかけは点線の枠（作った人と一文は右の板）。
func _row(r: Rect2, p: Dictionary, on: bool, hov: bool) -> void:
	var L = look
	var wip := String(p.get("status", "ok")) == "wip"
	if on:
		L.stair(self, r, 3.0, 2, L.BONE)
	else:
		L.stair(self, r, 3.0, 2, L.INK if hov else L.INK2)
		if wip:
			L.dash_rect(self, r, 3.0, 6.0, 6.0, L.BONE if hov else L.BONE_SOFT)
		else:
			L.stair_frame(self, r, 3.0, 2, L.BONE if hov else L.BONE_SOFT)
	var fg: Color = L.INK2 if on else L.BONE
	var x := r.position.x + 18.0
	var inner := r.size.x - 36.0
	var nm := String(p.name)
	var fs := 32 if U.tsize(L.f_head, nm, 32).x + 2.0 <= inner else 16
	L.tl_bold(self, L.f_head, Vector2(x, r.position.y + 27.0), L.clip_n(nm, fs, inner), fs, fg)
	var cx := x
	for kw in (p.get("kws", []) as Array).slice(0, 3):
		cx = L.m_chip(self, Vector2(cx, r.position.y + 60.0), String(kw), true, false, on).end.x + 9.0
	if Patterns.is_new(String(p.id)):
		_new_mark(Vector2(r.end.x - 33.0, r.position.y + 27.0))


## デッキの作り方の一言。二番勝負は、開ける枚数が「山の色」の決まりで変わる（色あり＝8 パック 40 枚・なし＝6 パック 30 枚）。
func _build_line(bm: String) -> String:
	if bm != "swap":
		return String(BUILD_LINE.get(bm, ""))
	var ov: Dictionary = _over.duplicate()
	ov.merge(RoomOpts.rules_over(t.cur_room_opts()), true)
	var col := 0 if Cards.uncolored() else maxi(0, int(ov.get("colors", 0)))
	var pd: Dictionary = Cards.pack_def("each", col)
	var n := int(pd.packs) * int(pd.size)
	var head := "1人 %d パック（%d 枚）をむき、" % [int(pd.packs), n]
	if col > 0:
		return head + "使う色を%dつ選ぶ。両どなりと札を交換して山を作り、左と1戦目、右と2戦目。" % col
	return head + "両どなりと札を交換して山を作る。左と1戦目、右と2戦目。2戦で順位。"


## 「新」の印：この版で足した箱・遊び方に付ける小さな札（動かせる＝緑と同じ色。c は札の真ん中）。
func _new_mark(c: Vector2) -> void:
	var L = look
	var r := Rect2(Vector2(roundf(c.x) - 15.0, roundf(c.y) - 15.0), Vector2(30.0, 30.0))
	L.stair(self, r, 3.0, 1, L.C_ACT)
	L.tc(self, L.f_head, r.get_center(), "新", 16, L.INK2)


func _deck_card(r: Rect2, k: String, on: bool, hov: bool) -> void:
	var L = look
	if on:
		L.stair(self, r, 3.0, 2, L.BONE)
	else:
		L.stair(self, r, 3.0, 2, L.INK if hov else L.INK2)
		L.stair_frame(self, r, 3.0, 2, L.BONE if hov else L.BONE_SOFT)
	var fg: Color = L.INK2 if on else L.BONE
	var nm := Cards.preset_name(k)
	var tw := r.size.x - 36.0
	var fs := 32 if U.tsize(L.f_head, nm, 32).x + 2.0 <= tw else 16
	L.tl_bold(self, L.f_head, Vector2(r.position.x + 18.0, r.position.y + 27.0), L.clip_n(nm, fs, tw), fs, fg)
	var yy := r.position.y + 60.0
	for row in note_rows(k, tw):
		L.tl(self, L.f_body, Vector2(r.position.x + 18.0, yy), String(row), 16, Color(fg, 0.75))
		yy += 21.0


## 山の札の一文：3行まで。句読点と文節の切れ目で折り返す（「守／り」「譲っ／たら」のような語の途中では切らない。12-17 astra-lead r2 ⑥）。
## 3行に入らないときだけ、今までどおり字で折り返して3行目を「…」で切る。
func note_rows(k: String, tw: float) -> Array:
	var s := Cards.preset_note(k)
	var rows: Array = _wrap_note(look.f_body, 16, s, tw, 3)
	if rows.is_empty():
		rows = look.wrap_nice(look.f_body, 16, s, tw)
		if rows.size() > 3:
			var last := "".join(PackedStringArray(rows.slice(2)))
			rows = rows.slice(0, 2)
			rows.append(look.clip16(last, tw))
	return rows


## 言葉の説明の折り返し：山の一文と同じく、句読点・文節の切れ目で（語の途中で切らない。「毎手／番」「共有／のマナ」「ダメージ／を」を無くす）。
## 広い札なので、1行の重さは軽く（行が1つ増えても良い切れ目を選ぶ。字で折り返した行の数＋1 まで）、行の長さがそろう方を少し好む。
## 行の終わりの「、。」はぶら下げる（前の U.wrap_text と同じ。「…攻撃する直前、／その敵に…」のような今の切り方は変えない）。
func _desc_rows(fs: int, s: String, width: float) -> Array:
	var rows: Array = Array(U.wrap_text(look.f_body, fs, s, width))
	if rows.size() <= 1:
		return rows
	var nice := _wrap_note(look.f_body, fs, s, width, rows.size() + 1, 0.5, 0.0, 0.5, true)
	return nice if not nice.is_empty() else look.wrap_nice(look.f_body, fs, s, width)


## 句読点・文節の切れ目を優先した折り返し（max_rows 行まで。入らなければ []）。
## 切る所の重さ（_cut_cost）を足した、いちばん軽い切り方を選ぶ。足すもの：1行ごとに line_cost／short が 0 でなければ、
## 最後でない行が幅の半分足らずで short・最後の行が短すぎれば 2／balance が 0 でなければ、どの行も余白の割合の2乗 × balance
## （山の札＝高さが限られるので行を少なく・短い行を避ける。言葉の説明＝広いので行の長さをそろえる）。
## hang＝行の終わりの「、。」は幅の外へ出してよい（ぶら下げ。U.wrap_text と同じ。言葉の説明の「…直前、／その敵に…」のような切り方を残す）。
## 同じ文と幅なら、前の答えを使う。
func _wrap_note(font: Font, fs: int, s: String, width: float, max_rows: int, line_cost: float = 2.0, short: float = 5.0, balance: float = 0.0, hang: bool = false) -> Array:
	var key := "%d|%d|%d|%s|%s|%s|%s|%s" % [fs, roundi(width), max_rows, str(line_cost), str(short), str(balance), str(hang), s]
	if _wrap_memo.has(key):
		return _wrap_memo[key]
	var n := s.length()
	var inf := 1.0e9
	var dp: Array = []        # dp[r][i]：先頭から i 字までを r 行に書いたときの重さ
	var back: Array = []      # back[r][i]：その r 行目の書き出しの位置
	for r in max_rows + 1:
		var a: Array = []
		a.resize(n + 1)
		a.fill(inf)
		dp.append(a)
		var bk: Array = []
		bk.resize(n + 1)
		bk.fill(-1)
		back.append(bk)
	dp[0][0] = 0.0
	for r in range(1, max_rows + 1):
		for i in range(1, n + 1):
			var c_end := 0.0 if i == n else _cut_cost(s, i)
			if c_end < 0.0:
				continue
			for j in range(i - 1, -1, -1):
				var line := s.substr(j, i - j).strip_edges()
				if hang and line.length() > 1 and CUT_HANG.contains(line[line.length() - 1]):
					line = line.substr(0, line.length() - 1)
				var lw: float = U.tsize(font, line, fs).x
				if lw > width:
					break
				if float(dp[r - 1][j]) >= inf:
					continue
				var c: float = float(dp[r - 1][j]) + c_end + line_cost
				if short > 0.0 and i < n and lw < width * 0.45:
					c += short
				if short > 0.0 and i == n and r > 1 and lw < width * 0.35:
					c += 2.0
				if balance > 0.0:
					c += balance * pow((width - lw) / width, 2.0)
				if c < float(dp[r][i]):
					dp[r][i] = c
					back[r][i] = j
	var best_r := -1
	for r in range(1, max_rows + 1):
		if float(dp[r][n]) < inf and (best_r < 0 or float(dp[r][n]) < float(dp[best_r][n])):
			best_r = r
	var out: Array = []
	if best_r > 0:
		var i := n
		for r in range(best_r, 0, -1):
			var j := int(back[r][i])
			out.push_front(s.substr(j, i - j).strip_edges())
			i = j
	_wrap_memo[key] = out
	return out


## s の i 字目の前で切るときの重さ。-1＝切れない（行の頭に来てはいけない字・行の終わりに残してはいけない字）。
## 0＝句読点・閉じかっこのあと／1＝助詞のあと（「を」はいつも、ほかの助詞は次が漢字・カタカナ・数のとき）／
## 4＝ひらがなから漢字・カタカナ・数へ移る所（文節の切れ目が多い）／30＝語の途中。
func _cut_cost(s: String, i: int) -> float:
	var a := s[i - 1]
	var b := s[i]
	if CUT_NO_HEAD.contains(b) or CUT_NO_TAIL.contains(a):
		return -1.0
	if CUT_PUNCT.contains(a):
		return 0.0
	if a == "を" or (CUT_PARTICLE.contains(a) and not _hira(b)):
		return 1.0
	if _hira(a) and not _hira(b):
		return 4.0
	return 30.0


static func _hira(c: String) -> bool:
	var u := c.unicode_at(0)
	return u >= 0x3041 and u <= 0x309F


## 「この箱のことば」：パターンの名前と、新しく試す言葉を3つまで（名前と1文）。
func _draw_words() -> void:
	var L = look
	var o := _o()
	var d := Patterns.get_def(w_id)
	var W := 1080.0
	var x0 := o.x + 420.0
	var x := x0 + 48.0
	var inner := W - 96.0
	var notes: Array = L.wrap_nice(L.f_body, 16, String(d.get("note", "")), inner).slice(0, 2)
	var col := 150.0
	for e in w_rows:
		col = maxf(col, (HomeView.word_w(L, String(e.name), 32) if L.shapes_on() else L.m_chip_w(String(e.name), 32)) + 30.0)
	var heights: Array = []
	var body := 0.0
	for e in w_rows:
		var ln: int = maxi(1, _desc_rows(32, String(e.desc), inner - col).size())
		heights.append(ln * 45.0 + 27.0)
		body += ln * 45.0 + 27.0
	if w_rows.is_empty():
		body = 72.0
	# 決まりの上書き（小さい字で、名前の小札と1文）
	var rcol := 0.0
	for e in w_rules:
		rcol = maxf(rcol, L.m_chip_w(String(e.name)) + 18.0)
	var r_heights: Array = []
	var rules_h := 0.0
	for e in w_rules:
		var rl: int = maxi(1, Array(U.wrap_text(L.f_body, 16, String(e.desc), inner - rcol)).size())
		r_heights.append(rl * 24.0 + 12.0)
		rules_h += rl * 24.0 + 12.0
	if not w_rules.is_empty():
		rules_h += 27.0
	var head_h := 150.0 + notes.size() * 24.0
	var H := head_h + 30.0 + body + rules_h + 12.0 + 66.0 + 36.0
	var y0 := o.y + roundf((1080.0 - H) * 0.5)
	var pr := Rect2(x0, y0, W, H)
	_frame = pr
	L.frame_box(self, pr, 3.0, 3, L.INK2)
	L.tl(self, L.f_body, Vector2(x, y0 + 39.0), "この箱のことば", 16, L.BONE_SOFT)
	if String(d.get("by", "")) != "":
		L.t_r(self, L.f_body, Vector2(pr.end.x - 48.0, y0 + 39.0), PoolVer.tag(String(d.pool)) + "　作：" + String(d.by), 16, L.BONE_SOFT)
	var nm := String(d.name)
	var nfs := 48 if U.tsize(L.f_head, nm, 48).x + 3.0 <= inner else 32
	L.tl_bold(self, L.f_head, Vector2(x, y0 + 93.0), L.clip_n(nm, nfs, inner), nfs, L.BONE)
	var yy := y0 + 144.0
	for row in notes:
		L.tl(self, L.f_body, Vector2(x, yy), String(row), 16, L.BONE)
		yy += 24.0
	L.dash_line(self, Vector2(x, yy + 3.0), Vector2(pr.end.x - 48.0, yy + 3.0), 3.0, 3.0, 9.0, Color(L.BONE, 0.3))
	yy = y0 + head_h + 30.0
	if w_rows.is_empty():
		L.tl(self, L.f_body, Vector2(x, yy + 21.0), "新しく試す言葉は無い。", 32, L.BONE_SOFT)
	for i in w_rows.size():
		var e: Dictionary = w_rows[i]
		if i < w_shown:
			if L.shapes_on():
				HomeView.word_head(self, L, Vector2(x, yy + 21.0), String(e.name), 32)
			else:
				L.m_chip(self, Vector2(x, yy + 21.0), String(e.name), true, false, false, 32)
			var ly := yy + 21.0
			for row in _desc_rows(32, String(e.desc), inner - col):
				L.tl(self, L.f_body, Vector2(x + col, ly), String(row), 32, L.BONE)
				ly += 45.0
		yy += float(heights[i])
	if not w_rules.is_empty():
		yy += 6.0
		L.dash_line(self, Vector2(x, yy), Vector2(pr.end.x - 48.0, yy), 3.0, 3.0, 9.0, Color(L.BONE, 0.3))
		yy += 21.0
		if w_shown >= w_rows.size():
			for i in w_rules.size():
				var e: Dictionary = w_rules[i]
				var ry := yy + 12.0
				L.m_chip(self, Vector2(x, ry), String(e.name), false)
				for row in U.wrap_text(L.f_body, 16, String(e.desc), inner - rcol):
					L.tl(self, L.f_body, Vector2(x + rcol, ry), String(row), 16, L.BONE)
					ry += 24.0
				yy += float(r_heights[i])
	# ---- 下の段
	var by := pr.end.y - 36.0 - 66.0
	var go := Rect2(pr.end.x - 48.0 - 300.0, by, 300.0, 66.0)
	if L.shapes_on() and w_gate and not bool(t.online):      # 上の3つに無い能力も、場での絵と名前だけ
		var kx := x
		for k in Cards.pool_kws():
			var kn := String(Cards.kw_name(String(k)))
			if not HomeView.Power.has_icon(String(k)) or w_rows.any(func(e): return String(e.name) == kn):
				continue
			var kw := HomeView.word_w(L, kn, 16)
			if kx + kw > go.position.x - 24.0:
				break
			HomeView.word_head(self, L, Vector2(kx, by + 33.0), kn, 16)
			kx += kw + 30.0
	if not w_gate:
		L.m_btn(self, go, "とじる", "", _add("wclose", go), 32)
		var lr := Rect2(x, by + 12.0, 150.0, 42.0)
		L.m_btn(self, lr, "LAB（調整）", "", _add("wlab", lr))
	elif not bool(t.online):
		L.m_btn(self, go, "はじめる", "cta", _add("wgo", go), 32)
	else:
		var left := maxi(0, int(ceilf(WORDS_AUTO - w_t)))
		if bool(t._is_host()):
			L.m_btn(self, go, "はじめる", "cta", _add("wgo", go), 32)
			L.t_r(self, L.f_body, Vector2(go.position.x - 24.0, by + 33.0), "全員が同じ札を見ている。押すと全員が進む（あと %d 秒で進む）" % left, 16, L.BONE_SOFT)
		else:
			var hn := String(t.host_name())
			L.t_r(self, L.f_body, Vector2(pr.end.x - 48.0, by + 33.0), "%sが進める（あと %d 秒で進む）" % [(hn if hn != "" else "いちばん若い席の人"), left], 16, L.BONE)
