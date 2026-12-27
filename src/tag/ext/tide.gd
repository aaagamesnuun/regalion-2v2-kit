extends RefCounted
## 満潮の予約と、盤を作り替える効果。試合に残る状態はすべて g.s に置く。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const Ext = preload("../ext.gd")
const GROWER := "nu177"
const BITER := "nu181"
const BITES := 2


func pool_word() -> String:
	return "_tide"


func trig_defs() -> Dictionary:
	return {"rise": {"name": "浮上", "desc": "つぎの味方の手番の始めに、まだ場にいれば1回だけ起きる。", "passive": true}}


func words() -> Dictionary:
	return {"ops": ["tide_copy", "tide_eat", "tide_release", "tide_wave", "tide_again", "tide_trade", "tide_invert", "tide_call", "tide_ready", "tide_mouth"],
		"fx": ["rise", "rise_on_entry", "leave", "tide_bite"], "fx_rate": 0.55}


func play_block(g, seat: int, c: Dictionary) -> String:
	var team := F.team_of(seat)
	var own: Array = g.board(team)
	match String(c.base):
		"nu195":
			if own.size() + 1 >= int(g.cfg.board_max):
				return "full"
			if g.board(1 - team).is_empty():
				return "target"
		"nu171", "nu200":
			if own.size() >= int(g.cfg.board_max):
				return "full"
			if own.is_empty():
				return "nofx"
		"nu175":
			if own.size() >= int(g.cfg.board_max):
				return "full"
			if (g.s.teams[team].get("grave", []) as Array).is_empty():
				return "nofx"
		"nu120":
			for entry in g.s.teams[team].get("grave", []):
				if not bool(Cards.get_card(String(entry).get_slice(",", 3)).token):
					return ""
			return "nofx"
	return ""


func pick_list(g, pick: String, seat: int):
	if pick != "pick_enemy_take":
		return null
	return [] if g.board(F.team_of(seat)).size() >= int(g.cfg.board_max) else g._pick_list(seat, "pick_enemy_unit")


func targets(g, who: String, seat: int, self_uid: int, picked: int):
	if who != "pick_enemy_take":
		return null
	return g._targets("pick_enemy_unit", seat, self_uid, picked)


func summoned(g, u: Dictionary, c: Dictionary) -> void:
	if c.has("tide_bite"):
		u.flags["bite_fresh"] = true
		u["bite"] = BITES
	if not c.has("rise"):
		return
	u["tide"] = true
	if g.tmp.has("tide_settling") or g.tmp.has("mouth_entry"):
		return
	for ally in g.board(F.team_of(int(u.owner))):
		if int(ally.hp) > 0 and Cards.get_card(String(ally.cid)).has("rise_on_entry"):
			if not g.tmp.has("tide_entries"):
				g.tmp["tide_entries"] = []
			g.tmp.tide_entries.append(int(u.uid))
			break


## 「出たとき」の浮上は、写しの数字や山札の取り出しが確定してから行う。
## その浮上で出た駒は、定時の浮上だけを待つ。
func settle_entries(g) -> void:
	if not g.tmp.has("tide_entries") or g.tmp.has("tide_settling"):
		return
	g.tmp["tide_settling"] = true
	var queue: Array = g.tmp.tide_entries
	for uid in queue:
		var u: Dictionary = g.find_unit(int(uid))
		if bool(u.get("tide", false)) and int(u.hp) > 0:
			_rise(g, u, false)
	g.tmp.erase("tide_entries")
	g.tmp.erase("tide_settling")


func _rise(g, u: Dictionary, consume: bool) -> void:
	if consume:
		u.tide = false
	var seat := int(u.owner)
	var uid := int(u.uid)
	g._ev({"t": "rise", "uid": uid, "seat": seat, "cid": String(u.cid), "extra": not consume})
	g._run(Cards.get_card(String(u.cid)).rise, seat, uid, 0)


