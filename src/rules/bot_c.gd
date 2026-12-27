extends RefCounted
## ルールC（黄金の卓）のボット。作りはルールBのボット（bot_b.gd）と同じ：
## ・手番：写した盤面で操作を1つ（札は続きの攻撃まで、攻撃は「何体かで同じ顔を押す」通しも）試し、評価が一番上がるものを選ぶ。
##   攻撃を試すときは、守る側のブロックも「守る側にとって一番よい返事」で先読みする。
##   ゴールドを増やす札（小銭・古の王冠・貢ぎ物）は、「そのあとコスト2を出す」ところまで続けて試す。
## ・攻撃されたとき：通す／どれかでブロック／手動の罠を開く、を同じ評価で比べる。
## 写しは clone_for(自分) で作るので、ほかの人の伏せた罠の中身は知らない。乱数は自分の rng だけ。

const GameC = preload("game_c.gd")
const Cards = preload("cards.gd")
const Rng = preload("rng.gd")

## 性格：hold＝レガリアを「持っているだけ」の価値（次の手番の1枚と1ゴールドを含む）、risk＝殴られる見込みをどれだけ重く見るか。
const STYLES := {
	"steady": {"name": "手堅い", "hold": 5.0, "risk": 1.15},
	"aggro": {"name": "攻める", "hold": 6.5, "risk": 0.85},
	"crown": {"name": "レガリア狙い", "hold": 8.5, "risk": 1.0},
}
const STYLE_IDS := ["steady", "aggro", "crown"]

## 調整用の係数（シミュの --tune=名前:値 で上書きして比べる）。
## deny＝ほかの人がレガリアを持っていること自体の損（持ち主は毎手番1枚と1ゴールド多い）。自分が持ち続けられなくても、奪って崩す理由になる。
static var K := {"kill": 34.0, "low": 13.0, "threat": 1.0, "unit": 0.62, "foe_unit": 0.34, "card": 0.9, "trap": 2.3, "deny": 0.0}

## プール08だけの生還・待ちすぎの係数。既存のKとプール06の評価は変えない。
const H := {"gold": 2.0, "draw": 2.0, "buff": 1.0, "tough": 1.5,
	"random_hit": 1.0, "sweep_each": 1.0, "sweep_cap": 5.0, "double": 2.0,
	"flag": 1.0, "store": 2.0, "story": 2.0, "heal": 1.0, "seal": 2.0, "departure": 4.0,
	"safe": 0.95, "clean_kill": 0.25, "trade": 0.5, "two_hits": 0.75,
	"idle_each": 0.8, "idle_cap": 4.0, "idle_start": 2}

## プール07だけ。手札のアンタップする札までの短い通しと、タップで開く道を数える。
const G := {"wall_atk": 0.05, "wall_hp": 0.05, "exposed": 0.15,
	"slumber_atk": 0.16, "slumber_hp": 0.16, "tree": 8.0, "dragon": 9.0,
	"face_hit": 0.9, "face_dmg": 0.25, "kill": 1.2, "crown_open": 8.0,
	"idle_each": 0.8, "idle_cap": 4.0, "idle_start": 2, "wake_choices": 2,
	"old_tired": 0.8, "old_tired_atk": 0.08, "old_slumber": 0.55,
	"risk_trade": 0.5, "risk_clean": 0.75, "tough_hp": 1.5}
var _g_game: WeakRef
var _g_enabled := false
var _g_turn := -1
var _g_idle := 0
var _g_attacked := false
var _g_ready := false
var _g_ended := false
var _i_game: WeakRef
var _i_enabled := false
## プール09だけ。宣言の既知の損は実エンジンの写しで解決し、隠れた罠は枚数だけ。
const I := {"trap": 0.6, "face_hit": 1.0, "face_dmg": 0.35, "crown_open": 4.0,
	"kill": 1.2, "unlock": 0.8, "unlock_each": 0.3, "permanent_decoy": 1.4,
	"exposed": 0.15, "risk_trade": 0.5, "risk_clean": 0.75,
	"idle_each": 0.8, "idle_cap": 4.0, "idle_start": 2, "bounce": 0.9, "small_first": 0.08}
var _i_turn := -1
var _i_idle := 0
var _i_attacked := false
var _i_ready := false
var _i_ended := false

# エンジンへは書き込まない。弱参照で試合の切替も検出し、手番ごとの二重計上を防ぐ。
var _h_game: WeakRef
var _h_enabled := false
var _h_turn := -1
var _h_idle := 0
var _h_attacked := false
var _h_ready := false
var _h_ended := false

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
func next(g) -> Dictionary:
	mood = ""
	if g.over or not bool(g.players[pid].alive) or g.actor() != pid:
		return {"k": "end"}
	_h_observe(g)
	_g_observe(g)
	_i_observe(g)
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
		_h_chosen({"k": "end"})
		_g_chosen({"k": "end"})
		_i_chosen({"k": "end"})
		return {"k": "end"}
	_h_chosen(best)
	_g_chosen(best)
	_i_chosen(best)
	_set_mood(g, best)
	return best


## 攻撃されたときの返事。
func respond(g) -> Dictionary:
	var best: Dictionary = {"k": "pass"}
	var best_s := -INF
	for opt in _responses(g, pid, true):
		var h = g.clone_for(pid)
		if not h.apply(opt):
			continue
		var s: float = eval(h, pid) + rng.unit() * 0.02
		# 手動の罠は取っておく価値がある（少しだけ渋る）
		if String(opt.k) == "trap":
			s -= 0.6
			# 開けたあともまだ返事が要る（戦闘中の罠：このあと殴り合うユニットに+2/+2 など）なら、続きのブロック／通すまで見る
			if not h.over and not h.pend.is_empty() and int(h.actor()) == pid:
				var follow := -INF
				for opt2 in _responses(h, pid, false):
					var h2 = h.clone_for(pid)
					if h2.apply(opt2):
						follow = maxf(follow, eval(h2, pid))
				if follow > -INF:
					s = follow + rng.unit() * 0.02 - 0.6
		if s > best_s:
			best_s = s
			best = opt
	return best


func _set_mood(g, c: Dictionary) -> void:
	if String(c.k) != "atk":
		return
	var pv: Dictionary = g.preview(int(c.u), int(c.aim))
	if pv.lethal:
		mood = "kill"
	elif pv.steal:
		mood = "crown"


