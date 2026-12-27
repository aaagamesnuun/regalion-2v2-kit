extends SceneTree

const Cards = preload("res://src/tag/cards.gd")
const InkSheets = preload("res://src/battle/ink_sheets.gd")
const Suite = preload("res://tests/suite.gd")
const TRIGGERS := ["on", "link", "die"]
const TARGETS := [
	"pick_enemy_unit", "pick_enemy", "pick_ally", "pick_mate", "pick_enemy_big", "pick_enemy_hurt",
	"picked", "enemy_units", "ally_units", "other_units", "enemy_king", "my_king", "self",
]
const KEYWORDS := ["charge", "guard", "poison", "tough", "twin", "fly"]

var suite := Suite.new()


func _init() -> void:
	var box := Cards.box()
	var ids := {}
	var names := {}
	var inks := {}
	var cards: Array[Dictionary] = []
	suite.check(box.size() == 100, "box: exactly 100 cards")
	suite.check(Cards.tabas().size() == 20, "taba: exactly 20 groups")
	suite.check(Cards.DECK_SIZE == 20, "deck: exactly 20 cards")
	suite.check(Cards.pool_kws() == KEYWORDS, "keywords: six documented keywords")
	for taba in Cards.tabas():
		suite.check(taba.cards.size() == 5, "taba %s: five cards" % taba.id)
	for cid in box:
		var card := Cards.get_card(cid)
		suite.check(not ids.has(cid), "box: %s occurs in exactly one taba" % cid)
		ids[cid] = true
		if card.is_empty():
			suite.check(false, "box: unknown card %s" % cid)
			continue
		cards.append(card)
		suite.check(card.id == cid and not bool(card.token), "box: %s is a regular card" % cid)
		suite.check(not names.has(card.name), "box: unique name %s (%s)" % [card.name, cid])
		suite.check(not inks.has(card.ink), "box: unique ink %s (%s)" % [card.ink, cid])
		names[card.name] = true
		inks[card.ink] = true
		_check_ink(card, false)
		for kw in card.kw:
			suite.check(kw in Cards.pool_kws(), "%s: unknown keyword %s" % [cid, kw])
		for trigger in TRIGGERS:
			for op in card[trigger]:
				suite.check(_valid_effect(op), "%s.%s: invalid effect %s" % [cid, trigger, str(op)])
	for preset in ["a", "b"]:
		var deck := Cards.deck(preset)
		var seen := {}
		suite.check(deck.size() == Cards.DECK_SIZE, "preset %s: exactly 20 cards" % preset)
		for cid in deck:
			suite.check(ids.has(cid) and not seen.has(cid), "preset %s: %s is unique and in the box" % [preset, cid])
			seen[cid] = true
	_compare(cards)
	if Cards.use("night_m"):
		for cid in Cards.all_ids():
			_check_ink(Cards.get_card(cid), true)
	quit(suite.finish("cards"))


func _check_ink(card: Dictionary, allow_missing: bool) -> void:
	var ink := String(card.ink)
	var base := InkSheets.at(ink) + ink
	if not FileAccess.file_exists(base + ".json"):
		suite.check(allow_missing, "%s: missing %s.json" % [card.id, base])
		return
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
	suite.check(meta is Dictionary, "%s: invalid %s.json" % [card.id, base])
	if meta is Dictionary:
		var suffixes := [".webp", "_b.webp", "_d.png"] if bool(meta.get("paint", false)) else [".png", "_d.png"]
		for suffix in suffixes:
			suite.check(FileAccess.file_exists(base + suffix), "%s: missing %s%s" % [card.id, base, suffix])


func _valid_effect(op: Array) -> bool:
	if op.size() < 2 or not (op[0] is String and op[1] is String):
		return false
	var target := String(op[1])
	match String(op[0]):
		"draw":
			return target in ["me", "mate", "both"] and _numbers(op, 1)
		"heal":
			return target == "my_king" and _numbers(op, 1)
		"mana":
			return target.is_empty() and _numbers(op, 1)
		"summon":
			return bool(Cards.get_card(target).get("token", false)) and _numbers(op, 1)
		"kw":
			return target in TARGETS and op.size() == 3 and op[2] in Cards.pool_kws()
		"dmg", "sethp":
			return target in TARGETS and _numbers(op, 1)
		"buff":
			return target in TARGETS and _numbers(op, 2)
		"ready", "destroy", "copy", "bounce", "sleep":
			return target in TARGETS and op.size() == 2
	return false


func _numbers(op: Array, count: int) -> bool:
	return op.size() == 2 + count and op.slice(2).all(func(value): return value is int)


func _dominates(a: Dictionary, b: Dictionary) -> bool:
	if int(a.cost) > int(b.cost) or not b.kw.all(func(kw): return kw in a.kw):
		return false
	var is_unit: bool = a.kind == "m"
	if is_unit and (int(a.atk) < int(b.atk) or int(a.hp) < int(b.hp)):
		return false
	return int(a.cost) < int(b.cost) or a.kw.any(func(kw): return not kw in b.kw) 		or (is_unit and (int(a.atk) > int(b.atk) or int(a.hp) > int(b.hp)))


## 効果の順・発動条件は保ち、数値、引く人、単体除去の対象範囲だけの差を拾う。
func _similar_effects(a: Dictionary, b: Dictionary) -> bool:
	for trigger in TRIGGERS:
		var x: Array = a[trigger]
		var y: Array = b[trigger]
		if x.size() != y.size():
			return false
		for i in x.size():
			if x[i].size() != y[i].size() or x[i][0] != y[i][0]:
				return false
			if x[i][1] != y[i][1]:
				var targets := [x[i][1], y[i][1]]
				var draw_swap: bool = x[i][0] == "draw" and "me" in targets and "mate" in targets
				var removal_scope: bool = x[i][0] == "destroy" and targets.all(
					func(t): return t in ["pick_enemy_unit", "pick_enemy_big", "pick_enemy_hurt"])
				if not draw_swap and not removal_scope:
					return false
			for j in range(2, x[i].size()):
				if x[i][j] != y[i][j] and not (x[i][j] is int and y[i][j] is int):
					return false
	return true


func _describe(c: Dictionary) -> String:
	var stats := " %d/%d" % [c.atk, c.hp] if c.kind == "m" else ""
	return "%s %s (%d%s %s on=%s link=%s die=%s)" % [
		c.id, c.name, c.cost, stats, "/".join(c.kw), str(c.on), str(c.link), str(c.die),
	]


func _compare(cards: Array[Dictionary]) -> void:
	var exact: Array[String] = []
	var near: Array[String] = []
	for i in cards.size():
		var a := cards[i]
		for j in range(i + 1, cards.size()):
			var b := cards[j]
			if a.kind != b.kind:
				continue
			if a.on == b.on and a.link == b.link and a.die == b.die:
				if _dominates(a, b):
					exact.append("%s > %s" % [_describe(a), _describe(b)])
				elif _dominates(b, a):
					exact.append("%s > %s" % [_describe(b), _describe(a)])
			elif _similar_effects(a, b):
				near.append("%s <> %s" % [_describe(a), _describe(b)])
	suite.check(exact.is_empty(), "strict upgrades: %d pairs" % exact.size())
	for pair in exact:
		print("  STRICT ", pair)
	print("  NEAR upgrades (%d pairs, review only)" % near.size())
	for pair in near:
		print("  NEAR ", pair)
