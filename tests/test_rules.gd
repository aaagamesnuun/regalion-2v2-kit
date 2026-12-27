extends SceneTree

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Table = preload("res://src/tag/table.gd")
const Suite = preload("res://tests/suite.gd")
const PERMS := [[0, 1, 2, 3], [1, 0, 3, 2], [2, 3, 0, 1], [3, 2, 1, 0]]
const REPLAY_CARDS := ["c36", "c37", "c38", "c39", "c40", "c21", "c57"]

var suite := Suite.new()


func _init() -> void:
	_destroy()
	_sethp()
	_copy()
	_bounce()
	_mana()
	_down_mana()
	_coins()
	_sleep()
	_ready_spell()
	_negative_buff()
	_renew_tough()
	_pick_big()
	_area_targets()
	_death_chain()
	_foil_keywords()
	_replay()
	_concede()
	_draw_alt()
	quit(suite.finish("rules"))


func _game() -> Game:
	var g := Game.new()
	g.setup(1)
	g.s.turn_team = 0
	g.s.teams[0].mana = 20
	return g


func _play(g: Game, cid: String, target: int = 0, seat: int = 0) -> bool:
	g.s.seats[seat].hand = [cid]
	return g.play(seat, 0, target)


func _stats(g: Game, uid: int) -> Array:
	var unit := g.find_unit(uid)
	return [] if unit.is_empty() else [unit.atk, unit.hp, unit.max_hp]


func _destroy() -> void:
	var g := _game()
	var ordinary := g._summon(2, "c60")
	var tough := g._summon(2, "b03")
	suite.check(_play(g, "c44", ordinary) and g.find_unit(ordinary).is_empty(), "destroy: ordinary unit dies")
	suite.check(_play(g, "c44", tough) and _stats(g, tough) == [2, 1, 2]
		and not bool(g.find_unit(tough).tough), "destroy: tough is spent and unit survives at 1 HP")


func _sethp() -> void:
	var g := _game()
	var target := g._summon(2, "c60")
	g._summon(3, "b04")
	g.s.seats[0].hand = ["c42"]
	suite.check(g.play_targets(0, 0).is_empty() and not g.play(0, 0, target), "pick_enemy_hurt: cannot play on unhurt units")
	suite.check(_play(g, "c43", target) and _stats(g, target) == [2, 1, 5], "sethp: only current HP changes")
	g.s.seats[0].hand = ["c42"]
	suite.check(g.play_targets(0, 0) == [target] and g.play(0, 0, target)
		and g.find_unit(target).is_empty(), "pick_enemy_hurt: only hurt enemies are valid")


func _copy() -> void:
	var g := _game()
	var own := g._summon(0, "c54")
	var mate := g._summon(1, "b10")
	g._hit_unit(g.find_unit(mate), 2)
	g.s.seats[0].hand = ["c52"]
	suite.check(g.play_targets(0, 0) == [mate] and not g.play(0, 0, own), "copy: only partner units are valid")
	suite.check(g.play(0, 0, mate) and _stats(g, int(g.s.uid)) == [3, 4, 4], "copy: uses partner attack and current HP")
	suite.check(_play(g, "c52+", mate) and _stats(g, int(g.s.uid)) == [4, 5, 5], "copy: foil adds +1/+1")
	g = _game()
	g._summon(0, "c54")
	suite.check(_play(g, "c52") and _stats(g, int(g.s.uid)) == [1, 1, 1], "copy: without a partner unit base stats remain")


