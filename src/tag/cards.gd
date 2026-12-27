extends RefCounted
## 2vs2 の札の窓口。札の中身は箱（src/tag/pools/<id>.gd・一覧は pool_list.gd）にあり、Cards.use(id) で切り替える。
## いつもの箱は100枚（全部ちがう札）。5枚ずつ20の「束」に分かれる（tabas()）。デッキは20枚。
## 名前は Ink Studio の場面の名前。ink＝場面の id（絵は art/ink/<id>.png）。
## kind: m＝駒／s＝呪文。 kw: charge 突撃・guard 守護・poison 猛毒・tough 不屈・twin 連撃・fly 飛行
## on＝出たとき（呪文は使ったとき）、link＝連携（この手番に相方がすでに札を出していれば、追加で起きる）、die＝倒れたとき、
## start＝味方の手番の始め、end＝味方の手番の終わり、attack＝この駒が攻撃するとき（picked＝攻撃する相手）。
## それ以外のキーは、拡張（src/tag/ext/*.gd の trig_defs）にある名前なら「出すときに条件を見る効果」（link と同じ扱い。trigs_of(c)）。
## 知らないキーも札に残る（拡張のモジュールが自分で読む）。キーワード・条件・効果の言葉は拡張が持つ（芯は ext/core.gd）。
## 効果は [op, 対象, 数…] の並び。
##   op：dmg ダメージ／heal 味方の王を回復／buff +攻撃/+体力（攻撃力は0まで）／kw キーワードを与える／ready その手番に攻撃できる／draw 引く（me・mate・both）
##       summon 駒を出す／destroy 倒す（不屈なら体力1で残る）／sethp 体力をその数にする／copy 対象と同じ攻撃力・体力になる
##       bounce 持ち主の手札に戻す／mana この手番のマナを増やす／sleep 次の味方の手番も攻撃できない
##   対象：pick_enemy_unit 敵の駒1体を選ぶ／pick_enemy 敵の駒か王を選ぶ／pick_ally 味方の駒1体／pick_mate 相方の駒1体
##         pick_enemy_big 攻撃力5以上の敵の駒／pick_enemy_hurt 傷ついている敵の駒／picked 選んだ対象
##         enemy_units 敵の駒すべて／ally_units ほかの味方の駒すべて／other_units ほかの駒すべて（敵も味方も）／enemy_king／my_king／self
## 箔（＋）：id の後ろに + が付いた札（"c01+"）。パックから出るときに確率で付く。駒は +1/+1、呪文はコスト-1（1つにつき）。

const PoolList = preload("pool_list.gd")
const V040 = preload("pools/v040.gd")
const Ext = preload("ext.gd")
const Core = preload("ext/core.gd")
const Colors = preload("colors.gd")

const FX_BASE := ["on", "link", "die", "start", "end", "attack"]
const LINK_DESC := Core.LINK_DESC
const PLUS_DESC := "箔つきの札。駒は +1/+1、呪文はコスト-1。"
const BOARD_DESC := "場は7体まで。空きのぶんまで出る。"
## 伏せて出した駒（裏）。u.cid がこれになり、表の札は u.flags.real。
const DOWN := {"id": "_down", "name": "伏せた駒", "ink": "", "kind": "m", "cost": 2, "atk": 2, "hp": 2, "kw": [], "text": "",
	"token": true, "plus": 0, "base": "_down", "on": [], "link": [], "die": [], "start": [], "end": [], "attack": [], "trigs": [], "down_ok": false}
## 試合の決まり（パターンの rules）の名前と一文。
const RULE_NAME := {"steal_rights": "横取り権", "trap": "罠", "personal_mana": "自分のゴールド"}
const RULE_DESC := {
	"steal_rights": "敵がコスト4以上の駒を出したとき、チームで試合に2回、その駒を奪える。奪われた側は払ったゴールドが戻る。",
	"trap": "伏せて置く。敵の手番に条件が起きたら、使うかどうかを選ぶ。",
	"personal_mana": "共有のゴールドとは別に、その人だけのゴールドが毎手番ある（持ち越さない）。",
}
const TRAP_WHEN := {"attack": "敵の駒が攻撃したとき", "spell": "敵が呪文を使ったとき", "summoned": "敵が駒を出したとき"}

