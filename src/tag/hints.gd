extends RefCounted
## UI-F：新しい言葉の手がかり。説明の文を増やさず、その場・その相手のそばに一言だけ出す。
##   ・攻撃先の一言：攻撃する駒をつかんでいる間、狙える敵ごとに Ext.attack_note(…, true)（{text, style}。「挟撃：反撃なし」など）。
##     狙えない敵に矢を重ねたら Ext.attack_note(…, false)（「奇襲：この手番は駒だけ」）。無ければ守護のせいかを見る。得か注意かは口が返す style（字では分けない）。
##   ・相方のひとこと：味方の手番の頭に Ext.mate_say(g, 1, 次の手)（相方がボットのときだけ。次の手は卓が Bot.best で一度だけ読む）。
##     読める長さのあいだは消さない。人が相方より先に札を出して、もう合わなくなった約束は消す。
##   ・出せない理由：出せない札・攻撃できない駒をつかんだ／引っぱって離したとき、そのそばに一言（同じ理由は 1.5 秒に1回まで）。
##   ・起きなかった効果：出来事 fizzle（場がいっぱい）を、効果の出どころの上に。
##   ・差し入れが届いた：効果の出どころから、受け取った席のマナへ粒が走る。
## どれも表示だけ：ルールの状態（g.s）を変えない・乱数を進めない（読むのは Ext.attack_note・mate_say と g の読み口だけ）。
##
## 卓（b＝src/tag/table.gd）とのつなぎ目（卓の側は1〜2行ずつ）：
##   battle_boot → setup(b)／_battle_clear → reset()
##   _begin_team_turn → mate_line(次の手)（true＝箱の言葉のひとことを言った。決まり文句は言わない）
##   _say("") → say_held() の間は消さない／_apply の play（人が相方より先に出した）→ human_played()
##   _down（つかんだ）→ tell_card(a, hi)・tell_unit(a)／_up（離した）→ tell_drop(a, 押した所)
##   _drag（攻撃の矢）→ hover_target(p)／_mark・_down・_up → refresh()
##   _show「fizzle」→ fizzle(e)／「kwfx」→ gift_fly(e)
## 見た目（look2.gd）が読む：note_for(駒)・king_note(チーム)・next_mana（マナの欄の「次の手番」）。小札の色と線は look2.gd の HINT_STYLE の1か所
## （astra r2：00-common のまま＝得は緑の実線・注意は琥珀の点線）。予告が出ている駒には「対象」の札を重ねない（1駒1枚）。
## 王の一言は、卓の lay_top で矢のあとに描く（look2.draw_king_note。astra r3：矢の点線と × に隠れない・割りこみの板より下）。

const Cards = preload("cards.gd")
const Game = preload("game.gd")
const Ext = preload("ext.gd")
const Charm = preload("charm.gd")
const Lab = preload("lab.gd")

const GROUP := "手がかり"
const WHY_DUR := 1.4              # 出せない理由の小札が出ている秒
const WHY_GAP := 1.5              # 同じ理由を、この秒のうちに2回は出さない
const SAY_PER_CHAR := 0.12        # 相方のひとことを出す長さ＝字数×0.12 秒＋1.5 秒（×LAB）
const SAY_BASE := 1.5

var b
var notes: Dictionary = {}       # 狙える相手 → {text, style}（攻撃する駒をつかんでいる間だけ）
var bad: Dictionary = {}         # 狙えない相手に矢を重ねている {t, text, style}（text が "" なら出さない）
var held := false                # いまの吹き出しは箱の言葉のひとこと（自分の時計が切れるまで消さない）
var said := ""                   # 箱の言葉のひとことの文と、そのとき渡した次の手（人が先に出したら、合うかを聞き直す）
var said_next: Dictionary = {}
var _key := ""
var _told: Dictionary = {}       # 出せない理由の文 → 最後に出した時刻（ms）