# =====================================================================
# 候補
# =====================================================================
func _statkey(g, m: Dictionary) -> String:
	var key := "%d/%d/%s/%s" % [g.atk_of(m), int(m.hp), str(g.kws_of(m)), str(g.tough_up(m))]
	if String(m.card).begins_with("g"):
		key += str([m.card, m.get("tired", false), m.get("skip_wake", false), m.get("unblockable", false), m.get("wake_once", false)])
	if String(m.card).begins_with("h"):
		key += str([m.card, m.get("return_safe", false), m.get("calm_by", []), m.get("departure", [])])
	if String(m.card).begins_with("i"):
		key += str([m.card, m.get("tired", false), m.get("lasting_kw", []), m.get("feign_by", []), m.get("death_once", false)])
	return key


## 守る側 d の返事の候補。with_traps＝手動の罠も入れる（自分の返事のときだけ。相手の罠は見えない）。
func _responses(g, d: int, with_traps: bool) -> Array:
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


func _ready_units(g) -> Array:
	var out: Array = []
	for u in g.players[pid].board:
		if g.can_attack(u):
			out.append(u)
	return out


## 攻撃の候補（操作の列）。顔への1本ずつ・狩猟の名指し・何体かで同じ顔を押す通し。
func _attack_seqs(g, face_only: bool = false) -> Array:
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
			if face_only and t > 0:
				continue
			if t > 0:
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
			if bool(g.players[q].safe):
				continue
			for ord in [asc, desc]:
				var seq: Array = []
				for u in ord:
					seq.append({"k": "atk", "u": u, "aim": GameC.F(q)})
				out.append(seq)
	return out


## 対象の候補（同じ数字・同じ持ち主のユニットは1つにまとめる）。
func _aim_list(g, aims: Array) -> Array:
	var out: Array = []
	var seen_t := {}
	for a in aims:
		if a > 0:
			var tk := "%d:%s" % [int(g.minions[a].owner), _statkey(g, g.minions[a])]
			if seen_t.has(tk):
				continue
			seen_t[tk] = true
		out.append(a)
	return out


## いま出すとゴールドが増える札なら、その量（増えなければ 0）。
func _gold_gain(g, c: Dictionary) -> int:
	var n := 0
	if String(c.kind) != "s":
		return 0
	for e in c.get("play", []):
		if String(e.do) == "gold":
			var cond := String(e.get("if", ""))
			if cond == "" or (cond == "crowned" and g.crown == pid) or (cond == "uncrowned" and g.crown != pid) or (cond == "unit_hit" and bool(g.players[pid].get("unit_hit", false))):
				n += int(e.n)
			elif String(c.get("pool", "")) == "i" and cond == "death_this_turn" and g.death_this_turn:
				n += int(e.n)
	return n


func _play_seqs(g) -> Array:
	var out: Array = []
	var hand: Array = g.players[pid].hand
	var gold: int = g.players[pid].gold
	var seen := {}
	for i in hand.size():
		if seen.has(hand[i]) or not g.affordable(i):
			continue
		seen[hand[i]] = true
		var c: Dictionary = Cards.get_card(hand[i])
		var aims: Array = g.play_aims(i)
		if aims.is_empty():
			out.append([{"k": "play", "i": i, "aim": 0}])
		else:
			for a in _aim_list(g, aims):
				out.append([{"k": "play", "i": i, "aim": a}])
		# ゴールドを増やす札：そのあと、いまは届かない札を出すところまで試す
		var gain := _gold_gain(g, c)
		if gain <= 0:
			continue
		var seen2 := {}
		for j in hand.size():
			if j == i or seen2.has(hand[j]):
				continue
			var c2: Dictionary = Cards.get_card(hand[j])
			var cost2: int = c2.cost
			if cost2 <= gold - int(c.cost) or cost2 > gold - int(c.cost) + gain:
				continue
			seen2[hand[j]] = true
			var j2 := j - 1 if j > i else j
			var aims2: Array = g.aims(pid, String(c2.aim))
			var first_aims: Array = _aim_list(g, aims) if String(c.get("pool", "")) == "g" and not aims.is_empty() else [0]
			for first_aim in first_aims:
				if aims2.is_empty():
					out.append([{"k": "play", "i": i, "aim": first_aim}, {"k": "play", "i": j2, "aim": 0}])
				else:
					var list := _aim_list(g, aims2)
					for k in mini(3, list.size()):
						out.append([{"k": "play", "i": i, "aim": first_aim}, {"k": "play", "i": j2, "aim": list[k]}])
	return out


func _candidates(g) -> Array:
	return _play_seqs(g) + _attack_seqs(g)


## 操作の列を写しで進める（攻撃の返事は守る側の最善を先読み）。途中で通らなくなったらそこで止める。
func _run_seq(h, seq: Array) -> bool:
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
func _predict(h) -> Dictionary:
	var d: int = h.pend.def
	var opts := _responses(h, d, false)
	if opts.size() == 1:
		return opts[0]
	var best: Dictionary = opts[0]
	var best_s := -INF
	for opt in opts:
		var h2 = h.clone()
		h2.apply(opt)
		var s: float = eval(h2, d)
		if s > best_s:
			best_s = s
			best = opt
	return best


func _try(g, seq: Array) -> float:
	var first: Dictionary = seq[0]
	# 札は、そのあとの攻撃まで見る（この手番だけの付与・突撃・ブロックできない、は殴って初めて得になる）。
	# 数字だけのユニット（突撃でない）は攻撃を変えないので見ない。
	var follow := false
	var pool_h := false
	var pool_g := false
	var pool_i := false
	if String(first.k) == "play":
		var c: Dictionary = Cards.get_card(g.players[pid].hand[int(first.i)])
		pool_g = String(c.get("pool", "")) == "g"
		pool_h = String(c.get("pool", "")) == "h"
		pool_i = String(c.get("pool", "")) == "i"
		follow = String(c.kind) != "m" or c.has("play") or c.has("aura") or (c.kw as Array).has("charge") or seq.size() > 1
	elif String(first.k) == "atk" and int(first.aim) > 0 and seq.size() == 1:
		# 狩猟の名指しは、壁をどかしてから別のユニットで顔を通すところまで見る
		follow = true
		pool_h = String(g.minions[int(first.u)].card).begins_with("h")
		pool_g = String(g.minions[int(first.u)].card).begins_with("g")
		if pool_g:
			follow = false
		pool_i = String(g.minions[int(first.u)].card).begins_with("i")
		if pool_i:
			follow = false
	var h = g.clone_for(pid)
	if not _run_seq(h, seq):
		return -INF
	var tax := _i_trap_risk(g, seq) if _i_enabled else 0.0
	var s := _i_score(g, h, first, String(first.k) == "atk") - tax if _i_enabled else (_g_score(g, h, first, String(first.k) == "atk") if _g_enabled else _h_score(g, h, first, String(first.k) == "atk"))
	if follow and not h.over and h.turn == pid and h.pend.is_empty():
		# プール08はタップした駒への候補が多い。二段目は顔への通しに絞る（最初の一手は全対象を見る）。
		for seq2 in (_i_follow_seqs(h) if pool_i else (_g_follow_seqs(h) if pool_g else _attack_seqs(h, pool_h))):
			var h2 = h.clone()
			if _run_seq(h2, seq2):
				s = maxf(s, (_i_score(g, h2, first, true) - tax - _i_trap_risk(h, seq2) if _i_enabled else (_g_score(g, h2, first, true) if _g_enabled else _h_score(g, h2, first, true))) - 0.05)
	if _g_enabled and String(first.k) == "atk" and not h.over and h.turn == pid:
		# 攻撃→アンタップする。札を先に使って守りの回復を無駄にすることを避ける。
		for wake in _g_wake_seqs(h):
			var h2 = h.clone()
			if _run_seq(h2, wake):
				s = maxf(s, _g_score(g, h2, first, true) - 0.05)
	return s


