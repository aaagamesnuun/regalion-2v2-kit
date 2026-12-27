extends RefCounted
## 2vs2 のルール（画面なしで動く。ボットとシミュもこれを使う）。
## 席 0・1 がチーム0、席 2・3 がチーム1。デッキは席ごとに、プリセットの名前（"a"・"b"）か、札の id の並び（作った山）で渡す。
## チームで共有：ライフ・マナ・場。手札と山は席ごと。手番はチーム交互、チームの中は好きな順。
## 対象の表し方：駒は uid（1 以上）。王は -1（チーム0）・-2（チーム1）。
## キーワード・条件・知らない効果は拡張（src/tag/ext/*.gd）が受け持つ。ここにキーワードの直書きは置かない。
## マナ：共有（s.teams[t].mana）に加えて、席ごとの個人マナ（s.seats[i].pmana）と贈りマナ（s.seats[i].gift）。払う順は 贈り → 個人 → 共有。
## 使うときだけ出来るキー（ボットが1手ごとに状態を複製するので、無いときは置かない。読むときは .get(キー, 0)）：
##   s.seats[i].pmana・gift／s.teams[t].debt（前借り）・save（この手番の持ち越しの枠）・carry（次の手番に足すぶん）
##   s.teams[t].turn・s.seats[i].turn（手番の中の覚え。手番の頭で消える）→ 書くときは team_turn(t)・seat_turn(i) で取る
##   s.pend（割りこみの保留）・s.traps（伏せた罠 [チーム0, チーム1]）・s.trap_n・s.teams[t].steals（横取り権の残り）
## 割りこみ（W3）：札を出す・攻撃する、の途中で止めて敵チームに「使う／見送る」を聞く（保留）。react・pass_react で答える。
##   保留の間は play・attack・flip・end_turn は通らない。1回の保留で起きる割りこみは1つだけ。
## 投了（12-22）：concede(seat, on)。いつでも出せる（保留の間も・相手の手番でも）。同じチームの二人がそろうとそのチームの負け（s.why＝"concede"）。
##   申し出は s.seats[i].concede（使うときだけ出来るキー）。作者が切る＝取り消し、相方が切る＝断る（申し出が消える）。
##   断られた人は s.seats[i].concede_cd：次の味方の手番が始まるまで申し出られない（astra の指摘・進行役 12-22。連打の嫌がらせを止める）。

const Cards = preload("cards.gd")
const Ext = preload("ext.gd")
const Charm = preload("charm.gd")      # チャーム（cfg.charm がある試合だけ）

const CFG := {
	"life": 25,           # 12-22 遊んだメモ「ライフ30が多いかも。25でまず試すべきかも」→ 30 から 25 へ（部屋のつまみ・パターンの over.life が勝つ）
	"mana_first": 1,      # 各チームの最初の手番のマナ
	"mana_max": 10,
	"hand_first": 3,      # 先攻チームの最初の手札（1人ぶん）
	"hand_second": 4,     # 後攻チーム
	"second_mana": 0,     # 後攻チームのマナの上乗せ（毎手番。上限までは先攻より多い）
	"second_coin": 2,     # 後攻チームの最初の手番だけのマナの上乗せ（ver0.16.1 までの形。いまは coins）
	"coins": 0,           # 後攻チームに配る札「コイン」の枚数：1＝二人のどちらかに1枚（試合の種で決まる）／2＝1人1枚ずつ
	"board_max": 7,
	"hand_max": 9,
	"shared_units": false, # true＝相方の駒も動かせる
	"personal_mana": 0,    # n なら、各席に「その人だけのマナ」が手番ごとに n（持ち越さない）
	"steal_rights": 0,     # 横取り権：チームごとに試合でこの回数（0＝無し）
	"steal_min_cost": 4,   # 横取りできる駒のコストの下限
	"trap_max": 2,         # 伏せて置ける罠（チームで）
	"react_secs": 6,       # 割りこみを聞く秒数（卓が読むだけ。ルールには入れない）
	"draw_mode": "both",   # 手番の頭に引く人：both＝二人とも／alt＝1人だけ・手番ごとに交代（最初は共通の席の若い方）。12-22 メモ「両方ドローするとリソース余りすぎる」
	"first_mana_cut": [0, 0], # チームごと（共通の席順のチーム：席0・1＝0）。そのチームの最初の手番だけ、マナがその数だけ少ない（0 未満にはしない）
}
const BIG_ATK := 5           # 「攻撃力5以上の駒」を狙う札の境目

var s: Dictionary = {}       # 状態（丸ごと複製できる）
var cfg: Dictionary = {}
var events: Array = []       # 画面が再生する出来事
var log_on := true
var _seed := 1
var _perm: Array = [0, 1, 2, 3]   # setup の perm（共通の席 → この画面の席）。複製でも同じ
var _ctx_unit := 0           # 罠の効果の間だけ：対象の言葉 ctx_unit（攻撃している駒／いま出た駒）
var _cancel := false         # 罠の効果の間だけ：["cancel"] が起きた
var no_enter := false        # 奪って出す・表にする間だけ true（拡張の summoned が「出たとき」を起こさないため）
var _dead: Dictionary = {}   # 「倒れたとき」を行っている間だけ：その倒れた駒（もう場にいない。拡張の「場に出しなおす」などが読む）
var _now := ""               # 札を解決している間だけ：その札の id（拡張の「もう一度行う」が読む）
var tmp: Dictionary = {}     # 拡張が1回の解決の間だけ使う覚え（複製しない・決着に残さない）


static func team_of(seat: int) -> int:
	return 0 if seat < 2 else 1


static func mate_of(seat: int) -> int:
	return seat ^ 1


static func king_of(team: int) -> int:
	return -1 - team


## perm＝オンライン用。全員が同じ試合を「自分が席0」の並びで持つための並べ替え（perm[共通の席] = この画面での席）。
## 乱数を使うのは山を切る所と先攻決めだけなので、そこを共通の席の順で引けば、どの画面でも同じ試合になる。
func setup(seed_v: int, decks: Array = ["a", "b", "a", "b"], over: Dictionary = {}, perm: Array = [0, 1, 2, 3]) -> void:
	if Cards.pool_id() == "night_u":
		Cards.set_tide_again(bool(over.get("tide_again", false)))
	cfg = CFG.duplicate()
	for k in over:
		cfg[k] = over[k]
	_perm = perm.duplicate()
	_seed = maxi(1, seed_v)
	s = {"rng": _seed, "uid": 0, "turn_team": -1, "turn_no": 0, "over": false, "winner": -1, "first": 0,
		"teams": [], "seats": []}
	for t in 2:
		s.teams.append({"life": int(cfg.life), "mana": 0, "mana_max": 0, "board": [], "turns": 0})
	for i in 4:
		s.seats.append({"deck_id": (String(decks[i]) if _is_name(decks[i]) else "custom"), "deck": [], "hand": [], "played": false, "fatigue": 0, "done": false})
	for c in 4:
		var i := int(perm[c])
		var d: Array = Cards.deck(String(decks[i])) if _is_name(decks[i]) else (decks[i] as Array).duplicate()
		_shuffle(d)
		s.seats[i].deck = d
	if cfg.has("charm"):
		Charm.begin(self)
	s.first = team_of(int(perm[_rand(2) * 2]))
	if int(cfg.get("steal_rights", 0)) > 0:
		for t in 2:
			s.teams[t]["steals"] = int(cfg.steal_rights)
	for i in 4:
		var n: int = int(cfg.hand_first) if team_of(i) == int(s.first) else int(cfg.hand_second)
		for _k in n:
			_draw(i, true)
	_give_coins()
	_start_turn(int(s.first))


