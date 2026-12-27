extends RefCounted
## ボット：1手先を試して、いちばん良くなる手を選ぶ（手番の中で繰り返す）。
## 敵チームは二人ぶんの手をまとめて見る。相方のボットは自分の席の手だけ・使ってよいマナの上限つき。

const Game = preload("game.gd")
const Cards = preload("cards.gd")
const Ext = preload("ext.gd")
const MitoriBot = preload("ext/mitori_bot.gd")
const Blood = preload("ext/blood.gd")
const Tide = preload("ext/tide.gd")
const Charm = preload("charm.gd")

const HAND_V := 0.9
# 伏せた罠の値打ち（W6）。自分の罠は札ごと：TRAP_BASE + TRAP_PER_COST × コスト。敵の罠は中身を読まない（隠れた情報）：1枚 TRAP_FOE。
# どちらも、伏せてあること自体のぶん TRAP_ANY を足す（自分は場の罠が1枚だけのとき、敵は1枚以上のとき）。
const TRAP_BASE := 0.8
const TRAP_PER_COST := 1.4
const TRAP_FOE := 3.6
const TRAP_ANY := 1.0
const STEAL_V := 2.5      # 横取り権の残り1回の値打ち（安い駒で使い切らないように）
const STEAL_WAIT_COST := 7   # 最後の1回はこのコスト以上まで待つ（残りが多いうちは1つ下から）


## 駒の値打ち。キーワードのぶんは拡張（ext/*.gd の unit_value と kw_defs の value）が足す。
static func unit_value(u: Dictionary, g = null) -> float:
	var x := Ext.kw_unit_value(u)
	for m in Ext._unit_value:     # Ext.unit_value と同じ（何千回も呼ぶので、ここで直に回す）
		x += m.unit_value(g, u)
	return float(u.atk) * 1.1 + float(u.hp) * 0.9 + 0.5 + x


static func _life_v(n: int) -> float:
	# 少ないほど1点が重い
	var x := float(maxi(0, n))
	return x + maxf(0.0, 12.0 - x) * -0.6


static func evaluate(g, team: int) -> float:
	var s: Dictionary = g.s
	if bool(s.over):
		if int(s.winner) == team:
			return 1000.0
		if int(s.winner) == 1 - team:
			return -1000.0
		return 0.0
	var v := _life_v(int(s.teams[team].life)) - _life_v(int(s.teams[1 - team].life)) * 1.05
	for u in s.teams[team].board:
		v += unit_value(u, g)
	for u in s.teams[1 - team].board:
		v -= unit_value(u, g) * 1.05
	for seat in 4:
		var n: int = (s.seats[seat].hand as Array).size()
		v += (HAND_V if Game.team_of(seat) == team else -HAND_V) * n
	if s.has("traps"):
		var mine: Array = s.traps[team]
		for tr in mine:
			v += TRAP_BASE + TRAP_PER_COST * float(Cards.get_card(String(tr.cid)).cost)
		if mine.size() == 1:
			v += TRAP_ANY
		var theirs: int = (s.traps[1 - team] as Array).size()
		if theirs > 0:
			v -= TRAP_FOE * float(theirs) + TRAP_ANY
	if not Ext._team_value.is_empty():
		for m in Ext._team_value:      # Ext.team_value と同じ（何千回も呼ぶので、ここで直に回す）
			v += m.team_value(g, team) - m.team_value(g, 1 - team) * 1.05
	if g.cfg.has("charm"):
		v += Charm.team_value(g, team) - Charm.team_value(g, 1 - team)
	if s.teams[team].has("steals"):
		v += STEAL_V * float(int(s.teams[team].steals) - int(s.teams[1 - team].steals))
	return v


