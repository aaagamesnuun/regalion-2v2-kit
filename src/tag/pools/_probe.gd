extends RefCounted
## 試し用の箱（ext/order.gd の 先陣・締め・挟撃 を動かして見るため）。パターンには入れない。
## いつもの箱のプリセット2組（40枚）のうち4枚だけ、同じ役者（絵と名前）のまま中身を差しかえる。

const V040 = preload("v040.gd")

const ID := "_probe"
const NAME := "試しの箱（先陣・締め・挟撃）"
const BY := "W1"
const NOTE := "拡張の口を試すための40枚。遊ぶための箱ではない。"
const KW := ["charge", "guard", "poison", "tough", "fly", "pincer"]
const TRIG := ["link", "opener", "closer"]
const RULES := {}
const PRESET := V040.PRESET
const PRESET_NAME := V040.PRESET_NAME
const PRESET_NOTE := V040.PRESET_NOTE
const TABA := []

## 差しかえ：id → [コスト, 攻撃力, 体力, kw, 文, fx]
const SWAP := {
	"a03": [1, 1, 2, [], "先陣：敵の駒1体に1ダメージ。", {"opener": [["dmg", "pick_enemy_unit", 1]]}],
	"a05": [2, 1, 3, ["pincer"], "", {}],
	"a11": [4, 3, 3, ["pincer"], "", {}],
	"b02": [1, 1, 2, [], "出たとき：味方の王を2回復。\n締め：1枚引く。", {"on": [["heal", "my_king", 2]], "closer": [["draw", "me", 1]]}],
}


static func build(add: Callable) -> void:
	var keep := {}
	for k in PRESET:
		for id in PRESET[k]:
			keep[id] = true
	V040.build(func(id, name, ink, kind, cost, atk, hp, kw, text, fx = {}):
		if SWAP.has(id):
			var w: Array = SWAP[id]
			add.call(id, name, ink, kind, w[0], w[1], w[2], w[3], w[4], w[5])
		elif keep.has(id) or bool(fx.get("token", false)):
			add.call(id, name, ink, kind, cost, atk, hp, kw, text, fx))
