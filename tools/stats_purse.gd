extends SceneTree
## 財布の箱の言葉ごとの数（design/pools/purse.md §7 の数え方）。試合は tools/sim.gd と同じ（プリセット a,b,a,b・対戦の種＝種+7919・ボット同士）。
## nice -n 10 godot --headless --path . --script res://tools/stats_purse.gd -- --n=300 --seed=1 [--out=qa/sim/purse_stats.txt]
## 回数は両チーム合算で1試合あたり。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const BATTLE_SEED_OFFSET := 7919
const THRIFT := ["p03", "p12", "p15", "p19", "p29", "p30", "p34"]
const CLOSER := ["p02", "p13", "p17", "p24", "p27", "p29", "p37", "p40"]

var games := 0
var word_n := {"debt": 0, "gift": 0, "thrift": 0, "closer": 0}
var word_games := {"debt": 0, "gift": 0, "thrift": 0, "closer": 0}
var debt_total := 0
var debt_forgiven := 0
var debt_taken := 0
var gift_total := 0
var gift_used := 0
var thrift_played := {}      # 札 → 出した枚数
var thrift_first := {}       # 札 → 出した手番の終わりに働いた枚数
var thrift_later := {}       # 札 → 2回目以降（出した手番より後）の回数
var thrift_draws := 0        # 倹約で引こうとした枚数（流れ・疲労を含む。both は2枚）
var wolves := [0, 0, 0]      # p29 の倹約1回で実際に出た狼 0・1・2体
var p17_bounce := 0          # p17 の締めのうち、戻す（bounce）が起きた回数
var thrift_fizzle := 0       # 倹約で駒を出そうとして満員
var closer_played := {}
var closer_on := {}
var team_turns := 0
var thrift2_turns := 0
var p29 := {"ready": 0, "wolf": 0, "both": 0, "none": 0}
var early := {}              # "p31_first" などの [勝ち, 試合]


