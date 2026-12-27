extends RefCounted
## プール09「囮と毒牙」。正本 design/pools/pool09.json。タップの卓専用。
const KW := ["poison", "hunt", "decoy"]
const KW_NAME := {"poison": "猛毒", "hunt": "狩猟", "decoy": "囮"}
const KW_DESC := {
	"poison": "これがダメージを与えたユニットは倒れる。顔には効かない。",
	"hunt": "アンタップしているユニットも攻撃できる。",
	"decoy": "これがタップしている間、相手はあなたと、あなたのほかのユニットを攻撃できない。",
}
const KW_SHORT := {"poison": "ダメージを与えたユニットを倒す", "hunt": "アンタップしているユニットも攻撃できる", "decoy": "タップしている間、あなたと味方への攻撃を引き受ける"}
const TERMS := [
	["狙われたとき", "このユニットが攻撃の相手に選ばれたときに働く（殴り合いの前）。"],
	["鼠", "1/1 のユニット（札ではない駒。倒れたら消える）。"],
	["生贄", "出すとき、あなたのユニット1体を選んで倒す（死亡の効果は起きる）。倒すユニットがいなければ出せない。"],
	["殴り合う", "ブロックしたとき・狙われて直接戦うとき。開けたあとブロックしなければ効かない。"],
	["タップする", "効果で、ユニットをタップした状態にする。持ち主の次の手番の始めに取れる。"],
	["戴冠", "あなたがレガリアを持っている間だけ働く。"],
	["登場", "手札から出したときに起きる。"],
	["死亡", "このユニットが倒れたときに起きる。"],
	["自動", "伏せておくと、条件が起きたときに勝手に開く罠。開いたら捨てる。"],
	["手動", "あなたが攻撃されたときに、自分で開ける罠。開けたあとも、ブロックするか選べる。開いたら捨てる。"],
	["刻印", "レガリアそのものに付く効果。誰が持っても持ち主に効く。3つまでで、4つ目は一番古いものを上書きする。"],
	["刻んだとき", "この刻印を出したとき、出した人に起きる。"],
	["ゴールド", "手番ごとに1（レガリアを持って迎えた手番は2）。札のコストに使い、次の手番には持ち越せない。"],
	["この手番", "この手番の終わりに消える。"],
	["タップ", "攻撃するとタップする。タップ中は攻撃・ブロックできず、相手に狙われる。通常は次のあなたの手番の始めにアンタップする。"],
	["戦う", "2体が、攻撃の数だけ同時にダメージを与え合う。"],
]
const LINES := ["venom", "hunt", "bait", "dead", "trap", "pack"]
const LINE_NAME := {"venom": "毒", "hunt": "狩", "bait": "囮", "dead": "屍", "trap": "罠", "pack": "群", "": "無"}
const LINE_SUB := {"venom": "猛毒", "hunt": "狩猟", "bait": "囮", "dead": "死亡", "trap": "罠", "pack": "鼠"}
const KIND_NAME := {"m": "ユニット", "s": "呪文", "t": "罠", "e": "刻印"}
const SEAL_NAME := {"hunt": "狩り", "rat": "鼠", "thorn": "茨", "bait": "餌", "tax": "血税"}
const SEAL_DESC := {
	"hunt": "持ち主のユニットは狩猟を持つ",
	"rat": "持ち主は手番の始めに鼠を1体出す",
	"thorn": "持ち主は手番の始めに1ダメージを受ける",
	"bait": "持ち主のタップしているユニットは、受けるダメージが1増える",
	"tax": "持ち主の手番の終わりに、ほかの全員の顔に1ダメージ",
}

