extends SceneTree
## 札の強さを、くじ引きで組んだ山どうしの自動対戦から測る（五夜の箱。ボットが山を組むときの点の元）。
## godot --headless --path . --script res://tools/rates.gd -- --pool=night_a --n=400 --seed=1 --out=<出力.json>
## 山：人ごとに色を2つくじで選び、その2色と無色から、コストの形（Cards.bot_curve）どおりに20枚をくじで引く。
## 数える物：引いた札（最初の手札＋引いた札）ごとの [勝った試合, 試合]（チームごとに1試合）と、手札から出した回数。
## 種を変えて何本か同時に回し、python3 tools/rates_merge.py でまとめる。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const COLS := ["r", "u", "g", "p", "y"]


func _init() -> void:
	var a := {"pool": "night_a", "n": "200", "seed": "1", "out": ""}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2 and a.has(kv[0]):
			a[kv[0]] = kv[1]
	if not Cards.use(String(a.pool)):
		printerr("RATES: unknown pool " + String(a.pool))
		quit(1)
		return
	var rules := Cards.pool_rules()
	var box: Array = Cards.box()
	var want: Array = Cards.bot_curve()
	var drawn := {}
	var played := {}
	var games := 0
	var first_win := 0
	var turns := 0
	var ends := {}      # 決着した手番（片側の何手番目か）→ 試合数
	for i in int(a.n):
		var sd := int(a.seed) + i
		var rng := RandomNumberGenerator.new()
		rng.seed = sd * 7919 + 17
		var decks: Array = []
		for p in 4:
			decks.append(_deck(rng, box, want))
		var g := Game.new()
		g.setup(sd, decks, rules)
		var guard := 0
		while not bool(g.s.over) and guard < 120:
			Bot.run_turn(g, int(g.s.turn_team))
			guard += 1
		if not bool(g.s.over) or int(g.s.winner) < 0:
			continue
		games += 1
		turns += int(g.s.turn_no)
		var last := str(ceili(float(g.s.turn_no) / 2.0))
		ends[last] = int(ends.get(last, 0)) + 1
		first_win += int(int(g.s.winner) == int(g.s.first))
		for t in 2:
			var won := int(int(g.s.winner) == t)
			var seen := {}
			for p in [t * 2, t * 2 + 1]:
				var left: Array = (g.s.seats[p].deck as Array).duplicate()
				for cid in decks[p]:
					var at := left.find(cid)
					if at >= 0:
						left.remove_at(at)
					else:
						seen[cid] = true
			for cid in seen:
				var e: Array = drawn.get(cid, [0, 0])
				drawn[cid] = [int(e[0]) + won, int(e[1]) + 1]
		for ev in g.events:
			if String(ev.t) == "play" and Cards.rarity(String(ev.cid)) != "":
				played[String(ev.cid)] = int(played.get(String(ev.cid), 0)) + 1
	var out := {"pool": a.pool, "games": games, "first": first_win, "turns": turns, "ends": ends, "drawn": drawn, "played": played}
	if String(a.out) != "":
		var f := FileAccess.open(String(a.out), FileAccess.WRITE)
		f.store_string(JSON.stringify(out))
		f.close()
	print("RATES %s 試合 %d 先攻 %.1f%% 片側 %.1f 手番" % [a.pool, games, 100.0 * first_win / maxi(1, games), float(turns) / maxi(1, games) / 2.0])
	quit()


static func _band(cid: String) -> int:
	var c := int(Cards.get_card(cid).cost)
	return 0 if c <= 1 else (1 if c <= 4 else 2)


static func _deck(rng: RandomNumberGenerator, box: Array, want: Array) -> Array:
	var i := rng.randi_range(0, 4)
	var j := (i + rng.randi_range(1, 4)) % 5
	var bands := [[], [], []]
	for id in box:
		var c := Cards.color(String(id))
		if c == "" or c == COLS[i] or c == COLS[j]:
			bands[_band(String(id))].append(String(id))
	var out: Array = []
	for b in 3:
		for _k in int(want[b]):
			out.append(bands[b].pop_at(rng.randi_range(0, bands[b].size() - 1)))
	return out
