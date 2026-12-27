extends RefCounted
## 箱「時間の箱」（40枚＋トークン10種）。設計は design/pools/time.md（6.3 astra が設計、進行役 Fable が確認）。札の数字と文は設計書のまま。
## 新しい言葉 夜明け（dawn）・残り火（ember）・夜番（watch）は src/tag/ext/time.gd。
## dawn・ember は札に残す独自の効果欄（trig_defs には入れない＝出す瞬間には動かない）。駒の印（u.kw）が残っている間だけ1回起きる。

const ID := "time"
const NAME := "時間の箱"
const BY := "6.3 astra＋Fable"
const NOTE := "次の手番まで守るか、今のうちに倒してもらうか。"
const KW := ["dawn", "ember", "watch", "charge", "guard", "tough"]
const TRIG := []
const RULES := {"hand_second": 3, "coins": 2}   # 後攻の手札を先攻と同じ3枚に、コインは1人1枚（12-26：1手読み〜最強の3段のボットで、五分をまたぐ決まり）
const PRESET_NAME := {"a": "火祭りの組", "b": "鐘楼の組"}
const PRESET_NOTE := {"a": "火を散らして道を空け、朝まで残った駒で王を狙う。", "b": "一撃を防ぐ時を選び、壁の後ろで剣士を起こす。"}

const PRESET := {
	"a": ["t01", "t02", "t03", "t04", "t05", "t06", "t07", "t08", "t09", "t10", "t11", "t12", "t13", "t14", "t15", "t16", "t17", "t18", "t19", "t20"],
	"b": ["t21", "t22", "t23", "t24", "t25", "t26", "t27", "t28", "t29", "t30", "t31", "t32", "t33", "t34", "t35", "t36", "t37", "t38", "t39", "t40"],
}

const TABA := []