const DECK_SIZE := 20
## 作り方ごとの山の名前（プリセットの名前は箱の PRESET_NAME）。
const BUILD_DECK_NAME := {"sealed": "シールドの山", "draft": "ドラフトの山", "solo": "ドラフトの山", "custom": "作った山"}

## 古い読み方（いつもの箱の中身のまま。箱を切り替えても変わらない）。新しく使わない：関数（pool_kws・tabas・deck・preset_name…）を使う。
const KW := V040.KW
const TABA := V040.TABA
const PRESET := V040.PRESET
const DECK_NAME := {"a": "牙の組", "b": "甲羅の組", "sealed": "シールドの山", "draft": "ドラフトの山", "solo": "ドラフトの山", "custom": "作った山"}
const DECK_NOTE := V040.PRESET_NOTE
const KW_NAME := Core.KW_NAME
const KW_DESC := Core.KW_DESC
const KW_MARK := Core.KW_MARK

static var _pool = null          # いまの箱（pools/<id>.gd のスクリプト）
static var _all: Dictionary = {}
static var _tide_again := false
static var next_tide_again := false
static var _taba_of: Dictionary = {}
static var _rate: Dictionary = {}
static var _color: Dictionary = {}     # 札の色の控え
static var _uses: Dictionary = {}      # いまの箱の札が使う言葉（_note_uses）
## いまの卓の「山の色」（0＝色の決まりなし。2・3＝その色数まで）。卓（table.gd）が構築・試合の頭に入れる。
## 札の紋・説明の「色」は、これが 0 より大きいときだけ出す（色の決まりがオフの卓では、札の見た目を変えない）。
static var color_limit := 0


static func _add(id: String, name: String, ink: String, kind: String, cost: int, atk: int, hp: int, kw: Array, text: String, fx: Dictionary = {}) -> void:
	var c := {"id": id, "name": name, "ink": ink, "kind": kind, "cost": cost, "atk": atk, "hp": hp, "kw": kw, "text": text,
		"token": bool(fx.get("token", false)), "plus": 0, "base": id}
	for k in fx:
		if k != "token":
			c[k] = fx[k]
	for k in FX_BASE:
		if not c.has(k):
			c[k] = []
	var trigs: Array = []
	for t in Ext.trig_keys():
		if c.has(t) and c[t] is Array and not (c[t] as Array).is_empty():
			if not bool(Ext.trig_def(t).get("passive", false)):
				trigs.append(t)
	c["trigs"] = trigs
	c["down_ok"] = Ext.can_down(c)      # 伏せて出せるか（伏せのキーワード）
	if Ext.can_ride(c):
		c["ride_ok"] = true             # 味方の駒に乗せて出せるか（騎乗のキーワード。持つ札だけに付くキー）
	if String(c.kind) == "m" and not (c.on as Array).is_empty() and String(c.on[0][0]) == "offer":
		c["room_ok"] = true             # 出たときに味方を1体捧げる駒：場がいっぱいでも出せる（捧げて空いた所に入る）
	_note_uses(c)
	_all[id] = c


## この札が使う言葉（効果欄のキー・効果 op・対象・キーワード）を、いまの箱の覚え _uses に書く。
static func _note_uses(c: Dictionary) -> void:
	var checks := {}
	var play_context := false
	for k in c.kw:
		_uses[String(k)] = true
	for k in c:
		if c[k] is Array and k != "kw" and k != "trigs" and not (c[k] as Array).is_empty():
			_uses[String(k)] = true
			for op in flat_ops(c[k]):
				for x in op:
					if x is String and x != "":
						_uses[String(x)] = true
				if k == "on" or (c.trigs as Array).has(k):
					if String(op[0]) == "if" and bool(Ext.trig_def(String(op[1])).get("snapshot", false)):
						checks[String(op[1])] = true
					if String(op[0]) == "toss" and String(c.kind) == "s":
						play_context = true
	if not checks.is_empty():
		c["inline_conds"] = checks
	if play_context:
		c["play_context"] = true
	if not _uses.has("_mitori"):
		for word in ["gaze", "count1", "count2", "count3", "count4", "count5", "toss", "stone", "vanish",
				"gazes", "each_gaze", "countplus", "always"]:
			if _uses.has(word):
				_uses["_mitori"] = true
				Ext.set_pool_hooks("_mitori", true)
				break


