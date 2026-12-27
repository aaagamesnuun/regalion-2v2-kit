extends RefCounted
## 箱「<b>試し|の箱」。tools/box.py が boxes/tameshi.txt から書き出す。手で直さない。

const ID := "tameshi"
const NAME := "<b>試し|の箱"
const BY := "見本"
const NOTE := "書き方の見本。血盟から40枚。"
const KW := ["charge", "guard", "tough"]
const TRIG := ["link"]
const RULES := {"mana_first": 1, "personal_mana": 1, "life": 25, "second_mana": 0, "coins": 1, "hand_second": 4}
const BUILD_RULES := {}
const FLAGS := {"charge_wakes": true, "bot_eyes": true, "blood_rules": true, "sealed_slots": true, "touch_loop": true}
const WORDS := {"起こす": "その駒は、この手番にもう1回攻撃できる。"}
const WORD_RE := {}
const COLOR_MARK := {}
const COLOR_NOTE := {}
const PRESET_NAME := {"a": "走る", "b": "守る"}
const PRESET_NOTE := {"a": "突撃でどんどん攻める。", "b": "守護で受けて、大きな駒につなぐ。"}
const PRESET := {"a": ["tameshi008", "tameshi008", "tameshi009", "tameshi009", "tameshi010", "tameshi010", "tameshi011", "tameshi011", "tameshi016", "tameshi016", "tameshi018", "tameshi018", "tameshi019", "tameshi019", "tameshi025", "tameshi025", "tameshi038", "tameshi036", "tameshi032", "tameshi039"], "b": ["tameshi012", "tameshi012", "tameshi013", "tameshi013", "tameshi014", "tameshi014", "tameshi015", "tameshi015", "tameshi017", "tameshi017", "tameshi021", "tameshi021", "tameshi024", "tameshi024", "tameshi026", "tameshi026", "tameshi030", "tameshi033", "tameshi037", "tameshi040"]}
const TABA := []
const PACK := {"packs": 6, "size": 5, "slots": [{"C": 100}, {"C": 100}, {"C": 60, "U": 40}, {"U": 100}, {"R": 78, "M": 22}], "limit": {"R": [3, 6], "M": [0, 2]}, "fixed_slots": true}
const BOT_CURVE := [5, 11, 4]
const PAIR_NOTE := {}
const RARITY := {
	"tameshi001": "C",
	"tameshi002": "C",
	"tameshi003": "C",
	"tameshi004": "C",
	"tameshi005": "C",
	"tameshi006": "C",
	"tameshi007": "C",
	"tameshi008": "C",
	"tameshi009": "C",
	"tameshi010": "C",
	"tameshi011": "C",
	"tameshi012": "C",
	"tameshi013": "C",
	"tameshi014": "C",
	"tameshi015": "C",
	"tameshi016": "C",
	"tameshi017": "C",
	"tameshi018": "C",
	"tameshi019": "C",
	"tameshi020": "C",
	"tameshi021": "C",
	"tameshi022": "C",
	"tameshi023": "C",
	"tameshi024": "C",
	"tameshi025": "C",
	"tameshi026": "C",
	"tameshi027": "U",
	"tameshi028": "U",
	"tameshi029": "U",
	"tameshi030": "U",
	"tameshi031": "U",
	"tameshi032": "U",
	"tameshi033": "U",
	"tameshi034": "U",
	"tameshi035": "R",
	"tameshi036": "R",
	"tameshi037": "R",
	"tameshi038": "R",
	"tameshi039": "M",
	"tameshi040": "M",
}
const COLOR := {
}
const FLAVOR := {
	"tameshi001": "旗は読めない。においは読める。",
}


