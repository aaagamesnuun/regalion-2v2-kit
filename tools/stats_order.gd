extends SceneTree
## 順番の箱（order）専用：言葉ごとの働いた数を数える（design/pools/order.md §7 の数え方）。
## nice -n 10 godot --headless --path . --script res://tools/stats_order.gd -- --n=300 --seed=1 [--out=qa/sim/order_stats.txt]
## 試合は sim.gd の --pattern=order --build=preset と同じ（山 [a,b,a,b]・対戦の種＝seed+7919・Bot.run_turn と同じ進め方（apply → settle））。
## 数えるのは実際に採用した手だけ（ボットの試し手は数えない）。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const BATTLE_SEED_OFFSET := 7919
const WORDS := ["opener", "closer", "link", "pincer", "charge", "guard"]
const WORD_NAME := {"opener": "先陣", "closer": "締め", "link": "連携", "pincer": "挟撃", "charge": "突撃", "guard": "守護"}
const EXPECT := {"opener": "6〜8", "closer": "4〜6", "link": "4〜6", "pincer": "2〜4", "charge": "3〜5", "guard": "4〜7"}

var total := {}         # 言葉 → 全試合の回数
var games_with := {}    # 言葉 → 1回以上働いた試合の数
var seat_side := {}     # 言葉 → [口火の席(0・2)の回数, 後詰めの席(1・3)の回数]
var use := {}           # 札 → 使用数
var hit := {}           # 札 → {条件: 成立した使用数}
var miss_target := {}   # 札 → 対象がいなくて選ぶ効果が出なかった回数
var full_fizzle := 0    # 場が満員で出なかった駒の数（召集）
var pin_try := 0        # 挟撃持ちが攻撃力1以上の敵の駒を攻撃した回数
var pin_ok := 0         # そのうち反撃を防いだ回数
var horn_empty := 0     # 角笛（o07）を、条件が1つも合わずに出した回数
var o17 := {"both": 0, "opener": 0, "closer": 0, "none": 0}
var tengu_games := 0    # 追い風（o23）を使った手番に勝負が決まった試合
var games := 0
var stuck := 0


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
	var over := Patterns.apply("order")
	for w in WORDS:
		total[w] = 0
		games_with[w] = 0
		seat_side[w] = [0, 0]
	var a := Cards.deck("a")
	var b := Cards.deck("b")
	for i in n:
		_battle(seed0 + i + BATTLE_SEED_OFFSET, [a, b, a, b], over)
	var lines := PackedStringArray()
	lines.append("STATS order n=%d seed=%d 決着 %d 止まった %d" % [n, seed0, games, stuck])
	lines.append("  言葉：1試合あたりの回数（両チーム計）／1回以上働いた試合／口火の席:後詰めの席 ／ 設計の見込み")
	for w in WORDS:
		lines.append("    %s %.2f回 ／ %.1f%% ／ %d:%d ／ 見込み %s回" % [WORD_NAME[w], float(total[w]) / maxi(1, games),
			100.0 * games_with[w] / maxi(1, games), seat_side[w][0], seat_side[w][1], EXPECT[w]])
	lines.append("  挟撃：反撃を防いだ ÷ 挟撃持ちが攻撃力1以上の敵の駒を攻撃 = %d/%d = %.1f%%" % [pin_ok, pin_try, 100.0 * pin_ok / maxi(1, pin_try)])
	lines.append("  角笛（o07）の空打ち（条件が1つも合わずに出した） %d回" % horn_empty)
	lines.append("  九尾の狐火（o17）：両方 %d・先陣だけ %d・締めだけ %d・どちらも無し %d" % [o17.both, o17.opener, o17.closer, o17.none])
	lines.append("  追い風（o23）を使った手番に勝負が決まった試合 %d/%d = %.1f%%（15%% を超えたら締めの +2 を +1 に）" % [tengu_games, games, 100.0 * tengu_games / maxi(1, games)])
	lines.append("  場が満員で出なかった召集の駒 %d体" % full_fizzle)
	lines.append("  札ごとの条件の成立率（成立した使用数÷全使用数）／対象なしで選ぶ効果が出なかった回数")
	var ids: Array = use.keys()
	ids.sort()
	for id in ids:
		var c := Cards.get_card(id)
		var parts: Array = []
		for t in Cards.trigs_of(c):
			var k := int((hit.get(id, {}) as Dictionary).get(t, 0))
			parts.append("%s %d/%d=%.0f%%" % [Cards.trig_name(t), k, use[id], 100.0 * k / maxi(1, use[id])])
		if parts.is_empty() and not miss_target.has(id):
			continue
		lines.append("    %s %s 使用%d ／ %s%s" % [id, c.name, use[id], " ・ ".join(parts),
			(" ／ 対象なし %d" % miss_target[id]) if miss_target.has(id) else ""])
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
	var born := {}        # uid → 出た手番（最初から突撃を持つ駒だけ）
	var charged := {}     # 突撃を数えた uid
	var guarded := {}     # 攻撃先になったのを数えた守護の uid
	var tengu_turn := -1
	var guard_turns := 0
	while not bool(g.s.over) and guard_turns < 200:
		guard_turns += 1
		var team := int(g.s.turn_team)
		var seats := [team * 2, team * 2 + 1]
		var steps := 0
		while steps < 60:
			var a := Bot.best(g, seats)
			if a.is_empty():
				break
			if String(a.k) == "atk":
				_before_attack(g, a, count, born, charged, guarded)
			var ev0 := g.events.size()
			Bot.apply(g, a)
			Bot.settle(g)
			steps += 1
			for e in g.events.slice(ev0):
				match String(e.t):
					"play":
						_on_play(g, e, count)
						if String(e.cid) == "o23":
							tengu_turn = int(g.s.turn_no)
					"summon":
						if (Cards.get_card(String(e.cid)).kw as Array).has("charge"):
							born[int(e.uid)] = int(g.s.turn_no)
					"kwfx":
						if String(e.get("kw", "")) == "pincer":
							count.pincer += 1
							_side("pincer", int(g.find_unit(int(e.uid)).get("owner", 0)) if e.has("uid") else 0)
							pin_ok += 1
					"fizzle":
						full_fizzle += int(e.n)
			if bool(g.s.over):
				if tengu_turn == int(g.s.turn_no):
					tengu_games += 1
				break
		if not bool(g.s.over):
			g.end_turn()
	if not bool(g.s.over):
		stuck += 1
		return
	games += 1
	for w in WORDS:
		total[w] += count[w]
		games_with[w] += int(count[w] > 0)


