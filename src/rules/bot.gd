extends RefCounted
## 対戦のボット。
## ・写した盤面で操作を1つ（札＋続きの一撃なら2つ）試し、盤面の評価が一番上がるものを選ぶ。
## ・王冠の持ち主などへは「前の列を崩して顔へ」の通しの手順も試す。
## ・手番の終わりに、次の自分の手番までを軽く回して（相手は殴るだけ）前と後ろの並びを決める。
## 乱数は自分の rng だけを使い、盤面の乱数は先読みでずらすので、同じ種なら同じ手を選び、山札ののぞき見もしない。

const Game = preload("game.gd")
const Cards = preload("cards.gd")
const Rng = preload("rng.gd")

const STYLES := {
	"steady": {"name": "手堅い", "self_hp": 1.2, "foe_hp": 0.18, "crown": 1.0, "board": 1.0},
	"aggro": {"name": "攻める", "self_hp": 0.9, "foe_hp": 0.32, "crown": 1.1, "board": 0.95},
	"crown": {"name": "王冠狙い", "self_hp": 1.0, "foe_hp": 0.22, "crown": 1.45, "board": 1.0},
}
const STYLE_IDS := ["steady", "aggro", "crown"]

## 調整用の係数（シミュの --tune=名前:値 で上書きして比べる）。
##   me_face：並びを決める見積もりで「相手は自分の顔を優先して殴る」と悲観する倍率
##   dead：相手が脱落していることの価値　hp：自分の体力の重み　foe_hp：相手の体力を削る価値の倍率
static var K := {"me_face": 1.6, "dead": 14.0, "hp": 1.0, "foe_hp": 1.0, "open": 0.0}

var pid := 0
var style_id := "steady"
var style: Dictionary = STYLES["steady"]
var rng: Rng
var grudge: Dictionary = {}      # 相手の席 -> 重み（顔を殴られると増え、自分の手番ごとに薄れる）
var mood := ""                   # 画面用：いま選んだ手の狙い（"crown" 王冠を取る／"kill" とどめ／"revenge" 仕返し／"guard" 王冠を守る）
var _queue: Array = []
var _arranged := -1
var _seen_turn := -1


func _init(seat: int = 0, style_name: String = "steady", seed_value: int = 1) -> void:
	pid = seat
	style_id = style_name if STYLES.has(style_name) else "steady"
	style = STYLES[style_id]
	rng = Rng.new(seed_value * 31 + seat * 977 + 5)


## 顔を殴られたことを覚える（画面や試合の進行役が、起きた出来事を渡す）。
func notice(events: Array) -> void:
	for e in events:
		if String(e.k) == "hit" and int(e.aim) == Game.F(pid) and int(e.by) >= 0 and int(e.by) != pid:
			grudge[int(e.by)] = minf(0.8, float(grudge.get(int(e.by), 0.0)) + 0.1 * int(e.n))


## いまの盤面で次に出す操作を1つ返す。
func next(g: Game) -> Dictionary:
	mood = ""
	if g.over or g.turn != pid:
		return {"k": "end"}
	if _seen_turn != g.turns_taken:
		_seen_turn = g.turns_taken
		_queue.clear()
		for q in grudge.keys():
			grudge[q] = float(grudge[q]) * 0.6
	while not _queue.is_empty():
		var c: Dictionary = _queue.pop_front()
		if String(c.k) == "end" or (String(c.k) == "mv" and g.can_move(int(c.u), bool(c.front))):
			return c
	if _arranged == g.turns_taken:
		return {"k": "end"}
	var base := eval(g)
	var best_s := base + 0.05
	var best: Dictionary = {}
	for seq in _candidates(g):
		var s := _try(g, seq) + rng.unit() * 0.02
		if s > best_s:
			best_s = s
			best = seq[0]
	for q in _breach_targets(g):
		var r := _breach(g, q)
		if not r.is_empty() and float(r.score) > best_s:
			best_s = r.score
			best = r.cmd
	if not best.is_empty():
		_set_mood(g, best)
		return best
	# もう良い手が無い：並びを決めて手番を終える
	_arranged = g.turns_taken
	_queue = _arrange(g)
	_queue.append({"k": "end"})
	if g.crown == pid and not _queue.is_empty() and String(_queue[0].k) == "mv":
		mood = "guard"
	return _queue.pop_front()


