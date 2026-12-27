extends SceneTree
## 画面なしでボット同士の対戦を集計する。
## godot --headless --path . --script res://tools/sim.gd -- --n=300 --seed=1 --build=preset [--out=qa/sim/run.txt]
## build: preset / sealed / taba / draft / split / gift / round（n は3戦1組の回数）/ swap（二番勝負：交換シールドの山で2戦。n は組の回数）。ほかの数値引数は対戦ルールの上書きに使う。
## 山の色の決まりがあるパターン（hue）か --colors=2 で、色の表（選ばれた色・組の勝率・交換の効き）も出る。
## --swap_trade=0|1＝二番勝負のボットどうしの交換（既定 1）。0 と 1 を同じ種で比べると、交換が山の強さに効いたかが見える。
## --pattern=<id>＝パターンの箱とルールの上書きをまとめて当てる（数値引数の上書きがさらに勝つ）。--pool=<id>＝箱だけ切り替える。
## 満潮の初手指定：--opening=nu177,nu059/nu060（席0の札/席1の札）。コインと手札の枚数はそのまま。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Build = preload("res://src/tag/build.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const Swap = preload("res://src/tag/swap.gd")
const Series = preload("res://src/tag/series.gd")
const Colors = preload("res://src/tag/colors.gd")
const BATTLE_SEED_OFFSET := 7919
const ROUND_SEED_STEP := 31
const RANK_LIMIT := 15
const MichishioStats = preload("res://tools/michishio_stats.gd")

var tide_stats: MichishioStats
var opening_cards: Array = []
var trace: FileAccess
var first_win := 0
var draws := 0
var turns_sum := 0
var turns_min := 0
var turns_max := 0
var fatigue_games := 0
var stuck := 0
var margin := 0
var length_hist := {}

var complete_series := 0
var points_hist := [[0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0],
	[0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0]]
var tied_first := 0
var opening_losses := 0
var opening_losers_first := 0
var series_with_loser_first := 0

# 勝率の集計値は [勝った回数, 試合数]。札はチームごとに1試合として数える。
var swap_trade := 1
var two_first := [0, 0]      # 二番勝負：1戦目・2戦目それぞれの、先攻の勝ち・手番の数・試合の数
var two_turns := [0, 0]
var two_n := [0, 0]
var two_done := 0
var two_rank := [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]]   # 人ごとの 1〜4位の回数
var two_draws := 0
var col_n := {}            # 山の色の決まりがあるとき：色 → 選んだ人の数
var col_people := 0
var col_three := 0         # 3色までの特例になった人
var pair_win := {}         # 色の組（"ru" など）→ [勝った人×戦, 人×戦]
var score_with := 0.0
var score_plain := 0.0
var got_in := 0
var included := {}
var played := {}
var played_exact := {}
var tabas := {}
var foil_diffs := {}
var costs := {}
var deck_count := 0
var spells := 0
var burns := 0
var steals := 0
var traps := 0
var reacts := 0
var bounce_burns := 0
var end_hand := 0      # 手番の終わりの手札（1人あたり）の合計
var end_mana := 0      # 手番の終わりに使い残したマナ（共有＋個人＋贈り）の合計
var end_n := 0         # 数えた手番の終わり（チームの手番の数）


