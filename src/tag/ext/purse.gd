extends RefCounted
## 財布の箱（design/pools/purse.md）の言葉：debt 前借り・gift 差し入れ・thrift 倹約（駒のキーワード）と、op「forgive」（帳消し）。
## 前借りと差し入れの働きは、札の on の中の芯の op（["debt","",N]・["gift","mate",N]）で起きる。印からは起こさない（二重にしない）。
## 場に出た駒からは debt・gift を外す（出す瞬間に済む働きなので。手札の札と説明欄には残る）。
## 倹約：味方の手番の終わりに共有のマナが1以上なら、自陣で生きている倹約の駒を uid 順に、札の "thrift" を1回ずつ行う。
##   列は最初に1回だけ決める（処理の途中で出た駒は足さない・場を離れた駒は飛ばす）。残高は減らさない。
## ボットの目安（設計書 §10）：駒ごとの unit_value は倹約の生き残り +0.4 だけ。前借り・差し入れ・持ち越し・倹約の見込みは
##   team_value（手番側のチームだけ）。差し入れは played で「渡した時点で相方が未終了かつ手札あり」の分を team_turn の gift_v に累計する。

const Cards = preload("../cards.gd")

const DESC_DEBT := "出したとき、次の味方の手番の共有ゴールドがN少なくなる。"
const DESC_GIFT := "出したとき、この手番に相方だけが使えるゴールドをN渡す。"
const DESC_THRIFT := "味方の手番の終わりに、共有のゴールドが1以上残っていれば起きる。"

## ボットの値打ち（単位は Bot.evaluate の手札1枚＝0.9。設計書 §6「ボットの判断」）
const V_THRIFT_BASE := 0.4      # 倹約の駒が生き残る価値
const V_DRAW := 0.9             # 引ける1枚
const V_TOKEN := {"p12t": 3.6, "p29t": 2.5}   # 骸骨・狼（1体あたり）
const V_HEAL := 1.0             # 実際に回復する1点
const V_FORGIVE := 1.2          # 帳消しで消える1
const V_DEBT := -1.2            # 次の共有が実際に減る1
const V_GIFT := 0.6             # 差し入れ1あたり（渡した時点で付け、使っても減らさない）
const V_SAVE := 0.8             # p10 の枠を実際に残せる1あたり


func kw_defs() -> Dictionary:
	return {
		"debt": {"name": "前借り N", "desc": DESC_DEBT, "mark": "借", "value": 0.0},
		"gift": {"name": "差し入れ N", "desc": DESC_GIFT, "mark": "贈", "value": 0.0},
		"thrift": {"name": "倹約", "desc": DESC_THRIFT, "mark": "倹", "value": 0.0},
	}


func words() -> Dictionary:
	return {"ops": ["forgive"], "targets": [], "fx": ["thrift"], "fx_rate": 0.0}   # 札の目安は card_rate が持つ（fx_rate 0＝二重に数えない）


static func _has_op(ops: Array, name: String) -> bool:
	for o in ops:
		if String(o[0]) == name:
			return true
	return false


func summoned(_g, u: Dictionary, _c: Dictionary) -> void:
	var kw: Array = u.kw
	if kw.has("debt") or kw.has("gift"):
		kw.erase("debt")
		kw.erase("gift")


## 差し入れの値打ちの累計（ボット用）。相方の札の中身は読まない。
func played(g, seat: int, c: Dictionary, _uid: int) -> void:
	var n := 0
	for o in c.get("on", []):
		if String(o[0]) == "gift" and String(o[1]) == "mate":
			n += int(o[2])
	if n <= 0:
		return
	var mate: Dictionary = g.s.seats[seat ^ 1]
	if bool(mate.get("done", false)) or (mate.hand as Array).is_empty():
		return
	var tt: Dictionary = g.team_turn(int(seat) / 2)
	tt["gift_v"] = int(tt.get("gift_v", 0)) + n


func turn_end(g, team: int) -> void:
	if int(g.s.teams[team].mana) < 1:
		return
	var list: Array = []
	for u in g.board(team):
		if (u.kw as Array).has("thrift"):
			list.append(int(u.uid))
	if list.is_empty():
		return
	list.sort()
	var any := false
	for uid in list:
		var u: Dictionary = g.find_unit(uid)
		if u.is_empty() or int(u.hp) <= 0:
			continue
		var ops: Array = Cards.get_card(String(u.cid)).get("thrift", [])
		if ops.is_empty():
			continue
		any = true
		g._ev({"t": "kwfx", "uid": uid, "kw": "thrift", "text": "倹約"})
		g._run(ops, int(u.owner), uid, 0)
	if any:
		g._reap()


