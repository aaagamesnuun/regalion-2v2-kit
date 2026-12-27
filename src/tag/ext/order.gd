extends RefCounted
## 動く見本：手番の中の「順番」を使う言葉。
##   opener 先陣（条件）・closer 締め（条件）・pincer 挟撃（駒のキーワード）。
## 挟撃のために、攻撃のたびに「この手番にどの席の駒がどの敵を攻撃したか」を g.team_turn(t)["hit_<uid>"]（席のビット）に覚える。


func kw_defs() -> Dictionary:
	return {"pincer": {"name": "挟撃", "desc": "この手番に相方の駒が攻撃した敵を攻撃するとき、反撃を受けない。", "mark": "挟", "value": 0.6}}


func trig_defs() -> Dictionary:
	return {
		"opener": {"name": "先陣", "desc": "この手番、チームで最初に出した札なら起きる。"},
		"closer": {"name": "締め", "desc": "出したあと、自分が使えるゴールドが0なら起きる。"},
	}


func cond(_g, name: String, _seat: int, _c: Dictionary, ctx: Dictionary) -> int:
	match name:
		"opener":
			return 1 if bool(ctx.first) else 0
		"closer":
			return 1 if int(ctx.mana_after) == 0 else 0
	return -1


func before_attack(g, u: Dictionary, target: int) -> void:
	if target <= 0:
		return
	var owner := int(u.owner)
	var turn: Dictionary = g.team_turn(0 if owner < 2 else 1)
	var key := "hit_%d" % target
	turn[key] = int(turn.get(key, 0)) | (1 << owner)


func counter(g, u: Dictionary, d: Dictionary) -> bool:
	if not (u.kw as Array).has("pincer"):
		return true
	var owner := int(u.owner)
	var turn: Dictionary = g.s.teams[0 if owner < 2 else 1].get("turn", {})
	if int(turn.get("hit_%d" % int(d.uid), 0)) & (1 << (owner ^ 1)):
		g._ev({"t": "kwfx", "uid": int(u.uid), "kw": "pincer", "text": "挟撃"})
		return false
	return true


## ボット：今攻撃できる挟撃の駒に、相方の駒がこの手番に攻撃した敵の駒（いま攻撃できる相手）がいれば、
## 1体ぶん「敵の攻撃力・自分の残り体力・自分の攻撃力の最小値×0.6」（上限1.8）を足す（候補が複数なら最大）。
## 基本の +0.6 は kw_defs の value。盤の無い評価（g＝null）では基本だけ。攻撃したあと・標的が消えたあとは足さない。
func unit_value(g, u: Dictionary) -> float:
	if g == null or int(u.atk) <= 0 or bool(u.sick) or not (u.kw as Array).has("pincer"):
		return 0.0
	var owner := int(u.owner)
	var team := 0 if owner < 2 else 1
	if int(g.s.turn_team) != team:
		return 0.0
	var turn: Dictionary = g.s.teams[team].get("turn", {})
	if turn.is_empty():
		return 0.0
	var mate_bit := 1 << (owner ^ 1)
	var best := 0.0
	for t in g.attack_targets(owner, int(u.uid)):
		if int(t) <= 0 or not (int(turn.get("hit_%d" % int(t), 0)) & mate_bit):
			continue
		var e: Dictionary = g.find_unit(int(t))
		if e.is_empty():
			continue
		best = maxf(best, minf(1.8, float(mini(int(e.atk), mini(int(u.hp), int(u.atk)))) * 0.6))
	return best


