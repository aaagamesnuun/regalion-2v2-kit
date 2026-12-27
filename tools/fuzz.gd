extends SceneTree
## でたらめ対戦：札をでたらめに使って、決まりが壊れないか・4人の画面が食い違わないかを調べる（画面なし）。
## オンラインは4つの画面がそれぞれ同じ計算をする（game.gd の setup の perm）。ここでは1試合を4つの画面の並びで同時に進め、
## 1手ごとに、席を共通の並びに直した盤が4つとも同じかを見る。
##   gk sim run --config tools/fuzz.json --seeds 200                      全部のパターン
##   gk sim run --config tools/fuzz.json --seeds 2000 --set pattern=night_c --pcs all
##   godot --headless --path . --script res://tools/fuzz.gd -- --pattern=night_c --seed-from=17 --seed-count=1 --log   1試合を手ごとに書き出す
##   …  --charm=1      4人にチャームを持たせる（charm.gd。1＝2つ持ち・3＝相方チャーム）
##   godot --headless --path . --script res://tools/fuzz.gd -- --cover=qa/sim/<記録>   その記録で、まだ一度も使われていない札・動いていない効果
## 見ている物（1つでも外れたら、その種は ok:false と理由・何手目か・直前の手）：
##   画面の食い違い（盤と、画面に流れる出来事）／出せると言った手が通らない／写し（clone）で試した結果と本番の違い／スクリプトの誤り／
##   手札・場・マナの上限と下限／倒れたはずの駒が残る／ライフ 0 で終わらない／終わらない試合
## 広く当てるために、種ごとに変える物：部屋の「ルールのつまみ」（自分のマナ・ライフ・引き方。knobs=0 で止める）／
##   山（3回に1回は、数種類の札だけの濃い山。同じ仕掛けが重なる場面が増える）／2回に1回はマナもライフも多い長い試合／
##   4回に1回ずつ、手札の上限・場の上限が低い試合（上限のところの誤りに当たりやすくする）
## 見つける力の確かめ方と、これまでに見つけた物：docs/TESTING.md

const Game = preload("res://src/tag/game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const Swap = preload("res://src/tag/swap.gd")
const RoomOpts = preload("res://src/tag/room_opts.gd")
const Charm = preload("res://src/tag/charm.gd")
const TURNS := 120
const SEATS := ["seat", "owner", "of", "from", "crown", "last", "by"] # 値が席の番号のキー
const TEAMS := ["team", "turn_team", "first", "winner"]        # 値がチームの番号のキー


class Errors extends Logger:
	var n := 0
	var first := ""
	var skip: Array = []      # この言葉を含む知らせは数えない

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor: bool, type: int, _bt: Array) -> void:
		if type == ERROR_TYPE_WARNING or skip.any(func(w): return (rationale + code).contains(w)):
			return
		n += 1
		if first == "":
			first = "%s:%d %s %s" % [file.get_file(), line, function, rationale if rationale != "" else code]


## 動いた効果を控える見張り（4つの画面のうち1つに使う）。効果は中身で見分ける。
class Watched extends "res://src/tag/game.gd":
	static var ran := {}

	func _run(ops: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary = {}) -> void:
		ran[ops.hash()] = true
		super(ops, seat, self_uid, picked, play_fx)


var errors := Errors.new()
var log_acts := false


func _init() -> void:
	OS.add_logger(errors)
	var a := {"pattern": "v040", "build": "any", "mix": 50, "net": 1, "knobs": 1, "charm": 0}
	var from := 1
	var count := 20
	for arg in OS.get_cmdline_user_args():
		if arg == "--log":
			log_acts = true
			continue
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"cover":
				_cover(kv[1])
				quit(0)
				return
			"seed-from": from = int(kv[1])
			"seed-count": count = int(kv[1])
			"params":
				var p = JSON.parse_string(kv[1])
				if p is Dictionary:
					a.merge(p, true)
			_: a[kv[0]] = kv[1]
	if not Patterns.ids().has(String(a.pattern)):
		printerr("FUZZ: unknown pattern ", a.pattern)
		quit(1)
		return
	for i in count:
		var r := one(from + i, a)
		r["seed"] = from + i
		print("GKSIM " + JSON.stringify(r))
	quit(0)