func _set_mood(g: Game, c: Dictionary) -> void:
	if String(c.k) != "atk":
		return
	var pv := g.preview(int(c.u), int(c.aim))
	var q := g.owner_of(int(c.aim))
	if pv.lethal:
		mood = "kill"
	elif pv.steal:
		mood = "crown"
	elif int(c.aim) < 0 and float(grudge.get(q, 0.0)) >= 0.3:
		mood = "revenge"


# =====================================================================
# 手の候補
# =====================================================================
## 候補は操作の列（1つか2つ）。評価は列を全部やったあとの盤面で行い、選ばれたら先頭だけを返す。
func _candidates(g: Game) -> Array:
	var out: Array = []
	var p: Dictionary = g.players[pid]
	var hand: Array = p.hand
	var coin := hand.find(Cards.COIN)
	for i in hand.size():
		if i == coin or not g.affordable(i):
			continue
		for c in _plays(g, i):
			out.append([c])
	for u in p.board:
		for t in g.attack_targets(u):
			out.append([{"k": "atk", "u": u, "aim": t}])
	# コイン：ちょうど1マナ足りない札があるときだけ、「コイン→その札」をひとまとまりで試す
	if coin >= 0:
		var h: Game = g.clone()
		h.apply({"k": "play", "i": coin})
		var hh: Array = h.players[pid].hand
		for i in hh.size():
			if int(Cards.get_card(hh[i]).cost) == int(p.mana) + 1 and h.affordable(i):
				for c in _plays(h, i):
					out.append([{"k": "play", "i": coin}, c])
	return out


func _plays(g: Game, i: int) -> Array:
	var c: Dictionary = Cards.get_card(g.players[pid].hand[i])
	var front := _likes_front(c)
	var aims := g.play_aims(i)
	if aims.is_empty():
		return [{"k": "play", "i": i, "aim": 0, "front": front}]
	var out: Array = []
	for a in aims:
		out.append({"k": "play", "i": i, "aim": a, "front": front})
	return out


## 列を試した後の評価。呪文と突撃の手下は「そのあとの一撃」まで見る（この手番だけの付与は殴って初めて得になる）。
func _try(g: Game, seq: Array) -> float:
	var h: Game = g.clone()
	h.rng = Rng.mix(h.rng + 7919)
	for c in seq:
		if not h.apply(c):
			return -INF
	var s := eval(h)
	var last: Dictionary = seq[-1]
	if String(last.k) == "play" and not h.over and h.turn == pid:
		var best := s
		for u in h.players[pid].board:
			for t in h.attack_targets(u):
				var h2: Game = h.clone()
				h2.apply({"k": "atk", "u": u, "aim": t})
				best = maxf(best, eval(h2) - 0.3)
		s = best
	return s


func _likes_front(c: Dictionary) -> bool:
	var kw: Array = c.kw
	if kw.has("snipe") or c.has("aura") or (c.has("on") and int(c.hp) <= 4 and not kw.has("guard")):
		return false
	return kw.has("guard") or kw.has("armor") or kw.has("poison") or int(c.hp) >= 4


# =====================================================================
# 前の列を崩して顔へ
# =====================================================================
func _breach_targets(g: Game) -> Array:
	var out: Array = []
	var power := 0
	for u in g.players[pid].board:
		if g.can_attack(u):
			power += g.atk_of(g.minions[u]) * g.attacks_left(g.minions[u])
	if power <= 0:
		return out
	if g.crown >= 0 and g.crown != pid:
		out.append(g.crown)
	for q in g.opponents(pid):
		if out.has(q):
			continue
		var o: Dictionary = g.players[q]
		if int(o.hp) <= power or (g.crown < 0 and not g.crown_locked()):
			out.append(q)
	return out


