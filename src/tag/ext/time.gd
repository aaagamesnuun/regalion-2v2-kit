extends RefCounted
## 時間の箱の言葉（design/pools/time.md §2・§6）：夜明け dawn・残り火 ember・夜番 watch。新しい効果 op は ring（見張り番の角笛）だけ。
## 3つとも駒のキーワード（印）。期限は共通で「出した味方の手番の残り＋続く敵の手番」。次の味方の手番の始めに、そのチームの 明・火・番 は全部消える。
## 場の駒の u.kw に残っている印だけが有効。使った印・切れた印は必ず u.kw から外す（画面は u.kw をそのまま描く）。
## dawn・ember の中身は札の独自の効果欄 c.dawn・c.ember（trig_defs に入れない＝出す瞬間には動かない）。札の元データは変えない。
## 出来事（kwfx）：夜明け＝発動元の uid、角笛の繰り上げは early＝true。残り火＝持ち主の seat（駒はもう場にいない。src＝倒れた駒の uid）。
##   夜番＝防いだ駒の uid（from＝使った番の駒の uid、src＝ダメージを与えようとした駒の uid）。empty＝効果が何も起こさなかった（数える道具のため）。

const Cards = preload("../cards.gd")

const MARKS := ["dawn", "ember", "watch"]


func kw_defs() -> Dictionary:
	return {
		"dawn": {"name": "夜明け", "desc": "次の味方の手番の始めにこの駒が場に残っていれば、1回だけ起きる。", "mark": "明"},
		"ember": {"name": "残り火", "desc": "次の味方の手番が始まる前にこの駒が倒れたら、1回だけ起きる。", "mark": "火"},
		"watch": {"name": "夜番", "desc": "次の味方の手番が始まるまで、相方の駒が戦闘で受ける最初のダメージを1回防ぐ。", "mark": "番"},
	}


func words() -> Dictionary:
	return {"ops": ["ring"], "targets": [], "fx": ["dawn", "ember"], "fx_rate": 0.0}   # 札の目安は card_rate が持つ（fx_rate 0＝二重に数えない）


# ---------------------------------------------------------------- 夜明け（と期限切れ）
## 芯の _start_turn の、攻撃回数の初期化・マナの補充・通常の引き札のあとに呼ばれる。
## 開始側の「明」を uid 順に控え → 開始側全員の 明・火・番 を外す → 控えた駒の夜明けを1回ずつ → まとめて片づけ（_reap 1回）。
func turn_start(g, team: int) -> void:
	var b: Array = g.board(team)
	if b.is_empty():
		return
	var any := false
	for u in b:
		var kw: Array = u.kw
		if kw.has("dawn") or kw.has("ember") or kw.has("watch"):
			any = true
			break
	if not any:
		return
	var held: Array = []
	for u in b:
		if (u.kw as Array).has("dawn") and int(u.hp) > 0:
			held.append(int(u.uid))
	held.sort()
	for u in b:
		var kw: Array = u.kw
		for k in MARKS:
			kw.erase(k)
	if held.is_empty():
		return
	for uid in held:
		var u: Dictionary = g.find_unit(int(uid))
		if u.is_empty() or int(u.hp) <= 0:
			continue
		_dawn(g, u, false)
	g._reap()


func _dawn(g, u: Dictionary, early: bool) -> void:
	var c: Dictionary = Cards.get_card(String(u.cid))
	var ops: Array = c.get("dawn", [])
	var seat := int(u.owner)
	var e := {"t": "kwfx", "uid": int(u.uid), "kw": "dawn", "text": "夜明け・今" if early else "夜明け", "cid": String(u.cid)}
	if early:
		e["early"] = true
	if g.log_on and _empty(g, ops, seat, int(u.uid), false):
		e["empty"] = true
	g._ev(e)
	g._run(ops, seat, int(u.uid), 0)