## その席ができる手の一覧。mana_cap >= 0 なら、それより高い札は出さない。
static func actions(g, seat: int, mana_cap: int = -1) -> Array:
	var out: Array = []
	var hand: Array = g.s.seats[seat].hand
	var seen := {}
	for hi in hand.size():
		var cid := String(hand[hi])
		if seen.has(cid):
			continue
		seen[cid] = true
		var card: Dictionary = Cards.get_card(cid)
		if mana_cap < 0 or g.cost_of(seat, card) <= mana_cap:
			for t in g.play_targets(seat, hi):
				out.append({"k": "play", "seat": seat, "hi": hi, "target": int(t), "cid": cid})
		# 伏せ：もとのコストが払えなくても、伏せる分（2）があれば候補に入れる
		if bool(card.down_ok) and (mana_cap < 0 or int(Cards.DOWN.cost) <= mana_cap) \
				and not g.play_targets(seat, hi, {"down": true}).is_empty():
			out.append({"k": "play", "seat": seat, "hi": hi, "target": 0, "cid": cid, "down": true})
	for u in g.board(Game.team_of(seat)):
		if int(u.owner) != seat and not bool(g.cfg.shared_units):
			continue
		for t in g.attack_targets(seat, int(u.uid)):
			out.append({"k": "atk", "seat": seat, "uid": int(u.uid), "target": int(t)})
		if String(u.cid) == "_down" and g.can_flip(seat, int(u.uid)) \
				and (mana_cap < 0 or int(Cards.get_card(String(u.flags.real)).cost) <= mana_cap):
			out.append({"k": "flip", "seat": seat, "uid": int(u.uid)})
	if g.cfg.has("charm") and mana_cap < 0:      # 人の相方がまだ動いている間（予算つき）は、先に使わない：1手番にチームで1回だから、人が決める
		var thrown := {}
		for o in Charm.options(g, seat):
			var cid := String(hand[int(o[3])]) if int(o[3]) >= 0 else ""
			var key := "%s %d" % [cid, int(o[2])]
			if cid != "" and thrown.has(key):
				continue      # 同じ札を捨てる手は1つでよい
			thrown[key] = true
			out.append({"k": "charm", "seat": seat, "n": int(o[0]), "uid": int(o[1]), "target": int(o[2]), "hi": int(o[3]), "cid": cid})
	return out


## 手を1つ通す（割りこみの答え react・pass も）。保留は開いたまま返る（答えは別の手として流す＝オンラインと同じ）。
static func apply(g, a: Dictionary) -> bool:
	match String(a.k):
		"play":
			if bool(a.get("down", false)):
				return g.play(int(a.seat), int(a.hi), int(a.target), {"down": true})
			return g.play(int(a.seat), int(a.hi), int(a.target))
		"atk":
			return g.attack(int(a.seat), int(a.uid), int(a.target))
		"flip":
			return g.flip(int(a.seat), int(a.uid))
		"charm":
			return g.charm(int(a.seat), int(a.n), int(a.uid), int(a.target), int(a.hi))
		"react":
			return g.react(int(a.seat), String(a.what), int(a.get("n", 0)), int(a.get("target", 0)))
		"pass":
			return g.pass_react(int(a.seat))
	return false


## 保留が開いていれば、聞かれた席のボットに順に答えさせて閉じる（席の番号の小さい順。1つ使われたら終わり）。
## smart=false なら全員見送る（答えを考える中の写しで使う）。
static func settle(g, smart: bool = true) -> void:
	var guard := 0
	while g.s.has("pend") and guard < 8:
		guard += 1
		var a := next_answer(g, smart)
		if a.is_empty() or not apply(g, a):
			break


## 保留の中で、次に流す答え（react か pass。保留が無ければ {}）。
static func next_answer(g, smart: bool = true) -> Dictionary:
	if not g.s.has("pend"):
		return {}
	var seats: Array = g.s.pend.said.keys()
	seats.sort()
	for seat in seats:
		if bool(g.s.pend.said[seat]):
			continue
		var r := answer(g, int(seat)) if smart else {}
		if r.is_empty():
			return {"k": "pass", "seat": int(seat)}
		r["k"] = "react"
		r["seat"] = int(seat)
		return r
	return {}


