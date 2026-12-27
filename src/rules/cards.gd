extends RefCounted
## プール04「牙と鎧」72種＋コイン。中身（名前・数字・本文）は元の版の design/pool04.md と同じ。
##
## カード1枚の形：
##   id, name, kind（"m" 手下／"s" 呪文）, cost, atk, hp, kw（戦闘のキーワード）, line（系統。中立は ""）,
##   rar（"C" "U" "R"）, text（キーワードを除いた本文）, pw（ドラフトのボットが見る強さの目安）
##   aim  … 出すときに選ぶ対象："" なし／"ally" 自分の手下／"foe" 相手の手下（前後どちらでも）／"foe_front" 相手の前の手下／"rival" 相手
##   play … 出したときの効果（呪文の効果・手下の雄叫び）
##   on   … 誘発 {"turn_start" 手番の始まり, "turn_end" 手番の終わり, "attack" 攻撃するたび, "kill" 手下を倒すたび, "struck" 殴られたとき}
##   aura … {キーワード: n}＝自分の他の、そのキーワードを持つ手下の攻撃+n
##
## 効果1つの形 {"do": 種類, ...}：
##   dmg（to, n, poison）／draw（who, n）／buff（to, atk, hp＝ずっと）／tatk（to, n＝この手番だけ攻撃+n）
##   kw（to, kw, temp＝この手番だけ。鎧はいつも永続で、割れていても戻す）／destroy（to）／back（to＝後ろへ下げる）
##   incite（to）／truce／crown_take／crown_drop／equalize／glory（n）／break（to＝鎧を割る）／mana（n）
##   per（"kw:猛毒" など）＋max＝数に応じて増える。if＝条件（配列は全部）。
##   to：aim／self／mine／others／my_front／my_guards／foe_front／foe_back／crown_minions／aim_owner／all／rand_rival

## ルールB（プール05）の札は cards_b.gd。get_card はどちらの id でも引ける。
const CardsB = preload("cards_b.gd")
## ルールC（プール06）の札は cards_c.gd。
const CardsC = preload("cards_c.gd")
const CardsH = preload("cards_h.gd")
const CardsG = preload("cards_g.gd")
const CardsI = preload("cards_i.gd")
const CardsQ = preload("cards_q.gd")
const CampaignMods = preload("res://src/campaign/mods.gd")

## ---- プールの台帳 ----
## 鍵は1文字（札の id の頭文字と同じ）。"a"＝プール04（このファイル）。ほかは cards_<鍵>.gd。
## 新しいプールを足すときは：cards_<鍵>.gd を作る → 下の3つの表に足す → get_card に id の引き方を足す。
## プールで変わる文言・見本の札は、画面に書かずに cards_<鍵>.gd の定数（HOWTO・KW_GLYPH など）に置く。
const POOL_MODS := {"b": CardsB, "c": CardsC, "h": CardsH, "g": CardsG, "i": CardsI}
const POOL_NAME := {"a": "牙と鎧", "b": "罠と刻印", "c": "牙と冠", "h": "船出と帰還", "g": "鐘と眠り", "i": "囮と毒牙"}
## 100種が1枚ずつのプール（黄金の卓・タップの卓の札。エンジンは game_c.gd、ドラフトは c20）。
const FLAT_POOLS := ["c", "h", "g", "i"]
## タップの卓で選べるプール（メニューに並ぶ順。先頭が既定）。
const TIRED_POOLS := ["h", "g", "i", "c"]
## 「みんなで遊ぶ」（オンライン）の待ち合わせで選べるプール（選択肢の順）。囮と毒牙（i）はまだ出していない。
const ONLINE_POOLS := ["h", "c", "g"]

const KW := ["guard", "charge", "first", "snipe", "poison", "armor", "frenzy", "pierce", "regicide"]
const KW_NAME := {"guard": "守護", "charge": "突撃", "first": "先制", "snipe": "狙撃", "poison": "猛毒", "armor": "鎧",
	"frenzy": "狂乱", "pierce": "貫通", "regicide": "王殺し", "stealth": "忍び", "tough": "不屈", "hunt": "狩猟", "twin": "連撃"}