# ---------------------------------------------------------------- 残り火
## 芯の _reap が一団を全部外したあと、uid 順に呼ぶ。印が残っていれば消費して1回。火でさらに倒れた駒は _reap の次の一団。
func died(g, u: Dictionary, killer: int) -> void:
	var kw: Array = u.kw
	if not kw.has("ember"):
		return
	kw.erase("ember")
	var c: Dictionary = Cards.get_card(String(u.cid))
	var ops: Array = c.get("ember", [])
	var seat := int(u.owner)
	var e := {"t": "kwfx", "seat": seat, "kw": "ember", "text": "残り火", "src": int(u.uid), "cid": String(u.cid), "killer": killer}
	if g.log_on and _empty(g, ops, seat, int(u.uid), true):
		e["empty"] = true
	g._ev(e)
	g._run(ops, seat, int(u.uid), 0)


# ---------------------------------------------------------------- 夜番
## 攻撃か反撃（src が駒）の正のダメージだけ。受ける駒の持ち主の相方が持つ、体力が正で「番」が残る駒のうち最小 uid の1体が防ぐ。
func damage(g, src: Dictionary, u: Dictionary, n: int) -> int:
	if n <= 0 or src.is_empty():
		return n
	var mate := int(u.owner) ^ 1
	var w := {}
	for x in g.board(0 if mate < 2 else 1):
		if int(x.owner) == mate and int(x.hp) > 0 and (x.kw as Array).has("watch"):
			if w.is_empty() or int(x.uid) < int(w.uid):
				w = x
	if w.is_empty():
		return n
	(w.kw as Array).erase("watch")
	g._ev({"t": "kwfx", "uid": int(u.uid), "kw": "watch", "text": "夜番で防いだ", "from": int(w.uid), "src": int(src.get("uid", 0)), "n": n})
	return 0


# ---------------------------------------------------------------- 角笛（ring）
## ["ring", "pick_mate"]：選んだ駒に「明」が残っていればそれだけを外し、夜明けをその場で1回。出たときの効果は繰り返さない。
func op(g, o: Array, seat: int, self_uid: int, picked: int) -> bool:
	if String(o[0]) != "ring":
		return false
	for t in g._targets(String(o[1]), seat, self_uid, picked):
		var u: Dictionary = g.find_unit(int(t))
		if u.is_empty() or not (u.kw as Array).has("dawn"):
			continue
		(u.kw as Array).erase("dawn")
		u.flags["rung"] = int(g.s.turn_no)      # ボットの目安だけ（この手番に起こした）
		_dawn(g, u, true)
	return true


## 効果が何も起こさないか（召集の空きなし・敵の駒0・回復0 など）。数える道具のためだけ（log_on のときだけ呼ぶ）。
func _empty(g, ops: Array, seat: int, self_uid: int, leaving: bool) -> bool:
	var team := 0 if seat < 2 else 1
	for o in ops:
		match String(o[0]):
			"summon":
				if g.board(team).size() < int(g.cfg.board_max):
					return false
			"dmg":
				if String(o[1]) == "enemy_units":
					if not g.board(1 - team).is_empty():
						return false
				else:
					return false
			"heal":
				if int(g.s.teams[team].life) < int(g.cfg.life):
					return false
			"kw":
				if String(o[1]) == "ally_units":
					for x in g.board(team):
						if int(x.uid) != self_uid:
							return false
				elif not leaving:
					return false
			_:
				return false
	return true