## プール07：札のあとは最高攻撃の1体で各相手を攻撃して比べる。最初の一手は全対象を残す。
## 警戒で壁が多い卓では、全ての攻撃先×全ての二手目×全ブロックの掛け算を避ける。
func _g_follow_seqs(g) -> Array:
	var ready := _ready_units(g)
	if ready.is_empty():
		return []
	ready.sort_custom(func(a, b): return g.atk_of(g.minions[a]) > g.atk_of(g.minions[b]))
	var out: Array = []
	for q in g.opponents(pid):
		if bool(g.players[q].safe):
			continue
		var aim := GameC.F(q)
		out.append([{"k": "atk", "u": ready[0], "aim": aim}])
	return out


# =====================================================================
# 盤面の評価（who から見た良さ）
# =====================================================================
static func _close(l: float, l0: float) -> float:
	var x := clampf((l0 - l) / l0, 0.0, 1.0)
	return x * x


func eval_end(g) -> float:
	var end_state = _g_end_wakes(g) if _g_enabled and not g.over else g
	var s: float = eval(end_state, pid)
	if _h_enabled and not g.over:
		s += _h_future(g)
	if _g_enabled and not g.over:
		s += _g_future(end_state)
	if _i_enabled and not g.over:
		s += _i_future(g)
	if not g.over and g.turn == pid and bool(g.cfg.unspent_draw) and int(g.players[pid].spent) == 0:
		s += float(K.card)
	return s


func eval(g, who: int) -> float:
	if g.over:
		return 1e6 if g.winner == who else -1e6
	var me: Dictionary = g.players[who]
	if not bool(me.alive):
		return -1e6
	var l0 := float(g.cfg.hp)
	var s := float(me.hp)
	for u in me.board:
		s += float(K.unit) * mval(g, g.minions[u])
	s += float(K.trap) * (me.traps as Array).size()
	s += float(K.card) * (me.hand as Array).size()
	s -= 0.08 * (me.deck as Array).size()   # 引くだけの札（貢ぎ物など）も、山札が進むぶん少し得
	s += 1.2 * float(me.next_gold)
	var min_other := 1e9
	for o in g.players:
		if not bool(o.alive):
			continue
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
	if bool(g.cfg.get("last_standing", false)):
		# 勝利条件「最後の1人」：相手を減らすほど良い。レガリアはゴールドと引く特典の価値だけ
		for o in g.players:
			if bool(o.alive) and o.id != who:
				s -= float(K.kill) * 2.0 + 0.6 * float(o.hp)
		if g.crown == who:
			s += float(style.hold) * 0.5 * keep
		s -= float(K.low) * _close(float(me.hp), l0)
		s -= float(K.threat) * float(style.risk) * float(th.dmg)
		s -= 500.0 * float(th.lethal)
		return s
	if g.crown == who:
		s += (float(style.hold) + float(K.kill) * _close(min_other, l0)) * keep + _seal_value(g, who) * (0.5 + 0.5 * keep)
	elif g.crown >= 0:
		s -= 0.5 * (float(K.kill) * _close(min_other, l0) + _seal_value(g, g.crown)) + float(K.deny) * float(style.hold)
	s -= float(K.low) * _close(float(me.hp), l0)
	s -= float(K.threat) * float(style.risk) * float(th.dmg)
	s -= 500.0 * float(th.lethal)
	return s


## 刻印が持ち主 holder にもたらす価値。
func _seal_value(g, holder: int) -> float:
	var v: float = 0.5 * g.seals.size()   # 刻印が増えるほど、持つ価値も上がる
	for cid in g.seals:
		match String(Cards.get_card(cid).get("seal", "")):
			"sword":
				v += 0.8 * (g.players[holder].board as Array).size()
			"harvest":
				v += 1.6
			"shield":
				v += 1.0
			"thorn":
				v -= 2.5
			"tax":
				v += 2.0 + 0.5 * g.players.size()
			"gold":
				v += 2.5
			"return":
				v += 1.2
			"flag":
				v += 1.5
			"vigil":
				v += 1.5 + 0.2 * (g.players[holder].board as Array).size()
			"sleep":
				v -= 1.2
			"raid":
				v += 1.2
			"hunt":
				v += 0.8 + 0.25 * (g.players[holder].board as Array).size()
			"rat":
				v += 1.4 if (g.players[holder].board as Array).size() < g.board_limit() else 0.2
			"bait":
				v -= 1.0
	return v


## ユニット1体の価値（この手番だけの付与は数えない）。
func mval(g, m: Dictionary) -> float:
	var a := float(g.atk_of(m) - int(m.tatk))
	var kw: Array = g.kws_of(m)
	var v := 0.9 * a + 0.75 * float(m.hp) + 0.6 + float(m.tv)
	if kw.has("poison") and a > 0.0:
		v += 1.8
	if kw.has("stealth"):
		v += 1.6 + 0.3 * a
	if kw.has("tough") and not bool(m.tough_used):
		v += 1.2 + 0.2 * a
	if kw.has("hunt"):
		v += 0.7 + 0.25 * a
	if kw.has("twin"):
		v += 0.5 * a
	if kw.has("pierce"):
		v += 0.5 + 0.2 * a
	if kw.has("lurk"):
		v += 0.8 + 0.2 * a
	if bool(m.get("no_block", false)):
		v -= 1.0
	if not (m.get("calm_by", []) as Array).is_empty():
		v -= 1.5
	if bool(m.get("return_safe", false)):
		v += 0.7
	if bool(m.get("tired", false)) and Cards.get_card(m.card).get("on", {}).has("return"):
		v += 0.4
	if bool(g.cfg.tired_combat) and kw.has("vigil") and not String(m.card).begins_with("g"):
		v += 1.2 + 0.15 * a
	if String(m.card).begins_with("g"):
		if kw.has("vigil"):
			v += 1.2 + 0.15 * a
		if kw.has("first"):
			v += 1.0 + 0.2 * a
		if bool(m.get("tired", false)):
			v -= 0.8 + 0.08 * a
			if kw.has("slumber"):
				v *= 0.55
			if bool(m.get("skip_wake", false)):
				v -= 0.6
	if String(m.card).begins_with("i"):
		if kw.has("decoy") and bool(m.get("tired", false)):
			v += 0.4 * maxi(0, (g.players[m.owner].board as Array).size() - 1)
		if bool(m.get("tired", false)):
			v -= 0.5
		if bool(m.get("token", false)):
			v -= 0.2 # 死亡・回収で札を増やす駒ではない。
	return v


