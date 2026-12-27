extends RefCounted
## バランス調整のための試合の芯（画面なし・標準出力なし）。口は play.gd（Godot）と play.mjs（Node。tools/gd2js がこのファイルごと変換する）。
## tools/bench.gd と同じ種なら同じ山・同じ試合（構築の種＝seed、対戦の種＝seed＋7919、二番勝負の2戦目はさらに＋31）。
## ちがい：①引いた順まで書いた記録を返す ②札の数字を差し替えた試合を、同じ種・同じ引き順で続けて打つ（元の .gd は変えない）。
## 変更の書き方は tools/balance/lib/patch.mjs と同じ： nk025.cost=2/nk025.link.0.2=1/rule.coins=1
## 札の強さの本命は「1枠だけの入れ替え」（nk025.as=nk031|nk044）：山の1枠を同じコスト帯のふつうの札に替えて、同じ種で打ち直した差。

const Game = preload("res://src/tag/game.gd")
const Rec = preload("res://tools/balance/rec_game.gd")
const Bot = preload("res://src/tag/bot.gd")
const Cards = preload("res://src/tag/cards.gd")
const Build = preload("res://src/tag/build.gd")
const Series = preload("res://src/tag/series.gd")
const Swap = preload("res://src/tag/swap.gd")
const Patterns = preload("res://src/tag/patterns.gd")
const NightBot = preload("res://src/tag/ext/night_bot.gd")

const BATTLE_SEED_OFFSET := 7919
const ROUND_SEED_STEP := 31
const GUARD := 200
## 札の辞書のうち、_add が自分で作るキー（写しを作るときに渡さない）
const MADE := ["id", "name", "ink", "kind", "cost", "atk", "hp", "kw", "text", "token", "plus", "base", "trigs", "down_ok", "ride_ok", "room_ok", "inline_conds", "play_context"]

const BUILDS := ["preset", "swap", "sealed", "draft", "round", "taba", "lot"]      # 山の作り方。ここに無い名前は止める（build.gd は、知らない名前を黙ってシールドにする）

const ARGS := ["pattern", "build", "brains", "mode", "tries", "mix", "patch", "focus", "deep", "seconds"]      # 口の引数。ほかに書けるのは、ルールの名前（Game.CFG）だけ

static var _made: Dictionary = {}      # 変更の文字列 → {札: 写しの id}
static var minds: Dictionary = {}      # ボットの名前 → スクリプト（src/tag/bot_<名前>.gd）
static var why := ""                   # 直前の種が回せなかったわけ


# ---------------------------------------------------------------- 変更
## "nk025.cost=2/rule.coins=1" → {"cards": {"nk025": [[["cost"], 2]]}, "rules": {"coins": 1}}
static func parse(text: String) -> Dictionary:
	var out := {"cards": {}, "rules": {}}
	for part in text.split("/", false):
		var eq := part.find("=")
		var dot := part.find(".")
		if eq < 0 or dot < 0 or dot > eq:
			return {}
		var id := part.substr(0, dot)
		var path: Array = []
		for k in part.substr(dot + 1, eq - dot - 1).split("."):
			path.append(int(k) if k.is_valid_int() else k)
		var raw := part.substr(eq + 1)
		var value = raw
		if path.size() == 1 and ["kw", "as"].has(String(path[0])):
			value = Array(raw.split("|", false))
			if String(path[0]) == "as":
				out["as"] = true
		elif raw.is_valid_int():
			value = int(raw)
		elif raw.is_valid_float():
			value = float(raw)
		if id == "rule":
			out.rules[String(path[0])] = value
		else:
			if not out.cards.has(id):
				out.cards[id] = []
			out.cards[id].append([path, value])
	return out


## 札の辞書の中に、その場所があるか
static func _has(c: Dictionary, path: Array) -> bool:
	var o = c
	for k in path:
		if o is Dictionary:
			if not o.has(k):
				return false
		elif not (o is Array) or not String(str(k)).is_valid_int() or int(k) >= o.size():
			return false
		o = o[k]
	return true