func setup(table) -> void:
	b = table
	Lab.reg_bool("hint_atk", "攻撃先の一言（挟撃・貫通…）", true, GROUP)
	Lab.reg_bool("hint_mate", "相方のひとこと（箱の言葉）", true, GROUP)
	Lab.reg("hint_say_k", "相方のひとことを出す長さ", 1.0, 0.5, 2.0, 0.1, GROUP, "×")
	Lab.reg_bool("hint_why", "出せない理由", true, GROUP)


func reset() -> void:
	notes = {}
	bad = {}
	held = false
	said = ""
	said_next = {}
	_key = ""
	_told = {}


static func on(id: String) -> bool:
	return bool(Lab.val(id, true))


# ================================================================ 攻撃先の一言
## いま攻撃先を選んでいる駒（つかんでいる間も、矢を引いている間も）。無ければ null。
func _aimer():
	var sel: Dictionary = b.sel
	if not sel.is_empty() and String(sel.get("kind", "")) == "atk":
		return sel.get("actor")
	var pr: Dictionary = b.press
	if not pr.is_empty() and String(pr.get("kind", "")) == "unit":
		return pr.get("actor")
	return null


func _aims() -> Array:
	return b.sel.get("aims", []) if not (b.sel as Dictionary).is_empty() else b.press.get("aims", [])


## 攻撃先の一言を、いまの状態で作り直す（変わったときだけ。出来事の再生中は、画面が追いつくまで待つ）。
func refresh() -> void:
	var a = _aimer()
	if a != null and not is_instance_valid(a):
		a = null
	if a == null or not on("hint_atk") or b.g == null:
		if _key != "":
			_key = ""
			_set_notes({})
		_set_bad({})
		return
	if b.busy:
		return
	var key := "%d|%d|%s" % [int(a.uid), (b.g.events as Array).size(), str(_aims())]
	if key == _key:
		return
	_key = key
	var out := {}
	var u: Dictionary = b.g.find_unit(int(a.uid))
	if not u.is_empty():
		for t in _aims():
			var r: Dictionary = Ext.attack_note(b.g, u, int(t), true)
			var text := String(r.get("text", ""))
			if b.g.cfg.has("charm") and int(t) > 0 and Charm.stab(b.g, u, b.g.find_unit(int(t))):      # 小兵のチャーム：傷ついた駒へ
				var say := "小兵：" + ("無傷で倒す" if Charm.slays() and Charm.MATE_CLEAN > 0 else "倒す" if Charm.slays() else "攻撃力+%d" % Charm.MATE_HIT)
				text = say if text == "" else "%s　%s" % [text, say]
			if text != "":
				out[int(t)] = {"text": text, "style": String(r.get("style", "good"))}
	_set_notes(out)


func _set_notes(d: Dictionary) -> void:
	if d == notes:
		return
	var fresh := false
	for t in d:
		if not notes.has(t) or String(notes[t].text) != String(d[t].text):
			fresh = true
	notes = d
	_redraw_marks()
	if fresh and not b.instant:
		b.sfx.play("pick", -9.0, 1.2)      # 一言が出た：小さく知らせる


## 攻撃の矢を引いている間：矢の先の敵（駒か王）が狙えないなら、その理由（無ければ出さない）。
func hover_target(p: Vector2) -> void:
	var t := 0
	var sel: Dictionary = b.sel
	if on("hint_atk") and not sel.is_empty() and String(sel.get("kind", "")) == "atk" and b.g != null:
		var ua = b._unit_at(p)
		if ua != null and ua.has_meta("team") and int(ua.get_meta("team")) == 1:
			t = int(ua.uid)
		elif (b.king_rect(1) as Rect2).grow(24.0).has_point(p):
			t = Game.king_of(1)
		if t != 0 and (sel.get("aims", []) as Array).has(t):
			t = 0
	if t == int(bad.get("t", 0)):
		return
	if t == 0:
		_set_bad({})
		return
	var r: Dictionary = {}
	var a = sel.get("actor")
	var u: Dictionary = b.g.find_unit(int(a.uid)) if a != null and is_instance_valid(a) else {}
	if not u.is_empty():
		r = Ext.attack_note(b.g, u, t, false)
	if String(r.get("text", "")) == "":
		r = {"text": _guard_reason(sel.get("aims", [])), "style": "warn"}
	_set_bad({"t": t, "text": String(r.text), "style": String(r.get("style", "warn"))})
	if String(r.text) != "" and not b.instant:
		b.sfx.play("pick", -9.0, 0.85)