func _bounce() -> void:
	var g := _game()
	var uid := g._summon(3, "c37+")
	g.s.seats[3].hand = []
	g.events.clear()
	suite.check(_play(g, "c57", uid) and g.board(1).is_empty()
		and g.s.seats[3].hand == ["c37+"] and g.events.all(func(e): return e.t != "die" and e.t != "trigger"),
		"bounce: returns foil to owner, without death effects")
	uid = g._summon(3, "c37t")
	suite.check(_play(g, "c57", uid) and g.board(1).is_empty()
		and g.s.seats[3].hand == ["c37+"], "bounce: token disappears")
	uid = g._summon(3, "c37")
	var full: Array = []
	full.resize(9)
	full.fill("c54")
	g.s.seats[3].hand = full.duplicate()
	suite.check(_play(g, "c57", uid) and g.board(1).is_empty()
		and g.s.seats[3].hand == full, "bounce: card is lost when hand is full")


func _mana() -> void:
	var g := _game()
	g.s.teams[0].mana = 2
	var cap := int(g.s.teams[0].mana_max)
	var enemy_mana := int(g.s.teams[1].mana)
	suite.check(_play(g, "c19") and g.mana() == 3, "mana: c19 adds one without paying a cost")
	suite.check(_play(g, "c55") and g.mana() == 2 and int(g.s.teams[0].mana_max) == cap
		and int(g.s.teams[1].mana) == enemy_mana, "mana: c55 costs two and adds one for this turn")


## 後攻のコイン：手札の右端に足す・乱数は進めない・どの画面でも同じ人・使うと共有マナ+1 で、札を1枚出したことになる。
func _coins() -> void:
	Cards.use("night_k")
	for sd in range(1, 9):
		for n in [1, 2]:
			var a := Game.new()
			var b := Game.new()
			var z := Game.new()
			var over := Cards.pool_rules().merged({"coins": n}, true)
			a.setup(sd, ["a", "b", "a", "b"], over)
			b.setup(sd, ["a", "b", "a", "b"], over, [2, 3, 0, 1])
			z.setup(sd, ["a", "b", "a", "b"], Cards.pool_rules().merged({"coins": 0}, true))
			var had := [0, 1, 2, 3].filter(func(i): return (a.s.seats[i].hand as Array).has(Cards.COIN))
			suite.check(had.size() == n and had.all(func(i): return Game.team_of(i) != int(a.s.first)), "coin: %d to the second team (seed %d)" % [n, sd])
			suite.check(int(a.s.rng) == int(z.s.rng), "coin: does not advance the random numbers")
			var seen := [2, 3, 0, 1]
			suite.check([0, 1, 2, 3].all(func(i): return (a.s.seats[i].hand as Array).has(Cards.COIN) == (b.s.seats[seen[i]].hand as Array).has(Cards.COIN)), "coin: same person on every screen")
			suite.check(a.mana() == 1 and int(a.s.seats[int(a.s.first) * 2].pmana) == 1, "first turn: shared 1 + own 1")
			a.end_turn()
			suite.check(a.mana() == 1 and int(a.s.seats[had[0]].pmana) == 1, "second team's first turn: shared 1 + own 1 too")
			var hi := (a.s.seats[had[0]].hand as Array).find(Cards.COIN)
			suite.check(a.play(had[0], hi) and a.mana() == 2 and int(a.s.seats[had[0]].pmana) == 1 and a.linked(Game.mate_of(had[0])), "coin: shared mana +1, counts as a played card")
	Cards.use("v040")