# ---------------------------------------------------------------- ボット
## 未使用の印だけに足す（印そのものの固定の値は0）。印が無い駒はすぐ帰る。
func unit_value(g, u: Dictionary) -> float:
	var kw: Array = u.kw
	var hd := kw.has("dawn")
	var he := kw.has("ember")
	var hw := kw.has("watch")
	var rung := not (u.flags as Dictionary).is_empty() and (u.flags as Dictionary).has("rung")
	var v := 0.0
	# 追い風などで渡った「追加の一撃」（§10）：時間の箱・盤あり・味方の手番・攻撃が残る・攻撃力が正・動ける駒。t36 は除く。
	#   ① extra が1以上、または ② 突撃がなく 明・火・番 のどれかが残る（本来まだ動けない駒が起きた）。攻×0.5、上限2を1回分。
	if g != null and int(u.extra) >= 1 or (g != null and (hd or he or hw) and not kw.has("charge")):
		if int(u.atk) > 0 and not bool(u.sick) and int(u.attacks) < 1 + int(u.extra) and not String(u.cid).begins_with("t36") \
				and int(g.s.turn_team) == (0 if int(u.owner) < 2 else 1) and Cards.pool_id() == "time":
			v += minf(float(u.atk) * 0.5, 2.0)
	if not (hd or he or hw or rung):
		return v
	if g == null:
		var c: Dictionary = Cards.get_card(String(u.cid))
		var a := 0.55 * _pay_static(c, "dawn") if hd else 0.0
		var b := 0.4 * _pay_static(c, "ember") if he else 0.0
		return v + maxf(a, b) + (0.9 if hw else 0.0)
	var team := 0 if int(u.owner) < 2 else 1
	var board: Array = g.board(team)
	var mate := int(u.owner) ^ 1
	var da := 0.0
	var em := 0.0
	if hd:
		var m := 0.55
		var safe := bool(u.tough)
		if not safe:
			for x in board:
				if int(x.uid) == int(u.uid):
					continue
				var xk: Array = x.kw
				if xk.has("guard") or (int(x.owner) == mate and xk.has("watch")):
					safe = true
					break
		if safe:
			m = 0.75
		elif int(u.hp) <= 1:
			m = 0.3
		da = m * _pay(g, u, "dawn", false)
	if he:
		var ready: bool = (u.kw as Array).has("guard") or (int(g.s.turn_team) == team and not bool(u.sick) and int(u.atk) > 0
			and int(u.attacks) < 1 + int(u.extra))
		em = (0.5 if ready else 0.25) * _pay(g, u, "ember", true)
	v += maxf(da, em)
	if hw:
		var w := 0.0
		var mates := 0
		var only_fire := true
		var guards_dawn := false
		var first := true
		for x in board:
			var xk: Array = x.kw
			if int(x.owner) == mate and int(x.hp) > 0:
				mates += 1
				if xk.has("dawn"):
					guards_dawn = true
				if not (xk.has("ember") and not bool(x.sick) and int(x.atk) > 0):
					only_fire = false
			elif int(x.owner) == int(u.owner) and int(x.uid) < int(u.uid) and xk.has("watch"):
				first = false
		if mates == 0:
			w = 0.1
		elif guards_dawn:
			w = 1.8
		elif only_fire:
			w = 0.0
		else:
			w = 1.0
		v += w if first else w * 0.5
	if rung and int(u.flags.rung) == int(g.s.turn_no) and int(g.s.turn_team) == team and not bool(u.sick) \
			and int(u.attacks) < 1 + int(u.extra):
		v += float(u.atk) * (0.8 if String(u.cid).begins_with("t36") else 0.5)     # §10：角笛で起こした t36 は攻×0.8
	return v


## 見返り（盤を見る）。leaving＝倒れたあと（空く自分の枠も数える）。
func _pay(g, u: Dictionary, key: String, leaving: bool) -> float:
	var c: Dictionary = Cards.get_card(String(u.cid))
	var team := 0 if int(u.owner) < 2 else 1
	var v := 0.0
	for o in c.get(key, []):
		var who := String(o[1])
		match String(o[0]):
			"summon":
				var tk: Dictionary = Cards.get_card(who)
				var free: int = int(g.cfg.board_max) - (g.board(team) as Array).size() + (1 if leaving else 0)
				v += float(mini(int(o[2]), maxi(0, free))) * float(int(tk.get("atk", 1)) + int(tk.get("hp", 1)))
			"dmg":
				if who == "enemy_units":
					for x in g.board(1 - team):
						v += float(mini(int(o[2]), maxi(0, int(x.hp))))
				elif who == "enemy_king":
					v += float(mini(int(o[2]), maxi(0, int(g.s.teams[1 - team].life))))
			"buff":
				v += absf(float(o[2])) + absf(float(o[3]))
			"kw":
				if who == "ally_units":
					for x in g.board(team):
						if int(x.uid) != int(u.uid) and not bool(x.tough):
							v += 1.5
				elif not bool(u.tough):
					v += 1.5
			"mana":
				v += float(o[2])
			"ready":
				v += float(u.atk)
			"draw":
				v += 0.9 * float(o[2])
			"heal":
				v += float(mini(int(o[2]), maxi(0, int(g.cfg.life) - int(g.s.teams[team].life))))
	return v


