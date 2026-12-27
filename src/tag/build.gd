extends RefCounted
## デッキを作る場面のルール（画面なしで動く。卓・ボット・シミュが同じものを使う）。
## 席は「共通の席」0..3（0・1 がチーム0、2・3 がチーム1）。オンラインでは全員が同じ種・同じ順で行動を当てる。
##
## mode
##   "sealed"＝チームシールド。1人 6 パック（5枚）を開ける。開けた札はまず開けた人の山に入り、あとは相方と分け合う
##             （チームの60枚から、20枚の山を2つ。余りは「使わない」）。箱はチームごとに別（チームの中では全部ちがう札）。
##   "draft" ＝2:2 のドラフト。10枚のパックを相方と一緒に見て、1枚ずつ取る → 敵チームのパックと交換 → …を5回で1巡。
##             4巡で1人20枚（箱の100枚のうち80枚。残りは出てこない）。最後に相方と入れ替えられる（余りは無い）。
##   "solo"  ＝ひとりずつのドラフト（総当たり3戦用）。6枚のパックから1枚取って隣へ回す。5枚取ったら最後の1枚は捨てる。4巡で20枚。
##             回す順は 0→2→1→3→0（向かいが相方なので、隣は敵）。巡ごとに逆回り。分け合いは無い。
##   "gift"  ＝solo と同じ回し方で、取った札は相方の山に入る。
##   "split" ＝9束を切って相手が選ぶ。役を替えてもう一度行い、取った束を開けて相方と分け合う。
## 置き場（zone）：0＝チームの若い席の山、1＝もう一人の山、2＝使わない（シールドだけ）
## 行動：{k:"open",seat[,all]}・{k:"pick",seat,i}・{k:"move",seat,cid,to}・{k:"auto",seat}・{k:"ready",seat,on}
##       {k:"timeup",seat}＝デッキ作りの時間切れ（部屋の build_min）：残りを全員ぶん自動で決めて終える（決定的。だれの画面でも同じ山）
## 終わり：finished(human)。両チームの山が 20/20 で、人の席が全員「これでいく」を押している（solo は取り終えたら終わり）。

const Cards = preload("cards.gd")
const ColorDef = preload("colors.gd")

const CFG := {
	"deck": 20,           # 1人の山の枚数
	"sealed_packs": 6,    # シールド：1人が開けるパックの数
	"pack": 5,            # シールド：1パックの枚数
	"draft_rounds": 4,    # ドラフト：巡の数
	"draft_pack": 10,     # ドラフト：1パックの枚数（2枚ずつ取って敵と交換し、使い切る）
	"plus_pct": 0,        # 箔（＋）が付く確率（%）。0＝付かない。当たるたびに、もう一度引く。部屋のつまみ「箔（＋）」で 10 に戻せる
	"plus_max": 3,
	"themed": false,      # シールド：パックを「束」ごとにする（LAB）
	"solo_pack": 6,       # ひとりずつのドラフト：1パックの枚数
	"solo_take": 5,       # そのうち取る枚数（残りは捨てる）
	"colors": 0,          # 山に入れられる色の数（0＝決まりなし。design/formats/colors.md）
}
const RING := [0, 2, 1, 3]   # ひとりずつのドラフトで、パックを回す席の順
## ボットがドラフトで目指す山の形：軽い（2以下）・中（3〜4）・重い（5以上）の割合
const CURVE_WANT := [0.36, 0.38, 0.26]

var s: Dictionary = {}       # 状態（JSON にできる）
var cfg: Dictionary = {}
var events: Array = []       # 画面が再生する出来事
var log_on := true


## 作り方の登録：画面の作り方（table.gd の bld_kind）→ ルールの台本と mode。
## "swap"＝交換シールド（二番勝負）は swap.gd（この台本を継ぐ）。
const KIND_SCRIPT := {"swap": "res://src/tag/swap.gd"}
## 山の色の決まりが効く作り方（束のシールドと総当たりは開ける枚数が足りないので、かけない。colors.md §7）。
const COLOR_KINDS := ["swap", "preset", "sealed", "draft"]
const KIND_MODE := {"draft": "draft", "round": "solo", "swap": "swap"}


## 作り方 kind のルールを作る（setup はまだ）。
static func make(kind: String):
	Cards.set_tide_again(Cards.next_tide_again)
	return load(String(KIND_SCRIPT.get(kind, "res://src/tag/build.gd"))).new()


## 作り方 kind の mode（setup に渡す）。
static func mode_of(kind: String) -> String:
	return String(KIND_MODE.get(kind, "sealed"))


## その作り方で効く「山の色」（rules＝試合の決まりの上書き。0＝決まりなし）。
static func colors_of(kind: String, rules: Dictionary) -> int:
	return maxi(0, int(rules.get("colors", 0))) if COLOR_KINDS.has(kind) else 0


static func team_of(seat: int) -> int:
	return 0 if seat < 2 else 1


static func mate_of(seat: int) -> int:
	return seat ^ 1


