extends RefCounted
## 芯のキーワード（突撃・守護・猛毒・不屈・連撃・飛行）と連携。ver0.4.0 の動きのまま。
## 不屈の「残っているか」は駒の u.tough（卓が読む）。

const KW_NAME := {"charge": "突撃", "guard": "守護", "poison": "猛毒", "tough": "不屈", "twin": "連撃", "fly": "飛行"}
const KW_DESC := {
	"charge": "出したその手番から攻撃できる。",
	"guard": "相手は、この駒を先に攻撃しなければならない。",
	"poison": "この駒がダメージを与えた駒は倒れる。",
	"tough": "倒されるとき、1回だけ体力1で残る（倒す効果・猛毒でも）。",
	"twin": "1手番に2回攻撃できる。",
	"fly": "攻撃するとき、反撃を受けない。",
}
const KW_MARK := {"charge": "突", "guard": "守", "poison": "毒", "tough": "不", "twin": "連", "fly": "飛"}
const LINK_DESC := "この手番に、相方がすでに札を出していれば起きる。"
## 値打ち [定数, 攻撃力あたり, 体力あたり]。unit＝盤の駒（ボット）、rate＝札（ドラフト・シールド）。
const KW_UNIT := {"guard": [1.0, 0.0, 0.15], "poison": [1.5, 0.0, 0.0], "twin": [0.0, 0.6, 0.0], "tough": [1.5, 0.0, 0.0, "tough"], "fly": [0.7, 0.0, 0.0]}
const KW_RATE := {"charge": [0.4, 0.35, 0.0], "guard": [0.6, 0.0, 0.12], "poison": [1.6, 0.0, 0.0], "tough": [1.4, 0.0, 0.0],
	"twin": [0.0, 0.55, 0.0], "fly": [0.5, 0.2, 0.0]}


func kw_defs() -> Dictionary:
	var out := {}
	for k in KW_NAME:
		out[k] = {"name": KW_NAME[k], "desc": KW_DESC[k], "mark": KW_MARK[k], "unit": KW_UNIT.get(k, []), "rate": KW_RATE.get(k, [])}
	out.twin["attacks"] = 1          # 連撃：1手番に2回
	out.fly["no_counter"] = true     # 飛行：反撃を受けない
	out.guard["taunt"] = true        # 守護：先にこれを攻撃させる（いれば王は狙えない）
	out.poison["deadly"] = true      # 猛毒：ダメージを与えた駒は倒れる
	return out


func trig_defs() -> Dictionary:
	return {"link": {"name": "連携", "desc": LINK_DESC}}


func cond(_g, name: String, _seat: int, _c: Dictionary, ctx: Dictionary) -> int:
	if name == "link":
		return 1 if bool(ctx.linked) else 0
	return -1


func summoned(_g, u: Dictionary, _c: Dictionary) -> void:
	var kw: Array = u.kw
	if kw.has("charge"):
		u.sick = false
	u.tough = kw.has("tough")


func lethal(_g, u: Dictionary) -> bool:
	if bool(u.tough):
		u.tough = false
		u.hp = 1
		return true
	return false


## 不屈は、もう使ったあとでも掛け直せる。
func gain(_g, u: Dictionary, k: String) -> bool:
	if k == "tough" and not bool(u.tough):
		u.tough = true
		return true
	return false
