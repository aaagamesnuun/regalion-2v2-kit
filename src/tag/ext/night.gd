extends RefCounted
## 五夜の箱（night_a〜night_e）が共通で使う効果と対象の言葉。設計書 design/sets/README.md §5、原稿の文との対応は tools/sets_build.py。
## 条件や手番の覚えは持たない（王冠は crown.gd、捧げる・墓は feast.gd、にぎわい・飴玉・宝・〜たびは fair.gd、騎乗は ride.gd）。
## 効果 op
##   ["if", 条件, [効果…]]            いま条件が合っていれば（戴冠・弔い・連携・にぎわいN）
##   ["repeat", ""]                    この札の「on」をもう一度（選んだ対象も同じ）
##   ["dmgx"|"buffx"|"healx"|"drawx"|"summonx", 対象, 数える言葉, 掛ける数…]  数だけ・数×n
##   ["dmgover", 対象, n]              余りは敵の王に／["pings","rand_enemy",n] でたらめな敵に1点を n 回／["dice", 対象, n] さいころ n 個
##   ["double", 対象, 1|0]             攻撃力と体力を2倍（0＝攻撃力だけ）／["strip", 対象] キーワードをすべて消す
##   ["fill","both",n] n 枚になるまで引く／["fetch","me","high"] いちばんコストの高い駒を引く
##   ["clone", 対象(, n)] 写しを出す／["morph", 対象, 札] 変える／["recruit","me"|"both",コストの上限,n] 山札から出す
##   ["fight", 対象] この駒と戦う／["champ", 対象] 攻撃力がいちばん高い味方の駒が戦う／["steal", 対象] 奪う
##   ["swaplife",""]／["halve","enemy_king"]／["ward","me"] 次の味方の手番まで王はダメージを受けない／["phoenix","me",n] つぎに倒れるとき体力 n で立ち上がる
## 状態：g.s.teams[t].ward・phoenix（使うときだけ出来るキー）。乱数は g._rand、並びは出た順。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const Ext = preload("../ext.gd")

const PICKS := ["pick_any", "pick_enemy_atk4", "pick_enemy_weak3", "pick_enemy_fly", "pick_enemy_guard", "pick_enemy_cost3"]
const GROUPS := ["all_allies", "all_units", "rand_enemy_unit", "rand_enemy_unit2", "rand_enemy",
	"rand_ally_other", "rand_unit", "top_enemy", "enemy_ground", "enemy_hurt_all", "enemy_weak2_all", "enemy_weak3_all",
	"enemy_big_all", "ally_small", "ally_guards", "ally_flyers"]
const OPS := ["if", "repeat", "dmgx", "buffx", "healx", "drawx", "summonx", "dmgover", "pings", "dice", "double", "strip", "fill", "fetch",
	"clone", "morph", "recruit", "fight", "champ", "steal", "swaplife", "halve", "ward", "phoenix"]


func words() -> Dictionary:
	return {"ops": OPS, "targets": PICKS + GROUPS}


## この箱では、突撃を与えられた駒は、出たばかりでもその手番から攻撃できる（箱の印 FLAGS.charge_wakes。眠っている駒は起きない）。
func gain(_g, u: Dictionary, k: String) -> bool:
	if k == "charge" and bool(u.sick) and not u.has("nap") and int(u.get("sleep", 0)) <= 0 and Cards.flag("charge_wakes"):
		u.sick = false
	return false