## 1試合。戻り値は GKSIM の1行（ok:false なら error に理由）。
func one(sd: int, a: Dictionary) -> Dictionary:
	errors.n = 0
	errors.first = ""
	var over: Dictionary = Patterns.apply(String(a.pattern), String(a.build))
	var rng := RandomNumberGenerator.new()
	rng.seed = sd * 7919 + 11
	# 半分の試合は、マナもライフも多い長い試合にする（重い札と、札どうしの重なりまで届くように）
	if String(a.build) == "any" and sd % 2 == 1:
		over = over.duplicate()
		over["life"] = 60
		over["mana_first"] = 5
	if int(a.knobs) == 1:
		var opts := {}
		for d in RoomOpts.LIST:
			if bool(d.game) and String(d.id) != "colors" and rng.randi_range(0, 1) == 1:
				opts[d.id] = d.vals[rng.randi_range(0, (d.vals as Array).size() - 1)]
		var ro: Dictionary = RoomOpts.rules_over(opts)
		if over.has("life") and int(over.life) == 60:
			ro.erase("life")
		over = over.duplicate()
		over.merge(ro, true)
		# 上限に当たる場面を増やす：4回に1回ずつ、手札の上限・場の上限を低くする
		if rng.randi_range(0, 3) == 0:
			over["hand_max"] = rng.randi_range(4, 6)
		if rng.randi_range(0, 3) == 0:
			over["board_max"] = rng.randi_range(2, 5)
	var decks := _decks(sd, String(a.build), rng, over)
	var charms: Array = []      # charm=1：4人に、でたらめなチャームを2つずつ
	if int(a.charm) == 1:
		for _p in 4:
			charms.append([String(Charm.FIRST[rng.randi_range(0, 5)]), "m_" + String(Charm.FIRST[rng.randi_range(0, 5)])])
	elif int(a.charm) == Charm.MATE:      # charm=3：相方チャームを1つずつ（12種類のうち4つ）
		var six: Array = Charm.DECKS.duplicate()
		for _p in 4:
			charms.append(["m_" + String(six.pop_at(rng.randi_range(0, six.size() - 1)))])
	var screens: Array = []
	Watched.ran = {}
	for me in (4 if int(a.net) == 1 else 1):
		var g: Game = Watched.new() if me == 0 else Game.new()
		var perm: Array = []
		var mine: Array = []
		for c in 4:
			perm.append(_loc(me, c))
			mine.append(decks[_glob(me, c)])
		if not charms.is_empty():      # 山と同じで、この画面の席の順に並べて渡す
			over = over.duplicate()
			over["charm"] = range(4).map(func(l): return charms[_glob(me, l)])
		g.setup(sd, mine, over, perm)
		g.s["series_game"] = 1 + (sd / 2) % 2      # 二戦の箱：1戦目と2戦目で働く行が変わる
		screens.append(g)
	var g0: Game = screens[0]
	var steps := 0
	var last := {}
	var cards := {}
	var acts := 0
	var why := _same(screens)
	while why == "" and not bool(g0.s.over) and int(g0.s.turn_no) < TURNS and steps < 4000:
		steps += 1
		var act := _choose(g0, rng, int(a.mix))
		last = act
		if String(act.k) == "play":
			cards[String(act.cid)] = true
		if log_acts:
			print(steps, " T", g0.s.turn_no, " ", JSON.stringify(act))
		var turn_of := steps % screens.size()      # 写しの確かめは、1手ごとに画面を替える
		var copy = screens[turn_of].clone()
		var ok_copy := _do(copy, _there(act, turn_of))
		for me in screens.size():
			var g: Game = screens[me]
			g.events.clear()
			var ok := _do(g, _there(act, me))
			if String(act.k) != "end" and not ok:
				why = "出せるはずの手が通らない（画面%d）" % me
				break
		if why == "" and ((not ok_copy and String(act.k) != "end") or _dump(copy, turn_of) != _dump(screens[turn_of], turn_of)):
			why = "写しで試した結果と本番が違う"
		if why == "":
			why = _same(screens)
		if why == "":
			why = _same_events(screens)
		if why == "":
			why = _broken(g0)
		if why == "" and errors.n > 0:
			why = "スクリプトの誤り"
		acts += int(String(act.k) != "end")
	if why == "" and errors.n > 0:
		why = "スクリプトの誤り"
	if why == "" and not bool(g0.s.over):
		why = "終わらない（%d 手番）" % int(g0.s.turn_no)
	if why != "":
		return {"ok": false, "error": "%s ｜ %s %s" % [why, String(last.get("k", "")), String(last.get("cid", _cid_of(g0, last)))],
			"at": steps, "act": last, "detail": errors.first}
	return {"metrics": {"turns": int(g0.s.turn_no), "acts": acts, "cards": cards.size()},
		"raw": {"end": _dump(g0, 0).hash(), "cast": " ".join(cards.keys()), "ran": Watched.ran.keys()}}


