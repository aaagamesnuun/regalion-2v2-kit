extends RefCounted
## プール06「牙と冠」100種・各1枚（ルールC「黄金の卓」用）。設計と狙いは design/rule-c.md。
##
## カード1枚の形：
##   id, name, kind（"m" ユニット／"s" 呪文／"t" 罠／"e" 刻印）, cost（0・1・2）, atk, hp, kw, line, text, pw, pool="c", art（絵のファイル名）, rar=""
##   aim  … 出すときに選ぶ対象："" なし／"ally" 自分のユニット／"foe" 相手のユニット／"foe_crown" レガリアを持つ相手のユニット
##          ／"foe_hp5" 体力5以上の相手のユニット／"foe_atk2" 攻撃2以下の相手のユニット／"rival" 相手（顔）
##   play … 出したときの効果（呪文の効果・ユニットの「登場：」・刻印の「刻んだとき：」）
##   on   … 誘発 {"attack" 攻撃時, "kill" ユニットを倒したとき, "death" 死亡, "hit_face" プレイヤーにダメージを与えたとき,
##          "block" ブロックしたとき, "turn_start", "turn_end", "crowned" レガリアを得るたび, "ally_death" 他のユニットが倒れるたび}
##   crowned … 戴冠（持っている間だけ）の常在 {"atk": n, "kw": [..], "aura_kw": 他の自分のユニットが持つキーワード}
##   aura … {"atk": n}＝自分の他のユニットの攻撃+n
##   trap … {"when": "attacked"／"foe_unit"／"lose_regalia"／"foe_spell", "manual": true なら自分で開く, "fx": 効果}
##   seal … 刻印の種類："sword" "harvest" "shield" "thorn" "tax" "gold"
##
## 効果1つ {"do": …}：dmg（to, n）／draw（n）／gold（n）／next_gold（n）／buff（to, atk, hp）／tatk（to, n）／kw（to, kw, temp）
##   ／destroy（to）／heal（to, n。99＝全回復）／life（n＝自分のライフを回復）／self_dmg（n。ライフは1より下がらない）
##   ／crown_take／crown_drop／negate／negate_spell／noblock（to）／steal_unit（to）／truce／fight（to）／judge
##   if＝条件（"crowned"＝自分がレガリアを持っている／"uncrowned"＝持っていない）。
##   to：aim／self／mine／others／foes（相手のユニットすべて）／crown_foes（レガリアを持つ相手のユニットすべて）／all（全員のユニット）
##      ／attacker（攻撃してきたユニット）／entered（出てきたユニット）／thief（奪った相手の顔）

const KW := ["charge", "stealth", "poison", "tough", "hunt", "twin"]
const KW_NAME := {"charge": "突撃", "stealth": "忍び", "poison": "猛毒", "tough": "不屈", "hunt": "狩猟", "twin": "連撃"}
const KW_DESC := {
	"charge": "出した手番から攻撃できる。",
	"stealth": "忍びを持つユニットにしかブロックされない。",
	"poison": "これがダメージを与えたユニットは倒れる。顔には効かない。",
	"tough": "倒されるとき、1回だけ体力1で残る（ダメージでも猛毒でも「破壊する」でも）。",
	"hunt": "攻撃するとき、相手のユニット1体を選んでブロックさせてもよい（選ばれたユニットは必ずブロックする）。",
	"twin": "1手番に2回攻撃できる。",
}
## キーワードの短い説明（遊び方の紙）。
const KW_SHORT := {"charge": "出した手番から攻撃できる", "stealth": "忍びにしかブロックされない", "poison": "ダメージを与えたユニットは倒れる",
	"tough": "倒されるとき、1回だけ体力1で残る", "hunt": "相手のユニットを選んでブロックさせる", "twin": "1手番に2回攻撃"}
