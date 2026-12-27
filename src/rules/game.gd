extends RefCounted
## レガリオン Fable版 ルールエンジン。画面を持たず、同じ種と同じ操作から必ず同じ結果になる。
##
## 使い方：
##   var g = Game.new()
##   g.setup(decks, first, seed)             # decks：席ごとの card id の配列。first：最初の手番の席
##   g.apply({"k": "play", "i": 手札の位置, "aim": 対象, "front": 前に置くか})
##   g.apply({"k": "atk", "u": 手下, "aim": 対象})
##   g.apply({"k": "mv", "u": 手下, "front": 前へ出すか})
##   g.apply({"k": "end"})
## 対象は整数1つ：手下は uid（1以上）、顔は F(pid)＝-(pid+1)、なしは 0。
## rec=true のとき、起きたことを events に順に積む。画面はそれを1件ずつ動きに変える（take_events）。
##
## 規則の要点（元の版 ver0.17.0・プール04 と同じ）：
##   体力25。手下はベースの前か後ろ。手下で殴れるのは相手の前の手下だけ、前が空なら顔だけ。殴られた手下はいつも殴り返す。
##   王冠：真ん中にある間は誰かの顔にダメージを通した手番の人が取る。誰かが持っていれば、その持ち主の顔に通したときだけ奪える。
##   3ラウンド目が始まるまで王冠は動かない。王冠を持ったまま自分の手番が来ると威光+1、威光2で勝ち。

const Cards = preload("cards.gd")
const Rng = preload("rng.gd")

const MAX_MANA := 10
const MAX_BOARD := 7
const MAX_HAND := 10

## 人数ごとの上書き（setup で cfg に重ねる）。3人：2・3番目も1枚多く引く。5人：1ターン目から2マナ。
const BY_PLAYERS := {3: {"extra_from": 1}, 5: {"start_mana": 1}}

var is_b := false          # ルールB（game_b.gd）ではない
var cfg := {
	"hp": 25,
	"glory_to_win": 2,       # 威光がこれに届いたら勝ち
	"crown_lock_round": 3,   # このラウンドが始まるまで王冠は卓の真ん中に固定
	"start_hand": 4,
	"coin_from": 0,          # 手番の順番がこれ以上の人にコイン（0＝全員）
	"extra_from": 3,         # 手番の順番がこれ以上の人は開始時にさらに1枚
	"start_mana": 0,
	"max_rounds": 60,        # 安全弁。超えたら体力の多い人の勝ち
	"neighbors_only": false, # true なら4人以上のとき両隣だけ殴れる（元の版の古い規則。既定は全員を殴れる）
}

var players: Array = []       # 席順。{id, hp, max_hp, alive, deck, hand, board, mana, mana_max, fatigue, glory, truce, order, elim_round}
var minions: Dictionary = {}  # uid -> {uid, card, owner, atk, hp, max_hp, kw, tkw, tatk, front, sick, attacks, doomed, armor, incited_by, incite_live}
var turn := -1                # いまの手番の席
var round_no := 0
var crown := -1               # 王冠を持つ席。-1 は卓の真ん中
var over := false
var winner := -1
var glory_win := false
var timeout := false
var turns_taken := 0
var hit_face := false         # この手番、手番の人が相手の顔にダメージを与えたか
var next_uid := 1
var rng := 1                  # 乱数の状態（Rng.step で進める）
var last_hitter: Dictionary = {}   # pid -> 最後に顔を殴った pid
var last_src: Dictionary = {}      # pid -> 最後に体力を減らした相手（-1 は疲労）
var stats: Dictionary = {}

var rec := false
var events: Array = []
var _mpub: Dictionary = {}    # uid -> 直前に伝えた手下の見た目
var _ppub: Array = []


func board_limit() -> int:
	return clampi(int(cfg.get("board_limit", MAX_BOARD)), 3, 7)


func hand_limit() -> int:
	return clampi(int(cfg.get("hand_limit", MAX_HAND)), 5, 10)


func _init(over_cfg: Dictionary = {}) -> void:
	for k in over_cfg:
		cfg[k] = over_cfg[k]
	_reset_stats()


func _reset_stats() -> void:
	stats = {"turns": 0, "attacks": 0, "cards_played": 0, "face_damage": 0, "crown_moves": 0, "deaths": 0,
		"pierce": 0, "poison_kills": 0, "first_saves": 0, "armor_blocks": 0, "glory_gains": 0,
		"elim_order": [], "elim_rounds": [], "fatigue_elims": 0}


# =====================================================================
# 対象のかたち
# =====================================================================
static func F(pid: int) -> int:
	return -(pid + 1)


static func is_face(t: int) -> bool:
	return t < 0


static func pid_of(t: int) -> int:
	return -t - 1


## 対象の持ち主。いない手下・なしは -1。
func owner_of(t: int) -> int:
	if t < 0:
		return -t - 1
	if t > 0 and minions.has(t):
		return int(minions[t].owner)
	return -1


# =====================================================================
# 出来事の記録
# =====================================================================
func _ev(k: String, d: Dictionary = {}) -> void:
	if rec:
		d["k"] = k
		events.append(d)