func _down_mana() -> void:
	Cards.use("_probe2")
	var table := Table.new()
	var g := _game()
	table.g = g
	g.s.seats[1].hand = ["a14", "a14"]
	g.s.seats[1]["gift"] = 1
	g.s.seats[1]["pmana"] = 2
	var play := {"k": "play", "seat": 1, "hi": 0, "down": true}
	suite.check(table._apply(play, true) and table.spent == [1, 0], "bot budget: own mana is outside the budget (paid 2 = gift 1 + own 1)")
	var uid := int(g.s.uid)
	var before := int(table.spent[0])
	play.erase("down")
	var morph := Cards.get_card("a14")
	var cost := int(morph.cost)
	suite.check(table._apply(play, true) and table.spent[0] == before + cost - 1, "bot budget: face-up play counts all but the own mana left (1)")
	before = int(table.spent[0])
	suite.check(table._apply({"k": "flip", "seat": 1, "uid": uid}, true) and table.spent[0] == before + cost,
		"bot budget: flipping counts full cost")

	# 倹約で残り1マナにも値がつく場面。財布の箱に試験用の伏せ札を足す。
	Cards.use("purse")
	g = _game()
	g._summon(0, "p30")
	Cards._all["a14"] = morph
	g.s.seats[1].hand = ["p21", "a14"]
	g.s.teams[0].mana = 2
	var action := Bot.best(g, [1], 2, true)
	suite.check(action.get("cid") == "a14" and bool(action.get("down", false)),
		"bot mana: skip mana spell when face-down play is already affordable")
	g.s.teams[0].mana = 1
	action = Bot.best(g, [1], 2, true)
	suite.check(action.get("cid") == "p21", "bot mana: use mana spell when it unlocks face-down play")

	Cards.use("v040")
	g = _game()
	table.g = g
	table.spent = [0, 0]
	g.s.seats[1].hand = ["c55"]
	suite.check(table._apply(play, true) and table.spent[0] == 2 and g.mana() == 19,
		"bot budget: mana gained by a card does not reduce the recorded payment")
	table.free()


func _sleep() -> void:
	var g := _game()
	var ok := _play(g, "c67")
	var uid := int(g.s.uid)
	suite.check(ok and g.attack_targets(0, uid).is_empty(), "sleep: cannot attack on summon turn")
	g.end_turn()
	g.end_turn()
	suite.check(g.attack_targets(0, uid).is_empty(), "sleep: cannot attack on next allied turn")
	g.end_turn()
	g.end_turn()
	suite.check(g.attack_targets(0, uid).has(Game.king_of(1)), "sleep: can attack on second allied turn")


func _ready_spell() -> void:
	var g := _game()
	var king := Game.king_of(1)
	var fresh := g._summon(0, "c54")
	suite.check(g.attack_targets(0, fresh).is_empty() and _play(g, "a16", fresh, 1)
		and g.attack(0, fresh, king) and not g.attack(0, fresh, king),
		"a16 current behavior: wakes a newly summoned unit for one attack")

	g = _game()
	var ready := g._summon(0, "c54")
	g._start_turn(0)
	suite.check(g.attack_targets(0, ready).has(king) and _play(g, "a16", ready, 1)
		and g.attack(0, ready, king) and g.attack(0, ready, king) and not g.attack(0, ready, king),
		"a16 current behavior: a unit already able to attack gains an attack before its first attack")

	g = _game()
	var ok := _play(g, "c67")
	var sleeper := int(g.s.uid)
	suite.check(ok and g.attack_targets(0, sleeper).is_empty() and _play(g, "a16", sleeper, 1)
		and g.attack(0, sleeper, king) and not g.attack(0, sleeper, king),
		"a16 current behavior: wakes c67 for one attack on its summon turn")
	g.end_turn()
	g.end_turn()
	suite.check(g.attack_targets(0, sleeper).is_empty(), "a16 current behavior: c67 still sleeps next allied turn")


func _negative_buff() -> void:
	var g := _game()
	var light := g._summon(2, "c54")
	var heavy := g._summon(3, "c60")
	suite.check(_play(g, "c41", light) and _stats(g, light) == [0, 3, 3]
		and _stats(g, heavy) == [2, 5, 5], "negative buff: c41 clamps the selected unit at zero")
	suite.check(_play(g, "c32") and _stats(g, light) == [0, 3, 3]
		and _stats(g, heavy) == [0, 5, 5], "negative buff: c32 clamps all enemies at zero")


