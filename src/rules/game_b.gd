extends RefCounted
## レガリオン ルールB「レガリアの卓」のエンジン。画面を持たず、同じ種と同じ操作から必ず同じ結果になる。
## 決まりの正本は design/rule-b.md。画面（table_view）が使う名前はルールAのエンジン（game.gd）にそろえてある。
##
##   var g = GameB.new()
##   g.setup(decks, first, seed)
##   手番の人：g.apply({"k": "play", "i": 手札の位置, "aim": 対象}) ／ {"k": "atk", "u": ユニット, "aim": 対象} ／ {"k": "end"}
##   攻撃された人（g.pend が空でない間だけ）：{"k": "blk", "u": ブロックするユニット} ／ {"k": "pass"} ／ {"k": "trap", "i": 伏せた罠の位置}
##   いま操作する人は g.actor()。
## 対象は整数1つ：ユニットは uid（1以上）、顔は F(pid)＝-(pid+1)、なしは 0。
##
## 規則の要点：
##   ライフ25。誰かが0になった瞬間、レガリアを持っている人の勝ち。レガリアは持ち主（真ん中なら誰でも）の顔にダメージを与えた人へ移る。
##   マナは無く、手番ごとにポイント1。札はコスト0か1、レガリア札は持っている間だけ。使わなかった手番は終わりに1枚引く。
##   攻撃は顔かユニット。守る側は好きなユニットでブロックできる（疲労なし・体力が続くかぎり何回でも）。
##   罠は2枚まで伏せる（自動／手動）。刻印はレガリアに付き、持ち主に効く（3つまで）。

const Cards = preload("cards.gd")
const Rng = preload("rng.gd")

const MAX_BOARD := 6
const MAX_HAND := 9
const MAX_TRAPS := 2
const MAX_SEALS := 3

## 人数ごとの上書き（setup で cfg に重ねる）。先手が有利だったため、後ろの席は開始時に1枚多い：
## 3人は2・3番手、4人は3・4番手、5人は3〜5番手。あわせて1番手は最初の手番に引かない（first_skip_draw）。
const BY_PLAYERS := {3: {"extra_from": 1}, 4: {"extra_from": 2}, 5: {"extra_from": 2}}

var is_b := true
var cfg := {
	"hp": 25,
	"start_hand": 4,
	"extra_from": 99,          # 手番の順番がこれ以上の人は開始時にさらに1枚
	"max_rounds": 40,          # 安全弁。超えたら持ち主（いなければライフの多い人）の勝ち
	"crowned_finish": false,   # 変種：とどめは手番の始めからレガリアを持っていた人だけ（ほかはライフ1で止まる）
	"unspent_draw": true,      # ポイントを使わなかった手番は終わりに1枚引く
	"peace_rounds": 0,         # この周までは誰も攻撃できない。既定は切
	"first_skip_draw": true,   # 1番手は最初の手番に引かない（先手の有利を削る）
	"glory_to_win": 0,         # 画面の都合（威光は無い）
	"crown_lock_round": 0,
}

var players: Array = []       # {id, hp, max_hp, alive, deck, hand, board, traps, used, order, dry, glory, truce, fatigue}
var minions: Dictionary = {}  # uid -> {uid, card, owner, atk, hp, max_hp, kw, tkw, tatk, sick, attacks, doomed, armor, front}
var turn := -1
var round_no := 0
var crown := -1               # レガリアを持つ席。-1 は卓の真ん中
var crown_at_start := -1      # この手番が始まったときの持ち主
var seals: Array = []         # レガリアの刻印（card id。古い順）
var pend: Dictionary = {}     # 返事待ちの攻撃 {u, aim, def}
var over := false
var winner := -1
var victim := -1
var glory_win := false
var timeout := false
var turns_taken := 0
var next_uid := 1
var rng := 1
var last_hitter: Dictionary = {}
var stats: Dictionary = {}

var rec := false
var events: Array = []
var _mpub: Dictionary = {}
var _ppub: Array = []
var _negated := false


func board_limit() -> int:
	return clampi(int(cfg.get("board_limit", MAX_BOARD)), 3, 7)


func hand_limit() -> int:
	return clampi(int(cfg.get("hand_limit", MAX_HAND)), 5, 10)


func _init(over_cfg: Dictionary = {}) -> void:
	cfg = cfg.duplicate()
	for k in over_cfg:
		cfg[k] = over_cfg[k]
	_reset_stats()


