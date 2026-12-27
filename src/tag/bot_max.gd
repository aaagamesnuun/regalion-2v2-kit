extends RefCounted
## ボット「最強」（第3版）：手番の手の並びを探し、相手の手札を何通りか想定して相手の手番をまるごと打たせ、次の自分の手番の頭で比べる。
## 使い方は bot_yomi.gd と同じ：best / look / keep / forget / busy / begin → step → take / run_turn。
## bot_yomi.gd との違い
##  1. 途中で残す局面を理由ごとに分ける：値打ち・王を削る・守り切れる・マナを増やして新しい札に届く。同じ札の対象ちがいで枠を埋めない。
##  2. 終わり方を選ぶとき、相手の場の攻撃で負ける形ばかりなら、負けない形も必ず残す。
##  3. 相手は札も使う。王を倒し切れるなら倒しにくる。相手の手番の終わりの効果まで進める。
##  4. くじ（さいころ・引いた札）まかせの勝ちを、確かな勝ちと取りちがえない（別のくじで8回やり直して確かめる）。
##  5. 読む前に、とどめ専用の探し方（bot_lethal.gd）。8回とも勝てる手順だけを、確かな勝ちとして使う。
##  6. 引く札・さいころの入った終わり方は、想定ごとに手順をやり直してから、相手の手番へ進める。
##  7. 局面の値打ちは、覚えた重み（ws・we。bot_value.gd）があればそれを、無ければ Bot.evaluate を使う。
## 覗かない：相手の手札・山・伏せた駒の表・罠の中身は、公開の情報から作った物に差し替えてから進める。

const Game = preload("game.gd")
const Cards = preload("cards.gd")
const Ext = preload("ext.gd")
const Bot = preload("bot.gd")
const MitoriBot = preload("ext/mitori_bot.gd")
const Lethal = preload("bot_lethal.gd")
const Value = preload("bot_value.gd")
const EyeBase = preload("eye_base.gd")
const Charm = preload("charm.gd")

const STEP_COST := 0.02
const OFF_COND := 1.2
const IDLE := 0.004          # わずかな得のためには動かない（丸めたあとの点）
const REPLY_MAX := 24        # 相手の1手番で進める手の上限

var width := 40              # 値打ちの順に残す数
var same := 10               # そのうち、最後に打った札（駒）が同じ物の上限
var face := 8                # 相手の王のライフが少ない順
var safe := 4                # 相手の場の攻撃に耐える余裕が大きい順（危ないときだけ）
var prep := 4                # マナを増やして、払えなかった札に届いた局面
var depth := 14
var limit := 6000
var replies := 24            # 相手の手番まで見る終わり方の数（＋守り切れる形）
var worlds := 12             # 想定する相手の手札の数
var first := 4               # 1段目で見る数
var finals := 8              # 2段目に残す終わり方の数
var scale := 22.0            # 値打ちの差を -1〜1 に丸める幅
var now_w := 0.4             # 相手の手番の前の盤の割合
var center := 11.0           # 五分の点：自分の手番の頭は −11、自分の手番を終えた所は ＋11（重みが無いとき）
var use_lethal := true
var use_replay := true
var lethal_w := 40
var lethal_n := 2500
var ws := {}                 # 覚えた重み：自分の手番の頭
var we := {}                 # 覚えた重み：自分の手番を終える直前
var grow_w := true           # 途中の並べ替えにも we を使う
var eye = null               # 盤を見る「目」（bot_eye.gd）。あれば、値打ち・途中の並べ替え・相手役・次の手番の採点に使う（ws・we より先）
var foe_eye := true          # 相手役も目で打つ（false なら1手読みの Bot.best）
var beam_mid := true         # 途中の並べ替えは「ここから続けたときの見込み」で（false なら「ここで終えたときの見込み」）
var more := 0                # 相手の手番のあと、さらに打ち進める往復の数（自分の手番＋相手の手番で1）