func setup(seed_v: int, mode: String, over: Dictionary = {}) -> void:
	cfg = CFG.duplicate()
	for k in over:
		cfg[k] = over[k]
	s = {"mode": mode, "rng": maxi(1, seed_v), "phase": "split", "round": 0, "pass": 0,
		"seats": [], "teams": [], "dpacks": [], "cur": [-1, -1]}
	for _i in 4:
		s.seats.append({"packs": [], "ready": false, "picked": false})
	for _t in 2:
		s.teams.append({"order": [], "zone": {}})
	if mode == "draft":
		_setup_draft()
	elif _individual_draft():
		_setup_solo()
	elif mode == "split":
		_setup_split()
	else:
		_setup_sealed()


# ---------------------------------------------------------------- 乱数（game.gd と同じ形）
func _rand(n: int) -> int:
	s.rng = (int(s.rng) * 1103515245 + 12345) & 0x7fffffff
	return (int(s.rng) >> 8) % maxi(1, n)


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := _rand(i + 1)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


func _ev(d: Dictionary) -> void:
	if log_on:
		events.append(d)


## 箔を引く：plus_pct %（既定 0＝付かない）で ＋、当たるたびにもう一度（上限まで）。呪文の箔はコストを下げるので、コストのぶんまで。
func _foil(id: String) -> String:
	var c: Dictionary = Cards.get_card(id)
	var cap: int = int(cfg.plus_max) if String(c.kind) == "m" else mini(int(cfg.plus_max), int(c.cost))
	var out := id
	var n := 0
	while n < cap and _rand(100) < int(cfg.plus_pct):
		out += "+"
		n += 1
	return out


## 並べ方：コストの小さい順 → 駒が先 → id。
static func by_cost(a: String, b: String) -> bool:
	var ca: Dictionary = Cards.get_card(a)
	var cb: Dictionary = Cards.get_card(b)
	if int(ca.cost) != int(cb.cost):
		return int(ca.cost) < int(cb.cost)
	if String(ca.kind) != String(cb.kind):
		return String(ca.kind) == "m"
	return a < b


## 並べ方：強さの目安の大きい順（どの機械でも同じ順になるよう、整数にしてから比べる）。
static func by_rate(a: String, b: String) -> bool:
	var ra := rate_i(a)
	var rb := rate_i(b)
	return ra > rb if ra != rb else a < b


static func rate_i(id: String) -> int:
	return int(roundf(Cards.rate(id) * 100.0))


# ---------------------------------------------------------------- パック（§4）
## ひとりぶんのパック（packs × size）。先に全部の枠のレアリティを決め（枠ごとに重み）、レアの枚数を limit に収めてから
## （0 枚なら種で選んだ1枠をレアに、上限より多ければ種で選んだレアの枠をアンコモンに）、その段の札から一様に1枚ずつ。
## used にある札は重ねない。二番勝負ではひとり、チームシールドではチームで共有する。
## めくる順は コモン → アンコモン → レア → 神話、同じ段は箔なし → 箔つき → コスト順（レアを最後に）。
## side＝その席の夜（Cards.side）。はじめの own パックは、その夜の札だけから引く。
func _draw_packs(pd: Dictionary, used: Dictionary, side: Dictionary = {}) -> Array:
	var by: Dictionary = {}
	var mine: Dictionary = {}
	var own := int(side.get("own", 0))
	for r in Cards.RARITY_ORDER:
		by[r] = []
		mine[r] = []
	for cid in Cards.box():
		(by[Cards.rarity(String(cid))] as Array).append(String(cid))
	for cid in side.get("cards", []):
		(mine[Cards.rarity(String(cid))] as Array).append(String(cid))
	var rs: Array = []
	for _k in int(pd.packs):
		for w in pd.slots:
			rs.append(_roll_rarity(w))
	if Cards.has_rarity():
		_fit_myths(rs, pd)
		_fit_rares(rs, pd.get("limit", {}))
	var packs: Array = []
	var n := 0
	for k in int(pd.packs):
		var cards: Array = []
		for _w in pd.slots:
			var cid := _take_card(mine if k < own else by, String(rs[n]), used)
			n += 1
			if cid != "":
				used[cid] = true
				cards.append(_foil(cid))
		cards.sort_custom(func(a, b):
			var ra: int = Cards.RARITY_ORDER.find(Cards.rarity(a))
			var rb: int = Cards.RARITY_ORDER.find(Cards.rarity(b))
			if ra != rb:
				return ra < rb
			var pa := Cards.plus_of(a)
			var pb := Cards.plus_of(b)
			return pa < pb if pa != pb else by_cost(a, b))
		packs.append({"taba": "", "cards": cards})
		if k < own:
			packs[k]["side"] = String(side.id)
	return packs


