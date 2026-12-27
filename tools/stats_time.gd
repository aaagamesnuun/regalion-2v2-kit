extends SceneTree
## 時間の箱の言葉ごとの数（design/pools/time.md §7・§8 の数え方）。試合は sim.gd の preset と同じ種と山（対戦の種＝種＋7919、山 a,b,a,b）。
## 実際の対戦で確定した解決だけを数える：本物の盤の出来事（g.events）を試合のあとに頭から読み直す。ボットが試す複製盤は log_on＝false なので混ざらない。
## nice -n 10 godot --headless --path . --script res://tools/stats_time.gd -- --n=300 --seed=1 [--out=qa/sim/time_stats.txt]

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const BATTLE_SEED_OFFSET := 7919
const KWS := ["dawn", "ember", "watch"]
const KW_JA := {"dawn": "夜明け", "ember": "残り火", "watch": "夜番"}

var c := {}          # 数（名前 → 数）
var games := 0
var first_win := 0
var turns_sum := 0
var t36_face := {"rung": [0, 0], "kept": [0, 0], "lost": [0, 0], "open": [0, 0]}   # [対王の打点の合計, 駒の数]（最初の2手番）


var pc := {}         # 札別：cid → {"<語>_<数の名前>": 数}


func _add(k: String, n: int = 1) -> void:
	c[k] = int(c.get(k, 0)) + n


