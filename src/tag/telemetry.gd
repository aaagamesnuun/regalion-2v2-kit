extends RefCounted
## 遊んだ記録を中継の POST /log へ送る。
## 受ける側は server/worker.mjs の handleLog（D1 `regalion-2v2-history`、表は server/schema.sql）。読み方は docs/balance/README.md。
##
## ルールには触らない：読むだけで、g.s も乱数（g._rand・randi）も変えない。時計とネットの結果は記録にだけ使う。
## 送れなくても遊びは止めない（送り先がない・切れている・遅い → 黙って捨てる）。
## 送るのは Web 版だけ（LAB「遊んだ記録を送る」。Web の既定は送る、デスクトップの既定は送らない）。
## 画面のない起動（tools/test.sh・--headless の通し・シミュ）は送らない。引数 --tele=<URL> を付けたときだけ送る（確かめ用）。
## 止める：引数 --tele=off、Web は ?tele=off（公開先の自動の確かめは必ず付ける）。
##
## 卓（table.gd）からの呼び出し（どれも数行。中身はここ）：
##   Tele.attach(table)                       起動のとき1回
##   Tele.build_start(table, sd, mode)        デッキ作りが始まった
##   var tp := Tele.build_pre(table, a)       構築の行動を当てる直前（見えていたパック・時間）
##   Tele.build_act(table, a, ok, tp)         当てたあと（pack・pick・move・ready）
##   Tele.build_end(table)                    4人の山が決まった（席ごとの ready：山・使わなかった札・時間）
##   Tele.match_start(table, sd)              試合が始まった（g.setup の直後）
##   var tp := Tele.pre(table, a)             対戦の行動を当てる直前（札・考えた時間）
##   Tele.act(table, a, ok, tp, quiet)        当てたあと（act。決着なら match_end も）
##   Tele.ui(what, data)                      画面の出来事（エモート・相方のひとこと・遊び方・LAB・切断と復帰）
##   Tele.feel(feel)                          試合のあとの感想
##   Tele.abort(table, reason)                決着の前に試合をやめた（match_end の reason "left"）
## ほかの持ち場（交換シールド swap・部屋のつまみ）は Tele.event(kind, data) をじかに呼ぶ（kind と data の約束は docs/balance/README.md）。

const PoolVer = preload("pool_ver.gd")
const Version = preload("res://version.gd")
const Lab = preload("lab.gd")
const Cards = preload("cards.gd")
const Recap = preload("recap.gd")
const Patterns = preload("patterns.gd")
const Swap = preload("swap.gd")
const Charm = preload("charm.gd")

const NOTICE := "Web 版は、バランスの調整のために遊んだ記録（名前・山・操作）を保存します。LAB で止められます。"
const GROUP := "記録"
const MAX_BODY := 240000          # 1回の POST（受け口の上限 256KB より少し下）
const BEACON_BODY := 60000        # ページを離れるとき（sendBeacon は 64KB まで）
const FLUSH_SEC := 60.0
const SITE_URL := "http://127.0.0.1:8787/log"
const LOCAL_URL := "http://127.0.0.1:8787/log"
const CFG := "user://tele.cfg"
const KINDS := ["session", "room", "pack", "pick", "move", "want", "trade", "ready", "timeup", "build_end",
	"match_start", "act", "ui", "match_end", "feel"]

static var _t = null              # 卓
static var _arg_url := ""         # 引数 --tele=<URL>（Web は ?tele= も）
static var _arg_off := false
static var _prepared := false     # 送る支度（端末の印・JS の口・時計）をしたか
static var _sid := ""
static var _js = null             # Web：window.__tele（JS の側に貯める。ページを離れるときも送れるように）
static var _q: Array = []         # デスクトップ：貯めた出来事（JSON の字）
static var _qb := 0
static var _pump = null
static var _s0 := 0               # 起動からの時計の起点
static var _ctx := ""             # いまの試合／デッキ作りの id
static var _c0 := 0               # その起点
static var _room_sig := ""
static var _gn := 0               # 連戦でない「もう一戦」の何戦目か
static var _m: Dictionary = {}    # いまの試合の集め物
static var _b: Dictionary = {}    # いまのデッキ作りの集め物
static var _last_mid := ""        # 感想を付ける試合
static var _rar_ok := -1
static var _rar_obj = null


