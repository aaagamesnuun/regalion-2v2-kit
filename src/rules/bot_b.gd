extends RefCounted
## ルールB（レガリアの卓）のボット。
## ・手番：写した盤面で操作を1つ（呪文は続きの攻撃まで、攻撃は「何体かで同じ顔を押す」通しも）試し、評価が一番上がるものを選ぶ。
##   攻撃を試すときは、守る側のブロックも「守る側にとって一番よい返事」で先読みする。
## ・攻撃されたとき：通す／どれかでブロック／手動の罠を開く、を同じ評価で比べる。
## 写しは clone_for(自分) で作るので、ほかの人の伏せた罠の中身は知らない。乱数は自分の rng だけ。

const GameB = preload("game_b.gd")
const Cards = preload("cards.gd")
const Rng = preload("rng.gd")

## 性格：hold＝レガリアを「持っているだけ」の価値、risk＝殴られる見込みをどれだけ重く見るか。
const STYLES := {
	"steady": {"name": "手堅い", "hold": 3.0, "risk": 1.15},
	"aggro": {"name": "攻める", "hold": 4.5, "risk": 0.85},
	"crown": {"name": "レガリア狙い", "hold": 6.5, "risk": 1.0},
}
const STYLE_IDS := ["steady", "aggro", "crown"]

## 調整用の係数（シミュの --tune=名前:値 で上書きして比べる）。
static var K := {"kill": 34.0, "low": 13.0, "threat": 1.0, "unit": 0.62, "foe_unit": 0.28, "card": 0.9, "trap": 2.3}

var pid := 0
var style_id := "steady"
var style: Dictionary = STYLES["steady"]
var rng: Rng
var mood := ""                   # 画面用：いま選んだ手の狙い（"crown" レガリアを取る／"kill" とどめ）


func _init(seat: int = 0, style_name: String = "steady", seed_value: int = 1) -> void:
	pid = seat
	style_id = style_name if STYLES.has(style_name) else "steady"
	style = STYLES[style_id]
	rng = Rng.new(seed_value * 31 + seat * 977 + 5)


func notice(_events: Array) -> void:
	pass


## いまの盤面で次に出す操作を1つ返す（自分が操作する番のとき）。
func next(g: GameB) -> Dictionary:
	mood = ""
	if g.over or g.actor() != pid:
		return {"k": "end"}
	if not g.pend.is_empty():
		return respond(g)
	var best_s := eval_end(g) + 0.05
	var best: Dictionary = {}
	for seq in _candidates(g):
		var s := _try(g, seq) + rng.unit() * 0.02
		if s > best_s:
			best_s = s
			best = seq[0]
	if best.is_empty():
		return {"k": "end"}
	_set_mood(g, best)
	return best


## 攻撃されたときの返事。
func respond(g: GameB) -> Dictionary:
	var best: Dictionary = {"k": "pass"}
	var best_s := -INF
	for opt in _responses(g, pid, true):
		var h: GameB = g.clone_for(pid)
		if not h.apply(opt):
			continue
		var s := eval(h, pid) + rng.unit() * 0.02
		# 手動の罠は取っておく価値がある（少しだけ渋る）
		if String(opt.k) == "trap":
			s -= 0.6
		if s > best_s:
			best_s = s
			best = opt
	return best


func _set_mood(g: GameB, c: Dictionary) -> void:
	if String(c.k) != "atk":
		return
	var pv := g.preview(int(c.u), int(c.aim))
	if pv.lethal:
		mood = "kill"
	elif pv.steal:
		mood = "crown"


# =====================================================================
# 候補
# =====================================================================
func _statkey(g: GameB, m: Dictionary) -> String:
	return "%d/%d/%s/%s" % [g.atk_of(m), int(m.hp), str(g.kws_of(m)), str(g.armor_up(m))]