## 神話の枚数を limit {"M": [下, 上]} に収める（神話のある箱だけ）。足りなければ、神話の出る枠（当たり枠）のどれかを神話に、
## 多ければ神話の枠のどれかをレアに。
func _fit_myths(rs: Array, pd: Dictionary) -> void:
	var lim: Dictionary = pd.get("limit", {})
	if not lim.has("M"):
		return
	var slots: Array = pd.slots
	while rs.count("M") < int(lim.M[0]):
		var can: Array = []
		for i in rs.size():
			if rs[i] != "M" and int(slots[i % slots.size()].get("M", 0)) > 0:
				can.append(i)
		if can.is_empty():
			return
		rs[can[_rand(can.size())]] = "M"
	while rs.count("M") > int(lim.M[1]):
		var many: Array = []
		for i in rs.size():
			if rs[i] == "M":
				many.append(i)
		rs[many[_rand(many.size())]] = "R"


## レアの枚数を limit {"R": [下, 上]} に収める（§4【1.1】）。0 枚なら種で選んだ1枠をレアに、上より多ければ種で選んだレアの枠をアンコモンに。
func _fit_rares(rs: Array, lim: Dictionary) -> void:
	if not lim.has("R"):
		return
	var lo := int(lim.R[0])
	var hi := int(lim.R[1])
	while rs.count("R") < lo:
		var others: Array = []
		for i in rs.size():
			if rs[i] in ["C", "U"]:
				others.append(i)
		if others.is_empty():
			return
		rs[others[_rand(others.size())]] = "R"
	while rs.count("R") > hi:
		var rares: Array = []
		for i in rs.size():
			if rs[i] == "R":
				rares.append(i)
		rs[rares[_rand(rares.size())]] = "U"


func _roll_rarity(w: Dictionary) -> String:
	var total := 0
	for r in Cards.RARITY_ORDER:
		total += int(w.get(r, 0))
	if total <= 0:
		return "C"
	var x := _rand(total)
	for r in Cards.RARITY_ORDER:
		x -= int(w.get(r, 0))
		if x < 0:
			return r
	return "C"


## その段の札から、まだ出ていない札を一様に1枚（尽きたら1段下、それも尽きたら1段上…）。
func _take_card(by: Dictionary, r: String, used: Dictionary) -> String:
	var i: int = Cards.RARITY_ORDER.find(r)
	var order: Array = [i]
	var top: int = Cards.RARITY_ORDER.size()
	for d in range(1, top):
		if i - d >= 0:
			order.append(i - d)
	for d in range(1, top):
		if i + d < top:
			order.append(i + d)
	for j in order:
		var left: Array = []
		for cid in by[Cards.RARITY_ORDER[j]]:
			if not used.has(cid):
				left.append(cid)
		if not left.is_empty():
			return String(left[_rand(left.size())])
	return ""


func _setup_sealed() -> void:
	if Cards.flag("sealed_slots"):
		cfg.colors = 0
		var pd := Cards.pack_def("slot", 0)
		cfg.sealed_packs = int(pd.packs)
		cfg.pack = int(pd.size)
		for team in 2:
			var used := {}
			for seat in [team * 2, team * 2 + 1]:
				s.seats[seat].packs = _draw_packs(pd, used)
		return
	var n: int = int(cfg.pack)
	var need: int = int(cfg.sealed_packs) * 2
	for t in 2:
		var packs: Array = []
		if bool(cfg.themed):
			# 束ごとのパック：20 の束から、チームごとに 12 束
			var idx: Array = range(Cards.tabas().size())
			_shuffle(idx)
			for k in need:
				var tb: Dictionary = Cards.tabas()[int(idx[k])]
				var cards: Array = []
				for id in tb.cards:
					cards.append(_foil(String(id)))
				packs.append({"taba": String(tb.id), "cards": cards})
		else:
			var box: Array = Cards.box()
			_shuffle(box)
			for k in need:
				var cards2: Array = []
				for j in n:
					cards2.append(_foil(String(box[k * n + j])))
				packs.append({"taba": "", "cards": cards2})
		for k in need:
			# めくる順：軽い札から。箔つきは最後（いちばんの札を最後にめくる）
			(packs[k].cards as Array).sort_custom(func(a, b):
				var pa := Cards.plus_of(a)
				var pb := Cards.plus_of(b)
				return pa < pb if pa != pb else by_cost(a, b))
			s.seats[t * 2 + (k % 2)].packs.append(packs[k])


func _setup_draft() -> void:
	s.phase = "draft"
	var box: Array = Cards.box()
	_shuffle(box)
	var n: int = int(cfg.draft_pack)
	for k in int(cfg.draft_rounds) * 2:
		var cards: Array = []
		for j in n:
			cards.append(_foil(String(box[(k * n + j) % box.size()])))
		cards.sort_custom(by_cost)
		var slots: Array = []
		for cid in cards:
			slots.append({"cid": cid, "by": -1})
		s.dpacks.append(slots)
	s.cur = [0, 1]


func _setup_solo() -> void:
	s.phase = "draft"
	var box: Array = Cards.box()
	_shuffle(box)
	var n: int = int(cfg.solo_pack)
	for k in int(cfg.draft_rounds) * 4:
		var cards: Array = []
		for j in n:
			cards.append(_foil(String(box[(k * n + j) % box.size()])))
		cards.sort_custom(by_cost)
		var slots: Array = []
		for cid in cards:
			slots.append({"cid": cid, "by": -1})
		s.dpacks.append(slots)
	s["scur"] = [0, 1, 2, 3]      # 席ごとに、いま見ているパック