## 効果の並びを、中に入った効果（["if", 条件, [効果…]] など）ごとほどいた一覧。
static func flat_ops(ops: Array) -> Array:
	var out: Array = []
	for op in ops:
		if not (op is Array):
			continue
		out.append(op)
		for x in op:
			if x is Array and not (x as Array).is_empty() and (x as Array)[0] is Array:
				out.append_array(flat_ops(x))
	return out


## いまの箱に、その言葉（効果欄のキー・op・対象・キーワード）を使う札があるか。拡張が「関係ない箱では何もしない」ために見る。
static func uses(word: String) -> bool:
	if _all.is_empty():
		_build()
	return _uses.has(word)


## いまの箱に、運のからむ効果（さいころ・でたらめ）の札があるか。
static func has_luck() -> bool:
	if _all.is_empty():
		_build()
	if not _uses.has("_luck"):
		_uses["_luck"] = _uses.keys().any(func(w): return String(w).begins_with("rand_") or String(w) in ["dice", "pings"])
	return _uses["_luck"]


## 箱の印（箱のデータ FLAGS := {"charge_wakes": true …}。無ければ false）。
static func flag(key: String) -> bool:
	return bool((_pool_const("FLAGS", {}) as Dictionary).get(key, false))


static func _cur():
	if _pool == null:
		_pool = PoolList.LIST[0]
	return _pool


static func _build() -> void:
	var p = _cur()
	if String(p.ID) == "night_u":
		p.build(_add, _tide_again)
	else:
		p.build(_add)
	_add(COIN, "コイン", "b102", "s", 0, 0, 0, [], "この手番、共有ゴールド+1。", {"on": [["mana", "", 1]], "token": true})
	for t in p.TABA:
		for id in t.cards:
			_taba_of[id] = t


# ---------------------------------------------------------------- 箱
## 箱を切り替える（無い id なら false で、何も変えない）。Game.setup の前に呼ぶ。
static func use(pool: String) -> bool:
	for p in PoolList.LIST:
		if String(p.ID) == pool:
			if p != _cur():
				_pool = p
				if _uses.has("_mitori"):
					Ext.set_pool_hooks("_mitori", false)
				_all.clear()
				_taba_of.clear()
				_rate.clear()
				_color.clear()
				_uses.clear()
				_tide_again = false
				Ext.set_pool_hooks("_blood", pool == "night_k")
				Ext.set_pool_hooks("_tide", pool == "night_u")
				Ext.set_pool_hooks("_omen", pool == "night_s")
			return true
	return false


## 試験用：いまの箱を、同じ箱の前の版の中身に差し替える（use で箱を切り替えると外れる）。
static func pin(data) -> void:
	_pool = data
	for d in [_all, _taba_of, _rate, _color, _uses]:
		d.clear()


static func set_tide_again(enabled: bool) -> void:
	if pool_id() != "night_u" or enabled == _tide_again:
		return
	_tide_again = enabled
	_all.clear()
	_rate.clear()
	_uses.clear()


static func pool_id() -> String:
	return String(_cur().ID)


## 札にも構築にも色を使わない箱（部屋のつまみより優先）。
static func uncolored() -> bool:
	return flag("blood_rules") or flag("uncolored")


## 箱の一覧 [{id, name, by, note, kws, can_build}]。
static func pools() -> Array:
	var out: Array = []
	for p in PoolList.LIST:
		out.append({"id": String(p.ID), "name": String(p.NAME), "by": String(p.BY), "note": String(p.NOTE),
			"kws": (p.KW as Array).duplicate(), "can_build": (p.TABA as Array).size() == 20})
	return out


## どの箱にも付く、いつもの決まり：
## 1手番目は、先攻も後攻も 共有 1＋自分 1。先後の差は、後攻に配る札「コイン」で埋める。
## 箱の RULES・BUILD_RULES が勝つ。
const BASE_RULES := {"personal_mana": 1, "second_coin": 0, "coins": 1}
const COIN := "coin"             # 後攻に配る札（どの箱にもある。Game の cfg.coins）


## いまの箱に付いてくるルールの上書き（Game.CFG に足すもの）。
static func pool_rules(build: String = "preset") -> Dictionary:
	var rules: Dictionary = BASE_RULES.merged(_cur().RULES as Dictionary, true)
	rules.merge((_pool_const("BUILD_RULES", {}) as Dictionary).get(build, {}), true)
	return rules


## プリセットの山の名前の一覧（"a"・"b" …）。
static func presets() -> Array:
	return (_cur().PRESET as Dictionary).keys()