## 本文に出てくる言葉の説明。
const TERMS := [
	["戴冠", "あなたがレガリアを持っている間だけ働く。"],
	["登場", "手札から出したときに起きる。"],
	["死亡", "このユニットが倒れたときに起きる。"],
	["攻撃時", "このユニットが攻撃を宣言したときに起きる。"],
	["自動", "伏せておくと、条件が起きたときに勝手に開く罠。開いたら捨てる。"],
	["手動", "あなたが攻撃されたときに、自分で開ける罠。開いたら捨てる。"],
	["刻印", "レガリアそのものに付く効果。誰が持っても持ち主に効く。3つまでで、4つ目は一番古いものを上書きする。"],
	["刻んだとき", "この刻印を出したとき、出した人に起きる。"],
	["ゴールド", "手番ごとに1（レガリアを持って迎えた手番は2）。札のコストに使い、次の手番には持ち越せない。"],
	["この手番", "この手番の終わりに消える。"],
	["回復", "減った体力を戻す（元の体力まで）。"],
	["戦う", "2体が、攻撃の数だけ同時にダメージを与え合う。"],
	["奪う", "あなたの場へ移す。その手番は攻撃できない。"],
	["攻撃されない", "相手は、あなたを攻撃の相手に選べない（呪文と刻印のダメージは届く）。"],
]
const LINES := ["keep", "bow", "venom", "lance", "fury", "shade"]
const LINE_NAME := {"keep": "城", "bow": "弓", "venom": "毒", "lance": "騎", "fury": "狂", "shade": "影", "": "無"}
const LINE_SUB := {"keep": "不屈", "bow": "狩猟", "venom": "猛毒", "lance": "突撃", "fury": "連撃", "shade": "忍び"}
const KIND_NAME := {"m": "ユニット", "s": "呪文", "t": "罠", "e": "刻印"}
const SEAL_NAME := {"sword": "剣", "harvest": "豊穣", "shield": "盾", "thorn": "茨", "tax": "血税", "gold": "双頭"}
const SEAL_DESC := {
	"sword": "持ち主のユニットは攻撃+1",
	"harvest": "持ち主は手番の始めにもう1枚引く",
	"shield": "持ち主の顔が受けるダメージは1減る",
	"thorn": "持ち主は手番の始めに1ダメージを受ける",
	"tax": "持ち主の手番の終わりに、ほかの全員の顔に1ダメージ",
	"gold": "持ち主は手番の始めにもう1ゴールド得る",
}

## 遊び方の紙（papers.gd）に出す、このプールの見本の札と注記。
## cost＝コスト0・1・2・戴冠の見本／scene＝攻撃の図（左の相手・右の相手・自分のユニット）／notes＝キーワードの下の注記。
## 任意：trap＝罠の説明の差し替え／tired＝疲労の説明の差し替え。
const HOWTO := {
	"cost": ["c087", "c063", "c056", "c094"],
	"scene": ["c001", "c049", "c040"],
	"notes": ["噛み合い：猛毒は大きいユニットを返り討ち → 不屈は猛毒を1回耐える → 連撃は不屈を2回目で倒す／忍びは壁を越える → 狩猟は忍びを名指しで引きずり出す"],
}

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


## 全部1枚ずつ（レアリティなし）。
static func cube(_extra: int = 0) -> Array:
	return ids().duplicate()


## 本文の先頭に並べるキーワード（「突撃・不屈」）＋本文。
static func full_text(c: Dictionary) -> String:
	var names: Array = []
	for k in c.get("kw", []):
		names.append(KW_NAME.get(k, k))
	var head := "・".join(names)
	var body := String(c.get("text", ""))
	if head == "":
		return body
	return head if body == "" else head + "。" + body


## カードに関係する説明の一覧 [[名前, 説明], ...]（キーワード → 本文の言葉）。extra_kw は場で得たキーワード。
static func glossary(c: Dictionary, extra_kw: Array = []) -> Array:
	var out: Array = []
	var seen := {}
	for k in (c.get("kw", []) as Array) + extra_kw:
		if not seen.has(k) and KW_DESC.has(k):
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