func _init() -> void:
	var n := 300
	var seed0 := 1
	var mode := "preset"
	var out_path := ""
	var stats_path := ""
	var trace_path := ""
	var over := {}
	var pattern := ""
	var pool := ""
	var args := OS.get_cmdline_user_args()
	for arg in args:
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"n": n = int(kv[1])
			"seed": seed0 = int(kv[1])
			"build": mode = kv[1]
			"out": out_path = kv[1]
			"stats": stats_path = kv[1]
			"trace": trace_path = kv[1]
			"pattern": pattern = kv[1]
			"pool": pool = kv[1]
			"opening":
				for group in kv[1].split("/", true):
					opening_cards.append(group.split(",", false))
			"swap_trade": swap_trade = int(kv[1])
			"draw_mode": over["draw_mode"] = kv[1]      # both｜alt（12-22）
			_: over[kv[0]] = int(kv[1])
	if pattern != "":
		if not Patterns.ids().has(pattern):
			printerr("SIM: unknown pattern %s (%s)" % [pattern, ", ".join(Patterns.ids())])
			quit(1)
			return
		var rules := Patterns.apply(pattern, mode)
		for k in rules:
			if not over.has(k):
				over[k] = rules[k]
	if pool != "":
		if not Cards.use(pool):
			printerr("SIM: unknown pool %s" % pool)
			quit(1)
			return
		var rules := Cards.pool_rules(mode)
		for k in rules:
			if not over.has(k):
				over[k] = rules[k]
	if mode not in ["preset", "sealed", "swap"] and not Cards.can_build():
		printerr("SIM: pool %s has no 20 taba; only --build=preset, sealed or swap" % Cards.pool_id())
		quit(1)
		return
	if n < 1 or mode not in ["preset", "sealed", "taba", "draft", "split", "gift", "round", "swap"]:
		printerr("SIM: --n must be positive and --build must be preset, sealed, taba, draft, split, gift, round or swap")
		quit(1)
		return

	if not stats_path.is_empty():
		if Cards.pool_id() != "night_u":
			printerr("SIM: --stats is for night_u")
			quit(1)
			return
		tide_stats = MichishioStats.new()
	if not opening_cards.is_empty():
		if Cards.pool_id() != "night_u" or mode != "preset" or opening_cards.size() > 2:
			printerr("SIM: --opening requires night_u, preset and up to two seats")
			quit(1)
			return
		var slots := mini(int(over.get("hand_first", Game.CFG.hand_first)), int(over.get("hand_second", Game.CFG.hand_second)))
		for group in opening_cards:
			if group.size() > slots or not Array(group).all(func(cid): return Cards.box().has(cid)):
				printerr("SIM: --opening has an unknown card or too many cards for one seat")
				quit(1)
				return
	if not trace_path.is_empty():
		trace = FileAccess.open(trace_path, FileAccess.WRITE)
		if trace == null:
			printerr("SIM: could not open trace " + trace_path)
			quit(1)
			return
	var is_round := mode == "round"
	for i in n:
		var seed_v := seed0 + i
		var decks := _decks(seed_v, mode, over)
		if decks.size() != 4:
			printerr("SIM: %s build did not finish (seed=%d)" % [mode, seed_v])
			quit(1)
			return
		if is_round:
			_run_series(seed_v, decks, over)
		elif mode == "swap":
			_run_two(seed_v, decks, over)
		else:
			_run_battle(seed_v + BATTLE_SEED_OFFSET, decks, over)

	var done := n * (3 if is_round else (2 if mode == "swap" else 1)) - stuck
	var decided := maxi(1, done - draws)
	var average_turns := float(turns_sum) / maxi(1, done)
	var battle_seed_last := seed0 + BATTLE_SEED_OFFSET + n - 1
	if is_round:
		battle_seed_last += 2 * ROUND_SEED_STEP
	var lines: PackedStringArray = [
		"SIM n=%d seed=%d over=%s build=%s" % [n, seed0, str(over), mode] + ("" if pattern == "" and pool == "" else " pool=%s pattern=%s" % [Cards.pool_id(), pattern]),
		"  引数 %s" % str(args),
		"  構築の種 %d〜%d ／ 対戦の種 %d〜%d" % [seed0, seed0 + n - 1, seed0 + BATTLE_SEED_OFFSET, battle_seed_last],
		"  決着 %d / 止まった %d / 引き分け %d" % [done, stuck, draws],
		"  先攻の勝ち %.1f%%" % (100.0 * first_win / decided),
		"  手番の数（両チーム合計）平均 %.1f  最短 %d  最長 %d ／ 1チームあたり平均 %.1f 手番"
			% [average_turns, turns_min, turns_max, average_turns / 2.0],
		"  山切れが起きた試合 %s ／ 勝った側の残りライフ 平均 %.1f" % [_format_rate([fatigue_games, done]), float(margin) / decided],
	]
	lines.append("  手番の終わり：手札の平均 %.2f枚（1人あたり） ／ 使い残したゴールドの平均 %.2f" % [float(end_hand) / maxi(1, end_n * 2), float(end_mana) / maxi(1, end_n)])
	var ks := length_hist.keys()
	ks.sort()
	var line := "  長さの分布（1チームの手番）:"
	for k in ks:
		line += " %d:%d" % [k, length_hist[k]]
	lines.append(line)
	if is_round:
		_append_series(lines, n)
	if mode == "swap":
		lines.append("  二番勝負 完走 %d/%d（ボットどうしの交換 %s。引き分けは手番でない側の勝ち＝%d 試合）" % [two_done, n, "あり" if swap_trade != 0 else "なし", two_draws])
		for i in 2:
			lines.append("  %d戦目：先攻の勝ち %s ／ 1チームあたり平均 %.1f 手番" % [i + 1, _format_rate([two_first[i], two_n[i]]), float(two_turns[i]) / maxi(1, two_n[i]) / 2.0])
		lines.append("  順位の分布（人ごとの 1・2・3・4 位の回数。1戦目は 0・1 対 2・3、2戦目は 0・3 対 1・2）")
		for player in 4:
			lines.append("    人%d %s" % [player, str(two_rank[player])])
		if col_people > 0:
			_append_colors(lines)
	lines.append("  札ごと：出したチームの勝率（出た回数）")
	for row in _ranked(played_exact):
		lines.append("    %s %s %.0f%% (%d)" % [row[1], Cards.get_card(row[1]).name, row[0] * 100.0, row[2]])
	lines.append("")
	lines.append("  札ごと（箔をまとめる、チーム単位。引き分けは分母に含む）")
	_append_rank(lines, "山に入っていた試合の勝率", included)
	_append_rank(lines, "出した試合の勝率", played)
	_append_rank_rows(lines, "山に入った全種類", _ranked(included))
	lines.append("  束ごと：山に入っていた枚数で重みをつけた勝率")
	for taba in Cards.tabas():
		lines.append("    %s %s %s" % [taba.id, taba.name, _format_rate(tabas.get(taba.id, [0, 0]))])
	lines.append("  箔つきの札が多いチームの勝率（箔つき札の枚数差）")
	var diffs := foil_diffs.keys()
	diffs.sort()
	for diff in diffs:
		var count: Array = foil_diffs[diff]
		if diff == 0:
			lines.append("    差 0 同数 (%d試合)" % count[1])
		else:
			lines.append("    差 %d %s" % [diff, _format_rate(count)])
	lines.append("  山の形：山1つあたりの平均（箔適用後のコスト）")
	var max_cost := 0
	for cost in costs:
		max_cost = maxi(max_cost, int(cost))
	for cost in range(max_cost + 1):
		lines.append("    コスト %d %.2f枚" % [cost, float(costs.get(cost, 0)) / maxi(1, deck_count)])
	lines.append("    呪文 %.2f枚" % (float(spells) / maxi(1, deck_count)))
	lines.append("  手札がいっぱいで流れた札 %d枚（burn %d件 ／ 手札へ戻せず %d枚）"
		% [burns + bounce_burns, burns, bounce_burns])

	if reacts > 0:
		lines.append("  割りこみ：聞いた %.2f回／試合 ／ 横取り %.2f回／試合 ／ 罠が起きた %.2f回／試合"
			% [float(reacts) / maxi(1, done), float(steals) / maxi(1, done), float(traps) / maxi(1, done)])
	var report := "\n".join(lines)
	print(report)
	if not out_path.is_empty() and not _write_report(out_path, report):
		quit(1)
		return
	if tide_stats != null:
		var data := tide_stats.data()
		data.merge({"stuck": stuck, "seed": seed0, "build": mode, "coins": int(over.get("coins", 0)), "opening": opening_cards})
		if not _write_report(stats_path, JSON.stringify(data)):
			quit(1)
			return
	quit()