# =====================================================================
# プール09：囮で味方を守り、宣言の損を読んで顔と有利な獲物を選ぶ
# =====================================================================
func _i_observe(g) -> void:
	if _i_game == null or _i_game.get_ref() != g or g.turns_taken < _i_turn:
		_i_game = weakref(g)
		_i_enabled = false
		_i_turn = -1
		_i_idle = 0
		if bool(g.cfg.tired_combat):
			var p: Dictionary = g.players[pid]
			for cid in (p.deck as Array) + (p.hand as Array):
				if String(cid).begins_with("i"):
					_i_enabled = true
			for u in p.board:
				if String(g.minions[u].card).begins_with("i"):
					_i_enabled = true
	if not _i_enabled or g.turn != pid or not g.pend.is_empty():
		return
	if _i_turn != g.turns_taken:
		_i_turn = g.turns_taken
		_i_attacked = false
		_i_ready = false
		_i_ended = false
	_i_ready = not _ready_units(g).is_empty()


func _i_chosen(c: Dictionary) -> void:
	if not _i_enabled:
		return
	if String(c.k) == "atk":
		_i_attacked = true
		_i_idle = 0
	elif String(c.k) == "end" and not _i_ended:
		_i_ended = true
		_i_idle = _i_idle + 1 if _i_ready and not _i_attacked else 0


## 罠の中身は見ない。顔・起きた駒への狩猟には、この不確実性の減点を付けない。
func _i_trap_risk(g, seq: Array) -> float:
	var loss := 0.0
	for c in seq:
		if String(c.k) == "atk" and int(c.aim) > 0 and g.minions.has(int(c.aim)):
			var m: Dictionary = g.minions[int(c.aim)]
			if bool(m.get("tired", false)):
				loss += float(I.trap) * (g.players[m.owner].traps as Array).size()
	return loss


func _i_decoys(g, who: int) -> Array:
	var out: Array = []
	for u in g.players[who].board:
		var m: Dictionary = g.minions[u]
		if bool(m.get("tired", false)) and g.has_kw(m, "decoy"):
			out.append(u)
	return out


## 戻ったかは公開された本文と手札枚数の増分だけで判定する。
func _i_bounced(before, after, m: Dictionary) -> bool:
	var q := int(m.owner)
	if (after.players[q].hand as Array).size() <= (before.players[q].hand as Array).size():
		return false
	var on: Dictionary = Cards.get_card(m.card).get("on", {})
	for e in (on.get("targeted", []) as Array) + (on.get("death", []) as Array):
		if String(e.do) == "return_hand":
			return true
	return false


## 次の手番までにタップした味方が失われる見込み。囮に隠れた駒は対象にならない。
func _i_future(g) -> float:
	var value := 0.0
	for u in g.players[pid].board:
		var m: Dictionary = g.minions[u]
		if not bool(m.get("tired", false)):
			continue
		# mvalの一律タップ減点に重ねず、実際に狙える駒だけの危険へ置き換える。
		value += float(K.unit) * 0.5
		if bool(m.get("no_recover", false)) and g.has_kw(m, "decoy"):
			value += float(I.permanent_decoy)
		if not g.attackable(m):
			continue
		var danger := 0.0
		for q in g.opponents(pid):
			for t in g.players[q].board:
				var enemy: Dictionary = g.minions[t]
				if g.atk_of(enemy) - int(enemy.tatk) <= 0:
					continue
				var pv := _i_exchange(g, t, u, true)
				if bool(pv.kills):
					danger = maxf(danger, float(I.risk_trade) if bool(pv.dies) else float(I.risk_clean))
		value -= float(I.exposed) * danger * mval(g, m)
	return value


## 公開中の宣言誘発＋殴り合いの小さな見積もり。実際の候補評価は_run_seqで全効果を解決する。
## ここでは写しや乱数を増やさず、前借りと次手番の被撃破に必要な生死だけを読む。
func _i_exchange(g, u: int, t: int, future: bool = false) -> Dictionary:
	var out := {"kills": false, "dies": false}
	var a: Dictionary = g.minions[u]
	var target: Dictionary = g.minions[t]
	var owner := int(target.owner)
	if bool(g.players[owner].get("poison_bait", false)):
		out.dies = true
		return out
	var hp := int(a.hp)
	var target_poison: bool = g.has_kw(target, "poison")
	var on: Dictionary = Cards.get_card(target.card).get("on", {})
	for e in on.get("targeted", []):
		if String(e.get("if", "")) == "crowned" and g.crown != owner:
			continue
		match String(e.do):
			"destroy":
				if String(e.to) == "attacker":
					out.dies = true
					return out
			"return_hand":
				if (g.players[owner].hand as Array).size() < g.hand_limit():
					return out
			"dmg":
				if String(e.to) == "attacker":
					hp -= g.unit_dmg(a, int(e.n))
			"combat_kw":
				target_poison = target_poison or String(e.kw) == "poison"
	for v in g.players[owner].board:
		for e in Cards.get_card(g.minions[v].card).get("on", {}).get("ally_targeted", []):
			if String(e.do) == "dmg" and String(e.to) == "attacker":
				hp -= g.unit_dmg(a, int(e.n))
	if hp <= 0:
		out.dies = true
		return out
	var hit: int = g.unit_dmg(target, maxi(0, g.atk_of(a) - (int(a.tatk) if future else 0)))
	var counter: int = g.unit_dmg(a, maxi(0, g.atk_of(target) - (int(target.tatk) if future else 0)))
	out.kills = hit > 0 and (hit >= int(target.hp) or g.has_kw(a, "poison")) and not g.tough_up(target)
	out.dies = counter > 0 and (counter >= hp or target_poison) and not g.tough_up(a)
	# 祟る亡者の死亡は相討ち。公開された死亡効果なので前借りでも無視しない。
	if bool(out.kills):
		for e in on.get("death", []):
			if String(e.do) == "destroy" and String(e.get("to", "")) == "killer":
				out.dies = true
	return out