## 後攻チームにコインを配る（手札の右端に。山から引いた枚数とは別）。どちらの席かは共通の席順と種だけで決める＝どの画面でも同じ。乱数は進めない。
func _give_coins() -> void:
	var n := clampi(int(cfg.get("coins", 0)), 0, 2)
	if n == 0:
		return
	var ct := 0 if team_of(int(_perm[0])) != int(s.first) else 1      # 後攻チーム（共通の席順）
	for k in n:
		var seat := int(_perm[ct * 2 + (_seed + k) % 2])
		var hand: Array = s.seats[seat].hand
		if hand.size() < int(cfg.hand_max):      # 手札の上限は、コインでも超えない（ふだんの上限 9 では起きない）
			hand.append(Cards.COIN)


static func _is_name(v) -> bool:
	return v is String or v is StringName


func clone():
	var g = get_script().new()
	g.s = s.duplicate(true)
	g.cfg = cfg
	g._perm = _perm
	g.log_on = false
	return g


# ---------------------------------------------------------------- 乱数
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


# ---------------------------------------------------------------- 読む
func board(team: int) -> Array:
	return s.teams[team].board


func find_unit(uid: int) -> Dictionary:
	for t in 2:
		for u in s.teams[t].board:
			if int(u.uid) == uid:
				return u
	return {}


func unit_team(uid: int) -> int:
	for t in 2:
		for u in s.teams[t].board:
			if int(u.uid) == uid:
				return t
	return -1


## この手番の覚え（チーム・席）。無ければ作る。played＝この手番に出した札の数。
func team_turn(team: int) -> Dictionary:
	var tm: Dictionary = s.teams[team]
	if not tm.has("turn"):
		tm["turn"] = {}
	return tm.turn


func seat_turn(seat: int) -> Dictionary:
	var st: Dictionary = s.seats[seat]
	if not st.has("turn"):
		st["turn"] = {}
	return st.turn


## チームの共有のマナ。
func mana() -> int:
	return int(s.teams[int(s.turn_team)].mana) if int(s.turn_team) >= 0 else 0


## その席が払える合計（贈り＋個人＋共有）。手番でないチームの席は 0。
func mana_for(seat: int) -> int:
	if int(s.turn_team) != team_of(seat):
		return 0
	var st: Dictionary = s.seats[seat]
	return int(st.get("gift", 0)) + int(st.get("pmana", 0)) + mana()


## その席がいま出すときのコスト。「なだれ」（凶星）は、この手番に味方が出した札1枚につき1下がる。
func cost_of(seat: int, c: Dictionary) -> int:
	var cost := int(c.cost) if not cfg.has("charm") else Charm.cost(self, seat, c, int(c.cost))
	var tt: Dictionary = s.teams[team_of(seat)].get("turn", {}) if team_of(seat) == int(s.turn_team) else {}
	if tt.has("played") and ((c.kw as Array).has("nadare") or s.seats[seat].get("turn", {}).has("tilt")):
		cost = maxi(0, cost - int(tt.played))
	return cost


## 山札を切り直す（ボットが、知らない順を知らないまま読むため）。めくられて全員に見えている いちばん上の札（seats[i].open）は動かさない。
func hide_deck(seat: int) -> void:
	var st: Dictionary = s.seats[seat]
	var deck: Array = st.deck
	var top = deck.pop_back() if st.has("open") and not deck.is_empty() else null
	deck.sort()
	_shuffle(deck)
	if top != null:
		deck.append(top)


## いま出したら合う条件 {キー: bool}（その札の条件つきの効果のぶん）。closer のような払ったあとの条件も、その札のコストで計算する。
func conds(seat: int, cid_or_card) -> Dictionary:
	var c: Dictionary = cid_or_card if cid_or_card is Dictionary else Cards.get_card(String(cid_or_card))
	var out := {}
	var act := _active(seat, c)
	for t in Cards.trigs_of(c):
		out[t] = act.has(t)
	return out


## いま合っている条件のキーの並び。
func _active(seat: int, c: Dictionary) -> Array:
	var ts: Array = Cards.trigs_of(c)
	if ts.is_empty():
		return []
	var ctx := {"mana_after": mana_for(seat) - cost_of(seat, c), "first": int(s.teams[team_of(seat)].get("turn", {}).get("played", 0)) == 0,
		"linked": linked(seat)}
	var out: Array = []
	for t in ts:
		if Ext.cond(self, String(t), seat, c, ctx) == 1:
			out.append(t)
	return out


## 札の途中に書かれた条件のうち、出す直前の状態で決まるもの。
func _play_checks(seat: int, c: Dictionary) -> Dictionary:
	var out := {}
	for name in c.inline_conds:
		out[name] = Ext.cond(self, String(name), seat, c, {}) == 1
	return out


func linked(seat: int) -> bool:
	return bool(s.seats[mate_of(seat)].played)


func can_control(seat: int, u: Dictionary) -> bool:
	return int(u.owner) == seat or (bool(cfg.shared_units) and team_of(int(u.owner)) == team_of(seat))


## その札を出すときに選べる対象（選ばない札は [0]。出せないなら []）。opts.down＝伏せて出す（伏せのキーワードの駒だけ）。
func play_targets(seat: int, hi: int, opts = null) -> Array:
	if bool(s.over) or team_of(seat) != int(s.turn_team) or s.has("pend"):
		return []
	var hand: Array = s.seats[seat].hand
	if hi < 0 or hi >= hand.size():
		return []
	var c: Dictionary = Cards.get_card(String(hand[hi]))
	var team := team_of(seat)
	if opts != null and bool(opts.get("down", false)):
		if not bool(c.get("down_ok", false)) or board(team).size() >= int(cfg.board_max) or int(Cards.DOWN.cost) > mana_for(seat):
			return []
		return [0]
	if c.has("blood") and int(c.blood) >= int(s.teams[team].life):
		return []
	if cost_of(seat, c) > mana_for(seat):
		return []
	for m in Ext._h.play_block:
		if m.play_block(self, seat, c) != "":
			return []
	if bool(c.get("ride_ok", false)):
		# 騎乗：ふつうに出す（0。場に空きがあるとき）か、味方の駒1体に乗せる（その uid。場が満員でも乗せられる）
		var on_to: Array = [0] if board(team).size() < int(cfg.board_max) else []
		for ru in board(team):
			on_to.append(int(ru.uid))
		return on_to
	if board(team).size() >= int(cfg.board_max) and (String(c.kind) == "m" or Cards.summon_only(c, _active(seat, c))):
		if bool(c.get("room_ok", false)):
			return _pick_list(seat, String(c.on[0][1]))      # 捧げる駒：満員でも、捧げて空いた所に出る
		return []     # 場が満員：駒も、いま起きる効果が駒を出すだけの呪文も出せない
	if String(c.kind) == "t":
		return [0] if _traps(team).size() < int(cfg.trap_max) else []
	var pick := ""
	if not c.has("inline_conds"):
		for op in c.on:
			if String(op[1]).begins_with("pick_"):
				pick = String(op[1])
				break
	if pick == "" and (c.has("inline_conds") or not (c.trigs as Array).is_empty()):
		var act := _active(seat, c)
		if act.is_empty() and String(c.kind) == "s" and (c.on as Array).is_empty():
			return []     # 条件が1つも合わず、何も起きない呪文は出せない（why_not＝"nofx"）
		pick = Cards.pick_of(c, act, _play_checks(seat, c) if c.has("inline_conds") else {})
	if pick == "":
		return [0]
	var out := _pick_list(seat, pick)
	if out.is_empty():
		# 対象がいない：駒は効果なしで出せる。呪文は出せない
		return [0] if String(c.kind) == "m" else []
	return out