## 見返り（盤なし。札の目安）。敵の駒は2体と見る。
func _pay_static(c: Dictionary, key: String) -> float:
	var v := 0.0
	for o in c.get(key, []):
		var who := String(o[1])
		match String(o[0]):
			"summon":
				var tk: Dictionary = Cards.get_card(who)
				v += float(o[2]) * float(int(tk.get("atk", 1)) + int(tk.get("hp", 1)))
			"dmg":
				v += float(o[2]) * (2.0 if who == "enemy_units" else 1.0)
			"buff":
				v += absf(float(o[2])) + absf(float(o[3]))
			"kw":
				v += 3.0 if who == "ally_units" else 1.5
			"mana":
				v += float(o[2])
			"ready":
				v += float(c.atk)
			"draw":
				v += 0.9 * float(o[2])
			"heal":
				v += float(o[2])
	return v


## 札の目安：明は見返りの0.55倍、火は0.4倍（両方なら高いほう）、番は0.9。
func card_rate(c: Dictionary) -> float:
	if String(c.kind) != "m":
		return 0.0
	var kw: Array = c.kw
	var v := 0.0
	if kw.has("dawn") or kw.has("ember"):
		var a := 0.55 * _pay_static(c, "dawn") if kw.has("dawn") else 0.0
		var b := 0.4 * _pay_static(c, "ember") if kw.has("ember") else 0.0
		v += maxf(a, b)
	if kw.has("watch"):
		v += 0.9
	return v


# ---------------------------------------------------------------- 画面の手がかり（W5。表示だけ・状態を変えない）
func attack_note(g, u: Dictionary, target: int, legal: bool) -> Dictionary:
	if not legal or target <= 0:
		return {}
	var team := 0 if int(u.owner) < 2 else 1
	var e: Dictionary = g.find_unit(target)
	if e.is_empty() or (0 if int(e.owner) < 2 else 1) == team:
		return {}
	var mate := int(u.owner) ^ 1
	for w in g.board(team):
		if int(w.owner) == mate and int(w.hp) > 0 and (w.kw as Array).has("watch"):
			return {"text": "夜番：反撃を防ぐ", "style": "good"}
	return {}


func mate_say(g, seat: int, _next: Dictionary) -> String:
	var team := 0 if seat < 2 else 1
	var mana: int = g.mana_for(seat)
	var human := seat ^ 1
	var hand: Array = g.s.seats[seat].hand
	var human_can := false
	var human_dawn := false
	for u in g.board(team):
		if int(u.owner) != human:
			continue
		if not g.attack_targets(human, int(u.uid)).is_empty():
			human_can = true
		if (u.kw as Array).has("dawn"):
			human_dawn = true
	if human_can:
		for cid in hand:
			var c: Dictionary = Cards.get_card(String(cid))
			if int(c.cost) <= mana and (c.kw as Array).has("watch"):
				return "先に置かせて。そのあと殴って。"
	if human_dawn:
		for cid in hand:
			var c2: Dictionary = Cards.get_card(String(cid))
			if int(c2.cost) > mana:
				continue
			for k in ["on"] + Cards.trigs_of(c2):
				for o in c2.get(k, []):
					if String(o[0]) == "ring":
						return "その朝、いま起こせる。"
	for u2 in g.board(team):
		if int(u2.owner) != seat or not (u2.kw as Array).has("ember") or g.attack_targets(seat, int(u2.uid)).is_empty():
			continue
		for e in g.board(1 - team):
			if int(e.atk) >= int(u2.hp):
				return "この駒は倒れに行く。"
	return ""