const KW_DESC := {
	"guard": "同じ列にいる間、相手はこの列の他の手下を殴れない（前の守護は前の列を、後ろの守護は後ろの列＝狙撃から守る）。",
	"charge": "出したその手番から攻撃できる。",
	"first": "戦闘で先にダメージを与える。それで相手の手下が倒れたら、殴り返しを受けない（攻めるときも殴られるときも）。両方が先制なら同時。",
	"snipe": "攻撃するとき、相手の後ろの手下も狙える（前に手下がいても）。後ろに守護がいれば後ろの守護から。顔は前が空のときだけ。",
	"poison": "この手下がダメージを与えた手下は破壊される（殴り返しでも）。顔には効かない。",
	"armor": "初めて受けるダメージを防ぐ（1回だけ。攻撃も呪文も）。防いだときは猛毒も貫通も効かない。",
	"frenzy": "1手番に2回攻撃できる。",
	"pierce": "手下を殴ったとき、余ったダメージはその持ち主の顔に通る（王冠も動く）。",
	"regicide": "王冠を持つ相手（その顔と手下）を攻撃するとき、攻撃+2。",
}
## 本文に出てくる言葉の説明（カードに触れたとき、キーワードと一緒に出す）。
const TERMS := [
	["雄叫び", "手札から出したときに起きる。"],
	["嗾け", "嗾けられた手下は、持ち主の次の手番に必ず攻撃する。嗾けた人とその手下は殴れない。"],
	["休戦", "休戦を受けた相手は、その相手の次の手番、あなたとあなたの手下を攻撃できない。"],
	["威光", "王冠を持ったまま自分の手番が来ると威光+1。威光がそろうと勝ち。"],
	["王冠を奪う", "王冠は3ラウンド目まで卓の真ん中に固定されているが、この札はそれでも奪える。"],
	["後ろへ下げ", "その手下を後ろの列へ動かす。持ち主は自分の手番にまた前へ出せる。"],
	["この手番", "この手番の終わりに消える。"],
]
const LINES := ["keep", "bow", "venom", "lance", "fury", "oath"]
const LINE_NAME := {"keep": "城", "bow": "弓", "venom": "毒", "lance": "騎", "fury": "狂", "oath": "契", "shade": "影", "": "無"}
const LINE_SUB := {"keep": "石の壁", "bow": "遠矢", "venom": "毒牙", "lance": "騎行", "fury": "狂宴", "oath": "密約"}
const RAR_NAME := {"C": "コモン", "U": "アンコモン", "R": "レア"}
const COPIES := {"C": 3, "U": 2, "R": 1}
const COIN := "coin"

static var _all: Dictionary = {}
static var _ids: Array = []


static func all() -> Dictionary:
	if _all.is_empty():
		_build()
	return _all


static func get_card(id: String) -> Dictionary:
	if id.contains("~"):
		return CampaignMods.card(id)
	if CardsQ.has(id):
		return CardsQ.get_card(id)
	if _all.is_empty():
		_build()
	if _all.has(id):
		return _all[id]
	if CardsB.has(id):
		return CardsB.get_card(id)
	if id.begins_with("i"):
		return CardsI.get_card(id)
	if id.begins_with("g"):
		return CardsG.get_card(id)
	return CardsH.get_card(id) if CardsH.has(id) else CardsC.get_card(id)


## 100種1枚ずつのプールの札データ（cards_c.gd と同じ形の定数・関数を持つ）。それ以外の鍵はプール06（牙と冠）。
static func flat_mod(pool: String) -> GDScript:
	return POOL_MODS[pool] if pool in FLAT_POOLS else CardsC


## そのプールのキーワードの名前の表（プール04は、このファイルの KW_NAME）。
static func kw_names(pool: String) -> Dictionary:
	return POOL_MODS[pool].KW_NAME if POOL_MODS.has(pool) else KW_NAME


## そのプールの系統の並び。
static func lines_of(pool: String) -> Array:
	return POOL_MODS[pool].LINES if POOL_MODS.has(pool) else LINES