func _reset_stats() -> void:
	stats = {"turns": 0, "attacks": 0, "blocks": 0, "prompts": 0, "cards_played": 0, "face_damage": 0, "crown_moves": 0,
		"deaths": 0, "trap_fires": 0, "seals": 0, "r_drawn": 0, "r_played": 0, "idle_turns": 0, "pierce": 0,
		"poison_kills": 0, "first_saves": 0, "armor_blocks": 0, "win_kind": "", "first_holder": -1, "held_turns": {},
		"glory_gains": 0, "elim_order": [], "elim_rounds": [], "fatigue_elims": 0,
		"r1_hit": {}, "first_move_round": 0}   # 1周目に各自が顔に受けたダメージ／レガリアが最初に動いた周


# =====================================================================
# 対象のかたち
# =====================================================================
static func F(pid: int) -> int:
	return -(pid + 1)


static func is_face(t: int) -> bool:
	return t < 0


static func pid_of(t: int) -> int:
	return -t - 1


func owner_of(t: int) -> int:
	if t < 0:
		return -t - 1
	if t > 0 and minions.has(t):
		return int(minions[t].owner)
	return -1


## いま操作する人（攻撃の返事待ちなら守る側、それ以外は手番の人）。
func actor() -> int:
	return int(pend.def) if not pend.is_empty() else turn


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


## ユニットのいまのキーワード（この手番だけの付与と、盾の刻印の守護を含む）。
func kws_of(m: Dictionary) -> Array:
	var out: Array = (m.kw as Array) + (m.tkw as Array)
	if not out.has("guard") and crown == int(m.owner) and seal_count("shield") > 0:
		out.append("guard")
	return out


## 画面に見せるユニットの姿。
func pub(m: Dictionary) -> Dictionary:
	var tk: Array = (m.tkw as Array).duplicate()
	var all := kws_of(m)
	if all.has("guard") and not (m.kw as Array).has("guard") and not tk.has("guard"):
		tk.append("guard")
	return {"uid": m.uid, "card": m.card, "owner": m.owner, "atk": atk_of(m), "hp": m.hp, "max_hp": m.max_hp,
		"kw": all, "tkw": tk, "tatk": m.tatk, "armor": armor_up(m), "front": true, "sick": m.sick, "attacks": m.attacks,
		"max_attacks": max_attacks(m), "incited": false}


func ppub(p: Dictionary) -> Dictionary:
	var pid: int = p.id
	return {"p": pid, "hp": p.hp, "mana": points_left(pid) if pid == turn else points_max(pid), "mana_max": points_max(pid),
		"hand": (p.hand as Array).size(), "deck": (p.deck as Array).size(), "glory": 0, "alive": true, "fatigue": 0,
		"truce": [], "traps": (p.traps as Array).size()}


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
		if int(cfg.extra_from) == 99:
			cfg[k] = BY_PLAYERS[n][k]
	rng = Rng.mix(seed_value)
	_make_players(n, first)
	for i in n:
		var deck: Array = (decks[i] as Array).duplicate()
		_shuffle(deck)
		players[i].deck = deck
	for p in players:
		_draw(p.id, int(cfg.start_hand))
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
	seals.clear()
	pend = {}
	next_uid = 1
	over = false
	winner = -1
	victim = -1
	timeout = false
	crown = -1
	crown_at_start = -1
	turns_taken = 0
	last_hitter.clear()
	_reset_stats()
	for i in n:
		players.append({"id": i, "hp": int(cfg.hp), "max_hp": int(cfg.hp), "alive": true, "deck": [], "hand": [], "board": [],
			"traps": [], "used": 0, "order": (i - first + n) % n, "dry": false, "glory": 0, "truce": [], "fatigue": 0})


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
	g.crown_at_start = crown_at_start
	g.seals = seals.duplicate()
	g.pend = pend.duplicate()
	g.over = over
	g.winner = winner
	g.victim = victim
	g.timeout = timeout
	g.turns_taken = turns_taken
	g.next_uid = next_uid
	g.rng = rng
	g.last_hitter = last_hitter.duplicate()
	return g


## pid から見える範囲の写し：ほかの人の伏せた罠は中身が分からない（開かない札に置き換える）。
func clone_for(pid: int) -> RefCounted:
	var g = clone()
	for p in g.players:
		if int(p.id) != pid:
			var hidden: Array = []
			for _t in p.traps:
				hidden.append("?")
			p.traps = hidden
	return g


# =====================================================================
# 操作の入口
# =====================================================================
func apply(c: Dictionary) -> bool:
	if over:
		return false
	var ok := false
	var k := String(c.get("k", ""))
	if not pend.is_empty():
		match k:
			"blk":
				ok = _respond_block(int(c.get("u", 0)))
			"pass":
				ok = _respond_pass()
			"trap":
				ok = _respond_trap(int(c.get("i", -1)))
	else:
		match k:
			"play":
				ok = _play(int(c.get("i", -1)), int(c.get("aim", 0)))
			"atk":
				ok = _attack(int(c.get("u", 0)), int(c.get("aim", 0)))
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
		out.append(p.id)
	return out


