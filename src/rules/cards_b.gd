extends RefCounted
## プール05「罠と刻印」44種・96枚（ルールB「レガリアの卓」用）。設計と狙いは design/rule-b.md。
##
## カード1枚の形（cards.gd と同じ欄＋ルールBの欄）：
##   id, name, kind（"m" ユニット／"s" 呪文／"t" 罠／"e" 刻印）, cost（0か1）, reg（true＝レガリア札）, atk, hp, kw, line, rar, text, pw, pool="b"
##   aim  … 出すときに選ぶ対象："" なし／"foe" 相手のユニット／"rival" 相手（顔）
##   play … 出したときの効果（呪文の効果・ユニットの「出たとき」）
##   on   … 誘発 {"turn_end", "attack"（攻撃するたび）, "kill"（ユニットを倒すたび）, "crowned"（レガリアを得るたび）}
##   trap … {"when": "attacked"／"foe_unit"／"lose_regalia", "manual": true なら自分で開く, "fx": 効果}
##   seal … 刻印の種類："sword" "harvest" "shield" "thorn" "tax" "twin"
##
## 効果1つ {"do": …}：dmg（to, n）／draw（who, n）／buff（to, atk, hp）／tatk（to, n）／kw（to, kw, temp）／destroy（to）／heal（to, n）
##   ／crown_take／negate。if＝条件（"crowned"＝自分がレガリアを持っている）。
##   to：aim／self／mine／others／foes（相手のユニットすべて）／attacker（攻撃してきたユニット）／entered（出てきたユニット）／thief（奪った相手の顔）

const KW := ["guard", "stealth", "snipe", "armor", "poison", "frenzy", "first", "pierce", "charge", "regicide"]
const KW_NAME := {"guard": "守護", "stealth": "忍び", "snipe": "狙撃", "armor": "鎧", "poison": "猛毒", "frenzy": "狂乱",
	"first": "先制", "pierce": "貫通", "charge": "突撃", "regicide": "王殺し"}
const KW_DESC := {
	"guard": "忍びの攻撃もブロックできる。",
	"stealth": "ブロックされず、ユニットから直接攻撃もされない。止められるのは守護だけ（呪文と罠は届く）。",
	"snipe": "ユニットを攻撃するとき、ブロックされない（守護でも）。忍びは狙えない。",
	"armor": "初めて受けるダメージを防ぐ（1回だけ。攻撃も呪文も罠も）。",
	"poison": "このユニットがダメージを与えたユニットは破壊される。顔には効かない。",
	"frenzy": "1手番に2回攻撃できる。",
	"first": "戦闘で先にダメージを与える。それで相手が倒れたら、殴り返しを受けない。両方が先制なら同時。",
	"pierce": "ユニットと戦ったとき、余ったダメージはその持ち主の顔に通る（レガリアも奪える）。",
	"charge": "出したその手番から攻撃できる。",
	"regicide": "レガリアの持ち主（その顔とユニット）を攻撃するとき、攻撃+2。",
}
## キーワードの短い説明（遊び方の紙）。
const KW_SHORT := {"guard": "忍びの攻撃もブロックできる", "stealth": "ブロックも直接攻撃もされない", "snipe": "ユニットを狙うとブロックされない",
	"armor": "初めて受けるダメージを防ぐ", "poison": "ダメージを与えたユニットを破壊", "frenzy": "1手番に2回攻撃",
	"first": "先に殴る。倒せば殴り返されない", "pierce": "余ったダメージが顔へ通る", "charge": "出した手番から攻撃できる",
	"regicide": "レガリアの持ち主を殴るとき+2"}
