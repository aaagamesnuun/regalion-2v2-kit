extends RefCounted
## 箱の版。書き方は「2文字＝箱・2桁＝第何弾・2桁＝版」。例：KM0103＝血盟・第1弾・3版。
## 弾に数えない前の箱は 00。12-26 までの記録にある KM3・MS1 は、KM0103・MS0201 と同じ物。
## 札か、その箱の決まりを変えて配るときに版（3つ目）を1つ上げ、node tools/editions.mjs <箱> --note="…" で中身を残す（design/pools/editions/・docs/pools.md）。
## 文字は一度決めたら変えない・使い回さない。
const LIST := {
	"night_k": ["KM", 1, 4],      # 血盟
	"night_u": ["MS", 2, 2],      # 満潮
	"night_s": ["KS", 3, 2],      # 凶星
	"night_a": ["HK", 0, 2],      # はじまりの国
	"night_b": ["TO", 0, 1],      # 月夜の王冠
	"night_c": ["EN", 0, 2],      # 真夜中の縁日
	"night_d": ["MF", 0, 2],      # 冥府の晩餐
	"night_e": ["RM", 0, 2],      # 竜と迷宮
	"night_m": ["MT", 0, 2],      # 看取られた太陽
	"v040": ["IM", 0, 1],         # いつもの箱
	"polish": ["MG", 0, 2],       # 磨いた箱
	"encore": ["NI", 0, 2],       # 二戦の箱
	"hue": ["GS", 0, 2],          # 五色の箱
	"order": ["JN", 0, 1],        # 順番の箱
	"purse": ["SF", 0, 2],        # 財布の箱
	"clash": ["TK", 0, 2],        # 戦いの箱
	"edge": ["GK", 0, 1],         # 崖っぷちの箱
	"time": ["JK", 0, 2],         # 時間の箱
	"secret": ["NS", 0, 2],       # 内緒の箱
	"bond": ["KZ", 0, 1],         # 絆の箱
}


## "KM0103"。知らない箱は ""
static func tag(pool: String) -> String:
	var v: Array = LIST.get(pool, [])
	return "" if v.is_empty() else "%s%02d%02d" % v
