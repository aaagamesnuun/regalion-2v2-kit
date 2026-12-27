extends SceneTree
## 棋譜：ボットどうしの1試合を、人が読める日本語で書き出す（画面なし）。同じ局面から別の手順を試して比べる口（--try）もここ。
##
## 1) 書き出す
##   godot --headless --path . --script res://tools/kifu.gd -- --set=night_k:preset:1,night_k:swap:2:1 [--brains=yomi,yomi] [--out=design/botmax/kifu/games]
##   --set＝箱:作り方:種[:戦] をカンマでつなぐ。作り方は preset｜swap（二番勝負の山。戦＝1 か 2）｜sealed｜any（くじ引きの山）。
##   種の決まりは tools/bench.gd と同じ（山＝種、対戦＝種＋7919、二番勝負の2戦目はさらに＋31）。ただし作り方ごとの決まり（BUILD_RULES）も当てる。
##   出る物：<名前>.txt（読む棋譜）と <名前>.json（同じ局面を作り直すための、山・種・決まり・全部の手）。
##   --rec=<JSONL>:<行>＝測った記録（design/briefs/botmax-common.md の形）の1行から、同じ試合の棋譜を作る。
##
## 2) 局面を見る      --show=<名前>.json --turn=9 [--step=2]        （step＝その手番の中で、もう打った手の数）
##
## 3) 手順を比べる    --try=<問い>.json [--n=8] [--brain=yomi|old] [--sec=50]
##   問い：{"game": "<名前>.json", "turn": 9, "step": 0, "lines": {"ボット": "=", "自分": ["甲1 盾持ちの歩兵", "#7 > 王", "*"]}}
##   "="＝棋譜でボットが打ったとおり／"*"＝残りはボットに任せる／"**"＝残りは、幅を広げた「読む」に任せる／札＝「甲1 名前 > 対象」（伏せは「甲1 伏せ:名前」）／攻撃＝「#7 > #5」「#7 > 王」（駒は名前でもよい）。
##   見えていない札（相手の手札と山・自分たちの山の順）を配り直した n 通りで、手番を終えたあとを両チームともボットで続ける。どの手順にも同じ配り直しを使う。
##   E1・E2・E3＝手番を終えた所・相手の返しのあと・次の自分の手番のあとの、bot.gd の値打ち（手番の側から）。勝ち＝最後まで進めた勝ち数。
##
## 4) 探し漏れを見る  --wide=<名前>[:手番[-手番]] [--width=60] [--limit=9000] [--gap=2]
##   同じ局面を、いまの幅の「読む」と、幅を広げた「読む」で読み、読む自身の値打ち（同じ物差し）で --gap 以上よくなる手番と、その手順を書く。
##
## 5) 返しの読みの甘さ  --reply=<名前>,<名前>…  （「読む」と同じ、相手の手札を使わない返しで見込んだ盤と、棋譜で本当に起きた盤の差）
##
## 6) 手番あたりの平均損失  --loss=<名前>[:手番[-手番]],… --bots==,yomi,res://src/tag/bot_max.gd [--k=12] [--every=1] [--gap=5] [--sec=50]
##   棋譜の同じ局面を何本かのボットに打たせ（"="＝棋譜のとおり）、手番を終えた盤を同じ物差しで比べる。対戦を何百回も回さずに、差の向きと、損の大きい手番が分かる。
##   物差し：相手の残り札（手札と山）を k 通りに配り直し、相手の1手番を bot.gd に打たせて、次の自分の手番の頭の値打ちを勝てる見込み（0〜100点）に直した平均。
##   損＝その手番でいちばん良かったボットとの差（並べるボットを増やすと、どれも損は増える）。--gap 点以上の差が付いた手番だけ、手順を書く。
##
## 7) 人が遊んだ試合を読む  --real=qa/history/raw/events.jsonl [--from=2026-12-26] [--match=M:2590-355740] [--out=qa/history/kifu] [--eye=1]
##   遊んだ記録（tools/history.mjs pull が落とす）を、本体の決まりで打ち直す。山の並び・種・全部の操作が記録にあるので、同じ試合がそのまま出る。
##   出る物：<試合のid>.txt（手番ごとの盤・秒・手札・使い残し）と .json（手番ごとの数と、全部の出来事の時刻。声と突き合わせる材料）。名前は書かない（甲1・甲2・乙1・乙2＝共通の席 0〜3）。
##   終わりのライフ・手番・勝ちが記録と同じかを必ず確かめ、違えば「ずれ」と出す（決まりが変わった版の記録は、その版の作業コピーで読む）。
##   --eye=1＝手番の境目ごとに、最強ボットの「目」で見た甲の勝つ見込みを添える（その箱の目が eye.bin にあるときだけ）。
##   --best=bot_max [--k=12]＝同じ手番の頭から、ボットならどう打ったかを並べる（1試合 1〜3分）。3つの打ち方を、手番を終えた所の点（0〜100。相手の返しまで見た勝てる見込みの目安）で比べる：
##     人＝記録のとおり ／ 2人ぶん＝2席の手札を1つの頭で見て組み立てる ／ 別々＝1席ずつ、自分の札だけで打つ（先に打つ席を入れ替えた2通りの平均）。
##     「2人ぶん−別々」＝相談の値打ち（その手番で、2人の札を合わせることがどれだけ効くか）。「2人ぶん−人」＝見つけ残し。途中で引く札は本物の山のまま。
##
## 8) 相談の値打ち  --worth=night_k:swap:1-10 [--every=2] [--k=8] [--bot=bot_max] [--sec=50]
##   ボットどうし（yomi）の試合の手番の頭で、7) の --best と同じ「2人ぶん」と「別々」を比べる。箱・決まりが「2人で話すほど得」になっているかを、人を呼ばずに見る物差し。
##   1手番1行の WORTH と、まとめの WORTHSUM を出す（箱・手番数・平均・5点以上の割合・勝ち手が「2人の札でだけ」だった割合）。
##   --low=40 を付けると「返せる箱か」を見る：手番の頭の見込みが 40% より低い（劣勢の）手番だけを打ち、最善で 40 点以上に戻せたかを LOWSUM に出す（2人なら／別々でも）。
##
## どの読み方も、味方2席の手札は1つの頭が両方見て、2席ぶんの手順をまとめて決める（ボットには両方の席を渡す）。見えないのは、相手の手札・両チームの山の順・相手の罠と伏せた駒の正体。

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Yomi = preload("res://src/tag/bot_yomi.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const Build = preload("res://src/tag/build.gd")
const Series = preload("res://src/tag/series.gd")
const Swap = preload("res://src/tag/swap.gd")
const Charm = preload("res://src/tag/charm.gd")
const BotEye = preload("res://src/tag/bot_eye.gd")

const TEAM := ["甲", "乙"]                       # 甲＝チーム0（席0・1）、乙＝チーム1（席2・3）
const SEAT := ["甲1", "甲2", "乙1", "乙2"]
const RING := ["⓪", "①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩"]
const WHY := {"attack": "", "effect": "", "fatigue": "山切れ"}
const EVEN := -10.0          # 自分の手番の頭の値打ちが、これくらいで五分（棋譜14試合・187局面の目安）
const SPREAD := 20.0         # 値打ちを勝てる見込みに直す幅（同じく目安。序盤はもっと広く、終盤は 10 前後）

var out_dir := "design/botmax/kifu/games"
var names := {}          # いまの棋譜：uid → 名前


func _init() -> void:
	var a := {"set": "", "brains": "yomi,yomi", "out": out_dir, "rec": "", "show": "", "try": "", "turn": "0", "step": "0", "n": "8",
		"brain": "yomi", "sec": "50", "seed": "1", "lines": "", "wide": "", "width": "60", "limit": "9000", "gap": "", "reply": "",
		"loss": "", "bots": "=,yomi", "k": "12", "every": "1", "real": "", "from": "", "match": "", "eye": "1", "best": "", "worth": "", "bot": "bot_max", "low": "0"}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2 or not a.has(kv[0]):
			printerr("KIFU: 知らない引数 ", arg)
			quit(1)
			return
		a[kv[0]] = kv[1]
	out_dir = String(a.out)
	if String(a.real) != "":
		_real(String(a.real), String(a.from), String(a.match), int(a.eye) > 0, String(a.out) if String(a.out) != "design/botmax/kifu/games" else "qa/history/kifu", String(a.best), int(a.k))
	elif String(a.worth) != "":
		_worth(String(a.worth), String(a.bot), int(a.every), int(a.k), float(a.sec), float(a.low))
	elif String(a.show) != "":
		_show(String(a.show), int(a.turn), int(a.step))
	elif String(a.reply) != "":
		_reply(String(a.reply).split(",", false))
	elif String(a.wide) != "":
		_wide(String(a.wide), int(a.width), int(a.limit), float(a.gap) if String(a.gap) != "" else 2.0, float(a.sec))
	elif String(a.loss) != "":
		_loss(String(a.loss).split(",", false), String(a.bots).split(",", false), int(a.k), int(a.every), float(a.gap) if String(a.gap) != "" else 5.0, float(a.sec))
	elif String(a["try"]) != "":
		_try_file(String(a["try"]), int(a.n), String(a.brain), float(a.sec), int(a.seed), String(a.lines))
	else:
		var brains: PackedStringArray = String(a.brains).split(",")
		var specs: Array = []
		if String(a.rec) != "":
			specs = [_spec_of_record(String(a.rec))]
			brains = PackedStringArray(specs[0].brains)
		for one in String(a.set).split(",", false):
			var p := one.split(":")
			specs.append({"pattern": p[0], "build": p[1] if p.size() > 1 else "preset", "seed": int(p[2]) if p.size() > 2 else 1,
				"game": int(p[3]) if p.size() > 3 else (1 if p.size() > 1 and p[1] == "swap" else 0)})
		if specs.is_empty():
			printerr("KIFU: --set か --rec・--show・--try が要る")
			quit(1)
			return
		for sp in specs:
			write_game(sp, String(brains[0]), String(brains[mini(1, brains.size() - 1)]))
	quit(0)


# ---------------------------------------------------------------- ボット
static func brain_of(name: String):
	if name == "old":
		return null
	if name == "yomi":
		return Yomi.new()
	if name == "wide":      # 幅を広げた「読む」（探し漏れを見る物差し）
		return wide_mind()
	return load(name if name.begins_with("res://") or name.begins_with("/") else "res://src/tag/%s.gd" % name).new()


static func pick(mind, g, seats: Array) -> Dictionary:
	return mind.best(g, seats) if mind != null else Bot.best(g, seats)


static func run_turn(mind, g, team: int) -> void:
	if mind != null:
		mind.run_turn(g, team)
	else:
		Bot.run_turn(g, team)


# ---------------------------------------------------------------- 山と試合の用意（tools/bench.gd と同じ引き方）
static func decks_of(sd: int, build: String, over: Dictionary) -> Array:
	match build:
		"preset":
			var ps := Cards.presets()
			return range(4).map(func(c): return Cards.deck(String(ps[(c % 2) % ps.size()])))
		"swap":
			return Swap.quick_swap(sd, {"bot_trade": true, "colors": Build.colors_of("swap", over)})
		"any":
			return any_decks(sd)
	return Build.quick(sd, build, {"colors": Build.colors_of(build, over)})


static func any_decks(sd: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = sd * 7919 + 17
	var box: Array = Cards.box()
	var want: Array = Cards.bot_curve()
	var cols := ["r", "u", "g", "p", "y"]
	var out: Array = []
	for _p in 4:
		var i := rng.randi_range(0, 4)
		var j := (i + rng.randi_range(1, 4)) % 5
		var bands := [[], [], []]
		for id in box:
			var c := Cards.color(String(id))
			if c == "" or c == cols[i] or c == cols[j]:
				var cost := int(Cards.get_card(String(id)).cost)
				bands[0 if cost <= 1 else (1 if cost <= 4 else 2)].append(String(id))
		var d: Array = []
		for b in 3:
			for _k in int(want[b]):
				if not bands[b].is_empty():
					d.append(bands[b].pop_at(rng.randi_range(0, bands[b].size() - 1)))
		out.append(d)
	return out


func _spec_of_record(at: String) -> Dictionary:
	var cut := at.rfind(":")
	var line := int(at.substr(cut + 1)) if cut > 0 else 1
	var f := FileAccess.open(at.substr(0, cut) if cut > 0 else at, FileAccess.READ)
	var row := ""
	for _i in line:
		row = f.get_line()
	var r: Dictionary = JSON.parse_string(row)
	return {"pattern": String(r.pattern), "build": String(r.get("build", "preset")), "seed": int(r.seed), "game": int(r.get("game", 0)),
		"brains": (r.get("brains", ["yomi", "yomi"]) as Array).map(func(x): return String(x)), "rules": r.get("rules", {}), "decks": r.get("decks", [])}


## 棋譜の頭（決まり・山・種）から、最初の局面を作る。
static func start_of(h: Dictionary):
	Patterns.apply(String(h.pattern), String(h.build))
	var over := {}
	for k in h.rules:
		var v = h.rules[k]
		over[k] = int(v) if v is float and is_equal_approx(v, roundf(v)) else v
	var g = Game.new()
	g.setup(int(h.battle_seed), h.decks, over)
	g.s["series_game"] = int(h.game)
	return g


static func ints(a: Dictionary) -> Dictionary:
	var b := {}
	for k in a:
		b[k] = int(a[k]) if a[k] is float else a[k]
	return b


# ---------------------------------------------------------------- 1試合を書き出す
func write_game(sp: Dictionary, brain0: String, brain1: String) -> void:
	var over: Dictionary = Patterns.apply(String(sp.pattern), String(sp.build))
	for k in sp.get("rules", {}):
		over[k] = sp.rules[k]
	var sd := int(sp.seed)
	var game := int(sp.game)
	var decks: Array = sp.get("decks", [])
	if decks.size() != 4:
		decks = decks_of(sd, String(sp.build), over)
		if String(sp.build) == "swap":
			var ts: Array = Series.pairings_two()[maxi(0, game - 1)].teams
			var all := decks
			decks = [all[ts[0][0]], all[ts[0][1]], all[ts[1][0]], all[ts[1][1]]]
	var nm := "%s-%s-%d%s" % [sp.pattern, sp.build, sd, ("-%d" % game) if game > 0 else ""]
	if brain0 != "yomi" or brain1 != "yomi":
		nm += "-%s_%s" % [brain0.get_file().get_basename(), brain1.get_file().get_basename()]
	var h := {"v": 1, "pattern": String(sp.pattern), "build": String(sp.build), "seed": sd, "game": game, "brains": [brain0, brain1],
		"rules": over, "battle_seed": sd + 7919 + maxi(0, game - 1) * 31, "decks": decks, "turns": []}
	var g = start_of(h)
	names = {}
	var minds := [brain_of(brain0), brain_of(brain1)]
	var out: Array = []
	out.append("# 棋譜 %s（%s・%s・%s 対 %s）" % [nm, Patterns.name_of(String(sp.pattern)), String(sp.build), brain0, brain1])
	out.append("決まり：%s。先攻は%s。" % [_rules_text(over), TEAM[int(g.s.first)]])
	for i in 4:
		if i >= 2 and str(decks[i]) == str(decks[i - 2]):
			out.append("  %sの山：%sと同じ" % [SEAT[i], SEAT[i - 2]])
			continue
		out.append("  %sの山：%s" % [SEAT[i], _deck_text(decks[i] if decks[i] is Array else Cards.deck(String(decks[i])))])
	out.append("")
	var guard := 0
	while not bool(g.s.over) and guard < 200:
		guard += 1
		var t := int(g.s.turn_team)
		var head_ev: Array = (g.events as Array).duplicate()
		g.events.clear()
		out.append_array(turn_head(g, _notes(g, head_ev, true)))
		var acts: Array = []
		var mind = minds[t]
		if mind != null:
			mind.forget()
		var plan := ""
		for n in 60:
			var act: Dictionary = pick(mind, g, [t * 2, t * 2 + 1])
			if act.is_empty():
				break
			var line := "  %d %s" % [n + 1, act_text(g, act)]
			if plan == "" and act.has("gain"):
				plan = "（読み %+.1f）" % float(act.gain)
			if not Bot.apply(g, act):
				break
			var keep := act.duplicate()
			keep.erase("gain")
			acts.append(keep)
			while g.s.has("pend"):
				var ans := Bot.next_answer(g)
				if ans.is_empty() or not Bot.apply(g, ans):
					break
				acts.append(ans)
			var ev := _notes(g, g.events, false)
			g.events.clear()
			out.append(line + (("　⇒ " + "・".join(ev)) if not ev.is_empty() else ""))
		h.turns.append(acts)
		if bool(g.s.over):
			break
		out.append("  終わり：残りゴールド %s%s" % [mana_text(g, t), plan])
		out.append("")
		g.end_turn()
	out.append("")
	var w := int(g.s.winner)
	out.append("== %s（%d手番）王 甲%d・乙%d ==" % ["引き分け" if w < 0 else TEAM[w] + "の勝ち", int(g.s.turn_no), int(g.s.teams[0].life), int(g.s.teams[1].life)])
	out.append("")
	out.append("札の文（出てきた順）")
	out.append_array(_glossary(decks))
	h["w"] = w
	h["t"] = int(g.s.turn_no)
	h["life"] = [int(g.s.teams[0].life), int(g.s.teams[1].life)]
	DirAccess.make_dir_recursive_absolute(_abs(out_dir))
	_store(out_dir + "/" + nm + ".txt", "\n".join(out) + "\n")
	_store(out_dir + "/" + nm + ".json", JSON.stringify(h) + "\n")
	print("KIFU %s w=%s t=%d life=%s" % [nm, "-" if w < 0 else TEAM[w], int(g.s.turn_no), str(h.life)])


static func _abs(p: String) -> String:
	return p if p.is_absolute_path() else ProjectSettings.globalize_path("res://" + p)


static func _store(p: String, text: String) -> void:
	var f := FileAccess.open(_abs(p), FileAccess.WRITE)
	f.store_string(text)
	f.close()


static func _rules_text(over: Dictionary) -> String:
	var out: Array = []
	for k in ["life", "mana_first", "personal_mana", "coins", "second_coin", "second_mana", "hand_first", "hand_second", "steal_rights", "colors"]:
		if over.has(k) or Game.CFG.has(k):
			out.append("%s=%s" % [k, str(over.get(k, Game.CFG.get(k)))])
	return " ".join(out)


static func _deck_text(d: Array) -> String:
	var n := {}
	for cid in d:
		n[String(cid)] = int(n.get(String(cid), 0)) + 1
	var ids: Array = n.keys()
	ids.sort_custom(func(x, y):
		var cx := int(Cards.get_card(x).cost)
		var cy := int(Cards.get_card(y).cost)
		return cx < cy if cx != cy else String(x) < String(y))
	return "・".join(ids.map(func(x): return card_text(x) + ("×%d" % n[x] if n[x] > 1 else "")))


## 名前②3/3守
static func card_text(cid: String) -> String:
	var c: Dictionary = Cards.get_card(cid)
	if c.is_empty():
		return cid
	var s: String = String(c.name) + RING[clampi(int(c.cost), 0, 10)]
	if String(c.kind) == "m":
		s += "%d/%d%s" % [int(c.atk), int(c.hp), "".join((c.kw as Array).map(func(k): return Cards.kw_mark(String(k))))]
	return s


static func name_of(cid: String) -> String:
	return String(Cards.get_card(cid).get("name", cid))


func _glossary(decks: Array) -> Array:
	var seen := {}
	var out: Array = []
	for d in decks:
		for cid in (d if d is Array else Cards.deck(String(d))):
			var b := Cards.base_of(String(cid))
			if seen.has(b):
				continue
			seen[b] = true
			var c: Dictionary = Cards.get_card(b)
			if String(c.text) != "":
				out.append("- %s：%s" % [card_text(b), String(c.text).replace("\n", "／")])
	return out


# ---------------------------------------------------------------- 局面の書き方
static func mana_text(g, t: int) -> String:
	var own: Array = []
	for i in [t * 2, t * 2 + 1]:
		own.append(str(int(g.s.seats[i].get("pmana", 0)) + int(g.s.seats[i].get("gift", 0))))
	return "共有%d＋自分%s" % [int(g.s.teams[t].mana), "・".join(own)]


static func unit_text(g, u: Dictionary, my_turn: bool) -> String:
	var ks := ""
	for k in u.kw:
		if String(k) == "tough" and not bool(u.tough):
			continue
		ks += Cards.kw_mark(String(k))
	var s := "#%d%s%d/%d%s" % [int(u.uid), name_of(String(u.cid)), int(u.atk), int(u.hp), ks]
	if (u.flags as Dictionary).has("real"):
		s += "〈実は%s〉" % name_of(String(u.flags.real))
	if (u.flags as Dictionary).has("mount"):
		s += "〈乗:%s〉" % name_of(String(u.flags.mount))
	if bool(u.flags.get("stone", false)):
		s += "〈石〉"
	s += "(%s)" % SEAT[int(u.owner)].substr(1)
	if int(u.get("sleep", 0)) > 0:
		s += "眠"
	elif my_turn and bool(u.sick):
		s += "待"
	elif my_turn and g.attack_targets(int(u.owner), int(u.uid)).is_empty() and int(u.atk) > 0 and not bool(u.flags.get("stone", false)):
		s += "済"
	return s


static func board_text(g, t: int) -> String:
	var b: Array = g.board(t)
	if b.is_empty():
		return "（空）"
	return " | ".join(b.map(func(u): return unit_text(g, u, int(g.s.turn_team) == t)))


static func side_text(g) -> String:
	var out: Array = []
	if g.s.has("crown"):
		out.append("王冠 %s" % SEAT[int(g.s.crown)])
	for t in 2:
		var tm: Dictionary = g.s.teams[t]
		for k in ["ward", "phoenix", "debt", "carry", "loot"]:
			if tm.has(k):
				out.append("%s:%s=%s" % [TEAM[t], k, str(tm[k])])
		if Cards.uses("grave") and tm.has("fallen_n"):
			out.append("%sの倒れた数 %d" % [TEAM[t], int(tm.fallen_n)])
		if _holds(g, "regrave") and not (tm.get("grave", []) as Array).is_empty():
			var gr: Array = tm.grave
			out.append("%sの墓 %s" % [TEAM[t], "→".join(gr.slice(-4).map(func(e): return name_of(String(e).split(",")[3])))])
		if g.s.has("traps") and not (g.s.traps[t] as Array).is_empty():
			out.append("%sの罠 %s" % [TEAM[t], "・".join((g.s.traps[t] as Array).map(func(x): return name_of(String(x.cid))))])
	return "　".join(out)


## だれかの手札か山に、その言葉を使う札が残っているか（墓は、使う札があるときだけ書く）。
static func _holds(g, word: String) -> bool:
	if not Cards.uses(word):
		return false
	for st in g.s.seats:
		for cid in (st.hand as Array) + (st.deck as Array):
			var c: Dictionary = Cards.get_card(String(cid))
			for k in c:
				if c[k] is Array and Cards.flat_ops(c[k]).any(func(o): return String(o[0]) == word):
					return true
	return false


func turn_head(g, notes: Array = []) -> Array:
	var t := int(g.s.turn_team)
	var out: Array = []
	out.append("■%d手番目 %s　王 甲%d・乙%d　ゴールド %s　値打ち(%s) %+.1f" % [int(g.s.turn_no), TEAM[t], int(g.s.teams[0].life), int(g.s.teams[1].life),
		mana_text(g, t), TEAM[t], Bot.evaluate(g, t)])
	for i in [t * 2, t * 2 + 1]:
		out.append("  %s[%d] %s〔山%d〕" % [SEAT[i], (g.s.seats[i].hand as Array).size(), "・".join((g.s.seats[i].hand as Array).map(func(c): return card_text(String(c)))), (g.s.seats[i].deck as Array).size()])
	var f := 1 - t
	out.append("  （見えない）" + "　".join([f * 2, f * 2 + 1].map(func(i): return "%s[%d] %s" % [SEAT[i], (g.s.seats[i].hand as Array).size(), "・".join((g.s.seats[i].hand as Array).map(func(c): return name_of(String(c))))])))
	out.append("  %sの場 %s" % [TEAM[t], board_text(g, t)])
	out.append("  %sの場 %s" % [TEAM[f], board_text(g, f)])
	var side := side_text(g)
	if side != "":
		out.append("  " + side)
	if not notes.is_empty():
		out.append("  頭：" + "・".join(notes))
	for tt in 2:
		for u in g.board(tt):
			names[int(u.uid)] = name_of(String(u.cid))
	return out


func _who(g, uid: int) -> String:
	if uid == -1 or uid == -2:
		return TEAM[-1 - uid] + "王"
	var u: Dictionary = g.find_unit(uid)
	if not u.is_empty():
		names[uid] = name_of(String(u.cid))
	return "#%d%s" % [uid, String(names.get(uid, ""))]


func act_text(g, a: Dictionary) -> String:
	match String(a.k):
		"play":
			var c: Dictionary = Cards.get_card(String(a.cid))
			var s: String = SEAT[int(a.seat)] + " " + ("（伏せて）" if bool(a.get("down", false)) else "") + card_text(String(a.cid))
			var on: Array = []
			for k in g.conds(int(a.seat), c):
				if not bool(a.get("down", false)):
					on.append(Cards.trig_name(String(k)) + ("○" if g.conds(int(a.seat), c)[k] else "×"))
			if not on.is_empty():
				s += "〔%s〕" % "・".join(on)
			return s + (("→" + _who(g, int(a.target))) if int(a.target) != 0 else "")
		"atk":
			var u: Dictionary = g.find_unit(int(a.uid))
			return "%s(%d/%d)→%s" % [_who(g, int(a.uid)), int(u.atk), int(u.hp), _who(g, int(a.target))]
		"flip":
			return "%s を表にする" % _who(g, int(a.uid))
		"charm":
			return "%s チャーム「%s」%s%s" % [SEAT[int(a.seat)], Charm.name_of(Charm.up(g, int(a.seat))) + ("（相方用）" if Charm.for_mate(Charm.up(g, int(a.seat))) else ""),
				("：" + _who(g, int(a.uid))) if int(a.get("uid", 0)) > 0 else "", ("→" + _who(g, int(a.target))) if int(a.get("target", 0)) != 0 else ""]
	return str(a)


## 出来事を短い言葉に。head＝手番の境目（前の手番の終わりの効果と、この手番の頭）。
func _notes(g, events: Array, head: bool) -> Array:
	var out: Array = []
	for e in events:
		var uid := int(e.get("uid", 0))
		if e.has("cid") and uid > 0 and String(e.t) in ["summon", "flip", "morph"]:
			names[uid] = name_of(String(e.cid))
		var who := "#%d%s" % [uid, String(names.get(uid, ""))]
		match String(e.t):
			"play", "attack", "link", "over", "resume", "ask", "end", "trap_set":
				pass
			"turn":
				if head and not out.is_empty():
					out.append("／")
			"summon":
				out.append("%s出る" % who)
			"dmg":
				out.append("%sに%d(残%d%s)" % [who, int(e.n), maxi(0, int(e.hp)), "不屈" if e.has("tough") else ""])
			"face":
				out.append("%s王-%d(%d)%s" % [TEAM[int(e.team)], int(e.n), int(e.life), String(WHY.get(String(e.get("why", "")), ""))])
			"heal":
				out.append("%s王+%d(%d)" % [TEAM[int(e.team)], int(e.n), int(e.life)])
			"pay":
				out.append("血%d(%s%d)" % [int(e.n), TEAM[int(e.team)], int(e.life)])
			"buff":
				out.append("%s%+d/%+d" % [who, int(e.da), int(e.dh)])
			"kw":
				out.append("%sに%s" % [who, Cards.kw_name(String(e.kw))])
			"ready":
				out.append("%s起きる" % who)
			"draw", "gain":
				out.append("%s引く:%s" % [SEAT[int(e.seat)], name_of(String(e.cid))])
			"burn":
				out.append("%s燃える:%s" % [SEAT[int(e.seat)], name_of(String(e.cid))])
			"die":
				out.append("%s倒れる" % who)
			"trigger":
				out.append("［%s］" % name_of(String(e.cid)))
			"bounce":
				out.append("%s手札へ" % who)
			"mana":
				out.append("ゴールド+%d" % int(e.n))
			"sleep":
				out.append("%s眠る" % who)
			"take", "steal":
				out.append("%s奪う" % who)
			"halve":
				out.append("%s王半分(%d)" % [TEAM[int(e.team)], int(e.life)])
			"trap":
				out.append("罠！%s" % name_of(String(e.cid)))
			"pass":
				out.append("見送り")
			"kwfx":
				out.append("〔%s〕" % String(e.get("text", e.get("kw", ""))))
			"fizzle":
				out.append("空振り")
			"dice":
				out.append("さいころ%s" % str(e.get("rolls", "")))
			"vanish":
				out.append("%s消える" % who)
			"offer":
				out.append("%s捧げる" % who)
			"morph":
				out.append("%sに変わる" % who)
			"crown":
				out.append("王冠→%s" % SEAT[int(e.seat)])
			"charm":
				out.append("チャーム「%s」%s" % [Charm.name_of(String(e.id)) + ("（相方用）" if Charm.for_mate(String(e.id)) else ""), "代わりに1枚引く" if bool(e.draw) else ""])
			"charm_up":
				out.append("%sに「%s」の力" % [who, Charm.name_of(String(e.id))])
			"charm_flip":
				out.append("次は「%s」%s" % [Charm.name_of(String(e.id)), "（相方用）" if Charm.for_mate(String(e.id)) else ""])
			"charm_king":
				out.append("「%s」で%s王に%d" % [Charm.name_of(String(e.id)), TEAM[int(e.team)], int(e.n)])
			"charm_again":
				out.append("「%s」でもう一度" % Charm.name_of(String(e.id)))
			_:
				out.append(String(e.t))
	return out


# ---------------------------------------------------------------- 局面を作り直す
static func load_game(path: String) -> Dictionary:
	var p := path if path.contains("/") else "design/botmax/kifu/games/" + path
	if not p.ends_with(".json"):
		p += ".json"
	return JSON.parse_string(FileAccess.get_file_as_string(_abs(p)))


## turn 手番目の、step 手だけ進めた局面。
static func at(h: Dictionary, turn: int, step: int):
	var g = start_of(h)
	for i in (h.turns as Array).size():
		var n := int(g.s.turn_no)
		var acts: Array = h.turns[i]
		for j in acts.size():
			if n == turn and j >= step:
				g.events.clear()
				return g
			Bot.apply(g, ints(acts[j]))
		if n == turn or bool(g.s.over):
			break
		g.end_turn()
	g.events.clear()
	return g


func _show(path: String, turn: int, step: int) -> void:
	var g = at(load_game(path), turn, step)
	print("\n".join(turn_head(g)))


# ---------------------------------------------------------------- 探し漏れ
## 1手番ぶんを読ませて、手順と値打ちを返す（盤は変えない）。
static func plan_of(y, g) -> Dictionary:
	var t := int(g.s.turn_team)
	y.forget()
	var a: Dictionary = y.best(g, [t * 2, t * 2 + 1])
	var acts: Array = []
	if not a.is_empty():
		acts = [a] + (y._plan as Array).map(func(x): return x.a)
	return {"v": float(y._best_v), "acts": acts, "tried": int(y.tried)}


static func wide_mind(width: int = 60, limit: int = 9000):
	var y = Yomi.new()
	y.width = width
	y.face = maxi(3, width / 6)
	y.limit = limit
	y.replies = maxi(10, width / 2)
	return y


func plan_text(g0, acts: Array) -> String:
	var g = g0.clone()
	var out: Array = []
	for a in acts:
		out.append(act_text(g, a))
		g.events.clear()
		if not Bot.apply(g, a):
			break
		Bot.settle(g, false)
		_notes(g, g.events, false)
	return " ／ ".join(out)


func _wide(what: String, width: int, limit: int, gap: float, sec: float) -> void:
	var p := what.split(":")
	var h := load_game(p[0])
	var lo := 1
	var hi := 999
	if p.size() > 1:
		var r := p[1].split("-")
		lo = int(r[0])
		hi = int(r[r.size() - 1])
	var until := Time.get_ticks_msec() + int(sec * 1000.0)
	var seen := 0
	var found := 0
	var n0 := 0
	var n1 := 0
	var last := lo - 1
	for turn in range(lo, mini(hi, (h.turns as Array).size()) + 1):
		if Time.get_ticks_msec() > until:
			break
		var g = at(h, turn, 0)
		if int(g.s.turn_no) != turn or bool(g.s.over):
			break
		last = turn
		turn_head(g)
		var a := plan_of(Yomi.new(), g)
		var b := plan_of(wide_mind(width, limit), g)
		seen += 1
		n0 += int(a.tried)
		n1 += int(b.tried)
		if float(b.v) - float(a.v) < gap:
			continue
		found += 1
		print("%s %d手番目 %s　いま %+.1f（%d局面）→ 広げると %+.1f（%d局面）" % [p[0], turn, TEAM[int(g.s.turn_team)], float(a.v), int(a.tried), float(b.v), int(b.tried)])
		print("  いま：", plan_text(g, a.acts))
		print("  広げ：", plan_text(g, b.acts))
	print("WIDE %s 手番%d-%d 見た%d 漏れ%d 局面 %d→%d" % [p[0], lo, last, seen, found, n0, n1])


# ---------------------------------------------------------------- 返しの読みの甘さ
## 「読む」と同じ返し：相手の手札を抜き、マナ0で、場の駒の攻撃だけをさせた盤。
static func board_reply(g0):
	var g = g0.clone()
	g.end_turn()
	if bool(g.s.over):
		return g
	var foe := int(g.s.turn_team)
	var hands := {}
	for i in [foe * 2, foe * 2 + 1]:
		hands[i] = g.s.seats[i].hand
		g.s.seats[i].hand = []
	g.s.teams[foe].mana = 0
	for _n in 16:
		if bool(g.s.over):
			break
		var a := Bot.best(g, [foe * 2, foe * 2 + 1])
		if a.is_empty() or not Bot.apply(g, a):
			break
		Bot.settle(g, false)
	for i in hands:
		g.s.seats[i].hand = hands[i] + (g.s.seats[i].hand as Array)
	return g


func _reply(list: PackedStringArray) -> void:
	var all: Array = []          # [手番の数, 命の減りの差, 値打ちの差（決着は抜く）]
	var ko := 0
	var ko_seen := 0
	for nm in list:
		var h := load_game(nm)
		var n := (h.turns as Array).size()
		var row := ""
		for turn in range(1, n):
			var g = at(h, turn, 999)
			var team := int(g.s.turn_team)
			var p = board_reply(g)
			var r = at(h, turn + 1, 999)
			if int(p.s.turn_no) != int(r.s.turn_no):
				continue
			if bool(r.s.over):
				if int(r.s.winner) == 1 - team:
					ko += 1
					var dead := bool(p.s.over)
					ko_seen += 1 if dead else 0
					row += "　決着の前（%d手番目・命%d）：返しの見込みは%s" % [turn, int(g.s.teams[team].life), "負け" if dead else "命%d" % int(p.s.teams[team].life)]
				continue
			if bool(p.s.over):
				continue
			all.append([turn, float(int(p.s.teams[team].life) - int(r.s.teams[team].life)), Bot.evaluate(p, team) - Bot.evaluate(r, team)])
		print("REPLY %s%s" % [nm, row])
	for cut in [[1, 6], [7, 12], [13, 99]]:
		var part: Array = all.filter(func(x): return int(x[0]) >= cut[0] and int(x[0]) <= cut[1])
		if part.is_empty():
			continue
		var big := part.filter(func(x): return float(x[1]) >= 5.0).size()
		print("REPLY 手番%d-%d：%d回　命の見込みは平均 %.1f 点甘い（5点以上はずれ %d回）　値打ちは平均 %.1f 点甘い" % [cut[0], cut[1], part.size(),
			_avg(part.map(func(x): return x[1])), big, _avg(part.map(func(x): return x[2]))])
	print("REPLY 決着の手番 %d 回のうち、前の手番に「場の駒だけで負ける」と見えていたのは %d 回" % [ko, ko_seen])


# ---------------------------------------------------------------- 手番あたりの平均損失
## 盤の見た目（並びと駒の番号は見ない）。同じ見た目の終わり方は、同じ点にする。
static func looks(g) -> String:
	var out: Array = []
	for t in 2:
		var us: Array = []
		for u in g.board(t):
			var kw: Array = (u.kw as Array).duplicate()
			kw.sort()
			us.append(str([u.cid, int(u.atk), int(u.hp), kw, bool(u.tough), int(u.get("sleep", 0)), int(u.owner), u.flags]))
		us.sort()
		out.append([us, int(g.s.teams[t].life)])
	for st in g.s.seats:
		var h: Array = (st.hand as Array).duplicate()
		h.sort()
		out.append([h, (st.deck as Array).size(), int(st.fatigue)])
	return str([out, g.s.get("traps", []), g.s.get("crown", -1), bool(g.s.over)])


## 相手の1手番（bot.gd）。場の攻撃だけで王を倒し切れるなら、王だけを殴る。
static func foe_turn(g) -> void:
	var foe := int(g.s.turn_team)
	var king := Game.king_of(1 - foe)
	for _n in 40:
		if bool(g.s.over):
			return
		var sum := 0
		var hit := {}
		for u in g.board(foe):
			if g.attack_targets(int(u.owner), int(u.uid)).has(king):
				sum += int(u.atk)
				hit = {"k": "atk", "seat": int(u.owner), "uid": int(u.uid), "target": king}
		var a: Dictionary = hit if sum >= int(g.s.teams[1 - foe].life) else Bot.best(g, [foe * 2, foe * 2 + 1])
		if a.is_empty() or not Bot.apply(g, a):
			break
		Bot.settle(g, false)
	if not bool(g.s.over):
		g.end_turn()


## 手番を終える所の盤の点（0〜100）。
static func chance_after(g0, team: int, k: int) -> float:
	if bool(g0.s.over):
		return 100.0 if int(g0.s.winner) == team else 0.0
	var sum := 0.0
	for i in k:
		var g = g0.clone()
		g.log_on = false
		redeal(g, team, 500 + i)
		g.end_turn()
		if not bool(g.s.over):
			foe_turn(g)
		if bool(g.s.over):
			sum += 100.0 if int(g.s.winner) == team else 0.0
		else:
			sum += 100.0 / (1.0 + exp(-2.0 * (Bot.evaluate(g, team) - EVEN) / SPREAD))
	return sum / maxf(1.0, k)


func _loss(list: PackedStringArray, bots: PackedStringArray, k: int, every: int, gap: float, sec: float) -> void:
	var until := Time.get_ticks_msec() + int(sec * 1000.0)
	var n := 0
	var lost := {}
	var big := {}
	var ms := {}
	var stop := ""
	for b in bots:
		lost[b] = 0.0
		big[b] = 0
		ms[b] = 0
	for one in list:
		var p := one.split(":")
		var h := load_game(p[0])
		var r := p[1].split("-") if p.size() > 1 else PackedStringArray(["1", "999"])
		for turn in range(int(r[0]), mini(int(r[r.size() - 1]), (h.turns as Array).size()) + 1, maxi(1, every)):
			if Time.get_ticks_msec() > until:
				stop = "%s:%d" % [p[0], turn]
				break
			var g = at(h, turn, 0)
			if int(g.s.turn_no) != turn or bool(g.s.over):
				break
			turn_head(g)
			var t := int(g.s.turn_team)
			var got := {}
			var acts := {}
			var seen := {}
			var top := -INF
			for b in bots:
				var c = g.clone()
				c.log_on = false
				var t0 := Time.get_ticks_msec()
				acts[b] = (h.turns[turn - 1] as Array).map(func(x): return ints(x)) if b == "=" else []
				if b == "=":
					for x in acts[b]:
						Bot.apply(c, x)
				else:
					var mind = brain_of(b)
					for _i in 60:
						var x := pick(mind, c, [t * 2, t * 2 + 1])
						if x.is_empty() or not Bot.apply(c, x):
							break
						acts[b].append(x)
						Bot.settle(c)
				ms[b] += Time.get_ticks_msec() - t0
				var key := looks(c)
				if not seen.has(key):
					seen[key] = chance_after(c, t, k)
				got[b] = float(seen[key])
				top = maxf(top, float(got[b]))
			n += 1
			var worst := 0.0
			for b in bots:
				lost[b] += top - float(got[b])
				big[b] += int(top - float(got[b]) >= 5.0)
				worst = maxf(worst, top - float(got[b]))
			if worst >= gap:
				print("%s %d手番目 %s" % [p[0], turn, TEAM[t]])
				for b in bots:
					print("  %s %.0f点（損 %.0f）：%s" % [_short(b), float(got[b]), top - float(got[b]), plan_text(g, acts[b])])
		if stop != "":
			break
	print("LOSS 手番 %d%s%s" % [n, "".join(Array(bots).map(func(b): return "　｜%s 平均 %.2f点・5点以上 %d回・%dms" % [_short(b), lost[b] / maxi(1, n), big[b], ms[b] / maxi(1, n)])),
		"　（時間切れ。続きは %s から）" % stop if stop != "" else ""])


static func _short(b: String) -> String:
	return "棋譜" if b == "=" else b.get_file().get_basename()


# ---------------------------------------------------------------- 手順を比べる
## 見えていない札を配り直す：相手の手札（札から出た物は残す）と山をまぜて、同じ枚数だけ配る。自分たちの山は切り直す。
static func redeal(g, team: int, k: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([k, int(g.s.turn_no), team])
	for i in 4:
		var st: Dictionary = g.s.seats[i]
		if Game.team_of(i) == team:
			(st.deck as Array).sort()
			_mix(st.deck, rng)
			continue
		var keep: Array = []
		var pool: Array = (st.deck as Array).duplicate()
		var n := 0
		for cid in st.hand:
			if bool(Cards.get_card(String(cid)).token):
				keep.append(cid)
			else:
				pool.append(cid)
				n += 1
		pool.sort()
		_mix(pool, rng)
		st.hand = pool.slice(0, n) + keep
		st.deck = pool.slice(n)
	g.s.rng = 1 + rng.randi_range(0, 1 << 29)


static func _mix(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var x = a[i]
		a[i] = a[j]
		a[j] = x


## 手順の1手を通す。うまくいけば ""、だめなら訳。
static func do_move(g, tok: String) -> String:
	var parts := tok.split(">")
	var left := parts[0].strip_edges()
	var right := parts[1].strip_edges() if parts.size() > 1 else ""
	var seat := SEAT.find(left.substr(0, 2))
	var ok := false
	if seat >= 0 and left.length() > 2:
		var nm := left.substr(2).strip_edges()
		var down := nm.begins_with("伏せ:")
		nm = nm.trim_prefix("伏せ:")
		var hand: Array = g.s.seats[seat].hand
		var hi := -1
		for i in hand.size():
			if name_of(String(hand[i])) == nm or String(hand[i]) == nm:
				hi = i
				break
		if hi < 0:
			return "「%s」が手札に無い（%s）" % [nm, "・".join(hand.map(func(c): return name_of(String(c))))]
		var opts = {"down": true} if down else null
		var ts: Array = g.play_targets(seat, hi, opts)
		if ts.is_empty():
			return "「%s」は出せない（%s）" % [nm, g.why_not(seat, hi)]
		var t := _ref(g, right, ts, Game.team_of(seat)) if right != "" else 0
		if right == "" and not ts.has(0):
			return "「%s」は対象が要る" % nm
		ok = g.play(seat, hi, t, opts)
	else:
		var uid := 0
		if left.begins_with("#"):
			uid = int(left.substr(1))
		else:
			for u in g.board(int(g.s.turn_team)):
				if name_of(String(u.cid)) == left and not g.attack_targets(int(u.owner), int(u.uid)).is_empty():
					uid = int(u.uid)
					break
		var me: Dictionary = g.find_unit(uid)
		if me.is_empty():
			return "「%s」がいない" % left
		var ts2: Array = g.attack_targets(int(me.owner), uid)
		ok = g.attack(int(me.owner), uid, _ref(g, right, ts2, Game.team_of(int(me.owner))))
	if not ok:
		return "「%s」は通らない" % tok
	Bot.settle(g)
	return ""


static func _ref(g, s: String, legal: Array, team: int) -> int:
	if s == "王" or s == "敵王":
		return Game.king_of(1 - team)
	if s == "味王":
		return Game.king_of(team)
	if s.begins_with("#"):
		return int(s.substr(1))
	for x in legal:
		if int(x) > 0 and name_of(String(g.find_unit(int(x)).cid)) == s:
			return int(x)
	return 0


func _try_file(path: String, n: int, brain: String, sec: float, seed0: int, only: String) -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(_abs(path)))
	for q in (raw if raw is Array else [raw]):
		if only == "" or String(q.get("id", "")) == only:
			_try(q, int(q.get("n", n)), String(q.get("brain", brain)), sec, seed0)


func _try(q: Dictionary, n: int, brain: String, sec: float, seed0: int) -> void:
	var h := load_game(String(q.game))
	var turn := int(q.turn)
	var step := int(q.get("step", 0))
	var root = at(h, turn, step)
	var team := int(root.s.turn_team)
	print("== %s %s %d手番目 %d手目から（%s）続き %s ==" % [q.get("id", ""), q.game, turn, step, TEAM[team], brain])
	print("\n".join(turn_head(root)))
	var keys: Array = (q.lines as Dictionary).keys()
	var res := {}
	for k in keys:
		res[k] = []
		print("  〈%s〉%s" % [k, "（棋譜のとおり）" if q.lines[k] is String else " ／ ".join(q.lines[k])])
	var until := Time.get_ticks_msec() + int(sec * 1000.0)
	var done := 0
	for i in n:
		if Time.get_ticks_msec() > until:
			break
		var row := {}
		for k in keys:
			var g = root.clone()
			redeal(g, team, seed0 * 1000 + i)
			var why := _line(g, q.lines[k], h, step, brain)
			if why != "":
				print("  手順が通らない〈%s〉：%s" % [k, why])
				return
			row[k] = _follow(g, team, brain)
			if i == 0:
				print("  〈%s〉のあと：王 甲%d・乙%d　甲の場 %s　乙の場 %s" % [k, int(row[k].life0[0]), int(row[k].life0[1]), row[k].b0, row[k].b1])
		for k in keys:
			res[k].append(row[k])
		done += 1
	for k in keys:
		var r: Array = res[k]
		print("  %s：勝ち %d/%d　E1 %+.1f　E2 %+.1f　E3 %+.1f　王の差 %+.1f　長さ %.1f" % [k, _sum(r, "w"), done, _mean(r, "e1"), _mean(r, "e2"), _mean(r, "e3"), _mean(r, "gap"), _mean(r, "len")])
	for j in range(1, keys.size()):
		var a: Array = res[keys[0]]
		var b: Array = res[keys[j]]
		var txt := "  %s − %s：勝ち %+d" % [keys[j], keys[0], _sum(b, "w") - _sum(a, "w")]
		for f in ["e1", "e2", "e3", "gap"]:
			var ds: Array = []
			for i in done:
				ds.append(float(b[i][f]) - float(a[i][f]))
			txt += "　%s %+.1f±%.1f" % [f.to_upper(), _avg(ds), _se(ds)]
		print(txt)


## 手順を通す（"*"＝残りはボットに任せる、"**"＝残りは幅を広げた「読む」に任せる）。
func _line(g, line, h: Dictionary, step: int, brain: String) -> String:
	var team := int(g.s.turn_team)
	if line is String:      # "="：棋譜のとおり
		var acts: Array = h.turns[int(g.s.turn_no) - 1]
		for j in range(step, acts.size()):
			if not Bot.apply(g, ints(acts[j])):
				return "棋譜の %d 手目が通らない（引いた札が変わった？）" % (j + 1)
		return ""
	for tok in line:
		if bool(g.s.over):
			return ""
		if String(tok) in ["*", "**"]:
			var mind = brain_of(brain) if String(tok) == "*" else wide_mind()
			for _n in 60:
				var a := pick(mind, g, [team * 2, team * 2 + 1])
				if a.is_empty() or not Bot.apply(g, a):
					break
				Bot.settle(g)
			return ""
		var why := do_move(g, String(tok))
		if why != "":
			return why
	return ""


func _follow(g, team: int, brain: String) -> Dictionary:
	var out := {"life0": [int(g.s.teams[0].life), int(g.s.teams[1].life)], "b0": board_text(g, 0), "b1": board_text(g, 1)}
	g.log_on = false
	if not bool(g.s.over):
		g.end_turn()
	out["e1"] = _val(g, team)
	var minds := [brain_of(brain), brain_of(brain)]
	var n := 0
	while not bool(g.s.over) and n < 100:
		run_turn(minds[int(g.s.turn_team)], g, int(g.s.turn_team))
		n += 1
		if n == 1:
			out["e2"] = _val(g, team)
		if n == 2:
			out["e3"] = _val(g, team)
	for k in ["e2", "e3"]:
		if not out.has(k):
			out[k] = _val(g, team)
	out["w"] = 1 if int(g.s.winner) == team else 0
	out["gap"] = clampf(float(int(g.s.teams[team].life) - int(g.s.teams[1 - team].life)), -30.0, 30.0)
	out["len"] = n
	return out


## 決着は ±40 に丸める（平均が決着だけで決まらないように）。
static func _val(g, team: int) -> float:
	return clampf(Bot.evaluate(g, team), -40.0, 40.0)


static func _sum(r: Array, k: String) -> int:
	return r.reduce(func(acc, x): return acc + int(x[k]), 0)


static func _mean(r: Array, k: String) -> float:
	return _avg(r.map(func(x): return float(x[k])))


static func _avg(a: Array) -> float:
	return a.reduce(func(acc, x): return acc + x, 0.0) / maxf(1.0, a.size())


static func _se(a: Array) -> float:
	if a.size() < 2:
		return 0.0
	var m := _avg(a)
	var v: float = a.reduce(func(acc, x): return acc + (x - m) * (x - m), 0.0) / (a.size() - 1)
	return sqrt(v / a.size())


# ---------------------------------------------------------------- 7) 人が遊んだ試合を、本体の決まりで打ち直す
static func _mmss(ms: float) -> String:
	var sec := int(ms / 1000.0)
	return "%d:%02d" % [sec / 60, sec % 60]


func _real(path: String, from: String, only: String, with_eye: bool, out: String, best := "", k := 12) -> void:
	var f := FileAccess.open(_abs(path), FileAccess.READ)
	if f == null:
		printerr("KIFU: 記録が読めない ", path)
		return
	var t0 := 0.0 if from == "" else (Time.get_unix_time_from_datetime_string(from) - 9 * 3600) * 1000.0      # 日付は日本時間
	var ms := {}
	var order: Array = []
	while not f.eof_reached():
		var line := f.get_line()
		if line == "":
			continue
		var e: Dictionary = JSON.parse_string(line)
		var id := String(e.match_id) if e.get("match_id") != null else ""
		if not id.begins_with("M:") or float(e.at) < t0 or (only != "" and not id.begins_with(only)) or not String(e.kind) in ["match_start", "act", "match_end"]:
			continue
		var d: Dictionary = e.data if e.data is Dictionary else JSON.parse_string(String(e.data))
		if not ms.has(id):
			ms[id] = {"acts": {}, "start": {}, "end": {}, "at": 0.0}
			order.append(id)
		match String(e.kind):
			"match_start":
				ms[id].start = d
				ms[id].at = float(e.at) - float(e.t)
			"match_end":
				ms[id].end = d
			"act":
				d["t"] = float(e.t)
				ms[id].acts[int(e.seq)] = d
	DirAccess.make_dir_recursive_absolute(_abs(out))
	var cn := {}      # 箱 → {札の id: 書き方}。山づくりの記録（id だけ）を読むときに使う
	for id in order:
		if (ms[id].start as Dictionary).is_empty():
			print("REAL %s 始まりの記録が無い" % id)
			continue
		_real_one(id, ms[id], with_eye, out, best, k)
		if not cn.has(Cards.pool_id()):
			cn[Cards.pool_id()] = {}
			for c in Cards.box():
				cn[Cards.pool_id()][String(c)] = card_text(String(c))
	_store(out + "/names.json", JSON.stringify(cn) + "\n")


func _real_one(id: String, m: Dictionary, with_eye: bool, out_to: String, best := "", deals := 12) -> void:
	var d: Dictionary = m.start
	Patterns.apply(String(d.pattern), String(d.build))
	var over := {}
	for k in d.rules:
		var x = d.rules[k]
		over[k] = int(x) if x is float and is_equal_approx(x, roundf(x)) else x
	Cards.color_limit = Build.colors_of(String(d.build), over)
	var g = Game.new()
	# 乱数は山の枚数だけで進む。コインを抜いた山で始めてから、手札と山を記録のとおりに置く
	g.setup(int(d.seed), (d.decks as Array).map(func(x): return (x as Array).filter(func(c): return String(c) != Cards.COIN)), over)
	for i in 4:
		var hand: Array = d.hands[i]
		g.s.seats[i].hand = hand.map(func(c): return String(c))
		g.s.seats[i].deck = (d.decks[i] as Array).slice(hand.size()).map(func(c): return String(c))
	g.s["series_game"] = int(d.game) if String(d.build) == "swap" else 0
	var gap: Array = []
	if int(g.s.first) != int(d.first):
		gap.append("先攻が違う")
	names = {}
	var eye = BotEye.of(Cards.pool_id()) if with_eye else null
	var o: Array = ["# %s　%s・%s・版の箱 %s　先攻は%s・手番 %d秒" % [id, Patterns.name_of(String(d.pattern)), String(d.build), String(d.get("pool_ver", "")), TEAM[int(d.first)], int(d.limit)],
		"決まり：" + _rules_text(over)]
	for i in 4:
		o.append("  %sの山：%s" % [SEAT[i], _deck_text((d.decks[i] as Array).filter(func(c): return String(c) != Cards.COIN))])
		if over.has("charm"):
			var ch: Array = over.charm[i]
			o.append("    相方チャーム：%s" % Charm.text_mate(String(ch[0]), "自分", "相方") if ch.size() == 1 else "    チャーム：自分用「%s」・相方用「%s」" % [Charm.name_of(String(ch[0])), Charm.name_of(String(ch[1]))])
	o.append("")
	var turns: Array = []
	var log: Array = []
	var cur := {}
	var began := 0.0
	var old := {}      # 前に --best で測った点は、測り直さずに引き継ぐ（手番 → alt）
	var was := out_to + "/" + id.replace(":", "_") + ".json"
	if best == "" and FileAccess.file_exists(_abs(was)):
		for x in (JSON.parse_string(FileAccess.get_file_as_string(_abs(was))) as Dictionary).get("turns", []):
			if x.has("alt"):
				old[int(x.turn)] = x.alt
	var head := true
	var seqs: Array = m.acts.keys()
	seqs.sort()
	var want := 0
	for q in seqs:
		if int(q) != want:
			gap.append("操作 %d〜%d が抜けている" % [want, int(q) - 1])
		want = int(q) + 1
		var a := ints(m.acts[q])
		if head:
			head = false
			var ev0: Array = (g.events as Array).duplicate()
			g.events.clear()
			var tt := int(g.s.turn_team)
			cur = _turn_of(g, began, eye)
			var notes := _notes(g, ev0, true)
			o.append_array(turn_head(g, notes))
			if best != "":
				cur["alt"] = _alts(g, tt, best, deals)
			elif old.has(int(g.s.turn_no)):
				cur["alt"] = old[int(g.s.turn_no)]
			if cur.has("p"):
				o.append("  見込み：甲 %d%%" % int(cur.p))
			log.append({"t": began, "k": "turn", "turn": int(g.s.turn_no), "team": tt, "head": turn_head(g, notes) + (["  見込み：甲 %d%%" % int(cur.p)] if cur.has("p") else [])})
		var k := String(a.k)
		var line := ""
		if k in ["play", "atk", "flip", "charm"]:
			line = act_text(g, a)
		var seat := int(a.get("seat", -1))
		if k == "end":
			_turn_close(g, cur, float(a.t), eye)
			if best != "":
				cur.alt["you"] = snappedf(chance_after(g, int(cur.team), deals), 0.1)
			var fin := "終わり（%d秒）：残りゴールド %s・手札 %s%s" % [int(cur.sec), mana_text(g, int(cur.team)), "・".join((cur.hand1 as Array).map(func(n): return str(n))),
				"　時間切れ" if bool(cur.timeup) else ""]
			o.append("  %s %s" % [_mmss(float(a.t)), fin])
			if cur.has("alt"):
				o.append("  点：人 %.0f ／ 2人ぶん %.0f ／ 別々 %.0f　2人ぶんの手：%s" % [float(cur.alt.you), float(cur.alt.team), float(cur.alt.solo), String(cur.alt.line)])
			log.append({"t": float(a.t), "k": "end", "turn": int(cur.turn), "text": fin, "note": o[-1] if cur.has("alt") else ""})
		var life0 := [int(g.s.teams[0].life), int(g.s.teams[1].life)]
		var ok := true
		match k:
			"play":
				ok = g.play(seat, int(a.hi), int(a.get("target", 0)), {"down": true} if bool(a.get("down", false)) else {})
				cur.plays[seat % 2] += 1
			"atk":
				ok = g.attack(seat, int(a.uid), int(a.get("target", 0)))
				cur.atks[seat % 2] += 1
			"flip":
				ok = g.flip(seat, int(a.uid))
			"charm":
				ok = g.charm(seat, int(a.get("n", 0)), int(a.get("uid", 0)), int(a.get("target", 0)), int(a.get("hi", -1)))
				cur["charm"] = seat
			"react":
				ok = g.react(seat, String(a.what), int(a.get("n", 0)), int(a.get("target", 0)))
			"pass":
				ok = g.pass_react(seat)
			"concede":
				ok = g.concede(seat, bool(a.get("on", true)))
				line = "%s 投了を%s" % [SEAT[seat], "申し出る" if bool(a.get("on", true)) else "取り消す"]
			"done", "undone":
				line = "%s %s" % [SEAT[seat], "終えた" if k == "done" else "やっぱり続ける"]
				cur.fin[seat % 2] = k == "done"
				if k == "done":
					cur.done[seat % 2] = snappedf((float(a.t) - began) / 1000.0, 0.1)
				else:
					cur["undone"] = int(cur.get("undone", 0)) + 1
			"end":
				g.end_turn()
		if not ok:
			gap.append("操作 %d（%s）が通らない" % [int(q), JSON.stringify(a)])
			break
		if k in ["play", "atk", "flip", "charm"]:
			if float(cur.first[seat % 2]) < 0.0:
				cur.first[seat % 2] = snappedf((float(a.t) - began) / 1000.0, 0.1)
			(cur.order as Array).append(seat % 2)
			var ev := _notes(g, g.events, false)
			for e in g.events:
				if String(e.t) == "link":
					cur["link"] = int(cur.get("link", 0)) + 1
			g.events.clear()
			line += ("　⇒ " + "・".join(ev)) if not ev.is_empty() else ""
			log.append({"t": float(a.t), "k": k, "seat": seat, "turn": int(cur.turn), "cid": String(a.get("cid", "")), "tcid": String(a.get("tcid", "")), "target": int(a.get("target", 0)), "text": line,
				"dl": [int(g.s.teams[0].life) - life0[0], int(g.s.teams[1].life) - life0[1]]})
		elif k in ["done", "undone", "concede"]:
			log.append({"t": float(a.t), "k": k, "seat": seat, "turn": int(cur.turn), "text": line})
		if line != "":
			o.append("  %s %s" % [_mmss(float(a.t)), line])
		if k == "end" or bool(g.s.over):
			if k != "end":
				_turn_close(g, cur, float(a.t), eye)
				if best != "":
					cur.alt["you"] = 100.0 if int(g.s.winner) == int(cur.team) else 0.0
			turns.append(cur)
			o.append("")
			began = float(a.t)
			head = true
		if bool(g.s.over):
			break
	var life := [int(g.s.teams[0].life), int(g.s.teams[1].life)]
	var en: Dictionary = m.end
	if not en.is_empty():
		if int(en.winner) != int(g.s.winner) or int(en.turns) != int(g.s.turn_no) or int(en.life[0]) != life[0] or int(en.life[1]) != life[1]:
			gap.append("終わりが違う：記録 勝ち%d・%d手番・%s ／ 打ち直し 勝ち%d・%d手番・%s" % [int(en.winner), int(en.turns), str(en.life), int(g.s.winner), int(g.s.turn_no), str(life)])
	o.append("== %s（%d手番）王 甲%d・乙%d ==%s" % ["決着なし" if int(g.s.winner) < 0 else TEAM[int(g.s.winner)] + "の勝ち", int(g.s.turn_no), life[0], life[1], "" if gap.is_empty() else "　ずれ：" + "／".join(gap)])
	o.append("")
	o.append("札の文")
	o.append_array(_glossary((d.decks as Array).map(func(x): return (x as Array).filter(func(c): return String(c) != Cards.COIN))))
	var nm := id.replace(":", "_")
	_store(out_to + "/" + nm + ".txt", "\n".join(o) + "\n")
	_store(out_to + "/" + nm + ".json", JSON.stringify({"id": id, "at": m.at, "pattern": String(d.pattern), "build": String(d.build), "game": int(d.game), "first": int(d.first), "winner": int(g.s.winner), "life": life,
		"limit": int(d.limit), "gap": gap, "turns": turns, "log": log, "cn": d.cn}) + "\n")
	print("REAL %s %s %d手番 甲%d・乙%d %s" % [id, String(d.pattern), int(g.s.turn_no), life[0], life[1], "ずれなし" if gap.is_empty() else "ずれ：" + "／".join(gap)])


## 同じ手番の頭から：2席を1つの頭で打つ形と、1席ずつ自分の札だけで打つ形。手番を終えた所の点と、2席ぶんの手順。
func _alts(g, team: int, bot: String, deals: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var out := {}
	var acts: Array = []
	var c = _by_bot(g, bot, [[team * 2, team * 2 + 1]], acts)
	out["team"] = snappedf(chance_after(c, team, deals), 0.1)
	out["win"] = bool(c.s.over) and int(c.s.winner) == team
	out["used"] = [0, 1].map(func(j): return acts.filter(func(x): return int(x.seat) % 2 == j).size())
	var keep := names.duplicate()
	out["line"] = plan_text(g, acts)
	names = keep
	var sum := 0.0
	out["solo_win"] = false
	for first in 2:
		var s = _by_bot(g, bot, [[team * 2 + first], [team * 2 + 1 - first]], [])
		sum += chance_after(s, team, deals)
		out["solo_win"] = bool(out.solo_win) or (bool(s.s.over) and int(s.s.winner) == team)
	out["solo"] = snappedf(sum / 2.0, 0.1)
	out["ms"] = Time.get_ticks_msec() - t0
	return out


## 相談の値打ちを、ボットどうしの試合で測る。
func _worth(what: String, bot: String, every: int, deals: int, sec: float, low := 0.0) -> void:
	var p := what.split(":")
	var r := p[2].split("-")
	var until := Time.get_ticks_msec() + int(sec * 1000.0)
	var rows: Array = []
	var games := 0
	var seen := 0
	for sd in range(int(r[0]), int(r[r.size() - 1]) + 1):
		if Time.get_ticks_msec() > until:
			break
		var over: Dictionary = Patterns.apply(p[0], p[1])
		var decks := decks_of(sd, p[1], over)
		if p[1] == "swap":
			var ts: Array = Series.pairings_two()[0].teams
			decks = [decks[ts[0][0]], decks[ts[0][1]], decks[ts[1][0]], decks[ts[1][1]]]
		var g = start_of({"pattern": p[0], "build": p[1], "rules": over, "battle_seed": sd + 7919, "decks": decks, "game": 1 if p[1] == "swap" else 0})
		names = {}
		games += 1
		while not bool(g.s.over) and int(g.s.turn_no) < 60:
			var t := int(g.s.turn_team)
			var eye = BotEye.of(Cards.pool_id())
			var now := _see(g, eye, t, t, true) if eye != null else 50.0
			seen += 1
			if int(g.s.turn_no) % maxi(1, every) == sd % maxi(1, every) and (low <= 0.0 or now < low):
				var alt := _alts(g, t, bot, deals)
				rows.append(alt)
				print("WORTH ", JSON.stringify({"box": p[0], "build": p[1], "seed": sd, "turn": int(g.s.turn_no), "now": now, "team": alt.team, "solo": alt.solo, "win": alt.win, "solo_win": alt.solo_win, "used": alt.used}))
			g.events.clear()
			run_turn(brain_of("yomi"), g, t)
	var n := maxi(1, rows.size())
	var wins := rows.filter(func(x): return bool(x.win))
	print("WORTHSUM %s:%s %d試合 %d手番　2人ぶん−別々 平均 %.1f点・5点以上 %d%%　勝てる手番 %d（2人の札でだけ勝てる %d）" % [p[0], p[1], games, rows.size(),
		rows.reduce(func(s, x): return s + float(x.team) - float(x.solo), 0.0) / n, 100 * rows.filter(func(x): return float(x.team) - float(x.solo) >= 5.0).size() / n,
		wins.size(), wins.filter(func(x): return not bool(x.solo_win)).size()])
	if low > 0.0:
		var back := rows.filter(func(x): return float(x.team) >= low).size()
		print("LOWSUM %s:%s %d試合　劣勢（見込み%d%%より下）%d手番／%d手番　最善で戻せた：2人なら %d（%d%%）・別々でも %d" % [p[0], p[1], games, int(low), rows.size(), seen, back, 100 * back / n,
			rows.filter(func(x): return float(x.solo) >= low).size()])


## 組（席の並び）ごとに、打つ手が無くなるまで打つ。手番は終えない。
func _by_bot(g, bot: String, groups: Array, acts: Array):
	var c = g.clone()
	c.log_on = false
	for seats in groups:
		var mind = brain_of(bot)
		for _i in 60:
			var x := pick(mind, c, seats)
			if x.is_empty() or not Bot.apply(c, x):
				break
			acts.append(x)
			Bot.settle(c)
			if bool(c.s.over):
				return c
	return c


## 手番の頭の数。p＝甲が勝つ見込み（%）
func _turn_of(g, began: float, eye) -> Dictionary:
	var t := int(g.s.turn_team)
	var c := {"turn": int(g.s.turn_no), "team": t, "t0": began, "mana": int(g.s.teams[t].mana_max), "life0": [int(g.s.teams[0].life), int(g.s.teams[1].life)],
		"hand0": [0, 0], "dead": [0, 0], "can": [0, 0], "plays": [0, 0], "atks": [0, 0], "done": [-1.0, -1.0], "fin": [false, false], "first": [-1.0, -1.0], "order": [], "b0": _side(g)}
	for j in 2:
		var seat := t * 2 + j
		var hand: Array = g.s.seats[seat].hand
		c.hand0[j] = hand.size()
		for hi in hand.size():
			if (g.play_targets(seat, hi) as Array).is_empty():
				c.dead[j] += 1      # いまのゴールドと盤では出せない札
			else:
				c.can[j] += 1
	if eye != null:
		c["p"] = _see(g, eye, 0, t, true)
	return c


## 手番の終わりの数（まだ end_turn の前）
func _turn_close(g, c: Dictionary, now: float, eye) -> void:
	var t := int(c.team)
	c["sec"] = snappedf((now - float(c.t0)) / 1000.0, 0.1)
	c["left"] = int(g.s.teams[t].mana)
	c["own_left"] = [int(g.s.seats[t * 2].get("pmana", 0)), int(g.s.seats[t * 2 + 1].get("pmana", 0))]
	c["hand1"] = [(g.s.seats[t * 2].hand as Array).size(), (g.s.seats[t * 2 + 1].hand as Array).size()]
	c["life1"] = [int(g.s.teams[0].life), int(g.s.teams[1].life)]
	c["b1"] = _side(g)
	c["timeup"] = not (bool(c.fin[0]) and bool(c.fin[1])) and not bool(g.s.over)      # 終えていない人がいるまま閉じた
	if eye != null and not bool(g.s.over):
		c["q"] = _see(g, eye, 0, t, false)


## 両チームの場 [[体数, 攻撃力の和, 体力の和], …]
static func _side(g) -> Array:
	return [0, 1].map(func(t):
		var b: Array = g.board(t)
		return [b.size(), b.reduce(func(s, u): return s + int(u.atk), 0), b.reduce(func(s, u): return s + int(u.hp), 0)])


## 「目」で見た、チーム who の勝つ見込み（%）。start＝手番の頭
static func _see(g, eye, who: int, turn_team: int, start: bool) -> float:
	var v := float(eye.value(g, turn_team, not start))
	return snappedf(100.0 / (1.0 + exp(-(v if turn_team == who else -v))), 0.1)