## 守る側 d の返事の候補。with_traps＝手動の罠も入れる（自分の返事のときだけ。相手の罠は見えない）。
func _responses(g: GameB, d: int, with_traps: bool) -> Array:
	var out: Array = [{"k": "pass"}]
	var seen := {}
	for u in g.blockers_for(int(g.pend.u), int(g.pend.aim)):
		var key := _statkey(g, g.minions[u])
		if seen.has(key):
			continue
		seen[key] = true
		out.append({"k": "blk", "u": u})
	if with_traps:
		var tr: Array = g.players[d].traps
		var seen_t := {}
		for i in g.manual_traps(d):
			if seen_t.has(tr[i]):
				continue
			seen_t[tr[i]] = true
			out.append({"k": "trap", "i": i})
	return out


func _ready_units(g: GameB) -> Array:
	var out: Array = []
	for u in g.players[pid].board:
		if g.can_attack(u):
			out.append(u)
	return out


## 攻撃の候補（操作の列）。lite＝呪文のあとの続きを見るときの軽い版（顔だけ）。
func _attack_seqs(g: GameB, lite: bool) -> Array:
	var out: Array = []
	var ready := _ready_units(g)
	if ready.is_empty():
		return out
	var seen := {}
	for u in ready:
		var key := _statkey(g, g.minions[u])
		if seen.has(key):
			continue
		seen[key] = true
		var seen_t := {}
		for t in g.attack_targets(u):
			if t > 0:
				if lite:
					continue
				var tk := "%d:%s" % [int(g.minions[t].owner), _statkey(g, g.minions[t])]
				if seen_t.has(tk):
					continue
				seen_t[tk] = true
			out.append([{"k": "atk", "u": u, "aim": t}])
	if ready.size() >= 2:
		var asc := ready.duplicate()
		asc.sort_custom(func(a, b): return g.atk_of(g.minions[a]) < g.atk_of(g.minions[b]))
		var desc := asc.duplicate()
		desc.reverse()
		for q in g.opponents(pid):
			for ord in [asc, desc]:
				var seq: Array = []
				for u in ord:
					seq.append({"k": "atk", "u": u, "aim": GameB.F(q)})
				out.append(seq)
	return out


func _play_seqs(g: GameB) -> Array:
	var out: Array = []
	var hand: Array = g.players[pid].hand
	var seen := {}
	for i in hand.size():
		if seen.has(hand[i]) or not g.affordable(i):
			continue
		seen[hand[i]] = true
		var aims := g.play_aims(i)
		if aims.is_empty():
			out.append([{"k": "play", "i": i, "aim": 0}])
			continue
		var seen_t := {}
		for a in aims:
			if a > 0:
				var tk := "%d:%s" % [int(g.minions[a].owner), _statkey(g, g.minions[a])]
				if seen_t.has(tk):
					continue
				seen_t[tk] = true
			out.append([{"k": "play", "i": i, "aim": a}])
	return out


func _candidates(g: GameB) -> Array:
	return _play_seqs(g) + _attack_seqs(g, false)


## 操作の列を写しで進める（攻撃の返事は守る側の最善を先読み）。途中で通らなくなったらそこで止める。
func _run_seq(h: GameB, seq: Array) -> bool:
	var any := false
	for c in seq:
		if h.over or h.turn != pid:
			break
		if not h.apply(c):
			if not any:
				return false
			continue
		any = true
		var guard := 0
		while not h.over and not h.pend.is_empty() and guard < 4:
			guard += 1
			h.apply(_predict(h))
	return any


## 守る側の返事の先読み（守る側の目で一番よいもの）。
func _predict(h: GameB) -> Dictionary:
	var d: int = h.pend.def
	var opts := _responses(h, d, false)
	if opts.size() == 1:
		return opts[0]
	var best: Dictionary = opts[0]
	var best_s := -INF
	for opt in opts:
		var h2: GameB = h.clone()
		h2.apply(opt)
		var s := eval(h2, d)
		if s > best_s:
			best_s = s
			best = opt
	return best