func _decks(seed_v: int, mode: String, over: Dictionary) -> Array:
	if mode == "preset":
		var ps := Cards.presets()
		var pa := String(ps[0])
		var pb := String(ps[1 % ps.size()])
		return [Cards.deck(pa), Cards.deck(pb), Cards.deck(pa), Cards.deck(pb)]
	if mode == "taba":
		return Build.quick(seed_v, "sealed", {"themed": true})
	if mode == "round":
		return Build.quick(seed_v, "solo")
	var col := Build.colors_of(mode, over)      # 山の色の上限（色の決まりがあるパターンか --colors=2）
	if mode == "sealed" and Cards.flag("blood_rules"):
		return Swap.quick_swap(seed_v, {"bot_trade": false})
	if mode == "swap":
		var out: Array = Swap.quick_swap(seed_v, {"bot_trade": swap_trade != 0, "colors": col})
		if col > 0:
			_collect_colors(seed_v, out, col)
		return out
	return Build.quick(seed_v, mode, {"colors": col})


## 二番勝負の色：選ばれた色・組、交換あり／なしの山の点の差（同じ種で両方組む）、成立した交換の数。
func _collect_colors(seed_v: int, decks: Array, col: int) -> void:
	var plain: Array = Swap.quick_swap(seed_v, {"bot_trade": false, "colors": col}) if swap_trade != 0 else decks
	var b := Swap.new()
	b.log_on = false
	b.setup(seed_v, "swap", {"colors": col})
	for p in 4:
		b.apply({"k": "open", "seat": p, "all": true})
	for p in 4:
		var cs := Cards.colors_in(decks[p])
		for c in cs:
			col_n[c] = int(col_n.get(c, 0)) + 1
		col_people += 1
		col_three += int(b.color_cap(p) > col)
		score_with += b.deck_score(decks[p])
		score_plain += b.deck_score(plain[p])
		# 交換で入った札＝もとの自分の開封に無い札
		var mine: Array = b.cids_of(b.uids(p))
		for cid in decks[p]:
			if mine.has(cid):
				mine.erase(cid)
			else:
				got_in += 1