func _individual_draft() -> bool:
	return s.mode in ["solo", "gift"]


# ---------------------------------------------------------------- 束の山分け
func _setup_split() -> void:
	s.phase = "split_pick"
	s["split_draw"] = Cards.tabas().map(func(tb): return String(tb.id))
	_shuffle(s.split_draw)
	s.split_draw.resize(18)
	s["split"] = {"round": 0, "step": "cut", "cutter": 0, "bundles": [],
		"pile": {}, "want": [-1, -1, -1, -1], "taken": [[], []]}
	_split_open(0)


func _split_open(r: int) -> void:
	var sp: Dictionary = s.split
	sp.round = r
	sp.step = "cut"
	sp.cutter = r
	sp.bundles = s.split_draw.slice(r * 9, r * 9 + 9)
	sp.pile = {}
	sp.want = [-1, -1, -1, -1]
	for id in sp.bundles:
		sp.pile[id] = 0
	_ev({"t": "split_open", "round": r, "cutter": r, "bundles": sp.bundles.duplicate()})


func split_state() -> Dictionary:
	return s.get("split", {}).duplicate(true)


func _split_role(seat: int, step_v: String, cuts: bool) -> bool:
	return seat >= 0 and seat < 4 and s.phase == "split_pick" and s.split.step == step_v \
		and (team_of(seat) == int(s.split.cutter)) == cuts


func can_cut(seat: int, taba: String, to: int) -> bool:
	return _split_role(seat, "cut", true) and to in [0, 1] \
		and s.split.pile.has(taba) and int(s.split.pile[taba]) != to


func can_cut_ok(seat: int) -> bool:
	return _split_role(seat, "cut", true) and s.split.pile.values().count(0) in [4, 5]


func can_choose(seat: int, pile: int) -> bool:
	return _split_role(seat, "choose", false) and pile in [0, 1] and int(s.split.want[seat]) != pile


func _taba_cards(taba: String) -> Array:
	for bundle in Cards.tabas():
		if bundle.id == taba:
			return bundle.cards
	return []


func pile_cards(pile: int) -> Array:
	var out: Array = []
	if not s.has("split") or pile not in [0, 1]:
		return out
	for id in s.split.bundles:
		if int(s.split.pile[id]) == pile:
			out.append_array(_taba_cards(id))
	return out


func pile_rate(pile: int) -> float:
	var sum := 0.0
	for id in pile_cards(pile):
		sum += Cards.rate(id)
	return sum


func _cut(seat: int, taba: String, to: int) -> bool:
	if not can_cut(seat, taba, to):
		return false
	s.split.pile[taba] = to
	_ev({"t": "split_cut", "round": s.split.round, "seat": seat, "taba": taba, "pile": to})
	var first := team_of(seat) * 2
	for c in [first, first + 1]:
		if is_ready(c):
			_cut_ok(c, false)
	return true


func _cut_ok(seat: int, on: bool) -> bool:
	if not _split_role(seat, "cut", true) or is_ready(seat) == on or (on and not can_cut_ok(seat)):
		return false
	s.seats[seat].ready = on
	_ev({"t": "split_ready", "round": s.split.round, "seat": seat, "on": on})
	var mate := mate_of(seat)
	if on and is_ready(mate):
		s.seats[seat].ready = false
		s.seats[mate].ready = false
		s.split.step = "choose"
	return true


func _choose(seat: int, pile: int) -> bool:
	if not can_choose(seat, pile):
		return false
	var sp: Dictionary = s.split
	sp.want[seat] = pile
	_ev({"t": "split_choose", "round": sp.round, "seat": seat, "pile": pile})
	if int(sp.want[mate_of(seat)]) != pile:
		return true
	var team := team_of(seat)
	var taken_now: Array = [[], []]
	for id in sp.bundles:
		var owner: int = team if int(sp.pile[id]) == pile else int(sp.cutter)
		taken_now[owner].append(id)
	for t in 2:
		sp.taken[t].append_array(taken_now[t])
		_ev({"t": "split_take", "round": sp.round, "team": t, "bundles": taken_now[t]})
	if int(sp.round) == 0:
		_split_open(1)
	else:
		_open_split_bundles()
	return true


func _open_split_bundles() -> void:
	s.split.step = "done"
	s.phase = "split"
	for t in 2:
		var taken: Array = s.split.taken[t]
		for i in taken.size():
			var id := String(taken[i])
			var cards: Array = []
			for cid in _taba_cards(id):
				cards.append(_foil(cid))
			s.seats[t * 2 + i % 2].packs.append({"taba": id, "cards": cards})
	for seat in 4:
		_open(seat, true)
	_ev({"t": "split"})