var tried := 0
var _plan: Array = []
var _seats: Array = []
var _cap := -1
var _hold := false
var _team := 0
var _base := 0.0
var _root = null
var _layer: Array = []
var _next: Array = []
var _ends: Array = []
var _seen := {}
var _i := 0
var _si := 0
var _d := 0
var _kill_find = null
var _phase := ""             # ""｜"kill"｜"grow"｜"reply"｜"done"
var _best := {}
var _best_v := 0.0
var _rg = null
var _rn := 0
var _rt := 1                 # あと何手番ぶん打ち進めるか
var _worlds: Array = []      # [{seat: [札…]}]：頭から手札、残りが山
var _sum: Array = []
var _num: Array = []
var _todo: Array = []        # [[終わり方, 想定], …]
var _stage := 0
var _left: Array = []        # 2段目に残した終わり方
var _lcg := 1
var _cap_next := -1          # 続きの手を使うとき、残っているはずの予算
var _sure_win := false       # 確かな勝ちが見つかった
var _kill := false           # 相手の手番：王を倒し切れるので、王だけを殴る


## 見えている物だけの指紋（山の順・乱数・敵の手札・敵の罠の中身・敵の伏せ駒の表は入れない）。
static func key_of(g, team: int) -> int:
	var h: Array = []
	for k in g.s:
		if not ["rng", "teams", "seats", "traps", "pend"].has(String(k)):
			h.append([k, g.s[k]])
	h.append(g.s.has("pend"))
	for t in 2:
		var tm: Dictionary = g.s.teams[t]
		for k in tm:
			if String(k) != "board":
				h.append([k, tm[k]])
		for u in tm.board:
			if t != team and (u.flags as Dictionary).has("real"):
				var v: Dictionary = (u as Dictionary).duplicate(true)
				v.flags.erase("real")
				h.append(v)
			else:
				h.append(u)
		if g.s.has("traps"):
			h.append(g.s.traps[t] if t == team else (g.s.traps[t] as Array).size())
	for i in 4:
		var st: Dictionary = g.s.seats[i]
		for k in st:
			if String(k) == "hand":
				h.append(st.hand if Game.team_of(i) == team else (st.hand as Array).size())
			elif String(k) == "deck":
				h.append((st.deck as Array).size())
			else:
				h.append([k, st[k]])
	return h.hash()


func best(g, seats: Array, cap: int = -1, hold_link: bool = false) -> Dictionary:
	begin(g, seats, cap, hold_link)
	while not step(1000.0):
		pass
	return take()


func look(g, seats: Array, cap: int = -1, hold_link: bool = false) -> Dictionary:
	var a := best(g, seats, cap, hold_link)
	_plan = _best.get("seq", [])
	_cap_next = cap
	return a


func keep() -> void:
	_plan = _best.get("seq", [])
	_cap_next = _cap
	_phase = ""


func forget() -> void:
	_plan = []
	_phase = ""


func busy() -> bool:
	return _phase == "kill" or _phase == "grow" or _phase == "reply"


func begin(g, seats: Array, cap: int = -1, hold_link: bool = false) -> void:
	_best = {}
	_rg = null
	tried = 0
	_phase = "done"
	if bool(g.s.over) or g.s.has("pend"):
		_plan = []
		return
	_team = Game.team_of(int(seats[0]))
	var again := seats == _seats and hold_link == _hold and cap == _cap_next
	var k := key_of(g, _team)
	if again and not _plan.is_empty() and int(_plan[0].key) == k:
		_best = {"seq": _plan}
		_cap = cap
		return
	_seats = seats.duplicate()
	_cap = cap
	_hold = hold_link
	_plan = []
	_make_worlds(g)
	var root = g.clone()
	root.s.rng = 1 + int(g.s.turn_no)
	_hide(root)
	for i in 4:      # 山の順は知らない：並べ直してから、本番とは別の乱数で切る
		if Game.team_of(i) == _team:
			root.hide_deck(i)
	_root = root
	_sure_win = false
	_base = Bot.evaluate(root, _team)
	_layer = [{"g": root, "v": 0.0, "adj": 0.0, "seq": [], "used": 0, "key": k, "tag": "", "up": false}]
	_ends = [_layer[0]]
	_next = []
	_seen = {k: true}
	_i = 0
	_si = 0
	_d = 0
	_phase = "grow"
	if use_lethal and cap < 0:
		_kill_find = Lethal.new()
		_kill_find.begin(_root, _seats, lethal_w, lethal_n)
		_phase = "kill"