func take_events() -> Array:
	var out := events
	events = []
	return out


## 画面に見せる手下の姿。
func pub(m: Dictionary) -> Dictionary:
	return {"uid": m.uid, "card": m.card, "owner": m.owner, "atk": atk_of(m), "hp": m.hp, "max_hp": m.max_hp,
		"kw": (m.kw as Array) + (m.tkw as Array), "tkw": (m.tkw as Array).duplicate(), "tatk": m.tatk,
		"armor": armor_up(m), "front": m.front, "sick": m.sick, "attacks": m.attacks,
		"max_attacks": max_attacks(m), "incited": int(m.incited_by) >= 0}


func ppub(p: Dictionary) -> Dictionary:
	return {"p": p.id, "hp": p.hp, "mana": p.mana, "mana_max": p.mana_max, "hand": (p.hand as Array).size(),
		"deck": (p.deck as Array).size(), "glory": p.glory, "alive": p.alive, "fatigue": p.fatigue,
		"truce": (p.truce as Array).duplicate()}


## 見た目が変わった手下・席を出来事として伝える（常在の攻撃修正など、まわりの変化で数字が動くものもここで拾う）。
func _sync() -> void:
	if not rec:
		return
	for p in players:
		for u in p.board:
			var d := pub(minions[u])
			if not _mpub.has(u) or _mpub[u] != d:
				_mpub[u] = d
				events.append({"k": "mu", "u": u, "m": d.duplicate(true)})
	if _ppub.size() != players.size():
		_ppub.resize(players.size())
	for p in players:
		var d2 := ppub(p)
		if _ppub[p.id] == null or _ppub[p.id] != d2:
			_ppub[p.id] = d2
			var e := d2.duplicate(true)
			e["k"] = "pu"
			events.append(e)


# =====================================================================
# 開始
# =====================================================================
func setup(decks: Array, first: int = 0, seed_value: int = 1) -> void:
	var n := decks.size()
	for k in BY_PLAYERS.get(n, {}):
		cfg[k] = BY_PLAYERS[n][k]
	rng = Rng.mix(seed_value)
	_make_players(n, first)
	for i in n:
		var deck: Array = (decks[i] as Array).duplicate()
		_shuffle(deck)
		players[i].deck = deck
	for p in players:
		_draw(p.id, int(cfg.start_hand))
		if int(p.order) >= int(cfg.coin_from):
			_gain_card(p.id, Cards.COIN)
		if int(p.order) >= int(cfg.extra_from):
			_draw(p.id, 1)
	turn = first
	round_no = 1
	_ev("start", {"n": n, "first": first})
	_sync()
	_begin_turn()
	_sync()


func _make_players(n: int, first: int) -> void:
	players.clear()
	minions.clear()
	_mpub.clear()
	_ppub.clear()
	next_uid = 1
	over = false
	winner = -1
	glory_win = false
	timeout = false
	crown = -1
	turns_taken = 0
	last_hitter.clear()
	last_src.clear()
	_reset_stats()
	for i in n:
		players.append({"id": i, "hp": int(cfg.hp), "max_hp": int(cfg.hp), "alive": true, "deck": [], "hand": [],
			"board": [], "mana": 0, "mana_max": int(cfg.start_mana), "fatigue": 0, "glory": 0, "truce": [],
			"order": (i - first + n) % n, "elim_round": -1})


func _rand(n: int) -> int:
	rng = Rng.step(rng)
	return (rng >> 3) % n if n > 0 else 0


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := _rand(i + 1)
		var t = arr[i]
		arr[i] = arr[j]
		arr[j] = t


## 写し（ボットの先読み用）。出来事は記録しない。
func clone() -> RefCounted:
	var g = get_script().new()
	g.cfg = cfg
	g.players = players.duplicate(true)
	g.minions = minions.duplicate(true)
	g.turn = turn
	g.round_no = round_no
	g.crown = crown
	g.over = over
	g.winner = winner
	g.glory_win = glory_win
	g.timeout = timeout
	g.turns_taken = turns_taken
	g.hit_face = hit_face
	g.next_uid = next_uid
	g.rng = rng
	g.last_hitter = last_hitter.duplicate()
	g.last_src = last_src.duplicate()
	return g


# =====================================================================
# 操作の入口
# =====================================================================
func apply(c: Dictionary) -> bool:
	if over:
		return false
	var ok := false
	match String(c.get("k", "")):
		"play":
			ok = _play(int(c.get("i", -1)), int(c.get("aim", 0)), bool(c.get("front", true)))
		"atk":
			ok = _attack(int(c.get("u", 0)), int(c.get("aim", 0)))
		"mv":
			ok = _move(int(c.get("u", 0)), bool(c.get("front", true)))
		"end":
			ok = _end_turn()
	_sync()
	return ok


# =====================================================================
# 問い合わせ
# =====================================================================
func alive_ids() -> Array:
	var out: Array = []
	for p in players:
		if p.alive:
			out.append(p.id)
	return out


func opponents(pid: int) -> Array:
	var out: Array = []
	for p in players:
		if p.alive and p.id != pid:
			out.append(p.id)
	return out