func opponents(pid: int) -> Array:
	var out: Array = []
	for p in players:
		if p.id != pid:
			out.append(p.id)
	return out


func seal_count(fx: String) -> int:
	var n := 0
	for cid in seals:
		if String(Cards.get_card(cid).get("seal", "")) == fx:
			n += 1
	return n


func has_kw(m: Dictionary, kw: String) -> bool:
	if (m.kw as Array).has(kw) or (m.tkw as Array).has(kw):
		return true
	return kw == "guard" and crown == int(m.owner) and seal_count("shield") > 0


## いまの攻撃（強化・この手番だけの分・剣の刻印）。
func atk_of(m: Dictionary) -> int:
	var a: int = int(m.atk) + int(m.tatk)
	if crown == int(m.owner):
		a += seal_count("sword")
	return maxi(0, a)


func max_attacks(m: Dictionary) -> int:
	return 2 if has_kw(m, "frenzy") else 1


func attacks_left(m: Dictionary) -> int:
	return maxi(0, max_attacks(m) - int(m.attacks))


func armor_up(m: Dictionary) -> bool:
	return bool(m.armor) and has_kw(m, "armor")


func points_max(pid: int) -> int:
	return 2 if (crown == pid and seal_count("twin") > 0) else 1


func points_left(pid: int) -> int:
	return maxi(0, points_max(pid) - int(players[pid].used))


func crown_locked() -> bool:
	return false


func can_move(_uid: int, _to_front: bool) -> bool:
	return false


func _alive(m: Dictionary) -> bool:
	return minions.has(m.uid) and int(m.hp) > 0 and not bool(m.doomed)


func can_attack(uid: int) -> bool:
	if over or not pend.is_empty() or not minions.has(uid):
		return false
	var m: Dictionary = minions[uid]
	if int(m.owner) != turn or int(m.attacks) >= max_attacks(m) or atk_of(m) <= 0:
		return false
	if bool(m.sick) and not has_kw(m, "charge"):
		return false
	return round_no > int(cfg.peace_rounds)


## uid のユニットが狙える対象：相手の顔と、相手のユニット（忍びは狙えない）。
func attack_targets(uid: int) -> Array:
	var out: Array = []
	if not can_attack(uid):
		return out
	var m: Dictionary = minions[uid]
	for q in opponents(int(m.owner)):
		out.append(F(q))
		for u in players[q].board:
			if not has_kw(minions[u], "stealth"):
				out.append(u)
	return out


## uid が aim を攻撃したとき、守る側がブロックに出せるユニット。
func blockers_for(uid: int, aim: int) -> Array:
	var out: Array = []
	var d := owner_of(aim)
	if d < 0 or not minions.has(uid):
		return out
	var a: Dictionary = minions[uid]
	if aim > 0 and has_kw(a, "snipe"):
		return out
	var sneaky := has_kw(a, "stealth")
	for u in players[d].board:
		if u == aim:
			continue
		var m: Dictionary = minions[u]
		if not _alive(m):
			continue
		if sneaky and not has_kw(m, "guard"):
			continue
		out.append(u)
	return out


## pid の伏せた罠のうち、手動で開けるものの位置。
func manual_traps(pid: int) -> Array:
	var out: Array = []
	var tr: Array = players[pid].traps
	for i in tr.size():
		if bool(Cards.get_card(tr[i]).get("trap", {}).get("manual", false)):
			out.append(i)
	return out


## 王殺し：レガリアを持つ相手（その顔とユニット）を攻撃するときの +2。
func regicide_bonus(m: Dictionary, target_owner: int) -> int:
	if crown < 0 or crown == int(m.owner) or target_owner != crown or not has_kw(m, "regicide"):
		return 0
	return 2


## by が target の顔にダメージを与えたらレガリアが動くか。
func would_steal(by: int, target: int) -> bool:
	return by >= 0 and by != target and crown != by and (crown < 0 or crown == target)


func aims(pid: int, spec: String) -> Array:
	var out: Array = []
	match spec:
		"ally":
			out = (players[pid].board as Array).duplicate()
		"foe":
			for q in opponents(pid):
				out.append_array(players[q].board)
		"rival":
			for q in opponents(pid):
				out.append(F(q))
	return out


func play_aims(i: int) -> Array:
	var p: Dictionary = players[turn]
	if i < 0 or i >= (p.hand as Array).size():
		return []
	return aims(turn, String(Cards.get_card(p.hand[i]).aim))