func _cid_of(g: Game, act: Dictionary) -> String:
	return String(g.find_unit(int(act.get("uid", 0))).get("cid", "")) if act.has("uid") else ""


## でたらめな手。mix %はいまのボットの手（盤が育つように）、ほかは出来る手からくじ引き。
func _choose(g: Game, rng: RandomNumberGenerator, mix: int) -> Dictionary:
	if g.s.has("pend"):
		var asked: Array = g.s.pend.asks.keys().filter(func(i): return not bool(g.s.pend.said[i]))
		var seat := int(asked[rng.randi_range(0, asked.size() - 1)])
		if rng.randi_range(0, 99) < mix:
			var b := Bot.answer(g, seat)
			b["k"] = "pass" if b.is_empty() else "react"
			b["seat"] = seat
			return b
		var opts: Array = g.asks_for(seat)
		if opts.is_empty() or rng.randi_range(0, 99) < 35:
			return {"k": "pass", "seat": seat}
		var o: Dictionary = opts[rng.randi_range(0, opts.size() - 1)]
		if String(o.what) == "steal":
			return {"k": "react", "seat": seat, "what": "steal"}
		var ts: Array = g.trap_targets(seat, int(o.n))
		if ts.is_empty():
			return {"k": "pass", "seat": seat}
		return {"k": "react", "seat": seat, "what": "trap", "n": int(o.n), "target": int(ts[rng.randi_range(0, ts.size() - 1)])}
	var t := int(g.s.turn_team)
	if rng.randi_range(0, 99) < mix:
		var b := Bot.best(g, [t * 2, t * 2 + 1])
		if b.is_empty():
			return {"k": "end"}
		b.erase("gain")
		return b
	var list: Array = Bot.actions(g, t * 2) + Bot.actions(g, t * 2 + 1)
	if list.is_empty() or rng.randi_range(0, 99) < 8:
		return {"k": "end"}
	return list[rng.randi_range(0, list.size() - 1)]


func _do(g: Game, act: Dictionary) -> bool:
	if String(act.k) == "end":
		g.end_turn()
		return true
	return Bot.apply(g, act)


# ---------------------------------------------------------------- 4つの画面（table.gd の _loc・_flip_t と同じ決まり）
static func _loc(me: int, c: int) -> int:
	if c == me:
		return 0
	if c == (me ^ 1):
		return 1
	return 2 + (c & 1)


static func _there(act: Dictionary, me: int) -> Dictionary:
	var out := act.duplicate()
	if out.has("seat"):
		out["seat"] = _loc(me, int(out.seat))
	if out.has("target") and int(out.target) < 0 and me >= 2:
		out["target"] = -3 - int(out.target)
	return out


## 4つの画面の盤が、共通の並びに直して同じか（違えば、どこが違うか）。
func _same(screens: Array) -> String:
	if screens.size() < 2:
		return ""
	var base := _dump(screens[0], 0)
	for me in range(1, screens.size()):
		var d := _dump(screens[me], me)
		if d != base:
			var i := 0
			while i < mini(d.length(), base.length()) and d[i] == base[i]:
				i += 1
			return "画面の食い違い（席%d の画面。…%s ≠ …%s）" % [me, base.substr(maxi(0, i - 30), 60), d.substr(maxi(0, i - 30), 60)]
	return ""


## 4つの画面に流れた出来事（演出・記録・覗いた札が読む）が、共通の並びに直して同じか。
func _same_events(screens: Array) -> String:
	if screens.size() < 2:
		return ""
	var base: Array = screens[0].events.map(func(e): return JSON.stringify(_common(e, 0), "", true))
	for me in range(1, screens.size()):
		var got: Array = screens[me].events.map(func(e): return JSON.stringify(_common(e, me), "", true))
		for i in maxi(base.size(), got.size()):
			var x := String(base[i]) if i < base.size() else "（なし）"
			var y := String(got[i]) if i < got.size() else "（なし）"
			if x != y:
				return "出来事の食い違い（席%d の画面。%s ≠ %s）" % [me, x.left(150), y.left(150)]
	return ""


