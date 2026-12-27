extends RefCounted
## 試合のふり返りの材料を、出来事（game.gd の events）から集める。表示だけに使う（ルールには関わらない・試合の状態を変えない）。
##   var rc := Recap.of(g.events, 30, g.cfg)     まとめて（cfg＝その試合の決まり。決まりの言葉を出すかに使う）
##   rc.reset(30, g.cfg) → for e in g.events: rc.feed(e)        （続きだけ読むなら rc.sync(g.events)）
## 席とチームは、その画面の並び（自分が席0・味方がチーム0）。
## 知らない出来事・足りない項目は読み飛ばす（箱やルールが増えても落ちない。無い数は 0）。
## 伏せた札の正体は読まない（持ち主の席だけが知る情報）：伏せて出した駒は "_down" のまま数え、表になった（flip）ときだけ札が分かる。
## 裏のまま倒れたときの正体（reveal）・耳打ちで見た手札（peek の cards）・伏せた罠の札は、どこにも残さない。

const Cards = preload("cards.gd")
const Patterns = preload("patterns.gd")

## どの箱にもある土台の6つ。「この箱の言葉」には、これ以外（条件つきの効果と新しいキーワード）を出す。
const BASE_KW := ["charge", "guard", "poison", "tough", "twin", "fly"]
## 決まりの言葉（パターンのルール・罠の札）は rule_keys()。名前と一文は Cards.RULE_NAME・RULE_DESC。
## 札にじかに書いた効果の呼び名（パターンの kws にあって、キーワードでも条件でもないもの）→ 数える出来事のキー。
## そのパターンの言葉（word_rows の first）に入っているときだけ並べる（ほかの箱では出さない）。1文は Patterns.WORD_DESC。
const EVENT_WORD := {"号令": "command"}
## 発動の列に出さない言葉（自分のマナ＝席ごとの「使った札の枚数」で出す。astra r2 ④）。パターンの kws にあっても並べない。
const NOT_WORD := ["自分のゴールド", "山は2色まで"]

var start_life := 30
var rules: Dictionary = {}       # その試合の決まり（g.cfg の写し。personal_mana・steal_rights を見る）
## 手番（チームの手番1回）ごと：{team, life: [味方, 敵]（その手番の終わり）, hit: [味方の王が受けた, 敵の王が受けた], heal: [味方, 敵],
##   by: {札の id: 相手の王に与えた量}（山切れは ""）, by_seat: {札の id: 出した席}}
var turns: Array = []
var seats: Array = []            # 席ごと {face: 敵の王に与えたダメージ, kills: 倒した敵の駒, plays: 出した札, own: そのうち自分のマナを使った札}
var words: Dictionary = {}       # 言葉（条件つきの効果・キーワード・決まり）のキー → 働いた回数（4人の計）
var word_text: Dictionary = {}   # 言葉のキー → 出来事に付いていた字（名前が引けないときの予備）
var cards: Dictionary = {}       # "席:札の id" → その札の働き（_blank_card。感想戦の「それぞれの一枚」）
var final: Dictionary = {}       # 決め手 {team: 倒れた王のチーム, kind: "attack"｜"play"｜"trigger"｜"flip"｜"trap"｜"effect"｜"fatigue", cid, seat, n}
                                 #   cid "_down"＝伏せたままの駒（正体は出さない）。cid "" で fatigue でなければ、元が分からない効果
var winner := -2                 # -2＝まだ ／ -1＝引き分け ／ 0＝味方 ／ 1＝敵
var fed := 0                     # 読んだ出来事の数

var _life := [30, 30]
var _unit: Dictionary = {}       # uid → {cid, seat, team}
var _src: Dictionary = {}        # いま効いている元 {kind, cid, seat, uid, target}
var _hit_by: Dictionary = {}     # uid → 最後に傷つけた席
var _hit_card: Dictionary = {}   # uid → 最後に傷つけた札のキー（cards の）
var _fell: Dictionary = {}       # チーム → 王を 0 にした一撃
var _atk: Dictionary = {}        # いまの攻撃 {uid, target}（反撃のダメージを、受けた側の持ち主に付けるため）
var _held: Dictionary = {}       # 割りこみ（ask）の間、止まった行動の元 {src, atk}。resume で戻す（罠の効果は罠の元で数える）
var _peek_src = null             # 耳打ちを数えた元（同じ効果で何枚か見ても1回）