## 山の名前（プリセットなら箱の名前、"sealed" などなら作り方の名前。知らなければ ""）。
static func preset_name(k: String) -> String:
	var names: Dictionary = _cur().PRESET_NAME
	if names.has(k):
		return String(names[k])
	return String(BUILD_DECK_NAME.get(k, ""))


static func preset_note(k: String) -> String:
	return String((_cur().PRESET_NOTE as Dictionary).get(k, ""))


## 束の一覧 [{id, name, note, cards}]（無い箱は []）。
static func tabas() -> Array:
	return _cur().TABA


## いまの箱の札の id すべて（トークンも。書いた順）。
static func all_ids() -> Array:
	if _all.is_empty():
		_build()
	var out: Array = []
	for id in _all:
		if int(_all[id].plus) == 0:
			out.append(String(id))
	return out


## 束が20個ある＝シールド・束・ドラフト・総当たりが出来る箱か。
static func can_build() -> bool:
	return (_cur().TABA as Array).size() == 20

static func base_of(id: String) -> String:
	return id.rstrip("+")


static func plus_of(id: String) -> int:
	return id.length() - id.rstrip("+").length()


static func get_card(id: String) -> Dictionary:
	if _all.is_empty():
		_build()
	if _all.has(id):
		return _all[id]
	if id == "_down":
		return DOWN
	var p := plus_of(id)
	if p <= 0 or not _all.has(base_of(id)):
		return {}
	# 箔つき：駒は +1/+1、呪文はコスト-1（1つにつき）
	var c: Dictionary = (_all[base_of(id)] as Dictionary).duplicate(true)
	c["id"] = id
	c["plus"] = p
	c["name"] = String(c.name) + "＋".repeat(p)
	if String(c.kind) == "m":
		c["atk"] = int(c.atk) + p
		c["hp"] = int(c.hp) + p
	else:
		c["cost"] = maxi(0, int(c.cost) - p)
	_all[id] = c
	return c


## プリセットのデッキ（"a"・"b"）。
static func deck(which: String) -> Array:
	return ((_cur().PRESET as Dictionary).get(which, []) as Array).duplicate()


## 箱の札（束の順。束の無い箱は、トークンを除いて書いた順）。
static func box() -> Array:
	var out: Array = []
	for t in tabas():
		out.append_array(t.cards)
	if out.is_empty():
		if _all.is_empty():
			_build()
		for id in _all:
			var c: Dictionary = _all[id]
			if not bool(c.token) and int(c.plus) == 0:
				out.append(String(id))
	return out


## その札が入っている束（無ければ {}）。
static func taba_of(id: String) -> Dictionary:
	if _all.is_empty():
		_build()
	return _taba_of.get(base_of(id), {})


## その札が、出すときに選ぶ対象の種類（"" なら選ばない）。条件つきの効果は、いま合っている条件のぶんだけ見る。
## active＝いま合っている条件のキーの Array（g.conds の true のキー）か、その Dictionary。前の呼び方（bool＝連携が乗っているか）も通す。
static func pick_of(c: Dictionary, active = false, checks: Dictionary = {}) -> String:
	var pick := _pick_ops(c.on, checks)
	if pick != "":
		return pick
	var keys: Array = []
	if active is bool:
		if active:
			keys = ["link"]
	elif active is Dictionary:
		for k in active:
			if active[k]:
				keys.append(k)
	else:
		keys = active
	for t in trigs_of(c):
		if keys.has(t):
			pick = _pick_ops(c[t], checks)
			if pick != "":
				return pick
	return ""


static func _pick_ops(ops: Array, checks: Dictionary) -> String:
	for op in ops:
		var who := String(op[1])
		if who.begins_with("pick_"):
			return who
		if String(op[0]) == "if" and bool(checks.get(who, false)):
			var pick := _pick_ops(op[2], checks)
			if pick != "":
				return pick
	return ""


## 血で払う追加コスト。箔つきも同じ数を払う。
static func blood_cost(id: String) -> int:
	return int(get_card(id).get("blood", 0))


static func has_link(c: Dictionary) -> bool:
	return not (c.link as Array).is_empty()


