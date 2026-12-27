extends Node2D
## デッキを作る場面の画面。ルールは build.gd、つなぎは table.gd の「デッキを作る」節。
## 卓との約束：
##   signal act(a)                      画面からの行動（共通の席で書く）
##   setup(table, build, my_seat)       my_seat＝自分の共通の席（見るだけの人は -1）
##   on_action(a, ok, events)           行動が1つ通ったあと（自分のも、ほかの人のも）
##   send_failed(a)                     出した行動を送れなかった（待ちの印を外して、押し直せるようにする）
##   seats_changed()                    人が落ちた・戻った
##   finish()                           山が決まった：自分で閉じる（閉じ終えたら queue_free）
##   resized(sz)・mouse_move(p)・mouse_down(p)・mouse_up(p)・wheel(p, dir)・key(k) -> bool
##
## 場面（_scene）：
##   open  ＝S1 パックを開ける（シールドで、自分のパックが残っている間）。画面いっぱいを舞台に使う（右の見本の列は出さない）
##   split ＝S2 相方と分け合う（シールドは開け終えたあと。ドラフトは最後）
##   draft ＝S3 ドラフト（2:2 とひとりずつ）
## 座標は 1920×1080 の中で組み、画面が広いときはこの節ごと真ん中へ寄せる（position）。
## 状態は自分で変えない。行動を出して、on_action で届いた出来事に合わせて札を動かす（ルールの状態は build.gd だけが持つ）。
## 札（BCard）は key で持つ：置き場・取った札・めくった札は cid、ドラフトのパックの枠は "p:"+cid。1コマに作るのは 4 枚まで。
## 小さい札の面は look2.gd の draw_mini（絵・コスト・攻撃力/体力・キーワードの1字・条件つきの効果の印だけ。名前と文は右の見本に出す）。
## 使い回せる部品：BCard（小さい面つきの札）・_draw_pile_panel（山の板：名前・枚数・コストの図）と _grid（札の並べ方）・
##                 _draw_curve（コストの図）・_seat_token（席の小札）・_draw_taba_band（束の名前の帯）。

signal act(a: Dictionary)

const U = preload("res://src/battle/util.gd")
const Cards = preload("cards.gd")
const Build = preload("build.gd")
const Lab = preload("lab.gd")
const CardActor = preload("res://src/battle/card_actor.gd")
const BuildClock = preload("build_clock.gd")
const BloodView = preload("blood_view.gd")
const InkSheets = preload("res://src/battle/ink_sheets.gd")
const PackStage = preload("pack_stage.gd")


## この画面の札。mini＝小さい面（look.draw_mini）、そうでなければ ふつうの面（look.draw_card）。
class BCard extends "res://src/battle/card_actor.gd":
	var mini := false
	var named := false      # 小さい面の下に、名前の帯を付ける（交換の画面）
	var mid := false        # 手元の大きい札（文まで読める面。frames/kado.gd の "mid"）

	func _draw() -> void:
		if battle == null or battle.look == null:
			return
		if mini and battle.look.has_method("draw_mini"):
			battle.look.draw_mini(self)
		else:
			battle.look.draw_card(self)

	func sync_art() -> void:
		super()
		if mini and battle != null and battle.look != null and art.visible and battle.look.has_method("mini_window"):
			var wd: Dictionary = battle.look.mini_window(self)
			var cyv := float(wd.get("cy", 0.5))
			art.pop_on = bool(wd.get("pop", false))
			art.set_window(wd.rect, wd.rect, cyv, wd.rect, cyv, false)

	## 刷りが抜けるように消える（札と窓の絵の両方。札を薄くする modulate だけでは、窓の絵が薄れない）。
	## 札そのものは残す（消すなら vanish）。
	func fade_out(dur: float) -> void:
		if battle == null or battle.instant or not is_inside_tree() or mat == null:
			visible = false
			return
		shadow.modulate.a = 0.0
		rim.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_method(_set_both.bind("dissolve"), 0.0, 1.0, battle.D(dur))


const BASE := Vector2(1920, 1080)
const MAIN_X := 36.0               # 左の広い所（x 36〜1542）。右（x 1578〜）は見本と言葉の説明とボタン
const MAIN_W := 1506.0
const MAIN_CX := 789.0
const SIDE_X := 1578.0
const SIDE_W := 306.0
const SMALL_W := 84.0              # 置き場の小さい札
const PICK_W := 78.0               # 2:2 ドラフト中の「取った札」
const TRAY_W := 72.0               # 開封の画面の下の列
const REV_W := 318.0               # めくった札（大きい字の面）
const REV_PITCH := 354.0
const PACK_W := 132.0              # 2:2 ドラフトのパックの札（5枚×2段。札の右に名前の下で効果の文を出すので小さめ。数字の升は 4 のまま＝幅 130 以上）
const SOLO_W := 180.0              # ひとりずつのドラフトのパックの札（6枚を1列。札の下に効果の文）
const TILE_Y0 := 108.0             # ドラフトの札の枠の上端（いちばん上は名前の行）
const WORDS_Y := 558.0             # ドラフト：いまのパックに出ている言葉の説明（3行まで）
const DRAFT_BTN_Y := 660.0         # ドラフト：「これを取る」
const PICKS_Y := 732.0             # ドラフト：取った札の置き場
const SHOW_W := 280.0
const INSPECT_C := Vector2(1731, 294)
const STAGE_C := Vector2(960, 372) # 開封の舞台の真ん中（封をしたパック・めくる札の列）
const TRAY_X0 := 228.0
const TRAY_X1 := 1404.0
const TRAY_Y := 978.0
const LEG_BOTTOM := 855.0          # 右の列：この箱のことば（下端。行が増えたら上へ伸びる）
const CURVE_W := 264.0             # コストの図の幅
const HELP_BTN := Rect2(1842, 24, 42, 36)
const MAKE_PER_FRAME := 4
const WAIT_MS := 3500              # 出した行動の返事を待つ長さ（過ぎたら待ちの印を外して、押し直せるようにする）
const HEAD_Y := 42.0                # いちばん上の行（作り方の名前・いまやること・席の並び）
const STRIP_RIGHT := 1794.0        # 席の並びの右端

var table
var build
var my_seat := -1
var look
var vs := 0                        # 画面の席（見るだけの人は 0＝チーム0 を見せる）

var lay_cards: Node2D
var top: Node2D
var insp
var actors: Dictionary = {}        # key → BCard
var _tq: Dictionary = {}           # いまの置き場の目当て（key → {cid, mini, w, pos, sc, dim, hl, vis, cover, fd}）
var _queue: Array = []             # まだ作っていない札の key
var _from: Dictionary = {}         # 作るときに、どこから飛ばすか（key → {pos, sc, delay, dur}）
var _morph: Dictionary = {}        # 大きい面のまま、置き場へ飛んでいる最中の札（着いてから小さい面に替える）
var _hold: Dictionary = {}         # 飛んでくる札が着くまで隠しておく札（key → true）
var _busy: Dictionary = {}         # 返している最中の札（置き場の同期で動かさない）
var _top_keys: Dictionary = {}     # 飛んでいる間、いちばん上に出す札
var _hover_key := ""
var _press: Dictionary = {}        # 押している札 {key, pos}
var _drag_key := ""
var _split_at := 0                 # 山分けの「残りはおまかせ」を押した時刻（直後の連打で先へ進まないように）
var _pending: Dictionary = {}      # 動かす行動を出して、届くのを待っている札（key → 出した時刻）
var _sel_i := -1                   # ドラフトで選んでいる枠
var _mouse := Vector2.ZERO         # この画面の座標
var _scroll: Dictionary = {}       # 置き場ごとの縦の送り（段）
var _over: Dictionary = {}         # 置き場ごとの送れる段の数
var _done := false
var _wait := ""                    # 自分の行動の戻り待ち（"open"・"pick"）
var _wait_at := 0
var _redraw_t := 0.0
var _tick_t := 0.0
var _clock := 0.0
var _gen := 0                      # 置き場を組み直した回数（遅れて動かす札が、古い目当てへ行かないように）
var _btn_hover := -1
var _last_scene := ""
# ---- S1 開封
var rev: Array = []                # いまめくっている／めくった札
var rev_up: Array = []
var rev_glow: Array = []           # 箔つき：表になる前に縁が光っている
var rev_taba := ""
var rev_state := ""                # ""（封のまま）｜tear（封を切っている）｜flip（めくっている）｜shown（めくり終えた）
var _open_q: Array = []            # 届いた open の出来事（順にめくる）
var _rev_quick := false            # 時間切れで残りが開くときの、速い演出
var _rev_tw: Tween
var _rev_at := 0
var _tear := 0.0                   # 封を切る動きの進み（0〜1）
var stage = null                  # 開封の舞台（pack_stage.gd）
var _warm: Array = []              # 先に読んでおく絵（めくる瞬間に引っかからないように、1コマに1枚）
# ---- S2 分け合い
var _marks: Dictionary = {}        # 相方が動かしたばかりの札（cid → {t, seat}）
# ---- S3 ドラフト
var _pass_picks: Array = []        # この回に取られた札 [{seat, cid}]
var _tags: Array = []              # 飛んでいく札に付く「誰が取ったか」の小札 [{a, text, col}]
var _fly: Array = []               # パックから抜いて飛ばしている札（置き場の札より上に出す）
var _pack_in := ""                 # 次の同期で、新しいパックの札を入れるやり方（""｜pass｜deal）
var _pack_hold := false            # 相方が取った札を見せている間、次のパックへの切り替えを待たせている
var _held: Array = []              # 待たせている出来事（pass・round・split）
var _hold_tw: Tween
# ---- 右の列・説明
var _leg: Array = []               # この箱のことば [{id, kind, name, mark, desc, rect}]
var _leg_pool := ""
var _leg_top := 776.0              # 「この箱のことば」の見出しの高さ（_legend が決める）
var _leg_hover := ""
var _leg_lock := ""
var _help := false
var _seen: Dictionary = {}
# ---- 相方が触れている札（記録しない合図。チームシールド・束のシールド・2:2 ドラフト）
var _touch_sent := ""              # 最後に送った「触れている札」の key
var _touch_t := 0.0                # 次に送ってよいまでの間（毎秒 10 通の枠に収める）
var _mate_touch: Dictionary = {}   # 相方が触れている札 {key, t（残りの秒）}


## LAB の項目。スクリプトが読みこまれた後の最初の空き時間に登録する（デッキを作る前でも LAB の画面に並ぶ）。
## この台本は卓（table.gd）より先に読まれる。すぐ足すと LAB の最初の見出しが「デッキを作る」になり、
## 題の画面の LAB が最初に開く見出し（卓の「演出」）とずれる。卓が自分の項目を足し終えてから、後ろに足す
static func _static_init() -> void:
	if Engine.get_main_loop() != null:
		_lab_reg.call_deferred()
	else:
		_lab_reg()


static func _lab_reg() -> void:
	Lab.reg("open_speed", "開封の速さ", 1.0, 0.5, 3.0, 0.1, "デッキを作る", "×")
	PackStage.reg()


# ================================================================ 卓との約束
func setup(t, b, seat: int) -> void:
	table = t
	build = b
	my_seat = seat
	look = table.look
	vs = maxi(0, seat)
	if lay_cards == null:
		lay_cards = Node2D.new()
		add_child(lay_cards)
		insp = BCard.new()
		insp.setup(table, "", "show", SHOW_W)
		insp.visible = false
		insp.art_play = table.art_touch()
		add_child(insp)
		top = Node2D.new()
		top.draw.connect(_draw_top)
		add_child(top)
		stage = PackStage.new()
		stage.setup(self)
	_load_seen()
	resized(table.sz)
	_sync(0.0)
	set_process(true)
	# 相方が触れている札：中継の「記録しない合図」（f-battle の net.soft）。まだ無ければ何もしない
	if table.online and table.net != null and table.net.has_signal("soft") and not table.net.soft.is_connected(_on_net_soft):
		table.net.soft.connect(_on_net_soft)


func on_action(a: Dictionary, ok: bool, events: Array) -> void:
	if build == null or _done:
		return
	if _pack_hold:
		_release_hold()      # 待たせていたパックの切り替えを、先に済ませる
	if int(a.get("seat", -2)) == my_seat:
		# 自分の行動が戻ってきた（通っても、通らなくても）：待ちの印を外す
		match String(a.get("k", "")):
			"open", "pick":
				_wait = ""
			"move":
				_pending.erase(String(a.get("cid", "")))
	if String(a.get("k", "")) == "timeup" and ok:
		table._toast("時間切れ：残りを自動で決めた")
	var dur := 0.28
	var arcs: Array = []
	var cascade := false
	var beat := false        # この行動で、相方が取った札を見せ始めた
	var team := vs / 2
	for e in events:
		match String(e.t):
			"open":
				if int(e.seat) == vs and my_seat >= 0 and not table.instant:
					_open_q.append(e)
					if rev_state == "":
						_reveal(_open_q.pop_front())
				_redraw_t = maxf(_redraw_t, 0.2)
			"pick":
				var seat := int(e.seat)
				var cid := String(e.cid)
				_pass_picks.append({"seat": seat, "cid": cid})
				if seat == vs or _sel_i == int(e.i):
					_sel_i = -1
				if seat == vs or (build.mode() != "solo" and Build.team_of(seat) == team):
					if _take(cid, seat) and seat != vs:
						beat = true
				dur = 0.24
			"pass", "round", "split":
				if beat:
					_held.append(e)      # 相方が何を取ったかを見せてから、パックを替える
				else:
					dur = _pack_event(e)
			"move":
				if Build.team_of(int(e.seat)) == team:
					arcs.append(String(e.cid))
					if int(e.seat) != my_seat:
						_marks[String(e.cid)] = {"t": 1.1, "seat": int(e.seat)}
						table.sfx.play("slide", -6.0)
			"auto":
				_pending.clear()
				if int(e.team) == team:
					cascade = true
					table.sfx.play("deal")
					dur = 0.4
			"ready":
				if bool(e.on) and int(e.seat) != my_seat and Build.team_of(int(e.seat)) == team:
					table.sfx.play("stamp", -4.0)
	if not _held.is_empty():
		_pack_hold = true
		_hold_tw = create_tween()
		_hold_tw.tween_interval(table.D(0.6))
		_hold_tw.tween_callback(_release_hold)
	_sync(dur, arcs, cascade)


## パックが替わる出来事（pass＝敵チームと交換／round＝新しい巡／split＝取り終えた）を画面に出す。戻り値は、札を動かす長さ。
func _pack_event(e: Dictionary) -> float:
	_sel_i = -1
	match String(e.t):
		"pass", "round":
			var fresh := String(e.t) == "round"
			_pack_out(fresh)
			_begin_pack(fresh)
			return 0.4
		"split":
			_pack_out(true)
			_pass_picks = []
			return 0.45
	return 0.28


## 待たせていたパックの切り替えを、いま行う。
func _release_hold() -> void:
	if not _pack_hold:
		return
	_pack_hold = false
	if _hold_tw != null and _hold_tw.is_valid():
		_hold_tw.kill()
	var held := _held
	_held = []
	var dur := 0.28
	for e in held:
		dur = maxf(dur, _pack_event(e))
	_sync(dur)


## その席は、この回の札をもう取ったか（パックの切り替えを待たせている間は、全員が取り終えている）。
func _picked(seat: int) -> bool:
	return _pack_hold or build.has_picked(seat)


## 出した行動を送れなかった（卓が呼ぶ）：待ちの印を外して、同じボタンを押し直せるようにする。
func send_failed(a: Dictionary) -> void:
	if build == null or _done or int(a.get("seat", -2)) != my_seat:
		return
	match String(a.get("k", "")):
		"open", "pick":
			_wait = ""
		"move":
			_pending.erase(String(a.get("cid", "")))
	_sync(0.15)


func seats_changed() -> void:
	_redraw()