## 聞かれた席の答え：写しで「使う」と「見送る」を両方進めて、良い方。{} なら見送る。
static func answer(g, seat: int) -> Dictionary:
	var opts: Array = g.asks_for(seat)
	if opts.is_empty():
		return {}
	var team := Game.team_of(seat)
	var p: Dictionary = g.s.pend
	var c0 = _try(g)
	for i in (c0.s.pend.said as Dictionary).keys():
		if not c0.s.has("pend"):
			break      # 先に見送らせた席で問いが閉じた（相方が先に答えていた。時間切れの板から呼ばれたとき。12-17 オンラインの試験で見つかった）
		if Game.team_of(int(i)) == team and not bool(c0.s.pend.said[i]):
			c0.pass_react(int(i))
	settle(c0, false)
	var base := evaluate(c0, team)
	var top := {}
	var top_v := 0.3
	for o in opts:
		if String(o.what) == "steal":
			var card: Dictionary = Cards.get_card(String(p.ctx.cid))
			# 我慢：残りが多いうちはコスト6〜から、最後の1回はコスト7〜まで待つ
			var need := STEAL_WAIT_COST if int(g.s.teams[team].steals) <= 1 else STEAL_WAIT_COST - 1
			if int(card.cost) < need:
				continue
			var c = _try(g)
			if not c.react(seat, "steal"):
				continue
			settle(c, false)
			var v := evaluate(c, team) - base
			if v > top_v:
				top_v = v
				top = {"what": "steal"}
		else:
			for t in g.trap_targets(seat, int(o.n)):
				var c2 = _try(g)
				if not c2.react(seat, "trap", int(o.n), int(t)):
					continue
				settle(c2, false)
				var v2 := evaluate(c2, team) - base
				if v2 > top_v:
					top_v = v2
					top = {"what": "trap", "n": int(o.n), "target": int(t)}
	return top


## 先を試す写し。運のからむ効果（さいころ・でたらめ）がある箱では、写しの乱数をずらす（出る目を先に知って選ばないように）。
static func _try(g):
	var c = g.clone()
	if Cards.has_luck():
		c.s.rng = (int(c.s.rng) * 69069 + 40503) & 0x7fffffff
	return c


