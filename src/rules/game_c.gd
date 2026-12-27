extends RefCounted
## レガリオン ルールC「黄金の卓」のエンジン。画面を持たず、同じ種と同じ操作から必ず同じ結果になる。
## 決まりの正本は design/rule-c.md。画面（table_view）が使う名前はルールBのエンジン（game_b.gd）にそろえてある。
##
##   var g = GameC.new()
##   g.setup(decks, first, seed)
##   手番の人：g.apply({"k": "play", "i": 手札の位置, "aim": 対象}) ／ {"k": "atk", "u": ユニット, "aim": 対象} ／ {"k": "end"}
##   攻撃された人（g.pend が空でない間だけ）：{"k": "blk", "u": ブロックするユニット} ／ {"k": "pass"} ／ {"k": "trap", "i": 伏せた罠の位置}
##   いま操作する人は g.actor()。
## 対象は整数1つ：ユニットは uid（1以上）、顔は F(pid)＝-(pid+1)、なしは 0。
##
## 規則の要点（レガリアの卓との違い）：
##   攻撃で選べるのは相手プレイヤー（顔）だけ。守る側が好きなユニットでブロックする。狩猟だけは相手のユニットを選んでブロックさせる。
##   手番ごとに1ゴールド。レガリアを持って迎えた手番は、もう1枚引き、もう1ゴールド。札のコストは 0・1・2。レガリアが要る札は無い。
##   レガリアは最初、最後の席の人が持つ。1周目は準備の周：動かず、おまけも出ない。2周目から奪え、おまけが出る。
##   キーワードは 突撃・忍び・猛毒・不屈・狩猟・連撃。戴冠＝持っている間だけ働く行。

const Cards = preload("cards.gd")
const Rng = preload("rng.gd")

const MAX_BOARD := 6
const MAX_HAND := 9
const MAX_TRAPS := 2
const MAX_SEALS := 3

var is_b := true      # 画面の分岐：攻撃の返事（ブロック）・罠・刻印のある卓
var is_c := true      # ルールC（ゴールド・狩猟・不屈）
var cfg := {
	"hp": 25,
	"start_hand": 4,
	"max_rounds": 40,          # 安全弁。超えたら持ち主（いなければライフの多い人）の勝ち
	"crowned_finish": false,   # 変種：とどめは手番の始めからレガリアを持っていた人だけ（ほかはライフ1で止まる）
	"unspent_draw": true,      # ゴールドを使わなかった手番は終わりに1枚引く
	"last_seat_regalia": true, # 最後の席の人がレガリアを持って始まる（切ると卓の真ん中から）
	"crown_lock_round": 0,     # この周まではレガリアが動かない
	"start_bonus": 2,          # 1周目に限り、持って迎えた手番のおまけ：0＝なし／2＝両方（既定）／1＝1枚引くだけ／3＝1ゴールドだけ
	"crown_draw": 1,           # レガリアを持って迎えた手番に、追加で引く枚数
	"crown_gold": 1,           # 同じく、追加で得るゴールド
	"steal_draw": 0,           # レガリアを手に入れた人が引く枚数
	"gold_bank": false,        # lab：使わなかったゴールドを手番の終わりに失わず、次の手番に持ち越す
	"r1_no_gold": false,       # 1周目は手番の1ゴールドが無い
	"finish_start": false,     # 誰かが0になったら、その手番の始めにレガリアを持っていた人の勝ち
	"finish_own_turn": false,  # lab：手番の人がレガリアを持って始め、その手番中に誰かが0なら勝利。それ以外の0は脱落して続行
	"last_standing": false,    # lab 勝利条件「最後の1人」：0になった人は脱落、自分以外の全員を倒した人の勝ち。レガリアは特典だけ（とどめの変種は効かない）
	"peace_rounds": 0,         # この周までは誰も攻撃できない（既定は切）
	"tired_combat": false,     # タップの卓：攻撃したユニットはタップして、次の自分の手番までブロックできない。相手のタップしたユニットは、どのユニットでも直接狙える（ブロックは挟めない）。ブロックでタップするかは block_tire
	"tired_guard": false,      # タップの卓：自分のタップしたユニットが直接狙われたとき、アンタップしているほかのユニットでブロックしてかばえる。狩猟の攻撃・かばう（cover）で向きが変わった攻撃はかばえない
	"block_tire": false,       # タップの卓：ブロックしたユニットもタップする
	"fatigue_damage": false,   # lab：空の山札から引こうとするたび、作者に1・2・3…点（各プレイヤー別）
	"fatigue": false,          # lab：攻撃かブロックをしたユニットは疲れて、次の自分の手番が始まるまでブロックできない
	"extra_from": 99,          # 手番の順番がこれ以上の人は開始時にさらに1枚（既定は使わない）
	"first_skip_draw": true,   # 1番手は最初の手番に引かない（先手の有利を削る。無いと4人で1番手の勝率が約39%）
	"first_seat_hand": 0,      # 1番手の初手の枚数に足す（席順の補正を試すための鍵。負の数で減らす）
	"last_seat_hand": 0,       # 最後の席の初手の枚数に足す（同上）
	"mid_seat_hand": 0,        # 1番手でも最後の席でもない席の初手の枚数に足す（同上）
	"glory_to_win": 0,         # 画面の都合（威光は無い）
	# 三幕の夜の「掟」（design/night.md。既定はどれも効かない）
	"law_gold": 0,             # 全員、手番ごとのゴールドに足す
	"law_atk": 0,              # すべてのユニットの攻撃に足す
	"law_underdog": false,     # ライフがいちばん少ない人（同点は全員）のユニットは攻撃+1
	"law_crown_noblock": false,  # レガリアの持ち主のユニットはブロックできない
}

var players: Array = []       # {id, hp, max_hp, alive, deck, hand, board, traps, gold, gold_turn, spent, used, next_gold, safe, order, dry, glory, truce, fatigue}
var minions: Dictionary = {}  # uid -> {uid, card, owner, atk, hp, max_hp, kw, tkw, tatk, sick, attacks, doomed, tough_used, noblock, front}
var turn := -1
var round_no := 0
var crown := -1               # レガリアを持つ席。-1 は卓の真ん中
var crown_at_start := -1      # この手番が始まったときの持ち主
var seals: Array = []         # レガリアの刻印（card id。古い順）
var pend: Dictionary = {}     # 返事待ちの攻撃 {u, aim, def, forced}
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
var _spell_negated := false
# タップした相手の攻撃を変える常在だけを索引化。先読みで全員の場を毎回走査しない。
var _tired_atk_auras: Array = []
var death_this_turn := false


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
	stats = {"turns": 0, "attacks": 0, "blocks": 0, "guards": 0, "prompts": 0, "cards_played": 0, "face_damage": 0, "crown_moves": 0,
		"deaths": 0, "trap_fires": 0, "seals": 0, "idle_turns": 0, "poison_kills": 0, "tough_saves": 0, "hunts": 0,
		"gold_gained": 0, "cost2_played": 0, "cost2_uncrowned": 0, "crowned_turns": 0, "face_hits": 0, "passes": 0,
		"win_kind": "", "first_holder": -1, "held_turns": {}, "first_move_round": 0, "r1_hit": {},
		"glory_gains": 0, "elim_order": [], "elim_rounds": [], "fatigue_elims": 0, "r_drawn": 0, "r_played": 0,
		"pierce": 0, "first_saves": 0, "armor_blocks": 0}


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


## ユニットのいまのキーワード（この手番だけの付与・戴冠・ほかのユニットからもらう分を含む）。
func kws_of(m: Dictionary) -> Array:
	var out: Array = (m.kw as Array) + (m.tkw as Array)
	var own: int = m.owner
	if crown == own:
		for k in m.c_kw:
			if not out.has(k):
				out.append(k)
		if seal_count("vigil") > 0 and not out.has("vigil"):
			out.append("vigil")
		if seal_count("flag") > 0 and not out.has("charge"):
			out.append("charge")
		if seal_count("hunt") > 0 and not out.has("hunt"):
			out.append("hunt")
	for u in players[own].board:
		var a: Dictionary = minions[u]
		if not _alive(a):
			continue
		if u != int(m.uid) and crown == own and String(a.c_aura) != "" and not out.has(a.c_aura):
			out.append(a.c_aura)
		var k := String(a.get("aura_kw", ""))
		if k != "" and (u != int(m.uid) or bool(a.get("aura_self", false))) and not out.has(k):
			out.append(k)
		var rk := String(a.get("rat_kw", ""))
		if bool(m.get("token", false)) and rk != "" and not out.has(rk):
			out.append(rk)
	for mark in m.get("lasting_kw", []):
		if not out.has(mark.kw):
			out.append(mark.kw)
	for k in m.get("combat_kw", []):
		if not out.has(k):
			out.append(k)
	return out


## 戴冠の行がいま働いているか（その札に戴冠の行があって、持ち主がレガリアを持っている）。
func crowned_on(m: Dictionary) -> bool:
	if crown != int(m.owner):
		return false
	var c: Dictionary = Cards.get_card(m.card)
	if c.has("crowned"):
		return true
	for kind in c.get("on", {}):
		for e in c.on[kind]:
			if String(e.get("if", "")) == "crowned":
				return true
	return false


## 画面に見せるユニットの姿。
func pub(m: Dictionary) -> Dictionary:
	var all := kws_of(m)
	var tk: Array = []
	for k in all:
		if not (m.kw as Array).has(k):
			tk.append(k)
	var out := {"uid": m.uid, "card": m.card, "owner": m.owner, "atk": atk_of(m), "hp": m.hp, "max_hp": m.max_hp,
		"kw": all, "tkw": tk, "tatk": m.tatk, "armor": false, "tough": tough_up(m), "front": true, "sick": m.sick,
		"attacks": m.attacks, "max_attacks": max_attacks(m), "incited": false, "noblock": not block_enabled(m),
		"slumber": has_kw(m, "slumber"), "skip_wake": bool(m.get("skip_wake", false)), "unblockable": bool(m.get("unblockable", false)),
		"return_safe": bool(m.get("return_safe", false)), "fog": bool(players[m.owner].get("fog", false)),
		"token": bool(m.get("token", false)), "no_recover": bool(m.get("no_recover", false)), "decoy": has_kw(m, "decoy"), "reduce": int(m.get("feign_by", []).size()) * 2,
		"calm": not (m.get("calm_by", []) as Array).is_empty(), "departure": (m.get("departure", []) as Array).size(), "tired": bool(m.get("tired", false)), "crowned": crowned_on(m)}
	if bool(cfg.tired_combat):
		out.tired_combat = true
	return out