# 束の id 順で4束の候補を列挙する。同じ強さなら最初の候補を採る。
func _best_cut() -> Array:
	var ids: Array = s.split.bundles.duplicate()
	ids.sort()
	var rates: Array[int] = []
	var total := 0
	for id in ids:
		var sum := 0.0
		for cid in _taba_cards(id):
			sum += Cards.rate(cid)
		rates.append(roundi(sum * 1000000.0))
		total += rates.back()
	var best: Array = []
	var gap := 9223372036854775807
	for a in 6:
		for b in range(a + 1, 7):
			for c in range(b + 1, 8):
				for d in range(c + 1, 9):
					var diff := absi(total - 2 * (rates[a] + rates[b] + rates[c] + rates[d]))
					if diff < gap:
						gap = diff
						best = [ids[a], ids[b], ids[c], ids[d]]
	return best


func _split_action(seat: int, human_mate: bool) -> Dictionary:
	if _split_role(seat, "cut", true):
		if not human_mate:
			var small := _best_cut()
			for id in s.split.bundles:
				var to := 0 if id in small else 1
				if can_cut(seat, id, to):
					return {"k": "cut", "seat": seat, "taba": id, "to": to}
		if can_cut_ok(seat) and not is_ready(seat):
			return {"k": "cut_ok", "seat": seat, "on": true}
	elif _split_role(seat, "choose", false):
		var pile: int = int(s.split.want[mate_of(seat)])
		if not human_mate:
			var rate0 := pile_rate(0)
			var rate1 := pile_rate(1)
			var bonus := (rate0 + rate1) / 9.0 * 0.35
			var score0 := rate0 + (bonus if s.split.pile.values().count(0) == 5 else 0.0)
			var score1 := rate1 + (bonus if s.split.pile.values().count(1) == 5 else 0.0)
			pile = 1 if score1 > score0 + 0.000001 else 0
		if can_choose(seat, pile):
			return {"k": "choose", "seat": seat, "pile": pile}
	return {}


# ---------------------------------------------------------------- 読む
func mode() -> String:
	return String(s.mode)


func phase() -> String:
	return String(s.phase)


func deck_size() -> int:
	return int(cfg.deck)


## チームが持っている札（手に入れた順）。
func pool(team: int) -> Array:
	return s.teams[team].order


## その札の置き場（0・1＝山、2＝使わない、-1＝持っていない）。
func zone_of(team: int, cid: String) -> int:
	return int(s.teams[team].zone.get(cid, -1))


func zone_cards(team: int, zone: int) -> Array:
	var out: Array = []
	var z: Dictionary = s.teams[team].zone
	for cid in s.teams[team].order:
		if int(z[cid]) == zone:
			out.append(cid)
	return out


## その席の山（手に入れた順）。
func deck(seat: int) -> Array:
	return zone_cards(team_of(seat), seat & 1)


func count(seat: int) -> int:
	return deck(seat).size()


func picking_for(seat: int) -> int:
	return mate_of(seat) if s.mode == "gift" else seat


func made_by(seat: int) -> int:
	return picking_for(seat)


func bench(team: int) -> Array:
	return zone_cards(team, 2)


func packs_left(seat: int) -> int:
	return (s.seats[seat].packs as Array).size()


func team_packs_left(team: int) -> int:
	return packs_left(team * 2) + packs_left(team * 2 + 1)


## 次に開けるパック {taba, cards}（無ければ {}）。
func next_pack(seat: int) -> Dictionary:
	var p: Array = s.seats[seat].packs
	return {} if p.is_empty() else p[0]


## ドラフト：そのチームがいま見ているパック [{cid, by}]。by＝取った席（-1＝まだ残っている）。
func cur_pack(team: int) -> Array:
	if String(s.phase) != "draft" or int(s.cur[team]) < 0:
		return []
	return s.dpacks[int(s.cur[team])]


## ドラフト：その席がいま見ているパック（2:2 はチームのパック、ひとりずつは自分のパック）。
func seat_pack(seat: int) -> Array:
	if not _individual_draft():
		return cur_pack(team_of(seat))
	if String(s.phase) != "draft":
		return []
	return s.dpacks[int(s.scur[seat])]


func pack_left(team: int) -> int:
	var n := 0
	for sl in cur_pack(team):
		if int(sl.by) < 0:
			n += 1
	return n


func round_no() -> int:
	return int(s.round)


func pass_no() -> int:
	return int(s.pass)


func has_picked(seat: int) -> bool:
	return bool(s.seats[seat].picked)


func can_pick(seat: int, i: int) -> bool:
	if String(s.phase) != "draft" or bool(s.seats[seat].picked):
		return false
	var pk := seat_pack(seat)
	return i >= 0 and i < pk.size() and int(pk[i].by) < 0


func can_move(seat: int, cid: String, to: int) -> bool:
	if _individual_draft():
		return false
	var z: Dictionary = s.teams[team_of(seat)].zone
	if not z.has(cid) or to < 0 or to > 2 or int(z[cid]) == to:
		return false
	return to != 2 or String(s.mode) != "draft"     # ドラフトは余りが無いので「使わない」に置けない