## 引数の名前・変更・必ず入れる札に、間違いがないか。空なら良い（黙って飛ばすと、違う物を測ったことに気づけない）
static func wrong_of(a: Dictionary, tries: Array, mix: Array, focus: Array) -> String:
	for k in a:
		if not ARGS.has(String(k)) and not Game.CFG.has(String(k)):
			return "知らない引数です：%s" % k
	for id in focus:
		if Cards.get_card(String(id)).is_empty():
			return "札がありません：%s" % id
	var list: Array = tries.map(func(t): return String(side_of(String(t)).p))
	list.append_array(mix)
	if String(a.get("patch", "")) != "":
		list.append(String(a.patch))
	for t in list:
		var p := parse(String(t))
		if p.is_empty() or ((p.cards as Dictionary).is_empty() and (p.rules as Dictionary).is_empty()):
			return "変更の書き方が読めません：%s" % t
		for k in p.rules:
			if not Game.CFG.has(String(k)):
				return "ルールの名前がありません：%s" % k
		for cid in p.cards:
			var c: Dictionary = Cards.get_card(String(cid))
			if c.is_empty():
				return "札がありません：%s" % cid
			for ch in p.cards[cid]:
				if not p.has("as") and not _has(c, ch[0]):
					return "《%s》に、その場所はありません：%s" % [c.name, t]
	return ""


## 札の写しを1枚作って、id「new_id」で箱に足す（new_id が元と同じなら、その場で入れ替わる）。
static func remake(cid: String, changes: Array, new_id: String) -> bool:
	var src: Dictionary = Cards.get_card(cid)
	if src.is_empty():
		return false
	var c: Dictionary = src.duplicate(true)
	for ch in changes:
		var path: Array = ch[0]
		if not _has(c, path):
			return false
		var o = c
		for i in path.size() - 1:
			o = o[path[i]]
		o[path[path.size() - 1]] = ch[1]
	var fx := {}
	for k in c:
		if not MADE.has(String(k)):
			fx[k] = c[k]
	if bool(c.token):
		fx["token"] = true
	var kw: Array = (c.kw as Array).map(func(k): return String(k))
	Cards._add(new_id, String(c.name), String(c.ink), String(c.kind), int(c.cost), int(c.atk), int(c.hp), kw, String(c.text), fx)
	return true


## 片方の席だけに使う写し（id は「元の id~番号」）。色と点は元の札から引き継ぐ。
static func variants(text: String) -> Dictionary:
	if _made.has(text):
		return _made[text]
	var p := parse(text)
	if p.is_empty():
		return {}
	var out := {}
	for cid in p.cards:
		var vid := "%s~%d" % [cid, _made.size() + 1]
		if not remake(String(cid), p.cards[cid], vid):
			return {}
		Cards._color[vid] = Cards.color(String(cid))
		Cards._rate[vid] = Cards.rate(String(cid)) + Cards._rate_calc(vid) - Cards._rate_calc(String(cid))
		out[cid] = vid
	_made[text] = out
	return out


## 箱の札をその場で書き換える（両方のチームに効く）。戻すための控えを返す。
## 組むボットが見る点は、測った点（箱の RATE）に、文から計算した点の動いたぶんを足す。
static func patch_on(cards: Dictionary) -> Dictionary:
	var keep := {}
	for k in cards:
		var cid := String(k)
		var was := Cards.rate(cid) - Cards._rate_calc(cid)
		keep[cid] = Cards.get_card(cid)
		_forget(cid)
		remake(cid, cards[cid], cid)
		Cards._rate[cid] = was + Cards._rate_calc(cid)
		Cards._rate[cid + "+"] = was + Cards._rate_calc(cid + "+")
	return keep


static func patch_off(keep: Dictionary) -> void:
	for cid in keep:
		_forget(String(cid))
		Cards._all[cid] = keep[cid]


## 札ごとの控えを捨てる（箔つきも）。札の id ごとに static で覚える物が増えたら、ここへ足す
static func _forget(cid: String) -> void:
	NightBot._aura.clear()
	for k in Cards._all.keys():
		if String(k).begins_with(cid + "+"):
			Cards._all.erase(k)
	for k in Cards._rate.keys():
		if String(k) == cid or String(k).begins_with(cid + "+"):
			Cards._rate.erase(k)