## 猛毒・狩猟の付与とタップ化で、今手番に新しく倒せる相手の価値。
func _i_opening(g, ready: Array) -> float:
	var best := 0.0
	for q in g.opponents(pid):
		var killed := {}
		var value := 0.0
		for u in ready:
			if not g.minions.has(u) or not g.can_attack(u):
				continue
			var gain := 0.0
			var victim := 0
			for t in g.attack_targets(u):
				if t <= 0 or int(g.minions[t].owner) != q or killed.has(t):
					continue
				var pv := _i_exchange(g, u, t)
				if not bool(pv.kills):
					continue
				var net := float(K.foe_unit) * mval(g, g.minions[t]) - (float(K.unit) * mval(g, g.minions[u]) if bool(pv.dies) else 0.0)
				if net > 0.0 and net + float(I.kill) > gain:
					gain = net + float(I.kill)
					victim = t
			if victim > 0:
				killed[victim] = true
				value += gain
		best = maxf(best, value)
	return best


## 札の後は各相手につき顔1本と、最も得な撃破1本に絞る。毒を塗った小駒も候補に残す。
func _i_follow_seqs(g) -> Array:
	var ready := _ready_units(g)
	if ready.is_empty():
		return []
	ready.sort_custom(func(a, b): return g.atk_of(g.minions[a]) < g.atk_of(g.minions[b]))
	var out: Array = []
	for q in g.opponents(pid):
		if bool(g.players[q].safe):
			continue
		var face := GameC.F(q)
		var u: int = ready[0] if g.blockers_for(int(ready[0]), face).is_empty() else ready[-1]
		out.append([{"k": "atk", "u": u, "aim": face}])
		var best := 0.0
		var kill: Array = []
		for a in ready:
			for t in g.attack_targets(a):
				if t <= 0 or int(g.minions[t].owner) != q:
					continue
				var pv := _i_exchange(g, a, t)
				if bool(pv.kills):
					var net := float(K.foe_unit) * mval(g, g.minions[t]) - (float(K.unit) * mval(g, g.minions[a]) if bool(pv.dies) else 0.0)
					if net > best:
						best = net
						kill = [{"k": "atk", "u": a, "aim": t}]
		if not kill.is_empty():
			out.append(kill)
	return out


func _i_score(before, after, first: Dictionary, attacks: bool) -> float:
	if after.over:
		return eval_end(after)
	if String(first.k) == "atk" and not after.minions.has(int(first.u)):
		var cid: String = before.minions[int(first.u)].card
		var returned := (after.players[pid].hand as Array).count(cid) > (before.players[pid].hand as Array).count(cid)
		var gain := false
		for q in before.opponents(pid):
			if int(after.players[q].hp) < int(before.players[q].hp):
				gain = true
			for t in before.players[q].board:
				if not after.minions.has(t) and not _i_bounced(before, after, before.minions[t]):
					gain = true
		if not gain and not returned:
			return -INF
	var score := eval_end(after)
	if String(first.k) == "atk" and int(first.aim) < 0 and before.blockers_for(int(first.u), int(first.aim)).is_empty():
		var rats := 0
		var smallest: int = before.atk_of(before.minions[int(first.u)])
		for u in _ready_units(before):
			if bool(before.minions[u].get("token", false)):
				rats += 1
			smallest = mini(smallest, before.atk_of(before.minions[u]))
		if rats >= 2:
			score -= float(I.small_first) * (before.atk_of(before.minions[int(first.u)]) - smallest)
	if attacks and _i_idle >= int(I.idle_start):
		score += minf(float(I.idle_cap), float(I.idle_each) * _i_idle)
	for q in before.opponents(pid):
		var damage := maxi(0, int(before.players[q].hp) - int(after.players[q].hp))
		if damage > 0:
			score += float(I.face_dmg) * damage
			if attacks:
				score += float(I.face_hit)
				if after.crown == pid and before.crown != pid and before.would_steal(pid, q):
					score += float(I.crown_open)
		for t in before.players[q].board:
			if after.minions.has(t):
				continue
			var m: Dictionary = before.minions[t]
			# 相手の手札は枚数だけを読む。戻った先の札idは参照しない。
			var bounced := _i_bounced(before, after, m)
			if bounced:
				# 沼の灯の出し直しを、毎周の撃破と取り違えない。
				score -= float(I.bounce) * float(K.foe_unit) * mval(before, m)
			elif attacks:
				score += float(I.kill)
		if not _i_decoys(before, q).is_empty() and _i_decoys(after, q).is_empty():
			var behind := 0
			for t in after.players[q].board:
				if bool(after.minions[t].get("tired", false)) and after.attackable(after.minions[t]):
					behind += 1
			if behind > 0:
				score += float(I.unlock) + float(I.unlock_each) * behind
	if String(first.k) == "play":
		var ready := _ready_units(after)
		# 付与の前後で同じ残り駒だけ比べ、召喚やすでに行った攻撃を二重に数えない。
		if not ready.is_empty():
			score += maxf(0.0, _i_opening(after, ready) - _i_opening(before, ready))
	return score