# ================================================================ 支度
static func attach(t) -> void:
	_t = t
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s == "--tele=off":
			_arg_off = true
		elif s.begins_with("--tele="):
			_arg_url = s.substr(7)
	if OS.has_feature("web") and _arg_url == "":
		var q = JavaScriptBridge.eval("new URLSearchParams(location.search).get('tele')||''", true)
		if q != null and String(q) == "off":
			_arg_off = true       # 公開先を自動で確かめるとき（tools/web_check.sh）に、確かめ用の試合を本物の履歴へ混ぜない
		elif q != null and String(q) != "":
			_arg_url = String(q)
	Lab.reg_bool("tele_send", "遊んだ記録を送る（バランスの調整用）", OS.has_feature("web"), GROUP)
	Lab.reg_pick("tele_to", "記録の送り先", "auto", ["auto", "local"], GROUP, ["ふだん（公開の /log）", "手元（127.0.0.1:8787）"])


## 送るか。画面のない起動は --tele= のときだけ。
static func on() -> bool:
	if _t == null or _arg_off:
		return false
	if _arg_url != "":
		return true
	if DisplayServer.get_name() == "headless":
		return false
	return bool(Lab.val("tele_send", OS.has_feature("web")))


static func _url() -> String:
	if _arg_url != "":
		return _arg_url
	if String(Lab.val("tele_to", "auto")) == "local":
		return LOCAL_URL
	return "/log" if OS.has_feature("web") else SITE_URL


static func _now() -> int:
	return Time.get_ticks_msec()


static func _setup() -> void:
	if _prepared:
		return
	_prepared = true
	_s0 = _now()
	var cf := ConfigFile.new()
	cf.load(CFG)
	_sid = String(cf.get_value("tele", "sid", ""))
	if not _sid.is_valid_hex_number() or _sid.length() != 16:
		_sid = Crypto.new().generate_random_bytes(8).hex_encode()      # 乱数はゲームの乱数と別（試合の決定性に触らない）
		cf.set_value("tele", "sid", _sid)
		cf.save(CFG)
	if OS.has_feature("web"):
		JavaScriptBridge.eval(JS_PUMP, true)
		_js = JavaScriptBridge.get_interface("__tele")
	_pump = Pump.new()
	_pump.name = "TelePump"
	_pump.home = load("res://src/tag/telemetry.gd")
	_t.add_child(_pump)
	_head()
	_session()


## 送る包みの頭（名前は送るたびに読み直す）。
static func _head() -> String:
	var nm := String(_t.my_name) if _t != null else ""
	var h := "{\"v\":1,\"sid\":%s,\"name\":%s,\"ver\":%s" % [JSON.stringify(_sid), JSON.stringify(nm.substr(0, 16)), JSON.stringify(Version.VERSION)]
	if _js != null:
		_js.head = h
		_js.url = _url()
	return h


static func _session() -> void:
	var lab := {}
	for it in Lab.changed():
		lab[String(it.id)] = it.value
	var vs: Vector2i = DisplayServer.window_get_size()
	var d := {"ver": Version.VERSION, "date": Version.DATE, "web": OS.has_feature("web"), "os": OS.get_name(),
		"w": vs.x, "h": vs.y, "lab": lab}
	if OS.has_feature("web"):
		var br = JavaScriptBridge.eval(JS_BROWSER, true)
		d["browser"] = String(br) if br != null else ""
	_push("session", d, -1, -1, false, _now() - _s0)


# ================================================================ 出来事を貯めて送る
## ほかの持ち場の口：Tele.event(kind, data)。data の "seat" は共通の席（0..3）。"seq" を入れると重ねない印になる。
static func event(kind: String, data: Dictionary = {}) -> void:
	if not on() or not KINDS.has(kind):
		return
	_setup()
	var seat := int(data.get("seat", -1))
	var seq := int(data.get("seq", -1))
	_push(kind, data, seat, seq, bool(data.get("own", false)))


static func _push(kind: String, data: Dictionary, seat: int, seq: int, own: bool, t: int = -1) -> void:
	var e := {"kind": kind, "t": (t if t >= 0 else _now() - (_c0 if _ctx != "" else _s0)), "data": data}
	if _ctx != "" and kind != "session":
		e["mid"] = _ctx
	if seat >= 0 and seat <= 3:
		e["seat"] = seat
	if seq >= 0:
		e["seq"] = seq
	if own:
		e["own"] = 1
	var s := JSON.stringify(e)
	if s.length() > 60000:
		return      # 1つで大きすぎるもの（受け口が断る）は送らない
	if _js != null:
		_js.push(s)
		return
	_q.append(s)
	_qb += s.length() + 1
	if _qb > MAX_BODY / 2:
		flush()