func _try(g: GameB, seq: Array) -> float:
	var h: GameB = g.clone_for(pid)
	if not _run_seq(h, seq):
		return -INF
	var s := eval_end(h)
	var first: Dictionary = seq[0]
	# 呪文・刻印・突撃のユニットは、そのあとの攻撃まで見る（この手番だけの付与は殴って初めて得になる）
	if String(first.k) == "play" and not h.over and h.turn == pid and h.pend.is_empty():
		for seq2 in _attack_seqs(h, true):
			var h2: GameB = h.clone()
			if _run_seq(h2, seq2):
				s = maxf(s, eval_end(h2) - 0.05)
	return s


# =====================================================================
# 盤面の評価（who から見た良さ）
# =====================================================================
static func _close(l: float, l0: float) -> float:
	var x := clampf((l0 - l) / l0, 0.0, 1.0)
	return x * x


func eval_end(g: GameB) -> float:
	var s := eval(g, pid)
	if not g.over and g.turn == pid and bool(g.cfg.unspent_draw) and int(g.players[pid].used) == 0:
		s += float(K.card)
	return s


func eval(g: GameB, who: int) -> float:
	if g.over:
		return 1e6 if g.winner == who else -1e6
	var me: Dictionary = g.players[who]
	var l0 := float(g.cfg.hp)
	var s := float(me.hp)
	for u in me.board:
		s += float(K.unit) * mval(g, g.minions[u])
	s += float(K.trap) * (me.traps as Array).size()
	var min_other := 1e9
	for o in g.players:
		var q: int = o.id
		if q != g.crown:
			min_other = minf(min_other, float(o.hp))
		if q == who:
			continue
		for u in o.board:
			s -= float(K.foe_unit) * mval(g, g.minions[u])
		s -= 0.25 * (o.traps as Array).size()
	var th := threat(g, who)
	var keep: float = 1.0 - 0.8 * float(th.steal)
	var my_turn := g.turn == who and g.pend.is_empty()
	for cid in me.hand:
		var c: Dictionary = Cards.get_card(cid)
		if not bool(c.get("reg", false)):
			s += float(K.card)
		elif g.crown != who:
			s += 0.3
		else:
			var v := 0.7 * (float(c.pw) - 1.0) + 0.2
			var now := my_turn and (int(c.cost) == 0 or g.points_left(who) > 0)
			s += v * (1.0 if now else keep)
	if g.crown == who:
		s += (float(style.hold) + float(K.kill) * _close(min_other, l0)) * keep + _seal_value(g, who) * (0.5 + 0.5 * keep)
	elif g.crown >= 0:
		s -= 0.5 * (float(K.kill) * _close(min_other, l0) + _seal_value(g, g.crown))
	s -= float(K.low) * _close(float(me.hp), l0)
	s -= float(K.threat) * float(style.risk) * float(th.dmg)
	s -= 500.0 * float(th.lethal)
	return s


## 刻印が持ち主 holder にもたらす価値。
func _seal_value(g: GameB, holder: int) -> float:
	var v := 0.5 * g.seals.size()   # 刻印が増えるほど、持つ価値も上がる
	for cid in g.seals:
		match String(Cards.get_card(cid).get("seal", "")):
			"sword":
				v += 0.8 * (g.players[holder].board as Array).size()
			"harvest":
				v += 1.6
			"shield":
				v += 0.8
			"thorn":
				v -= 2.5
			"tax":
				v += 2.0 + 0.5 * g.players.size()
			"twin":
				v += 3.0
	return v