func _renew_tough() -> void:
	var g := _game()
	var uid := g._summon(0, "b03")
	var unit := g.find_unit(uid)
	g._hit_unit(unit, 10)
	var spent := not bool(unit.tough) and int(unit.hp) == 1
	var renewed: bool = _play(g, "c58", uid, 1) and bool(unit.tough) and unit.kw.count("tough") == 1
	g._hit_unit(unit, 10)
	g._reap()
	suite.check(spent and renewed and _stats(g, uid) == [2, 1, 2] and not bool(unit.tough),
		"kw tough: c58 re-arms spent tough for one more lethal hit")


func _pick_big() -> void:
	var g := _game()
	g._summon(2, "c61")
	g._summon(1, "c61+")
	g.s.seats[0].hand = ["c25"]
	suite.check(g.play_targets(0, 0).is_empty() and not g.play(0, 0), "pick_enemy_big: a spell requires an eligible enemy")
	var exact := g._summon(3, "c61+")
	var bigger := g._summon(2, "c23")
	suite.check(g.play_targets(0, 0) == [exact, bigger] and g.play(0, 0, exact)
		and g.find_unit(exact).is_empty(), "pick_enemy_big: attack 5 and above are eligible")


func _area_targets() -> void:
	var g := _game()
	var others := [g._summon(0, "b10"), g._summon(1, "b10"), g._summon(2, "b10"), g._summon(3, "b10")]
	var ok := _play(g, "c21")
	suite.check(ok and _stats(g, int(g.s.uid)) == [5, 6, 6]
		and others.all(func(uid): return _stats(g, uid) == [3, 4, 6]), "other_units: c21 hits both boards except itself")
	var life := [g.s.teams[0].life, g.s.teams[1].life]
	suite.check(_play(g, "c46") and g.s.teams[0].life == life[0] - 3 and g.s.teams[1].life == life[1],
		"my_king: c46 hits the allied king")


func _death_chain() -> void:
	var g := _game()
	var lantern := g._summon(2, "c38")
	var ash := g._summon(0, "c36")
	var slime := g._summon(1, "c37")
	var life := int(g.s.teams[1].life)
	g.events.clear()
	var ok := _play(g, "c44", lantern)
	var triggers := g.events.filter(func(e): return e.t == "trigger").map(func(e): return e.cid)
	suite.check(ok and g.find_unit(ash).is_empty() and g.find_unit(slime).is_empty()
		and int(g.s.teams[1].life) == life - 1 and triggers == ["c38", "c36", "c37"],
		"death chain: c38 kills two units and both death effects fire in uid order")
	suite.check(g.board(0).any(func(u): return u.cid == "c37t" and u.owner == 1), "death summon: c37 spawns a token for its owner")
	var beetle := g._summon(3, "c39")
	suite.check(_play(g, "c44", beetle) and g.find_unit(beetle).is_empty()
		and g.board(1).filter(func(u): return u.cid == "c15t" and u.owner == 3).size() == 2,
		"death summon: c39 spawns two tokens for its owner")


func _foil_keywords() -> void:
	var g := _game()
	var guard := g._summon(2, "b04+")
	var charge := g._summon(0, "a01+")
	g._summon(3, "c54")
	suite.check(g.attack_targets(0, charge) == [guard], "foil guard: other targets are blocked")
	suite.check(g.attack(0, charge, guard), "foil charge: can attack as soon as summoned")

	g = _game()
	var poison := g._summon(0, "a02+")
	var tough := g._summon(2, "b03+")
	g._start_turn(0)
	suite.check(g.attack(0, poison, tough) and _stats(g, tough) == [3, 1, 3]
		and not bool(g.find_unit(tough).tough), "foil tough: survives lethal poison once")
	poison = g._summon(0, "a02+")
	var high_hp := g._summon(2, "c60")
	g._start_turn(0)
	suite.check(g.attack(0, poison, high_hp) and g.find_unit(high_hp).is_empty(),
		"foil poison: nonlethal attack damage still kills")

	g = _game()
	var twin := g._summon(0, "a05+")
	var fly := g._summon(0, "a06+")
	var defender := g._summon(2, "c60")
	g._start_turn(0)
	var king := Game.king_of(1)
	suite.check(g.attack(0, twin, king) and g.attack(0, twin, king)
		and not g.attack(0, twin, king), "foil twin: exactly two attacks")
	suite.check(g.attack(0, fly, defender) and _stats(g, fly) == [3, 2, 2]
		and _stats(g, defender) == [2, 2, 5], "foil fly: no retaliation when attacking")