## 見つけた手順は、山とさいころを8通り変えて全部勝てるときだけ使う。
func _kill_one() -> void:
	if not _kill_find.step():
		return
	var found: Array = _kill_find.seq
	_kill_find = null
	_phase = "grow"
	if found.is_empty():
		return
	var c = _root.clone()
	var seq: Array = []
	for a in found:
		seq.append({"key": key_of(c, _team), "a": a})
		Bot.apply(c, a)
		Bot.settle(c, false)
	if _luck(seq) < 1.0:
		return
	_best = {"seq": seq}
	_best_v = 1.0
	_phase = "done"


func step(ms: float) -> bool:
	var until := Time.get_ticks_usec() + int(ms * 1000.0)
	while busy():
		if _phase == "kill":
			_kill_one()
		elif _phase == "grow":
			_grow_one()
		else:
			_reply_one()
		if Time.get_ticks_usec() >= until:
			break
	return not busy()


## 時間切れ：いま分かっている所までで決める（どこで止めても、早指しより悪くはならない）。
func rush() -> void:
	if _phase == "kill":
		_kill_find = null
		_phase = "grow"
	if _phase == "grow":
		tried = limit
		_close_layer()
	if _phase == "reply":
		_rg = null
		_todo = []
		_left = range(_ends.size()).filter(func(n): return int(_num[n]) > 0)
		if _left.size() < 2:      # 相手の手番をまだ見ていない：手番を終えた盤の見込みだけで選ぶ
			_left = range(_ends.size())
			for n in _ends.size():
				_sum[n] = _now(_ends[n])
				_num[n] = 1
		_stage = 1
		_rank()


func take() -> Dictionary:
	var seq: Array = _best.get("seq", [])
	_phase = ""
	if seq.is_empty():
		_plan = []
		return {}
	var a: Dictionary = (seq[0].a as Dictionary).duplicate()
	_plan = seq.slice(1)
	_cap_next = _cap if _cap < 0 else maxi(0, _cap - _cost_of(a, _root))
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
			if String(a.k) == "flip":
				used += _cost_of(a, g)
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
			var node2 := {"g": c, "v": 0.0, "adj": adj, "used": used, "key": k, "tag": _tag(a), "up": false,
				"seq": node.seq + [{"key": int(node.key), "a": a}]}
			if bool(c.s.over):
				if int(c.s.winner) == _team:
					var p := _luck(node2.seq)
					node2["p"] = p
					node2.v = 1000.0 if p >= 1.0 else (2.0 * p - 1.0) * scale - _base
					if p >= 1.0:
						_sure_win = true
					_ends.append(node2)
				continue
			if eye != null:
				node2["x"] = _even(g, c, a, true, _look(c, true))
				node2.v = float(node2.x) * scale * 0.5 - _base + adj
				if beam_mid:
					node2["y"] = _even(g, c, a, false, _look(c, false)) + adj / (0.5 * scale)
			else:
				node2.v = Bot.evaluate(c, _team) - _base + adj
				if grow_w and not we.is_empty():
					node2["x"] = Value.logit(c, _team, we)
					node2.v = float(node2.x) * scale * 0.5 - _base + adj
			node2.up = String(a.k) == "play" and _reaches(g, c)
			_next.append(node2)


static func _tag(a: Dictionary) -> String:
	return String(a.cid) if String(a.k) == "play" else "%s%d" % [a.k, int(a.uid)]