# ---------------------------------------------------------------- 数える
static func count(g, what: String, seat: int, self_uid: int, picked: int) -> int:
	var t := F.team_of(seat)
	match what:
		"played":
			return int(g.s.teams[t].get("turn", {}).get("played", 0))
		"gazes":
			return int(g.s.teams[t].get("turn", {}).get("gazes", 0)) if t == int(g.s.turn_team) else 0
		"allies":
			return F.alive(g, t).size()
		"fallen":
			return int(g.s.teams[int(g.s.turn_team)].get("turn", {}).get("fell", 0))
		"top_atk":
			var top := F.top(F.alive(g, t))
			return 0 if top.is_empty() else int(top.atk)
		"picked_atk":
			if picked == 0:      # 選べる駒がいなかった（前の手で捧げた駒の控え gone_atk を読まない）
				return 0
			var u: Dictionary = g.find_unit(picked)
			return int(u.atk) if not u.is_empty() else int(g.tmp.get("gone_atk", 0))
		"grave":
			return int(g.s.teams[t].get("fallen_n", 0))
		"traps":
			return (g._traps(t) as Array).size()
		"loot":
			return int(g.s.teams[t].get("loot", 0))
		"omen":
			return int(g.tmp.get("omen", 0))
	return 0


## 途中の条件（文の「戴冠なら、」など）。いまの状態で見る。
static func now(g, name: String, seat: int) -> bool:
	if name.begins_with("busy"):
		return count(g, "played", seat, 0, 0) >= int(name.substr(4))
	if name == "link":
		return g.linked(seat)
	var Ext = load("res://src/tag/ext.gd")
	return Ext.cond(g, name, seat, {}, {}) == 1


# ---------------------------------------------------------------- 選ぶ・対象
static func _cost(u: Dictionary) -> int:
	return int(Cards.get_card(String((u.flags as Dictionary).get("real", u.cid))).get("cost", 0))


func pick_list(g, pick: String, seat: int):
	if not PICKS.has(pick):
		return null
	var t := F.team_of(seat)
	if pick == "pick_any":
		var all: Array = F.uids((g.board(0) as Array) + (g.board(1) as Array))
		all.sort()
		return all
	var out: Array = []
	for u in g.board(1 - t):
		var ok := false
		match pick:
			"pick_enemy_atk4":
				ok = int(u.atk) >= 4
			"pick_enemy_weak3":
				ok = int(u.atk) <= 3
			"pick_enemy_fly":
				ok = (u.kw as Array).has("fly")
			"pick_enemy_guard":
				ok = (u.kw as Array).has("guard")
			"pick_enemy_cost3":
				ok = _cost(u) <= 3
		if ok:
			out.append(int(u.uid))
	return out


func targets(g, who: String, seat: int, self_uid: int, picked: int):
	if PICKS.has(who):
		return [picked] if picked > 0 and not g.find_unit(picked).is_empty() else []
	if not GROUPS.has(who):
		return null
	var t := F.team_of(seat)
	match who:
		"all_allies":
			return F.uids(g.board(t))
		"all_units":
			var all: Array = F.uids((g.board(0) as Array) + (g.board(1) as Array))
			all.sort()
			return all
		"rand_enemy_unit":
			return _rand_of(g, F.uids(F.alive(g, 1 - t)), 1)
		"rand_enemy_unit2":
			return _rand_of(g, F.uids(F.alive(g, 1 - t)), 2)
		"rand_enemy":
			return _rand_of(g, F.uids(F.alive(g, 1 - t)) + [-1 - (1 - t)], 1)
		"rand_ally_other":
			return _rand_of(g, F.uids(F.alive(g, t).filter(func(u): return int(u.uid) != self_uid)), 1)
		"rand_unit":
			var both: Array = F.uids(F.alive(g, 0) + F.alive(g, 1))
			both.sort()
			return _rand_of(g, both, 1)
		"top_enemy":
			var a := F.top(F.alive(g, 1 - t))
			return [] if a.is_empty() else [int(a.uid)]
		"enemy_ground":
			return F.uids(g.board(1 - t).filter(func(u): return not (u.kw as Array).has("fly")))
		"enemy_hurt_all":
			return F.uids(g.board(1 - t).filter(func(u): return int(u.hp) < int(u.max_hp)))
		"enemy_weak2_all":
			return F.uids(g.board(1 - t).filter(func(u): return int(u.atk) <= 2))
		"enemy_weak3_all":
			return F.uids(g.board(1 - t).filter(func(u): return int(u.atk) <= 3))
		"enemy_big_all":
			return F.uids(g.board(1 - t).filter(func(u): return int(u.atk) >= 5))
		"ally_small":
			return F.uids(g.board(t).filter(func(u): return int(u.atk) <= 2))
		"ally_guards":
			return F.uids(g.board(t).filter(func(u): return (u.kw as Array).has("guard") and int(u.uid) != self_uid))
		"ally_flyers":
			return F.uids(g.board(t).filter(func(u): return (u.kw as Array).has("fly")))
	return null