func ppub(p: Dictionary) -> Dictionary:
	var pid: int = p.id
	var now: int = int(p.gold) if pid == turn else gold_next(pid)
	var top: int = int(p.gold_turn) if pid == turn else gold_next(pid)
	return {"p": pid, "hp": p.hp, "mana": now, "mana_max": top,
		"hand": (p.hand as Array).size(), "deck": (p.deck as Array).size(), "glory": 0, "alive": p.alive, "fatigue": p.fatigue,
		"truce": [], "traps": (p.traps as Array).size(), "safe": p.safe}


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
	rng = Rng.mix(seed_value)
	_make_players(n, first)
	for i in n:
		var deck: Array = (decks[i] as Array).duplicate()
		_shuffle(deck)
		players[i].deck = deck
	for p in players:
		var cards := int(cfg.start_hand)
		if int(p.order) >= int(cfg.extra_from):
			cards += 1
		if int(p.order) == 0:
			cards += int(cfg.first_seat_hand)
		if int(p.order) == n - 1:
			cards += int(cfg.last_seat_hand)
		if int(p.order) > 0 and int(p.order) < n - 1:
			cards += int(cfg.mid_seat_hand)
		_draw(p.id, maxi(0, cards))
	turn = first
	round_no = 1
	if bool(cfg.last_seat_regalia):
		crown = (first + n - 1) % n
		stats.first_holder = crown
	_ev("start", {"n": n, "first": first, "crown": crown})
	_sync()
	_begin_turn()
	_sync()


func _make_players(n: int, first: int) -> void:
	players.clear()
	minions.clear()
	_tired_atk_auras.clear()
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
	death_this_turn = false
	_reset_stats()
	for i in n:
		players.append({"id": i, "hp": int(cfg.hp), "max_hp": int(cfg.hp), "alive": true, "deck": [], "hand": [], "board": [],
			"traps": [], "gold": 0, "gold_turn": 0, "spent": 0, "used": 0, "next_gold": 0, "safe": false,
			"order": (i - first + n) % n, "dry": false, "glory": 0, "truce": [], "fatigue": 0,
			"unit_hit": false, "returned": false, "fog": false, "ward": 0, "attacked": false,
			"grave": [], "poison_bait": false, "trick": []})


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
	g._tired_atk_auras = _tired_atk_auras.duplicate()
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
	g.death_this_turn = death_this_turn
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
	# 解決中は turn を変えず、元の手番に属する罠・誘発を片付けてから送る。
	if not over and not bool(players[turn].alive):
		_advance()
	_sync()
	return ok


# =====================================================================
# 問い合わせ
# =====================================================================
func alive_ids() -> Array:
	var out: Array = []
	for p in players:
		if bool(p.alive):
			out.append(p.id)
	return out


func opponents(pid: int) -> Array:
	var out: Array = []
	for p in players:
		if p.id != pid and bool(p.alive):
			out.append(p.id)
	return out


func seal_count(fx: String) -> int:
	if seals.is_empty():
		return 0
	var n := 0
	for cid in seals:
		if String(Cards.get_card(cid).get("seal", "")) == fx:
			n += 1
	return n


## 札の数字とは別に、いまもらっているキーワードか（戴冠の行・ほかのユニットの戴冠の全体効果）。
func _granted(m: Dictionary, kw: String) -> bool:
	var own: int = m.owner
	for mark in m.get("lasting_kw", []):
		if String(mark.kw) == kw:
			return true
	if (m.get("combat_kw", []) as Array).has(kw):
		return true
	if kw == "hunt" and crown == own and seal_count("hunt") > 0:
		return true
	if kw == "vigil" and crown == own and seal_count("vigil") > 0:
		return true
	if kw == "charge" and crown == own and seal_count("flag") > 0:
		return true
	for u in players[own].board:
		var a: Dictionary = minions[u]
		if _alive(a) and (u != int(m.uid) or bool(a.get("aura_self", false))) and String(a.get("aura_kw", "")) == kw:
			return true
		if _alive(a) and bool(m.get("token", false)) and String(a.get("rat_kw", "")) == kw:
			return true
	if crown != own:
		return false
	if (m.c_kw as Array).has(kw):
		return true
	for u in players[own].board:
		if u != int(m.uid) and String(minions[u].c_aura) == kw:
			return true
	return false


func has_kw(m: Dictionary, kw: String) -> bool:
	if (m.kw as Array).has(kw) or (m.tkw as Array).has(kw):
		return true
	return _granted(m, kw)


## いまの攻撃（強化・この手番だけの分・戴冠・ほかのユニットからの分・剣の刻印）。
func atk_of(m: Dictionary) -> int:
	var own: int = m.owner
	var a: int = int(m.atk) + int(m.tatk)
	if crown == own:
		a += seal_count("sword") + int(m.c_atk) + int(m.get("c_self_atk", 0))
	for u in players[own].board:
		if u != int(m.uid):
			a += int(minions[u].aura_atk)
			if bool(m.get("token", false)) and _alive(minions[u]):
				a += int(minions[u].get("rat_atk", 0))
			if crown == own and _alive(minions[u]):
				a += int(minions[u].get("c_aura_atk", 0))
	if bool(m.get("tired", false)):
		for u in _tired_atk_auras:
			if minions.has(u) and int(minions[u].owner) != own and _alive(minions[u]):
				a += int(minions[u].get("foe_tired_atk", 0))
	a += int(cfg.law_atk)
	if bool(cfg.law_underdog) and underdog(own):
		a += 1
	return maxi(0, a)


## 掟「下剋上」：生きている人の中で、ライフがいちばん少ないか（同点は全員）。
func underdog(pid: int) -> bool:
	if not bool(players[pid].alive):
		return false
	for p in players:
		if bool(p.alive) and int(p.hp) < int(players[pid].hp):
			return false
	return true


func max_attacks(m: Dictionary) -> int:
	return (2 if has_kw(m, "twin") else 1) + int(m.get("extra_attacks", 0))


func attacks_left(m: Dictionary) -> int:
	if bool(cfg.tired_combat):
		if bool(m.get("tired", false)):
			return 0
		return 2 if has_kw(m, "twin") and int(m.attacks) == 0 else 1
	return maxi(0, max_attacks(m) - int(m.attacks))


## 不屈がまだ使えるか。
func tough_up(m: Dictionary) -> bool:
	return not bool(m.tough_used) and has_kw(m, "tough")


func armor_up(_m: Dictionary) -> bool:
	return false


## pid が次に手番を迎えたときにもらえるゴールド（いまレガリアを持っていれば増える）。
func gold_next(pid: int) -> int:
	if not bool(players[pid].alive):
		return 0
	var n := 1 + int(players[pid].next_gold) + int(cfg.law_gold)
	if bool(cfg.r1_no_gold) and (round_no == 0 or (round_no == 1 and turn >= 0 and int(players[pid].order) > int(players[turn].order))):
		n -= 1
	if crown == pid:
		# 1周目のうちに来る手番は、おまけが出ない（start_bonus）
		var in_r1: bool = round_no == 1 and turn >= 0 and int(players[pid].order) > int(players[turn].order)
		var sb := int(cfg.start_bonus) if in_r1 else 2
		if sb == 2 or sb == 3:
			n += int(cfg.crown_gold)
		n += seal_count("gold")
	n = maxi(0, n)
	if bool(cfg.gold_bank):
		n += int(players[pid].gold)
	return n


func points_max(pid: int) -> int:
	return int(players[pid].gold_turn) if pid == turn else gold_next(pid)


func points_left(pid: int) -> int:
	return int(players[pid].gold) if pid == turn else 0


## レガリアがまだ動かない間か（最後の席が持って始まるときの1周目）。
func crown_locked() -> bool:
	return bool(cfg.last_seat_regalia) and round_no <= int(cfg.crown_lock_round)


func can_move(_uid: int, _to_front: bool) -> bool:
	return false


func regicide_bonus(_m: Dictionary, _target_owner: int) -> int:
	return 0


func _alive(m: Dictionary) -> bool:
	return minions.has(m.uid) and int(m.hp) > 0 and not bool(m.doomed)


func can_attack(uid: int) -> bool:
	if over or not pend.is_empty() or not minions.has(uid):
		return false
	var m: Dictionary = minions[uid]
	if not bool(players[m.owner].alive) or int(m.owner) != turn or atk_of(m) <= 0:
		return false
	if not (m.get("calm_by", []) as Array).is_empty():
		return false
	if bool(cfg.tired_combat):
		if bool(m.get("tired", false)):
			return false
	elif int(m.attacks) >= max_attacks(m):
		return false
	if not bool(cfg.tired_combat) and bool(m.get("tired", false)) and has_kw(m, "slumber"):
		return false
	if bool(m.sick) and not has_kw(m, "charge"):
		return false
	return round_no > int(cfg.peace_rounds)


## uid のユニットが選べる攻撃の相手：相手の顔。狩猟なら相手のユニット（選んだユニットにブロックさせる）も。
func attack_targets(uid: int) -> Array:
	var out: Array = []
	if not can_attack(uid):
		return out
	var m: Dictionary = minions[uid]
	var hunter := has_kw(m, "hunt")
	for q in opponents(int(m.owner)):
		if bool(players[q].safe):
			continue
		# タップした囮がいる間は、その人の顔も選べない
		if not decoy_up(q):
			out.append(F(q))
		for u in players[q].board:
			if (hunter or (bool(cfg.tired_combat) and bool(minions[u].get("tired", false)))) and attackable(minions[u]):
				out.append(u)
	return out


## uid が aim（顔）を攻撃したとき、守る側がブロックに出せるユニット。狩猟で選ばれたとき（aim がユニット）は選べない。
func blockers_for(uid: int, aim: int) -> Array:
	var out: Array = []
	if aim == 0 or not minions.has(uid) or bool(minions[uid].get("unblockable", false)):
		return out
	if aim > 0 and not guardable(uid, aim):
		return out
	var d := pid_of(aim) if aim < 0 else owner_of(aim)
	var sneaky := has_kw(minions[uid], "stealth")
	for u in players[d].board:
		var m: Dictionary = minions[u]
		if not block_enabled(m):
			continue
		if sneaky and not has_kw(m, "stealth"):
			continue
		if u == aim:
			continue
		out.append(u)
	return out


## タップの卓：uid が自分のタップしたユニット aim を直接狙ったとき、ほかのユニットがかばえるか（tired_guard）。
## 狩猟の攻撃はかばえない（名指しを守る）。かばう（cover）で向きが変わった先はアンタップなので対象外。
func guardable(uid: int, aim: int) -> bool:
	if not bool(cfg.tired_guard) or not bool(cfg.tired_combat) or not minions.has(uid) or not minions.has(aim):
		return false
	if not bool(minions[aim].get("tired", false)) or has_kw(minions[uid], "hunt"):
		return false
	return not bool(pend.get("redirected", false)) or int(pend.get("u", -1)) != uid


## q の場に、タップしている囮がいるか（いる間、相手は q の顔と囮以外のユニットを攻撃できない）。
func decoy_up(q: int) -> bool:
	for u in players[q].board:
		var m: Dictionary = minions[u]
		if _alive(m) and bool(m.get("tired", false)) and has_kw(m, "decoy"):
			return true
	return false


func attackable(m: Dictionary) -> bool:
	# タップした囮がいる限り、狩猟でもその囮以外のユニットは選べない。
	for u in players[m.owner].board:
		var decoy: Dictionary = minions[u]
		if _alive(decoy) and bool(decoy.get("tired", false)) and has_kw(decoy, "decoy"):
			if not bool(m.get("tired", false)) or not has_kw(m, "decoy"):
				return false
	if bool(m.get("tired", false)):
		for u in players[m.owner].board:
			if u != int(m.uid) and _alive(minions[u]) and bool(minions[u].get("guard_tired", false)):
				return false
	return _alive(m) and not has_kw(m, "lurk") and not bool(m.get("return_safe", false)) and not bool(players[m.owner].get("fog", false))