static func _cost_of(a: Dictionary, g) -> int:
	match String(a.k):
		"play":
			return int(Cards.DOWN.cost) if bool(a.get("down", false)) else g.cost_of(int(a.seat), Cards.get_card(String(a.cid)))
		"flip":
			var u: Dictionary = g.find_unit(int(a.uid))
			return 0 if u.is_empty() or not (u.flags as Dictionary).has("real") else int(Cards.get_card(String(u.flags.real)).cost)
	return 0


## 札を出したらマナが増えて、払えなかった札が払えるようになったか。
func _reaches(g, c) -> bool:
	for seat in _seats:
		var was: int = g.mana_for(int(seat))
		var now: int = c.mana_for(int(seat))
		if now <= was:
			continue
		for cid in c.s.seats[int(seat)].hand:
			var card: Dictionary = Cards.get_card(String(cid))
			if g.cost_of(int(seat), card) > was and c.cost_of(int(seat), card) <= now:
				return true
	return false


## 同じ手順を、引く札とさいころを変えて8回やり直し、勝てた割合。
func _luck(seq: Array) -> float:
	var won := 0
	for r in 8:
		var c = _again(seq, 100 + r)
		won += int(bool(c.s.over) and int(c.s.winner) == _team)
	return float(won) / 8.0


## 同じ手順を、別の山の順とさいころでやり直した盤。通らなくなった手は飛ばす。
func _again(seq: Array, w: int):
	var c = _root.clone()
	c.s.rng = 7001 + w * 7919 + int(_root.s.turn_no)
	for seat in [_team * 2, _team * 2 + 1]:
		c.hide_deck(seat)
	for x in seq:
		if bool(c.s.over):
			break
		var a: Dictionary = x.a
		if int(a.get("hi", -1)) >= 0:
			var hand: Array = c.s.seats[int(a.seat)].hand
			if int(a.hi) >= hand.size() or String(hand[int(a.hi)]) != String(a.cid):
				var at := hand.find(String(a.cid))
				if at < 0:
					continue
				a = a.duplicate()
				a.hi = at
		if Bot.apply(c, a):
			Bot.settle(c, false)
	return c


func _by_chance(g) -> bool:
	if int(g.s.rng) != int(_root.s.rng):
		return true
	for seat in [_team * 2, _team * 2 + 1]:
		if (g.s.seats[seat].deck as Array).size() != (_root.s.seats[seat].deck as Array).size() or _flipped(_root, g, seat):
			return true
	return false


## 相手の場の駒が次の手番に全部殴ってきたとき、王に残る体力の見積もり（守護は、弱い攻撃から順に受け止める）。
func _margin(g) -> int:
	var hits: Array = []
	for u in g.board(1 - _team):
		if int(u.atk) > 0 and int(u.get("sleep", 0)) <= 0:
			for _n in maxi(1, Ext.max_attacks(g, u, 1)):
				hits.append(int(u.atk))
	hits.sort()
	for u in g.board(_team):
		var wall := false
		for k in Ext._kw_taunt:
			wall = wall or (u.kw as Array).has(k)
		var hp := int(u.hp) if wall else 0
		while hp > 0 and not hits.is_empty():
			hp -= int(hits.pop_front())
	var sum := 0
	for n in hits:
		sum += int(n)
	return int(g.s.teams[_team].life) - sum


## その席の山札の上が、新しくめくられたか（めくる前は知らない＝くじ）。
static func _flipped(g, c, seat: int) -> bool:
	return c.s.seats[seat].has("open") and not g.s.seats[seat].has("open")


## 目で見た見込み。目はチャームを知らないので、上を向いているチャームのぶんだけ足す（チャームの無い試合では何もしない）。
func _look(g, end: bool) -> float:
	var x := float(eye.value(g, _team, end))
	if g.cfg.has("charm"):
		x += (Charm.team_value(g, _team) - Charm.team_value(g, 1 - _team)) / (0.5 * scale)
	return x


