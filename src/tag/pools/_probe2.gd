extends RefCounted
## 試し用の箱（W3：罠・伏せ・耳打ち）。パターンには入れない（テスト用）。
## いつもの箱のプリセット2組（40枚）のうち9枚だけ、同じ役者（絵と名前）のまま中身を差しかえる。

const V040 = preload("v040.gd")

const ID := "_probe2"
const NAME := "試しの箱（罠・伏せ・耳打ち）"
const BY := "W3"
const NOTE := "割りこみの仕組みを試すための40枚。遊ぶための箱ではない。"
const KW := ["charge", "guard", "poison", "tough", "morph", "whisper"]
const TRIG := ["link"]
const RULES := {}
const PRESET := V040.PRESET
const PRESET_NAME := V040.PRESET_NAME
const PRESET_NOTE := V040.PRESET_NOTE
const TABA := []

## 差しかえ：id → [種類, コスト, 攻撃力, 体力, kw, 文, fx]
const SWAP := {
	"a05": ["m", 2, 1, 3, ["whisper"], "", {}],
	"a06": ["m", 2, 3, 1, [], "", {}],
	"a09": ["m", 3, 3, 2, [], "出たとき：敵の手札を無作為に1枚見る。\n連携：敵の駒か王に3ダメージ。", {"on": [["peek", "enemy", 1]], "link": [["dmg", "pick_enemy", 3]]}],
	"a11": ["m", 4, 3, 3, ["morph"], "表になったとき：敵の駒すべてに1ダメージ。", {"flip": [["dmg", "enemy_units", 1]]}],
	"a13": ["m", 5, 4, 4, [], "連携：出したその手番から攻撃できる。", {"link": [["ready", "self"]]}],
	"a14": ["m", 7, 7, 6, ["morph"], "出たとき：敵の王に3ダメージ。\n表になったとき：敵の駒すべてに2ダメージ。", {"on": [["dmg", "enemy_king", 3]], "flip": [["dmg", "enemy_units", 2]]}],
	"a15": ["t", 2, 0, 0, [], "罠：敵の駒が攻撃したとき、その駒に4ダメージ。", {"when": "attack", "trap": [["dmg", "ctx_unit", 4]]}],
	"a16": ["t", 2, 0, 0, [], "罠：敵の駒が攻撃したとき、その攻撃は起きない。", {"when": "attack", "trap": [["cancel"]]}],
	"b15": ["t", 3, 0, 0, [], "罠：敵が呪文を使ったとき、その呪文は何も起こさない。", {"when": "spell", "trap": [["cancel"]]}],
	"b16": ["t", 2, 0, 0, [], "罠：敵が駒を出したとき、その駒を持ち主の手札に戻す。", {"when": "summoned", "trap": [["bounce", "ctx_unit"]]}],
}


static func build(add: Callable) -> void:
	var keep := {}
	for k in PRESET:
		for id in PRESET[k]:
			keep[id] = true
	V040.build(func(id, name, ink, kind, cost, atk, hp, kw, text, fx = {}):
		if SWAP.has(id):
			var w: Array = SWAP[id]
			add.call(id, name, ink, w[0], w[1], w[2], w[3], w[4], w[5], w[6])
		elif keep.has(id) or bool(fx.get("token", false)):
			add.call(id, name, ink, kind, cost, atk, hp, kw, text, fx))