func block_enabled(m: Dictionary) -> bool:
	return _alive(m) and not bool(m.noblock) and not bool(m.get("no_block", false)) and not bool(m.get("tired", false)) and (m.get("calm_by", []) as Array).is_empty() \
			and not (bool(cfg.law_crown_noblock) and crown == int(m.owner))


## 常在の軽減と帰り道。予測と実際のダメージが同じ式を使う。
func unit_dmg(m: Dictionary, n: int) -> int:
	if n <= 0 or bool(m.get("return_safe", false)):
		return 0
	var own: int = m.owner
	var cut := int(players[own].get("ward", 0))
	cut += (m.get("feign_by", []) as Array).size() * 2
	if bool(m.get("tired", false)):
		if crown == own:
			n += seal_count("bait")
		for u in players[own].board:
			if _alive(minions[u]):
				cut += int(minions[u].get("tired_reduce", 0))
	return maxi(0, n - cut)


func manual_traps(pid: int) -> Array:
	var out: Array = []
	var tr: Array = players[pid].traps
	for i in tr.size():
		if bool(Cards.get_card(tr[i]).get("trap", {}).get("manual", false)):
			out.append(i)
	return out


func trap_limit(pid: int) -> int:
	var limit := MAX_TRAPS
	for u in players[pid].board:
		if _alive(minions[u]):
			limit = maxi(limit, int(Cards.get_card(minions[u].card).get("trap_limit", MAX_TRAPS)))
	return limit


## 鼠の王の体力常在。受けた傷は保ち、常在が消えると増えていた体力も失う。
func _refresh_rats() -> void:
	for p in players:
		var bonus := 0
		for u in p.board:
			if _alive(minions[u]):
				bonus += int(minions[u].get("rat_hp", 0))
		for u in p.board:
			var m: Dictionary = minions[u]
			if bool(m.get("token", false)):
				var delta := bonus - int(m.get("rat_hp_aura", 0))
				m.hp = int(m.hp) + delta
				m.max_hp = int(m.max_hp) + delta
				m.rat_hp_aura = bonus


## 攻撃の宣言にだけ反応。ブロック・呪文・「戦う」はここを通らない。
func _targeted(attacker: int, target: int) -> void:
	# 宣言でタップした瞬間（gの夢魔など）に攻撃者が倒れていることがある。
	if over or not minions.has(attacker) or not minions.has(target) or not _alive(minions[attacker]):
		return
	var own := int(minions[target].owner)
	var by := int(minions[attacker].owner)
	var witnesses: Array = (players[own].board as Array).duplicate()
	var ctx := {"me": own, "src": target, "aim": target, "aim_owner": own, "attacker": attacker, "thief": by}
	_fire_ctx(target, "targeted", ctx)
	for u in witnesses:
		if not over and minions.has(u) and _alive(minions[u]):
			ctx.src = u
			_fire_ctx(u, "ally_targeted", ctx)
	if not over and bool(players[own].get("poison_bait", false)) and minions.has(attacker):
		_ev("bait_fire", {"p": own, "u": attacker, "aim": target})
		_destroy(minions[attacker])
	_deaths()
	_sync()


func _clear_combat_kw() -> void:
	for m in minions.values():
		(m.get("combat_kw", []) as Array).clear()


## by が target の顔にダメージを与えたらレガリアが動くか。
func would_steal(by: int, target: int) -> bool:
	return by >= 0 and by != target and crown != by and (crown < 0 or crown == target) and not crown_locked()


## 顔が受けるダメージ（盾の刻印の分を引いたあと）。
func face_dmg(pid: int, n: int) -> int:
	if crown == pid:
		n -= seal_count("shield")
	return maxi(0, n)


func aims(pid: int, spec: String) -> Array:
	var out: Array = []
	if not bool(players[pid].alive):
		return out
	match spec:
		"ally":
			out = (players[pid].board as Array).duplicate()
		"foe":
			for q in opponents(pid):
				out.append_array(players[q].board)
		"foe_damaged":
			for u in aims(pid, "foe"):
				if int(minions[u].hp) < int(minions[u].max_hp):
					out.append(u)
		"foe_crown":
			if crown >= 0 and crown != pid:
				out = (players[crown].board as Array).duplicate()
		"foe_hp5":
			for q in opponents(pid):
				for u in players[q].board:
					if int(minions[u].hp) >= 5:
						out.append(u)
		"foe_atk2":
			# 奪う相手（出すユニットの分も数えて、場に空きがあるときだけ）
			if (players[pid].board as Array).size() + 1 < board_limit():
				for q in opponents(pid):
					for u in players[q].board:
						if atk_of(minions[u]) <= 2:
							out.append(u)
		"ally_fresh", "ally_atk5":
			for u in players[pid].board:
				if (spec == "ally_fresh" and not bool(minions[u].get("tired", false))) or (spec == "ally_atk5" and atk_of(minions[u]) >= 5):
					out.append(u)
		"unit_tired":
			for p in players:
				for u in p.board:
					if bool(minions[u].get("tired", false)):
						out.append(u)
		"foe_tired_room":
			if (players[pid].board as Array).size() + 1 < board_limit():
				out = aims(pid, "foe_tired")
		"ally_return":
			for u in players[pid].board:
				if Cards.get_card(minions[u].card).get("on", {}).has("return"):
					out.append(u)
		"ally_tired":
			for u in players[pid].board:
				if bool(minions[u].get("tired", false)):
					out.append(u)
		"foe_tired":
			for q in opponents(pid):
				for u in players[q].board:
					if bool(minions[u].get("tired", false)):
						out.append(u)
		"unit":
			for p in players:
				out.append_array(p.board)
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
	if not bool(players[turn].alive):
		return "脱落している"
	if not pend.is_empty():
		return "攻撃の返事待ち"
	var p: Dictionary = players[turn]
	if i < 0 or i >= (p.hand as Array).size():
		return "札が無い"
	var c: Dictionary = Cards.get_card(p.hand[i])
	if String(c.get("pool", "")) in ["h", "g", "i"] and not bool(cfg.tired_combat):
		return "プール%sはタップの卓専用" % {"g": "07", "h": "08", "i": "09"}[c.pool]
	if int(c.cost) > int(p.gold):
		return "ゴールドが足りない（%d要る）" % int(c.cost)
	match String(c.kind):
		"m":
			if bool(c.get("sac", false)):
				if (p.board as Array).is_empty():
					return "生贄にするユニットがいない"
			elif (p.board as Array).size() >= board_limit():
				return "場がいっぱい（%d体まで）" % board_limit()
		"t":
			if (p.traps as Array).size() >= trap_limit(turn):
				return "罠は%d枚まで" % trap_limit(turn)
		"s":
			if String(c.aim) != "" and aims(turn, String(c.aim)).is_empty():
				return "対象がいない"
			for e in c.get("play", []):
				match String(e.do):
					"foe_duel":
						if aims(turn, "foe").size() < 2:
							return "相手のユニットが2体いない"
					"sacrifice_low":
						if (p.board as Array).is_empty():
							return "あなたのユニットがいない"
					"crown_take":
						if e.has("if"):
							continue
						if crown == turn:
							return "もうレガリアを持っている"
						if crown_locked():
							return "1周目はレガリアが動かない"
					"fight":
						if (p.board as Array).is_empty():
							return "あなたのユニットがいない"
					"judge":
						if minions.is_empty():
							return "ユニットがいない"
	return ""


func affordable(i: int) -> bool:
	return why_not_play(i) == ""


func needs_aim(i: int) -> bool:
	return not play_aims(i).is_empty()


## 対象が要る札は、対象の中から選ぶ。ユニットと刻印は、対象がいなければ効果なしで出せる（aim は 0）。
func can_play(i: int, aim: int = 0) -> bool:
	if not affordable(i):
		return false
	var c: Dictionary = Cards.get_card(players[turn].hand[i])
	if String(c.aim) == "":
		return true
	var list := aims(turn, String(c.aim))
	if bool(c.get("sac", false)):
		return list.has(aim)
	if list.is_empty():
		return String(c.kind) != "s" and aim == 0
	return list.has(aim)


## 攻撃の見積もり。aim が顔なら「ブロックされなかった場合」、ユニット（狩猟）ならそのユニットとの殴り合い。
## can_block＝守る側にブロックできるユニットがいる。
func preview(uid: int, aim: int) -> Dictionary:
	var out := {"dmg": 0, "counter": 0, "kills": false, "dies": false, "t_armor": false, "a_armor": false, "pierce": 0,
		"first": 0, "poison": false, "regicide": 0, "face": false, "steal": false, "lethal": false, "can_block": false,
		"t_tough": false, "a_tough": false, "forced": false}
	var q := owner_of(aim)
	if not minions.has(uid) or q < 0:
		return out
	if aim > 0:
		out = fight_preview(uid, aim)
		out["can_block"] = not blockers_for(uid, aim).is_empty()
		out["forced"] = not out.can_block
		return out
	var a: Dictionary = minions[uid]
	var da := face_dmg(q, atk_of(a))
	out.dmg = da
	out.face = true
	out.steal = da > 0 and would_steal(int(a.owner), q)
	out.lethal = da >= int(players[q].hp)
	out["can_block"] = not blockers_for(uid, aim).is_empty()
	return out


## a_uid が t_uid と殴り合ったとき（a が攻撃側）の見積もり。状態は変えない。
## kills＝相手が倒れる／dies＝こちらが倒れる／t_tough・a_tough＝不屈で耐える／poison＝猛毒で倒す。
func fight_preview(a_uid: int, t_uid: int) -> Dictionary:
	var out := {"dmg": 0, "counter": 0, "kills": false, "dies": false, "t_armor": false, "a_armor": false, "pierce": 0,
		"first": 0, "poison": false, "regicide": 0, "face": false, "steal": false, "lethal": false, "can_block": false,
		"t_tough": false, "a_tough": false, "forced": false}
	if not minions.has(a_uid) or not minions.has(t_uid):
		return out
	var a: Dictionary = minions[a_uid]
	var t: Dictionary = minions[t_uid]
	var da := unit_dmg(t, atk_of(a))
	var dt := unit_dmg(a, atk_of(t))
	var af := has_kw(a, "first")
	var tf := has_kw(t, "first")
	if af != tf:
		out.first = 1 if af else -1
		if af and da > 0 and (da >= int(t.hp) or has_kw(a, "poison")) and not tough_up(t):
			dt = 0
		elif tf and dt > 0 and (dt >= int(a.hp) or has_kw(t, "poison")) and not tough_up(a):
			da = 0
	out.dmg = da
	out.counter = dt
	var t_lethal := da > 0 and (da >= int(t.hp) or has_kw(a, "poison"))
	var a_lethal := dt > 0 and (dt >= int(a.hp) or has_kw(t, "poison"))
	if t_lethal:
		if tough_up(t):
			out.t_tough = true
		else:
			out.kills = true
			out.poison = da < int(t.hp)
	if a_lethal:
		if tough_up(a):
			out.a_tough = true
		else:
			out.dies = true
	return out


