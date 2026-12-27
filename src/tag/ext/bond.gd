extends RefCounted
## 絆の箱の言葉（design/pools/bond.md §2・§6・§8）：共闘 assist・身代わり cover・引き継ぎ inherit（駒のキーワード）、
## 効果 op pair と選ぶ対象 pick_unpaired、選ばれた側の状態の印 paired（「組」。箱の KW・パターンの kws には入れない）。
## 組の覚えは駒の u.flags と u.kw だけ：
##   出した駒（新語を持つ側）  flags.bond_to＝選んだ駒の uid、flags.bond_kw＝働く新語
##   選んだ駒（相方の駒）      flags.bond_from＝出した駒の uid、kw に "paired"
##   両方が場にいて、たがいに指し合っている間だけ有効。働くとき・片方が場を離れたときは、両端のキーと出した駒の新語（と paired）を外す。
## 共闘：選んだ駒が敵の駒を攻撃する直前（before_attack）、その敵に効果の2点。敵が倒れれば芯が打撃も反撃も飛ばす。
## 身代わり：選んだ駒が駒から正のダメージを受けるとき（damage。攻撃にも反撃にも）、同じ点を同じ攻撃元から身代わりへ1回だけ移す。
## 引き継ぎ：選んだ駒が倒れたとき（died。芯の _reap が一団を全部外してから uid 順に呼ぶ）、継が生きていれば同じ札を継の持ち主の手札の末尾へ。
##   満杯なら burn を1回。山は引かない。同じ一団で継も倒れていれば何も起きない（場から外れているので find_unit が空）。
## 出来事（kwfx）：働いたときだけ。uid＝出した駒、partner＝選んだ駒。共闘は target・kill（2点で倒れる）、身代わりは n・src・lethal、
##   引き継ぎは seat・cid。満杯なら burn だけ（inherit＝true・from＝出した駒）。

const Cards = preload("../cards.gd")

const WORDS := ["assist", "cover", "inherit"]
const RATE := {"assist": 0.8, "cover": 0.8, "inherit": 0.6}
const ASSIST_DMG := 2


func kw_defs() -> Dictionary:
	return {
		"assist": {"name": "共闘", "desc": "出たときに選んだ相方の駒が次に敵の駒を攻撃する直前、その敵に2ダメージを与える。", "mark": "共",
			"rate": [0.8, 0.0, 0.0]},
		"cover": {"name": "身代わり", "desc": "出たときに選んだ相方の駒が次に戦闘で受けるダメージを、この駒が代わりに受ける。", "mark": "代",
			"rate": [0.8, 0.0, 0.0]},
		"inherit": {"name": "引き継ぎ", "desc": "出たときに選んだ相方の駒が倒れたら、同じ札を1枚自分の手札に加える。", "mark": "継",
			"rate": [0.6, 0.0, 0.0]},
		"paired": {"name": "組", "desc": "相方の駒と組んでいる。働くと消える。", "mark": "組"},
	}


func words() -> Dictionary:
	return {"ops": ["pair"], "targets": ["pick_unpaired"]}


static func _free(u: Dictionary) -> bool:
	var f: Dictionary = u.flags
	return f.is_empty() or not (f.has("bond_to") or f.has("bond_from"))


# ---------------------------------------------------------------- 選ぶ・組む
## まだ誰とも組んでいない、相方（seat ^ 1）の生きている駒（uid の昇順）。
func pick_list(g, pick: String, seat: int):
	if pick != "pick_unpaired":
		return null
	var mate := seat ^ 1
	var out: Array = []
	for u in g.board(0 if seat < 2 else 1):
		if int(u.owner) == mate and int(u.hp) > 0 and _free(u):
			out.append(int(u.uid))
	out.sort()
	return out


func targets(g, who: String, _seat: int, _self_uid: int, picked: int):
	if who != "pick_unpaired":
		return null
	if picked > 0 and not g.find_unit(picked).is_empty():
		return [picked]
	return []


## ["pair", "pick_unpaired"]：出した駒（self_uid）と選んだ駒（picked）を組ませる。選べる相手がいなかった（picked＝0）・
## もう組めない相手なら組まずに、出した駒の新語の印を外す（空振り）。
func op(g, o: Array, seat: int, self_uid: int, picked: int) -> bool:
	if String(o[0]) != "pair":
		return false
	var me: Dictionary = g.find_unit(self_uid)
	if me.is_empty():
		return true
	var word := ""
	for k in WORDS:
		if (me.kw as Array).has(k):
			word = k
			break
	if word == "":
		return true
	var p: Dictionary = g.find_unit(picked) if picked > 0 else {}
	if p.is_empty() or int(p.uid) == self_uid or int(p.owner) != (seat ^ 1) or int(p.hp) <= 0 or not _free(p) or not _free(me):
		(me.kw as Array).erase(word)
		return true
	me.flags["bond_to"] = int(p.uid)
	me.flags["bond_kw"] = word
	p.flags["bond_from"] = self_uid
	if not (p.kw as Array).has("paired"):
		(p.kw as Array).append("paired")
	return true


## 組を解く（両端のキー・出した駒の新語・選んだ駒の印）。
static func _unbind(a: Dictionary, b: Dictionary) -> void:
	if not a.is_empty():
		var w := String(a.flags.get("bond_kw", ""))
		if w != "":
			(a.kw as Array).erase(w)
		a.flags.erase("bond_to")
		a.flags.erase("bond_kw")
	if not b.is_empty():
		b.flags.erase("bond_from")
		(b.kw as Array).erase("paired")