## その札がいま出せない理由（出せるなら ""）。"turn"・"pend"・"mana"・"full"・"traps"・"nofx"（条件が合わず何も起きない呪文）・"target"。
func why_not(seat: int, hi: int) -> String:
	if bool(s.over) or team_of(seat) != int(s.turn_team):
		return "turn"
	if s.has("pend"):
		return "pend"
	var hand: Array = s.seats[seat].hand
	if hi < 0 or hi >= hand.size():
		return "turn"
	if not play_targets(seat, hi).is_empty():
		return ""
	var c: Dictionary = Cards.get_card(String(hand[hi]))
	var team := team_of(seat)
	if c.has("blood") and int(c.blood) >= int(s.teams[team].life):
		return "blood"
	if cost_of(seat, c) > mana_for(seat):
		return "mana"
	for m in Ext._h.play_block:
		var reason: String = m.play_block(self, seat, c)
		if reason != "":
			return reason
	if board(team).size() >= int(cfg.board_max) and String(Cards.pick_of(c, _active(seat, c))) == "pick_enemy_take":
		return "full"
	if board(team).size() >= int(cfg.board_max) and (String(c.kind) == "m" or Cards.summon_only(c, _active(seat, c))):
		return "full"
	if String(c.kind) == "t":
		return "traps"
	if String(c.kind) == "s" and (c.on as Array).is_empty() and not (c.trigs as Array).is_empty() and _active(seat, c).is_empty():
		return "nofx"
	return "target"


## 選ぶ対象の言葉（pick_…）で、その席が選べる対象。
func _pick_list(seat: int, pick: String) -> Array:
	var team := team_of(seat)
	var out: Array = []
	match pick:
		"pick_enemy_unit":
			for u in board(1 - team):
				out.append(int(u.uid))
		"pick_enemy_big":
			for u in board(1 - team):
				if int(u.atk) >= BIG_ATK:
					out.append(int(u.uid))
		"pick_enemy_hurt":
			for u in board(1 - team):
				if int(u.hp) < int(u.max_hp):
					out.append(int(u.uid))
		"pick_enemy":
			for u in board(1 - team):
				out.append(int(u.uid))
			out.append(king_of(1 - team))
		"pick_ally":
			for u in board(team):
				out.append(int(u.uid))
		"pick_mate":
			for u in board(team):
				if int(u.owner) == mate_of(seat):
					out.append(int(u.uid))
		_:
			out = Ext.pick_list(self, pick, seat)
	if not Ext._targetable.is_empty():
		out = out.filter(func(t): return int(t) <= 0 or Ext.targetable(self, find_unit(int(t)), seat))
	return out


func attack_targets(seat: int, uid: int) -> Array:
	if bool(s.over) or team_of(seat) != int(s.turn_team) or s.has("pend"):
		return []
	var u := find_unit(uid)
	if u.is_empty() or not can_control(seat, u) or unit_team(uid) != team_of(seat):
		return []
	if bool(u.sick) or int(u.atk) <= 0 or (not Ext._can_attack.is_empty() and not Ext.can_attack(self, u)):
		return []
	var maxn := Ext.max_attacks(self, u, 1)
	if int(u.attacks) >= maxn + int(u.extra):
		return []
	var foe := 1 - team_of(seat)
	var all: Array = []
	for e in board(foe):
		all.append(int(e.uid))
	if not (cfg.has("charm") and Charm.rushing(self, u)):
		all.append(king_of(foe))
	return Ext.attack_targets(self, u, all)


# ---------------------------------------------------------------- 動かす
func _start_turn(team: int) -> void:
	s.turn_team = team
	s.turn_no = int(s.turn_no) + 1
	var tm: Dictionary = s.teams[team]
	tm.turns = int(tm.turns) + 1
	var bonus: int = int(cfg.second_mana) if team != int(s.first) else 0
	tm.mana_max = mini(int(cfg.mana_max), int(cfg.mana_first) + int(tm.turns) - 1 + bonus)
	tm.mana = tm.mana_max
	if team != int(s.first) and int(tm.turns) == 1:
		tm.mana = int(tm.mana) + int(cfg.second_coin)
	if int(tm.turns) == 1:
		var cut: Array = cfg.get("first_mana_cut", [0, 0])
		var ct := team_of(int(_perm.find(team * 2)))      # この画面のチーム → 共通の席順のチーム
		if ct < cut.size() and int(cut[ct]) > 0:
			tm.mana = maxi(0, int(tm.mana) - int(cut[ct]))
	# 持ち越し（save）と前借り（debt）
	if tm.has("carry") or tm.has("debt"):
		tm.mana = maxi(0, int(tm.mana) + int(tm.get("carry", 0)) - int(tm.get("debt", 0)))
		tm.erase("carry")
		tm.erase("debt")
	tm.erase("turn")
	for i in 4:
		var st: Dictionary = s.seats[i]
		st.erase("gift")
		st.erase("pmana")
		if team_of(i) == team:
			st.erase("turn")
			st.erase("concede_cd")      # 断られた投了の申し出は、次の味方の手番からまた出せる
			if int(cfg.personal_mana) > 0:
				st["pmana"] = int(cfg.personal_mana)
	for u in tm.board:
		if int(u.get("sleep", 0)) > 0:
			u.sleep = int(u.sleep) - 1      # 眠っている駒は、この手番も攻撃できない
			u.sick = true
			u["nap"] = 1                    # この手番は眠っている（出たばかりの駒と見分ける。起こす札でだけ起きる）
		else:
			u.sick = false
			u.erase("nap")
		u.attacks = 0
		u.extra = 0
	_ev({"t": "turn", "team": team, "mana": int(tm.mana)})
	# 引く（山切れの疲労）順は、共通の席順（どの画面でも同じ順）
	# draw_mode＝alt：引くのは1人だけ。そのチームが引く手番の数 k（先攻は2手番目から）で、共通の席の若い方 → もう一方と交代
	var alt := String(cfg.get("draw_mode", "both")) == "alt"
	var k := int(tm.turns) - (2 if team == int(s.first) else 1)
	var nth := 0
	for c in 4:
		var seat := int(_perm[c])
		if team_of(seat) != team:
			continue
		s.seats[seat].played = false
		s.seats[seat].done = false
		if int(tm.turns) > 1 or team != int(s.first):
			if not alt or nth == k % 2:
				_draw(seat, false)
		nth += 1
	if not Ext._turn_start.is_empty():
		Ext.turn_start(self, team)
	if Ext.has("start_board"):
		for m in Ext._h.start_board:
			m.start_board(self, team)
	else:
		_fx_board(team, "start")
	_check_over()