# =====================================================================
# 手番
# =====================================================================
func _begin_turn() -> void:
	_begin_turn_effects()
	if not over and not bool(players[turn].alive):
		_advance()


func _begin_turn_effects() -> void:
	if over or not bool(players[turn].alive):
		return
	var p: Dictionary = players[turn]
	turns_taken += 1
	stats.turns += 1
	p.spent = 0
	p.used = 0
	p.safe = false
	crown_at_start = crown
	var draws := 1
	var gold := 1 + int(p.next_gold)
	if bool(cfg.r1_no_gold) and round_no == 1:
		gold -= 1
	p.next_gold = 0
	if crown == turn:
		stats.held_turns[turn] = int(stats.held_turns.get(turn, 0)) + 1
		stats.crowned_turns += 1
		var sb := int(cfg.start_bonus) if round_no == 1 else 2
		if sb == 1 or sb == 2:
			draws += int(cfg.crown_draw)
		if sb == 2 or sb == 3:
			gold += int(cfg.crown_gold)
		draws += seal_count("harvest")
		gold += seal_count("gold")
	gold = maxi(0, gold)
	if bool(cfg.gold_bank):
		gold += int(p.gold)
	p.gold = gold
	p.gold_turn = gold
	p.unit_hit = false
	p.returned = false
	p.attacked = false
	p.poison_bait = false
	death_this_turn = false
	for v in minions.values():
		v.wake_once = false
		v.death_once = false
		var marks: Array = v.get("lasting_kw", [])
		for mark in marks.duplicate():
			if int(mark.by) == turn:
				marks.erase(mark)
		(v.get("feign_by", []) as Array).erase(turn)
	var returned: Array = []
	for u in p.board:
		var m: Dictionary = minions[u]
		if bool(cfg.tired_combat) and bool(m.get("tired", false)) and not String(m.card).begins_with("g") and not String(m.card).begins_with("i"):
			returned.append(u)
		m.sick = false
		m.attacks = 0
		if not bool(m.get("skip_wake", false)) and not has_kw(m, "slumber") and not bool(m.get("no_recover", false)):
			m.tired = false
		m.skip_wake = false
		m.return_once = false
	_ev("turn", {"p": turn, "round": round_no, "gold": gold, "crowned": crown == turn})
	_sync()
	for u in returned:
		if over or not bool(p.alive):
			return
		if minions.has(u) and _alive(minions[u]):
			_survive(u)
	# 「次のあなたの手番まで」は生還がすべて終わったあとで切れる。
	p.fog = false
	p.ward = 0
	for u in minions:
		var m: Dictionary = minions[u]
		(m.get("calm_by", []) as Array).erase(turn)
		if int(m.owner) == turn:
			m.return_safe = false
	if crown == turn and bool(p.returned) and seal_count("return") > 0:
		draws += seal_count("return")
		_ev("seal_fire", {"fx": "return", "p": turn})
	# 刻印：茨（持ち主は手番の始めに1ダメージ）
	if crown == turn:
		var th := seal_count("thorn")
		if th > 0:
			_ev("seal_fire", {"fx": "thorn", "p": turn})
			_hit_face(turn, th, -1, 0, "seal")
			if over or not bool(p.alive):
				return
		if seal_count("harvest") > 0:
			_ev("seal_fire", {"fx": "harvest", "p": turn})
		if seal_count("gold") > 0:
			_ev("seal_fire", {"fx": "gold", "p": turn})
		for _i in seal_count("sleep"):
			_ev("seal_fire", {"fx": "sleep", "p": turn})
			for u in _random_units(aims(turn, "ally_fresh")):
				_tire(u)
		for _i in seal_count("rat"):
			_ev("seal_fire", {"fx": "rat", "p": turn})
			_spawn(turn, "i_rat")
	for u in (p.board as Array).duplicate():
		if over or not bool(p.alive) or not minions.has(u):
			break
		_fire(u, "turn_start", 0)
	_deaths()
	if over or not bool(p.alive):
		return
	if not (bool(cfg.first_skip_draw) and turns_taken == 1):
		_draw(turn, draws)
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
	if not bool(p.alive):
		_advance()
		return true
	# 刻印：血税（持ち主の手番の終わりに、ほかの全員の顔に1ダメージ）
	if crown == pid:
		var tx := seal_count("tax")
		if tx > 0:
			_ev("seal_fire", {"fx": "tax", "p": pid})
			var n := players.size()
			for k in range(1, n):
				_hit_face((pid + k) % n, tx, pid, 0, "seal")
				if over:
					return true
	if crown == pid and bool(p.get("attacked", false)) and seal_count("raid") > 0:
		_ev("seal_fire", {"fx": "raid", "p": pid})
		_draw(pid, seal_count("raid"))
	if int(p.spent) == 0:
		stats.idle_turns += 1
		if bool(cfg.unspent_draw):
			_draw(pid, 1)
	# 一時付与を消す前、ほかの手番終了処理のあと。オーラ・刻印・戴冠も has_kw で評価する。
	if bool(cfg.tired_combat):
		for u in (p.board as Array).duplicate():
			if minions.has(u) and has_kw(minions[u], "vigil"):
				_wake(u)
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
		m.noblock = false
		m.extra_attacks = 0
		m.unblockable = false
	if not bool(cfg.gold_bank):
		players[turn].gold = 0
	var n := players.size()
	var cur_order: int = players[turn].order
	var nxt := (turn + 1) % n
	while not bool(players[nxt].alive):
		nxt = (nxt + 1) % n
	if int(players[nxt].order) <= cur_order:
		round_no += 1
	turn = nxt
	if round_no > int(cfg.max_rounds):
		timeout = true
		var best := crown
		if best < 0:
			# 持ち主がいない：ライフのいちばん多い人（同点なら手番の順が早い人）
			for p in players:
				if not bool(p.alive):
					continue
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
# 引く・ゴールド
# =====================================================================
func _draw(pid: int, n: int) -> void:
	var p: Dictionary = players[pid]
	if not bool(p.alive):
		return
	for i in n:
		if bool(cfg.fatigue_damage) and (over or not bool(p.alive)):
			break
		if (p.deck as Array).is_empty():
			if bool(cfg.fatigue_damage):
				p.fatigue = int(p.fatigue) + 1
				_ev("fatigue", {"p": pid, "n": p.fatigue})
				_hit_face(pid, int(p.fatigue), -1, 0, "fatigue")
			elif not bool(p.dry):
				p.dry = true
				_ev("empty", {"p": pid})
		else:
			_gain_card(pid, String((p.deck as Array).pop_back()))


func _gain_card(pid: int, cid: String) -> void:
	var p: Dictionary = players[pid]
	if not bool(p.alive):
		return
	if (p.hand as Array).size() >= hand_limit():
		_ev("burn", {"p": pid, "card": cid})
	else:
		(p.hand as Array).append(cid)
		_ev("draw", {"p": pid, "card": cid})


## ゴールドを得る（その人の手番の間だけ意味がある。手番の外では消える）。
func _gain_gold(pid: int, n: int) -> void:
	if n <= 0 or pid != turn or not bool(players[pid].alive):
		return
	var p: Dictionary = players[pid]
	p.gold = int(p.gold) + n
	p.gold_turn = int(p.gold_turn) + n
	stats.gold_gained += n
	_ev("gold", {"p": pid, "n": n})


# =====================================================================
# 札を出す
# =====================================================================
func _spawn(pid: int, cid: String) -> int:
	var p: Dictionary = players[pid]
	if not bool(p.alive) or (p.board as Array).size() >= board_limit():
		return 0
	var c: Dictionary = Cards.get_card(cid)
	var uid := next_uid
	next_uid += 1
	# c_atk・c_kw・c_aura＝戴冠の行（持っている間だけ）、aura_atk＝他のユニットへ配る攻撃、tv＝本文の価値の目安（ボット用）。札から写しておく。
	var cr: Dictionary = c.get("crowned", {})
	minions[uid] = {"uid": uid, "card": cid, "owner": pid, "atk": int(c.atk), "hp": int(c.hp), "max_hp": int(c.hp),
		"kw": (c.kw as Array).duplicate(), "tkw": [], "tatk": 0, "front": true, "sick": true, "attacks": 0,
		"doomed": false, "tough_used": false, "noblock": false,
		"c_atk": int(cr.get("atk", 0)), "c_kw": cr.get("kw", []), "c_aura": String(cr.get("aura_kw", "")),
		"aura_atk": int(c.get("aura", {}).get("atk", 0)), "tv": Cards.flat_mod(String(c.get("pool", ""))).text_value(c),
		"aura_kw": String(c.get("aura", {}).get("kw", "")), "aura_self": bool(c.get("aura", {}).get("self", false)),
		"tired_reduce": int(c.get("aura", {}).get("tired_reduce", 0)), "foe_tired_atk": int(c.get("aura", {}).get("foe_tired_atk", 0)),
		"guard_tired": bool(c.get("guard_tired", false)), "wake_once": false, "skip_wake": false, "unblockable": false, "tired": false, "c_self_atk": int(cr.get("self_atk", 0)), "c_aura_atk": int(cr.get("aura_atk", 0)),
		"no_block": bool(c.get("no_block", false)), "cover": bool(c.get("cover", false)), "return_double": bool(c.get("return_double", false)),
		"return_dead": bool(c.get("return_dead", false)), "return_once": false, "return_safe": false, "calm_by": [], "departure": [], "extra_attacks": 0, "combat_killer": 0,
		"token": bool(c.get("token", false)), "no_recover": bool(c.get("no_recover", false)), "lasting_kw": [], "combat_kw": [], "feign_by": [], "death_once": false,
		"rat_atk": int(c.get("aura", {}).get("rat_atk", 0)), "rat_hp": int(c.get("aura", {}).get("rat_hp", 0)), "rat_kw": String(c.get("aura", {}).get("rat_kw", "")), "rat_hp_aura": 0}
	(p.board as Array).append(uid)
	_refresh_rats()
	if int(minions[uid].foe_tired_atk) != 0:
		_tired_atk_auras.append(uid)
	_ev("summon", {"u": uid, "p": pid, "card": cid, "front": true})
	if bool(c.get("enter_tired", false)) or (c.kw as Array).has("slumber"):
		_tire(uid)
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
	var cost: int = c.cost
	p.gold = int(p.gold) - cost
	p.spent = int(p.spent) + cost
	p.used = p.spent
	stats.cards_played += 1
	if cost >= 2:
		stats.cost2_played += 1
		if crown_at_start != pid:
			stats.cost2_uncrowned += 1
	_ev("play", {"p": pid, "card": cid, "i": i, "aim": aim, "front": true, "kind": c.kind})
	_sync()
	var ctx := {"me": pid, "src": 0, "aim": aim, "aim_owner": owner_of(aim)}
	match String(c.kind):
		"m":
			if bool(c.get("sac", false)) and minions.has(aim):
				# 生贄：出す前に、選んだ自分のユニットを倒す（不屈でも耐えない。死亡の効果は起きる）
				_ev("sacrifice", {"p": pid, "u": aim, "card": cid})
				minions[aim].tough_used = true
				minions[aim].hp = 0
				minions[aim].doomed = true
				minions[aim].combat_killer = 0
				_deaths()
				ctx.aim = 0
				ctx.aim_owner = -1
				if over or not bool(p.alive):
					_ev("play_end", {"p": pid, "card": cid, "kind": c.kind})
					_after()
					return true
			ctx.src = _spawn(pid, cid)
			if c.has("play"):
				_run(c.play, ctx, true)
			_deaths()
			if not over and int(ctx.src) > 0 and minions.has(ctx.src):
				_traps_foe_unit(pid, int(ctx.src))
		"s":
			if not _spell_countered(pid, cid, aim):
				_run(c.get("play", []), ctx, true)
		"t":
			(p.traps as Array).append(cid)
			_ev("trap_set", {"p": pid, "card": cid, "slot": (p.traps as Array).size() - 1})
		"e":
			_engrave(cid, pid)
			_run(c.get("play", []), ctx, true)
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
	# 同じ罠を回収する名人が複数いても、実物の札は1枚だけ戻す。
	var notify := {"me": q, "src": 0, "aim": 0, "aim_owner": -1, "trap_card": cid, "trap_recovered": false}
	for u in (players[q].board as Array).duplicate():
		if minions.has(u) and _alive(minions[u]) and not over:
			notify.src = u
			_fire_ctx(u, "trap_open", notify)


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
		while not over and minions.has(uid) and int(minions[uid].owner) == by:
			var idx := _find_trap(q, "foe_unit")
			if idx < 0:
				break
			_fire_trap(q, idx, {"me": q, "src": 0, "aim": uid, "aim_owner": by, "entered": uid, "thief": by}, false)
			_deaths()
		if over or not minions.has(uid):
			return