func finish() -> void:
	var live: bool = table != null and not table.instant and is_inside_tree()
	_done = true
	# 自分の席をボットが動かすときは、最後の1枚・山分けの始まり・決定が同じ瞬間に来る。
	# 待たせていた切り替えを済ませ、札を最後の並び（二つの山）へすぐ置いてから閉じる
	# （閉じる演出の間に札が動いていると、途中の位置のまま消えて、散らかって見える）
	if live and _pack_hold:
		_release_hold()
	_pack_hold = false
	_held = []
	_press = {}
	_drag_key = ""
	_help = false
	_leg_hover = ""
	_marks = {}      # 着いた札の枠と「〇〇が取った」の小札は、閉じる間は描き直されず止まって残るので消す
	_tags = []
	_set_hover("")
	if not live:
		queue_free()
		return
	_sync(0.0)
	table.sfx.play("bell")
	# 閉じる間は、下で始まった試合（手札・「対戦開始」の帯）より上に出しておく。帯（1.2 秒）が終わるまで覆ってから薄れる
	# ＝「山が決まった」と「対戦開始」が重ならない。先に動く側は、こちらの板に書く
	z_index = 100
	_redraw()
	var tw := create_tween()
	tw.tween_interval(table.D(1.35))
	tw.tween_callback(_cards_out)
	tw.tween_property(self, "modulate:a", 0.0, table.D(0.4))
	tw.tween_callback(queue_free)


## 画面を閉じるとき：札は、刷りが抜けるように消す（画面を薄くするだけでは、窓の絵が残る）。
func _cards_out() -> void:
	_queue = []
	for key in actors:
		var a = actors[key]
		if is_instance_valid(a) and a.visible:
			a.set_hl("")
			a.fade_out(0.3)
	if insp != null and is_instance_valid(insp) and insp.visible:
		insp.fade_out(0.3)


func resized(sz: Vector2) -> void:
	position = Vector2(roundf(maxf(0.0, sz.x - BASE.x) / 6.0) * 3.0, roundf(maxf(0.0, sz.y - BASE.y) / 6.0) * 3.0)
	_redraw()


func mouse_move(p: Vector2) -> void:
	_mouse = p - position
	if build == null or _done:
		return
	var bh := _btn_at(_mouse)
	if bh != _btn_hover:
		_btn_hover = bh
		top.queue_redraw()
	if _can_act():
		if not _press.is_empty() and _drag_key == "" and _mouse.distance_to(_press.pos) > 12.0:
			_drag_key = String(_press.key)
			var a = actors.get(_drag_key)
			if a != null:
				a.set_lift(1.0)
				lay_cards.move_child(a, -1)
			_set_hover("")
		if _drag_key != "":
			var d = actors.get(_drag_key)
			if d != null:
				d.go(_mouse, 0.0, _drag_sc(d), 0.0)
			_redraw()
			return
	_update_hover()
	if _scene() == "open":
		if stage.on():
			stage.move()
		elif rev_state == "":
			queue_redraw()     # 封をしたパックに触れたときの色


## 引っぱっている札の大きさ。
func _drag_sc(_a) -> float:
	return 1.06


## 「？」を押したか（スマホは、まわりも少し広く受ける）。
func _help_hit() -> bool:
	return HELP_BTN.grow(0.0 if table.ph == null else 30.0).has_point(_mouse)


func mouse_down(p: Vector2) -> void:
	_mouse = p - position
	if build == null or _done:
		return
	if _help:
		# 説明の吹き出しは、どこを押しても閉じる（押した先の働きは、そのまま通す）
		_help = false
		_redraw()
		if _help_hit():
			return
	elif _help_hit():
		_help = true
		table.sfx.play("pick", -6.0)
		_redraw()
		return
	var li := _leg_at(_mouse)
	if li != "":
		_leg_lock = "" if _leg_lock == li else li
		table.sfx.play("pick", -6.0)
		_refresh_dim()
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
	match _scene():
		"open":
			if stage.on():
				stage.down()
			elif rev_state == "" and _pack_rect().has_point(_mouse):
				_do_open(false)
			elif rev_state == "flip" and not _rev_quick and Time.get_ticks_msec() - _rev_at > 700:
				_rev_hurry()
		"split":
			var k := _card_at(_mouse)
			if k != "" and not _pending.has(k):
				_press = {"key": k, "pos": _mouse}
				var a = actors[k]
				a.go(a.position, 0.0, 0.94, 0.06)
		"draft":
			var k2 := _card_at(_mouse)
			if k2.begins_with("p:"):
				var i := _slot_of(k2.substr(2))
				if i >= 0 and not _pack_hold and build.can_pick(my_seat, i) and _wait == "":
					if _sel_i == i:
						_do_pick()
					else:
						_sel_i = i
						table.sfx.play("pick", -4.0)
						_sync(0.12)
						_update_inspect()


func mouse_up(p: Vector2) -> void:
	_mouse = p - position
	if build == null or _done:
		return
	stage.up()
	if _drag_key != "":
		var k := _drag_key
		_drag_key = ""
		_press = {}
		var z := _zone_at(_mouse)
		var from: int = build.zone_of(vs / 2, k)
		if z >= 0 and z != from and build.can_move(my_seat, k, z):
			_send_move(k, z)
			if _pending.has(k):
				var a = actors.get(k)
				if a != null:
					a.set_lift(0.0)
					a.go(a.position, 0.0, 0.94, 0.08)
		else:
			table.sfx.play("deny", -8.0)
			var b = actors.get(k)
			if b != null:
				b.set_lift(0.0)
		_sync(0.2)
		return
	if not _press.is_empty():
		var k2 := String(_press.key)
		_press = {}
		var to := _click_to(k2)
		if to >= 0:
			_send_move(k2, to)
		_sync(0.12)


func wheel(p: Vector2, dir: float) -> void:
	_mouse = p - position
	if build == null or _done:
		return
	var zn := _scroll_zone_at(_mouse)
	if zn == "" or int(_over.get(zn, 0)) <= 0:
		return
	_scroll[zn] = clampi(int(_scroll.get(zn, 0)) + (1 if dir > 0.0 else -1), 0, int(_over[zn]))
	_sync(0.12)


func key(k: int) -> bool:
	if build == null or _done:
		return false
	if k == KEY_H:
		_help = not _help
		_redraw()
		return true
	if k == KEY_ESCAPE and (_help or _leg_lock != ""):
		_help = false
		_leg_lock = ""
		_refresh_dim()
		_redraw()
		return true
	if not _can_act():
		return false
	match k:
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_help = false      # Space だけで進める人にも、説明の吹き出しを残さない
			for b in _btns():
				if bool(b.go) and bool(b.on):
					table.sfx.play("pick")
					(b.call as Callable).call()
					return true
			return false
		KEY_ESCAPE:
			if _drag_key != "":
				var a = actors.get(_drag_key)
				if a != null:
					a.set_lift(0.0)
				_drag_key = ""
				_press = {}
				_sync(0.2)
				return true
			if _sel_i >= 0:
				_sel_i = -1
				_sync(0.12)
				_update_inspect()
				return true
	return false


# ================================================================ 読む
func _can_act() -> bool:
	return my_seat >= 0 and not table.auto_me and not _done


func _mate() -> int:
	return vs ^ 1


func _names() -> Array:
	return table.build_names()


func _humans() -> Array:
	return table.build_humans()


## 席の呼び名（自分は「あなた」。見るだけの人には名前で）。
func _who(seat: int) -> String:
	if seat == my_seat:
		return "あなた"
	var n: Array = _names()
	return String(n[seat]) if seat < n.size() else "席%d" % (seat + 1)


func _ally(seat: int) -> bool:
	return Build.team_of(seat) == vs / 2


func _scene() -> String:
	if _pack_hold:
		return "draft"
	if build.mode() == "sealed":
		if my_seat >= 0 and (build.packs_left(vs) > 0 or rev_state != "" or not _open_q.is_empty()):
			return "open"
		return "split"
	if build.phase() == "split":
		return "split"
	return "draft"


func _solo() -> bool:
	return build.mode() == "solo"


func _pack_w() -> float:
	return SOLO_W if _solo() else PACK_W


func _taba_name(id: String) -> String:
	for tb in Cards.tabas():
		if String(tb.id) == id:
			return String(tb.name)
	return ""


func _taba_note(id: String) -> String:
	for tb in Cards.tabas():
		if String(tb.id) == id:
			return String(tb.note)
	return ""


func _foil(cid: String) -> bool:
	return Cards.plus_of(cid) > 0


func _sorted(cards: Array) -> Array:
	var a := cards.duplicate()
	a.sort_custom(Build.by_cost)
	return a


## 開封の速さ（LAB）で割った長さ。
func _od(x: float) -> float:
	return table.D(x) / clampf(float(Lab.val("open_speed", 1.0)), 0.5, 3.0)


## 札の言葉の説明 [[名前, 説明], …]（キーワード・条件つきの効果・箔）。箱の読み口から引く。
func _gloss_of(cid: String) -> Array:
	var c: Dictionary = Cards.get_card(cid)
	var out: Array = []
	for k in c.get("kw", []):
		out.append([Cards.kw_name(String(k)), Cards.kw_desc(String(k))])
	for t in Cards.trigs_of(c):
		out.append([Cards.trig_name(String(t)), Cards.trig_desc(String(t))])
	out.append_array(Cards.words_in(String(c.get("text", ""))))
	if int(c.get("plus", 0)) > 0:
		out.append(["＋", Cards.PLUS_DESC])
	if Cards.color_text(cid) != "":
		out.append([Cards.color_text(cid), Cards.color_desc()])
	var fl: String = look.flavor_aside(c, SHOW_W)
	if fl != "":
		out.append(["", fl])      # 札の文：触れている間だけ、いちばん下に（見出しなし）
	return out


# ================================================================ 置き場
## S2 の置き場 [{z, rect, kind, seat}]。z は build の置き場の番号（0＝チームの若い席の山、1＝もう一人、2＝使わない）。
func _zones() -> Array:
	var myz := vs & 1
	# 上は y 114 から：左上の「？ 箱の名前」（卓の隅のボタン。x 42〜330・y 66〜102）の下
	var out := [{"z": myz, "rect": Rect2(36, 114, 744, 600), "kind": "mine", "seat": vs},
		{"z": 1 - myz, "rect": Rect2(798, 114, 744, 600), "kind": "mate", "seat": _mate()}]
	if build.mode() != "draft":
		out.append({"z": 2, "rect": Rect2(36, 726, 1506, 318), "kind": "bench", "seat": -1})
	return out


## S3 の「取った札」の置き場。
func _pick_rows() -> Array:
	var h := 1044.0 - PICKS_Y
	if _solo():
		return [{"seat": vs, "rect": Rect2(36, PICKS_Y, 1506, h), "kind": "mine"}]
	return [{"seat": vs, "rect": Rect2(36, PICKS_Y, 744, h), "kind": "mine"}, {"seat": _mate(), "rect": Rect2(798, PICKS_Y, 744, h), "kind": "mate"}]


## 山の板の見出しの高さ（名前・枚数・コストの図）。「使わない」は名前と枚数だけ。
func _head_h(kind: String) -> float:
	return 48.0 if kind == "bench" else 120.0


func _area(r: Rect2, kind: String) -> Rect2:
	var hh := _head_h(kind)
	return Rect2(r.position.x + 12.0, r.position.y + hh, r.size.x - 24.0, r.size.y - hh - 12.0)


func _zone_at(q: Vector2) -> int:
	if _scene() != "split":
		return -1
	for zd in _zones():
		if (zd.rect as Rect2).has_point(q):
			return int(zd.z)
	return -1


func _scroll_zone_at(q: Vector2) -> String:
	match _scene():
		"split":
			for zd in _zones():
				if (zd.rect as Rect2).has_point(q):
					return "z%d" % int(zd.z)
		"draft":
			for pr in _pick_rows():
				if (pr.rect as Rect2).has_point(q):
					return "r%d" % int(pr.seat)
	return ""


## 札の並べ方：まず普通の間隔。入りきらなければ横に重ねて列を増やし（右どなりに隠れる幅を cover で渡す＝小さい札は体力をその分だけ左へ寄せる）、
## それでも無理なら縦にも重ね、最後は送る。
func _grid(r: Rect2, n: int, cw: float, zname: String) -> Array:
	var out: Array = []
	if n <= 0:
		_over[zname] = 0
		return out
	var ch := roundf(cw * 1.4)
	var gap := 6.0
	var px := cw + gap
	var py := ch + gap
	var cols := maxi(1, int((r.size.x + gap) / px))
	var rows := int(ceil(float(n) / float(cols)))
	var fit_rows := maxi(1, int((r.size.y + gap + 1.5) / py))
	var min_vis := roundf(cw * 0.69 / 3.0) * 3.0       # 横に重ねても、攻撃力と体力が並んで見える幅
	if rows > fit_rows:
		var cols2 := int(ceil(float(n) / float(fit_rows)))
		var px2 := floorf((r.size.x - cw) / float(maxi(1, cols2 - 1)) / 3.0) * 3.0
		if px2 < min_vis:
			px2 = min_vis
			cols2 = maxi(1, int((r.size.x - cw) / px2) + 1)
		cols = cols2
		px = minf(px, px2)
		rows = int(ceil(float(n) / float(cols)))
		if rows > fit_rows:
			py = maxf(roundf(ch * 0.5), floorf((r.size.y - ch) / float(rows - 1)))
	var vis_rows := rows
	if ch + (rows - 1) * py > r.size.y + 1.5:
		vis_rows = maxi(1, int((r.size.y - ch) / py) + 1)
	_over[zname] = maxi(0, rows - vis_rows)
	var sc := clampi(int(_scroll.get(zname, 0)), 0, int(_over[zname]))
	_scroll[zname] = sc
	for i in n:
		var col := i % cols
		var row := i / cols - sc
		var last := col == cols - 1 or i == n - 1
		var pos := r.position + Vector2(cw * 0.5 + col * px, ch * 0.5 + row * py)
		out.append({"pos": look.snap(pos), "cover": 0.0 if (last or px >= cw) else cw - px, "vis": row >= 0 and row < vis_rows})
	return out


## 開封の画面の下の列に並ぶ札（もう開けて、めくり終えた札。コストの順）。
func _tray_cards() -> Array:
	var skip := {}
	for c in rev:
		skip[String(c)] = true
	for e in _open_q:
		for c2 in e.cards:
			skip[String(c2)] = true
	var out: Array = []
	for c3 in _sorted(build.deck(vs)):
		if not skip.has(String(c3)):
			out.append(String(c3))
	return out


## いまの場面で、札をどこにどう置くか。
func _targets() -> Dictionary:
	var T := {}
	match _scene():
		"open":
			var n := rev.size() if rev_state != "tear" else 0     # 封を切っている間は、まだ札を出さない
			for i in n:
				var cid := String(rev[i])
				var up: bool = bool(rev_up[i])
				T[cid] = {"cid": cid, "w": REV_W, "pos": _rev_pos(i, n), "fd": not up,
					"hl": "target" if (_foil(cid) and (up or bool(rev_glow[i]))) else ""}
			var mine := _tray_cards()
			if rev_state == "recap":
				mine = mine.filter(func(c): return not stage.recap.has(String(c)))
				for i in stage.recap.size():
					T[String(stage.recap[i])] = stage.recap_target(i)
			var m := mine.size()
			var pitch := minf(TRAY_W + 6.0, floorf((TRAY_X1 - TRAY_X0 - TRAY_W) / maxf(1.0, m - 1.0)))
			for i in m:
				var cid0 := String(mine[i])
				T[cid0] = {"cid": cid0, "mini": true, "w": TRAY_W, "pos": Vector2(roundf(TRAY_X0 + TRAY_W * 0.5 + i * pitch), TRAY_Y),
					"cover": maxf(0.0, TRAY_W - pitch) if i < m - 1 else 0.0, "tray": true}
		"split":
			var team := vs / 2
			for zd in _zones():
				var cards := _sorted(build.zone_cards(team, int(zd.z)))
				var g := _grid(_area(zd.rect, String(zd.kind)), cards.size(), SMALL_W, "z%d" % int(zd.z))
				for i in cards.size():
					var cid2 := String(cards[i])
					T[cid2] = {"cid": cid2, "mini": true, "w": SMALL_W, "pos": g[i].pos, "cover": g[i].cover, "vis": g[i].vis}
		"draft":
			var pk: Array = build.seat_pack(vs) if not _pack_hold else []
			var pw := _pack_w()
			var picked: bool = my_seat >= 0 and build.has_picked(vs)
			if _pack_hold:
				# 相方が取った札を見せている間：前のパックを、沈めたまま残しておく
				for key in _tq:
					if String(key).begins_with("p:") and actors.has(key):
						var t0: Dictionary = (_tq[key] as Dictionary).duplicate()
						t0["dim"] = maxf(0.5, float(t0.get("dim", 0.0)))
						t0["hl"] = ""
						T[key] = t0
			# パックの札も小さい面：絵・コスト・攻撃力/体力・言葉の印。名前と効果の文は枠の上と横（下）に常に出す（_draw_tile_text）。
			# 箔つきは小さい面の琥珀の縁と上の「+」で分かるので、縁の光（対象の印）は使わない
			# 並べるのは「いま見えてよい枠」だけ（_shown_slots）。前の人が取った札・その抜けた跡は出さない
			var shown := _shown_slots() if not _pack_hold else []
			for r in shown.size():
				var i := int(shown[r])
				var cid3 := String(pk[i].cid)
				if int(pk[i].by) >= 0:
					continue
				var sel := i == _sel_i
				T["p:" + cid3] = {"cid": cid3, "mini": true, "w": pw, "pos": _slot_pos(r, shown.size()) + (Vector2(0, -6) if sel else Vector2.ZERO),
					"dim": 0.5 if picked else 0.0, "hl": "select" if sel else ""}
			for pr in _pick_rows():
				var cw := SMALL_W if _solo() else PICK_W
				var cards2 := _sorted(build.deck(int(pr.seat)))
				var g2 := _grid(_area(pr.rect, String(pr.kind)), cards2.size(), cw, "r%d" % int(pr.seat))
				for i in cards2.size():
					var cid4 := String(cards2[i])
					T[cid4] = {"cid": cid4, "mini": true, "w": cw, "pos": g2[i].pos, "cover": g2[i].cover, "vis": g2[i].vis}
	return T


