extends Node2D
## UI-E：割りこみの板（横取り・罠）と、内緒の言葉（伏せ・罠の場・耳打ち）の見せ方。
##
## 卓（b＝src/tag/table.gd）とのつなぎ目（どれも1行）：
##   ・_show(e) の頭で `if await react_view.feed(e): return`（true＝ここで見せ終えた。卓はその出来事を描かない）
##   ・_pump で `recent.feed(react_view.mask(e))`（直前の数手の欄に、見えてはいけない札を出さない）
##   ・_react_step はボットの席の答えだけを流す。人の席は、その人の画面のこの板が答える（時間切れの見送りも板から）
##   ・伏せて出す：_down() で `react_view.can_down(hi)` の札もつかめるようにし、_up() の「drag」で
##     `react_view.ask_down(hi, 札)` が true なら卓は出さない（ここで「表で出す／伏せて出す」の2択を出す）
##   ・_mark() は伏せてなら出せる札も明るく、_nothing_left() は `react_view.more_to_do()` を見る
##   ・クリックとマウスの動きは、この節点の _unhandled_input が卓より先に受ける（板・2択・表にするボタンの上だけ食べる）
## ルールの状態は持たない（見せ方の状態だけ）。答えは必ず卓の _submit に流す（オンラインは中継を通って、全員が同じ順で通す）。
##
## 観戦（席なし）は、どちらの秘密も見ない（astra r4 ②）：手札は裏・罠は両側とも裏・伏せた札の正体も出さない（_secret_ok）。
## 見えてはいけないもの：伏せた駒の正体は持ち主の席だけ（相方にも見せない）。罠の中身は味方の二人だけ（敵には裏）。
##
## 層（z は絶対値。卓の fx＝10・fx_top＝20、手札は 0〜9・開いた手札 50・つかんだ札 60）：
##   この節点（z 0。lay_units のすぐ上）……横取り権の点・罠の場のラベルと空き
##   veil（z 0）……盤を少し暗くする網　／　ui（z 5）……表にするボタン・何への罠か・倒れる駒の印
##   panel（z 15）……問いの箱と帯（UI-F の小札＝fx の上。astra r1「F の説明は割りこみの選択を隠さない」）
##   cards（手札の層の中）……罠の場の札（z 0）と、板に出した札（z 16）
##   top（z 25。lay_over のすぐ上）……伏せの2択・2枚の罠の「使う」・打ち消しの ×・覗いた手札

const Cards = preload("cards.gd")
const Game = preload("game.gd")
const Bot = preload("bot.gd")
const Lab = preload("lab.gd")

const CARD_W := 210.0          # 板の札（出されようとしている札・使える罠）の幅
const CARD_W2 := 190.0         # 使える罠が2枚のとき
const SUBJ_W := 170.0          # 罠の問いの、何への罠か（出されようとしている呪文）の幅
const TOP_Y := 120.0           # 板の札の上の端（敵の王の板のすぐ下）
const BOX_W := 456.0           # 問いとボタンの箱
const BOX_H := 186.0           # 見出し・2行目（何への罠か／横取りで働かない効果）・ボタン・時間の線
const DIM := 4                 # 盤を暗くする網の濃さ（0〜16。真っ暗にしない。盤の字と絵は読めるまま）
const WARN := 1.5              # 残りこの秒から、時間の線を琥珀に
const ZONE_W := 54.0           # 罠の場の札の幅（場の空きの高さ 78 に入る大きさ）
const Z_UI := 5
const Z_PANEL := 15
const Z_CARD := 16
const Z_TOP := 25

var b                          # 卓
var top: Node2D                # 卓の lay_over の上に描く層
var veil: Node2D               # 網（modulate.a で出し入れ）
var ui: Node2D                 # 盤の上の印
var panel: Node2D              # 問いの箱と帯（網と一緒に出し入れ）
var cards: Node2D              # 手札の層の中：罠の場の札・板の罠・正体の札
var q: Dictionary = {}         # いまの問い {e, live, mine, ask_me, t, sent, said, kind, seat, target, pick}
var fading: Dictionary = {}    # 消えていく途中の問い（描くだけ）
var held = null                # 問いの間、浮かせておく札（出されようとしている札）
var _fly = null                # 横取りで飛んでいる途中の札（卓の pending に渡す前）
var hov := ""                  # 触れているボタン
var hold_arg := -1.0           # 引数 --react-hold=秒（撮影用：ボットが答えるまで・自分の席の時間切れまでを、この秒にする）
var steals_v := [-1, -1]       # 見せている残りの横取り権（チームごと。-1＝この試合には無い）
var dot_t := [-1.0, -1.0]      # 横取り権の点が消えた瞬間からの秒（消えた点を光らせる）
var _g = null                  # いまの試合（替わったら片づける）
var _ate := false              # 押したのをここで食べた（離したのも食べる）
var _mp := Vector2(-1.0, -1.0) # 最後に見たマウスの場所
var _veil_tw: Tween
# ---- 第2段
var trap_pool := false         # この試合の箱に罠がある（罠の場の空きを出す）
var zone: Array = [[], []]     # 罠の場（チームごと・伏せた順）[{n, seat, a}]
var pc: Array = []             # 板に出した、使える罠 [{n, a, ts（対象の候補）}]
var last_ask: Dictionary = {}  # 最後の問い {k, uid}（打ち消しの × をどこに出すか）
var _cancelled := false        # いまの問いの罠が打ち消した
var _trap_show = null          # 伏せる途中の罠の札（play → trap_set）
var xs: Array = []             # 打ち消しの × [{a, t, end}]
var dn: Dictionary = {}        # 伏せの2択 {a, hi, at, cid}
var dn_aim: Dictionary = {}    # 2択の「表で出す」から対象を選んでいる {a, hi}
var _dressed: Dictionary = {}  # 伏せた駒の上の印 uid → 節点
var _insp_for = null           # 見本と説明を合わせた札（触れている札が替わったら合わせ直す）
var _insp_fd := false          # 見本の札を裏にした（伏せた駒を、持ち主以外が触れた）
var _insp_gl = null            # ここで入れた説明の配列（卓が見本を作り直したら、別の配列になる）
var pk: Dictionary = {}        # 覗いた手札 {title, rect, acts, owners, done}
var _skip: Dictionary = {}     # まとめて見せた出来事の番号（覗き）
var _job_n := 0


func setup(table) -> void:
	b = table
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--react-hold="):
			hold_arg = maxf(0.0, float(s.substr(13)))
	Lab.reg("react_hold", "横取りの「ため」", 0.5, 0.0, 2.0, 0.1, "演出", "秒")
	Lab.reg("react_bot", "割りこみで、ボットが考える間", 1.2, 0.0, 4.0, 0.1, "演出", "秒")
	Lab.reg("trap_hold", "罠が表になって止まる間", 0.6, 0.0, 2.0, 0.1, "演出", "秒")
	Lab.reg("peek_secs", "覗いた手札を見せる秒", 2.5, 1.0, 6.0, 0.5, "演出", "秒")
	veil = Node2D.new()
	add_child(veil)
	veil.draw.connect(func(): _draw_veil(veil))
	veil.modulate.a = 0.0
	ui = Node2D.new()
	ui.z_index = Z_UI
	add_child(ui)
	ui.draw.connect(func(): _draw_ui(ui))
	panel = Node2D.new()
	panel.z_index = Z_PANEL
	add_child(panel)
	panel.draw.connect(func(): _draw_panel(panel))
	panel.modulate.a = 0.0
	cards = Node2D.new()
	b.lay_hand.add_child(cards)
	top = Node2D.new()
	top.z_index = Z_TOP
	b.add_child(top)
	b.move_child(top, b.lay_over.get_index() + 1)
	top.draw.connect(func(): _draw_top(top))
	b.move_child(self, b.lay_units.get_index() + 1)


## 試合が替わった・卓を片づけた：見せ方の状態を全部捨てる。
func reset() -> void:
	q = {}
	fading = {}
	for x in [held, _fly, _trap_show]:
		if x != null and is_instance_valid(x):
			x.queue_free()      # 卓の片づけ（手札・駒・pending）に入っていない札
	held = null
	_fly = null
	_trap_show = null
	for t in 2:
		for ent in zone[t]:
			if is_instance_valid(ent.a):
				ent.a.queue_free()
	for ent in pc:
		if is_instance_valid(ent.a):
			ent.a.queue_free()
	if cards != null:
		for c in cards.get_children():
			c.queue_free()      # 罠の場・板の罠・正体の札（手札からもらった札も、ここへ移してある）
	zone = [[], []]
	pc = []
	_close_peek(true)
	xs = []
	dn = {}
	dn_aim = {}
	last_ask = {}
	_cancelled = false
	_dressed = {}
	_skip = {}
	_insp_for = null
	_insp_gl = null
	if _insp_fd and b != null and b.inspect != null:
		b.inspect.set_face_down(false)
	_insp_fd = false
	hov = ""
	_ate = false
	steals_v = [-1, -1]
	dot_t = [-1.0, -1.0]
	for n in [veil, panel]:
		if n != null:
			n.modulate.a = 0.0
			n.queue_redraw()
	for n in [ui, top]:
		if n != null:
			n.queue_redraw()
	queue_redraw()


# ================================================================ 卓の _react_step から聞く口
## その席の答えを、この板が出すか（卓の _react_step はその席を飛ばす）。自分の席が人なら、いつも板。
func waits(seat: int) -> bool:
	if b == null or seat != int(b.me) or b.spectator:
		return false
	return bool(b.human[seat]) or hold_arg >= 0.0


## いまの問いが板に出てからの秒（再生の途中は進まない）。
func age() -> float:
	return float(q.get("t", 0.0)) if not q.is_empty() else 0.0


## ボットの席が答えるまでの間。「いま相手が聞かれている」という間を見せる（自動の対戦・--fast では待たない）。
func bot_wait() -> float:
	if b.instant or b.auto_run:
		return 0.0
	if hold_arg >= 0.0:
		return hold_arg
	return float(Lab.val("react_bot", 1.2))


## ボットの席の答え（その席だけを考える。react か pass）。
func bot_answer(seat: int) -> Dictionary:
	var r: Dictionary = Bot.answer(b.g, seat)
	if r.is_empty():
		return {"k": "pass", "seat": seat}
	r["k"] = "react"
	r["seat"] = seat
	return r


## 自分の席の時間切れまでの秒。
func limit() -> float:
	if hold_arg >= 0.0:
		return maxf(hold_arg, 0.1)
	if b.duo != null and b.duo.on():
		return 36000.0      # ひとりで二人分：考える時間を切らない
	return maxf(0.5, float(b.g.cfg.get("react_secs", 6)))


## 横取りの「ため」（LAB。--fast・自動では無し）。
func _hold() -> float:
	return 0.0 if (b.instant or b.auto_run) else float(Lab.val("react_hold", 0.5))


# ================================================================ 卓の手札の操作から聞く口（伏せて出す）
## その手札を、いま伏せて出せるか（自分の手番・再生していない・答えを待っていない）。
func can_down(hi: int) -> bool:
	if b == null or b.g == null or b.phase != "play" or not b.my_turn() or b.busy or b.auto_me or b.net_wait:
		return false
	return not (b.g.play_targets(int(b.me), hi, {"down": true}) as Array).is_empty()


## 卓の _up()：伏せても出せる札を場へ引っぱって離した。2択を出して true（卓は出さない）。伏せられない札は false。
func ask_down(hi: int, a) -> bool:
	if not can_down(hi) or a == null or not is_instance_valid(a):
		return false
	var s: Vector2 = a.size()
	var p: Vector2 = a.position
	p.x = clampf(p.x, 392.0 + 204.0, b.sz.x - 392.0 - 204.0)      # 2択のボタン（札の左右に 204 ずつ）が盤の中に入るように
	p.y = clampf(p.y, 130.0 + s.y * 0.5, b.sz.y - 84.0 - s.y * 0.5)
	b.sel = {"kind": "rv_down", "actor": a, "hi": hi, "aims": []}
	b.arrow = {}
	dn = {"a": a, "hi": hi, "at": p, "cid": String(a.cid)}
	hov = ""
	_hush_why(hi)
	a.z_index = 60
	a.set_open(false)
	a.set_lift(1.0)
	a.go(p, 0.0, 1.0, 0.12)
	b.sfx.play("pick", -6.0)
	b._mark()
	top.queue_redraw()
	return true


## UI-F の出せない理由の小札（つかんだときの「伏せてなら出せる（2）」）を、2択の板と重ねない（astra r3）。
## 2択のボタンが同じことを言うので、板が出たらすぐ消す（fx の小札の残り時間を詰める。文は hints.why_card と同じ）。
func _hush_why(hi: int) -> void:
	if b.fx == null or b.hints == null:
		return
	var why: String = b.hints.why_card(hi)
	if why == "":
		return
	for it in b.fx.items:
		if String(it.get("kind", "")) == "ctag" and String(it.get("text", "")) == why:
			it.dur = minf(float(it.dur), float(it.t) + 0.08)
	b.fx.queue_redraw()


