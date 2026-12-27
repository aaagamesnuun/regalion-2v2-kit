extends SceneTree
## tools/sim.gd の試合条件で、箱 v040 の札の手札到達と連携を追加集計する。
## godot --headless --path . --script res://tools/pool_stats.gd -- --n=300 --seed=1 --build=sealed --out=qa/sim/pool_sealed.json

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Build = preload("res://src/tag/build.gd")
const MODES := ["preset", "sealed", "taba", "draft", "round"]
const BATTLE_SEED_OFFSET := 7919
const ROUND_SEED_STEP := 31

var summary := {"finished": 0, "draws": 0, "first_wins": 0, "turns": 0, "fatigue": 0}
var cards := {}
var bundles := {}


func _init() -> void:
	var args := {"n": "300", "seed": "1", "build": "preset", "out": ""}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2 or not args.has(kv[0]):
			_fail("unknown argument: " + arg)
			return
		args[kv[0]] = kv[1]
	var n := int(args.n)
	var seed_start := int(args.seed)
	var mode := String(args.build)
	if n < 1 or seed_start < 1 or mode not in MODES or String(args.out).is_empty():
		_fail("expected positive n and seed, a supported build mode and an output path")
		return
	if not Cards.use("v040"):
		_fail("v040 pool could not be loaded")
		return
	for id in Cards.box():
		var card := Cards.get_card(id).duplicate(true)
		card["keywords"] = card.kw.map(func(keyword): return Cards.kw_name(keyword))
		card["has_link"] = Cards.has_link(card)
		card["rate"] = Cards.rate(id)
		card["bundle"] = Cards.taba_of(id).id
		# 山・手札・使用は [勝ちチーム数, チーム数]。連携は [成立回数, 使用回数]。
		card["deck"] = [0, 0]
		card["hand"] = [0, 0]
		card["played"] = [0, 0]
		card["linked_plays"] = [0, 0]
		cards[id] = card
	for bundle in Cards.tabas():
		bundles[bundle.id] = {"name": bundle.name, "cards": bundle.cards, "record": [0, 0]}
	for seed_v in range(seed_start, seed_start + n):
		var decks := _decks(seed_v, mode)
		if decks.size() != 4:
			_fail("build did not finish: %s seed=%d" % [mode, seed_v])
			return
		var pairings := [[0, 1, 2, 3]]
		if mode == "round":
			var x := 2 + posmod(seed_v, 2)
			var y := 5 - x
			pairings.append_array([[0, x, 1, y], [0, y, 1, x]])
		for i in pairings.size():
			var lineup: Array = pairings[i].map(func(player): return decks[player])
			var battle_seed := seed_v + BATTLE_SEED_OFFSET + i * ROUND_SEED_STEP
			if not _battle(battle_seed, lineup):
				_fail("battle exceeded 200 turns: %s seed=%d" % [mode, battle_seed])
				return
	var file := FileAccess.open(String(args.out), FileAccess.WRITE)
	if file == null:
		_fail("cannot open %s: %s" % [args.out, error_string(FileAccess.get_open_error())])
		return
	var report := {"build": mode, "n": n, "seed": seed_start, "summary": summary,
		"cards": cards, "bundles": bundles}
	if not file.store_line(JSON.stringify(report, "\t", true, true)):
		_fail("cannot write %s: %s" % [args.out, error_string(file.get_error())])
		return
	file.close()
	print("POOL_STATS ok build=%s n=%d seed=%d games=%d" % [mode, n, seed_start, summary.finished])
	quit()


func _decks(seed_v: int, mode: String) -> Array:
	match mode:
		"preset":
			return [Cards.deck("a"), Cards.deck("b"), Cards.deck("a"), Cards.deck("b")]
		"taba":
			return Build.quick(seed_v, "sealed", {"themed": true})
		"round":
			return Build.quick(seed_v, "solo")
		_:
			return Build.quick(seed_v, mode)


func _battle(seed_v: int, decks: Array) -> bool:
	var game := Game.new()
	game.setup(seed_v, decks)
	var in_hand := [{}, {}]
	for seat in 4:
		for id in game.s.seats[seat].hand:
			in_hand[Game.team_of(seat)][Cards.base_of(id)] = true
	for _turn in 200:
		Bot.run_turn(game, int(game.s.turn_team))
		if bool(game.s.over):
			break
	if not bool(game.s.over):
		return false
	var winner := int(game.s.winner)
	summary.finished += 1
	summary.draws += int(winner < 0)
	summary.first_wins += int(winner == int(game.s.first))
	summary.turns += int(game.s.turn_no)
	summary.fatigue += int(game.s.seats.any(func(seat): return int(seat.fatigue) > 0))
	var in_deck := [{}, {}]
	for seat in 4:
		var team := Game.team_of(seat)
		for id in decks[seat]:
			var base := Cards.base_of(id)
			in_deck[team][base] = true
			_record(bundles[cards[base].bundle].record, team == winner)
	var in_play := [{}, {}]
	for event in game.events:
		if event.t not in ["draw", "play"]:
			continue
		var base := Cards.base_of(event.cid)
		var team := Game.team_of(int(event.seat))
		if event.t == "draw":
			in_hand[team][base] = true
		else:
			in_play[team][base] = true
			if cards[base].has_link:
				_record(cards[base].linked_plays, bool(event.linked))
	for team in 2:
		for id in in_deck[team]:
			_record(cards[id].deck, team == winner)
		for id in in_hand[team]:
			_record(cards[id].hand, team == winner)
		for id in in_play[team]:
			_record(cards[id].played, team == winner)
	return true


func _record(pair: Array, success: bool) -> void:
	pair[0] += int(success)
	pair[1] += 1


func _fail(message: String) -> void:
	printerr("POOL_STATS: " + message)
	quit(1)