func _side(w: String, seat: int) -> void:
	seat_side[w][seat & 1] += 1


func _before_attack(g, a: Dictionary, count: Dictionary, born: Dictionary, charged: Dictionary, guarded: Dictionary) -> void:
	var u: Dictionary = g.find_unit(int(a.uid))
	var t := int(a.target)
	if born.has(int(u.uid)) and int(born[int(u.uid)]) == int(g.s.turn_no) and not charged.has(int(u.uid)):
		charged[int(u.uid)] = true
		count.charge += 1
		_side("charge", int(u.owner))
	if t > 0:
		var d: Dictionary = g.find_unit(t)
		if (d.kw as Array).has("guard") and not guarded.has(t):
			guarded[t] = true
			count.guard += 1
			_side("guard", int(d.owner))
		if (u.kw as Array).has("pincer") and int(d.atk) >= 1:
			pin_try += 1


func _on_play(g, e: Dictionary, count: Dictionary) -> void:
	var id := Cards.base_of(String(e.cid))
	var c := Cards.get_card(id)
	var seat := int(e.seat)
	use[id] = int(use.get(id, 0)) + 1
	var act: Array = e.conds
	for t in act:
		if not hit.has(id):
			hit[id] = {}
		hit[id][t] = int(hit[id].get(t, 0)) + 1
		if count.has(t):
			count[t] += 1
			_side(String(t), seat)
	if id == "o07" and act.is_empty():
		horn_empty += 1
	if id == "o17":
		var o := act.has("opener")
		var cl := act.has("closer")
		o17["both" if o and cl else ("opener" if o else ("closer" if cl else "none"))] += 1
	if Cards.pick_of(c, act) != "" and int(e.target) == 0:
		miss_target[id] = int(miss_target.get(id, 0)) + 1