## 狙える先に守護（拡張の taunt）の駒がいれば「守護の駒を先に」。
func _guard_reason(aims: Array) -> String:
	for t in aims:
		if int(t) <= 0:
			continue
		var e: Dictionary = b.g.find_unit(int(t))
		for k in e.get("kw", []):
			if bool(Ext.kw_def(String(k)).get("taunt", false)):
				return "%sの駒を先に" % String(Cards.kw_name(String(k)))
	return ""


func _set_bad(d: Dictionary) -> void:
	if d == bad:
		return
	bad = d
	_redraw_marks()


func _redraw_marks() -> void:
	for uid in b.units:
		var a = b.units[uid]
		if is_instance_valid(a):
			a.queue_redraw()
	b.lay_hud.queue_redraw()
	b.lay_top.queue_redraw()      # 王の一言は矢のあと（lay_top）に描く


## その駒に出す一言 {text, style}（無ければ {}）。狙えない理由が先（矢を重ねている相手だけ）。
func note_for(a) -> Dictionary:
	if a == null or not is_instance_valid(a) or _aimer() == null:
		return {}
	return _note_t(int(a.uid))


func king_note(team: int) -> Dictionary:
	if _aimer() == null:
		return {}
	return _note_t(Game.king_of(team))


func _note_t(t: int) -> Dictionary:
	if not bad.is_empty() and int(bad.t) == t:
		return bad if String(bad.text) != "" else {}
	return notes.get(t, {})


# ================================================================ 相方のひとこと
## 味方の手番の頭（卓の _begin_team_turn から。相方が人・観戦・敵の手番のときは、卓が呼ばない）。
## next＝卓がこの手番の頭に一度だけ読んだボットの次の手（_team_step と同じ予算・「待って」・連携待ち。打つ手なしは {}）。
## 箱の言葉のひとことがあれば吹き出しで言って true（出る長さ＝字数×0.12 秒＋1.5 秒。そのあいだは消さない）。
## 表示だけ：言っても言わなくても、ルールの状態・乱数・ボットの次の手は変わらない（読むのは口と g の読み口だけ）。
func mate_line(next: Dictionary) -> bool:
	held = false
	said = ""
	said_next = {}
	if b.g == null or not on("hint_mate"):
		return false
	var s := String(Ext.mate_say(b.g, 1, next))
	if s == "":
		return false
	var sec := (float(s.length()) * SAY_PER_CHAR + SAY_BASE) * float(Lab.val("hint_say_k", 1.0))
	b._say(s, sec)
	held = true
	said = s
	said_next = next
	return true


## 人が、相方より先に札を出した（卓の _apply から）：出ているひとことを、いまの状態で箱に聞き直す。
## 違う答えになった＝もう合わない約束（「最初の1枚は任せて。」「先に2マナ使うね。」）なら消す。新しいひとことは言わない（手番の頭ではない）。
## 次の手は手番の頭に読んだものを渡す（ボットは読み直さない）。
func human_played() -> void:
	if not say_held() or b.g == null:
		return
	if String(Ext.mate_say(b.g, 1, said_next)) == said:
		return
	held = false
	b._say("")


## 相方のひとことを、まだ消さない（自分の時計が切れたら、卓の _process がふつうに消す）。
func say_held() -> bool:
	return held and float(b.say_t) > 0.0