## 語 k の数（entered・used・expired・lost・open）を、全体と札別の両方に足す。
func _addc(k: String, what: String, cid: String, n: int = 1) -> void:
	if n == 0:
		return
	_add(k + "_" + what, n)
	var base := cid.rstrip("+")
	if not pc.has(base):
		pc[base] = {}
	pc[base][k + "_" + what] = int(pc[base].get(k + "_" + what, 0)) + n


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
	var rules := Patterns.apply("time")
	var stuck := 0
	for i in n:
		var g := Game.new()
		g.setup(seed0 + i + BATTLE_SEED_OFFSET, [Cards.deck("a"), Cards.deck("b"), Cards.deck("a"), Cards.deck("b")], rules)
		var guard := 0
		while not bool(g.s.over) and guard < 200:
			_run_turn(g, int(g.s.turn_team))
			guard += 1
		if not bool(g.s.over):
			stuck += 1
			continue
		games += 1
		turns_sum += int(g.s.turn_no)
		if int(g.s.winner) == int(g.s.first):
			first_win += 1
		_replay(g.events)
	var report := _report(n, seed0, stuck)
	print(report)
	if out_path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_path.get_base_dir()))
		var f := FileAccess.open("res://" + out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(report + "\n")
	quit()


## Bot.run_turn と同じ手順（同じ結果）。手を選ぶ前ごとに、角笛の「支払えて相方に明がある」を見る（席×手番で1回）。
func _run_turn(g, team: int) -> void:
	var seats := [team * 2, team * 2 + 1]
	var seen := {}
	var n := 0
	while n < 60:
		for seat in seats:
			if seen.has(seat):
				continue
			var hand: Array = g.s.seats[seat].hand
			var hi := -1
			for j in hand.size():
				if String(hand[j]).rstrip("+") == "t16":
					hi = j
					break
			if hi < 0 or int(Cards.get_card(String(hand[hi])).cost) > g.mana_for(seat):
				continue
			for u in g.board(team):
				if int(u.owner) == (seat ^ 1) and (u.kw as Array).has("dawn"):
					seen[seat] = true
					_add("horn_chance")
					break
		var a := Bot.best(g, seats)
		if a.is_empty():
			break
		Bot.apply(g, a)
		Bot.settle(g)
		n += 1
	if not bool(g.s.over):
		g.end_turn()


## 1試合の出来事を読み直す。
func _replay(evs: Array) -> void:
	var info := {}      # uid → {cid, team, owner}（場を離れても残す）
	var live := {}      # uid → {dawn, ember, watch}（未使用の印）
	var dead_ember := {}
	var hit_ever := {}  # 火を持っている間に、一度でも攻撃先に入った駒
	var turn_team := -1
	var mana := [0, 0]
	var used := {"dawn": 0, "ember": 0, "watch": 0}
	var age := {}       # t36 の uid → 場に出てからの自分の手番の数（出した手番＝1）
	var t36_cat := {}   # uid → rung / kept / lost
	var t36_dmg := {}   # uid → 最初の2手番の対王の打点
	var last_attacker := 0
	var t33_turn := -1  # t33 の夜明け（自然・角笛）が起きた手番のチーム
	var t33_n := 0
	var e_watch := {}   # この手番の始めにいた、敵（手番でない側）の「火」の駒 → 攻撃されたか
	var d_watch := {}   # 同じく「明」の駒
	for e in evs:
		match String(e.t):
			"turn":
				# 前の手番の締め：敵が「火」を攻撃しなかった・「明」を倒した
				for uid in e_watch:
					if not bool(e_watch[uid]):
						_add("enemy_turn_ember_not_attacked")
				e_watch.clear()
				d_watch.clear()
				turn_team = int(e.team)
				mana[turn_team] = int(e.mana)
				# 始まった側の 火・番 は切れる（明は続く kwfx で使われる）
				for uid in live.keys():
					var m: Dictionary = live[uid]
					if int(info[uid].team) != turn_team:
						if bool(m.ember):
							e_watch[uid] = false
							_add("enemy_turn_ember_seen")
						if bool(m.dawn):
							d_watch[uid] = true
							_add("enemy_turn_dawn_seen")
						continue
					for k in ["ember", "watch"]:
						if bool(m[k]):
							m[k] = false
							_addc(k, "expired", String(info[uid].cid))
							if k == "ember":
								_add("ember_expired_hit" if hit_ever.has(uid) else "ember_expired_nohit")
							if k == "watch":
								var mate_has := false
								for v in live:
									if int(info[v].owner) == (int(info[uid].owner) ^ 1):
										mate_has = true
										break
								_add("watch_expired_mate" if mate_has else "watch_expired_nomate")
					if age.has(uid):
						age[uid] = int(age[uid]) + 1
			"summon":
				var uid := int(e.uid)
				info[uid] = {"cid": String(e.cid), "team": int(e.team), "owner": int(e.seat)}
				var kw: Array = Cards.get_card(String(e.cid)).kw
				var m := {"dawn": kw.has("dawn"), "ember": kw.has("ember"), "watch": kw.has("watch")}
				live[uid] = m
				for k in KWS:
					if bool(m[k]):
						_addc(k, "entered", String(e.cid))
				if String(e.cid).begins_with("t36"):
					age[uid] = 1
					t36_dmg[uid] = 0
					_add("t36_entered")
			"play":
				mana[Game.team_of(int(e.seat))] = int(e.mana)
				if String(e.cid).rstrip("+") == "t16":
					_add("horn_played")
					var tg := int(e.target)
					if live.has(tg) and bool(live[tg].dawn):
						_add("horn_on_dawn")
					else:
						for v in live:
							if int(info[v].owner) == (int(e.seat) ^ 1) and bool(live[v].dawn):
								_add("horn_other_while_dawn")
								break
			"mana":
				mana[int(e.team)] = int(e.mana)
			"attack":
				last_attacker = int(e.uid)
				if e_watch.has(int(e.target)):
					e_watch[int(e.target)] = true
				if live.has(int(e.target)) and bool(live[int(e.target)].ember) and not hit_ever.has(int(e.target)):
					hit_ever[int(e.target)] = true
					_add("ember_hit_ever")
			"face":
				if String(e.get("why", "")) == "attack" and t36_dmg.has(last_attacker) and int(age.get(last_attacker, 9)) <= 2:
					t36_dmg[last_attacker] = int(t36_dmg[last_attacker]) + int(e.n)
			"die", "bounce":
				var uid := int(e.uid)
				if not live.has(uid):
					continue
				var m: Dictionary = live[uid]
				live.erase(uid)
				if String(e.t) == "die" and d_watch.has(uid) and bool(m.dawn) and turn_team != int(info[uid].team):
					_add("enemy_turn_dawn_killed")
				d_watch.erase(uid)
				if e_watch.has(uid):
					if not bool(e_watch[uid]):
						_add("enemy_turn_ember_not_attacked")
					e_watch.erase(uid)
				var cid0 := String(info[uid].cid)
				if bool(m.dawn):
					_addc("dawn", "lost", cid0)
					if t36_dmg.has(uid) and not t36_cat.has(uid):
						t36_cat[uid] = "lost"
				if bool(m.watch):
					_addc("watch", "lost", cid0)
				if bool(m.ember):
					if String(e.t) == "die":
						dead_ember[uid] = true
					else:
						_addc("ember", "lost", cid0)
			"end":
				if t33_turn == int(e.team):
					if int(mana[t33_turn]) < 2 * t33_n:
						_add("t33_mana_used")
					t33_turn = -1
					t33_n = 0
			"kwfx":
				match String(e.get("kw", "")):
					"dawn":
						var uid := int(e.uid)
						if live.has(uid):
							live[uid].dawn = false
						_addc("dawn", "used", String(e.get("cid", "")))
						used.dawn += 1
						_add("dawn_early" if bool(e.get("early", false)) else "dawn_natural")
						if bool(e.get("empty", false)):
							_add("dawn_empty")
						if t36_dmg.has(uid) and not t36_cat.has(uid):
							t36_cat[uid] = "rung" if bool(e.get("early", false)) else "kept"
						if String(e.get("cid", "")).begins_with("t33"):
							_add("t33_dawn")
							t33_turn = turn_team
							t33_n += 1
					"ember":
						var uid := int(e.src)
						dead_ember.erase(uid)
						_addc("ember", "used", String(info[uid].cid))
						used.ember += 1
						if bool(e.get("empty", false)):
							_add("ember_empty")
						var team := int(info[uid].team)
						var killer := int(e.get("killer", 0))
						if turn_team != team:
							_add("ember_by_enemy_turn")
						elif killer > 0 and info.has(killer) and int(info[killer].team) != team:
							_add("ember_own_turn_counter")
						else:
							_add("ember_own_turn_other")
					"watch":
						var from := int(e.from)
						if live.has(from):
							live[from].watch = false
						_addc("watch", "used", String(info[from].cid) if info.has(from) else "?")
						used.watch += 1
						if turn_team == int(info[int(e.uid)].team):
							_add("watch_own_turn_counter")
						else:
							_add("watch_enemy_attack")
	# 試合の終わり
	for uid in live:
		for k in KWS:
			if bool(live[uid][k]):
				_addc(k, "open", String(info[uid].cid))
	for uid in dead_ember:
		_addc("ember", "lost", String(info[uid].cid))
	for k in KWS:
		if int(used[k]) > 0:
			_add(k + "_games")
	for uid in t36_dmg:
		var cat := String(t36_cat.get(uid, "open"))
		_add("t36_" + cat)
		t36_face[cat][0] += int(t36_dmg[uid])
		t36_face[cat][1] += 1


func _pct(a: int, b: int) -> String:
	return "%d/%d (%.1f%%)" % [a, b, 100.0 * a / maxi(1, b)]


func _g(k: String) -> int:
	return int(c.get(k, 0))


func _report(n: int, seed0: int, stuck: int) -> String:
	var L: PackedStringArray = []
	L.append("STATS time n=%d seed=%d（対戦の種 %d〜%d・山 a,b,a,b）決着 %d・止まった %d" % [n, seed0, seed0 + BATTLE_SEED_OFFSET, seed0 + BATTLE_SEED_OFFSET + n - 1, games, stuck])
	L.append("  先攻の勝ち %s ／ 1チームあたり平均 %.1f 手番" % [_pct(first_win, games), float(turns_sum) / maxi(1, games) / 2.0])
	L.append("  語ごと（分母＝印を持って場に出た駒の数。使った＝効果のために使った回数）")
	for k in KWS:
		var ent := _g(k + "_entered")
		L.append("  %s：出た %d ／ 使った %s ／ 自然に切れた %d ／ 退場で失った %d ／ 試合の終わりに未決着 %d ／ 空振り %d" % [KW_JA[k], ent,
			_pct(_g(k + "_used"), ent), _g(k + "_expired"), _g(k + "_lost"), _g(k + "_open"), _g(k + "_empty")])
		L.append("      1試合あたり %.2f 回（両軍）／ 1回以上働いた試合 %s ／ 1回も働かなかった試合 %.1f%%" % [float(_g(k + "_used")) / maxi(1, games),
			_pct(_g(k + "_games"), games), 100.0 - 100.0 * _g(k + "_games") / maxi(1, games)])
	L.append("  夜明け：自然に朝を迎えた %d ／ 角笛で早めた %d" % [_g("dawn_natural"), _g("dawn_early")])
	L.append("  残り火：自分の手番に反撃で倒れた %d ／ 自分の手番にほかの理由（自分の効果・相打ちの攻撃先でない等）%d ／ 敵の手番に倒れた（敵が倒した）%d"
		% [_g("ember_own_turn_counter"), _g("ember_own_turn_other"), _g("ember_by_enemy_turn")])
	L.append("  夜番：出した手番（自分の手番）に反撃を防いだ %d ／ 敵の攻撃を防いだ %d ／ 切れたとき守る相方の駒がいた %d・いなかった %d"
		% [_g("watch_own_turn_counter"), _g("watch_enemy_attack"), _g("watch_expired_mate"), _g("watch_expired_nomate")])
	L.append("  t36 氷河に眠る太古の剣士：出た %d ／ 角笛で今起こした %d ／ 次の朝まで残った %d ／ 朝までに失った %d ／ 試合の終わりに未決着 %d"
		% [_g("t36_entered"), _g("t36_rung"), _g("t36_kept"), _g("t36_lost"), _g("t36_open")])
	for cat in ["rung", "kept", "lost"]:
		var a: Array = t36_face[cat]
		L.append("      %s：最初の2手番の対王の打点 平均 %.2f（%d体）" % [{"rung": "角笛", "kept": "朝まで残った", "lost": "失った"}[cat],
			float(a[0]) / maxi(1, int(a[1])), int(a[1])])
	L.append("  t33 星読みの大梟：夜明けのゴールド+2 %d 回 ／ その手番の終わりに残りゴールドが2未満（+2を使った）%s" % [_g("t33_dawn"), _pct(_g("t33_mana_used"), _g("t33_dawn"))])
	L.append("  敵の手番：敵が「火」の駒を攻撃しなかった %s ／ 「明」の駒を倒した %s（分母＝その手番の始めにいた印つきの駒×手番）"
		% [_pct(_g("enemy_turn_ember_not_attacked"), _g("enemy_turn_ember_seen")), _pct(_g("enemy_turn_dawn_killed"), _g("enemy_turn_dawn_seen"))])
	L.append("  残り火の駒：火を持っている間に一度でも攻撃先に入った %s ／ 自然に切れた %d のうち 攻撃先に入っていた %d・一度も入らなかった %d"
		% [_pct(_g("ember_hit_ever"), _g("ember_entered")), _g("ember_expired"), _g("ember_expired_hit"), _g("ember_expired_nohit")])
	L.append("  角笛：支払えて相方に明がある（席×手番）%d ／ 使った %d ／ 明が起きた %d" % [_g("horn_chance"), _g("horn_played"), _g("dawn_early")])
	L.append("      使った %d のうち 明のある駒に %d ／ 相方に明の駒がいたのに明のない駒に %d ／ 相方に明の駒がいなかった %d"
		% [_g("horn_played"), _g("horn_on_dawn"), _g("horn_other_while_dawn"), _g("horn_played") - _g("horn_on_dawn") - _g("horn_other_while_dawn")])
	L.append("  札別（印ごと：出た／使った（割合）／自然に切れた／退場／未決着）")
	var ids := pc.keys()
	ids.sort()
	for id in ids:
		var d: Dictionary = pc[id]
		for k in KWS:
			var ent := int(d.get(k + "_entered", 0))
			if ent == 0 and int(d.get(k + "_used", 0)) == 0:
				continue
			L.append("    %s %s %s：%d／%s／%d／%d／%d" % [id, Cards.get_card(id).name, KW_JA[k], ent, _pct(int(d.get(k + "_used", 0)), ent),
				int(d.get(k + "_expired", 0)), int(d.get(k + "_lost", 0)), int(d.get(k + "_open", 0))])
	return "\n".join(L)