## いちばん良くなる手（無ければ {}）。seats＝動かしてよい席。
## coin_from＝札から出る「マナを足すだけの札」（宝）を続けて試している間だけ、直前に使った席（使う順は席の順に決める＝同じ組み合わせを何度も試さない）。
static func best(g, seats: Array, mana_cap: int = -1, hold_link: bool = false, coin_from: int = -1, allow_blood_mana: bool = true) -> Dictionary:
	if bool(g.s.over):
		return {}
	var team := Game.team_of(int(seats[0]))
	var base := evaluate(g, team)
	var top := {}
	var top_v := 0.05
	var eyes := Cards.flag("bot_eyes")
	var mitori := Cards.uses("_mitori")
	var blood_rules := Cards.flag("blood_rules")
	var tide_rules := Cards.pool_id() == "night_u"
	var plan := MitoriBot.prepare(g, seats, mana_cap, hold_link) if mitori else {}
	var track_vanish := mitori and Cards.uses("vanish")
	var reach := -1      # 手札のマナを足す札を全部使えば、いま払えない札に届くか（-1＝まだ見ていない）
	for seat in seats:
		var own := int(g.s.seats[int(seat)].get("gift", 0)) + int(g.s.seats[int(seat)].get("pmana", 0))
		for a in actions(g, int(seat), mana_cap):
			if hold_link and String(a.k) == "play" and Cards.has_link(Cards.get_card(String(a.cid))) and not g.linked(int(seat)):
				continue     # 連携の札は、相方が先に出すまで待つ
			if coin_from >= 0 and String(a.k) == "play" and seats.find(int(seat)) < seats.find(coin_from) and _coin(Cards.get_card(String(a.cid))):
				continue
			var card: Dictionary = Cards.get_card(String(a.cid)) if String(a.k) == "play" else {}
			var blood_mana := blood_rules and int(card.get("blood", 0)) > 0 and Cards.mana_only(card)
			if blood_mana and not allow_blood_mana:
				continue
			if mitori and not card.is_empty() and MitoriBot.wait_for_mate(g, a, card, plan):
				continue
			var c = _try(g)
			if track_vanish:
				c.tmp["vanished"] = []
			if not apply(c, a):
				continue
			if c.s.has("pend"):
				# 敵の答えは読まない（読むと、奪われうる駒を一切出さなくなる）。見送られたとして続きを見る
				settle(c, false)
			if blood_rules and not bool(c.s.over) and not card.is_empty() and card.on.has(["destroy", "all_units"]) \
					and (c.board(team) as Array).size() < (g.board(team) as Array).size() \
					and (c.board(1 - team) as Array).size() == (g.board(1 - team) as Array).size():
				continue
			var v := evaluate(c, team) - base
			if mitori and not bool(c.s.over):
				v += _mitori_value(g, c, a, card, plan)
			if tide_rules and not bool(c.s.over) and int(a.get("target", 0)) > 0:
				v += Tide.target_value(g, c, team, int(a.target))
			if tide_rules and String(a.k) == "atk" and not bool(c.s.over):
				v += Tide.attack_value(g, c, int(a.uid))
			if String(a.k) == "charm" and eyes and not bool(c.s.over):
				v += _follow(g, c, team)      # もう一度攻撃できるようになった駒の一撃まで見る
			if String(a.k) == "play":
				if eyes:
					v += _follow(g, c, team)
				if tide_rules and not bool(c.s.over):
					v += Tide.play_value(g, c, int(a.seat), card)
				if blood_rules and v < 900.0:
					v += Blood.play_value(g, c, int(a.seat), card)
				# 条件つきの札（連携・先陣・締め…）は、条件が合っているときに出したい
				if not Cards.trigs_of(card).is_empty() and g._active(int(seat), card).is_empty():
					v -= 1.2
				# 個人マナ・贈りマナは手番の終わりに消えるので、先に使い切る手を少し好む
				if own > 0:
					v += 0.1 * float(mini(own, 2 if bool(a.get("down", false)) else g.cost_of(int(seat), card)))
				if blood_mana and not bool(c.s.over):
					var use := _blood_mana_value(c, seats, mana_cap, hold_link)
					if use <= 0.0:
						continue
					v += use
				elif _coin(card) and v > 0.4:
					pass      # 宝：使うたびに得をする駒がいれば、マナが要らなくても使う
				elif Cards.mana_only(card):
					# マナを足すだけの札：足したおかげで出せるようになる札が、次のいちばん良い手のときだけ使う（続けて何枚か足して届くときも）
					if reach < 0:
						reach = 1 if _reach(g, seats, mana_cap) else 0
					if reach == 0:
						continue
					var nxt := best(c, seats, mana_cap, hold_link, int(seat) if _coin(card) else -1)
					if nxt.is_empty() or String(nxt.k) != "play":
						continue
					var ncard: Dictionary = Cards.get_card(String(nxt.cid))
					var cost: int = int(Cards.DOWN.cost) if bool(nxt.get("down", false)) else c.cost_of(int(nxt.seat), ncard)
					if cost <= g.mana_for(int(nxt.seat)) and not Cards.mana_only(ncard):
						continue
					v += float(nxt.gain)
			if v > top_v:
				top_v = v
				top = a
	if not top.is_empty() and not Ext._before_best.is_empty():
		# 拡張がボットの1手先読みの穴を埋める口（例：挟撃は相方の一撃を先に）。{} なら今の手のまま
		for m in Ext._before_best:
			var r: Dictionary = m.before_best(g, seats, top, evaluate)
			if not r.is_empty():
				top = r
				break
	if not top.is_empty():
		top["gain"] = top_v
	return top


