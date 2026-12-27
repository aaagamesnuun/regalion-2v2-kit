extends RefCounted
## プール08「船出と帰還」。札の正本 design/pools/pool08.json。タップの卓専用。
const KW := ["charge", "pierce", "tough", "lurk"]
const KW_NAME := {"charge": "突撃", "pierce": "貫通", "tough": "不屈", "lurk": "潜伏"}
const KW_DESC := {
	"charge": "出した手番から攻撃できる。",
	"pierce": "ブロックされても、余ったダメージは相手プレイヤーに入る。",
	"tough": "倒されるとき、1回だけ体力1で残る（ダメージでも猛毒でも「破壊する」でも）。",
	"lurk": "タップしていても、攻撃の相手に選ばれない。",
}
const KW_SHORT := {"charge": "出した手番から攻撃できる", "pierce": "ブロックされても余りは顔に入る",
	"tough": "倒されるとき、1回だけ体力1で残る", "lurk": "タップしていても攻撃の相手に選ばれない"}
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
	["生還", "このユニットがタップしたまま、次のあなたの手番を迎えたときに働く（＝攻撃して、一周生き残った）。"],
	["タップ", "攻撃するとタップする。タップ中は攻撃・ブロックできず、相手に狙われる。通常は次のあなたの手番の始めにアンタップする。"],
]
const LINES := ["ship", "vet", "hall", "fury", "mist", "skald"]
const LINE_NAME := {"ship": "船", "vet": "古", "hall": "館", "fury": "狂", "mist": "霧", "skald": "詩", "": "無"}
const LINE_SUB := {"ship": "突撃", "vet": "生還", "hall": "守り", "fury": "貫通", "mist": "潜伏", "skald": "歌"}
const KIND_NAME := {"m": "ユニット", "s": "呪文", "t": "罠", "e": "刻印"}
const SEAL_NAME := {"return": "凱旋", "flag": "海賊旗", "tax": "上納"}
const SEAL_DESC := {
	"return": "持ち主は、自分のユニットが生還した手番にもう1枚引く",
	"flag": "持ち主のユニットは突撃を持つ",
	"tax": "持ち主の手番の終わりに、ほかの全員の顔に1ダメージ",
}