## ユニットの本文の価値の目安（ボットが盤面を見積もるときに、数字とキーワードに足す）。
static func text_value(c: Dictionary) -> float:
	var v := 0.0
	if c.has("on"):
		v += 1.0
		if c.on.has("turn_start"):
			v += 1.5
	if c.has("aura"):
		v += 1.5
	if c.has("crowned"):
		v += 0.4
	return v


static func _add(id: String, name: String, line: String, kind: String, cost: int, atk: int, hp: int, kw: Array, pw: float,
		art: String, text: String = "", extra: Dictionary = {}) -> void:
	var c := {"id": id, "name": name, "kind": kind, "rar": "", "line": line, "cost": cost, "reg": false, "atk": atk, "hp": hp,
		"kw": kw, "pw": pw, "text": text, "aim": "", "pool": "c", "art": art}
	c.merge(extra, true)
	_all[id] = c
	_ids.append(id)


static func _build() -> void:
	_all = {}
	_ids = []
	# ---------------- 城 keep：不屈・守り ----------------
	_add("c001", "石垣の兵", "keep", "m", 0, 0, 4, [], 2.4, "ks01")
	_add("c002", "鉄面の従者", "keep", "m", 0, 1, 1, ["tough"], 2.4, "ks03")
	_add("c003", "修繕の石工", "keep", "m", 0, 1, 2, [], 2.6, "ks07", "登場：あなたの他のユニットすべてを2回復する",
		{"play": [{"do": "heal", "to": "others", "n": 2}]})
	_add("c004", "鉄甲の衛兵", "keep", "m", 1, 2, 3, ["tough"], 3.2, "ks02")
	_add("c005", "近衛兵", "keep", "m", 1, 3, 3, [], 3.1, "b03", "戴冠：不屈", {"crowned": {"kw": ["tough"]}})
	_add("c006", "城門の司令", "keep", "m", 1, 2, 4, [], 3.3, "ks05", "戴冠：あなたの手番の終わりに、あなたのユニットすべてを2回復する",
		{"on": {"turn_end": [{"do": "heal", "to": "mine", "n": 2, "if": "crowned"}]}})
	_add("c007", "聖堂の守り手", "keep", "m", 1, 1, 3, ["tough"], 3.0, "ks06", "死亡：あなたのライフを4回復する",
		{"on": {"death": [{"do": "life", "n": 4}]}})
	_add("c008", "城の記録官", "keep", "m", 1, 1, 4, [], 3.2, "ks09", "ブロックしたとき：1枚引く",
		{"on": {"block": [{"do": "draw", "n": 1}]}})
	_add("c009", "不落の城主", "keep", "m", 2, 4, 6, ["tough"], 4.4, "ks10", "登場：あなたの他のユニットすべてに不屈を与える",
		{"play": [{"do": "kw", "to": "others", "kw": "tough"}]})
	_add("c010", "石の王", "keep", "m", 2, 3, 8, [], 4.0, "ks11", "戴冠：攻撃+3", {"crowned": {"atk": 3}})
	_add("c011", "鉄の加護", "keep", "s", 0, 0, 0, [], 2.3, "ks04", "あなたのユニット1体に不屈を与える（使っていたら戻す）",
		{"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "tough"}]})
	_add("c012", "城壁の号令", "keep", "s", 1, 0, 0, [], 2.6, "ks08", "あなたのユニットすべてに+0/+2",
		{"play": [{"do": "buff", "to": "mine", "atk": 0, "hp": 2}]})
	# ---------------- 弓 bow：狩猟・矢 ----------------
	_add("c013", "斥候", "bow", "m", 0, 2, 2, ["hunt"], 2.7, "yu02")
	_add("c014", "弓兵", "bow", "m", 1, 4, 4, ["hunt"], 3.4, "yu01")
	_add("c015", "長弓兵", "bow", "m", 1, 5, 3, ["hunt"], 3.3, "yu03")
	_add("c016", "鷹匠", "bow", "m", 1, 2, 4, ["hunt"], 3.3, "yu06", "ユニットを倒したとき：1枚引く",
		{"on": {"kill": [{"do": "draw", "n": 1}]}})
	_add("c017", "石弓の教官", "bow", "m", 1, 3, 4, [], 3.1, "yu05", "登場：あなたの他のユニット1体に狩猟を与える",
		{"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "hunt"}]})
	_add("c018", "射手の隊長", "bow", "m", 1, 3, 3, [], 3.3, "yu09", "登場：相手のユニット1体に2ダメージ",
		{"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 2}]})
	_add("c019", "百発の弓聖", "bow", "m", 2, 5, 6, ["hunt", "twin"], 4.5, "yu10")
	_add("c020", "狙いを定めよ", "bow", "s", 0, 0, 0, [], 2.5, "yu04", "あなたのユニット1体に狩猟を与える。そのユニットはこの手番、攻撃+2",
		{"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "hunt"}, {"do": "tatk", "to": "aim", "n": 2}]})
	_add("c021", "牽制の矢", "bow", "s", 0, 0, 0, [], 2.9, "b32", "相手のユニット1体に2ダメージ",
		{"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 2}]})
	_add("c022", "勅命の矢", "bow", "s", 0, 0, 0, [], 2.6, "b08", "相手のユニット1体に1ダメージ。戴冠：代わりに4ダメージ",
		{"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 1, "if": "uncrowned"}, {"do": "dmg", "to": "aim", "n": 4, "if": "crowned"}]})
	_add("c023", "一騎打ち", "bow", "s", 0, 0, 0, [], 2.6, "yu08", "あなたのいちばん攻撃の高いユニットに+1/+1を与え、相手のユニット1体と戦わせる",
		{"aim": "foe", "play": [{"do": "fight", "to": "aim", "atk": 1, "hp": 1}]})
	_add("c024", "矢の雨", "bow", "s", 1, 0, 0, [], 3.1, "yu07", "相手のユニットすべてに1ダメージ。1枚引く",
		{"play": [{"do": "dmg", "to": "foes", "n": 1}, {"do": "draw", "n": 1}]})
	_add("c025", "王を射る矢", "bow", "s", 1, 0, 0, [], 3.2, "yu11", "相手1人の顔に3ダメージ",
		{"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 3}]})
	# ---------------- 毒 venom：猛毒 ----------------
	_add("c026", "毒蛇", "venom", "m", 0, 1, 1, ["poison"], 2.9, "dk01")
	_add("c027", "沼の蛙", "venom", "m", 1, 1, 4, ["poison"], 3.2, "dk04")
	_add("c028", "毒蜘蛛", "venom", "m", 1, 3, 2, ["poison"], 3.2, "dk06")
	_add("c029", "毒針の刺客", "venom", "m", 1, 1, 2, ["stealth", "poison"], 3.3, "dk02")
	_add("c030", "毒牙の狩人", "venom", "m", 1, 1, 2, ["hunt", "poison"], 3.5, "dk08")
	_add("c031", "屍毒の司祭", "venom", "m", 1, 1, 4, [], 3.1, "dk07", "あなたの他のユニットが倒れるたび、1枚引く",
		{"on": {"ally_death": [{"do": "draw", "n": 1}]}})
	_add("c032", "疫病医", "venom", "m", 1, 2, 3, [], 3.0, "dk11", "死亡：相手のユニットすべてに1ダメージ",
		{"on": {"death": [{"do": "dmg", "to": "foes", "n": 1}]}})
	_add("c033", "毒使いの頭目", "venom", "m", 2, 3, 5, [], 4.2, "dk09", "戴冠：あなたの他のユニットは猛毒を持つ",
		{"crowned": {"aura_kw": "poison"}})
	_add("c034", "毒の女王", "venom", "m", 2, 3, 5, ["poison", "tough"], 4.5, "dk10")
	_add("c035", "毒塗り", "venom", "s", 1, 0, 0, [], 2.8, "dk03", "あなたのユニット1体に猛毒を与える",
		{"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "poison"}]})
	_add("c036", "毒の杯", "venom", "s", 1, 0, 0, [], 3.6, "dk05", "相手のユニット1体を破壊する",
		{"aim": "foe", "play": [{"do": "destroy", "to": "aim"}]})
	# ---------------- 騎 lance：突撃 ----------------
	_add("c037", "王の先駆け", "lance", "m", 0, 2, 1, ["charge"], 2.7, "b18", "戴冠：攻撃+2", {"crowned": {"atk": 2}})
	_add("c038", "槍騎兵", "lance", "m", 1, 3, 3, ["charge"], 3.2, "ki01")
	_add("c039", "破城槌", "lance", "m", 1, 5, 1, ["charge"], 3.0, "ki07")
	_add("c040", "重装騎兵", "lance", "m", 1, 3, 6, [], 3.1, "ki02")
	_add("c041", "槍試合の騎士", "lance", "m", 1, 3, 4, [], 3.1, "ki04", "プレイヤーにダメージを与えたとき：+1/+1",
		{"on": {"hit_face": [{"do": "buff", "to": "self", "atk": 1, "hp": 1}]}})
	_add("c042", "追い剥ぎ騎兵", "lance", "m", 1, 2, 2, ["charge"], 3.2, "ki05", "プレイヤーにダメージを与えたとき：1ゴールド得る",
		{"on": {"hit_face": [{"do": "gold", "n": 1}]}})
	_add("c043", "騎兵隊長", "lance", "m", 1, 3, 2, ["charge"], 3.3, "ki08", "攻撃時：あなたの他のユニットすべてはこの手番、攻撃+1",
		{"on": {"attack": [{"do": "tatk", "to": "others", "n": 1}]}})
	_add("c044", "黒騎士", "lance", "m", 2, 5, 5, ["charge", "tough"], 4.5, "ki10")
	_add("c045", "戴冠の騎士", "lance", "m", 2, 4, 6, ["charge"], 4.2, "ki11", "戴冠：連撃", {"crowned": {"kw": ["twin"]}})
	_add("c046", "拍車", "lance", "s", 0, 0, 0, [], 2.4, "ki03", "あなたのユニット1体はこの手番、突撃と攻撃+2を得る",
		{"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "charge", "temp": true}, {"do": "tatk", "to": "aim", "n": 2}]})
	_add("c047", "蹄の雷", "lance", "s", 0, 0, 0, [], 2.4, "ki09", "相手のユニット1体は、この手番ブロックできない",
		{"aim": "foe", "play": [{"do": "noblock", "to": "aim"}]})
	_add("c048", "突撃の号令", "lance", "s", 1, 0, 0, [], 2.8, "ki06", "あなたのユニットすべてはこの手番、突撃と攻撃+2を得る",
		{"play": [{"do": "kw", "to": "mine", "kw": "charge", "temp": true}, {"do": "tatk", "to": "mine", "n": 2}]})
	# ---------------- 狂 fury：連撃 ----------------
	_add("c049", "戦鬼の若者", "fury", "m", 0, 2, 2, [], 2.7, "ky03", "攻撃時：攻撃+1（ずっと）",
		{"on": {"attack": [{"do": "buff", "to": "self", "atk": 1, "hp": 0}]}})
	_add("c050", "狂戦士", "fury", "m", 1, 4, 4, ["twin"], 3.4, "ky01")
	_add("c051", "双斧の傭兵", "fury", "m", 1, 4, 3, [], 3.1, "ky04", "戴冠：連撃", {"crowned": {"kw": ["twin"]}})
	_add("c052", "殺戮者", "fury", "m", 1, 4, 4, [], 3.1, "ky06", "ユニットを倒したとき：+1/+1",
		{"on": {"kill": [{"do": "buff", "to": "self", "atk": 1, "hp": 1}]}})
	_add("c053", "戦狂いの頭目", "fury", "m", 1, 2, 3, [], 3.3, "ky07", "あなたの他のユニットは攻撃+1", {"aura": {"atk": 1}})
	_add("c054", "鎧砕き", "fury", "m", 1, 3, 2, [], 3.2, "ky09", "登場：体力が5以上の相手のユニット1体を破壊する",
		{"aim": "foe_hp5", "play": [{"do": "destroy", "to": "aim"}]})
	_add("c055", "荒ぶる巨人", "fury", "m", 2, 7, 6, [], 4.5, "ky08", "攻撃時：相手のユニットすべてに1ダメージ",
		{"on": {"attack": [{"do": "dmg", "to": "foes", "n": 1}]}})
	_add("c056", "血の王", "fury", "m", 2, 7, 7, ["twin"], 4.5, "ky10")
	_add("c057", "鬨の太鼓", "fury", "s", 0, 0, 0, [], 2.5, "ky05", "あなたのユニットすべてはこの手番、攻撃+2",
		{"play": [{"do": "tatk", "to": "mine", "n": 2}]})
	_add("c058", "血の渇き", "fury", "s", 0, 0, 0, [], 2.3, "ky02", "あなたのユニット1体はこの手番、連撃を得る",
		{"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "twin", "temp": true}]})
	_add("c059", "王の鬨", "fury", "s", 1, 0, 0, [], 2.9, "b23", "あなたのユニットすべてに+1/+1。戴冠：代わりに+2/+2",
		{"play": [{"do": "buff", "to": "mine", "atk": 1, "hp": 1, "if": "uncrowned"}, {"do": "buff", "to": "mine", "atk": 2, "hp": 2, "if": "crowned"}]})
	_add("c060", "狂宴", "fury", "s", 1, 0, 0, [], 3.2, "ky11", "あなたのユニットすべてはこの手番、連撃と攻撃+1を得る",
		{"play": [{"do": "kw", "to": "mine", "kw": "twin", "temp": true}, {"do": "tatk", "to": "mine", "n": 1}]})
	# ---------------- 影 shade：忍び・策 ----------------
	_add("c061", "王の影", "shade", "m", 0, 1, 1, ["stealth"], 2.9, "b13", "戴冠：攻撃+2", {"crowned": {"atk": 2}})
	_add("c062", "密使", "shade", "m", 1, 1, 2, ["stealth"], 3.3, "ch02", "プレイヤーにダメージを与えたとき：1枚引く",
		{"on": {"hit_face": [{"do": "draw", "n": 1}]}})
	_add("c063", "盗人", "shade", "m", 1, 2, 3, ["stealth"], 3.4, "b11")
	_add("c064", "王殺しの刺客", "shade", "m", 1, 3, 2, ["stealth"], 3.3, "ch01")
	_add("c065", "密約の使者", "shade", "m", 1, 2, 3, [], 2.9, "ch07", "登場：相手のユニット1体は、この手番ブロックできない",
		{"aim": "foe", "play": [{"do": "noblock", "to": "aim"}]})
	_add("c066", "反逆の扇動者", "shade", "m", 1, 3, 3, [], 3.0, "ch06", "登場：レガリアを持つ相手のユニットすべてに1ダメージ",
		{"play": [{"do": "dmg", "to": "crown_foes", "n": 1}]})
	_add("c067", "仲介人", "shade", "m", 1, 2, 3, [], 2.9, "ch09", "登場：レガリアを卓の真ん中に戻す",
		{"play": [{"do": "crown_drop"}]})
	_add("c068", "影の摂政", "shade", "m", 2, 2, 4, [], 4.2, "ch10", "登場：攻撃が2以下の相手のユニット1体を奪う",
		{"aim": "foe_atk2", "play": [{"do": "steal_unit", "to": "aim"}]})
	_add("c069", "弑逆の槍", "shade", "s", 0, 0, 0, [], 2.7, "ch05", "レガリアを持つ相手のユニット1体に3ダメージ",
		{"aim": "foe_crown", "play": [{"do": "dmg", "to": "aim", "n": 3}]})
	_add("c070", "共謀", "shade", "s", 1, 0, 0, [], 3.0, "ch04", "2枚引く",
		{"play": [{"do": "draw", "n": 2}]})
	_add("c071", "休戦の旗", "shade", "s", 1, 0, 0, [], 2.7, "ch03", "次のあなたの手番まで、あなたは攻撃されない",
		{"play": [{"do": "truce"}]})
	_add("c072", "円卓の裁き", "shade", "s", 1, 0, 0, [], 3.0, "ch11", "攻撃がいちばん高いユニットを破壊する（全員の中から。同じならすべて）",
		{"play": [{"do": "judge"}]})
	_add("c073", "夜の帳", "shade", "s", 2, 0, 0, [], 3.6, "b15", "あなたのユニットすべてはこの手番、忍びを得る",
		{"play": [{"do": "kw", "to": "mine", "kw": "stealth", "temp": true}]})
	# ---------------- 罠（中立） ----------------
	_add("c074", "逆茂木", "", "t", 0, 0, 0, [], 2.8, "b31", "自動：あなたが攻撃されたとき、攻撃してきたユニットに3ダメージ",
		{"trap": {"when": "attacked", "manual": false, "fx": [{"do": "dmg", "to": "attacker", "n": 3}]}})
	_add("c075", "煙幕", "", "t", 0, 0, 0, [], 2.7, "b27", "手動：攻撃されたとき開ける。その攻撃を無効にする",
		{"trap": {"when": "", "manual": true, "fx": [{"do": "negate"}]}})
	_add("c076", "王殺しの誓い", "", "t", 0, 0, 0, [], 2.4, "ch08", "自動：レガリアを奪われたとき、あなたのユニットすべてに+1/+1",
		{"trap": {"when": "lose_regalia", "manual": false, "fx": [{"do": "buff", "to": "mine", "atk": 1, "hp": 1}]}})
	_add("c077", "伏兵", "", "t", 1, 0, 0, [], 3.3, "b34", "手動：攻撃されたとき開ける。攻撃してきたユニットを破壊する",
		{"trap": {"when": "", "manual": true, "fx": [{"do": "destroy", "to": "attacker"}]}})
	_add("c078", "落とし穴", "", "t", 0, 0, 0, [], 3.0, "b29", "自動：相手がユニットを出したとき、そのユニットを破壊する",
		{"trap": {"when": "foe_unit", "manual": false, "fx": [{"do": "destroy", "to": "entered"}]}})
	_add("c079", "偽りの王冠", "", "t", 1, 0, 0, [], 3.4, "b30", "自動：レガリアを奪われたとき、奪った相手の顔に3ダメージ（レガリアは戻ってくる）",
		{"trap": {"when": "lose_regalia", "manual": false, "fx": [{"do": "dmg", "to": "thief", "n": 3}]}})
	_add("c080", "呪文返し", "", "t", 0, 0, 0, [], 2.8, "c080", "自動：相手の呪文があなたかあなたのユニットを対象にしたとき、その呪文を無効にする",
		{"trap": {"when": "foe_spell", "manual": false, "fx": [{"do": "negate_spell"}]}})
	# ---------------- 刻印（中立。どれも刻んだ人のおまけ付き） ----------------
	_add("c081", "剣の刻印", "", "e", 0, 0, 0, [], 2.9, "b35", "刻印：持ち主のユニットは攻撃+1。刻んだとき：あなたのユニット1体に+1/+1",
		{"seal": "sword", "aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 1, "hp": 1}]})
	_add("c082", "豊穣の刻印", "", "e", 0, 0, 0, [], 3.0, "b36", "刻印：持ち主は手番の始めにもう1枚引く。刻んだとき：1枚引く",
		{"seal": "harvest", "play": [{"do": "draw", "n": 1}]})
	_add("c083", "盾の刻印", "", "e", 0, 0, 0, [], 2.6, "b37", "刻印：持ち主の顔が受けるダメージは1減る。刻んだとき：あなたのライフを5回復する",
		{"seal": "shield", "play": [{"do": "life", "n": 5}]})
	_add("c084", "茨の刻印", "", "e", 0, 0, 0, [], 2.5, "b38", "刻印：持ち主は手番の始めに1ダメージ。刻んだとき：相手のユニット1体に1ダメージ",
		{"seal": "thorn", "aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 1}]})
	_add("c085", "血税の刻印", "", "e", 1, 0, 0, [], 3.0, "b39", "刻印：持ち主の手番の終わりに、ほかの全員に1ダメージ。刻んだとき：1ゴールド得る",
		{"seal": "tax", "play": [{"do": "gold", "n": 1}]})
	_add("c086", "双頭の刻印", "", "e", 1, 0, 0, [], 3.0, "b40", "刻印：持ち主は手番の始めに+1ゴールド。刻んだとき：あなたは次の手番に+1ゴールド",
		{"seal": "gold", "play": [{"do": "next_gold", "n": 1}]})
	# ---------------- 中立：ゴールド・王の札 ----------------
	_add("c087", "小銭", "", "s", 0, 0, 0, [], 3.2, "coin", "1ゴールド得る",
		{"play": [{"do": "gold", "n": 1}]})
	_add("c088", "貢ぎ物", "", "s", 0, 0, 0, [], 3.0, "b28", "1枚引く。戴冠：さらに1ゴールド得る",
		{"play": [{"do": "draw", "n": 1}, {"do": "gold", "n": 1, "if": "crowned"}]})
	_add("c089", "古の王冠", "", "s", 0, 0, 0, [], 2.9, "nu03", "2ゴールド得る。次のあなたの手番は、ゴールドが1少ない",
		{"play": [{"do": "gold", "n": 2}, {"do": "next_gold", "n": -1}]})
	_add("c090", "王の武具", "", "s", 0, 0, 0, [], 2.6, "nu05", "あなたのユニット1体に+2/+2",
		{"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 2, "hp": 2}]})
	_add("c091", "徴税人", "", "m", 1, 1, 2, [], 3.3, "c091", "あなたの手番の始めに1ゴールド得る",
		{"on": {"turn_start": [{"do": "gold", "n": 1}]}})
	_add("c092", "旅の鍛冶", "", "m", 1, 2, 2, [], 3.1, "nu01", "登場：あなたの他のユニット1体に+2/+2",
		{"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 2, "hp": 2}]})
	_add("c093", "流れの傭兵", "", "m", 1, 5, 4, [], 3.2, "nu02")
	_add("c094", "首切り役人", "", "m", 1, 3, 4, [], 3.1, "b33", "戴冠：攻撃+2", {"crowned": {"atk": 2}})
	_add("c095", "簒奪者", "", "m", 1, 3, 3, [], 3.1, "b44", "あなたがレガリアを得るたび、+2/+2",
		{"on": {"crowned": [{"do": "buff", "to": "self", "atk": 2, "hp": 2}]}})
	_add("c096", "簒奪", "", "s", 1, 0, 0, [], 3.5, "b41", "レガリアを奪う。1枚引く",
		{"play": [{"do": "crown_take"}, {"do": "draw", "n": 1}]})
	_add("c097", "古竜", "", "m", 2, 6, 6, ["stealth"], 4.6, "nu04")
	_add("c098", "王の一撃", "", "s", 2, 0, 0, [], 3.8, "b42", "相手1人の顔に7ダメージ",
		{"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 7}]})
	_add("c099", "勅令", "", "s", 2, 0, 0, [], 4.0, "b43", "相手のユニットすべてに3ダメージ",
		{"play": [{"do": "dmg", "to": "foes", "n": 3}]})
	_add("c100", "終わりの鐘", "", "s", 2, 0, 0, [], 3.6, "nu06", "ユニットをすべて破壊する（全員の）",
		{"play": [{"do": "destroy", "to": "all"}]})
