extends RefCounted
## ボット「読む」：手番のあいだの手の並びをまとめて探し、終えたあとの相手の攻撃まで見て決める。
## bot.gd は「1手だけ試して、いちばん良い手」をくり返す。こちらは手の並び（出す → 殴る → 出す…）を幅つきで探す。
## 隠れた情報は読まない：探す前に自分たちの山を切り直し（引く札を知らない）、相手の手札は使わせない（場の駒の攻撃だけを返しに見る）。
## 使い方：var y = Yomi.new()  →  y.best(g, seats, cap, hold_link)（bot.gd の best と同じ形）
##   画面では begin → 毎フレーム step(ミリ秒) → true になったら take()。1回で全部やらないので、絵が止まらない。

const Game = preload("game.gd")
const Cards = preload("cards.gd")
const Bot = preload("bot.gd")
const MitoriBot = preload("ext/mitori_bot.gd")

const STEP_COST := 0.02      # 同じ値打ちなら手数の少ない並び
const OFF_COND := 1.2        # 条件つきの札を、条件が合わないまま出すとき（bot.gd と同じ）
const MIN_GAIN := 0.05

var width := 10              # 段ごとに残す局面の数（値打ちの順）
var face := 3                # それとは別に残す、相手の王のライフが少ない局面の数（とどめを見落とさない）
var depth := 14              # 手の並びの長さの上限
var limit := 1500            # 1回の読みで試す局面の上限
var replies := 10            # 相手の返しまで見る、終わり方の数
var reply_w := 0.6           # 値打ちのうち、返しのあとの盤で決める割合

var tried := 0               # 直前の読みで試した局面の数（計測用）
var _plan: Array = []        # [{key, a}]：続きの手。盤が思ったとおりのあいだ使う
var _gain := 0.0

var _seats: Array = []
var _cap := -1
var _hold := false
var _team := 0
var _base := 0.0
var _layer: Array = []
var _next: Array = []
var _ends: Array = []
var _seen := {}
var _i := 0
var _si := 0
var _d := 0
var _phase := ""             # ""｜"grow"｜"reply"｜"done"
var _best := {}
var _best_v := 0.0
var _rg = null               # 返しを見ている途中の盤
var _rn := 0
var _rh := {}


## 見えている物だけの指紋（山の順と乱数は入れない）。
static func key_of(g, team: int) -> int:
	var h: Array = [g.s.teams, g.s.turn_team, g.s.turn_no, g.s.has("pend"), g.s.get("traps", [])]
	for i in 4:
		var st: Dictionary = g.s.seats[i]
		h.append(st.hand if Game.team_of(i) == team else (st.hand as Array).size())
		h.append([st.played, st.get("gift", 0), st.get("pmana", 0), st.get("turn", {}), (st.deck as Array).size()])
	return h.hash()


func best(g, seats: Array, cap: int = -1, hold_link: bool = false) -> Dictionary:
	begin(g, seats, cap, hold_link)
	while not step(1000.0):
		pass
	return take()


## best と同じ読みで、手を使わずに見るだけ（相方のひとこと用）。続きは残るので、次の best は探し直さない。
func look(g, seats: Array, cap: int = -1, hold_link: bool = false) -> Dictionary:
	var a := best(g, seats, cap, hold_link)
	_plan = _best.get("seq", [])
	return a


## 読み終えた結果を、手を使わずに取っておく（次の best・look は探し直さない）。
func keep() -> void:
	_plan = _best.get("seq", [])
	_phase = ""


func forget() -> void:
	_plan = []
	_phase = ""


func busy() -> bool:
	return _phase == "grow" or _phase == "reply"


