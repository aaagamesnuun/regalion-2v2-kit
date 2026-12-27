extends SceneTree
## 変換の答え合わせ（check.mjs が呼ぶ）：同じ種の試合を進め、1手ごとの手・状態の指紋を1行で出す。画面なし。
##   godot --headless --path . --script res://tools/gd2js/godot/trace.gd -- --jobs=v040/preset/old/old/1,night_k/swap/yomi/yomi/2
##   --dump=<手の番号>  jobs の最初の試合の、その手のあとの状態を JSON で丸ごと出す（食い違いを調べるとき。--game は二番勝負の何戦目か）
## 進め方は tools/bench.gd の play・_turn と同じ（決まりは作り方まで渡して取る）。JS 側は play.mjs。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Yomi = preload("res://src/tag/bot_yomi.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const Build = preload("res://src/tag/build.gd")
const Series = preload("res://src/tag/series.gd")
const Swap = preload("res://src/tag/swap.gd")
const Bench = preload("res://tools/bench.gd")
const Charm = preload("res://src/tag/charm.gd")

var moves: Array = []
var dump := -1
var dump_game := 0
var seen_events := 0


func _init() -> void:
	var jobs: PackedStringArray = []
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		match kv[0]:
			"jobs": jobs = kv[1].split(",")
			"dump": dump = int(kv[1])
			"game": dump_game = int(kv[1])
	for j in jobs:
		var p := j.split("/")
		run(j, p[0], p[1], [p[2], p[3]], int(p[4]))
	quit(0)


func run(job: String, pattern: String, build: String, brains: Array, sd: int) -> void:
	var over: Dictionary = Patterns.apply(pattern, build)      # 作り方ごとの決まり（BUILD_RULES）も入れる
	var ch := Charm.default_mode(pattern) if build == "swap" else 0      # チャームのある箱は、ボットが開けて選んだ2つも持って打つ（play.mjs の plan と同じ）
	var made: Dictionary = Swap.quick_table(sd, {"bot_trade": true, "colors": Build.colors_of("swap", over), "charm": ch}) if ch > 0 else {}
	var decks: Array = made.decks if ch > 0 else decks_of(sd, build, over)
	if build == "swap":
		var pr: Array = Series.pairings_two()
		for i in 2:
			var ts: Array = pr[i].teams
			var who: Array = [ts[0][0], ts[0][1], ts[1][0], ts[1][1]]
			var o := over
			if ch > 0:
				o = over.duplicate()
				o["charm"] = who.map(func(q): return made.charms[q])
			play(job, i, sd + 7919 + i * 31, who.map(func(q): return decks[q]), o, i + 1, brains)
	else:
		play(job, 0, sd + 7919, decks, over, 0, brains)


func decks_of(sd: int, build: String, over: Dictionary) -> Array:
	match build:
		"preset":
			var ps := Cards.presets()
			return range(4).map(func(c): return Cards.deck(String(ps[(c % 2) % ps.size()])))
		"swap":
			return Swap.quick_swap(sd, {"bot_trade": true, "colors": Build.colors_of("swap", over)})
		"any":
			return Bench.any_decks(sd)
	return Build.quick(sd, build, {"colors": Build.colors_of(build, over)})


func mind(brain: String):
	match brain:
		"yomi": return Yomi.new()
		"max": return load("res://src/tag/bot_max.gd").new()
	return null


func play(job: String, nth: int, sd: int, decks: Array, over: Dictionary, series_game: int, brains: Array) -> void:
	moves = []
	seen_events = 0
	var g := Game.new()
	g.setup(sd, decks, over)
	g.s["series_game"] = series_game
	see("setup", {}, g, nth)
	var minds := [mind(brains[0]), mind(brains[1])]
	var guard := 0
	while not bool(g.s.over) and guard < 200:
		guard += 1
		_turn(g, int(g.s.turn_team), minds[int(g.s.turn_team)], nth)
	var out := {"w": int(g.s.winner), "f": int(g.s.first), "t": int(g.s.turn_no) if bool(g.s.over) else 0,
		"fat": int(g.s.seats.any(func(st): return int(st.fatigue) > 0)), "life": 0}
	if int(g.s.winner) >= 0:
		out.life = int(g.s.teams[int(g.s.winner)].life)
	if dump < 0:
		print("GD2JS " + JSON.stringify({"job": job, "game": nth, "decks": str(decks.hash()), "out": out, "moves": moves}))


func _turn(g, team: int, m, nth: int) -> void:
	var seats := [team * 2, team * 2 + 1]
	if m != null:
		m.forget()
	for _n in 60:
		var act: Dictionary = m.best(g, seats) if m != null else Bot.best(g, seats)
		if act.is_empty():
			break
		if not Bot.apply(g, act):
			see("bad", act, g, nth)
			break
		Bot.settle(g)
		see("act", act, g, nth)
	if bool(g.s.over):
		return
	g.end_turn()
	see("end", {}, g, nth)


## 1手ぶん：[種類, 手（読む用）, 手の指紋, 状態の指紋（型と順も見る）, 状態の JSON の md5, 出来事の指紋, いま選べる手の指紋]
func see(kind: String, act: Dictionary, g, nth: int) -> void:
	var evs: Array = g.events.slice(seen_events)
	seen_events = g.events.size()
	if dump >= 0:
		if moves.size() == dump and nth == dump_game:
			print("GD2JS " + JSON.stringify({"kind": kind, "act": act, "s": g.s, "events": evs, "can": can(g)}, "", false, true))
		moves.append(0)
		return
	moves.append([kind, JSON.stringify(act), str([act].hash()), str(g.s.hash()), JSON.stringify(g.s).md5_text(), str(evs.hash()), str(can(g).hash())])


func can(g) -> Array:
	var out: Array = []
	if not bool(g.s.over):
		for seat in 4:
			out.append(Bot.actions(g, seat))
	return out
