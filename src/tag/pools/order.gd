extends RefCounted
## 箱「順番の箱」（40枚・用意された山だけ）。設計は design/pools/order.md（6.3 astra＋Fable）。札の数字と文はその §4 のまま。
## 言葉は ext/order.gd（先陣・締め・挟撃）と ext/core.gd（連携・突撃・守護）。
## 箱の書き方は design/pools/HOWTO.md。

const ID := "order"
const NAME := "順番の箱"
const BY := "6.3 astra＋Fable"
const NOTE := "どっちが先に出す？　どっちが先に殴る？"
const KW := ["pincer", "charge", "guard"]
const TRIG := ["opener", "link", "closer"]
## 後攻チームの最初の手番のマナの上乗せを 2 → 3（12-16 の測定：先攻の勝ち 58.3% → 48.7%・山切れ 7.3% → 4.7%。300戦・同じ種）
const RULES := {}   # 自分のマナ 1 と後攻のコインは Cards.BASE_RULES
const PRESET_NAME := {"a": "口火の組", "b": "後詰めの組"}
const PRESET_NOTE := {
	"a": "小さな突撃で道を開け、先を譲ったら相方の一撃に続こう。",
	"b": "守りの堅い駒で最初の一撃を受け持ち、残してもらったゴールドで追い打ち。",
}

const PRESET := {
	"a": ["o01", "o02", "o03", "o04", "o05", "o06", "o07", "o08", "o09", "o10", "o11", "o12", "o13", "o14", "o15", "o16", "o17", "o18", "o19", "o20"],
	"b": ["o21", "o22", "o23", "o24", "o25", "o26", "o27", "o28", "o29", "o30", "o31", "o32", "o33", "o34", "o35", "o36", "o37", "o38", "o39", "o40"],
}

const TABA := []