func _init() -> void:
	reset()


func reset(life: int = 30, cfg: Dictionary = {}) -> void:
	start_life = life
	rules = cfg.duplicate()
	turns = []
	seats = []
	for _i in 4:
		seats.append({"face": 0, "kills": 0, "plays": 0, "own": 0})
	words = {}
	word_text = {}
	cards = {}
	_hit_card = {}
	final = {}
	winner = -2
	fed = 0
	_life = [life, life]
	_unit = {}
	_src = {}
	_hit_by = {}
	_fell = {}
	_atk = {}
	_held = {}
	_peek_src = null


## 出来事の並びから、まとめて作る。cfg＝その試合の決まり（g.cfg。無ければ決まりの言葉は罠だけを見る）。
static func of(events: Array, life: int = 30, cfg: Dictionary = {}):
	var rc = new()
	rc.reset(life, cfg)
	for e in events:
		if e is Dictionary:
			rc.feed(e)
	return rc


## まだ読んでいない続きだけを読む（同じ並びを何度渡してもよい）。
func sync(events: Array) -> void:
	while fed < events.size():
		var e = events[fed]
		if e is Dictionary:
			feed(e)
		else:
			fed += 1


## 言葉の数え方：条件つきの効果とキーワードは、働いたときの知らせ（連携は "link"、ほかは "kwfx" の kw）で数える
## （札を出した出来事の conds は「合った」印。打ち消されると働かないので、数には使わない）。
## 決まりの言葉：伏せ＝伏せて出した回数／耳打ち＝手札を見た回数／罠＝起きた回数／横取り権＝奪った回数。回数はどれも4人の計。
## 札にじかに書いた効果：号令＝「突撃を与える＋選んだ駒を起こす」札（磨いた箱の骨太鼓・幽霊船長。箔つきも）が、実際に駒を起こした回数
##   （tools/pool_eval.gd の command と同じ札。対象がいない・連携で自分を起こす・天狗の追い風は数えない。astra r2 ③）。
## 自分のマナは言葉ではなく、席ごとの「そのマナを使って出した札」の枚数（seats[].own。play.paid.own > 0 を1枚。astra r2 ④）。
func feed(e: Dictionary) -> void:
	fed += 1
	match String(e.get("t", "")):
		"turn":
			_src = {}
			_atk = {}
			_held = {}
			_turn(clampi(int(e.get("team", 0)), 0, 1))
		"end":
			_src = {}
			_atk = {}
		"play":
			var seat := _seat(e)
			var cid := String(e.get("cid", ""))
			if seat >= 0:
				seats[seat].plays = int(seats[seat].plays) + 1
			_src = {"kind": "play", "cid": cid, "seat": seat}
			_atk = {}
			# 罠を伏せたのは「伏せた札」とだけ残す（正体は、起きたときに trap で分かる）
			var hidden: bool = cid == "_down" or String(Cards.get_card(cid).get("kind", "")) == "t"
			_cur().plays.append({"seat": seat, "cid": "_down" if hidden else cid})
			if not hidden:
				_card(seat, cid)
			if bool(e.get("down", false)):
				_word("morph", "")          # 伏せて出した（cid は "_down"。正体は読まない）
			var paid = e.get("paid")
			if seat >= 0 and paid is Dictionary and int(paid.get("own", 0)) > 0:
				seats[seat].own = int(seats[seat].own) + 1      # 自分のマナを使って出した札（1枚は1枚。言葉の発動には入れない）
		"link":
			_word("link", "")
		"summon":
			var su := {"cid": String(e.get("cid", "")), "seat": _seat(e), "team": int(e.get("team", 0))}
			# 札から出た小さな駒の働きは、出した札のものにする
			if bool(Cards.get_card(String(su.cid)).get("token", false)) and String(su.cid) != "_down" and int(_src.get("seat", -1)) == int(su.seat) and String(_src.get("cid", "")) != "":
				su["from"] = _src_key()
			_unit[int(e.get("uid", 0))] = su
		"flip":
			# 伏せた駒が表になった（ここからは、みんなに見えている札）
			var fu := int(e.get("uid", 0))
			if _unit.has(fu):
				_unit[fu]["cid"] = String(e.get("cid", ""))
			_src = {"kind": "flip", "cid": String(e.get("cid", "")), "seat": _seat(e), "uid": fu}
			_atk = {}
		"take":
			# 奪った駒は、このあと奪った席の駒として数える
			var tu := int(e.get("uid", 0))
			_unit[tu] = {"cid": String(e.get("cid", "")), "seat": _seat(e), "team": int(e.get("team", 0))}
		"morph":
			if _unit.has(int(e.get("uid", 0))):
				_unit[int(e.uid)]["cid"] = String(e.get("cid", ""))
		"ride":
			_word("ride", "")
			_src = {"kind": "play", "cid": String(e.get("cid", "")), "seat": _seat(e)}
		"ask":
			_held = {"src": _src, "atk": _atk}      # 割りこみを聞いている間、元の行動は止まっている
		"resume":
			if not _held.is_empty():
				_src = _held.src
				_atk = _held.atk
				_held = {}
		"trap":
			# 罠が表になって起きた（起きた罠は、みんなに見えている）。このあとの効果の元
			_word("trap", "")
			_src = {"kind": "trap", "cid": String(e.get("cid", "")), "seat": _seat(e)}
			_atk = {}
		"steal":
			_word("steal_rights", "")     # 奪った駒は、このあとの summon で奪った席の駒として入る
		"ready":
			# 駒を今起こした。号令の札（突撃を与える＋選んだ駒を起こす）を出したときだけ「号令」1回（EVENT_WORD）
			if String(_src.get("kind", "")) == "play" and is_command(String(_src.get("cid", ""))):
				_word("command", "")
		"peek":
			# 耳打ち：見た札（cards）は見た人だけの物なので読まない。同じ効果で何枚か見ても1回
			if not is_same(_peek_src, _src):
				_peek_src = _src
				_word("whisper", "")
		"kwfx":
			_word(String(e.get("kw", "")), String(e.get("text", "")))
			# 札の名前つきの知らせ（夜明け・残り火・引き継ぎ）は、それ自体が効果の始まり。このあとのダメージの元にする
			if e.has("cid") and String(e.cid) != "":
				var ku: Dictionary = _unit.get(int(e.get("uid", 0)), {})
				_src = {"kind": "trigger", "cid": String(e.cid), "seat": _seat(e) if _seat(e) >= 0 else int(ku.get("seat", -1))}
				_atk = {}
		"attack":
			var uid := int(e.get("uid", 0))
			var u: Dictionary = _unit.get(uid, {})
			_src = {"kind": "attack", "cid": String(u.get("cid", "")), "seat": int(u.get("seat", _seat(e))), "uid": uid}
			_atk = {"uid": uid, "target": int(e.get("target", 0))}
			if u.has("from"):
				_src["from"] = u.from
			if int(_atk.target) > 0:
				_add(_unit_key(int(_atk.target)), "guard", 1)
		"trigger":
			# 攻撃するときの効果は、その攻撃の続き（決め手は「攻撃で」のまま）
			if not (int(e.get("uid", 0)) > 0 and int(e.get("uid", 0)) == int(_atk.get("uid", -1))):
				_src = {"kind": "trigger", "cid": String(e.get("cid", "")), "seat": _seat(e)}
				_atk = {}
		"dmg":
			var hurt := int(e.get("uid", 0))
			var by := int(_src.get("seat", -1))
			var bk := _src_key()
			if hurt == int(_atk.get("uid", -1)) and int(_atk.get("target", 0)) > 0:
				# 攻撃した駒が受けた反撃：傷つけたのは、相手の駒の持ち主
				var def: Dictionary = _unit.get(int(_atk.target), {})
				by = int(def.get("seat", -1))
				bk = _unit_key(int(_atk.target))
			_hit_by[hurt] = by
			_hit_card[hurt] = bk
			if by >= 0 and by / 2 != int((_unit.get(hurt, {}) as Dictionary).get("team", by / 2)):
				_add(bk, "dealt", int(e.get("n", 0)))
		"die":
			var dead := int(e.get("uid", 0))
			var killer := int(_hit_by.get(dead, -1))
			var team := int(e.get("team", int((_unit.get(dead, {}) as Dictionary).get("team", -1))))
			if killer >= 0 and killer < 4 and team >= 0 and killer / 2 != team:
				seats[killer].kills = int(seats[killer].kills) + 1
				var dk := String(_hit_card.get(dead, ""))
				if cards.has(dk):
					cards[dk].kills.append(String((_unit.get(dead, {}) as Dictionary).get("cid", "")))
			if team == 0 or team == 1:
				var tn := _cur()
				tn.lost[team] = int(tn.lost[team]) + 1
				tn.lostv[team] = int(tn.lostv[team]) + _worth(String((_unit.get(dead, {}) as Dictionary).get("cid", "")))
		"draw":
			_add(_src_key(), "draw", 1)      # 効果で引いた札の数だけ（手番の頭の引きは、元が空なので入らない。引いた札が何かは読まない）
		"buff":
			# ほかの駒を強くしたぶん（自分を強くしたぶんは、その駒の攻撃と倒した数に出る）
			var bu: Dictionary = _unit.get(int(e.get("uid", 0)), {})
			var bs := int(_src.get("seat", -1))
			if bs >= 0 and bs / 2 == int(bu.get("team", -1)) and String(bu.get("cid", "")) != String(_src.get("cid", "")):
				_add(_src_key(), "buff", maxi(0, int(e.get("da", 0))) + maxi(0, int(e.get("dh", 0))))
		"pay", "halve", "oath_rise":
			var team := int(e.team)
			_life[team] = int(e.life)
			_cur().life[team] = int(e.life)
			if String(e.t) == "oath_rise":
				_fell.erase(team)
			elif String(e.t) == "pay":
				_word("blood", "血を払う")
		"face":
			_face(e)
		"heal":
			var ht := clampi(int(e.get("team", 0)), 0, 1)
			var hn := int(e.get("n", 0))
			var cur := _cur()
			_life[ht] = int(e.get("life", int(_life[ht]) + hn))
			cur.life[ht] = int(_life[ht])
			cur.heal[ht] = int(cur.heal[ht]) + hn
			if int(_src.get("seat", -1)) / 2 == ht and int(_src.get("seat", -1)) >= 0:
				_add(_src_key(), "heal", hn)
		"over":
			winner = int(e.get("winner", -1))
			if winner == 0 or winner == 1:
				final = _fell.get(1 - winner, {})
			else:
				final = _fell.get(1, _fell.get(0, {}))