static func build(add: Callable) -> void:
	# ---- a 火祭りの組
	add.call("t01", "スケボーの柴犬", "k705", "m", 1, 1, 1, ["charge"], "", {})
	add.call("t02", "王冠のニワトリ", "k728", "m", 1, 1, 1, ["dawn"], "夜明け：ひよこ 1/1 を2体出す。", {"dawn": [["summon", "t02t", 2]]})
	add.call("t02t", "ひよこ", "k728", "m", 1, 1, 1, [], "", {"token": true})
	add.call("t03", "燭台ガエル", "k801", "m", 1, 1, 2, [], "出たとき：敵の駒1体に1ダメージ。", {"on": [["dmg", "pick_enemy_unit", 1]]})
	add.call("t04", "八つ脚のランタン", "k812", "m", 2, 2, 1, ["ember", "guard"], "残り火：敵の駒すべてに1ダメージ。", {"ember": [["dmg", "enemy_units", 1]]})
	add.call("t05", "気球のペンギン郵便", "k710", "m", 2, 2, 1, ["watch"], "出たとき：相方は1枚引く。", {"on": [["draw", "mate", 1]]})
	add.call("t06", "瓶詰めの妖精", "k905", "m", 2, 1, 2, [], "出たとき：相方の駒1体に+1/+2。", {"on": [["buff", "pick_mate", 1, 2]]})
	add.call("t07", "炉の番の焼き入れ", "k506", "s", 1, 0, 0, [], "相方の駒1体は攻撃力+3。", {"on": [["buff", "pick_mate", 3, 0]]})
	add.call("t08", "祭りの花火", "k575", "s", 3, 0, 0, [], "敵と味方の駒すべてに2ダメージ。", {"on": [["dmg", "other_units", 2]]})
	add.call("t09", "ロケット猪", "k701", "m", 3, 3, 2, ["ember", "charge"], "残り火：敵の駒すべてに1ダメージ。", {"ember": [["dmg", "enemy_units", 1]]})
	add.call("t10", "月を待つ人狼", "k820", "m", 3, 2, 2, ["dawn", "ember"], "夜明け：+2/+1と不屈を得る。\n残り火：相方は1枚引く。",
		{"dawn": [["buff", "self", 2, 1], ["kw", "self", "tough"]], "ember": [["draw", "mate", 1]]})
	add.call("t11", "大樹の村の若き弓守", "k634", "m", 3, 2, 3, ["watch"], "出たとき：敵の駒か王に1ダメージ。", {"on": [["dmg", "pick_enemy", 1]]})
	add.call("t12", "夕映えの狼の群れ", "k571", "m", 3, 3, 3, ["dawn"], "夜明け：狼 2/1（突撃）を1体出す。", {"dawn": [["summon", "t12t", 1]]})
	add.call("t12t", "狼", "k571", "m", 1, 2, 1, ["charge"], "", {"token": true})
	add.call("t13", "疫病医の煙", "k808", "s", 4, 0, 0, [], "敵の駒1体を倒す。", {"on": [["destroy", "pick_enemy_unit"]]})
	add.call("t14", "花火のカエル王", "k729", "m", 4, 4, 3, ["dawn"], "夜明け：敵の駒すべてに2ダメージ。", {"dawn": [["dmg", "enemy_units", 2]]})
	add.call("t15", "骨太鼓の骸骨楽士", "k876", "m", 4, 3, 3, ["ember"], "出たとき：相方の駒1体は攻撃力+2。\n残り火：骸骨 1/1 を2体出す。",
		{"on": [["buff", "pick_mate", 2, 0]], "ember": [["summon", "t15t", 2]]})
	add.call("t15t", "骸骨", "k876", "m", 1, 1, 1, [], "", {"token": true})
	add.call("t16", "見張り番の角笛", "k561", "s", 2, 0, 0, [], "相方の駒1体の夜明けを今起こす。\n村人 1/1 を2体出す。",
		{"on": [["ring", "pick_mate"], ["summon", "t16t", 2]]})
	add.call("t16t", "村人", "k561", "m", 1, 1, 1, [], "", {"token": true})
	add.call("t17", "九尾の狐火", "k888", "m", 5, 3, 3, ["ember", "charge"], "出たとき：敵の駒1体に1ダメージ。\n残り火：敵の駒すべてに2ダメージ。",
		{"on": [["dmg", "pick_enemy_unit", 1]], "ember": [["dmg", "enemy_units", 2]]})
	add.call("t18", "群れを統べる蜂の女王", "k545", "m", 5, 4, 5, ["watch"], "出たとき：働きバチ 1/1 を1体出す。", {"on": [["summon", "t18t", 1]]})
	add.call("t18t", "働きバチ", "k545", "m", 1, 1, 1, [], "", {"token": true})
	add.call("t19", "灯台岬の幽霊船長", "k514", "m", 6, 5, 5, ["dawn", "ember"], "夜明け：幽霊船員 3/3 を1体出す。\n残り火：敵の王に3ダメージ。",
		{"dawn": [["summon", "t19t", 1]], "ember": [["dmg", "enemy_king", 3]]})
	add.call("t19t", "幽霊船員", "k514", "m", 3, 3, 3, [], "", {"token": true})
	add.call("t20", "蝕冠帝竜", "k501", "m", 7, 7, 6, ["dawn"], "出たとき：敵の駒1体に3ダメージ。\n夜明け：敵の王に4ダメージ。",
		{"on": [["dmg", "pick_enemy_unit", 3]], "dawn": [["dmg", "enemy_king", 4]]})
	# ---- b 鐘楼の組
	add.call("t21", "棚田を守る案山子の精", "k639", "m", 1, 0, 3, ["watch", "guard"], "", {})
	add.call("t22", "暖炉の灰かぶり", "k846", "m", 1, 2, 1, ["ember"], "残り火：敵の王に1ダメージ。", {"ember": [["dmg", "enemy_king", 1]]})
	add.call("t23", "泡の精のシャボン玉", "k622", "s", 1, 0, 0, [], "相方の駒1体は不屈を得る。", {"on": [["kw", "pick_mate", "tough"]]})
	add.call("t24", "鐘を背負う石亀", "k818", "m", 2, 1, 4, ["watch"], "", {})
	add.call("t25", "槍試合の挑戦者", "k546", "m", 2, 2, 1, ["ember", "charge"], "残り火：従者 1/1（守護）を1体出す。", {"ember": [["summon", "t25t", 1]]})
	add.call("t25t", "従者", "k546", "m", 1, 1, 1, ["guard"], "", {"token": true})
	add.call("t26", "仮面を集める顔無し", "k872", "m", 2, 1, 1, [], "出たとき：相方の駒1体の、いまの攻撃力と体力だけを写す。", {"on": [["copy", "pick_mate"]]})
	add.call("t27", "骨笛吹きのコボルド", "k850", "m", 2, 2, 2, ["dawn"], "夜明け：骨の番兵 2/1（守護）を1体出す。", {"dawn": [["summon", "t27t", 1]]})
	add.call("t27t", "骨の番兵", "k850", "m", 2, 2, 1, ["guard"], "", {"token": true})
	add.call("t28", "茸王の胞子", "k516", "s", 3, 0, 0, [], "相方の駒1体は守護を得る。\n味方の王を5回復。", {"on": [["kw", "pick_mate", "guard"], ["heal", "my_king", 5]]})
	add.call("t29", "砂時計の死神見習い", "k871", "m", 3, 2, 2, [], "出たとき：敵の駒1体の体力を1にする。", {"on": [["sethp", "pick_enemy_unit", 1]]})
	add.call("t30", "泥こねゴーレム", "k823", "m", 3, 2, 3, ["watch"], "出たとき：相方の駒1体に+1/+1。", {"on": [["buff", "pick_mate", 1, 1]]})
	add.call("t31", "つぎはぎのくま", "k717", "m", 3, 2, 3, ["ember", "guard"], "残り火：子ぐま 1/2（守護）を1体出す。", {"ember": [["summon", "t31t", 1]]})
	add.call("t31t", "子ぐま", "k717", "m", 1, 1, 2, ["guard"], "", {"token": true})
	add.call("t32", "天狗の追い風", "k578", "s", 2, 0, 0, [], "この手番、相方の駒1体はもう1回攻撃できる。\n従者 1/1（守護）を1体出す。", {"on": [["ready", "pick_mate"], ["summon", "t25t", 1]]})
	add.call("t33", "星読みの大梟", "k507", "m", 4, 3, 3, ["dawn"], "出たとき：相方は1枚引く。\n夜明け：この手番、ゴールド+2。",
		{"on": [["draw", "mate", 1]], "dawn": [["mana", "", 2]]})
	add.call("t34", "ドーナツのゴーレム", "k718", "m", 4, 3, 5, ["dawn", "ember", "guard"], "夜明け：この駒は不屈を得る。\n残り火：味方の王を3回復。",
		{"dawn": [["kw", "self", "tough"]], "ember": [["heal", "my_king", 3]]})
	add.call("t35", "聖窓の光", "k581", "s", 4, 0, 0, [], "敵の駒すべてに2ダメージ。\n相方は1枚引く。", {"on": [["dmg", "enemy_units", 2], ["draw", "mate", 1]]})
	add.call("t36", "氷河に眠る太古の剣士", "k631", "m", 5, 4, 5, ["dawn"], "夜明け：この手番、この駒はもう1回攻撃できる。", {"dawn": [["ready", "self"]]})
	add.call("t37", "甲羅に街を背負う蟹", "k854", "m", 5, 3, 6, ["watch"], "出たとき：相方の駒1体は守護を得る。", {"on": [["kw", "pick_mate", "guard"]]})
	add.call("t38", "折り鶴の山の狐神", "k599", "m", 5, 4, 4, ["ember"], "出たとき：相方の駒1体は不屈を得る。\n残り火：折り鶴 1/1（守護）を2体出す。",
		{"on": [["kw", "pick_mate", "tough"]], "ember": [["summon", "t38t", 2]]})
	add.call("t38t", "折り鶴", "k599", "m", 1, 1, 1, ["guard"], "", {"token": true})
	add.call("t39", "UFOのタコ", "k720", "m", 6, 4, 5, [], "出たとき：敵の駒1体を持ち主の手札に戻す。", {"on": [["bounce", "pick_enemy_unit"]]})
	add.call("t40", "坑道の奥に眠る宝石の巨人", "k646", "m", 7, 6, 7, ["dawn"], "夜明け：ほかの味方の駒すべては不屈を得る。", {"dawn": [["kw", "ally_units", "tough"]]})