func _append_colors(lines: PackedStringArray) -> void:
	lines.append("  山の色（人×組。のべ %d 人）" % col_people)
	for d in Colors.LIST:
		lines.append("    %s %s 選んだ割合 %s" % [d.mark, d.name, _format_rate([int(col_n.get(d.id, 0)), col_people])])
	lines.append("    色の組：回数と、その山を持つ人の勝率（1人×1戦）")
	for st in Colors.sets(2):
		var k := "".join(st)
		var pr: Array = pair_win.get(k, [0, 0])
		lines.append("      %s 組んだ %d 回 ／ 勝率 %s" % [Cards.color_marks(st), int(pr[1]) / 2, _format_rate(pr)])
		pair_win.erase(k)
	for k in pair_win:
		lines.append("      そのほか（%s）%s" % [Cards.color_marks(Array(String(k).split(""))) if k != "" else "無色だけ", _format_rate(pair_win[k])])
	lines.append("    3色までの特例 %s" % _format_rate([col_three, col_people]))
	lines.append("    山の点の平均 交換あり %.1f ／ 交換なし %.1f ／ 差 %+.1f　交換で来て山に入った札 1人 %.2f 枚"
		% [score_with / maxf(1, col_people), score_plain / maxf(1, col_people), (score_with - score_plain) / maxf(1, col_people), float(got_in) / maxi(1, col_people)])


## sg＝二番勝負の何戦目か（1・2。連戦でなければ 0）。table.gd の _series_head_in と同じ値を入れる。
func _run_battle(seed_v: int, decks: Array, over: Dictionary, sg: int = 0) -> Game:
	var g := Game.new()
	g.setup(seed_v, decks, over)
	for seat in opening_cards.size():
		var st: Dictionary = g.s.seats[seat]
		var available: Array = range(opening_cards[seat].size())
		var missing: Array = []
		# すでに指定位置に来た札を確保し、残りの枠だけ置き換える。
		for cid in opening_cards[seat]:
			var where := available.find_custom(func(hi): return st.hand[hi] == cid)
			if where >= 0:
				available.remove_at(where)
			else:
				missing.append(cid)
		for i in missing.size():
			var hi: int = available[i]
			var from_deck: int = st.deck.find(missing[i])
			if from_deck >= 0:
				st.deck[from_deck] = st.hand[hi]
			st.hand[hi] = missing[i]
	g.s["series_game"] = sg
	var opening := []
	if tide_stats != null:
		tide_stats.affordable = [{}, {}]
		for seat in g.s.seats:
			opening.append((seat.hand as Array).duplicate())
	var guard := 0
	while not bool(g.s.over) and guard < 200:
		_turn(g, int(g.s.turn_team))
		guard += 1
	if trace != null:
		trace.store_line("%d %d %s %d %d %d" % [seed_v, sg, str(g.s.over), int(g.s.first), int(g.s.winner), int(g.s.turn_no)])
	if not bool(g.s.over):
		stuck += 1
		return null
	var turns := int(g.s.turn_no)
	turns_sum += turns
	turns_min = turns if turns_min == 0 else mini(turns_min, turns)
	turns_max = maxi(turns_max, turns)
	length_hist[turns / 2] = int(length_hist.get(turns / 2, 0)) + 1
	var winner := int(g.s.winner)
	if winner < 0:
		draws += 1
	else:
		first_win += int(winner == int(g.s.first))
		margin += int(g.s.teams[winner].life)
	if g.s.seats.any(func(seat): return int(seat.fatigue) > 0):
		fatigue_games += 1
	_collect_decks(decks, winner)
	_collect_events(g.events, winner)
	if tide_stats != null:
		tide_stats.collect(g, opening, seed_v, sg)
	return g


