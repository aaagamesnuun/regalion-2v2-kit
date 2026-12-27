extends RefCounted
## 一手の試行結果から、次の札の目配せ・数えを読む。追加の試行は行わない。

const Cards = preload("../cards.gd")
const F = preload("_fire.gd")
const Mitori = preload("mitori.gd")


func pool_word() -> String:
	return "_mitori"


static func _conditions(c: Dictionary) -> Array:
	var keys := Cards.trigs_of(c)
	return keys + (c.inline_conds as Dictionary).keys() if c.has("inline_conds") else keys


func unit_value(_g, u: Dictionary) -> float:
	if not bool(u.flags.get("stone", false)):
		return 0.0
	return -float(u.atk) * (0.5 if (u.kw as Array).has("guard") else 1.0)


static func _private_mana(g, seat: int) -> int:
	var st: Dictionary = g.s.seats[seat]
	return int(st.get("pmana", 0)) + int(st.get("gift", 0))


static func prepare(g, seats: Array, cap: int, hold: bool) -> Dictionary:
	var seat := int(seats[0])
	var team := F.team_of(seat)
	var turn: Dictionary = g.s.teams[team].get("turn", {})
	var plan := {"team": team, "last": int(turn.get("last", -1)),
		"size": g.board(team).size() + int(turn.get("countplus", 0)), "always": bool(turn.get("always", false)),
		"cap": cap, "next": [], "mate_cost": -1}
	for i in seats:
		var hand: Array = g.s.seats[i].hand
		var mana := int(g.mana_for(i))
		var seen := {}
		for hi in hand.size():
			var cid := String(hand[hi])
			if seen.has(cid):
				continue
			seen[cid] = true
			var c: Dictionary = Cards.get_card(cid)
			var cost := int(c.cost)
			if cost > mana or (cap >= 0 and cost > cap):
				continue
			var keys := _conditions(c)
			if keys.is_empty():
				continue
			var counts := []
			for key in keys:
				if Mitori.COUNTS.has(key):
					counts.append(Mitori.COUNTS[key])
			if not counts.is_empty() or keys.has("gaze"):
				plan.next.append({"seat": i, "hi": hi, "cost": cost, "unit": int(String(c.kind) == "m"),
					"gaze": keys.has("gaze"), "counts": counts})
	if (hold and seats.size() == 1 and int(plan.last) != (seat ^ 1) and not bool(plan.always)
			and plan.next.any(func(n): return bool(n.gaze))):
		var mate: Array = g.s.seats[seat ^ 1].hand
		for hi in mate.size():
			var cost := maxi(0, int(Cards.get_card(String(mate[hi])).cost) - _private_mana(g, seat ^ 1))
			if (int(plan.mate_cost) < 0 or cost < int(plan.mate_cost)) and not g.play_targets(seat ^ 1, hi).is_empty():
				plan.mate_cost = cost
	return plan


static func wait_for_mate(g, a: Dictionary, card: Dictionary, plan: Dictionary) -> bool:
	if int(plan.mate_cost) < 0 or bool(a.get("down", false)) or not _conditions(card).has("gaze"):
		return false
	var shared_cost := maxi(0, int(card.cost) - _private_mana(g, int(a.seat)))
	return shared_cost + int(plan.mate_cost) <= g.mana()


static func _count_stage(want: int, n: int) -> int:
	if n == want or (want == 5 and n >= 5):
		return 2
	return 1 if n == want - 1 else 0


static func order_value(g, after, a: Dictionary, card: Dictionary, plan: Dictionary) -> float:
	var team := int(plan.team)
	var seat := int(a.seat)
	var play := String(a.k) == "play"
	var turn: Dictionary = after.s.teams[team].get("turn", {})
	var board_size: int = after.board(team).size()
	var size := board_size + int(turn.get("countplus", 0))
	var last := int(turn.get("last", -1))
	var always := bool(turn.get("always", false))
	var value := 0.0
	if int(after.tmp.get("swaphands_value", -1)) == seat:
		value += 1.0
	if play and not bool(a.get("down", false)):
		for key in _conditions(card):
			if Mitori.COUNTS.has(key) and (bool(plan.always) or
					_count_stage(int(Mitori.COUNTS[key]), int(plan.size) + int(String(card.kind) == "m")) == 2):
				value += 0.4
				break
		# 相方に届く1マナの手渡しは、ほかに得のある手が尽きれば使う。
		if int(card.cost) == 1 and card.has("play_context"):
			var hand: Array = after.s.seats[seat ^ 1].hand
			var before: Array = g.s.seats[seat ^ 1].hand
			if hand.count(a.cid) > before.count(a.cid):
				value += 0.25
	if size == int(plan.size) and last == int(plan.last) and always == bool(plan.always):
		return value
	var setup := 0.0
	var loss := 0.0
	for n in plan.next:
		var next_seat := int(n.seat)
		if play and next_seat == seat and int(n.hi) == int(a.hi):
			continue
		if int(n.cost) > after.mana_for(next_seat) or (int(n.unit) == 1 and board_size >= int(after.cfg.board_max)):
			continue
		if play and int(plan.cap) >= 0 and int(n.cost) + int(card.cost) > int(plan.cap):
			continue
		if bool(n.gaze):
			var was := bool(plan.always) or int(plan.last) == (next_seat ^ 1)
			var now := always or last == (next_seat ^ 1)
			if now and not was:
				setup = maxf(setup, 1.7)
			elif was and not now:
				loss = maxf(loss, 1.1)
		for want in n.counts:
			var before_count := 2 if bool(plan.always) else _count_stage(int(want), int(plan.size) + int(n.unit))
			var after_count := 2 if always else _count_stage(int(want), size + int(n.unit))
			if before_count < after_count:
				setup = maxf(setup, 0.9 if after_count == 2 else 0.3)
			elif before_count == 2 and after_count < 2:
				loss = maxf(loss, 0.8)
	return value + setup - loss