## 生きている中での両隣。
func neighbors(pid: int) -> Array:
	var n := players.size()
	var out: Array = []
	for i in range(1, n):
		var c := (pid - i + n) % n
		if players[c].alive:
			out.append(c)
			break
	for i in range(1, n):
		var c2 := (pid + i) % n
		if players[c2].alive:
			if not out.has(c2):
				out.append(c2)
			break
	return out


func attackable_players(pid: int) -> Array:
	if bool(cfg.neighbors_only) and alive_ids().size() >= 4:
		return neighbors(pid)
	return opponents(pid)


func has_kw(m: Dictionary, kw: String) -> bool:
	return (m.kw as Array).has(kw) or (m.tkw as Array).has(kw)


## いまの攻撃（強化・この手番だけの分・常在の修正を全部足したもの）。
func atk_of(m: Dictionary) -> int:
	var a: int = int(m.atk) + int(m.tatk)
	for u in players[m.owner].board:
		if u == m.uid:
			continue
		var au: Dictionary = Cards.get_card(minions[u].card).get("aura", {})
		for k in au:
			if has_kw(m, k):
				a += int(au[k])
	return a


func max_attacks(m: Dictionary) -> int:
	return 2 if has_kw(m, "frenzy") else 1


func attacks_left(m: Dictionary) -> int:
	return maxi(0, max_attacks(m) - int(m.attacks))


## 鎧を持ち、まだ割れていないか。
func armor_up(m: Dictionary) -> bool:
	return bool(m.armor) and has_kw(m, "armor")


func row_of(pid: int, front: bool) -> Array:
	var out: Array = []
	for u in players[pid].board:
		if bool(minions[u].front) == front:
			out.append(u)
	return out


func crown_locked() -> bool:
	return round_no < int(cfg.crown_lock_round)


func _alive(m: Dictionary) -> bool:
	return minions.has(m.uid) and int(m.hp) > 0 and not bool(m.doomed)


func can_attack(uid: int) -> bool:
	if over or not minions.has(uid):
		return false
	var m: Dictionary = minions[uid]
	if int(m.owner) != turn or int(m.attacks) >= max_attacks(m) or atk_of(m) <= 0:
		return false
	if bool(m.sick) and not has_kw(m, "charge"):
		return false
	return true


## 列の中で殴れる手下：その列に守護がいれば守護だけ。
func _guarded(row: Array) -> Array:
	var guards: Array = []
	for u in row:
		if has_kw(minions[u], "guard"):
			guards.append(u)
	return guards if not guards.is_empty() else row


## uid の手下が殴れる対象。相手の前に手下がいれば前の手下（守護がいれば守護）だけ、前が空なら顔。狙撃は後ろの手下も。
func attack_targets(uid: int) -> Array:
	var out: Array = []
	if not can_attack(uid):
		return out
	var m: Dictionary = minions[uid]
	var snipe := has_kw(m, "snipe")
	var truce: Array = players[m.owner].truce
	for q in attackable_players(m.owner):
		if bool(m.incite_live) and q == int(m.incited_by):
			continue
		if truce.has(q):
			continue
		var fr := row_of(q, true)
		if fr.is_empty():
			out.append(F(q))
		else:
			out.append_array(_guarded(fr))
		if snipe:
			out.append_array(_guarded(row_of(q, false)))
	return out


func can_move(uid: int, to_front: bool) -> bool:
	if over or not minions.has(uid):
		return false
	var m: Dictionary = minions[uid]
	return int(m.owner) == turn and bool(m.front) != to_front


## 王殺し：王冠を持つ相手（その顔と手下）を攻撃するときの +2。殴り返しには乗らない。
func regicide_bonus(m: Dictionary, target_owner: int) -> int:
	if crown < 0 or crown == int(m.owner) or target_owner != crown or not has_kw(m, "regicide"):
		return 0
	return 2


## いまの手番の by が target の顔にダメージを通したら王冠が動くか。
func would_steal(by: int, target: int) -> bool:
	return by == turn and by != target and crown != by and not crown_locked() and (crown < 0 or crown == target)


func aims(pid: int, spec: String) -> Array:
	var out: Array = []
	match spec:
		"ally":
			out = (players[pid].board as Array).duplicate()
		"foe":
			for q in opponents(pid):
				out.append_array(players[q].board)
		"foe_front":
			for q in opponents(pid):
				out.append_array(row_of(q, true))
		"rival":
			for q in opponents(pid):
				out.append(F(q))
	return out


## いまの手番の人の、手札 i の札の対象の候補（対象の要らない札は空）。
func play_aims(i: int) -> Array:
	var p: Dictionary = players[turn]
	if i < 0 or i >= (p.hand as Array).size():
		return []
	return aims(turn, String(Cards.get_card(p.hand[i]).aim))


## マナと場の空きが足りるか（対象は見ない。手札の光らせ方に使う）。
func affordable(i: int) -> bool:
	if over:
		return false
	var p: Dictionary = players[turn]
	if i < 0 or i >= (p.hand as Array).size():
		return false
	var c: Dictionary = Cards.get_card(p.hand[i])
	if int(c.cost) > int(p.mana):
		return false
	if c.kind == "m" and (p.board as Array).size() >= board_limit():
		return false
	if c.kind == "s" and String(c.aim) != "" and aims(turn, String(c.aim)).is_empty():
		return false
	return true