static func build(add: Callable) -> void:
	add.call("tameshi001", "試しの犬", "b001", "m", 1, 2, 2, [], "", {})
	add.call("tameshi002", "鍋兜の新兵", "b002", "m", 1, 1, 3, [], "", {})
	add.call("tameshi003", "塹壕の大鼠", "b004", "m", 2, 2, 6, [], "", {})
	add.call("tameshi004", "黒鉄の歩兵", "b006", "m", 2, 3, 4, [], "", {})
	add.call("tameshi005", "片目の軍馬", "b007", "m", 3, 5, 5, [], "", {})
	add.call("tameshi006", "鎧の大熊", "b010", "m", 4, 4, 11, [], "", {})
	add.call("tameshi007", "泥の巨人", "b012", "m", 5, 11, 11, [], "", {})
	add.call("tameshi008", "放たれた猟犬", "b013", "m", 1, 2, 1, ["charge"], "", {})
	add.call("tameshi009", "斥候の早馬", "b014", "m", 2, 3, 1, ["charge"], "", {})
	add.call("tameshi010", "飢えた灰狼", "b015", "m", 3, 4, 3, ["charge"], "", {})
	add.call("tameshi011", "槍つきの突撃馬", "b016", "m", 4, 6, 2, ["charge"], "", {})
	add.call("tameshi012", "置き盾", "b018", "m", 1, 0, 4, ["guard"], "", {})
	add.call("tameshi013", "盾持ちの歩兵", "b019", "m", 2, 2, 4, ["guard"], "", {})
	add.call("tameshi014", "歩く城門", "b021", "m", 3, 3, 7, ["guard"], "", {})
	add.call("tameshi015", "塔盾の巨兵", "b022", "m", 4, 5, 9, ["guard"], "", {})
	add.call("tameshi016", "背中合わせの兵", "b023", "m", 2, 2, 3, [], "連携：この駒は突撃を得る。", {"link": [["kw", "self", "charge"]]})
	add.call("tameshi017", "包帯をくわえた犬", "b024", "m", 2, 2, 3, [], "連携：味方の王を5回復。", {"link": [["heal", "me", 5]]})
	add.call("tameshi018", "弩の狙い手", "b025", "m", 3, 3, 3, [], "連携：敵の駒1体に3ダメージ。", {"link": [["dmg", "pick_enemy_unit", 3]]})
	add.call("tameshi019", "旗を継ぐ者", "b026", "m", 3, 3, 4, [], "連携：相方の駒1体に+3/+3。", {"link": [["buff", "pick_mate", 3, 3]]})
	add.call("tameshi020", "補給の荷車", "b028", "m", 2, 2, 3, [], "出たとき：1枚引く。", {"on": [["draw", "me", 1]]})
	add.call("tameshi021", "傷の手当て", "b031", "s", 1, 0, 0, [], "味方の王を4回復。1枚引く。", {"on": [["heal", "me", 4], ["draw", "me", 1]]})
	add.call("tameshi022", "徴兵", "b035", "s", 2, 0, 0, [], "徴募兵1/1を3体出す。", {"on": [["summon", "tameshit1", 3]]})
	add.call("tameshi023", "斥候の報せ", "b037", "s", 1, 0, 0, [], "自分と相方は1枚ずつ引く。", {"on": [["draw", "both", 1]]})
	add.call("tameshi024", "投石機", "b038", "s", 3, 0, 0, [], "敵の駒1体に6ダメージ。", {"on": [["dmg", "pick_enemy_unit", 6]]})
	add.call("tameshi025", "鬨の声", "b039", "s", 2, 0, 0, [], "味方の駒すべてに+1/+1。", {"on": [["buff", "all_allies", 1, 1]]})
	add.call("tameshi026", "処刑", "b040", "s", 4, 0, 0, [], "敵の駒1体を倒す。", {"on": [["destroy", "pick_enemy_unit"]]})
	add.call("tameshi027", "起き上がる歩兵", "b043", "m", 2, 3, 2, ["tough"], "", {})
	add.call("tameshi028", "手負いの猪", "b045", "m", 2, 2, 5, [], "ダメージを受けるたび：この駒の攻撃力+2。", {"each_hurt": [["buff", "self", 2, 0]]})
	add.call("tameshi029", "軍笛の骨鳥", "b046", "m", 2, 2, 4, [], "相方が駒を出すたび：その駒に+1/+1。", {"each_mate_unit": [["buff", "picked", 1, 1]]})
	add.call("tameshi030", "棺の荷車", "b047", "m", 2, 2, 4, [], "倒れたとき：徴募兵1/1を2体出す。", {"die": [["summon", "tameshit1", 2]]})
	add.call("tameshi031", "進軍の太鼓", "b051", "m", 3, 3, 3, [], "出たとき：相方の駒1体を起こす。", {"on": [["ready", "pick_mate"]]})
	add.call("tameshi032", "血旗の軍将", "b056", "m", 3, 3, 3, [], "出たとき：ほかの味方の駒すべてに+1/+1。", {"on": [["buff", "ally_units", 1, 1]]})
	add.call("tameshi033", "鐘を曳く牛", "b058", "m", 4, 4, 6, ["guard"], "出たとき：味方の王を6回復。", {"on": [["heal", "me", 6]]})
	add.call("tameshi034", "総動員", "b068", "s", 4, 0, 0, [], "徴募兵1/1を4体出す。\n連携：味方の駒すべてに+1/+1。", {"on": [["summon", "tameshit1", 4]], "link": [["buff", "all_allies", 1, 1]]})
	add.call("tameshi035", "背を預けた双子鎧", "b072", "m", 3, 3, 5, [], "相方が駒を出すたび：その駒に+1/+1と不屈を与える。", {"each_mate_unit": [["buff", "picked", 1, 1], ["kw", "picked", "tough"]]})
	add.call("tameshi036", "狂戦士の鎧", "b075", "m", 4, 5, 5, ["charge"], "ダメージを受けるたび：この駒を起こす。", {"each_hurt": [["ready", "self"]]})
	add.call("tameshi037", "断頭台の巨獣", "b080", "m", 5, 5, 5, [], "出たとき：敵の駒1体を倒す。", {"on": [["destroy", "pick_enemy_unit"]]})
	add.call("tameshi038", "もう一度だ", "b086", "s", 2, 0, 0, [], "相方の駒すべてを起こす。", {"on": [["ready", "mate_units"]]})
	add.call("tameshi039", "両軍の角笛獣", "b091", "m", 6, 6, 6, [], "出たとき：味方の駒すべてに+2/+2と突撃を与える。", {"on": [["buff", "all_allies", 2, 2], ["kw", "all_allies", "charge"]]})
	add.call("tameshi040", "赤い輪の竜", "b095", "m", 6, 6, 6, [], "出たとき：敵の駒すべてに5ダメージ。", {"on": [["dmg", "enemy_units", 5]]})
	add.call("tameshit1", "徴募兵", "b101", "m", 0, 1, 1, [], "", {"token": true})
