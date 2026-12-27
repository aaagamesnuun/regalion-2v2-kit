extends SceneTree
## tools/balance の Godot 側の口（画面なし）。ふだんは node tools/balance/cli.mjs が呼ぶ。Node 側の口は play.mjs（引数も出力も同じ）。
##   godot --headless --path . --script res://tools/balance/play.gd -- --pattern=<id> --build=swap --brains=yomi,yomi --seed-from=1 --seed-count=20
##   --mode=cards           箱の札とルールを1行の JSON で出す（CARDS …）
##   --mode=rate --tries=…  変更ごとに、札の文から計算した点の前と後（RATE …）
##   --tries=nk025.as=nk031|nk044;nk025.cost=2   同じ種で札を差し替えた試合も打つ（; で区切る）。as は1枠だけの入れ替え（札の強さ）
##       頭に ! を付けると両方のチーム、% はチームの二人とも、^ は箱から直して山も組み直す
##   --mix=a;b;c            種ごとにくじで入れる・入れないを決めて、片方のチームにまとめて当てる（案どうしの影響）
##   --patch=…              はじめから両方のチームに当てる／--focus=id,id 必ずだれかの山に入れる／--deep=14 上から何枚までに無ければ飛ばす
##   --seconds=50           この秒数を過ぎたら、新しい種を始めない
##   ほかの名前（life・coins…）は、その試合のルールの上書き（Game.CFG）
## 出力は1つの種につき1行： GKSIM {"seed":1,"metrics":{…},"raw":{"recs":[1試合の記録…]}}（gk sim からもそのまま回せる。tools/balance/sim.json）

const Core = preload("res://tools/balance/core.gd")
const Patterns = preload("res://src/tag/patterns.gd")


func _init() -> void:
	var a := {"pattern": "", "build": "", "brains": "old", "mode": "play", "tries": "", "mix": "", "patch": "", "focus": "", "deep": 0, "seconds": 0}
	var from := 1
	var count := 1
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
		_stop("箱（pattern）がありません：%s　あるのは %s" % [a.pattern, "・".join(Patterns.ids())])
		return
	var build := String(a.build)
	if build == "":
		build = Core.default_build(String(a.pattern))
	if not Core.BUILDS.has(build):
		_stop("山の作り方がありません：%s　あるのは %s" % [build, "・".join(Core.BUILDS)])
		return
	var over: Dictionary = Core.open_box(String(a.pattern), build, Core.rules_in(a))
	var tries: Array = _list(a.tries, ";")
	var mix: Array = _list(a.mix, ";")
	var focus: Array = _list(a.focus, ",")
	var wrong: String = Core.wrong_of(a, tries, mix, focus)
	if wrong != "":
		_stop(wrong)
		return
	match String(a.mode):
		"cards":
			print("CARDS " + JSON.stringify(Core.box_info(String(a.pattern), build, over)))
			quit(0)
			return
		"rate":
			for t in tries:
				print("RATE " + JSON.stringify(Core.rate_of(t)))
			quit(0)
			return
	var brains: Array = _list(a.brains, ",")
	if brains.size() < 2:
		brains = [brains[0] if brains.size() else "old", brains[0] if brains.size() else "old"]
	for b in brains:
		var path := "res://src/tag/bot_%s.gd" % b      # 新しいボットは、ファイルを置くだけで使える
		if String(b) != "old" and ResourceLoader.exists(path):
			Core.minds[String(b)] = load(path)
			if String(b) == "learned":
				load("res://src/tag/bot_weights.gd").ready()      # 覚えた重みを読む
		if not Core.has_brain(String(b)):
			_stop("ボットがありません：%s（%s）" % [b, path])
			return
	var job := {"build": build, "brains": brains, "tries": tries.map(func(t): return Core.side_of(t)), "mix": mix, "patch": String(a.patch), "focus": focus, "deep": int(a.deep)}
	var t0 := Time.get_ticks_msec()
	var limit := int(a.seconds) * 1000
	for i in count:
		if limit > 0 and i > 0 and Time.get_ticks_msec() - t0 > limit:
			break
		print("GKSIM " + JSON.stringify(Core.line(from + i, job, over, String(a.pattern))))
	quit(0)


func _stop(why: String) -> void:
	printerr("BALANCE: ", why)
	quit(1)


func _list(v, sep: String) -> Array:
	if v is Array:
		return v.map(func(x): return String(x))
	return Array(String(v).split(sep, false)).map(func(x): return String(x).strip_edges())
