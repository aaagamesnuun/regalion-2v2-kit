extends RefCounted
## 箱「絆の箱」（40枚＋トークン3種）。設計は design/pools/bond.md（6.3 astra が設計、進行役 Fable が §8 で確認）。札の数字と文は設計書のまま（b12 の文は §8 の決定）。
## 新しい言葉 共闘（assist）・身代わり（cover）・引き継ぎ（inherit）と、効果 op pair・選ぶ対象 pick_unpaired は src/tag/ext/bond.gd。
## 組む札は全部 on の先頭が ["pair","pick_unpaired"]：出した駒と、まだ誰とも組んでいない相方の駒1体を組ませる（以降の picked もその1体）。

const ID := "bond"
const NAME := "絆の箱"
const BY := "6.3 astra＋Fable"
const NOTE := "その駒、守ろうか？　それとも次はこっちで使う？"
const KW := ["assist", "cover", "inherit", "charge", "guard"]
const TRIG := []
const RULES := {"coins": 2}   # 自分のマナ 1 と後攻のコインは Cards.BASE_RULES
const PRESET_NAME := {"a": "狩人の組", "b": "渡し舟の組"}
const PRESET_NOTE := {"a": "相方の狙う敵を先に撃ち、道が空いたら犬と猪を走らせよう。", "b": "傷を肩代わりして残す駒と、舟で自分の手札に迎える駒を選ぼう。"}

const PRESET := {
	"a": ["b01", "b02", "b03", "b04", "b05", "b06", "b07", "b08", "b09", "b10", "b11", "b12", "b13", "b14", "b15", "b16", "b17", "b18", "b19", "b20"],
	"b": ["b21", "b22", "b23", "b24", "b25", "b26", "b27", "b28", "b29", "b30", "b31", "b32", "b33", "b34", "b35", "b36", "b37", "b38", "b39", "b40"],
}

const TABA := []

const PAIR := ["pair", "pick_unpaired"]


