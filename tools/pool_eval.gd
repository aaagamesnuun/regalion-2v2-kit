extends SceneTree
## 箱ごとの採点。試合の種、組み方、チームごとの数え方は sim.gd・pool_stats.gd と共通。
## nice -n 10 godot --headless --path . --script res://tools/pool_eval.gd -- --pool=v040 --n=1000 --seed=1 [--hold=a16,c52] [--out=qa/sim/eval.txt]
## n は作り方ごとの戦数。総当たりだけは端数を切り捨てて n/3 組。小標本でも出番の線は150のまま。
## HOLD は札ごとの勝率のみ別枠。出番・束・連携は据え置き分も含めて測る。実行エラーと採点の FAIL は区別する。
## INFO は参考の試合数。連携の成立、贈りマナの発生と支払い、号令を受けた駒の同じ手番での攻撃。
## 伏せた駒も A3 に含める。正体は試合後に照合し、A6 は stats_secret.gd と同じく手札から表で出した分だけ。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Build = preload("res://src/tag/build.gd")
const Swap = preload("res://src/tag/swap.gd")
const MODES := ["preset", "sealed", "taba", "draft", "round"]
const BATTLE_SEED_OFFSET := 7919
const ROUND_SEED_STEP := 31

var lines := PackedStringArray()
var passed := 0
var failed := 0
var held := {}
var stats := {}
var bundles := {}
var rules := {}
var overrides := {}


func _init() -> void:
	var args := {"pool": "v040", "n": "1000", "seed": "1", "hold": "", "out": "", "build": "", "second_coin": "", "second_mana": ""}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2 or not args.has(kv[0]):
			_error("unknown argument: " + arg)
			return
		args[kv[0]] = kv[1]
	if not Cards.use(args.pool):
		_error("unknown pool: " + args.pool)
		return
	var full := Cards.can_build()
	if not args.n.is_valid_int() or int(args.n) < (3 if full else 1) or not args.seed.is_valid_int() or int(args.seed) < 1:
		_error("expected a positive seed and n (n >= 3 for a pool with 20 bundles)")
		return
	var n := int(args.n)
	var seed0 := int(args.seed)
	for key in ["second_coin", "second_mana"]:
		if args[key] != "":
			if not String(args[key]).is_valid_int():
				_error("expected an integer: " + key)
				return
			overrides[key] = int(args[key])
	for id in Cards.box():
		# 各組は [勝ち, 総数]。link だけは [成立した回数, 連携札を出した回数]。
		var card := Cards.get_card(id)
		var command: bool = card.on.has(["ready", "picked"]) and (
			card.on.has(["kw", "pick_ally", "charge"]) or card.on.has(["kw", "pick_mate", "charge"]))
		stats[id] = {"played": [0, 0], "deck": [0, 0], "hand": 0, "link": [0, 0],
			"has_link": Cards.has_link(card), "command": command, "bundle": Cards.taba_of(id).get("id", "")}
	for tb in Cards.tabas():
		bundles[tb.id] = [0, 0]
	if args.hold != "":
		for id in args.hold.split(","):
			if not stats.has(id) or held.has(id) or held.size() >= 8:
				_error("hold must contain up to 8 different base ids in this pool: " + args.hold)
				return
			held[id] = true
	_line("POOL %s n=%d seed=%d rules=%s hold=%s" % [args.pool, n, seed0, str(Cards.pool_rules().merged(overrides, true)), args.hold])
	var modes: Array = MODES if full else (["preset", "sealed"] if Cards.flag("blood_rules") else ["preset"])
	if args.build != "":
		if not modes.has(args.build):
			_error("unsupported build: " + args.build)
			return
		modes = [args.build]
	for mode in modes:
		_run_mode(mode, n, seed0, full)
	_score_cards(full)
	_test_pools()
	_line("EVAL %s pass=%d fail=%d" % [args.pool, passed, failed])
	if args.out != "" and not _save(args.out):
		_error("cannot write: " + args.out)
		return
	quit()