## Bot.run_turn と同じ進め方で、手番を終える直前の手札と使い残したマナを数える。
func _turn(g: Game, team: int) -> void:
	var seats := [team * 2, team * 2 + 1]
	var n := 0
	while n < 60:
		if bool(g.s.over):
			break
		if tide_stats != null:
			tide_stats.watch_mana(g, seats)
		var a := Bot.best(g, seats)
		if a.is_empty():
			break
		Bot.apply(g, a)
		Bot.settle(g)
		n += 1
	if bool(g.s.over):
		return
	end_n += 1
	end_mana += g.mana()
	for i in seats:
		end_hand += (g.s.seats[i].hand as Array).size()
		end_mana += int(g.s.seats[i].get("gift", 0)) + int(g.s.seats[i].get("pmana", 0))
	g.end_turn()


func _run_series(seed_v: int, decks: Array, over: Dictionary) -> void:
	# table.gd の _series_begin と同じ順・種で、同じ4人の山を各試合に持ち込む。
	var x := 2 + posmod(seed_v, 2)
	var y := 5 - x
	var pairings := [[0, 1, 2, 3], [0, x, 1, y], [0, y, 1, x]]
	var points := [0, 0, 0, 0]
	var opening_losers: Array = []
	var complete := true
	for i in pairings.size():
		var players: Array = pairings[i]
		var lineup := players.map(func(player): return decks[player])
		var g := _run_battle(seed_v + BATTLE_SEED_OFFSET + i * ROUND_SEED_STEP, lineup, over)
		if g == null:
			complete = false
			continue
		var winner := int(g.s.winner)
		if winner < 0:
			continue
		for seat in 4:
			if Game.team_of(seat) == winner:
				points[players[seat]] += i + 1
			elif i == 0:
				opening_losers.append(players[seat])
	if not complete:
		return
	complete_series += 1
	var best := int(points.max())
	for player in 4:
		points_hist[player][points[player]] += 1
	tied_first += int(points.count(best) > 1)
	opening_losses += opening_losers.size()
	var comebacks := opening_losers.filter(func(player): return points[player] == best).size()
	opening_losers_first += comebacks
	series_with_loser_first += int(comebacks > 0)


## 二番勝負：table.gd の _series_begin（type "two"）と同じ組で2戦。順位は Series.standings_two。
func _run_two(seed_v: int, decks: Array, over: Dictionary) -> void:
	var results: Array = []
	var pr: Array = Series.pairings_two()
	for i in pr.size():
		var teams: Array = pr[i].teams
		var players: Array = [teams[0][0], teams[0][1], teams[1][0], teams[1][1]]
		var lineup := players.map(func(player): return decks[player])
		var g := _run_battle(seed_v + BATTLE_SEED_OFFSET + i * ROUND_SEED_STEP, lineup, over, i + 1)
		if g == null:
			return
		two_first[i] += int(int(g.s.winner) == int(g.s.first))
		two_turns[i] += int(g.s.turn_no)
		two_n[i] += 1
		if int(g.s.winner) < 0:
			two_draws += 1
		var w := Series.two_winner(int(g.s.winner), int(g.s.turn_team))
		if col_people > 0:
			for seat in 4:
				_record(pair_win, "".join(Cards.colors_in(lineup[seat])), Game.team_of(seat) == w)
		results.append({"teams": teams, "winner": w, "life": [0, 0]})
	two_done += 1
	for row in Series.standings_two(results):
		two_rank[int(row.p)][int(row.rank) - 1] += 1


func _append_series(lines: PackedStringArray, n: int) -> void:
	lines.append("  総当たり 完走 %d/%d（1組3戦、勝ち点 1・2・3、対戦の種は構築の種 + %d + 戦番号の0始まり × %d）"
		% [complete_series, n, BATTLE_SEED_OFFSET, ROUND_SEED_STEP])
	lines.append("  勝ち点の分布（完走した組。人ごとの0, 1, 2, 3, 4, 5, 6点の回数）")
	for player in 4:
		lines.append("    人%d %s" % [player, str(points_hist[player])])
	lines.append("  同点1位が複数になった割合 %s" % _format_rate([tied_first, complete_series]))
	lines.append("  1戦目に負けた人が最終1位になった割合（同点1位を含む） %s"
		% _format_rate([opening_losers_first, opening_losses]))
	lines.append("  1戦目に負けた人が1人以上最終1位になった組の割合 %s"
		% _format_rate([series_with_loser_first, opening_losses / 2]))