static func build(add: Callable) -> void:
	# ---- a 狩人の組
	add.call("b01", "スケボーの柴犬", "k705", "m", 1, 1, 1, ["charge"], "", {})
	add.call("b02", "燭台ガエル", "k801", "m", 1, 1, 2, ["assist"], "", {"on": [PAIR]})
	add.call("b03", "暖炉の灰かぶり", "k846", "m", 1, 1, 1, ["cover"], "倒れたとき：敵の王に1ダメージ。", {"on": [PAIR], "die": [["dmg", "enemy_king", 1]]})
	add.call("b04", "大市場の盗賊猫", "k600", "m", 2, 2, 1, ["charge"], "倒れたとき：相方は1枚引く。", {"die": [["draw", "mate", 1]]})
	add.call("b05", "大樹の村の若き弓守", "k634", "m", 2, 1, 3, ["assist"], "", {"on": [PAIR]})
	add.call("b06", "歯抜けの墓荒らしゴブリン", "k902", "m", 2, 2, 2, ["inherit"], "", {"on": [PAIR]})
	add.call("b07", "つぎはぎのくま", "k717", "m", 2, 1, 2, ["cover"], "倒れたとき：子ぐま 1/1（守護）を1体出す。", {"on": [PAIR], "die": [["summon", "b07t", 1]]})
	add.call("b07t", "子ぐま", "k717", "m", 1, 1, 1, ["guard"], "", {"token": true})
	add.call("b08", "祭りの花火", "k575", "s", 2, 0, 0, [], "敵の駒1体に2ダメージ。\n相方は1枚引く。", {"on": [["dmg", "pick_enemy_unit", 2], ["draw", "mate", 1]]})
	add.call("b09", "ロケット猪", "k701", "m", 3, 3, 2, ["charge"], "", {})
	add.call("b10", "草原を駆ける騎馬弓兵", "k609", "m", 3, 2, 3, ["assist", "charge"], "", {"on": [PAIR]})
	add.call("b11", "仮面を集める顔無し", "k872", "m", 3, 2, 2, ["inherit"], "出たとき：組む相手の、いまの攻撃力と体力だけを写す。", {"on": [PAIR, ["copy", "picked"]]})
	add.call("b12", "天狗の追い風", "k578", "s", 3, 0, 0, [], "相方の駒1体は体力+2。\nこの手番、その駒はもう1回攻撃できる。", {"on": [["buff", "pick_mate", 0, 2], ["ready", "picked"]]})
	add.call("b13", "花火のカエル王", "k729", "m", 4, 3, 4, ["assist"], "倒れたとき：敵の駒すべてに1ダメージ。", {"on": [PAIR], "die": [["dmg", "enemy_units", 1]]})
	add.call("b14", "刺繍の森の白樺鹿", "k588", "m", 4, 3, 4, ["cover"], "倒れたとき：相方は1枚引く。", {"on": [PAIR], "die": [["draw", "mate", 1]]})
	add.call("b15", "聖窓の光", "k581", "s", 4, 0, 0, [], "敵の駒すべてに2ダメージ。\n相方は1枚引く。", {"on": [["dmg", "enemy_units", 2], ["draw", "mate", 1]]})
	add.call("b16", "灯台岬の幽霊船長", "k514", "m", 4, 4, 3, ["inherit"], "出たとき：相方は1枚引く。", {"on": [PAIR, ["draw", "mate", 1]]})
	add.call("b17", "九尾の狐火", "k888", "m", 5, 4, 4, ["assist"], "出たとき：敵の駒すべてに1ダメージ。", {"on": [PAIR, ["dmg", "enemy_units", 1]]})
	add.call("b18", "雪原の骸騎士", "k503", "m", 5, 4, 5, ["inherit", "guard"], "", {"on": [PAIR]})
	add.call("b19", "天空城の戴冠騎士", "k517", "m", 6, 5, 5, ["guard"], "出たとき：相方の駒1体に+2/+1。", {"on": [["buff", "pick_mate", 2, 1]]})
	add.call("b20", "蝕冠帝竜", "k501", "m", 7, 7, 6, [], "出たとき：敵の王に3ダメージ。", {"on": [["dmg", "enemy_king", 3]]})
	# ---- b 渡し舟の組
	add.call("b21", "香炉を振る修道ネズミ", "k861", "m", 1, 1, 2, ["cover"], "倒れたとき：味方の王を2回復。", {"on": [PAIR], "die": [["heal", "my_king", 2]]})
	add.call("b22", "迷宮の小鬼の宝さがし", "k562", "m", 1, 1, 1, ["inherit"], "", {"on": [PAIR]})
	add.call("b23", "気球のペンギン郵便", "k710", "m", 1, 1, 1, [], "出たとき：相方は1枚引く。", {"on": [["draw", "mate", 1]]})
	add.call("b24", "縞々ハチの番人", "k714", "m", 2, 2, 2, ["guard"], "", {})
	add.call("b25", "冥河の渡し守", "k828", "m", 2, 1, 3, ["inherit"], "", {"on": [PAIR]})
	add.call("b26", "投げ舌のカメレオン", "k719", "m", 2, 2, 1, ["assist"], "", {"on": [PAIR]})
	add.call("b27", "炉の番の焼き入れ", "k506", "s", 2, 0, 0, [], "相方の駒1体に+2/+1。", {"on": [["buff", "pick_mate", 2, 1]]})
	add.call("b28", "鉄仮面の処刑", "k833", "s", 2, 0, 0, [], "傷ついている敵の駒1体を倒す。", {"on": [["destroy", "pick_enemy_hurt"]]})
	add.call("b29", "鐘を背負う石亀", "k818", "m", 3, 1, 5, ["cover"], "", {"on": [PAIR]})
	add.call("b30", "骨笛吹きのコボルド", "k850", "m", 3, 3, 2, ["inherit"], "倒れたとき：骸骨 1/1 を1体出す。", {"on": [PAIR], "die": [["summon", "b30t", 1]]})
	add.call("b30t", "骸骨", "k850", "m", 1, 1, 1, [], "", {"token": true})
	add.call("b31", "八つ脚のランタン", "k812", "m", 3, 2, 2, ["cover", "guard"], "倒れたとき：敵の駒すべてに1ダメージ。", {"on": [PAIR], "die": [["dmg", "enemy_units", 1]]})
	add.call("b32", "折り鶴の山の狐神", "k599", "m", 3, 2, 2, ["assist"], "出たとき：相方は1枚引く。", {"on": [PAIR, ["draw", "mate", 1]]})
	add.call("b33", "星読みの大梟", "k507", "m", 4, 2, 4, ["inherit"], "出たとき：あなたと相方は1枚ずつ引く。", {"on": [PAIR, ["draw", "both", 1]]})
	add.call("b34", "槍試合の挑戦者", "k546", "m", 4, 3, 3, ["charge"], "出たとき：相方の駒1体は攻撃力+1。", {"on": [["buff", "pick_mate", 1, 0]]})
	add.call("b35", "疫病医の煙", "k808", "s", 4, 0, 0, [], "敵の駒1体を倒す。", {"on": [["destroy", "pick_enemy_unit"]]})
	add.call("b36", "甲羅に街を背負う蟹", "k854", "m", 5, 3, 6, ["cover", "guard"], "倒れたとき：味方の王を3回復。", {"on": [PAIR], "die": [["heal", "my_king", 3]]})
	add.call("b37", "双子月の砂漠の盗賊王", "k605", "m", 5, 4, 5, ["assist"], "出たとき：組む相手は攻撃力+1。", {"on": [PAIR, ["buff", "picked", 1, 0]]})
	add.call("b38", "見張り番の角笛", "k561", "s", 5, 0, 0, [], "相方の駒1体に+2/+2。\n村人 1/1（守護）を2体出す。", {"on": [["buff", "pick_mate", 2, 2], ["summon", "b38t", 2]]})
	add.call("b38t", "村人", "k561", "m", 1, 1, 1, ["guard"], "", {"token": true})
	add.call("b39", "甲羅の町を運ぶ大亀", "k509", "m", 6, 4, 8, ["cover"], "出たとき：相方は1枚引く。", {"on": [PAIR, ["draw", "mate", 1]]})
	add.call("b40", "嵐を呼ぶ巨人", "k510", "m", 7, 6, 7, [], "出たとき：ほかの駒すべてに2ダメージ（味方にも）。", {"on": [["dmg", "other_units", 2]]})