func _init() -> void:
	var n := 300
	var seed0 := 1
	var out_path := ""
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"n": n = int(kv[1])
			"seed": seed0 = int(kv[1])
			"out": out_path = kv[1]
	var over := Patterns.apply("purse")
	for cid in THRIFT:
		thrift_played[cid] = 0
		thrift_first[cid] = 0
		thrift_later[cid] = 0
	for cid in CLOSER:
		closer_played[cid] = 0
		closer_on[cid] = 0
	for k in ["p31_first", "p31_second", "p36_first", "p36_second"]:
		early[k] = [0, 0]
	var stuck := 0
	for i in n:
		if not _battle(seed0 + i + BATTLE_SEED_OFFSET, over):
			stuck += 1
	var lines := PackedStringArray()
	lines.append("STATS purse n=%d seed=%d 決着 %d 止まった %d" % [n, seed0, games, stuck])
	lines.append("  言葉　1試合あたりの回数（両チーム）／1回以上働いた試合")
	for k in ["debt", "gift", "thrift", "closer"]:
		lines.append("    %s %.2f回 ／ %s" % [Cards.kw_name(k) if k != "closer" else "締め", float(word_n[k]) / games, _pct(word_games[k], games)])
	lines.append("  前借り：積んだ総量 %d（%.2f/試合）／ 帳消しで消した %d ／ 次の手番に実際に引かれた %d（総量の %s）"
		% [debt_total, float(debt_total) / games, debt_forgiven, debt_taken, _pct(debt_taken, debt_total)])
	lines.append("  差し入れ：贈った総量 %d ／ 使われた（play.paid.gift）%d（%s）" % [gift_total, gift_used, _pct(gift_used, gift_total)])
	lines.append("  倹約：札ごと（出した枚数 ／ その手番の終わりに働いた割合 ／ 2回目以降の回数）")
	for cid in THRIFT:
		lines.append("    %s %s 出した %d ／ %s ／ 以後 %d" % [cid, Cards.get_card(cid).name, thrift_played[cid],
			_pct(thrift_first[cid], thrift_played[cid]), thrift_later[cid]])
	lines.append("    倹約で引こうとした枚数 片側1試合あたり %.2f ／ 駒を出そうとして満員 %d回" % [float(thrift_draws) / (2 * games), thrift_fizzle])
	lines.append("    倹約の駒が場に2体以上いた手番 %s" % _pct(thrift2_turns, team_turns))
	lines.append("  締め：札ごと（出した枚数 ／ 条件が合った割合）")
	for cid in CLOSER:
		lines.append("    %s %s 出した %d ／ %s" % [cid, Cards.get_card(cid).name, closer_played[cid], _pct(closer_on[cid], closer_played[cid])])
	var p29n: int = p29.ready + p29.wolf + p29.both + p29.none
	lines.append("  p29 人狼（出した %d）：すぐ攻撃だけ %s ／ 狼だけ %s ／ 両方 %s ／ どちらもなし %s"
		% [p29n, _pct(p29.ready, p29n), _pct(p29.wolf, p29n), _pct(p29.both, p29n), _pct(p29.none, p29n)])
	var wn: int = wolves[0] + wolves[1] + wolves[2]
	lines.append("  p29 の倹約で実際に出た狼（%d回）：0体 %s ／ 1体 %s ／ 2体 %s" % [wn, _pct(wolves[0], wn), _pct(wolves[1], wn), _pct(wolves[2], wn)])
	lines.append("  p17 の締め %d回のうち、戻した %d（%s）" % [closer_on["p17"], p17_bounce, _pct(p17_bounce, closer_on["p17"])])
	lines.append("  チームの初回の手番に出た試合（出したチームの勝率）")
	for k in ["p31_first", "p31_second", "p36_first", "p36_second"]:
		var pr: Array = early[k]
		lines.append("    %s %s（%d試合）" % [k.replace("_first", " 先攻").replace("_second", " 後攻"), _pct(pr[0], pr[1]), pr[1]])
	var report := "\n".join(lines)
	print(report)
	if out_path != "":
		var f := FileAccess.open("res://" + out_path, FileAccess.WRITE)
		if f != null:
			f.store_line(report)
	quit()


func _pct(a: int, b: int) -> String:
	return "—" if b == 0 else "%.1f%%" % (100.0 * a / b)


func _battle(seed_v: int, over: Dictionary) -> bool:
	var ps := Cards.presets()
	var pa := String(ps[0])
	var pb := String(ps[1])
	var g := Game.new()
	g.setup(seed_v, [Cards.deck(pa), Cards.deck(pb), Cards.deck(pa), Cards.deck(pb)], over)
	var guard := 0
	while not bool(g.s.over) and guard < 200:
		var team := int(g.s.turn_team)
		var seats := [team * 2, team * 2 + 1]
		var k := 0
		while k < 60:
			var a := Bot.best(g, seats)
			if a.is_empty():
				break
			Bot.apply(g, a)
			k += 1
		if not bool(g.s.over):
			# 手番の終わり：倹約の駒の数と、相手チームの前借りが次の手番に実際に引く量
			team_turns += 1
			if g.board(team).filter(func(u): return (u.kw as Array).has("thrift")).size() >= 2:
				thrift2_turns += 1
			var t2 := 1 - team
			var tm: Dictionary = g.s.teams[t2]
			if int(tm.get("debt", 0)) > 0:
				var base: int = mini(int(g.cfg.mana_max), int(g.cfg.mana_first) + int(tm.turns) + (int(g.cfg.second_mana) if t2 != int(g.s.first) else 0))
				debt_taken += mini(int(tm.debt), base + int(tm.get("carry", 0)))
			g.end_turn()
		guard += 1
	if not bool(g.s.over):
		return false
	games += 1
	_events(g)
	return true