## 出せない理由（出せるなら ""）。対象は見ない。
func why_not_play(i: int) -> String:
	if over:
		return "もう終わっている"
	if not pend.is_empty():
		return "攻撃の返事待ち"
	var p: Dictionary = players[turn]
	if i < 0 or i >= (p.hand as Array).size():
		return "札が無い"
	var c: Dictionary = Cards.get_card(p.hand[i])
	if bool(c.get("reg", false)) and crown != turn:
		return "レガリアを持っていない"
	if int(c.cost) >= 1 and points_left(turn) < 1:
		return "この手番のポイントはもう使った"
	match String(c.kind):
		"m":
			if (p.board as Array).size() >= board_limit():
				return "場がいっぱい（%d体まで）" % board_limit()
		"t":
			if (p.traps as Array).size() >= MAX_TRAPS:
				return "罠は%d枚まで" % MAX_TRAPS
		"s":
			if String(c.aim) != "" and aims(turn, String(c.aim)).is_empty():
				return "対象がいない"
			for e in c.get("play", []):
				if String(e.do) == "crown_take" and crown == turn:
					return "もうレガリアを持っている"
	return ""


func affordable(i: int) -> bool:
	return why_not_play(i) == ""


func needs_aim(i: int) -> bool:
	return not play_aims(i).is_empty()


func can_play(i: int, aim: int = 0) -> bool:
	if not affordable(i):
		return false
	var c: Dictionary = Cards.get_card(players[turn].hand[i])
	if String(c.aim) == "":
		return true
	return aims(turn, String(c.aim)).has(aim)


## 戦闘の見積もり（ブロックされなかった場合）。can_block＝守る側にブロックできるユニットがいる。
func preview(uid: int, aim: int) -> Dictionary:
	var out := {"dmg": 0, "counter": 0, "kills": false, "dies": false, "t_armor": false, "a_armor": false, "pierce": 0,
		"first": 0, "poison": false, "regicide": 0, "face": false, "steal": false, "lethal": false, "can_block": false}
	var q := owner_of(aim)
	if not minions.has(uid) or q < 0:
		return out
	if aim > 0:
		out = fight_preview(uid, aim)
	else:
		var a: Dictionary = minions[uid]
		var reg := regicide_bonus(a, q)
		var da := atk_of(a) + reg
		out.regicide = reg
		out.dmg = da
		out.face = true
		out.steal = da > 0 and would_steal(int(a.owner), q)
		out.lethal = da >= int(players[q].hp)
	out["can_block"] = not blockers_for(uid, aim).is_empty()
	return out


## a_uid が t_uid と戦ったとき（a が攻撃側）の見積もり。状態は変えない。
func fight_preview(a_uid: int, t_uid: int) -> Dictionary:
	var out := {"dmg": 0, "counter": 0, "kills": false, "dies": false, "t_armor": false, "a_armor": false, "pierce": 0,
		"first": 0, "poison": false, "regicide": 0, "face": false, "steal": false, "lethal": false, "can_block": false}
	if not minions.has(a_uid) or not minions.has(t_uid):
		return out
	var a: Dictionary = minions[a_uid]
	var t: Dictionary = minions[t_uid]
	var q: int = t.owner
	var reg := regicide_bonus(a, q)
	var da := atk_of(a) + reg
	var dt := atk_of(t)
	out.regicide = reg
	out.dmg = da
	out.counter = dt
	var fa := has_kw(a, "first")
	var ft := has_kw(t, "first")
	var first := 1 if (fa and not ft) else (-1 if (ft and not fa) else 0)
	out.first = first
	var ts := [int(t.hp), armor_up(t), false]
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
	p.used = 0
	crown_at_start = crown
	if crown == turn:
		stats.held_turns[turn] = int(stats.held_turns.get(turn, 0)) + 1
	for u in p.board:
		var m: Dictionary = minions[u]
		m.sick = false
		m.attacks = 0
	_ev("turn", {"p": turn, "round": round_no})
	_sync()
	# 刻印：茨（持ち主は手番の始めに1ダメージ）
	if crown == turn:
		var th := seal_count("thorn")
		if th > 0:
			_ev("seal_fire", {"fx": "thorn", "p": turn})
			_hit_face(turn, th, -1, 0, "seal")
			if over:
				return
	for u in (p.board as Array).duplicate():
		if over or not minions.has(u):
			break
		_fire(u, "turn_start", 0)
	_deaths()
	if over:
		return
	var extra := seal_count("harvest") if crown == turn else 0
	if extra > 0:
		_ev("seal_fire", {"fx": "harvest", "p": turn})
	if not (bool(cfg.first_skip_draw) and turns_taken == 1):
		_draw(turn, 1 + extra)
	_after()