## 山が両方そろっているか（「これでいく」を押せるか）。
func team_set(team: int) -> bool:
	return String(s.phase) == "split" and team_packs_left(team) == 0 \
		and count(team * 2) == int(cfg.deck) and count(team * 2 + 1) == int(cfg.deck)


func can_ready(seat: int) -> bool:
	return team_set(team_of(seat)) and not (color_blocks() and _team_over(team_of(seat)))


## その席の山の色が多すぎるときの一言（"" なら合格。合否は Cards.color_why の1か所）。
func color_over(seat: int) -> String:
	return Cards.color_why(deck(seat), int(cfg.colors))


func _team_over(team: int) -> bool:
	return color_over(team * 2) != "" or color_over(team * 2 + 1) != ""


## 色が多すぎる山で「これでいく」を止めるか。シールドは余りの札があるので、直せる＝止める。
## 2:2 のドラフトは取った 40 枚を全部使う（余りが無い）ので、2色に収められないことがある＝知らせるだけ。
func color_blocks() -> bool:
	return int(cfg.colors) > 0 and String(s.mode) == "sealed"


## おまかせで分け直すべきか：枚数がそろっていないか、色が多すぎる（ドラフトは1回だけ、できるだけ寄せる）。
func _need_auto(team: int) -> bool:
	if not team_set(team):
		return true
	return int(cfg.colors) > 0 and _team_over(team) and (color_blocks() or not bool(s.teams[team].get("tidy", false)))


func is_ready(seat: int) -> bool:
	return bool(s.seats[seat].ready)


## 全員の山が決まったか。human＝共通の席ごとに、人が座っているか（ボットの席は押さなくてよい）。
func finished(human: Array) -> bool:
	if _individual_draft():
		return String(s.phase) == "done"
	for t in 2:
		if not team_set(t) or (not bool(human[t * 2]) and not bool(human[t * 2 + 1]) and _need_auto(t)):
			return false
		for seat in [t * 2, t * 2 + 1]:
			if bool(human[seat]) and not bool(s.seats[seat].ready):
				return false
	return true


## 4人の山（共通の席の順）。
func decks() -> Array:
	return [deck(0), deck(1), deck(2), deck(3)]


## コストごとの枚数 [0, 1, …, 7以上]。
static func curve(cards: Array) -> Array:
	var out := [0, 0, 0, 0, 0, 0, 0, 0]
	for cid in cards:
		out[clampi(int(Cards.get_card(String(cid)).cost), 0, 7)] += 1
	return out


## 状態の指紋（オンラインで、全員が同じ状態かを確かめる）。
func digest() -> String:
	return JSON.stringify(s).md5_text().substr(0, 8)


# ---------------------------------------------------------------- 動かす
func apply(a: Dictionary) -> bool:
	var seat := int(a.get("seat", -1))
	if seat < 0 or seat > 3:
		return false
	match String(a.get("k", "")):
		"open":
			return _open(seat, bool(a.get("all", false)))
		"pick":
			return _pick(seat, int(a.get("i", -1)))
		"move":
			return _move(seat, String(a.get("cid", "")), int(a.get("to", -1)))
		"auto":
			return _auto(seat)
		"ready":
			return _set_ready(seat, bool(a.get("on", true)))
		"cut":
			return _cut(seat, String(a.get("taba", "")), int(a.get("to", -1)))
		"cut_ok":
			return _cut_ok(seat, bool(a.get("on", true)))
		"choose":
			return _choose(seat, int(a.get("pile", -1)))
		"timeup":
			return _timeup()
	return false


## 時間切れ：残りを今ある自動の組み方で埋める。開けていないパックは開け、ドラフトはいま見ている札から自動で取り、
## 山分けは「おまかせで分ける」（もう 20/20 にそろっているチームはそのまま）、最後に全員が「これでいく」。
func _timeup() -> bool:
	if bool(s.get("timeup", false)) or String(s.phase) == "done":
		return false
	s["timeup"] = true
	_ev({"t": "timeup"})
	var guard := 0
	while guard < 4000:
		guard += 1
		var moved := false
		for seat in 4:
			var a := pilot_action(seat)
			if a.is_empty() or String(a.get("k", "")) == "timeup":
				continue
			if apply(a):
				moved = true
		if not moved:
			break
	return true


func _unready(team: int) -> void:
	for seat in [team * 2, team * 2 + 1]:
		if bool(s.seats[seat].ready):
			s.seats[seat].ready = false
			_ev({"t": "ready", "seat": seat, "on": false})


func _open(seat: int, all: bool) -> bool:
	var packs: Array = s.seats[seat].packs
	if packs.is_empty():
		return false
	var t := team_of(seat)
	while not packs.is_empty():
		var pk: Dictionary = packs.pop_front()
		for cid in pk.cards:
			s.teams[t].order.append(cid)
			s.teams[t].zone[cid] = seat & 1
		_ev({"t": "open", "seat": seat, "cards": (pk.cards as Array).duplicate(), "taba": String(pk.taba), "left": packs.size()})
		if not all:
			break
	return true