## perm[共通の席] が卓上の席。王・チームも同じ向きに直し、駒の uid はそのまま使う。
func _digest(g: Game, perm: Array) -> Array:
	var flip := Game.team_of(int(perm[0]))
	var winner := int(g.s.winner)
	var out := [int(g.s.turn_team) ^ flip, int(g.s.turn_no), bool(g.s.over), -1 if winner < 0 else winner ^ flip]
	for seat in perm:
		out.append([g.s.seats[seat].hand.duplicate(), g.s.seats[seat].deck.size()])
	for team in 2:
		var tm: Dictionary = g.s.teams[team ^ flip]
		var units: Array = []
		for u in tm.board:
			units.append([u.uid, u.atk, u.hp, perm.find(u.owner), u.cid])
		out.append([tm.life, tm.mana, units])
	return out


func _replay() -> void:
	var covered := {"play": {}, "trigger": {}, "king": false}
	for seed in range(1, 21):
		var result := _replay_seed(seed, covered)
		suite.check(result.is_empty(), "seat permutations: seed %d %s" % [seed, result])
	for cid in ["c21", "c57"]:
		suite.check(covered.play.has(cid), "seat permutation coverage: bot played %s" % cid)
	for cid in ["c36", "c37", "c38", "c39"]:
		suite.check(covered.trigger.has(cid), "seat permutation coverage: death triggered for %s" % cid)
	suite.check(covered.king, "seat permutation coverage: bot targeted a king")


func _replay_seed(seed: int, covered: Dictionary) -> String:
	var decks: Array = []
	var box := Cards.box()
	for seat in 4:
		# 4席で異なるデッキにし、チームや相方の山を取り違えると初期状態でも検出する。
		var deck := REPLAY_CARDS + box.slice(seat * Cards.DECK_SIZE, (seat + 1) * Cards.DECK_SIZE)
		var unique := {}
		for cid in deck:
			unique[cid] = true
		decks.append(unique.keys().slice(0, Cards.DECK_SIZE))
	var games: Array[Game] = []
	for perm in PERMS:
		var local_decks := [[], [], [], []]
		for seat in 4:
			local_decks[perm[seat]] = decks[seat]
		var g := Game.new()
		g.setup(seed, local_decks, {}, perm)
		games.append(g)
	var canonical := games[0]
	for step in 1000:
		var expected := _digest(canonical, PERMS[0])
		for i in range(1, games.size()):
			var actual := _digest(games[i], PERMS[i])
			if actual != expected:
				return "step=%d perm=%s expected=%s actual=%s" % [step, str(PERMS[i]), str(expected), str(actual)]
		if bool(canonical.s.over):
			return ""
		var first_seat := int(canonical.s.turn_team) * 2
		var action := Bot.best(canonical, [first_seat, first_seat + 1])
		canonical.events.clear()
		for i in games.size():
			var g := games[i]
			if action.is_empty():
				g.end_turn()
				continue
			var perm: Array = PERMS[i]
			var local := action.duplicate()
			local.seat = perm[int(action.seat)]
			if int(local.target) < 0:
				local.target = Game.king_of((-1 - int(local.target)) ^ Game.team_of(int(perm[0])))
			if not Bot.apply(g, local):
				return "step=%d perm=%s rejected action=%s" % [step, str(perm), str(action)]
		if not action.is_empty() and int(action.target) < 0:
			covered.king = true
		for event in canonical.events:
			if event.t in ["play", "trigger"]:
				covered[event.t][event.cid] = true
	return "did not finish within 1000 actions"