## めくる札は、出た数しだいで値打ちが大きく変わる。山札の上を別の札に替えて3回やり直し、見込みを平均する。
func _even(g, c, a: Dictionary, end: bool, v: float) -> float:
	var seats: Array = [_team * 2, _team * 2 + 1].filter(func(i): return _flipped(g, c, i))
	if seats.is_empty():
		return v
	var sum := v
	var n := 1
	for k in 3:
		var h = g.clone()
		for i in seats:
			var deck: Array = h.s.seats[i].deck
			var at: int = ((k + 1) * deck.size()) / 4 - 1
			if at >= 0 and at < deck.size() - 1:
				var t = deck[at]
				deck[at] = deck[-1]
				deck[deck.size() - 1] = t
		if not Bot.apply(h, a):
			continue
		if h.s.has("pend"):
			Bot.settle(h, false)
		sum += (6.0 if int(h.s.winner) == _team else -6.0) if bool(h.s.over) else _look(h, end)
		n += 1
	return sum / float(n)


static func _by_v(a: Dictionary, b: Dictionary) -> bool:
	return float(a.v) > float(b.v)


static func _by_y(a: Dictionary, b: Dictionary) -> bool:
	return float(a.y) > float(b.y)


## 余裕の大きい順（同じなら値打ちの順）。余裕は 5 で頭打ち（守りすぎない）。
func _by_margin(a: Dictionary, b: Dictionary) -> bool:
	var x := mini(5, int(a.m))
	var y := mini(5, int(b.m))
	return x > y if x != y else float(a.v) > float(b.v)


func _close_layer() -> void:
	_next.sort_custom(_by_y if eye != null and beam_mid else _by_v)
	var keep_: Array = []
	var rest: Array = []
	var count := {}
	for n in _next:
		var c := int(count.get(n.tag, 0))
		if keep_.size() < width and c < same:
			count[n.tag] = c + 1
			keep_.append(n)
		else:
			rest.append(n)
	if not rest.is_empty():
		var up := prep
		for n in rest.duplicate():
			if up > 0 and bool(n.up):
				up -= 1
				keep_.append(n)
				rest.erase(n)
		var foe := 1 - _team
		rest.sort_custom(func(a, b):
			var la := int(a.g.s.teams[foe].life)
			var lb := int(b.g.s.teams[foe].life)
			return la < lb if la != lb else float(a.v) > float(b.v))
		keep_.append_array(rest.slice(0, face))
		rest = rest.slice(face)
		if safe > 0 and not rest.is_empty() and _in_danger(keep_):
			for n in rest:
				n["m"] = _margin(n.g)
			rest.sort_custom(_by_margin)
			keep_.append_array(rest.slice(0, safe))
	_ends.append_array(keep_)
	_d += 1
	_layer = keep_
	_next = []
	_i = 0
	_si = 0
	if _sure_win or keep_.is_empty() or _d >= depth or tried >= limit:
		_start_reply()


## いま残す形が、どれも相手の場の攻撃だけで負けるか。
func _in_danger(nodes: Array) -> bool:
	for n in nodes:
		if not n.has("p") and _margin(n.g) > 0:
			return false
	return true


func _start_reply() -> void:
	_layer = []
	_i = 0
	_sum = []
	_num = []
	_todo = []
	_stage = 0
	_rg = null
	_phase = "reply"
	_ends.sort_custom(_by_v)
	if _sure_win:
		_best = _ends[0]
		_best_v = 1.0
		_finish()
		return
	var stay := {}
	for e in _ends:
		if (e.seq as Array).is_empty():
			stay = e
	var pick: Array = _ends.slice(0, replies)
	if _ends.size() > replies and _in_danger(pick):
		var rest: Array = _ends.slice(replies)
		for n in rest:
			n["m"] = _margin(n.g) if not n.has("p") else 0
		rest.sort_custom(_by_margin)
		pick.append_array(rest.slice(0, 3))
	if not pick.any(func(e): return (e.seq as Array).is_empty()):
		pick.append(stay)
	_ends = pick
	for n in _ends.size():
		_sum.append(0.0)
		_num.append(0)
	if _ends.size() == 1:
		_best = _ends[0]
		_best_v = 0.0
		_finish()
		return
	for w in mini(first, worlds):
		for n in _ends.size():
			_todo.append([n, w])