func end_turn() -> void:
	if bool(s.over) or s.has("pend"):
		return
	var team := int(s.turn_team)
	_ev({"t": "end", "team": team})
	if not Ext._turn_end.is_empty():
		Ext.turn_end(self, team)
	_fx_board(team, "end")
	_check_over()
	if bool(s.over):
		return
	var tm: Dictionary = s.teams[team]
	if tm.has("save"):
		tm["carry"] = mini(int(tm.save), int(tm.mana))
		tm.erase("save")
	var next := 1 - team
	for m in Ext._h.next_team:
		next = m.next_team(self, team, next)
	_start_turn(next)


## そのチームの駒の「手番の始め・終わり」の効果を、出た順に行う。
func _fx_board(team: int, key: String) -> void:
	var any := false
	for u in board(team).duplicate():
		var c: Dictionary = Cards.get_card(String(u.cid))
		if (c[key] as Array).is_empty() or find_unit(int(u.uid)).is_empty() or int(u.hp) <= 0:
			continue
		any = true
		_ev({"t": "trigger", "cid": String(u.cid), "seat": int(u.owner), "uid": int(u.uid)})
		_run(c[key], int(u.owner), int(u.uid), 0)
	if any:
		_reap()


func _draw(seat: int, quiet: bool) -> void:
	var st: Dictionary = s.seats[seat]
	if (st.deck as Array).is_empty():
		st.fatigue = int(st.fatigue) + 1
		_hit_king(team_of(seat), int(st.fatigue), "fatigue")
		return
	var cid: String = st.deck.pop_back()
	st.erase("open")
	if (st.hand as Array).size() >= int(cfg.hand_max):
		_ev({"t": "burn", "seat": seat, "cid": cid})
		return
	st.hand.append(cid)
	if not quiet:
		_ev({"t": "draw", "seat": seat, "cid": cid})


## 札を出す。opts.down＝伏せて出す（2マナ・2/2・能力なし）。途中で割りこみの保留が開くことがある（それでも true）。
func play(seat: int, hi: int, target: int = 0, opts = null) -> bool:
	var ts := play_targets(seat, hi, opts)
	if ts.is_empty() or not ts.has(target):
		return false
	var st: Dictionary = s.seats[seat]
	var cid: String = st.hand[hi]
	var c: Dictionary = Cards.get_card(cid)
	var team := team_of(seat)
	var down: bool = opts != null and bool(opts.get("down", false))
	var act: Array = [] if down else _active(seat, c)
	var play_fx := {}
	if not down and (c.has("inline_conds") or c.has("play_context")):
		play_fx = {"cid": cid, "checks": _play_checks(seat, c) if c.has("inline_conds") else {}}
	st.hand.remove_at(hi)
	var paid := _pay(seat, int(Cards.DOWN.cost) if down else cost_of(seat, c))
	st.played = true
	var tt := team_turn(team)
	tt["played"] = int(tt.get("played", 0)) + 1
	var sv := seat_turn(seat)
	sv["played"] = int(sv.get("played", 0)) + 1
	if cfg.has("charm") and not down:
		Charm.played(self, seat, c)
	if log_on:
		var e := {"t": "play", "seat": seat, "cid": "_down" if down else cid, "hi": hi, "target": target, "linked": act.has("link"),
			"mana": int(s.teams[team].mana), "paid": paid, "conds": act}
		if down:
			e["down"] = true
		_ev(e)
	if not down:
		if c.has("blood"):
			Ext.op(self, ["pay_blood", "me", int(c.blood)], seat, 0, 0)
			if cfg.has("charm"):
				Charm.bled(self, seat, int(c.blood))
		var steal := String(c.kind) == "m" and _can_steal(1 - team, c)
		var spell := String(c.kind) == "s" and s.has("traps")
		if steal or spell:
			var ctx := {"seat": seat, "cid": cid, "target": target, "act": act, "paid": paid}
			if not play_fx.is_empty():
				ctx["play_fx"] = play_fx
			if _ask("play", 1 - team, ctx, "spell" if spell else "", steal):
				return true
	_play_rest(seat, cid, target, act, down, false, play_fx)
	return true


## 払う：贈り → 個人 → 共有。内訳を返す。
func _pay(seat: int, cost: int) -> Dictionary:
	var st: Dictionary = s.seats[seat]
	var pay_gift := 0
	var pay_own := 0
	if st.has("gift"):
		pay_gift = mini(int(st.gift), cost)
		st.gift = int(st.gift) - pay_gift
	if st.has("pmana"):
		pay_own = mini(int(st.pmana), cost - pay_gift)
		st.pmana = int(st.pmana) - pay_own
	var pay_team := cost - pay_gift - pay_own
	var team := team_of(seat)
	s.teams[team].mana = int(s.teams[team].mana) - pay_team
	return {"gift": pay_gift, "own": pay_own, "team": pay_team}


## 出した札の続き（駒を出す・効果・罠を伏せる）。cancel なら効果は起きない。
func _play_rest(seat: int, cid: String, target: int, act: Array, down: bool, cancel: bool, play_fx: Dictionary) -> void:
	var c: Dictionary = Cards.get_card(cid)
	var uid := 0
	var redirected := false
	_now = cid
	if down:
		uid = _summon(seat, "_down", cid)
	elif not cancel:
		if String(c.kind) == "m":
			for m in Ext._h.redirect_unit:
				if m.redirect_unit(self, seat, cid):
					redirected = true
					break
			if not redirected:
				var room: bool = bool(c.get("room_ok", false)) and target > 0 and unit_team(target) == team_of(seat)
				cfg.board_max = int(cfg.board_max) + (1 if room else 0)      # 捧げる駒：満員でも先に出て、すぐ1体捧げる（倒れたときに出る駒に、場所を取られない）
				uid = Ext.ride(self, seat, c, target) if target > 0 and bool(c.get("ride_ok", false)) else _summon(seat, cid)
				cfg.board_max = int(cfg.board_max) - (1 if room else 0)
		for m in Ext._h.settle_entries:
			m.settle_entries(self)
		if uid > 0 and cfg.has("charm"):
			Charm.entered(self, seat, uid, c)
		if String(c.kind) == "t":
			_set_trap(seat, cid)
		elif not redirected:
			var again: int = Charm.times(self, seat) - 1 if cfg.has("charm") else 0      # こだま：駒の「出たとき」と、連携が、もう1回起きる
			_run(c.on, seat, uid, target, play_fx)
			for _k in (again if uid > 0 and not (c.on as Array).is_empty() else 0):
				Charm.again(self, seat, uid)
				_run(c.on, seat, uid, target, play_fx)
			for t in act:
				if t == "link":
					_ev({"t": "link", "seat": seat, "cid": cid, "uid": uid})
				elif uid > 0:
					_ev({"t": "kwfx", "uid": uid, "kw": t, "text": Cards.trig_name(t)})
				else:
					_ev({"t": "kwfx", "seat": seat, "kw": t, "text": Cards.trig_name(t)})
				_run(c[t], seat, uid, target, play_fx)
				for _k in (again if t == "link" else 0):
					Charm.again(self, seat, uid)
					_run(c[t], seat, uid, target, play_fx)
				if not Ext._triggered.is_empty():
					Ext.triggered(self, String(t), seat, uid)
	if not Ext._played.is_empty():
		# 置き先を奪われても、手札から札を使ったこと自体は元の席で数える。
		Ext.played(self, seat, c.merged({"kind": ""}, true) if redirected else c, uid)
	_now = ""
	_reap()
	if not play_fx.is_empty():
		Ext.after_play(self, seat, play_fx)
	_check_over()
	if uid > 0 and s.has("traps") and not bool(s.over) and not find_unit(uid).is_empty():
		_ask("summoned", 1 - team_of(seat), {"seat": seat, "cid": "_down" if down else cid, "uid": uid}, "summoned", false)


