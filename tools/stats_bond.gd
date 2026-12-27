extends SceneTree
## 絆の箱の言葉ごとの数（design/pools/bond.md §7・§8 の数え方）。試合は sim.gd の preset と同じ種と山（対戦の種＝種＋7919、山 a,b,a,b）。
## 手番は Bot.run_turn と同じ手順で回し（best → apply → settle、60手まで → end_turn）、確定した手だけを数える。
##   出す直前の「選べる相方の駒の数」は、本物の盤で、組む札を出す手の直前に play_targets で数える（ボットが試す複製盤は数えない）。
##   組んだ・働いた・手に入った札は、試合のあとに本物の盤の出来事（g.events）を読み直す。
## nice -n 10 godot --headless --path . --script res://tools/stats_bond.gd -- --n=300 --seed=1 [--out=qa/sim/bond_stats.txt]

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const BATTLE_SEED_OFFSET := 7919
const WORDS := ["assist", "cover", "inherit"]
const WORD_JA := {"assist": "共闘", "cover": "身代わり", "inherit": "引き継ぎ"}

var c := {}          # 数（名前 → 数）
var card := {}       # 札 id → {played, paired, fired, lost, open, full}
var games := 0
var first_win := 0
var turns_sum := 0
var fatigue_games := 0
var b11_team := [0, 0]   # [b11 を出したチームが勝った, b11 を出したチームの数]


func _add(k: String, n: int = 1) -> void:
	c[k] = int(c.get(k, 0)) + n


func _cadd(cid: String, k: String) -> void:
	if not card.has(cid):
		card[cid] = {"played": 0, "paired": 0, "fired": 0, "lost": 0, "open": 0, "full": 0}
	card[cid][k] = int(card[cid][k]) + 1