## でたらめに n 体（重ならない）。
static func _rand_of(g, list: Array, n: int) -> Array:
	var a := list.duplicate()
	var out: Array = []
	while out.size() < n and not a.is_empty():
		var i: int = g._rand(a.size())
		out.append(a[i])
		a.remove_at(i)
	return out


# ---------------------------------------------------------------- 効果
func play_op(g, o: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary) -> bool:
	return String(o[0]) in ["if", "repeat"] and op(g, o, seat, self_uid, picked, play_fx)


func op(g, o: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary = {}) -> bool:
	var name := String(o[0])
	if not OPS.has(name):
		return false
	var who := String(o[1]) if o.size() > 1 else ""
	var t := F.team_of(seat)
	match name:
		"if":
			var checks: Dictionary = play_fx.get("checks", {})
			if bool(checks[who]) if checks.has(who) else now(g, who, seat):
				g._run(o[2], seat, self_uid, picked, play_fx)
				if checks.has(who):
					g.Ext.triggered(g, who, seat, self_uid)
		"repeat":
			var c: Dictionary = Cards.get_card(String(g._now))
			if not c.is_empty():
				g._run(c.on, seat, self_uid, picked, play_fx)
		"dmgx":
			var n := count(g, String(o[2]), seat, self_uid, picked) * int(o[3])
			if n > 0:
				g._run([["dmg", who, n]], seat, self_uid, picked)
		"buffx":
			var n2 := count(g, String(o[2]), seat, self_uid, picked)
			if n2 > 0:
				g._run([["buff", who, n2 * int(o[3]), n2 * int(o[4])]], seat, self_uid, picked)
		"healx":
			g._run([["heal", who, count(g, String(o[2]), seat, self_uid, picked) * int(o[3])]], seat, self_uid, picked)
		"drawx":
			g._run([["draw", who, count(g, String(o[2]), seat, self_uid, picked) * int(o[3])]], seat, self_uid, picked)
		"summonx":
			var n3 := count(g, String(o[2]), seat, self_uid, picked) * int(o[3])
			if n3 > 0:
				g._run([["summon", who, n3]], seat, self_uid, picked)
		"dmgover":
			for x in g._targets(who, seat, self_uid, picked):
				var u: Dictionary = g.find_unit(int(x))
				if u.is_empty():
					continue
				var over := int(o[2]) - maxi(0, int(u.hp))
				g._hit_unit(u, int(o[2]))
				if over > 0 and int(u.hp) <= 0:
					g._hit_king(1 - t, over, "effect")
		"pings":
			for _k in int(o[2]):
				g._run([["dmg", "rand_enemy", 1]], seat, self_uid, picked)
		"dice":
			var rolls: Array = []
			var sum := 0
			for _k in int(o[2]):
				var d: int = g._rand(6) + 1
				rolls.append(d)
				sum += d
			g._ev({"t": "dice", "seat": seat, "uid": self_uid, "rolls": rolls, "sum": sum})
			g._run([["dmg", who, sum]], seat, self_uid, picked)
		"double":
			for x in g._targets(who, seat, self_uid, picked):
				var u2: Dictionary = g.find_unit(int(x))
				if u2.is_empty():
					continue
				var da := int(u2.atk)
				var dh := maxi(0, int(u2.hp)) if int(o[2]) == 1 else 0
				u2.atk = mini(999, int(u2.atk) + da)
				u2.hp = mini(999, int(u2.hp) + dh)
				u2.max_hp = mini(999, int(u2.max_hp) + dh)
				F.ev_stats(g, u2, da, dh)
		"strip":
			for x in g._targets(who, seat, self_uid, picked):
				var u3: Dictionary = g.find_unit(int(x))
				if u3.is_empty():
					continue
				(u3.kw as Array).clear()
				u3.tough = false
				g._ev({"t": "strip", "uid": int(u3.uid)})
		"fill":
			for i in ([seat, seat ^ 1] if who == "both" else [seat]):
				var guard := 0
				while (g.s.seats[int(i)].hand as Array).size() < int(o[2]) and not (g.s.seats[int(i)].deck as Array).is_empty() and guard < 20:
					g._draw(int(i), false)
					guard += 1
		"fetch":
			_fetch(g, seat)
		"clone":
			for x in g._targets(who, seat, self_uid, picked):
				for _k in (int(o[2]) if o.size() > 2 else 1):
					_clone(g, seat, g.find_unit(int(x)))
		"morph":
			for x in g._targets(who, seat, self_uid, picked):
				_morph(g, g.find_unit(int(x)), String(o[2]))
		"recruit":
			for i in ([seat, seat ^ 1] if who == "both" else [seat]):
				_recruit(g, int(i), int(o[2]), int(o[3]))
		"fight":
			for x in g._targets(who, seat, self_uid, picked):
				_fight(g, g.find_unit(self_uid), g.find_unit(int(x)))
		"champ":
			for x in g._targets(who, seat, self_uid, picked):
				_fight(g, F.top(F.alive(g, t)), g.find_unit(int(x)))
		"steal":
			for x in g._targets(who, seat, self_uid, picked):
				_take(g, seat, g.find_unit(int(x)))
		"swaplife":
			var a := int(g.s.teams[t].life)
			var b := int(g.s.teams[1 - t].life)
			_set_life(g, t, b)      # 使ったチームから（チームの番号の順だと、画面ごとに出来事の順が違う）
			_set_life(g, 1 - t, a)
		"halve":
			var lost := int(g.s.teams[1 - t].life) / 2
			if Cards.flag("blood_rules"):
				var foe: Dictionary = g.s.teams[1 - t]
				foe.life = int(foe.life) - lost
				g._ev({"t": "halve", "team": 1 - t, "n": lost, "life": int(foe.life)})
			else:
				g._hit_king(1 - t, lost, "effect")      # 端数は残る（倒しきらない）
		"ward":
			g.s.teams[t]["ward"] = 1
			g._ev({"t": "kwfx", "seat": seat, "kw": "ward", "text": "王を守る"})
		"phoenix":
			g.s.teams[t]["phoenix"] = int(o[2])
			if Cards.flag("blood_rules"):
				g._ev({"t": "oath_up", "team": t, "seat": seat})
			else:
				g._ev({"t": "kwfx", "seat": seat, "kw": "phoenix", "text": "命のろうそく"})
	return true