## 自動の罠「相手の呪文があなたかあなたのユニットを対象にしたとき」。無効にしたら true。
func _spell_countered(by: int, cid: String, aim: int) -> bool:
	var q := owner_of(aim)
	if aim == 0 or q < 0 or q == by:
		return false
	var idx := _find_trap(q, "foe_spell")
	if idx < 0:
		return false
	_spell_negated = false
	_fire_trap(q, idx, {"me": q, "src": 0, "aim": aim, "aim_owner": q, "thief": by}, false)
	if _spell_negated:
		_spell_negated = false
		_ev("spell_negated", {"p": by, "card": cid, "by": q})
		return true
	return false


# =====================================================================
# 攻撃
# =====================================================================
## 順：攻撃を宣言 → 攻撃側の「攻撃時」→ 守る側の自動の罠 →（残っていれば）守る側の返事 → 殴り合いか顔へのダメージ。
## aim が顔＝ふつうの攻撃。aim がユニット＝狩猟（そのユニットにブロックさせる）。
func _attack(uid: int, aim: int) -> bool:
	if not pend.is_empty() or not attack_targets(uid).has(aim):
		return false
	var m: Dictionary = minions[uid]
	var d := owner_of(aim)
	var direct := aim > 0 and bool(cfg.tired_combat) and bool(minions[aim].get("tired", false))
	var redirected := false
	if aim > 0:
		for u in players[d].board:
			var guard: Dictionary = minions[u]
			if u != aim and _alive(guard) and bool(guard.get("cover", false)) and not bool(guard.get("tired", false)):
				_ev("redirect", {"from": aim, "to": u, "u": uid})
				aim = u
				direct = true
				redirected = true
				break
	m.attacks = int(m.attacks) + 1
	players[m.owner].attacked = true
	if bool(cfg.tired_combat) or (bool(cfg.fatigue) and not has_kw(m, "vigil")):
		_tire(uid)
	stats.attacks += 1
	if aim > 0:
		stats.hunts += 1
	_ev("atk", {"u": uid, "aim": aim, "def": d})
	if aim > 0 and minions.has(aim):
		_targeted(uid, aim)
		if over or not _alive(m) or not minions.has(aim):
			_finish_attack(uid)
			return true
	if aim > 0 and minions.has(aim) and bool(minions[aim].get("tired", false)):
		for u in (players[d].board as Array).duplicate():
			if minions.has(u) and _alive(minions[u]):
				_fire(u, "ally_targeted_tired", aim)
	if _alive(m):
		_fire(uid, "attack", aim)
	for u in (players[m.owner].board as Array).duplicate():
		if u != uid and minions.has(u) and _alive(minions[u]):
			_fire(u, "ally_attack", uid)
	_deaths()
	_sync()
	_negated = false
	while not over and _alive(m):
		var idx := _find_attack_trap(d, aim)
		if idx < 0:
			break
		_fire_trap(d, idx, {"me": d, "src": 0, "aim": aim, "aim_owner": d, "attacker": uid, "thief": int(m.owner)}, false)
		_deaths()
		if _negated:
			_negated = false
			_ev("negate", {"u": uid})
			_finish_attack(uid)
			return true
	if over or not _alive(m) or not bool(players[d].alive) or (aim > 0 and not minions.has(aim)):
		_finish_attack(uid)
		return true
	var guards: Array = [] if redirected else blockers_for(uid, aim)
	if guards.is_empty() and manual_traps(d).is_empty():
		_resolve_attack(uid, aim, aim if aim > 0 else 0, direct)
		return true
	# forced＝狙われたユニットが必ず受ける（狩猟の名指し・かばう者がいないタップの駒）
	var forced := aim > 0 and guards.is_empty()
	pend = {"u": uid, "aim": aim, "def": d, "forced": forced, "direct": direct, "redirected": redirected}
	stats.prompts += 1
	_ev("pend", {"u": uid, "aim": aim, "def": d, "forced": forced})
	return true


func _find_attack_trap(d: int, aim: int) -> int:
	var tr: Array = players[d].traps
	for i in tr.size():
		var t: Dictionary = Cards.get_card(tr[i]).get("trap", {})
		if bool(t.get("manual", false)):
			continue
		var when := String(t.get("when", ""))
		if when == "attacked" or (when == "face_attacked" and aim < 0) or (when == "tired_attacked" and aim > 0 and minions.has(aim) and bool(minions[aim].get("tired", false))):
			return i
	return -1


func _respond_block(u: int) -> bool:
	if not blockers_for(int(pend.u), int(pend.aim)).has(u):
		return false
	if int(pend.aim) > 0:
		stats.guards += 1
	_resolve_attack(int(pend.u), int(pend.aim), u)
	return true


## 通す（狩猟で選ばれているとき・タップした駒を狙われてかばわないときは、狙われたユニットがそのまま受ける）。
func _respond_pass() -> bool:
	if int(pend.aim) > 0:
		_resolve_attack(int(pend.u), int(pend.aim), int(pend.aim), bool(pend.get("direct", false)))
	else:
		stats.passes += 1
		_resolve_attack(int(pend.u), int(pend.aim), 0)
	return true


func _respond_trap(i: int) -> bool:
	var d: int = pend.def
	if not manual_traps(d).has(i):
		return false
	var uid: int = pend.u
	var aim: int = pend.aim
	var forced := bool(pend.get("forced", false))
	var direct := bool(pend.get("direct", false))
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
	if not bool(players[d].alive) or not minions.has(uid) or (aim > 0 and not minions.has(aim)):
		_finish_attack(uid)
		return true
	# 攻撃は続く：まだ選べるものが無ければそのまま進める
	if manual_traps(d).is_empty() and blockers_for(uid, aim).is_empty():
		_resolve_attack(uid, aim, aim if aim > 0 else 0, direct)
	elif aim > 0 and not forced and blockers_for(uid, aim).is_empty():
		pend.forced = true
	return true


func _resolve_attack(uid: int, aim: int, blocker: int, direct: bool = false) -> void:
	pend = {}
	if minions.has(uid) and not over:
		var m: Dictionary = minions[uid]
		if blocker > 0 and minions.has(blocker):
			if not direct:
				if aim < 0:
					stats.blocks += 1
				if bool(cfg.fatigue) or (bool(cfg.tired_combat) and bool(cfg.block_tire)):
					_tire(blocker)
				_ev("block", {"u": blocker, "by": uid, "forced": aim == blocker, "guard": aim > 0 and aim != blocker})
				_fire(blocker, "block", uid)
				_deaths()
				# タップした駒への直接攻撃はブロックではない。
				while not over and minions.has(uid) and minions.has(blocker):
					var idx := _find_trap(int(minions[blocker].owner), "block")
					if idx < 0:
						break
					var own := int(minions[blocker].owner)
					_fire_trap(own, idx, {"me": own, "src": 0, "aim": aim, "aim_owner": own, "attacker": uid, "blocker": blocker, "thief": int(m.owner)}, false)
					_deaths()
			if not over and minions.has(uid) and minions.has(blocker):
				_apply_trick(blocker)
			if not over and minions.has(uid) and minions.has(blocker):
				# ブロック直前の残り体力に対する余り。直接攻撃・戦うでは貫通しない。
				var spill := maxi(0, unit_dmg(minions[blocker], atk_of(m)) - int(minions[blocker].hp)) if not direct and has_kw(m, "pierce") else 0
				var defending_owner := int(minions[blocker].owner)
				_fight(m, minions[blocker])
				if spill > 0 and not over:
					stats.pierce += spill
					_attack_face(m, owner_of(aim) if aim < 0 else defending_owner, spill)
		elif aim < 0:
			_attack_face(m, pid_of(aim), atk_of(m))
	_finish_attack(uid)


func _attack_face(m: Dictionary, q: int, n: int) -> void:
	if not bool(players[m.owner].alive):
		return
	var dealt := _hit_face(q, n, int(m.owner), int(m.uid), "atk")
	if dealt > 0:
		stats.face_hits += 1
		if int(m.owner) == turn:
			players[turn].unit_hit = true
		if not over and minions.has(m.uid):
			_fire(int(m.uid), "hit_face", F(q))


## 手動の罠「このあと殴り合うあなたのユニットは〜」を、殴り合う直前に渡す。
func _apply_trick(u: int) -> void:
	var own := int(minions[u].owner)
	var list: Array = players[own].trick
	if list.is_empty():
		return
	var m: Dictionary = minions[u]
	for t in list:
		m.atk = int(m.atk) + int(t.get("atk", 0))
		m.hp = int(m.hp) + int(t.get("hp", 0))
		m.max_hp = int(m.max_hp) + int(t.get("hp", 0))
		var kw := String(t.get("kw", ""))
		if kw != "" and not (m.combat_kw as Array).has(kw):
			(m.combat_kw as Array).append(kw)
	_ev("trick", {"u": u, "p": own})
	list.clear()
	_sync()


func _finish_attack(uid: int) -> void:
	pend = {}
	for p in players:
		(p.trick as Array).clear()
	_clear_combat_kw()
	if minions.has(uid) and _alive(minions[uid]) and not over:
		_fire(uid, "after_attack", 0)
	# 連撃は最初の攻撃が終わったときだけアンタップ。効果による変化なので wake も誘発する。
	if bool(cfg.tired_combat) and minions.has(uid) and int(minions[uid].attacks) == 1 and has_kw(minions[uid], "twin"):
		_wake(uid)
	_sync()
	_ev("atk_end", {"u": uid})
	_after()