## real＝伏せて出すときの表の札（u.cid は "_down"、u.flags.real に表の札）。
func _summon(seat: int, cid: String, real: String = "") -> int:
	var team := team_of(seat)
	if board(team).size() >= int(cfg.board_max):
		return 0
	var c: Dictionary = Cards.get_card(cid)
	s.uid = int(s.uid) + 1
	var kw: Array = (c.kw as Array).duplicate()
	var u := {"uid": int(s.uid), "cid": cid, "owner": seat, "atk": int(c.atk), "hp": int(c.hp), "max_hp": int(c.hp), "kw": kw,
		"sick": true, "attacks": 0, "extra": 0, "tough": false, "sleep": 0, "flags": {}}
	if real != "":
		u.flags["real"] = real
	Ext.summoned(self, u, c)
	board(team).append(u)
	_ev({"t": "summon", "uid": int(u.uid), "seat": seat, "cid": cid, "team": team})
	return int(u.uid)


func attack(seat: int, uid: int, target: int) -> bool:
	if not attack_targets(seat, uid).has(target):
		return false
	var u := find_unit(uid)
	u.attacks = int(u.attacks) + 1
	if cfg.has("charm"):
		Charm.attacked(self, int(u.owner))
	if s.has("traps") and _ask("attack", 1 - team_of(seat), {"seat": seat, "uid": uid, "target": target}, "attack", false):
		return true
	_attack_rest(seat, uid, target)
	return true


## チャームを使う（charm.gd）。n＝何番目のチャームか（切り替わる前の物だけ通る）、uid＝味方の駒、target＝敵の駒、hi＝捨てる手札
func charm(seat: int, n: int, uid: int = 0, target: int = 0, hi: int = -1) -> bool:
	return Charm.use(self, seat, n, uid, target, hi)


## 駒 u が駒 d を攻撃したときに与える数（チャームの足し前こみ。画面の見込みも同じ物を読む）
func strike(u: Dictionary, d: Dictionary) -> int:
	return int(u.atk) + (Charm.hit(self, u, d) if cfg.has("charm") else 0)


func _attack_rest(seat: int, uid: int, target: int) -> void:
	var u := find_unit(uid)
	_ev({"t": "attack", "uid": uid, "target": target, "seat": seat})
	Ext.before_attack(self, u, target)
	var c: Dictionary = Cards.get_card(String(u.cid))
	if not (c.attack as Array).is_empty():
		_ev({"t": "trigger", "cid": String(u.cid), "seat": int(u.owner), "uid": uid})
		_run(c.attack, int(u.owner), uid, target)
	if int(u.hp) <= 0 or find_unit(uid).is_empty():
		pass      # 攻撃するときの効果で倒れた
	elif target < 0:
		var n := int(u.atk)
		_hit_king(-1 - target, n, "attack", u)
		if not Ext._after_attack.is_empty():
			Ext.after_attack(self, u, target, false, 0)
	else:
		var d := find_unit(target)
		if not d.is_empty() and int(d.hp) > 0:
			var back := 0 if cfg.has("charm") and Charm.clean(self, u, d) else int(d.atk)
			var hp0 := int(d.hp)
			var hit := strike(u, d)
			_hit_unit(d, hit, u)
			if back > 0 and Ext.counter(self, u, d):
				_hit_unit(u, back, d)
			var killed := int(d.hp) <= 0
			if not Ext._after_attack.is_empty():
				Ext.after_attack(self, u, target, killed, maxi(0, hit - hp0) if killed else 0)
	_reap()
	_check_over()


# ---------------------------------------------------------------- 割りこみ（保留・横取り権・罠・伏せ）
## いまの保留の写し（無ければ {}）。
func pending() -> Dictionary:
	return (s.pend as Dictionary).duplicate(true) if s.has("pend") else {}


## その席がいま選べる割りこみ [{what: "steal"} | {what: "trap", n}]（答え済み・聞かれていなければ []）。
func asks_for(seat: int) -> Array:
	if not s.has("pend"):
		return []
	var p: Dictionary = s.pend
	if bool(p.said.get(seat, true)):
		return []
	return (p.asks.get(seat, []) as Array).duplicate(true)


func _traps(team: int) -> Array:
	return s.traps[team] if s.has("traps") else []


func _find_trap(seat: int, n: int) -> Dictionary:
	for tr in _traps(team_of(seat)):
		if int(tr.n) == n and int(tr.seat) == seat:
			return tr
	return {}


## 罠を使うときに選べる対象（選ばない罠は [0]。選ぶ罠で対象が無ければ []）。
func trap_targets(seat: int, n: int) -> Array:
	var tr := _find_trap(seat, n)
	if tr.is_empty():
		return []
	for op in Cards.get_card(String(tr.cid)).get("trap", []):
		if op.size() > 1 and String(op[1]).begins_with("pick_"):
			return _pick_list(seat, String(op[1]))
	return [0]


func _can_steal(team: int, c: Dictionary) -> bool:
	return int(cfg.get("steal_rights", 0)) > 0 and int(s.teams[team].get("steals", 0)) > 0 and not bool(c.token) \
		and int(c.cost) >= int(cfg.steal_min_cost) and board(team).size() < int(cfg.board_max)


