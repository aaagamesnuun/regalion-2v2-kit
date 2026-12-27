extends RefCounted
## 騎乗（五夜の箱 e「竜と迷宮」）：出すとき、味方の駒1体に乗せてもよい（1体になる）。
##   乗せたとき：乗られた駒の uid・起きているか・受けたダメージはそのまま。攻撃力・体力・キーワードを足す（騎乗は残さない）。
##   乗せた札の「出たとき」「連携」は、合体した駒の効果として起きる。倒れたら両方いなくなる。手札に戻るのは乗られた駒の札だけ。
##   突撃を足されたら、出たばかりの駒もその手番から攻撃できる（この箱の「突撃を与える」と同じ）。
## 状態：u.flags.mount＝乗せた札の id（いちばん新しい1枚。画面とボットが読む）。

const F = preload("_fire.gd")


func kw_defs() -> Dictionary:
	return {
		"ride": {"name": "騎乗", "desc": "出すとき、味方の駒1体に重ねてもよい。攻撃力・体力・キーワードを足す。元の駒が攻撃できるなら、すぐに攻撃できる。", "mark": "騎",
			"ride": true, "unit": [0.0, 0.0, 0.0], "rate": [0.6, 0.12, 0.0]},
	}


func ride(g, seat: int, c: Dictionary, uid: int) -> int:
	var u: Dictionary = g.find_unit(uid)
	if u.is_empty():
		return 0
	u.atk = int(u.atk) + int(c.atk)
	u.hp = int(u.hp) + int(c.hp)
	u.max_hp = int(u.max_hp) + int(c.hp)
	u.flags["mount"] = String(c.id)
	var fresh: Array = []
	for k in c.kw:
		if String(k) == "ride":
			continue
		if not (u.kw as Array).has(k):
			(u.kw as Array).append(k)
			fresh.append(k)
		if String(k) == "charge" and bool(u.sick) and not u.has("nap") and int(u.get("sleep", 0)) <= 0:
			u.sick = false
		if String(k) == "tough":
			u.tough = true
	g._ev({"t": "ride", "uid": uid, "seat": seat, "cid": String(c.id), "atk": int(u.atk), "hp": int(u.hp), "da": int(c.atk), "dh": int(c.hp), "kw": fresh})
	return uid


## 乗せる値打ち：すぐ殴れる駒に乗せれば、その手番に打点になる（別々に出すより、そのぶん良い）。場の枠も1つ空く。
func unit_value(_g, u: Dictionary) -> float:
	var f: Dictionary = u.flags
	if f.is_empty() or not f.has("mount"):
		return 0.0
	return 0.9 if not bool(u.sick) and int(u.attacks) == 0 else 0.3