static func swap_in(cid: String, map: Dictionary) -> String:
	var base := Cards.base_of(cid)
	return String(map[base]) + cid.substr(base.length()) if map.has(base) else cid


## 1枠だけの入れ替えの相手：渡された札のうち、その山に入れてよい物から、種で決まる1枚。無ければ空。
## 用意された山（fixed）なら、同じ山にある札から（その札が1枚ふえる）。そうでなければ、まだ山に無くて色の合う札から
static func mate_of(cid: String, list: Array, deck: Array, sd: int, fixed: bool) -> String:
	var cols := Cards.colors_in(deck)
	for want in [fixed, not fixed]:
		var ok: Array = []
		for x in list:
			var id := String(x)
			var inside: bool = deck.any(func(y): return Cards.base_of(String(y)) == id)
			var fits: bool = inside or Cards.color_limit <= 0 or Cards.color(id) == "" or cols.has(Cards.color(id))
			if id != cid and inside == want and fits and not Cards.get_card(id).is_empty():
				ok.append(id)
		if not ok.is_empty():
			return String(ok[(sd >> 2) % ok.size()])
	return ""


# ---------------------------------------------------------------- 山
## 山の作り方。lot＝くじ引きの山（どの札も同じくらい出る。色の決まりがある卓なら、その数だけ色を選ぶ）。
static func decks_of(sd: int, build: String, over: Dictionary) -> Array:
	match build:
		"preset":
			var ps := Cards.presets()
			return [0, 1, 2, 3].map(func(c): return Cards.deck(String(ps[(c % 2) % ps.size()])))
		"swap":
			return Swap.quick_swap(sd, {"bot_trade": true, "colors": Build.colors_of("swap", over)})
		"lot":
			var rng := RandomNumberGenerator.new()
			rng.seed = sd * 7919 + 17
			return [0, 1, 2, 3].map(func(_p): return lot_deck(rng, int(over.get("colors", 0))))
		"sealed":
			if Cards.flag("blood_rules"):      # 束の無い箱のシールド（ここから下は tools/sim.gd と同じ組み方）
				return Swap.quick_swap(sd, {"bot_trade": false})
		"taba":
			return Build.quick(sd, "sealed", {"themed": true})
		"round":
			return Build.quick(sd, "solo")
	return Build.quick(sd, build, {"colors": Build.colors_of(build, over)})


static func band_of(cid: String) -> int:
	var cost := int(Cards.get_card(cid).cost)
	return 0 if cost <= 1 else (1 if cost <= 4 else 2)


static func lot_deck(rng: RandomNumberGenerator, cap: int) -> Array:
	var cols := {}
	if cap > 0:
		var all := ["r", "u", "g", "p", "y"]
		while cols.size() < mini(cap, 5):
			cols[all[rng.randi_range(0, 4)]] = true
	var bands := [[], [], []]
	for id in Cards.box():
		var c := Cards.color(String(id))
		if cap <= 0 or c == "" or cols.has(c):
			bands[band_of(String(id))].append(String(id))
	var want: Array = Cards.bot_curve()
	var out: Array = []
	for b in 3:
		for _k in int(want[b]):
			if not (bands[b] as Array).is_empty():
				out.append((bands[b] as Array).pop_at(rng.randi_range(0, (bands[b] as Array).size() - 1)))
	var rest: Array = bands[0] + bands[1] + bands[2]      # 札の少ない箱：足りないぶんは、ほかのコスト帯から
	while out.size() < Cards.DECK_SIZE and not rest.is_empty():
		out.append(rest.pop_at(rng.randi_range(0, rest.size() - 1)))
	return out