## まだできることがあるか（伏せて出せる札・表にできる駒）。卓の _nothing_left が見る（手番を終えるボタンの光り方）。
func more_to_do() -> bool:
	if b == null or b.g == null or b.auto_me or b.spectator or int(b.g.s.turn_team) != 0:
		return false
	var me := int(b.me)
	for i in (b.g.s.seats[me].hand as Array).size():
		if not (b.g.play_targets(me, i, {"down": true}) as Array).is_empty():
			return true
	for u in b.g.board(0):
		if int(u.owner) == me and String(u.cid) == "_down" and b.g.can_flip(me, int(u.uid)):
			return true
	return false


# ================================================================ 秘密の見え方（astra r4 ②）
## その席の秘密を、この画面で見てよいか。owner＝伏せた札の正体（持ち主だけ）／でなければ罠の中身（味方の二人）。
## 観戦（席なし）は、どちらのチームの秘密も見ない（視点の基準が席0でも、席0の味方として扱わない）。
func _secret_ok(seat: int, owner: bool) -> bool:
	if b.spectator:
		return false
	return seat == int(b.me) if owner and not (b.duo != null and b.duo.on()) else (seat >= 0 and seat < 2)


## 観戦：席0の手札は裏で持っている。表で出た札（駒・呪文）は皆に見えるので、卓の stage.play が見せる前に表へ返す。
func _unhide_play(e: Dictionary) -> void:
	if not b.spectator or int(e.get("seat", -1)) != int(b.me):
		return
	var hi := int(e.get("hi", -1))
	if hi >= 0 and hi < (b.hand as Array).size() and is_instance_valid(b.hand[hi]) and String(b.hand[hi].cid) == String(e.get("cid", "")):
		b.hand[hi].set_face_down(false)


# ================================================================ 直前の数手の欄に渡す出来事
## 卓の _pump が recent.feed に渡す前に通す。敵の罠の札・持ち主以外の伏せ札の正体を隠し、表になった罠・駒は行にする。
func mask(e: Dictionary) -> Dictionary:
	if b == null or b.g == null:
		return e
	match String(e.get("t", "")):
		"play":
			if not bool(e.get("down", false)) and not _secret_ok(int(e.get("seat", 0)), false) and String(Cards.get_card(String(e.get("cid", ""))).get("kind", "")) == "t":
				var m := e.duplicate()
				m["cid"] = ""      # 敵の罠（観戦は両側）：裏の札の行
				return m
		"bounce":
			var a = b.units.get(int(e.get("uid", 0)))
			if a != null and is_instance_valid(a) and String(a.cid) == "_down" and not _secret_ok(int(e.get("seat", -1)), true):
				var m2 := e.duplicate()
				m2["cid"] = "_down"      # 伏せたまま手札へ戻った：正体は持ち主だけ
				return m2
		"trap", "flip":
			return {"t": "play", "seat": int(e.get("seat", 0)), "cid": String(e.get("cid", "")), "target": 0}
	return e


## 直前の数手の欄の、いまの行に小さな札（字だけ）。
func _tag(text: String) -> void:
	if b.instant or b.recent == null:
		return
	b.recent.feed({"t": "kwfx", "kw": "", "text": text})


# ================================================================ 出来事
## 卓の _show(e) の頭から呼ぶ。true を返したら、卓はその出来事を描かない（ここで見せ終えた）。
func feed(e: Dictionary) -> bool:
	if b == null or b.g == null:
		return false
	match String(e.get("t", "")):
		"ask":
			await _on_ask(e)
			return true
		"pass":
			_on_pass(e)
			return true
		"resume":
			await _on_resume()
			return true
		"play":
			if bool(e.get("down", false)):
				await _play_down(e)
				return true
			if String(Cards.get_card(String(e.get("cid", ""))).get("kind", "")) == "t":
				await _play_trap(e)
				return true
			_unhide_play(e)
		"trap_set":
			await _trap_set(e)
			return true
		"trap":
			await _on_trap(e)
			return true
		"kwfx":
			if String(e.get("kw", "")) == "cancel":
				await _on_cancel()
				return true
		"summon":
			var nx := _next_ev()
			if String(nx.get("t", "")) == "steal" and int(nx.get("uid", -1)) == int(e.uid):
				await _steal_fly(e)
			return false      # 列に置くのは卓（held を卓の pending に渡してある）
		"steal":
			await _on_steal(e)
			return true
		"refund":
			_on_refund(e)
			return true
		"flip":
			await _on_flip(e)
			return true
		"reveal":
			await _on_reveal(e)
			return true
		"peek":
			await _on_peek(e)
			return true
		"over":
			_on_over()
	return false


## 決着：割りこみの板・伏せの2択・覗いた手札・打ち消しの × を残さない（決着の板とボタンは UI-D の over_view.gd）。
## 罠の場と横取り権の点は盤の一部なので、そのまま（結果の画面の下に見えている盤と同じ）。
func _on_over() -> void:
	_close_q()
	_close_down(true)
	_close_peek(false)
	_return_traps(true)
	if not dn_aim.is_empty() and b.sel.get("actor") == dn_aim.a:
		b._cancel_sel()      # 2択の「表で出す」から対象を選んでいた
	dn_aim = {}
	xs = []
	if held != null and is_instance_valid(held) and not held.gone:
		held.vanish(0.2)
	held = null
	hov = ""
	_redraw_all()


## 次の出来事（k 個先。無ければ {}）。覗くだけ（卓の再生の順番は動かさない）。
func _next_ev(k: int = 0) -> Dictionary:
	var i: int = int(b.ev_i) + k
	return b.g.events[i] if i < (b.g.events as Array).size() else {}


## いま見せている問いの答えが、もうエンジンに入っているか（＝あとの出来事に resume がある）。
func _answered_later() -> bool:
	var evs: Array = b.g.events
	for i in range(int(b.ev_i), evs.size()):
		if String(evs[i].get("t", "")) == "resume":
			return true
	return false


func _on_ask(e: Dictionary) -> void:
	_drop_q()
	var live := not _answered_later()
	var k := String(e.get("k", ""))
	q = {"e": e.duplicate(true), "live": live, "mine": int(e.get("team", 1)) == 0, "t": 0.0, "sent": false, "said": {},
		"ask_me": false, "kind": _kind_of(e), "seat": -1, "target": 0}
	for sx in e.get("seats", []):
		q.said[int(sx)] = false
	q.ask_me = live and not b.spectator and not (b.g.asks_for(b.me) as Array).is_empty()
	last_ask = {"k": k, "uid": int(e.get("uid", 0))}
	_cancelled = false
	if live and k == "attack":
		q.target = int((b.g.pending().get("ctx", {}) as Dictionary).get("target", 0))
	if k == "play":
		# 出されようとしている札：卓の再生が出した札をもらって、問いの間だけ浮かせておく（呪文は卓が消したので、もう1枚）
		q.seat = _last_play_seat()
		var a = b.pending
		b.pending = null
		if a == null or not is_instance_valid(a) or a.gone:
			a = _make_show(String(e.get("cid", "")), int(q.seat))
		held = a
	else:
		var u = _unit_ok(int(e.get("uid", 0)))
		q.seat = int(u.pid) if u != null else -1
	if bool(q.ask_me):
		if String(q.kind) == "steal":
			_place_held()
		else:
			_place_subject()
			_pull_traps()
		b.sfx.play("bell", -6.0)
	_veil_to(1.0, 0.16)
	_redraw_all()
	if not live:
		await b._wait(0.3)      # 答えはもう来ている（記録の読み直し・中継の遅れ）：間だけ見せて続きへ


func _on_pass(e: Dictionary) -> void:
	if q.is_empty():
		return
	var seat := int(e.seat)
	q.said[seat] = true
	if seat == int(b.me):
		_end_pick()
		q.sent = true
		q.ask_me = false      # 自分は見送った：板を帯に縮める（相方がまだ考えていれば、その間）
		hov = ""
		_return_traps()
		_held_to_float()
	_redraw_all()


## 問いが閉じて、元の行動の続きへ。見送られた駒は卓の summon が場へ置く。呪文は消える（効果の線は、この札の所から）。
func _on_resume() -> void:
	_close_q()
	_return_traps()
	for x in xs:
		x["end"] = float(x.t) + 0.4
	if held != null and is_instance_valid(held) and not held.gone:
		if String(held.card.get("kind", "m")) == "m":
			b.pending = held      # 見送られた：卓の summon が、この札を場へ置く
		else:
			if not _cancelled:
				b.stage.src = {"pos": held.position, "uid": 0}
			held.vanish(0.3)
	held = null
	_cancelled = false
	await b._wait(0.1)


## 横取り：ひと呼吸ためて（LAB「横取りの『ため』」）、札が奪った側へ裏返りながら飛ぶ。列に置くのは卓の summon。
func _steal_fly(e: Dictionary) -> void:
	var a = held
	held = null
	_close_q()
	if a == null or not is_instance_valid(a) or a.gone or String(a.cid) != String(e.cid):
		return
	var team := int(e.team)
	var g0 = b.g
	_fly = a
	a.z_index = 0      # 演出の層（z 10）の「横取り」の判が、札の上に出るように（手札の層は駒の層より上なので、盤の上は通る）
	var h: float = a.size().y * a.scale.y
	b.look.stamp(a.position + Vector2(0, -h * 0.12), "横取り", b.look.BONE, 32, 1.2)      # 札の絵の上（札の上の外は敵の王の板にかかる）
	b.sfx.play("hit_face")
	a.flash(1.0, 0.4)
	var hold := _hold()
	if hold >= 0.3:
		a.punch(0.08, 0.3)      # 短い「ため」では弾ませない（裏返しの大きさの動きとぶつかる）
	await b._wait(hold)
	if not _ok(a, g0):
		return
	b.sfx.play("slide")
	await _flip_fly(a, Vector2(roundf(b.sz.x * 0.5), b.row_y(team)), 0.5)
	_fly = null
	if _ok(a, g0):
		b.pending = a


