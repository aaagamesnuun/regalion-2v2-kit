extends SceneTree
## 内緒の箱の言葉ごとの数（design/pools/secret.md §7・§8 の数え方）。試合は sim.gd の preset と同じ種と山（対戦の種＝種＋7919、山 a,b,a,b）。
## 本物の盤の出来事（g.events）を試合のあとに頭から読み直す。ボットが試す複製盤は log_on＝false なので混ざらない。
## 罠の中身は公開の出来事（trap_set）に無いので、直前の play（種 t の札は本名が入る）から通し番号に結びつける。
## 裏で出した札の正体は、表返し（flip）・裏のまま倒れた（reveal）・戻された（bounce）・試合の終わりに盤に残る駒（flags.real）から数える。
## nice -n 10 godot --headless --path . --script res://tools/stats_secret.gd -- --n=300 --seed=1 [--out=qa/sim/secret_stats.txt]

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const BATTLE_SEED_OFFSET := 7919
const WHEN_OF := {"attack": "attack", "summoned": "summoned", "play": "spell"}

var c := {}            # 数（名前 → 数）
var games := 0
var first_win := 0
var turns_sum := 0
var side_asks: Array = []          # 片側・1試合の確認の回数
var offered := {}      # 罠の cid → 選択肢に出た回数
var used := {}         # 罠の cid → 使った回数
var set_n := {}        # 罠の cid → 置いた回数
var asked3 := 0        # 同じ罠（1枚）が3回以上聞かれた数
var down_by := {}      # 伏せの cid → 裏で出した数
var face_by := {}      # 伏せの cid → 表のまま出した数
var flip_by := {}      # 伏せの cid → 表にした数
var link_by := {}      # 連携の札 → [表で手札から出した数, 連携が乗った数]


func _add(k: String, n: int = 1) -> void:
	c[k] = int(c.get(k, 0)) + n