# ================================================================ 出せない理由
## 手札の札がいま出せない理由（出せるなら ""）。伏せて出せる札は「マナが足りない」にしない。
func why_card(hi: int) -> String:
	var g = b.g
	if g == null or String(b.phase) != "play" or bool(g.s.over) or b.spectator or b.auto_me:
		return ""
	if int(g.s.turn_team) != 0:
		return "いまは相手の番"
	if bool(b.me_done):
		return "手番を終えた（ボタンで戻せる）"
	var me := int(b.me)
	var hand: Array = g.s.seats[me].hand
	if hi < 0 or hi >= hand.size():
		return ""
	match String(g.why_not(me, hi)):
		"turn":
			return "いまは相手の番"
		"pend":
			return "相手が考えています"
		"blood":
			return "血が足りない"
		"mana":
			if not (g.play_targets(me, hi, {"down": true}) as Array).is_empty():
				return "伏せてなら出せる（%d）" % int(Cards.DOWN.cost)
			var c: Dictionary = Cards.get_card(String(hand[hi]))
			return "ゴールドが足りない（あと %d）" % maxi(1, int(c.cost) - int(g.mana_for(me)))
		"full":
			return "場がいっぱい"
		"traps":
			return "罠は%d枚まで" % int(g.cfg.get("trap_max", 2))
		"nofx":
			return "いま出しても何も起きない"
		"target":
			return "選べる相手がいない"
	return ""


## 味方の駒がいま攻撃できない理由（自分たちの手番の間だけ。攻撃できるなら ""）。
func why_unit(a) -> String:
	var g = b.g
	if g == null or String(b.phase) != "play" or bool(g.s.over) or b.spectator or b.auto_me:
		return ""
	if not a.has_meta("team") or int(a.get_meta("team")) != 0 or int(g.s.turn_team) != 0:
		return ""      # 敵の駒・敵の手番は、見るだけ（触れて眺めるたびに出さない）
	if bool(b.me_done):
		return "手番を終えた（ボタンで戻せる）"
	if g.s.has("pend"):
		return "相手が考えています"
	var me := int(b.atk_seat(int(a.uid)))
	var u: Dictionary = g.find_unit(int(a.uid))
	if u.is_empty() or not (g.attack_targets(me, int(a.uid)) as Array).is_empty():
		return ""
	if not g.can_control(me, u):
		return "相方の駒は相方が動かす"
	if bool(a.pub.get("asleep", false)):
		return "眠っている"
	if bool(u.sick):
		return "出したばかり"
	if int(u.atk) <= 0:
		return "攻撃力が0"
	if int(u.attacks) >= Ext.max_attacks(g, u, 1) + int(u.extra):
		return "もう攻撃した"
	return "いまは攻撃できない"


## 出せない札をつかんだ：札のそば（開いた札の上の辺の、すこし上）に一言。
## drop＝引っぱって離した（出そうとした）。敵の手番の「いまは相手の番」は、出そうとしたときだけ（読むために触れるたびには出さない）。
func tell_card(a, hi: int, drop: bool = false) -> void:
	if not drop and b.g != null and int(b.g.s.turn_team) != 0:
		return
	tell(why_card(hi), null, _card_top(a, hi))


## 攻撃できない駒をつかんだ：駒の上に一言。相方の駒（動かせない駒）は、引っぱって離したときだけ（眺めるたびには出さない）。
func tell_unit(a, drop: bool = false) -> void:
	if not drop and b.g != null:
		var u: Dictionary = b.g.find_unit(int(a.uid))
		if not u.is_empty() and not b.g.can_control(int(b.atk_seat(int(u.uid))), u):
			return
	tell(why_unit(a), a)


## 引っぱって離した（出せない札・攻撃できない駒を、つかんだまま動かして離した）：理由をもう一度（同じ理由は間をおく）。
func tell_drop(a, from: Vector2) -> void:
	if a == null or not is_instance_valid(a):
		return
	var to: Vector2 = b._mouse
	var hi: int = (b.hand as Array).find(a)
	if hi >= 0:
		if to.y < from.y - 40.0:
			tell_card(a, hi, true)
	elif to.distance_to(from) > 40.0:
		tell_unit(a, true)