## 駒を出すだけの呪文か（場が満員なら出せない）。出たとき・条件つきの効果が全部 summon。
## active＝いま成立している条件のキー（null なら全部の条件の行を見る）。いま起きる効果が召集だけなら true。
static func summon_only(c: Dictionary, active = null) -> bool:
	if String(c.kind) != "s":
		return false
	var n := 0
	for k in ["on"] + (trigs_of(c) if active == null else active):
		for op in c[k]:
			if String(op[0]) != "summon" and not (flag("blood_rules") and String(op[0]) == "regrave" and String(op[2]) == "field"):
				return false
			n += 1
	return n > 0


## 駒を出す効果がある札か（説明に「場は7体まで」を出す）。
static func summons(c: Dictionary) -> bool:
	for k in FX_BASE + trigs_of(c) + Ext.fx_keys():
		for op in flat_ops(c.get(k, [])):
			if op.size() > 1 and (String(op[0]) == "summon" or (flag("blood_rules") and String(op[0]) == "regrave" and String(op[2]) == "field")):
				return true
	return false


## マナを増やすだけの呪文か（ボットが、使いどころを見るため）。
static func mana_only(c: Dictionary) -> bool:
	return String(c.kind) == "s" and (c.on as Array).size() == 1 and String(c.on[0][0]) == "mana"


## 「相方」が関わる札か（連携・相方の駒を選ぶ・相方が引く）。
static func mate_word(c: Dictionary) -> bool:
	if has_link(c):
		return true
	for op in (c.on as Array) + (c.die as Array):
		if String(op[1]) in ["pick_mate", "mate", "both"]:
			return true
	return false


## 札の文（フレーバー。箱のデータ FLAVOR := {"<札の id>": "…"}）。効果には関係ない。無い箱・無い札は ""。
static func flavor(id: String) -> String:
	if _tide_again and base_of(id) == "nu181":
		return String(_cur().OLD_HEADLINER_FLAVOR)
	return String((_pool_const("FLAVOR", {}) as Dictionary).get(base_of(id), ""))


## 説明の一覧 [[名前, 説明], …]（札のキーワードと連携と箔）。
static func glossary(c: Dictionary, kws: Array) -> Array:
	var out: Array = []
	for k in kws:
		if not Ext.kw_def(k).is_empty():
			out.append([kw_name(k), kw_desc(k)])
	for t in pool_trigs():
		if c.has(t) and bool(Ext.trig_def(t).get("passive", false)):
			out.append([trig_name(t), trig_desc(t)])
	for t in trigs_of(c):
		out.append([trig_name(t), trig_desc(t)])
	if String(c.kind) == "t":
		out.append(["罠", RULE_DESC.trap])
	out.append_array(words_in(String(c.text)))
	if summons(c):
		out.append(["場", BOARD_DESC])
	if int(c.get("plus", 0)) > 0:
		out.append(["＋", PLUS_DESC])
	if color_text(String(c.id)) != "":
		out.append([color_text(String(c.id)), color_desc()])
	return out


# ---------------------------------------------------------------- ボットの目安（ドラフトで取る・シールドで分けるとき）
## 効果の値打ち（駒の攻撃力・体力1点ぶんを 1 として数える）。
static func _fx_value(ops: Array) -> float:
	var v := 0.0
	for op in ops:
		var who := String(op[1]) if op.size() > 1 else ""
		match String(op[0]):
			"dmg":
				var n := float(op[2])
				if who == "my_king":
					v -= n * 0.9
				elif who == "enemy_units":
					v += n * 3.5
				elif who == "other_units":
					v += n * 1.6
				elif who == "enemy_king":
					v += n * 0.8
				else:
					v += n * 1.5
			"heal":
				v += float(op[2]) * 0.55
			"buff":
				var b := absf(float(op[2])) + absf(float(op[3]))
				v += b * (2.2 if who in ["ally_units", "enemy_units"] else 0.9)
			"kw":
				v += 1.6
			"ready":
				v += 1.5
			"draw":
				v += float(op[2]) * (4.9 if who == "both" else 2.6)
			"summon":
				var t: Dictionary = _all.get(String(op[1]), {})
				v += float(op[2]) * (float(t.get("atk", 1)) + float(t.get("hp", 1)) + float((t.get("kw", []) as Array).size())) * 0.9
			"destroy":
				v += 7.5 if who == "pick_enemy_unit" else 5.0
			"sethp":
				v += 4.0
			"copy":
				v += 2.5
			"bounce":
				v += 4.0
			"mana":
				v += 1.2
			"sleep":
				v -= 3.0
			"cancel":
				v += 4.0
			_:
				v += Ext.op_value(op)      # 拡張の効果（op_value の口。無ければ 0）
	return v