## 貯めた分を送る（区切り：デッキ作りの終わり・試合の終わり・60 秒ごと。ページを離れるときは JS が sendBeacon で送る）。
static func flush() -> void:
	if not _prepared:
		return
	if _js != null:
		_head()
		_js.flush(false)
		return
	if _q.is_empty() or _pump == null:
		return
	var head := _head() + ",\"ev\":["
	var part: PackedStringArray = []
	var n := head.length()
	for s in _q:
		if n + String(s).length() + 2 > MAX_BODY and not part.is_empty():
			_pump.send(_url(), head + ",".join(part) + "]}")
			part = []
			n = head.length()
		part.append(String(s))
		n += String(s).length() + 1
	if not part.is_empty():
		_pump.send(_url(), head + ",".join(part) + "]}")
	_q.clear()
	_qb = 0


# ================================================================ 席と札の読み
## この画面の席 → 共通の席（ひとり用はそのまま）。
static func _cs(l: int) -> int:
	if _t == null or l < 0 or l > 3:
		return l
	return int(_t._glob(l)) if bool(_t.online) else l


## この画面のチーム → 共通のチーム。
static func _ct(team: int) -> int:
	if team < 0 or _t == null or not bool(_t.online):
		return team
	return team ^ (1 if int(_t.c_me) >= 2 else 0)


## 共通の席 → この画面の席。
static func _ls(c: int) -> int:
	return int(_t._loc(c)) if bool(_t.online) else c


## この行動を出したのが、この画面の作者か（ボットの席は、ひとり用か親の画面）。
static func _own(local_seat: int) -> bool:
	if not bool(_t.online):
		return true
	if bool(_t.spectator):
		return false
	if local_seat == 0:
		return true
	return local_seat >= 0 and not bool(_t.human[local_seat]) and bool(_t._is_host())


## レアリティ（f-swap の Cards.rarity があれば。無ければ ""）。
static func rarity(cid: String) -> String:
	if _rar_ok < 0:
		_rar_obj = Cards.new()
		_rar_ok = 1 if _rar_obj.has_method("rarity") else 0
	if _rar_ok == 1:
		return str(_rar_obj.call("rarity", cid))
	return ""


static func _rars(cards: Array) -> Array:
	var out: Array = []
	for c in cards:
		out.append(rarity(String(c)))
	return out


static func _pattern_name() -> String:
	var d: Dictionary = Patterns.get_def(String(_t.game_pattern))
	return String(d.get("name", ""))


## 部屋（作り方・パターン・人とボット）。変わったときだけ送る。
static func _room() -> void:
	var hum := 0
	for l in 4:
		if bool(_t.human[l]):
			hum += 1
	var opts := {}
	if bool(_t.online):
		var o = (_t.lob as Dictionary).get("opt", {})
		if o is Dictionary:
			opts = (o as Dictionary).duplicate()
	elif not (_t.room_opts as Dictionary).is_empty():
		opts = {"ro": (_t.room_opts as Dictionary).duplicate()}      # ひとり用のつまみ（オンラインの lob.opt.ro と同じ形）
	var d := {"online": bool(_t.online), "room": String(_t.room) if bool(_t.online) else "", "humans": hum, "bots": 4 - hum,
		"pattern": String(_t.game_pattern), "pattern_name": _pattern_name(), "pool": Cards.pool_id(), "pool_ver": PoolVer.tag(Cards.pool_id()), "build": String(_t.bld_kind),
		"limit": int(_t.game_limit), "opts": opts, "spectator": bool(_t.spectator)}
	var sig := JSON.stringify(d)
	if sig == _room_sig:
		return
	_room_sig = sig
	_push("room", d, -1, -1, false)


static func _rand_id() -> String:
	return Crypto.new().generate_random_bytes(6).hex_encode()


# ================================================================ デッキを作る
static func build_start(t, sd: int, mode: String) -> void:
	if not on():
		return
	_setup()
	_ctx = ("B:%s-%d" % [String(t.room), sd]) if bool(t.online) else "B:" + _rand_id()
	_c0 = _now()
	_gn = 0
	_b = {"last": [_c0, _c0, _c0, _c0], "packs": 0}
	_room_sig = ""
	_room()
	var bl = t.bld
	if bl == null:
		return
	# ドラフト：最初に作られたパックの中身（だれが開けたかは無い。取った札は pick で分かる）
	for i in (bl.s.get("dpacks", []) as Array).size():
		var cards: Array = []
		for sl in bl.s.dpacks[i]:
			cards.append(String(sl.cid))
		_push("pack", {"pack": i, "cards": cards, "rar": _rars(cards), "mode": mode}, -1, -1, false)