## 波より前に対象を控え、手番の始めに出た駒は次の手番まで待つ。
func start_board(g, team: int) -> void:
	var lineup: Array = g.board(team).duplicate()
	lineup.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	var tm: Dictionary = g.s.teams[team]
	var enemy: Dictionary = g.s.teams[1 - team]
	if enemy.has("mouth"):
		enemy["mouth_active"] = true
	for u in lineup:
		if u.has("bite"):
			u.flags.erase("bite_fresh")
			u.bite = BITES
	var waves: Array = tm.get("wave_damage", [])
	tm.erase("wave")
	tm.erase("wave_damage")
	for damage in waves:
		g._ev({"t": "wave_fall", "team": team})
		var seat := team * 2
		g._run([["destroy", "enemy_units"], ["dmg", "enemy_king", damage]], seat, 0, 0)
		g._reap()
	for u in lineup:
		if int(u.hp) <= 0 or int(g.unit_team(int(u.uid))) != team:
			continue
		var has_rise := bool(u.get("tide", false))
		if has_rise:
			_rise(g, u, true)
		var has_start := F.one(g, u, "start")
		if has_rise or has_start:
			g._reap()


func next_team(g, team: int, next: int) -> int:
	var enemy: Dictionary = g.s.teams[1 - team]
	if enemy.has("mouth_active"):
		enemy.erase("mouth")
		enemy.erase("mouth_seats")
		enemy.erase("mouth_active")
	var tm: Dictionary = g.s.teams[team]
	tm.erase("again_turn")
	if not bool(tm.get("again", false)):
		return next
	tm.erase("again")
	tm["again_turn"] = true
	g._ev({"t": "again", "team": team})
	return team


func unit_changed(_g, u: Dictionary, change: String) -> void:
	if change == "morph":
		u.erase("ate")
		u.flags.erase("ate_seats")
		u.erase("tide")
		u.erase("bite")
		u.flags.erase("bite_fresh")
		if Cards.get_card(String(u.cid)).has("rise"):
			u["tide"] = true
	if Cards.get_card(String(u.cid)).has("tide_bite"):
		u.flags["bite_fresh"] = true
		u.get_or_add("bite", BITES)


func unit_left(g, u: Dictionary) -> void:
	if not u.has("ate"):
		return
	var was: Dictionary = g._dead
	g._dead = u
	g._run(Cards.get_card(String(u.cid)).leave, int(u.owner), int(u.uid), 0)
	g._dead = was


## 予約順に1体ずつ。席は共通の番号で持ち、受け取る席の定時の浮上だけを待つ。
func redirect_unit(g, seat: int, cid: String) -> bool:
	var team := 1 - F.team_of(seat)
	var tm: Dictionary = g.s.teams[team]
	if not tm.has("mouth_active") or not tm.has("mouth") or g.board(team).size() >= int(g.cfg.board_max):
		return false
	var owner := int(g._perm[int(tm.mouth_seats.pop_front())])
	tm.mouth = int(tm.mouth) - 1
	if int(tm.mouth) == 0:
		tm.erase("mouth")
		tm.erase("mouth_seats")
	g._ev({"t": "mouth", "team": team, "seat": owner, "from": seat, "cid": cid, "mouth": int(tm.get("mouth", 0))})
	g.tmp["mouth_entry"] = true
	F.put(g, owner, cid)
	g.tmp.erase("mouth_entry")
	return true


func played(g, seat: int, _card: Dictionary, _uid: int) -> void:
	if not Cards.uses("tide_bite"):
		return
	var ready: Array = []
	for u in g.board(F.team_of(seat)):
		if int(u.owner) == (seat ^ 1) and _can_wake(g, u):
			ready.append(u)
	ready.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	for u in ready:
		F.one(g, u, "tide_bite")