## 山札から、いちばんコストの高い駒を引く（同じなら上のほうの札）。
func _fetch(g, seat: int) -> void:
	var deck: Array = g.s.seats[seat].deck
	var at := -1
	for i in range(deck.size() - 1, -1, -1):
		var c: Dictionary = Cards.get_card(String(deck[i]))
		if String(c.kind) == "m" and (at < 0 or int(c.cost) > int(Cards.get_card(String(deck[at])).cost)):
			at = i
	if at < 0:
		return
	var cid := String(deck[at])
	if at == deck.size() - 1:
		g.s.seats[seat].erase("open")
	deck.remove_at(at)
	if (g.s.seats[seat].hand as Array).size() >= int(g.cfg.hand_max):
		g._ev({"t": "burn", "seat": seat, "cid": cid})
		return
	g.s.seats[seat].hand.append(cid)
	g._ev({"t": "draw", "seat": seat, "cid": cid})


## 写し：いまの攻撃力・体力・キーワードごと、seat の駒として出す。
func _clone(g, seat: int, u: Dictionary) -> void:
	if u.is_empty():
		return
	var cid := String((u.flags as Dictionary).get("real", u.cid))
	var uid := F.put(g, seat, cid)
	if uid == 0:
		g._ev({"t": "fizzle", "why": "full", "n": 1, "seat": seat, "team": F.team_of(seat)})
		return
	var c: Dictionary = g.find_unit(uid)
	var da := int(u.atk) - int(c.atk)
	var dh := maxi(1, int(u.hp)) - int(c.hp)
	c.atk = int(u.atk)
	c.hp = maxi(1, int(u.hp))
	c.max_hp = maxi(int(c.hp), int(u.max_hp))
	c.kw = (u.kw as Array).duplicate()
	c.tough = bool(u.tough)
	c.sick = not (c.kw as Array).has("charge")
	if (u.flags as Dictionary).has("mount"):
		c.flags["mount"] = String(u.flags.mount)
	if da != 0 or dh != 0:
		F.ev_stats(g, c, da, dh)