## 読み始める。前の読みの続きがそのまま使えるなら、探さずに終わる。
func begin(g, seats: Array, cap: int = -1, hold_link: bool = false) -> void:
	_best = {}
	_rg = null
	tried = 0
	_phase = "done"
	if bool(g.s.over) or g.s.has("pend"):
		_plan = []
		return
	_team = Game.team_of(int(seats[0]))
	var same := seats == _seats and hold_link == _hold and (cap < 0) == (_cap < 0)
	var k := key_of(g, _team)
	if same and not _plan.is_empty() and int(_plan[0].key) == k:
		_best = {"seq": _plan}
		_cap = cap
		return
	_seats = seats.duplicate()
	_cap = cap
	_hold = hold_link
	_plan = []
	var root = g.clone()
	root.s.rng = 1 + int(g.s.turn_no)
	for i in 4:      # 山の順は知らない：並べ直してから、本番とは別の乱数で切る
		if Game.team_of(i) == _team:
			root.hide_deck(i)
	_base = Bot.evaluate(root, _team)
	_layer = [{"g": root, "v": 0.0, "adj": 0.0, "seq": [], "used": 0, "key": k}]
	_ends = [_layer[0]]
	_next = []
	_seen = {k: true}
	_i = 0
	_si = 0
	_d = 0
	_phase = "grow"


## ms のあいだだけ読み進める。読み終わったら true。
func step(ms: float) -> bool:
	var until := Time.get_ticks_usec() + int(ms * 1000.0)
	while busy():
		if _phase == "grow":
			_grow_one()
		else:
			_reply_one()
		if Time.get_ticks_usec() >= until:
			break
	return not busy()


## 決めた手（無ければ {}）。続きは覚えておく。
func take() -> Dictionary:
	var seq: Array = _best.get("seq", [])
	_phase = ""
	if seq.is_empty():
		_plan = []
		return {}
	var a: Dictionary = (seq[0].a as Dictionary).duplicate()
	_plan = seq.slice(1)
	a["gain"] = _best_v
	return a


func _grow_one() -> void:
	if _i >= _layer.size() or tried >= limit:
		_close_layer()
		return
	var node: Dictionary = _layer[_i]
	var g = node.g
	if bool(g.s.over):
		_i += 1
		_si = 0
		return
	var seat0: int = _si      # 1回の呼び出しで1席ぶん
	_si += 1
	if _si >= _seats.size():
		_si = 0
		_i += 1
	for seat in [_seats[seat0]]:
		var st: Dictionary = g.s.seats[int(seat)]
		var own := int(st.get("gift", 0)) + int(st.get("pmana", 0))
		var cap := _cap if _cap < 0 else maxi(0, _cap - int(node.used))
		var mitori := Cards.uses("_mitori")
		var plan := MitoriBot.prepare(g, _seats, cap, _hold) if mitori else {}
		var track_vanish := mitori and Cards.uses("vanish")
		for a in Bot.actions(g, int(seat), cap):
			var adj := float(node.adj) - STEP_COST
			var used := int(node.used)
			var card := {}
			if String(a.k) == "play":
				card = Cards.get_card(String(a.cid))
				if _hold and Cards.has_link(card) and not g.linked(int(seat)):
					continue
				if mitori and MitoriBot.wait_for_mate(g, a, card, plan):
					continue
				var cost: int = int(Cards.DOWN.cost) if bool(a.get("down", false)) else g.cost_of(int(seat), card)
				used += cost
				if not Cards.trigs_of(card).is_empty() and g._active(int(seat), card).is_empty():
					adj -= OFF_COND
				if own > 0:
					adj += 0.1 * float(mini(own, cost))
			var c = g.clone()
			if track_vanish:
				c.tmp["vanished"] = []
			if not Bot.apply(c, a):
				continue
			tried += 1
			if c.s.has("pend"):
				Bot.settle(c, false)      # 相手の答えは読まない
			var k := key_of(c, _team)
			if _seen.has(k):
				continue
			_seen[k] = true
			if mitori and not bool(c.s.over):
				adj += Bot._mitori_value(g, c, a, card, plan)
			var v := Bot.evaluate(c, _team) - _base + adj
			_next.append({"g": c, "v": v, "adj": adj, "used": used, "key": k,
				"seq": node.seq + [{"key": int(node.key), "a": a}]})