## 本文に出てくる言葉の説明。
const TERMS := [
	["戴冠", "あなたがレガリアを持っている間だけ働く。"],
	["出たとき", "手札から出したときに起きる。"],
	["自動", "伏せておくと、条件が起きたときに勝手に開く罠。開いたら捨てる。"],
	["手動", "あなたが攻撃されてブロックを選ぶ間に、自分で開ける罠。開いたら捨てる。"],
	["刻印", "レガリアそのものに付く効果。誰が持っても持ち主に効く。3つまでで、4つ目は一番古いものを上書きする。"],
	["この手番", "この手番の終わりに消える。"],
	["回復", "減った体力を戻す（元の体力まで）。"],
]
const REG_NOTE := ["レガリア札", "コストに王冠の印がある札。レガリアを持っている間だけ使える（奪ったその手番から使える）。"]
const LINES := ["keep", "bow", "shade", "lance", "fury", "oath"]
const LINE_NAME := {"keep": "城", "bow": "弓", "shade": "影", "lance": "騎", "fury": "狂", "oath": "契", "": "無"}
const KIND_NAME := {"m": "ユニット", "s": "呪文", "t": "罠", "e": "刻印"}
const SEAL_NAME := {"sword": "剣", "harvest": "豊穣", "shield": "盾", "thorn": "茨", "tax": "血税", "twin": "双頭"}
const SEAL_DESC := {
	"sword": "持ち主のユニットは攻撃+1",
	"harvest": "持ち主は手番の始めにもう1枚引く",
	"shield": "持ち主のユニットはすべて守護を持つ",
	"thorn": "持ち主は手番の始めに1ダメージを受ける",
	"tax": "持ち主の手番の終わりに、ほかの全員の顔に1ダメージ",
	"twin": "持ち主は手番ごとにポイントを2使える",
}
const COPIES := {"C": 3, "U": 2, "R": 1}

static var _all: Dictionary = {}
static var _ids: Array = []


static func all() -> Dictionary:
	if _all.is_empty():
		_build()
	return _all


static func has(id: String) -> bool:
	return all().has(id)


static func get_card(id: String) -> Dictionary:
	return all().get(id, {})


static func ids() -> Array:
	if _all.is_empty():
		_build()
	return _ids


## キューブ（コモン3・アンコモン2・レア1＝96枚）。extra は足りないときに全種へ足す枚数。
static func cube(extra: int = 0) -> Array:
	var out: Array = []
	for id in ids():
		for i in int(COPIES[_all[id].rar]) + extra:
			out.append(id)
	return out


static func _add(id: String, name: String, rar: String, line: String, kind: String, cost: int, reg: bool, atk: int, hp: int,
		kw: Array, pw: float, text: String = "", extra: Dictionary = {}) -> void:
	var c := {"id": id, "name": name, "kind": kind, "rar": rar, "line": line, "cost": cost, "reg": reg, "atk": atk, "hp": hp,
		"kw": kw, "pw": pw, "text": text, "aim": "", "pool": "b"}
	c.merge(extra, true)
	_all[id] = c
	_ids.append(id)