static func _mitori_value(g, c, a: Dictionary, card: Dictionary, plan: Dictionary) -> float:
	var v := MitoriBot.order_value(g, c, a, card, plan)
	for u in c.tmp.get("vanished", []):
		v += unit_value(u, c) * (0.105 if Game.team_of(int(u.owner)) != int(plan.team) else -0.1)
	return v


## 札を出したおかげで「いま攻撃できるようになった駒」の一撃の得（突撃の駒・突撃を与える・起こす）。相方の駒のぶんも数える。
## 前から攻撃できた駒は数えない（その一撃は、札を出さなくてもできる）。箱の印 FLAGS.bot_eyes がある箱だけで使う。
static func _follow(g, c, team: int) -> float:
	var sum := 0.0
	var uids: Array = []
	for u in c.board(team):
		var old: Dictionary = g.find_unit(int(u.uid))
		if bool(u.sick) or (not old.is_empty() and not bool(old.sick) and int(old.attacks) == int(u.attacks) and int(old.extra) == int(u.extra)):
			continue
		uids.append(int(u.uid))
	for uid in uids:
		for _n in 3:
			var u: Dictionary = c.find_unit(uid)
			if u.is_empty():
				break
			var from := evaluate(c, team)
			var best_v := from + 0.05
			var best_c = null
			for t in c.attack_targets(int(u.owner), uid):
				var d = _try(c)
				if not d.attack(int(u.owner), uid, int(t)):
					continue
				if d.s.has("pend"):
					settle(d, false)
				var v := evaluate(d, team)
				if v > best_v:
					best_v = v
					best_c = d
			if best_c == null:
				break
			sum += best_v - from
			c = best_c
			if bool(c.s.over):
				return sum
	return sum


## 血で増やした共有マナを使い切れる手順を、動かせる席だけで探す。
static func _blood_mana_value(g, seats: Array, mana_cap: int, hold_link: bool) -> float:
	var team := Game.team_of(int(seats[0]))
	var before := evaluate(g, team)
	for _step in 20:
		if g.mana() == 0 or bool(g.s.over):
			return evaluate(g, team) - before
		var next := best(g, seats, mana_cap, hold_link, -1, false)
		if next.is_empty() or not apply(g, next):
			break
	return 0.0


## 手札の「マナを足すだけの札」を全部使えば、いま払えない札が1枚でも払えるようになるか（届かないなら、続きを読まない）。
static func _reach(g, seats: Array, mana_cap: int) -> bool:
	var add := 0
	var lack := 99
	for seat in seats:
		var mana: int = g.mana_for(int(seat))
		for cid in g.s.seats[int(seat)].hand:
			var card: Dictionary = Cards.get_card(String(cid))
			if Cards.mana_only(card):
				add += int(card.on[0][2])
				continue
			var now: int = g.cost_of(int(seat), card)
			var costs: Array = [now] if mana_cap < 0 or now <= mana_cap else []
			if bool(card.down_ok):
				costs.append(int(Cards.DOWN.cost))
			for x in costs:
				if int(x) > mana:
					lack = mini(lack, int(x) - mana)
	return lack <= add


## 宝のような、札から出る「マナを足すだけ」の札か。
static func _coin(card: Dictionary) -> bool:
	return bool(card.token) and Cards.mana_only(card)


## チームの手番を最後まで動かす（シミュ用）。戻り値は動いた手の数。
static func run_turn(g, team: int) -> int:
	var n := 0
	var seats := [team * 2, team * 2 + 1]
	while n < 60:
		var a := best(g, seats)
		if a.is_empty():
			break
		apply(g, a)
		settle(g)
		n += 1
	if not bool(g.s.over):
		g.end_turn()
	return n