## 次の自分の手番までに受けそうな攻撃の見積もり {dmg, steal, lethal}。
## 持ち主のあいだは「最初に通せる相手が1発通して奪う」。奪われたあとは矛先が外れる。
func threat(g, who: int) -> Dictionary:
	var me: Dictionary = g.players[who]
	if bool(me.safe):
		return {"dmg": 0.0, "steal": 0.0, "lethal": 0.0}
	var n: int = g.players.size()
	# 自分のブロックの力：[残り体力（不屈が残っていれば少し足す）, 忍びか, 猛毒か]
	var walls: Array = []
	for u in me.board:
		var m: Dictionary = g.minions[u]
		if (bool(m.noblock) and g.turn != who) or bool(m.get("tired", false)) or bool(m.get("no_block", false)) or not (m.get("calm_by", []) as Array).is_empty():
			continue
		walls.append([float(m.hp) + (1.5 if g.tough_up(m) else 0.0), g.has_kw(m, "stealth"), g.has_kw(m, "poison") and g.atk_of(m) > 0])
	var hold: int = g.crown
	var dmg := 0.0
	var steal := 0.0
	var lethal := 0.0
	var crowned_only := bool(g.cfg.crowned_finish)
	var turn_order: int = g.players[g.turn].order
	var shield: int = g.seal_count("shield")
	for step in range(1 if g.turn == who else 0, n):
		var o: int = (g.turn + step) % n
		if not bool(g.players[o].alive):
			continue
		if o == who:
			if step > 0:
				break
			continue
		# その人の手番が来る周に、レガリアがまだ固定されているか
		var rnd: int = g.round_no + (1 if turn_order + step >= n else 0)
		var locked: bool = bool(g.cfg.last_seat_regalia) and rnd <= int(g.cfg.crown_lock_round)
		var atks: Array = []   # [攻撃, 忍びか, 猛毒か]
		for u in g.players[o].board:
			var m2: Dictionary = g.minions[u]
			var a: int = g.atk_of(m2) - (int(m2.tatk) if o != g.turn else 0)
			if bool(m2.get("tired", false)) and (g.has_kw(m2, "slumber") or (bool(g.cfg.tired_combat) and (o == g.turn or bool(m2.get("skip_wake", false)) or bool(m2.get("no_recover", false))))):
				continue
			if a <= 0 or not (m2.get("calm_by", []) as Array).is_empty():
				continue
			var times: int = g.max_attacks(m2)
			if o == g.turn:
				if bool(m2.sick) and not g.has_kw(m2, "charge"):
					continue
				times = g.attacks_left(m2)
			for _k in times:
				atks.append([float(a), g.has_kw(m2, "stealth"), g.has_kw(m2, "poison"), g.has_kw(m2, "pierce")])
		if atks.is_empty():
			continue
		var w := 1.0
		if hold != who:
			var low := -1
			for p in g.players:
				if bool(p.alive) and p.id != hold and (low < 0 or int(p.hp) < int(g.players[low].hp)):
					low = p.id
			w = (1.0 if low == who else 0.3) if hold == o else 0.08
		var r := _through(atks, walls, w, float(shield) if hold == who else 0.0)
		var through: float = r[0]
		var hits: int = r[1]
		if hold == who:
			if through <= 0.0:
				continue
			if through >= float(me.hp) and not crowned_only:
				lethal = 1.0
			if locked:
				dmg += through
			else:
				dmg += through / float(maxi(1, hits))
				steal = 1.0
				hold = o
		else:
			dmg += w * through
			if through >= float(me.hp):
				if bool(g.cfg.get("last_standing", false)):
					lethal = maxf(lethal, maxf(w, 0.5))   # 最後の1人：誰に倒されても脱落
				elif hold == o:
					lethal = maxf(lethal, w)
				elif not crowned_only and w >= 0.3:
					lethal = maxf(lethal, 0.3)
	return {"dmg": dmg, "steal": steal, "lethal": lethal}


## 攻撃の列 atks を walls で受けたとき、顔に通る量と本数。受けたぶん walls の体力を w の割合で減らす。
## cut＝顔が受けるダメージから引く量（盾の刻印）。
func _through(atks: Array, walls: Array, w: float, cut: float) -> Array:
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
			var d := float(a[0]) - cut
			if d > 0.0:
				total += d
				hits += 1
			continue
		var left: float = float(walls[best][0])
		if a.size() > 3 and bool(a[3]):
			var spill := maxf(0.0, float(a[0]) - left - cut)
			if spill > 0.0:
				total += spill
				hits += 1
		walls[best][0] = left - w * (left if bool(a[2]) else float(a[0]))
	return [total, hits]


# =====================================================================
# プール08：攻撃した駒が、次の自分の手番へ帰ってくる価値
# =====================================================================
func _h_observe(g) -> void:
	if _h_game == null or _h_game.get_ref() != g or g.turns_taken < _h_turn:
		_h_game = weakref(g)
		_h_enabled = false
		_h_turn = -1
		_h_idle = 0
		if bool(g.cfg.tired_combat):
			var p: Dictionary = g.players[pid]
			for cid in (p.deck as Array) + (p.hand as Array):
				if String(Cards.get_card(cid).get("pool", "")) == "h":
					_h_enabled = true
					break
			if not _h_enabled:
				for u in p.board:
					if String(Cards.get_card(g.minions[u].card).get("pool", "")) == "h":
						_h_enabled = true
						break
	if not _h_enabled or g.turn != pid or not g.pend.is_empty():
		return
	if _h_turn != g.turns_taken:
		_h_turn = g.turns_taken
		_h_attacked = false
		_h_ready = false
		_h_ended = false
	_h_ready = not _ready_units(g).is_empty()


func _h_chosen(c: Dictionary) -> void:
	if not _h_enabled:
		return
	if String(c.k) == "atk":
		_h_attacked = true
		_h_idle = 0
	elif String(c.k) == "end" and not _h_ended:
		_h_ended = true
		_h_idle = _h_idle + 1 if _h_ready and not _h_attacked else 0


func _h_score(before, after, first: Dictionary, attacks: bool) -> float:
	if _h_enabled and not after.over and String(first.k) == "atk" and not after.minions.has(int(first.u)):
		# 顔も削れず敵も減らせない確実な討ち死にには、待った回数を足さない。
		# 続く一撃で倒す・顔を通す通しは、従来どおり候補に残す。
		var gain := false
		for q in before.opponents(pid):
			if int(after.players[q].hp) < int(before.players[q].hp):
				gain = true
			for u in before.players[q].board:
				if not after.minions.has(u):
					gain = true
		if not gain:
			return -INF
	var s := eval_end(after)
	if _h_enabled and attacks and _h_idle >= int(H.idle_start):
		s += minf(float(H.idle_cap), float(H.idle_each) * _h_idle)
	return s


func _h_future(g) -> float:
	var value := 0.0
	var once_available := true
	var hits := _h_enemy_hits(g)
	var doubled := false
	for u in g.players[pid].board:
		if bool(g.minions[u].get("return_double", false)):
			doubled = true
			break
	# 自然な生還と同じく場に出た順。蔵番・凱旋は最初の1体だけに載せる。
	for u in g.players[pid].board:
		var m: Dictionary = g.minions[u]
		if not bool(m.get("tired", false)):
			continue
		var own := 0.0
		for e in Cards.get_card(m.card).get("on", {}).get("return", []):
			match String(e.do):
				"gold": own += float(H.gold) * int(e.n)
				"draw": own += float(H.draw) * int(e.n)
				"buff": own += float(H.buff) * (int(e.get("atk", 0)) + int(e.get("hp", 0))) / 2.0
				"kw": own += float(H.tough) if String(e.kw) == "tough" else 0.0
				"dmg":
					if String(e.to) == "random_foe":
						own += float(H.random_hit)
					elif String(e.to) == "foes":
						var foes := 0
						for q in g.opponents(pid):
							foes += (g.players[q].board as Array).size()
						own += minf(float(H.sweep_cap), float(H.sweep_each) * foes)
		var v := own * (float(H.double) if doubled else 1.0)
		for ally in g.players[pid].board:
			match String(g.minions[ally].card):
				"h018": v += float(H.flag) if ally != u else 0.0
				"h031": v += float(H.store) if once_available else 0.0
				"h063": v += float(H.story)
				"h026": v += float(H.heal) if int(m.hp) < int(m.max_hp) else 0.0
		if once_available and g.crown == pid and g.seal_count("return") > 0:
			v += float(H.seal)
		v += float(H.departure) * (m.get("departure", []) as Array).count(pid)
		if v > 0.0:
			value += _h_survival(g, m, hits) * v
		once_available = false
	return value