## q の前の列を崩して顔へ通す手順を写しで最後までやり、終わりの評価と最初の一手を返す。
func _breach(g: Game, q: int) -> Dictionary:
	var h: Game = g.clone()
	h.rng = Rng.mix(h.rng + 7919)
	var first: Dictionary = {}
	for _i in 16:
		if h.over or h.turn != pid or not h.players[q].alive:
			break
		var best: Dictionary = {}
		var best_s := -INF
		for u in h.players[pid].board:
			for t in h.attack_targets(u):
				if h.owner_of(t) != q:
					continue
				var pv := h.preview(u, t)
				var a: Dictionary = h.minions[u]
				var s := 0.0
				if t < 0:
					s = 100.0 + float(pv.dmg)
				else:
					s = (50.0 if pv.kills else (8.0 if pv.t_armor else 0.0)) + float(pv.pierce) * 3.0
					s -= (mval(h, a) if pv.dies else 0.0) * 0.5 + float(h.atk_of(a)) * 0.2
				if s > best_s:
					best_s = s
					best = {"k": "atk", "u": u, "aim": t}
		if best.is_empty():
			break
		h.apply(best)
		if first.is_empty():
			first = best
	if first.is_empty():
		return {}
	return {"score": eval(h), "cmd": first}


# =====================================================================
# 前と後ろの並び
# =====================================================================
func _arrange(g: Game) -> Array:
	var mine: Array = g.players[pid].board
	if mine.is_empty():
		return []
	var cur := {}
	var all_back := {}
	var all_front := {}
	var walls := {}
	var one := {}
	var best_wall := -1
	var best_wall_s := -INF
	for u in mine:
		var m: Dictionary = g.minions[u]
		cur[u] = bool(m.front)
		all_back[u] = false
		all_front[u] = true
		var w := _wall_score(g, m)
		walls[u] = w > 0.0
		one[u] = false
		if w > best_wall_s:
			best_wall_s = w
			best_wall = u
	one[best_wall] = true
	var cands: Array = [cur]
	for c in [walls, all_back, one, all_front]:
		if not cands.has(c):
			cands.append(c)
	var best: Dictionary = cur
	var best_s := -INF
	for c in cands:
		var h: Game = g.clone()
		var moves := 0
		for u in mine:
			if bool(c[u]) != bool(cur[u]):
				h.apply({"k": "mv", "u": u, "front": c[u]})
				moves += 1
		var s := _rollout(h) - 0.01 * moves
		if s > best_s:
			best_s = s
			best = c
	var out: Array = []
	for u in mine:
		if bool(best[u]) != bool(cur[u]):
			out.append({"k": "mv", "u": u, "front": best[u]})
	return out


## 壁に向くか（正なら前へ）。守護・鎧・猛毒・先制・体力の多い手下は前、狙撃や脆い大事な手下は後ろ。
func _wall_score(g: Game, m: Dictionary) -> float:
	var c: Dictionary = Cards.get_card(m.card)
	var s := float(m.hp) * 0.6 - 2.2
	if g.has_kw(m, "guard"):
		s += 2.5
	if g.armor_up(m):
		s += 1.5
	if g.has_kw(m, "poison"):
		s += 2.0
	if g.has_kw(m, "first"):
		s += 0.8
	if g.has_kw(m, "snipe"):
		s -= 2.0
	if c.has("aura") or c.has("on"):
		s -= 1.5
	return s


## 手番を終え、次の自分の手番が来るまで相手に殴らせてみて、そのときの評価を返す。
func _rollout(h: Game) -> float:
	h.rng = Rng.mix(h.rng + 104729)
	h.apply({"k": "end"})
	var guard := 0
	while not h.over and h.turn != pid and h.players[pid].alive and guard < 8:
		guard += 1
		_cheap_turn(h)
		h.apply({"k": "end"})
	return eval(h)


## 相手の手番の見積もり：札は出さず、得な攻撃だけを順にやる。
func _cheap_turn(h: Game) -> void:
	var q := h.turn
	for _i in 16:
		if h.over or h.turn != q:
			return
		var best: Dictionary = {}
		var best_s := 0.0
		for u in h.players[q].board:
			for t in h.attack_targets(u):
				var s := _cheap_score(h, q, u, t)
				if s > best_s:
					best_s = s
					best = {"k": "atk", "u": u, "aim": t}
		if best.is_empty():
			return
		h.apply(best)


