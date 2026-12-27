extends RefCounted
## キーワード・条件・効果の拡張モジュールの一覧。足すときは1モジュール1行（先頭の core は動かさない）。
## 書き方は docs/HOWTO.md・docs/KEYWORDS.md と src/tag/ext/_template.gd。

const LIST := [
	preload("ext/blood.gd"),
	preload("ext/tide.gd"),
	preload("ext/omen.gd"),
	preload("ext/core.gd"),
	preload("ext/order.gd"),
	# --- order（この行を自分の1行に置きかえる。ほかの行は触らない）
	#
	preload("ext/purse.gd"),
	#
	preload("ext/clash.gd"),
	#
	preload("ext/edge.gd"),
	#
	preload("ext/time.gd"),
	#
	# --- polish（この行を自分の1行に置きかえる。ほかの行は触らない）
	#
	# --- duo（この行を自分の1行に置きかえる。ほかの行は触らない）
	#
	preload("ext/secret.gd"),
	#
	preload("ext/bond.gd"),
	#
	preload("ext/encore.gd"),
	preload("ext/hue.gd"),
	# --- 五夜の箱 a〜e（design/sets/README.md）
	preload("ext/crown.gd"),
	preload("ext/fair.gd"),
	preload("ext/feast.gd"),
	preload("ext/ride.gd"),
	preload("ext/night.gd"),
	preload("ext/night_bot.gd"),
	preload("ext/mitori.gd"),
	preload("ext/mitori_bot.gd"),
]