## 札を to へ飛ばしながら、横にくるりと一回り（表 → 裏 → 表）。動きはこの節点の Tween（札が途中で消えても待ちが止まらない）。
func _flip_fly(a, to: Vector2, dur: float) -> void:
	a.stop_move()
	if b.instant or not a.is_inside_tree():
		a.position = to
		return
	var d: float = b.D(dur)
	a.scale = Vector2.ONE      # 板の札はいつも大きさ 1（幅は set_w）
	var mv := create_tween()
	mv.tween_property(a, "position", to, d).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	var sq := create_tween()
	for down in [true, false]:
		sq.tween_property(a, "scale", Vector2(0.02, 1.0), d * 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		sq.tween_callback(func() -> void:
			if is_instance_valid(a):
				a.set_face_down(down))
		sq.tween_property(a, "scale", Vector2.ONE, d * 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await b._wait(dur)


func _on_steal(e: Dictionary) -> void:
	var team := Game.team_of(int(e.seat))
	steals_v[team] = int(e.get("left", 0))
	dot_t[team] = 0.0
	queue_redraw()
	_tag("横取りされた")      # 直前の数手の欄の行の頭は札を出した席（astra r4 h：どちらの画面でも、出した側が奪われた）
	await b._wait(0.15)


## 奪われた側に、払ったマナが戻る：そのチームのマナの数字の所に「マナ＋5」（astra r2：奪われた側の盤の駒の上には出さない）。
func _on_refund(e: Dictionary) -> void:
	var team := int(e.team)
	if not b.v.is_empty() and team == int(b.v.turn_team):
		b.v.mana = int(e.mana)
	if int(e.get("n", 0)) > 0 and not b.instant:
		b.look.ctag_fx(_mana_spot(team), "ゴールド＋%d" % int(e.n), b.look.mana_col("share"), 32 if team == 0 else 16, 1.3)
		b.sfx.play("bell", -4.0)
	b.lay_hud.queue_redraw()


# ================================================================ 罠：伏せる・場・問い・表になる
## 罠を出した：味方は表のまま見せ、敵は裏で見せる（中身は出さない）。このあとの trap_set で裏返って罠の場へ。
func _play_trap(e: Dictionary) -> void:
	var seat := int(e.seat)
	var cid := String(e.cid)
	var ally := _secret_ok(seat, false)      # 中身を見てよい（味方の二人。観戦はどちらも見ない）
	b.stage.settle(0.14)
	b.stage.src = {}
	b.v.mana = int(e.mana)
	b.v.hand_n[seat] = maxi(0, int(b.v.hand_n[seat]) - 1)
	var a = _take_hand(seat, int(e.get("hi", -1)), cid)
	if a != null and not ally:
		_blank(a)      # 観戦：席0の手札の裏の札。中身は持たせない（罠の場で触れても読めない）
	if a == null:
		a = _new_card(cid if ally else "", seat, b.seat_spot(seat), 60.0, not ally)
	_as_show(a)
	_trap_show = a
	b.sfx.play("play")
	b._layout_hand(0.2)
	b.lay_hud.queue_redraw()
	var own: bool = seat == int(b.me) and not b.auto_me
	var spot := _float_at(seat)
	var rw: float = 200.0 if own else float(b.REVEAL_W)
	_resize(a, rw)
	a.go(spot, 0.0, 1.0, 0.22)
	await b._wait(0.25)
	if not own:
		b.look.who_fx(spot + Vector2(0, -rw * 0.7 - 24.0), b.seat_name(seat), seat)
		await b._wait(0.95 if ally else 0.7)
	else:
		await b._wait(0.12)
	_play_notes(e, seat)


## 出した札の後始末（卓の stage.play と同じ）：手札の条件の札を点け替える・払い方の内訳。
func _play_notes(e: Dictionary, seat: int) -> void:
	if seat < 2 and b.has_method("mark_trigs_hand"):
		b.mark_trigs_hand(seat != int(b.me))
	_paid_note(e, seat)


func _paid_note(e: Dictionary, seat: int) -> void:
	var paid: Dictionary = e.get("paid", {})
	var notes: Array = []
	if int(paid.get("gift", 0)) > 0:
		notes.append("差し入れ −%d" % int(paid.gift))      # 言葉は卓の stage.play と同じ（astra r3：「差し入れ」・全角の −）
	if int(paid.get("own", 0)) > 0:
		notes.append("自分のゴールド −%d" % int(paid.own))
	if not notes.is_empty() and not b.instant:
		b.look.stamp(b.stage._seat_note_pos(seat, "gift"), "　".join(notes), b.look.BONE, 16, 1.0)


## 罠が伏せられた：見せていた札が裏返って、罠の場へ（中身は味方だけが触れて読める）。
func _trap_set(e: Dictionary) -> void:
	var seat := int(e.seat)
	var team := Game.team_of(seat)
	var n := int(e.n)
	var g0 = b.g
	var a = _trap_show
	_trap_show = null
	var cid := _trap_cid(team, n) if (team == 0 and not b.spectator) else ""
	if a == null or not is_instance_valid(a) or a.gone:
		a = _new_card(cid, seat, b.seat_spot(seat), ZONE_W, true)
	if team == 0 and cid != "" and String(a.cid) != cid:
		a.cid = cid
		a.card = Cards.get_card(cid)
	var i: int = zone[team].size()
	zone[team].append({"n": n, "seat": seat, "a": a})
	_zone_prep(a, team, seat)
	a.set_meta("rv_out", true)
	var job := _job(a)
	_tag("罠を伏せた")
	if not a.face_down and String(a.cid) != "":
		await _turn(a, func() -> void: a.set_face_down(true), 0.2)
	if not _still(a, job, g0):
		return
	b.sfx.play("slide", -4.0)
	await _fly_to(a, _zone_pos(team, i), ZONE_W, 0.3)
	if not _still(a, job, g0):
		return
	b.sfx.play("place", -6.0)
	_zone_home(a, team, _zone_index(team, n))
	_zone_layout(team, 0.1)


## 使える罠を、罠の場から板へ（聞かれた側だけ）。裏のまま飛んで、板で表に返る。
func _pull_traps() -> void:
	_return_traps(true)
	var ns := _my_trap_ns()
	var two := ns.size() >= 2
	for i in ns.size():
		var n: int = ns[i]
		var ent := _zone_find(0, n)
		var a = ent.get("a") if not ent.is_empty() else null
		if a == null or not is_instance_valid(a) or a.gone:
			a = _new_card(_trap_cid(0, n), int(b.me), _zone_pos(0, 0), ZONE_W, true)      # 場にまだ無い（読み直しの途中など）
			_zone_prep(a, 0, int(b.me))
		a.set_meta("rv_out", true)
		_band_vis(a, false)
		a.set_hl("")
		a.z_index = Z_CARD
		pc.append({"n": n, "a": a, "ts": b.g.trap_targets(b.me, n)})
		_pull_one(a, _trap_spot(i, ns.size()), CARD_W2 if two else CARD_W)
	_pc_marks()
	queue_redraw()


func _pull_one(a, at: Vector2, w: float) -> void:
	var g0 = b.g
	var job := _job(a)
	await _fly_to(a, at, w, 0.24)
	if not _still(a, job, g0):
		return
	if a.face_down:
		await _turn(a, func() -> void: a.set_face_down(false), 0.18)


## 板に出した罠を、罠の場へ戻す（見送った・ほかの罠を使った）。now＝動かさずにすぐ。
func _return_traps(now: bool = false) -> void:
	var list := pc
	pc = []
	for ent in list:
		var a = ent.a
		if a == null or not is_instance_valid(a) or a.gone:
			continue
		a.set_hl("")
		var zi := _zone_index(0, int(ent.n))
		if zi < 0:
			a.queue_free()      # 場に無い（使い終わった・作り直した）
		elif now or b.instant:
			_job(a)
			_zone_home(a, 0, zi)
		else:
			_return_one(a, int(ent.n))
	queue_redraw()


func _return_one(a, n: int) -> void:
	var g0 = b.g
	var job := _job(a)
	a.z_index = 4
	await _turn(a, func() -> void: a.set_face_down(true), 0.16)
	if not _still(a, job, g0):
		return
	var zi := _zone_index(0, n)
	if zi < 0:
		a.queue_free()
		return
	await _fly_to(a, _zone_pos(0, zi), ZONE_W, 0.24)
	if not _still(a, job, g0):
		return
	zi = _zone_index(0, n)
	if zi < 0:
		a.queue_free()
		return
	_zone_home(a, 0, zi)
	queue_redraw()


## 罠が表になる：場の札（聞かれた側は板の札）が、まんなかで大きく表に返って、少し止まる（LAB）。効果の線はここから。
func _on_trap(e: Dictionary) -> void:
	var seat := int(e.seat)
	var team := Game.team_of(seat)
	var n := int(e.n)
	var cid := String(e.cid)
	var g0 = b.g
	var a = null
	var rest: Array = []
	for ent in pc:
		if int(ent.n) == n and team == 0:
			a = ent.a
		else:
			rest.append(ent)
	pc = rest
	var ent2 := _zone_take(team, n)
	if a == null or not is_instance_valid(a) or a.gone:
		a = ent2.get("a")
	if a == null or not is_instance_valid(a) or a.gone:
		a = _new_card(cid if team == 0 else "", seat, _zone_pos(team, 0), ZONE_W, true)
	_close_q()
	_return_traps()
	_zone_layout(team, 0.2)
	var job := _job(a)
	a.set_meta("rv_trap", false)
	_band_vis(a, false)
	a.set_hl("")
	a.z_index = Z_CARD
	if b.hover == a:
		b._set_hover(null)
	var has_held: bool = held != null and is_instance_valid(held) and not held.gone
	var to := Vector2(roundf(b.sz.x * 0.5) + (150.0 if has_held else 0.0), b.mid_y())
	if has_held:
		held.z_index = 4
		_resize(held, 200.0)
		held.go(Vector2(roundf(b.sz.x * 0.5) - 150.0, b.mid_y()), 0.0, 1.0, 0.2)
	b.sfx.play("stamp", -2.0, 0.9)
	await _fly_to(a, to, float(b.REVEAL_W), 0.24)
	if not _still(a, job, g0):
		return
	if a.face_down or String(a.cid) != cid:
		await _turn(a, func() -> void:
			a.cid = cid
			a.card = Cards.get_card(cid)
			a.face_down = false
			a.redraw(), 0.2)
	if not _still(a, job, g0):
		return
	_tag("罠")
	if not b.instant:
		var h: float = a.size().y
		b.look.ctag_fx(to + Vector2(0, -h * 0.5 - 27.0), "%sの罠" % b.seat_name(seat), b.look.C_ALLY if team == 0 else b.look.C_FOE, 16, 1.3)
		a.flash(0.8, 0.3)
		b.sfx.play("bell", -2.0, 0.8)
	await b._wait(_trap_hold())
	b.stage.src = {"pos": to, "uid": 0}
	if _still(a, job, g0):
		a.vanish(0.35)
	await b._wait(0.15)


func _trap_hold() -> float:
	return 0.0 if (b.instant or b.auto_run) else float(Lab.val("trap_hold", 0.6))


## 罠が元の行動を打ち消した：出されようとしていた呪文か、攻撃した駒の上に ×。
func _on_cancel() -> void:
	_cancelled = true
	var tgt = null
	if String(last_ask.get("k", "")) == "play" and held != null and is_instance_valid(held) and not held.gone:
		tgt = held
	else:
		tgt = _unit_ok(int(last_ask.get("uid", 0)))
	if b.instant:
		return
	var at := Vector2(roundf(b.sz.x * 0.5), b.mid_y())
	if tgt != null:
		xs.append({"a": tgt, "t": 0.0})
		var h: float = tgt.size().y * tgt.scale.y
		at = tgt.position + Vector2(0, -h * 0.5 - 27.0)
		tgt.punch(0.08, 0.2)
	b.look.stamp(at, "打ち消し", b.look.BONE, 32, 1.2)
	b.sfx.play("deny")
	top.queue_redraw()
	await b._wait(0.5)


# ================================================================ 伏せ：伏せて出す・表にする・倒れて正体
## 伏せて出した：持ち主には手札の札が裏返るのが見える。ほかの席には、裏の札が席から出てくるだけ（正体は出さない）。
func _play_down(e: Dictionary) -> void:
	var seat := int(e.seat)
	var g0 = b.g
	b.stage.settle(0.14)
	b.stage.src = {}
	b.v.mana = int(e.mana)
	b.v.hand_n[seat] = maxi(0, int(b.v.hand_n[seat]) - 1)
	var a = _take_hand(seat, int(e.get("hi", -1)), "")
	if a != null and not _secret_ok(seat, true):
		_blank(a)      # 観戦：席0の手札の裏の札。正体は持たせない
	if a == null:
		a = _new_card("", seat, b.seat_spot(seat), 60.0, true)
	_as_show(a)
	a.set_meta("team", Game.team_of(seat))
	b.sfx.play("play")
	b._layout_hand(0.2)
	b.lay_hud.queue_redraw()
	var own: bool = seat == int(b.me) and not b.auto_me
	var spot := _float_at(seat)
	var rw: float = 200.0 if own else float(b.REVEAL_W)
	_resize(a, rw)
	a.go(spot, 0.0, 1.0, 0.22)
	await b._wait(0.25)
	if not _ok(a, g0):
		return
	if not a.face_down and String(a.cid) != "":
		await _turn(a, func() -> void: a.set_face_down(true), 0.22)
		if not _ok(a, g0):
			return
	if not own:
		b.look.who_fx(spot + Vector2(0, -rw * 0.7 - 24.0), b.seat_name(seat), seat)
	if not b.instant:
		b.look.stamp(spot, "伏せて出した", b.look.BONE, 32, 1.0)
	_tag("伏せた")
	_play_notes(e, seat)
	await b._wait(0.25 if own else 0.7)
	if _ok(a, g0):
		a.cid = "_down"
		a.card = Cards.get_card("_down")
		b.pending = a      # 卓の summon（cid "_down"）が、この札を場へ置く。場では、この節点が裏の上に数字を重ねる


## 伏せた駒が表になる：持ち上がって光る「ため」（0.4 秒）のあと、くるりと返って元の札になる（受けたダメージと強化は残る）。
func _on_flip(e: Dictionary) -> void:
	var seat := int(e.seat)
	b.v.mana = int(e.mana)
	b.lay_hud.queue_redraw()
	var a = _unit_ok(int(e.uid))
	if a == null:
		return
	var g0 = b.g
	b.stage.settle(0.14)
	var home: Vector2 = b.slot_of(a)
	_tag("表にした")
	_paid_note(e, seat)
	if not b.instant:
		if seat != int(b.me):
			b.look.who_fx(home + Vector2(0, -a.size().y * 0.5 - 24.0), b.seat_name(seat), seat)
		a.z_index = 3
		a.go(home + Vector2(0, -18.0), 0.0, 1.08, 0.14)
		a.flash(0.5, 0.4)
		b.sfx.play("bell", -4.0, 0.8)
	await b._wait(0.4)
	if not _ok(a, g0):
		return
	b.sfx.play("play")
	a.stop_move()
	await _turn(a, func() -> void: _flip_swap(a, e), 0.22)
	if not _ok(a, g0):
		return
	a.go(home, 0.0, 1.0, 0.12, Tween.TRANS_QUAD, Tween.EASE_IN)
	await b._wait(0.12)
	if not _ok(a, g0):
		return
	a.z_index = 0
	if not b.instant:
		b.look.land_fx(a, home)
		b.sfx.play("place")
	b.stage.src = {"pos": home, "uid": int(e.uid)}
	if b.hover == a:
		b._show_inspect()      # 触れたまま：見本と説明を、表の札に
		_insp_for = null
	await b._wait(0.2)


func _flip_swap(a, e: Dictionary) -> void:
	var c: Dictionary = Cards.get_card(String(e.cid))
	var grown: int = int(a.pub.get("max_hp", 0)) - int(a.card.get("hp", 0))
	a.cid = String(e.cid)
	a.card = c
	var kw: Array = (a.pub.get("kw", []) as Array).duplicate()
	for k in c.get("kw", []):
		if not kw.has(k):
			kw.append(k)
	a.pub["kw"] = kw
	a.pub["atk"] = int(e.atk)
	a.pub["hp"] = int(e.hp)
	a.pub["max_hp"] = int(c.get("hp", 0)) + grown
	a.pub["tough"] = kw.has("tough")
	_undress(int(a.uid))
	a.redraw()


## 裏のまま倒れた：倒れた所に正体の札が、裏から表に返って少しだけ見える（待たずに次へ）。
func _on_reveal(e: Dictionary) -> void:
	if b.instant:
		return
	var seat := int(e.seat)
	var at: Vector2 = b.stage.dead_at.get("_down|%d" % seat, Vector2.INF)
	if at == Vector2.INF:
		at = Vector2(roundf(b.sz.x * 0.5), b.row_y(Game.team_of(seat)))
	_reveal_card(String(e.cid), seat, at)
	await b._wait(0.35)


func _reveal_card(cid: String, seat: int, at: Vector2) -> void:
	var g0 = b.g
	var w: float = b.row_w(Game.team_of(seat))
	var a = _new_card(cid, seat, at, w, true)
	a.z_index = 3
	await b._wait(0.12)
	if not _ok(a, g0):
		return
	await _turn(a, func() -> void: a.set_face_down(false), 0.22)
	if not _ok(a, g0):
		return
	b.look.who_fx(at + Vector2(0, -w * 0.7 - 24.0), "%sが伏せていた" % b.seat_name(seat), seat)
	await b._wait(0.9)
	if _ok(a, g0):
		a.vanish(0.3)


# ================================================================ 覗き（耳打ち・のぞき見）
## 覗いた側のチームだけに、覗いた札の列（2.5 秒・押すと閉じる）。ほかの席には、覗いた席に印だけ。
func _on_peek(e: Dictionary) -> void:
	var i0: int = int(b.ev_i) - 1
	if _skip.has(i0):
		_skip.erase(i0)
		return
	var seat := int(e.get("seat", 0))
	var team := Game.team_of(seat)
	var list: Array = [e]
	var evs: Array = b.g.events
	var j: int = int(b.ev_i)
	while j < evs.size() and String(evs[j].get("t", "")) == "peek" and int(evs[j].get("seat", -1)) == seat:
		list.append(evs[j])
		_skip[j] = true      # 敵の手札の無作為の n 枚は、1枚ずつの出来事：まとめて1つの列にする
		j += 1
	var of0 := int(e.get("of", 0))
	var mate_peek: bool = Game.team_of(of0) == team
	var mark := "耳打ち" if mate_peek else "のぞき見"
	_tag(mark)
	var see: bool = team == 0 and not b.spectator and not (mate_peek and of0 == int(b.me))
	var rows: Array = []
	if see:
		for ev in list:
			for cid in ev.get("cards", []):
				rows.append([int(ev.get("of", 0)), String(cid)])
	if not see or rows.is_empty() or b.instant or b.auto_run:
		if not b.instant:
			b.look.ctag_fx(b.stage._seat_note_pos(seat, ""), mark, b.look.C_ALLY if team == 0 else b.look.C_FOE, 16, 1.4)
			b.sfx.play("pick", -6.0, 0.9)
			await b._wait(0.3)
		return
	var title: String = ("%sの手札" % b.seat_name(of0)) if mate_peek else ("敵の手札（無作為に%d枚）" % rows.size())
	await _show_peek(title, rows, not mate_peek)


func _show_peek(title: String, rows: Array, owners: bool) -> void:
	_close_peek(true)
	var n := rows.size()
	var w := CARD_W if n == 1 else (150.0 if n <= 5 else (120.0 if n <= 7 else 104.0))      # 1枚：板の札と同じ 210（名前と効果が初めから読める。astra r4 e）
	var gap := 12.0
	var h := w * 1.4
	var cw := n * w + (n - 1) * gap
	var bw := maxf(cw + 48.0, 456.0)
	var bh := 54.0 + h + (42.0 if owners else 21.0)
	var r := Rect2(roundf(b.sz.x * 0.5 - bw * 0.5), roundf(b.mid_y() - bh * 0.5), roundf(bw), roundf(bh))
	pk = {"title": title, "rect": r, "acts": [], "owners": [], "done": false}
	var x0: float = b.sz.x * 0.5 - cw * 0.5 + w * 0.5
	var y := r.position.y + 54.0 + h * 0.5
	for i in n:
		var a = b.CardActor.new()
		a.setup(b, String(rows[i][1]), "show", w)
		a.pid = int(rows[i][0])
		a.mine = int(rows[i][0]) < 2
		a.position = Vector2(roundf(x0 + i * (w + gap)), roundf(y))
		a.z_index = 1
		top.add_child(a)
		a.set_art_play(false)
		pk.acts.append(a)
		pk.owners.append(int(rows[i][0]) if owners else -1)
	b.sfx.play("deal", -6.0)
	top.queue_redraw()
	var g0 = b.g
	var el := 0.0
	var lim := float(Lab.val("peek_secs", 2.5))
	while not pk.is_empty() and not bool(pk.done) and b.g == g0 and el < lim:
		await get_tree().process_frame
		if pk.is_empty() or not (pk.acts as Array).has(b.hover):
			el += get_process_delta_time()      # 札に触れて読んでいる間は待つ（押すと閉じる）
	_close_peek(false)


func _close_peek(now: bool) -> void:
	if pk.is_empty():
		return
	var acts: Array = pk.acts
	pk = {}
	if b != null and acts.has(b.hover):
		b._set_hover(null)
	for a in acts:
		if is_instance_valid(a):
			if now:
				a.queue_free()
			else:
				a.vanish(0.15)
	if top != null:
		top.queue_redraw()


# ================================================================ 問いの出し入れ
func _drop_q() -> void:
	if not q.is_empty():
		_close_q()
	if held != null and is_instance_valid(held):
		held.queue_free()
	held = null
	_return_traps(true)


func _close_q() -> void:
	_end_pick()
	if q.is_empty():
		return
	fading = q
	q = {}
	hov = ""
	_veil_to(0.0, 0.2)
	ui.queue_redraw()
	top.queue_redraw()


func _veil_to(alpha: float, dur: float) -> void:
	if _veil_tw != null and _veil_tw.is_valid():
		_veil_tw.kill()
	if b.instant or not is_inside_tree():
		veil.modulate.a = alpha
		panel.modulate.a = alpha
		if alpha <= 0.0:
			fading = {}
		veil.queue_redraw()
		panel.queue_redraw()
		return
	_veil_tw = create_tween().set_parallel(true)
	_veil_tw.tween_property(veil, "modulate:a", alpha, dur)
	_veil_tw.tween_property(panel, "modulate:a", alpha, dur)
	if alpha <= 0.0:
		_veil_tw.chain().tween_callback(_faded)


func _faded() -> void:
	fading = {}
	veil.queue_redraw()
	panel.queue_redraw()


## 出来事を見ずに保留が開いている（記録の読み直しのあと など）：エンジンの保留から板を出す。
func _open_from_state() -> void:
	var p: Dictionary = b.g.pending()
	if p.is_empty():
		return
	var ctx: Dictionary = p.get("ctx", {})
	var seats: Array = (p.said as Dictionary).keys()
	seats.sort()
	var e := {"t": "ask", "k": String(p.k), "team": int(p.team), "seats": seats}
	if ctx.has("cid"):
		e["cid"] = "_down" if bool(ctx.get("down", false)) else String(ctx.cid)
	if ctx.has("uid"):
		e["uid"] = int(ctx.uid)
	q = {"e": e, "live": true, "mine": int(p.team) == 0, "t": 0.0, "sent": false, "said": {}, "ask_me": false,
		"kind": _kind_of(e), "seat": int(ctx.get("seat", -1)), "target": int(ctx.get("target", 0))}
	for sx in seats:
		q.said[int(sx)] = bool(p.said[sx])
	q.ask_me = not b.spectator and not (b.g.asks_for(b.me) as Array).is_empty()
	last_ask = {"k": String(p.k), "uid": int(ctx.get("uid", 0))}
	if String(p.k) == "play" and ctx.has("cid"):
		if held != null and is_instance_valid(held):
			held.queue_free()
		held = _make_show(String(e.cid), int(ctx.get("seat", 2)))
	if bool(q.ask_me):
		if String(q.kind) == "steal":
			_place_held()
		else:
			_place_subject()
			_pull_traps()
	_veil_to(1.0, 0.16)
	_redraw_all()


## 板の札を作る（見せるだけの札。手札の層に置く）。卓の再生が札を見せる所に、同じ大きさで。
func _make_show(cid: String, seat: int):
	var a = b._make_hand(cid, b.seat_spot(clampi(seat, 0, 3)))
	a.mode = "show"
	a.set_open(false)
	a.set_dim(0.0)
	a.z_index = 4
	a.go(_float_spot(), 0.0, 1.0, 0.0)
	a.set_w(200.0 if (seat == int(b.me) and not b.auto_me) else b.REVEAL_W)
	a.redraw()
	return a


## いまの問いの札を出した席（直前の play の出来事。見つからなければ敵A）。
func _last_play_seat() -> int:
	var evs: Array = b.g.events
	for i in range(int(b.ev_i) - 1, -1, -1):
		if String(evs[i].get("t", "")) == "play":
			return int(evs[i].seat)
	return 2


## 聞かれた側（横取り）：板の札を、まんなか上へ。
func _place_held() -> void:
	if held == null or not is_instance_valid(held):
		return
	held.set_open(false)
	held.set_hl("")
	held.z_index = Z_CARD
	held.set_w(CARD_W)
	held.redraw()
	held.go(_card_spot(), 0.0, 1.0, 0.22)


## 聞かれた側（罠）：何への罠か（出されようとしている呪文）を、使える罠の左に小さく。
func _place_subject() -> void:
	if held == null or not is_instance_valid(held):
		return
	held.set_open(false)
	held.set_hl("")
	held.z_index = Z_CARD
	_resize(held, SUBJ_W)
	held.go(_subject_spot(_my_trap_ns().size()), 0.0, 1.0, 0.22)


## 答えたあと：板の札を、場の手前の浮いている所へ戻す（帯の横）。
func _held_to_float() -> void:
	if held == null or not is_instance_valid(held) or held.gone or b.instant:
		return
	held.z_index = 4
	_resize(held, 200.0)
	held.go(_float_spot(), 0.0, 1.0, 0.2)


# ================================================================ 配置
## 板の札の真ん中（まんなか上）。
func _card_spot() -> Vector2:
	return Vector2(roundf(b.sz.x * 0.5), TOP_Y + roundf(CARD_W * 0.7))


## 使える罠の札の置き場（1枚＝まんなか上・2枚＝左右。下の端は横取りの札とそろえる）。
func _trap_spot(i: int, n: int) -> Vector2:
	if n <= 1:
		return _card_spot()
	var bottom := TOP_Y + roundf(CARD_W * 1.4)
	return Vector2(roundf(b.sz.x * 0.5) + (-107.0 if i == 0 else 107.0), roundf(bottom - CARD_W2 * 0.7))


## 何への罠か（呪文の札）：いちばん左の罠の札の、さらに左。
func _subject_spot(n: int) -> Vector2:
	var w := CARD_W2 if n >= 2 else CARD_W
	var left: float = _trap_spot(0, maxi(1, n)).x - w * 0.5
	var bottom := TOP_Y + roundf(CARD_W * 1.4)
	return Vector2(roundf(left - 24.0 - SUBJ_W * 0.5), roundf(bottom - SUBJ_W * 0.7))


## 問いとボタンの箱（板の札のすぐ下。札の下の端が少しかかる）。
func _box() -> Rect2:
	return Rect2(roundf(b.sz.x * 0.5 - BOX_W * 0.5), TOP_Y + roundf(CARD_W * 1.4) - 12.0, BOX_W, BOX_H)


## 出した札が、場の手前で浮いている所（卓の再生が札を見せる所と同じ）。
func _float_spot() -> Vector2:
	return _float_at(_last_play_seat())


func _float_at(seat: int) -> Vector2:
	return Vector2(roundf(b.sz.x * 0.5), b.mid_y() + (40.0 if seat < 2 else -40.0))


## 盤の上の細い帯（聞かれていない側・答えたあと）。まんなかの線の上、浮いている札の左（札の添え書きに読める）。
func _band() -> Rect2:
	var right: float = roundf(b.sz.x * 0.5 - b.REVEAL_W * 0.5 - 24.0)
	return Rect2(right - 390.0, b.mid_y() - 21.0, 390.0, 42.0)


## 戻ったマナを出す所：味方はマナの欄のすぐ上（欄の数字を隠さない）。敵は王の板の中、ライフの数字と右の「マナ n/m」の
## 列のあいだ（小さな札。astra r4 g：「マナ 5/5」・「ライフ」・上の辺の「奪」を隠さない）。
func _mana_spot(team: int) -> Vector2:
	if team == 0:
		var r: Rect2 = b.mana_rect()
		return Vector2(r.end.x - 88.0, r.position.y - 27.0)
	var k: Rect2 = b.king_rect(1)
	return Vector2(k.end.x - 136.0, k.position.y + 60.0)


## 罠の場の i 番目の置き場。味方＝左の列の見本札の下（エモートの右）、敵＝右上の角。
func _zone_pos(team: int, i: int) -> Vector2:
	var pitch := ZONE_W + 9.0
	if team == 0:
		var top_y: float = b.emote_rect().position.y
		return Vector2(282.0 + i * pitch, top_y + roundf(ZONE_W * 0.7))
	return Vector2(b.sz.x - 42.0 - ZONE_W * 0.5 - pitch + i * pitch, 28.0 + roundf(ZONE_W * 0.7))


# ================================================================ 罠の場
## 罠の場を、エンジンの今に合わせる（再生していない間だけ。再生の途中は trap_set・trap の出来事が動かす）。
func _sync_traps() -> void:
	var have: bool = b.g.s.has("traps")
	for t in 2:
		var want: Array = b.g.s.traps[t] if have else []
		var cur: Array = zone[t]
		var same := want.size() == cur.size()
		if same:
			for i in want.size():
				if int(want[i].n) != int(cur[i].n):
					same = false
					break
		if same:
			continue
		var old := {}
		for ent in cur:
			old[int(ent.n)] = ent
		var nz: Array = []
		for tr in want:
			var n := int(tr.n)
			if old.has(n):
				nz.append(old[n])
				old.erase(n)
			else:
				var a = _new_card(String(tr.cid) if (t == 0 and not b.spectator) else "", int(tr.seat), _zone_pos(t, nz.size()), ZONE_W, true)      # 観戦（途中から入っても）は両側とも中身なし
				_zone_prep(a, t, int(tr.seat))
				_band_vis(a, true)
				nz.append({"n": n, "seat": int(tr.seat), "a": a})
		for n in old:
			var a2 = old[n].a
			if is_instance_valid(a2) and not bool(a2.get_meta("rv_out", false)):
				a2.queue_free()
		zone[t] = nz
		_zone_layout(t, 0.2)


func _zone_layout(t: int, dur: float) -> void:
	for i in zone[t].size():
		var a = zone[t][i].a
		if not is_instance_valid(a) or a.gone or bool(a.get_meta("rv_out", false)):
			continue
		if not is_equal_approx(a.w, ZONE_W):
			a.set_w(ZONE_W)
		a.go(_zone_pos(t, i), 0.0, 1.0, dur)
	queue_redraw()


## 罠の場の札にする（印・持ち主の帯）。
func _zone_prep(a, team: int, seat: int) -> void:
	a.mode = "show"
	a.pid = seat
	a.mine = team == 0
	a.set_meta("rv_trap", true)
	a.set_hl("")
	if not a.has_meta("rv_band"):
		var ov := Node2D.new()
		ov.use_parent_material = true
		ov.visible = false
		a.add_child(ov)
		ov.draw.connect(func(): _draw_owner(ov, a))
		a.set_meta("rv_band", ov)


## 罠の場の置き場に、裏で小さく置く（動かさずに）。
func _zone_home(a, t: int, i: int) -> void:
	if a == null or not is_instance_valid(a):
		return
	_kill_tw(a)
	a.stop_move()
	a.set_face_down(true)
	a.set_w(ZONE_W)
	a.scale = Vector2.ONE
	a.rotation = 0.0
	a.position = _zone_pos(t, maxi(0, i))
	a.z_index = 0
	a.set_hl("")
	a.set_meta("rv_out", false)
	a.set_meta("rv_trap", true)
	_band_vis(a, true)
	queue_redraw()


func _band_vis(a, on: bool) -> void:
	var ov = a.get_meta("rv_band", null)
	if ov != null and is_instance_valid(ov):
		ov.visible = on
		ov.queue_redraw()


func _zone_index(t: int, n: int) -> int:
	for i in zone[t].size():
		if int(zone[t][i].n) == n:
			return i
	return -1


func _zone_find(t: int, n: int) -> Dictionary:
	var i := _zone_index(t, n)
	return zone[t][i] if i >= 0 else {}


func _zone_take(t: int, n: int) -> Dictionary:
	var i := _zone_index(t, n)
	if i < 0:
		return {}
	var ent: Dictionary = zone[t][i]
	zone[t].remove_at(i)
	return ent


## 味方の罠の中身（エンジンの今の罠の場から。無ければ ""）。
func _trap_cid(team: int, n: int) -> String:
	if not b.g.s.has("traps"):
		return ""
	for tr in b.g.s.traps[team]:
		if int(tr.n) == n:
			return String(tr.cid)
	return ""


## 自分がいま使える罠の通し番号（聞かれている分だけ。罠の場の順）。
func _my_trap_ns() -> Array:
	var out: Array = []
	for o in b.g.asks_for(b.me):
		if String(o.get("what", "")) == "trap":
			out.append(int(o.n))
	out.sort_custom(func(x, y): return _zone_index(0, int(x)) < _zone_index(0, int(y)))
	return out


func _zone_at(p: Vector2):
	for t in 2:
		for ent in zone[t]:
			var a = ent.a
			if is_instance_valid(a) and not a.gone and not bool(a.get_meta("rv_out", false)) and a.hit(p):
				return a
	return null


func _has_traps() -> bool:
	for id in Cards.all_ids():
		if String(Cards.get_card(String(id)).get("kind", "")) == "t":
			return true
	return false


# ================================================================ 札の動き（この節点の Tween と時計で待つ）
## 見せるだけの札を作る（手札の層の中・止め絵）。down＝裏で作る。
func _new_card(cid: String, seat: int, at: Vector2, w: float, down: bool):
	var a = b.CardActor.new()
	a.setup(b, cid, "show", w)
	a.pid = seat
	a.mine = seat < 2
	a.face_down = down
	a.position = at
	a.z_index = 4
	cards.add_child(a)
	a.set_art_play(false)
	return a


## 自分の席の手札の札をもらう（その場から見せる）。cid が "" なら札の名前は確かめない（伏せて出した札）。
func _take_hand(seat: int, hi: int, cid: String):
	if seat != int(b.me) or hi < 0 or hi >= (b.hand as Array).size():
		return null
	var a = b.hand[hi]
	if not is_instance_valid(a) or (cid != "" and String(a.cid) != cid):
		return null
	b.hand.remove_at(hi)
	if b.hover == a:
		b.hover = null
	if a.get_parent() != cards:
		a.reparent(cards)      # 卓の片づけは手札の札しか消さない：この節点の札としてあずかる（試合が替わったら reset で消す）
	return a


## 見せてはいけない札から中身を外す（裏で描く・触れても読めない）。
func _blank(a) -> void:
	a.cid = ""
	a.card = {}
	a.set_face_down(true)


func _as_show(a) -> void:
	a.mode = "show"
	a.set_open(false)
	a.set_dim(0.0)
	a.set_hl("")
	a.set_tilt(Vector2.ZERO)
	a.set_lift(0.0)
	a.z_index = 4


## 幅を変える（見た目の大きさは変えずに。このあとの動きで大きさ 1 へ詰める）。
func _resize(a, w: float) -> void:
	if is_equal_approx(a.w, w):
		return
	var k: float = a.w * a.scale.y / w
	a.set_w(w)
	a.scale = Vector2(k, k)


func _kill_tw(a) -> void:
	if not a.has_meta("rv_tw"):
		return
	var tw = a.get_meta("rv_tw")
	if tw is Tween and (tw as Tween).is_valid():
		(tw as Tween).kill()
	a.remove_meta("rv_tw")


## to へ飛びながら幅 w になる。
func _fly_to(a, to: Vector2, w: float, dur: float) -> void:
	if a == null or not is_instance_valid(a):
		return
	a.stop_move()
	_kill_tw(a)
	_resize(a, w)
	if b.instant or not a.is_inside_tree():
		a.position = to
		a.scale = Vector2.ONE
		return
	var d: float = b.D(dur)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(a, "position", to, d).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(a, "scale", Vector2.ONE, d).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	a.set_meta("rv_tw", tw)
	await b._wait(dur)


## 横に縮めて返す（表 ⇄ 裏）。縮みきった所で swap。
func _turn(a, swap: Callable, dur: float = 0.2) -> void:
	if a == null or not is_instance_valid(a):
		return
	_kill_tw(a)
	var sc: float = a.scale.y
	if b.instant or not a.is_inside_tree():
		a.scale = Vector2(sc, sc)
		swap.call()
		return
	var d: float = b.D(dur) * 0.5
	var tw := create_tween()
	tw.tween_property(a, "scale", Vector2(0.02, sc), d).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if is_instance_valid(a):
			swap.call())
	tw.tween_property(a, "scale", Vector2(sc, sc), d).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	a.set_meta("rv_tw", tw)
	await b._wait(dur)


## その札の動きの持ち主になる（前の動きの続きは、ここで止まる）。
func _job(a) -> int:
	_job_n += 1
	a.set_meta("rv_job", _job_n)
	return _job_n


func _still(a, job: int, g0) -> bool:
	return _ok(a, g0) and int(a.get_meta("rv_job", -1)) == job


func _ok(a, g0) -> bool:
	return a != null and is_instance_valid(a) and not a.gone and b.g == g0


func _unit_ok(uid: int):
	if uid <= 0:
		return null
	var a = b.units.get(uid)
	return a if (a != null and is_instance_valid(a) and not a.gone) else null


# ================================================================ 伏せた駒（裏の上に数字）・見本と説明
## 場の伏せた駒（cid "_down"）を裏で描き、その上に場の駒と同じ印を重ねる（look2.draw_down_marks）。表になったら外す。
func _dress_downs() -> void:
	for uid in b.units:
		var a = b.units[uid]
		if not is_instance_valid(a) or a.gone:
			continue
		var down := String(a.cid) == "_down"
		var ov = _dressed.get(int(uid))
		if ov != null and (not is_instance_valid(ov) or ov.get_parent() != a):
			ov = null
		if down and ov == null:
			a.set_face_down(true)
			var n := Node2D.new()
			n.use_parent_material = true
			a.add_child(n)
			n.draw.connect(func():
				if is_instance_valid(a):
					b.look.draw_down_marks(n, a))
			_dressed[int(uid)] = n
			ov = n
		elif not down and ov != null:
			_undress(int(uid))
			ov = null
		if ov != null:
			ov.queue_redraw()
	for uid in _dressed.keys():
		if not b.units.has(uid):
			_dressed.erase(uid)


func _undress(uid: int) -> void:
	var ov = _dressed.get(uid)
	_dressed.erase(uid)
	if ov != null and is_instance_valid(ov):
		ov.queue_free()
	var a = b.units.get(uid)
	if a != null and is_instance_valid(a):
		a.set_face_down(false)


## 触れている札が替わった：伏せた駒・罠の場の札なら、見本の札と説明を見せてよい形に合わせる。
## 卓が見本を作り直した（説明の配列が替わった）ときも、合わせ直す。
func _hover_patch() -> void:
	var hv = b.hover
	if hv == _insp_for and (_insp_gl == null or is_same(b.gloss, _insp_gl)):
		return
	if _insp_fd and b.inspect != null:
		b.inspect.set_face_down(false)
	_insp_fd = false
	_insp_gl = null
	_insp_for = hv
	if hv == null or not is_instance_valid(hv) or b.inspect == null:
		return
	if bool(hv.get_meta("rv_trap", false)):
		_patch_trap(hv)
	elif String(hv.cid) == "_down":
		_patch_down(hv)


## 伏せた駒：持ち主には正体の札と、その言葉。ほかの席（相方も）には裏と「伏せた駒」だけ。
func _patch_down(a) -> void:
	var real := ""
	if b.units.get(int(a.uid)) == a and int(a.pid) == int(b.me) and not b.spectator:
		real = String((b.g.find_unit(int(a.uid)).get("flags", {}) as Dictionary).get("real", ""))
	var states: Array = []
	for x in b._gloss_of(a):
		if String(x.get("style", "")) == "state":
			states.append(x)
	var gl: Array = []
	if real != "":
		var c: Dictionary = Cards.get_card(real)
		var ins = b.inspect
		ins.cid = real
		ins.card = c
		ins.pub = {}
		ins.redraw()
		gl.append({"mark": "伏", "name": "伏せている（正体はあなただけ）", "desc": "場では能力なしの 2/2。自分の手番に %dゴールドで表になる（出たときの効果は起きない）。" % int(c.get("cost", 0)), "style": "state"})
		gl.append_array(states)
		gl.append_array(b._gloss_of(ins))
	else:
		b.inspect.set_face_down(true)
		_insp_fd = true
		gl.append({"mark": "伏", "name": "伏せた駒", "desc": "2/2・能力なし。正体は持ち主だけが知っている。持ち主の手番に、もとのコストを払うと表になる。", "style": "state"})
		gl.append_array(states)
	_set_gloss(gl)


## 罠の場の札：味方の罠は中身の説明も。敵の罠は、だれが伏せたかだけ。
func _patch_trap(a) -> void:
	var seat := int(a.pid)
	var gl: Array = []
	if _secret_ok(seat, false) and String(a.cid) != "":
		var who := "あなた" if seat == int(b.me) else String(b.seat_name(seat))
		gl.append({"mark": "罠", "name": "伏せてある罠（%s）" % who, "desc": "敵には中身が見えない。条件が起きたら、%sが使うかどうかを選ぶ。" % who, "style": "note"})
		gl.append_array(b._gloss_of(a))
	else:
		b.inspect.set_face_down(true)      # 敵の罠：見本も裏（中身の札は持っていない）
		_insp_fd = true
		gl.append({"mark": "罠", "name": "伏せてある罠（%s）" % b.seat_name(seat), "desc": "中身は見えない。条件が起きると表になる。", "style": "note"})
	_set_gloss(gl)


func _set_gloss(gl: Array) -> void:
	b.gloss = gl
	_insp_gl = gl
	b.recent.modulate.a = 1.0
	if b.gloss_rect().position.y + float(b.look.gloss_h(gl, b.gloss_rect().size.x)) > b.recent_rect().position.y - 6.0:
		b.recent.modulate.a = 0.0      # 説明が長くて直前の数手の欄に掛かるときは、読んでいる間だけ欄を隠す（卓と同じ）
	b.lay_hud.queue_redraw()


# ================================================================ 表にするボタン（自分の伏せた駒に触れている間）
func _flip_btn() -> Dictionary:
	if b.g == null or not b.my_turn() or b.busy or b.auto_me or not b.sel.is_empty() or not b.press.is_empty() \
			or b.g.s.has("pend") or not dn.is_empty() or not pk.is_empty():
		return {}
	var a = b.hover
	if a == null or not is_instance_valid(a) or a.gone or String(a.cid) != "_down" or int(a.pid) != int(b.me) or b.units.get(int(a.uid)) != a:
		return {}
	var real := String((b.g.find_unit(int(a.uid)).get("flags", {}) as Dictionary).get("real", ""))
	if real == "":
		return {}
	var s: Vector2 = a.size() * a.scale.x
	var w := minf(s.x - 24.0, 168.0)
	var r := Rect2(roundf(a.position.x - w * 0.5), roundf(a.position.y + s.y * 0.5 - 84.0), roundf(w), 42.0)
	var ok: bool = not b.net_wait and b.g.can_flip(b.me, int(a.uid))
	return {"rect": r, "uid": int(a.uid), "label": "表にする（%d）" % int(Cards.get_card(real).get("cost", 0)), "kind": "go" if ok else "off", "real": real}


## 表にしたら倒れる敵（表になったときの destroy。s39＝最後に出た敵の駒）。
func _doomed(real: String, uid: int) -> Array:
	var out: Array = []
	for op in Cards.get_card(real).get("flip", []):
		if (op as Array).size() > 1 and String(op[0]) == "destroy" and not String(op[1]).begins_with("pick"):
			for t in b.g._targets(String(op[1]), b.me, uid, 0):
				if int(t) > 0:
					out.append(int(t))
	return out


func _do_flip(uid: int) -> void:
	hov = ""
	b.sfx.play("pick")
	b._submit({"k": "flip", "seat": b.me, "uid": uid}, false)
	ui.queue_redraw()


# ================================================================ 伏せの2択
func _dn_btns() -> Array:
	if dn.is_empty() or not is_instance_valid(dn.a):
		return []
	var s: Vector2 = dn.a.size()
	var c: Vector2 = dn.at
	var y := roundf(c.y + s.y * 0.5 + 12.0)
	var w := 198.0
	var face_ok: bool = b.g != null and not (b.g.play_targets(b.me, int(dn.hi)) as Array).is_empty()
	var cost := int(Cards.get_card(String(dn.cid)).get("cost", 0))
	return [
		{"id": "face", "rect": Rect2(roundf(c.x - w - 6.0), y, w, 48.0), "label": "表で出す（%d）" % cost, "kind": "" if face_ok else "off"},
		{"id": "down", "rect": Rect2(roundf(c.x + 6.0), y, w, 48.0), "label": "伏せて出す（%d）" % int(Cards.DOWN.cost), "kind": "go"},
	]


## 2択を閉じる。back＝札を手札へ戻す（やめた）。
func _close_down(back: bool) -> void:
	if dn.is_empty():
		return
	var a = dn.a
	dn = {}
	hov = ""
	if String(b.sel.get("kind", "")) == "rv_down":
		b.sel = {}
	if back:
		if a != null and is_instance_valid(a):
			a.set_lift(0.0)
		b.hover = null
		b._layout_hand(0.15)
		b._mark()
	top.queue_redraw()


func _do_down(id: String) -> void:
	var a = dn.a
	var hi := int(dn.hi)
	if hi >= (b.hand as Array).size() or b.hand[hi] != a or not can_down(hi):
		_close_down(true)      # 手札が動いた・もう出せない
		return
	match id:
		"down":
			_close_down(false)
			b.sfx.play("pick")
			if b._submit({"k": "play", "seat": b.me, "hi": hi, "target": 0, "down": true}, false) and not b.online:
				return
			_back_to_hand()
		"face":
			var ts: Array = b.g.play_targets(b.me, hi)
			if ts.is_empty():
				return
			_close_down(false)
			b.sfx.play("pick")
			if ts == [0]:
				if b._submit({"k": "play", "seat": b.me, "hi": hi, "target": 0}, false) and not b.online:
					return
				_back_to_hand()
				return
			# 対象を選ぶ札：卓の「対象へ矢を引く」に渡す（次に押した所が対象。外なら、やめる）
			b.sel = {"kind": "aim", "actor": a, "hi": hi, "aims": ts}
			dn_aim = {"a": a, "hi": hi}
			a.set_open(false)
			a.set_w(float(b.look.M.hand_w))
			a.z_index = 60
			a.set_lift(1.0)
			b._mouse = _mp
			b._mark()
			b._drag()


func _back_to_hand() -> void:
	b.hover = null
	b._layout_hand(0.15)
	b._mark()
	b.lay_top.queue_redraw()


# ================================================================ 毎コマ
func _process(delta: float) -> void:
	if b == null or b.look == null:
		return
	if b.g != _g:
		reset()
		_g = b.g
		trap_pool = _g != null and _has_traps()
	if b.g == null:
		return
	var busy: bool = b.busy
	if not busy:
		_sync_rights()
		_sync_traps()
	_dress_downs()
	_hover_patch()
	if not dn.is_empty() and (String(b.sel.get("kind", "")) != "rv_down" or b.sel.get("actor") != dn.a):
		_close_down(false)      # 右クリックなどで卓が選びを消した（札は卓が手札へ戻す）
	elif not dn.is_empty() and (busy or not b.my_turn()):
		_close_down(true)
	if not dn_aim.is_empty() and (String(b.sel.get("kind", "")) != "aim" or b.sel.get("actor") != dn_aim.a):
		dn_aim = {}
	if (int(steals_v[0]) >= 0 or int(steals_v[1]) >= 0) and (b.phase == "play" or b.phase == "over"):
		queue_redraw()      # 横取り権の点（小さいので毎コマ描き直す。王の板の位置・大きさの変化に合わせる）
	for t in 2:
		if float(dot_t[t]) >= 0.0:
			dot_t[t] = float(dot_t[t]) + delta
			if float(dot_t[t]) > 0.7:
				dot_t[t] = -1.0
			queue_redraw()
	if not xs.is_empty():
		var keep: Array = []
		for x in xs:
			x.t = float(x.t) + delta
			if not (x.has("end") and float(x.t) > float(x.end)) and is_instance_valid(x.a) and not x.a.gone:
				keep.append(x)
		xs = keep
		top.queue_redraw()
	if q.has("pick") and String(b.sel.get("kind", "")) != "rv_pick":
		q.erase("pick")      # 右クリック：卓が選びを消した。問いに戻る
		b.arrow = {}
		_redraw_all()
	if not q.is_empty():
		if not busy and bool(q.live) and not b._words_hold():      # 「この箱のことば」を出している間は、時計も止める（卓と同じ）
			q.t = float(q.t) + delta
			var lim := limit() if not b.auto_me or hold_arg >= 0.0 else minf(limit(), bot_wait())      # 試験用の --bot：席0もボットの速さで
			if bool(q.ask_me) and not bool(q.sent) and waits(b.me) and float(q.t) >= lim:
				_time_up()      # ひとり用は、ここで答えが通り、再生まで進んで問いが閉じることがある（q が空になる）
			if not q.is_empty() and bool(q.sent) and bool(q.ask_me) and b.online:
				# オンライン：送った答えが中継から4秒戻らず、まだ聞かれたまま＝届かなかった。板を戻す（時間切れなら、すぐ送り直す）
				q.sent_t = float(q.get("sent_t", 0.0)) + delta
				if float(q.sent_t) > 4.0 and not (b.g.asks_for(b.me) as Array).is_empty():
					q.sent = false
					q.sent_t = 0.0
					if String(q.kind) == "steal":
						_place_held()
					else:
						_place_subject()
						_pull_traps()      # 見送りで場へ戻した罠を、もう一度板へ
		if _panel_live():
			if q.has("pick"):
				_pick_arrow()
			elif b.hover != null and _over_panel(_mp) and b.sel.is_empty() and b.press.is_empty():
				b._set_hover(null)      # 板の下の駒を読んでいたら閉じる（板の字に重ねない）
		veil.queue_redraw()
		panel.queue_redraw()
		ui.queue_redraw()
		top.queue_redraw()      # 罠2枚の「対象がいない」の小札は、板へ飛んでいる札について行く
	elif not fading.is_empty():
		veil.queue_redraw()
		panel.queue_redraw()
	elif not busy and b.phase == "play" and b.g.s.has("pend") and b.throne == null:
		_open_from_state()
	_hover(_mp)
	if b.phase == "play":
		ui.queue_redraw()      # 表にするボタン・倒れる駒の印（触れている駒に合わせる）
		if not dn.is_empty() or not pk.is_empty():
			top.queue_redraw()
	if trap_pool or not zone[0].is_empty() or not zone[1].is_empty():
		queue_redraw()


## 時間切れ：自分の席は見送る（撮影の --react-hold で、席0がボットなら、ボットの答え）。
## 人の答えと同じ道（guarded＝false）で送る：ほかの席の答えが先に通っても、古い番号として落とされない。
func _time_up() -> void:
	if bool(b.human[b.me]) and not b.auto_me:
		_send({"k": "pass", "seat": b.me})
	else:
		_send(bot_answer(b.me))


## 横取り権の点を、エンジンの今に合わせる（再生していない間だけ。再生の途中は出来事 steal が進める）。
func _sync_rights() -> void:
	var on: bool = int(b.g.cfg.get("steal_rights", 0)) > 0
	for t in 2:
		var tm: Dictionary = b.g.s.teams[t]
		var n := int(tm.steals) if (on and tm.has("steals")) else -1
		if n != int(steals_v[t]):
			steals_v[t] = n
			queue_redraw()


# ================================================================ 入力（卓より先に受ける）
func _unhandled_input(ev: InputEvent) -> void:
	if b == null or b.phase != "play" or b.throne != null:
		return
	if (b.lab_view != null and b.lab_view.is_open()) or (b.menu != null and b.menu.modal()):
		return      # LAB・「この箱のことば」が上に出ている：卓（その画面）に任せる
	if ev is InputEventMouseMotion:
		_mp = ev.position
		_hover(_mp)
		if not pk.is_empty():
			# 覗いた手札：触れた札を見本に出す（ほかの操作は通さない）
			var hit = null
			for a in pk.acts:
				if is_instance_valid(a) and a.hit(_mp):
					hit = a
			b._set_hover(hit)
			get_viewport().set_input_as_handled()
			return
		if not dn.is_empty():
			get_viewport().set_input_as_handled()      # 2択の間は、卓の触れる・引っぱるを止める
			return
		if _panel_live() and not q.has("pick") and _over_panel(_mp) and b.sel.is_empty() and b.press.is_empty():
			b._set_hover(null)      # 板の上：下の駒を読まない（読む札が板の字に重ならないように）
			get_viewport().set_input_as_handled()
			return
		if b.sel.is_empty() and b.press.is_empty():
			var z = _zone_at(_mp)
			if z != null:
				b._set_hover(z)      # 罠の場の札：触れると見本と説明（味方の罠は中身・敵の罠はだれが伏せたか）
				get_viewport().set_input_as_handled()
		return
	if not (ev is InputEventMouseButton) or ev.button_index != MOUSE_BUTTON_LEFT:
		return
	if ev.pressed:
		_mp = ev.position
		if _press(ev.position):
			_ate = true
			get_viewport().set_input_as_handled()
	elif _ate:
		_ate = false
		get_viewport().set_input_as_handled()


func _hover(p: Vector2) -> void:
	var h := ""
	if not dn.is_empty():
		for bt in _dn_btns():
			if (bt.rect as Rect2).has_point(p) and String(bt.kind) != "off":
				h = "dn:" + String(bt.id)
	elif _panel_live():
		for bt in _btns():
			if (bt.rect as Rect2).has_point(p) and String(bt.kind) != "off":
				h = String(bt.id)
		if h == "" and not q.has("pick"):
			for ent in pc:
				if is_instance_valid(ent.a) and ent.a.hit(p) and not (ent.ts as Array).is_empty():
					h = "trap:%d" % int(ent.n)
	else:
		var fb := _flip_btn()
		if not fb.is_empty() and (fb.rect as Rect2).has_point(p):
			h = "flip"
	if h != hov:
		hov = h
		_pc_marks()
		_redraw_all()
		if h != "":
			b.sfx.play("pick", -10.0)


## 押した：板・2択・表にするボタンなら答える。板の箱の上は食べる（下の盤へ通さない）。それ以外は卓へ。
func _press(p: Vector2) -> bool:
	if not pk.is_empty():
		pk.done = true      # 覗いた手札：押すと閉じる
		return true
	if not dn.is_empty():
		for bt in _dn_btns():
			if (bt.rect as Rect2).has_point(p):
				if String(bt.kind) != "off":
					_do_down(String(bt.id))
				return true
		if is_instance_valid(dn.a) and dn.a.hit(p):
			return true
		_close_down(true)      # 外を押した：やめる（札は手札へ）
		return true
	if not dn_aim.is_empty() and String(b.sel.get("kind", "")) == "aim" and b.sel.get("actor") == dn_aim.a:
		# 2択の「表で出す」から対象を選んでいる：押した所が対象なら出す。外なら、やめる
		var t: int = b._aim_at(p)
		var hi := int(dn_aim.hi)
		dn_aim = {}
		b.sel = {}
		b.arrow = {}
		if t != 0 and b._submit({"k": "play", "seat": b.me, "hi": hi, "target": t}, false) and not b.online:
			return true
		_back_to_hand()
		return true
	if _panel_live():
		for bt in _btns():
			if (bt.rect as Rect2).has_point(p):
				if String(bt.kind) != "off":
					_do(String(bt.id))
				return true
		if q.has("pick"):
			var tg: int = b._aim_at(p)
			if tg != 0:
				_send({"k": "react", "seat": b.me, "what": "trap", "n": int(q.pick.n), "target": tg})
			return true      # 対象でない所：食べる（下の盤へ通さない）
		for ent in pc:
			if is_instance_valid(ent.a) and ent.a.hit(p):
				if not (ent.ts as Array).is_empty():
					_do("trap:%d" % int(ent.n))
				return true
		return _over_panel(p)
	var fb := _flip_btn()
	if not fb.is_empty() and (fb.rect as Rect2).has_point(p):
		if String(fb.kind) == "go":
			_do_flip(int(fb.uid))
		return true
	return false


func _do(id: String) -> void:
	if q.is_empty() or bool(q.sent):
		return
	match id:
		"steal":
			_send({"k": "react", "seat": b.me, "what": "steal"})
		"pass":
			_send({"k": "pass", "seat": b.me})
		"back":
			_end_pick()
			b.sfx.play("pick", -8.0)
		_:
			if id.begins_with("trap:"):
				_use_trap(int(id.substr(5)))


## 罠を使う：選ばない罠はそのまま。選ぶ罠は、対象を選ぶ（卓の印で対象が光る。右クリック・「やめる」で問いに戻る）。
func _use_trap(n: int) -> void:
	var ent := _pc_find(n)
	if ent.is_empty() or (ent.ts as Array).is_empty():
		return
	var ts: Array = ent.ts
	if ts == [0]:
		_send({"k": "react", "seat": b.me, "what": "trap", "n": n, "target": 0})
		return
	q["pick"] = {"n": n, "ts": ts}
	b.press = {}
	b.sel = {"kind": "rv_pick", "actor": ent.a, "aims": ts}
	b._set_hover(null)
	b._mark()
	hov = ""
	b.sfx.play("pick")
	_redraw_all()


func _end_pick() -> void:
	if not q.has("pick"):
		if String(b.sel.get("kind", "")) == "rv_pick":
			b.sel = {}
		return
	q.erase("pick")
	if String(b.sel.get("kind", "")) == "rv_pick":
		b.sel = {}
		b.arrow = {}
		b._mark()
	hov = ""
	_redraw_all()


func _pick_arrow() -> void:
	var ent := _pc_find(int(q.pick.n))
	if ent.is_empty() or not is_instance_valid(ent.a) or String(b.sel.get("kind", "")) != "rv_pick":
		return
	var a = ent.a
	var s: Vector2 = a.size() * a.scale.x
	b.arrow = {"from": a.position + Vector2(0, s.y * 0.3), "to": _mp, "ok": b._aim_at(_mp) != 0, "t": float(b.arrow.get("t", 0.0))}
	b.lay_top.queue_redraw()


## 答えを卓へ（人の答えと同じ道）。見送るなら、板の罠は場へ・板の札は浮いている所へ戻す。
func _send(a: Dictionary) -> void:
	q.sent = true
	q.sent_t = 0.0
	hov = ""
	_end_pick()
	var passing := String(a.get("k", "")) == "pass"
	b.sfx.play("pick", -6.0 if passing else 0.0)
	if passing:
		_return_traps()
		_held_to_float()
	_pc_marks()
	_redraw_all()
	b._submit(a, false)      # ひとり用は、ここで出来事の再生まで進んで、問いが閉じることがある（最後に呼ぶ）


func _pc_find(n: int) -> Dictionary:
	for ent in pc:
		if int(ent.n) == n:
			return ent
	return {}


## 板の罠の縁：触れている＝太い緑、使える＝緑、使えない（選べる対象がいない）＝なし。
func _pc_marks() -> void:
	var live: bool = _panel_live() and not q.has("pick")
	for ent in pc:
		var a = ent.a
		if not is_instance_valid(a):
			continue
		var ok: bool = live and not (ent.ts as Array).is_empty()
		a.set_hl("select" if (ok and hov == "trap:%d" % int(ent.n)) else ("ready" if ok else ""))


## いま押せるボタン [{id, rect, label, kind}]（板が出ていなければ []）。
func _btns() -> Array:
	var out: Array = []
	if not _panel_live():
		return out
	var r := _box()
	var y := r.position.y + 90.0
	var left := Rect2(r.position.x + 24.0, y, 216.0, 54.0)
	var right := Rect2(r.position.x + 258.0, y, r.size.x - 282.0, 54.0)
	if String(q.get("kind", "")) == "steal":
		out.append({"id": "steal", "rect": left, "label": "奪う", "kind": "go"})
		out.append({"id": "pass", "rect": right, "label": "見送る", "kind": ""})
	elif q.has("pick"):
		out.append({"id": "back", "rect": right, "label": "やめる", "kind": ""})
	else:
		if pc.size() == 1:
			var ok: bool = not (pc[0].ts as Array).is_empty()
			out.append({"id": "trap:%d" % int(pc[0].n), "rect": left, "label": "使う", "kind": "go" if ok else "off"})
		out.append({"id": "pass", "rect": right, "label": "見送る", "kind": ""})
	return out


func _panel_live() -> bool:
	return not q.is_empty() and bool(q.live) and bool(q.ask_me) and not bool(q.sent)


## 板の上か（箱・板の札・何への罠かの札）。
func _over_panel(p: Vector2) -> bool:
	if _box().has_point(p):
		return true
	if held != null and is_instance_valid(held) and not held.gone and held.hit(p):
		return true
	for ent in pc:
		if is_instance_valid(ent.a) and ent.a.hit(p):
			return true
	return false


## 問いの種類：横取り（steal）か罠（trap）か。
func _kind_of(e: Dictionary) -> String:
	if String(e.get("k", "")) == "play" and Cards.get_card(String(e.get("cid", ""))).get("kind", "") == "m":
		return "steal"
	return "trap"


func _redraw_all() -> void:
	veil.queue_redraw()
	panel.queue_redraw()
	ui.queue_redraw()
	top.queue_redraw()
	queue_redraw()


# ================================================================ 描く
## この節点（z 0）：横取り権の点（両チームの王の板の上の辺）と、罠の場のラベル・空き。
func _draw() -> void:
	if b == null or b.look == null or b.v.is_empty() or b.throne != null or not (b.phase in ["play", "over"]):
		return
	for t in 2:
		if int(steals_v[t]) >= 0:
			_rights_tab(self, t)
	if trap_pool or not zone[0].is_empty() or not zone[1].is_empty():
		for t in 2:
			_draw_zone(self, t)


## 横取り権の点：王の板の上の辺の右に掛けた小さな札（astra r2：敵の「マナ n/m」の行から離す）。残りは塗り・使ったぶんは枠。
func _rights_tab(ci: CanvasItem, t: int) -> void:
	var lk = b.look
	var r: Rect2 = b.king_rect(t)
	var total := maxi(int(b.g.cfg.get("steal_rights", 0)), int(steals_v[t]))
	var cell := 12.0
	var p := Vector2(r.end.x - 21.0, r.position.y)
	var inner := total * (cell + 6.0) + 19.0
	var tab := Rect2(p.x - inner - 9.0, p.y - 12.0, inner + 18.0, 24.0)
	lk.stair(ci, tab, 3.0, 1, lk.INK2)
	lk.stair_frame(ci, tab, 3.0, 1, Color(lk.BONE, 0.5))
	_dots(ci, p, t, cell)


## 横取り権の点。p＝右の端・縦の真ん中。残りは塗り、使ったぶんは細い枠だけ。左に「奪」の1文字。
func _dots(ci: CanvasItem, p: Vector2, team: int, cell: float) -> void:
	var lk = b.look
	var total := maxi(int(b.g.cfg.get("steal_rights", 0)), int(steals_v[team]))
	var left := int(steals_v[team])
	var x := p.x
	for i in range(total - 1, -1, -1):
		var r := Rect2(lk.snap(Vector2(x - cell, p.y - cell * 0.5)), Vector2(cell, cell))
		if i < left:
			lk.stair(ci, r, 3.0, 1, lk.BONE)
		else:
			lk.stair_frame(ci, r, 3.0, 1, Color(lk.BONE, 0.45))
			if i == left and float(dot_t[team]) >= 0.0 and int(float(dot_t[team]) * 10.0) % 2 == 0:
				lk.stair(ci, r.grow(3.0), 3.0, 1, lk.C_ATK)      # いま使った1つ：一瞬光る
		x -= cell + 6.0
	lk.t_r(ci, lk.f_head, Vector2(x - 3.0, p.y), "奪", 16, lk.BONE_SOFT)


## 罠の場：「罠」の字と、空いている置き場の点線（札は cards の中の札が描く）。
func _draw_zone(ci: CanvasItem, t: int) -> void:
	var lk = b.look
	var c0 := _zone_pos(t, 0)
	lk.tc(ci, lk.f_head, Vector2(c0.x - ZONE_W * 0.5 - 24.0, c0.y), "罠", 16, lk.BONE_SOFT)
	var used := 0
	for ent in zone[t]:
		if is_instance_valid(ent.a) and not bool(ent.a.get_meta("rv_out", false)):
			used += 1
	var n := maxi(int(b.g.cfg.get("trap_max", 2)), zone[t].size())
	for i in range(used, n):
		var p := _zone_pos(t, i)
		var r := Rect2(lk.snap(p - Vector2(ZONE_W, ZONE_W * 1.4) * 0.5), lk.snap(Vector2(ZONE_W, ZONE_W * 1.4)))
		lk.dash_rect(ci, r, 3.0, 6.0, 6.0, Color(lk.BONE, 0.3))


## 罠の場の札の、持ち主の帯（札の下の端。味方は水色・敵は赤）。
func _draw_owner(ci: CanvasItem, a) -> void:
	if not is_instance_valid(a):
		return
	var lk = b.look
	var s: Vector2 = a.size()
	var cp := maxf(2.0, roundf(a.w / 196.0 * 3.0))
	var r := Rect2(-s * 0.5, s)
	var col: Color = lk.C_ALLY if int(a.pid) < 2 else lk.C_FOE
	var strip := Rect2(r.position.x + cp, r.end.y - cp - 21.0, r.size.x - cp * 2.0, 21.0)
	ci.draw_rect(strip, lk.INK2)
	ci.draw_rect(Rect2(strip.position, Vector2(strip.size.x, cp)), col)
	lk.tc(ci, lk.f_head, strip.get_center() + Vector2(0, cp * 0.5), lk.clip16(String(b.seat_name(int(a.pid))), strip.size.x), 16, col)


func _draw_veil(ci: CanvasItem) -> void:
	var d: Dictionary = q if not q.is_empty() else fading
	if d.is_empty() or b.look == null:
		return
	if bool(d.live) and bool(d.ask_me) and not bool(d.sent) and not d.has("pick"):
		b.look.dither_rect(ci, Rect2(Vector2.ZERO, b.sz), DIM, b.look.INK2)


func _draw_panel(ci: CanvasItem) -> void:
	var d: Dictionary = q if not q.is_empty() else fading
	if d.is_empty() or b.look == null:
		return
	if bool(d.live) and bool(d.ask_me) and not bool(d.sent):
		_draw_box(ci, d)
	else:
		_draw_band(ci, d)


## 聞かれた側の板：見出し・2行目・ボタン・相方の印・時間の線。
func _draw_box(ci: CanvasItem, d: Dictionary) -> void:
	var lk = b.look
	var r := _box()
	lk.frame_box(ci, r, 3.0, 2)
	var steal := String(d.get("kind", "")) == "steal"
	var x0 := r.position.x + 24.0
	var title := "奪いますか？"
	var line2 := ""
	if steal:
		line2 = _steal_note(String(d.e.get("cid", "")))
	elif d.has("pick"):
		title = "対象を選ぶ"
		line2 = "%s：光っている相手を押す" % _cname(_trap_cid(0, int(d.pick.n)))
	else:
		title = "どちらの罠を使いますか？" if pc.size() >= 2 else "この罠を使いますか？"
		line2 = _subject(d)
	lk.tl(ci, lk.f_head, Vector2(x0, r.position.y + 39.0), title, 32, lk.BONE)
	if steal:
		_dots(ci, Vector2(r.end.x - 24.0, r.position.y + 39.0), 0, 18.0)
	if line2 != "":
		lk.tl(ci, lk.f_head, Vector2(x0, r.position.y + 72.0), lk.clip16(line2, r.size.x - 48.0), 16, lk.BONE_SOFT)
	for bt in _btns():
		lk.m_btn(ci, bt.rect, String(bt.label), String(bt.kind), hov == String(bt.id), 32)
	if not steal and not d.has("pick") and pc.size() >= 2:
		lk.tl(ci, lk.f_head, Vector2(x0, r.position.y + 117.0), "使う罠の札を押す", 16, lk.C_ACT)
	# いちばん下の行：時間の線（左）と、相方の様子（右。相方も聞かれているときだけ）
	var ly := r.end.y - 18.0
	var lx1 := r.end.x - 24.0
	var mm := _mate_mark(d)
	if mm != "":
		var txt := "%s：%s" % [String(b.seat_name(int(b.me) ^ 1)).substr(0, 6), mm]
		lk.t_r(ci, lk.f_head, Vector2(lx1, ly), txt, 16, lk.C_ALLY if mm == "考え中" else lk.BONE_SOFT)
		lx1 -= lk.tw16(txt) + 18.0
	_timer_line(ci, Rect2(x0, ly - 3.0, lx1 - x0, 6.0), d)


## 横取りの2行目（astra r2）：奪った駒には起きない効果（出たとき・条件つきの効果・耳打ち）。無い札は書かない。
func _steal_note(cid: String) -> String:
	var c: Dictionary = Cards.get_card(cid)
	var parts: Array = []
	if not (c.get("on", []) as Array).is_empty():
		parts.append("『出たとき』")
	for t in c.get("trigs", []):
		var nm := "『%s』" % String(Cards.trig_name(String(t)))
		if not parts.has(nm):
			parts.append(nm)
	if (c.get("kw", []) as Array).has("whisper"):
		parts.append("『%s』" % String(Cards.kw_name("whisper")))
	if parts.is_empty():
		return ""
	return "この札の%sは働かない" % "".join(parts)


## 何への罠か（罠の問いの2行目）：「敵Aの呪文：〇〇」「敵Aの攻撃：〇〇 4/6 → 味方の王」「敵Aが出した：〇〇 4/6」。
## 駒には場のいまの数値を添える（astra r4 d：板の罠の札が、その駒の攻撃力を隠すことがある）。
func _subject(d: Dictionary) -> String:
	var e: Dictionary = d.get("e", {})
	var seat := int(d.get("seat", -1))
	var who: String = String(b.seat_name(seat)) if seat >= 0 and seat < 4 else "敵"
	match String(e.get("k", "")):
		"play":
			return "%sの呪文：%s" % [who, _cname(String(e.get("cid", "")))]
		"attack":
			return "%sの攻撃：%s → %s" % [who, _ustat(int(e.get("uid", 0))), _tname(int(d.get("target", 0)))]
		"summoned":
			return "%sが出した：%s" % [who, _ustat(int(e.get("uid", 0)))]
	return ""


## 駒の名前と、場のいまの攻撃力/体力。伏せた駒は「伏せた駒 2/2」（場の札の名前と数値だけ。正体の札は使わない）。
func _ustat(uid: int) -> String:
	var a = _unit_ok(uid)
	if a == null:
		return "駒"
	return "%s %d/%d" % [String(a.card.get("name", "駒")), int(a.pub.get("atk", 0)), int(a.pub.get("hp", 0))]


func _cname(cid: String) -> String:
	return String(Cards.get_card(cid).get("name", "")) if cid != "" else ""


## 駒の名前（場の札の名前。伏せた駒は「伏せた駒」）。
func _uname(uid: int) -> String:
	var a = _unit_ok(uid)
	return String(a.card.get("name", "駒")) if a != null else "駒"


func _tname(t: int) -> String:
	if t < 0:
		return "味方の王" if t == Game.king_of(0) else "敵の王"
	return _uname(t) if t > 0 else "？"


## 聞かれていない側（出した側・見ている側）と、答えたあと：盤の上の細い帯と、同じ縮む線。何を聞かれているかは出さない。
func _draw_band(ci: CanvasItem, d: Dictionary) -> void:
	var lk = b.look
	var r := _band()
	lk.stair(ci, r, 3.0, 1, Color(lk.INK2, 0.92))
	lk.stair_frame(ci, r, 3.0, 1, Color(lk.BONE, 0.5))
	var mine: bool = bool(d.mine)
	var txt := "相方が考えています" if mine else "相手が考えています"
	lk.tl(ci, lk.f_head, Vector2(r.position.x + 18.0, r.get_center().y), txt, 16, lk.C_ALLY if mine else lk.BONE)
	var x0: float = r.position.x + 18.0 + lk.tw16(txt) + 15.0
	_timer_line(ci, Rect2(x0, r.get_center().y - 1.0, r.end.x - 18.0 - x0, 3.0), d)


## 残り時間の細い線：左から縮む（数字は出さない）。残り 1.5 秒から琥珀。
func _timer_line(ci: CanvasItem, r: Rect2, d: Dictionary) -> void:
	var lk = b.look
	var lim := limit()
	var t := float(d.get("t", 0.0)) if bool(d.get("live", false)) else 0.0
	var fr := clampf(1.0 - t / lim, 0.0, 1.0)
	var w := roundf(r.size.x * fr / 3.0) * 3.0
	ci.draw_rect(r, Color(lk.BONE, 0.15))
	if w > 0.0:
		ci.draw_rect(Rect2(r.end.x - w, r.position.y, w, r.size.y), lk.C_ATK if t >= lim - WARN else lk.BONE)


## 相方の様子（相方も聞かれているときだけ）：「考え中」「見送り」。
func _mate_mark(d: Dictionary) -> String:
	var mate := int(b.me) ^ 1
	var said: Dictionary = d.get("said", {})
	if not said.has(mate):
		return ""
	return "見送り" if bool(said[mate]) else "考え中"


## 盤の上の印（z 5）：何への罠か（攻撃した駒・狙い・いま出た駒）と、表にするボタン・表にしたら倒れる敵。
func _draw_ui(ci: CanvasItem) -> void:
	if b == null or b.look == null or b.g == null or b.phase != "play":
		return
	var lk = b.look
	if _panel_live() and String(q.get("kind", "")) == "trap":
		var e: Dictionary = q.e
		var k := String(e.get("k", ""))
		var u = _unit_ok(int(e.get("uid", 0)))
		if u != null and (k == "attack" or k == "summoned"):
			_mark_unit(ci, u, "攻撃" if k == "attack" else "いま出た")
		if k == "attack":
			var tg := int(q.get("target", 0))
			if tg > 0 and _unit_ok(tg) != null:
				_mark_unit(ci, _unit_ok(tg), "狙い")
			elif tg < 0:
				var kr: Rect2 = b.king_rect(0 if tg == Game.king_of(0) else 1)
				lk.stair_frame(ci, kr.grow(6.0), 3.0, 1, lk.C_ATK)
				lk.col_tag(ci, Vector2(kr.get_center().x, kr.position.y - 12.0), "狙い", 16, lk.C_ATK)
	var fb := _flip_btn()
	if not fb.is_empty():
		if hov == "flip" and String(fb.kind) == "go":
			for uid in _doomed(String(fb.real), int(fb.uid)):
				var dd = _unit_ok(int(uid))
				if dd != null:
					_mark_unit(ci, dd, "倒れる")
		lk.m_btn(ci, fb.rect, String(fb.label), String(fb.kind), hov == "flip", 16)


## 盤の駒に、琥珀の枠と小さな札（何への罠か・倒れる駒）。
func _mark_unit(ci: CanvasItem, a, text: String) -> void:
	var lk = b.look
	var s: Vector2 = a.size() * a.scale.x
	var r := Rect2(a.position - s * 0.5, s)
	lk.stair_frame(ci, r.grow(6.0), 3.0, 1, lk.C_ATK)
	lk.stair_frame(ci, r.grow(12.0), 3.0, 1, Color(lk.C_ATK, 0.5))
	lk.col_tag(ci, Vector2(a.position.x, r.position.y - 3.0), text, 16, lk.C_ATK)


## いちばん上（z 25）：覗いた手札・伏せの2択・2枚の罠の「使う」・打ち消しの ×。
func _draw_top(ci: CanvasItem) -> void:
	if b == null or b.look == null:
		return
	var lk = b.look
	if not pk.is_empty():
		var r: Rect2 = pk.rect
		lk.frame_box(ci, r, 3.0, 2)
		lk.tl(ci, lk.f_head, r.position + Vector2(24.0, 30.0), String(pk.title), 16, lk.C_ALLY)
		lk.t_r(ci, lk.f_head, Vector2(r.end.x - 24.0, r.position.y + 30.0), "押すと閉じる", 16, lk.BONE_SOFT)
		var acts: Array = pk.acts
		for i in acts.size():
			var a = acts[i]
			if not is_instance_valid(a) or int(pk.owners[i]) < 0:
				continue
			lk.col_tag(ci, Vector2(a.position.x, a.position.y + a.size().y * 0.5 + 21.0), String(b.seat_name(int(pk.owners[i]))), 16, lk.C_FOE)
	for bt in _dn_btns():
		lk.m_btn(ci, bt.rect, String(bt.label), String(bt.kind), hov == "dn:" + String(bt.id), 16)
	if _panel_live() and pc.size() >= 2 and not q.has("pick"):
		# 罠2枚：押せる札は緑の枠と板の「使う罠の札を押す」で足りる（札の字に小札を重ねない）。使えない札だけ、絵の下の端に理由
		for ent in pc:
			var a2 = ent.a
			if not is_instance_valid(a2) or not (ent.ts as Array).is_empty():
				continue
			var s2: Vector2 = a2.size() * a2.scale.x
			lk.line_tag(ci, Vector2(a2.position.x, a2.position.y + s2.y * 0.08), "対象がいない", lk.BONE_SOFT, true, 16)
	for x in xs:
		_draw_x(ci, x)


## 打ち消しの ×：札の上に、赤い太い線が2本（紺の縁）。0.15 秒で引かれて、問いが閉じたら消える。
func _draw_x(ci: CanvasItem, x: Dictionary) -> void:
	var a = x.a
	if a == null or not is_instance_valid(a) or a.gone:
		return
	var lk = b.look
	var s: Vector2 = a.size() * a.scale.x
	var r := Rect2(a.position - s * 0.5, s).grow(-s.x * 0.12)
	var k := clampf(float(x.t) / 0.15, 0.0, 1.0)
	var al := 1.0 if not x.has("end") else clampf((float(x.end) - float(x.t)) / 0.25, 0.0, 1.0)
	var p1 := r.position
	var q1 := Vector2(r.end.x, r.position.y)
	var p2 := p1 + r.size * k
	var q2 := q1 + Vector2(-r.size.x, r.size.y) * k
	for pass_i in 2:
		var w := 21.0 if pass_i == 0 else 12.0
		var col: Color = Color(lk.INK2, al) if pass_i == 0 else Color(lk.C_FOE, al)
		ci.draw_line(p1, p2, col, w)
		ci.draw_line(q1, q2, col, w)
