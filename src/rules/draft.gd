extends RefCounted
## キューブドラフト。束はレアリティで組む（紙のブースターと同じ）。1・3束目は左（席+1）へ、2束目は右へ回す。
## 束は取った人から次の席の行列の後ろへ流れる（全員が同じ速さで取る必要はない。流れは先入れ先出しなので結果は速さによらない）。
##
##   var d = Draft.new(); d.start(人数, "d20", Rng.new(seed))
##   d.front(seat) で目の前の束、d.pick(seat, 位置) で1枚取る。d.done() まで。
##   抜く：Draft.cut(deck, 位置の配列, 抜く枚数)

const Cards = preload("cards.gd")

## d20：8枚の束×3＝24枚取り、4枚抜いて20枚のデッキ（既定）。d30：10枚の束×3＝30枚がそのままデッキ。
const MODES := {
	"d20": {"pack": 8, "packs": 3, "cut": 4, "slots": {"R": 1, "U": 2, "C": 5}, "name": "20枚デッキ"},
	"d30": {"pack": 10, "packs": 3, "cut": 0, "slots": {"R": 1, "U": 3, "C": 6}, "name": "30枚デッキ"},
	# ルールC（プール06・100種が1枚ずつ・レアリティなし）：3・4人は8枚×3を取り4枚抜く。5人は100枚ちょうどなので10枚×2をそのまま。
	"c20": {"pack": 8, "packs": 3, "cut": 4, "slots": {}, "name": "20枚デッキ"},
	"c20x5": {"pack": 10, "packs": 2, "cut": 0, "slots": {}, "name": "20枚デッキ"},
	# 100種のプールで 10枚×3 をそのままデッキに。4人以上は100枚を超えるので、2周目の束から同じ札が出る。
	"c30": {"pack": 10, "packs": 3, "cut": 0, "slots": {}, "name": "30枚デッキ"},
}
const DEFAULT_MODE := "d20"

var n := 0
var mode: Dictionary = {}
var round_i := 0
var packs: Array = []      # [束の番号][席] -> 札の配列
var queues: Array = []     # 席 -> 届いている束の行列
var picks: Array = []      # 席 -> 取った札（取った順）
var log: Array = []        # [席, 札, 束の番号]（確認用）


static func mode_of(name: String) -> Dictionary:
	return MODES.get(name, MODES[DEFAULT_MODE])


static func picks_of(m: Dictionary) -> int:
	return int(m.get("total", int(m.pack) * int(m.packs)))


static func deck_of(m: Dictionary) -> int:
	return picks_of(m) - int(m.cut)


## 束を total 個組む。足りないレアリティは下のレアリティで埋める。キューブが足りなければ全種に1枚ずつ足す。
static func make_packs(total: int, slots: Dictionary, rng, pool: String = "a") -> Array:
	var size := 0
	for r in slots:
		size += int(slots[r])
	var extra := 0
	while Cards.cube(extra, pool).size() < total * size:
		extra += 1
	var piles := {"R": [], "U": [], "C": []}
	for id in Cards.cube(extra, pool):
		piles[Cards.get_card(id).rar].append(id)
	for r in ["R", "U", "C"]:
		rng.shuffle(piles[r])
	var out: Array = []
	for pi in total:
		var pack: Array = []
		for r in ["R", "U", "C"]:
			for k in int(slots.get(r, 0)):
				var src: Array = piles[r]
				if src.is_empty():
					for r2 in {"R": ["U", "C"], "U": ["C", "R"], "C": ["U", "R"]}[r]:
						if not (piles[r2] as Array).is_empty():
							src = piles[r2]
							break
				if src.is_empty():
					break
				pack.append(src.pop_back())
		rng.shuffle(pack)
		out.append(pack)
	return out


## ルールCのドラフトの形（人数で決まる）。
static func mode_c(players: int, name: String = "c20") -> String:
	if name == "c30":
		return "c30"
	return "c20x5" if players >= 5 else "c20"