func _inc(d: Dictionary, k: String, n: int = 1) -> void:
	d[k] = int(d.get(k, 0)) + n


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
	var rules := Patterns.apply("secret")
	var stuck := 0
	for i in n:
		var g := Game.new()
		g.setup(seed0 + i + BATTLE_SEED_OFFSET, [Cards.deck("a"), Cards.deck("b"), Cards.deck("a"), Cards.deck("b")], rules)
		var guard := 0
		while not bool(g.s.over) and guard < 200:
			Bot.run_turn(g, int(g.s.turn_team))
			guard += 1
		if not bool(g.s.over):
			stuck += 1
			continue
		games += 1
		turns_sum += int(g.s.turn_no)
		if int(g.s.winner) == int(g.s.first):
			first_win += 1
		_replay(g)
	var report := _report(n, seed0, stuck)
	print(report)
	if out_path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_path.get_base_dir()))
		var f := FileAccess.open("res://" + out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(report + "\n")
	quit()


func _replay(g: Game) -> void:
	var evs: Array = g.events
	var traps := [{}, {}]       # チーム → {n: cid}（いま置いてある罠）
	var asked_of := {}          # 罠の n → 聞かれた回数
	var asks := [0, 0]
	var last_play := {}         # 直前の play（罠の cid を trap_set に結ぶ・連携を数える）
	var open_ask := {}          # いま開いている保留 {k, sprung, linked}
	var down_uids := {}         # 裏の駒の uid → true（戻された・倒れた裏を数える）
	var g_trap := 0
	var g_flip := 0
	var g_whisper := 0
	for e in evs:
		match String(e.t):
			"play":
				last_play = e
				var cid := String(e.cid)
				if bool(e.get("down", false)):
					_add("down_play")
					continue
				var card := Cards.get_card(cid)
				if (card.kw as Array).has("morph"):
					_inc(face_by, cid)
					_add("morph_face_play")
				if Cards.has_link(card):
					if not link_by.has(cid):
						link_by[cid] = [0, 0]
					link_by[cid][0] += 1
					if bool(e.get("linked", false)):
						link_by[cid][1] += 1
			"summon":
				if String(e.cid) == "_down":
					down_uids[int(e.uid)] = true
			"trap_set":
				var cid2 := String(last_play.get("cid", "?"))
				traps[Game.team_of(int(e.seat))][int(e.n)] = cid2
				_inc(set_n, cid2)
				_add("trap_set")
			"ask":
				var team := int(e.team)
				asks[team] += 1
				_add("ask")
				var when := String(WHEN_OF.get(String(e.k), ""))
				for tn in traps[team]:
					var tcid := String(traps[team][tn])
					if String(Cards.get_card(tcid).get("when", "")) == when:
						_inc(offered, tcid)
						asked_of[tn] = int(asked_of.get(tn, 0)) + 1
						if int(asked_of[tn]) == 3:
							asked3 += 1
				open_ask = {"k": String(e.k), "sprung": false, "linked": String(e.k) == "play" and bool(last_play.get("linked", false))}
			"pass":
				_add("pass_seat")
			"trap":
				var tm := Game.team_of(int(e.seat))
				traps[tm].erase(int(e.n))
				_inc(used, String(e.cid))
				_add("trap_used")
				_add("trap_used_seat%d" % (int(e.seat) % 2))
				g_trap += 1
				if not open_ask.is_empty():
					open_ask.sprung = true
					if bool(open_ask.linked) and (Cards.get_card(String(e.cid)).get("trap", []) as Array).has(["cancel"]):
						_add("linked_spell_cancelled")
			"resume":
				if not open_ask.is_empty() and not bool(open_ask.sprung):
					_add("all_pass")
				open_ask = {}
			"flip":
				_add("flip")
				_inc(flip_by, String(e.cid))
				down_uids.erase(int(e.uid))
				g_flip += 1
			"reveal":
				_add("down_died")
				_inc(down_by, String(e.cid))
				down_uids.erase(int(e.uid))
			"bounce":
				if down_uids.has(int(e.uid)):
					_add("down_bounced")
					_inc(down_by, String(e.cid))
					down_uids.erase(int(e.uid))
			"peek":
				var seat := int(e.seat)
				if int(e.of) == (seat ^ 1):
					if (e.cards as Array).is_empty():
						_add("whisper_empty")
					else:
						_add("whisper")
						_add("whisper_cards", (e.cards as Array).size())
						g_whisper += 1
				else:
					_add("peek_enemy")
			"link":
				_add("link")
	# 試合の終わりに盤に残る裏も、正体を数える（表にした札は flip_by から足す）
	for t in 2:
		for u in g.board(t):
			if (u.flags as Dictionary).has("real"):
				_add("down_alive_end")
				_inc(down_by, String(u.flags.real))
	for t in 2:
		side_asks.append(asks[t])
		_add("trap_left_end", (traps[t] as Dictionary).size())
	if g_trap > 0:
		_add("games_trap")
	if g_flip > 0:
		_add("games_flip")
	if g_whisper > 0:
		_add("games_whisper")


func _pct(a: int, b: int) -> String:
	return "%d/%d (%.1f%%)" % [a, b, 100.0 * a / maxi(1, b)]


func _g(k: String) -> int:
	return int(c.get(k, 0))


func _per(k: String) -> String:
	return "%.2f" % (float(_g(k)) / maxi(1, games))


func _report(n: int, seed0: int, stuck: int) -> String:
	var L: PackedStringArray = []
	L.append("STATS secret n=%d seed=%d（対戦の種 %d〜%d・山 a,b,a,b・全席ボット）決着 %d・止まった %d" % [n, seed0, seed0 + BATTLE_SEED_OFFSET, seed0 + BATTLE_SEED_OFFSET + n - 1, games, stuck])
	L.append("  先攻の勝ち %s ／ 1チームあたり平均 %.1f 手番" % [_pct(first_win, games), float(turns_sum) / maxi(1, games) / 2.0])
	L.append("  1試合あたり（両側の合計）")
	L.append("  罠：置いた %s ／ 起きた %s ／ 全員が見送った確認 %s ／ 見送りの印（席ごと）%s ／ 試合の終わりに残った罠 %s" % [_per("trap_set"), _per("trap_used"), _per("all_pass"), _per("pass_seat"), _per("trap_left_end")])
	var sorted := side_asks.duplicate()
	sorted.sort()
	var sum := 0
	var ge7 := 0
	for x in sorted:
		sum += int(x)
		if int(x) >= 7:
			ge7 += 1
	var p90: int = int(sorted[mini(sorted.size() - 1, int(ceil(sorted.size() * 0.9)) - 1)]) if not sorted.is_empty() else 0
	L.append("  確認（ask から resume まで1回）：片側 平均 %.2f ／ 90パーセンタイル %d ／ 7回以上 %s ／ 同じ罠1枚が3回以上聞かれた %d 枚" % [float(sum) / maxi(1, sorted.size()), p90, _pct(ge7, sorted.size()), asked3])
	L.append("  罠を使った席：置いた人が席の偶数 %d ／ 奇数 %d" % [_g("trap_used_seat0"), _g("trap_used_seat1")])
	L.append("  伏せ：裏で出した %s ／ 表にした %s（表にした÷裏で出した %s）／ 裏のまま倒れた %s ／ 裏で戻された %s ／ 試合の終わりに裏のまま %s ／ 伏せの札を表で出した %s" % [
		_per("down_play"), _per("flip"), _pct(_g("flip"), _g("down_play")), _per("down_died"), _per("down_bounced"), _per("down_alive_end"), _per("morph_face_play")])
	L.append("  耳打ち（相方の手札を1枚以上見た）%s ／ 0枚 %s ／ 見た枚数の平均 %.2f ／ 覗き（敵）%s" % [_per("whisper"), _per("whisper_empty"),
		float(_g("whisper_cards")) / maxi(1, _g("whisper")), _per("peek_enemy")])
	L.append("  連携が起きた %s ／ 連携つきで打ち消された呪文 %d 回（試合の合計）" % [_per("link"), _g("linked_spell_cancelled")])
	L.append("  1回以上起きた試合：罠 %s ／ 表返し %s ／ 耳打ち %s" % [_pct(_g("games_trap"), games), _pct(_g("games_flip"), games), _pct(_g("games_whisper"), games)])
	L.append("  罠ごと（使った÷選択肢に出た／置いた）")
	var tids := set_n.keys()
	tids.sort()
	for cid in tids:
		L.append("    %s %s：使った %s ／ 置いた %d" % [cid, Cards.get_card(cid).name, _pct(int(used.get(cid, 0)), int(offered.get(cid, 0))), int(set_n[cid])])
	L.append("  伏せの札ごと（表で出した ／ 裏で出した（正体が分かった分）／ 表にした）")
	var mids: Array = []
	for cid in Cards.deck("a") + Cards.deck("b"):
		if (Cards.get_card(cid).kw as Array).has("morph"):
			mids.append(cid)
	for cid in mids:
		var dn := int(down_by.get(cid, 0)) + int(flip_by.get(cid, 0))
		L.append("    %s %s：表 %d ／ 裏 %d ／ 表にした %d" % [cid, Cards.get_card(cid).name, int(face_by.get(cid, 0)), dn, int(flip_by.get(cid, 0))])
	L.append("  連携の札ごと（表で手札から出した数のうち、連携が乗った割合）")
	var lids := link_by.keys()
	lids.sort()
	for cid in lids:
		L.append("    %s %s：%s" % [cid, Cards.get_card(cid).name, _pct(int(link_by[cid][1]), int(link_by[cid][0]))])
	return "\n".join(L)