## ドラフトに入る札の id（コインを除く。定義した順）。pool："a"＝プール04、"b"＝プール05（ルールB）。
static func ids(pool: String = "a") -> Array:
	if POOL_MODS.has(pool):
		return POOL_MODS[pool].ids()
	if _all.is_empty():
		_build()
	return _ids


## キューブ（コモン3枚・アンコモン2枚・レア1枚。プール04は160枚、プール05は96枚）。extra は足りないときに全種へ足す枚数。
static func cube(extra: int = 0, pool: String = "a") -> Array:
	if POOL_MODS.has(pool):
		return POOL_MODS[pool].cube(extra)
	var out: Array = []
	for id in ids():
		for i in int(COPIES[_all[id].rar]) + extra:
			out.append(id)
	return out


## カードの本文（キーワードを頭に並べた形。元の版の text と同じ並び）。
static func full_text(c: Dictionary) -> String:
	var pool := String(c.get("pool", ""))
	if pool in FLAT_POOLS:
		return POOL_MODS[pool].full_text(c)
	var names: Array = []
	for k in c.get("kw", []):
		names.append(KW_NAME[k])
	var head := "・".join(names)
	var body := String(c.get("text", ""))
	if head == "":
		return body
	return head if body == "" else head + "。" + body


## カードに関係する説明の一覧 [[名前, 説明], ...]（キーワード → 本文の言葉）。extra_kw は場で得たキーワード。
static func glossary(c: Dictionary, extra_kw: Array = [], tap_rules: bool = false) -> Array:
	var pool := String(c.get("pool", ""))
	if pool in FLAT_POOLS:
		var entries: Array = POOL_MODS[pool].glossary(c, extra_kw)
		if tap_rules:
			for entry in entries:
				if entry[0] == "連撃":
					entry[1] = "1回目の攻撃のあと、アンタップする。"
		return entries
	if pool == "b":
		return _glossary_b(c, extra_kw)
	var out: Array = []
	var seen := {}
	for k in (c.get("kw", []) as Array) + extra_kw:
		if not seen.has(k) and KW_NAME.has(k):
			seen[k] = true
			out.append([KW_NAME[k], KW_DESC[k]])
	var body := String(c.get("text", ""))
	for k in KW:
		if not seen.has(k) and body.contains(KW_NAME[k]):
			seen[k] = true
			out.append([KW_NAME[k], KW_DESC[k]])
	for t in TERMS:
		if body.contains(t[0]):
			out.append([t[0], t[1]])
	return out


## ルールBの札の説明（レガリア札 → キーワード → 本文の言葉）。
static func _glossary_b(c: Dictionary, extra_kw: Array = []) -> Array:
	var out: Array = []
	var seen := {}
	if bool(c.get("reg", false)):
		out.append(CardsB.REG_NOTE)
	for k in (c.get("kw", []) as Array) + extra_kw:
		if not seen.has(k) and CardsB.KW_DESC.has(k):
			seen[k] = true
			out.append([CardsB.KW_NAME[k], CardsB.KW_DESC[k]])
	var body := String(c.get("text", ""))
	for k in CardsB.KW:
		if not seen.has(k) and body.contains(CardsB.KW_NAME[k]):
			seen[k] = true
			out.append([CardsB.KW_NAME[k], CardsB.KW_DESC[k]])
	for t in CardsB.TERMS:
		if body.contains(t[0]):
			out.append([t[0], t[1]])
	return out


static func _m(id: String, name: String, rar: String, line: String, cost: int, atk: int, hp: int, kw: Array, pw: float,
		text: String = "", extra: Dictionary = {}) -> void:
	var c := {"id": id, "name": name, "kind": "m", "rar": rar, "line": line, "cost": cost, "atk": atk, "hp": hp,
		"kw": kw, "pw": pw, "text": text, "aim": ""}
	c.merge(extra, true)
	_all[id] = c
	_ids.append(id)


static func _s(id: String, name: String, rar: String, line: String, cost: int, pw: float, text: String, aim: String, play: Array) -> void:
	_all[id] = {"id": id, "name": name, "kind": "s", "rar": rar, "line": line, "cost": cost, "atk": 0, "hp": 0,
		"kw": [], "pw": pw, "text": text, "aim": aim, "play": play}
	_ids.append(id)