func _rev_pos(i: int, n: int) -> Vector2:
	return look.snap(Vector2(STAGE_C.x + (i - (n - 1) * 0.5) * REV_PITCH, STAGE_C.y))


## ドラフト：いまのパックで画面に並べる枠（パックの中の番号）。見えてよいのは、まだ残っている札と、
## この回に自分が取った札（2:2 は相方の分も）の抜けた跡だけ。回ってくる前に敵が取った枠は、跡も残さず詰める
## （取った札・「〇〇が取った」・穴の数から、前の人の取り方が読めないように）。
func _shown_slots() -> Array:
	var pk: Array = build.seat_pack(vs)
	var ours := {}
	for p in _pass_picks:
		var st := int(p.seat)
		if st == vs or (not _solo() and Build.team_of(st) == vs / 2):
			ours[String(p.cid)] = true
	var out: Array = []
	for i in pk.size():
		if int(pk[i].by) < 0 or ours.has(String(pk[i].cid)):
			out.append(i)
	return out


## 並べる順 r 番目（n 枠のうち）の札の真ん中。
func _slot_pos(i: int, n: int) -> Vector2:
	return _tile(i, n).card


## ドラフトの札の枠：名前の行（name＝左端・縦の真ん中、nw＝幅）・札の真ん中（card）・効果の文の箱（body）。
## ひとりずつ：6枚を1列。札の下に文。2:2：5枚×2段。札の右に文。名前は枠の上の行に、枠の幅いっぱいで。
func _tile(i: int, n: int) -> Dictionary:
	var pw := _pack_w()
	var ph := roundf(pw * 1.4)
	if _solo():
		var pitch := 251.0
		var tw := 242.0
		var x0 := roundf(MAIN_CX - (n * pitch - 9.0) * 0.5 + i * pitch)
		var ct := TILE_Y0 + 30.0
		return {"name": Vector2(x0, TILE_Y0 + 12.0), "nw": tw, "center": true,
			"card": look.snap(Vector2(x0 + tw * 0.5, ct + ph * 0.5)),
			"body": Rect2(x0, ct + ph + 12.0, tw, WORDS_Y - 12.0 - (ct + ph + 12.0))}
	var col := i % 5
	var row := i / 5
	var x := 39.0 + col * 301.0
	var y := TILE_Y0 + row * 222.0
	return {"name": Vector2(x, y + 12.0), "nw": 292.0, "center": false,
		"card": look.snap(Vector2(x + pw * 0.5, y + 30.0 + ph * 0.5)),
		"body": Rect2(x + pw + 12.0, y + 30.0, 292.0 - pw - 12.0, ph)}


func _slot_of(cid: String) -> int:
	var pk: Array = build.seat_pack(vs)
	for i in pk.size():
		if String(pk[i].cid) == cid:
			return i
	return -1


func _pack_rect() -> Rect2:
	return Rect2(STAGE_C - Vector2(132, 186), Vector2(264, 372))


## ドラフトのボタン（と、待っている席の小札）の場所。
## 高さ 60 で字は 32（1280×720 に縮めても、次に押す所が読める大きさ）。
func _draft_btn_rect() -> Rect2:
	return Rect2(MAIN_CX - 165.0, DRAFT_BTN_Y, 330.0, 60.0)


# ================================================================ 札を合わせる
func _sync(dur: float, arcs: Array = [], cascade: bool = false) -> void:
	if build == null or lay_cards == null:
		return
	_gen += 1
	_tq = _targets()
	for key in actors:
		if not _tq.has(key):
			var a = actors[key]
			a.visible = false
			a.set_hl("")
	var keep: Array = []
	var n := 0
	var pn := 0
	for key in _tq:
		var k := String(key)
		if actors.has(k):
			if arcs.has(k) and not table.instant:
				_arc_move(k, actors[k], _tq[k])
			elif cascade:
				_apply_later(k, actors[k], _tq[k], dur, n * 0.012)
				n += 1
			else:
				_apply(k, actors[k], _tq[k], dur)
		else:
			if _pack_in != "" and k.begins_with("p:") and not _from.has(k) and not table.instant:
				if _pack_in == "deal":
					# 新しい巡：画面の上から、枠の順に落ちてくる
					_from[k] = {"pos": Vector2((_tq[k].pos as Vector2).x, -240.0), "sc": float(_tq[k].get("sc", 1.0)), "delay": pn * 0.04, "dur": 0.36}
				else:
					# 回ってきたパック：前のパックが出ていってから、渡してきた席の小札から枠の順に飛んでくる
					_from[k] = {"pos": _pass_from(), "sc": 0.04, "delay": 0.2 + pn * 0.022, "dur": 0.32}
				pn += 1
			keep.append(k)
	# 作る順：見えている所から（置き場の並び順）
	_queue = keep
	_pack_in = ""
	_reorder()
	_rehover()
	_update_inspect()
	_redraw()
	var sc := _scene()
	if sc != _last_scene:
		_last_scene = sc
		_help_first()


## 札の姿（面・大きさ・裏表・薄さ・縁）を目当てに合わせる。動かすのは _apply。
func _apply_look(key: String, a, t: Dictionary) -> void:
	a.visible = bool(t.get("vis", true)) and not _hold.has(key)
	var mini := bool(t.get("mini", false))
	if a.mini != mini:
		a.mini = mini
		a.mode = "hand" if mini else "show"
		a.redraw()
	a.set_w(float(t.w))
	a.set_face_down(bool(t.get("fd", false)))
	a.set_dim(_dim_of(t))
	a.set_hl(String(t.get("hl", "")))
	a.set_cover(0.0 if key == _hover_key else float(t.get("cover", 0.0)))


func _apply(key: String, a, t: Dictionary, dur: float) -> void:
	if _morph.has(key):
		return
	_apply_look(key, a, t)
	if key == _drag_key or _pending.has(key) or _busy.has(key):
		return
	var pos: Vector2 = t.pos
	if key == _hover_key:
		pos += _hover_off(a)
	a.go(pos, 0.0, float(t.get("sc", 1.0)), dur)


## 少し待ってから動かす（順に流れるように）。待っている間に置き場が組み直されたら、新しい目当てへ行く。
func _apply_later(key: String, a, t: Dictionary, dur: float, delay: float) -> void:
	if delay <= 0.0 or table.instant or not a.is_inside_tree():
		_apply(key, a, t, dur)
		return
	if _morph.has(key):
		return
	_apply_look(key, a, t)
	var tw: Tween = a.create_tween()
	tw.tween_interval(table.D(delay))
	tw.tween_callback(func() -> void:
		if _tq.has(key) and actors.get(key) == a:
			_apply(key, a, _tq[key], dur))


## 触れた札を持ち上げる量。小さい面は札の幅に合わせる（置き場の札 6・パックの札 12〜15）。
func _hover_off(a) -> Vector2:
	if not a.mini:
		return Vector2(0, -9)
	return Vector2(0, -roundf(clampf(float(a.w) * 0.07, 6.0, 15.0)))


func _make(key: String, t: Dictionary):
	var a = BCard.new()
	a.mini = bool(t.get("mini", false))
	a.setup(table, String(t.cid), "hand" if a.mini else "show", float(t.w))
	a.face_down = bool(t.get("fd", false))
	a.art_play = table.art_live
	a.set_meta("key", key)
	var f: Dictionary = _from.get(key, {})
	a.position = f.get("pos", t.pos)
	var s0 := float(f.get("sc", t.get("sc", 1.0)))
	a.scale = Vector2(s0, s0)
	lay_cards.add_child(a)
	actors[key] = a
	_from.erase(key)
	if f.is_empty():
		_apply(key, a, t, 0.0)
	else:
		_apply_later(key, a, t, float(f.get("dur", 0.4)), float(f.get("delay", 0.0)))
	return a


func _reorder() -> void:
	for key in _tq:
		if actors.has(key) and not _morph.has(key) and not _top_keys.has(key):
			lay_cards.move_child(actors[key], -1)
	for key in _top_keys:
		if actors.has(key):
			lay_cards.move_child(actors[key], -1)
	for fa in _fly:
		if is_instance_valid(fa):
			lay_cards.move_child(fa, -1)
	for key in _morph:
		if actors.has(key):
			lay_cards.move_child(actors[key], -1)
	if _hover_key != "" and actors.has(_hover_key):
		lay_cards.move_child(actors[_hover_key], -1)
	if _drag_key != "" and actors.has(_drag_key):
		lay_cards.move_child(actors[_drag_key], -1)