func _events(g) -> void:
	var winner := int(g.s.winner)
	var first := int(g.s.first)
	var seen := {"debt": 0, "gift": 0, "thrift": 0, "closer": 0}
	var turns := [0, 0]
	var cur_team := -1
	var fresh := {}          # この手番に手札から出た倹約の駒 uid → 札
	var wolf29 := {}         # この手番に出た p29 の uid → [締め, 狼]
	var last_play := {}
	var early_seen := {}
	var uid_cid := {}
	var in_end := false
	var wolf_uid := 0        # いま倹約を解決中の p29（0＝なし）
	var wolf_n := 0
	var p17_open := false    # 直前の play が締めの合った p17
	for e in g.events:
		if wolf_uid != 0 and (String(e.t) in ["turn", "play"] or (String(e.t) == "kwfx" and String(e.kw) == "thrift")):
			wolves[mini(wolf_n, 2)] += 1
			wolf_uid = 0
		match String(e.t):
			"turn":
				_close_p29(wolf29)
				fresh.clear()
				in_end = false
				cur_team = int(e.team)
				turns[cur_team] += 1
			"play":
				var c := Cards.get_card(String(e.cid))
				last_play = e
				p17_open = Cards.base_of(String(e.cid)) == "p17" and (e.conds as Array).has("closer")
				for o in c.on:
					if String(o[0]) == "debt":
						seen.debt += 1
						debt_total += int(o[2])
					elif String(o[0]) == "gift":
						seen.gift += 1
						gift_total += int(o[2])
				gift_used += int(e.paid.gift)
				var base := Cards.base_of(String(e.cid))
				if closer_played.has(base):
					closer_played[base] += 1
					if (e.conds as Array).has("closer"):
						closer_on[base] += 1
						seen.closer += 1
				if thrift_played.has(base):
					thrift_played[base] += 1
				var team := Game.team_of(int(e.seat))
				if (base == "p31" or base == "p36") and turns[team] == 1:
					var key := base + ("_first" if team == first else "_second")
					if not early_seen.has(key + str(team)):
						early_seen[key + str(team)] = true
						early[key][0] += int(winner == team)
						early[key][1] += 1
			"end":
				in_end = true
			"summon":
				uid_cid[int(e.uid)] = String(e.cid)
				if wolf_uid != 0 and String(e.cid) == "p29t":
					wolf_n += 1
				if not last_play.is_empty() and String(last_play.cid) == String(e.cid):
					var b := Cards.base_of(String(e.cid))
					if thrift_played.has(b):
						fresh[int(e.uid)] = b
					if b == "p29":
						wolf29[int(e.uid)] = [(last_play.conds as Array).has("closer"), false]
				last_play = {}
			"kwfx":
				match String(e.kw):
					"thrift":
						seen.thrift += 1
						var uid := int(e.uid)
						var cid := Cards.base_of(String(uid_cid.get(uid, "")))
						if fresh.has(uid):
							thrift_first[fresh[uid]] += 1
							if wolf29.has(uid):
								wolf29[uid][1] = true
						elif thrift_later.has(cid):
							thrift_later[cid] += 1
						for o in Cards.get_card(cid).get("thrift", []):
							if String(o[0]) == "draw":
								thrift_draws += int(o[2]) * (2 if String(o[1]) == "both" else 1)
						if cid == "p29":
							wolf_uid = uid
							wolf_n = 0
					"forgive":
						debt_forgiven += int(e.n)
			"fizzle":
				thrift_fizzle += int(in_end)
			"bounce":
				if p17_open:
					p17_bounce += 1
					p17_open = false
	if wolf_uid != 0:
		wolves[mini(wolf_n, 2)] += 1
	_close_p29(wolf29)
	for k in seen:
		word_n[k] += int(seen[k])
		word_games[k] += int(int(seen[k]) > 0)


func _close_p29(wolf29: Dictionary) -> void:
	for uid in wolf29:
		var r: Array = wolf29[uid]
		if r[0] and r[1]:
			p29.both += 1
		elif r[0]:
			p29.ready += 1
		elif r[1]:
			p29.wolf += 1
		else:
			p29.none += 1
	wolf29.clear()