static func _can_wake(g, u: Dictionary) -> bool:
	if int(u.get("bite", 0)) <= 0 or u.flags.has("bite_fresh"):
		return false
	if int(u.hp) <= 0 or int(u.atk) <= 0:
		return false
	return bool(u.sick) or int(u.attacks) >= Ext.max_attacks(g, u, 1) + int(u.extra)


func op(g, o: Array, seat: int, self_uid: int, picked: int) -> bool:
	var team := F.team_of(seat)
	match String(o[0]):
		"tide_copy":
			var source: Dictionary = g.find_unit(picked)
			if not source.is_empty() and int(source.hp) > 0 and int(source.owner) == (seat ^ 1):      # 出たとき戦って倒れた駒は写さない
				F.put(g, seat, Cards.base_of(String(source.cid)))
		"tide_eat":
			_eat(g, team, g.find_unit(self_uid))
		"tide_release":
			var ids: Array = g._dead.get("ate", [])
			var owners: Array = g._dead.flags.ate_seats
			for i in ids.size():
				var owner := int(g._perm[int(owners[i])])
				if F.put(g, owner, String(ids[i])) == 0:
					break
		"tide_ready":
			var u: Dictionary = g.find_unit(self_uid)
			u.bite = int(u.bite) - 1
			g._run([["ready", "self"]], seat, self_uid, 0)
		"tide_mouth":
			var tm: Dictionary = g.s.teams[team]
			if not tm.has("mouth"):
				tm["mouth"] = 0
				tm["mouth_seats"] = []
			tm.mouth = int(tm.mouth) + 1
			tm.mouth_seats.append(g._perm.find(seat))
			g._ev({"t": "mouth_up", "team": team, "seat": seat, "mouth": int(tm.mouth)})
		"tide_wave":
			var tm: Dictionary = g.s.teams[team]
			if not tm.has("wave_damage"):
				tm["wave_damage"] = []
			tm.wave_damage.append(int(o[2]))
			tm["wave"] = tm.wave_damage.size()
			g._ev({"t": "wave_up", "team": team, "seat": seat})
		"tide_again":
			var tm: Dictionary = g.s.teams[team]
			if not bool(tm.get("again_turn", false)):
				tm["again"] = true
		"tide_trade":
			_trade(g)
		"tide_invert":
			for uid in g._targets("all_units", seat, self_uid, picked):
				var u: Dictionary = g.find_unit(int(uid))
				var atk := int(u.atk)
				var hp := int(u.hp)
				u.atk = maxi(0, hp)
				u.hp = atk
				u.max_hp = maxi(atk, int(u.max_hp) + atk - hp)
				F.ev_stats(g, u, int(u.atk) - atk, atk - hp)
		_:
			return false
	return true


func _eat(g, team: int, stomach: Dictionary) -> void:
	if stomach.is_empty():
		return
	var food := F.alive(g, team)
	food.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	var ids: Array = []
	var owners: Array = []
	var da := 0
	var dh := 0
	for u in food:
		if int(u.uid) == int(stomach.uid):
			continue
		ids.append(Cards.base_of(String(u.cid)))
		owners.append(g._perm.find(int(u.owner)))
		da += int(u.atk)
		dh += int(u.hp)
		g.board(team).erase(u)
		g._ev({"t": "eat", "uid": int(u.uid), "by": int(stomach.uid), "team": team, "seat": int(u.owner)})
	if ids.is_empty():
		return
	stomach["ate"] = ids
	stomach.flags["ate_seats"] = owners
	stomach.atk = int(stomach.atk) + da
	stomach.hp = int(stomach.hp) + dh
	stomach.max_hp = int(stomach.max_hp) + dh
	F.ev_stats(g, stomach, da, dh)


func _trade(g) -> void:
	var units: Array = g.board(0) + g.board(1)
	units.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	g.board(0).clear()
	g.board(1).clear()
	for u in units:
		var from := int(u.owner)
		var seat := int(g._perm[g._perm.find(from) ^ 2])
		var team := F.team_of(seat)
		u.owner = seat
		u.sick = not (u.kw as Array).has("charge")
		u.attacks = 0
		u.extra = 0
		unit_changed(g, u, "take")
		g.board(team).append(u)
		g._ev({"t": "take", "uid": int(u.uid), "seat": seat, "from": from, "cid": String(u.cid), "team": team})