func _run_mode(mode: String, n: int, seed0: int, full: bool) -> void:
	rules = Cards.pool_rules(mode).merged(overrides, true)
	var totals := {"done": 0, "draws": 0, "first": 0, "turns": 0, "fatigue": 0, "stuck": 0}
	totals["games"] = {"link": 0, "gift": 0, "spent": 0, "command": 0, "targeted": 0, "attacked": 0, "mate_attacked": 0}
	if Cards.flag("blood_rules"):
		_line("RULES %s %s" % [mode, str(rules)])
		totals["blood"] = {"payments": 0, "paid_life": 0, "turns": [], "link": [0, 0], "hand": {}}
	var sets := n / 3 if mode == "round" else n
	for seed_v in range(seed0, seed0 + sets):
		var decks := _decks(seed_v, mode)
		var pairings := [[0, 1, 2, 3]]
		if mode == "round":
			var x := 2 + posmod(seed_v, 2)
			var y := 5 - x
			pairings.append_array([[0, x, 1, y], [0, y, 1, x]])
		if decks.size() != 4:
			totals.stuck += pairings.size()
			_line("STOP %s build seed=%d" % [mode, seed_v])
			continue
		for i in pairings.size():
			var lineup: Array = pairings[i].map(func(player): return decks[player])
			var battle_seed := seed_v + BATTLE_SEED_OFFSET + i * ROUND_SEED_STEP
			if not _battle(battle_seed, lineup, mode != "preset", totals):
				totals.stuck += 1
				_line("STOP %s battle seed=%d" % [mode, battle_seed])
	var first := [totals.first, totals.done - totals.draws]
	var fatigue := [totals.fatigue, totals.done]
	var turns := float(totals.turns) / (2 * maxi(1, totals.done))
	var a1 := "A1 %s first=%s draws=%d" % [mode, _rate(first), totals.draws]
	var a2 := "A2 %s turns=%.4f fatigue=%s stuck=%d" % [mode, turns, _rate(fatigue), totals.stuck]
	if full:
		_check(_band(first, 46, 54), a1)
		_check(turns >= 8.0 and turns <= 10.5 and totals.fatigue * 100 < totals.done * 3 and totals.stuck == 0, a2)
	else:
		_line("INFO " + a1)
		_line("INFO " + a2)
	var counts := PackedStringArray()
	for key in totals.games:
		counts.append("%s=%d" % [key, totals.games[key]])
	_line("INFO %s games=%d %s" % [mode, totals.done, " ".join(counts)])
	if totals.has("blood"):
		_blood_report(mode, totals)


func _blood_report(mode: String, totals: Dictionary) -> void:
	var blood: Dictionary = totals.blood
	var turns: Array = blood.turns
	turns.sort()
	var median := 0.0
	if not turns.is_empty():
		median = (float(turns[(turns.size() - 1) / 2]) + float(turns[turns.size() / 2])) / 2.0
	_line("BLOOD %s n=%d first=%s median=%.1f payments=%d paid_life=%d link=%s linked_games=%d"
		% [mode, totals.done, _rate([totals.first, totals.done - totals.draws]), median,
			blood.payments, blood.paid_life, _rate(blood.link), totals.games.link])
	var rarity := {"C": [0, 0], "U": [0, 0], "R": [0, 0], "M": [0, 0]}
	for id in Cards.box():
		var pair: Array = blood.hand.get(id, [0, 0])
		var grade := Cards.rarity(id)
		rarity[grade][0] += int(pair[0])
		rarity[grade][1] += int(pair[1])
		_line("HAND %s %s %s %d %d %s" % [mode, grade, id, pair[0], pair[1], Cards.get_card(id).name])
	for grade in rarity:
		_line("RARITY %s %s %s" % [mode, grade, _rate(rarity[grade])])


func _decks(seed_v: int, mode: String) -> Array:
	match mode:
		"preset":
			var names := Cards.presets()
			var a := Cards.deck(names[0])
			var b := Cards.deck(names[1 % names.size()])
			return [a, b, a, b]
		"sealed":
			if Cards.flag("blood_rules"):
				return Swap.quick_swap(seed_v, {"bot_trade": false})
			return Build.quick(seed_v, mode)
		"taba":
			return Build.quick(seed_v, "sealed", {"themed": true})
		"round":
			return Build.quick(seed_v, "solo")
		_:
			return Build.quick(seed_v, mode)