## 注意の小札（琥珀の点線）を1つ。at を渡せばそこ、無ければ駒の上。同じ文は WHY_GAP 秒のうちに2回は出さない。
func tell(text: String, a, at: Vector2 = Vector2.INF) -> void:
	if text == "" or not on("hint_why") or b.instant:
		return
	var now := Time.get_ticks_msec()
	if now - int(_told.get(text, -100000)) < int(WHY_GAP * 1000.0):
		return
	_told[text] = now
	b.stage.kw_chip("", text, a, at, false, "warn", WHY_DUR, 16)


## 触れて開いた手札の、上の辺のすこし上（_layout_hand で開いた所と同じ式。札はまだ動いている途中のことがある）。
func _card_top(a, hi: int) -> Vector2:
	if b.ph != null:
		return Vector2(clampf(a.position.x, 500.0, b.sz.x - 500.0), b.hand_top() - 78.0)
	var s: Vector2 = a.size()
	var x: float = b._hand_slot(hi, (b.hand as Array).size()).x if hi >= 0 else float(a.position.x)
	x = clampf(x, a.w * 0.5 + 380.0, b.sz.x - a.w * 0.5 - 380.0)
	return Vector2(x, b.sz.y - s.y - 44.0 - 27.0)


# ================================================================ マナの欄（look2.gd が読む）
## 次の味方の手番のマナ [増減, 見込み]。増減＝持ち越し（carry、自分たちの手番の間は持ち越しの枠 save のうち、いま余っているぶんも）−前借り（debt）。
## 見込み＝game.gd の _start_turn と同じ式（上限まで1ずつ増える基本＋増減。0 より下にはしない）。表示だけ。
static func next_mana(g, team: int, now: int, mine: bool) -> Array:
	var tm: Dictionary = g.s.teams[team]
	var nxt := int(tm.get("carry", 0)) - int(tm.get("debt", 0)) + (mini(int(tm.get("save", 0)), now) if mine else 0)
	var bonus: int = int(g.cfg.get("second_mana", 0)) if team != int(g.s.first) else 0
	var base := mini(int(g.cfg.get("mana_max", 10)), int(g.cfg.get("mana_first", 1)) + int(tm.turns) + bonus)
	return [nxt, maxi(0, base + nxt)]


# ================================================================ 出来事
## 起きなかった効果（場がいっぱい）：効果の出どころ（いま出た駒・呪文・倒れた駒の場所）の上に、注意の小札。
func fizzle(e: Dictionary) -> void:
	if b.instant or String(e.get("why", "full")) != "full":
		return
	var src: Dictionary = b.stage.src
	var a = b.units.get(int(src.get("uid", 0))) if int(src.get("uid", 0)) > 0 else null
	var at := Vector2.INF
	if a == null or not is_instance_valid(a) or a.gone:
		a = null
		if src.has("pos"):
			at = (src.pos as Vector2) + Vector2(0, -60.0)
		else:
			at = Vector2(b.sz.x * 0.5, b.row_y(int(e.get("team", 0))))
	b.stage.kw_chip("", "場がいっぱい", a, at, true, "warn")


## 差し入れ（贈りマナ）が味方の席に届いた：効果の出どころから、受け取った席のマナへ粒が走る（自分＝マナの欄・相方＝相方の席）。
func gift_fly(e: Dictionary) -> void:
	if b.instant or String(e.get("kw", "")) != "gift" or not e.has("seat") or int(e.seat) > 1:
		return
	var src: Dictionary = b.stage.src
	var to: Vector2 = (b.mana_rect() as Rect2).get_center() if int(e.seat) == int(b.me) else (b.mate_rect() as Rect2).get_center()
	var from: Vector2 = src.get("pos", b.seat_spot(int(e.seat) ^ 1 if int(e.seat) < 2 else 0))
	if from.distance_to(to) > 60.0:
		b.fx.add({"kind": "shot", "pos": from, "to": to, "col": b.look.mana_col("own" if int(e.seat) == int(b.me) else "mate"), "dur": 0.5})
