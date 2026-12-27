extends RefCounted
## 五夜の箱（night_a〜night_e）の拡張が共通で使う小さな関数。状態は持たない。ext_list には入れない。

const Cards = preload("../cards.gd")


static func team_of(seat: int) -> int:
	return 0 if seat < 2 else 1


## 駒 u の札に書いてある「〜たび」の効果（効果欄 key）を行う。picked＝文の「その駒」（無ければ 0）。
## 場にいない駒・もう倒れている駒は何もしない。戻り値＝起きたか。
static func one(g, u: Dictionary, key: String, picked: int = 0) -> bool:
	if u.is_empty() or int(u.hp) <= 0 or String(u.cid) == "_down":
		return false
	var c: Dictionary = Cards.get_card(String(u.cid))
	if not c.has(key) or (c[key] as Array).is_empty() or g.find_unit(int(u.uid)).is_empty():
		return false
	g._ev({"t": "trigger", "cid": String(u.cid), "seat": int(u.owner), "uid": int(u.uid)})
	g._run(c[key], int(u.owner), int(u.uid), picked)
	return true


## チーム team の駒ぜんぶで、効果欄 key を行う（uid の昇順＝出た順。skip＝数えない駒の uid）。
## 途中で出た駒は数えない（始めにいた駒だけ）。
static func team(g, t: int, key: String, picked: int = 0, skip: int = 0) -> void:
	if not Cards.uses(key):
		return
	var list: Array = (g.board(t) as Array).duplicate()
	list.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
	for u in list:
		if int(u.uid) != skip:
			one(g, u, key, picked)


## 生きている駒（まだ片づけていない、体力 0 以下の駒を除く）。
static func alive(g, t: int) -> Array:
	var out: Array = []
	for u in g.board(t):
		if int(u.hp) > 0:
			out.append(u)
	return out


static func uids(list: Array) -> Array:
	var out: Array = []
	for u in list:
		out.append(int(u.uid))
	return out


## 攻撃力がいちばん高い駒（同じなら先に出た駒）。いなければ {}。
static func top(list: Array) -> Dictionary:
	var best: Dictionary = {}
	for u in list:
		if best.is_empty() or int(u.atk) > int(best.atk) or (int(u.atk) == int(best.atk) and int(u.uid) < int(best.uid)):
			best = u
	return best


## 札を手札に加える。いっぱいなら入らない（戻り値 false）。from＝画面の飛び出す所の手がかり。
static func gain(g, seat: int, cid: String) -> bool:
	var hand: Array = g.s.seats[seat].hand
	if hand.size() >= int(g.cfg.hand_max):
		g._ev({"t": "burn", "seat": seat, "cid": cid})
		return false
	hand.append(cid)
	g._ev({"t": "gain", "seat": seat, "cid": cid})
	return true


## 札の文にない「駒を出す」：山・墓・手札から場に出す（出たときの効果は起きない）。戻り値＝uid（満員なら 0）。
static func put(g, seat: int, cid: String) -> int:
	g.no_enter = true
	var uid: int = g._summon(seat, cid)
	g.no_enter = false
	return uid


## 駒の数字を直した知らせ（画面は buff と同じ）。
static func ev_stats(g, u: Dictionary, da: int, dh: int) -> void:
	g._ev({"t": "buff", "uid": int(u.uid), "atk": int(u.atk), "hp": int(u.hp), "da": da, "dh": dh})