func _seat(e: Dictionary) -> int:
	var s := int(e.get("seat", -1))
	return s if s >= 0 and s < 4 else -1


func _word(k: String, text: String) -> void:
	if k == "":
		return
	words[k] = int(words.get(k, 0)) + 1
	if text != "" and not word_text.has(k):
		word_text[k] = text


func _turn(team: int) -> void:
	turns.append({"team": team, "life": _life.duplicate(), "hit": [0, 0], "heal": [0, 0], "by": {}, "by_seat": {},
		"plays": [], "lost": [0, 0], "lostv": [0, 0]})


func _cur() -> Dictionary:
	if turns.is_empty():
		_turn(0)
	return turns[turns.size() - 1]


func _face(e: Dictionary) -> void:
	var team := clampi(int(e.get("team", 0)), 0, 1)
	var n := int(e.get("n", 0))
	var cur := _cur()
	_life[team] = int(e.get("life", int(_life[team]) - n))
	cur.life[team] = int(_life[team])
	cur.hit[team] = int(cur.hit[team]) + n
	var fatigue := String(e.get("why", "")) == "fatigue"
	var cid := "" if fatigue else String(_src.get("cid", ""))
	var seat := -1 if fatigue else int(_src.get("seat", -1))
	var to_foe: bool = seat >= 0 and seat < 4 and seat / 2 != team
	# その手番の「王にいちばん効いた札」：相手の王に与えたぶんと山切れ（cid ""）だけ。自分で払ったライフ（契約）・元の分からないものは入れない
	if fatigue or (to_foe and cid != ""):
		cur.by[cid] = int(cur.by.get(cid, 0)) + n
		cur.by_seat[cid] = seat
	if to_foe:
		seats[seat].face = int(seats[seat].face) + n
		_add(_src_key(), "face", n)
	if int(_life[team]) <= 0 and not _fell.has(team):
		if to_foe:
			_add(_src_key(), "fin", 1)
		var kind := "fatigue" if fatigue else String(_src.get("kind", "effect"))
		_fell[team] = {"team": team, "kind": kind if kind != "" else "effect", "cid": cid, "seat": seat, "n": n}