func _end_turn() -> bool:
	if over or not pend.is_empty():
		return false
	var pid := turn
	var p: Dictionary = players[pid]
	for u in (p.board as Array).duplicate():
		if over or not minions.has(u):
			break
		_fire(u, "turn_end", 0)
	_deaths()
	if over:
		return true
	# 刻印：血税（持ち主の手番の終わりに、ほかの全員の顔に1ダメージ）
	if crown == pid:
		var tx := seal_count("tax")
		if tx > 0:
			_ev("seal_fire", {"fx": "tax", "p": pid})
			for q in opponents(pid):
				_hit_face(q, tx, pid, 0, "seal")
				if over:
					return true
	if int(p.used) == 0:
		stats.idle_turns += 1
		if bool(cfg.unspent_draw):
			_draw(pid, 1)
	_ev("turn_end", {"p": pid})
	_advance()
	return true


func _advance() -> void:
	if over:
		return
	for u in minions:
		var m: Dictionary = minions[u]
		m.tatk = 0
		(m.tkw as Array).clear()
	var n := players.size()
	var cur_order: int = players[turn].order
	var nxt := (turn + 1) % n
	if int(players[nxt].order) <= cur_order:
		round_no += 1
	turn = nxt
	if round_no > int(cfg.max_rounds):
		timeout = true
		var best := crown
		if best < 0:
			# 持ち主がいない：ライフのいちばん多い人（同点なら手番の順が早い人）
			for p in players:
				if best < 0 or int(p.hp) > int(players[best].hp) \
						or (int(p.hp) == int(players[best].hp) and int(p.order) < int(players[best].order)):
					best = p.id
		_finish(best)
		return
	_begin_turn()


func _after() -> void:
	_deaths()


func _finish(w: int) -> void:
	if over:
		return
	over = true
	winner = w
	pend = {}
	if w == turn:
		stats.win_kind = "held" if crown_at_start == w else "steal_turn"
	else:
		stats.win_kind = "off"
	_ev("over", {"winner": w, "victim": victim, "glory": false, "timeout": timeout})


# =====================================================================
# 引く
# =====================================================================
func _draw(pid: int, n: int) -> void:
	var p: Dictionary = players[pid]
	for i in n:
		if (p.deck as Array).is_empty():
			if not bool(p.dry):
				p.dry = true
				_ev("empty", {"p": pid})
		else:
			_gain_card(pid, String((p.deck as Array).pop_back()))


func _gain_card(pid: int, cid: String) -> void:
	var p: Dictionary = players[pid]
	if (p.hand as Array).size() >= hand_limit():
		_ev("burn", {"p": pid, "card": cid})
	else:
		(p.hand as Array).append(cid)
		if bool(Cards.get_card(cid).get("reg", false)):
			stats.r_drawn += 1
		_ev("draw", {"p": pid, "card": cid})


# =====================================================================
# 札を出す
# =====================================================================
func _spawn(pid: int, cid: String) -> int:
	var p: Dictionary = players[pid]
	if (p.board as Array).size() >= board_limit():
		return 0
	var c: Dictionary = Cards.get_card(cid)
	var uid := next_uid
	next_uid += 1
	minions[uid] = {"uid": uid, "card": cid, "owner": pid, "atk": int(c.atk), "hp": int(c.hp), "max_hp": int(c.hp),
		"kw": (c.kw as Array).duplicate(), "tkw": [], "tatk": 0, "front": true, "sick": true, "attacks": 0,
		"doomed": false, "armor": (c.kw as Array).has("armor")}
	(p.board as Array).append(uid)
	_ev("summon", {"u": uid, "p": pid, "card": cid, "front": true})
	_sync()
	return uid


func _play(i: int, aim: int) -> bool:
	if not can_play(i, aim):
		return false
	var pid := turn
	var p: Dictionary = players[pid]
	var cid: String = p.hand[i]
	var c: Dictionary = Cards.get_card(cid)
	if String(c.aim) == "":
		aim = 0
	(p.hand as Array).remove_at(i)
	if int(c.cost) >= 1:
		p.used = int(p.used) + 1
	stats.cards_played += 1
	if bool(c.get("reg", false)):
		stats.r_played += 1
	_ev("play", {"p": pid, "card": cid, "i": i, "aim": aim, "front": true, "kind": c.kind})
	_sync()
	var ctx := {"me": pid, "src": 0, "aim": aim, "aim_owner": owner_of(aim)}
	match String(c.kind):
		"m":
			ctx.src = _spawn(pid, cid)
			if c.has("play"):
				_run(c.play, ctx, true)
			_deaths()
			if not over and int(ctx.src) > 0 and minions.has(ctx.src):
				_traps_foe_unit(pid, int(ctx.src))
		"s":
			_run(c.get("play", []), ctx, true)
		"t":
			(p.traps as Array).append(cid)
			_ev("trap_set", {"p": pid, "card": cid, "slot": (p.traps as Array).size() - 1})
		"e":
			_engrave(cid, pid)
	_ev("play_end", {"p": pid, "card": cid, "kind": c.kind})
	_after()
	return true