## 敵チームに聞く。聞くものが無ければ false（保留は開かない）。when＝罠の条件（"" なら罠は聞かない）。
func _ask(k: String, team: int, ctx: Dictionary, when: String, steal: bool) -> bool:
	var asks := {}
	if steal:
		for i in [team * 2, team * 2 + 1]:
			asks[i] = [{"what": "steal"}]
	if when != "" and s.has("traps"):
		for tr in s.traps[team]:
			if String(Cards.get_card(String(tr.cid)).get("when", "")) == when:
				var seat := int(tr.seat)
				if not asks.has(seat):
					asks[seat] = []
				asks[seat].append({"what": "trap", "n": int(tr.n)})
	if asks.is_empty():
		return false
	var said := {}
	var seats: Array = asks.keys()
	seats.sort()
	for i in seats:
		said[i] = false
	ctx["k"] = k
	s["pend"] = {"k": k, "team": team, "asks": asks, "said": said, "ctx": ctx}
	var e := {"t": "ask", "k": k, "team": team, "seats": seats}
	if ctx.has("cid"):
		e["cid"] = String(ctx.cid) if not bool(ctx.get("down", false)) else "_down"
	if k == "attack" or k == "summoned":
		e["uid"] = int(ctx.uid)
	_ev(e)
	return true


## 割りこみを使う。what＝"steal"｜"trap"、n＝罠の通し番号、target＝罠が選ぶ対象。
func react(seat: int, what: String, n: int = 0, target: int = 0) -> bool:
	var ok := false
	for o in asks_for(seat):
		if String(o.what) == what and (what != "trap" or int(o.n) == n):
			ok = true
	if not ok:
		return false
	if what == "trap" and not trap_targets(seat, n).has(target):
		return false
	var p: Dictionary = s.pend
	var ctx: Dictionary = p.ctx
	s.erase("pend")
	if what == "steal":
		_steal(seat, ctx)
		_ev({"t": "resume"})
		_reap()
		_check_over()
		return true
	var cancel := _spring(seat, n, target, ctx)
	_ev({"t": "resume"})
	_continue(ctx, cancel)
	return true


## 見送る。聞かれた席が全員見送ったら、元の行動の続きを解決する。
func pass_react(seat: int) -> bool:
	if not s.has("pend") or bool(s.pend.said.get(seat, true)):
		return false
	var p: Dictionary = s.pend
	p.said[seat] = true
	_ev({"t": "pass", "seat": seat})
	for i in p.said:
		if not bool(p.said[i]):
			return true
	s.erase("pend")
	_ev({"t": "resume"})
	_continue(p.ctx, false)
	return true


## 保留のあとの続き。元の行動が成り立たなければ、そこで終わり。
func _continue(ctx: Dictionary, cancel: bool) -> void:
	match String(ctx.k):
		"play":
			_play_rest(int(ctx.seat), String(ctx.cid), int(ctx.target), ctx.act, false, cancel, ctx.get("play_fx", {}))
		"attack":
			var u := find_unit(int(ctx.uid))
			var t := int(ctx.target)
			if cancel or u.is_empty() or int(u.hp) <= 0 or (t > 0 and (find_unit(t).is_empty() or int(find_unit(t).hp) <= 0)):
				_reap()
				_check_over()
			else:
				_attack_rest(int(ctx.seat), int(ctx.uid), t)
		_:
			_reap()
			_check_over()


## 横取り：その駒は奪ったチームの場に出る（出たとき・条件つきの効果は起きない）。出した側は払ったマナが内訳どおり戻る。
func _steal(seat: int, ctx: Dictionary) -> void:
	var team := team_of(seat)
	var from := int(ctx.seat)
	var tm: Dictionary = s.teams[team]
	tm.steals = int(tm.steals) - 1
	no_enter = true
	var uid := _summon(seat, String(ctx.cid))
	no_enter = false
	_ev({"t": "steal", "seat": seat, "uid": uid, "cid": String(ctx.cid), "left": int(tm.steals), "from": from})
	var paid: Dictionary = ctx.paid
	var st: Dictionary = s.seats[from]
	if int(paid.gift) > 0:
		st["gift"] = int(st.get("gift", 0)) + int(paid.gift)
	if int(paid.own) > 0:
		st["pmana"] = int(st.get("pmana", 0)) + int(paid.own)
	s.teams[team_of(from)].mana = int(s.teams[team_of(from)].mana) + int(paid.team)
	_ev({"t": "refund", "team": team_of(from), "seat": from, "n": int(paid.gift) + int(paid.own) + int(paid.team),
		"mana": int(s.teams[team_of(from)].mana)})


## 罠が表になって効果が起きる。["cancel"] があれば true（元の行動は起きない）。
func _spring(seat: int, n: int, target: int, ctx: Dictionary) -> bool:
	var tr := _find_trap(seat, n)
	s.traps[team_of(seat)].erase(tr)
	_ev({"t": "trap", "seat": seat, "cid": String(tr.cid), "n": n})
	_ctx_unit = int(ctx.get("uid", 0))
	_cancel = false
	_run(Cards.get_card(String(tr.cid)).get("trap", []), seat, 0, target)
	_ctx_unit = 0
	var cancel := _cancel
	_cancel = false
	if not Ext._sprung.is_empty():
		Ext.sprung(self, seat, String(tr.cid))
	return cancel


func _set_trap(seat: int, cid: String) -> void:
	if not s.has("traps"):
		s["traps"] = [[], []]
	s["trap_n"] = int(s.get("trap_n", 0)) + 1
	s.traps[team_of(seat)].append({"n": int(s.trap_n), "seat": seat, "cid": cid})
	_ev({"t": "trap_set", "seat": seat, "n": int(s.trap_n)})


## 伏せた駒を表にする（自分の手番に、もとのコストを払う）。元の数字とキーワードになり、受けたダメージと強化は残る。
## 「出たとき」は起きず、札の fx.flip（表になったとき）が起きる。
func can_flip(seat: int, uid: int) -> bool:
	if bool(s.over) or s.has("pend") or team_of(seat) != int(s.turn_team):
		return false
	var u := find_unit(uid)
	if u.is_empty() or not can_control(seat, u) or unit_team(uid) != team_of(seat) or not (u.flags as Dictionary).has("real"):
		return false
	return int(Cards.get_card(String(u.flags.real)).cost) <= mana_for(seat)


func flip(seat: int, uid: int) -> bool:
	if not can_flip(seat, uid):
		return false
	var u := find_unit(uid)
	var cid := String(u.flags.real)
	var c: Dictionary = Cards.get_card(cid)
	var paid := _pay(seat, int(c.cost))
	var d: Dictionary = Cards.DOWN
	var datk := int(u.atk) - int(d.atk)
	var dmax := int(u.max_hp) - int(d.hp)
	var hurt := int(u.max_hp) - int(u.hp)
	u.cid = cid
	u.flags.erase("real")
	u.atk = maxi(0, int(c.atk) + datk)
	u.max_hp = int(c.hp) + dmax
	u.hp = int(u.max_hp) - hurt
	for k in c.kw:
		if not (u.kw as Array).has(k):
			u.kw.append(k)
	no_enter = true
	Ext.summoned(self, u, c)
	no_enter = false
	_ev({"t": "flip", "seat": seat, "uid": uid, "cid": cid, "atk": int(u.atk), "hp": int(u.hp), "paid": paid,
		"mana": int(s.teams[team_of(seat)].mana)})
	_run(c.get("flip", []), seat, uid, 0)
	_reap()
	_check_over()
	return true