func _close_layer() -> void:
	_next.sort_custom(func(a, b): return float(a.v) > float(b.v))
	var keep: Array = _next.slice(0, width)
	if face > 0 and _next.size() > width:
		var foe := 1 - _team
		var rest: Array = _next.slice(width)
		rest.sort_custom(func(a, b):
			var la := int(a.g.s.teams[foe].life)
			var lb := int(b.g.s.teams[foe].life)
			return la < lb if la != lb else float(a.v) > float(b.v))
		keep.append_array(rest.slice(0, face))
	_ends.append_array(keep)
	_d += 1
	_layer = keep
	_next = []
	_i = 0
	var won := false
	for n in keep:
		if bool(n.g.s.over) and int(n.g.s.winner) == _team:
			won = true
	if won or keep.is_empty() or _d >= depth or tried >= limit:
		_ends.sort_custom(func(a, b): return float(a.v) > float(b.v))
		var stay: Dictionary = {}      # 何もしないで終える、も必ず比べる
		for e in _ends:
			if (e.seq as Array).is_empty():
				stay = e
		_ends = _ends.slice(0, maxi(1, replies))
		if not _ends.any(func(e): return (e.seq as Array).is_empty()):
			_ends.append(stay)
		_layer = []
		_i = 0
		_best_v = -INF
		_phase = "reply"


## 終わり方を1つずつ、相手の攻撃を受けたあとまで進めて比べる。1回の呼び出しで相手の1手ぶんだけ進む（画面を止めない）。
func _reply_one() -> void:
	if _rg == null:
		if _i >= _ends.size():
			_seen = {}
			_ends = []
			_phase = "done"
			return
		var e: Dictionary = _ends[_i]
		if bool(e.g.s.over) or reply_w <= 0.0:
			_judge(float(e.v))
		else:
			_reply_begin(e.g)
		return
	var foe := 1 - _team
	var a := {}
	if _rn < 16 and not bool(_rg.s.over):
		a = Bot.best(_rg, [foe * 2, foe * 2 + 1])
	if not a.is_empty() and Bot.apply(_rg, a):
		Bot.settle(_rg, false)
		_rn += 1
		return
	for i in _rh:
		_rg.s.seats[i].hand = _rh[i] + (_rg.s.seats[i].hand as Array)
	var e2: Dictionary = _ends[_i]
	_judge(lerpf(float(e2.v), Bot.evaluate(_rg, _team) - _base + float(e2.adj), reply_w))


func _judge(v: float) -> void:
	var e: Dictionary = _ends[_i]
	_i += 1
	_rg = null
	if (e.seq as Array).is_empty():
		v += MIN_GAIN      # わずかな得のためには動かない
	if v > _best_v:
		_best_v = v
		_best = e


## 相手の手札と、いま引いた札は知らない：札は出させず、場の駒の攻撃だけを見る。
func _reply_begin(g0) -> void:
	_rg = g0.clone()
	_rn = 0
	_rh = {}
	_rg.end_turn()
	if bool(_rg.s.over):
		return
	var foe := 1 - _team
	for i in [foe * 2, foe * 2 + 1]:
		_rh[i] = _rg.s.seats[i].hand
		_rg.s.seats[i].hand = []
	_rg.s.teams[foe].mana = 0


## チームの手番を最後まで動かす（シミュ用。bot.gd の run_turn と同じ進め方）。
func run_turn(g, team: int) -> int:
	var n := 0
	forget()
	while n < 60:
		var a := best(g, [team * 2, team * 2 + 1])
		if a.is_empty() or not Bot.apply(g, a):
			break
		Bot.settle(g)
		n += 1
	if not bool(g.s.over):
		g.end_turn()
	return n