## 盤の全部を、共通の席の並びの文字にする。
func _dump(g, me: int) -> String:
	var s: Dictionary = g.s
	var out := {}
	for k in s:
		match String(k):
			"seats": out[k] = range(4).map(func(c): return _common(s.seats[_loc(me, c)], me))
			"teams", "traps": out[k] = range(2).map(func(t): return _common(s[k][t ^ (1 if me >= 2 else 0)], me))
			_: out[k] = _common(s[k], me, String(k))
	return JSON.stringify(out, "", true)


## 席・チーム・王の番号を、共通の並びに直す（キーの名前で見分ける）。
func _common(v, me: int, key: String = ""):
	if v is Dictionary:
		if key == "paid":      # 払ったマナの内訳（gift・own・team は量で、番号ではない）
			return v
		var d := {}
		var uid_key: String = {"kwfx": "from", "burn": "from", "eat": "by"}.get(str(v.get("t", "")), "")      # この出来事では、席でなく駒の番号のキー
		for k in v:
			if uid_key != "" and str(k) == uid_key:
				d[uid_key] = v[k]
				continue
			var nk = k
			if key in ["asks", "said"]:
				nk = _glob(me, int(k))
			d[str(nk)] = _common(v[k], me, str(k) if not key in ["asks", "said"] else "")
		return d
	if v is Array:
		if key == "grave":      # 倒れた駒の控え "席,コスト,攻撃力,札"
			return v.map(func(x): return str(_glob(me, int(String(x).get_slice(",", 0)))) + String(x).substr(1))
		if key == "seats" and v.all(func(x): return x is int):      # 出来事の「聞かれた席」の一覧
			var who: Array = v.map(func(x): return _glob(me, x))
			who.sort()
			return who
		return v.map(func(x): return _common(x, me))
	if v is int:
		if key in SEATS:
			return _glob(me, v) if v >= 0 else v
		if key.begins_with("hit_"):      # 挟撃の覚え：席ごとに1ビット
			var bits := 0
			for l in 4:
				bits |= ((v >> l) & 1) << _glob(me, l)
			return bits
		if key in TEAMS:
			return v ^ (1 if me >= 2 else 0) if v >= 0 else v
		if key == "target" and v < 0 and me >= 2:
			return -3 - v
	return v


static func _glob(me: int, l: int) -> int:
	for c in 4:
		if _loc(me, c) == l:
			return c
	return l


# ---------------------------------------------------------------- いつでも成り立つはずの事
func _broken(g: Game) -> String:
	var seen := {}
	for t in 2:
		var tm: Dictionary = g.s.teams[t]
		if int(tm.mana) < 0:
			return "ゴールドが 0 より少ない"
		if (tm.board as Array).size() > int(g.cfg.board_max):
			return "場が %d 体（上限 %d）" % [(tm.board as Array).size(), int(g.cfg.board_max)]
		if int(tm.life) <= 0 and not bool(g.s.over) and not g.s.has("pend"):
			return "王のライフが 0 なのに終わっていない"
		for u in tm.board:
			if seen.has(int(u.uid)):
				return "同じ番号の駒が2体"
			seen[int(u.uid)] = true
			if int(u.hp) <= 0 and not g.s.has("pend") and not bool(g.s.over):
				return "体力 0 の駒が場に残っている %s" % String(u.cid)
			if int(u.atk) < 0:
				return "攻撃力が 0 より少ない %s" % String(u.cid)
			if int(u.hp) > int(u.max_hp):
				return "体力が上限を超えている %s" % String(u.cid)
			if Game.team_of(int(u.owner)) != t:
				return "持ち主のチームと場が違う %s" % String(u.cid)
	for i in 4:
		var st: Dictionary = g.s.seats[i]
		if (st.hand as Array).size() > int(g.cfg.hand_max):
			return "手札が %d 枚（上限 %d）" % [(st.hand as Array).size(), int(g.cfg.hand_max)]
		if int(st.get("pmana", 0)) < 0 or int(st.get("gift", 0)) < 0:
			return "自分のゴールドが 0 より少ない"
		for cid in st.hand:
			if Cards.get_card(String(cid)).is_empty():
				return "知らない札が手札にある %s" % String(cid)
	return ""