# ---------------------------------------------------------------- ボットの値踏み
func op_value(o: Array) -> float:
	match String(o[0]):
		"tide_copy", "tide_wave": return 8.0
		"tide_ready", "tide_mouth": return 3.0
		"tide_again", "tide_trade": return 9.0
		"tide_invert", "tide_call": return 2.5
		"tide_release": return 3.0
	return 0.0


func unit_value(g, u: Dictionary) -> float:
	var v := 0.0
	if Cards.base_of(String(u.cid)) == GROWER:
		v += _growth_value(g, u)
	if bool(u.get("tide", false)):
		v += clampf(0.45 * Cards._fx_value(Cards.get_card(String(u.cid)).rise), 0.8, 4.5)
	if u.has("bite"):
		v += minf(4.0, 1.25 * float(u.atk))
	for cid in u.get("ate", []):
		var card := Cards.get_card(String(cid))
		v += 0.20 * (float(card.atk) + float(card.hp))
	return v


static func _growth_value(g, u: Dictionary) -> float:
	var atk := float(u.atk)
	var hp := float(u.hp)
	var survival := 0.55
	if g != null:
		var team := F.team_of(int(u.owner))
		var exposed := _open_damage(g.board(1 - team), g.board(team))
		var guard := _guard_health(g.board(team))
		survival = clampf(0.88 - 0.11 * float(exposed) + 0.04 * float(guard) + 0.03 * (hp - 1.0), 0.25, 0.96)
		if bool(g.s.teams[team].get("again", false)):
			survival = 1.0
	# 1→2→4→8 の増分。先の手番ほど割り引き、遅い手番はさらに短く見る。
	var horizon := clampf(1.15 - 0.035 * float(g.s.turn_no), 0.50, 1.0) if g != null else 0.8
	var body := minf(10.0, 1.1 * atk + 0.9 * hp)
	var expected := 0.0
	var weight := survival * horizon
	for step in 3:
		expected += minf(12.0, body * float(1 << step)) * weight
		weight *= survival * horizon * 0.70
	# 倒せる機会の値打ちも残す。攻撃で相打ちになると、この分も失う。
	return 1.6 + expected


static func _guard_health(board: Array) -> int:
	var hp := 0
	for u in board:
		if (u.kw as Array).has("guard"):
			hp += int(u.hp)
	return hp


## 次の手番に既存の駒が王へ通せる打点の目安。守護を抜く最小の一撃から使うと仮定する。
static func _open_damage(attackers: Array, defenders: Array) -> int:
	var guard := _guard_health(defenders)
	var hits: Array[int] = []
	var piercing := 0
	for u in attackers:
		if int(u.atk) <= 0 or int(u.get("sleep", 0)) > 0:
			continue
		var atk := int(u.atk)
		var kw: Array = u.kw
		for _hit in (2 if kw.has("twin") else 1):
			if kw.has("pierce"):
				piercing += atk
			else:
				hits.append(atk)
	hits.sort()
	var damage := maxi(0, piercing - guard)
	guard = maxi(0, guard - piercing)
	for atk in hits:
		if guard > 0:
			guard -= atk
		else:
			damage += atk
	return damage


func team_value(g, team: int) -> float:
	var tm: Dictionary = g.s.teams[team]
	var v := 0.0
	if int(tm.get("wave", 0)) > 0:
		v += _wave_value(g, team)
	if bool(tm.get("again", false)):
		v += _again_value(g, team)
	if tm.has("mouth"):
		var space := maxi(0, int(g.cfg.board_max) - (tm.board as Array).size())
		v += 3.8 * float(mini(space, int(tm.mouth)))
	var waiting := 0
	var guard := false
	for u in tm.board:
		waiting += int(bool(u.get("tide", false)))
		guard = guard or (u.kw as Array).has("guard")
	if guard and not g.board(1 - team).is_empty():
		v += 0.7 * float(waiting)
	return v


