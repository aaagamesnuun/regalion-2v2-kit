extends SceneTree
## 拡張の口（ext/order.gd の 先陣・締め・挟撃）と、ルールの切り替え（個人マナ・贈りマナ・前借り・持ち越し）、札の start・attack。
## godot --headless --path . --script res://tests/test_ext.gd

const Game = preload("res://src/tag/game.gd")
const Cards = preload("res://src/tag/cards.gd")
const Ext = preload("res://src/tag/ext.gd")
const Suite = preload("res://tests/suite.gd")

var suite := Suite.new()


func _init() -> void:
	Cards.use("_probe")
	_words()
	_opener()
	_closer()
	_pincer()
	_personal_mana()
	_gift()
	_debt_save()
	_board_fx()
	_nofx()
	_full_summon()
	_hooks()
	Cards.use("v040")
	_full_board()
	_first_cut()
	_fatigue_order()
	quit(suite.finish("ext"))


func _game(over: Dictionary = {}) -> Game:
	var g := Game.new()
	g.setup(1, ["a", "b", "a", "b"], over)
	g.s.turn_team = 0
	g.s.teams[0].mana = 20
	g.s.teams[0].erase("turn")
	for i in 4:
		g.s.seats[i].hand = []
		g.s.seats[i].erase("turn")
		g.s.seats[i].played = false
	return g


func _play(g: Game, cid: String, target: int = 0, seat: int = 0) -> bool:
	g.s.seats[seat].hand = [cid]
	return g.play(seat, 0, target)


func _nofx() -> void:
	Cards.get_card("a01")
	Cards._add("zz2", "試しの角笛", "k561", "s", 2, 0, 0, [], "", {"opener": [["summon", "a08t", 1]], "link": [["summon", "a08t", 1]]})
	var g := _game()
	g.s.seats[0].hand = ["zz2"]
	suite.check(g.play_targets(0, 0) == [0], "nofx: opener matches -> playable")
	_play(g, "a01")
	g.s.seats[0].hand = ["zz2"]
	suite.check(g.play_targets(0, 0) == [] and g.why_not(0, 0) == "nofx", "nofx: neither opener nor link -> not playable")
	g.s.seats[1].played = true
	suite.check(g.play_targets(0, 0) == [0], "nofx: link matches -> playable")


## 満員の盤：いま起きる効果が召集だけの呪文は出せない（連携が成立すれば出せる）。
func _full_summon() -> void:
	Cards.get_card("a01")
	Cards._add("zz3", "試しのしずく", "k561", "s", 1, 0, 0, [], "", {"on": [["summon", "a08t", 1]], "link": [["draw", "mate", 1]]})
	var g := _game()
	for i in int(g.cfg.board_max):
		g._summon(0, "a08t")
	g.s.seats[0].hand = ["zz3"]
	suite.check(g.play_targets(0, 0) == [] and g.why_not(0, 0) == "full", "full board: summon-only now -> not playable")
	g.s.seats[1].played = true
	suite.check(g.play_targets(0, 0) == [0], "full board: link draws -> playable")
	suite.check(Cards.summons(Cards.get_card("zz3")), "summons: zz3 says board max")


## 拡張の口：team_value と words() の fx。
func _hooks() -> void:
	suite.check(Ext._h.has("team_value"), "hook: team_value exists")
	var g := _game()
	suite.check(typeof(Ext.team_value(g, 0)) == TYPE_FLOAT, "hook: team_value returns a float")
	var fx := Ext.fx_keys()
	suite.check(fx.has("dawn") and fx.has("ember") and fx.has("thrift"), "words fx: dawn ember thrift named")
	suite.check(Ext._h.has("attack_note") and Ext._h.has("mate_say"), "hook: attack_note and mate_say exist")
	var u: Dictionary = g.find_unit(g._summon(0, "a01"))
	suite.check(Ext.attack_note(g, u, Game.king_of(1), true).is_empty() and Ext.mate_say(g, 1, {}) == "", "hook: no hint in the usual box")


func _words() -> void:
	suite.check(Cards.kw_name("pincer") == "挟撃" and Cards.kw_mark("pincer") == "挟", "pincer: name and mark from ext")
	suite.check(Cards.trigs_of(Cards.get_card("a03")) == ["opener"] and Cards.trig_name("closer") == "締め", "triggers: opener/closer known")
	suite.check(Cards.pool_trigs() == ["link", "opener", "closer"], "probe pool triggers")