func _collect_decks(decks: Array, winner: int) -> void:
	var seen := [{}, {}]
	var foils := [0, 0]
	for seat in 4:
		var team := Game.team_of(seat)
		deck_count += 1
		for id in decks[seat]:
			var cid := String(id)
			var base := Cards.base_of(cid)
			var card := Cards.get_card(cid)
			var cost := int(card.cost)
			seen[team][base] = true
			foils[team] += int(Cards.plus_of(cid) > 0)
			costs[cost] = int(costs.get(cost, 0)) + 1
			spells += int(card.kind == "s")
			var taba := Cards.taba_of(base)
			if not taba.is_empty():
				_record(tabas, taba.id, winner == team)
	for team in 2:
		for cid in seen[team]:
			_record(included, cid, winner == team)
	var delta: int = foils[0] - foils[1]
	var more_team := 0 if delta > 0 else 1
	_record(foil_diffs, absi(delta), delta != 0 and winner == more_team)


func _collect_events(events: Array, winner: int) -> void:
	var raw := [{}, {}]
	var bases := [{}, {}]
	for event in events:
		match String(event.t):
			"play":
				var team := Game.team_of(int(event.seat))
				raw[team][event.cid] = true
				bases[team][Cards.base_of(event.cid)] = true
			"burn":
				burns += 1
			"steal":
				steals += 1
			"trap":
				traps += 1
			"ask":
				reacts += 1
			"bounce":
				# 手札に戻らないトークンは、手札の上限で流れた枚数に含めない。
				if not bool(event.back) and not bool(Cards.get_card(event.cid).token):
					bounce_burns += 1
	for team in 2:
		for cid in raw[team]:
			_record(played_exact, cid, winner == team)
		for cid in bases[team]:
			_record(played, cid, winner == team)


func _record(stats: Dictionary, key: Variant, won: bool) -> void:
	var pair: Array = stats.get_or_add(key, [0, 0])
	pair[0] += int(won)
	pair[1] += 1


func _ranked(stats: Dictionary) -> Array:
	var rows: Array = []
	for cid in stats:
		var pair: Array = stats[cid]
		rows.append([float(pair[0]) / int(pair[1]), cid, pair[1]])
	rows.sort_custom(func(a, b):
		if a[0] != b[0]:
			return a[0] > b[0]
		if a[2] != b[2]:
			return a[2] > b[2]
		return a[1] < b[1])
	return rows


func _append_rank(lines: PackedStringArray, title: String, stats: Dictionary) -> void:
	var rows := _ranked(stats)
	_append_rank_rows(lines, title + " 上位", rows.slice(0, RANK_LIMIT))
	rows.reverse()
	_append_rank_rows(lines, title + " 下位", rows.slice(0, RANK_LIMIT))


func _append_rank_rows(lines: PackedStringArray, title: String, rows: Array) -> void:
	lines.append("    %s %d枚（山入り / 出した）" % [title, rows.size()])
	for row in rows:
		var cid: String = row[1]
		lines.append("      %s %s %s / %s" % [cid, Cards.get_card(cid).name,
			_format_rate(included.get(cid, [0, 0])), _format_rate(played.get(cid, [0, 0]))])


func _format_rate(pair: Array) -> String:
	if int(pair[1]) == 0:
		return "— (0)"
	return "%.1f%% (%d/%d)" % [100.0 * int(pair[0]) / int(pair[1]), pair[0], pair[1]]


func _write_report(path: String, report: String) -> bool:
	var resource_path := path if path.is_absolute_path() else "res://" + path
	var mkdir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(resource_path.get_base_dir()))
	if mkdir_error != OK:
		printerr("SIM: cannot create output directory for %s: %s" % [path, error_string(mkdir_error)])
		return false
	var file := FileAccess.open(resource_path, FileAccess.WRITE)
	if file == null:
		printerr("SIM: cannot open %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return false
	if not file.store_line(report):
		printerr("SIM: cannot write %s: %s" % [path, error_string(file.get_error())])
		return false
	return true
