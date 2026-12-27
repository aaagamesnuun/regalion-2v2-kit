extends RefCounted
## プール07「鐘と眠り」。札の正本 design/pools/pool07.json。タップの卓専用。
const KW := ["vigil", "first", "slumber"]
const KW_NAME := {"vigil": "警戒", "first": "先制", "slumber": "熟睡"}
const KW_DESC := {
	"vigil": "あなたの手番の終わりにアンタップする。",
	"first": "殴り合いで先にダメージを与える。それで相手が倒れたら、ダメージを受けない。",
	"slumber": "タップして登場し、手番の始めにアンタップしない（アンタップするまでタップしたまま）。",
}
const KW_SHORT := {"vigil": "あなたの手番の終わりにアンタップする", "first": "先にダメージを与え、倒せば反撃を受けない", "slumber": "アンタップするまでタップしたまま"}
const TERMS := [
	["タップ", "効果で、ユニットをタップした状態にする。持ち主の次の手番の始めに取れる。"],
	["アンタップ", "効果で、タップ状態を解除する。召喚酔いでなければ、また攻撃できる。"],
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
	["タップ", "攻撃するとタップする。タップ中は攻撃・ブロックできず、相手に狙われる。通常は次のあなたの手番の始めにアンタップする。"],
	["戦う", "2体が、攻撃の数だけ同時にダメージを与え合う。"],
	["奪う", "あなたの場へ移す。その手番は攻撃できない。"],
]
const LINES := ["watch", "bell", "pipe", "raid", "giant", "dream"]
const LINE_NAME := {"watch": "番", "bell": "鐘", "pipe": "笛", "raid": "襲", "giant": "巨", "dream": "夢", "": "無"}
const LINE_SUB := {"watch": "警戒", "bell": "アンタップする", "pipe": "タップする", "raid": "先制", "giant": "熟睡", "dream": "夢"}
const KIND_NAME := {"m": "ユニット", "s": "呪文", "t": "罠", "e": "刻印"}
const SEAL_NAME := {"vigil": "不眠", "sleep": "眠り", "raid": "夜襲"}
const SEAL_DESC := {
	"vigil": "持ち主のユニットは警戒を持つ",
	"sleep": "持ち主の手番の始めに、持ち主のアンタップしているユニットからランダムに1体がタップする",
	"raid": "持ち主は、自分のユニットが1回でも攻撃した手番の終わりに1枚引く",
}