## 次に来る相手の手番の攻撃。登場酔い・使用済み回数は次の開始時に消える。
## 一時強化もその前に消える。鎮めは、唱えた人の開始が先なら解除される。
func _h_enemy_hits(g) -> Array:
	var out: Array = []
	var n: int = g.players.size()
	for step in range(1, n):
		var q := (pid + step) % n
		for u in g.players[q].board:
			var m: Dictionary = g.minions[u]
			var calm := false
			for by in m.get("calm_by", []):
				var clear_step := (int(by) - pid + n) % n
				if clear_step == 0 or clear_step > step:
					calm = true
			var a: int = g.atk_of(m) - int(m.tatk)
			if calm or a <= 0:
				continue
			if bool(g.cfg.tired_combat) and bool(m.get("tired", false)) and (g.has_kw(m, "slumber") or bool(m.get("skip_wake", false)) or bool(m.get("no_recover", false))):
				continue
			for _i in g.max_attacks(m):
				out.append({"m": m, "atk": a})
	return out


## 体力と不屈だけの小さな写し。エンジンも乱数も動かさず、二撃まで比べる。
func _h_hit(g, target: Dictionary, state: Array, hit: Dictionary) -> Array:
	var left := state.duplicate()
	var dmg: int = g.unit_dmg(target, int(hit.atk))
	if dmg > 0:
		left[0] = int(left[0]) - dmg
		if int(left[0]) <= 0 or g.has_kw(hit.m, "poison"):
			if bool(left[1]):
				left = [1, false]
			else:
				left[0] = 0
	return left


func _h_survival(g, m: Dictionary, hits: Array = []) -> float:
	if not g.attackable(m):
		return float(H.safe)
	if hits.is_empty():
		hits = _h_enemy_hits(g)
	var cover: Dictionary = {}
	for u in g.players[pid].board:
		var guard: Dictionary = g.minions[u]
		if u != m.uid and bool(guard.get("cover", false)) and not bool(guard.get("tired", false)):
			cover = guard
			break
	var initial := [int(m.hp), g.tough_up(m)]
	var cover_initial := [int(cover.hp), g.tough_up(cover)] if not cover.is_empty() else [0, false]
	var trade := false
	for i in hits.size():
		var target: Dictionary = cover if int(cover_initial[0]) > 0 else m
		var one := _h_hit(g, target, cover_initial if target == cover else initial, hits[i])
		if target == m and int(one[0]) <= 0:
			var enemy: Dictionary = hits[i].m
			var counter: int = g.unit_dmg(enemy, maxi(0, g.atk_of(m) - int(m.tatk)))
			if g.tough_up(enemy) or (counter < int(enemy.hp) and not (counter > 0 and g.has_kw(m, "poison"))):
				return float(H.clean_kill)
			trade = true
	if trade:
		return float(H.trade)
	for i in hits.size():
		var target: Dictionary = cover if int(cover_initial[0]) > 0 else m
		var first := _h_hit(g, target, cover_initial if target == cover else initial, hits[i])
		for j in hits.size():
			if i == j:
				continue
			var shield_left: Array = first if target == cover else cover_initial
			var unit_left: Array = initial if target == cover else first
			var second_target: Dictionary = cover if int(shield_left[0]) > 0 else m
			var second := _h_hit(g, second_target, shield_left if second_target == cover else unit_left, hits[j])
			if second_target == m and int(second[0]) <= 0:
				return float(H.two_hits)
	return float(H.safe)


# =====================================================================
# プール07：寝かせて道を開き、アンタップして守りへ戻す
# =====================================================================
func _g_observe(g) -> void:
	if _g_game == null or _g_game.get_ref() != g or g.turns_taken < _g_turn:
		_g_game = weakref(g)
		_g_enabled = false
		_g_turn = -1
		_g_idle = 0
		if bool(g.cfg.tired_combat):
			var p: Dictionary = g.players[pid]
			for cid in (p.deck as Array) + (p.hand as Array):
				if String(Cards.get_card(cid).get("pool", "")) == "g":
					_g_enabled = true
					break
			if not _g_enabled:
				for u in p.board:
					if String(g.minions[u].card).begins_with("g"):
						_g_enabled = true
						break
	if not _g_enabled or g.turn != pid or not g.pend.is_empty():
		return
	if _g_turn != g.turns_taken:
		_g_turn = g.turns_taken
		_g_attacked = false
		_g_ready = false
		_g_ended = false
	_g_ready = not _ready_units(g).is_empty()


func _g_chosen(c: Dictionary) -> void:
	if not _g_enabled:
		return
	if String(c.k) == "atk":
		_g_attacked = true
		_g_idle = 0
	elif String(c.k) == "end" and not _g_ended:
		_g_ended = true
		_g_idle = _g_idle + 1 if _g_ready and not _g_attacked else 0


func _g_score(before, after, first: Dictionary, attacks: bool) -> float:
	if after.over:
		return eval_end(after)
	var returned := false
	if String(first.k) == "atk" and before.minions.has(int(first.u)):
		var cid: String = before.minions[int(first.u)].card
		returned = (after.players[pid].hand as Array).count(cid) > (before.players[pid].hand as Array).count(cid)
	if String(first.k) == "atk" and not after.minions.has(int(first.u)) and not returned:
		var gain := false
		for q in before.opponents(pid):
			if int(after.players[q].hp) < int(before.players[q].hp):
				gain = true
			for u in before.players[q].board:
				if not after.minions.has(u):
					gain = true
		if not gain:
			return -INF
	var s := eval_end(after)
	if attacks and _g_idle >= int(G.idle_start):
		s += minf(float(G.idle_cap), float(G.idle_each) * _g_idle)
	# 前借りした道を実際に使う攻撃にも同じ値打ちを付ける。
	# 札を出した次の判断で評価が消え、「寝かせるだけで終了」に戻らないようにする。
	if attacks:
		for q in before.opponents(pid):
			var sleeping := false
			for u in before.players[q].board:
				if bool(before.minions[u].get("tired", false)) or (after.minions.has(u) and bool(after.minions[u].get("tired", false))):
					sleeping = true
				if bool(before.minions[u].get("tired", false)) and not after.minions.has(u):
					s += float(G.kill)
			var damage := int(before.players[q].hp) - int(after.players[q].hp)
			if sleeping and damage > 0:
				s += float(G.face_hit) + float(G.face_dmg) * damage
				if after.crown == pid and before.crown != pid and before.would_steal(pid, q):
					s += float(G.crown_open)
	# 実際に新たに寝かせた相手がいる場合だけ、残る攻撃の増分を前借りする。
	var opened := false
	for q in before.opponents(pid):
		for u in before.players[q].board:
			if after.minions.has(u) and not bool(before.minions[u].get("tired", false)) and bool(after.minions[u].get("tired", false)):
				opened = true
				break
	if opened:
		var ready := _ready_units(after)
		s += maxf(0.0, _g_opening(after, ready) - _g_opening(before, ready))
	return s


