extends SceneTree
## 一覧の箱ごとに：札の id・絵・プリセット・束・キーワードと効果の言葉・完全な上位互換・ボット同士20戦。
## godot --headless --path . --script res://tests/test_pools.gd [-- --pool=night_a,night_b]（省けば全部の箱）

const Cards = preload("res://src/tag/cards.gd")
const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Ext = preload("res://src/tag/ext.gd")
const Suite = preload("res://tests/suite.gd")
const InkSheets = preload("res://src/battle/ink_sheets.gd")

const OPS := ["dmg", "heal", "buff", "kw", "ready", "draw", "summon", "destroy", "sethp", "copy", "bounce", "mana", "sleep", "gift", "debt", "save", "cancel"]
const TARGETS := [
	"", "me", "mate", "both",
	"pick_enemy_unit", "pick_enemy", "pick_ally", "pick_mate", "pick_enemy_big", "pick_enemy_hurt",
	"picked", "enemy_units", "ally_units", "other_units", "enemy_king", "my_king", "self", "ctx_unit",
]
const FX_KEYS := ["on", "die", "start", "end", "attack", "flip", "trap"]
const GAMES := 20

var suite := Suite.new()


func _init() -> void:
	var first := Cards.pool_id()
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pool="):
			only = Array(a.trim_prefix("--pool=").split(","))
	for p in Cards.pools():
		if not only.is_empty() and not only.has(String(p.id)):
			continue
		suite.check(Cards.use(String(p.id)), "use %s" % p.id)
		_pool(p)
	Cards.use(first)
	quit(suite.finish("pools"))


func _pool(p: Dictionary) -> void:
	var pid := String(p.id)
	var ids := Cards.all_ids()
	var seen := {}
	var kws := Cards.pool_kws()
	suite.check(kws.size() <= 6, "%s: 6 keywords or fewer" % pid)
	for k in kws:
		suite.check(Cards.kw_desc(k) != "", "%s: keyword %s has a description" % [pid, k])
	for t in Cards.pool_trigs():
		suite.check(Cards.trig_desc(t) != "", "%s: trigger %s has a description" % [pid, t])
	var cards: Array = []
	for cid in ids:
		suite.check(not seen.has(cid), "%s: unique id %s" % [pid, cid])
		seen[cid] = true
		var c := Cards.get_card(cid)
		var ink := String(c.ink)
		var pending := Cards.flag("art_pending") and not InkSheets.has_sheet(ink)
		for f in ([] if pending else _art_files(ink)):
			suite.check(FileAccess.file_exists(InkSheets.at(String(c.ink)) + String(c.ink) + f), "%s: %s ink %s%s" % [pid, cid, c.ink, f])
		for k in c.kw:
			suite.check(k in kws, "%s: %s keyword %s is in the pool" % [pid, cid, k])
		if String(c.kind) == "t":
			suite.check(String(c.get("when", "")) in Cards.TRAP_WHEN, "%s: %s trap when %s" % [pid, cid, c.get("when", "")])
		for key in _fx_keys(c):
			for op in c.get(key, []):
				suite.check(_valid_op(op, kws), "%s: %s.%s op %s" % [pid, cid, key, str(op)])
		if not bool(c.token):
			cards.append(c)
	var box := Cards.box()
	var in_box := {}
	for cid in box:
		suite.check(not in_box.has(cid), "%s: box has %s once" % [pid, cid])
		in_box[cid] = true
	for k in Cards.presets():
		var d := Cards.deck(String(k))
		suite.check(d.size() == Cards.DECK_SIZE, "%s: preset %s has 20 cards" % [pid, k])
		for cid in d:
			suite.check(in_box.has(cid), "%s: preset %s card %s is in the box" % [pid, k, cid])
		suite.check(Cards.preset_name(String(k)) != "", "%s: preset %s has a name" % [pid, k])
	var tabas := Cards.tabas()
	if not tabas.is_empty():
		suite.check(tabas.size() == 20, "%s: 20 taba" % pid)
		var n := 0
		for tb in tabas:
			suite.check((tb.cards as Array).size() == 5, "%s: taba %s has 5 cards" % [pid, tb.id])
			n += (tb.cards as Array).size()
		suite.check(n == box.size() and n == cards.size(), "%s: taba split the box exactly (%d / %d)" % [pid, n, cards.size()])
	_upgrades(pid, cards)
	_rarity(pid, box)
	_games(pid)


