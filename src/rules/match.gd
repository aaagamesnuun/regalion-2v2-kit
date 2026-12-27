extends RefCounted
## ドラフト → 抜く → 対戦 を、ボットだけで1試合まるごと回す（シミュ・テスト用。画面は使わない）。

const Game = preload("game.gd")
const Cards = preload("cards.gd")
const Draft = preload("draft.gd")
const DraftBot = preload("draft_bot.gd")
const Bot = preload("bot.gd")
const Rng = preload("rng.gd")


## ボットだけでドラフトし、席ごとのデッキを返す。
static func draft_decks(n: int, mode_name: String, rng: Rng) -> Array:
	var d := Draft.new()
	d.start(n, mode_name, rng)
	var total := Draft.picks_of(d.mode)
	var guard := 0
	while not d.done() and guard < 5000:
		guard += 1
		for s in n:
			if d.waiting(s) > 0:
				d.pick(s, DraftBot.pick(d.front(s), d.picks[s], rng, total))
	var decks: Array = []
	for s in n:
		var deck: Array = (d.picks[s] as Array).duplicate()
		Draft.cut(deck, DraftBot.cut(deck, int(d.mode.cut)), int(d.mode.cut))
		decks.append(deck)
	return decks


static func play(n: int, seed_value: int, mode_name: String = "d20", cfg: Dictionary = {}, styles: Array = []) -> Dictionary:
	var rng := Rng.new(seed_value)
	var decks := draft_decks(n, mode_name, rng)
	var first := rng.below(n)
	var g := Game.new(cfg)
	g.rec = true
	var bots: Array = []
	for i in n:
		var st: String = styles[i] if i < styles.size() else Bot.STYLE_IDS[rng.below(3)]
		bots.append(Bot.new(i, st, seed_value))
	g.setup(decks, first, seed_value * 7919 + 13)
	g.take_events()
	var cmds := 0
	var bad := 0
	var crown_at_first := -1
	while not g.over and cmds < 6000:
		cmds += 1
		var c: Dictionary = bots[g.turn].next(g)
		if not g.apply(c):
			bad += 1
			g.apply({"k": "end"})
		var ev := g.take_events()
		for b in bots:
			b.notice(ev)
	var orders: Array = []
	var hps: Array = []
	var glory: Array = []
	for p in g.players:
		orders.append(p.order)
		hps.append(p.hp)
		glory.append(p.glory)
	return {"n": n, "rounds": g.round_no, "turns": g.turns_taken, "winner": g.winner,
		"winner_order": int(g.players[g.winner].order) if g.winner >= 0 else -1,
		"glory_win": g.glory_win, "timeout": g.timeout, "stuck": cmds >= 6000, "bad": bad, "cmds": cmds,
		"stats": g.stats.duplicate(true), "decks": decks, "orders": orders, "hp": hps, "glory": glory,
		"styles": bots.map(func(b): return b.style_id)}