## 札の強さの目安（コストを払ったあとの得。大きいほど良い）。
static func rate(id: String) -> float:
	if _rate.has(id):
		return _rate[id]
	var c := get_card(id)
	if c.is_empty():
		return -9.0
	# 箱が測定した点（RATE）を持っていれば、それが先。箔のぶんは、式の点の差だけ足す
	var known: Dictionary = _pool_const("RATE", {})
	if known.has(base_of(id)) and not (_tide_again and base_of(id) == "nu181"):
		_rate[id] = float(known[base_of(id)]) + (_rate_calc(id) - _rate_calc(base_of(id)) if plus_of(id) > 0 else 0.0)
		return _rate[id]
	_rate[id] = _rate_calc(id)
	return _rate[id]


## 札の文から計算した点（測定の無い箱）。
static func _rate_calc(id: String) -> float:
	var c := get_card(id)
	var v := _fx_value(c.on) + _fx_value(c.die) * 0.7
	for t in trigs_of(c):
		v += _fx_value(c[t]) * 0.6        # 条件つき（連携・先陣…）は、乗らないこともある
	for k in ["start", "end"]:
		if not (c[k] as Array).is_empty():
			v += _fx_value(c[k]) * 1.5    # 毎手番
	if not (c.attack as Array).is_empty():
		v += _fx_value(c.attack)
	if String(c.kind) == "t":
		v += _fx_value(c.get("trap", [])) * 0.8     # 起きないこともある
	if not (c.get("flip", []) as Array).is_empty():
		v += _fx_value(c.flip) * 0.6
	for k in Ext.fx_keys():       # 拡張が名乗った効果欄（words() の fx。重みは fx_rate）
		if c.has(k) and float(Ext._fx_rate[k]) != 0.0:
			v += _fx_value(c[k]) * float(Ext._fx_rate[k])
	if String(c.kind) == "m":
		v += float(c.atk) * 1.05 + float(c.hp) * 0.95
	v += Ext.card_rate(c)
	# 箔のぶんは、元の札のコストで割り引く（呪文の箔はコストが下がっている）
	var base: Dictionary = _all[base_of(id)]
	v -= float(base.cost) * 2.05 + 0.8
	if String(c.kind) == "s":
		v += float(int(base.cost) - int(c.cost)) * 1.2
	return v


# ---------------------------------------------------------------- 箱とキーワードの読み口（ver0.6.0〜）
## 画面・ボット・道具は、キーワードや箱の中身を「ここの関数」から読む（KW_NAME などの定数をじかに読まない）。
## 箱（札の組）は試合ごとに切り替わる。中身の持ち方は変わっても、この読み口の形は変えない。

## キーワードの表示名・説明・駒の上に出す1文字。知らないキーワードは id をそのまま返す。
static func kw_name(k: String) -> String:
	return String(Ext.kw_def(k).get("name", k))


static func kw_desc(k: String) -> String:
	return String(Ext.kw_def(k).get("desc", ""))


static func kw_mark(k: String) -> String:
	return String(Ext.kw_def(k).get("mark", kw_name(k).substr(0, 1)))


## いまの箱で使うキーワードの id（凡例・遊び方の1枚に使う。6つ以下）。
static func pool_kws() -> Array:
	return (_cur().KW as Array).duplicate()


## 条件つきの効果（連携・先陣・締め…）。札の効果のキー（"link" など）で引く。
static func trig_name(t: String) -> String:
	return String(Ext.trig_def(t).get("name", t))


## 手札の上の小札に出す短い名前（trig_defs の "tab"。無ければ名前のまま）。
static func trig_tab(t: String) -> String:
	return String(Ext.trig_def(t).get("tab", trig_name(t)))


static func trig_desc(t: String) -> String:
	return String(Ext.trig_def(t).get("desc", ""))


## いまの箱で使う条件つきの効果のキー。
static func pool_trigs() -> Array:
	return (_cur().TRIG as Array).duplicate()


## キーワードでも条件でもない、この箱の言葉 {"王冠": "一文", …}（箱のデータ WORDS。札の文にその字があれば、説明に出る）。
static func pool_words() -> Dictionary:
	var words: Dictionary = _pool_const("WORDS", {})
	if pool_id() == "night_m":
		return preload("ext/mitori.gd").WORDS.merged(words, true)
	return words