## 変える：場所・持ち主・uid はそのまま、札と数字とキーワードが入れ替わる（倒れたことにはならない）。
func _morph(g, u: Dictionary, cid: String) -> void:
	if u.is_empty() or int(u.hp) <= 0:
		return
	var c: Dictionary = Cards.get_card(cid)
	u.cid = cid
	u.atk = int(c.atk)
	u.hp = int(c.hp)
	u.max_hp = int(c.hp)
	u.kw = (c.kw as Array).duplicate()
	u.tough = (c.kw as Array).has("tough")
	u.flags = {"stone": true} if bool(u.flags.get("stone", false)) else {}
	for m in Ext._h.unit_changed:
		m.unit_changed(g, u, "morph")
	g._ev({"t": "morph", "uid": int(u.uid), "cid": cid, "atk": int(u.atk), "hp": int(u.hp), "seat": int(u.owner)})


## 山札の上から見て、コスト cap 以下の駒を n 体まで場に出す（持ち主は山札の人。出たときは起きない）。
func _recruit(g, seat: int, cap: int, n: int) -> void:
	var deck: Array = g.s.seats[seat].deck
	var done := 0
	var i := deck.size() - 1
	while i >= 0 and done < n:
		var cid := String(deck[i])
		var c: Dictionary = Cards.get_card(cid)
		if String(c.kind) == "m" and int(c.cost) <= cap:
			if F.put(g, seat, cid) == 0:
				g._ev({"t": "fizzle", "why": "full", "n": n - done, "seat": seat, "team": F.team_of(seat)})
				return
			if i == deck.size() - 1:
				g.s.seats[seat].erase("open")
			deck.remove_at(i)
			done += 1
		i -= 1


## 戦う：たがいに攻撃力ぶんのダメージ（攻撃ではない＝守護・反撃・攻撃の回数に関係しない）。
func _fight(g, a: Dictionary, b: Dictionary) -> void:
	if a.is_empty() or b.is_empty() or int(a.uid) == int(b.uid) or int(a.hp) <= 0 or int(b.hp) <= 0:
		return
	g._ev({"t": "kwfx", "uid": int(a.uid), "kw": "fight", "text": "戦う", "target": int(b.uid)})
	var na := int(a.atk)
	var nb := int(b.atk)
	g._hit_unit(b, na, a)
	g._hit_unit(a, nb, b)