## 調べたい札が誰の山にも無ければ、同じコスト帯で色の合う札1枚と入れ替える（席は種ごとに回す）。
static func put_focus(decks: Array, ids: Array, sd: int, cap: int) -> void:
	for n in ids.size():
		var cid := String(ids[n])
		if Cards.get_card(cid).is_empty() or decks.any(func(d): return (d as Array).any(func(x): return Cards.base_of(String(x)) == cid)):
			continue
		var best := -1
		var seat := -1
		for turn in 4:
			var i := (sd + n + turn) % 4
			var deck: Array = decks[i]
			var cols := Cards.colors_in(deck)
			var col := Cards.color(cid)
			if cap > 0 and col != "" and not cols.has(col) and cols.size() >= cap:
				continue
			for k in deck.size():
				var at := (k + sd) % deck.size()
				if band_of(String(deck[at])) == band_of(cid) and not ids.has(Cards.base_of(String(deck[at]))):
					best = at
					seat = i
					break
			if best >= 0:
				break
		if best >= 0:
			decks[seat][best] = cid


# ---------------------------------------------------------------- 試合
## ボット："old" はいつものボット（null を返す）。ほかは口（play.gd・play.mjs）が minds に名前で入れておく。
static func brain(name: String):
	return minds[name].new() if minds.has(name) else null


static func has_brain(name: String) -> bool:
	return name == "old" or minds.has(name)


## 手番の中身だけ動かす（手番の終わりは呼ばない＝写しを取れるように）。after＝1手ごとに呼ぶ控え（無ければ省く）
static func act_turn(g, mind, after = null) -> void:
	var team := int(g.s.turn_team)
	var seats := [team * 2, team * 2 + 1]
	if mind != null:
		mind.forget()
	for _n in 60:
		var act: Dictionary = mind.best(g, seats) if mind != null else Bot.best(g, seats)
		if act.is_empty() or not Bot.apply(g, act):
			break
		Bot.settle(g)
		if after != null:
			after.call()


## 最後まで打つ。先に end_turn を呼ぶなら go＝true（手番の終わりの写しから続けるとき）
static func finish(g, brains: Array, go: bool) -> Dictionary:
	var pair := [brain(String(brains[0])), brain(String(brains[1]))]
	if go:
		g.end_turn()
	var guard := 0
	while not bool(g.s.over) and guard < GUARD:
		guard += 1
		act_turn(g, pair[int(g.s.turn_team)])
		if not bool(g.s.over):
			g.end_turn()
	return result(g)


## w は生の勝敗（両方の王が同時に倒れたら -1）。二番勝負では、そのとき卓が勝ちにするチームを win に添える
static func result(g) -> Dictionary:
	var w := int(g.s.winner)
	var out := {"w": w, "t": int(g.s.turn_no) if bool(g.s.over) else 0, "fat": int(g.s.seats.any(func(st): return int(st.fatigue) > 0)),
		"life": int(g.s.teams[w].life) if w >= 0 else 0}
	if w < 0 and bool(g.s.over) and int(g.s.get("series_game", 0)) > 0:
		out["win"] = Series.two_winner(w, int(g.s.turn_team))
	return out


static func start(sd: int, decks: Array, over: Dictionary, series_game: int, names: Array):
	var g = Rec.new()
	g.setup(sd, decks, over)
	g.s["series_game"] = series_game
	for i in 4:      # 用意された山は中身が公開。相手の手札を想定するボットのために名前を残す
		if String(names[i]) != "":
			g.s.seats[i]["deck_id"] = String(names[i])
	return g


## 差し替える札が、だれかの山の上から deep 枚までにあるか（無ければ、その試合ではまず引かれない）
static func in_reach(g, ids: Dictionary, deep: int) -> bool:
	for l in g.lots:
		if ids.has(Cards.base_of(String(l[2]))):
			return true
	for i in 4:
		var deck: Array = g.s.seats[i].deck
		for n in mini(deck.size(), deep - (g.s.seats[i].hand as Array).size()):
			if ids.has(Cards.base_of(String(deck[deck.size() - 1 - n]))):
				return true
	return false


