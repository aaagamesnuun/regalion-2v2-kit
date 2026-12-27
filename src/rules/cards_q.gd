extends RefCounted
## ひとり旅のはじまりの札。pool=h として同じキーワード・本文の道具を使う。
const DATA := [
	["q01", "見習いの槍持ち", 1, 2, 3, "ks01", 1.8],
	["q02", "藪の蛇", 1, 3, 1, "dk01", 1.6],
	["q03", "薪割り", 1, 1, 4, "ky04", 1.7],
	["q04", "使い走り", 0, 1, 1, "nu02", 1.0],
]
static var _all: Dictionary = {}

static func all() -> Dictionary:
	if _all.is_empty():
		for d in DATA:
			_all[d[0]] = {"id": d[0], "name": d[1], "kind": "m", "cost": d[2], "atk": d[3], "hp": d[4],
				"rar": "", "reg": false, "art": d[5], "pw": d[6], "kw": [], "line": "", "text": "", "aim": "", "pool": "h"}
	return _all

static func has(id: String) -> bool:
	return all().has(id)

static func get_card(id: String) -> Dictionary:
	return all().get(id, {})

static func ids() -> Array:
	return all().keys()