static func build_pre(t, a: Dictionary) -> Dictionary:
	if not on() or t.bld == null:
		return {}
	var seat := int(a.get("seat", -1))
	var pre := {"n": int(t.act_n), "at": _now()}
	if String(a.get("k", "")) == "pick" and seat >= 0 and seat <= 3:
		var seen: Array = []
		for sl in t.bld.seat_pack(seat):
			if int(sl.by) < 0:
				seen.append(String(sl.cid))
		pre["seen"] = seen
	if String(a.get("k", "")) == "clock" and String(t.bld_kind) == "swap" and int(a.get("left", 1)) <= 0:
		# 時間切れの直前：成立していない箱の札の数と、押していない席
		pre["left"] = (t.bld.s.cards as Array).filter(func(c): return String(c.at) == "box").size()
		pre["unready"] = range(4).filter(func(p): return not t.bld.is_ready(p))
	return pre


static func build_act(t, a: Dictionary, ok: bool, pre: Dictionary) -> void:
	if not ok or pre.is_empty() or t.bld == null or _b.is_empty():
		return
	var seat := int(a.get("seat", -1))      # 構築の席は、もう共通の席
	var own: bool = (not bool(t.online)) or seat == int(t.c_me) or (seat >= 0 and not bool(t.build_humans()[seat]) and bool(t._is_host()))
	var ms := 0
	if seat >= 0 and seat <= 3:
		ms = int(pre.at) - int(_b.last[seat])
		_b.last[seat] = int(pre.at)
	for e in t.bld.events:
		match String(e.get("t", "")):
			"open":
				var cards: Array = e.cards
				_push("pack", {"seat": int(e.seat), "cards": cards, "rar": _rars(cards), "taba": String(e.get("taba", "")), "left": int(e.get("left", 0))},
					int(e.seat), int(pre.n) * 10 + int(_b.packs) % 10, own)
				_b.packs = int(_b.packs) + 1
			"pick":
				_push("pick", {"seat": int(e.seat), "cid": String(e.cid), "rar": rarity(String(e.cid)), "seen": pre.get("seen", []), "ms": ms,
					"round": int(t.bld.round_no()), "pass": int(t.bld.pass_no())}, int(e.seat), int(pre.n), own)
			"move":
				if e.from is String:      # 二番勝負：置き場の名前（箱は、どちらの隣か）
					_push("move", {"seat": int(e.seat), "cid": String(e.cid), "from": _place(int(e.seat), String(e.from), int(e.from_to)),
						"to": _place(int(e.seat), String(e.to), int(e.with))}, int(e.seat), int(pre.n), own)
				else:
					_push("move", {"seat": int(e.seat), "cid": String(e.cid), "from": int(e.from), "to": int(e.to)}, int(e.seat), int(pre.n), own)
			"charm":
				# チャームを選んだ
				if own:
					_push("ui", {"what": "charm", "seat": int(e.seat), "id": String(e.id), "on": bool(e.on), "from": t.bld.charms_of(int(e.seat)), "ms": ms}, int(e.seat), -1, true)
			"color":
				# 使う色を選んだ・外した
				if own:
					_push("ui", {"what": "color", "seat": int(e.seat), "c": String(e.c), "on": bool(e.on), "cols": e.cols, "ms": ms}, int(e.seat), -1, true)
			"want":
				_push("want", {"seat": int(e.seat), "cid": String(t.bld.card(int(e.uid)).cid), "owner": int(e.own), "on": bool(e.on)}, int(e.seat), int(pre.n), own)
			"trade":
				_push("trade", {"seat": int(e.a), "with": int(e.b), "gave": _uid_cids(t.bld, e.ga), "got": _uid_cids(t.bld, e.gb), "pool": Cards.pool_id(),
					"bot": bool(e.get("bot", false)), "ms": _now() - _c0}, int(e.a), int(pre.n), own)
			"timeup":
				if pre.has("unready"):
					_push("timeup", {"left": int(pre.left), "unready": pre.unready}, -1, int(pre.n), own)
			"auto":
				_push("move", {"seat": int(e.get("seat", seat)), "auto": true}, int(e.get("seat", seat)), int(pre.n), own)
			"ready":
				if bool(e.get("on", false)):
					_push("ready", {"seat": int(e.seat), "on": true, "ms": _now() - _c0}, int(e.seat), int(pre.n), own)


static func _uid_cids(bl, list: Array) -> Array:
	return list.map(func(u): return String(bl.card(int(u)).cid))


## 二番勝負の置き場の名前：box は left｜right（席から見てどちらの隣か）。
static func _place(seat: int, at: String, with: int) -> String:
	return at if at != "box" else ("left" if with == Swap.left_of(seat) else "right")


## 色の決まりがある卓の、席ごとの色：cols（山に入った色）・cn（色ごとの枚数。無色は ""）・cap（その人の上限）・got（交換で入った札 [札, 色, 山に入れたか]）。
static func _colors(bl, c: int, deck: Array) -> Dictionary:
	var n := {}
	for cid in deck:
		var col := Cards.color(String(cid))
		n[col] = int(n.get(col, 0)) + 1
	var out := {"cols": Cards.colors_in(deck), "cn": n}
	if bl.has_method("color_cap"):
		out["cap"] = int(bl.color_cap(c))
		out["got"] = bl.cards_now().filter(func(x): return int(x.own) == c and bool(x.got)).map(func(x):
			return [String(x.cid), Cards.color(String(x.cid)), int(String(x.at) == "deck")])
	return out