## 1試合を記録にする。tries＝差し替えの一覧（[{"p": 変更, "side": "seat"|"team"|"both"}…]）
static func play(sd: int, decks: Array, over: Dictionary, series_game: int, brains: Array, names: Array, tries: Array, deep: int) -> Dictionary:
	var g = start(sd, decks, over, series_game, names)
	if deep > 0 and not tries.is_empty():
		var ids := {}
		for tr in tries:
			if String(tr.side) == "both":
				ids.clear()
				break
			for cid in parse(String(tr.p)).get("cards", {}):
				ids[cid] = true
		if not ids.is_empty() and not in_reach(g, ids, deep):
			return {"skip": true}
	var pair := [brain(String(brains[0])), brain(String(brains[1]))]
	var draws: Array = [[], [], [], []]
	var first: Array = [[], [], [], []]
	var left: Array = decks.map(func(d): return (d as Array).duplicate())
	var seen: Array = [{}, {}, {}, {}]
	var own: Array = []      # 席ごとの、はじめの山にある札（コインやもらった札は、山のくじの話ではないので控えない）
	for i in 4:
		var ids := {}
		for cid in decks[i]:
			ids[Cards.base_of(String(cid))] = true
		own.append(ids)
	var box := {"n": 0}
	# 手番ごとの控え：新しく引いた札・くじでなく山から消えた札・初めて手に来た札
	var look := func():
		while int(box.n) < g.lots.size():
			var l: Array = g.lots[int(box.n)]
			box.n = int(box.n) + 1
			(left[int(l[1])] as Array).erase(l[2])
			if int(l[0]) == 0:
				(first[int(l[1])] as Array).append(Cards.base_of(String(l[2])))
			else:
				(draws[int(l[1])] as Array).append([int(l[0]), Cards.base_of(String(l[2]))] + ([1] if int(l[3]) else []))
		for i in 4:
			var st: Dictionary = g.s.seats[i]
			if (st.deck as Array).size() < (left[i] as Array).size():
				var rest: Array = (st.deck as Array).duplicate()
				for cid in (left[i] as Array).duplicate():
					var at := rest.find(cid)
					if at >= 0:
						rest.remove_at(at)
					else:
						(left[i] as Array).erase(cid)
						(draws[i] as Array).append([int(g.s.turn_no), Cards.base_of(String(cid)), 1])
			for cid in st.hand:
				var b := Cards.base_of(String(cid))
				if (own[i] as Dictionary).has(b) and not (seen[i] as Dictionary).has(b):
					seen[i][b] = 0 if int(g.s.turn_no) == 1 and (first[i] as Array).has(b) else int(g.s.turn_no)
	look.call()
	var saves := {}      # 手番の番号 → その手番の行動が終わった時の写し（手番の終わりの処理の前）
	var guard := 0
	while not bool(g.s.over) and guard < GUARD:
		guard += 1
		act_turn(g, pair[int(g.s.turn_team)], look)
		if not bool(g.s.over):
			if not tries.is_empty():
				saves[int(g.s.turn_no)] = g.clone()
			g.end_turn()
			look.call()
	g.lifes.append(g.life_now())
	var out := result(g)
	out.merge({"f": int(g.s.first), "decks": decks.map(func(d): return (d as Array).map(func(x): return Cards.base_of(String(x)))),
		"start": first, "draws": draws, "seen": seen, "cast": [{}, {}, {}, {}], "lifes": g.lifes.map(func(l): return [maxi(0, int(l[0])), maxi(0, int(l[1]))])})
	for c in g.casts:
		var b := Cards.base_of(String(c[2]))
		if not (out.cast[int(c[1])] as Dictionary).has(b):
			out.cast[int(c[1])][b] = []
		out.cast[int(c[1])][b].append(int(c[0]))
	if int(out.t) > 0 and not tries.is_empty():
		var pairs: Array = []
		for tr in tries:
			pairs.append_array(retry(tr, g, saves, sd, decks, over, series_game, brains, names))
		out["pairs"] = pairs
	return out