# ---------------------------------------------------------------- 山
## build＝any：箱の札からくじ引きの20枚（色のある箱は人ごとに2色）。どの札も同じくらい出てくる。preset・swap は遊ぶときと同じ山。
func _decks(sd: int, build: String, rng: RandomNumberGenerator, over: Dictionary) -> Array:
	match build:
		"preset":
			var ps := Cards.presets()
			return range(4).map(func(c): return Cards.deck(String(ps[(c % 2) % ps.size()])))
		"swap":
			return Swap.quick_swap(sd, {"bot_trade": true, "colors": int(over.get("colors", 0))})
	var box: Array = Cards.box()
	var cols := {}
	for id in box:
		cols[Cards.color(String(id))] = true
	cols.erase("")
	var names: Array = cols.keys()
	names.sort()
	var out: Array = []
	var few: Array = []      # 濃い山：4人とも、この数種類の札だけで組む
	if sd % 3 == 0:
		for _k in rng.randi_range(4, 9):
			few.append(String(box[rng.randi_range(0, box.size() - 1)]))
	for _p in 4:
		var able: Array = box.duplicate()
		if names.size() >= 3:
			var x := rng.randi_range(0, names.size() - 1)
			var y := (x + rng.randi_range(1, names.size() - 1)) % names.size()
			able = box.filter(func(id): return Cards.color(String(id)) in ["", names[x], names[y]])
		var d: Array = []
		if few.is_empty():
			while d.size() < 20 and not able.is_empty():
				d.append(String(able.pop_at(rng.randi_range(0, able.size() - 1))))
		else:
			while d.size() < 20:
				d.append(String(few[rng.randi_range(0, few.size() - 1)]))
		out.append(d)
	return out


# ---------------------------------------------------------------- どこまで確かめたか（使われた札・動いた効果）
## 記録（gk sim run --config tools/fuzz.json の結果のフォルダ）を読み、箱ごとに、使われた札・動いた効果の数と、まだの物を出す。
func _cover(dir: String) -> void:
	var by := {}      # パターン → {n, cast: {札: 試合数}, ran: {効果: 試合数}}
	var f := FileAccess.open(dir.path_join("trials.jsonl"), FileAccess.READ)
	while f != null and not f.eof_reached():
		var line := f.get_line()
		var r = JSON.parse_string(line) if line != "" else null
		if not (r is Dictionary) or not bool(r.ok) or not r.has("raw") or not (r.raw as Dictionary).has("cast"):
			continue
		var pat := ""
		for kv in String(r.cond).split(","):
			if kv.begins_with("pattern="):
				pat = kv.substr(8)
		if not by.has(pat):
			by[pat] = {"n": 0, "cast": {}, "ran": {}}
		by[pat].n += 1
		for id in String(r.raw.cast).split(" ", false):
			by[pat].cast[id] = int(by[pat].cast.get(id, 0)) + 1
		for h in r.raw.ran:
			by[pat].ran[int(h)] = int(by[pat].ran.get(int(h), 0)) + 1
	for pat in by:
		Patterns.apply(pat)
		var b: Dictionary = by[pat]
		var box: Array = Cards.box()
		var no_card: Array = box.filter(func(id): return not b.cast.has(String(id)))
		var least := 1 << 30
		for id in box:
			least = mini(least, int(b.cast.get(String(id), 0)))
		var total := 0
		var no_eff: Array = []
		for id in box:
			var c: Dictionary = Cards.get_card(String(id))
			for k in c:
				for ops in _ops_in(c[k]):
					total += 1
					if not b.ran.has(int((ops as Array).hash())):
						no_eff.append("%s《%s》%s %s" % [id, c.name, k, JSON.stringify(ops)])
		print("COVER %s 試合 %d ｜ 使われた札 %d/%d（いちばん少ない札で %d 試合） ｜ 動いた効果 %d/%d" % [pat, b.n, box.size() - no_card.size(), box.size(), least, total - no_eff.size(), total])
		if not no_card.is_empty():
			print("  使われていない札：", " ".join(no_card.map(func(id): return "%s《%s》" % [id, Cards.get_card(String(id)).name])))
		for e in no_eff:
			print("  動いていない効果：", e)


## 札のデータの中の「効果の並び」（[["dmg", …], …]）。中に入れ子になっている並びも。
static func _ops_in(v) -> Array:
	var out: Array = []
	if v is Array and not (v as Array).is_empty():
		if (v as Array).all(func(x): return x is Array and not (x as Array).is_empty() and x[0] is String):
			out.append(v)
		for x in v:
			out.append_array(_ops_in(x))
	return out