## 札を弧を描いて飛ばす（to＝着く所、sc＝着いたときの大きさ）。着いたら then を呼ぶ。
func _arc(a, to: Vector2, sc: float, dur: float, lift: float, then: Callable = Callable()) -> void:
	if a == null or not is_instance_valid(a):
		return
	a.stop_move()
	if table.instant or dur <= 0.0 or not a.is_inside_tree():
		a.position = to
		a.scale = Vector2(sc, sc)
		if then.is_valid():
			then.call()
		return
	var from: Vector2 = a.position
	var s0: float = a.scale.x
	var ctrl := (from + to) * 0.5 + Vector2(0, -minf(lift, 45.0 + from.distance_to(to) * 0.3))
	var tw: Tween = a.create_tween()
	a._move = tw
	tw.tween_method(func(t: float) -> void:
		var u := 1.0 - t
		a.position = from * (u * u) + ctrl * (2.0 * u * t) + to * (t * t)
		var s := lerpf(s0, sc, t)
		a.scale = Vector2(s, s), 0.0, 1.0, table.D(dur)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if then.is_valid():
		tw.tween_callback(then)


## 置き場を移った札：弧を描いて反対の山へ飛び、着いたら弾む。
func _arc_move(key: String, a, t: Dictionary) -> void:
	if _morph.has(key):
		return
	_apply_look(key, a, t)
	a.set_lift(1.0)
	_top_keys[key] = true
	_arc(a, t.pos, float(t.get("sc", 1.0)), 0.34, 150.0, func() -> void:
		_top_keys.erase(key)
		if is_instance_valid(a):
			a.set_lift(0.0)
			a.punch(0.14, 0.2)
		table.sfx.play("place", -4.0))


## いまのパックの札を流して消す（ドラフトの交換・巡の替わり目）。fresh＝巡が終わった（残りは捨てる）。
func _pack_out(fresh: bool) -> void:
	var out: Array = []
	for key in actors.keys():
		if not String(key).begins_with("p:"):
			continue
		var a = actors[key]
		actors.erase(key)
		_hold.erase(key)
		if _hover_key == key:
			_hover_key = ""
		a.set_meta("key", "")
		if table.instant or not a.visible or not a.is_inside_tree():
			a.queue_free()
			continue
		a.set_hl("")
		out.append(a)
	if out.is_empty():
		return
	if fresh:
		# 巡の終わりに残った札は捨てる：少し落ちながら、刷りが抜けるように消える（窓の絵も一緒に）
		for a in out:
			a.go(a.position + Vector2(0, 60), 0.0, a.scale.x, 0.28, Tween.TRANS_QUAD, Tween.EASE_IN)
			a.vanish(0.28)
		return
	# 渡す相手の席の小札へ、近い札から順に、小さくなりながら飛んでいく
	var to := _pass_to()
	out.sort_custom(func(x, y) -> bool: return x.position.distance_squared_to(to) < y.position.distance_squared_to(to))
	for i in out.size():
		var a = out[i]
		a.z_index -= 1
		var tw: Tween = a.create_tween()
		if i > 0:
			tw.tween_interval(table.D(i * 0.012))
		tw.tween_callback(func() -> void: a.go(to, 0.0, 0.04, 0.24, Tween.TRANS_QUAD, Tween.EASE_IN))
		tw.tween_interval(table.D(0.24))
		tw.tween_callback(a.queue_free)


## 新しいパックが来る。fresh＝新しい巡（上から配る）。そうでなければ、隣（敵チーム）から回ってくる。
## 回ってきたパックは、残っている札だけを詰めて並べる（前の人が取った札・「誰が取ったか」・抜けた跡は見せない）。
func _begin_pack(fresh: bool) -> void:
	if fresh:
		_pack_in = "deal"
		table.sfx.play("deal")
	else:
		_pack_in = "pass"
		table.sfx.play("slide")
	_pass_picks = []


## いまのパックを渡す相手の席の小札（上の席の並び）の位置。2:2 は敵チームの2人の間。
func _pass_to() -> Vector2:
	var st := _strip()
	if _solo():
		return st[2].c if build.round_no() % 2 == 0 else st[0].c
	return ((st[2].c as Vector2) + (st[3].c as Vector2)) * 0.5


## 新しいパックを渡してくる席の小札の位置。
func _pass_from() -> Vector2:
	var st := _strip()
	if _solo():
		return st[0].c if build.round_no() % 2 == 0 else st[2].c
	return ((st[2].c as Vector2) + (st[3].c as Vector2)) * 0.5


func _process(delta: float) -> void:
	if build == null:
		return
	_clock += delta
	if stage != null:
		stage.step(delta * float(table.speed))
	var made := 0
	while made < MAKE_PER_FRAME and not _queue.is_empty():
		var key := String(_queue.pop_front())
		if actors.has(key) or not _tq.has(key):
			continue
		_make(key, _tq[key])
		made += 1
	if made > 0:
		_reorder()
	if not _warm.is_empty() and not InkSheets.reading(String(_warm[0])):
		InkSheets.get_sheet(String(_warm.pop_front()))
	if _done:
		return
	var dt: float = delta * float(table.speed)
	if not _marks.is_empty():
		for cid in _marks.keys():
			_marks[cid].t = float(_marks[cid].t) - dt
			if float(_marks[cid].t) <= 0.0:
				_marks.erase(cid)
		top.queue_redraw()
	if not _tags.is_empty():
		top.queue_redraw()
	_touch_step(dt)
	# 出した行動の返事が来ない：待ちの印を外して、押し直せるようにする
	var now := Time.get_ticks_msec()
	if _wait != "" and now - _wait_at > WAIT_MS:
		_wait = ""
		table._toast("届かなかった。もう一度押せる")
		_redraw()
	if not _pending.is_empty():
		var drop := false
		for k in _pending.keys():
			if now - int(_pending[k]) > WAIT_MS:
				_pending.erase(k)
				drop = true
		if drop:
			_sync(0.2)
	if _redraw_t > 0.0:
		_redraw_t -= delta
		_redraw()
	# 待っている席の点・封をしたパックの枠：ゆっくり描き直す
	_tick_t += delta
	if _tick_t >= 0.2:
		_tick_t = 0.0
		_redraw()


func _redraw() -> void:
	queue_redraw()
	if top != null:
		top.queue_redraw()


# ================================================================ 触れた札・見本・この箱のことば
func _card_at(q: Vector2) -> String:
	if stage != null and stage.star >= 0 and stage.star < rev.size():      # 中央で見せている間は、うしろの札に触れない
		var sk := String(rev[stage.star])
		return sk if actors.has(sk) and actors[sk].hit(q) else ""
	for i in range(lay_cards.get_child_count() - 1, -1, -1):
		var a = lay_cards.get_child(i)
		if not a.visible or a.gone or not a.has_meta("key"):
			continue
		var k := String(a.get_meta("key"))
		if k == "" or not actors.has(k) or actors[k] != a or _morph.has(k):
			continue
		if _tq.has(k) and bool(_tq[k].get("tray", false)):
			continue
		if a.hit(q):
			return k
	return ""


## 置き場が変わったあと：マウスの下の札を、目当ての場所から決め直す（押した札が動くと、触れている札が入れ替わる）。
func _rehover() -> void:
	if _drag_key != "" or not _press.is_empty():
		return
	var found := ""
	if not _done and _leg_at(_mouse) == "":
		for key in _tq:
			var k := String(key)
			var t: Dictionary = _tq[k]
			if not bool(t.get("vis", true)) or bool(t.get("fd", false)) or bool(t.get("tray", false)) or _hold.has(k) or _morph.has(k) or not actors.has(k):
				continue
			var w := float(t.w)
			var sz := Vector2(w, roundf(w * 1.4))
			if Rect2((t.pos as Vector2) - sz * 0.5, sz).has_point(_mouse):
				found = k
	_set_hover(found)


func _update_hover() -> void:
	var li := _leg_at(_mouse)
	if li != _leg_hover:
		_leg_hover = li
		_refresh_dim()
		_redraw()
	var k := "" if li != "" else _card_at(_mouse)
	if k != "" and actors[k].face_down:
		k = ""
	_set_hover(k)


func _set_hover(k: String) -> void:
	if k == _hover_key:
		return
	var old_k := _hover_key
	_hover_key = k
	var old = actors.get(old_k)
	if old != null and is_instance_valid(old) and not _top_keys.has(old_k):     # 飛んでいる最中の札は、そのまま飛ばす
		old.set_lift(0.0)
		if _tq.has(old_k):
			_apply(old_k, old, _tq[old_k], 0.1)
	var a = actors.get(k)
	if a != null:
		a.set_lift(1.0)
		if _tq.has(k):
			_apply(k, a, _tq[k], 0.08)
		if a.mini:
			lay_cards.move_child(a, -1)
		table.sfx.play("pick", -12.0)
	if old != null and is_instance_valid(old) and old.mini and _tq.has(old_k):
		_reorder()
	_update_inspect()
	_redraw()


func _inspect_cid() -> Array:
	if _done or _scene() == "open":
		return ["", null]
	var a = actors.get(_hover_key)
	if a != null and not a.face_down:
		return [String(a.cid), a]
	if _scene() == "draft" and _sel_i >= 0:
		var pk: Array = build.seat_pack(vs)
		if _sel_i < pk.size():
			var cid := String(pk[_sel_i].cid)
			return [cid, actors.get("p:" + cid)]
	return ["", null]


func _update_inspect() -> void:
	if insp == null:
		return
	var ic := _inspect_cid()
	var cid := String(ic[0])
	if cid == "":
		insp.visible = false
		insp.set_art_sides(false)
		return
	if String(insp.cid) != cid or not insp.visible:
		insp.cid = cid
		insp.card = Cards.get_card(cid)
		insp.pub = {}
		insp.face_down = false
		insp.position = INSPECT_C
		insp.visible = true
		insp.set_art_play(table.art_touch())
		insp.redraw()
		insp.set_art_sides(true)
		var src = ic[1]
		if src != null and is_instance_valid(src):
			insp.art.sync_to(src.art)
		insp.set_hl("target" if _foil(cid) else "")
		if not table.instant:
			insp.scale = Vector2(0.94, 0.94)
			insp.create_tween().tween_property(insp, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## この箱のことば（キーワードと、条件つきの効果）。右の列の下に小札で並べる。行が増えたら上へ伸ばす（下のボタンに掛からない）。
func _legend() -> Array:
	if _leg_pool == Cards.pool_id() and not _leg.is_empty():
		return _leg
	_leg_pool = Cards.pool_id()
	_leg = []
	var items: Array = []
	for k in Cards.pool_kws():
		items.append({"id": "k:" + String(k), "kind": "kw", "key": String(k), "name": Cards.kw_name(String(k)), "mark": look.kw_glyph(String(k)), "desc": Cards.kw_desc(String(k))})
	for t in Cards.pool_trigs():
		items.append({"id": "t:" + String(t), "kind": "trig", "key": String(t), "name": Cards.trig_name(String(t)), "mark": "@!link" if look.shapes_on() and Cards.trig_name(String(t)) == "連携" else look.trig_mark(String(t)), "desc": Cards.trig_desc(String(t))})
	var x := SIDE_X
	var row := 0
	for it in items:
		var w: float = 30.0 + look.tw16(String(it.name)) + 15.0
		if x > SIDE_X and x + w - 9.0 > SIDE_X + SIDE_W:
			x = SIDE_X
			row += 1
		it["rect"] = Rect2(x, 0.0, w - 9.0, 30.0)
		it["row"] = row
		_leg.append(it)
		x += w
	for it in _leg:
		var r: Rect2 = it.rect
		r.position.y = LEG_BOTTOM - 30.0 - (row - int(it.row)) * 33.0
		it["rect"] = r
	_leg_top = LEG_BOTTOM - 30.0 - row * 33.0 - 30.0
	return _leg


func _leg_item(id: String) -> Dictionary:
	for it in _legend():
		if String(it.id) == id:
			return it
	return {}


func _leg_at(q: Vector2) -> String:
	if _scene() == "open" or _done:
		return ""
	for it in _legend():
		if (it.rect as Rect2).grow(3.0).has_point(q):
			return String(it.id)
	return ""


## いま効いている絞りこみ（触れている言葉が先。無ければ、押して固定した言葉）。
func _filter() -> String:
	return _leg_hover if _leg_hover != "" else _leg_lock


## その札が、言葉 id（"k:charge"・"t:link"）を持っているか。
func _match(cid: String, id: String) -> bool:
	var c: Dictionary = Cards.get_card(cid)
	if id.begins_with("k:"):
		return (c.get("kw", []) as Array).has(id.substr(2))
	return Cards.trigs_of(c).has(id.substr(2))


## 絞りこみが変わった：札の沈め方だけを合わせ直す。
func _refresh_dim() -> void:
	for key in _tq:
		var a = actors.get(key)
		if a != null and not _morph.has(key):
			a.set_dim(_dim_of(_tq[key]))


## その札をどれだけ沈めるか（もう選べない札／「この箱のことば」の絞りこみで外れた札）。
func _dim_of(t: Dictionary) -> float:
	var d := float(t.get("dim", 0.0))
	var f := _filter()
	if f != "" and not bool(t.get("fd", false)) and not _match(String(t.cid), f):
		d = maxf(d, 0.7)
	return d


# ================================================================ 行動
func _set_wait(k: String) -> void:
	_wait = k
	_wait_at = Time.get_ticks_msec()


## パックは1つずつ開ける。行動の "all" は、ボット・時間切れ・試験だけが使う。
func _do_open(_all: bool = false) -> void:
	if _wait != "" or build.packs_left(my_seat) <= 0:
		return
	_set_wait("open")
	act.emit({"k": "open", "seat": my_seat})


## めくった札を山へ送る。次のパックは、自分で切る（前の形では、続けて開ける）。
func _next_pack() -> void:
	_rev_next()
	if build.packs_left(my_seat) > 0 and not stage.on():
		_do_open(false)


func _do_pick() -> void:
	if _sel_i < 0 or not build.can_pick(my_seat, _sel_i) or _wait != "":
		return
	_set_wait("pick")
	act.emit({"k": "pick", "seat": my_seat, "i": _sel_i})


func _do_auto() -> void:
	act.emit({"k": "auto", "seat": my_seat})


## 二人の山を 20 枚ずつにそろえる動かし方 [[札, 行き先], …]。多い山の点の低い札を、足りない山へ（要らなければ「使わない」へ）、
## まだ足りないぶんは「使わない」の点の高い札から。いまの置き方からでは、そろえられない・色の決まりに合わないなら []。
func _fill_moves() -> Array:
	var t := vs / 2
	var d: int = build.deck_size()
	var z := [build.zone_cards(t, 0), build.zone_cards(t, 1), build.zone_cards(t, 2)]
	var out: Array = []
	var put := func(cid, from: int, to: int) -> void:
		z[from].erase(cid)
		z[to].append(cid)
		out.append([String(cid), to])
	var fits := func(cid, i: int) -> bool: return not build.color_blocks() or Cards.color_why((z[i] as Array) + [cid], int(build.cfg.colors)) == ""
	for i in 2:
		while (z[i] as Array).size() > d:
			var low: Array = (z[i] as Array).duplicate()
			low.sort_custom(Build.by_rate)
			var cid = low.back()
			var to_mate: bool = (z[1 - i] as Array).size() < d and fits.call(cid, 1 - i)
			if not to_mate and String(build.s.mode) == "draft":
				return []      # ドラフトは余りが無い（「使わない」へ置けない）
			put.call(cid, i, 1 - i if to_mate else 2)
	for i in 2:
		var rest: Array = (z[2] as Array).duplicate()
		rest.sort_custom(Build.by_rate)
		for cid in rest:
			if (z[i] as Array).size() >= d:
				break
			if fits.call(cid, i):
				put.call(cid, 2, i)
	for i in 2:
		if (z[i] as Array).size() != d or (build.color_blocks() and Cards.color_why(z[i], int(build.cfg.colors)) != ""):
			return []
	return out


## 「残りはおまかせ」：置いた札は残して、二人の山を 20 枚ずつにそろえる。できない置き方なら、はじめから分け直す。
## 使う行動は今までの move と auto だけ（オンラインの約束は変わらない）。
func _do_fill_split() -> void:
	_split_at = Time.get_ticks_msec()
	var moves := _fill_moves()
	if moves.is_empty():
		_do_auto()
		return
	for m in moves:
		_send_move(String(m[0]), int(m[1]))


func _do_ready(on: bool) -> void:
	if on and Time.get_ticks_msec() - _split_at < 900:
		return      # おまかせの直後の連打（Space など）で、山を見ないまま「これでいく」にしない
	if on and build.color_over(my_seat) != "":
		table._toast(build.color_over(my_seat))      # ドラフト：40枚を使い切るので止めず、知らせるだけ
	act.emit({"k": "ready", "seat": my_seat, "on": on})


## 札を押したときの行き先（自分の山 ⇄ 相方の山。「使わない」の札は自分の山へ）。動かせなければ -1。
func _click_to(cid: String) -> int:
	var from: int = build.zone_of(vs / 2, cid)
	if from < 0:
		return -1
	var myz := vs & 1
	var to := (1 - myz) if from == myz else myz
	return to if build.can_move(my_seat, cid, to) else -1


func _send_move(cid: String, to: int) -> void:
	_pending[cid] = Time.get_ticks_msec()
	table.sfx.play("pick")
	act.emit({"k": "move", "seat": my_seat, "cid": cid, "to": to})


# ================================================================ S1 開封
## 1パックぶんの出来事を再生する：封を切る → 裏向きに配る →（束なら名前の帯を読む間）→ 1枚ずつ返す。
## 間は約 0.35 秒。最後の1枚は長め。箔つきは、返す前に縁が光って一拍おく。時間切れで開くときは速い版。速さは LAB「開封の速さ」。
func _reveal(e: Dictionary) -> void:
	if stage.on():
		stage.reveal(e)
		return
	rev = (e.cards as Array).duplicate()
	rev_taba = String(e.get("taba", ""))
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
	var tw := create_tween()
	_rev_tw = tw
	if quick:
		tw.tween_callback(_deal_rev)
		tw.tween_interval(_od(0.2))
	else:
		table.sfx.play("stamp", -2.0)
		tw.tween_method(_set_tear, 0.0, 1.0, _od(0.36))
		tw.tween_callback(_deal_rev)
		tw.tween_interval(_od(1.05 if rev_taba != "" else 0.6))
	var n := rev.size()
	for i in n:
		var foil := _foil(String(rev[i]))
		var last := i == n - 1
		if i > 0:
			tw.tween_interval(_od(0.06 if quick else (0.24 if rev_taba != "" else 0.35)))
		if foil or (last and not quick):
			tw.tween_callback(_tease.bind(i))
			tw.tween_interval(_od(0.3 if quick else (0.8 if foil else 0.5)))
		tw.tween_callback(_flip.bind(i))
	tw.tween_interval(_od(0.2 if quick else 0.5))
	tw.tween_callback(_rev_shown)
	_redraw()


func _set_tear(v: float) -> void:
	_tear = v
	queue_redraw()


## 裏向きの札（絵を読まないので軽い）をパックの所に作って、横に広げる。
func _deal_rev() -> void:
	rev_state = "flip"
	var n := rev.size()
	for i in n:
		_from[String(rev[i])] = {"pos": STAGE_C, "sc": 0.8, "delay": 0.0 if _rev_quick else i * 0.045, "dur": 0.18 if _rev_quick else 0.32}
	_gen += 1
	_tq = _targets()
	for cid in rev:
		var k := String(cid)
		if actors.has(k):
			var a = actors[k]
			a.position = STAGE_C
			_from.erase(k)
			_apply(k, a, _tq[k], 0.3)
		else:
			_make(k, _tq[k])
	_reorder()
	table.sfx.play("deal")
	_redraw()


## 「ため」：最後の1枚と箔つきは、持ち上げて一拍おいてから返す。箔つきは縁が光る。
func _tease(i: int) -> void:
	if i >= rev.size():
		return
	var cid := String(rev[i])
	var a = actors.get(cid)
	if a == null:
		return
	a.set_lift(1.0)
	if _foil(cid):
		rev_glow[i] = true
		a.set_hl("target")
		a.punch(0.06, 0.3)
		table.sfx.play("bell", -9.0)
	else:
		a.shake(3.0)
		table.sfx.play("draw", -10.0)
	_redraw()


## 1枚返す：横につぶれて、表になって戻る。
func _flip(i: int) -> void:
	if i >= rev.size() or bool(rev_up[i]):
		return
	var cid := String(rev[i])
	var a = actors.get(cid)
	if _foil(cid):
		table.sfx.play("bell")
		table.sfx.play("crown", -6.0)
	elif i == rev.size() - 1:
		table.sfx.play("stamp", -2.0)
	else:
		table.sfx.play("draw")
	if a == null or table.instant or not a.is_inside_tree():
		_flip_face(i)
		return
	_busy[cid] = true
	a.stop_move()
	a.position = _rev_pos(i, rev.size())
	a.rotation = 0.0
	a.scale = Vector2.ONE
	var tw: Tween = a.create_tween()
	tw.tween_property(a, "scale:x", 0.04, _od(0.09)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(_flip_face.bind(i))
	tw.tween_property(a, "scale:x", 1.0, _od(0.17)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void: _busy.erase(cid))


func _flip_face(i: int) -> void:
	if i >= rev.size():
		return
	var cid := String(rev[i])
	rev_up[i] = true
	if _tq.has(cid):
		_tq[cid]["fd"] = false      # 置き場の控えも表に（古いままだと、マウスで触れたときに裏へ戻る）
	var a = actors.get(cid)
	if a != null and is_instance_valid(a):
		a.set_face_down(false)
		a.set_lift(0.0)
		if _foil(cid):
			a.set_hl("target")
			a.flash(1.0, 0.7)
	_redraw()


## めくっている途中で押した：残りをすぐに返す。
func _rev_hurry() -> void:
	if rev_state != "flip":
		return
	if _rev_tw != null and _rev_tw.is_valid():
		_rev_tw.kill()
	var tw := create_tween()
	_rev_tw = tw
	for i in rev.size():
		if not bool(rev_up[i]):
			tw.tween_callback(_flip.bind(i))
			tw.tween_interval(_od(0.08))
	tw.tween_interval(_od(0.3))
	tw.tween_callback(_rev_shown)


func _rev_shown() -> void:
	rev_state = "shown"
	_redraw()
	if _rev_quick or not _can_act():
		var tw := create_tween()
		_rev_tw = tw
		tw.tween_interval(_od(0.45 if (_rev_quick and not _open_q.is_empty()) else (0.9 if _rev_quick else 1.4)))
		tw.tween_callback(_rev_next)


## めくった札を「あなたの山」（下の列。最後のパックなら分け合いの置き場）へ飛ばして、次のパックへ。
func _rev_next() -> void:
	if rev_state != "shown":
		return
	var going := rev.duplicate()
	rev = []
	rev_up = []
	rev_glow = []
	rev_taba = ""
	rev_state = ""
	for cid in going:
		if actors.has(String(cid)):
			_morph[String(cid)] = true
	if _open_q.is_empty() and build.packs_left(vs) <= 0:
		if not _rev_quick and stage.recap_start():
			rev_state = "recap"      # 開け終えた：引いた当たりを並べて見せる
		_rev_quick = false
	_sync(0.45)
	for i in going.size():
		var k := String(going[i])
		var a = actors.get(k)
		if a == null:
			continue
		a.set_hl("")
		a.set_lift(0.0)
		if table.instant or not a.is_inside_tree():
			_morph_land(k)
			continue
		var tw: Tween = a.create_tween()
		tw.tween_interval(table.D(i * 0.06))
		tw.tween_callback(_morph_go.bind(k))
	table.sfx.play("slide")
	if not _open_q.is_empty():
		var tw2 := create_tween()
		_rev_tw = tw2
		tw2.tween_interval(_od(0.2))
		tw2.tween_callback(func() -> void:
			if rev_state == "" and not _open_q.is_empty():
				_reveal(_open_q.pop_front()))


## 引いた当たりを見終えた：次の場面へ（全員がまだなら、swap_view は並べたまま待つ）。
func _recap_leave() -> void:
	if rev_state != "recap":
		return
	rev_state = ""
	stage.recap = []
	_sync(0.45)


func _morph_go(k: String) -> void:
	var a = actors.get(k)
	if a == null or not _tq.has(k):
		_morph_land(k)
		return
	var t: Dictionary = _tq[k]
	_arc(a, t.pos, float(t.w) / float(a.w), 0.34, 120.0, _morph_land.bind(k))


func _morph_land(k: String) -> void:
	_morph.erase(k)
	var a = actors.get(k)
	if a == null or not is_instance_valid(a):
		return
	if _tq.has(k):
		a.scale = Vector2.ONE
		_apply(k, a, _tq[k], 0.0)
		a.punch(0.12, 0.18)
		table.sfx.play("place", -9.0)
	else:
		a.visible = false
	_redraw()


# ================================================================ S3 取る
## 取った札を、パックからその席の「取った札」へ飛ばす。自分の札はすぐ。相方の札は「誰が取ったか」の小札を見せてから。
func _take(cid: String, seat: int) -> bool:
	var key := "p:" + cid
	var a = actors.get(key)
	if a == null or table.instant or not a.is_inside_tree():
		return false
	actors.erase(key)
	if _hover_key == key:
		_hover_key = ""
	a.set_meta("key", "")
	a.set_hl("")
	a.set_dim(0.0)
	a.set_lift(1.0)
	a.modulate.a = 1.0
	lay_cards.move_child(a, -1)
	_fly.append(a)
	_hold[cid] = true
	var tag := {}
	var tw := create_tween()
	if seat == vs:
		table.sfx.play("place")
		a.punch(0.1, 0.16)
	else:
		tag = {"a": a, "text": look.clip_chars(_who(seat), 6) + "が取った", "col": look.C_ALLY if _ally(seat) else look.C_FOE}
		_tags.append(tag)
		a.punch(0.08, 0.2)
		table.sfx.play("pick", -4.0)
		tw.tween_interval(table.D(0.5))
	tw.tween_callback(_take_go.bind(a, cid, tag, seat))
	return true


func _take_go(a, cid: String, tag: Dictionary, seat: int) -> void:
	if not is_instance_valid(a):
		_take_land(a, cid, tag, seat)
		return
	var to: Vector2 = a.position + Vector2(0, 300)
	var sc := 0.4
	if _tq.has(cid):
		to = _tq[cid].pos
		sc = float(_tq[cid].w) / float(a.w)
	_arc(a, to, sc, 0.36, 110.0, _take_land.bind(a, cid, tag, seat))


## 着いた：置き場の札を見せて弾ませ、少しの間だけ枠で囲む（取った札がどこへ行ったか）。
func _take_land(a, cid: String, tag: Dictionary, seat: int) -> void:
	_fly.erase(a)
	if is_instance_valid(a):
		a.queue_free()
	_tags.erase(tag)
	_hold.erase(cid)
	var m = actors.get(cid)
	if m != null and _tq.has(cid):
		_apply(cid, m, _tq[cid], 0.0)
		m.punch(0.16, 0.2)
		_marks[cid] = {"t": 1.6, "seat": seat}
	table.sfx.play("place", -6.0)
	_redraw()


# ================================================================ ボタン
## いまのボタン [{rect, label, go（緑）, on（押せる）, why（押せない理由）, call}]。
func _btns() -> Array:
	var out: Array = []
	if build == null or _done or not _can_act():
		return out
	match _scene():
		"open":
			var r1 := Rect2(STAGE_C.x - 180.0, 660.0, 360.0, 66.0)
			var left: int = build.packs_left(my_seat)
			if _rev_quick or not _open_q.is_empty():
				pass       # 時間切れの早送りの間は、ボタンを出さない
			elif stage.on():
				return stage.btns()
			elif rev_state == "":
				if left > 0:
					out.append({"rect": r1, "label": "開ける", "go": true, "on": _wait == "", "call": _do_open.bind(false)})
			elif rev_state == "shown":
				# 「次のパック」は、いまの札を山へ送って、そのまま次の封を切る（1パック＝1回押す）
				out.append({"rect": r1, "label": "次のパック" if left > 0 else ("山づくりへ" if build.mode() == "swap" else "相方と分け合う"), "go": true, "on": _wait == "", "call": _next_pack})
		"split":
			var ready: bool = build.is_ready(my_seat)
			var can: bool = build.can_ready(my_seat)
			var auto_ok: bool = build.team_packs_left(vs / 2) == 0
			if ready:
				out.append({"rect": Rect2(SIDE_X, 900.0, SIDE_W, 66.0), "label": "待って、まだ直す", "go": false, "on": true, "call": _do_ready.bind(false)})
			elif can or not auto_ok:
				out.append({"rect": Rect2(SIDE_X, 900.0, SIDE_W, 66.0), "label": "これでいく", "go": true, "on": can, "why": _ready_reason(), "call": _do_ready.bind(true)})
			else:
				# 山がそろわない間も行き止まりにしない（二番勝負の画面 swap_view.gd と同じ考え）
				out.append({"rect": Rect2(SIDE_X, 900.0, SIDE_W, 66.0), "label": "残りはおまかせ" if not _fill_moves().is_empty() else "おまかせで分け直す", "go": true, "on": true, "call": _do_fill_split})
			out.append({"rect": Rect2(SIDE_X, 978.0, SIDE_W, 54.0), "label": "おまかせで分ける", "go": false, "on": auto_ok,
				"why": "相方がパックを開け終えてから" if not auto_ok else "", "call": _do_auto})
		"draft":
			if not _picked(my_seat) and build.phase() == "draft":
				var ok: bool = _sel_i >= 0 and build.can_pick(my_seat, _sel_i) and _wait == ""
				out.append({"rect": _draft_btn_rect(), "label": "これを取る", "go": true, "on": ok,
					"why": "先に札をクリックして選ぶ" if _sel_i < 0 else "", "call": _do_pick})
	return out


func _btn_at(q: Vector2) -> int:
	var bs := _btns()
	for i in bs.size():
		if (bs[i].rect as Rect2).has_point(q):
			return i
	return -1


## 「これでいく」を押せない理由（1行）。
func _ready_reason() -> String:
	var team := vs / 2
	if build.phase() != "split":
		return ""
	if build.team_packs_left(team) > 0:
		return "相方がまだパックを開けている"
	var d: int = build.deck_size()
	var parts: Array = []
	var a: int = build.count(vs) - d
	var b: int = build.count(_mate()) - d
	if a != 0:
		parts.append("あなたの山を %d 枚%s" % [absi(a), "減らす" if a > 0 else "増やす"])
	if b != 0:
		parts.append("相方の山を %d 枚%s" % [absi(b), "減らす" if b > 0 else "増やす"])
	if parts.is_empty() and build.color_blocks():
		for p in [vs, _mate()]:
			if build.color_over(p) != "":
				parts.append(("あなたの" if p == vs else "相方の") + build.color_over(p))
	return "、".join(parts)


# ================================================================ 説明の吹き出し（「？」と、はじめての場面）
func _load_seen() -> void:
	_seen = {}
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") == OK and cf.has_section("build_help"):
		for k in cf.get_section_keys("build_help"):
			_seen[String(k)] = bool(cf.get_value("build_help", k, false))


func _help_key() -> String:
	var sc := _scene()
	if sc == "draft":
		return "solo" if _solo() else "draft"
	if sc == "split" and build.mode() == "draft":
		return "swap"
	return sc


## はじめての場面なら、説明の吹き出しを自分から出す（場面ごとに1回だけ）。
func _help_first() -> void:
	if not _can_act() or table.notut or table.instant or _done:
		return
	var k := _help_key()
	if bool(_seen.get(k, false)):
		return
	_seen[k] = true
	table._cfg_set("build_help", k, true)
	_help = true
	_redraw()


func _help_lines() -> Array:
	var d: int = build.deck_size()
	match _help_key():
		"open":
			return ["切り口をなぞって（か「開ける」で）封を切り、札を押して1枚ずつめくる。", "開けた札は、まず あなたの山 に入る。",
				"%d パック開けたら、相方と分け合う。" % int(build.cfg.sealed_packs)]
		"split":
			var out := ["札を押す：あなたの山 ⇄ 相方の山", "札を引っぱる：「使わない」へ置く・戻す",
				"二人とも %d 枚になったら「これでいく」。余りは使わない。" % d]
			# 例に出すことばは、いまの箱から読む（箱が入れ替わる）
			var leg := _legend()
			if not leg.is_empty():
				out.append("右下の小札（%s など）に触れると、その札だけが残る。押すと固定。" % String(leg[0].name))
			return out
		"swap":
			return ["札を押す：あなたの山 ⇄ 相方の山", "二人とも %d 枚のまま、入れ替えて仕上げる。" % d, "決まったら「これでいく」。"]
		"solo":
			return ["%d 枚から1枚取って、残りを隣へ回す。" % int(build.cfg.solo_pack), "札を押して選び、もう一度押す（か「これを取る」）。",
				"%d 枚取ったら、最後の1枚は捨てる。%d 巡で %d 枚。" % [int(build.cfg.solo_take), int(build.cfg.draft_rounds), d], "回す向きは、巡ごとに逆になる（上の矢印）。"]
	return ["相方と同じパックを見て、1枚ずつ取る。", "札を押して選び、もう一度押す（か「これを取る」）。",
		"2人が取ったら、敵チームのパックと取り替える。%d 巡で %d 枚。" % [int(build.cfg.draft_rounds), d], "最後に、相方と札を入れ替えられる。"]


# ================================================================ 描く（札の下）
func _draw() -> void:
	U.up = table != null and table.ph != null
	_paint()
	U.up = false


func _paint() -> void:
	if table == null or build == null or look == null:
		return
	var L = look
	draw_rect(Rect2(-position, table.sz), L.back_col())
	_draw_header()
	match _scene():
		"open":
			_draw_open()
		"split":
			_draw_split()
			_draw_side()
		"draft":
			_draw_draft()
			_draw_side()


## いちばん上の1行：作り方の名前（小札）と「いま何をするか」。進み具合は印と数字で。
func _draw_header() -> void:
	var L = look
	var y := HEAD_Y
	var title := String(table.BUILD_NAME.get(table.bld_kind, "デッキを作る"))
	var tw: float = L.tw16(title) + 24.0
	var tr := Rect2(570.0, y - 15.0, tw, 30.0)
	L.frame_box(self, tr, 3.0, 1, L.INK2)
	L.tc(self, L.f_head, tr.get_center(), title, 16, L.BONE)
	var x := tr.end.x + 21.0
	var head := _headline()
	L.tl_bold(self, L.f_head, Vector2(x, y), head, 32, L.BONE)
	x += L.U.tsize(L.f_head, head, 32).x + 30.0
	match _scene():
		"open":
			var total: int = int(build.cfg.sealed_packs)
			var shown: int = maxi(0, total - build.packs_left(vs) - _open_q.size() - (1 if rev_state != "" else 0))    # 見せ終えたパックの数
			_draw_pips(self, Vector2(x, y), total, shown, shown < total, L.BONE)
			L.tl(self, L.f_body, Vector2(x + total * 24.0 + 9.0, y), "%d / %d" % [mini(total, shown + 1), total], 16, L.BONE_SOFT)
		"draft":
			_draw_strip()
	# デッキ作りの残り時間（部屋のつまみ build_min）：見出しのすぐ右。残り 60 秒で赤＋枠（色と形の両方）
	if not _done and table.has_method("build_left"):
		var left: float = table.build_left()
		if left >= 0.0:
			if _scene() == "open":
				x += int(build.cfg.sealed_packs) * 24.0 + 66.0
			var red := left <= BuildClock.RED_SEC
			var tt := BuildClock.text(left)
			var tr2 := Rect2(x, y - 21.0, L.U.tsize(L.f_head, tt, 32).x + 30.0, 42.0)
			if red:
				L.stair(self, tr2, 3.0, 1, L.C_FOE if fmod(_clock, 1.0) < 0.5 or left <= 0.0 else L.INK2)
				L.stair_frame(self, tr2, 3.0, 1, L.C_FOE)
				L.tl_bold(self, L.f_head, Vector2(tr2.position.x + 15.0, y), tt, 32, L.INK2 if fmod(_clock, 1.0) < 0.5 or left <= 0.0 else L.C_FOE)
			else:
				L.tl_bold(self, L.f_head, Vector2(tr2.position.x + 15.0, y), tt, 32, L.BONE_SOFT)
	# 「？」：手順の説明を開く
	var hov := HELP_BTN.has_point(_mouse)
	if hov or _help:
		L.stair(self, HELP_BTN, 3.0, 1, L.BONE)
	else:
		L.frame_box(self, HELP_BTN, 3.0, 1, L.INK2)
	L.tc(self, L.f_head, HELP_BTN.get_center(), "？", 16, L.INK2 if (hov or _help) else L.BONE)


func _headline() -> String:
	if _done:
		return "山が決まった"
	match _scene():
		"open":
			return "パックを開ける"
		"split":
			if my_seat < 0:
				return "山分けを見ている"
			if build.is_ready(my_seat):
				return "待っている"
			if build.mode() == "draft":
				return "相方と入れ替えて、仕上げる"
			return "相方と分けて、%d 枚の山を 2 つ" % build.deck_size()
	if my_seat < 0:
		return "ドラフトを見ている"
	return "待っている" if _picked(vs) else "1 枚 取る"


## パックの数の印（開けた＝塗り、いま＝緑の枠、まだ＝薄い枠）。p は左端・縦の真ん中。
func _draw_pips(ci: CanvasItem, p: Vector2, total: int, opened: int, cur: bool, col: Color) -> void:
	for i in total:
		var pr := Rect2(p.x + i * 24.0, p.y - 12.0, 18.0, 24.0)
		if i < opened:
			look.stair(ci, pr, 3.0, 1, col)
		elif i == opened and cur:
			look.stair_frame(ci, pr, 3.0, 1, look.C_ACT)
		else:
			look.stair_frame(ci, pr, 3.0, 1, Color(col, 0.4))


# ---------------------------------------------------------------- S1
func _draw_open() -> void:
	var L = look
	var left: int = build.packs_left(vs)
	if stage.on():
		stage.draw_pile(self)
	elif rev_state == "":
		var pk: Dictionary = build.next_pack(vs)
		if not pk.is_empty():
			_draw_pack(_pack_rect(), String(pk.get("taba", "")), left)
	elif rev_state == "tear":
		_draw_pack(_pack_rect(), rev_taba, left + 1)
	# 束のシールド：束の名前の帯（札の列の上）
	if rev_taba != "" and rev_state != "":
		_draw_taba_band(self, Vector2(STAGE_C.x, 105.0), rev_taba, rev_state == "tear" and _tear < 0.3)
	# 下の列：あなたの山（開けた札が、コストの順に並んでいく）
	var n_mine := _tray_cards().size()
	var lab := "あなたの山"
	L.col_tag(self, Vector2(36.0 + (L.tw16(lab) + 18.0) * 0.5, 942.0), lab, 16, L.C_ALLY)
	L.tl_bold(self, L.f_head, Vector2(36.0, 990.0), "%d 枚" % n_mine, 32, L.BONE)
	if n_mine <= 0:
		var pr := Rect2(TRAY_X0, TRAY_Y - 51.0, TRAY_W, 102.0)
		L.dash_rect(self, pr, 3.0, 6.0, 6.0, Color(L.BONE, 0.3))
		L.tl(self, L.f_body, Vector2(pr.end.x + 18.0, TRAY_Y), "開けた札が ここに並ぶ", 16, L.BONE_SOFT)
	# 相方の進み具合：席の小札と、パックの数の印
	var mate := _mate()
	var total: int = int(build.cfg.sealed_packs)
	var opened: int = total - build.packs_left(mate)
	var up: bool = stage.on()      # 新しい開け方では、この場所に残りのパックが並ぶので、その上に置く
	var tr: Rect2 = _seat_token(self, Vector2(1479.0, 900.0) if up else Vector2(1530.0, 942.0), mate, "done" if opened >= total else "busy")
	_draw_pips(self, Vector2(tr.end.x + 15.0, 900.0) if up else Vector2(tr.position.x, 987.0), total, opened, false, L.C_ALLY)


## 封をしたパック。n＝このパックを入れた残りの数（うしろに重ねて見せる）。封を切っている間は、帯が左右に分かれて飛ぶ。
var _pack_side := ""             # いま見せているパックの夜（Cards.sides。混ざったパックは ""）


func _pack_note() -> String:
	return "%d 枚入り" % int(build.cfg.pack)


func _draw_pack(r: Rect2, taba: String, n: int) -> void:
	var L = look
	var t := _tear if rev_state == "tear" else 0.0
	var hov: bool = t <= 0.0 and r.has_point(_mouse) and _can_act() and _wait == ""
	for i in range(mini(4, n - 1), 0, -1):
		var br := Rect2(L.snap(r.position + Vector2(i * 9.0, -i * 6.0)), r.size)
		L.stair(self, br.grow(3.0), 3.0, 2, L.INK2)
		L.stair(self, br, 3.0, 2, L.INK)
		if L.plate_kind == "frame":
			L._iron(self, br, "C", 2.0)
		else:
			L.stair_frame(self, br, 3.0, 2, L.BONE_SOFT)
	var rr := r.grow(6.0) if (t > 0.0 and t < 0.3) else r
	L.stair(self, rr.grow(3.0), 3.0, 2, L.INK2)
	L.stair(self, rr, 3.0, 2, L.BONE if (t > 0.0 and t < 0.14) else L.INK)
	if t > 0.5:
		L.dash_rect(self, rr, 3.0, 6.0, 6.0, L.BONE)
	else:
		if L.plate_kind == "frame":
			L._iron(self, rr, "U", 2.0)
			if hov:
				L.stair_frame(self, rr.grow(6.0), 3.0, 2, L.C_ACT)
		else:
			L.stair_frame(self, rr, 3.0, 2, L.C_ACT if hov else L.BONE)
			L.stair_frame(self, rr.grow(-12.0), 3.0, 1, Color(L.BONE, 0.35))
		if BloodView.on():
			BloodView.pack_face(self, L.snap(rr.get_center() + Vector2(0, -78)))
		else:
			L._crown_pix(self, L.snap(rr.get_center() + Vector2(0, -84)), 6.0, 1.0, false, true)
	# 封の帯
	var band := Rect2(rr.position.x, rr.get_center().y + 24.0, rr.size.x, 72.0)
	var nm := ("束：" + _taba_name(taba)) if taba != "" else ("血盟" if BloodView.on() else (String(Cards.side(_pack_side).get("name", "")) if _pack_side != "" else ("まざった夜" if not Cards.sides().is_empty() else "パック")))
	var bcol: Color = BloodView.DARK.lerp(BloodView.BLOOD, 0.45) if BloodView.on() else L.BONE
	if BloodView.on():
		BloodView.pack_drips(self, band, roundf(t * t * 270.0 / 3.0) * 3.0)
	if t <= 0.0:
		draw_rect(band, bcol)
		L.tfit(self, L.f_head, band.get_center(), nm, 32, band.size.x - 24.0, L.BONE if BloodView.on() else L.INK2)
		L.tc(self, L.f_body, Vector2(r.get_center().x, r.end.y - 39.0), _pack_note(), 16, L.C_ACT if hov else L.BONE_SOFT)
	else:
		var off := roundf(t * t * 270.0 / 3.0) * 3.0
		var hw := roundf(band.size.x * 0.5)
		draw_rect(Rect2(band.position.x - off, band.position.y - roundf(off * 0.12), hw, band.size.y), bcol)
		draw_rect(Rect2(band.position.x + hw + off, band.position.y + roundf(off * 0.12), band.size.x - hw, band.size.y), bcol)


## 束の名前の帯：束の小札・名前（大きく）・ひとこと。c は真ん中。pop＝出た瞬間（ひとまわり大きく）。
func _draw_taba_band(ci: CanvasItem, c: Vector2, taba: String, pop: bool = false) -> void:
	var L = look
	var nm := _taba_name(taba)
	var note := _taba_note(taba)
	var nw: float = L.U.tsize(L.f_head, nm, 32).x + 2.0
	var tw: float = L.tw16(note)
	var w := 54.0 + 18.0 + nw + (24.0 + tw if note != "" else 0.0) + 36.0
	var g := 6.0 if pop else 0.0
	var r := Rect2(L.snap(Vector2(c.x - w * 0.5 - g, c.y - 24.0 - g)), L.snap(Vector2(w + g * 2.0, 48.0 + g * 2.0)))
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.stair(ci, r, 3.0, 2, L.BONE)
	var x := r.position.x + 18.0 + g
	var kr := Rect2(x, c.y - 15.0, 36.0, 30.0)
	L.stair(ci, kr, 3.0, 1, L.INK2)
	L.tc(ci, L.f_head, kr.get_center(), "束", 16, L.BONE)
	x = kr.end.x + 18.0
	L.tl_bold(ci, L.f_head, Vector2(x, c.y), nm, 32, L.INK2)
	if note != "":
		L.tl(ci, L.f_body, Vector2(x + nw + 24.0, c.y), note, 16, L.INK2)


# ---------------------------------------------------------------- S2
func _draw_split() -> void:
	var L = look
	var team := vs / 2
	var drag_cid := _drag_key
	var drop := _zone_at(_mouse) if drag_cid != "" else -1
	var hint_to := _hover_to()
	for zd in _zones():
		var r: Rect2 = zd.rect
		var z := int(zd.z)
		var kind := String(zd.kind)
		var cards: Array = build.zone_cards(team, z)
		var line: Color = L.BONE if kind != "bench" else L.BONE_SOFT
		var lit := false
		if drag_cid != "":
			if build.can_move(my_seat, drag_cid, z):
				line = L.C_ACT
				lit = drop == z
		elif z == hint_to:
			line = L.C_ACT
		_draw_pile_panel(r, kind, int(zd.seat), cards, line, lit)
		if int(_over.get("z%d" % z, 0)) > 0:
			L.t_r(self, L.f_body, Vector2(r.end.x - 18.0, r.end.y - 18.0), "ホイールで送る", 16, L.BONE_SOFT)
		if cards.is_empty():
			var hint := "（まだ札が無い）"
			if _can_act():
				hint = "使わない札は、ここへ引っぱる" if kind == "bench" else "ここへ札を引っぱって置く"
			L.tc(self, L.f_body, _area(r, kind).get_center(), hint, 16, L.BONE_SOFT)


## 触れている札を押したら、どの置き場へ行くか（行き先を見せるため）。押せない・引っぱっている間は -1。
func _hover_to() -> int:
	if _scene() != "split" or not _can_act() or _drag_key != "" or _hover_key == "" or _pending.has(_hover_key) or not actors.has(_hover_key):
		return -1
	return _click_to(_hover_key)


## 山の板（分け合い・ドラフトの「取った札」で共通）：枠・名前の小札・枚数・ひとこと・コストの図。
## kind：mine｜mate｜bench。seat＝その山の席（使わない は -1）。lit＝引っぱっている札を置ける先として光らせる。
func _draw_pile_panel(r: Rect2, kind: String, seat: int, cards: Array, line: Color, lit: bool = false) -> void:
	var L = look
	L.stair(self, r, 3.0, 2, L.INK)
	if lit:
		L.dither_rect(self, _area(r, kind), 2, L.C_ACT)
		L.stair_frame(self, r.grow(6.0), 3.0, 2, L.C_ACT)
	if L.plate_kind == "frame":
		L._iron(self, r.grow(3.0), "C", 1.0)
	else:
		L.stair_frame(self, r, 3.0, 2, line)
	var n := cards.size()
	var d: int = build.deck_size()
	var hy := r.position.y + (24.0 if kind == "bench" else 36.0)
	var label := "使わない"
	match kind:
		"mine":
			label = "あなたの山" if my_seat >= 0 else "%sの山" % L.clip_chars(_who(seat), 6)
		"mate":
			label = "%sの山" % L.clip_chars(_who(seat), 6)
	var tr: Rect2 = L.col_tag(self, Vector2(r.position.x + 18.0 + (L.tw16(label) + 18.0) * 0.5, hy), label, 16, L.C_ALLY if seat >= 0 else L.BONE_SOFT)
	var x := tr.end.x + 18.0
	if seat < 0:
		L.tl_bold(self, L.f_head, Vector2(x, hy), "%d 枚" % n, 32, L.BONE_SOFT)
		return
	var split: bool = build.phase() == "split" and not _pack_hold
	var ok := n == d
	var cs := "%d / %d" % [n, d]
	L.tl_bold(self, L.f_head, Vector2(x, hy), cs, 32, (L.C_ACT if ok else L.C_ATK) if split else L.BONE)
	# 2行目：ひとこと（あと何枚・相方のようす）。文で長く書かない
	var y2 := r.position.y + 84.0
	var x2 := r.position.x + 18.0
	if split:
		if build.packs_left(seat) > 0:
			var total: int = int(build.cfg.sealed_packs)
			_draw_pips(self, Vector2(x2, y2), total, total - build.packs_left(seat), false, L.C_ALLY)
			L.tl(self, L.f_body, Vector2(x2 + total * 24.0 + 9.0, y2), "開けている", 16, L.BONE_SOFT)
		elif not ok:
			L.tl(self, L.f_head, Vector2(x2, y2), "あと %d 枚 %s" % [absi(n - d), "抜く" if n > d else "足す"], 16, L.C_ATK)
		elif build.is_ready(seat):
			var rr: Rect2 = L.col_tag(self, Vector2(x2 + (L.tw16("これでいく") + 18.0) * 0.5, y2), "これでいく", 16, L.C_ACT)
			_check(self, Vector2(rr.end.x + 18.0, y2), L.C_ACT)
		elif seat != my_seat and not bool(_humans()[seat]):
			L.tl(self, L.f_body, Vector2(x2, y2), "ボット（分けるのは あなた）", 16, L.BONE_SOFT)
		else:
			_check(self, Vector2(x2 + 9.0, y2), L.C_ACT)
			L.tl(self, L.f_body, Vector2(x2 + 27.0, y2), "そろった", 16, L.C_ACT)
	elif seat != my_seat or my_seat < 0:
		# ドラフト中の相方：取ったか・まだ選んでいるか
		if _picked(seat):
			_check(self, Vector2(x2 + 9.0, y2), L.C_ALLY)
			L.tl(self, L.f_body, Vector2(x2 + 27.0, y2), "取った", 16, L.BONE_SOFT)
		else:
			L.tl(self, L.f_body, Vector2(x2, y2), "選んでいる", 16, L.C_ALLY)
			_dots(self, Vector2(x2 + L.tw16("選んでいる") + 9.0, y2), L.C_ALLY)
	_draw_curve(self, Vector2(r.end.x - 18.0 - CURVE_W, r.position.y + 3.0), cards, d)


## コストの図（幅 CURVE_W＝264・高さ 114）。p は左上。棒は 0〜7以上の8本で、札1枚＝1段（数えられる）。棒の上に枚数、下にコスト（水色）。
## その下に 軽い（2以下）・中（3〜4）・重い（5以上）の帯：「いまの枚数/目安」と、目安までの目盛り。目安は Build.CURVE_WANT × デッキの枚数。
## 足りない帯は琥珀（棒も）で、目盛りが途中までしか埋まらない＝色と形の両方で分かる。
func _draw_curve(ci: CanvasItem, p: Vector2, cards: Array, full: int) -> void:
	var L = look
	var cv: Array = Build.curve(cards)
	var n := cards.size()
	var mx := 6
	for v in cv:
		mx = maxi(mx, int(v))
	var unit := clampf(floorf(42.0 / float(mx)), 3.0, 8.0)
	var gapv := 2.0 if unit >= 6.0 else 1.0
	var base := p.y + 66.0
	var groups := [[0, 3], [3, 5], [5, 8]]
	var names := ["軽", "中", "重"]
	for gi in 3:
		var g0 := int(groups[gi][0])
		var g1 := int(groups[gi][1])
		var have := 0
		for i in range(g0, g1):
			have += int(cv[i])
		var want := int(roundf(float(Build.CURVE_WANT[gi]) * float(full)))
		var short := false
		if n >= full:
			short = want - have >= 2
		elif n >= 5:
			short = float(Build.CURVE_WANT[gi]) * float(n) - float(have) >= 1.5
		var col: Color = L.C_ATK if short else L.BONE
		for i in range(g0, g1):
			var x := p.x + i * 33.0
			var k := int(cv[i])
			var shown := mini(k, int(42.0 / unit))
			for j in shown:
				ci.draw_rect(Rect2(x, base - (j + 1) * unit, 27.0, unit - gapv), col)
			if k == 0:
				ci.draw_rect(Rect2(x, base - 2.0, 27.0, 2.0), Color(L.BONE, 0.25))
			else:
				L.pnum(ci, Vector2(x + 13.0, base - shown * unit - 9.0), str(k), 2.0, col)
			L.pnum(ci, Vector2(x + 13.0, base + 11.0), str(i) if i < 7 else "7+", 2.0, L.C_MANA)
		var x0 := p.x + g0 * 33.0
		var x1 := p.x + g1 * 33.0 - 6.0
		var gr := Rect2(x0, base + 23.0, x1 - x0, 6.0)
		ci.draw_rect(gr, Color(L.BONE, 0.18))
		ci.draw_rect(Rect2(gr.position, Vector2(roundf(gr.size.x * clampf(float(have) / maxf(1.0, float(want)), 0.0, 1.0)), gr.size.y)), col)
		var label := "%s %d/%d" % [names[gi], have, want]
		if L.tw16(label) > x1 - x0 + 3.0:
			label = "%s%d/%d" % [names[gi], have, want]
		L.tc(ci, L.f_body, Vector2(roundf((x0 + x1) * 0.5), base + 41.0), label, 16, col if short else L.BONE_SOFT)


# ---------------------------------------------------------------- S3
func _draw_draft() -> void:
	var L = look
	# 取られた枠（札が抜けたあとの穴）
	var pk: Array = build.seat_pack(vs)
	var pw := _pack_w()
	var ph := roundf(pw * 1.4)
	var shown := _shown_slots() if not _pack_hold else []
	var picked: bool = my_seat >= 0 and build.has_picked(vs)
	var f := _filter()
	for r0 in shown.size():
		var i := int(shown[r0])
		if int(pk[i].by) >= 0:
			var c := _slot_pos(r0, shown.size())
			L.dash_rect(self, Rect2(c - Vector2(pw, ph) * 0.5, Vector2(pw, ph)).grow(-9.0), 3.0, 6.0, 9.0, Color(L.BONE, 0.16))
		else:
			var cid := String(pk[i].cid)
			var soft := picked or (f != "" and not _match(cid, f))
			_draw_tile_text(_tile(r0, shown.size()), cid, soft)
	if not _pack_hold:
		_draw_pack_words(pk, shown)
	var br := _draft_btn_rect()
	var cy := br.get_center().y
	if build.phase() == "draft":
		# ボタンの左：いま何巡目の何枚目か（文でなく、印で）
		var per: int = int(build.cfg.solo_take) if _solo() else int(build.cfg.draft_pack) / 2
		var px := br.position.x - 30.0 - per * 15.0
		for i in per:
			var pr := Rect2(px + i * 15.0, cy - 6.0, 9.0, 12.0)
			if i < build.pass_no():
				draw_rect(pr, L.BONE)
			elif i == build.pass_no():
				draw_rect(pr, L.C_ACT if (my_seat >= 0 and not _picked(vs)) else L.BONE_SOFT)
				draw_rect(pr.grow(-3.0), L.INK2)
			else:
				draw_rect(pr, Color(L.BONE, 0.25))
		L.t_r(self, L.f_body, Vector2(px - 12.0, cy), "%d / %d 巡目" % [build.round_no() + 1, int(build.cfg.draft_rounds)], 16, L.BONE_SOFT)
		if my_seat >= 0 and build.has_picked(vs) and not _pack_hold:
			# 取ったあと：まだ選んでいる席を、ボタンの所に大きい小札で
			var waits: Array = []
			var total := 0.0
			for s in 4:
				if not build.has_picked(s):
					waits.append(s)
					total += _token_w(s, true) + 18.0
			var x := br.get_center().x - (total - 18.0) * 0.5
			for s in waits:
				var w := _token_w(int(s), true)
				_seat_token(self, Vector2(x + w * 0.5, cy), int(s), "busy", true)
				x += w + 18.0
		elif _can_act() and _sel_i < 0 and not _pack_hold:
			L.tl(self, L.f_body, Vector2(br.end.x + 24.0, cy), "札を押して選ぶ", 16, L.BONE_SOFT)
	# 取った札の置き場
	for pr2 in _pick_rows():
		var r: Rect2 = pr2.rect
		var seat := int(pr2.seat)
		var cards: Array = build.deck(seat)
		_draw_pile_panel(r, String(pr2.kind), seat, cards, L.BONE if String(pr2.kind) == "mine" else L.BONE_SOFT)
		if cards.is_empty():
			L.tc(self, L.f_body, _area(r, String(pr2.kind)).get_center(), "取った札が ここに並ぶ", 16, L.BONE_SOFT)
		if int(_over.get("r%d" % seat, 0)) > 0:
			L.t_r(self, L.f_body, Vector2(r.end.x - 18.0, r.end.y - 18.0), "ホイールで送る", 16, L.BONE_SOFT)


## ドラフトの札の文：枠の上に名前、文の箱にキーワードの小札と効果の文（全部。触れなくても読める）。soft＝いまは選べない・絞りこみで外れた。
func _draw_tile_text(t: Dictionary, cid: String, soft: bool) -> void:
	var L = look
	var c: Dictionary = Cards.get_card(cid)
	var col: Color = L.BONE_SOFT if soft else L.BONE
	var nm: String = L.clip_n(String(c.get("name", "")), 16, float(t.nw))
	var np: Vector2 = t.name
	if bool(t.center):
		L.tc(self, L.f_head, Vector2(np.x + float(t.nw) * 0.5, np.y), nm, 16, col)
	else:
		L.tl(self, L.f_head, np, nm, 16, col)
	var r: Rect2 = t.body
	var x := r.position.x
	var y := r.position.y + 12.0
	var chips: Array = []
	for k in c.get("kw", []):
		chips.append(Cards.kw_name(String(k)))
	var plus := Cards.plus_of(cid)
	for ch in chips:
		var w: float = L.tw16(String(ch)) + 18.0
		if x > r.position.x and x + w > r.end.x:
			x = r.position.x
			y += 30.0
		if soft:
			var cr := Rect2(L.snap(Vector2(x, y - 12.0)), Vector2(roundf(w / 3.0) * 3.0, 25.0))
			L.stair_frame(self, cr, 3.0, 1, L.BONE_SOFT)
			L.tc(self, L.f_head, cr.get_center(), String(ch), 16, L.BONE_SOFT)
		else:
			L.inv_tag(self, Vector2(x + w * 0.5, y), String(ch), 16)
		x += w + 6.0
	if plus > 0:
		var pt := "箔 " + "＋".repeat(plus)
		var pw2: float = L.tw16(pt) + 18.0
		if x > r.position.x and x + pw2 > r.end.x:
			x = r.position.x
			y += 30.0
		L.col_tag(self, Vector2(x + pw2 * 0.5, y), pt, 16, L.C_ATK)
		x += pw2
	if not chips.is_empty() or plus > 0:
		y += 30.0
	var body := String(c.get("text", ""))
	if body == "":
		return
	var rows: PackedStringArray = L.U.wrap_text(L.f_body, 16, body, r.size.x)
	# 入りきらないときだけ行を詰める（字は小さくしない）
	var lh := 22.0
	if y - 11.0 + rows.size() * lh > r.end.y + 12.0:
		lh = 20.0
	for row in rows:
		L.tl(self, L.f_body, Vector2(r.position.x, y), row, 16, col)
		y += lh


## いまのパックに出ている言葉（キーワード・条件つきの効果・箔）の説明を、札の列の下に1回ずつだけ並べる。
func _draw_pack_words(pk: Array, shown: Array) -> void:
	var L = look
	var kws := {}
	var trigs := {}
	var foil := false
	for i in shown:
		var sl: Dictionary = pk[int(i)]
		if int(sl.by) >= 0:
			continue
		var c: Dictionary = Cards.get_card(String(sl.cid))
		for k in c.get("kw", []):
			kws[String(k)] = true
		for tg in Cards.trigs_of(c):
			trigs[String(tg)] = true
		if Cards.plus_of(String(sl.cid)) > 0:
			foil = true
	var items: Array = []
	for k in Cards.pool_kws():
		if kws.has(String(k)):
			items.append([Cards.kw_name(String(k)), Cards.kw_desc(String(k))])
	for k2 in kws:
		if not (Cards.pool_kws() as Array).has(k2):
			items.append([Cards.kw_name(String(k2)), Cards.kw_desc(String(k2))])
	for tg in Cards.pool_trigs():
		if trigs.has(String(tg)):
			items.append([Cards.trig_name(String(tg)), Cards.trig_desc(String(tg))])
	if foil:
		items.append(["＋", Cards.PLUS_DESC])
	var x0 := MAIN_X + 3.0
	var x1 := MAIN_X + MAIN_W
	var x := x0
	var y := WORDS_Y + 15.0
	for it in items:
		var nm := String(it[0])
		var desc := String(it[1])
		var tw: float = L.tw16(nm) + 18.0
		var w: float = tw + 9.0 + L.tw16(desc)
		if x > x0 and x + w > x1:
			x = x0
			y += 30.0
		if y > DRAFT_BTN_Y - 15.0:
			break
		L.inv_tag(self, Vector2(x + tw * 0.5, y), nm, 16)
		L.tl(self, L.f_body, Vector2(x + tw + 9.0, y), L.clip_n(desc, 16, x1 - x - tw - 9.0), 16, L.BONE)
		x += w + 30.0


## 席の並びの置き方 [{seat, c（小札の真ん中）}]。ひとりずつ：左どなり・あなた・右どなり・向かい（輪の順）。2:2：あなた・相方・敵・敵。
## パックが出ていく先・入ってくる元（_pass_to・_pass_from）も、ここの位置を使う。
func _strip() -> Array:
	var solo := _solo()
	var seats: Array = []
	if solo:
		var k: int = Build.RING.find(vs)
		seats = [int(Build.RING[(k + 3) % 4]), vs, int(Build.RING[(k + 1) % 4]), int(Build.RING[(k + 2) % 4])]
	else:
		var e0 := (vs ^ 2) & 2
		seats = [vs, _mate(), e0, e0 | 1]
	var gaps := [45.0, 45.0, 45.0] if solo else [9.0, 66.0, 9.0]
	var total := 0.0
	var ws: Array = []
	for i in 4:
		ws.append(_token_w(int(seats[i]), false))
		total += float(ws[i]) + (float(gaps[i]) if i < 3 else 0.0)
	var x := STRIP_RIGHT - total
	var out: Array = []
	for i in 4:
		out.append({"seat": int(seats[i]), "c": Vector2(x + float(ws[i]) * 0.5, HEAD_Y)})
		x += float(ws[i]) + (float(gaps[i]) if i < 3 else 0.0)
	return out


## 席の並び（見出しの行の右）：だれが取ったか・まだ選んでいるか（塗り＝取った／枠と点＝選んでいる）と、パックが回る向きの細い矢印。
## ひとりずつ：左どなり → あなた → 右どなり → 向かい →（戻る）。奇数の巡は逆向き。2:2：あなたたち ⇄ 敵チーム。
func _draw_strip() -> void:
	var L = look
	var solo := _solo()
	var y := HEAD_Y
	var rects: Array = []
	for d in _strip():
		var st := "done" if _picked(int(d.seat)) else "busy"
		if build.phase() != "draft" and not _pack_hold:
			st = "idle"
		rects.append(_seat_token(self, d.c, int(d.seat), st))
	var soft: Color = L.BONE_SOFT
	var ly := roundf(y) - 1.0
	if solo:
		var fwd: bool = build.round_no() % 2 == 0
		for i in 3:
			_arrow_h(self, (rects[i] as Rect2).end.x + 9.0, (rects[i + 1] as Rect2).position.x - 9.0, ly, fwd, soft)
		# 端から端へ戻る線（輪になっている）
		var xa: float = roundf((rects[0] as Rect2).get_center().x)
		var xb: float = roundf((rects[3] as Rect2).get_center().x)
		var y2 := y + 24.0
		draw_rect(Rect2(xa, y2, xb - xa + 3.0, 3.0), soft)
		draw_rect(Rect2(xa, y + 15.0, 3.0, 9.0), soft)
		draw_rect(Rect2(xb, y + 15.0, 3.0, 9.0), soft)
		var hx := xa if fwd else xb
		draw_rect(Rect2(hx - 3.0, y + 18.0, 9.0, 3.0), soft)
		draw_rect(Rect2(hx - 6.0, y + 21.0, 15.0, 3.0), soft)
	else:
		var x0: float = (rects[1] as Rect2).end.x + 12.0
		var x1: float = (rects[2] as Rect2).position.x - 12.0
		_arrow_h(self, x0, x1, ly - 6.0, true, soft)
		_arrow_h(self, x0, x1, ly + 6.0, false, soft)


## 横の細い矢印（線の太さ 3）。y は線の上端。right＝右向き。
func _arrow_h(ci: CanvasItem, x0: float, x1: float, y: float, right: bool, col: Color) -> void:
	ci.draw_rect(Rect2(x0, y, x1 - x0, 3.0), col)
	if right:
		ci.draw_rect(Rect2(x1 - 6.0, y - 3.0, 3.0, 9.0), col)
		ci.draw_rect(Rect2(x1 - 9.0, y - 6.0, 3.0, 15.0), col)
	else:
		ci.draw_rect(Rect2(x0 + 3.0, y - 3.0, 3.0, 9.0), col)
		ci.draw_rect(Rect2(x0 + 6.0, y - 6.0, 3.0, 15.0), col)


func _token_w(seat: int, big: bool) -> float:
	var fs := 32 if big else 16
	var nm: String = look.clip_chars(_who(seat), 5)
	return roundf((look.U.tsize(look.f_head, nm, fs).x + (36.0 if big else 18.0) + (42.0 if big else 27.0)) / 3.0) * 3.0


## 席の小札：名前の板（味方＝水色・敵＝赤）。st："done"＝塗った板にチェック／"busy"＝枠だけ＋動く点／"idle"＝枠だけ。戻り値は板の四角。
func _seat_token(ci: CanvasItem, c: Vector2, seat: int, st: String, big: bool = false) -> Rect2:
	var L = look
	var fs := 32 if big else 16
	var nm: String = L.clip_chars(_who(seat), 5)
	var col: Color = L.C_ALLY if _ally(seat) else L.C_FOE
	var w := _token_w(seat, big)
	var h := 54.0 if big else 30.0
	var r := Rect2(L.snap(c - Vector2(w, h) * 0.5), Vector2(w, h))
	var pad := 18.0 if big else 9.0
	if st == "done":
		L.stair(ci, r, 3.0, 1, col)
		L.tl(ci, L.f_head, Vector2(r.position.x + pad, r.get_center().y), nm, fs, L.INK2)
		_check(ci, Vector2(r.end.x - (24.0 if big else 15.0), r.get_center().y), L.INK2)
	else:
		L.stair(ci, r, 3.0, 1, L.INK2)
		L.stair_frame(ci, r, 3.0, 1, col)
		L.tl(ci, L.f_head, Vector2(r.position.x + pad, r.get_center().y), nm, fs, col)
		if st == "busy":
			_dots(ci, Vector2(r.end.x - (36.0 if big else 24.0), r.get_center().y), col)
	return r


## 小さなチェックの印（升 3px）。c は真ん中。
func _check(ci: CanvasItem, c: Vector2, col: Color) -> void:
	var o := Vector2(roundf(c.x) - 7.0, roundf(c.y) - 6.0)
	for q in [Vector2(0, 6), Vector2(3, 9), Vector2(6, 6), Vector2(9, 3), Vector2(12, 0)]:
		ci.draw_rect(Rect2(o + q, Vector2(3, 3)), col)


## 動く点（選んでいる・待っている）。p は左端・縦の真ん中。
func _dots(ci: CanvasItem, p: Vector2, col: Color) -> void:
	var k := int(_clock * 2.5) % 4
	for i in 3:
		ci.draw_rect(Rect2(roundf(p.x) + i * 6.0, roundf(p.y) - 1.0, 3.0, 3.0), col if i < k else Color(col, 0.3))


# ---------------------------------------------------------------- 右の列
## 右の列：見本の札の場所・束・言葉の説明・この箱のことば・押せない理由。
func _draw_side() -> void:
	var L = look
	var ic := _inspect_cid()
	var cid := String(ic[0])
	var cr := Rect2(INSPECT_C - Vector2(SHOW_W, SHOW_W * 1.4) * 0.5, Vector2(SHOW_W, SHOW_W * 1.4))
	var f := _filter()
	if cid == "":
		if f != "":
			_draw_word_panel(Rect2(L.snap(cr.position), L.snap(cr.size)), _leg_item(f))
		else:
			L.dash_rect(self, Rect2(L.snap(cr.position), L.snap(cr.size)), 3.0, 6.0, 9.0, Color(L.BONE, 0.25))
			L.tc(self, L.f_body, cr.get_center() + Vector2(0, -12), "札に触れると", 16, L.BONE_SOFT)
			L.tc(self, L.f_body, cr.get_center() + Vector2(0, 12), "ここに大きく出る", 16, L.BONE_SOFT)
	else:
		var y := cr.end.y + 30.0
		var tb: Dictionary = Cards.taba_of(cid)
		if not tb.is_empty():
			var tn := "束：" + String(tb.name)
			L.col_tag(self, Vector2(SIDE_X + (L.tw16(tn) + 18.0) * 0.5, y), tn, 16, L.BONE)
			var rows: PackedStringArray = L.U.wrap_text(L.f_body, 16, String(tb.note), SIDE_W)
			var yy := y + 30.0
			for row in rows:
				L.tl(self, L.f_body, Vector2(SIDE_X, yy), row, 16, L.BONE_SOFT)
				yy += 22.0
			y = yy + 6.0
		var gl := _gloss_of(cid)
		_legend()
		_draw_gloss(self, gl, SIDE_X, y, SIDE_W, _leg_top - 6.0)
	_draw_legend(cid)
	# 分け合い：「これでいく」を押したあとは、まだ決めていない席を小札で（押せない理由は、山の板の「あと n 枚」と、押したときの一言で）
	if _scene() == "split" and _can_act() and build.is_ready(my_seat):
		var x := SIDE_X
		for s in 4:
			if bool(_humans()[s]) and not build.is_ready(s):
				var w := _token_w(s, false)
				_seat_token(self, Vector2(x + w * 0.5, 873.0), s, "busy")
				x += w + 9.0


## 開封：触れている札の言葉の説明。中央で大きく見せている札は右どなりの板に、列の札は真下に（希少度の小札・「開ける」のボタンとは重ねない）。
func _draw_open_words(ci: CanvasItem) -> void:
	var L = look
	var ha = actors.get(_hover_key)
	if ha == null or ha.face_down or not rev.has(_hover_key):
		return
	var gl := _gloss_of(_hover_key).filter(func(e): return String(e[0]) != "")
	if gl.is_empty():
		return
	if stage.star >= 0:
		if stage.star_st == "hold" and String(rev[stage.star]) == _hover_key:
			var x0: float = stage.STAR_C.x + REV_W * 0.5 * stage._star_sc() + 66.0
			var w0 := 1866.0 - x0
			var h := _gloss_h(gl, w0)
			var y0: float = roundf((stage.STAR_C.y - h * 0.5) / 3.0) * 3.0
			L.plate(ci, Rect2(x0 - 18.0, y0 - 18.0, w0 + 36.0, h + 36.0), L.BONE_SOFT)
			_draw_gloss(ci, gl, x0, y0, w0, y0 + h)
		return
	# 札の幅で折り返して、札の真下に。真ん中の札（と、札の下に棚がある卓）は、ボタンの下に（ボタンが消えている間も、場所は動かさない）
	var w := 324.0
	var x: float = STAGE_C.x - w * 0.5 if _words_aside() else roundf((ha.position.x - w * 0.5) / 3.0) * 3.0
	var y := STAGE_C.y + roundf(REV_W * 0.7) + 15.0 + _tag_drop(_hover_key)
	if absf(x + w * 0.5 - STAGE_C.x) < 180.0 + w * 0.5:
		y = 771.0
	_draw_gloss(ci, gl, x, y, w, 930.0 if build.mode() == "swap" else 876.0)      # 下は、開けた札の列と残りのパックまで（分け合いの卓は、相方の小札まで）


## 札の下に付く小札（希少度）のぶん、言葉の説明を下げる量。
func _tag_drop(_cid: String) -> float:
	return 0.0


## 開封の間、札のすぐ下が空いていない卓か。
func _words_aside() -> bool:
	return false


## _draw_gloss で全部を出すときの高さ。
func _gloss_h(entries: Array, w: float) -> float:
	var h := -9.0
	for e in entries:
		h += (3.0 if String(e[0]) == "" else 33.0) + look.U.wrap_text(look.f_body, 16, String(e[1]), w).size() * (22.0 if not U.up else 28.0) + 9.0
	return h


## 言葉の説明（名前の小札＋説明の行。枠は付けない）。max_y を越えるぶんは「ほか N」。
func _draw_gloss(ci: CanvasItem, entries: Array, x: float, y: float, w: float, max_y: float) -> void:
	var L = look
	var i := 0
	for e in entries:
		var rows: PackedStringArray = L.U.wrap_text(L.f_body, 16, String(e[1]), w)
		var bare := String(e[0]) == ""      # 札の文：見出しの小札なし・薄い字
		var lh := 22.0 if not U.up else 28.0      # スマホの大きい字
		var h := (3.0 if bare else 33.0) + rows.size() * lh
		if i > 0 and y + h > max_y:
			break
		if not bare:
			var tw: float = L.tw16(String(e[0])) + 18.0
			L.inv_tag(ci, Vector2(x + tw * 0.5, y + 15.0), String(e[0]), 16)
		var yy := y + (15.0 if bare else 45.0)
		for row in rows:
			L.tl(ci, L.f_body, Vector2(x, yy), row, 16, L.BONE_SOFT.lightened(0.15) if bare else L.BONE)
			yy += lh
		y += h + 9.0
		i += 1
	if i < entries.size():
		L.tl(ci, L.f_body, Vector2(x, y + 8.0), "ほか %d" % (entries.size() - i), 16, L.BONE_SOFT)


## この箱のことば：キーワードと条件つきの効果の小札。触れると説明（見本の場所に大きく）と、その札だけを残す絞りこみ。押すと固定。
## cid＝いま見本に出ている札（持っている言葉を反転で示す）。
func _draw_legend(cid: String) -> void:
	var L = look
	var items := _legend()
	if items.is_empty():
		return
	L.tl(self, L.f_body, Vector2(SIDE_X, _leg_top + 9.0), "この箱のことば", 16, L.BONE_SOFT)
	var f := _filter()
	for it in items:
		var r: Rect2 = it.rect
		var id := String(it.id)
		var on := id == f or (cid != "" and _match(cid, id))
		var soft := (f != "" and id != f) or (cid != "" and f == "" and not on)
		L.mark_tile(self, Vector2(r.position.x + 12.0, r.get_center().y), String(it.mark), 24.0, 3.0, String(it.kind), on, soft and not on)
		L.tl(self, L.f_head, Vector2(r.position.x + 30.0, r.get_center().y), String(it.name), 16, L.BONE_SOFT if (soft and not on) else L.BONE)
		if id == _leg_lock:
			draw_rect(Rect2(r.position.x + 30.0, r.end.y - 3.0, L.tw16(String(it.name)), 3.0), L.BONE)


## 言葉の説明の板（見本の札の場所に出す）：大きな印・名前・説明・分け合い中は置き場ごとの枚数。
func _draw_word_panel(r: Rect2, it: Dictionary) -> void:
	if it.is_empty():
		return
	var L = look
	L.frame_box(self, r, 3.0, 2)
	var c := Vector2(r.get_center().x, r.position.y + 66.0)
	var tr := Rect2(c - Vector2(36, 36), Vector2(72, 72))
	if String(it.mark).begins_with("@"):
		L.Power.icon(self, c, String(it.mark).substr(1), 6.0, L.Power.TINT.get(String(it.mark).substr(1), L.BONE))
	elif String(it.kind) == "trig":
		L.stair(self, tr, 6.0, 2, L.BONE)
		L.tc(self, L.f_head, c, String(it.mark), 48, L.INK2)
	else:
		L.stair_frame(self, tr, 6.0, 1, L.BONE)
		L.tc(self, L.f_head, c, String(it.mark), 48, L.BONE)
	L.tc_bold(self, L.f_head, Vector2(c.x, r.position.y + 141.0), String(it.name), 32, L.BONE)
	var rows: PackedStringArray = L.U.wrap_text(L.f_body, 16, String(it.desc), r.size.x - 48.0)
	var y := r.position.y + 192.0
	for row in rows:
		L.tl(self, L.f_body, Vector2(r.position.x + 24.0, y), row, 16, L.BONE)
		y += 24.0
	if _scene() == "split":
		# 置き場ごとに、その言葉の札が何枚あるか
		var team := vs / 2
		y = r.end.y - 30.0 - (_zones().size() - 1) * 27.0
		for zd in _zones():
			var cnt := 0
			for cc in build.zone_cards(team, int(zd.z)):
				if _match(String(cc), String(it.id)):
					cnt += 1
			var nm := "使わない"
			if String(zd.kind) == "mine":
				nm = "あなたの山" if my_seat >= 0 else "%sの山" % L.clip_chars(_who(int(zd.seat)), 6)
			elif String(zd.kind) == "mate":
				nm = "%sの山" % L.clip_chars(_who(int(zd.seat)), 6)
			L.tl(self, L.f_body, Vector2(r.position.x + 24.0, y), nm, 16, L.BONE_SOFT)
			L.t_r(self, L.f_head, Vector2(r.end.x - 24.0, y), "%d 枚" % cnt, 16, L.BONE)
			y += 27.0


# ================================================================ 描く（札の上）
func _draw_top() -> void:
	U.up = table != null and table.ph != null
	_paint_top()
	U.up = false


func _paint_top() -> void:
	if table == null or build == null or look == null:
		return
	var L = look
	var ci: CanvasItem = top
	match _scene():
		"open":
			for i in rev.size():
				var cid := String(rev[i])
				var p := _rev_pos(i, rev.size())
				if bool(rev_up[i]) and _foil(cid):
					L.col_tag(ci, Vector2(p.x, p.y - roundf(REV_W * 0.7) - 21.0), "箔つき " + "＋".repeat(Cards.plus_of(cid)), 16, L.C_ATK)
			_draw_open_words(ci)
		"split":
			_draw_marks(ci)
			_draw_mate_touch(ci)
			# 触れている札：押すとどこへ行くか。行き先の山との境い目に、緑の矢印（行き先の枠も緑になる）
			var to := _hover_to()
			if to >= 0:
				var ha2 = actors[_hover_key]
				var from: int = build.zone_of(vs / 2, _hover_key)
				var dr := Rect2()
				var sr := Rect2()
				for zd in _zones():
					if int(zd.z) == to:
						dr = zd.rect
					if int(zd.z) == from:
						sr = zd.rect
				if from == 2:
					L.col_tag(ci, Vector2(clampf(ha2.position.x, dr.position.x + 30.0, dr.end.x - 30.0), (dr.end.y + sr.position.y) * 0.5), "↑", 16, L.C_ACT)
				else:
					var right := dr.position.x > sr.position.x
					L.col_tag(ci, Vector2((dr.position.x + sr.end.x) * 0.5 if right else (sr.position.x + dr.end.x) * 0.5, ha2.position.y), "→" if right else "←", 16, L.C_ACT)
		"draft":
			_draw_marks(ci)
			_draw_mate_touch(ci)
	# 飛んでいく札に付いた「誰が取ったか」：その札の絵の中（真ん中。来たパックの「〇〇が取った」と同じ所）に載せ、札と一緒に動かす。
	# 札の上の縁の外に出すと、2段のパックでは下の段の札の小札が上の段の札に掛かり、どちらの札の話か読めなくなる
	for tg in _tags:
		var fa = tg.get("a")
		if fa != null and is_instance_valid(fa):
			L.col_tag(ci, fa.position, String(tg.text), 16, tg.col)
	# ボタン
	var bs := _btns()
	for i in bs.size():
		_draw_btn(ci, bs[i], _can_act() and (bs[i].rect as Rect2).has_point(_mouse))
	if _help and not _done:
		_draw_help(ci)
	if _done:
		var r := Rect2(L.snap(Vector2(960.0 - 360.0, 432.0)), Vector2(720, 216))
		L.dither_rect(ci, Rect2(-position, table.sz), 8, L.INK2)
		L.frame_box(ci, r, 3.0, 3, L.INK2)
		L.stair_frame(ci, r.grow(6.0), 3.0, 3, L.C_ACT)
		L.tc_bold(ci, L.f_head, Vector2(r.get_center().x, r.position.y + 81.0), "山が決まった", 64, L.BONE)
		var sub := "試合をはじめる"
		if table.g != null:
			sub = "先に動くのは %s" % ("あなたたち" if int(table.g.s.first) == 0 else "敵チーム")
		L.tc(ci, L.f_body, Vector2(r.get_center().x, r.position.y + 162.0), sub, 32, L.BONE)


## 相方と札を見ている場面か（チームシールド・束のシールドの山分け、2:2 ドラフト）。
func _touch_scene() -> bool:
	return my_seat >= 0 and not _solo() and _scene() in ["split", "draft"]


## 毎コマ：自分が触れている札を相方へ（変わったときだけ・0.15 秒に1通まで）。相方の印は 6 秒で消える（離した合図が落ちても残らない）。
func _touch_step(dt: float) -> void:
	if not _mate_touch.is_empty():
		_mate_touch.t = float(_mate_touch.t) - dt
		if float(_mate_touch.t) <= 0.0:
			_mate_touch = {}
		top.queue_redraw()
	_touch_t -= dt
	if _touch_t > 0.0 or not table.online or table.net == null or not table.net.has_method("send_soft"):
		return
	var want := ""
	if _touch_scene() and not _done:
		want = _drag_key if _drag_key != "" else _hover_key
	if want == _touch_sent:
		return
	if table.net.send_soft("build_touch", {"key": want}):
		_touch_sent = want
		_touch_t = 0.15


## 記録しない合図が届いた（net.soft）。from＝送った人の印。相方の分だけ受ける。見た目だけ（build の状態は変えない）。
func _on_net_soft(from: String, kind: String, data: Dictionary) -> void:
	soft(table.lob.seats.find(from) if table.online else -1, kind, data)


## 合図の受け口（共通の席で）。卓の _on_soft から回してもよい。
func soft(from_seat: int, kind: String, data: Dictionary) -> void:
	if kind != "build_touch" or _done or from_seat < 0 or from_seat != _mate() or my_seat < 0:
		return
	var key := String(data.get("key", ""))
	_mate_touch = {} if key == "" else {"key": key, "t": 6.0, "seat": from_seat}
	top.queue_redraw()


## 相方が触れている札の角印：札の右上の角に、相方の色（水色）の鉤と名前の小札。
func _draw_mate_touch(ci: CanvasItem) -> void:
	if _mate_touch.is_empty() or not _touch_scene():
		return
	var a = actors.get(String(_mate_touch.key))
	if a == null or not is_instance_valid(a) or not a.visible:
		return
	var L = look
	var hs: Vector2 = a.size() * 0.5 * a.scale.x
	var r := Rect2(a.position - hs, hs * 2.0).grow(6.0)
	var col: Color = L.C_ALLY
	var k := 21.0
	# 右上と左下の角の鉤（太さ 3）
	ci.draw_rect(Rect2(r.end.x - k, r.position.y, k, 3.0), col)
	ci.draw_rect(Rect2(r.end.x - 3.0, r.position.y, 3.0, k), col)
	ci.draw_rect(Rect2(r.position.x, r.end.y - 3.0, k, 3.0), col)
	ci.draw_rect(Rect2(r.position.x, r.end.y - k, 3.0, k), col)
	var nm: String = L.clip_chars(_who(int(_mate_touch.seat)), 5)
	L.col_tag(ci, Vector2(r.end.x - (L.tw16(nm) + 18.0) * 0.5, r.position.y - 12.0), nm, 16, col)


## 来たばかりの札の枠（相方が動かした札・取った札が着いた所）：2段で点滅する線。自分の札は骨色、相方の札は水色。
func _draw_marks(ci: CanvasItem) -> void:
	var L = look
	for cid in _marks:
		var ma = actors.get(cid)
		if ma == null or not ma.visible:
			continue
		var m: Dictionary = _marks[cid]
		var hs: Vector2 = ma.size() * 0.5 * ma.scale.x
		var col: Color = L.BONE if int(m.seat) == my_seat else L.C_ALLY
		if fmod(float(m.t) * 2.5, 1.0) >= 0.62:
			col = Color(col, 0.45)
		L.stair_frame(ci, Rect2(ma.position - hs, hs * 2.0).grow(6.0), 3.0, 1, col)


func _draw_btn(ci: CanvasItem, b: Dictionary, hov: bool) -> void:
	var L = look
	var r: Rect2 = b.rect
	var go: bool = bool(b.go)
	var on: bool = bool(b.on)
	var fs := 32 if r.size.y >= 60.0 else 16
	if L.U.tsize(L.f_head, String(b.label), fs).x > r.size.x - 24.0:
		fs = 16
	L.m_btn(ci, r, String(b.label), ("go" if go else "") if on else "off", hov, fs)


## 説明の吹き出し（「？」の下）。
func _draw_help(ci: CanvasItem) -> void:
	var L = look
	var lines := _help_lines()
	var w := 0.0
	for ln in lines:
		w = maxf(w, L.tw16(String(ln)))
	w = roundf((w + 60.0) / 3.0) * 3.0
	var h := 36.0 + lines.size() * 30.0 + 30.0
	var r := Rect2(HELP_BTN.end.x - w, HELP_BTN.end.y + 15.0, w, h)
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.stair(ci, r, 3.0, 2, L.BONE)
	ci.draw_rect(Rect2(HELP_BTN.get_center().x - 6.0, r.position.y - 6.0, 12.0, 6.0), L.BONE)
	ci.draw_rect(Rect2(HELP_BTN.get_center().x - 3.0, r.position.y - 12.0, 6.0, 6.0), L.BONE)
	var y := r.position.y + 33.0
	for ln in lines:
		ci.draw_rect(Rect2(r.position.x + 21.0, y - 3.0, 6.0, 6.0), L.INK2)
		L.tl(ci, L.f_body, Vector2(r.position.x + 39.0, y), String(ln), 16, L.INK2)
		y += 30.0
	L.t_r(ci, L.f_body, Vector2(r.end.x - 21.0, r.end.y - 21.0), "どこかを押すと閉じる", 16, Color(L.INK2, 0.6))
