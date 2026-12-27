extends SceneTree
## 戦いの箱だけの数え方（design/pools/clash.md §7・§8）。試合の種・山・ボットは tools/sim.gd の preset と同じ（対戦の種＝seed+i+7919）。
## nice -n 10 godot --headless --path . --script res://tools/stats_clash.gd -- --n=300 --seed=1 [--out=qa/sim/clash_stats.txt]
## 数えるのは ext/clash.gd の出来事（kwfx）：奇襲＝出た手番に敵の駒を攻撃した／貫通＝王へ余りが1点以上／道連れ＝本来生き残る相手を追加で倒した。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const BATTLE_SEED_OFFSET := 7919
const KWS := ["rush", "pierce", "avenge"]

var games := 0
var stuck := 0
var kw_count := {}          # 言葉 → 全試合の回数
var kw_games := {}          # 言葉 → 1回以上働いた試合
var kw_seat := {}           # 言葉 → [席0..3 の回数]（働いた駒の持ち主）
var kw_card := {}           # 言葉 → [働いた個体, 場に出た個体]（印刷札だけ）
var card_work := {}         # 札 → [働いた個体, 場に出た個体]（印刷の言葉で）
var c06 := [0, 0]           # c06 を出したチームの [勝ち, 試合]
var avenge_cost := [0, 0]   # [倒した駒のコストの合計, 回数]
var avenge_c02 := [0, 0]    # そのうち灰かぶり（c02）が倒れた側のぶん
var avenge_c02_wind := [[0, 0], [0, 0]]  # 灰かぶりの道連れを、天狗の追い風（c22）の付与 [なし, あり] で分けた [コストの合計, 回数]
var card_kw := {}           # "札:言葉" → [働いた個体, 場に出た個体]（2語を印刷した札を語ごとに）
var c32 := [0, 0]           # [手札に抱えたまま終わった席, 手札に来た席]
var c32_played := 0
var pierce_side := []       # 片側ごとの貫通の王への点（試合×2）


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
	var over := Patterns.apply("clash")
	for k in KWS:
		kw_count[k] = 0
		kw_games[k] = 0
		kw_seat[k] = [0, 0, 0, 0]
		kw_card[k] = [0, 0]
	for i in n:
		_battle(seed0 + i + BATTLE_SEED_OFFSET, over)
	var lines := PackedStringArray()
	lines.append("STATS clash n=%d seed=%d 決着 %d 止まった %d" % [n, seed0, games, stuck])
	var expect := {"rush": "4〜6", "pierce": "2〜4", "avenge": "2〜3"}
	lines.append("  言葉ごと（両陣営の合計）：1試合あたりの回数 ／ 1回以上働いた試合 ／ 席0〜3 の回数 ／ 見込み")
	for k in KWS:
		lines.append("    %s %s %.2f回 ／ %s ／ %s ／ 見込み %s回" % [k, Cards.kw_name(k), float(kw_count[k]) / maxi(1, games),
			_rate([kw_games[k], games]), str(kw_seat[k]), expect[k]])
	lines.append("  印刷札で場に出た個体のうち、退場か決着までに1度以上働いた割合（目安 40〜70%）")
	for k in KWS:
		lines.append("    %s %s %s" % [k, Cards.kw_name(k), _rate(kw_card[k])])
	var ids: Array = card_work.keys()
	ids.sort()
	for id in ids:
		var c := Cards.get_card(id)
		var printed: Array = (c.kw as Array).filter(func(k): return KWS.has(k))
		lines.append("      %s %s（%s）%s" % [id, c.name, "・".join(printed.map(func(k): return Cards.kw_name(k))), _rate(card_work[id])])
		if printed.size() >= 2:
			for k in printed:
				lines.append("        └ %s だけで数えると %s" % [Cards.kw_name(k), _rate(card_kw.get("%s:%s" % [id, k], [0, 0]))])
	lines.append("  §8 の数字")
	lines.append("    c06 気球のペンギン郵便：出したチームの勝率 %s（57%% を超えたら見直し）" % _rate(c06))
	lines.append("    道連れで倒した駒のコストの平均 %.2f（%d回。4 を超えたら追い風を重く）" % [float(avenge_cost[0]) / maxi(1, avenge_cost[1]), avenge_cost[1]])
	var paid := int(Cards.get_card("c02").cost)
	lines.append("      うち灰かぶり（c02）が連れていった駒のコストの平均 %.2f（%d回）／ 支払額 %d との差 %.2f（2.5 以下が合格）" % [float(avenge_c02[0]) / maxi(1, avenge_c02[1]), avenge_c02[1], paid, float(avenge_c02[0]) / maxi(1, avenge_c02[1]) - paid])
	for w in 2:
		lines.append("        └ 追い風（c22）の付与%s：平均 %.2f（%d回）" % ["なし" if w == 0 else "あり", float(avenge_c02_wind[w][0]) / maxi(1, avenge_c02_wind[w][1]), avenge_c02_wind[w][1]])
	lines.append("    c32 冥河の渡し守：手札に来た席のうち、抱えたまま終わった割合 %s ／ 出した回数 %d" % [_rate(c32), c32_played])
	var sum := 0
	var over8 := 0
	for v in pierce_side:
		sum += int(v)
		over8 += int(int(v) > 8)
	lines.append("    貫通で王に入った点（1試合・片側）平均 %.2f ／ 8 を超えた片側 %s" % [float(sum) / maxi(1, pierce_side.size()), _rate([over8, pierce_side.size()])])
	var report := "\n".join(lines)
	print(report)
	if out_path != "":
		var path := out_path if out_path.is_absolute_path() else "res://" + out_path
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_line(report)
	quit()