## ["forgive", ""]＝味方の前借りを全部消す。["forgive", "", n]＝n まで消す。
func op(g, o: Array, seat: int, self_uid: int, _picked: int) -> bool:
	if String(o[0]) != "forgive":
		return false
	var tm: Dictionary = g.s.teams[int(seat) / 2]
	var d := int(tm.get("debt", 0))
	var n := d if o.size() < 3 else mini(d, int(o[2]))
	if n > 0:
		if d - n > 0:
			tm["debt"] = d - n
		else:
			tm.erase("debt")
		var ev := {"t": "kwfx", "kw": "forgive", "text": "帳消し %d" % n, "n": n}
		if self_uid > 0:
			ev["uid"] = self_uid
		else:
			ev["seat"] = seat
		g._ev(ev)
	return true


# ---------------------------------------------------------------- ボット
## 次の味方の手番の基本の共有（前借り・持ち越しの前）。
static func _next_base(g, team: int) -> int:
	var tm: Dictionary = g.s.teams[team]
	var bonus: int = int(g.cfg.get("second_mana", 0)) if team != int(g.s.first) else 0
	return mini(int(g.cfg.mana_max), int(g.cfg.mana_first) + int(tm.turns) + bonus)


func unit_value(_g, u: Dictionary) -> float:
	return V_THRIFT_BASE if (u.kw as Array).has("thrift") else 0.0


## 手番側のチームだけ：差し入れ（渡した累計）＋倹約の見込み（今終えた場合）＋持ち越し−前借りの実負担。見積もりで盤や残高は変えない。
func team_value(g, team: int) -> float:
	if g == null or int(g.s.turn_team) != team:
		return 0.0
	var tm: Dictionary = g.s.teams[team]
	var v := V_GIFT * float(int(tm.get("turn", {}).get("gift_v", 0)))
	var mana := int(tm.mana)
	var debt := int(tm.get("debt", 0))
	if mana >= 1:
		var list: Array = []
		for u in g.board(team):
			if (u.kw as Array).has("thrift"):
				list.append(u)
		if not list.is_empty():
			list.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
			var slots: int = int(g.cfg.board_max) - (g.board(team) as Array).size()
			var room := {}
			for i in [team * 2, team * 2 + 1]:
				var st: Dictionary = g.s.seats[i]
				room[i] = mini(int(g.cfg.hand_max) - (st.hand as Array).size(), (st.deck as Array).size())
			var hurt := int(g.cfg.life) - int(tm.life)
			for u in list:
				var owner := int(u.owner)
				for o in Cards.get_card(String(u.cid)).get("thrift", []):
					match String(o[0]):
						"draw":
							var who := String(o[1])
							var seats: Array = [owner] if who == "me" else ([owner ^ 1] if who == "mate" else [owner, owner ^ 1])
							for i in seats:
								for _k in int(o[2]):
									if int(room[i]) > 0:
										room[i] = int(room[i]) - 1
										v += V_DRAW
						"summon":
							var k := mini(int(o[2]), slots)
							slots -= k
							v += float(k) * float(V_TOKEN.get(String(o[1]), 1.5))
						"heal":
							var h := mini(int(o[2]), hurt)
							hurt -= h
							v += V_HEAL * float(h)
						"forgive":
							debt -= mini(int(o[2]) if o.size() > 2 else debt, debt)
	var carry := mini(mana, int(tm.get("save", 0))) if mana > 0 else 0
	v += V_SAVE * float(carry)
	if debt > 0:
		v += V_DEBT * float(mini(debt, _next_base(g, team) + carry))
	return v


## 札の目安（ドラフト・シールドのとき。preset だけの箱では試合のボットには効かない）。
func card_rate(c: Dictionary) -> float:
	var v := 0.0
	for o in c.get("on", []):
		match String(o[0]):
			"debt":
				v += V_DEBT * float(o[2])
			"gift":
				v += V_GIFT * float(o[2])
	if (c.kw as Array).has("thrift"):
		v += V_THRIFT_BASE
		for o in c.get("thrift", []):
			match String(o[0]):
				"draw":
					v += V_DRAW * float(o[2]) * (2.0 if String(o[1]) == "both" else 1.0)
				"summon":
					v += float(o[2]) * float(V_TOKEN.get(String(o[1]), 1.5))
				"heal":
					v += V_HEAL * float(o[2])
				"forgive":
					v += V_FORGIVE * float(o[2])
	return v


# ---------------------------------------------------------------- 画面の手がかり（W5。表示だけ・状態を変えない）
func mate_say(g, seat: int, _next: Dictionary) -> String:
	var team := 0 if seat < 2 else 1
	var mana: int = g.mana_for(seat)
	var hand: Array = g.s.seats[seat].hand
	for cid in hand:
		var c: Dictionary = Cards.get_card(String(cid))
		if int(c.cost) <= mana and ((c.kw as Array).has("gift") or _has_op(c.get("on", []), "gift")):
			return "差し入れを渡す。そっちで使って。"
	for u in g.board(team):
		if (u.kw as Array).has("thrift"):
			return "共有を1残して終わろう。"
	var top := -1
	for cid in hand:
		var c2: Dictionary = Cards.get_card(String(cid))
		if int(c2.cost) <= mana and Cards.trigs_of(c2).has("closer"):
			top = maxi(top, int(c2.cost))
	if top >= 0:
		return "最後の1枚は任せて。%dゴールド使う。" % top
	return ""
