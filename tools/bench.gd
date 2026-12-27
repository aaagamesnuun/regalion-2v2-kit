extends SceneTree
## 箱の測定：ボットどうしで遊ばせて、先攻・長さ・山切れ・色・札ごとの勝ち負けを1試行1行で出す（画面なし）。
## まとめて回すのは gk sim（sim.json）、読むのは node tools/health.mjs。ほかの PC にも手伝ってもらえる（--pcs all）。
##   gk sim run --set pattern=hue brain=old,yomi --seeds 300 --pcs all
##   godot --headless --path . --script res://tools/bench.gd -- --pattern=hue --brain=yomi --seed-from=1 --seed-count=3
## pattern＝箱とルール（patterns.gd）／build＝山の作り方（swap は二番勝負＝1試行で2試合。any はくじ引きの山で、どの札も同じくらい出る）
## brain＝old いまのボット・yomi 手番をまるごと読むボット（両チームとも）・vs 読むボット 対 いまのボット（席を入れ替えて2試合）
## ほかの名前（life・draw_mode・second_coin…）は、その試合のルールの上書き（Game.CFG）。
## tools/sim.gd と同じ種なら同じ山・同じ試合になる（構築の種＝seed、対戦の種＝seed＋7919、二番勝負の2戦目はさらに＋31）。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Yomi = preload("res://src/tag/bot_yomi.gd")
const Max = preload("res://src/tag/bot_max.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const Build = preload("res://src/tag/build.gd")
const Series = preload("res://src/tag/series.gd")
const Swap = preload("res://src/tag/swap.gd")

var hand_left := 0
var mana_left := 0
var ends := 0


func _init() -> void:
	var a := {"pattern": "v040", "build": "", "brain": "old"}
	var from := 1
	var count := 10
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"seed-from": from = int(kv[1])
			"seed-count": count = int(kv[1])
			"params":
				var p = JSON.parse_string(kv[1])
				if p is Dictionary:
					a.merge(p, true)
			_: a[kv[0]] = kv[1]
	if not Patterns.ids().has(String(a.pattern)):
		printerr("BENCH: unknown pattern ", a.pattern)
		quit(1)
		return
	if not ["old", "yomi", "max", "vs"].has(String(a.brain)):
		printerr("BENCH: unknown brain ", a.brain)
		quit(1)
		return
	Patterns.apply(String(a.pattern))
	var build := String(a.build)
	if build == "":
		build = "swap" if Patterns.builds_of(String(a.pattern)).has("swap") else "preset"
	var over: Dictionary = Patterns.apply(String(a.pattern), build)      # 作り方ごとの決まり（BUILD_RULES）も入れる
	for k in a:
		if Game.CFG.has(k):
			over[k] = String(a[k]) if Game.CFG[k] is String else int(a[k])
	for i in count:
		var r := trial(from + i, build, String(a.brain), over)
		r["seed"] = from + i
		print("GKSIM " + JSON.stringify(r))
	quit(0)


func trial(sd: int, build: String, brain: String, over: Dictionary) -> Dictionary:
	hand_left = 0
	mana_left = 0
	ends = 0
	var decks := decks_of(sd, build, over)
	if decks.size() != 4:
		return {"ok": false, "error": "山が組み上がらない（%s）" % build}
	var games: Array = []
	if brain == "vs":
		for side in 2:
			games.append(play(sd + 7919, decks, over, 0, "yomi" if side == 0 else "old", "old" if side == 0 else "yomi"))
	elif build == "swap":
		var pr: Array = Series.pairings_two()
		for i in 2:
			var ts: Array = pr[i].teams
			var who: Array = [ts[0][0], ts[0][1], ts[1][0], ts[1][1]]
			games.append(play(sd + 7919 + i * 31, who.map(func(p): return decks[p]), over, i + 1, brain, brain))
	else:
		games.append(play(sd + 7919, decks, over, 0, brain, brain))
	var m := {"first": 0.0, "turns": 0.0, "fatigue": 0.0, "margin": 0.0}
	var n := 0
	for i in games.size():
		var g: Dictionary = games[i]
		if g.t == 0:
			return {"ok": false, "error": "終わらない試合"}
		m.turns += g.t / 2.0 / games.size()
		m.fatigue += float(g.fat) / games.size()
		if int(g.w) < 0:
			continue
		n += 1
		m.first += float(int(g.w) == int(g.f))
		m.margin += float(g.life)
		if brain == "vs":
			m["strong"] = float(m.get("strong", 0.0)) + float(int(g.w) == i)
	for k in ["first", "margin", "strong"]:
		if m.has(k):
			if n > 0:
				m[k] = float(m[k]) / n
			else:
				m.erase(k)
	m["hand"] = hand_left / 2.0 / maxi(1, ends)
	m["mana"] = float(mana_left) / maxi(1, ends)
	return {"metrics": m, "raw": {"games": games}}


## 1試合。戻り値 {w 勝ったチーム, f 先攻, t 手番の数, fat 山切れ, life 残りライフ, cols 席ごとの山の色, seen チームごとの引いた札, cast チームごとの出した札}
func play(sd: int, decks: Array, over: Dictionary, series_game: int, brain0: String, brain1: String) -> Dictionary:
	var g := Game.new()
	g.setup(sd, decks, over)
	g.s["series_game"] = series_game
	var minds := [_mind(brain0), _mind(brain1)]
	var guard := 0
	while not bool(g.s.over) and guard < 200:
		guard += 1
		_turn(g, int(g.s.turn_team), minds[int(g.s.turn_team)])
	var out := {"w": int(g.s.winner), "f": int(g.s.first), "t": int(g.s.turn_no) if bool(g.s.over) else 0,
		"fat": int(g.s.seats.any(func(st): return int(st.fatigue) > 0)), "life": 0, "cols": [], "seen": [], "cast": []}
	if int(g.s.winner) >= 0:
		out.life = int(g.s.teams[int(g.s.winner)].life)
	for p in 4:
		out.cols.append("".join(Cards.colors_in(decks[p] if decks[p] is Array else Cards.deck(String(decks[p])))))
	for t in 2:
		var seen := {}
		for p in [t * 2, t * 2 + 1]:
			var left: Array = (g.s.seats[p].deck as Array).duplicate()
			for cid in (decks[p] if decks[p] is Array else Cards.deck(String(decks[p]))):
				var at := left.find(cid)
				if at >= 0:
					left.remove_at(at)
				else:
					seen[Cards.base_of(String(cid))] = true
		out.seen.append(" ".join(seen.keys()))
	var cast := [{}, {}]
	for ev in g.events:
		if String(ev.t) == "play" and String(ev.cid) != "_down":
			cast[Game.team_of(int(ev.seat))][Cards.base_of(String(ev.cid))] = true
	for t in 2:
		out.cast.append(" ".join(cast[t].keys()))
	return out


func _mind(brain: String):
	return Yomi.new() if brain == "yomi" else (Max.new() if brain == "max" else null)


func _turn(g: Game, team: int, mind) -> void:
	var seats := [team * 2, team * 2 + 1]
	if mind != null:
		mind.forget()
	for _n in 60:
		var act: Dictionary = mind.best(g, seats) if mind != null else Bot.best(g, seats)
		if act.is_empty() or not Bot.apply(g, act):
			break
		Bot.settle(g)
	if bool(g.s.over):
		return
	ends += 1
	mana_left += g.mana()
	for i in seats:
		hand_left += (g.s.seats[i].hand as Array).size()
		mana_left += int(g.s.seats[i].get("gift", 0)) + int(g.s.seats[i].get("pmana", 0))
	g.end_turn()


static func decks_of(sd: int, build: String, over: Dictionary) -> Array:
	match build:
		"preset":
			var ps := Cards.presets()
			return range(4).map(func(c): return Cards.deck(String(ps[(c % 2) % ps.size()])))
		"swap":
			return Swap.quick_swap(sd, {"bot_trade": true, "colors": Build.colors_of("swap", over)})
		"any":
			return any_decks(sd)
	return Build.quick(sd, build, {"colors": Build.colors_of(build, over)})


## くじ引きの山（tools/rates.gd と同じ引き方）：色を2つくじで選び、コストの形（bot_curve）どおりに20枚。
static func any_decks(sd: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = sd * 7919 + 17
	var box: Array = Cards.box()
	var want: Array = Cards.bot_curve()
	var cols := ["r", "u", "g", "p", "y"]
	var out: Array = []
	for _p in 4:
		var i := rng.randi_range(0, 4)
		var j := (i + rng.randi_range(1, 4)) % 5
		var bands := [[], [], []]
		for id in box:
			var c := Cards.color(String(id))
			if c == "" or c == cols[i] or c == cols[j]:
				var cost := int(Cards.get_card(String(id)).cost)
				bands[0 if cost <= 1 else (1 if cost <= 4 else 2)].append(String(id))
		var d: Array = []
		for b in 3:
			for _k in int(want[b]):
				if not bands[b].is_empty():
					d.append(bands[b].pop_at(rng.randi_range(0, bands[b].size() - 1)))
		out.append(d)
	return out
