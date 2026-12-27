extends RefCounted
## 画面の調子（色と板の材質）。配置と情報はどれも同じで、ここの表だけが違う。LAB「画面の調子」と、撮影の引数 --lab=ui_tone:<id> で選ぶ。
## pv＝PV「血盟」の札の枠に合わせる：開いた札の太い枠（牙と金具の骨／鋲の鉄／赤い溝）を
##   そのまま板に使い、場の駒にも同じ枠と、絵の下の名前の板を付ける。数字の色（水色・黄・赤）と「動かせる＝緑」は、PV の札と今までの画面のまま。
##   ink 板の地／ink2 いちばん濃い縁／bone 字／line 中立の線（ボタン）／g0 g1 g2 卓の四隅・地・点／ally foe 味方・敵／seep 王の血の滲みの濃さ（0〜1）
##   plate "old"＝今までの線の板／"frame"＝札の枠の素材。map＝板ごとの素材（R 骨と金・C 鉄・U 鉄と赤い溝）

const IDS := ["pv", "kon"]
const NAMES := ["血盟の札の枠", "今まで（紺）"]
const DEF := "pv"

const SETS := {
	"kon": {"ink": "0a0d2b", "ink2": "05061c", "bone": "f1ecd8", "line": "f1ecd8", "g0": "05061c", "g1": "0a0d2b", "g2": "1b1e3a",
		"ally": "4cc9f0", "foe": "ff6b6b", "mana": "4cc9f0", "act": "7be36b", "atk": "f5b942", "hp": "e5484d", "hp_l": "ff9a8f", "seep": 1.0, "plate": "old"},
	"pv": {"ink": "0e0d0f", "ink2": "040304", "bone": "f1e6d0", "line": "7d7a7c", "g0": "050304", "g1": "110d0e", "g2": "1f1819",
		"ally": "ecd9ae", "foe": "f0453d", "mana": "4cc9f0", "act": "7be36b", "atk": "f5b942", "hp": "e5484d", "hp_l": "ff9a8f", "seep": 0.8, "plate": "frame",
		"map": {"king": "R", "foe": "R", "mate": "C", "mana": "C", "go": "U", "main": "R", "sub": "C"}},
}


static func has(id: String) -> bool:
	return SETS.has(id)