# ---------------------------------------------------------------- 札ごとの働き（感想戦）
static func _worth(cid: String) -> int:
	return 1 + int(Cards.get_card(cid).get("cost", 0)) if cid != "" else 1


func _card(seat: int, cid: String) -> String:
	if seat < 0 or seat > 3 or cid == "" or cid == "_down":
		return ""
	var k := "%d:%s" % [seat, cid]
	if not cards.has(k):
		cards[k] = {"seat": seat, "cid": cid, "at": maxi(0, turns.size() - 1), "face": 0, "kills": [], "dealt": 0, "draw": 0, "buff": 0, "heal": 0, "guard": 0, "fin": 0}
	return k


func _src_key() -> String:
	return String(_src.from) if _src.has("from") else _card(int(_src.get("seat", -1)), String(_src.get("cid", "")))


func _unit_key(uid: int) -> String:
	var u: Dictionary = _unit.get(uid, {})
	return String(u.from) if u.has("from") else _card(int(u.get("seat", -1)), String(u.get("cid", "")))


func _add(k: String, what: String, n: int) -> void:
	if cards.has(k):
		cards[k][what] = int(cards[k][what]) + n


## 働きの重さ：王へのダメージ 1 点を 1 として、倒した駒（コスト＋1）・引いた札・強化・回復・受け止めた攻撃を足す。選ぶためだけの数で、画面には出さない。
func score(c: Dictionary) -> float:
	var v := float(c.face) + float(c.dealt) * 0.25 + float(c.draw) * 1.5 + float(c.buff) * 0.6 + float(c.heal) * 0.7 + float(c.guard) + float(c.fin) * 3.0
	for k in c.kills:
		v += float(_worth(String(k)))
	return v