## ボット：いちばん良い手が「挟撃の駒の、反撃を受ける攻撃」のとき、同じ敵を相方の駒が先に殴る順のほうが良いかを確かめる。
## くらべるのは同じ2手の順番だけ（挟撃→相方 と 相方→挟撃）。相方の手のほうが良ければ、相方の攻撃を返す（{} なら今の手のまま）。
## seats に相方の席が入っているとき（敵チームのボット＝二人ぶんを動かす）だけ。候補は1体（相方の駒で攻撃力の高い順の先頭）。
func before_best(g, seats: Array, a: Dictionary, evaluate: Callable) -> Dictionary:
	if String(a.k) != "atk" or int(a.target) <= 0:
		return {}
	var u: Dictionary = g.find_unit(int(a.uid))
	if u.is_empty() or not (u.kw as Array).has("pincer"):
		return {}
	var e: Dictionary = g.find_unit(int(a.target))
	if e.is_empty() or int(e.atk) <= 0:
		return {}
	var owner := int(u.owner)
	var mate := owner ^ 1
	if not seats.has(mate):
		return {}
	var team := 0 if owner < 2 else 1
	var turn: Dictionary = g.s.teams[team].get("turn", {})
	if int(turn.get("hit_%d" % int(a.target), 0)) & (1 << mate):
		return {}      # もう反撃は受けない
	var pick := {}
	for m in g.board(team):
		if int(m.owner) != mate or int(m.uid) == int(a.uid):
			continue
		if not g.attack_targets(mate, int(m.uid)).has(int(a.target)):
			continue
		if pick.is_empty() or int(m.atk) > int(pick.atk):
			pick = m
	if pick.is_empty():
		return {}
	var first := {"k": "atk", "seat": mate, "uid": int(pick.uid), "target": int(a.target)}
	var c1 = g.clone()      # 相方→挟撃
	if not c1.attack(mate, int(pick.uid), int(a.target)):
		return {}
	if not c1.find_unit(int(a.target)).is_empty() and c1.find_unit(int(a.uid)).size() > 0:
		c1.attack(owner, int(a.uid), int(a.target))
	var c2 = g.clone()      # 挟撃→相方
	c2.attack(owner, int(a.uid), int(a.target))
	if not c2.find_unit(int(a.target)).is_empty() and not c2.find_unit(int(pick.uid)).is_empty():
		c2.attack(mate, int(pick.uid), int(a.target))
	if float(evaluate.call(c1, team)) > float(evaluate.call(c2, team)) + 0.05:
		return first
	return {}


# ---------------------------------------------------------------- 画面の手がかり（W5。表示だけ・状態を変えない）
func attack_note(g, u: Dictionary, target: int, legal: bool) -> Dictionary:
	if not legal or target <= 0 or not (u.kw as Array).has("pincer"):
		return {}
	var e: Dictionary = g.find_unit(target)
	var owner := int(u.owner)
	var team := 0 if owner < 2 else 1
	if e.is_empty() or (0 if int(e.owner) < 2 else 1) == team:
		return {}
	var turn: Dictionary = g.s.teams[team].get("turn", {})
	if int(turn.get("hit_%d" % target, 0)) & (1 << (owner ^ 1)):
		return {"text": "挟撃：反撃なし", "style": "good"}
	return {}


## 先陣の約束は、卓が読んだ次の手（next）に合わせる（astra r3）。言うのは、チームでまだ1枚も出していない手番の頭に、出せる先陣の札を持つときだけ：
##   次の手がこの席の札で、その札の先陣が g.conds で成り立つ →「最初の1枚は任せて。」
##   次の手がこの席の別の札（先陣でない・伏せ）→「先に2マナ使うね。」（実際に払う額。0 マナの札なら言わない）
##   次の手が攻撃・相方の手・打つ手なし → 先陣の約束はしない（下の挟撃・締めを見る）
func mate_say(g, seat: int, next: Dictionary) -> String:
	var CardsX = preload("../cards.gd")
	var team := 0 if seat < 2 else 1
	var mana: int = g.mana_for(seat)
	var hand: Array = g.s.seats[seat].hand
	var played := int((g.s.teams[team].get("turn", {}) as Dictionary).get("played", 0))
	if played == 0 and String(next.get("k", "")) == "play" and int(next.get("seat", -1)) == seat:
		var lead := false
		for cid in hand:
			var c: Dictionary = CardsX.get_card(String(cid))
			if int(c.cost) <= mana and CardsX.trigs_of(c).has("opener"):
				lead = true
		if lead:
			var nc: Dictionary = CardsX.get_card(String(next.cid))
			var down := bool(next.get("down", false))
			if not down and bool(g.conds(seat, nc).get("opener", false)):
				return "最初の1枚は任せて。"
			var pay := int(CardsX.DOWN.cost) if down else int(nc.cost)
			if pay > 0:
				return "先に%dゴールド使うね。" % pay      # 0 マナの札なら、マナの約束は要らない（下の挟撃・締めへ）
	var foe := false
	for e in g.board(1 - team):
		if int(e.atk) >= 1:
			foe = true
	if foe:
		for u in g.board(team):
			if int(u.owner) == seat and (u.kw as Array).has("pincer") and not g.attack_targets(seat, int(u.uid)).is_empty():
				return "先に殴って。同じ敵を挟む。"
	var top := -1
	for cid in hand:
		var c2: Dictionary = CardsX.get_card(String(cid))
		if int(c2.cost) <= mana and CardsX.trigs_of(c2).has("closer"):
			top = maxi(top, int(c2.cost))
	if top >= 0:
		return "最後の1枚は任せて。%dゴールド使う。" % top
	return ""