## 投了（12-22）：申し出・取り消し・断り・二人そろって負け。相手の手番でも、割りこみの保留の間でも出せる。
func _concede() -> void:
	var g := Game.new()
	g.setup(5)
	suite.check(int(g.cfg.life) == 25 and int(g.s.teams[0].life) == 25, "life: default is 25")
	var g30 := Game.new()
	g30.setup(5, ["a", "b", "a", "b"], {"life": 30})
	suite.check(int(g30.s.teams[1].life) == 30, "life: over.life is used")
	var off := 1 - int(g.s.turn_team)      # 手番でないチームからも出せる
	var a := off * 2
	suite.check(g.concede(a, true) and g.conceding(a) and not bool(g.s.over), "concede: offer alone does not end")
	suite.check(not g.concede(a, true), "concede: same offer twice is no change")
	suite.check(g.concede(a, false) and not g.conceding(a), "concede: offerer cancels")
	suite.check(not g.concede(a + 1, false), "concede: nothing to decline")
	g.concede(a, true)
	suite.check(g.concede(a + 1, false) and not g.conceding(a) and not g.conceding(a + 1) and not bool(g.s.over),
		"concede: mate declines and the offer is gone")
	suite.check(not g.concede(a, true) and g.concede_wait(a), "concede: declined seat cannot offer again this turn")
	suite.check(g.concede(a + 1, true) and g.concede(a + 1, false) and not g.concede_wait(a + 1), "concede: own cancel has no wait")
	while int(g.s.turn_team) != off:
		g.end_turn()
	g.end_turn()
	g.end_turn()      # 次の味方の手番が始まった
	suite.check(int(g.s.turn_team) == off and not g.concede_wait(a), "concede: wait ends when the team's next turn starts")
	g.concede(a + 1, true)
	g.s["pend"] = {"said": {}}      # 保留の間でも通る
	suite.check(g.concede(a, true) and bool(g.s.over) and int(g.s.winner) == 1 - off and String(g.s.get("why", "")) == "concede",
		"concede: both agree and the team loses")
	var last: Dictionary = g.events.back()
	suite.check(String(last.t) == "over" and String(last.get("why", "")) == "concede", "concede: over event says why")
	suite.check(not g.concede(a + 1, false), "concede: nothing changes after the game is over")


## 引き方 alt：チームの手番の頭に引くのは1人だけ。手番ごとに交代、最初は席の若い方。最初の手札は同じ。
func _draw_alt() -> void:
	var gb := Game.new()
	gb.setup(9)
	var ga := Game.new()
	ga.setup(9, ["a", "b", "a", "b"], {"draw_mode": "alt"})
	var same := true
	for i in 4:
		same = same and gb.s.seats[i].hand == ga.s.seats[i].hand
	suite.check(same, "draw alt: opening hands are the same as both")
	var drew: Array = []
	for _turn in 6:
		var before: Array = []
		for i in 4:
			before.append((ga.s.seats[i].deck as Array).size())
		ga.end_turn()
		var t := int(ga.s.turn_team)
		var who: Array = []
		for i in 4:
			if (ga.s.seats[i].deck as Array).size() < int(before[i]):
				who.append(i)
		suite.check(who.size() == 1 and Game.team_of(int(who[0])) == t, "draw alt: one seat of the turn team draws (turn %d)" % int(ga.s.turn_no))
		drew.append(who)
	var first := int(ga.s.first)
	var second := 1 - first
	# 後攻チームは最初の手番から引く：若い席 → もう一方 → 若い席。先攻は2手番目から：若い席 → もう一方
	suite.check(drew[0] == [second * 2] and drew[2] == [second * 2 + 1] and drew[4] == [second * 2], "draw alt: second team alternates from the younger seat")
	suite.check(drew[1] == [first * 2] and drew[3] == [first * 2 + 1], "draw alt: first team alternates from the younger seat")
