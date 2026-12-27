extends RefCounted
## 内緒の言葉（W3）：伏せ（morph）と耳打ち（whisper・op peek）。
## 伏せて出す・表にする・裏のまま倒れたときの知らせ（g.play の opts.down・g.flip・_reap）はルールの芯（game.gd）にある。ここは言葉と耳打ち。
## 伏せた駒は u.cid＝"_down"（2/2・能力なし）、表の札は u.flags.real。

func kw_defs() -> Dictionary:
	return {
		"morph": {"name": "伏せ", "desc": "裏向きで出せる（2ゴールド・2/2・能力なし）。自分の手番に、もとのコストを払うと表になる。", "mark": "伏",
			"down": true, "value": 0.5},
		"whisper": {"name": "耳打ち", "desc": "出たとき、相方の手札を見る。", "mark": "耳", "value": 0.3},
	}


func words() -> Dictionary:
	return {"ops": ["peek"], "targets": ["enemy", "newest_enemy"]}


## newest_enemy（内緒の箱 s39）：生きている敵の駒のうち uid が最大の1体（＝最後に出た駒。裏・トークンも含む。王は含めない）。いなければ空。
## 表返しでは uid は変わらず、手札に戻って出直すと新しくなる。席の並び（オンラインの perm）に関係なく同じ駒になる。
func targets(g, who: String, seat: int, _self_uid: int, _picked: int):
	if who != "newest_enemy":
		return null
	var top := 0
	for u in g.board(1 - int(seat) / 2):
		if int(u.hp) > 0 and int(u.uid) > top:
			top = int(u.uid)
	return [top] if top > 0 else []


func summoned(g, u: Dictionary, _c: Dictionary) -> void:
	# 奪われて出た・表になった、のときは「出たとき」ではない（g.no_enter）
	if (u.kw as Array).has("whisper") and not bool(g.no_enter):
		_peek(g, int(u.owner), "mate", 1)


## 耳打ち：["peek", "mate"]＝相方の手札を見る／["peek", "enemy", n]＝敵の手札から無作為に n 枚。
## ルールの状態は変えない（乱数だけ進む）。出来事を、その席にだけ見せる（画面の仕事）。
func op(g, o: Array, seat: int, _self_uid: int, _picked: int) -> bool:
	if String(o[0]) != "peek":
		return false
	_peek(g, seat, String(o[1]), int(o[2]) if o.size() > 2 else 1)
	return true


func _peek(g, seat: int, who: String, n: int) -> void:
	if who == "mate":
		var mate := seat ^ 1
		g._ev({"t": "peek", "seat": seat, "of": mate, "cards": (g.s.seats[mate].hand as Array).duplicate()})
		return
	# 敵の二人の手札を、共通の並び（席の番号の小さい順・手札の順）にして無作為に引く
	var foe := 1 if seat < 2 else 0
	var pool: Array = []
	for c in 4:
		var i := int(g._perm[c])
		if (1 if i >= 2 else 0) != foe:
			continue
		for cid in g.s.seats[i].hand:
			pool.append([i, String(cid)])
	var got: Array = []
	for _k in mini(n, pool.size()):
		var j: int = g._rand(pool.size())
		got.append(pool[j])
		pool.remove_at(j)
	for x in got:
		g._ev({"t": "peek", "seat": seat, "of": int(x[0]), "cards": [x[1]]})


# ---------------------------------------------------------------- 画面の手がかり（W5。表示だけ・状態を変えない）
func mate_say(g, seat: int, _next: Dictionary) -> String:
	var CardsX = preload("../cards.gd")
	var team := 0 if seat < 2 else 1
	var mana: int = g.mana_for(seat)
	for u in g.board(team):
		if int(u.owner) != seat or String(u.cid) != "_down":
			continue
		var cost := int(CardsX.get_card(String(u.flags.get("real", ""))).get("cost", 99))
		if cost <= mana:
			return "%dゴールド使って、表にする。" % cost
		if cost <= int(g.s.teams[team].mana_max):
			return "次は%dゴールド残して。" % cost
	if mana >= 2:
		for cid in g.s.seats[seat].hand:
			var c: Dictionary = CardsX.get_card(String(cid))
			if bool(c.get("down_ok", false)) or String(c.kind) == "t":
				return "2ゴールドだけ使わせて。"
	return ""