## 4人の山が決まった：席ごとの山・使わなかった札・かかった時間。
static func build_end(t) -> void:
	if not on() or t.bld == null or _b.is_empty():
		return
	var bl = t.bld
	var decks: Array = bl.decks()
	var bench: Array = [bl.bench(0), bl.bench(1)]
	var ms := _now() - _c0
	var seats: Array = []
	for c in 4:
		seats.append({"deck": decks[c], "rar": _rars(decks[c]), "human": bool(t.build_humans()[c])})
		if int(bl.cfg.get("colors", 0)) > 0:
			seats[c].merge(_colors(bl, c, decks[c]))
		if int(bl.cfg.get("charm", 0)) > 0:
			seats[c]["charm"] = bl.pick_of(c)
	_push("build_end", {"mode": String(t.bld_kind), "pool": Cards.pool_id(), "ms": ms, "seats": seats, "unused": bench, "acts": int(t.act_n)}, -1, -1, false)
	_b = {}
	flush()


# ================================================================ 対戦
static func match_start(t, sd: int) -> void:
	if not on() or t.g == null:
		return
	_setup()
	var g = t.g
	var gi := 0
	if not (t.series as Dictionary).is_empty():
		gi = int(t.series.i) + 1
	else:
		_gn += 1
		gi = _gn
	var si: int = (int(t.series.i) + 1) if not (t.series as Dictionary).is_empty() else 0
	_ctx = ("M:%s-%d-%d" % [String(t.room), sd, si]) if bool(t.online) else "M:" + _rand_id()
	_c0 = _now()
	_last_mid = _ctx
	_room_sig = ""
	_room()
	var names: Array = []
	var bots: Array = []
	var decks: Array = []
	var hum := 0
	_m = {"start": {}, "last": [_c0, _c0, _c0, _c0], "down": {}, "hand_sum": [0, 0, 0, 0], "hand_n": [0, 0, 0, 0],
		"unused": [0, 0], "unused_own": [0, 0, 0, 0], "ended": false, "sd": sd}
	for c in 4:
		var l := _ls(c)
		var st: Dictionary = g.s.seats[l]
		var dk: Array = (st.hand as Array).duplicate()
		dk.append_array(st.deck)
		decks.append(dk)
		var nm := String(t.seat_names[l])
		if l == 0 and String(t.my_name) != "":
			nm = String(t.my_name)
		names.append(nm.substr(0, 16))
		bots.append(not bool(t.human[l]))
		if bool(t.human[l]):
			hum += 1
		_m.start[c] = {"deck": dk, "hand": (st.hand as Array).duplicate()}
	var rules: Dictionary = g.cfg.duplicate(true)
	if rules.has("charm"):
		rules["charm"] = range(4).map(func(c): return Charm.two(g, _ls(c)))      # 共通の席の順で書く（decks・names とそろえる）
	_push("match_start", {"game": gi, "online": bool(t.online), "pattern": String(t.game_pattern), "pool": Cards.pool_id(), "pool_ver": PoolVer.tag(Cards.pool_id()), "build": String(t.bld_kind),
		"humans": hum, "duo": t.duo != null and t.duo.on(), "bots": 4 - hum, "first": _ct(int(g.s.first)), "seed": sd, "names": names, "bots_at": bots, "decks": decks,
		"rules": rules, "limit": int(t.game_limit), "me": -1 if bool(t.spectator) else _cs(0), "cn": _names(decks), "hands": _hands()}, -1, -1, false)


## 席ごとの最初の手札（共通の席の順。初手にあった試合の勝率に使う）。
static func _hands() -> Array:
	var out: Array = []
	for c in 4:
		out.append(_m.start[c].hand)
	return out


## 決め手（recap.final）を共通の席・チームに直す：{kind: attack|play|trigger|flip|trap|effect|fatigue, cid, seat, team}。伏せたままの駒は cid "_down"。
static func _final(f: Dictionary) -> Dictionary:
	if f.is_empty():
		return {}
	var d := {"kind": String(f.get("kind", "")), "cid": String(f.get("cid", ""))}
	if f.has("seat") and int(f.seat) >= 0:
		d["seat"] = _cs(int(f.seat))
	if f.has("team"):
		d["team"] = _ct(int(f.team))
	return d


