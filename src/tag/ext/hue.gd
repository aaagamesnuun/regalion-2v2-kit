extends RefCounted
## 五色の箱（hue）の【新】：対象 hue_mates と op salvage。設計書 design/pools/hue.md §9。新しい言葉（キーワード・条件）は無い。
##   hue_mates：解決のとき、相方が持ち主で盤にいる駒の uid ぜんぶ（昇順）。選ばない。0体ならその効果だけ空振り。
##   ["salvage", "mate"|"both"]：その席（both は自分→相方）の「一番最近倒れた、トークンでない駒札」1枚を持ち主の手札へ。
##     記録は席ごとに1枠（g.s.seats[i]["hue_fallen"]＝箔込みの cid）。この箱の died で上書きし、戻せたら消す。
##     記録が空・手札がいっぱいなら戻さず、記録はそのまま。手札へ戻しただけの駒・トークン・不屈で残った駒では記録しない
##     （died は本当に倒れたときだけ呼ばれる。裏の駒は芯が died を呼ばない）。盤の強化・使った不屈は引き継がない（札が戻るだけ）。

const Cards = preload("../cards.gd")
const POOL := "hue"
const KEY := "hue_fallen"


func words() -> Dictionary:
	return {"ops": ["salvage"], "targets": ["hue_mates"]}


func targets(g, who: String, seat: int, _self_uid: int, _picked: int):
	if who != "hue_mates":
		return null
	var mate := seat ^ 1
	var out: Array = []
	for u in g.board(0 if mate < 2 else 1):
		if int(u.owner) == mate:
			out.append(int(u.uid))
	out.sort()
	return out


## 倒れた駒札を、持ち主の席に1枠だけ覚える（この箱のときだけ。ほかの箱の状態は増やさない）。
func died(g, u: Dictionary, _killer: int) -> void:
	if Cards.pool_id() != POOL:
		return
	var cid := String(u.cid)
	var c: Dictionary = Cards.get_card(cid)
	if c.is_empty() or bool(c.get("token", false)) or String(c.kind) != "m":
		return
	g.s.seats[int(u.owner)][KEY] = cid


func op(g, o: Array, seat: int, _self_uid: int, _picked: int) -> bool:
	if String(o[0]) != "salvage":
		return false
	var who := String(o[1]) if o.size() > 1 else "mate"
	var seats: Array = [seat ^ 1] if who == "mate" else ([seat] if who == "me" else [seat, seat ^ 1])
	for i in seats:
		var st: Dictionary = g.s.seats[int(i)]
		var cid := String(st.get(KEY, ""))
		if cid == "" or (st.hand as Array).size() >= int(g.cfg.hand_max):
			continue
		st.hand.append(cid)
		st.erase(KEY)
		g._ev({"t": "kwfx", "seat": int(i), "kw": "salvage", "text": "手札へ", "cid": cid})
	return true


## ドラフト・シールドの目安：相方ぜんぶへの強化は「味方ぜんぶ」と同じ重み（芯は対象を知らないので 1体ぶんで数える）。
## 回収は、戻る札が1枚あるとして引く1枚ぶんより少し低く（記録が空のこともある）。
func card_rate(c: Dictionary) -> float:
	var v := 0.0
	for k in ["on", "link", "die", "start"]:
		var w := 0.6 if k == "link" else 1.0
		for o in c.get(k, []):
			if o.size() < 2:
				continue
			if String(o[0]) == "buff" and String(o[1]) == "hue_mates":
				v += (absf(float(o[2])) + absf(float(o[3]))) * (2.2 - 0.9) * w
			elif String(o[0]) == "kw" and String(o[1]) == "hue_mates":
				v += 1.6 * w
			elif String(o[0]) == "salvage":
				v += (3.6 if String(o[1]) == "both" else 1.8) * w
	return v
