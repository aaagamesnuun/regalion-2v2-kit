extends SceneTree
## ボットどうしの直接対決。同じ種・同じ山で席を入れ替えて2戦ずつ（先攻・引きの差を打ち消す）。
## godot --headless --path . --script res://tools/arena.gd -- --pattern=v040 --n=50 --seed=1 [--width=5 --face=2 --replies=6 --reply_w=0.6 --limit=1500] [--build=draft]
## 出力：ARENA 1行（new＝bot_yomi の勝ち）。--same=1 なら両方とも今までのボット（物差しの確かめ。50% になるはず）。
const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Yomi = preload("res://src/tag/bot_yomi.gd")
const Max = preload("res://src/tag/bot_max.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const Bench = preload("res://tools/bench.gd")


func _init() -> void:
	var o := {"pattern": "v040", "n": "50", "seed": "1", "width": "10", "face": "3", "replies": "10", "reply_w": "0.6", "limit": "1500", "same": "0", "build": "preset", "new": "yomi", "foe": "old"}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2 or not o.has(kv[0]):
			printerr("ARENA: 知らない引数 ", a)
			quit(1)
			return
		o[kv[0]] = kv[1]
	if not Patterns.ids().has(o.pattern):
		printerr("ARENA: 知らないパターン ", o.pattern)
		quit(1)
		return
	var over := Patterns.apply(o.pattern, o.build)
	var win := 0
	var lose := 0
	var draw := 0
	var stuck := 0
	var both := [0, 0, 0]       # 1組2戦のうち new が勝った数
	var turns := 0
	var us := 0
	var us_max := 0
	var nt := 0
	for i in int(o.n):
		var sd := int(o.seed) + i
		var decks: Array = ["a", "b", "a", "b"]
		if o.build != "preset":
			decks = Bench.decks_of(sd, o.build, over)
		var w := 0
		for side in 2:
			var g = Game.new()
			g.log_on = false
			# 席を入れ替えても山と引きは同じ：チーム0と1の山は同じ並びの組なので、new の側だけを替える
			g.setup(sd + 7919, decks, over)
			var y = Max.new() if o.new == "max" else Yomi.new()
			if o.new != "max":      # 読むボットの設定（最強は自分の既定のまま）
				y.width = int(o.width)
				y.face = int(o.face)
				y.replies = int(o.replies)
				y.reply_w = float(o.reply_w)
				y.limit = int(o.limit)
			var rival = Yomi.new()
			var guard := 0
			while not bool(g.s.over) and guard < 200:
				guard += 1
				var t := int(g.s.turn_team)
				if t == side and o.same == "0":
					var t0 := Time.get_ticks_usec()
					y.run_turn(g, t)
					var dt := Time.get_ticks_usec() - t0
					us += dt
					us_max = maxi(us_max, dt)
					nt += 1
				elif o.foe == "yomi":
					rival.run_turn(g, t)
				else:
					Bot.run_turn(g, t)
			turns += guard
			if not bool(g.s.over):
				stuck += 1
			elif int(g.s.winner) == side:
				win += 1
				w += 1
			elif int(g.s.winner) == 1 - side:
				lose += 1
			else:
				draw += 1
		both[w] += 1
	print("ARENA new=" + o.new + " foe=" + o.foe + " pattern=%s build=%s seed=%s n=%s win=%d lose=%d draw=%d stuck=%d pairs=%s turns=%.1f ms=%.0f ms_max=%.0f nt=%d" % [
		o.pattern, o.build, o.seed, o.n, win, lose, draw, stuck, str(both), float(turns) / (2.0 * int(o.n)), us / 1000.0 / maxi(1, nt), us_max / 1000.0, nt])
	quit(0)