## 札の名前（まとめで読む。札の id は箱ごとに意味が違う）。
static func _names(decks: Array) -> Dictionary:
	var out := {}
	for dk in decks:
		for cid in dk:
			if not out.has(cid):
				out[cid] = String(Cards.get_card(String(cid)).get("name", ""))
	return out


## 当てる直前：出す札（伏せて出す札の正体も）・攻撃する駒・考えた時間。
static func pre(t, a: Dictionary) -> Dictionary:
	if not on() or t.g == null or _m.is_empty():
		return {}
	var g = t.g
	var k := String(a.get("k", ""))
	var p := {"n": int(t.act_n), "at": _now(), "ev": g.events.size(), "turn": int(g.s.turn_no)}
	var seat := int(a.get("seat", -1))
	if k == "play" and seat >= 0 and seat < 4:
		var hs: Array = g.s.seats[seat].hand
		var hi := int(a.get("hi", -1))
		if hi >= 0 and hi < hs.size():
			p["cid"] = String(hs[hi])
	elif k == "charm" and seat >= 0 and seat < 4:
		p["cid"] = Charm.up(g, seat)      # 使ったチャーム（席の番号と向きだけでは、あとから読めない）
	elif k in ["atk", "flip"]:
		var u: Dictionary = g.find_unit(int(a.get("uid", 0)))
		if not u.is_empty():
			p["cid"] = String((u.flags as Dictionary).get("real", u.cid)) if k == "flip" else String(u.cid)
	var tg := int(a.get("target", 0))
	if tg > 0:
		var tu: Dictionary = g.find_unit(tg)
		if not tu.is_empty():
			p["tcid"] = String(tu.cid)
	if k == "end":
		# 手番の終わり：使い残したマナ・手札の枚数（そのチームの席）
		var team := int(g.s.turn_team)
		p["left"] = int(g.s.teams[team].mana)
		var hands := {}
		var own := {}
		for i in 4:
			if (0 if i < 2 else 1) == team:
				hands[i] = (g.s.seats[i].hand as Array).size()
				own[i] = int(g.s.seats[i].get("pmana", 0))
		p["hands"] = hands
		p["own"] = own
		p["team"] = team
	return p


static func act(t, a: Dictionary, ok: bool, p: Dictionary, quiet: bool) -> void:
	if not ok or p.is_empty() or _m.is_empty():
		return
	var g = t.g
	var k := String(a.get("k", ""))
	var seat := int(a.get("seat", -1))
	var ms := 0
	if seat >= 0 and seat < 4:
		ms = int(p.at) - int(_m.last[seat])
		_m.last[seat] = int(p.at)
	if k == "play" and bool(a.get("down", false)) and p.has("cid"):
		_m.down[int(p.ev)] = String(p.cid)      # 伏せて出した札の正体（出来事には "_down" とだけ出る）
	if k == "end":
		var team := int(p.team)
		_m.unused[_ct(team)] = int(_m.unused[_ct(team)]) + int(p.left)
		for i in p.hands:
			var c := _cs(int(i))
			_m.hand_sum[c] = int(_m.hand_sum[c]) + int(p.hands[i])
			_m.hand_n[c] = int(_m.hand_n[c]) + 1
			_m.unused_own[c] = int(_m.unused_own[c]) + int(p.own[i])
		for i in 4:
			_m.last[i] = int(p.at)
	if not quiet:
		var d := {"k": k, "turn": int(p.turn), "ms": ms}
		if seat >= 0:
			d["seat"] = _cs(seat)
		for key in ["hi", "uid", "what", "n"]:
			if a.has(key):
				d[key] = a[key]
		if a.has("target"):
			d["target"] = int(t._flip_t(int(a.target))) if bool(t.online) else int(a.target)
		if a.has("team"):
			d["team"] = _ct(int(a.team))
		if a.has("on"):
			d["on"] = bool(a.on)
		if bool(a.get("down", false)):
			d["down"] = true
		for key in ["cid", "tcid"]:
			if p.has(key):
				d[key] = p[key]
		_push("act", d, _cs(seat) if seat >= 0 else -1, int(p.n), _own(seat if seat >= 0 else 0))
	if bool(g.s.over) and not bool(_m.ended):
		var why := "king"
		if k in ["concede", "resign", "surrender", "giveup"]:
			why = "concede"
		_end(t, why)


## 決着の前に試合をやめた（部屋を出た・対戦をやめた）。
static func abort(t, reason: String = "left") -> void:
	if not on() or _m.is_empty() or bool(_m.ended) or t.g == null:
		return
	_end(t, reason)