## その文に出てくる「この箱の言葉」[[言葉, 一文], …]。文の中の形がちがう言葉（捧げる → 捧げて）は、箱の WORD_RE に形を書く。
static func words_in(text: String) -> Array:
	var out: Array = []
	var words := pool_words()
	if words.is_empty() or text == "":
		return out
	var forms: Dictionary = _pool_const("WORD_RE", {})
	for w in words:
		var hit := false
		if forms.has(w):
			hit = RegEx.create_from_string(String(forms[w])).search(text) != null
		else:
			hit = text.contains(String(w))
		if hit:
			out.append([String(w), String(words[w])])
	return out


## その札が持っている条件つきの効果のキー（無ければ []）。
static func trigs_of(c: Dictionary) -> Array:
	return c.get("trigs", [])


# ---------------------------------------------------------------- レアリティとパック（二番勝負・設計書 design/formats/niban.md §4）
## 箱のデータ（任意）：RARITY := {"<札の id>": "C"|"U"|"R"|"M"}（書いていない札は "C"。表が無い箱は全部 "C"）、
##                   PACK := {"packs": 6, "size": 5, "slots": [重み, …]}（重み＝{"C": 65, "U": 27, "R": 8}。M を書かなければ神話は出ない）。
## 画面は定数をじかに読まず、ここの関数を使う。M（神話）は五夜の箱から（2026-12-22）。M の無い箱の抽選・乱数は変わらない。
const RARITY_ORDER := ["C", "U", "R", "M"]
const RARITY_MARK := {"C": "●", "U": "◆", "R": "★", "M": "☀"}
const RARITY_NAME := {"C": "コモン", "U": "アンコモン", "R": "レア", "M": "神話"}
const PACK_W_EACH := {"C": 65, "U": 27, "R": 8}            # 「1枚ごとに抽選」：5 枠とも
const PACK_DEFAULT := {"packs": 6, "size": 5}
const PACK_LIMIT_EACH := {"R": [1, 4]}
const PACK_COLOR_N := 8                                    # 山の色の決まりがある卓：8 パック＝40 枚
const PACK_LIMIT_COLOR := {"R": [1, 5]}
const BOT_CURVE_DEFAULT := [5, 12, 3]


static func _pool_const(key: String, fallback):
	var p = _cur()
	if p is Script:
		return (p as Script).get_script_constant_map().get(key, fallback)
	return fallback


## いまの箱にレアリティの表があるか（無ければ全部コモン。画面は印を出さない）。
static func has_rarity() -> bool:
	return not (_pool_const("RARITY", {}) as Dictionary).is_empty()


## いちばん上のほうの札か（レア・神話。めくるとき・見せ札で目立たせる）。
static func is_rare(id: String) -> bool:
	return has_rarity() and RARITY_ORDER.find(rarity(id)) >= 2


## 札のレアリティ "C"｜"U"｜"R"｜"M"（箔つきは元の札と同じ）。
static func rarity(id: String) -> String:
	var r := String((_pool_const("RARITY", {}) as Dictionary).get(base_of(id), "C"))
	return r if RARITY_ORDER.has(r) else "C"


static func rarity_mark(id: String) -> String:
	return String(RARITY_MARK[rarity(id)])


static func rarity_name(id: String) -> String:
	return String(RARITY_NAME[rarity(id)])


## パックの決まり {packs, size, slots: [{C,U,R}, …]}。mode＝"each"（1枚ごとに抽選・既定）｜"slot"（枠を決める）。
## 箱に PACK があれば、その数と枠の重みを使う（枠を決めるの指定は、部屋のつまみが先）。
## colors＝山の色の決まり（0＝なし）。ありなら 8 パック・レア 1〜5（箱の PACK に packs・limit があれば、そちらが先。colors.md §4-5・8）。
static func pack_def(mode: String = "each", colors: int = 0) -> Dictionary:
	var src: Dictionary = _pool_const("PACK", {})
	var n := int(src.get("size", PACK_DEFAULT.size))
	var out := {"packs": int(src.get("packs", PACK_COLOR_N if colors > 0 else PACK_DEFAULT.packs)), "size": n, "slots": []}
	if mode == "slot" and not bool(src.get("fixed_slots", false)):
		for i in n:
			out.slots.append({"C": 100} if i < n - 2 else ({"U": 100} if i == n - 2 else {"U": 70, "R": 30}))
	elif src.has("slots") and (src.slots as Array).size() == n:
		out.slots = (src.slots as Array).duplicate(true)
	else:
		for i in n:
			out.slots.append(PACK_W_EACH.duplicate())
	if mode != "slot" or bool(src.get("fixed_slots", false)):
		out["limit"] = (src.get("limit", PACK_LIMIT_COLOR if colors > 0 else PACK_LIMIT_EACH) as Dictionary).duplicate(true)      # 【1.1】レアは1人 1〜4 枚（1枚ごとに抽選のとき）
	return out