func _engrave(cid: String, by: int) -> void:
	seals.append(cid)
	var out := ""
	if seals.size() > MAX_SEALS:
		out = String(seals.pop_front())
	stats.seals += 1
	_ev("seal", {"card": cid, "by": by, "out": out, "list": seals.duplicate()})


# =====================================================================
# 罠
# =====================================================================
## q の伏せた罠 idx を開く。
func _fire_trap(q: int, idx: int, ctx: Dictionary, manual: bool) -> void:
	var tr: Array = players[q].traps
	var cid: String = tr[idx]
	tr.remove_at(idx)
	stats.trap_fires += 1
	_ev("trap", {"p": q, "card": cid, "slot": idx, "manual": manual})
	_sync()
	_run(Cards.get_card(cid).get("trap", {}).get("fx", []), ctx, true)


## q の伏せた罠のうち、条件 when の最初の1枚の位置（無ければ -1）。
func _find_trap(q: int, when: String) -> int:
	var tr: Array = players[q].traps
	for i in tr.size():
		var t: Dictionary = Cards.get_card(tr[i]).get("trap", {})
		if not bool(t.get("manual", false)) and String(t.get("when", "")) == when:
			return i
	return -1


## 自動の罠「相手がユニットを出したとき」。手番の次の席から順に見る。
func _traps_foe_unit(by: int, uid: int) -> void:
	var n := players.size()
	for k in range(1, n):
		var q := (by + k) % n
		while not over and minions.has(uid):
			var idx := _find_trap(q, "foe_unit")
			if idx < 0:
				break
			_fire_trap(q, idx, {"me": q, "src": 0, "aim": uid, "aim_owner": by, "entered": uid, "thief": by}, false)
			_deaths()
		if over or not minions.has(uid):
			return


# =====================================================================
# 攻撃
# =====================================================================
## 順：攻撃を宣言 → 攻撃側の「攻撃するたび」→ 守る側の自動の罠 →（残っていれば）守る側の返事 → 戦闘か顔へのダメージ。
func _attack(uid: int, aim: int) -> bool:
	if not pend.is_empty() or not attack_targets(uid).has(aim):
		return false
	var m: Dictionary = minions[uid]
	var d := owner_of(aim)
	m.attacks = int(m.attacks) + 1
	stats.attacks += 1
	_ev("atk", {"u": uid, "aim": aim})
	_fire(uid, "attack", aim)
	_sync()
	while not over and _alive(m):
		var idx := _find_trap(d, "attacked")
		if idx < 0:
			break
		_fire_trap(d, idx, {"me": d, "src": 0, "aim": aim, "aim_owner": d, "attacker": uid, "thief": int(m.owner)}, false)
		_deaths()
	if over or not _alive(m) or (aim > 0 and not minions.has(aim)):
		_finish_attack(uid)
		return true
	if blockers_for(uid, aim).is_empty() and manual_traps(d).is_empty():
		_resolve_attack(uid, aim, 0)
		return true
	pend = {"u": uid, "aim": aim, "def": d}
	stats.prompts += 1
	_ev("pend", {"u": uid, "aim": aim, "def": d})
	return true


func _respond_block(u: int) -> bool:
	if not blockers_for(int(pend.u), int(pend.aim)).has(u):
		return false
	_resolve_attack(int(pend.u), int(pend.aim), u)
	return true


func _respond_pass() -> bool:
	_resolve_attack(int(pend.u), int(pend.aim), 0)
	return true


func _respond_trap(i: int) -> bool:
	var d: int = pend.def
	if not manual_traps(d).has(i):
		return false
	var uid: int = pend.u
	var aim: int = pend.aim
	var m: Dictionary = minions[uid]
	_negated = false
	_fire_trap(d, i, {"me": d, "src": 0, "aim": aim, "aim_owner": d, "attacker": uid, "thief": int(m.owner)}, true)
	_deaths()
	if over:
		return true
	if _negated:
		_negated = false
		_ev("negate", {"u": uid})
		_finish_attack(uid)
		return true
	if not minions.has(uid) or (aim > 0 and not minions.has(aim)):
		_finish_attack(uid)
		return true
	# 攻撃は続く：まだ選べるものが無ければそのまま通す
	if blockers_for(uid, aim).is_empty() and manual_traps(d).is_empty():
		_resolve_attack(uid, aim, 0)
	return true