## 決着：試合の集計（札ごと・席ごと・言葉ごと）。
static func _end(t, why: String) -> void:
	_m.ended = true
	var g = t.g
	var rc = Recap.of(g.events, int(g.cfg.get("life", 30)), g.cfg)
	if why == "king" and String(rc.final.get("kind", "")) == "fatigue":
		why = "deck"
	var over := bool(g.s.over)
	var cards := _card_stats(g)
	var seats: Array = []
	for c in 4:
		var l := _ls(c)
		var rs: Dictionary = rc.seats[l] if l < (rc.seats as Array).size() else {}
		var hn := int(_m.hand_n[c])
		seats.append({"plays": int(rs.get("plays", 0)), "face": int(rs.get("face", 0)), "kills": int(rs.get("kills", 0)), "own": int(rs.get("own", 0)),
			"mana": 0, "hand_avg": (float(int(_m.hand_sum[c])) / hn) if hn > 0 else 0.0, "own_left": int(_m.unused_own[c]),
			"fatigue": int(g.s.seats[l].fatigue)})
	var mana := _mana_spent(g)
	for c in 4:
		seats[c]["mana"] = int(mana[c])
	var lives := [0, 0]
	for team in 2:
		lives[_ct(team)] = int(g.s.teams[team].life)
	var d := {"winner": _ct(int(g.s.winner)) if over else -1, "reason": why if over or why != "king" else "left", "turns": int(g.s.turn_no),
		"ms": _now() - _c0, "life": lives, "unused": _m.unused, "seats": seats, "words": rc.words, "cards": cards, "over": over, "final": _final(rc.final)}
	_push("match_end", d, -1, -1, false)
	flush()


## 席ごとの、払ったマナ（札を出す・表にする）。
static func _mana_spent(g) -> Array:
	var out := [0, 0, 0, 0]
	for e in g.events:
		var tt := String(e.get("t", ""))
		if (tt == "play" or tt == "flip") and e.has("paid"):
			var pd: Dictionary = e.paid
			var c := _cs(int(e.seat))
			out[c] = int(out[c]) + int(pd.get("gift", 0)) + int(pd.get("own", 0)) + int(pd.get("team", 0))
	return out


static func _bump(st: Dictionary, c: int, cid: String, i: int, n: int) -> Array:
	var key := "%d|%s" % [c, cid]
	if not st.has(key):
		st[key] = [0, 0, 0, -1, 0, 0, 0]
	var r: Array = st[key]
	r[i] = int(r[i]) + n
	return r


## 札ごとの集計 [[共通の席, 札, 山に入っていた, 引いた, 出した, 初めて出した手番, 与えた, 倒した, 倒れた], …]。
## 出来事（g.events）を頭から読む。元の分からないダメージ（疲労など）は数えない。
static func _card_stats(g) -> Array:
	var st := {}      # "席|札" → [in, drawn, played, first, dealt, killed, died]
	for c in 4:
		for cid in _m.start[c].deck:
			_bump(st, c, String(cid), 0, 1)
		for cid in _m.start[c].hand:
			_bump(st, c, String(cid), 1, 1)
	var units := {}        # uid → [共通の席, 札]
	var hit_by := {}       # uid → 最後に傷つけた [席, 札]
	var src = null         # いまの元 [席, 札]
	var atk := {}          # いまの攻撃 {uid, target}
	var turns := [0, 0]
	for i in g.events.size():
		var e: Dictionary = g.events[i]
		match String(e.get("t", "")):
			"turn":
				turns[int(e.team)] = int(turns[int(e.team)]) + 1
				src = null
				atk = {}
			"end":
				src = null
				atk = {}
			"draw":
				_bump(st, _cs(int(e.seat)), String(e.cid), 1, 1)
			"play":
				var cid := String(e.cid)
				if cid == "_down":
					cid = String(_m.down.get(i, "_down"))
				var c := _cs(int(e.seat))
				var r: Array = _bump(st, c, cid, 2, 1)
				if int(r[3]) < 0:
					r[3] = int(turns[0 if int(e.seat) < 2 else 1])
				src = [c, cid]
				atk = {}
			"summon":
				units[int(e.uid)] = [_cs(int(e.seat)), String(e.cid)]
			"flip":
				units[int(e.uid)] = [_cs(int(e.seat)), String(e.cid)]
				src = units[int(e.uid)]
			"attack":
				src = units.get(int(e.uid))
				atk = {"uid": int(e.uid), "target": int(e.target)}
			"trigger", "trap":
				if e.has("cid") and e.has("seat"):
					src = [_cs(int(e.seat)), String(e.cid)]
			"dmg":
				var by = src
				if not atk.is_empty() and int(e.uid) == int(atk.uid) and int(atk.target) > 0:
					by = units.get(int(atk.target))      # 反撃のダメージは、受けた駒の持ち主へ
				if by != null:
					_bump(st, int(by[0]), String(by[1]), 4, int(e.n))
					hit_by[int(e.uid)] = by
			"face":
				if src != null and String(e.get("why", "")) != "fatigue":
					_bump(st, int(src[0]), String(src[1]), 4, int(e.n))
			"die":
				var u = units.get(int(e.uid))
				if u != null:
					_bump(st, int(u[0]), String(u[1]), 6, 1)
				var k = hit_by.get(int(e.uid))
				if k != null and (u == null or (int(k[0]) < 2) != (int(u[0]) < 2)):
					_bump(st, int(k[0]), String(k[1]), 5, 1)
	var out: Array = []
	for key in st:
		var parts: PackedStringArray = String(key).split("|", true, 1)
		var cid := parts[1]
		if cid.begins_with("_"):
			continue
		var r: Array = st[key]
		out.append([int(parts[0]), cid, r[0], r[1], r[2], (null if int(r[3]) < 0 else r[3]), r[4], r[5], r[6]])
	return out


