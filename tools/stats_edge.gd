extends SceneTree
## 崖っぷちの箱（edge）専用：言葉ごとの働いた数を数える（design/pools/edge.md §7・§8 の数え方）。
## nice -n 10 godot --headless --path . --script res://tools/stats_edge.gd -- --n=300 --seed=1 [--out=qa/sim/edge_stats.txt]
## 試合は sim.gd の --pattern=edge --build=preset と同じ（山 [a,b,a,b]・対戦の種＝seed+i+7919・Bot.run_turn と同じ best→apply→settle）。
## 数えるのは実際に採用した手だけ（ボットの試し手は数えない）。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const BATTLE_SEED_OFFSET := 7919
const WORDS := ["pact", "underdog", "aid"]
const WORD_NAME := {"pact": "契約", "underdog": "逆境", "aid": "救護（1以上戻した印）"}
const EXPECT := {"pact": "4〜5回 ／ 90〜98%", "underdog": "4〜6回 ／ 90〜98%", "aid": "2〜4回 ／ 75〜90%"}

var total := {}
var games_with := {}
var use := {}            # 札 → 使用数
var hit := {}            # 札 → {条件: 成立した使用数}
var ud_whiff := 0        # 逆境が成立したが追加効果が空振り（対象なし・敵の駒なし・体力がすでに1）
var ud_whiff_by := {}
var pact_fizzle := 0     # 契約で出すはずの駒が場の満員で出なかった数
var aid_new := 0         # 新たについた印（印刷の駒が出た・効果で得た）
var aid_heal := 0        # 1以上戻した印
var aid_full := 0        # 満タンで消費した印
var aid_dead := 0        # 使う前に倒された印
var aid_bounced := 0     # 使う前に手札へ戻された印
var aid_left := 0        # 決着時に残っていた印
var lost_why := {"can": 0, "done": 0, "other": 0}   # 未使用で消えた印（倒れた・戻った）を、付いた直後の相方の様子で分ける
var e38_king := 0        # e38 を王に撃った回数
var e38_king_win := 0    # そのうち、その解決の直後に勝った回数
var paid_side_sum := 0   # 契約に払ったライフ（チームごと・全試合の合計）
var paid_side_max := 0
var ud_gap_sum := 0      # 逆境が起きたときの「敵のライフ − 味方のライフ」の合計
var ud_gap_n := 0
var cross_turns := 0     # 同じ手番に、契約と逆境が別の席から出た手番の数
var both_turns := 0      # 同じ手番に契約と逆境の両方が出た手番の数（席を問わず）
var skip_king := 0       # 手番の終わりに、王を攻撃できる駒が残っていた手番
var team_turns := 0
var games := 0
var stuck := 0
var first_win := 0
var turns_sum := 0
var fatigue := 0