## 出すときに対象を選ぶ必要があるか（手下の雄叫びは、対象がいなければ対象なしで出せる）。
func needs_aim(i: int) -> bool:
	return not play_aims(i).is_empty()


func can_play(i: int, aim: int = 0) -> bool:
	if not affordable(i):
		return false
	var c: Dictionary = Cards.get_card(players[turn].hand[i])
	if String(c.aim) == "":
		return true
	var list := aims(turn, String(c.aim))
	if list.is_empty():
		return c.kind == "m" and aim == 0
	return list.has(aim)


## 戦闘の見積もり（ボットも画面の予告も同じものを使う）。状態は変えない。
## dmg（一撃）・counter（殴り返し）・kills・dies・t_armor（相手の鎧に防がれる）・a_armor（殴り返しが自分の鎧に防がれる）
## pierce（顔へ通る余り）・first（1＝こちらが先、-1＝相手が先、0＝同時）・poison（猛毒で倒す）・regicide・face・steal（王冠が動く）・lethal（顔の相手が倒れる）
func preview(uid: int, aim: int) -> Dictionary:
	var out := {"dmg": 0, "counter": 0, "kills": false, "dies": false, "t_armor": false, "a_armor": false,
		"pierce": 0, "first": 0, "poison": false, "regicide": 0, "face": false, "steal": false, "lethal": false}
	var q := owner_of(aim)
	if not minions.has(uid) or q < 0:
		return out
	var a: Dictionary = minions[uid]
	var reg := regicide_bonus(a, q)
	var da := atk_of(a) + reg
	out.regicide = reg
	out.dmg = da
	if aim < 0:
		out.face = true
		out.steal = da > 0 and would_steal(int(a.owner), q)
		out.lethal = da >= int(players[q].hp)
		return out
	var t: Dictionary = minions[aim]
	var dt := atk_of(t)
	out.counter = dt
	var fa := has_kw(a, "first")
	var ft := has_kw(t, "first")
	var first := 1 if (fa and not ft) else (-1 if (ft and not fa) else 0)
	out.first = first
	var ts := [int(t.hp), armor_up(t), false]   # [体力, 鎧, 倒れた]
	var sa := [int(a.hp), armor_up(a), false]
	var pa := has_kw(a, "poison")
	var pt := has_kw(t, "poison")
	var ra: Array = []
	var rt: Array = []
	if first == 1:
		ra = _sim(ts, da, pa)
		if not ts[2]:
			rt = _sim(sa, dt, pt)
	elif first == -1:
		rt = _sim(sa, dt, pt)
		if not sa[2]:
			ra = _sim(ts, da, pa)
	else:
		ra = _sim(ts, da, pa)
		rt = _sim(sa, dt, pt)
	out.kills = ts[2]
	out.dies = sa[2]
	out.t_armor = not ra.is_empty() and da > 0 and not ra[0]
	out.a_armor = not rt.is_empty() and dt > 0 and not rt[0]
	if not ra.is_empty() and ra[0]:
		if has_kw(a, "pierce") and int(ra[1]) > 0:
			out.pierce = ra[1]
			out.steal = would_steal(int(a.owner), q)
			out.lethal = int(ra[1]) >= int(players[q].hp)
		out.poison = pa and int(t.hp) > da
	return out


## 見積もりの一撃：s=[体力, 鎧, 倒れた] に n（poison＝猛毒）。戻り値は [当たったか, 余り]。
static func _sim(s: Array, n: int, poison: bool) -> Array:
	if n <= 0:
		return [false, 0]
	if s[1]:
		s[1] = false
		return [false, 0]
	var before: int = s[0]
	s[0] = before - n
	if poison or int(s[0]) <= 0:
		s[2] = true
	return [true, maxi(0, n - maxi(before, 0))]


# =====================================================================
# 手番
# =====================================================================
func _begin_turn() -> void:
	if over:
		return
	var p: Dictionary = players[turn]
	turns_taken += 1
	stats.turns += 1
	hit_face = false
	p.mana_max = mini(MAX_MANA, int(p.mana_max) + 1)
	p.mana = p.mana_max
	for u in p.board:
		var m: Dictionary = minions[u]
		m.sick = false
		m.attacks = 0
		# 嗾け：前の手番までに掛けられたものが、この手番で効く
		m.incite_live = int(m.incited_by) >= 0 and bool(players[m.incited_by].alive)
	_ev("turn", {"p": turn, "round": round_no})
	_sync()
	# 王冠を持ったまま一周守り切った
	if crown == turn and _gain_glory(turn, "crown"):
		return
	for u in (p.board as Array).duplicate():
		if over or not minions.has(u) or not p.alive:
			break
		_fire(u, "turn_start", 0)
	_deaths()
	if over:
		return
	_draw(turn, 1)
	_after()