## 同じ種で、札を差し替えて打ち直す。片方だけのときは、その札が手に来る手番の頭から（それまでは1手も変わらない）。
static func retry(tr: Dictionary, g, saves: Dictionary, sd: int, decks: Array, over: Dictionary, series_game: int, brains: Array, names: Array) -> Array:
	var text := String(tr.p)
	var p := parse(text)
	var out: Array = []
	if p.is_empty():
		return out
	if String(tr.side) == "both" or not (p.rules as Dictionary).is_empty():
		var keep := patch_on(p.cards)
		var b = start(sd, decks, over.merged(p.rules, true), series_game, names)
		b.log_on = false
		var r := finish(b, brains, false)
		patch_off(keep)
		r.merge({"p": text, "side": "both"})
		return [r]
	var own := bool(p.get("as", false))      # 1枠だけの入れ替え：相手は、その席の山を見て決める
	var map := {} if own else variants(text)
	if map.is_empty() and not own:
		return out
	for team in 2:
		if tr.has("team") and int(tr.team) != team:
			continue
		# だれが何枚見たか・最初に見た手番
		var hit := {}
		for l in g.lots:
			if Game.team_of(int(l[1])) == team and int(l[3]) == 0 and (p.cards as Dictionary).has(Cards.base_of(String(l[2]))):
				if not hit.has(int(l[1])):
					hit[int(l[1])] = {"at": int(l[0]), "k": {}}
				var k: Dictionary = hit[int(l[1])].k
				var b := Cards.base_of(String(l[2]))
				k[b] = int(k.get(b, 0)) + 1
		if hit.is_empty():
			continue
		var who: Array = hit.keys()
		who.sort()
		if String(tr.side) == "seat":
			who = [who[(sd >> 1) % who.size()]]
		var seats: Array = who if String(tr.side) == "seat" else [team * 2, team * 2 + 1]      # 差し替える席（team は二人とも）
		var at := GUARD
		var seen := {}
		for i in who:
			at = mini(at, int(hit[i].at))
			for b in hit[i].k:
				seen[b] = int(seen.get(b, 0)) + int(hit[i].k[b])
		if own:
			map = {}
			for cid in p.cards:
				var other := mate_of(String(cid), p.cards[cid][0][1], decks[int(who[0])], sd, String(names[int(who[0])]) != "")
				if other != "":
					map[cid] = other
			if map.size() < (p.cards as Dictionary).size():
				continue
		var h
		if at <= 1 or not saves.has(at - 1):
			var mine: Array = decks.duplicate()
			for i in seats:
				mine[i] = (decks[i] as Array).map(func(x): return swap_in(String(x), map))
			h = start(sd, mine, over, series_game, names)
			h.log_on = false
		else:
			h = saves[at - 1].clone()
			for i in seats:
				h.s.seats[i].deck = (h.s.seats[i].deck as Array).map(func(x): return swap_in(String(x), map))
		var r2 := finish(h, brains, at > 1 and saves.has(at - 1))
		r2.merge({"p": text, "side": String(tr.side), "on": team, "k": seen})
		if own:
			r2["as"] = map
		out.append(r2)
	return out


## 1つの種で打つ試合の並び：[対戦の種, 4席の山, 二番勝負の何戦目か（1本勝負は 0）]
static func bouts(sd: int, build: String, decks: Array) -> Array:
	if build != "swap":
		return [[sd + BATTLE_SEED_OFFSET, decks, 0]]
	var out: Array = []
	var pr: Array = Series.pairings_two()
	for i in 2:
		var ts: Array = pr[i].teams
		var who: Array = [ts[0][0], ts[0][1], ts[1][0], ts[1][1]]
		out.append([sd + BATTLE_SEED_OFFSET + i * ROUND_SEED_STEP, who.map(func(q): return decks[q]), i + 1])
	return out


static func copies(ids: Dictionary, decks: Array) -> Dictionary:
	var out := {}
	for cid in ids:
		out[cid] = decks.reduce(func(n, d): return n + (d as Array).filter(func(x): return Cards.base_of(String(x)) == String(cid)).size(), 0)
	return out