static func _build() -> void:
	_all = {}
	_ids = []
	# ---------------- 城 keep「石の壁」：守護・鎧 ----------------
	_m("ks01", "石垣の兵", "C", "keep", 1, 0, 4, ["guard"], 2.4)
	_m("ks02", "鉄甲の衛兵", "C", "keep", 3, 2, 2, ["guard", "armor"], 3.0)
	_m("ks03", "鉄面の従者", "C", "keep", 2, 2, 2, ["armor"], 3.0)
	_s("ks04", "鉄の加護", "C", "keep", 2, 2.2, "選んだあなたの手下に鎧を与える（割れていたら戻す）", "ally",
		[{"do": "kw", "to": "aim", "kw": "armor"}])
	_m("ks05", "城門の司令", "C", "keep", 4, 2, 5, ["guard"], 3.3, "雄叫び：あなたの他の守護1体ごとに（最大3）1枚引く",
		{"play": [{"do": "draw", "who": "me", "n": 1, "per": "other_kw:guard", "max": 3}]})
	_m("ks06", "聖堂の守り手", "U", "keep", 4, 3, 3, ["guard", "armor"], 3.4)
	_m("ks07", "修繕の石工", "U", "keep", 3, 2, 3, [], 2.8, "雄叫び：あなたの守護すべてに鎧を与える（割れていたら戻す）",
		{"play": [{"do": "kw", "to": "my_guards", "kw": "armor"}]})
	_s("ks08", "城壁の号令", "U", "keep", 3, 2.3, "あなたの前の手下すべてに+0/+2と守護", "",
		[{"do": "buff", "to": "my_front", "atk": 0, "hp": 2}, {"do": "kw", "to": "my_front", "kw": "guard"}])
	_m("ks09", "城の記録官", "U", "keep", 4, 2, 5, ["guard"], 3.5, "殴られたとき、1枚引く",
		{"on": {"struck": [{"do": "draw", "who": "me", "n": 1}]}})
	_m("ks10", "不落の城主", "R", "keep", 6, 4, 7, ["guard", "armor"], 4.6, "雄叫び：あなたの他の手下すべてに鎧を与える",
		{"play": [{"do": "kw", "to": "others", "kw": "armor"}]})
	_m("ks11", "石の王", "R", "keep", 7, 5, 8, ["guard", "armor", "first"], 4.8)
	# ---------------- 弓 bow「遠矢」：狙撃・先制 ----------------
	_m("yu01", "弓兵", "C", "bow", 2, 2, 1, ["snipe"], 2.6)
	_m("yu02", "斥候", "C", "bow", 2, 2, 2, ["first"], 2.9)
	_m("yu03", "長弓兵", "C", "bow", 4, 3, 2, ["snipe", "first"], 3.4)
	_s("yu04", "狙いを定めよ", "C", "bow", 1, 1.9, "選んだあなたの手下はこの手番、狙撃と+1/+0を得る", "ally",
		[{"do": "kw", "to": "aim", "kw": "snipe", "temp": true}, {"do": "tatk", "to": "aim", "n": 1}])
	_m("yu05", "石弓の教官", "C", "bow", 3, 2, 2, ["snipe"], 3.0, "雄叫び：あなたの他の狙撃を持つ手下1体ごとに（最大3）1枚引く",
		{"play": [{"do": "draw", "who": "me", "n": 1, "per": "other_kw:snipe", "max": 3}]})
	_m("yu06", "鷹匠", "U", "bow", 3, 2, 3, ["snipe"], 3.3, "この手下が手下を倒すたび、1枚引く",
		{"on": {"kill": [{"do": "draw", "who": "me", "n": 1}]}})
	_s("yu07", "矢の雨", "U", "bow", 3, 2.4, "相手全員の後ろの手下すべてに1ダメージ", "",
		[{"do": "dmg", "to": "foe_back", "n": 1}])
	_s("yu08", "先手必勝", "U", "bow", 2, 2.3, "あなたの手下すべてはこの手番、先制を得る", "",
		[{"do": "kw", "to": "mine", "kw": "first", "temp": true}])
	_m("yu09", "射手の隊長", "U", "bow", 5, 3, 4, ["first"], 3.5, "あなたの他の狙撃を持つ手下は攻撃+1", {"aura": {"snipe": 1}})
	_m("yu10", "百発の弓聖", "R", "bow", 6, 4, 3, ["snipe", "first", "frenzy"], 4.7)
	_s("yu11", "王を射る矢", "R", "bow", 6, 4.5, "選んだ相手の手下1体を破壊する（前でも後ろでも）。その持ち主の顔に3ダメージ", "foe",
		[{"do": "destroy", "to": "aim"}, {"do": "dmg", "to": "aim_owner", "n": 3}])
	# ---------------- 毒 venom「毒牙」：猛毒 ----------------
	_m("dk01", "毒蛇", "C", "venom", 1, 1, 1, ["poison"], 2.8)
	_m("dk02", "毒針の刺客", "C", "venom", 3, 2, 2, ["poison", "regicide"], 3.2)
	_s("dk03", "毒塗り", "C", "venom", 1, 2.4, "選んだあなたの手下はこの手番、猛毒を得る", "ally",
		[{"do": "kw", "to": "aim", "kw": "poison", "temp": true}])
	_m("dk04", "沼の蛙", "C", "venom", 2, 1, 3, ["poison"], 3.2)
	_s("dk05", "毒の杯", "C", "venom", 3, 3.0, "選んだ相手の前の手下に猛毒の1ダメージ（通れば死ぬ。鎧なら鎧が割れる）", "foe_front",
		[{"do": "dmg", "to": "aim", "n": 1, "poison": true}])
	_m("dk06", "毒蜘蛛", "U", "venom", 3, 2, 3, ["poison", "guard"], 3.8)
	_m("dk07", "屍毒の司祭", "U", "venom", 4, 2, 4, [], 3.0, "あなたの手番の終わりに、あなたの猛毒を持つ手下1体ごとに（最大3）、ランダムな相手に1ダメージ",
		{"on": {"turn_end": [{"do": "dmg", "to": "rand_rival", "n": 1, "per": "kw:poison", "max": 3}]}})
	_m("dk08", "毒牙の狩人", "U", "venom", 4, 3, 2, ["poison", "snipe"], 4.0)
	_m("dk09", "毒使いの頭目", "U", "venom", 4, 3, 4, [], 3.2, "雄叫び：あなたの他の手下すべてはこの手番、猛毒を得る",
		{"play": [{"do": "kw", "to": "others", "kw": "poison", "temp": true}]})
	_m("dk10", "毒の女王", "R", "venom", 6, 3, 5, ["poison", "armor"], 4.6)
	_s("dk11", "疫病", "R", "venom", 7, 4.4, "相手全員の前の手下すべてに猛毒の1ダメージ", "",
		[{"do": "dmg", "to": "foe_front", "n": 1, "poison": true}])
	# ---------------- 騎 lance「騎行」：突撃・貫通 ----------------
	_m("ki01", "槍騎兵", "C", "lance", 3, 3, 1, ["charge", "pierce"], 3.0)
	_m("ki02", "重装騎兵", "C", "lance", 5, 4, 5, ["pierce"], 3.4)
	_s("ki03", "拍車", "C", "lance", 1, 2.2, "選んだあなたの手下はこの手番、突撃と+2/+0を得る", "ally",
		[{"do": "kw", "to": "aim", "kw": "charge", "temp": true}, {"do": "tatk", "to": "aim", "n": 2}])
	_m("ki04", "槍試合の騎士", "C", "lance", 4, 3, 3, ["pierce"], 3.2, "あなたの手番の終わりに、この手番あなたが顔にダメージを与えていれば、+1/+1",
		{"on": {"turn_end": [{"do": "buff", "to": "self", "atk": 1, "hp": 1, "if": "hit_face"}]}})
	_m("ki05", "追い剥ぎ騎兵", "C", "lance", 3, 2, 2, ["charge"], 3.1, "雄叫び：選んだ相手の前の手下1体を後ろへ下げる",
		{"aim": "foe_front", "play": [{"do": "back", "to": "aim"}]})
	_s("ki06", "突撃の号令", "U", "lance", 4, 2.4, "あなたの手下すべてはこの手番、突撃と+1/+0を得る", "",
		[{"do": "kw", "to": "mine", "kw": "charge", "temp": true}, {"do": "tatk", "to": "mine", "n": 1}])
	_m("ki07", "破城槌", "U", "lance", 5, 5, 3, ["charge", "pierce"], 3.8)
	_m("ki08", "騎兵隊長", "U", "lance", 4, 3, 3, ["charge"], 3.5, "あなたの他の突撃を持つ手下は攻撃+1", {"aura": {"charge": 1}})
	_s("ki09", "蹄の雷", "U", "lance", 3, 2.3, "選んだあなたの手下に鎧を与え、この手番、貫通を得る", "ally",
		[{"do": "kw", "to": "aim", "kw": "armor"}, {"do": "kw", "to": "aim", "kw": "pierce", "temp": true}])
	_m("ki10", "黒騎士", "R", "lance", 6, 5, 4, ["charge", "pierce", "armor"], 4.8)
	_s("ki11", "戴冠の騎行", "R", "lance", 6, 3.8, "あなたの手下すべてはこの手番、突撃と貫通を得る。王冠を持つ相手の前の手下をすべて後ろへ下げる", "",
		[{"do": "kw", "to": "mine", "kw": "charge", "temp": true}, {"do": "kw", "to": "mine", "kw": "pierce", "temp": true},
		{"do": "back", "to": "crown_minions"}])
	# ---------------- 狂 fury「狂宴」：狂乱 ----------------
	_m("ky01", "狂戦士", "C", "fury", 3, 3, 3, ["frenzy"], 3.4)
	_s("ky02", "血の渇き", "C", "fury", 1, 2.3, "選んだあなたの手下はこの手番、狂乱を得る", "ally",
		[{"do": "kw", "to": "aim", "kw": "frenzy", "temp": true}])
	_m("ky03", "戦鬼の若者", "C", "fury", 2, 2, 1, [], 2.6, "攻撃するたび、+1/+0",
		{"on": {"attack": [{"do": "buff", "to": "self", "atk": 1, "hp": 0}]}})
	_m("ky04", "双斧の傭兵", "C", "fury", 4, 3, 4, ["frenzy"], 3.5)
	_s("ky05", "鬨の太鼓", "C", "fury", 2, 2.0, "あなたの手下すべてはこの手番、+1/+0を得る", "",
		[{"do": "tatk", "to": "mine", "n": 1}])
	_m("ky06", "殺戮者", "U", "fury", 4, 3, 3, ["frenzy"], 3.7, "この手下が手下を倒すたび、+1/+1",
		{"on": {"kill": [{"do": "buff", "to": "self", "atk": 1, "hp": 1}]}})
	_m("ky07", "戦狂いの頭目", "U", "fury", 4, 3, 3, [], 3.0, "あなたの他の狂乱を持つ手下は攻撃+1", {"aura": {"frenzy": 1}})
	_m("ky08", "荒ぶる巨人", "U", "fury", 5, 4, 4, ["frenzy"], 3.8)
	_m("ky09", "鎧砕き", "U", "fury", 3, 3, 2, [], 3.0, "雄叫び：選んだ相手の手下の鎧を割る",
		{"aim": "foe", "play": [{"do": "break", "to": "aim"}]})
	_m("ky10", "血の王", "R", "fury", 5, 3, 5, ["frenzy", "first"], 4.8, "この手下が手下を倒すたび、+1/+1",
		{"on": {"kill": [{"do": "buff", "to": "self", "atk": 1, "hp": 1}]}})
	_s("ky11", "狂宴", "R", "fury", 5, 3.6, "あなたの手下すべてはこの手番、狂乱と+1/+0を得る", "",
		[{"do": "kw", "to": "mine", "kw": "frenzy", "temp": true}, {"do": "tatk", "to": "mine", "n": 1}])
	# ---------------- 契 oath「密約」：王殺し＋政治 ----------------
	_m("ch01", "王殺しの刺客", "C", "oath", 3, 2, 3, ["regicide"], 2.8)
	_m("ch02", "密使", "C", "oath", 2, 1, 2, [], 3.3, "雄叫び：選んだ相手は1枚引き、あなたは2枚引く",
		{"aim": "rival", "play": [{"do": "draw", "who": "aim", "n": 1}, {"do": "draw", "who": "me", "n": 2}]})
	_s("ch03", "休戦の旗", "C", "oath", 2, 2.6, "選んだ相手と休戦する（その相手の次の手番、あなたとあなたの手下を攻撃できない）。1枚引く", "rival",
		[{"do": "truce"}, {"do": "draw", "who": "me", "n": 1}])
	_s("ch04", "共謀", "C", "oath", 3, 2.4, "王冠を持つ相手の前の手下をすべて後ろへ下げる", "",
		[{"do": "back", "to": "crown_minions"}])
	_s("ch05", "弑逆の槍", "C", "oath", 3, 3.4, "選んだ相手の手下に3ダメージ。王冠を持つ相手の手下なら、さらに2ダメージ", "foe",
		[{"do": "dmg", "to": "aim", "n": 3}, {"do": "dmg", "to": "aim", "n": 2, "if": "aim_owner_crowned"}])
	_m("ch06", "反逆の扇動者", "U", "oath", 4, 3, 3, ["regicide", "charge"], 3.4)
	_m("ch07", "密約の使者", "U", "oath", 3, 2, 2, [], 2.6, "雄叫び：選んだ相手の手下1体を嗾ける",
		{"aim": "foe", "play": [{"do": "incite", "to": "aim"}]})
	_s("ch08", "王殺しの誓い", "U", "oath", 2, 2.5, "あなたの手下すべてはこの手番、王殺しを得る。1枚引く", "",
		[{"do": "kw", "to": "mine", "kw": "regicide", "temp": true}, {"do": "draw", "who": "me", "n": 1}])
	_m("ch09", "仲介人", "U", "oath", 4, 2, 4, [], 3.0, "雄叫び：王冠を卓の真ん中へ戻す",
		{"play": [{"do": "crown_drop"}]})
	_m("ch10", "影の摂政", "R", "oath", 7, 3, 6, ["guard"], 4.3, "前にいる間、自分以外が王冠を持ったまま、あなたの手番が来るたび威光+1",
		{"on": {"turn_start": [{"do": "glory", "n": 1, "if": ["front", "crown_other"]}]}})
	_s("ch11", "円卓の裁き", "R", "oath", 6, 3.6, "全員の体力を平均にする（切り上げ）。王冠を持つ相手の手下すべてに2ダメージ", "",
		[{"do": "equalize"}, {"do": "dmg", "to": "crown_minions", "n": 2}])
	# ---------------- 中立 ----------------
	_m("nu01", "旅の鍛冶", "C", "", 3, 2, 3, [], 3.1, "雄叫び：選んだあなたの手下に鎧を与える",
		{"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "armor"}]})
	_m("nu02", "流れの傭兵", "C", "", 4, 4, 5, [], 3.2)
	_s("nu03", "古の王冠", "R", "", 4, 4.2, "王冠を奪う（固定中でも、誰が持っていても）", "",
		[{"do": "crown_take"}])
	_m("nu04", "古竜", "R", "", 8, 6, 6, ["first", "pierce", "armor"], 4.8)
	_s("nu05", "王の武具", "R", "", 3, 3.6, "選んだあなたの手下に鎧・先制・王殺しを与える", "ally",
		[{"do": "kw", "to": "aim", "kw": "armor"}, {"do": "kw", "to": "aim", "kw": "first"}, {"do": "kw", "to": "aim", "kw": "regicide"}])
	_s("nu06", "終わりの鐘", "R", "", 7, 4.0, "手下をすべて破壊する（全員の）。全員が2枚引く", "",
		[{"do": "destroy", "to": "all"}, {"do": "draw", "who": "all", "n": 2}])
	# ---------------- コイン（ドラフトには入らない） ----------------
	_all[COIN] = {"id": COIN, "name": "コイン", "kind": "s", "rar": "", "line": "", "cost": 0, "atk": 0, "hp": 0,
		"kw": [], "pw": 0.0, "text": "この手番だけゴールド+1", "aim": "", "play": [{"do": "mana", "n": 1}]}