static func _pairs(cd: Dictionary) -> bool:
	var on: Array = cd.on
	return not on.is_empty() and String(on[0][0]) == "pair"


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
	var rules := Patterns.apply("bond")
	var stuck := 0
	for i in n:
		var g := Game.new()
		g.setup(seed0 + i + BATTLE_SEED_OFFSET, [Cards.deck("a"), Cards.deck("b"), Cards.deck("a"), Cards.deck("b")], rules)
		var guard := 0
		while not bool(g.s.over) and guard < 200:
			_run_turn(g, int(g.s.turn_team))
			guard += 1
		if not bool(g.s.over):
			stuck += 1
			continue
		games += 1
		turns_sum += int(g.s.turn_no)
		if int(g.s.winner) == int(g.s.first):
			first_win += 1
		var fat := false
		for st in g.s.seats:
			if int(st.fatigue) > 0:
				fat = true
		if fat:
			fatigue_games += 1
		_replay(g)
	var report := _report(n, seed0, stuck)
	print(report)
	if out_path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_path.get_base_dir()))
		var f := FileAccess.open("res://" + out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(report + "\n")
	quit()


## Bot.run_turn と同じ。組む札を出す手の直前だけ、選べる相方の駒を数える。
func _run_turn(g, team: int) -> void:
	var n := 0
	var seats := [team * 2, team * 2 + 1]
	while n < 60:
		var a := Bot.best(g, seats)
		if a.is_empty():
			break
		if String(a.k) == "play" and not bool(a.get("down", false)) and _pairs(Cards.get_card(String(a.cid))):
			_cands(g, a)
		Bot.apply(g, a)
		Bot.settle(g)
		n += 1
	if not bool(g.s.over):
		g.end_turn()


func _cands(g, a: Dictionary) -> void:
	var ts: Array = g.play_targets(int(a.seat), int(a.hi)).filter(func(t): return int(t) > 0)
	var w := _word(String(a.cid))
	if ts.is_empty():
		_add("cand0")
		_add(w + "_cand0")
		return
	_add("cand1" if ts.size() == 1 else "cand2")
	_add(w + ("_cand1" if ts.size() == 1 else "_cand2"))
	if ts.size() >= 2:
		var top := -1
		for t in ts:
			top = maxi(top, int(g.find_unit(int(t)).atk))
		if int(g.find_unit(int(a.target)).atk) < top:
			_add("cand2_skip_top")
		# 同じ盤で、選んだ相手の札
		_add("cand2_" + w)


func _word(cid: String) -> String:
	var kw: Array = Cards.get_card(cid).kw
	for k in WORDS:
		if kw.has(k):
			return k
	return ""


## 1試合の出来事を読み直す。
func _replay(g) -> void:
	var info := {}        # uid → {cid, seat}
	var bonded := {}      # 出した駒の uid → {cid, word, partner}
	var fired := {}       # 出した駒の uid → true
	var full := {}
	var pending := [[], [], [], []]   # 席 → 引き継ぎで受け取って、まだ出していない札（[cid, 受け取った手番]）
	var last_play := {}
	var turn_no := 0
	var b11 := [false, false]
	var used := {"assist": 0, "cover": 0, "inherit": 0}
	var partner_cids := {}   # 札 → {選んだ相手の札: true}（同じ札が違う相手と組んだか）
	for e in g.events:
		match String(e.t):
			"turn":
				turn_no += 1
			"play":
				var cid := String(e.cid)
				var seat := int(e.seat)
				last_play = {"cid": cid, "target": int(e.target), "seat": seat}
				if cid.begins_with("b11"):
					b11[Game.team_of(seat)] = true
				var pl: Array = pending[seat]
				for j in pl.size():
					if String(pl[j][0]) == cid:
						_add("inherit_replayed")
						if int(pl[j][1]) == turn_no:
							_add("inherit_replayed_same_turn")
						pl.remove_at(j)
						break
				var cd := Cards.get_card(cid)
				if _pairs(cd):
					_cadd(cid, "played")
					_add(_word(cid) + "_played")
			"summon":
				var uid := int(e.uid)
				info[uid] = {"cid": String(e.cid), "seat": int(e.seat)}
				if not last_play.is_empty() and String(last_play.cid) == String(e.cid) and int(last_play.seat) == int(e.seat):
					var cid2 := String(e.cid)
					if _pairs(Cards.get_card(cid2)) and int(last_play.target) > 0:
						var w := _word(cid2)
						bonded[uid] = {"cid": cid2, "word": w, "partner": int(last_play.target)}
						_cadd(cid2, "paired")
						_add(w + "_paired")
						if info.has(int(last_play.target)):
							if not partner_cids.has(cid2):
								partner_cids[cid2] = {}
							partner_cids[cid2][String(info[int(last_play.target)].cid)] = true
					last_play = {}
			"burn":
				if bool(e.get("inherit", false)):
					var from := int(e.get("from", 0))
					full[from] = true
					_add("inherit_full")
			"kwfx":
				var k := String(e.get("kw", ""))
				if k in WORDS:
					var uid2 := int(e.uid)
					fired[uid2] = true
					used[k] += 1
					_add(k + "_fired")
					if bonded.has(uid2):
						_cadd(String(bonded[uid2].cid), "fired")
					match k:
						"assist":
							if bool(e.get("kill", false)):
								_add("assist_kill")
						"cover":
							if bool(e.get("lethal", false)):
								_add("cover_saved")
						"inherit":
							_add("inherit_got")
							(pending[int(e.seat)] as Array).append([String(e.cid), turn_no])
	# 試合の終わり：組んだが働かなかった駒の内訳
	for uid in bonded:
		var cid := String(bonded[uid].cid)
		if fired.has(uid):
			continue
		if full.has(uid):
			_cadd(cid, "full")
			continue
		var u: Dictionary = g.find_unit(int(uid))
		if not u.is_empty() and (u.flags as Dictionary).has("bond_to"):
			_cadd(cid, "open")
			_add(String(bonded[uid].word) + "_open")
		else:
			_cadd(cid, "lost")
			_add(String(bonded[uid].word) + "_lost")
	for k in WORDS:
		if int(used[k]) > 0:
			_add(k + "_games")
	for cid in partner_cids:
		if (partner_cids[cid] as Dictionary).size() >= 2:
			_add("multi_partner_" + cid)
	for t in 2:
		if b11[t]:
			b11_team[1] += 1
			if int(g.s.winner) == t:
				b11_team[0] += 1


func _pct(a: int, b: int) -> String:
	return "%d/%d (%.1f%%)" % [a, b, 100.0 * a / maxi(1, b)]


func _g(k: String) -> int:
	return int(c.get(k, 0))


func _report(n: int, seed0: int, stuck: int) -> String:
	var L: PackedStringArray = []
	var gm := maxi(1, games)
	L.append("STATS bond n=%d seed=%d（対戦の種 %d〜%d・山 a,b,a,b）決着 %d・止まった %d" % [n, seed0, seed0 + BATTLE_SEED_OFFSET, seed0 + BATTLE_SEED_OFFSET + n - 1, games, stuck])
	L.append("  先攻の勝ち %s ／ 1チームあたり平均 %.1f 手番 ／ 山切れの試合 %s" % [_pct(first_win, games), float(turns_sum) / gm / 2.0, _pct(fatigue_games, games)])
	L.append("  語ごと（1試合あたりは両軍の計。組めた割合＝組んだ ÷ その語の札を手札から出した数。働いた割合＝働いた ÷ 組んだ）")
	var rate_sum := 0.0
	for k in WORDS:
		var pl := _g(k + "_played")
		var pr := _g(k + "_paired")
		rate_sum += float(pr) / maxi(1, pl)
		L.append("  %s：出した %d ／ 組んだ %s ／ 働いた %s ／ 組んだが働く前に解けた %d ／ 決着で未使用 %d" % [WORD_JA[k], pl, _pct(pr, pl),
			_pct(_g(k + "_fired"), pr), _g(k + "_lost"), _g(k + "_open")])
		L.append("      1試合あたり 組んだ %.2f ／ 働いた %.2f ／ 1回以上働いた試合 %s ／ 1回も働かなかった試合 %.1f%% ／ 出した札あたり働いた %s"
			% [float(pr) / gm, float(_g(k + "_fired")) / gm, _pct(_g(k + "_games"), games), 100.0 - 100.0 * _g(k + "_games") / gm,
			_pct(_g(k + "_fired"), pl)])
		L.append("      出す直前の候補：0体 %d ／ 1体 %d ／ 2体以上 %d" % [_g(k + "_cand0"), _g(k + "_cand1"), _g(k + "_cand2")])
	L.append("  組めた割合の言葉ごとの平均 %.1f%%（§8 の線：60%% を切ったら山の軽い駒を見直す）" % (100.0 * rate_sum / WORDS.size()))
	L.append("  共闘：2点だけで敵が倒れた（打撃も反撃も無し）%d ／ 身代わり：本人なら倒れていた一撃を移した %d" % [_g("assist_kill"), _g("cover_saved")])
	L.append("  引き継ぎ：手に入った札 %d（1試合 %.2f）／ 満杯で流れた %d ／ 受け取った札を出し直した %d（受け取った手番のうち %d）"
		% [_g("inherit_got"), float(_g("inherit_got")) / gm, _g("inherit_full"), _g("inherit_replayed"), _g("inherit_replayed_same_turn")])
	L.append("  出す直前の候補（全体）：0体 %d ／ 1体 %d ／ 2体以上 %d ／ 2体以上で攻撃力のいちばん高い駒を見送った %s"
		% [_g("cand0"), _g("cand1"), _g("cand2"), _pct(_g("cand2_skip_top"), _g("cand2"))])
	L.append("  b11 仮面を集める顔無しを出したチームの勝ち %s（§8 の線：58%% を超えたら写しを外すかコスト4）" % _pct(b11_team[0], b11_team[1]))
	L.append("  札ごと（出した ／ 組めた ／ 組んだあと働いた ／ 解けた・未使用・満杯）")
	var ids: Array = card.keys()
	ids.sort()
	for cid in ids:
		var d: Dictionary = card[cid]
		L.append("    %s %s：出した %d ／ 組めた %s ／ 働いた %s ／ 解けた %d・未使用 %d・満杯 %d%s" % [cid, Cards.get_card(cid).name, int(d.played),
			_pct(int(d.paired), int(d.played)), _pct(int(d.fired), int(d.paired)), int(d.lost), int(d.open), int(d.full),
			"　（違う相手と組んだ試合 %d）" % _g("multi_partner_" + cid) if _g("multi_partner_" + cid) > 0 else ""])
	return "\n".join(L)