func _now(e: Dictionary) -> float:
	if e.has("p"):
		return 2.0 * float(e.p) - 1.0
	if eye == null and we.is_empty():
		return _score(_base + float(e.v) - center)
	if not e.has("x"):
		e["x"] = _look(e.g, true) if eye != null else Value.logit(e.g, _team, we)
	return tanh(0.5 * float(e.x)) + float(e.adj) / (2.0 * scale)


## 相手の手番のあと、次の自分の手番の頭の点。
func _leaf(adj: float) -> float:
	if bool(_rg.s.over):
		return 0.0 if int(_rg.s.winner) < 0 else (1.0 if int(_rg.s.winner) == _team else -1.0)
	if eye != null:
		return tanh(0.5 * _look(_rg, false)) + adj / (2.0 * scale)
	if ws.is_empty():
		return _score(Bot.evaluate(_rg, _team) + adj + center)
	return tanh(0.5 * Value.logit(_rg, _team, ws)) + adj / (2.0 * scale)


func _mean(n: int) -> float:
	var e: Dictionary = _ends[n]
	var bonus := IDLE if (e.seq as Array).is_empty() else 0.0
	return lerpf(float(_sum[n]) / maxf(1.0, float(_num[n])), _now(e), now_w) + bonus


func _reply_one() -> void:
	if _rg == null:
		if _todo.is_empty():
			_rank()
			return
		var e: Dictionary = _ends[int(_todo[0][0])]
		if e.has("p"):
			_add(_now(e))
			return
		_reply_world(e.g, _worlds[int(_todo[0][1])])
		return
	var a := {}
	if _rn < REPLY_MAX and not bool(_rg.s.over):
		a = _foe_move() if int(_rg.s.turn_team) != _team else eye.move(_rg, _team)
	if not a.is_empty() and Bot.apply(_rg, a):
		Bot.settle(_rg, false)
		_rn += 1
		return
	if not bool(_rg.s.over):
		_rg.end_turn()      # 相手の手番の終わりと、次の自分の手番の始めの効果まで
		_rt -= 1
		if _rt > 0 and not bool(_rg.s.over):      # まだ先を打ち進める
			_rn = 0
			_kill = false
			return
	_add(_leaf(float(_ends[int(_todo[0][0])].adj)))


func _rank() -> void:
	var order: Array = range(_ends.size()) if _stage == 0 else _left
	order.sort_custom(func(a, b):
		var x := _mean(int(a))
		var y := _mean(int(b))
		return x > y if x != y else int(a) < int(b))
	if _stage == 0 and worlds > first:
		_stage = 1
		_left = order.slice(0, finals)
		for w in range(first, worlds):
			for n in _left:
				_todo.append([int(n), w])
		return
	_best = _ends[int(order[0])]
	_best_v = _mean(int(order[0]))
	_finish()


## 相手の1手。王を倒し切れるだけの攻撃が通るなら、王だけを殴る。
func _foe_move() -> Dictionary:
	var foe := 1 - _team
	var king := Game.king_of(_team)
	var sum := 0
	var hit := {}
	for u in _rg.board(foe):
		if not _rg.attack_targets(int(u.owner), int(u.uid)).has(king):
			continue
		sum += int(u.atk) * maxi(1, Ext.max_attacks(_rg, u, 1) + int(u.extra) - int(u.attacks))
		if hit.is_empty():
			hit = {"k": "atk", "seat": int(u.owner), "uid": int(u.uid), "target": king}
	if not hit.is_empty() and (_kill or sum >= int(_rg.s.teams[_team].life)):
		_kill = true
		return hit
	if eye != null and foe_eye:
		return eye.move(_rg, foe)
	return Bot.best(_rg, [foe * 2, foe * 2 + 1])


