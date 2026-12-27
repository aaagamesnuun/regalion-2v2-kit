extends SceneTree
## 目（src/tag/bot_eye.gd）が、Node の目（eye.mjs）と同じ数を出すかの確かめ。eye_check.mjs が動かす。
##   godot --headless -s tools/botlab/eye_check.gd -- --eye=<eye.bin> --patterns=night_k,v040 --games=3
const Game = preload("res://src/tag/game.gd")
const Cards = preload("res://src/tag/cards.gd")
const Bot = preload("res://src/tag/bot.gd")
const Eye = preload("res://src/tag/bot_eye.gd")
const Patterns = preload("res://src/tag/patterns.gd")


func _init() -> void:
	var o := {"eye": "res://src/tag/eye.bin", "patterns": "night_k", "games": "2"}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		o[kv[0]] = kv[1]
	Eye.path = o.eye
	var used := 0
	var n := 0
	for pat in String(o.patterns).split(","):
		var over: Dictionary = Patterns.apply(pat, "preset")
		var eye = Eye.of(Cards.pool_id())
		var ps := Cards.presets()
		for i in int(o.games):
			var g = Game.new()
			g.log_on = false
			g.setup(777 + i + 7919, range(4).map(func(c): return ps[(c % 2) % ps.size()]), over)
			var turns := 0
			while not bool(g.s.over) and turns < 200:
				turns += 1
				var t := int(g.s.turn_team)
				for _k in 60:
					var t0 := Time.get_ticks_usec()
					var x: float = eye.value(g, t, false)
					var y: float = eye.value(g, t, true)
					var m: Dictionary = eye.move(g, t)
					used += Time.get_ticks_usec() - t0
					n += 1
					print("EYE %s %d %d %.3f %.3f %s" % [pat, i, turns, x, y, "-" if m.is_empty() else "%s%d" % [m.k, int(m.get("target", 0))]])
					var a := Bot.best(g, [t * 2, t * 2 + 1])
					if a.is_empty() or not Bot.apply(g, a):
						break
					Bot.settle(g)
				if not bool(g.s.over):
					g.end_turn()
	print("EYETIME %d 回 1回（盤2つ＋1手選ぶ） %.2f ms" % [n, used / 1000.0 / maxi(1, n)])
	quit()