func _init() -> void:
	var n := 300
	var seed0 := 1
	var out_path := ""
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"n": n = int(kv[1])
			"seed": seed0 = int(kv[1])
			"out": out_path = kv[1]
	var over := Patterns.apply("edge")
	for w in WORDS:
		total[w] = 0
		games_with[w] = 0
	var a := Cards.deck("a")
	var b := Cards.deck("b")
	for i in n:
		_battle(seed0 + i + BATTLE_SEED_OFFSET, [a, b, a, b], over)
	var g1 := maxi(1, games)
	var lines := PackedStringArray()
	lines.append("STATS edge n=%d seed=%d 決着 %d 止まった %d ／ 先攻の勝ち %.1f%% ／ 1チームあたり %.2f 手番 ／ 山切れ %.1f%%"
		% [n, seed0, games, stuck, 100.0 * first_win / g1, float(turns_sum) / (2.0 * g1), 100.0 * fatigue / g1])
	lines.append("  言葉：1試合あたりの回数（両チーム計）／1回以上起きた試合 ／ 設計の見込み")
	for w in WORDS:
		lines.append("    %s %.2f回 ／ %.1f%% ／ 見込み %s" % [WORD_NAME[w], float(total[w]) / g1, 100.0 * games_with[w] / g1, EXPECT[w]])
	lines.append("  契約：払ったライフ（片側・1試合）平均 %.2f 最大 %d ／ 場が満員で出なかった駒 %d体" % [float(paid_side_sum) / (2.0 * g1), paid_side_max, pact_fizzle])
	lines.append("  逆境：起きたときのライフ差（敵−味方）平均 %.2f ／ 追加効果の空振り %d回 %s" % [float(ud_gap_sum) / maxi(1, ud_gap_n), ud_whiff, str(ud_whiff_by)])
	lines.append("  救護：1以上戻した印 ÷ 新たについた印 = %d/%d = %.1f%%（見込み 40〜70%%）" % [aid_heal, aid_new, 100.0 * aid_heal / maxi(1, aid_new)])
	lines.append("        満タンで消費 %d ／ 使う前に倒された %d ／ 使う前に手札へ戻った %d ／ 決着時の残り %d" % [aid_full, aid_dead, aid_bounced, aid_left])
	lines.append("        5区分の合計 %d（新たについた印 %d と%s）" % [aid_heal + aid_full + aid_dead + aid_bounced + aid_left, aid_new,
		"一致" if aid_heal + aid_full + aid_dead + aid_bounced + aid_left == aid_new else "不一致"])
	lines.append("        未使用で消えた印 %d の内訳（付いた直後の相方）：敵の駒を攻撃できた %d ／ 先に攻撃済み %d ／ ほかの理由で攻撃できなかった %d"
		% [aid_dead + aid_bounced, lost_why.can, lost_why.done, lost_why.other])
	lines.append("  e38 呪術師の火：王に撃った %d回 ／ その解決の直後に勝った %d回" % [e38_king, e38_king_win])
	lines.append("  同じ手番に契約と逆境が別の席から出た手番 %d（両方が出た手番 %d）／ チームの手番 %d" % [cross_turns, both_turns, team_turns])
	lines.append("  王を攻撃できる駒を残して終えた手番 %d/%d = %.1f%%" % [skip_king, team_turns, 100.0 * skip_king / maxi(1, team_turns)])
	lines.append("  札ごとの条件の成立率（成立した使用数÷使用数。見込み 40〜70%%）")
	var ids: Array = use.keys()
	ids.sort()
	for id in ids:
		var c := Cards.get_card(id)
		var parts: Array = []
		for t in Cards.trigs_of(c):
			var k := int((hit.get(id, {}) as Dictionary).get(t, 0))
			parts.append("%s %d/%d=%.0f%%" % [Cards.trig_name(t), k, use[id], 100.0 * k / maxi(1, use[id])])
		if parts.is_empty():
			continue
		lines.append("    %s %s ／ %s" % [id, c.name, " ・ ".join(parts)])
	var report := "\n".join(lines)
	print(report)
	if out_path != "":
		var dest := out_path if out_path.is_absolute_path() else "res://" + out_path
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dest.get_base_dir()))
		var f := FileAccess.open(dest, FileAccess.WRITE)
		if f != null:
			f.store_line(report)
			f.close()
	quit()