## ユニット1体の価値（この手番だけの付与は数えない）。
func mval(g: GameB, m: Dictionary) -> float:
	var a := float(g.atk_of(m) - int(m.tatk))
	var kw: Array = m.kw
	var v := 0.9 * a + 0.75 * float(m.hp) + 0.6
	if kw.has("armor") and bool(m.armor):
		v += 1.4 + 0.25 * a
	if kw.has("poison") and a > 0.0:
		v += 1.8
	if kw.has("first"):
		v += 0.5 + 0.25 * a
	if kw.has("guard"):
		v += 0.5
	if kw.has("stealth"):
		v += 1.6 + 0.3 * a
	if kw.has("snipe"):
		v += 0.6 + 0.2 * a
	if kw.has("frenzy"):
		v += 0.5 * a
	if kw.has("pierce"):
		v += 0.15 * a
	if kw.has("regicide"):
		v += 0.4
	if Cards.get_card(m.card).has("on"):
		v += 1.0
	return v


## 次の自分の手番までに受けそうな攻撃の見積もり {dmg, steal, lethal}。
## 持ち主のあいだは「最初に通せる相手が1発通して奪う」。奪われたあとは矛先が外れる。
func threat(g: GameB, who: int) -> Dictionary:
	var me: Dictionary = g.players[who]
	var n := g.players.size()
	# 自分のブロックの力：[残り体力, 守護か]
	var walls: Array = []
	for u in me.board:
		var m: Dictionary = g.minions[u]
		walls.append([float(m.hp) + (2.0 if g.armor_up(m) else 0.0), g.has_kw(m, "guard")])
	var hold := g.crown
	var dmg := 0.0
	var steal := 0.0
	var lethal := 0.0
	var crowned_only := bool(g.cfg.crowned_finish)
	for step in range(1 if g.turn == who else 0, n):
		var o := (g.turn + step) % n
		if o == who:
			if step > 0:
				break
			continue
		var atks: Array = []   # [攻撃, 忍びか, 貫通か]
		for u in g.players[o].board:
			var m2: Dictionary = g.minions[u]
			var a := g.atk_of(m2) - (int(m2.tatk) if o != g.turn else 0)
			if a <= 0:
				continue
			var times := g.max_attacks(m2)
			if o == g.turn:
				if bool(m2.sick) and not g.has_kw(m2, "charge"):
					continue
				times = g.attacks_left(m2)
			for _k in times:
				atks.append([float(a), g.has_kw(m2, "stealth"), g.has_kw(m2, "pierce")])
		if atks.is_empty():
			continue
		var w := 1.0
		if hold != who:
			var low := -1
			for p in g.players:
				if p.id != hold and (low < 0 or int(p.hp) < int(g.players[low].hp)):
					low = p.id
			w = (1.0 if low == who else 0.3) if hold == o else 0.08
		var r := _through(atks, walls, w)
		var through: float = r[0]
		var hits: int = r[1]
		if hold == who:
			if through <= 0.0:
				continue
			if through >= float(me.hp) and not crowned_only:
				lethal = 1.0
			dmg += through / float(maxi(1, hits))
			steal = 1.0
			hold = o
		else:
			dmg += w * through
			if through >= float(me.hp):
				if hold == o:
					lethal = maxf(lethal, w)
				elif not crowned_only and w >= 0.3:
					lethal = maxf(lethal, 0.3)
	return {"dmg": dmg, "steal": steal, "lethal": lethal}


## 攻撃の列 atks を walls で受けたとき、顔に通る量と本数。受けたぶん walls の体力を w の割合で減らす。
func _through(atks: Array, walls: Array, w: float) -> Array:
	atks.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	var total := 0.0
	var hits := 0
	for a in atks:
		var best := -1
		for i in walls.size():
			if float(walls[i][0]) <= 0.0:
				continue
			if bool(a[1]) and not bool(walls[i][1]):
				continue
			# いちばん体力の残っている壁で受ける
			if best < 0 or float(walls[i][0]) > float(walls[best][0]):
				best = i
		if best < 0:
			total += float(a[0])
			hits += 1
			continue
		var left: float = float(walls[best][0])
		if bool(a[2]) and float(a[0]) > left:
			total += float(a[0]) - left
			hits += 1
		walls[best][0] = left - w * float(a[0])
	return [total, hits]