## レアリティの無いプールの束：全部を混ぜて、上から size 枚ずつ total 個。
static func make_packs_flat(total: int, size: int, rng, pool: String) -> Array:
	var pile: Array = Cards.cube(0, pool)
	rng.shuffle(pile)
	# 足りなければ、もう1組を混ぜて下に足す（1組目を配り切ってから2組目。上から配るのは pop_back）
	while pile.size() < total * size:
		var more: Array = Cards.cube(0, pool)
		rng.shuffle(more)
		pile = more + pile
	var out: Array = []
	for pi in total:
		var pack: Array = []
		for k in size:
			if pile.is_empty():
				break
			pack.append(pile.pop_back())
		out.append(pack)
	return out


## pool："a"＝プール04（ルールA）、"b"＝プール05（ルールB）、"c"＝プール06（ルールC。形は人数で決まり、mode_name は見ない）。
func start(players: int, mode_name: String, rng, pool: String = "a") -> void:
	n = players
	var flat: bool = pool in Cards.FLAT_POOLS
	mode = mode_of(mode_c(players, mode_name) if flat else mode_name)
	var all: Array = make_packs_flat(n * int(mode.packs), int(mode.pack), rng, pool) if flat \
			else make_packs(n * int(mode.packs), mode.slots, rng, pool)
	packs = []
	for r in int(mode.packs):
		packs.append(all.slice(r * n, (r + 1) * n))
	picks = []
	for i in n:
		picks.append([])
	log = []
	round_i = -1
	_next_round()


## 用意した束で始める（三幕の夜）。all は 席数×packs 個の束、prior は席ごとのいまのデッキ（取った札の頭に入る）。
## m は {pack, packs, cut, slots, name, total}（total＝画面とボットに見せる「最終のデッキ枚数」）。
func start_packs(players: int, m: Dictionary, all: Array, prior: Array = []) -> void:
	n = players
	mode = m
	packs = []
	for r in int(mode.packs):
		packs.append(all.slice(r * n, (r + 1) * n))
	picks = []
	for i in n:
		picks.append((prior[i] as Array).duplicate() if i < prior.size() else [])
	log = []
	round_i = -1
	_next_round()


func _next_round() -> void:
	round_i += 1
	queues = []
	for i in n:
		queues.append([])
	if round_i < int(mode.packs):
		for i in n:
			(queues[i] as Array).append((packs[round_i][i] as Array).duplicate())


## 束を回す向き（+1＝左＝次の席へ）。
func dir() -> int:
	return 1 if round_i % 2 == 0 else -1


func done() -> bool:
	return round_i >= int(mode.packs)


## seat の目の前の束（無ければ空）。
func front(seat: int) -> Array:
	var q: Array = queues[seat]
	return q[0] if not q.is_empty() else []


func waiting(seat: int) -> int:
	return (queues[seat] as Array).size()


## 1枚取る。残りは次の席の行列の後ろへ。全部の束が空になったら次の束へ。取った札を返す（取れなければ ""）。
func pick(seat: int, idx: int) -> String:
	if done() or (queues[seat] as Array).is_empty():
		return ""
	var pack: Array = (queues[seat] as Array).pop_front()
	idx = clampi(idx, 0, pack.size() - 1)
	var cid: String = pack[idx]
	pack.remove_at(idx)
	(picks[seat] as Array).append(cid)
	log.append([seat, cid, round_i])
	if not pack.is_empty():
		(queues[(seat + dir() + n) % n] as Array).append(pack)
	var left := 0
	for q in queues:
		left += (q as Array).size()
	if left == 0:
		_next_round()
	return cid


## 抜く札の位置を当てはめる（重複・範囲外は捨て、足りなければ最後に取った札から抜く）。抜いた id を返す。
static func cut(deck: Array, idxs: Array, count: int) -> Array:
	var uniq: Array = []
	for v in idxs:
		var k := int(v)
		if k >= 0 and k < deck.size() and not uniq.has(k) and uniq.size() < count:
			uniq.append(k)
	var k2 := deck.size() - 1
	while uniq.size() < mini(count, deck.size()) and k2 >= 0:
		if not uniq.has(k2):
			uniq.append(k2)
		k2 -= 1
	uniq.sort()
	uniq.reverse()
	var removed: Array = []
	for k in uniq:
		removed.append(deck[k])
		deck.remove_at(k)
	return removed
