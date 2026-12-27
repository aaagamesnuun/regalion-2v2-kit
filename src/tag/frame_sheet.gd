extends Node2D
## 枠を並べて見る紙（撮影用。引数 --fcards=札の id,… で出る。枠は --frame=）。同じ札を、開いた札・閉じた札で並べる。
## --fcards=札の id（コンマ区切り）で札を替える。--ftilt=x,y で開いた札を傾ける。
const BuildView = preload("res://src/tag/build_view.gd")

var table


func setup(t, ids: Array, tilt: Vector2) -> void:
	table = t
	z_index = 1000
	if ids == ["all"]:      # 検算：いまの箱の全部の札を、開いた札（340）と見本（280）の幅で1回ずつ描き、効果が欄に入らない札を書き出す
		var f = t.look.cur_frame()
		for id in t.Cards.all_ids():
			for w in [t.look.open_w(), 280.0]:
				var c = _card(String(id), "hand", w)
				c.set_open(true)
				c.set_art_sides(false)
				c.redraw()
		await get_tree().create_timer(1.0).timeout
		print("FCHECK %s,%s,%d drawn=%d over=%s" % [f.at_name(), f.at_stat(), f.body_size(), f.drawn, f.overs])
		get_tree().quit()
		return
	var n := ids.size()
	var ow: float = t.look.open_w()
	for i in mini(n, 5):
		var a = _card(ids[i], "hand", ow)
		a.set_open(true)
		a.position = Vector2(200 + i * (ow + 24.0), 300)
		a.set_meta("trigs", _trigs(ids[i], i % 2 == 0))
		a.set_art_sides(i == 0)      # 生の3Dは同時に1枚だけ
		a.set_tilt(tilt)
		a.redraw()
		if i == 0:
			if t.fact_arg > 0.0:
				get_tree().create_timer(t.fact_arg).timeout.connect(func(): print("ACT ", a.art.act()))
			get_tree().create_timer(1.2).timeout.connect(a.redraw)      # Web：記録の一覧が届いてから、もう一度頼む
	for i in mini(n, 10):
		var b = _card(ids[i], "hand", 184.0)
		b.cover = 8.0 if i < 5 else 50.0
		b.position = Vector2(110 + i * (176.0 if i < 5 else 172.0), 760)
		b.set_meta("trigs", _trigs(ids[i], i % 2 == 0))
		b.redraw()


func _trigs(id: String, on: bool) -> Array:
	var out: Array = []
	for t in table.Cards.trigs_of(table.Cards.get_card(id)):
		out.append([t, on])
	return out


func _card(id: String, mode: String, w: float):
	var a = BuildView.BCard.new()
	add_child(a)
	a.setup(table, id, mode, w)
	a.apply_look()
	a.set_art_play(table.art_live)
	return a


func _draw() -> void:
	draw_rect(Rect2(0, 0, 2400, 1400), table.look.INK)
