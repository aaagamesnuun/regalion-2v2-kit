extends RefCounted
## ルールB：ドラフト → 抜く → 対戦 を、ボットだけで1試合まるごと回す（シミュ・テスト用。画面は使わない）。

const GameB = preload("game_b.gd")
const Cards = preload("cards.gd")
const Draft = preload("draft.gd")
const DraftBotB = preload("draft_bot_b.gd")
const BotB = preload("bot_b.gd")
const Rng = preload("rng.gd")


## ボットだけでドラフトし、席ごとのデッキ（20枚）を返す。
static func draft_decks(n: int, rng: Rng) -> Array:
	var d := Draft.new()
	d.start(n, "d20", rng, "b")
	var total := Draft.picks_of(d.mode)
	var guard := 0
	while not d.done() and guard < 5000:
		guard += 1
		for s in n:
			if d.waiting(s) > 0:
				d.pick(s, DraftBotB.pick(d.front(s), d.picks[s], rng, total))
	var decks: Array = []
	for s in n:
		var deck: Array = (d.picks[s] as Array).duplicate()
		Draft.cut(deck, DraftBotB.cut(deck, int(d.mode.cut)), int(d.mode.cut))
		decks.append(deck)
	return decks


static func play(n: int, seed_value: int, cfg: Dictionary = {}, styles: Array = []) -> Dictionary:
	var rng := Rng.new(seed_value)
	var decks := draft_decks(n, rng)
	var first := rng.below(n)
	var g := GameB.new(cfg)
	var bots: Array = []
	for i in n:
		var st: String = styles[i] if i < styles.size() else BotB.STYLE_IDS[rng.below(3)]
		bots.append(BotB.new(i, st, seed_value))
	g.setup(decks, first, seed_value * 7919 + 13)
	var cmds := 0
	var bad := 0
	while not g.over and cmds < 8000:
		cmds += 1
		var c: Dictionary = bots[g.actor()].next(g)
		if not g.apply(c):
			bad += 1
			g.apply({"k": "pass"} if not g.pend.is_empty() else {"k": "end"})
	var orders: Array = []
	var hps: Array = []
	for p in g.players:
		orders.append(p.order)
		hps.append(p.hp)
	return {"n": n, "rounds": g.round_no, "turns": g.turns_taken, "winner": g.winner, "victim": g.victim,
		"winner_order": int(g.players[g.winner].order) if g.winner >= 0 else -1,
		"timeout": g.timeout, "stuck": cmds >= 8000, "bad": bad, "cmds": cmds, "stats": g.stats.duplicate(true),
		"decks": decks, "orders": orders, "hp": hps, "styles": bots.map(func(b): return b.style_id), "seals": g.seals.duplicate()}