## その席でいちばん働いた札（1枚も無ければ {}）。同じ重さなら、あとに出た札。
func best_card(seat: int) -> Dictionary:
	var best := {}
	var bv := -1.0
	for k in cards:
		var c: Dictionary = cards[k]
		if int(c.seat) != seat:
			continue
		var v := score(c)
		if v > bv or (v == bv and int(c.at) >= int(best.at)):
			best = c
			bv = v
	return best


## 札の働きの行 [[名前, 数], …]。重い順。
func deeds(c: Dictionary) -> Array:
	var kv := 0.0
	for k in c.kills:
		kv += float(_worth(String(k)))
	var rows: Array = [["王へ", int(c.face), float(c.face)], ["倒した駒", (c.kills as Array).size(), kv], ["引いた札", int(c.draw), c.draw * 1.5],
		["強化", int(c.buff), c.buff * 0.6], ["回復", int(c.heal), c.heal * 0.7], ["受けた攻撃", int(c.guard), float(c.guard)]]
	rows = rows.filter(func(r): return int(r[1]) > 0)
	rows.sort_custom(func(a, b): return float(a[2]) > float(b[2]))
	if rows.is_empty() and int(c.dealt) > 0:
		rows.append(["駒へ", int(c.dealt), 0.0])
	return rows


## 手番の動きの大きさ：王へのダメージ＋倒れた駒（コスト＋1。動いた側の駒は半分）。
func impact(i: int) -> float:
	var t: Dictionary = turns[i]
	var me := int(t.team)
	return float(int(t.hit[0]) + int(t.hit[1])) + float(t.lostv[1 - me]) + float(t.lostv[me]) * 0.5


## 分かれ目：動きの大きい手番を、大きい順に n 個まで。
func peaks(n: int = 3) -> Array:
	var ids: Array = range(turns.size()).filter(func(i): return impact(i) > 0.0)
	ids.sort_custom(func(a, b): return impact(a) > impact(b) if impact(a) != impact(b) else a < b)
	return ids.slice(0, n)


# ---------------------------------------------------------------- 読む
## 手番の数（先に動いたチームの手番の回数＝画面の「N 手番目」と同じ数え方）。
func rounds() -> int:
	return int(ceil(turns.size() / 2.0))