func _battle(seed_v: int, decks: Array, constructed: bool, totals: Dictionary) -> bool:
	var game := Game.new()
	game.setup(seed_v, decks, rules)
	var hand := [{}, {}]
	for seat in 4:
		for id in game.s.seats[seat].hand:
			hand[Game.team_of(seat)][Cards.base_of(id)] = true
	for _turn in 200:
		if bool(game.s.over):
			break
		Bot.run_turn(game, int(game.s.turn_team))
	if not bool(game.s.over):
		return false
	var winner := int(game.s.winner)
	totals.done += 1
	totals.draws += int(winner < 0)
	totals.first += int(winner == int(game.s.first))
	totals.turns += int(game.s.turn_no)
	var blood: Dictionary = totals.get("blood", {})
	if not blood.is_empty():
		blood.turns.append(int(game.s.teams[int(game.s.first)].turns))
	totals.fatigue += int(game.s.seats.any(func(seat): return int(seat.fatigue) > 0))
	var deck := [{}, {}]
	for seat in 4:
		var team := Game.team_of(seat)
		for id in decks[seat]:
			var base := Cards.base_of(id)
			if constructed:
				deck[team][base] = true
			# A5 は全方式の実枚数。固定の山を除くのは A4 だけ。
			if bundles.has(stats[base].bundle):
				_record(bundles[stats[base].bundle], team == winner)
	var played := [{}, {}]
	var seen := {}
	var commands := {}  # この手番、号令の対象になった uid → 号令を出した人の相方
	var hidden := {}  # 伏せて出した uid → チーム。play.cid は元の札名を隠した "_down"。
	for event in game.events:
		match event.t:
			"pay":
				if not blood.is_empty():
					blood.payments += 1
					blood.paid_life += int(event.n)
			"turn":
				commands.clear()
			"summon":
				if event.cid == "_down":
					hidden[event.uid] = event.team
			"flip", "reveal", "bounce":
				if hidden.has(event.uid):
					played[hidden[event.uid]][Cards.base_of(event.cid)] = true
					hidden.erase(event.uid)
			"kwfx":
				if event.get("kw", "") == "gift":
					seen.gift = true
			"attack":
				if commands.has(event.uid):
					seen.attacked = true
					if commands[event.uid] == event.seat:
						seen.mate_attacked = true
		if event.t != "draw" and event.t != "play":
			continue
		var base := Cards.base_of(event.cid)
		if not stats.has(base):
			continue  # 箱の外から生まれた札
		var team := Game.team_of(int(event.seat))
		if event.t == "draw":
			hand[team][base] = true
		else:
			played[team][base] = true
			if int(event.get("paid", {}).get("gift", 0)) > 0:
				seen.spent = true
			if stats[base].command:
				seen.command = true
				if int(event.target) > 0:
					seen.targeted = true
					commands[event.target] = Game.mate_of(int(event.seat))
			if stats[base].has_link:
				_record(stats[base].link, bool(event.linked))
				if not blood.is_empty():
					_record(blood.link, bool(event.linked))
				if event.linked:
					seen.link = true
	# 表にならず、倒れず、手札にも戻らなかった駒は盤に残っている。
	for uid in hidden:
		var unit := game.find_unit(int(uid))
		played[hidden[uid]][Cards.base_of(unit.flags.real)] = true
	for key in seen:
		totals.games[key] += 1
	for team in 2:
		for id in deck[team]:
			_record(stats[id].deck, team == winner)
		for id in hand[team]:
			stats[id].hand += 1
			if not blood.is_empty():
				if not blood.hand.has(id):
					blood.hand[id] = [0, 0]
				_record(blood.hand[id], team == winner)
		for id in played[team]:
			_record(stats[id].played, team == winner)
	return true


func _score_cards(full: bool) -> void:
	for id in stats:
		var row: Dictionary = stats[id]
		var enough: bool = row.played[1] >= 150
		var label := "A3 %s played=%s hand=%d %s" % [id, _rate(row.played), row.hand, Cards.get_card(id).name]
		if held.has(id) and enough:
			_line("HOLD " + label)
		else:
			_check(enough and _band(row.played, 43, 57), label)
	if full:
		for id in stats:
			var pair: Array = stats[id].deck
			var label := "A4 %s deck=%s" % [id, _rate(pair)]
			if held.has(id):
				_line("HOLD " + label)
			else:
				_check(_band(pair, 45, 55), label)
		for tb in Cards.tabas():
			var pair: Array = bundles[tb.id]
			_check(_band(pair, 45, 55), "A5 %s copies=%s %s" % [tb.id, _rate(pair), tb.name])
	var total := [0, 0]
	var count := 0
	for id in stats:
		if not stats[id].has_link:
			continue
		var pair: Array = stats[id].link
		count += 1
		total[0] += pair[0]
		total[1] += pair[1]
		_check(_band(pair, 30, 100), "A6 %s linked=%s" % [id, _rate(pair)])
	if count > 0:
		_check(_band(total, 55, 100), "A6 all linked=%s cards=%d" % [_rate(total), count])
	else:
		_line("INFO A6 no link cards")


func _test_pools() -> void:
	# 箱が増えても本物の検査と同じ判定になるよう、全試合の後に同じ Godot で順番に実行。
	var output := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/test_pools.gd"], output, true)
	var result := ""
	var log := "\n".join(output)
	for line in log.split("\n", false):
		if line.begins_with("TEST pools "):
			result = line.strip_edges()
		elif line.begins_with("FAIL ") or "ERROR:" in line:
			_line("TEST_LOG " + line)
	_check(code == 0 and result.ends_with(" fail=0") and "ERROR:" not in log, "A7 %s exit=%d" % [result, code])


func _record(pair: Array, success: bool) -> void:
	pair[0] += int(success)
	pair[1] += 1


func _band(pair: Array, low: int, high: int) -> bool:
	return pair[1] > 0 and pair[0] * 100 >= low * pair[1] and pair[0] * 100 <= high * pair[1]


func _rate(pair: Array) -> String:
	if pair[1] == 0:
		return "—(0/0)"
	return "%.3f%%(%d/%d)" % [100.0 * pair[0] / pair[1], pair[0], pair[1]]


func _check(ok: bool, label: String) -> void:
	passed += int(ok)
	failed += int(not ok)
	_line(("PASS " if ok else "FAIL ") + label)


func _line(line: String) -> void:
	lines.append(line)
	print(line)


func _save(path: String) -> bool:
	var dest := path if path.is_absolute_path() else "res://" + path
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dest.get_base_dir())) != OK:
		return false
	var file := FileAccess.open(dest, FileAccess.WRITE)
	if file == null or not file.store_line("\n".join(lines)):
		return false
	file.close()
	return true


func _error(message: String) -> void:
	printerr("POOL_EVAL: " + message)
	quit(1)