func _pick(seat: int, i: int) -> bool:
	if not can_pick(seat, i):
		return false
	var t := team_of(seat)
	var pi: int = int(s.scur[seat]) if _individual_draft() else int(s.cur[t])
	var slot: Dictionary = s.dpacks[pi][i]
	slot.by = seat
	s.seats[seat].picked = true
	var cid := String(slot.cid)
	s.teams[t].order.append(cid)
	s.teams[t].zone[cid] = picking_for(seat) & 1
	_ev({"t": "pick", "seat": seat, "cid": cid, "i": i, "pack": pi})
	_advance()
	return true


## 4人とも取ったら、パックを敵チームと交換する。パックが空になったら次の巡へ。
func _advance() -> void:
	for i in 4:
		if not bool(s.seats[i].picked):
			return
	for i in 4:
		s.seats[i].picked = false
	s.pass = int(s.pass) + 1
	if _individual_draft():
		_advance_solo()
		return
	if int(s.pass) * 2 < int(cfg.draft_pack):
		s.cur = [int(s.cur[1]), int(s.cur[0])]
		_ev({"t": "pass", "round": int(s.round), "pass": int(s.pass)})
		return
	s.pass = 0
	s.round = int(s.round) + 1
	if int(s.round) < int(cfg.draft_rounds):
		s.cur = [int(s.round) * 2, int(s.round) * 2 + 1]
		_ev({"t": "round", "round": int(s.round)})
		return
	s.phase = "split"
	s.cur = [-1, -1]
	_ev({"t": "split"})


func _advance_solo() -> void:
	if int(s.pass) < int(cfg.solo_take):
		# 隣へ回す（巡ごとに逆回り）
		var dir := 1 if int(s.round) % 2 == 0 else 3
		var nxt := [0, 0, 0, 0]
		for k in 4:
			nxt[int(RING[(k + dir) % 4])] = int(s.scur[int(RING[k])])
		s.scur = nxt
		_ev({"t": "pass", "round": int(s.round), "pass": int(s.pass)})
		return
	s.pass = 0
	s.round = int(s.round) + 1
	if int(s.round) < int(cfg.draft_rounds):
		var b := int(s.round) * 4
		s.scur = [b, b + 1, b + 2, b + 3]
		_ev({"t": "round", "round": int(s.round)})
		return
	s.phase = "done"
	_ev({"t": "done"})


func _move(seat: int, cid: String, to: int) -> bool:
	if not can_move(seat, cid, to):
		return false
	var t := team_of(seat)
	var from := int(s.teams[t].zone[cid])
	s.teams[t].zone[cid] = to
	_ev({"t": "move", "seat": seat, "cid": cid, "from": from, "to": to})
	_unready(t)
	return true


## おまかせで分ける：強さの目安の上から 50 枚を残し、コストの順に蛇の形（A B B A A B B A…）で配る。
## 二人の山の重さと強さがそろう。連携の札も、ほぼ半分ずつになる。
func _auto(seat: int) -> bool:
	var t := team_of(seat)
	if String(s.phase) != "split" or team_packs_left(t) > 0:
		return false
	if int(cfg.colors) > 0:
		_auto_colored(t)
		_ev({"t": "auto", "team": t, "seat": seat})
		_unready(t)
		return true
	var all: Array = (s.teams[t].order as Array).duplicate()
	var n: int = int(cfg.deck) * 2
	all.sort_custom(by_rate)
	var keep: Array = all.slice(0, n)
	var z: Dictionary = s.teams[t].zone
	for cid in all.slice(n):
		z[cid] = 2
	keep.sort_custom(by_cost)
	for i in keep.size():
		z[keep[i]] = 0 if (i % 4 == 0 or i % 4 == 3) else 1
	_ev({"t": "auto", "team": t, "seat": seat})
	_unready(t)
	return true


## 色の決まりがあるときの「おまかせで分ける」：二人の色の組を全部の組み合わせで試し、二人の山 20 枚ずつの強さの合計がいちばん高い分け方。
## 強い札から順に「まだ二人で 20 枚ずつに分けられるか」を見て取る。20 枚ずつに届かない（ドラフトの 40 枚）ときは、いちばん多く色に合う組で、残りを足す。
func _auto_colored(t: int) -> void:
	var all: Array = (s.teams[t].order as Array).duplicate()
	all.sort_custom(by_rate)
	var d := int(cfg.deck)
	var sets: Array = ColorDef.sets(int(cfg.colors))
	var best: Array = []
	var best_n := -1
	var best_v := 0
	for x in sets.size():
		for y in range(x, sets.size()):
			var take: Array = [[], [], []]      # 一人目だけ・二人目だけ・どちらでも
			var v := 0
			for cid in all:
				var c := Cards.color(String(cid))
				var in_x: bool = c == "" or sets[x].has(c)
				var in_y: bool = c == "" or sets[y].has(c)
				if not in_x and not in_y:
					continue
				var k := 2 if in_x and in_y else (0 if in_x else 1)
				if take[0].size() + take[1].size() + take[2].size() >= d * 2 or (k < 2 and take[k].size() >= d):
					continue
				take[k].append(cid)
				v += rate_i(String(cid))
			var n: int = take[0].size() + take[1].size() + take[2].size()
			if n > best_n or (n == best_n and v > best_v):
				best = take
				best_n = n
				best_v = v
	var z: Dictionary = s.teams[t].zone
	for cid in all:
		z[cid] = 2
	var n0: int = best[0].size()
	var n1: int = best[1].size()
	for cid in best[0]:
		z[cid] = 0
	for cid in best[1]:
		z[cid] = 1
	# どちらでも入る札は、コストの順に、足りないほうへ（同じなら交互に）
	var both: Array = best[2]
	both.sort_custom(by_cost)
	for i in both.size():
		var to := 0 if (d - n0 > d - n1 or (n0 == n1 and i % 2 == 0)) else 1
		z[both[i]] = to
		if to == 0:
			n0 += 1
		else:
			n1 += 1
	for cid in all:
		if int(z[cid]) == 2 and n0 + n1 < d * 2:
			z[cid] = 0 if n0 < d else 1
			if n0 < d:
				n0 += 1
			else:
				n1 += 1
	s.teams[t]["tidy"] = true