## 希少度と色の表：箱の札だけを書いているか・パックの枠と人数ぶんの上限下限が合っているか。
func _rarity(pid: String, box: Array) -> void:
	var consts: Dictionary = {}
	for p in Cards.PoolList.LIST:
		if String(p.ID) == pid:
			consts = (p as Script).get_script_constant_map()
	for key in ["RARITY", "COLOR"]:
		var t: Dictionary = consts.get(key, {})
		if t.is_empty():
			continue
		suite.check(t.size() == box.size() and box.all(func(c): return t.has(c)), "%s: %s covers the box exactly" % [pid, key])
	if not consts.has("RARITY"):
		return
	var have := {}
	for c in box:
		have[Cards.rarity(c)] = true
	var pk := Cards.pack_def("each", int(Cards.pool_rules().get("colors", 0)))
	for sl in pk.slots:
		for r in sl:
			suite.check(have.has(String(r)), "%s: pack slot rarity %s exists in the box" % [pid, r])
	for r in pk.limit:
		suite.check(have.has(String(r)) and int(pk.limit[r][0]) <= int(pk.limit[r][1]), "%s: pack limit %s" % [pid, r])


func _fx_keys(c: Dictionary) -> Array:
	var out: Array = FX_KEYS.duplicate()
	out.append_array(Cards.trigs_of(c))
	for k in Ext.fx_keys():
		if c.has(k):
			out.append(k)
	return out


func _valid_op(op, kws: Array) -> bool:
	if op is Array and (op as Array).size() == 1 and String(op[0]) == "cancel":
		return true
	# 中に効果を持つ効果（["if", 条件, [効果…]]・["offer", 対象, [効果…]]）：外と中の両方を見る
	if op is Array and (op as Array).size() == 3 and op[2] is Array and op[0] is String and op[1] is String:
		if String(op[0]) not in Ext.words().ops or not (op[2] as Array).all(func(x): return _valid_op(x, kws)):
			return false
		if String(op[0]) == "if":
			return String(op[1]) in Ext.trig_keys()
		return String(op[1]) in TARGETS or String(op[1]) in Ext.words().targets
	if not (op is Array) or (op as Array).size() < 2 or not (op[0] is String and op[1] is String):
		return false
	var name := String(op[0])
	if name not in OPS:
		return name in Ext.words().ops
	if name == "summon":
		return bool(Cards.get_card(String(op[1])).get("token", false))
	if String(op[1]) not in TARGETS and String(op[1]) not in Ext.words().targets:
		return false
	if name == "kw":
		return op.size() == 3 and op[2] in kws
	return true


## 完全な上位互換：同じ効果で、コストが同じか安く、攻撃力・体力・キーワードが全部同じか上。
func _upgrades(pid: String, cards: Array) -> void:
	var bad: Array = []
	for i in cards.size():
		for j in cards.size():
			if i != j and _dominates(cards[i], cards[j]):
				bad.append("%s > %s" % [cards[i].id, cards[j].id])
	suite.check(bad.is_empty(), "%s: strict upgrades %s" % [pid, str(bad)])


func _dominates(a: Dictionary, b: Dictionary) -> bool:
	if a.kind != b.kind or int(a.cost) > int(b.cost) or int(a.get("blood", 0)) > int(b.get("blood", 0)):
		return false
	for key in FX_KEYS + ["link", "when"]:
		if a.get(key) != b.get(key):
			return false
	for t in Cards.trigs_of(a) + Cards.trigs_of(b) + Ext.fx_keys():      # 「〜たび」のような、拡張が名乗った効果欄も比べる
		if a.get(t, []) != b.get(t, []):
			return false
	if not (b.kw as Array).all(func(k): return k in a.kw):
		return false
	if a.kind == "m" and (int(a.atk) < int(b.atk) or int(a.hp) < int(b.hp)):
		return false
	return int(a.cost) < int(b.cost) or (a.kw as Array).size() > (b.kw as Array).size() \
		or (a.kind == "m" and (int(a.atk) > int(b.atk) or int(a.hp) > int(b.hp)))


func _games(pid: String) -> void:
	var ps := Cards.presets()
	var pa := String(ps[0])
	var pb := String(ps[1 % ps.size()])
	var rules := Cards.pool_rules()
	var stuck := 0
	for i in GAMES:
		var g := Game.new()
		g.log_on = false
		g.setup(100 + i, [pa, pb, pa, pb], rules)
		var guard := 0
		while not bool(g.s.over) and guard < 200:
			Bot.run_turn(g, int(g.s.turn_team))
			guard += 1
		stuck += int(not bool(g.s.over))
	suite.check(stuck == 0, "%s: %d bot games all finish (stuck %d)" % [pid, GAMES, stuck])


## その札の絵に要るファイル：塗りの絵（json に paint）は WebP が2枚、色数を決めた絵は PNG が1枚。どちらも奥行きの _d.png がつく。
static func _art_files(id: String) -> Array:
	var p := InkSheets.at(id) + id + ".json"
	var meta = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
	if typeof(meta) == TYPE_DICTIONARY and bool(meta.get("paint", false)):
		return [".webp", "_b.webp", "_d.png"]
	return [".png", "_d.png"]