## 殴り合い（同時）。相討ちでは「ユニットを倒したとき」は起きない。
func _fight(a: Dictionary, t: Dictionary) -> void:
	var da := atk_of(a)
	var dt := atk_of(t)
	var pa := has_kw(a, "poison")
	var pt := has_kw(t, "poison")
	var af := has_kw(a, "first")
	var tf := has_kw(t, "first")
	if af and not tf:
		_ev("first", {"u": a.uid, "aim": t.uid})
		_hurt(t, da, int(a.owner), int(a.uid), "atk", pa)
		if _alive(t):
			_hurt(a, dt, int(t.owner), int(t.uid), "counter", pt)
		else:
			stats.first_saves += 1
	elif tf and not af:
		_ev("first", {"u": t.uid, "aim": a.uid})
		_hurt(a, dt, int(t.owner), int(t.uid), "counter", pt)
		if _alive(a):
			_hurt(t, da, int(a.owner), int(a.uid), "atk", pa)
		else:
			stats.first_saves += 1
	else:
		_hurt(t, da, int(a.owner), int(a.uid), "atk", pa)
		_hurt(a, dt, int(t.owner), int(t.uid), "counter", pt)
	var t_dead := not _alive(t)
	var a_dead := not _alive(a)
	if t_dead and not a_dead and not over:
		_fire(int(a.uid), "kill", int(t.uid))
	if a_dead and not t_dead and not over and minions.has(t.uid):
		_fire(int(t.uid), "kill", int(a.uid))


## ユニットにダメージ。poison＝猛毒の一撃（通れば倒れる）。倒されるとき不屈が残っていれば、体力1で残る。通ったら true。
func _hurt(m: Dictionary, n: int, by: int, src: int, kind: String, poison: bool = false) -> bool:
	if n <= 0 or over or not minions.has(m.uid):
		return false
	n = unit_dmg(m, n)
	if n <= 0:
		return false
	m.hp = int(m.hp) - n
	_ev("hit", {"aim": m.uid, "n": n, "by": by, "src": src, "kind": kind})
	if int(m.hp) <= 0 or poison:
		m.combat_killer = src if kind == "atk" or kind == "counter" else 0
		if tough_up(m):
			_endure(m)
		elif poison and int(m.hp) > 0 and not bool(m.doomed):
			m.doomed = true
			stats.poison_kills += 1
			_ev("poison", {"u": src, "aim": m.uid})
	return true


## 不屈で耐える：体力1で残り、もう使えない。
func _endure(m: Dictionary) -> void:
	m.hp = 1
	m.doomed = false
	m.tough_used = true
	stats.tough_saves += 1
	_ev("tough", {"u": m.uid})


## 「破壊する」。不屈が残っていれば体力1で残る。
func _destroy(m: Dictionary) -> void:
	if tough_up(m):
		_endure(m)
	else:
		m.doomed = true
		m.combat_killer = 0


## 顔にダメージ。by（-1 は刻印など相手のいないもの）が持ち主（真ん中なら誰でも）の顔に与えたらレガリアが動く。
## 0になった瞬間に決着（その時の持ち主の勝ち）。罠や誘発はそのあと。入ったダメージを返す。
func _hit_face(pid: int, n: int, by: int, src: int, kind: String) -> int:
	var p: Dictionary = players[pid]
	if n <= 0 or over or not bool(p.alive):
		return 0
	var real := face_dmg(pid, n)
	if real <= 0:
		_ev("seal_fire", {"fx": "shield", "p": pid})
		return 0
	n = real
	p.hp = int(p.hp) - n
	_ev("hit", {"aim": F(pid), "n": n, "by": by, "src": src, "kind": kind})
	var moved_from := -2
	if by >= 0 and by != pid and bool(players[by].alive):
		stats.face_damage += n
		if round_no == 1:
			stats.r1_hit[pid] = int(stats.r1_hit.get(pid, 0)) + n
		last_hitter[pid] = by
		if (crown < 0 or crown == pid) and not crown_locked():
			moved_from = crown
			_move_crown(by, int(p.hp) > 0)
	if int(p.hp) <= 0 and bool(cfg.crowned_finish) and not bool(cfg.finish_own_turn) and not bool(cfg.last_standing):
		# 変種：とどめを刺せるのは、手番の始めからレガリアを持っていた人の手番だけ
		if not (by >= 0 and by == turn and crown_at_start == by and crown == by):
			p.hp = 1
			_ev("spared", {"p": pid})
	if int(p.hp) <= 0:
		_decide(pid)
		if not over and moved_from != -2:
			_crown_triggers(moved_from, by)
		return n
	if moved_from != -2:
		_crown_triggers(moved_from, by)
	return n


## pid が0になった：その時の持ち主の勝ち。持ち主自身なら、最後に顔へダメージを与えた人へ移して勝ち。
## そういう人がいなければライフのいちばん多い人（同点なら、0になった人の次の席から手番の順に近い人）。
func _decide(pid: int) -> void:
	if over:
		return
	if bool(cfg.last_standing):
		# 勝利条件「最後の1人」：誰が倒しても脱落。残りが1人になったらその人の勝ち（_eliminate の中で決着）
		_eliminate(pid)
		return
	if bool(cfg.finish_own_turn):
		# 作者の指定：与ダメージ者・現在の持ち主・倒れた人を問わない。
		# 手番者自身が0でも、成立した勝利を脱落より先に扱う。
		if crown_at_start == turn and bool(players[turn].alive):
			victim = pid
			if crown != turn:
				_move_crown(turn, false)
			_sync()
			_finish(turn)
		else:
			_eliminate(pid)
		return
	var w := crown
	# 手番の始めの持ち主が勝つ。その人が0になった人なら、従来どおり。
	if bool(cfg.finish_start) and crown_at_start >= 0 and crown_at_start != pid:
		w = crown_at_start
	if w < 0 or w == pid:
		w = int(last_hitter.get(pid, -1))
		if w < 0 or w == pid:
			w = -1
			var n := players.size()
			for k in range(1, n):
				var q := (pid + k) % n
				if w < 0 or int(players[q].hp) > int(players[w].hp):
					w = q
	if crown != w:
		_move_crown(w, false)
	victim = pid
	_sync()
	_finish(w)


## この変種だけの脱落。除去はユニットの死亡ではないので死亡の効果は発生しない。
func _eliminate(pid: int) -> void:
	var p: Dictionary = players[pid]
	if not bool(p.alive):
		return
	p.alive = false
	p.elim_round = round_no
	p.gold = 0
	p.gold_turn = 0
	for u in p.board:
		minions.erase(u)
		_tired_atk_auras.erase(u)
		_mpub.erase(u)
	(p.board as Array).clear()
	(p.hand as Array).clear()
	(p.traps as Array).clear()
	(p.trick as Array).clear()
	# 次の手番が来なくなるため、その人の次手番までの付与はここで解く。
	for m in minions.values():
		(m.calm_by as Array).erase(pid)
		(m.feign_by as Array).erase(pid)
		for mark in (m.lasting_kw as Array).duplicate():
			if int(mark.by) == pid:
				(m.lasting_kw as Array).erase(mark)
	stats.elim_order.append(pid)
	stats.elim_rounds.append(round_no)
	_ev("out", {"p": pid, "round": round_no, "by": int(last_hitter.get(pid, -1))})
	if crown == pid:
		_move_crown(-1, false)
	if not pend.is_empty() and (int(pend.def) == pid or not minions.has(int(pend.u))):
		pend = {}
	_refresh_rats()
	_sync()
	var alive := alive_ids()
	if alive.size() == 1:
		victim = pid
		_move_crown(int(alive[0]), false)
		_finish(int(alive[0]))


func _move_crown(pid: int, gain_draw: bool = true) -> void:
	if pid >= 0 and not bool(players[pid].alive):
		return
	if crown == pid:
		return
	var old := crown
	crown = pid
	stats.crown_moves += 1
	if int(stats.first_move_round) == 0:
		stats.first_move_round = round_no
	if int(stats.first_holder) < 0:
		stats.first_holder = pid
	_ev("crown", {"from": old, "to": pid, "forced": false})
	_sync()
	# 奪ったら引く。決着で渡すときは引かない。
	if gain_draw and pid >= 0 and int(cfg.steal_draw) > 0 and not over:
		_draw(pid, int(cfg.steal_draw))


## レガリアが old から to へ移ったあと：まず得た人のユニットの「レガリアを得るたび」、そのあと奪われた人の罠。
## 罠で取り返されても「得た」回数は1回と数える。罠の中でまたレガリアが動いたら、入れ子で同じ順に進む。
func _crown_triggers(old: int, to: int) -> void:
	if to < 0 or not bool(players[to].alive):
		return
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
	_fire_ctx(uid, kind, ctx)


## 攻撃者・開いた罠など、その出来事だけの対象を伴う誘発。
func _fire_ctx(uid: int, kind: String, ctx: Dictionary) -> void:
	if not minions.has(uid) or over:
		return
	var on: Dictionary = Cards.get_card(minions[uid].card).get("on", {})
	if not on.has(kind):
		return
	for e in on[kind]:
		if e.has("if") and not _cond(e["if"], ctx):
			return
	_ev("trig", {"u": uid, "kind": kind})
	_run(on[kind], ctx, kind == "turn_start" or kind == "turn_end")


## 生還の本文だけを働かせる。自然な生還の通知と印はここでは動かさない。
func _return_effect(uid: int) -> void:
	if not minions.has(uid) or not _alive(minions[uid]) or over:
		return
	var m: Dictionary = minions[uid]
	if not Cards.get_card(m.card).get("on", {}).has("return"):
		return
	players[m.owner].returned = true
	var twice := false
	for u in players[m.owner].board:
		if _alive(minions[u]) and bool(minions[u].get("return_double", false)):
			twice = true
			break
	for _i in (2 if twice else 1):
		if minions.has(uid) and _alive(minions[uid]) and not over:
			_fire(uid, "return", 0)
			_deaths()


func _survive(uid: int) -> void:
	var own: int = minions[uid].owner
	players[own].returned = true
	_ev("return", {"u": uid, "p": own})
	_return_effect(uid)
	for u in (players[own].board as Array).duplicate():
		if over or not bool(players[own].alive):
			return
		if minions.has(u) and _alive(minions[u]):
			_fire(u, "ally_return", uid)
			_deaths()
	if minions.has(uid):
		var marks: Array = minions[uid].departure.duplicate()
		(minions[uid].departure as Array).clear()
		for by in marks:
			_draw(int(by), 2)
	_deaths()


## タップへの実際の変化だけを通知する。
func _tire(uid: int) -> void:
	if over or not minions.has(uid) or not _alive(minions[uid]) or bool(minions[uid].get("tired", false)):
		return
	var m: Dictionary = minions[uid]
	m.tired = true
	_ev("tire", {"u": uid, "p": m.owner})
	for q in opponents(int(m.owner)):
		for u in (players[q].board as Array).duplicate():
			if minions.has(u) and _alive(minions[u]):
				_fire(u, "foe_tired", uid)
	_deaths()