## 敵の手札・山・伏せた駒の表を、想定した物に差し替える。n0＝読み始めの手札の枚数（そのあと手札に戻った札は、見えていたので残す）。
func _put_world(g, world: Dictionary) -> void:
	for i in world:
		var st: Dictionary = g.s.seats[i]
		var cards: Array = world[i]
		var n0 := int(_hand0.get(i, 0))
		var hand: Array = cards.slice(0, mini(n0, (st.hand as Array).size()))
		hand.append_array((st.hand as Array).slice(n0))
		var m: int = (st.deck as Array).size()
		var top = st.deck[-1] if st.has("open") and m > 0 else null      # めくられて、全員が見た札
		st.hand = hand
		st.deck = cards.slice(n0, n0 + m)
		if top != null:
			st.deck[st.deck.size() - 1] = top


var _hand0 := {}


func _hide(g) -> void:
	_hand0 = {}
	for i in [(1 - _team) * 2, (1 - _team) * 2 + 1]:
		_hand0[i] = (g.s.seats[i].hand as Array).size()
	_put_world(g, _worlds[0])
	for u in g.board(1 - _team):
		(u.flags as Dictionary).erase("real")


func _reply_world(g0, world: Dictionary) -> void:
	var seq: Array = _ends[int(_todo[0][0])].seq
	if use_replay and not seq.is_empty() and _by_chance(g0):
		g0 = _again(seq, int(_todo[0][1]))
	_rg = g0.clone()
	_rn = 0
	_rt = 1 + 2 * (more if eye != null else 0)
	_kill = false
	if bool(_rg.s.over):      # やり直したら、その場で決着した
		return
	_put_world(_rg, world)
	_rg.end_turn()


func _pick(n: int) -> int:
	_lcg = (_lcg * 69069 + 40503) & 0x7fffffff
	return (_lcg >> 8) % maxi(1, n)


func _guess_pool(g, seat: int) -> Array:
	var id := String(g.s.seats[seat].get("deck_id", "custom"))
	if Cards.presets().has(id):
		return Cards.deck(id)
	var cols := {}
	for u in g.board(Game.team_of(seat)):
		if int(u.owner) == seat and String(u.cid) != "_down":
			var c := Cards.color(String(u.cid))
			if c != "":
				cols[c] = true
	var all: Array = Cards.box()
	if cols.size() < 2 or Cards.color_limit <= 0:
		return all
	var out: Array = all.filter(func(cid): return Cards.color(String(cid)) == "" or cols.has(Cards.color(String(cid))))
	return out if out.size() >= 20 else all


func _make_worlds(g) -> void:
	_worlds = []
	var foe := 1 - _team
	_lcg = 1 + (key_of(g, _team) & 0x3fffffff)
	var pools := {}
	for i in [foe * 2, foe * 2 + 1]:
		pools[i] = _guess_pool(g, i)
	for w in worlds:
		var one := {}
		for i in pools:
			var need: int = (g.s.seats[i].hand as Array).size() + (g.s.seats[i].deck as Array).size() + 8      # 手札に戻す札のぶんの余裕
			var out: Array = []
			while out.size() < need:
				var bag: Array = (pools[i] as Array).duplicate()
				if bag.is_empty():
					break
				while out.size() < need and not bag.is_empty():
					var at := _pick(bag.size())
					out.append(bag[at])
					bag[at] = bag[bag.size() - 1]
					bag.pop_back()
			one[i] = out
		_worlds.append(one)


func _score(v: float) -> float:
	return tanh(v / scale) if absf(v) < 900.0 else (1.0 if v > 0.0 else -1.0)


func _finish() -> void:
	_seen = {}
	_ends = []
	_todo = []
	_rg = null
	_phase = "done"


func _add(x: float) -> void:
	var n := int(_todo[0][0])
	_sum[n] = float(_sum[n]) + x
	_num[n] = int(_num[n]) + 1
	_todo.pop_front()
	_rg = null


## チームの手番を最後まで動かす（シミュ用）。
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