static func _build() -> void:
	_all = {}
	_ids = []
	# ---------------- 城 keep：守護・鎧 ----------------
	_add("b01", "石垣の兵", "C", "keep", "m", 1, false, 1, 5, ["guard"], 2.8)
	_add("b02", "鉄甲の衛兵", "C", "keep", "m", 1, false, 3, 2, ["armor"], 3.0)
	_add("b03", "近衛兵", "C", "keep", "m", 0, true, 2, 3, ["guard"], 2.9)
	_add("b04", "城門の司令", "U", "keep", "m", 1, false, 2, 4, ["guard"], 3.2, "戴冠：あなたの手番の終わりに、あなたのユニットすべてを2回復する",
		{"on": {"turn_end": [{"do": "heal", "to": "mine", "n": 2, "if": "crowned"}]}})
	_add("b05", "不落の城主", "R", "keep", "m", 1, true, 4, 7, ["guard", "armor"], 4.3, "出たとき：あなたの他のユニットすべてに鎧を与える",
		{"play": [{"do": "kw", "to": "others", "kw": "armor"}]})
	# ---------------- 弓 bow：狙撃・先制 ----------------
	_add("b06", "弓兵", "C", "bow", "m", 1, false, 3, 3, ["snipe"], 2.9)
	_add("b07", "斥候", "C", "bow", "m", 1, false, 3, 3, ["first"], 3.1)
	_add("b08", "勅命の矢", "C", "bow", "s", 0, true, 0, 0, [], 3.0, "相手のユニット1体に3ダメージ",
		{"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 3}]})
	_add("b09", "長弓の名手", "U", "bow", "m", 1, false, 3, 3, ["snipe", "first"], 3.8)
	_add("b10", "百発の弓聖", "R", "bow", "m", 1, false, 3, 4, ["snipe", "first", "frenzy"], 4.7)
	# ---------------- 影 shade：忍び・猛毒 ----------------
	_add("b11", "盗人", "C", "shade", "m", 1, false, 2, 3, ["stealth"], 3.3)
	_add("b12", "毒蛇", "C", "shade", "m", 1, false, 1, 4, ["poison"], 3.1)
	_add("b13", "王の影", "C", "shade", "m", 0, true, 3, 2, ["stealth"], 2.9)
	_add("b14", "毒牙の刺客", "U", "shade", "m", 1, false, 2, 3, ["stealth", "poison"], 3.9)
	_add("b15", "夜の帳", "R", "shade", "s", 1, false, 0, 0, [], 3.8, "あなたのユニットすべてはこの手番、忍びと攻撃+1を得る",
		{"play": [{"do": "kw", "to": "mine", "kw": "stealth", "temp": true}, {"do": "tatk", "to": "mine", "n": 1}]})
	# ---------------- 騎 lance：突撃・貫通 ----------------
	_add("b16", "槍騎兵", "C", "lance", "m", 1, false, 3, 2, ["charge"], 2.9)
	_add("b17", "重装騎兵", "C", "lance", "m", 1, false, 4, 4, ["pierce"], 3.2)
	_add("b18", "王の先駆け", "C", "lance", "m", 0, true, 3, 1, ["charge"], 2.7)
	_add("b19", "破城槌", "U", "lance", "m", 1, false, 5, 2, ["charge", "pierce"], 3.4)
	_add("b20", "黒騎士", "R", "lance", "m", 1, true, 5, 5, ["charge", "pierce", "armor"], 4.4)
	# ---------------- 狂 fury：狂乱 ----------------
	_add("b21", "狂戦士", "C", "fury", "m", 1, false, 4, 4, ["frenzy"], 3.2)
	_add("b22", "戦鬼の若者", "C", "fury", "m", 0, false, 2, 2, [], 2.6, "攻撃するたび、攻撃+1",
		{"on": {"attack": [{"do": "buff", "to": "self", "atk": 1, "hp": 0}]}})
	_add("b23", "王の鬨", "C", "fury", "s", 0, true, 0, 0, [], 2.6, "あなたのユニットすべてはこの手番、攻撃+2",
		{"play": [{"do": "tatk", "to": "mine", "n": 2}]})
	_add("b24", "殺戮者", "U", "fury", "m", 1, false, 4, 4, ["frenzy"], 3.7, "ユニットを倒すたび、+1/+1",
		{"on": {"kill": [{"do": "buff", "to": "self", "atk": 1, "hp": 1}]}})
	_add("b25", "狂宴", "R", "fury", "s", 1, false, 0, 0, [], 3.6, "あなたのユニットすべてはこの手番、狂乱と攻撃+1を得る",
		{"play": [{"do": "kw", "to": "mine", "kw": "frenzy", "temp": true}, {"do": "tatk", "to": "mine", "n": 1}]})
	# ---------------- 契 oath：王殺し・罠 ----------------
	_add("b26", "王殺しの刺客", "C", "oath", "m", 1, false, 3, 3, ["regicide", "charge"], 3.0)
	_add("b27", "煙幕", "C", "oath", "t", 0, false, 0, 0, [], 2.6, "手動：攻撃されたとき開ける。その攻撃を無効にする",
		{"trap": {"when": "", "manual": true, "fx": [{"do": "negate"}]}})
	_add("b28", "貢ぎ物", "C", "oath", "s", 0, true, 0, 0, [], 3.0, "2枚引く",
		{"play": [{"do": "draw", "who": "me", "n": 2}]})
	_add("b29", "落とし穴", "U", "oath", "t", 1, false, 0, 0, [], 3.3, "自動：相手がユニットを出したとき、そのユニットを破壊する",
		{"trap": {"when": "foe_unit", "manual": false, "fx": [{"do": "destroy", "to": "entered"}]}})
	_add("b30", "偽りの王冠", "R", "oath", "t", 1, false, 0, 0, [], 3.8, "自動：レガリアを奪われたとき、奪った相手の顔に4ダメージ（レガリアは戻ってくる）",
		{"trap": {"when": "lose_regalia", "manual": false, "fx": [{"do": "dmg", "to": "thief", "n": 4}]}})
	# ---------------- 中立 ----------------
	_add("b31", "逆茂木", "C", "", "t", 0, false, 0, 0, [], 2.9, "自動：あなたが攻撃されたとき、攻撃してきたユニットに3ダメージ",
		{"trap": {"when": "attacked", "manual": false, "fx": [{"do": "dmg", "to": "attacker", "n": 3}]}})
	_add("b32", "牽制の矢", "C", "", "s", 0, false, 0, 0, [], 2.9, "相手のユニット1体に2ダメージ",
		{"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 2}]})
	_add("b33", "処刑", "U", "", "s", 1, false, 0, 0, [], 3.6, "相手のユニット1体を破壊する",
		{"aim": "foe", "play": [{"do": "destroy", "to": "aim"}]})
	_add("b34", "伏兵", "U", "", "t", 1, false, 0, 0, [], 3.4, "手動：攻撃されたとき開ける。攻撃してきたユニットを破壊する",
		{"trap": {"when": "", "manual": true, "fx": [{"do": "destroy", "to": "attacker"}]}})
	_add("b35", "剣の刻印", "U", "", "e", 0, false, 0, 0, [], 3.0, "刻印：レガリアの持ち主のユニットは攻撃+1", {"seal": "sword"})
	_add("b36", "豊穣の刻印", "U", "", "e", 0, false, 0, 0, [], 3.2, "刻印：レガリアの持ち主は、手番の始めにもう1枚引く", {"seal": "harvest"})
	_add("b37", "盾の刻印", "U", "", "e", 0, false, 0, 0, [], 2.8, "刻印：レガリアの持ち主のユニットはすべて守護を持つ", {"seal": "shield"})
	_add("b38", "茨の刻印", "U", "", "e", 0, false, 0, 0, [], 2.4, "刻印：レガリアの持ち主は、手番の始めに1ダメージを受ける", {"seal": "thorn"})
	_add("b39", "血税の刻印", "R", "", "e", 1, true, 0, 0, [], 4.0, "刻印：レガリアの持ち主の手番の終わりに、ほかの全員の顔に1ダメージ", {"seal": "tax"})
	_add("b40", "双頭の刻印", "R", "", "e", 1, true, 0, 0, [], 4.4, "刻印：レガリアの持ち主は、手番ごとにポイントを2使える", {"seal": "twin"})
	_add("b41", "簒奪", "R", "", "s", 1, false, 0, 0, [], 4.2, "レガリアを奪う（誰が持っていても、卓の真ん中にあっても）",
		{"play": [{"do": "crown_take"}]})
	_add("b42", "王の一撃", "R", "", "s", 1, true, 0, 0, [], 4.0, "相手1人の顔に6ダメージ",
		{"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 6}]})
	_add("b43", "勅令", "R", "", "s", 1, true, 0, 0, [], 4.2, "相手のユニットすべてに3ダメージ",
		{"play": [{"do": "dmg", "to": "foes", "n": 3}]})
	_add("b44", "簒奪者", "R", "", "m", 1, false, 3, 4, ["regicide"], 4.0, "あなたがレガリアを得るたび、+2/+2",
		{"on": {"crowned": [{"do": "buff", "to": "self", "atk": 2, "hp": 2}]}})