## 遊び方の紙（papers.gd）に出す、このプールの見本の札と注記。
## cost＝コスト0・1・2・戴冠の見本／scene＝攻撃の図（左の相手・右の相手・自分のユニット）／notes＝キーワードの下の注記。
## 任意：trap＝罠の説明の差し替え／tired＝タップの説明の差し替え。
const HOWTO := {
	"cost": ["g073", "g004", "g032", "g090"],
	"scene": ["g007", "g040", "g028"],
	"notes": ["タップする：効果で相手の駒を倒す（ブロックできず、狙える）", "アンタップする：効果でタップ状態を解除する"],
	"tired": "タップしたユニットはブロックできない。通常は次の自分の手番の始めにアンタップする（熟睡などを除く）。相手のタップしたユニットへは直接引ける（ブロックは挟めない）。",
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
		if body.contains(t[0]) or (t[0] == "アンタップ" and body.contains("アンタップ")) or (t[0] == "タップ" and body.contains("タップ")):
			out.append([t[0], t[1]])
	return out


## ボット用の本文の目安。札の数字は正本のまま。
static func text_value(c: Dictionary) -> float:
	var v := 0.0
	if c.has("on"):
		v += 1.0
		if c.on.has("turn_start") or c.on.has("ally_wake"):
			v += 1.0
	if c.has("aura") or c.get("guard_tired", false):
		v += 1.5
	if c.has("crowned"):
		v += 0.4
	return v

static func _add(id: String, name: String, line: String, kind: String, cost: int, atk: int, hp: int, kw: Array, pw: float,
		art: String, text: String = "", extra: Dictionary = {}) -> void:
	var c := {"id": id, "name": name, "kind": kind, "rar": "", "line": line, "cost": cost, "reg": false, "atk": atk, "hp": hp,
		"kw": kw, "pw": pw, "text": text, "aim": "", "pool": "g", "art": art}
	c.merge(extra, true)
	_all[id] = c
	_ids.append(id)


static func _build() -> void:
	_all = {}
	_ids = []
	_add("g001", "夜警", "watch", "m", 0, 1, 2, ["vigil"], 2.75, "g001", "")
	_add("g002", "番犬", "watch", "m", 0, 2, 1, ["vigil"], 2.75, "g002", "")
	_add("g003", "篝火の番", "watch", "m", 0, 0, 4, [], 3.03, "g003", "戴冠：あなたの手番の終わりに、タップしている味方のうち攻撃がいちばん高い1体をアンタップする", {"on": {"turn_end": [{"do": "wake", "to": "top_tired_other", "if": "crowned"}]}})
	_add("g004", "不寝番の槍兵", "watch", "m", 1, 3, 4, ["vigil"], 3.58, "g004", "")
	_add("g005", "城壁の歩哨", "watch", "m", 1, 4, 3, ["vigil"], 3.58, "g005", "")
	_add("g006", "見張り台の射手", "watch", "m", 1, 2, 3, ["vigil"], 3.62, "g006", "攻撃時：ランダムな相手のタップしているユニット1体に2ダメージ", {"on": {"attack": [{"do": "dmg", "to": "random_foe_tired", "n": 2}]}})
	_add("g007", "城門の古兵", "watch", "m", 1, 1, 6, [], 3.78, "g007", "ブロックしたとき：1枚引く", {"on": {"block": [{"do": "draw", "n": 1}]}})
	_add("g008", "近衛の盾", "watch", "m", 1, 4, 5, [], 3.95, "g008", "戴冠：警戒", {"crowned": {"kw": ["vigil"]}})
	_add("g009", "城代", "watch", "m", 2, 4, 6, ["vigil"], 4.53, "g009", "あなたの他のユニットは警戒を持つ", {"aura": {"kw": "vigil"}})
	_add("g010", "暁の衛士長", "watch", "m", 2, 5, 5, ["vigil", "first"], 4.33, "g010", "")
	_add("g011", "不寝の誓い", "watch", "s", 0, 0, 0, [], 2.5, "g011", "あなたのユニット1体に警戒を与える", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "vigil"}]})
	_add("g012", "夜通しの守り", "watch", "s", 1, 0, 0, [], 3.0, "g012", "あなたのユニットすべてはこの手番、警戒と攻撃+1を得る", {"aim": "", "play": [{"do": "kw", "to": "mine", "kw": "vigil", "temp": true}, {"do": "tatk", "to": "mine", "n": 1}]})
	_add("g013", "鐘つきの小僧", "bell", "m", 0, 1, 2, [], 2.95, "g013", "登場：あなたの他のユニット1体をアンタップする", {"aim": "ally", "play": [{"do": "wake", "to": "aim"}]})
	_add("g014", "朝告げ鳥", "bell", "m", 0, 1, 1, [], 2.87, "g014", "死亡：あなたのユニットすべてをアンタップする", {"on": {"death": [{"do": "wake", "to": "mine"}]}})
	_add("g015", "鐘楼守", "bell", "m", 1, 2, 4, [], 3.7, "g015", "あなたの手番の終わりに、タップしている味方のうち攻撃がいちばん高い1体をアンタップする", {"on": {"turn_end": [{"do": "wake", "to": "top_tired_other"}]}})
	_add("g016", "伝令", "bell", "m", 1, 3, 2, [], 3.62, "g016", "登場：あなたのユニットすべてをアンタップする", {"aim": "", "play": [{"do": "wake", "to": "mine"}]})
	_add("g017", "暁の喇叭手", "bell", "m", 1, 2, 3, [], 3.62, "g017", "攻撃時：タップしている他の味方のうち、攻撃がいちばん高い1体をアンタップする", {"on": {"attack": [{"do": "wake", "to": "top_tired_other"}]}})
	_add("g018", "寝起きの熊", "bell", "m", 1, 3, 3, [], 3.7, "g018", "アンタップするたび、+2/+2", {"on": {"wake": [{"do": "buff", "to": "self", "atk": 2, "hp": 2}]}})
	_add("g019", "目覚めの司祭", "bell", "m", 1, 1, 4, [], 3.62, "g019", "あなたのユニットがアンタップするたび、1枚引く（1手番に1回）", {"on": {"ally_wake": [{"do": "draw", "n": 1, "once": true, "once_key": "wake_once"}]}})
	_add("g020", "大鐘の巨匠", "bell", "m", 2, 4, 5, [], 4.45, "g020", "あなたのユニットがアンタップするたび、ランダムな相手のユニット1体に2ダメージ", {"on": {"ally_wake": [{"do": "dmg", "to": "random_live_foe", "n": 2}]}})
	_add("g021", "夜明けの女王", "bell", "m", 2, 5, 5, [], 4.53, "g021", "登場：あなたのユニットすべてをアンタップし、あなたの他のユニットすべてに+1/+1", {"aim": "", "play": [{"do": "wake", "to": "mine"}, {"do": "buff", "to": "others", "atk": 1, "hp": 1}]})
	_add("g022", "目覚めの鐘", "bell", "s", 0, 0, 0, [], 2.5, "g022", "あなたのユニット1体をアンタップする。1枚引く", {"aim": "ally", "play": [{"do": "wake", "to": "aim"}, {"do": "draw", "n": 1}]})
	_add("g023", "叩き起こせ", "bell", "s", 0, 0, 0, [], 2.5, "g023", "あなたのユニット1体をアンタップする", {"aim": "ally", "play": [{"do": "wake", "to": "aim"}, {"do": "extra_attack", "to": "aim"}]})
	_add("g024", "総員起こし", "bell", "s", 1, 0, 0, [], 3.0, "g024", "あなたのユニットすべてをアンタップし、+0/+1を与える", {"aim": "", "play": [{"do": "wake", "to": "mine"}, {"do": "buff", "to": "mine", "atk": 0, "hp": 1}]})
	_add("g025", "子守歌の娘", "pipe", "m", 0, 1, 2, [], 2.95, "g025", "登場：相手のユニット1体をタップする", {"aim": "foe", "play": [{"do": "tire", "to": "aim"}]})
	_add("g026", "眠り粉の行商", "pipe", "m", 0, 2, 2, [], 3.03, "g026", "プレイヤーにダメージを与えたとき：そのプレイヤーの攻撃がいちばん高いユニットをタップする", {"on": {"hit_face": [{"do": "tire", "to": "aim_top_fresh"}]}})
	_add("g027", "眠り蛾", "pipe", "m", 0, 1, 1, [], 2.87, "g027", "あなたの手番の終わりに、ランダムな相手のユニット1体をタップする", {"on": {"turn_end": [{"do": "tire", "to": "random_foe_fresh"}]}})
	_add("g028", "笛吹き", "pipe", "m", 1, 2, 4, [], 3.7, "g028", "攻撃時：攻撃の相手の、攻撃がいちばん高いユニットをタップする", {"on": {"attack": [{"do": "tire", "to": "aim_top_fresh"}]}})
	_add("g029", "砂男", "pipe", "m", 1, 1, 3, [], 3.53, "g029", "あなたの手番の始めに、ランダムな相手のユニット1体をタップする", {"on": {"turn_start": [{"do": "tire", "to": "random_foe_fresh"}]}})
	_add("g030", "微睡みの楽師", "pipe", "m", 1, 2, 3, [], 3.62, "g030", "登場：相手のユニット1体をタップする。それは次の手番の始めにアンタップしない", {"aim": "foe", "play": [{"do": "tire", "to": "aim", "skip_wake": true}]})
	_add("g031", "竪琴弾き", "pipe", "m", 1, 3, 3, [], 3.7, "g031", "相手のタップしているユニットは攻撃-2", {"aura": {"foe_tired_atk": -2}})
	_add("g032", "眠りの魔女", "pipe", "m", 2, 3, 5, [], 4.37, "g032", "登場：相手のユニットすべてをタップする", {"aim": "", "play": [{"do": "tire", "to": "foes"}]})
	_add("g033", "大笛吹き", "pipe", "m", 2, 4, 6, [], 4.53, "g033", "攻撃時：攻撃の相手のユニットすべてをタップする", {"on": {"attack": [{"do": "tire", "to": "aim_army"}]}})
	_add("g034", "子守歌", "pipe", "s", 0, 0, 0, [], 2.5, "g034", "相手のユニット1体をタップする。1枚引く", {"aim": "foe", "play": [{"do": "tire", "to": "aim"}, {"do": "draw", "n": 1}]})
	_add("g035", "眠り粉", "pipe", "s", 0, 0, 0, [], 2.5, "g035", "相手のユニット1体をタップし、1ダメージを与える", {"aim": "foe", "play": [{"do": "tire", "to": "aim"}, {"do": "dmg", "to": "aim", "n": 1}]})
	_add("g036", "眠りの霧", "pipe", "s", 1, 0, 0, [], 3.0, "g036", "相手1人のユニットすべてをタップする", {"aim": "rival", "play": [{"do": "tire", "to": "aim_army"}]})
	_add("g037", "寝首掻き", "raid", "m", 0, 1, 2, ["first"], 2.75, "g037", "")
	_add("g038", "夜盗", "raid", "m", 0, 2, 1, [], 2.95, "g038", "ユニットを倒したとき：1枚引く", {"on": {"kill": [{"do": "draw", "n": 1}]}})
	_add("g039", "松明持ち", "raid", "m", 0, 2, 2, [], 3.03, "g039", "登場：相手のタップしているユニット1体に2ダメージ", {"aim": "foe_tired", "play": [{"do": "dmg", "to": "aim", "n": 2}]})
	_add("g040", "黒装束", "raid", "m", 1, 3, 4, ["first"], 3.58, "g040", "")
	_add("g041", "闇の刺客", "raid", "m", 1, 4, 2, ["first"], 3.5, "g041", "")
	_add("g042", "闇討ちの兵", "raid", "m", 1, 3, 3, [], 3.7, "g042", "登場：相手のタップしているユニット1体と戦う", {"aim": "foe_tired", "play": [{"do": "fight", "to": "aim", "use_src": true}]})
	_add("g043", "追い討ちの斧", "raid", "m", 1, 4, 4, [], 3.87, "g043", "ユニットを倒したとき：アンタップする", {"on": {"kill": [{"do": "extra_attack", "to": "self"}]}})
	_add("g044", "火付け", "raid", "m", 1, 2, 3, [], 3.62, "g044", "登場：相手のタップしているユニットすべてに2ダメージ", {"aim": "", "play": [{"do": "dmg", "to": "foes_tired", "n": 2}]})
	_add("g045", "人さらい", "raid", "m", 2, 2, 4, [], 4.2, "g045", "登場：相手のタップしているユニット1体を奪う", {"aim": "foe_tired_room", "play": [{"do": "steal_unit", "to": "aim"}]})
	_add("g046", "闇夜の将", "raid", "m", 2, 5, 6, ["first"], 4.62, "g046", "ユニットを倒したとき：1枚引く", {"on": {"kill": [{"do": "draw", "n": 1}]}})
	_add("g047", "寝首を掻く", "raid", "s", 0, 0, 0, [], 2.5, "g047", "相手のタップしているユニット1体に4ダメージ", {"aim": "foe_tired", "play": [{"do": "dmg", "to": "aim", "n": 4}]})
	_add("g048", "闇討ち", "raid", "s", 0, 0, 0, [], 2.5, "g048", "あなたのユニット1体はこの手番、先制と攻撃+2を得る", {"aim": "ally", "play": [{"do": "kw", "to": "aim", "kw": "first", "temp": true}, {"do": "tatk", "to": "aim", "n": 2}]})
	_add("g049", "眠る石像", "giant", "m", 0, 3, 5, ["slumber"], 3.17, "g049", "")
	_add("g050", "冬眠の熊", "giant", "m", 0, 3, 3, [], 3.2, "g050", "タップして登場する", {"enter_tired": true})
	_add("g051", "肩乗りの小鬼", "giant", "m", 0, 1, 1, [], 2.87, "g051", "登場：あなたの他のユニット1体をアンタップする。それが攻撃5以上なら、1枚引く", {"aim": "ally", "play": [{"do": "wake", "to": "aim"}, {"do": "draw", "n": 1, "if": "aim_atk5"}]})
	_add("g052", "眠れる丘の巨人", "giant", "m", 1, 6, 8, ["slumber"], 4.17, "g052", "")
	_add("g053", "寝ぼけた巨人", "giant", "m", 1, 5, 6, [], 4.12, "g053", "タップして登場する", {"enter_tired": true})
	_add("g054", "夢見る古木", "giant", "m", 1, 2, 8, ["slumber"], 4.03, "g054", "タップしている間、あなたの手番の始めに1枚引く", {"on": {"turn_start": [{"do": "draw", "n": 1, "if": "self_tired"}]}})
	_add("g055", "巨人使い", "giant", "m", 1, 2, 3, [], 3.62, "g055", "あなたの手番の始めに、タップしている味方のうち攻撃がいちばん高い1体をアンタップする", {"on": {"turn_start": [{"do": "wake", "to": "top_tired_other"}]}})
	_add("g056", "寝ずの世話係", "giant", "m", 1, 2, 4, [], 3.7, "g056", "あなたのタップしているユニットは、受けるダメージが1減る", {"aura": {"tired_reduce": 1}})
	_add("g057", "地鳴りの巨人", "giant", "m", 2, 8, 8, ["slumber"], 4.9, "g057", "アンタップしたとき：相手のユニットすべてに2ダメージ", {"on": {"wake": [{"do": "dmg", "to": "foes", "n": 2}]}})
	_add("g058", "眠れる竜", "giant", "m", 2, 6, 7, ["slumber"], 4.78, "g058", "タップしている間、あなたの手番の終わりに、相手のユニットすべてに1ダメージ", {"on": {"turn_end": [{"do": "dmg", "to": "foes", "n": 1, "if": "self_tired"}]}})
	_add("g059", "揺り起こす", "giant", "s", 0, 0, 0, [], 2.5, "g059", "あなたのユニット1体をアンタップする。そのユニットはこの手番、攻撃+2", {"aim": "ally", "play": [{"do": "wake", "to": "aim"}, {"do": "tatk", "to": "aim", "n": 2}]})
	_add("g060", "地響き", "giant", "s", 1, 0, 0, [], 3.0, "g060", "あなたの攻撃5以上のユニット1体は、この手番ブロックされない", {"aim": "ally_atk5", "play": [{"do": "unblockable", "to": "aim"}]})
	_add("g061", "夢遊病者", "dream", "m", 0, 3, 2, [], 3.12, "g061", "攻撃したあと、持ち主の手札に戻る", {"on": {"after_attack": [{"do": "return_hand", "to": "self", "keep_full": true}]}})
	_add("g062", "夢枕", "dream", "m", 0, 0, 3, [], 2.95, "g062", "あなたのタップしているユニットが攻撃されるたび、1枚引く", {"on": {"ally_targeted_tired": [{"do": "draw", "n": 1}]}})
	_add("g063", "夢魔", "dream", "m", 1, 3, 3, [], 3.7, "g063", "相手のユニットがタップするたび、そのユニットに1ダメージ", {"on": {"foe_tired": [{"do": "dmg", "to": "aim", "n": 1}]}})
	_add("g064", "夢喰い", "dream", "m", 1, 2, 2, [], 3.53, "g064", "登場：相手のタップしているユニット1体を破壊する", {"aim": "foe_tired", "play": [{"do": "destroy", "to": "aim"}]})
	_add("g065", "まどろみの賢者", "dream", "m", 1, 1, 4, [], 3.62, "g065", "あなたの手番の終わりに、あなたのユニットが1体もタップしていなければ、1枚引く", {"on": {"turn_end": [{"do": "draw", "n": 1, "if": "none_tired"}]}})
	_add("g066", "帳の番人", "dream", "m", 1, 1, 5, [], 3.7, "g066", "相手は、あなたのほかのタップしているユニットを攻撃できない", {"guard_tired": true})
	_add("g067", "夢紡ぎ", "dream", "m", 1, 2, 3, [], 3.62, "g067", "登場：タップしているユニット1体を、持ち主の手札に戻す", {"aim": "unit_tired", "play": [{"do": "return_hand", "to": "aim", "keep_full": true}]})
	_add("g068", "夢の主", "dream", "m", 2, 3, 6, [], 4.45, "g068", "登場：タップしているユニットをすべて、持ち主の手札に戻す", {"aim": "", "play": [{"do": "return_hand", "to": "all_tired", "keep_full": true}]})
	_add("g069", "白昼夢の王", "dream", "m", 2, 4, 6, [], 4.53, "g069", "あなたの手番の始めに、相手のタップしているユニット1体につき1枚引く（2枚まで）", {"on": {"turn_start": [{"do": "draw_tired", "n": 2}]}})
	_add("g070", "夢に還す", "dream", "s", 0, 0, 0, [], 2.5, "g070", "タップしているユニット1体を、持ち主の手札に戻す", {"aim": "unit_tired", "play": [{"do": "return_hand", "to": "aim", "keep_full": true}]})
	_add("g071", "うたた寝", "dream", "s", 0, 0, 0, [], 2.5, "g071", "1枚引く。相手のユニットが2体以上タップしていたら、もう1枚引く", {"aim": "", "play": [{"do": "draw", "n": 1}, {"do": "draw", "n": 1, "if": "two_foe_tired"}]})
	_add("g072", "悪夢", "dream", "s", 1, 0, 0, [], 3.0, "g072", "相手のタップしているユニットすべてに3ダメージ", {"aim": "", "play": [{"do": "dmg", "to": "foes_tired", "n": 3}]})
	_add("g073", "小銭", "", "s", 0, 0, 0, [], 2.5, "coin", "1ゴールド得る", {"aim": "", "play": [{"do": "gold", "n": 1}]})
	_add("g074", "寝酒", "", "s", 0, 0, 0, [], 2.5, "g074", "あなたのアンタップしているユニット1体をタップする。2ゴールド得る", {"aim": "ally_fresh", "play": [{"do": "tire", "to": "aim"}, {"do": "gold", "n": 2}]})
	_add("g075", "夜店の主", "", "m", 1, 1, 3, [], 3.53, "g075", "あなたの手番の始めに1ゴールド得る", {"on": {"turn_start": [{"do": "gold", "n": 1}]}})
	_add("g076", "夜更かし", "", "s", 1, 0, 0, [], 3.0, "g076", "2枚引く", {"aim": "", "play": [{"do": "draw", "n": 2}]})
	_add("g077", "石つぶて", "", "s", 0, 0, 0, [], 2.5, "g077", "相手のユニット1体に2ダメージ", {"aim": "foe", "play": [{"do": "dmg", "to": "aim", "n": 2}]})
	_add("g078", "縛り首", "", "s", 1, 0, 0, [], 3.0, "g078", "相手のユニット1体を破壊する", {"aim": "foe", "play": [{"do": "destroy", "to": "aim"}]})
	_add("g079", "煮え湯", "", "s", 1, 0, 0, [], 3.0, "g079", "相手のユニットすべてに1ダメージ。1枚引く", {"aim": "", "play": [{"do": "dmg", "to": "foes", "n": 1}, {"do": "draw", "n": 1}]})
	_add("g080", "夜明けの裁き", "", "s", 2, 0, 0, [], 3.5, "g080", "タップしているユニットをすべて破壊する（全員の）", {"aim": "", "play": [{"do": "destroy", "to": "all_tired"}]})
	_add("g081", "投石機", "", "s", 2, 0, 0, [], 3.5, "g081", "相手のユニットすべてに3ダメージ", {"aim": "", "play": [{"do": "dmg", "to": "foes", "n": 3}]})
	_add("g082", "城壁の矢", "", "s", 1, 0, 0, [], 3.0, "g082", "相手1人の顔に3ダメージ", {"aim": "rival", "play": [{"do": "dmg", "to": "aim", "n": 3}]})
	_add("g083", "総攻撃の鐘", "", "s", 2, 0, 0, [], 3.5, "g083", "あなたのユニットすべてはこの手番、ブロックされない", {"aim": "", "play": [{"do": "unblockable", "to": "mine"}]})
	_add("g084", "土嚢積み", "", "m", 0, 0, 5, [], 2.92, "g084", "")
	_add("g085", "大盾の兵", "", "m", 1, 2, 7, [], 3.75, "g085", "")
	_add("g086", "雇われ剣士", "", "m", 1, 5, 4, [], 3.75, "g086", "")
	_add("g087", "重装の兵", "", "m", 1, 3, 6, [], 3.75, "g087", "")
	_add("g088", "攻城の巨兵", "", "m", 2, 7, 7, [], 4.67, "g088", "")
	_add("g089", "王位を狙う者", "", "m", 1, 3, 3, [], 3.7, "g089", "あなたがレガリアを得るたび、あなたのユニットすべてをアンタップする", {"on": {"crowned": [{"do": "wake", "to": "mine"}]}})
	_add("g090", "王の安眠", "", "s", 0, 0, 0, [], 2.5, "g090", "あなたのユニット1体をアンタップする。戴冠：代わりに、あなたのユニットすべてをアンタップする", {"aim": "ally", "play": [{"do": "wake", "to": "aim", "if": "uncrowned"}, {"do": "wake", "to": "mine", "if": "crowned"}]})
	_add("g091", "眠らぬ王", "", "m", 2, 4, 8, [], 4.7, "g091", "戴冠：警戒と攻撃+3", {"crowned": {"kw": ["vigil"], "atk": 3}})
	_add("g092", "寝所荒らし", "", "s", 1, 0, 0, [], 3.0, "g092", "1枚引く。レガリアを持つ相手のユニットが2体以上タップしていたら、レガリアを奪う", {"aim": "", "play": [{"do": "draw", "n": 1}, {"do": "crown_take", "if": "crown_two_tired"}]})
	_add("g093", "警鐘", "", "t", 0, 0, 0, [], 2.5, "g093", "自動：あなたが攻撃されたとき、あなたのユニットすべてをアンタップする", {"trap": {"when": "face_attacked", "fx": [{"do": "wake", "to": "mine"}]}})
	_add("g094", "寝たふり", "", "t", 0, 0, 0, [], 2.5, "g094", "自動：あなたのタップしているユニットが攻撃されたとき、そのユニットをアンタップし、+2/+2を与える", {"trap": {"when": "tired_attacked", "fx": [{"do": "wake", "to": "aim"}, {"do": "buff", "to": "aim", "atk": 2, "hp": 2}]}})
	_add("g095", "眠り茸", "", "t", 0, 0, 0, [], 2.5, "g095", "自動：相手がユニットを出したとき、そのユニットをタップする。それは次の手番の始めにアンタップしない", {"trap": {"when": "foe_unit", "fx": [{"do": "tire", "to": "entered", "skip_wake": true}]}})
	_add("g096", "落とし格子", "", "t", 1, 0, 0, [], 3.0, "g096", "手動：攻撃されたとき開ける。攻撃してきたユニットを破壊する", {"trap": {"when": "attacked", "manual": true, "fx": [{"do": "destroy", "to": "attacker"}]}})
	_add("g097", "夜泣き", "", "t", 0, 0, 0, [], 2.5, "g097", "自動：レガリアを奪われたとき、奪った相手のユニットすべてをタップする", {"trap": {"when": "lose_regalia", "fx": [{"do": "tire", "to": "thief_army"}]}})
	_add("g098", "不眠の刻印", "", "e", 1, 0, 0, [], 3.0, "g098", "刻印：持ち主のユニットは警戒を持つ。刻んだとき：あなたのユニットすべてをアンタップする", {"aim": "", "play": [{"do": "wake", "to": "mine"}], "seal": "vigil"})
	_add("g099", "眠りの刻印", "", "e", 0, 0, 0, [], 2.5, "g099", "刻印：持ち主の手番の始めに、持ち主のユニット1体がタップする。刻んだとき：相手のユニット1体をタップする", {"aim": "foe", "play": [{"do": "tire", "to": "aim"}], "seal": "sleep"})
	_add("g100", "夜襲の刻印", "", "e", 0, 0, 0, [], 2.5, "g100", "刻印：持ち主は、攻撃した手番の終わりに1枚引く。刻んだとき：あなたのユニット1体に+1/+1", {"aim": "ally", "play": [{"do": "buff", "to": "aim", "atk": 1, "hp": 1}], "seal": "raid"})