func _end_turn() -> bool:
	if over:
		return false
	var pid := turn
	var p: Dictionary = players[pid]
	if p.alive:
		_forced_attacks(pid)
		if over:
			return true
	if p.alive:
		for u in (p.board as Array).duplicate():
			if over or not minions.has(u) or not p.alive:
				break
			_fire(u, "turn_end", 0)
		_deaths()
		if over:
			return true
	if p.alive:
		for u in p.board:
			var m: Dictionary = minions[u]
			if bool(m.incite_live):
				m.incite_live = false
				m.incited_by = -1
		# 休戦：受けた人の次の手番の終わりに解ける
		if not (p.truce as Array).is_empty():
			for q in p.truce:
				_ev("truce", {"from": q, "to": pid, "on": false})
			(p.truce as Array).clear()
	_ev("turn_end", {"p": pid})
	_advance()
	return true


func _advance() -> void:
	if over:
		return
	# この手番だけの付与は、手番が替わるときに消える
	for u in minions:
		var m: Dictionary = minions[u]
		m.tatk = 0
		(m.tkw as Array).clear()
	var n := players.size()
	var cur_order: int = players[turn].order
	var nxt := turn
	for i in range(1, n + 1):
		var c := (turn + i) % n
		if players[c].alive:
			nxt = c
			break
	if int(players[nxt].order) <= cur_order:
		round_no += 1
	turn = nxt
	if round_no > int(cfg.max_rounds):
		timeout = true
		var best := -1
		for p in players:
			if p.alive and (best < 0 or int(p.hp) > int(players[best].hp)):
				best = p.id
		_finish(best)
		return
	_begin_turn()


## 何かが起きたあとの片付け：死んだ手下・脱落・手番の人がいなくなったときの送り。
func _after() -> void:
	_deaths()
	if over:
		return
	if not players[turn].alive:
		_ev("turn_end", {"p": turn})
		_advance()


func _gain_glory(pid: int, by: String) -> bool:
	var p: Dictionary = players[pid]
	p.glory = int(p.glory) + 1
	stats.glory_gains += 1
	_ev("glory", {"p": pid, "n": p.glory, "by": by})
	_sync()
	if int(p.glory) >= int(cfg.glory_to_win):
		glory_win = true
		_finish(pid)
		return true
	return false


func _finish(w: int) -> void:
	if over:
		return
	over = true
	winner = w
	_ev("over", {"winner": w, "glory": glory_win, "timeout": timeout})


# =====================================================================
# 引く
# =====================================================================
func _draw(pid: int, n: int) -> void:
	var p: Dictionary = players[pid]
	if not p.alive:
		return
	for i in n:
		if (p.deck as Array).is_empty():
			p.fatigue = int(p.fatigue) + 1
			_ev("fatigue", {"p": pid, "n": p.fatigue})
			_hit_face(pid, int(p.fatigue), -1, 0, "fatigue")
		else:
			_gain_card(pid, String((p.deck as Array).pop_back()))


func _gain_card(pid: int, cid: String) -> void:
	var p: Dictionary = players[pid]
	if (p.hand as Array).size() >= hand_limit():
		_ev("burn", {"p": pid, "card": cid})
	else:
		(p.hand as Array).append(cid)
		_ev("draw", {"p": pid, "card": cid})


# =====================================================================
# 手下を出す・動かす
# =====================================================================
func _spawn(pid: int, cid: String, front: bool) -> int:
	var p: Dictionary = players[pid]
	if not p.alive or (p.board as Array).size() >= board_limit():
		return 0
	var c: Dictionary = Cards.get_card(cid)
	var uid := next_uid
	next_uid += 1
	minions[uid] = {"uid": uid, "card": cid, "owner": pid, "atk": int(c.atk), "hp": int(c.hp), "max_hp": int(c.hp),
		"kw": (c.kw as Array).duplicate(), "tkw": [], "tatk": 0, "front": front, "sick": true, "attacks": 0,
		"doomed": false, "armor": (c.kw as Array).has("armor"), "incited_by": -1, "incite_live": false}
	(p.board as Array).append(uid)
	_ev("summon", {"u": uid, "p": pid, "card": cid, "front": front})
	_sync()
	return uid


func _move(uid: int, to_front: bool) -> bool:
	if not can_move(uid, to_front):
		return false
	_set_row(minions[uid], to_front)
	return true


func _set_row(m: Dictionary, f: bool) -> void:
	if bool(m.front) == f:
		return
	m.front = f
	_ev("row", {"u": m.uid, "front": f})


func _play(i: int, aim: int, front: bool) -> bool:
	if not can_play(i, aim):
		return false
	var pid := turn
	var p: Dictionary = players[pid]
	var cid: String = p.hand[i]
	var c: Dictionary = Cards.get_card(cid)
	if String(c.aim) == "":
		aim = 0
	(p.hand as Array).remove_at(i)
	p.mana = int(p.mana) - int(c.cost)
	stats.cards_played += 1
	_ev("play", {"p": pid, "card": cid, "i": i, "aim": aim, "front": front})
	_sync()
	var ctx := {"me": pid, "src": 0, "aim": aim, "aim_owner": owner_of(aim)}
	if c.kind == "m":
		ctx.src = _spawn(pid, cid, front)
	if c.has("play"):
		_run(c.play, ctx, true)
	_ev("play_end", {"p": pid, "card": cid})
	_after()
	return true


