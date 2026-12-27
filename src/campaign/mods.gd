extends RefCounted
## 派生札は文字列だけで復元する。Cardsへの逆参照を避け、札データだけを読む。
const H = preload("res://src/rules/cards_h.gd")
const Q = preload("res://src/rules/cards_q.gd")
const KEYWORDS := ["charge", "pierce", "tough", "lurk"]
static var _cache: Dictionary = {}

static func parse(id: String) -> Dictionary:
	var parts := id.split("~")
	var out := {"base": parts[0], "a": 0, "h": 0, "kw": []}
	for p in parts.slice(1):
		if p.begins_with("a") and p.substr(1).is_valid_int():
			out.a += maxi(0, int(p.substr(1)))
		elif p.begins_with("h") and p.substr(1).is_valid_int():
			out.h += maxi(0, int(p.substr(1)))
		elif p.begins_with("k") and p.substr(1) in KEYWORDS and not out.kw.has(p.substr(1)):
			out.kw.append(p.substr(1))
	out.kw.sort()
	return out

static func make(base_id: String, changes: Dictionary) -> String:
	var p := parse(base_id)
	p.a += maxi(0, int(changes.get("a", 0)))
	p.h += maxi(0, int(changes.get("h", 0)))
	for k in changes.get("kw", []):
		if k in KEYWORDS and not p.kw.has(k):
			p.kw.append(k)
	p.kw.sort()
	var id := String(p.base)
	if p.a > 0:
		id += "~a%d" % p.a
	if p.h > 0:
		id += "~h%d" % p.h
	for k in p.kw:
		id += "~k" + k
	return id

static func card(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var p := parse(id)
	var base: Dictionary = Q.get_card(p.base) if Q.has(p.base) else H.get_card(p.base)
	if base.is_empty():
		return {}
	var c := base.duplicate(true)
	c.id = make(id, {})
	c["base"] = p.base
	c["plus"] = int(p.a) + ceili(float(p.h) / 2.0)
	c["foil"] = true
	c["grafted"] = p.kw.duplicate()
	c.name = String(base.name) + "＋".repeat(c.plus)
	c.atk += int(p.a)
	c.hp += int(p.h)
	for k in p.kw:
		if not c.kw.has(k):
			c.kw.append(k)
	c.pw = float(c.pw) + float(p.a) * 0.5 + float(p.h) * 0.25 + p.kw.size() * 0.5
	_cache[id] = c
	return c

static func _base_card(id: String) -> Dictionary:
	return card(id) if id.contains("~") else (Q.get_card(id) if Q.has(id) else H.get_card(id))

static func can_whet(id: String) -> bool:
	var c := _base_card(id)
	var p := parse(id)
	return c.get("kind", "") == "m" and int(p.a) + ceili(float(p.h) / 2.0) < 2

static func whet(id: String, stat: String) -> String:
	if not can_whet(id) or stat not in ["a", "h"]:
		return id
	return make(id, {stat: 1 if stat == "a" else 2})

static func _transfer(from_id: String, to_id: String) -> Array:
	var a := _base_card(from_id)
	var b := _base_card(to_id)
	var out: Array = []
	if a.get("kind", "") != "m" or b.get("kind", "") != "m":
		return out
	for k in a.kw:
		if k in KEYWORDS and not b.kw.has(k):
			out.append(k)
	out.sort()
	return out

static func can_graft(from_id: String, to_id: String) -> bool:
	var kw := _transfer(from_id, to_id)
	return not kw.is_empty() and parse(to_id).kw.size() + kw.size() <= 2

static func graft(from_id: String, to_id: String) -> String:
	return make(to_id, {"kw": _transfer(from_id, to_id)}) if can_graft(from_id, to_id) else to_id