func _resolve_attack(uid: int, aim: int, blocker: int) -> void:
	pend = {}
	if minions.has(uid) and not over:
		var m: Dictionary = minions[uid]
		if blocker > 0 and minions.has(blocker):
			stats.blocks += 1
			_ev("block", {"u": blocker, "by": uid})
			_fight(m, minions[blocker])
		elif aim < 0:
			var q := pid_of(aim)
			_hit_face(q, atk_of(m) + regicide_bonus(m, q), int(m.owner), uid, "atk")
		elif minions.has(aim):
			_fight(m, minions[aim])
	_finish_attack(uid)


func _finish_attack(uid: int) -> void:
	pend = {}
	_sync()
	_ev("atk_end", {"u": uid})
	_after()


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
		_strike(a, t, da, true)
		_strike(t, a, dt, false)
	var t_dead := not _alive(t)
	var a_dead := not _alive(a)
	# 相討ちでは起きない
	if t_dead and not a_dead and not over:
		_fire(int(a.uid), "kill", int(t.uid))
	if a_dead and not t_dead and not over and minions.has(t.uid):
		_fire(int(t.uid), "kill", int(a.uid))


## 戦闘の一撃：x が y に n。鎧に防がれたらダメージ0で、猛毒も貫通も働かない。attacking＝攻撃した側（貫通はこのときだけ）。
func _strike(x: Dictionary, y: Dictionary, n: int, attacking: bool) -> void:
	if n <= 0 or over:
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
		if ex > 0:
			stats.pierce += ex
			_ev("pierce", {"u": x.uid, "p": y.owner, "n": ex})
			_hit_face(int(y.owner), ex, int(x.owner), int(x.uid), "pierce")


## ユニットにダメージ。割れていない鎧があれば鎧が割れてダメージ0。通ったら true。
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


## 顔にダメージ。by（-1 は刻印など相手のいないもの）が持ち主（真ん中なら誰でも）の顔に与えたらレガリアが動く。
## 0になった瞬間に決着（その時の持ち主の勝ち）。罠や誘発はそのあと。
func _hit_face(pid: int, n: int, by: int, src: int, kind: String) -> void:
	var p: Dictionary = players[pid]
	if n <= 0 or over:
		return
	p.hp = int(p.hp) - n
	_ev("hit", {"aim": F(pid), "n": n, "by": by, "src": src, "kind": kind})
	var moved_from := -2
	if by >= 0 and by != pid:
		stats.face_damage += n
		if round_no == 1:
			stats.r1_hit[pid] = int(stats.r1_hit.get(pid, 0)) + n
		last_hitter[pid] = by
		if crown < 0 or crown == pid:
			moved_from = crown
			_move_crown(by)
	if int(p.hp) <= 0 and bool(cfg.crowned_finish):
		# 変種：とどめを刺せるのは、手番の始めからレガリアを持っていた人の手番だけ
		if not (by >= 0 and by == turn and crown_at_start == by and crown == by):
			p.hp = 1
			_ev("spared", {"p": pid})
	if int(p.hp) <= 0:
		_decide(pid)
		return
	if moved_from != -2:
		_crown_triggers(moved_from, by)


## pid が0になった：その時の持ち主の勝ち。持ち主自身なら、最後に顔へダメージを与えた人へ移して勝ち。
## そういう人がいなければライフのいちばん多い人（同点なら、0になった人の次の席から手番の順に近い人）。
func _decide(pid: int) -> void:
	if over:
		return
	var w := crown
	if w < 0 or w == pid:
		w = int(last_hitter.get(pid, -1))
		if w < 0 or w == pid:
			w = -1
			var n := players.size()
			for k in range(1, n):
				var q := (pid + k) % n
				if w < 0 or int(players[q].hp) > int(players[w].hp):
					w = q
		_move_crown(w)
	victim = pid
	_sync()
	_finish(w)


func _move_crown(pid: int) -> void:
	if crown == pid:
		return
	var old := crown
	crown = pid
	stats.crown_moves += 1
	if int(stats.first_holder) < 0:
		stats.first_holder = pid
		stats.first_move_round = round_no
	_ev("crown", {"from": old, "to": pid, "forced": false})
	_sync()


## レガリアが old から to へ移ったあと：まず得た人のユニットの「レガリアを得るたび」、そのあと奪われた人の罠（偽りの王冠）。
## 自分の効果が先・相手の罠はあと（ユニットを出したときと同じ順）。罠で取り返されても「得た」回数は1回と数える。
## 罠の中でまたレガリアが動いたら、その移動のぶんはこの関数が入れ子で呼ばれて同じ順に進む。
func _crown_triggers(old: int, to: int) -> void:
	for u in (players[to].board as Array).duplicate():
		if over or crown != to:
			break
		if minions.has(u):
			_fire(u, "crowned", 0)
	if old >= 0 and old != to:
		while not over and crown == to:
			var idx := _find_trap(old, "lose_regalia")
			if idx < 0:
				break
			_fire_trap(old, idx, {"me": old, "src": 0, "aim": F(to), "aim_owner": to, "thief": to}, false)


