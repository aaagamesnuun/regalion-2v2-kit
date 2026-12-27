extends RefCounted
## 箱（札の組）の一覧。足すときは1箱1行（合流でぶつからないよう、行の順は問わない。先頭は既定の箱のまま）。
## 箱の書き方は docs/HOWTO.md・docs/KEYWORDS.md。

const LIST := [
	preload("pools/v040.gd"),
	preload("pools/_probe.gd"),
	preload("pools/_probe2.gd"),
	preload("pools/order.gd"),
	#
	preload("pools/purse.gd"),
	#
	preload("pools/clash.gd"),
	#
	preload("pools/edge.gd"),
	#
	preload("pools/time.gd"),
	#
	preload("pools/polish.gd"),
	#
	# --- duo（この行を自分の1行に置きかえる。ほかの行は触らない）
	#
	preload("pools/secret.gd"),
	#
	preload("pools/bond.gd"),
	#
	preload("pools/encore.gd"),
	preload("pools/hue.gd"),
	# 五夜の箱（a〜e・各150種。原稿 design/sets/*.txt から tools/sets_build.py が書き出す）
	preload("pools/night_a.gd"),
	preload("pools/night_b.gd"),
	preload("pools/night_c.gd"),
	preload("pools/night_d.gd"),
	preload("pools/night_e.gd"),
	# 看取られた太陽（五夜とは別の、1箱だけの世界。150種。設計 design/mitori/、原稿 design/sets/m.txt と flavor_m.txt）
	preload("pools/night_m.gd"),
	preload("pools/night_k.gd"),
	preload("pools/night_u.gd"),
	preload("pools/night_s.gd"),
	# >>> boxes（tools/box.py が書く。手で直さない）
	preload("pools/box_mihon.gd"),
	preload("pools/box_tameshi.gd"),
	# <<< boxes
]
