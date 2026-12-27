extends RefCounted
## 崖っぷちの箱（design/pools/edge.md §2・§6）の言葉。
##   pact 契約（条件）・underdog 逆境（条件）・aid 救護（駒のキーワード）。
## 契約・逆境は、出す席のチームのライフを味方、もう片方を敵として、出す前の数字で1回だけ判定する（game.play が払う前に _active を取る）。
##   契約の「ライフを2払う」は札の pact の先頭の ["dmg","my_king",2]（新しい op は無い）。条件を見るだけでは払わない。
## 救護：駒への攻撃でダメージと反撃を済ませたあと（倒れた駒を片づける前）に、攻撃した駒の持ち主の相方が持つ、
##   生きている救護つきの駒を uid 順に拾い、1体ごとに u.kw から aid を外して、その持ち主の席で [["heal","my_king",2]] を1回。
##   使用済みの覚えは置かない（救護の有無は駒のキーワードだけ）。

const AID_HEAL := [["heal", "my_king", 2]]


func kw_defs() -> Dictionary:
	return {"aid": {"name": "救護", "desc": "相方の駒が次に敵の駒を攻撃したあと、味方の王を2回復してこの印を消す。", "mark": "救",
		"rate": [0.8, 0.0, 0.0]}}


func trig_defs() -> Dictionary:
	return {
		"pact": {"name": "契約", "desc": "出すとき、味方の王のライフが3以上で敵の王以上なら、ライフを2払って起きる。"},
		"underdog": {"name": "逆境", "desc": "出すとき、味方の王のライフが敵の王より少なければ起きる。"},
	}


func cond(g, name: String, seat: int, _c: Dictionary, _ctx: Dictionary) -> int:
	if name != "pact" and name != "underdog":
		return -1
	var team := 0 if seat < 2 else 1
	var me := int(g.s.teams[team].life)
	var foe := int(g.s.teams[1 - team].life)
	if name == "pact":
		return 1 if me >= 3 and me >= foe else 0
	return 1 if me < foe else 0


func after_attack(g, u: Dictionary, target: int, _killed: bool, _excess: int) -> void:
	if target <= 0:
		return     # 王への攻撃では起きない
	var mate := int(u.owner) ^ 1
	var team := 0 if mate < 2 else 1
	var list: Array = []
	for v in g.board(team):
		if int(v.owner) == mate and int(v.hp) > 0 and (v.kw as Array).has("aid"):
			list.append(v)
	if list.is_empty():
		return
	list.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	var top := int(g.cfg.life)
	for v in list:
		(v.kw as Array).erase("aid")
		var before := int(g.s.teams[team].life)
		var n := mini(top, before + 2) - before
		g._ev({"t": "kwfx", "uid": int(v.uid), "kw": "aid", "text": ("救護 ＋%d" % n) if n > 0 else "救護 満タン", "n": maxi(0, n)})
		g._run(AID_HEAL, mate, int(v.uid), 0)


## 未使用の救護の印：王が満タンなら +0.2、傷があれば +0.8、盤の情報が無ければ +0.6（使ったら印が消えるので 0）。
func unit_value(g, u: Dictionary) -> float:
	if not (u.kw as Array).has("aid"):
		return 0.0
	if g == null:
		return 0.6
	var team := 0 if int(u.owner) < 2 else 1
	return 0.2 if int(g.s.teams[team].life) >= int(g.cfg.life) else 0.8


# ---------------------------------------------------------------- 画面の手がかり（W5。表示だけ・状態を変えない）
func attack_note(g, u: Dictionary, target: int, legal: bool) -> Dictionary:
	if not legal or target <= 0:
		return {}
	var team := 0 if int(u.owner) < 2 else 1
	var e: Dictionary = g.find_unit(target)
	if e.is_empty() or (0 if int(e.owner) < 2 else 1) == team:
		return {}
	var mate := int(u.owner) ^ 1
	for a in g.board(team):
		if int(a.owner) == mate and int(a.hp) > 0 and (a.kw as Array).has("aid"):
			return {"text": "救護：王を2回復", "style": "good"}
	return {}


func mate_say(g, seat: int, _next: Dictionary) -> String:
	var CardsX = preload("../cards.gd")
	var team := 0 if seat < 2 else 1
	var mana: int = g.mana_for(seat)
	var me := int(g.s.teams[team].life)
	var foe := int(g.s.teams[1 - team].life)
	var hand: Array = g.s.seats[seat].hand
	if me < foe:
		for cid in hand:
			var c: Dictionary = CardsX.get_card(String(cid))
			if int(c.cost) <= mana and CardsX.trigs_of(c).has("underdog"):
				return "いまなら追いつける。先に出させて。"
	if me >= 3 and me >= foe:
		for cid in hand:
			var c2: Dictionary = CardsX.get_card(String(cid))
			if int(c2.cost) <= mana and CardsX.trigs_of(c2).has("pact"):
				return "ライフを2払うよ。いい？"
	if g.board(1 - team).is_empty():
		return ""
	var aid := false
	for a in g.board(team):
		if int(a.owner) == seat and int(a.hp) > 0 and (a.kw as Array).has("aid"):
			aid = true
	if aid:
		var human := seat ^ 1
		for u in g.board(team):
			if int(u.owner) == human and not g.attack_targets(human, int(u.uid)).is_empty():
				return "駒を殴って。王が2戻る。"
	return ""