# =====================================================================
# 効果
# =====================================================================
func _fire(uid: int, kind: String, aim: int) -> void:
	if not minions.has(uid):
		return
	var m: Dictionary = minions[uid]
	var on: Dictionary = Cards.get_card(m.card).get("on", {})
	if not on.has(kind) or over:
		return
	var ctx := {"me": int(m.owner), "src": uid, "aim": aim, "aim_owner": owner_of(aim)}
	for e in on[kind]:
		if e.has("if") and not _cond(e["if"], ctx):
			return
	_ev("trig", {"u": uid, "kind": kind})
	_run(on[kind], ctx, kind == "turn_start" or kind == "turn_end")


func _run(effects: Array, ctx: Dictionary, resolve: bool) -> void:
	for e in effects:
		if over:
			return
		if e.has("if") and not _cond(e["if"], ctx):
			continue
		_do(e, ctx)
		_sync()
		if resolve:
			_deaths()


func _cond(c, ctx: Dictionary) -> bool:
	match String(c):
		"crowned":
			return crown == int(ctx.me)
	push_warning("知らない条件: %s" % str(c))
	return false


func _sel(to: String, ctx: Dictionary) -> Array:
	var me: int = ctx.me
	var out: Array = []
	match to:
		"aim":
			var a: int = ctx.aim
			if a < 0 or (a > 0 and minions.has(a)):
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
		"foes":
			for q in opponents(me):
				out.append_array(players[q].board)
		"attacker":
			var au: int = ctx.get("attacker", 0)
			if au > 0 and minions.has(au):
				out.append(au)
		"entered":
			var eu: int = ctx.get("entered", 0)
			if eu > 0 and minions.has(eu):
				out.append(eu)
		"thief":
			var th: int = ctx.get("thief", -1)
			if th >= 0:
				out.append(F(th))
	return out


func _do(e: Dictionary, ctx: Dictionary) -> void:
	var me: int = ctx.me
	match String(e.do):
		"dmg":
			var n: int = e.n
			for t in _sel(e.to, ctx):
				if t < 0:
					_hit_face(pid_of(t), n, me, int(ctx.src), "spell")
				elif minions.has(t):
					_hurt(minions[t], n, me, int(ctx.src), "spell")
		"draw":
			_draw(me, int(e.n))
		"buff":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					var m2: Dictionary = minions[t]
					m2.atk = int(m2.atk) + int(e.get("atk", 0))
					m2.hp = int(m2.hp) + int(e.get("hp", 0))
					m2.max_hp = int(m2.max_hp) + int(e.get("hp", 0))
		"tatk":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					minions[t].tatk = int(minions[t].tatk) + int(e.n)
		"kw":
			var kw: String = e.kw
			var temp: bool = bool(e.get("temp", false)) and kw != "armor"
			for t in _sel(e.to, ctx):
				if t <= 0 or not minions.has(t):
					continue
				var m3: Dictionary = minions[t]
				if temp:
					if not ((m3.kw as Array).has(kw) or (m3.tkw as Array).has(kw)):
						(m3.tkw as Array).append(kw)
				elif not (m3.kw as Array).has(kw):
					(m3.kw as Array).append(kw)
					(m3.tkw as Array).erase(kw)
				if kw == "armor":
					m3.armor = true
		"destroy":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					minions[t].doomed = true
		"heal":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					var m4: Dictionary = minions[t]
					var nh := mini(int(m4.max_hp), int(m4.hp) + int(e.n))
					if nh > int(m4.hp):
						_ev("heal", {"aim": t, "n": nh - int(m4.hp)})
						m4.hp = nh
		"crown_take":
			if crown != me:
				var old := crown
				_move_crown(me)
				_crown_triggers(old, me)
		"negate":
			_negated = true
		_:
			push_warning("知らない効果: %s" % str(e.do))


# =====================================================================
# 倒れたユニットの片付け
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


# =====================================================================
# 試験・道具用（遊びの中では使わない）
# =====================================================================
## 山札も手札もない n 人の卓を作る（3ラウンド目・席0の手番・ポイント未使用）。
func dbg_blank(n: int, seed_value: int = 1) -> void:
	rng = Rng.mix(seed_value)
	_make_players(n, 0)
	turn = 0
	round_no = 3
	turns_taken = n * 2 + 1   # 3周目の席0の手番（「1番手は最初の手番に引かない」に掛からないように）


## ユニットを直接置く。ready＝すぐ攻撃できる状態か。
func dbg_spawn(pid: int, cid: String, _front: bool = true, ready: bool = true) -> int:
	var uid := _spawn(pid, cid)
	if uid > 0 and ready:
		minions[uid].sick = false
	return uid