func _battle(seed_v: int, decks: Array, over: Dictionary) -> void:
	var g := Game.new()
	g.setup(seed_v, decks, over)
	var count := {}
	for w in WORDS:
		count[w] = 0
	var paid := [0, 0]
	var marks := {}       # 印が残っている uid → 付いた直後の相方の様子（"can"・"done"・"other"）
	var guard_turns := 0
	while not bool(g.s.over) and guard_turns < 200:
		guard_turns += 1
		var team := int(g.s.turn_team)
		var seats := [team * 2, team * 2 + 1]
		var pact_seats := {}
		var ud_seats := {}
		var steps := 0
		team_turns += 1
		while steps < 60:
			var a := Bot.best(g, seats)
			if a.is_empty():
				break
			var pre := {}
			if String(a.k) == "play":
				pre = _before_play(g, a)
			var ev0 := g.events.size()
			Bot.apply(g, a)
			Bot.settle(g)
			steps += 1
			var last_pact := false
			for e in g.events.slice(ev0):
				match String(e.t):
					"play":
						var cid := Cards.base_of(String(e.cid))
						var act: Array = e.get("conds", [])
						use[cid] = int(use.get(cid, 0)) + 1
						var h: Dictionary = hit.get_or_add(cid, {})
						for t in act:
							h[t] = int(h.get(t, 0)) + 1
						last_pact = act.has("pact")
						if cid == "e38" and int(e.target) < 0:
							e38_king += 1
							if bool(g.s.over) and int(g.s.winner) == Game.team_of(int(e.seat)):
								e38_king_win += 1
						if act.has("pact"):
							count.pact += 1
							paid[Game.team_of(int(e.seat))] += 2
							pact_seats[int(e.seat)] = true
						if act.has("underdog"):
							count.underdog += 1
							ud_seats[int(e.seat)] = true
							if not pre.is_empty():
								ud_gap_sum += int(pre.gap)
								ud_gap_n += 1
								if bool(pre.whiff):
									ud_whiff += 1
									ud_whiff_by[cid] = int(ud_whiff_by.get(cid, 0)) + 1
					"summon":
						if (Cards.get_card(String(e.cid)).kw as Array).has("aid"):
							marks[int(e.uid)] = _mate_state(g, int(e.uid))
							aid_new += 1
					"kw":
						if String(e.kw) == "aid" and not marks.has(int(e.uid)):
							marks[int(e.uid)] = _mate_state(g, int(e.uid))
							aid_new += 1
					"kwfx":
						if String(e.get("kw", "")) == "aid":
							marks.erase(int(e.uid))
							if int(e.get("n", 0)) > 0:
								aid_heal += 1
								count.aid += 1
							else:
								aid_full += 1
					"die":
						if marks.has(int(e.uid)):
							lost_why[marks[int(e.uid)]] += 1
							marks.erase(int(e.uid))
							aid_dead += 1
					"bounce":
						if marks.has(int(e.uid)):
							lost_why[marks[int(e.uid)]] += 1
							marks.erase(int(e.uid))
							aid_bounced += 1
					"fizzle":
						if last_pact:
							pact_fizzle += int(e.n)
			if bool(g.s.over):
				break
		if not pact_seats.is_empty() and not ud_seats.is_empty():
			both_turns += 1
			var cross := false
			for p in pact_seats:
				for q in ud_seats:
					if p != q:
						cross = true
			cross_turns += int(cross)
		if bool(g.s.over):
			break
		for u in g.board(team):
			if g.attack_targets(int(u.owner), int(u.uid)).has(Game.king_of(1 - team)):
				skip_king += 1
				break
		g.end_turn()
	if not bool(g.s.over):
		stuck += 1
		return
	games += 1
	first_win += int(int(g.s.winner) == int(g.s.first))
	turns_sum += int(g.s.turn_no)
	fatigue += int(g.s.seats.any(func(st): return int(st.fatigue) > 0))
	aid_left += marks.size()
	paid_side_sum += paid[0] + paid[1]
	paid_side_max = maxi(paid_side_max, maxi(paid[0], paid[1]))
	for w in WORDS:
		total[w] += count[w]
		games_with[w] += int(count[w] > 0)


## 出す前の数字：ライフ差と、逆境が成立するなら追加効果が空振りするか。
func _before_play(g, a: Dictionary) -> Dictionary:
	var seat := int(a.seat)
	var team := Game.team_of(seat)
	var c := Cards.get_card(String(a.cid))
	if not (c.trigs as Array).has("underdog"):
		return {}
	var foe_board: Array = g.board(1 - team)
	var whiff := false
	for op in c.underdog:
		var who := String(op[1])
		if (who.begins_with("pick_") or who == "picked") and int(a.target) == 0:
			whiff = true
		elif who == "enemy_units" and foe_board.is_empty():
			whiff = true
		elif String(op[0]) == "sethp" and int(a.target) > 0 and int(g.find_unit(int(a.target)).get("hp", 0)) <= int(op[2]):
			whiff = true
		elif String(op[0]) == "heal" and int(g.s.teams[team].life) >= int(g.cfg.life):
			whiff = true
	return {"gap": int(g.s.teams[1 - team].life) - int(g.s.teams[team].life), "whiff": whiff}


## 印が付いた直後の相方：敵の駒を攻撃できる駒がいる＝"can"／いないが、この手番にもう攻撃した駒がいる＝"done"／ほか＝"other"。
func _mate_state(g, uid: int) -> String:
	var u: Dictionary = g.find_unit(uid)
	if u.is_empty():
		return "other"
	var mate := int(u.owner) ^ 1
	var team := Game.team_of(mate)
	if int(g.s.turn_team) != team:
		return "other"
	var done := false
	for v in g.board(team):
		if int(v.owner) != mate:
			continue
		for t in g.attack_targets(mate, int(v.uid)):
			if int(t) > 0:
				return "can"
		if int(v.attacks) > 0:
			done = true
	return "done" if done else "other"