# ================================================================ 画面の出来事・感想
## what：emote（i・text）・say（相方のひとこと）・concede_ask・concede_answer（f-battle）・left・back（切断と復帰）・tut・lab（id・v）
static func ui(what: String, data: Dictionary = {}) -> void:
	if not on():
		return
	_setup()
	var d := data.duplicate()
	d["what"] = what
	_push("ui", d, int(d.get("seat", -1)), -1, false)


static func feel(f: String) -> void:
	if not on() or _last_mid == "":
		return
	_setup()
	var keep := _ctx
	_ctx = _last_mid
	_push("feel", {"feel": f}, -1, -1, true)
	_ctx = keep
	flush()


# ================================================================ 送る係（ノード）
class Pump extends Node:
	var home = null
	var http: HTTPRequest
	var bodies: Array = []
	var busy := false
	var acc := 0.0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		http = HTTPRequest.new()
		http.timeout = 15.0
		add_child(http)
		http.request_completed.connect(_done)

	func _process(delta: float) -> void:
		acc += delta
		if acc >= 60.0:
			acc = 0.0
			if home != null:
				home.flush()

	func send(url: String, body: String) -> void:
		bodies.append([url, body])
		if bodies.size() > 20:
			bodies.pop_front()      # 送れないまま溜まったら古い分から捨てる
		_next()

	func _next() -> void:
		if busy or bodies.is_empty() or http == null:
			return
		var b: Array = bodies.pop_front()
		busy = true
		if http.request(String(b[0]), ["Content-Type: text/plain;charset=UTF-8"], HTTPClient.METHOD_POST, String(b[1])) != OK:
			busy = false

	func _done(_r: int, _code: int, _h, _body) -> void:
		busy = false
		_next()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_WM_CLOSE_REQUEST and home != null:
			home.flush()


## Web：JS の側の貯め場所。区切りで fetch（keepalive）、ページを離れるときは sendBeacon。失敗は黙って捨てる。
const JS_PUMP := """
(function(){
if (window.__tele) return;
var T = {q: [], n: 0, head: '', url: '/log'};
T.push = function(s){ T.q.push(s); T.n += s.length + 1; if (T.n > 200000) T.flush(false); };
T.take = function(max){
  var parts = [], n = T.head.length + 8;
  while (T.q.length && (parts.length === 0 || n + T.q[0].length + 1 < max)) { var s = T.q.shift(); n += s.length + 1; parts.push(s); T.n -= s.length + 1; }
  return T.head + ',"ev":[' + parts.join(',') + ']}';
};
T.flush = function(beacon){
  try {
    while (T.q.length && T.head) {
      var b = T.take(beacon ? 60000 : 240000);
      if (beacon && navigator.sendBeacon && navigator.sendBeacon(T.url, b)) continue;
      fetch(T.url, {method: 'POST', body: b, keepalive: b.length < 60000, headers: {'Content-Type': 'text/plain;charset=UTF-8'}}).catch(function(){});
    }
  } catch (e) {}
  if (T.n < 0) T.n = 0;
};
document.addEventListener('visibilitychange', function(){ if (document.visibilityState === 'hidden') T.flush(true); });
window.addEventListener('pagehide', function(){ T.flush(true); });
window.__tele = T;
})();
"""

## ブラウザの大まかな種類（細かい端末の情報は取らない）。
const JS_BROWSER := """
(function(){ var u = navigator.userAgent || ''; var m = /Mobi|Android|iPhone|iPad/.test(u) ? 'mobile' : 'desktop';
var b = /Edg\\//.test(u) ? 'edge' : /Firefox\\//.test(u) ? 'firefox' : /Chrome\\//.test(u) ? 'chrome' : /Safari\\//.test(u) ? 'safari' : 'other';
return b + '/' + m; })()
"""