## 奪う：敵の駒が、seat の駒になって味方の場へ移る（数字・キーワードはそのまま。出たばかりと同じで、突撃が無ければこの手番は動けない）。
func _take(g, seat: int, u: Dictionary) -> void:
	var t := F.team_of(seat)
	if u.is_empty() or int(u.hp) <= 0 or F.team_of(int(u.owner)) == t:
		return
	if (g.board(t) as Array).size() >= int(g.cfg.board_max):
		g._ev({"t": "fizzle", "why": "full", "n": 1, "seat": seat, "team": t})
		return
	var from := int(u.owner)
	g.board(1 - t).erase(u)
	u.owner = seat
	u.sick = not (u.kw as Array).has("charge")
	u.attacks = 0
	u.extra = 0
	g.board(t).append(u)
	for m in Ext._h.unit_changed:
		m.unit_changed(g, u, "take")
	g._ev({"t": "take", "uid": int(u.uid), "seat": seat, "from": from, "cid": String(u.cid), "team": t})


static func _set_life(g, team: int, n: int) -> void:
	var was := int(g.s.teams[team].life)
	g.s.teams[team].life = n
	if n < was:
		g._ev({"t": "face", "team": team, "n": was - n, "life": n, "why": "effect"})
	elif n > was:
		g._ev({"t": "heal", "team": team, "n": n - was, "life": n})


# ---------------------------------------------------------------- 王を守る
func face_damage(g, _src: Dictionary, team: int, n: int) -> int:
	if (g.s.teams[team] as Dictionary).has("ward"):
		# 席は、共通の並びで若いほう（team * 2 は画面ごとに別の人になる）
		var at := team * 2 if g._perm.find(team * 2) < g._perm.find(team * 2 + 1) else team * 2 + 1
		g._ev({"t": "kwfx", "seat": at, "team": team, "kw": "ward", "text": "守られた"})
		return 0
	return n


func turn_start(g, team: int) -> void:
	(g.s.teams[team] as Dictionary).erase("ward")


func king_down(g, team: int) -> void:
	var tm: Dictionary = g.s.teams[team]
	if not tm.has("phoenix"):
		return
	var n := int(tm.phoenix)
	tm.erase("phoenix")
	var was := int(tm.life)
	tm.life = n
	var event := {"team": team, "n": n - maxi(0, was), "life": n}
	if Cards.flag("blood_rules"):
		event["t"] = "oath_rise"
	else:
		event["t"] = "heal"
		event["why"] = "phoenix"
	g._ev(event)


# ---------------------------------------------------------------- 値打ち（ボット・ドラフトの目安）
func team_value(g, team: int) -> float:
	var tm: Dictionary = g.s.teams[team]
	var v := 0.0
	if tm.has("ward"):
		v += 3.0
	if tm.has("phoenix"):
		v += 7.0
	return v


func op_value(o: Array) -> float:
	var who := String(o[1]) if o.size() > 1 else ""
	match String(o[0]):
		"if":
			return Cards._fx_value(o[2]) * 0.6
		"repeat":
			return 3.0
		"dmgx":
			return (3.0 if who == "enemy_king" else 4.5) * float(o[3])
		"buffx":
			return (float(o[3]) + float(o[4])) * (5.0 if who == "all_allies" else 2.6)
		"healx":
			return 1.6 * float(o[3])
		"drawx":
			return 6.0 * float(o[3])
		"summonx":
			return 6.0
		"dmgover":
			return float(o[2]) * 1.6
		"pings":
			return float(o[2]) * 1.1
		"dice":
			return float(o[2]) * 3.5 * (0.8 if who == "enemy_king" else 1.5)
		"double":
			return 6.0 if int(o[2]) == 1 else 4.0
		"strip":
			return 1.6
		"fill":
			return 9.0
		"fetch":
			return 3.6
		"clone":
			return 7.0 * float(o[2] if o.size() > 2 else 1) if who != "all_allies" else 14.0
		"morph":
			return 5.5 if who != "enemy_units" else 12.0
		"recruit":
			return minf(6.0, 1.5 + float(o[2])) * float(o[3]) * (2.0 if who == "both" else 1.0)
		"fight", "champ":
			return 4.5
		"steal":
			return 10.0
		"swaplife":
			return 5.0
		"halve":
			return 7.0
		"ward":
			return 3.0
		"phoenix":
			return 7.0
	return 0.0