## ライフの流れ [[味方 …], [敵 …]]：最初の値と、手番ごとの終わりの値（長さは 手番の数＋1）。
func life_series() -> Array:
	var a: Array = [start_life]
	var b: Array = [start_life]
	for tr in turns:
		a.append(int(tr.life[0]))
		b.append(int(tr.life[1]))
	return [a, b]


## その手番で、王にいちばんダメージを出した札 {cid, n, seat}（無ければ {}）。cid が "" なら山切れ。
func top_of(i: int) -> Dictionary:
	if i < 0 or i >= turns.size():
		return {}
	var tr: Dictionary = turns[i]
	var top := {}
	for cid in tr.by:
		if top.is_empty() or int(tr.by[cid]) > int(top.n):
			top = {"cid": String(cid), "n": int(tr.by[cid]), "seat": int(tr.by_seat.get(cid, -1))}
	return top


## いちばん大きく動いた手番 {i, team, total, cid, n, seat}（王のライフが動いていなければ {}）。
## 最後の手番がいちばんで、その主役が決め手の札と同じなら、その前の山場を選ぶ（決め手は別に見せるので、同じ札を2回出さない）。
func swing() -> Dictionary:
	var best := -1
	var second := -1
	for i in turns.size():
		var tot := int(turns[i].hit[0]) + int(turns[i].hit[1])
		if tot <= 0:
			continue
		if best < 0 or tot > int(turns[best].hit[0]) + int(turns[best].hit[1]):
			best = i
	if best < 0:
		return {}
	if best == turns.size() - 1 and not final.is_empty() and String(top_of(best).get("cid", "?")) == String(final.get("cid", "")):
		for i in turns.size() - 1:
			var tot2 := int(turns[i].hit[0]) + int(turns[i].hit[1])
			if tot2 > 0 and (second < 0 or tot2 > int(turns[second].hit[0]) + int(turns[second].hit[1])):
				second = i
		if second >= 0:
			best = second
	var top := top_of(best)
	return {"i": best, "team": int(turns[best].team), "total": int(turns[best].hit[0]) + int(turns[best].hit[1]),
		"cid": String(top.get("cid", "")), "n": int(top.get("n", 0)), "seat": int(top.get("seat", -1))}


## 「この箱の言葉」の並び [{key, name, desc, n}]：いまの箱の条件つきの効果 → 新しいキーワード → 決まりの言葉 → そのほかに働いた言葉。
## first＝先に並べる言葉の名前（パターンの kws＝題の画面でそのパターンの札に出ている言葉。その順に前へ）。
## 土台の6つのキーワードは出さない。0 回の言葉も入る（画面で薄くする）。
func word_rows(first: Array = []) -> Array:
	var out: Array = []
	var seen := {}
	for t in Cards.pool_trigs():
		var k := String(t)
		if seen.has(k):
			continue
		seen[k] = true
		out.append({"key": k, "name": _clean(Cards.trig_name(k)), "desc": Cards.trig_desc(k), "n": int(words.get(k, 0))})
	for kw in Cards.pool_kws():
		var k2 := String(kw)
		if seen.has(k2) or BASE_KW.has(k2):
			continue
		seen[k2] = true
		out.append({"key": k2, "name": _clean(Cards.kw_name(k2)), "desc": Cards.kw_desc(k2), "n": int(words.get(k2, 0))})
	for rk in rule_keys():
		if seen.has(rk):
			continue
		seen[rk] = true
		out.append({"key": rk, "name": String(Cards.RULE_NAME[rk]), "desc": String(Cards.RULE_DESC.get(rk, "")), "n": int(words.get(rk, 0))})
	for nm0 in first:
		var ek := String(EVENT_WORD.get(String(nm0), ""))
		if ek != "" and not seen.has(ek):
			seen[ek] = true
			out.append({"key": ek, "name": String(nm0), "desc": String(Patterns.WORD_DESC.get(String(nm0), "")), "n": int(words.get(ek, 0))})
	var rest: Array = words.keys()
	rest.sort()
	for k3 in rest:
		if seen.has(k3) or BASE_KW.has(String(k3)) or EVENT_WORD.values().has(String(k3)):
			continue
		out.append({"key": String(k3), "name": word_name(String(k3)), "desc": _word_desc(String(k3)), "n": int(words[k3])})
	if first.is_empty():
		return out
	# そのパターンの言葉は、1度も働かなくても 0 回で並べる（札にじかに書いた効果で、知らせが無かったもの）
	for nm1 in first:
		var cn := _clean(String(nm1))
		if NOT_WORD.has(cn):
			continue
		var has_row := false
		for r0 in out:
			if String(r0.name) == cn:
				has_row = true
				break
		if not has_row:
			out.append({"key": "", "name": cn, "desc": String(Patterns.WORD_DESC.get(String(nm1), "")), "n": 0})
	var head: Array = []
	for nm in first:
		for r in out:
			if String(r.name) == _clean(String(nm)) and not head.has(r):
				head.append(r)
	for r2 in out:
		if not head.has(r2):
			head.append(r2)
	return head