## 1つの種：山を作り、試合（二番勝負なら2戦）を回す。戻り値は記録の並び（回せなければ空で、わけは why）
## a：build・brains・focus（必ず入れる札）・tries・mix（案の並び。種ごとにくじで入れる・入れないを決める）・patch（はじめから両方に当てる変更）
static func trial(sd: int, a: Dictionary, over0: Dictionary) -> Array:
	var build := String(a.build)
	var decks := decks_of(sd, build, over0)
	var size := int(over0.get("deck", Cards.DECK_SIZE))
	why = "山が組み上がらない（%s）" % build
	if decks.size() != 4:
		return []
	for d in decks:
		if (d as Array).size() != size:
			why = "山が %d 枚に届かない（%d 枚・%s）" % [size, (d as Array).size(), build]
			return []
	var cap := Build.colors_of(build, over0) if build != "lot" else int(over0.get("colors", 0))
	Cards.color_limit = cap      # 相手の山を想定するボットが読む（ふだんは卓の画面が入れる）
	put_focus(decks, a.get("focus", []), sd, cap)
	var redo: Array = (a.get("tries", []) as Array).filter(func(t): return String(t.side) == "redo")
	var tries: Array = (a.get("tries", []) as Array).filter(func(t): return String(t.side) != "redo")
	var mix: Array = a.get("mix", [])
	if not mix.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = sd * 104729 + 71
		var on: Array = mix.filter(func(_x): return rng.randi_range(0, 1) == 1)
		if on.is_empty():
			on = [mix[rng.randi_range(0, mix.size() - 1)]]
		tries.append({"p": "/".join(on), "side": "team", "team": rng.randi_range(0, 1)})
	var over := over0
	var keep := {}
	if String(a.get("patch", "")) != "":
		var p := parse(String(a.patch))
		if p.is_empty() or p.has("as"):
			why = "変更が当てられない：%s" % a.patch
			return []
		keep = patch_on(p.cards)
		over = over0.merged(p.rules, true)
	var ps := Cards.presets()
	var names: Array = [0, 1, 2, 3].map(func(c): return String(ps[(c % 2) % ps.size()]) if build == "preset" and Cards.deck(String(ps[(c % 2) % ps.size()])) == decks[c] else "")
	var out: Array = []
	for b in bouts(sd, build, decks):
		out.append(play(int(b[0]), b[1], over, int(b[2]), a.brains, names, tries, int(a.get("deep", 0))))
		out[out.size() - 1].merge({"game": int(b[2]), "rules": Game.CFG.merged(over, true)})
	for tr in redo:
		again(tr, sd, build, decks, over, a.brains, out)
	patch_off(keep)
	return out


## 札を書き換えてから、山を組み直して打つ（組むボットが、その札をどれだけ取るようになるか）。元の試合とは山がちがう
static func again(tr: Dictionary, sd: int, build: String, decks: Array, over: Dictionary, brains: Array, out: Array) -> void:
	var p := parse(String(tr.p))
	if p.is_empty() or p.has("as"):
		return
	var keep := patch_on(p.cards)
	var now := decks_of(sd, build, over)
	if now.size() == 4:
		var list := bouts(sd, build, now)
		for i in out.size():
			if out[i].has("skip") or int(out[i].t) == 0:
				continue
			var g = start(int(list[i][0]), list[i][1], over.merged(p.rules, true), int(list[i][2]), ["", "", "", ""])
			g.log_on = false
			var r := finish(g, brains, false)
			r.merge({"p": String(tr.p), "side": "redo", "had": copies(p.cards, decks), "has": copies(p.cards, now)})
			if not out[i].has("pairs"):
				out[i]["pairs"] = []
			out[i].pairs.append(r)
	patch_off(keep)


# ---------------------------------------------------------------- 口（play.gd・play.mjs）が呼ぶ物
## 箱と作り方を使う状態にして、その卓のルールを返す。rules＝Game.CFG の名前での上書き
static func open_box(pattern: String, build: String, rules: Dictionary) -> Dictionary:
	var over: Dictionary = Patterns.apply(pattern, build)
	over.merge(rules, true)
	return over


static func default_build(pattern: String) -> String:
	return "swap" if Patterns.builds_of(pattern).has("swap") else "preset"


## 引数のうち、ルールの名前の物だけを、元の型に合わせて取り出す
static func rules_in(a: Dictionary) -> Dictionary:
	var out := {}
	for k in Game.CFG:
		if a.has(k):
			out[k] = String(a[k]) if Game.CFG[k] is String else int(a[k])
	return out