## 夜（箱の SIDES）：二番勝負の開封で席ごとに1つずつ配る、札のかたより [{id, name, note, own（自分の夜だけのパックの数）, cards}]。無い箱は []。
static func sides() -> Array:
	return _pool_const("SIDES", [])


static func side(id: String) -> Dictionary:
	for x in sides():
		if String(x.id) == id:
			return x
	return {}


## 山の形の目標（ボットの値踏み。§8【1.1】）：[コスト 0〜1, 2〜4, 5 以上] の枚数。箱が BOT_CURVE を持てばそれ。
static func bot_curve() -> Array:
	return (_pool_const("BOT_CURVE", BOT_CURVE_DEFAULT) as Array).duplicate()


# ---------------------------------------------------------------- 色（五色・山は2色まで。決まりの正は design/formats/colors.md）
## 札の色 "r"｜"u"｜"g"｜"p"｜"y"（無色とトークンは ""。箔つきは元の札と同じ）。
## 箱が COLOR := {"<札の id>": "r"…} を持てばそれが先、無ければ役者（ink）の色（colors.gd）。
static func color(id: String) -> String:
	if _color.has(id):
		return _color[id]
	var c := get_card(id)
	var out := ""
	if not c.is_empty() and not bool(c.token) and not uncolored():
		var own: Dictionary = _pool_const("COLOR", {})
		out = String(own.get(base_of(id), "")) if own.has(base_of(id)) else Colors.of_ink(String(c.ink))
	_color[id] = out
	return out


static func color_name(c: String) -> String:
	return String(Colors.get_def(c).get("name", "無色"))


## 紋の漢字1字（無色は ""）。箱が COLOR_MARK := {"y": "光"} を持てば、その色だけそちら。
static func color_mark(c: String) -> String:
	var own: Dictionary = _pool_const("COLOR_MARK", {})
	return String(own[c]) if own.has(c) else String(Colors.get_def(c).get("mark", ""))


static func color_hue(c: String) -> Color:
	return Colors.get_def(c).get("hue", Color("d9d4c5"))


## 枠の色（無色は灰）。
static func color_edge(c: String) -> Color:
	return Colors.EDGE.get(c, Colors.EDGE[""])


## 札の束にある色（五色の順。無色は数えない）。
static func colors_in(cids: Array) -> Array:
	var seen := {}
	for cid in cids:
		seen[color(String(cid))] = true
	return Colors.ORDER.filter(func(c): return seen.has(c))


## 「赤・青・緑」。
static func color_marks(cols: Array) -> String:
	return "・".join(cols.map(func(c): return color_name(String(c))))


## 山の色の合否（"" なら合格）。どの作り方もここを通す：色つきの札の色は cap 種類まで（無色は数えない。cap 0 は制限なし）。
static func color_why(cids: Array, cap: int) -> String:
	if cap <= 0:
		return ""
	var cols := colors_in(cids)
	return "" if cols.size() <= cap else "山の色は%dつまで（いま %s）" % [cap, color_marks(cols)]


## 札の説明に出す「色：赤」（色の決まりがオフの卓と、無色の札は ""）。
static func color_text(id: String) -> String:
	if color_limit <= 0 or color(id) == "":
		return ""
	return "色：%s" % color_name(color(id))


static func color_desc() -> String:
	return "山に入れられる色は%dつまで。" % color_limit


## 色のひとこと（箱の COLOR_NOTE。無い箱は ""）。
static func color_note(c: String) -> String:
	return String((_pool_const("COLOR_NOTE", {}) as Dictionary).get(c, ""))


## 色の組のひとこと（箱の PAIR_NOTE。順は問わない。無い箱は ""）。
static func pair_note(a: String, b: String) -> String:
	return String((_pool_const("PAIR_NOTE", {}) as Dictionary).get("".join(Colors.sorted([a, b])), ""))