## 遊び方の紙（papers.gd）に出す、このプールの見本の札と注記。
## cost＝コスト0・1・2・戴冠の見本／scene＝攻撃の図（左の相手・右の相手・自分のユニット）／notes＝キーワードの下の注記。
## 任意：trap＝罠の説明の差し替え／tired＝タップの説明の差し替え。
const HOWTO := {
	"cost": ["i073", "i015", "i007", "i092"],
	"scene": ["i025", "i001", "i015"],
	"notes": ["囮：タップしている間、相手はあなたとほかの駒を狙えない", "狙われたとき：攻撃の相手に選ばれたときに働く"],
	"trap": "自分の手番に伏せる（2枚まで。森の番人がいる間は3枚）。『自動』は条件が起きると勝手に開く。『手動』は攻撃されたとき自分で開く。",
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
		if body.contains(t[0]) or (t[0] == "アンタップする" and body.contains("起こ")) or (t[0] == "タップする" and body.contains("タップし")):
			out.append([t[0], t[1]])
	return out


## ボット用の本文の目安。札の数字は正本のまま。
static func text_value(c: Dictionary) -> float:
	var v := 0.0
	if c.has("on"):
		v += 1.0
	if c.has("aura"):
		v += 1.5
	if c.has("crowned"):
		v += 0.4
	return v

static func _add(id: String, name: String, line: String, kind: String, cost: int, atk: int, hp: int, kw: Array, pw: float,
		art: String, text: String = "", extra: Dictionary = {}) -> void:
	var c := {"id": id, "name": name, "kind": kind, "rar": "", "line": line, "cost": cost, "reg": false, "atk": atk, "hp": hp,
		"kw": kw, "pw": pw, "text": text, "aim": "", "pool": "i", "art": art}
	c.merge(extra, true)
	_all[id] = c
	_ids.append(id)


static func _build() -> void:
	_all = {}
	_ids = []
	_add("i001", "毒蛇", "venom", "m", 0, 1, 1, ["poison"], 2.97, "dk01", "")
	_add("i002", "蠍", "venom", "m", 0, 2, 1, [], 2.96, "i002", "狙われたとき：この殴り合いの間、猛毒を得る", {"on": {"targeted": [{"do": "combat_kw", "to": "self", "kw": "poison"}]}})
	_add("i003", "毒蜘蛛", "venom", "m", 1, 3, 2, ["poison"], 3.73, "dk06", "")
	_add("i004", "沼の大蛙", "venom", "m", 1, 1, 5, ["poison"], 3.79, "i004", "")
	_add("i005", "毒塗りの矢師", "venom", "m", 1, 2, 3, [], 3.62, "i005", "登場：あなたの他のユニット1体に猛毒を与える", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "poison"}]})
	_add("i006", "瘴気の魔女", "venom", "m", 1, 2, 4, [], 3.7, "i006", "あなたの手番の終わりに、相手のタップしているユニットすべてに1ダメージ", {"on": {"turn_end": [{"do": "dmg", "to": "foes_tired", "n": 1}]}})
	_add("i007", "沼の主", "venom", "m", 2, 4, 6, ["poison", "decoy"], 4.94, "i007", "")
	_add("i008", "大蛇", "venom", "m", 2, 5, 5, ["poison"], 4.85, "i008", "ユニットを倒したとき：1枚引く", {"on": {"kill": [{"do": "draw", "n": 1}]}})
	_add("i009", "毒矢", "venom", "s", 0, 0, 0, [], 2.7, "i009", "相手のユニット1体に1ダメージ。それがタップしていたら、代わりに破壊する", {"aim": "foe", "play": [{"do": "venom_arrow", "to": "aim"}]})
	_add("i010", "牙に毒", "venom", "s", 0, 0, 0, [], 2.7, "i010", "あなたのユニット1体は、次のあなたの手番まで猛毒を得る", {"aim": "ally", "play": [{"do": "lasting_kw", "to": "aim", "kw": "poison"}]})
	_add("i011", "毒塗り", "venom", "s", 1, 0, 0, [], 3.2, "i011", "あなたのユニット1体に猛毒を与える", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "poison"}]})
	_add("i012", "蟲毒", "venom", "s", 1, 0, 0, [], 3.2, "i012", "相手のユニットのうち、攻撃がいちばん高い2体を互いに戦わせる", {"aim": "", "play": [{"do": "foe_duel"}]})
	_add("i013", "猟犬", "hunt", "m", 0, 2, 1, ["hunt"], 3.06, "i013", "")
	_add("i014", "勢子", "hunt", "m", 0, 1, 3, [], 3.03, "i014", "登場：相手のユニット1体をタップする", {"aim": "foe", "play": [{"do": "tire", "to": "aim"}]})
	_add("i015", "森の狩人", "hunt", "m", 1, 4, 4, ["hunt"], 3.98, "i015", "")
	_add("i016", "大弓の射手", "hunt", "m", 1, 5, 2, ["hunt"], 3.91, "i016", "")
	_add("i017", "追跡者", "hunt", "m", 1, 3, 3, ["hunt"], 4.01, "i017", "ユニットを倒したとき：+1/+1", {"on": {"kill": [{"do": "buff", "to": "self", "atk": 1, "hp": 1}]}})
	_add("i018", "皮剥ぎ", "hunt", "m", 1, 2, 4, ["hunt"], 4.0, "i018", "ユニットを倒したとき：1ゴールド得る", {"on": {"kill": [{"do": "gold", "n": 1}]}})
	_add("i019", "鷹使い", "hunt", "m", 1, 2, 3, [], 3.62, "i019", "あなたの手番の始めに、ランダムな相手のユニット1体に1ダメージ", {"on": {"turn_start": [{"do": "dmg", "to": "random_live_foe", "n": 1}]}})
	_add("i020", "狩りの女王", "hunt", "m", 2, 4, 6, ["hunt"], 4.84, "i020", "ユニットを倒したとき：アンタップする", {"on": {"kill": [{"do": "extra_attack", "to": "self"}]}})
	_add("i021", "森の古狼", "hunt", "m", 2, 6, 5, ["hunt"], 4.74, "i021", "")
	_add("i022", "獲物の印", "hunt", "s", 0, 0, 0, [], 2.7, "i022", "相手のユニット1体をタップする。1枚引く", {"aim": "foe", "play": [{"do": "tire", "to": "aim"}, {"do": "draw", "n": 1}]})
	_add("i023", "とどめ", "hunt", "s", 0, 0, 0, [], 2.7, "i023", "ダメージを受けている相手のユニット1体に4ダメージ", {"aim": "foe_damaged", "play": [{"do": "dmg", "to": "aim", "n": 4}]})
	_add("i024", "巻き狩り", "hunt", "s", 1, 0, 0, [], 3.2, "i024", "あなたのユニットすべてはこの手番、狩猟と攻撃+1を得る", {"aim": "", "play": [{"do": "kw", "to": "mine", "kw": "hunt", "temp": true}, {"do": "tatk", "to": "mine", "n": 1}]})
	_add("i025", "案山子", "bait", "m", 0, 0, 5, ["decoy"], 3.4, "i025", "タップして登場し、アンタップしない", {"enter_tired": true, "no_recover": true})
	_add("i026", "繋がれた山羊", "bait", "m", 0, 1, 4, ["decoy"], 3.41, "i026", "タップして登場する。死亡：1枚引く", {"enter_tired": true, "on": {"death": [{"do": "draw", "n": 1}]}})
	_add("i027", "泣き真似の子", "bait", "m", 0, 1, 2, ["decoy"], 3.25, "i027", "狙われたとき：1枚引く", {"on": {"targeted": [{"do": "draw", "n": 1}]}})
	_add("i028", "食虫花", "bait", "m", 1, 3, 5, ["decoy"], 4.17, "i028", "タップして登場する。狙われたとき：攻撃してきたユニットに2ダメージ", {"enter_tired": true, "on": {"targeted": [{"do": "dmg", "to": "attacker", "n": 2}]}})
	_add("i029", "手負いの鹿", "bait", "m", 1, 5, 4, ["decoy"], 4.27, "i029", "タップして登場する", {"enter_tired": true})
	_add("i030", "藁人形", "bait", "m", 1, 0, 6, ["decoy"], 3.98, "i030", "タップして登場し、アンタップしない。狙われたとき：攻撃してきたプレイヤーの顔に2ダメージ", {"enter_tired": true, "no_recover": true, "on": {"targeted": [{"do": "dmg", "to": "thief", "n": 2}]}})
	_add("i031", "沼の灯", "bait", "m", 1, 2, 2, ["decoy"], 3.84, "i031", "狙われたとき：手札に戻る（その攻撃は空振りになる）", {"on": {"targeted": [{"do": "return_hand", "to": "self", "keep_full": true}]}})
	_add("i032", "鼠の巣穴", "bait", "m", 2, 0, 9, ["decoy"], 4.72, "i032", "タップして登場し、アンタップしない。狙われたとき：鼠を2体出す", {"enter_tired": true, "no_recover": true, "on": {"targeted": [{"do": "rats", "n": 2}]}})
	_add("i033", "沼の老婆", "bait", "m", 2, 3, 7, [], 4.53, "i033", "あなたのユニットが狙われるたび、攻撃してきたユニットに2ダメージ", {"on": {"ally_targeted": [{"do": "dmg", "to": "attacker", "n": 2}]}})
	_add("i034", "餌を撒く", "bait", "s", 0, 0, 0, [], 2.7, "i034", "あなたのアンタップしているユニット1体をタップする。2枚引く", {"aim": "ally_fresh", "play": [{"do": "tire", "to": "aim"}, {"do": "draw", "n": 2}]})
	_add("i035", "死んだふり", "bait", "s", 0, 0, 0, [], 2.7, "i035", "あなたのユニット1体は、次のあなたの手番まで囮を得て、受けるダメージが2減る", {"aim": "ally", "play": [{"do": "feign", "to": "aim"}]})
	_add("i036", "毒餌", "bait", "s", 1, 0, 0, [], 3.2, "i036", "次のあなたの手番まで、あなたのユニットが狙われるたび、攻撃してきたユニットを破壊する", {"aim": "", "play": [{"do": "poison_bait"}]})
	_add("i037", "沼の死者", "dead", "m", 0, 2, 1, [], 2.96, "i037", "死亡：鼠を1体出す", {"on": {"death": [{"do": "rats", "n": 1}]}})
	_add("i038", "首なし", "dead", "m", 0, 1, 1, [], 2.87, "i038", "死亡：手札に戻る", {"on": {"death": [{"do": "return_hand", "to": "dead"}]}})
	_add("i039", "墓掘り", "dead", "m", 1, 2, 3, [], 3.62, "i039", "あなたのユニットが倒れるたび、1枚引く（1手番に1回）", {"on": {"own_death": [{"do": "draw", "n": 1, "once": true, "once_key": "death_once"}]}})
	_add("i040", "腐肉喰い", "dead", "m", 1, 3, 3, [], 3.71, "i040", "ユニットが倒れるたび（誰のでも）、+1/+1", {"on": {"any_death": [{"do": "buff", "to": "self", "atk": 1, "hp": 1}]}})
	_add("i041", "泥の巨人", "dead", "m", 1, 4, 4, [], 3.88, "i041", "死亡：ランダムな相手のユニット1体に3ダメージ", {"on": {"death": [{"do": "dmg", "to": "random_live_foe", "n": 3}]}})
	_add("i042", "祟る亡者", "dead", "m", 1, 3, 2, [], 3.63, "i042", "死亡：これを倒したユニットを破壊する", {"on": {"death": [{"do": "destroy", "to": "killer"}]}})
	_add("i043", "骨拾い", "dead", "m", 1, 2, 4, [], 3.7, "i043", "登場：最後に倒れたあなたのユニットを手札に戻す", {"aim": "", "play": [{"do": "grave_hand"}]})
	_add("i044", "沼の女王", "dead", "m", 2, 4, 6, [], 4.54, "i044", "あなたのユニットが倒れるたび、鼠を1体出す", {"on": {"own_death": [{"do": "rats", "n": 1}]}})
	_add("i045", "死者の王", "dead", "m", 2, 3, 3, [], 4.21, "i045", "登場：この試合で倒れたあなたのユニット1体につき、+1/+1", {"aim": "", "play": [{"do": "grave_buff"}]})
	_add("i046", "生け贄", "dead", "s", 0, 0, 0, [], 2.7, "i046", "あなたのユニット1体を破壊する。2枚引く", {"aim": "ally", "play": [{"do": "destroy", "to": "aim"}, {"do": "draw", "n": 2}]})
	_add("i047", "道連れ", "dead", "s", 1, 0, 0, [], 3.2, "i047", "あなたの攻撃がいちばん低いユニットを破壊する。相手のユニット1体を破壊する", {"aim": "foe", "play": [{"do": "sacrifice_low"}, {"do": "destroy", "to": "aim"}]})
	_add("i048", "黄泉帰り", "dead", "s", 2, 0, 0, [], 3.7, "i048", "この試合で倒れたあなたのユニットを、3体まで場に戻す（ランダム）", {"aim": "", "play": [{"do": "revive", "n": 3}]})
	_add("i049", "虎挟み", "trap", "t", 0, 0, 0, [], 2.7, "i049", "自動：あなたのタップしているユニットが攻撃されたとき、攻撃してきたユニットを破壊する", {"trap": {"when": "tired_attacked", "manual": false, "fx": [{"do": "destroy", "to": "attacker"}]}})
	_add("i050", "落とし穴", "trap", "t", 0, 0, 0, [], 2.7, "b29", "自動：相手がユニットを出したとき、そのユニットを破壊する", {"trap": {"when": "foe_unit", "manual": false, "fx": [{"do": "destroy", "to": "entered"}]}})
	_add("i051", "吊り罠", "trap", "t", 0, 0, 0, [], 2.7, "i051", "自動：あなたが攻撃されたとき、攻撃してきたユニットを持ち主の手札に戻す", {"trap": {"when": "attacked", "manual": false, "fx": [{"do": "return_hand", "to": "attacker"}]}})
	_add("i052", "毒の棘", "trap", "t", 0, 0, 0, [], 2.7, "i052", "自動：あなたのユニットがブロックしたとき、そのユニットはこの殴り合いの間、猛毒を得る", {"trap": {"when": "block", "manual": false, "fx": [{"do": "combat_kw", "to": "blocker", "kw": "poison"}]}})
	_add("i053", "噛み返し", "trap", "t", 0, 0, 0, [], 2.8, "i101", "手動：攻撃されたとき開ける。このあと殴り合うあなたのユニットに+2/+2", {"trap": {"when": "", "manual": true, "fx": [{"do": "trick", "atk": 2, "hp": 2}]}})
	_add("i054", "偽りの王冠", "trap", "t", 1, 0, 0, [], 3.2, "b30", "自動：レガリアを奪われたとき、奪った相手の顔に3ダメージ（レガリアは戻ってくる）", {"trap": {"when": "lose_regalia", "manual": false, "fx": [{"do": "dmg", "to": "thief", "n": 3}]}})
	_add("i055", "身代わり", "trap", "t", 0, 0, 0, [], 2.7, "i055", "手動：攻撃されたとき開ける。その攻撃を無効にする", {"trap": {"when": "", "manual": true, "fx": [{"do": "negate"}]}})
	_add("i056", "罠師の弟子", "trap", "m", 0, 1, 2, [], 2.95, "i056", "登場：あなたが罠を伏せていれば、1枚引く", {"aim": "", "play": [{"do": "draw", "n": 1, "if": "has_trap"}]})
	_add("i057", "罠師", "trap", "m", 1, 2, 3, [], 3.62, "i057", "あなたの罠が開くたび、1枚引く", {"on": {"trap_open": [{"do": "draw", "n": 1}]}})
	_add("i058", "森の番人", "trap", "m", 1, 2, 5, [], 3.78, "i058", "あなたは罠を3枚まで伏せられる", {"trap_limit": 3})
	_add("i059", "罠破り", "trap", "m", 1, 3, 3, [], 3.71, "i059", "登場：相手1人の罠をすべて壊す", {"aim": "rival", "play": [{"do": "break_traps", "to": "aim"}]})
	_add("i060", "罠の名人", "trap", "m", 2, 3, 6, [], 4.45, "i060", "あなたの罠が開いたとき、その罠を手札に戻す", {"on": {"trap_open": [{"do": "recover_trap"}]}})
	_add("i061", "鼠使い", "pack", "m", 0, 1, 1, [], 2.87, "i061", "登場：鼠を1体出す", {"aim": "", "play": [{"do": "rats", "n": 1}]})
	_add("i062", "巣穴の番", "pack", "m", 0, 0, 3, [], 2.94, "i062", "死亡：鼠を2体出す", {"on": {"death": [{"do": "rats", "n": 2}]}})
	_add("i063", "贄喰らい", "dead", "m", 0, 4, 4, [], 3.0, "i104", "生贄（あなたのユニット1体を倒して出す）", {"aim": "ally", "sac": true})
	_add("i064", "鼠の王", "pack", "m", 1, 2, 3, [], 3.62, "i064", "あなたの鼠は+1/+1", {"aura": {"rat_atk": 1, "rat_hp": 1}})
	_add("i065", "群れの頭", "pack", "m", 1, 2, 4, [], 3.7, "i065", "あなたの他のユニットは攻撃+1", {"aura": {"atk": 1}})
	_add("i066", "笛吹き男", "pack", "m", 1, 1, 4, [], 3.61, "i066", "あなたの手番の始めに、鼠を1体出す", {"on": {"turn_start": [{"do": "rats", "n": 1}]}})
	_add("i067", "共食い", "pack", "m", 1, 3, 3, [], 3.71, "i067", "登場：あなたの他のユニット1体を破壊する。そうしたら+3/+3", {"aim": "ally", "play": [{"do": "devour", "to": "aim"}]})
	_add("i068", "疫病の母", "pack", "m", 2, 2, 5, [], 4.28, "i068", "あなたの鼠は猛毒を持つ", {"aura": {"rat_kw": "poison"}})
	_add("i069", "大群の主", "pack", "m", 2, 3, 5, [], 4.37, "i069", "登場：場が埋まるまで鼠を出す", {"aim": "", "play": [{"do": "rats", "n": 6}]})
	_add("i070", "鼠の大群", "pack", "s", 0, 0, 0, [], 2.7, "i070", "鼠を2体出す", {"aim": "", "play": [{"do": "rats", "n": 2}]})
	_add("i071", "一斉に", "pack", "s", 0, 0, 0, [], 2.7, "i071", "あなたのユニットすべてはこの手番、攻撃+1。4体以上いれば、代わりに+2", {"aim": "", "play": [{"do": "swarm_attack"}]})
	_add("i072", "鼠算", "pack", "s", 1, 0, 0, [], 3.2, "i072", "あなたのユニット1体につき、鼠を1体出す", {"aim": "", "play": [{"do": "rat_multiply"}]})
	_add("i073", "小銭", "", "s", 0, 0, 0, [], 2.7, "coin", "1ゴールド得る", {"aim": "", "play": [{"do": "gold", "n": 1}]})
	_add("i074", "死肉漁り", "", "s", 0, 0, 0, [], 2.7, "i074", "この手番にユニットが倒れていたら、2ゴールド得る", {"aim": "", "play": [{"do": "gold", "n": 2, "if": "death_this_turn"}]})
	_add("i075", "薬売り", "", "m", 1, 1, 3, [], 3.53, "i075", "あなたの手番の始めに1ゴールド得る", {"on": {"turn_start": [{"do": "gold", "n": 1}]}})
	_add("i076", "蜘蛛の糸", "trap", "t", 0, 0, 0, [], 2.8, "i102", "手動：攻撃されたとき開ける。攻撃してきたユニットはこの手番、攻撃−3", {"trap": {"when": "", "manual": true, "fx": [{"do": "tatk", "to": "attacker", "n": -3}]}})
	_add("i077", "渡り烏", "", "m", 1, 2, 2, [], 3.54, "i077", "登場：1枚引く", {"aim": "", "play": [{"do": "draw", "n": 1}]})
	_add("i078", "獣の血", "", "s", 0, 0, 0, [], 2.7, "i078", "あなたのユニット1体に+2/+2", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 2, "hp": 2}]})
	_add("i079", "吹き矢", "", "s", 0, 0, 0, [], 2.7, "i079", "相手のユニット1体に2ダメージ", {"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 2}]})
	_add("i080", "絞め縄", "", "s", 1, 0, 0, [], 3.2, "i080", "相手のユニット1体を破壊する", {"aim": "foe", "play": [{"do": "destroy", "to": "aim"}]})
	_add("i081", "瘴気", "", "s", 1, 0, 0, [], 3.2, "i081", "ユニットすべてに1ダメージ（全員の）。1枚引く", {"aim": "", "play": [{"do": "dmg", "to": "all", "n": 1}, {"do": "draw", "n": 1}]})
	_add("i082", "山火事", "", "s", 2, 0, 0, [], 3.7, "i082", "相手のユニットすべてに3ダメージ", {"aim": "", "play": [{"do": "dmg", "to": "foes", "n": 3}]})
	_add("i083", "沼に沈む", "", "s", 2, 0, 0, [], 3.7, "i083", "ユニットをすべて破壊する（全員の）", {"aim": "", "play": [{"do": "destroy", "to": "all"}]})
	_add("i084", "石投げ", "", "s", 1, 0, 0, [], 3.2, "i084", "相手1人の顔に3ダメージ", {"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 3}]})
	_add("i085", "呪い殺し", "", "s", 2, 0, 0, [], 3.7, "i085", "相手1人の顔に7ダメージ", {"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 7}]})
	_add("i086", "贄の巫女", "dead", "m", 1, 3, 4, [], 3.6, "i105", "生贄（あなたのユニット1体を倒して出す）。登場：2枚引く", {"aim": "ally", "sac": true, "play": [{"do": "draw", "n": 2}]})
	_add("i087", "野良犬", "", "m", 0, 2, 2, [], 2.84, "i087", "")
	_add("i088", "猪", "", "m", 1, 5, 4, [], 3.77, "i088", "")
	_add("i089", "沼の祟り神", "dead", "m", 1, 6, 6, ["hunt"], 4.0, "i106", "生贄（あなたのユニット1体を倒して出す）", {"aim": "ally", "sac": true})
	_add("i090", "冥府の大蛇", "dead", "m", 2, 7, 7, ["poison"], 4.5, "i107", "生贄（あなたのユニット1体を倒して出す）", {"aim": "ally", "sac": true})
	_add("i091", "鳴子", "trap", "t", 0, 0, 0, [], 2.8, "i103", "手動：攻撃されたとき開ける。あなたのユニットすべてをアンタップする", {"trap": {"when": "", "manual": true, "fx": [{"do": "wake", "to": "mine"}]}})
	_add("i092", "森の王", "", "m", 1, 3, 5, [], 3.87, "i092", "戴冠：狩猟", {"crowned": {"kw": ["hunt"]}})
	_add("i093", "王の影武者", "", "m", 1, 2, 5, ["decoy"], 4.08, "i093", "戴冠：狙われたとき、攻撃してきたユニットを破壊する", {"on": {"targeted": [{"do": "destroy", "to": "attacker", "if": "crowned"}]}})
	_add("i094", "冠を嗅ぐ鼠", "", "m", 0, 1, 1, [], 2.87, "i094", "戴冠：あなたの手番の始めに、鼠を1体出す", {"on": {"turn_start": [{"do": "rats", "n": 1, "if": "crowned"}]}})
	_add("i095", "簒奪の毒", "", "s", 1, 0, 0, [], 3.2, "i095", "レガリアを持つ相手のユニット1体を破壊する。1枚引く", {"aim": "foe_crown", "play": [{"do": "destroy", "to": "aim"}, {"do": "draw", "n": 1}]})
	_add("i096", "狩りの刻印", "", "e", 0, 0, 0, [], 2.7, "i096", "刻印：持ち主のユニットは狩猟を持つ。刻んだとき：あなたのユニット1体はこの手番、狩猟と攻撃+2を得る", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "hunt", "temp": true}, {"do": "tatk", "to": "aim", "n": 2}], "seal": "hunt"})
	_add("i097", "鼠の刻印", "", "e", 0, 0, 0, [], 2.7, "i097", "刻印：持ち主は手番の始めに鼠を1体出す。刻んだとき：鼠を1体出す", {"aim": "", "play": [{"do": "rats", "n": 1}], "seal": "rat"})
	_add("i098", "茨の刻印", "", "e", 0, 0, 0, [], 2.7, "b38", "刻印：持ち主は手番の始めに1ダメージを受ける。刻んだとき：相手のユニット1体に1ダメージ", {"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 1}], "seal": "thorn"})
	_add("i099", "餌の刻印", "", "e", 0, 0, 0, [], 2.7, "i099", "刻印：持ち主のタップしているユニットは、受けるダメージが1増える。刻んだとき：相手のユニット1体に2ダメージ", {"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 2}], "seal": "bait"})
	_add("i100", "血税の刻印", "", "e", 1, 0, 0, [], 3.2, "b39", "刻印：持ち主の手番の終わりに、ほかの全員の顔に1ダメージ。刻んだとき：1ゴールド得る", {"aim": "", "play": [{"do": "gold", "n": 1}], "seal": "tax"})
	# 駒の定義は引けるが、100種の札・キューブ・ドラフトには入れない。
	_all["i_rat"] = {"id": "i_rat", "name": "鼠", "kind": "m", "rar": "", "line": "", "cost": 0, "reg": false,
		"atk": 1, "hp": 1, "kw": [], "pw": 0.0, "text": "", "aim": "", "pool": "i", "art": "i_rat", "token": true}