## 遊び方の紙（papers.gd）に出す、このプールの見本の札と注記。
## cost＝コスト0・1・2・戴冠の見本／scene＝攻撃の図（左の相手・右の相手・自分のユニット）／notes＝キーワードの下の注記。
## 任意：trap＝罠の説明の差し替え／tired＝タップの説明の差し替え。
const HOWTO := {
	"cost": ["h073", "h014", "h024", "h096"],
	"scene": ["h025", "h049", "h038"],
	"notes": ["生還：攻撃して、次の自分の手番まで生き残ると働く"],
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
	if c.get("no_block", false):
		v -= 0.8
	if c.get("return_double", false) or c.get("cover", false) or c.get("return_dead", false):
		v += 1.5
	if c.has("crowned"):
		v += 0.4
	return v


static func _add(id: String, name: String, line: String, kind: String, cost: int, atk: int, hp: int, kw: Array, pw: float,
		art: String, text: String = "", extra: Dictionary = {}) -> void:
	var c := {"id": id, "name": name, "kind": kind, "rar": "", "line": line, "cost": cost, "reg": false, "atk": atk, "hp": hp,
		"kw": kw, "pw": pw, "text": text, "aim": "", "pool": "h", "art": art}
	c.merge(extra, true)
	_all[id] = c
	_ids.append(id)


static func _build() -> void:
	_all = {}
	_ids = []
	_add("h001", "漕ぎ手", "ship", "m", 0, 2, 1, ["charge"], 2.5, "h001")
	_add("h002", "斧投げ", "ship", "m", 0, 1, 2, ["charge"], 2.9, "h002", "生還：1ゴールド得る", {"on": {"return": [{"do": "gold", "n": 1}]}})
	_add("h003", "略奪者", "ship", "m", 1, 3, 3, ["charge"], 3.0, "h003")
	_add("h004", "浜の荒くれ", "ship", "m", 1, 4, 2, ["charge"], 3.4, "h004", "プレイヤーにダメージを与えたとき：1枚引く", {"on": {"hit_face": [{"do": "draw", "n": 1}]}})
	_add("h005", "舳先の戦士", "ship", "m", 1, 2, 4, ["charge"], 3.4, "h005", "生還：1枚引く", {"on": {"return": [{"do": "draw", "n": 1}]}})
	_add("h006", "分捕り屋", "ship", "m", 1, 3, 2, ["charge"], 3.2, "h006", "プレイヤーにダメージを与えたとき：1ゴールド得る", {"on": {"hit_face": [{"do": "gold", "n": 1}]}})
	_add("h007", "船長", "ship", "m", 1, 2, 3, [], 3.0, "h007", "あなたの他のユニットは突撃を持つ", {"aura": {"kw": "charge"}})
	_add("h008", "竜頭の船", "ship", "m", 2, 4, 7, ["charge"], 4.2, "h008", "攻撃時：あなたの他のユニットすべてはこの手番、攻撃+1", {"on": {"attack": [{"do": "tatk", "to": "others", "n": 1}]}})
	_add("h009", "海の王", "ship", "m", 2, 6, 5, ["charge"], 4.2, "h009", "生還：2ゴールド得る", {"on": {"return": [{"do": "gold", "n": 2}]}})
	_add("h010", "出航", "ship", "s", 0, 0, 0, [], 2.5, "h010", "あなたのユニット1体はこの手番、突撃と攻撃+2を得る", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "charge", "temp": true}, {"do": "tatk", "to": "aim", "n": 2}]})
	_add("h011", "山分け", "ship", "s", 0, 0, 0, [], 2.5, "h011", "この手番、あなたのユニットがプレイヤーにダメージを与えていたら、2枚引く", {"aim": "", "play": [{"do": "draw", "n": 2, "if": "unit_hit"}]})
	_add("h012", "上陸", "ship", "s", 1, 0, 0, [], 3.0, "h012", "あなたのユニットすべてはこの手番、突撃と攻撃+2を得る", {"aim": "", "play": [{"do": "kw", "to": "mine", "kw": "charge", "temp": true}, {"do": "tatk", "to": "mine", "n": 2}]})
	_add("h013", "初陣の若者", "vet", "m", 0, 2, 1, [], 2.6, "h013", "生還：+1/+2", {"on": {"return": [{"do": "buff", "to": "self", "atk": 1, "hp": 2}]}})
	_add("h014", "傷自慢", "vet", "m", 0, 1, 3, [], 2.8, "h014", "生還：1枚引く", {"on": {"return": [{"do": "draw", "n": 1}]}})
	_add("h015", "歴戦の斧", "vet", "m", 1, 3, 4, [], 3.3, "h015", "生還：+2/+2", {"on": {"return": [{"do": "buff", "to": "self", "atk": 2, "hp": 2}]}})
	_add("h016", "片目の古強者", "vet", "m", 1, 3, 3, ["tough"], 3.4, "h016", "生還：不屈を取り戻す", {"on": {"return": [{"do": "kw", "to": "self", "kw": "tough"}]}})
	_add("h017", "帰還兵", "vet", "m", 1, 4, 4, [], 3.4, "h017", "生還：ランダムな相手のユニット1体に2ダメージ", {"on": {"return": [{"do": "dmg", "to": "random_foe", "n": 2}]}})
	_add("h018", "古参の旗手", "vet", "m", 1, 2, 4, [], 3.1, "h018", "あなたの他のユニットが生還するたび、そのユニットに+1/+1", {"on": {"ally_return": [{"do": "buff", "to": "aim", "atk": 1, "hp": 1, "if": "other_return"}]}})
	_add("h019", "古盾の兵", "vet", "m", 1, 1, 6, ["tough"], 3.2, "h019")
	_add("h020", "語られる英雄", "vet", "m", 2, 5, 6, ["tough"], 4.2, "h020", "生還：+2/+2", {"on": {"return": [{"do": "buff", "to": "self", "atk": 2, "hp": 2}]}})
	_add("h021", "百戦の王", "vet", "m", 2, 6, 7, [], 4.2, "h021", "生還：相手のユニットすべてに2ダメージ", {"on": {"return": [{"do": "dmg", "to": "foes", "n": 2}]}})
	_add("h022", "武勲", "vet", "s", 0, 0, 0, [], 2.5, "h022", "あなたのユニット1体の「生還：」を、今すぐ1回働かせる", {"aim": "ally_return", "play": [{"do": "return_fx", "to": "aim"}]})
	_add("h023", "帰り道", "vet", "s", 0, 0, 0, [], 2.5, "h023", "あなたのタップしているユニット1体は、次のあなたの手番まで攻撃されず、ダメージを受けない", {"aim": "ally_tired", "play": [{"do": "return_safe", "to": "aim"}]})
	_add("h024", "歴戦の証", "vet", "s", 1, 0, 0, [], 3.0, "h024", "あなたのユニット1体に+2/+2と不屈を与える", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 2, "hp": 2}, {"do": "kw", "to": "aim", "kw": "tough"}]})
	_add("h025", "炉番", "hall", "m", 0, 0, 4, [], 2.8, "h025", "あなたの手番の始めに、あなたのユニットすべてを1回復する", {"on": {"turn_start": [{"do": "heal", "to": "mine", "n": 1}]}})
	_add("h026", "見送りの老人", "hall", "m", 0, 1, 2, [], 2.6, "h026", "あなたのユニットが生還するたび、そのユニットを全回復する", {"on": {"ally_return": [{"do": "heal", "to": "aim", "n": 99}]}})
	_add("h027", "大盾の男", "hall", "m", 1, 2, 6, [], 3.4, "h027", "あなたの他のユニットが攻撃されたとき、これがタップしていなければ、代わりに受ける", {"cover": true})
	_add("h028", "盾の乙女", "hall", "m", 1, 2, 4, [], 3.1, "h028", "あなたのタップしているユニットは、受けるダメージが1減る", {"aura": {"tired_reduce": 1}})
	_add("h029", "門番", "hall", "m", 1, 1, 6, [], 3.3, "h029", "ブロックしたとき：ブロックした相手に2ダメージ", {"on": {"block": [{"do": "dmg", "to": "aim", "n": 2}]}})
	_add("h030", "留守居の兵", "hall", "m", 1, 4, 5, [], 3.2, "h030")
	_add("h031", "蔵番", "hall", "m", 1, 2, 4, [], 3.1, "h031", "あなたのユニットが生還するたび、1ゴールド得る（1手番に1回）", {"on": {"ally_return": [{"do": "gold", "n": 1, "once": true}]}})
	_add("h032", "館の主", "hall", "m", 2, 3, 8, [], 3.9, "h032", "あなたのタップしているユニットは、受けるダメージが2減る", {"aura": {"tired_reduce": 2}})
	_add("h033", "戦乙女", "hall", "m", 2, 4, 6, [], 3.8, "h033", "あなたのタップしているユニットが倒れたとき、持ち主の手札に戻す", {"return_dead": true})
	_add("h034", "蜂蜜酒", "hall", "s", 0, 0, 0, [], 2.5, "h034", "あなたのユニット1体を全回復する。1枚引く", {"aim": "ally", "play": [{"do": "heal", "to": "aim", "n": 99}, {"do": "draw", "n": 1}]})
	_add("h035", "宴の支度", "hall", "s", 0, 0, 0, [], 2.5, "h035", "この手番にあなたのユニットが生還していたら、2枚引く", {"aim": "", "play": [{"do": "draw", "n": 2, "if": "returned"}]})
	_add("h036", "館の誓い", "hall", "s", 1, 0, 0, [], 3.0, "h036", "次のあなたの手番まで、あなたのユニットは受けるダメージが1減る", {"aim": "", "play": [{"do": "ward", "n": 1}]})
	_add("h037", "斧の狂人", "fury", "m", 0, 4, 1, [], 3.0, "h037", "ブロックできない", {"no_block": true})
	_add("h038", "死を恐れぬ者", "fury", "m", 0, 2, 2, [], 2.8, "h038", "死亡：1枚引く", {"on": {"death": [{"do": "draw", "n": 1}]}})
	_add("h039", "猪武者", "fury", "m", 0, 2, 1, ["pierce"], 2.5, "h039")
	_add("h040", "熊皮の戦士", "fury", "m", 1, 5, 3, ["pierce"], 3.3, "h040")
	_add("h041", "壁割り", "fury", "m", 1, 4, 4, ["pierce"], 3.3, "h041")
	_add("h042", "泡吹く巨漢", "fury", "m", 1, 6, 5, [], 3.9, "h042", "ブロックできない", {"no_block": true})
	_add("h043", "死に花", "fury", "m", 1, 4, 2, ["pierce"], 3.4, "h043", "死亡：ランダムな相手のユニット1体に3ダメージ", {"on": {"death": [{"do": "dmg", "to": "random_foe", "n": 3}]}})
	_add("h044", "道連れの男", "fury", "m", 1, 3, 3, [], 3.1, "h044", "死亡：これを倒したユニットを破壊する", {"on": {"death": [{"do": "destroy", "to": "killer"}]}})
	_add("h045", "血まみれの長", "fury", "m", 2, 7, 6, ["pierce"], 4.5, "h045", "ユニットを倒したとき：アンタップする", {"on": {"kill": [{"do": "extra_attack", "to": "self"}]}})
	_add("h046", "選ばれし戦死者", "fury", "m", 2, 5, 5, [], 3.8, "h046", "死亡：手札に戻る", {"on": {"death": [{"do": "return_hand", "to": "dead"}]}})
	_add("h047", "血の誓い", "fury", "s", 0, 0, 0, [], 2.5, "h047", "あなたのユニット1体はこの手番、貫通と攻撃+3を得る", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "pierce", "temp": true}, {"do": "tatk", "to": "aim", "n": 3}]})
	_add("h048", "死地へ", "fury", "s", 1, 0, 0, [], 3.0, "h048", "あなたのユニットすべてはこの手番、貫通と攻撃+2を得る", {"aim": "", "play": [{"do": "kw", "to": "mine", "kw": "pierce", "temp": true}, {"do": "tatk", "to": "mine", "n": 2}]})
	_add("h049", "霧の斥候", "mist", "m", 0, 1, 2, ["lurk"], 2.5, "h049")
	_add("h050", "海鳥", "mist", "m", 0, 1, 1, ["lurk"], 2.7, "h050", "生還：1枚引く", {"on": {"return": [{"do": "draw", "n": 1}]}})
	_add("h051", "霧の舟乗り", "mist", "m", 1, 3, 3, ["lurk"], 3.0, "h051")
	_add("h052", "霧の中の影", "mist", "m", 1, 4, 2, ["lurk"], 3.0, "h052")
	_add("h053", "幽霊船の水夫", "mist", "m", 1, 2, 2, ["charge", "lurk"], 2.9, "h053")
	_add("h054", "霧笛の男", "mist", "m", 1, 2, 4, [], 3.1, "h054", "登場：あなたの他のユニット1体に潜伏を与える", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "lurk"}]})
	_add("h055", "密貿易の船頭", "mist", "m", 1, 2, 3, ["lurk"], 3.2, "h055", "生還：1ゴールド得る", {"on": {"return": [{"do": "gold", "n": 1}]}})
	_add("h056", "海霧の魔女", "mist", "m", 2, 3, 5, [], 3.4, "h056", "あなたのユニットは潜伏を持つ", {"aura": {"kw": "lurk", "self": true}})
	_add("h057", "幽霊船", "mist", "m", 2, 4, 6, ["lurk"], 4.0, "h057", "攻撃時：相手のユニットすべてに1ダメージ", {"on": {"attack": [{"do": "dmg", "to": "foes", "n": 1}]}})
	_add("h058", "霧隠れ", "mist", "s", 0, 0, 0, [], 2.5, "h058", "あなたのユニット1体に潜伏を与える。1枚引く", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "lurk"}, {"do": "draw", "n": 1}]})
	_add("h059", "海へ還す", "mist", "s", 1, 0, 0, [], 3.0, "h059", "ユニット1体を、持ち主の手札に戻す。1枚引く", {"aim": "unit", "play": [{"do": "return_hand", "to": "aim"}, {"do": "draw", "n": 1}]})
	_add("h060", "濃霧", "mist", "s", 1, 0, 0, [], 3.0, "h060", "次のあなたの手番まで、あなたのユニットは攻撃の対象にならない", {"aim": "", "play": [{"do": "fog"}]})
	_add("h061", "竪琴の娘", "skald", "m", 0, 1, 2, [], 2.6, "h061", "登場：あなたの他のユニット1体に+1/+1", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 1, "hp": 1}]})
	_add("h062", "歌い手", "skald", "m", 0, 0, 3, [], 2.6, "h062", "あなたの他のユニットが攻撃するたび、それはこの手番、攻撃+1", {"on": {"ally_attack": [{"do": "tatk", "to": "aim", "n": 1}]}})
	_add("h063", "語り部", "skald", "m", 1, 1, 4, [], 3.0, "h063", "あなたのユニットが生還するたび、1枚引く", {"on": {"ally_return": [{"do": "draw", "n": 1}]}})
	_add("h064", "戦の詩人", "skald", "m", 1, 2, 3, [], 3.0, "h064", "あなたのユニットの「生還：」は2回働く", {"return_double": true})
	_add("h065", "弔いの歌い手", "skald", "m", 1, 2, 4, [], 3.1, "h065", "あなたのタップしているユニットが倒れるたび、1枚引く", {"on": {"tired_death": [{"do": "draw", "n": 1}]}})
	_add("h066", "王の詩人", "skald", "m", 1, 3, 3, [], 3.1, "h066", "戴冠：あなたのユニットは攻撃+1", {"crowned": {"self_atk": 1, "aura_atk": 1}})
	_add("h067", "風読みの巫女", "skald", "m", 2, 3, 6, [], 3.6, "h067", "登場：あなたの他のユニットすべての「生還：」を1回働かせる", {"aim": "", "play": [{"do": "return_fx", "to": "others"}]})
	_add("h068", "勇気の歌", "skald", "s", 0, 0, 0, [], 2.5, "h068", "あなたのユニット1体に+2/+2", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 2, "hp": 2}]})
	_add("h069", "門出の歌", "skald", "s", 0, 0, 0, [], 2.5, "h069", "あなたのユニット1体に+1/+1。それが次に生還したとき、2枚引く", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 1, "hp": 1}, {"do": "departure", "to": "aim"}]})
	_add("h070", "鎮めの歌", "skald", "s", 1, 0, 0, [], 3.0, "h070", "相手のユニット1体は、次のあなたの手番まで攻撃もブロックもできない", {"aim": "foe", "play": [{"do": "calm", "to": "aim"}]})
	_add("h071", "英雄譚", "skald", "s", 1, 0, 0, [], 3.0, "h071", "あなたのユニット1体に+3/+3。1枚引く", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 3, "hp": 3}, {"do": "draw", "n": 1}]})
	_add("h072", "大合唱", "skald", "s", 2, 0, 0, [], 3.5, "h072", "あなたのユニットすべてに+2/+2。この手番、貫通を得る", {"aim": "", "play": [{"do": "buff", "to": "mine", "atk": 2, "hp": 2}, {"do": "kw", "to": "mine", "kw": "pierce", "temp": true}]})
	_add("h073", "小銭", "", "s", 0, 0, 0, [], 2.5, "coin", "1ゴールド得る", {"aim": "", "play": [{"do": "gold", "n": 1}]})
	_add("h074", "略奪品", "", "s", 0, 0, 0, [], 2.5, "h074", "この手番、あなたのユニットがプレイヤーにダメージを与えていたら、2ゴールド得る", {"aim": "", "play": [{"do": "gold", "n": 2, "if": "unit_hit"}]})
	_add("h075", "毛皮商", "", "m", 1, 1, 3, [], 2.8, "h075", "あなたの手番の始めに1ゴールド得る", {"on": {"turn_start": [{"do": "gold", "n": 1}]}})
	_add("h076", "占いの骨", "", "s", 1, 0, 0, [], 3.0, "h076", "2枚引く", {"aim": "", "play": [{"do": "draw", "n": 2}]})
	_add("h077", "投げ斧", "", "s", 0, 0, 0, [], 2.5, "h077", "相手のユニット1体に2ダメージ", {"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 2}]})
	_add("h078", "手負いを討て", "", "s", 0, 0, 0, [], 2.5, "h078", "相手のタップしているユニット1体に4ダメージ", {"aim": "foe_tired", "play": [{"do": "dmg", "to": "aim", "n": 4}]})
	_add("h079", "首狩り", "", "s", 1, 0, 0, [], 3.0, "h079", "相手のユニット1体を破壊する", {"aim": "foe", "play": [{"do": "destroy", "to": "aim"}]})
	_add("h080", "時化", "", "s", 1, 0, 0, [], 3.0, "h080", "タップしているユニットすべてに2ダメージ（全員の）", {"aim": "", "play": [{"do": "dmg", "to": "all_tired", "n": 2}]})
	_add("h081", "大波", "", "s", 2, 0, 0, [], 3.5, "h081", "相手のユニットすべてに3ダメージ", {"aim": "", "play": [{"do": "dmg", "to": "foes", "n": 3}]})
	_add("h082", "神々の黄昏", "", "s", 2, 0, 0, [], 3.5, "h082", "ユニットをすべて破壊する（全員の）", {"aim": "", "play": [{"do": "destroy", "to": "all"}]})
	_add("h083", "投げ槍", "", "s", 1, 0, 0, [], 3.0, "h083", "相手1人の顔に3ダメージ", {"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 3}]})
	_add("h084", "王を討つ斧", "", "s", 2, 0, 0, [], 3.5, "h084", "相手1人の顔に7ダメージ", {"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 7}]})
	_add("h085", "浜の見張り", "", "m", 0, 0, 5, [], 2.6, "h085")
	_add("h086", "石頭", "", "m", 0, 1, 1, ["tough"], 2.4, "h086")
	_add("h087", "雇われ戦士", "", "m", 1, 5, 4, [], 3.2, "h087")
	_add("h088", "氷原の熊", "", "m", 1, 3, 6, [], 3.2, "h088")
	_add("h089", "霜の巨人", "", "m", 2, 6, 7, ["tough"], 4.1, "h089")
	_add("h090", "玉座の番人", "", "m", 1, 4, 4, [], 3.4, "h090", "戴冠：不屈", {"crowned": {"kw": ["tough"]}})
	_add("h091", "冠を戴く狼", "", "m", 0, 2, 1, [], 2.6, "h091", "戴冠：潜伏", {"crowned": {"kw": ["lurk"]}})
	_add("h092", "冠盗り", "", "m", 1, 3, 2, ["charge"], 3.2, "h092", "あなたがレガリアを得るたび、1ゴールド得て、1枚引く", {"on": {"crowned": [{"do": "gold", "n": 1}, {"do": "draw", "n": 1}]}})
	_add("h093", "王の凱旋", "", "s", 1, 0, 0, [], 3.0, "h093", "1枚引く。この手番にあなたのユニットが生還していたら、レガリアを奪う", {"aim": "", "play": [{"do": "draw", "n": 1}, {"do": "crown_take", "if": "returned"}]})
	_add("h094", "伏兵", "", "t", 1, 0, 0, [], 3.0, "b34", "手動：攻撃されたとき開ける。攻撃してきたユニットを破壊する", {"trap": {"when": "attacked", "manual": true, "fx": [{"do": "destroy", "to": "attacker"}]}})
	_add("h095", "逆茂木", "", "t", 0, 0, 0, [], 2.5, "b31", "自動：あなたが攻撃されたとき、攻撃してきたユニットに3ダメージ", {"trap": {"when": "attacked", "fx": [{"do": "dmg", "to": "attacker", "n": 3}]}})
	_add("h096", "見張りの角笛", "", "t", 0, 0, 0, [], 2.5, "h096", "自動：あなたのタップしているユニットが攻撃されたとき、その攻撃を無効にする", {"trap": {"when": "tired_attacked", "fx": [{"do": "negate"}]}})
	_add("h097", "追っ手", "", "t", 0, 0, 0, [], 2.5, "h097", "自動：レガリアを奪われたとき、奪った相手のいちばん攻撃の高いユニットを破壊する", {"trap": {"when": "lose_regalia", "fx": [{"do": "destroy", "to": "thief_top"}]}})
	_add("h098", "凱旋の刻印", "", "e", 0, 0, 0, [], 2.5, "h098", "刻印：持ち主は、自分のユニットが生還した手番にもう1枚引く。刻んだとき：あなたのユニット1体に+1/+1", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 1, "hp": 1}], "seal": "return"})
	_add("h099", "海賊旗の刻印", "", "e", 0, 0, 0, [], 2.5, "h099", "刻印：持ち主のユニットは突撃を持つ。刻んだとき：あなたのユニット1体はこの手番、突撃を得る", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "charge", "temp": true}], "seal": "flag"})
	_add("h100", "上納の刻印", "", "e", 1, 0, 0, [], 3.0, "h100", "刻印：持ち主の手番の終わりに、ほかの全員の顔に1ダメージ。刻んだとき：1ゴールド得る", {"aim": "", "play": [{"do": "gold", "n": 1}], "seal": "tax"})