func _set_ready(seat: int, on: bool) -> bool:
	if s.phase == "split_pick" or bool(s.seats[seat].ready) == on or (on and not can_ready(seat)):
		return false
	s.seats[seat].ready = on
	_ev({"t": "ready", "seat": seat, "on": on})
	return true


# ---------------------------------------------------------------- ボット
static func _bucket(cid: String) -> int:
	var c := int(Cards.get_card(cid).cost)
	return 0 if c <= 2 else (1 if c <= 4 else 2)


## その札が、いまの山の形に足りない所を埋めるか（足りないほど大きい）。
func _fit(mine: Array, cid: String) -> float:
	var have := [0, 0, 0]
	for m in mine:
		have[_bucket(String(m))] += 1
	var b := _bucket(cid)
	var want: float = float(CURVE_WANT[b]) * float(mine.size() + 1)
	return clampf((want - float(have[b])) * 0.7, -1.5, 1.5)


## ドラフトでボットが取る枠（無ければ -1）。
func best_pick(seat: int) -> int:
	var pk := seat_pack(seat)
	var mine := deck(picking_for(seat))
	var top := -1
	var top_v := -999999
	for i in pk.size():
		if int(pk[i].by) >= 0:
			continue
		var cid := String(pk[i].cid)
		var v := int(roundf((Cards.rate(cid) + _fit(mine, cid)) * 100.0))
		if v > top_v:
			top_v = v
			top = i
	return top


## ボットの席の次の行動（無ければ {}）。human＝共通の席ごとに、人が座っているか。
## 相方が人のとき：ドラフトでは人が取ってから取る。シールドではパックを開けるだけ（分けるのは人）。
func bot_action(seat: int, human: Array) -> Dictionary:
	var t := team_of(seat)
	var mate := mate_of(seat)
	if s.phase == "split_pick":
		return _split_action(seat, bool(human[mate]))
	if String(s.phase) == "draft":
		if bool(s.seats[seat].picked) or (not _individual_draft() and bool(human[mate]) and not bool(s.seats[mate].picked)):
			return {}
		var i := best_pick(seat)
		return {} if i < 0 else {"k": "pick", "seat": seat, "i": i}
	if _individual_draft():
		return {}
	if packs_left(seat) > 0:
		return {"k": "open", "seat": seat}
	if not bool(human[mate]) and seat == t * 2 and team_packs_left(t) == 0 and _need_auto(t):
		return {"k": "auto", "seat": seat}
	return {}


## 人の席を自動で進めるときの次の行動（通しの確認・シミュ用）。
func pilot_action(seat: int) -> Dictionary:
	var t := team_of(seat)
	if s.phase == "split_pick":
		return _split_action(seat, false)
	if String(s.phase) == "draft":
		if bool(s.seats[seat].picked):
			return {}
		var i := best_pick(seat)
		return {} if i < 0 else {"k": "pick", "seat": seat, "i": i}
	if _individual_draft():
		return {}
	if packs_left(seat) > 0:
		return {"k": "open", "seat": seat}
	if team_packs_left(t) > 0:
		return {}
	if _need_auto(t):
		return {"k": "auto", "seat": seat}
	if not bool(s.seats[seat].ready):
		return {"k": "ready", "seat": seat, "on": true}
	return {}


## 画面なしで最後まで進める（シミュ用）。4席ともボットとして山を作り、4人の山を返す。
static func quick(seed_v: int, mode_v: String, over: Dictionary = {}) -> Array:
	var b = load("res://src/tag/build.gd").new()
	b.log_on = false
	b.setup(seed_v, mode_v, over)
	var human := [false, false, false, false]
	var guard := 0
	while not b.finished(human) and guard < 2000:
		guard += 1
		var moved := false
		for seat in 4:
			var a: Dictionary = b.bot_action(seat, human)
			if not a.is_empty() and b.apply(a):
				moved = true
		if not moved:
			break
	return b.decks() if b.finished(human) else []