## 選んだ駒 u の相手（出した駒）。有効な組で、その語なら返す（生きているかは呼ぶ側が見る）。
static func _partner(g, u: Dictionary, word: String) -> Dictionary:
	var f: Dictionary = u.flags
	if f.is_empty() or not f.has("bond_from"):
		return {}
	var a: Dictionary = g.find_unit(int(f.bond_from))
	if a.is_empty() or int(a.flags.get("bond_to", 0)) != int(u.uid) or String(a.flags.get("bond_kw", "")) != word:
		return {}
	return a


# ---------------------------------------------------------------- 共闘
func before_attack(g, u: Dictionary, target: int) -> void:
	if target <= 0:
		return
	var a := _partner(g, u, "assist")
	if a.is_empty() or int(a.hp) <= 0:
		return
	var foe: Dictionary = g.find_unit(target)
	if foe.is_empty() or int(foe.hp) <= 0:
		return
	_unbind(a, u)
	g._ev({"t": "kwfx", "uid": int(a.uid), "kw": "assist", "text": "共闘 %d" % ASSIST_DMG, "partner": int(u.uid), "target": target,
		"kill": int(foe.hp) <= ASSIST_DMG})
	g._hit_unit(foe, ASSIST_DMG)


# ---------------------------------------------------------------- 身代わり
func damage(g, src: Dictionary, u: Dictionary, n: int) -> int:
	if n <= 0 or src.is_empty():
		return n
	var f: Dictionary = u.flags
	if f.is_empty() or not f.has("bond_from"):
		return n
	var a := _partner(g, u, "cover")
	if a.is_empty() or int(a.hp) <= 0:
		return n
	_unbind(a, u)
	g._ev({"t": "kwfx", "uid": int(a.uid), "kw": "cover", "text": "身代わり %d" % n, "partner": int(u.uid), "n": n, "src": int(src.get("uid", 0)),
		"lethal": n >= int(u.hp)})
	g._hit_unit(a, n, src)
	return 0


# ---------------------------------------------------------------- 引き継ぎ・退場での片づけ
func died(g, u: Dictionary, _killer: int) -> void:
	var f: Dictionary = u.flags
	if f.is_empty():
		return
	if f.has("bond_to"):
		# 出した駒が先に（または同時に）場を離れた：生きている側の印を外す
		var b: Dictionary = g.find_unit(int(f.bond_to))
		if not b.is_empty() and int(b.flags.get("bond_from", 0)) == int(u.uid):
			_unbind({}, b)
		_unbind(u, {})
	if not f.has("bond_from"):
		return
	var a: Dictionary = g.find_unit(int(f.bond_from))
	if a.is_empty() or int(a.flags.get("bond_to", 0)) != int(u.uid):
		_unbind({}, u)
		return
	var word := String(a.flags.get("bond_kw", ""))
	_unbind(a, u)
	if word != "inherit" or int(a.hp) <= 0:
		return
	var seat := int(a.owner)
	var cid := String(u.cid)
	var hand: Array = g.s.seats[seat].hand
	if hand.size() >= int(g.cfg.hand_max):
		g._ev({"t": "burn", "seat": seat, "cid": cid, "inherit": true, "from": int(a.uid)})
		return
	hand.append(cid)
	g._ev({"t": "kwfx", "uid": int(a.uid), "kw": "inherit", "text": "引き継ぎ", "partner": int(u.uid), "seat": seat, "cid": cid})


# ---------------------------------------------------------------- ボット
## 組を作った「出した駒」にだけ足す（組んでいない・解けた駒は 0）。
func unit_value(g, u: Dictionary) -> float:
	var f: Dictionary = u.flags
	if f.is_empty() or not f.has("bond_to"):
		return 0.0
	var word := String(f.get("bond_kw", ""))
	if g == null:
		return float(RATE.get(word, 0.0))
	var p: Dictionary = g.find_unit(int(f.bond_to))
	if p.is_empty():
		return 0.0
	var team := 0 if int(u.owner) < 2 else 1
	var foes: Array = g.board(1 - team)
	var guards := false
	for e in foes:
		if (e.kw as Array).has("guard"):
			guards = true
			break
	var can_hit := int(g.s.turn_team) == team and not bool(p.sick) and int(p.atk) > 0 and int(p.attacks) < 1 + int(p.extra) \
		and not foes.is_empty()
	match word:
		"assist":
			if not can_hit:
				return 0.3
			var v := 1.1
			for e in foes:
				if (not guards or (e.kw as Array).has("guard")) and int(e.hp) <= ASSIST_DMG and int(e.atk) > 0:
					v = 1.5
					break
			return v
		"cover":
			var hp_p := int(p.hp)
			var has_die := not (Cards.get_card(String(u.cid)).die as Array).is_empty()
			for e in foes:
				var ea := int(e.atk)
				if ea >= hp_p and (int(u.hp) > ea or has_die):
					return 1.2
			return 0.4
		"inherit":
			if (g.s.seats[int(u.owner)].hand as Array).size() >= int(g.cfg.hand_max):
				return 0.0
			var v2 := 0.3
			if (p.kw as Array).has("guard"):
				v2 = 0.65
			elif can_hit:
				for e in foes:
					if (not guards or (e.kw as Array).has("guard")) and int(e.hp) <= int(p.atk) and int(e.atk) >= int(p.hp):
						v2 = 0.65
						break
			if (p.kw as Array).has("charge") and g.mana_for(int(u.owner)) >= int(Cards.get_card(String(p.cid)).cost):
				v2 += 0.15
			return v2
	return 0.0