## 駒にダメージ。src＝与えた駒（効果なら {}）。kill＝倒す（不屈などの「倒れるのを防ぐ」は効く）。
func _hit_unit(u: Dictionary, n: int, src: Dictionary = {}, kill: bool = false) -> void:
	if u.is_empty():
		return
	if not Ext._damage.is_empty():
		n = Ext.damage(self, src, u, n)
	if n <= 0:
		return
	u.hp = int(u.hp) - n
	if kill:
		u.hp = mini(int(u.hp), 0)
	if not Ext._died.is_empty():
		u["last_hit"] = int(src.get("uid", 0))     # died の killer に渡す
	Ext.damaged(self, src, u, n)
	if int(u.hp) <= 0 and Ext.lethal(self, u):
		_ev({"t": "dmg", "uid": int(u.uid), "n": n, "hp": int(u.hp), "tough": true})
		return
	_ev({"t": "dmg", "uid": int(u.uid), "n": n, "hp": int(u.hp)})


func _hit_king(team: int, n: int, why: String, src: Dictionary = {}) -> void:
	if n > 0 and not Ext._face_damage.is_empty():
		n = Ext.face_damage(self, src, team, n)
	if n <= 0:
		return
	s.teams[team].life = int(s.teams[team].life) - n
	_ev({"t": "face", "team": team, "n": n, "life": int(s.teams[team].life), "why": why})
	if not Ext._face_damaged.is_empty():
		Ext.face_damaged(self, src, team, n)


## 倒れた駒を片づけて「倒れたとき」を行う。順は uid の小さい順（＝出た順）。
## オンラインでは席の並びが画面ごとに違うので、チームの番号の順で回すと、倒れたときに出る駒の uid が画面ごとにずれる。
func _reap() -> void:
	while true:
		for m in Ext._h.settle_entries:
			m.settle_entries(self)
		var dead: Array = []
		for t in 2:
			for u in s.teams[t].board:
				if int(u.hp) <= 0:
					dead.append(u)
		if dead.is_empty():
			return
		dead.sort_custom(func(a, b): return int(a.uid) < int(b.uid))
		for u in dead:
			var t2 := team_of(int(u.owner))
			s.teams[t2].board.erase(u)
			_ev({"t": "die", "uid": int(u.uid), "team": t2})
			if cfg.has("charm"):
				Charm.fell(self, int(u.owner))
		tmp["reap"] = dead      # いま一緒に倒れた駒（相打ちの「倒すたび」が読む）
		for u in dead:
			if (u.flags as Dictionary).has("real"):
				_ev({"t": "reveal", "uid": int(u.uid), "cid": String(u.flags.real), "seat": int(u.owner)})   # 裏のまま倒れた
				continue      # 裏の駒は能力なし（倒れたときも起きない）
			if not Ext._died.is_empty():
				Ext.died(self, u, int(u.get("last_hit", 0)))
			var c: Dictionary = Cards.get_card(String(u.cid))
			if not (c.die as Array).is_empty():
				_ev({"t": "trigger", "cid": String(u.cid), "seat": int(u.owner)})
				var was := _dead
				_dead = u
				_run(c.die, int(u.owner), 0, 0)
				_dead = was
			for m in Ext._h.unit_left:
				m.unit_left(self, u)


## 駒を持ち主の手札に戻す（倒れたときは起きない）。トークンは消える。手札がいっぱいなら札は流れる。
func _bounce(uid: int) -> void:
	var t := unit_team(uid)
	if t < 0:
		return
	var u := find_unit(uid)
	s.teams[t].board.erase(u)
	var owner := int(u.owner)
	var cid := String((u.flags as Dictionary).get("real", u.cid))     # 伏せた駒は表の札が戻る
	var hand: Array = s.seats[owner].hand
	var back: bool = not bool(Cards.get_card(cid).token) and hand.size() < int(cfg.hand_max)
	if back:
		hand.append(cid)
	_ev({"t": "bounce", "uid": uid, "team": t, "seat": owner, "cid": cid, "back": back})
	for m in Ext._h.unit_left:
		m.unit_left(self, u)


## 投了の申し出（on）・取り消し／断り（off）。変わったら true。試合が終わっていれば何もしない。
func concede(seat: int, on: bool) -> bool:
	if bool(s.over) or seat < 0 or seat > 3:
		return false
	var st: Dictionary = s.seats[seat]
	var mt: Dictionary = s.seats[mate_of(seat)]
	if on:
		if bool(st.get("concede", false)) or bool(st.get("concede_cd", false)):
			return false      # 相方に断られた人は、次の味方の手番が始まるまで申し出られない（連打の嫌がらせを止める）
		st["concede"] = true
		_ev({"t": "concede", "seat": seat, "on": true})
		if bool(mt.get("concede", false)):
			var team := team_of(seat)
			s.over = true
			s.winner = 1 - team
			s.why = "concede"
			_ev({"t": "over", "winner": int(s.winner), "why": "concede"})
		return true
	# 切る：自分の申し出なら取り消し、相方の申し出なら断る
	var who := seat if bool(st.get("concede", false)) else (mate_of(seat) if bool(mt.get("concede", false)) else -1)
	if who < 0:
		return false
	s.seats[who].erase("concede")
	if who != seat:
		s.seats[who]["concede_cd"] = true
	_ev({"t": "concede", "seat": who, "on": false, "by": seat})
	return true


## その席が、断られたばかりで投了を申し出られないか（次の味方の手番まで）。
func concede_wait(seat: int) -> bool:
	return bool(s.seats[seat].get("concede_cd", false))


## その席が投了を申し出ているか。
func conceding(seat: int) -> bool:
	return bool(s.seats[seat].get("concede", false))


func _check_over() -> void:
	if bool(s.over):
		return
	if not Ext._king_down.is_empty():
		var both_down := int(s.teams[0].life) <= 0 and int(s.teams[1].life) <= 0
		var start := team_of(int(_perm[0])) if both_down and Cards.flag("blood_rules") else 0
		for i in 2:
			var t := i ^ start
			if int(s.teams[t].life) <= 0:
				Ext.king_down(self, t)      # 「つぎに倒れるとき立ち上がる」など
	var d0: bool = int(s.teams[0].life) <= 0
	var d1: bool = int(s.teams[1].life) <= 0
	if d0 or d1:
		s.over = true
		s.winner = -1 if (d0 and d1) else (1 if d0 else 0)
		_ev({"t": "over", "winner": int(s.winner)})