# =====================================================================
# 攻撃
# =====================================================================
## 誘発の順：攻撃するたび（殴る前）→ 一撃と殴り返し → 殴られたとき → 手下を倒すたび（倒した側だけ）。
func _attack(uid: int, aim: int) -> bool:
	if not attack_targets(uid).has(aim):
		return false
	var m: Dictionary = minions[uid]
	m.attacks = int(m.attacks) + 1
	stats.attacks += 1
	_ev("atk", {"u": uid, "aim": aim})
	_fire(uid, "attack", aim)
	_sync()
	if not over and _alive(m):
		if aim < 0:
			var q := pid_of(aim)
			if players[q].alive:
				_hit_face(q, atk_of(m) + regicide_bonus(m, q), int(m.owner), uid, "atk")
		elif minions.has(aim):
			_fight(m, minions[aim])
	_sync()
	_ev("atk_end", {"u": uid})
	_after()
	return true


func _fight(a: Dictionary, t: Dictionary) -> void:
	var da := atk_of(a) + regicide_bonus(a, int(t.owner))
	var dt := atk_of(t)
	var fa := has_kw(a, "first")
	var ft := has_kw(t, "first")
	if fa and not ft:
		_ev("first", {"u": a.uid, "aim": t.uid})
		_strike(a, t, da, true)
		if _alive(t):
			_strike(t, a, dt, false)
		else:
			stats.first_saves += 1
	elif ft and not fa:
		_ev("first", {"u": t.uid, "aim": a.uid})
		_strike(t, a, dt, false)
		if _alive(a):
			_strike(a, t, da, true)
		else:
			stats.first_saves += 1
	else:
		# 同時（両方とも殴る前の数字で）
		_strike(a, t, da, true)
		_strike(t, a, dt, false)
	var t_dead := not _alive(t)
	if not over and minions.has(t.uid):
		_fire(int(t.uid), "struck", int(a.uid))
	var a_dead := not _alive(a)
	# 相討ちでは起きない
	if t_dead and not a_dead and not over:
		_fire(int(a.uid), "kill", int(t.uid))
	if a_dead and not t_dead and not over and minions.has(t.uid):
		_fire(int(t.uid), "kill", int(a.uid))


## 戦闘の一撃：x が y に n。鎧に防がれたらダメージ0で、猛毒も貫通も働かない。attacking＝攻撃した側（貫通はこのときだけ）。
func _strike(x: Dictionary, y: Dictionary, n: int, attacking: bool) -> void:
	if n <= 0:
		return
	var before: int = y.hp
	if not _hurt(y, n, int(x.owner), int(x.uid), "atk" if attacking else "counter"):
		return
	if has_kw(x, "poison") and not bool(y.doomed):
		y.doomed = true
		if int(y.hp) > 0:
			stats.poison_kills += 1
			_ev("poison", {"u": x.uid, "aim": y.uid})
	if attacking and has_kw(x, "pierce"):
		var ex: int = n - maxi(before, 0)
		var q: int = y.owner
		if ex > 0 and players[q].alive:
			stats.pierce += ex
			_ev("pierce", {"u": x.uid, "p": q, "n": ex})
			_hit_face(q, ex, int(x.owner), int(x.uid), "pierce")


## 手下にダメージ。割れていない鎧があれば鎧が割れてダメージ0（呪文も）。通ったら true。
func _hurt(m: Dictionary, n: int, by: int, src: int, kind: String) -> bool:
	if n <= 0:
		return false
	if armor_up(m):
		m.armor = false
		stats.armor_blocks += 1
		_ev("armor", {"u": m.uid, "by": by, "src": src})
		return false
	m.hp = int(m.hp) - n
	_ev("hit", {"aim": m.uid, "n": n, "by": by, "src": src, "kind": kind})
	return true


## 顔にダメージ。手番の人が相手の顔に通したら王冠が動く。
func _hit_face(pid: int, n: int, by: int, src: int, kind: String) -> void:
	var p: Dictionary = players[pid]
	if n <= 0 or not p.alive:
		return
	p.hp = int(p.hp) - n
	last_src[pid] = by if by != pid else -1
	_ev("hit", {"aim": F(pid), "n": n, "by": by, "src": src, "kind": kind})
	if by >= 0 and by != pid:
		stats.face_damage += n
		last_hitter[pid] = by
		if by == turn:
			hit_face = true
			if crown < 0 or crown == pid:
				_set_crown(by, false)


func _set_crown(pid: int, force: bool) -> void:
	if crown == pid:
		return
	if pid >= 0 and crown_locked() and not force:
		return
	var old := crown
	crown = pid
	if pid >= 0:
		stats.crown_moves += 1
	_ev("crown", {"from": old, "to": pid, "forced": force})