func _cheap_score(h: Game, q: int, u: int, t: int) -> float:
	var pv := h.preview(u, t)
	var prize := 12.0 + 10.0 * int(h.players[q].glory)
	var s := 0.0
	if t < 0:
		s = 0.35 * float(pv.dmg)
		if h.crown == Game.pid_of(t):
			s += 2.0
		if Game.pid_of(t) == pid:
			s *= float(K.me_face)
	else:
		if pv.kills:
			s += 0.9 * mval(h, h.minions[t]) + 0.5
		elif pv.t_armor:
			s += 1.0
		else:
			s += 0.15 * float(pv.dmg)
		if pv.dies:
			s -= mval(h, h.minions[u])
		s += 0.35 * float(pv.pierce)
	if pv.steal:
		s += prize
	if pv.lethal:
		s += 40.0
	return s


# =====================================================================
# 盤面の評価（自分から見た良さ）
# =====================================================================
func eval(g: Game) -> float:
	if g.over:
		return 1e6 if g.winner == pid else -1e6
	var me: Dictionary = g.players[pid]
	if not me.alive:
		return -1e6
	var goal := int(g.cfg.glory_to_win)
	var s: float = float(style.self_hp) * float(K.hp) * _hp_value(int(me.hp))
	for cid in me.hand:
		s += 0.3 if cid == Cards.COIN else 0.9
	for u in me.board:
		s += float(style.board) * mval(g, g.minions[u])
	s += 16.0 * int(me.glory)
	if g.crown == pid:
		s += float(style.crown) * (7.0 + (26.0 if int(me.glory) >= goal - 1 else 9.0 * int(me.glory)))
	for o in g.players:
		var q: int = o.id
		if q == pid:
			continue
		if not o.alive:
			s += float(K.dead)
			continue
		var w := 1.0 + 0.35 * int(o.glory) + float(grudge.get(q, 0.0))
		if g.crown == q:
			w += 0.5 + 0.4 * int(o.glory)
		s -= float(style.foe_hp) * float(K.foe_hp) * w * float(o.hp)
		var bw := 0.78 * (0.75 + 0.25 * w)
		for u in o.board:
			s -= bw * mval(g, g.minions[u])
		s -= 0.25 * w * (o.hand as Array).size()
		s -= 15.0 * int(o.glory)
		if g.crown == q:
			s -= float(style.crown) * (8.0 + (34.0 if int(o.glory) >= goal - 1 else 10.0 * int(o.glory)))
		if (o.truce as Array).has(pid):
			s += 1.2 + (3.0 if g.crown == pid else 0.0)
	return s


## 自分の体力の価値：少ないほど1点が重い。
static func _hp_value(hp: int) -> float:
	var v := 0.0
	v += 1.7 * mini(hp, 8)
	if hp > 8:
		v += 1.15 * (mini(hp, 15) - 8)
	if hp > 15:
		v += 0.75 * (hp - 15)
	return v


## 手下1体の価値（この手番だけの付与は数えない）。
func mval(g: Game, m: Dictionary) -> float:
	var a: float = float(g.atk_of(m) - int(m.tatk))
	var kw: Array = m.kw
	var v: float = 0.9 * a + 0.75 * float(m.hp) + 0.6
	if kw.has("armor") and bool(m.armor):
		v += 1.6 + 0.3 * a
	if kw.has("poison") and a > 0.0:
		v += 1.8
	if kw.has("first"):
		v += 0.5 + 0.25 * a
	if kw.has("guard"):
		v += 0.6
	if kw.has("snipe"):
		v += 0.6 + 0.2 * a
	if kw.has("frenzy"):
		v += 0.55 * a
	if kw.has("pierce"):
		v += 0.15 * a
	if kw.has("regicide"):
		v += 0.5
	var c: Dictionary = Cards.get_card(m.card)
	if c.has("on") or c.has("aura"):
		v += 1.2
	if m.card == "ch10":
		v += 2.5
	if int(m.incited_by) >= 0:
		v -= 0.3 + 0.35 * a
	return v