static func _wave_value(g, team: int) -> float:
	var tm: Dictionary = g.s.teams[team]
	var enemy: Dictionary = g.s.teams[1 - team]
	var damage := 0
	for hit in tm.get("wave_damage", []):
		damage += int(hit)
	var face := float(damage) * (1.55 if int(enemy.life) <= damage + 4 else 1.05)
	if int(enemy.life) <= damage:
		face += 14.0
	var value := face + minf(26.0, _board_size_value(enemy.board)) * 0.72
	if tm.has("again") or tm.has("ward"):
		return value
	var incoming := _open_damage(enemy.board, tm.board)
	var spare := int(tm.life) - incoming - _next_fatigue(g, team)
	if spare <= 0:
		return 0.0
	return value * clampf(float(spare) / 6.0, 0.25, 1.0)


static func _again_value(g, team: int) -> float:
	var tm: Dictionary = g.s.teams[team]
	var enemy: Dictionary = g.s.teams[1 - team]
	var mana := mini(int(g.cfg.mana_max), int(tm.mana_max) + 1)
	var personal := int(g.cfg.personal_mana)
	var shared_spend := 0
	var value := 0.0
	for seat in [team * 2, team * 2 + 1]:
		var st: Dictionary = g.s.seats[seat]
		var draws := _draws_next(g, seat) and not (st.deck as Array).is_empty()
		value += 1.8 if draws else 0.0
		var spend := 3 if draws else 0
		for cid in st.hand:
			var c := Cards.get_card(String(cid))
			if Cards.base_of(String(cid)) != BITER and int(c.cost) <= mana + personal:
				spend += int(c.cost)
		value += 0.75 * float(mini(personal, spend))
		shared_spend += maxi(0, spend - personal)
	value += 0.75 * float(mini(mana, shared_spend))
	var damage := _open_damage(tm.board, enemy.board)
	value += minf(16.0, 0.95 * float(damage))
	if damage >= int(enemy.life) and not enemy.has("ward"):
		value += 15.0
	for u in tm.board:
		if int(u.get("sleep", 0)) <= 0:
			value += 0.45 * float(mini(5, int(u.atk)))
		var c := Cards.get_card(String(u.cid))
		if bool(u.get("tide", false)):
			value += clampf(0.65 * Cards._fx_value(c.rise), 1.0, 4.0)
		if Cards.base_of(String(u.cid)) == GROWER:
			value += 0.9 * float(mini(8, int(u.atk) + int(u.hp)))
	# 敵に手番を渡す前に除去や守護を引く余裕ができる。
	value += minf(5.0, 0.4 * float(_open_damage(enemy.board, tm.board)))
	return value


## 成長が始まる前でも、指定して倒せる機会を優先する。
static func target_value(g, after, team: int, target: int) -> float:
	var u: Dictionary = g.find_unit(target)
	if u.is_empty() or F.team_of(int(u.owner)) == team or Cards.base_of(String(u.cid)) != GROWER:
		return 0.0
	return 4.0 if after.unit_team(target) != 1 - team else 0.0


## 攻撃して残れば、相方の札を使う余地がある。まだ攻撃できる間はその札を先に使う得を小さく見る。
static func attack_value(g, after, uid: int) -> float:
	var u: Dictionary = after.find_unit(uid)
	if u.is_empty() or not _can_wake(after, u):
		return 0.0
	var mate := int(u.owner) ^ 1
	var hand: Array = g.s.seats[mate].hand
	for hi in hand.size():
		if not g.play_targets(mate, hi).is_empty():
			return minf(4.0, 0.9 * float(u.atk))
	return 0.0