func _battle(seed_v: int, over: Dictionary) -> void:
	var g := Game.new()
	g.setup(seed_v, ["a", "b", "a", "b"], over)
	var in_hand := [false, false, false, false]
	for seat in 4:
		if (g.s.seats[seat].hand as Array).has("c32"):
			in_hand[seat] = true
	for _t in 200:
		if bool(g.s.over):
			break
		Bot.run_turn(g, int(g.s.turn_team))
	if not bool(g.s.over):
		stuck += 1
		return
	games += 1
	var winner := int(g.s.winner)
	var cid_of := {}     # uid → cid
	var owner_of := {}   # uid → 席
	var worked := {}     # uid → true（印刷の言葉で働いた）
	var winded := {}     # uid → true（天狗の追い風を受けた）
	var counts := {"rush": 0, "pierce": 0, "avenge": 0}
	var pierce := [0, 0]
	var c06_team := [false, false]
	for e in g.events:
		match String(e.t):
			"summon":
				cid_of[int(e.uid)] = String(e.cid)
				owner_of[int(e.uid)] = int(e.seat)
			"play":
				if String(e.cid) == "c22" and int(e.get("target", 0)) > 0:
					winded[int(e.target)] = true
				if String(e.cid) == "c06":
					c06_team[Game.team_of(int(e.seat))] = true
				if String(e.cid) == "c32":
					c32_played += 1
			"draw":
				if String(e.cid) == "c32":
					in_hand[int(e.seat)] = true
			"bounce":
				if String(e.cid) == "c32" and bool(e.back):
					in_hand[int(e.seat)] = true
			"kwfx":
				var k := String(e.get("kw", ""))
				if not KWS.has(k) or not e.has("uid"):
					continue
				var uid := int(e.uid)
				counts[k] += 1
				kw_count[k] += 1
				kw_seat[k][int(owner_of.get(uid, 0))] += 1
				var cid := String(cid_of.get(uid, ""))
				if cid != "" and (Cards.get_card(cid).kw as Array).has(k):
					worked["%d:%s" % [uid, k]] = true
					worked[uid] = true
				if k == "pierce":
					pierce[Game.team_of(int(owner_of.get(uid, 0)))] += int(e.get("n", 0))
				if k == "avenge":
					var victim := String(cid_of.get(int(e.get("victim", 0)), ""))
					if victim != "":
						avenge_cost[0] += int(Cards.get_card(victim).cost)
						avenge_cost[1] += 1
						if String(cid_of.get(uid, "")) == "c02":
							avenge_c02[0] += int(Cards.get_card(victim).cost)
							avenge_c02[1] += 1
							var w := 1 if winded.has(uid) else 0
							avenge_c02_wind[w][0] += int(Cards.get_card(victim).cost)
							avenge_c02_wind[w][1] += 1
	for k in KWS:
		if int(counts[k]) > 0:
			kw_games[k] += 1
	pierce_side.append(pierce[0])
	pierce_side.append(pierce[1])
	# 印刷札の個体（トークンは外す）
	for uid in cid_of:
		var c := Cards.get_card(String(cid_of[uid]))
		if bool(c.token):
			continue
		var printed: Array = (c.kw as Array).filter(func(k): return KWS.has(k))
		if printed.is_empty():
			continue
		var row: Array = card_work.get_or_add(String(c.id), [0, 0])
		row[1] += 1
		row[0] += int(worked.has(uid))
		for k in printed:
			if printed.size() >= 2:
				var ck: Array = card_kw.get_or_add("%s:%s" % [String(c.id), k], [0, 0])
				ck[1] += 1
				ck[0] += int(worked.has("%d:%s" % [uid, k]))
			kw_card[k][1] += 1
			kw_card[k][0] += int(worked.has("%d:%s" % [uid, k]))
	for t in 2:
		if c06_team[t]:
			c06[1] += 1
			c06[0] += int(winner == t)
	for seat in 4:
		if in_hand[seat]:
			c32[1] += 1
			c32[0] += int((g.s.seats[seat].hand as Array).has("c32"))


func _rate(pair: Array) -> String:
	if int(pair[1]) == 0:
		return "— (0)"
	return "%.1f%% (%d/%d)" % [100.0 * int(pair[0]) / int(pair[1]), pair[0], pair[1]]