## この試合で効いている決まりの言葉のキー（横取り権は試合の決まりから、罠は箱に罠の札があるか・起きたか）。
## 自分のマナは発動の列に入れない（席ごとの枚数＝own_plays()）。
func rule_keys() -> Array:
	var out: Array = []
	if int(rules.get("steal_rights", 0)) > 0:
		out.append("steal_rights")
	if words.has("trap") or _pool_has_traps():
		out.append("trap")
	return out


static func _pool_has_traps() -> bool:
	for id in Cards.all_ids():
		if String(Cards.get_card(String(id)).get("kind", "")) == "t":
			return true
	return false


## 名前の中の数の置き場（「前借り N」の N）を落とす（題の画面と同じ Patterns.bare に、全角の印も足して）。
static func _clean(nm: String) -> String:
	var s := Patterns.bare(nm)
	for suf in ["　N", " Ｎ", "　Ｎ", "　X", " Ｘ", "　Ｘ"]:
		if s.length() > suf.length() and s.ends_with(suf):
			return s.substr(0, s.length() - suf.length()).strip_edges()
	return s


## 言葉のキーの表示名（条件つきの効果 → キーワード → 決まり → 出来事に付いていた字 → キーそのまま、の順に探す）。
func word_name(k: String) -> String:
	var n := Cards.trig_name(k)
	if n != k and n != "":
		return _clean(n)
	n = Cards.kw_name(k)
	if n != k and n != "":
		return _clean(n)
	if Cards.RULE_NAME.has(k):
		return String(Cards.RULE_NAME[k])
	# 「差し入れ +1」のような字から、数を落として名前にする
	var raw := String(word_text.get(k, ""))
	var cut := raw.length()
	for i in raw.length():
		if "0123456789+-＋−　 ".contains(raw.substr(i, 1)):
			cut = i
			break
	var nm := raw.substr(0, cut).strip_edges()
	return nm if nm != "" else k


func _word_desc(k: String) -> String:
	var dsc := Cards.trig_desc(k)
	if dsc == "":
		dsc = Cards.kw_desc(k)
	if dsc == "":
		dsc = String(Cards.RULE_DESC.get(k, ""))
	return dsc


## 言葉ごとの回数（4人の計）を、表示名で返す {名前: 回数}（遊んだ記録に残す形）。
## 画面の「この箱の言葉」と同じ言葉・同じ数にする（first も画面と同じ物を渡す。astra r2：号令が記録から落ちていた）。
func word_counts(first: Array = []) -> Dictionary:
	var out := {}
	for r in word_rows(first):
		out[String(r.name)] = int(r.n)
	return out


## 自分のマナを使って出した札の枚数。seat を渡せばその席、-1 なら4人の計。
func own_plays(seat: int = -1) -> int:
	if seat >= 0:
		return int(seats[seat].get("own", 0)) if seat < seats.size() else 0
	var n := 0
	for st in seats:
		n += int(st.get("own", 0))
	return n


## 号令の札か（「突撃を与える＋選んだ駒を起こす」。tools/pool_eval.gd の command と同じ見分け方。箔つきの札も同じ効果）。
static func is_command(cid: String) -> bool:
	if cid == "" or cid == "_down":
		return false
	var on = Cards.get_card(cid).get("on", [])
	if not (on is Array):
		return false
	return (on as Array).has(["ready", "picked"]) and ((on as Array).has(["kw", "pick_ally", "charge"]) or (on as Array).has(["kw", "pick_mate", "charge"]))