## 嗾け：手番の終わりまでに嗾けられた手下が攻撃していなければ、攻撃させる（顔は体力の少ない人から、手下は体力の低い順）。
func _forced_attacks(pid: int) -> void:
	for uid in (players[pid].board as Array).duplicate():
		if over or not minions.has(uid):
			continue
		var m: Dictionary = minions[uid]
		if not bool(m.incite_live) or not can_attack(uid):
			continue
		var best := 0
		var best_score := -999999
		for t in attack_targets(uid):
			var s: int = (1000 - int(players[pid_of(t)].hp)) if t < 0 else -int(minions[t].hp)
			if s > best_score:
				best_score = s
				best = t
		if best != 0:
			_attack(uid, best)


# =====================================================================
# 効果
# =====================================================================
func _fire(uid: int, kind: String, aim: int) -> void:
	if not minions.has(uid):
		return
	var m: Dictionary = minions[uid]
	var on: Dictionary = Cards.get_card(m.card).get("on", {})
	if not on.has(kind) or over or not players[m.owner].alive:
		return
	_ev("trig", {"u": uid, "kind": kind})
	# 戦闘の中の誘発では死んだ手下を片付けない（外側が片付ける）
	_run(on[kind], {"me": int(m.owner), "src": uid, "aim": aim, "aim_owner": owner_of(aim)}, kind == "turn_start" or kind == "turn_end")


func _run(effects: Array, ctx: Dictionary, resolve: bool) -> void:
	for e in effects:
		if over:
			return
		if e.has("if") and not _cond(e["if"], ctx):
			continue
		var times := 1
		var scale := 1
		if e.has("per"):
			var k := _count(String(e.per), ctx)
			if e.has("max"):
				k = mini(k, int(e.max))
			if k <= 0:
				continue
			# ランダムな行き先は「k 回」、それ以外は「数を k 倍」
			if String(e.get("to", "")).begins_with("rand"):
				times = k
			else:
				scale = k
		for _r in times:
			if over:
				return
			_do(e, ctx, scale)
		_sync()
		if resolve:
			_deaths()


func _cond(c, ctx: Dictionary) -> bool:
	if c is Array:
		for c1 in c:
			if not _cond(c1, ctx):
				return false
		return true
	var me: int = ctx.me
	match String(c):
		"hit_face":
			return me == turn and hit_face
		"front":
			return minions.has(ctx.src) and bool(minions[ctx.src].front)
		"crown_other":
			return crown >= 0 and crown != me
		"aim_owner_crowned":
			var q := owner_of(int(ctx.aim))
			return q >= 0 and q != me and crown == q
	push_warning("知らない条件: %s" % str(c))
	return false


func _count(kind: String, ctx: Dictionary) -> int:
	var parts := kind.split(":")
	var other := parts[0] == "other_kw"
	var n := 0
	for u in players[ctx.me].board:
		if other and u == int(ctx.src):
			continue
		if has_kw(minions[u], parts[1]):
			n += 1
	return n


func _sel(to: String, ctx: Dictionary) -> Array:
	var me: int = ctx.me
	var out: Array = []
	match to:
		"aim":
			var a: int = ctx.aim
			if (a < 0 and players[pid_of(a)].alive) or (a > 0 and minions.has(a)):
				out.append(a)
		"self":
			if minions.has(ctx.src):
				out.append(ctx.src)
		"mine":
			out = (players[me].board as Array).duplicate()
		"others":
			for u in players[me].board:
				if u != int(ctx.src):
					out.append(u)
		"my_front":
			out = row_of(me, true)
		"my_guards":
			for u in players[me].board:
				if has_kw(minions[u], "guard"):
					out.append(u)
		"foe_front":
			for q in opponents(me):
				out.append_array(row_of(q, true))
		"foe_back":
			for q in opponents(me):
				out.append_array(row_of(q, false))
		"crown_minions":
			# 王冠を持つ相手の手下。自分が持っている・卓の真ん中なら空
			if crown >= 0 and crown != me and players[crown].alive:
				out = (players[crown].board as Array).duplicate()
		"aim_owner":
			var q2: int = ctx.aim_owner
			if q2 >= 0 and players[q2].alive:
				out.append(F(q2))
		"all":
			for q3 in alive_ids():
				out.append_array(players[q3].board)
		"rand_rival":
			var opp := opponents(me)
			if not opp.is_empty():
				out.append(F(opp[_rand(opp.size())]))
	return out


func _who(who: String, ctx: Dictionary) -> Array:
	match who:
		"me":
			return [ctx.me]
		"aim":
			return [ctx.aim_owner] if int(ctx.aim_owner) >= 0 else []
		"all":
			return alive_ids()
	return []