## 効果を順に行う。seat＝出した人、self_uid＝その駒（呪文・死亡は 0）、picked＝選んだ対象。
func _run(ops: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary = {}) -> void:
	var team := team_of(seat)
	for op in ops:
		var who := String(op[1]) if op.size() > 1 else ""
		match String(op[0]):
			"dmg":
				var more: int = Charm.burn(self, seat) if cfg.has("charm") else 0      # 火攻め：敵が受けるぶんだけ増える
				for t in _targets(who, seat, self_uid, picked):
					if int(t) < 0:
						_hit_king(-1 - int(t), int(op[2]) + (more if -1 - int(t) != team else 0), "effect")
					else:
						var hu := find_unit(int(t))
						_hit_unit(hu, int(op[2]) + (more if more > 0 and int(hu.get("owner", seat)) >> 1 != team else 0))
			"heal":
				var tm: Dictionary = s.teams[team]
				var before := int(tm.life)
				tm.life = mini(int(cfg.life), before + int(op[2]))
				if int(tm.life) != before:
					_ev({"t": "heal", "team": team, "n": int(tm.life) - before, "life": int(tm.life)})
			"buff":
				for t in _targets(who, seat, self_uid, picked):
					var u := find_unit(int(t))
					if u.is_empty():
						continue
					var was := int(u.atk)
					u.atk = maxi(0, was + int(op[2]))      # 攻撃力は0まで
					u.hp = int(u.hp) + int(op[3])
					u.max_hp = int(u.max_hp) + int(op[3])
					_ev({"t": "buff", "uid": int(u.uid), "atk": int(u.atk), "hp": int(u.hp), "da": int(u.atk) - was, "dh": int(op[3])})
			"kw":
				for t in _targets(who, seat, self_uid, picked):
					var u2 := find_unit(int(t))
					if u2.is_empty():
						continue
					var k := String(op[2])
					# もう持っていれば、拡張が「掛け直した」と言ったときだけ（不屈は使ったあとでも掛け直せる）
					if (u2.kw as Array).has(k):
						if not Ext.gain(self, u2, k):
							continue
					else:
						u2.kw.append(k)
						Ext.gain(self, u2, k)
					_ev({"t": "kw", "uid": int(u2.uid), "kw": k})
			"ready":
				for t in _targets(who, seat, self_uid, picked):
					var u3 := find_unit(int(t))
					if u3.is_empty() or bool(u3.flags.get("stone", false)):
						continue
					# 出たばかり（眠っている駒も）なら動けるようにする。もう動ける駒は、攻撃できる回数が1回増える
					if bool(u3.sick):
						u3.sick = false
						u3.erase("nap")
					else:
						u3.extra = int(u3.extra) + 1
					_ev({"t": "ready", "uid": int(u3.uid)})
			"draw":
				var seats: Array = [seat] if who == "me" else ([mate_of(seat)] if who == "mate" else [seat, mate_of(seat)])
				for st in seats:
					for _k in int(op[2]):
						_draw(int(st), false)
			"summon":
				# 場は board_max 体まで。空きのぶんまで出て、出なかった数を知らせる
				var miss := 0
				for _k in int(op[2]):
					if _summon(seat, String(op[1])) == 0:
						miss += 1
				if miss > 0:
					_ev({"t": "fizzle", "why": "full", "n": miss, "seat": seat, "team": team})
			"destroy":
				# 倒す（不屈なら体力1で残る）
				for t in _targets(who, seat, self_uid, picked):
					var u4 := find_unit(int(t))
					if not u4.is_empty():
						_hit_unit(u4, maxi(1, int(u4.hp)), {}, true)
			"sethp":
				for t in _targets(who, seat, self_uid, picked):
					var u5 := find_unit(int(t))
					if not u5.is_empty() and int(u5.hp) > int(op[2]):
						var lost := int(u5.hp) - int(op[2])
						u5.hp = int(op[2])
						_ev({"t": "dmg", "uid": int(u5.uid), "n": lost, "hp": int(u5.hp)})
			"copy":
				# 自分が、対象と同じ攻撃力・体力になる（箔のぶんは上に乗る）
				var me := find_unit(self_uid)
				for t in _targets(who, seat, self_uid, picked):
					var src := find_unit(int(t))
					if me.is_empty() or src.is_empty():
						continue
					var p := Cards.plus_of(String(me.cid))
					var da := int(src.atk) + p - int(me.atk)
					var dh := int(src.hp) + p - int(me.hp)
					me.atk = int(me.atk) + da
					me.hp = int(me.hp) + dh
					me.max_hp = int(me.hp)
					_ev({"t": "buff", "uid": int(me.uid), "atk": int(me.atk), "hp": int(me.hp), "da": da, "dh": dh})
			"bounce":
				for t in _targets(who, seat, self_uid, picked):
					_bounce(int(t))
			"mana":
				var tm2: Dictionary = s.teams[team]
				tm2.mana = int(tm2.mana) + int(op[2])
				_ev({"t": "mana", "team": team, "n": int(op[2]), "mana": int(tm2.mana)})
			"sleep":
				for t in _targets(who, seat, self_uid, picked):
					var u6 := find_unit(int(t))
					if not u6.is_empty():
						u6.sleep = 1
						u6.sick = true
						_ev({"t": "sleep", "uid": int(u6.uid)})
			"gift":
				# 贈りマナ：["gift", "mate"|"me", n]。その手番だけ・その席だけが使える
				var to := mate_of(seat) if who == "mate" else seat
				s.seats[to]["gift"] = int(s.seats[to].get("gift", 0)) + int(op[2])
				_ev({"t": "kwfx", "seat": to, "kw": "gift", "text": "差し入れ +%d" % int(op[2])})
			"debt":
				# 前借り：次の味方の手番、マナが n 少ない
				s.teams[team]["debt"] = int(s.teams[team].get("debt", 0)) + int(op[2])
				_ev({"t": "kwfx", "seat": seat, "kw": "debt", "text": "前借り %d" % int(op[2])})
			"save":
				# 持ち越し：この手番に余ったマナを n まで、次の味方の手番に足す
				s.teams[team]["save"] = int(s.teams[team].get("save", 0)) + int(op[2])
				_ev({"t": "kwfx", "seat": seat, "kw": "save", "text": "持ち越し %d" % int(op[2])})
			"cancel":
				# 罠の効果：その呪文は何も起こさない／その攻撃は起きない
				_cancel = true
				_ev({"t": "kwfx", "seat": seat, "kw": "cancel", "text": "打ち消し"})
			_:
				Ext.op(self, op, seat, self_uid, picked, play_fx)
		for m in Ext._h.settle_entries:
			m.settle_entries(self)


func _targets(who: String, seat: int, self_uid: int, picked: int) -> Array:
	var team := team_of(seat)
	var out: Array = []
	match who:
		"pick_enemy_unit", "pick_enemy", "pick_ally", "pick_mate", "pick_enemy_big", "pick_enemy_hurt", "picked":
			if picked != 0 and (picked < 0 or not find_unit(picked).is_empty()):
				out.append(picked)
		"enemy_units":
			for u in board(1 - team):
				out.append(int(u.uid))
		"ally_units":
			for u in board(team):
				if int(u.uid) != self_uid:
					out.append(int(u.uid))
		"other_units":
			for t in 2:
				for u in board(t):
					if int(u.uid) != self_uid:
						out.append(int(u.uid))
			out.sort()      # どの画面でも同じ順（出た順）
		"enemy_king":
			out.append(king_of(1 - team))
		"my_king":
			out.append(king_of(team))
		"self":
			if self_uid > 0:
				out.append(self_uid)
		"ctx_unit":
			if _ctx_unit > 0 and not find_unit(_ctx_unit).is_empty():
				out.append(_ctx_unit)
		_:
			out = Ext.targets(self, who, seat, self_uid, picked)
	# 「ほかの味方」を選ぶ札で自分自身は選べない（play_targets は出す前なので自分はまだいない）
	return out