## 自然アンタップはここを通らない。攻撃回数と1回休みの印は変えない。
func _wake(uid: int) -> void:
	if over or not minions.has(uid) or not _alive(minions[uid]) or not bool(minions[uid].get("tired", false)):
		return
	var own := int(minions[uid].owner)
	minions[uid].tired = false
	_ev("wake", {"u": uid, "p": own})
	_fire(uid, "wake", 0)
	_deaths()
	for u in (players[own].board as Array).duplicate():
		if minions.has(u) and _alive(minions[u]):
			_fire(u, "ally_wake", uid)
			_deaths()


func _random_units(candidates: Array) -> Array:
	return [] if candidates.is_empty() else [candidates[_rand(candidates.size())]]


func _run(effects: Array, ctx: Dictionary, resolve: bool) -> void:
	for e in effects:
		if over or not bool(players[int(ctx.me)].alive):
			return
		if e.has("if") and not _cond(e["if"], ctx):
			continue
		if bool(e.get("once", false)):
			var key := String(e.get("once_key", "return_once"))
			if not minions.has(ctx.src) or bool(minions[ctx.src].get(key, false)):
				continue
			minions[ctx.src][key] = true
		_do(e, ctx)
		_sync()
		if resolve:
			_deaths()


func _cond(c, ctx: Dictionary) -> bool:
	match String(c):
		"has_trap":
			return not (players[ctx.me].traps as Array).is_empty()
		"death_this_turn":
			return death_this_turn
		"crowned":
			return crown == int(ctx.me)
		"uncrowned":
			return crown != int(ctx.me)
		"unit_hit", "returned":
			return bool(players[ctx.me].get(String(c), false))
		"self_tired":
			return minions.has(ctx.src) and bool(minions[ctx.src].get("tired", false))
		"aim_atk5":
			return minions.has(ctx.aim) and atk_of(minions[ctx.aim]) >= 5
		"none_tired":
			return aims(int(ctx.me), "ally_tired").is_empty()
		"two_foe_tired":
			return aims(int(ctx.me), "foe_tired").size() >= 2
		"crown_two_tired":
			if crown < 0 or crown == int(ctx.me):
				return false
			var count := 0
			for u in players[crown].board:
				count += int(bool(minions[u].get("tired", false)))
			return count >= 2
		"other_return":
			return int(ctx.src) != int(ctx.aim)
	push_warning("知らない条件: %s" % str(c))
	return false


func _sel(to: String, ctx: Dictionary) -> Array:
	var me: int = ctx.me
	var out: Array = []
	match to:
		"aim":
			var a: int = ctx.aim
			if (a < 0 and bool(players[pid_of(a)].alive)) or (a > 0 and minions.has(a)):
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
			var n := players.size()
			for k in range(1, n):
				out.append_array(players[(me + k) % n].board)
		"crown_foes":
			if crown >= 0 and crown != me:
				out = (players[crown].board as Array).duplicate()
		"all":
			var n2 := players.size()
			for k in n2:
				out.append_array(players[(turn + k) % n2].board)
		"attacker":
			var au: int = ctx.get("attacker", 0)
			if au > 0 and minions.has(au):
				out.append(au)
		"blocker":
			var bu := int(ctx.get("blocker", 0))
			if bu > 0 and minions.has(bu):
				out.append(bu)
		"entered":
			var eu: int = ctx.get("entered", 0)
			if eu > 0 and minions.has(eu):
				out.append(eu)
		"top_tired_other":
			var best := 0
			for u in players[me].board:
				if u != int(ctx.src) and _alive(minions[u]) and bool(minions[u].get("tired", false)) and (best == 0 or atk_of(minions[u]) > atk_of(minions[best])):
					best = u
			if best > 0:
				out.append(best)
		"aim_army", "aim_top_fresh":
			var q := int(ctx.get("aim_owner", owner_of(int(ctx.aim))))
			if q >= 0:
				var best := 0
				for u in players[q].board:
					if not _alive(minions[u]):
						continue
					if to == "aim_army":
						out.append(u)
					elif not bool(minions[u].get("tired", false)) and (best == 0 or atk_of(minions[u]) > atk_of(minions[best])):
						best = u
				if best > 0:
					out.append(best)
		"thief_army":
			var q := int(ctx.get("thief", -1))
			if q >= 0:
				out = (players[q].board as Array).duplicate()
		"foes_tired", "random_foe_tired", "random_foe_fresh", "random_live_foe":
			for u in _sel("foes", ctx):
				if not _alive(minions[u]):
					continue
				var tired := bool(minions[u].get("tired", false))
				if to == "random_live_foe" or (tired and to != "random_foe_fresh") or (not tired and to == "random_foe_fresh"):
					out.append(u)
			if to.begins_with("random_"):
				out = _random_units(out)
		"random_foe":
			var candidates := _sel("foes", ctx)
			if not candidates.is_empty():
				out.append(candidates[_rand(candidates.size())])
		"all_tired":
			for u in _sel("all", ctx):
				if bool(minions[u].get("tired", false)):
					out.append(u)
		"killer":
			var killer := int(ctx.get("killer", 0))
			if minions.has(killer) and _alive(minions[killer]):
				out.append(killer)
		"thief_top":
			var thief := int(ctx.get("thief", -1))
			var best := 0
			if thief >= 0:
				for u in players[thief].board:
					if _alive(minions[u]) and (best == 0 or atk_of(minions[u]) > atk_of(minions[best])):
						best = u
			if best > 0:
				out.append(best)
		"thief":
			var th: int = ctx.get("thief", -1)
			if th >= 0:
				out.append(F(th))
	return out


func _do(e: Dictionary, ctx: Dictionary) -> void:
	var me: int = ctx.me
	match String(e.do):
		"rats":
			for _i in int(e.n):
				if _spawn(me, "i_rat") == 0:
					break
		"rat_multiply":
			var count := (players[me].board as Array).size()
			for _i in count:
				if _spawn(me, "i_rat") == 0:
					break
		"swarm_attack":
			var bonus := 2 if (players[me].board as Array).size() >= 4 else 1
			for u in players[me].board:
				minions[u].tatk = int(minions[u].tatk) + bonus
		"venom_arrow":
			for u in _sel(e.to, ctx):
				if bool(minions[u].get("tired", false)):
					_destroy(minions[u])
				else:
					_hurt(minions[u], 1, me, int(ctx.src), "spell")
		"lasting_kw":
			for u in _sel(e.to, ctx):
				(minions[u].lasting_kw as Array).append({"kw": String(e.kw), "by": me})
		"combat_kw":
			for u in _sel(e.to, ctx):
				if not (minions[u].combat_kw as Array).has(e.kw):
					(minions[u].combat_kw as Array).append(e.kw)
		"feign":
			for u in _sel(e.to, ctx):
				if not (minions[u].feign_by as Array).has(me):
					(minions[u].feign_by as Array).append(me)
				(minions[u].lasting_kw as Array).append({"kw": "decoy", "by": me})
		"poison_bait":
			players[me].poison_bait = true
			_ev("bait", {"p": me})
		"grave_hand":
			var grave: Array = players[me].grave
			if not grave.is_empty():
				_gain_card(me, String(grave.pop_back()))
				_ev("grave", {"p": me, "cards": grave.duplicate()})
		"grave_buff":
			_do({"do": "buff", "to": "self", "atk": players[me].grave.size(), "hp": players[me].grave.size()}, ctx)
		"revive":
			var grave: Array = players[me].grave
			for _i in int(e.n):
				if grave.is_empty() or (players[me].board as Array).size() >= board_limit():
					break
				var idx := _rand(grave.size())
				var cid := String(grave[idx])
				grave.remove_at(idx)
				_spawn(me, cid) # 登場の効果・手札から出したときの罠は働かない。
			_ev("grave", {"p": me, "cards": grave.duplicate()})
		"devour":
			for u in _sel(e.to, ctx):
				if u != int(ctx.src) and _alive(minions[u]):
					_destroy(minions[u])
					if not _alive(minions[u]):
						_do({"do": "buff", "to": "self", "atk": 3, "hp": 3}, ctx)
		"sacrifice_low":
			var best := 0
			for u in players[me].board:
				if best == 0 or atk_of(minions[u]) < atk_of(minions[best]):
					best = u
			if best > 0:
				_destroy(minions[best])
		"foe_duel":
			var foes: Array = []
			for k in range(1, players.size()):
				foes.append_array(players[(turn + k) % players.size()].board)
			# 同点の出た順はuid（奪取しても変わらない）。席順を先に、各席内で出た順。
			foes.sort_custom(func(a, b):
				var aa := atk_of(minions[a])
				var ab := atk_of(minions[b])
				if aa != ab:
					return aa > ab
				var oa := (int(minions[a].owner) - turn - 1 + players.size()) % players.size()
				var ob := (int(minions[b].owner) - turn - 1 + players.size()) % players.size()
				return a < b if oa == ob else oa < ob)
			if foes.size() >= 2:
				_ev("duel", {"u": foes[0], "aim": foes[1]})
				_fight(minions[foes[0]], minions[foes[1]])
		"break_traps":
			for target in _sel(e.to, ctx):
				var q := owner_of(target)
				var lost: Array = players[q].traps.duplicate()
				(players[q].traps as Array).clear()
				_ev("traps_broken", {"p": q, "by": me, "cards": lost})
		"recover_trap":
			if not bool(ctx.get("trap_recovered", false)):
				_gain_card(me, String(ctx.trap_card))
				ctx.trap_recovered = true
		"dmg":
			var n: int = e.n
			for t in _sel(e.to, ctx):
				if t < 0:
					_hit_face(pid_of(t), n, me, int(ctx.src), "spell")
				elif minions.has(t):
					_hurt(minions[t], n, me, int(ctx.src), "spell")
		"draw":
			_draw(me, int(e.n))
		"draw_tired":
			_draw(me, mini(int(e.n), aims(me, "foe_tired").size()))
		"tire":
			for u in _sel(e.to, ctx):
				_tire(u)
				if minions.has(u) and bool(e.get("skip_wake", false)):
					minions[u].skip_wake = true
		"wake":
			for u in _sel(e.to, ctx):
				_wake(u)
		"unblockable":
			for u in _sel(e.to, ctx):
				if minions.has(u):
					minions[u].unblockable = true
					_ev("unblockable", {"u": u})
		"gold":
			_gain_gold(me, int(e.n))
		"next_gold":
			players[me].next_gold = int(players[me].next_gold) + int(e.n)
			_ev("next_gold", {"p": me, "n": int(e.n)})
		"buff":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					var m2: Dictionary = minions[t]
					m2.atk = int(m2.atk) + int(e.get("atk", 0))
					m2.hp = int(m2.hp) + int(e.get("hp", 0))
					m2.max_hp = int(m2.max_hp) + int(e.get("hp", 0))
		"trick":
			(players[me].trick as Array).append({"atk": int(e.get("atk", 0)), "hp": int(e.get("hp", 0)), "kw": String(e.get("kw", ""))})
		"tatk":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					minions[t].tatk = int(minions[t].tatk) + int(e.n)
		"kw":
			var kw: String = e.kw
			var temp: bool = bool(e.get("temp", false))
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
				if kw == "tough":
					m3.tough_used = false
		"destroy":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					_destroy(minions[t])
		"heal":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					var m4: Dictionary = minions[t]
					var nh := mini(int(m4.max_hp), int(m4.hp) + int(e.n))
					if nh > int(m4.hp):
						_ev("heal", {"aim": t, "n": nh - int(m4.hp)})
						m4.hp = nh
		"life":
			var p: Dictionary = players[me]
			var nl := mini(int(p.max_hp), int(p.hp) + int(e.n))
			if nl > int(p.hp):
				_ev("heal", {"aim": F(me), "n": nl - int(p.hp)})
				p.hp = nl
		"self_dmg":
			var sd := mini(int(e.n), int(players[me].hp) - 1)
			if sd > 0:
				_hit_face(me, sd, me, 0, "self")
		"crown_take":
			if crown != me and not crown_locked():
				var old := crown
				_move_crown(me)
				_crown_triggers(old, me)
		"crown_drop":
			if crown >= 0 and not crown_locked():
				var old2 := crown
				crown = -1
				stats.crown_moves += 1
				_ev("crown", {"from": old2, "to": -1, "forced": true})
		"negate":
			_negated = true
		"negate_spell":
			_spell_negated = true
		"noblock":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					minions[t].noblock = true
					_ev("noblock", {"u": t})
		"steal_unit":
			for t in _sel(e.to, ctx):
				if t > 0 and minions.has(t):
					_steal_unit(t, me)
		"truce":
			players[me].safe = true
			_ev("truce", {"p": me})
		"fight":
			var mine: Array = players[me].board
			var best := 0
			if bool(e.get("use_src", false)):
				best = int(ctx.src) if minions.has(ctx.src) else 0
			else:
				for u in mine:
					if best == 0 or atk_of(minions[u]) > atk_of(minions[best]):
						best = u
			for t in _sel(e.to, ctx):
				if best > 0 and t > 0 and minions.has(t) and minions.has(best):
					var mb: Dictionary = minions[best]
					mb.atk = int(mb.atk) + int(e.get("atk", 0))
					mb.hp = int(mb.hp) + int(e.get("hp", 0))
					mb.max_hp = int(mb.max_hp) + int(e.get("hp", 0))
					_sync()
					_ev("duel", {"u": best, "aim": t})
					_fight(mb, minions[t])
		"return_fx":
			for u in _sel(e.to, ctx):
				_return_effect(u)
		"return_safe":
			for u in _sel(e.to, ctx):
				minions[u].return_safe = true
		"fog":
			players[me].fog = true
		"ward":
			players[me].ward = int(players[me].get("ward", 0)) + int(e.n)
		"calm":
			for u in _sel(e.to, ctx):
				var by: Array = minions[u].calm_by
				if not by.has(me):
					by.append(me)
		"departure":
			for u in _sel(e.to, ctx):
				(minions[u].departure as Array).append(me)
		"extra_attack":
			for u in _sel(e.to, ctx):
				if bool(cfg.tired_combat):
					_wake(u)
				else:
					minions[u].extra_attacks = int(minions[u].get("extra_attacks", 0)) + 1
		"return_hand":
			if String(e.to) == "dead":
				if not bool(ctx.get("returned_hand", false)):
					_gain_card(me, String(ctx.dead_card))
					ctx.returned_hand = true
			else:
				for u in _sel(e.to, ctx):
					if not minions.has(u):
						continue
					var m: Dictionary = minions[u]
					if bool(e.get("keep_full", false)) and (not _alive(m) or (players[m.owner].hand as Array).size() >= hand_limit()):
						continue
					(players[m.owner].board as Array).erase(u)
					minions.erase(u)
					_tired_atk_auras.erase(u)
					_mpub.erase(u)
					_ev("return_hand", {"u": u, "p": m.owner, "card": m.card})
					if not bool(m.get("token", false)):
						_gain_card(int(m.owner), String(m.card))
					_refresh_rats()
		"judge":
			var top := -1
			for u in minions:
				top = maxi(top, atk_of(minions[u]))
			var hit: Array = []
			for t in _sel("all", ctx):
				if atk_of(minions[t]) == top:
					hit.append(t)
			_ev("judge", {"us": hit.duplicate(), "atk": top})
			for t in hit:
				if minions.has(t):
					_destroy(minions[t])
		_:
			push_warning("知らない効果: %s" % str(e.do))