## 残る各攻撃者の、顔への通し・有利なタップ駒の除去。最良の相手1人ぶんだけ。
## 写しや乱数を増やさず、既存のブロッカー判定と先制込みの戦闘予測を使う。
func _g_opening(g, ready: Array) -> float:
	var best := 0.0
	for q in g.opponents(pid):
		if bool(g.players[q].safe):
			continue
		var atks: Array = []
		var walls: Array = []
		for t in g.players[q].board:
			var m: Dictionary = g.minions[t]
			if g.block_enabled(m):
				walls.append([float(m.hp) + (float(G.tough_hp) if g.tough_up(m) else 0.0), g.has_kw(m, "stealth"), false])
		var kills := 0
		var killed := {}
		for u in ready:
			if not g.minions.has(u):
				continue
			var m: Dictionary = g.minions[u]
			if bool(m.get("unblockable", false)):
				atks.append([float(g.atk_of(m)), true, false, false])
			else:
				atks.append([float(g.atk_of(m)), g.has_kw(m, "stealth"), g.has_kw(m, "poison"), g.has_kw(m, "pierce")])
			for t in g.players[q].board:
				if killed.has(t) or not bool(g.minions[t].get("tired", false)) or not g.attackable(g.minions[t]):
					continue
				var pv: Dictionary = g.fight_preview(u, t)
				if bool(pv.kills) and not bool(pv.dies):
					kills += 1
					killed[t] = true
					break
		var through := _through(atks, walls, 1.0, float(g.seal_count("shield")) if g.crown == q else 0.0)
		var value := maxf(float(G.kill) * kills, float(G.face_hit) * int(through[1]) + float(G.face_dmg) * float(through[0]))
		if int(through[1]) > 0 and g.would_steal(pid, q):
			value += float(G.crown_open)
		best = maxf(best, value)
	return best


## 起きた壁の攻/体と、タップ中に直接倒される危険。警戒の終了時アンタップも評価する。
func _g_future(g) -> float:
	var value := 0.0
	for u in g.players[pid].board:
		var m: Dictionary = g.minions[u]
		var a := float(maxi(0, g.atk_of(m) - int(m.tatk)))
		if not bool(m.get("tired", false)):
			if not bool(m.get("no_block", false)) and (m.get("calm_by", []) as Array).is_empty():
				value += float(G.wall_atk) * a + float(G.wall_hp) * int(m.hp)
				if g.has_kw(m, "slumber"):
					value += float(G.slumber_atk) * a + float(G.slumber_hp) * int(m.hp)
			continue
		# mvalの従来の一律タップ減点を戻し、この節の壁と被撃破の見積もりへ置き換える。
		# 二重に守りの損を引くと、待ちの上限4でも永久に攻撃しない盤面が残る。
		var old_cut := float(G.old_tired) + float(G.old_tired_atk) * a
		if g.has_kw(m, "slumber"):
			old_cut *= float(G.old_slumber)
		value += float(K.unit) * old_cut
		if String(m.card) == "g054":
			value += float(G.tree)
		elif String(m.card) == "g058":
			value += float(G.dragon)
		if not g.attackable(m):
			continue
		var danger := 0.0
		for q in g.opponents(pid):
			for t in g.players[q].board:
				var enemy: Dictionary = g.minions[t]
				if (bool(enemy.get("tired", false)) and g.has_kw(enemy, "slumber")) or not (enemy.get("calm_by", []) as Array).is_empty():
					continue
				var pv: Dictionary = g.fight_preview(t, u)
				if bool(pv.kills):
					danger = maxf(danger, float(G.risk_trade) if bool(pv.dies) else float(G.risk_clean))
		value -= float(G.exposed) * danger * mval(g, m)
	return value


## アンタップする候補のうち、守りが最も戻る2通り。通常の札候補は全て残す。
func _g_wake_seqs(g) -> Array:
	var opts: Array = []
	for seq in _play_seqs(g):
		if seq.size() != 1:
			continue
		var c: Dictionary = Cards.get_card(g.players[pid].hand[int(seq[0].i)])
		var wakes := false
		var all := false
		for e in c.get("play", []):
			if String(e.do) == "wake":
				wakes = true
				all = all or String(e.to) == "mine"
		if not wakes:
			continue
		var rank := 0.0
		for u in g.players[pid].board:
			var m: Dictionary = g.minions[u]
			if not bool(m.get("tired", false)) or (not all and int(seq[0].aim) != u):
				continue
			if String(m.card) in ["g054", "g058"]:
				continue
			rank += g.atk_of(m) + int(m.hp)
		if rank > 0.0:
			opts.append({"seq": seq, "rank": rank})
	opts.sort_custom(func(a, b): return a.rank > b.rank)
	var out: Array = []
	for i in mini(int(G.wake_choices), opts.size()):
		out.append(opts[i].seq)
	return out


## 手番終了で起きる駒は、タップしたまま守りを失う駒に数えない。
## 鐘楼守・篝火の番を場の順に処理する。アンタップする通知と味方の誘発も写しの中だけで解決する。
func _g_end_wakes(g):
	if g.turn != pid or not g.pend.is_empty():
		return g
	var tired := false
	var wakers: Array = []
	var vigilant := false
	for u in g.players[pid].board:
		var m: Dictionary = g.minions[u]
		tired = tired or bool(m.get("tired", false))
		vigilant = vigilant or (bool(g.cfg.tired_combat) and g.has_kw(m, "vigil"))
		for e in Cards.get_card(m.card).get("on", {}).get("turn_end", []):
			if String(e.do) == "wake" and (String(e.get("if", "")) != "crowned" or g.crown == pid):
				wakers.append(u)
				break
	if not tired or (wakers.is_empty() and not vigilant):
		return g
	var h = g.clone()
	for u in wakers:
		if h.minions.has(u) and not h.over:
			h._fire(u, "turn_end", 0)
	if bool(h.cfg.tired_combat):
		for u in (h.players[pid].board as Array).duplicate():
			if h.minions.has(u) and h.has_kw(h.minions[u], "vigil"):
				h._wake(u)
	return h