func _do(e: Dictionary, ctx: Dictionary, scale: int) -> void:
	var me: int = ctx.me
	match String(e.do):
		"dmg":
			var n: int = int(e.n) * scale
			for t in _sel(e.to, ctx):
				if t < 0:
					_hit_face(pid_of(t), n, me, int(ctx.src), "spell")
				elif minions.has(t):
					var m: Dictionary = minions[t]
					if _hurt(m, n, me, int(ctx.src), "spell") and bool(e.get("poison", false)) and not bool(m.doomed):
						m.doomed = true
						if int(m.hp) > 0:
							stats.poison_kills += 1
							_ev("poison", {"u": int(ctx.src), "aim": t})
		"draw":
			for q in _who(e.who, ctx):
				_draw(q, int(e.n) * scale)
		"buff":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					var m2: Dictionary = minions[t]
					m2.atk = int(m2.atk) + int(e.get("atk", 0)) * scale
					m2.hp = int(m2.hp) + int(e.get("hp", 0)) * scale
					m2.max_hp = int(m2.max_hp) + int(e.get("hp", 0)) * scale
		"tatk":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					minions[t].tatk = int(minions[t].tatk) + int(e.n) * scale
		"kw":
			var kw: String = e.kw
			var temp: bool = bool(e.get("temp", false)) and kw != "armor"
			for t in _sel(e.to, ctx):
				if t <= 0 or not minions.has(t):
					continue
				var m3: Dictionary = minions[t]
				if temp:
					if not has_kw(m3, kw):
						(m3.tkw as Array).append(kw)
				elif not (m3.kw as Array).has(kw):
					(m3.kw as Array).append(kw)
					(m3.tkw as Array).erase(kw)
				if kw == "armor":
					m3.armor = true   # 割れていても戻す
		"destroy":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					minions[t].doomed = true
		"back":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					_set_row(minions[t], false)
		"incite":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					minions[t].incited_by = me
					minions[t].incite_live = false
					_ev("incite", {"u": t, "by": me})
		"truce":
			var q4: int = ctx.aim_owner
			if q4 >= 0 and q4 != me and players[q4].alive and not (players[q4].truce as Array).has(me):
				(players[q4].truce as Array).append(me)
				_ev("truce", {"from": me, "to": q4, "on": true})
		"crown_take":
			_set_crown(me, true)
		"crown_drop":
			if crown >= 0:
				_set_crown(-1, false)
		"equalize":
			var al := alive_ids()
			var tot := 0
			for q5 in al:
				tot += int(players[q5].hp)
			var avg := int(ceil(float(tot) / float(al.size())))
			var changes: Array = []
			for q6 in al:
				var old_hp: int = players[q6].hp
				var nh := mini(int(players[q6].max_hp), avg)
				if nh != old_hp:
					players[q6].hp = nh
					changes.append([q6, old_hp, nh])
			_ev("equalize", {"changes": changes, "to": avg})
		"glory":
			_gain_glory(me, "card")
		"break":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t) and armor_up(minions[t]):
					minions[t].armor = false
					_ev("armor", {"u": t, "by": me, "src": int(ctx.src)})
		"mana":
			players[me].mana = int(players[me].mana) + int(e.n)
		_:
			push_warning("知らない効果: %s" % str(e.do))


# =====================================================================
# 死亡と脱落
# =====================================================================
func _deaths() -> void:
	var n := players.size()
	for _guard in 50:
		var dead: Array = []
		for i in n:
			for u in players[(turn + i) % n].board:
				var m: Dictionary = minions[u]
				if int(m.hp) <= 0 or bool(m.doomed):
					dead.append(m)
		if dead.is_empty():
			break
		for m in dead:
			(players[m.owner].board as Array).erase(m.uid)
			minions.erase(m.uid)
			_mpub.erase(m.uid)
			stats.deaths += 1
			_ev("die", {"u": m.uid, "p": m.owner, "card": m.card})
		_sync()
	_check_players()


func _check_players() -> void:
	if over:
		return
	for p in players:
		if p.alive and int(p.hp) <= 0:
			_eliminate(p.id)
	var alive := alive_ids()
	if alive.size() <= 1 and not over:
		_finish(alive[0] if alive.size() == 1 else -1)


## 脱落：盤面と手札は片付ける。王冠を持っていたら卓の真ん中へ戻る。
func _eliminate(pid: int) -> void:
	var p: Dictionary = players[pid]
	p.alive = false
	p.elim_round = round_no
	for u in p.board:
		minions.erase(u)
		_mpub.erase(u)
	(p.board as Array).clear()
	(p.hand as Array).clear()
	stats.elim_order.append(pid)
	stats.elim_rounds.append(round_no)
	if int(last_src.get(pid, -1)) < 0:
		stats.fatigue_elims += 1
	_ev("out", {"p": pid, "round": round_no, "by": int(last_hitter.get(pid, -1))})
	if crown == pid:
		_set_crown(-1, false)
	_sync()


# =====================================================================
# 試験・道具用（遊びの中では使わない）
# =====================================================================
## 山札も手札もない n 人の卓を作る（3ラウンド目・席0の手番・マナ10）。盤面を直接組む試験の土台。
func dbg_blank(n: int, seed_value: int = 1) -> void:
	rng = Rng.mix(seed_value)
	_make_players(n, 0)
	turn = 0
	round_no = 3
	for p in players:
		p.mana = MAX_MANA
		p.mana_max = MAX_MANA


## 手下を直接置く。ready＝すぐ攻撃できる状態か。
func dbg_spawn(pid: int, cid: String, front: bool = true, ready: bool = true) -> int:
	var uid := _spawn(pid, cid, front)
	if uid > 0 and ready:
		minions[uid].sick = false
	return uid