static func build(add: Callable) -> void:
	# ---- 口火の組（a）
	add.call("o01", "スケボーの柴犬", "k705", "m", 1, 1, 1, ["charge"], "先陣：1枚引く。", {"opener": [["draw", "me", 1]]})
	add.call("o02", "王冠のニワトリ", "k728", "m", 1, 1, 1, [], "先陣：ひよこ 1/1 を1体出す。", {"opener": [["summon", "o02t", 1]]})
	add.call("o02t", "ひよこ", "k728", "m", 1, 1, 1, [], "", {"token": true})
	add.call("o03", "気球のペンギン郵便", "k710", "m", 1, 1, 2, [], "連携：相方は1枚引く。", {"link": [["draw", "mate", 1]]})
	add.call("o04", "ボクシングカンガルー", "k723", "m", 2, 2, 2, ["pincer"], "先陣：出したその手番から攻撃できる。", {"opener": [["ready", "self"]]})
	add.call("o05", "大市場の盗賊猫", "k600", "m", 2, 1, 4, ["charge"], "倒れたとき：相方は1枚引く。", {"die": [["draw", "mate", 1]]})
	add.call("o06", "瓶詰めの妖精", "k905", "m", 2, 1, 3, [], "先陣：相方の駒1体に挟撃を与える。\n連携：相方の駒1体に守護を与える。",
		{"opener": [["kw", "pick_mate", "pincer"]], "link": [["kw", "pick_mate", "guard"]]})
	add.call("o07", "見張り番の角笛", "k561", "s", 2, 0, 0, [], "先陣：村人 1/1 を3体出す。\n連携：村人 1/1 を2体出し、1枚引く。",
		{"opener": [["summon", "o07t", 3]], "link": [["summon", "o07t", 2], ["draw", "me", 1]]})
	add.call("o07t", "村人", "k561", "m", 1, 1, 1, [], "", {"token": true})
	add.call("o08", "鉄仮面の処刑", "k833", "s", 2, 0, 0, [], "傷ついている敵の駒1体を倒す。\n締め：相方は1枚引く。",
		{"on": [["destroy", "pick_enemy_hurt"]], "closer": [["draw", "mate", 1]]})
	add.call("o09", "ロケット猪", "k701", "m", 3, 3, 2, ["charge"], "先陣：敵の王に1ダメージ。\n連携：この駒は挟撃を得る。",
		{"opener": [["dmg", "enemy_king", 1]], "link": [["kw", "self", "pincer"]]})
	add.call("o10", "仮面を集める顔無し", "k872", "m", 3, 2, 2, ["pincer"], "先陣：相方の駒1体の攻撃力と体力を写す（体力は2まで）。\n連携：体力+2。出したその手番から攻撃できる。",
		{"opener": [["copy", "pick_mate"], ["sethp", "self", 2]], "link": [["buff", "self", 0, 2], ["ready", "self"]]})
	add.call("o11", "つぎはぎのくま", "k717", "m", 3, 2, 4, ["guard"], "倒れたとき：味方の王を2回復。", {"die": [["heal", "my_king", 2]]})
	add.call("o12", "炉の番の焼き入れ", "k506", "s", 3, 0, 0, [], "相方の駒1体に +2/+2。\n先陣：その駒に挟撃を与える。",
		{"on": [["buff", "pick_mate", 2, 2]], "opener": [["kw", "picked", "pincer"]]})
	add.call("o13", "花火のカエル王", "k729", "m", 5, 3, 3, [], "連携：敵の駒か王に3ダメージ。\n締め：敵の駒すべてに1ダメージ。",
		{"link": [["dmg", "pick_enemy", 3]], "closer": [["dmg", "enemy_units", 1]]})
	add.call("o14", "わたあめの闘牛", "k704", "m", 4, 4, 3, ["charge"], "", {})
	add.call("o15", "草原を駆ける騎馬弓兵", "k609", "m", 4, 3, 3, ["charge"], "締め：敵の駒1体に2ダメージ。", {"closer": [["dmg", "pick_enemy_unit", 2]]})
	add.call("o16", "疫病医の煙", "k808", "s", 4, 0, 0, [], "敵の駒1体を倒す。", {"on": [["destroy", "pick_enemy_unit"]]})
	add.call("o17", "九尾の狐火", "k888", "m", 5, 4, 4, [], "先陣：敵の駒すべてに1ダメージ。\n締め：敵の駒すべてに1ダメージ。",
		{"opener": [["dmg", "enemy_units", 1]], "closer": [["dmg", "enemy_units", 1]]})
	add.call("o18", "天空城の戴冠騎士", "k517", "m", 5, 4, 5, ["guard"], "連携：相方の駒1体に挟撃を与える。", {"link": [["kw", "pick_mate", "pincer"]]})
	add.call("o19", "双子月の砂漠の盗賊王", "k605", "m", 6, 5, 6, ["pincer"], "締め：出したその手番から攻撃できる。", {"closer": [["ready", "self"]]})
	add.call("o20", "蝕冠帝竜", "k501", "m", 7, 7, 6, [], "締め：敵の王に4ダメージ。", {"closer": [["dmg", "enemy_king", 4]]})
	# ---- 後詰めの組（b）
	add.call("o21", "目玉の燭台", "k841", "m", 0, 0, 2, [], "締め：1枚引く。", {"closer": [["draw", "me", 1]]})
	add.call("o22", "燭台ガエル", "k801", "m", 1, 1, 2, [], "締め：敵の駒1体に2ダメージ。", {"closer": [["dmg", "pick_enemy_unit", 2]]})
	add.call("o23", "天狗の追い風", "k578", "s", 1, 0, 0, [], "相方の駒1体はこの手番もう一度攻撃できる。\n締め：その駒は攻撃力+2。",
		{"on": [["ready", "pick_mate"]], "closer": [["buff", "picked", 2, 0]]})
	add.call("o24", "香炉を振る修道ネズミ", "k861", "m", 1, 1, 2, [], "先陣：味方の王を2回復。\n連携：相方の駒1体に守護を与える。",
		{"opener": [["heal", "my_king", 2]], "link": [["kw", "pick_mate", "guard"]]})
	add.call("o25", "鐘を背負う石亀", "k818", "m", 2, 1, 4, ["guard"], "先陣：相方は1枚引く。", {"opener": [["draw", "mate", 1]]})
	add.call("o26", "槍試合の挑戦者", "k546", "m", 2, 2, 1, ["charge", "pincer"], "", {})
	add.call("o27", "茸王の胞子", "k516", "s", 2, 0, 0, [], "相方の駒1体は体力+3。\n連携：1枚引く。",
		{"on": [["buff", "pick_mate", 0, 3]], "link": [["draw", "me", 1]]})
	add.call("o28", "影食いの黒猫", "k849", "m", 2, 2, 2, ["pincer"], "先陣：敵の駒1体は攻撃力-2（0まで）。\n連携：相方は1枚引く。",
		{"opener": [["buff", "pick_enemy_unit", -2, 0]], "link": [["draw", "mate", 1]]})
	add.call("o29", "夕映えの狼の群れ", "k571", "m", 3, 2, 2, ["pincer"], "出たとき：狼 1/1（挟撃）を2体出す。", {"on": [["summon", "o29t", 2]]})
	add.call("o29t", "狼", "k571", "m", 1, 1, 1, ["pincer"], "", {"token": true})
	add.call("o30", "泥こねゴーレム", "k823", "m", 3, 2, 4, [], "出たとき：相方の駒1体に +1/+1。\n連携：この駒は守護を得る。",
		{"on": [["buff", "pick_mate", 1, 1]], "link": [["kw", "self", "guard"]]})
	add.call("o31", "双節棍のパンダ", "k725", "m", 3, 2, 3, ["pincer"], "締め：出したその手番から攻撃できる。", {"closer": [["ready", "self"]]})
	add.call("o32", "祭りの花火", "k575", "s", 3, 0, 0, [], "敵の駒か王に3ダメージ。\n連携：敵の駒すべてに1ダメージ。",
		{"on": [["dmg", "pick_enemy", 3]], "link": [["dmg", "enemy_units", 1]]})
	add.call("o33", "二刀流のカマキリパティシエ", "k724", "m", 3, 3, 3, ["pincer"], "連携：出したその手番から攻撃できる。", {"link": [["ready", "self"]]})
	add.call("o34", "ドーナツのゴーレム", "k718", "m", 4, 3, 6, ["guard"], "", {})
	add.call("o35", "聖窓の光", "k581", "s", 4, 0, 0, [], "敵の駒すべてに2ダメージ。\n締め：味方の王を2回復。",
		{"on": [["dmg", "enemy_units", 2]], "closer": [["heal", "my_king", 2]]})
	add.call("o36", "甲羅に街を背負う蟹", "k854", "m", 5, 3, 7, ["guard"], "締め：味方の王を3回復。", {"closer": [["heal", "my_king", 3]]})
	add.call("o37", "月を待つ人狼", "k820", "m", 5, 4, 5, ["pincer"], "締め：狼 1/1（挟撃）を2体出す。", {"closer": [["summon", "o29t", 2]]})
	add.call("o38", "UFOのタコ", "k720", "m", 5, 4, 4, [], "連携：敵の駒1体を持ち主の手札に戻す。", {"link": [["bounce", "pick_enemy_unit"]]})
	add.call("o39", "甲羅の町を運ぶ大亀", "k509", "m", 6, 4, 9, ["guard"], "", {})
	add.call("o40", "深淵の発光クラーケン", "k887", "m", 6, 5, 6, ["pincer"], "先陣：敵の駒すべては攻撃力-1（0まで）。\n締め：この駒は守護を得る。",
		{"opener": [["buff", "enemy_units", -1, 0]], "closer": [["kw", "self", "guard"]]})