func _opener() -> void:
	var g := _game()
	var foe := g._summon(2, "b13")         # 4/9
	suite.check(g.conds(0, "a03") == {"opener": true}, "opener: true before the team plays")
	suite.check(_play(g, "a03", foe) and int(g.find_unit(foe).hp) == 8, "opener: first card hits")
	suite.check(g.conds(1, "a03") == {"opener": false}, "opener: false for the mate after a play")
	g.s.seats[1].hand = ["a03"]
	suite.check(g.play_targets(1, 0) == [0] and g.play(1, 0, 0) and int(g.find_unit(foe).hp) == 8, "opener: second card has no pick and no hit")
	suite.check(int(g.team_turn(0).played) == 2 and int(g.seat_turn(1).played) == 1, "turn counters: team 2, seat 1")


func _closer() -> void:
	var g := _game()
	g.s.teams[0].mana = 1
	var hand0: int = g.s.seats[0].hand.size()
	suite.check(g.conds(0, "b02") == {"closer": true}, "closer: exact mana is true")
	suite.check(_play(g, "b02") and g.s.seats[0].hand.size() == hand0 + 1, "closer: draws when mana runs out exactly")
	g.s.teams[0].mana = 3
	suite.check(g.conds(0, "b02") == {"closer": false} and _play(g, "b02") and g.s.seats[0].hand.size() == 0, "closer: no draw with mana left")


func _pincer() -> void:
	var g := _game()
	var foe := g._summon(2, "b04")         # 1/4 守護
	var pin := g._summon(0, "a05")         # 挟撃 1/3
	var helper := g._summon(1, "b03")      # 2/2（相方）
	for uid in [pin, helper]:
		g.find_unit(uid).sick = false
	suite.check(g.attack(0, pin, foe) and int(g.find_unit(pin).hp) == 2, "pincer: counter without mate attack")
	var g2 := _game()
	foe = g2._summon(2, "b04")
	pin = g2._summon(0, "a05")
	helper = g2._summon(1, "b03")
	for uid in [pin, helper]:
		g2.find_unit(uid).sick = false
	g2.attack(1, helper, foe)
	var n := g2.events.size()
	suite.check(g2.attack(0, pin, foe) and int(g2.find_unit(pin).hp) == 3, "pincer: no counter after mate attacked the same foe")
	suite.check(g2.events.slice(n).any(func(e): return String(e.t) == "kwfx" and String(e.kw) == "pincer"), "pincer: kwfx event")


func _personal_mana() -> void:
	var g := Game.new()
	g.setup(1, ["a", "b", "a", "b"], {"personal_mana": 2})
	var t := int(g.s.turn_team)
	var seat := t * 2
	suite.check(int(g.s.seats[seat].pmana) == 2 and not g.s.seats[(1 - t) * 2].has("pmana"), "personal mana: only the turn team")
	suite.check(g.mana_for(seat) == g.mana() + 2, "personal mana: mana_for adds it")
	g.s.teams[t].mana = 0
	g.s.seats[seat].hand = ["a01"]
	suite.check(g.play(seat, 0, 0) and int(g.s.seats[seat].pmana) == 1 and g.mana() == 0, "personal mana: paid before team mana")
	var ev: Dictionary = g.events.filter(func(e): return String(e.t) == "play").back()
	suite.check(ev.paid == {"gift": 0, "own": 1, "team": 0}, "play event: paid")
	g.end_turn()
	g.end_turn()
	suite.check(int(g.s.seats[seat].pmana) == 2, "personal mana: refilled, not carried")


func _gift() -> void:
	var g := _game()
	g._run([["gift", "mate", 2]], 0, 0, 0)
	suite.check(int(g.s.seats[1].gift) == 2 and g.mana_for(1) == 22, "gift: mate gets it")
	g.s.teams[0].mana = 0
	suite.check(g.mana_for(0) == 0 and _play(g, "a05", 0, 1) and int(g.s.seats[1].gift) == 0, "gift: mate pays a 2-cost card with it")
	g._run([["gift", "me", 3]], 0, 0, 0)
	g.end_turn()
	suite.check(not g.s.seats[0].has("gift"), "gift: gone at the next turn")