## 予約時の疲労と、胃袋へ盤をまとめる得失を差分に反映する。
static func play_value(g, after, seat: int, c: Dictionary) -> float:
	var team := F.team_of(seat)
	var value := 0.0
	for u in g.board(team):
		if int(u.get("bite", 0)) > 0 and int(u.owner) == (seat ^ 1) and not g.attack_targets(int(u.owner), int(u.uid)).is_empty():
			value -= minf(3.0, 0.85 * float(u.atk))
	var mouth_before := int(g.s.teams[1 - team].get("mouth", 0))
	var mouth_after := int(after.s.teams[1 - team].get("mouth", 0))
	if mouth_before > mouth_after and mouth_after == 0:
		var best := 0.0
		for owner in [seat, seat ^ 1]:
			var hand: Array = after.s.seats[owner].hand
			for hi in hand.size():
				var other := Cards.get_card(String(hand[hi]))
				if String(other.kind) == "m" and not after.play_targets(owner, hi).is_empty():
					best = maxf(best, float(other.atk + other.hp) * 0.45)
		value += minf(5.0, best)
	var first_op: Array = c.on[0] if not (c.on as Array).is_empty() else []
	if first_op.is_empty():
		return value
	match String(first_op[0]):
		"tide_wave":
			var tm: Dictionary = after.s.teams[team]
			var incoming := 0 if tm.has("again") else _open_damage(after.board(1 - team), tm.board)
			if not tm.has("ward") and incoming + _next_fatigue(after, team) >= int(tm.life):
				return -100.0
		"tide_again":
			if bool(g.s.teams[team].get("again", false)) or bool(g.s.teams[team].get("again_turn", false)):
				return -100.0
			var tm: Dictionary = after.s.teams[team]
			var fatigue := 0 if tm.has("ward") else _next_fatigue(after, team)
			if fatigue >= int(tm.life):
				return -100.0
			return value - 1.8 * float(fatigue)
		"tide_eat":
			var enemy: Array = g.board(1 - team)
			var incoming := _open_damage(enemy, after.board(team))
			var before := _open_damage(enemy, g.board(team))
			if incoming >= int(after.s.teams[team].life) and incoming > before and not after.s.teams[team].has("ward"):
				return -100.0
			value -= 0.75 * float(maxi(0, incoming - before))
			for ally in g.board(team):
				var atk := int(ally.atk)
				var hp := int(ally.hp)
				if atk <= 2 and hp <= 3:
					value += 1.1
				if enemy.any(func(u): return int(u.atk) >= hp and int(u.get("sleep", 0)) == 0):
					value += minf(2.5, 0.75 * float(atk + hp))
				if not g.attack_targets(int(ally.owner), int(ally.uid)).is_empty():
					value -= 0.85 * float(atk)
				if (ally.kw as Array).has("guard"):
					value -= 1.2
			return value
		"bounce":
			if String(first_op[1]) == "other_units":
				var own := _board_size_value(g.board(team))
				var foe := _board_size_value(g.board(1 - team))
				return value - maxf(0.0, own - foe) * 0.35
	return value


static func _next_fatigue(g, team: int) -> int:
	var fatigue := 0
	for seat in [team * 2, team * 2 + 1]:
		var st: Dictionary = g.s.seats[seat]
		if _draws_next(g, seat) and (st.deck as Array).is_empty():
			fatigue += int(st.fatigue) + 1
	return fatigue


static func _draws_next(g, seat: int) -> bool:
	if String(g.cfg.get("draw_mode", "both")) != "alt":
		return true
	var team := F.team_of(seat)
	var turns := int(g.s.teams[team].turns)
	var first := int(g._perm.find(seat)) < int(g._perm.find(seat ^ 1))
	var k := turns - int(team == int(g.s.first))
	return first == (k % 2 == 0)


static func _board_size_value(board: Array) -> float:
	var v := 0.0
	for u in board:
		v += float(u.atk) * 1.1 + float(u.hp) * 0.9 + 0.5
	return v