## 頭の印を読む：! は両方のチーム、% はチームの二人とも、^ は箱から直して山も組み直す、無印は引いた1人だけ
static func side_of(text: String) -> Dictionary:
	if text.begins_with("^"):
		return {"p": text.substr(1), "side": "redo"}
	if text.begins_with("!"):
		return {"p": text.substr(1), "side": "both"}
	if text.begins_with("%"):
		return {"p": text.substr(1), "side": "team"}
	return {"p": text, "side": "seat"}


## 1つの種を回して、出す1行の中身を返す。記録の rules は、箱・作り方・上書きを全部重ねた「その試合のルール」
static func line(sd: int, job: Dictionary, over: Dictionary, pattern: String) -> Dictionary:
	var recs := trial(sd, job, over)
	if recs.is_empty():
		return {"seed": sd, "ok": false, "error": why}
	var out: Array = []
	var m := {"turns": 0.0, "fatigue": 0.0, "first": 0.0}
	for r in recs:
		if r.has("skip"):
			continue
		var rec := {"v": 1, "pool": Cards.pool_id(), "pattern": pattern, "build": String(job.build), "seed": sd, "game": int(r.game), "brains": job.brains, "rules": r.rules}
		if String(job.get("patch", "")) != "":
			rec["patch"] = String(job.patch)
		rec.merge(r)
		out.append(rec)
		m.turns += float(r.t) / 2.0
		m.fatigue += float(r.fat)
		var win := int(r.get("win", r.w))
		m.first += 0.5 if win < 0 else float(win == int(r.f))
	for k in m:
		m[k] = m[k] / maxf(1.0, float(out.size()))
	m["games"] = out.size()
	return {"seed": sd, "metrics": m, "raw": {"recs": out}}


## 変更の前と後の、札の文から計算した点
static func rate_of(text: String) -> Dictionary:
	var t := String(side_of(text).p)
	var p := parse(t)
	var out := {"patch": t, "ok": false, "before": 0.0, "after": 0.0}
	if p.is_empty() or (p.cards as Dictionary).is_empty():
		return out
	var map := variants(t)
	for cid in map:
		out.before += Cards._rate_calc(String(cid))
		out.after += Cards._rate_calc(String(map[cid]))
		out.ok = true
	return out


## 箱の札とルールの一覧
static func box_info(pattern: String, build: String, over: Dictionary) -> Dictionary:
	var out: Array = []
	var used := {}
	for id in Cards.box():
		used[String(id)] = true
	for k in Cards.presets():
		for id in Cards.deck(String(k)):
			used[Cards.base_of(String(id))] = true
	for id in Cards.all_ids():
		var c: Dictionary = Cards.get_card(String(id)).duplicate(true)
		for k in ["plus", "base", "trigs", "down_ok", "ride_ok", "room_ok", "inline_conds", "play_context"]:
			c.erase(k)
		var t: Dictionary = Cards.taba_of(String(id))
		c.merge({"color": Cards.color(String(id)), "rarity": Cards.rarity(String(id)), "taba": String(t.get("name", "")), "box": used.has(String(id)),
			"rate": Cards.rate(String(id)), "calc": Cards._rate_calc(String(id))})
		out.append(c)
	var kws := {}
	for k in Cards.pool_kws():
		kws[k] = Cards.kw_name(String(k))
	var trigs := {}
	for k in Cards.pool_trigs():
		trigs[k] = Cards.trig_name(String(k))
	var decks := {}
	for k in Cards.presets():
		decks[k] = {"name": Cards.preset_name(String(k)), "cards": Cards.deck(String(k))}
	var colors := {}
	for k in ["r", "u", "g", "p", "y"]:
		colors[k] = Cards.color_name(k)
	var d: Dictionary = Patterns.get_def(pattern)
	return {"pattern": pattern, "pool": Cards.pool_id(), "name": String(d.name), "build": build, "builds": Patterns.builds_of(pattern), "rules": Game.CFG.merged(over, true), "colors_max": int(over.get("colors", 0)),
		"rarity": Cards.has_rarity(), "kws": kws, "trigs": trigs, "colors": colors, "presets": decks, "curve": Cards.bot_curve(), "cards": out}