func _debt_save() -> void:
	var g := _game()
	g.s.teams[0].turns = 3
	g._run([["debt", "", 2]], 0, 0, 0)
	g.end_turn()
	g.end_turn()
	suite.check(g.mana() == int(g.s.teams[0].mana_max) - 2, "debt: next team turn has 2 less")
	var g2 := _game()
	g2.s.teams[0].turns = 1
	g2.s.teams[0].mana = 2
	g2._run([["save", "", 3]], 0, 0, 0)
	g2.end_turn()
	g2.end_turn()
	suite.check(g2.mana() == int(g2.s.teams[0].mana_max) + 2, "save: 2 left over carried (cap 3)")
	var g3 := _game()
	g3.s.teams[0].turns = 0
	g3._run([["debt", "", 9]], 0, 0, 0)
	g3.end_turn()
	g3.end_turn()
	suite.check(g3.mana() == 0, "debt: never below 0")


func _board_fx() -> void:
	Cards.get_card("a01")
	Cards._add("zz1", "試しの灯", "k801", "m", 1, 1, 1, [], "", {"start": [["heal", "my_king", 1]], "attack": [["dmg", "enemy_king", 1]]})
	var g := _game()
	var uid := g._summon(0, "zz1")
	g.s.teams[0].life = 20
	g.end_turn()
	g.end_turn()
	suite.check(int(g.s.teams[0].life) == 21, "fx start: heals at own turn start")
	var life := int(g.s.teams[1].life)
	suite.check(g.attack(int(g.find_unit(uid).owner), uid, -2) and int(g.s.teams[1].life) == life - 2, "fx attack: 1 + attack 1 to the king")


func _full_board() -> void:
	var g := _game()
	for i in 7:
		g._summon(0, "c54")
	g.s.seats[0].hand = ["c18"]
	suite.check(g.play_targets(0, 0) == [], "full board: summon-only spell cannot be played")
	g.board(0).pop_back()
	g.s.seats[1].played = true            # 連携も乗る：4体のうち1体だけ出る
	var n := g.events.size()
	suite.check(g.play(0, 0, 0) and g.board(0).size() == 7, "full board: summons up to the free slot")
	var fz: Array = g.events.slice(n).filter(func(e): return String(e.t) == "fizzle")
	suite.check(fz.size() == 2 and int(fz[0].n) == 1 and int(fz[1].n) == 2, "full board: fizzle events count the missing ones")
	suite.check(Cards.glossary(Cards.get_card("c18"), []).any(func(e): return String(e[0]) == "場"), "glossary: board line on summon cards")


func _first_cut() -> void:
	for perm in [[0, 1, 2, 3], [2, 3, 0, 1]]:
		var g := Game.new()
		g.setup(1, ["a", "b", "a", "b"], {"first_mana_cut": [1, 0], "mana_first": 2}, perm)
		var local := 0 if int(perm[0]) < 2 else 1      # 共通のチーム0の、この画面でのチーム
		var coin := 0 if int(g.s.first) == local else 2
		if int(g.s.turn_team) != local:
			suite.check(int(g.s.teams[1 - local].mana) == 2, "first_mana_cut: other team untouched %s" % str(perm))
			g.end_turn()
		suite.check(int(g.s.teams[local].mana) == 2 + coin - 1, "first_mana_cut: common team 0 has 1 less %s" % str(perm))


func _fatigue_order() -> void:
	var seen: Array = []
	for perm in [[0, 1, 2, 3], [1, 0, 3, 2]]:
		var g := Game.new()
		g.setup(1, ["a", "b", "a", "b"], {}, perm)
		for i in 4:
			g.s.seats[i].deck = []
			g.s.seats[i].fatigue = int(perm[i])     # 共通の席 c の疲労 = c（この画面の席 perm[c] に置く）
		for i in 4:
			g.s.seats[int(perm[i])].fatigue = i
		g.events = []
		var team := 1 - int(g.s.turn_team)
		g.end_turn()
		var ns: Array = []
		for e in g.events:
			if String(e.t) == "face" and String(e.why) == "fatigue":
				ns.append(int(e.n))
		seen.append(ns)
	suite.check(seen[0] == seen[1] and seen[0].size() == 2, "fatigue: same order on every screen %s" % str(seen))