## uid を to の場へ移す（場がいっぱいなら何もしない）。その手番は攻撃できない（突撃・連撃でも）。
func _steal_unit(uid: int, to: int) -> void:
	var m: Dictionary = minions[uid]
	var from: int = m.owner
	if from == to or (players[to].board as Array).size() >= board_limit():
		return
	(players[from].board as Array).erase(uid)
	(players[to].board as Array).append(uid)
	m.owner = to
	m.sick = true
	m.attacks = 2          # その手番は攻撃できない（突撃を持っていても）。次の手番の始めに 0 へ戻る
	m.noblock = false
	_refresh_rats()
	_ev("steal_unit", {"u": uid, "from": from, "to": to})


# =====================================================================
# 倒れたユニットの片付け
# =====================================================================
## 倒れたユニットを場から外し、そのあとで「死亡：」と、持ち主の他のユニットの「他のユニットが倒れるたび」を発火させる（手番の人の席から順）。
## 同時に倒れた味方どうしも、互いの死亡を見ている（屍毒の司祭は、一緒に倒れた仲間の数だけ引く）。
func _deaths() -> void:
	var n := players.size()
	for _guard in 50:
		_refresh_rats()
		var dead: Array = []
		for i in n:
			for u in players[(turn + i) % n].board:
				var m: Dictionary = minions[u]
				if int(m.hp) <= 0 or bool(m.doomed):
					if tough_up(m):
						_endure(m)
					else:
						dead.append(m)
		if dead.is_empty():
			break
		var returners := {}
		var mourners: Array = []
		var death_watchers: Array = []
		for u in minions:
			var witness: Dictionary = minions[u]
			if bool(witness.get("return_dead", false)):
				returners[witness.owner] = true
			if Cards.get_card(witness.card).get("on", {}).has("tired_death"):
				mourners.append(witness.duplicate(true))
			var hooks: Dictionary = Cards.get_card(witness.card).get("on", {})
			if hooks.has("own_death") or hooks.has("any_death"):
				death_watchers.append(witness)
		for m in dead:
			(players[m.owner].board as Array).erase(m.uid)
			minions.erase(m.uid)
			_tired_atk_auras.erase(m.uid)
			_mpub.erase(m.uid)
			stats.deaths += 1
			death_this_turn = true
			# 首なしのように自分を手札へ戻す死亡効果は記録に入れない（満杯でも）。
			var returns_self := false
			for e in Cards.get_card(m.card).get("on", {}).get("death", []):
				if e.do == "return_hand" and e.get("to", "") == "dead":
					returns_self = true
			if not bool(m.get("token", false)) and not returns_self:
				(players[m.owner].grave as Array).append(m.card)
				if String(m.card).begins_with("i"):
					_ev("grave", {"p": m.owner, "cards": players[m.owner].grave.duplicate()})
			_ev("die", {"u": m.uid, "p": m.owner, "card": m.card})
		_sync()
		for m in dead:
			if over:
				return
			var own: int = m.owner
			var on: Dictionary = Cards.get_card(m.card).get("on", {})
			var ctx := {"me": own, "src": 0, "aim": 0, "aim_owner": -1, "dead_card": m.card, "killer": int(m.get("combat_killer", 0)), "returned_hand": false}
			if on.has("death"):
				_ev("trig_dead", {"p": own, "card": m.card})
				_run(on["death"], ctx, false)
			for witness in death_watchers:
				var hooks: Dictionary = Cards.get_card(witness.card).get("on", {})
				for hook in ["own_death", "any_death"]:
					if not hooks.has(hook) or (hook == "own_death" and int(witness.owner) != own):
						continue
					var fx: Array = hooks[hook]
					if bool(fx[0].get("once", false)) and bool(witness.get("death_once", false)):
						continue
					if bool(fx[0].get("once", false)):
						witness.death_once = true
					_ev("trig", {"u": witness.uid, "kind": hook})
					# 死亡した作者も同時死亡を見届ける。onceは上で共有枠を消費済み。
					var effects: Array = fx.duplicate(true)
					for e in effects:
						e.erase("once")
					_run(effects, {"me": int(witness.owner), "src": int(witness.uid), "aim": 0, "aim_owner": -1}, false)
			if bool(m.get("tired", false)):
				if returners.has(own) and not bool(ctx.returned_hand):
					_gain_card(own, String(m.card))
				for witness in mourners:
					if int(witness.owner) == own:
						_ev("trig", {"u": witness.uid, "kind": "tired_death"})
						_run(Cards.get_card(witness.card).on.tired_death, {"me": own, "src": 0, "aim": 0, "aim_owner": -1}, false)
			for u in (players[own].board as Array).duplicate():
				if over:
					return
				if minions.has(u) and int(minions[u].hp) > 0 and not bool(minions[u].doomed):
					_fire(u, "ally_death", 0)
			for d2 in dead:
				if over:
					return
				if int(d2.uid) != int(m.uid) and int(d2.owner) == own:
					var on2: Dictionary = Cards.get_card(d2.card).get("on", {})
					if on2.has("ally_death"):
						_ev("trig_dead", {"p": own, "card": d2.card})
						_run(on2["ally_death"], {"me": own, "src": 0, "aim": 0, "aim_owner": -1}, false)


# =====================================================================
# 試験・道具用（遊びの中では使わない）
# =====================================================================
## 山札も手札もない n 人の卓を作る（3周目・席0の手番・1ゴールド・レガリアは卓の真ん中）。
func dbg_blank(n: int, seed_value: int = 1) -> void:
	rng = Rng.mix(seed_value)
	_make_players(n, 0)
	turn = 0
	round_no = 3
	turns_taken = n * 2 + 1
	players[0].gold = 1
	players[0].gold_turn = 1


## ユニットを直接置く。ready＝すぐ攻撃できる状態か。
func dbg_spawn(pid: int, cid: String, _front: bool = true, ready: bool = true) -> int:
	var uid := _spawn(pid, cid)
	if uid > 0 and ready:
		minions[uid].sick = false
	return uid


# キャンペーンの始まり・二幕目用。既存の解決器と出来事の形をそのまま使う。
func campaign_spawn(pid: int, cid: String, ready: bool = false) -> int:
	var uid := _spawn(pid, cid)
	if uid > 0 and ready:
		minions[uid].sick = false
	_sync()
	return uid


func campaign_traps(pid: int, count: int) -> void:
	var p: Dictionary = players[pid]
	var left := count
	# 最初の手札に来ていても、元のデッキにあった罠は伏せられる。
	for source in [p.deck, p.hand]:
		for cid in (source as Array).duplicate():
			if left <= 0 or (p.traps as Array).size() >= MAX_TRAPS:
				break
			if Cards.get_card(cid).get("kind", "") == "t":
				(source as Array).erase(cid)
				(p.traps as Array).append(cid)
				_ev("trap_set", {"p": pid, "card": cid, "slot": (p.traps as Array).size() - 1})
				left -= 1
	_sync()
