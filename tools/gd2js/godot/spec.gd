extends SceneTree
## spec/*.gd を動かして、答えを1行ずつ出す（check.mjs が呼ぶ）。名前が _ul.gd で終わる物は、小数を全部の桁で出す。
##   godot --headless --path . --script res://tools/gd2js/godot/spec.gd -- --files=res://tools/gd2js/spec/numbers.gd,…


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--files="):
			for f in arg.trim_prefix("--files=").split(","):
				var s: GDScript = load(f)
				var rows = s.run() if s != null and s.can_instantiate() else null
				if not rows is Array: # 読めない・途中で止まった。ここで終えないと、窓の無いまま待ち続ける
					print("GD2JS-FAIL " + f)
					quit(1)
					return
				for row in rows:
					var v = row[1]
					print("GD2JS " + JSON.stringify([f.get_file(), row[0], typeof(v), str(v), JSON.stringify(v, "", false, f.ends_with("_ul.gd")), str([v].hash())]))
	quit(0)
