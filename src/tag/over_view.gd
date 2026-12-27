extends Node2D
## 試合のあとの画面：結果の板（勝ち負け・それぞれの一枚・分かれ目の手番＝感想戦の形。LAB「結果の板」で前の形＝ライフの流れ・決め手・二人の働き・この箱の言葉）、総当たりの順位の板、次の一手のボタン。
## 表示だけ（ルールにも通信にも関わらない）。卓（table.gd）の子になり、自分で描き、自分で当たりを見る。
##
## 卓とのつなぎ（look2.gd が仲立ちをする）：
##   OverView.feed(table, e)           卓の _show(e) の頭から、出来事ごとに1回（look2.over_feed）。決着の出来事で板の用意をし、
##                                     出来事の再生が終わって卓が "over" になったら、自分で開く（決着の描き方はここに一本化）
##   OverView.ensure(table)            look2.draw_over から（つなぎ直し・見るだけの人など、決着の出来事を再生しなかったときの予備）
##   OverView.mouse_move(table, p)     マウスが動いた（卓の _move の頭）。この画面が受けたら true
##   OverView.mouse_down(table, p)     押された（卓の _down の頭）。この画面が受けたら true
## 次の一手は、卓のキーをそのまま呼ぶ（R＝もう一戦・次の試合へ／T＝題へ・部屋を出る／Y＝待ち合わせへ）。入口は _advance の1か所。
## 「パターン・山を選び直す」は T（題へ。UI-C と同じ言葉）。題でパターンを選び直す・前の山を捨てる（title_enter）は題の画面（UI-C）の仕事。
## 置き場の約束：この画面が持つのは、結果の板・順位の板・その下の次の一手の列だけ。そこから外れた卓の小さなボタン（table.ui_btns。
##   左上のパターンの名前など）は、暗くせずに上へ描き直し、押すと卓へ通す（_tbl_btns）。板と重なる卓のボタンは出さない。
## 卓の phase が "over" でなくなったら自分で閉じる。総当たりの「試合前の交換」のように、次の試合の前に別の場面をはさむときは、
## 卓がその phase に移ればこの画面は閉じるので、ここは触らなくてよい（ボタンの添え字は _next_text）。
## 重なり順：z_index 80（手札の 60 より上。デッキ作り 100・パターン選び 110・LAB 120 より下）。
## 座標は 1920×1080 で組み、画面が広いときは真ん中へ寄せる。
## 伏せた札の正体は出さない・記録しない（recap.gd の頭。決め手が伏せたままの駒なら、札の裏と「伏せた駒」）。
## 引数 --playlog：ボットだけの試合（--bot）でも遊んだ記録に残す（撮影・確認用）。

const Cards = preload("cards.gd")
const Recap = preload("recap.gd")
const PlayLog = preload("play_log.gd")
const Tele = preload("telemetry.gd")
const PoolVer = preload("pool_ver.gd")
const Patterns = preload("patterns.gd")
const Lab = preload("lab.gd")
const MitoriView = preload("mitori_view.gd")
const BloodView = preload("blood_view.gd")
const TideView = preload("tide_view.gd")
const CardActor = preload("res://src/battle/card_actor.gd")
const U = preload("res://src/battle/util.gd")
const SERIES_PATH := "res://src/tag/series.gd"

const BASE := Vector2(1920, 1080)
const Z := 80
const RES := Vector2(1140, 660)     # 結果の板
const RES_TALK := Vector2(1140, 711) # 感想戦の形の板
const HERO_W := 114.0               # それぞれの一枚
const TURN_W := 66.0                # 分かれ目の手番に出た札
const STAND_W := 540.0              # 順位の板（総当たりのときだけ、右に並ぶ）
const GAP := 24.0
const TOP := 132.0
const PAD := 42.0
const PLOT := Vector2(600, 150)     # ライフの流れの折れ線
const LINE_T := 6.0
const CARD_W := 150.0               # 決め手の札
const BIG_W := 280.0                # 触れたときの大きい札
const ACT_H := 96.0                 # 次の一手のボタン（鉄の枠が上下 18 ずつ取る。残りに2行）
const ROW_X := 162.0                # 「二人の働き」「この箱の言葉」の中身が始まる所（板の左から）
## 出る順（板が開きはじめてからの秒。LAB の「演出の速さ」で進みが変わる）
const T_OPEN := 0.2                 # 板が開く
const T_HEAD := 0.22                # 勝ち負け
const T_KING := 0.34                # 王の残り
const T_CHART0 := 0.42              # 折れ線が左から
const T_CHART1 := 1.08
const T_CARD := 1.12                # 決め手
const T_WORK := 1.3                 # 二人の働き
const T_WORDS := 1.38               # 言葉の回数（1つずつ）
const T_FOOT := 1.62                # 感想・ボタン
## 小さな印（3px の升。X＝塗る）：王に与えたダメージ／倒した駒／出した札
const ICON := {
	"crown": ["X...X...X", "X...X...X", "XX.XXX.XX", "XXXXXXXXX", "XXXXXXXXX", ".........", "XXXXXXXXX"],
	"kill": [".XXXXX.", "XXXXXXX", "X..X..X", "X..X..X", "XXX.XXX", ".XXXXX.", ".X.X.X."],
	"card": ["XXXXX.", "XXXXXX", "XX.XXX", "X...XX", "XX.XXX", "XXXXXX", ".XXXXX"],
}

var table
var look
var top: Node2D                     # 札より上に描く層（触れたときの説明）
var card = null                     # 決め手の札
var big = null                      # 触れたときの大きい札
var rc = null                       # ふり返りの材料（recap.gd）
var _talk := true                   # 感想戦の形か（LAB。板を開くときに決める）
var _heroes: Array = []             # 席ごとの一枚 [{…recap の cards の1つ}]（無い席は {}）
var _peaks: Array = []              # 分かれ目の手番
var _sel := 0                       # 見ている手番
var _acts: Array = []               # 出している札 [{a, id, cid, at（出る秒）, turn（手番の札か）}]
var _g = null                       # いま出している試合
var _open := false
var _peek := false                  # 盤を見ている（板をどけている）
var _t := 0.0                       # 開いてからの秒
var _wait := 1.0                    # 決着の演出（UI-A のとどめ 約2秒）のあとの余韻。ここで板が出始める（astra r2 ⑤：とどめから約3秒）
var _t_end := 0.0                   # ぜんぶ出そろう時刻
var _cues: Array = []               # 音の合図 [[秒, 名前], …]
var _cue_i := 0
var _card_in := false
var _winner := -1
var _life := [0, 0]
var _words: Array = []
var _own_on := false                # この試合に「自分のマナ」の決まりがあるか（人に触れたとき、使った札の枚数を添える）
var _words_shown := 0               # 言葉の列に出ている数（残りは「…」に触れると出る）
var _swing: Dictionary = {}
var _ch: Dictionary = {}            # 折れ線の下ごしらえ
var _ser: Dictionary = {}           # 総当たりの写し（総当たりでなければ空）
var _zones: Array = []              # 当たり [{id, rect, btn, key}]（描くたびに作り直す）
var _hot := ""
var _mouse := Vector2.ZERO
var _sz := Vector2.ZERO
var _log_id := ""                   # 遊んだ記録の、この試合の行
var _feel := ""
var _copied_t := 0.0
var _force_log := false
var _armed_g = null                 # 決着の出来事を見た試合（再生が終わったら開く）
var _two_t := 0.0                   # 二番勝負の中間発表を出してからの秒（30 秒で2戦目へ）
var _two_sent := false
const TWO_AUTO := 30.0
var _tbl_hot := -1                  # 触れている卓のボタン（_tbl_btns の何番目か）
static var _run_id := ""            # この起動の印（遊んだ記録の行を、起動をまたいで取り違えない）


## LAB の項目。見出しは卓の「演出」と同じにする（この登録は卓より先に走るので、新しい見出しを作ると LAB の最初の見出しが変わってしまう）。
static func _static_init() -> void:
	Lab.reg("over_wait", "決着から結果の板が出るまで", 1.0, 0.0, 2.0, 0.1, "演出", "秒")
	Lab.reg_bool("over_talk", "結果の板：感想戦の形（切ると、ライフの流れ）", true, "演出")
	Lab.reg_bool("over_intro", "結果を順に出す（切ると、すぐ全部出る）", true, "演出")


# ================================================================ 卓とのつなぎ
static func _find(t):
	if t == null or not t.has_meta("over_view"):
		return null
	var ov = t.get_meta("over_view")
	return ov if is_instance_valid(ov) else null


static func _make(t):
	var ov = _find(t)
	if ov == null:
		ov = new()
		t.set_meta("over_view", ov)
		t.add_child(ov)
		ov.setup(t)
	return ov


static func ensure(t) -> void:
	_make(t).show_result()


## 卓の _show(e) の頭から（出来事ごと）。決着の出来事を見たら、その試合の板を開く用意をする。開くのは再生が終わってから（_process）。
static func feed(t, e: Dictionary) -> void:
	if String(e.get("t", "")) != "over" or t == null or t.g == null:
		return
	var ov = _make(t)
	ov._armed_g = t.g
	ov.set_process(true)


static func mouse_move(t, p: Vector2) -> bool:
	var ov = _find(t)
	return ov != null and ov._on_move(p)


static func mouse_down(t, p: Vector2) -> bool:
	var ov = _find(t)
	return ov != null and ov._on_down(p)


func setup(t) -> void:
	table = t
	look = t.look
	z_index = Z
	top = Node2D.new()
	top.draw.connect(_draw_top)
	add_child(top)
	for a in OS.get_cmdline_user_args():
		if String(a) == "--playlog":
			_force_log = true
	visible = false
	set_process(false)


## 板を開く（同じ試合でもう開いていれば、何もしない）。
func show_result() -> void:
	var g = table.g
	if g == null or not bool(g.s.over) or String(table.phase) != "over":
		return
	if _open and g == _g:
		return
	_g = g
	_open = true
	_peek = false
	_hot = ""
	_copied_t = 0.0
	_two_t = 0.0
	_two_sent = false
	_sz = table.sz
	visible = true
	set_process(true)
	rc = Recap.of(g.events, int(g.cfg.get("life", 30)), g.cfg)
	_winner = int(g.s.winner)
	_life = [int(g.s.teams[0].life), int(g.s.teams[1].life)]
	_words = rc.word_rows(_pattern().get("kws", []))      # そのパターンの言葉（題の札に出ている言葉）を先に。数は4人の計
	_own_on = int(g.cfg.get("personal_mana", 0)) > 0
	_swing = rc.swing()
	_chart_build()
	_ser = _series_snapshot()
	_talk = bool(Lab.val("over_talk", true))
	_heroes = []
	for seat in 4:
		_heroes.append(rc.best_card(seat))
	_peaks = rc.peaks()
	_sel = maxi(0, rc.turns.size() - 1)
	for i in _peaks:
		if i < rc.turns.size() - 1:      # とどめの手番は言うまでもないので、その前の分かれ目から
			_sel = i
			break
	_make_cards()
	_record()
	# 出方：自動・早送り・LAB で切ったときは、すぐ全部
	var quick: bool = bool(table.instant) or bool(table.auto_run) or not bool(Lab.val("over_intro", true))
	# とどめのあとの余韻はここだけ（卓の over の固定の待ちは無くした）。LAB の演出の速さで縮む（_t は _fx_speed で進む）
	_wait = 0.0 if quick else clampf(float(Lab.val("over_wait", 1.0)), 0.0, 2.0)
	var extra := 0.0
	if not _ser.is_empty():
		extra = 1.7 if bool(_ser.last) else 0.5
	_t_end = _wait + T_FOOT + extra
	_t = _t_end if quick else 0.0
	_cues = [[0.0, "slide"], [T_HEAD, "stamp"], [T_CARD, "place"]]
	if _talk:
		_cues = [[0.0, "slide"], [T_HEAD, "stamp"]]
		for k in 4:
			_cues.append([_hero_at(k), "place"])
	if not _ser.is_empty() and bool(_ser.last):
		_cues.append([T_FOOT + 1.3, "bell"])
	_cue_i = _cues.size() if quick else 0
	_card_in = false
	_place()
	_sync_cards()
	_redraw_all()


func _close() -> void:
	_open = false
	_peek = false
	visible = false
	_g = null
	_zones.clear()
	_free_cards()
	set_process(false)
	# 題・待ち合わせへ出たとき：卓に残った札を片づける（手札は重なり順が高く、題や待ち合わせの画面の上に出てしまう）
	if String(table.phase) in ["title", "code", "lobby"]:
		table._clear_table()
		table._redraw()


func _showing() -> bool:
	return _open and table != null and String(table.phase) == "over" and not bool(table.busy)


func _redraw_all() -> void:
	queue_redraw()
	top.queue_redraw()


## 演出の速さ：卓と同じ値（table.speed＝LAB の「演出の速さ」。--speed= で起動したときはその値）。
func _fx_speed() -> float:
	var sp = table.get("speed") if table != null else null
	return clampf(float(sp) if sp != null else float(Lab.val("fx_speed", 1.0)), 0.25, 4.0)


func _sfx(name: String, vol: float = 0.0) -> void:
	if table.sfx != null:
		table.sfx.play(name, vol)


func _process(delta: float) -> void:
	if _armed_g != null:
		if table.g != _armed_g:
			_armed_g = null       # 別の試合になった（決着の演出の途中で題へ戻った、など）
		elif String(table.phase) == "over" and not bool(table.busy):
			_armed_g = null
			show_result()
	if not _open:
		if _armed_g == null:
			set_process(false)
		return
	if String(table.phase) != "over" or table.g != _g:
		_close()
		return
	if table.sz != _sz:
		_sz = table.sz
		_place()
		_redraw_all()
	if bool(_ser.get("two", false)) and not bool(_ser.last) and _t >= _t_end and not _two_sent:
		var was := int(_two_t)
		_two_t += delta
		if int(_two_t) != was:
			queue_redraw()
		if _two_t >= TWO_AUTO:
			_two_sent = true
			_advance(KEY_R)      # 30 秒たった：自分の「2戦目へ」を押したことにする（全員の画面が押すので、そろって進む）
	if _copied_t > 0.0:
		_copied_t -= delta
		if _copied_t <= 0.0:
			queue_redraw()
	if _t < _t_end:
		_t = minf(_t_end, _t + delta * _fx_speed())
		var bt := _t - _wait
		while _cue_i < _cues.size() and bt >= float(_cues[_cue_i][0]):
			_sfx(String(_cues[_cue_i][1]), -3.0)
			_cue_i += 1
		_sync_cards()
		_redraw_all()


# ================================================================ 入力
func _on_move(p: Vector2) -> bool:
	if not _showing():
		return false
	_mouse = p
	var id := ""
	for i in range(_zones.size() - 1, -1, -1):
		if (_zones[i].rect as Rect2).has_point(p):
			id = String(_zones[i].id)
			break
	var th := -1 if _peek else _tbl_at(p)      # 卓の小さなボタン（触れた印は卓が付ける。ここは描き直すだけ）
	if id != _hot or id == "chart" or th != _tbl_hot:
		_hot = id
		_tbl_hot = th
		_sync_cards()
		_redraw_all()
	return not _peek


func _on_down(p: Vector2) -> bool:
	if not _showing():
		return false
	_mouse = p
	if _peek:
		for z in _zones:
			if String(z.id) == "peek" and (z.rect as Rect2).has_point(p):
				_peek = false
				_sfx("pick")
				_sync_cards()
				_redraw_all()
				return true
		return false
	if _tbl_at(p) >= 0:
		return false      # 板の外の卓の小さなボタン（左上のパターンの名前など）は、卓が受ける
	if _t < _t_end:
		# 出ている途中：押したら、すぐ全部出す
		_t = _t_end
		_cue_i = _cues.size()
		_sync_cards()
		_redraw_all()
		return true
	var hit: Dictionary = {}
	for i in range(_zones.size() - 1, -1, -1):
		if (_zones[i].rect as Rect2).has_point(p):
			hit = _zones[i]
			break
	if hit.is_empty() or not bool(hit.btn):
		return true
	var id := String(hit.id)
	_sfx("pick")
	if id.begins_with("act:"):
		_advance(int(hit.key))
		return true
	if id.begins_with("feel:"):
		var f := id.substr(5)
		_feel = "" if _feel == f else f
		PlayLog.set_feel(_log_id, _feel)
		Tele.feel(_feel)
	elif id.begins_with("turn:"):
		_sel = int(id.get_slice(":", 1))
		_make_turn_cards()
		_sync_cards()
	elif id == "copy":
		PlayLog.copy()
		_copied_t = 1.6
	elif id == "peek":
		_peek = true
		_hot = ""
		_sync_cards()
	_redraw_all()
	return true


## 次の一手の入口（ここだけが卓を進める）。卓のキーをそのまま呼ぶので、キーボードで押したときと同じ道を通る。
func _advance(key: int) -> void:
	table._key(key)


# ================================================================ 材料
func _cname(cid: String) -> String:
	return String(Cards.get_card(cid).get("name", cid))


func _seat_name(seat: int) -> String:
	return String(table.seat_name(seat)) if seat >= 0 and seat < 4 else ""


## いまの試合のパターン {id, name, kws}。卓がパターンを持っていればそれを（UI-C の game_pattern）、無ければ箱から引く。
func _pattern() -> Dictionary:
	var pool := Cards.pool_id()
	for k in ["game_pattern", "pattern_id", "pattern"]:
		var val = table.get(k)
		if val is String and String(val) != "" and Patterns.ids().has(String(val)):
			var d0: Dictionary = Patterns.get_def(String(val))
			return {"id": String(val), "name": String(d0.name), "kws": d0.get("kws", [])}
	# 箱が同じパターンが幾つかあるとき（いつもの箱・＋自分のマナ・横取りの卓）は、試合の決まりが合うものを選ぶ
	var cfg: Dictionary = table.g.cfg if table.g != null else {}
	var best := {}
	var best_n := -1
	for d in Patterns.LIST:
		if String(d.pool) != pool:
			continue
		var ok := true
		var rs: Dictionary = d.get("rules", {})
		for rk in rs:
			if not cfg.has(rk) or str(cfg[rk]) != str(rs[rk]):
				ok = false
		if ok and rs.size() > best_n:
			best = d
			best_n = rs.size()
	if not best.is_empty():
		return {"id": String(best.id), "name": String(best.name), "kws": best.get("kws", [])}
	for p in Cards.pools():
		if String(p.id) == pool:
			return {"id": pool, "name": String(p.name), "kws": []}
	return {"id": pool, "name": pool, "kws": []}


func _build_name() -> String:
	var kind := String(table.bld_kind)
	var names = table.get_script().get_script_constant_map().get("BUILD_NAME", {})
	if names is Dictionary and names.has(kind):
		return String(names[kind])
	return kind


## 遊んだ記録に1行（人が席にいた試合だけ。見るだけ・自動の試合は残さない）。
func _record() -> void:
	_log_id = ""
	_feel = ""
	var played: bool = not bool(table.spectator) and not bool(table.auto_me) and not bool(table.auto_run)
	if not (played or _force_log):
		return
	var g = table.g
	var pat := _pattern()
	if _run_id == "":
		_run_id = "%d.%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec() % 1000000]
	_log_id = PlayLog.add({
		# 同じ試合を二度足さない印（この起動の中で、種・出来事の数・結果が同じなら同じ試合）
		"id": "%s-%s-%d-%d-%d-%d" % [_run_id, str(g.get("_seed")), g.events.size(), _winner, int(_life[0]), int(_life[1])],
		"pattern": String(pat.id), "pattern_name": String(pat.name), "pool": Cards.pool_id(),
		"build": String(table.bld_kind), "build_name": _build_name(), "online": bool(table.online),
		"game": (int(table.series.i) + 1) if not (table.series as Dictionary).is_empty() else 0,
		"result": "win" if _winner == 0 else ("lose" if _winner == 1 else "draw"),
		"turns": rc.rounds(), "life": [maxi(0, int(_life[0])), maxi(0, int(_life[1]))], "words": rc.word_counts(_pattern().get("kws", [])),      # 画面の「この箱の言葉」と同じ言葉・同じ数
		"own": rc.own_plays() if _own_on else -1})
	_feel = PlayLog.feel_of(_log_id)


## 折れ線の下ごしらえ：3px の列ごとの高さ（折れ線の箱の上からの px）。
func _chart_build() -> void:
	var ser: Array = rc.life_series()
	var a: Array = ser[0]
	var b: Array = ser[1]
	var n := a.size() - 1
	var top_v := float(rc.start_life)
	for val in a + b:
		top_v = maxf(top_v, float(val))
	var ya := PackedFloat32Array()
	var yb := PackedFloat32Array()
	if n > 0:
		var cols := int(PLOT.x / 3.0)
		var usable := PLOT.y - LINE_T
		for c in cols + 1:
			var u := float(c) / float(cols) * float(n)
			var i := mini(int(u), n - 1)
			var f := u - float(i)
			ya.append(roundf((usable - clampf(lerpf(float(a[i]), float(a[i + 1]), f), 0.0, top_v) / top_v * usable) / 3.0) * 3.0)
			yb.append(roundf((usable - clampf(lerpf(float(b[i]), float(b[i + 1]), f), 0.0, top_v) / top_v * usable) / 3.0) * 3.0)
	_ch = {"n": n, "max": top_v, "ya": ya, "yb": yb, "va": a, "vb": b}


func _chart_prog(bt: float) -> float:
	return clampf((bt - T_CHART0) / (T_CHART1 - T_CHART0), 0.0, 1.0)


## 折れ線が描かれている途中の、王の残り（描き終えたら本当の値）。
func _life_now(team: int, bt: float) -> int:
	var n := int(_ch.n)
	var prog := _chart_prog(bt)
	if n <= 0 or prog >= 1.0:
		return int(_life[team])
	var vs: Array = _ch.va if team == 0 else _ch.vb
	return int(vs[clampi(int(prog * n), 0, n)])


# ---------------------------------------------------------------- 総当たり
## 人の名前（自分は「あなた」）。
func _pn(p: int) -> String:
	if not _ser.is_empty() and p == int(_ser.me):
		return "あなた"
	return String(table.pname(p))


func _sole_first(S, results: Array, rule: String, p: int) -> bool:
	var rows: Array = S.standings(results, rule)
	return int(rows[0].p) == p and int(rows[1].rank) > 1


## 1位の条件の一言（最後の試合のあとは無し）。Series.can_still_win の答えを言葉にする。
## 「勝たなくても届く」ときだけ、負けても届くのか・引き分けのときだけかを、Series.standings で確かめて言い分ける。
func _cond_text(S, results: Array, rule: String, p: int, x: int) -> String:
	var played := results.size()
	if played >= 3:
		return ""
	var c: Dictionary = S.can_still_win(results, rule, p, x)
	if bool(c.get("clinched", false)):
		return "1位が決まった"
	if not bool(c.get("possible", false)):
		return "もう届かない"
	if played < 2:
		return "1位には、次の勝ちが要る" if bool(c.get("need_win", false)) else "まだ1位を狙える"
	if bool(c.get("need_win", false)):
		var nl := int(c.get("need_life", 0))
		return ("次を勝って、残り %d 以上で1位" % nl) if nl > 1 else "次を勝てば1位"
	var teams: Array = S.pairings(x)[2].teams
	var mine := 0 if (teams[0] as Array).has(p) else 1
	var win_ok := _sole_first(S, results + [{"teams": teams, "winner": mine, "life": [30 if mine == 0 else 0, 30 if mine == 1 else 0]}], rule, p)
	var lose_ok := _sole_first(S, results + [{"teams": teams, "winner": 1 - mine, "life": [1 if mine == 1 else 0, 1 if mine == 0 else 0]}], rule, p)
	if lose_ok:
		return "負けても、1位の目がある"
	return "負けなければ1位" if win_ok else "まだ1位を狙える"      # 勝っても引き分けでも1位


## 総当たりの今を写す {i, last, rule, full, me, rows, conds, cond_all, results, next, next_text}（総当たりでなければ {}）。
## cond_all＝4人とも同じ条件のときの、その一言（1人1行に同じ文を4つ並べない）。
## series.gd と試合ごとの結果があれば、順位・1位の条件まで（full）。無ければ勝ち点だけ。
func _series_snapshot() -> Dictionary:
	var s: Dictionary = table.series
	if s.is_empty():
		return {}
	if String(s.get("type", "")) == "two":
		return _two_snapshot(s)
	var i := int(s.get("i", 0))
	var x := int(s.get("x", 2))
	var rule := String(s.get("rank", "wins"))
	var me_p := -1 if bool(table.spectator) else int(table.who[int(table.c_me)])
	var out := {"i": i, "last": i >= 2, "rule": rule, "full": false, "me": me_p, "rows": [], "conds": {}, "cond_all": "", "results": [], "next": [], "next_text": ""}
	var S = load(SERIES_PATH) if ResourceLoader.exists(SERIES_PATH) else null
	var results = s.get("results")
	if S != null and results is Array and results.size() == i + 1:
		out.full = true
		out.results = results
		for r in S.standings(results, rule):
			out.rows.append({"p": int(r.p), "rank": int(r.rank), "pts": int(r.pts), "wins": int(r.wins), "life": int(r.life)})
		var same := true
		for p in 4:
			out.conds[p] = _cond_text(S, results, rule, p, x)
			same = same and String(out.conds[p]) == String(out.conds[0])
		if same:
			out.cond_all = String(out.conds[0])
	else:
		# 勝ち点だけ（多い順。同じ点は同じ順位）
		out.rule = "points"
		var pts: Array = s.get("pts", [0, 0, 0, 0])
		var ps := [0, 1, 2, 3]
		ps.sort_custom(func(a, b): return int(pts[a]) > int(pts[b]) if int(pts[a]) != int(pts[b]) else a < b)
		for k in 4:
			var rank := k + 1
			if k > 0 and int(pts[ps[k]]) == int(pts[ps[k - 1]]):
				rank = int(out.rows[k - 1].rank)
			out.rows.append({"p": int(ps[k]), "rank": rank, "pts": int(pts[ps[k]]), "wins": 0, "life": 0})
	if i < 2:
		# 次の試合の組み合わせ（人の番号）。自分のいる組を先に
		var y := 5 - x
		var teams: Array = [[0, x], [1, y]] if i == 0 else [[0, y], [1, x]]
		if S != null:
			teams = S.pairings(x)[i + 1].teams
		if me_p >= 0 and not (teams[0] as Array).has(me_p):
			teams = [teams[1], teams[0]]
		out.next = teams
		out.next_text = _next_text(i + 2, teams, me_p)
	return out


## 二番勝負の今 {two, i, last, me, rows, results, next, next_text, full}（設計書 §7.2 中間発表・§7.3 最終順位）。
func _two_snapshot(s: Dictionary) -> Dictionary:
	var i := int(s.get("i", 0))
	var me_p := -1 if bool(table.spectator) else int(table.who[int(table.c_me)])
	var out := {"two": true, "i": i, "last": i >= 1, "rule": "two", "full": false, "me": me_p, "rows": [], "conds": {}, "cond_all": "",
		"results": [], "next": [], "next_text": ""}
	var S = load(SERIES_PATH)
	var results = s.get("results")
	if results is Array and results.size() == i + 1:
		out.full = true
		out.results = results
		out.rows = S.standings_two(results)
	if i < 1:
		var teams: Array = S.pairings_two()[1].teams
		if me_p >= 0 and not (teams[0] as Array).has(me_p):
			teams = [teams[1], teams[0]]
		out.next = teams
		out.next_text = _next_text(2, teams, me_p).replace("第2戦", "2戦目")
	return out


## 「次の試合へ」の添え字（何戦目か・だれと組むか）。試合の前に別の場面をはさむなら、ここに書き足す。
func _next_text(game_no: int, teams: Array, me_p: int) -> String:
	if me_p < 0:
		return "第%d戦" % game_no
	var mine: Array = teams[0]
	var mate := int(mine[1]) if int(mine[0]) == me_p else int(mine[0])
	return "第%d戦・相方は %s" % [game_no, String(table.pname(mate))]


# ---------------------------------------------------------------- 決め手の札
func _free_cards() -> void:
	for a in [card, big]:
		if a != null and is_instance_valid(a):
			a.queue_free()
	card = null
	big = null
	for d in _acts:
		if is_instance_valid(d.a):
			d.a.queue_free()
	_acts = []


# ---------------------------------------------------------------- 感想戦の形の札
func _hero_at(k: int) -> float:
	return T_CHART0 + 0.2 * k


func _hero_rect(k: int) -> Rect2:
	var r := _res_rect()
	return Rect2(r.position + Vector2(PAD + k * 267.0, 237.0), Vector2(HERO_W, _g3(HERO_W * 1.4)))


func _strip_rect() -> Rect2:
	var r := _res_rect()
	return Rect2(r.position + Vector2(PAD, 462.0), Vector2(r.size.x - PAD * 2.0, 42.0))


## 手番の札 j（全部で n 枚）の場所。多いときは重ねて入れる。
func _turn_rect(j: int, n: int) -> Rect2:
	var r := _res_rect()
	var x0 := 330.0
	var step := minf(84.0, (r.size.x - PAD - x0 - TURN_W) / maxf(1.0, n - 1.0))
	return Rect2(r.position + Vector2(x0 + _g3(j * step), 525.0), Vector2(TURN_W, _g3(TURN_W * 1.4)))


func _act(id: String, cid: String, w: float, at: float, turn: bool) -> void:
	var a = CardActor.new()
	a.setup(table, cid, "show", w)
	a.art_play = false
	a.visible = false
	add_child(a)
	move_child(a, top.get_index())      # 説明の層より下
	if cid == "_down":
		a.set_face_down(true)
	_acts.append({"a": a, "id": id, "cid": cid, "at": at, "turn": turn})


func _make_turn_cards() -> void:
	for d in _acts:
		if bool(d.turn):
			d.a.queue_free()
	_acts = _acts.filter(func(d): return not bool(d.turn))
	if _sel < rc.turns.size():
		var ps: Array = rc.turns[_sel].plays
		for j in ps.size():
			_act("tcard:%d" % j, String(ps[j].cid), TURN_W, T_WORK, true)
	_place()


## 触れた札を大きく。伏せた札は出さない。
func _sync_big() -> void:
	var want := ""
	var rect := Rect2()
	for d in _acts:
		if String(d.id) == _hot and String(d.cid) != "_down":
			want = String(d.cid)
			rect = _act_rect(d)
	if big != null and is_instance_valid(big) and (want == "" or String(big.cid) != want):
		big.queue_free()
		big = null
	if want == "":
		return
	if big == null:
		big = CardActor.new()
		big.setup(table, want, "show", BIG_W)
		big.art_play = bool(table.art_touch())
		add_child(big)
	var bh := roundf(BIG_W * 1.4)
	var x := rect.end.x + 30.0 + BIG_W * 0.5 if _big_right(rect) else rect.position.x - 30.0 - BIG_W * 0.5
	big.position = Vector2(x, clampf(rect.get_center().y, bh * 0.5 + 12.0, float(table.sz.y) - bh * 0.5 - 12.0))


func _big_right(rect: Rect2) -> bool:
	return rect.get_center().x < _res_rect().get_center().x


func _act_rect(d: Dictionary) -> Rect2:
	var k := int(String(d.id).get_slice(":", 1))
	return _turn_rect(k, (rc.turns[_sel].plays as Array).size()) if bool(d.turn) else _hero_rect(k)


func _sync_talk() -> void:
	for d in _acts:
		var on: bool = _open and not _peek and (_t - _wait) >= float(d.at)
		if on and not d.a.visible and _t < _t_end:
			d.a.art_mosaic(12.0, 0.0, 0.3)
			d.a.punch(0.1, 0.22)
		d.a.visible = on
	if _open and not _peek and _t >= _t_end:
		_sync_big()
	elif big != null and is_instance_valid(big):
		big.visible = false


func _make_cards() -> void:
	_free_cards()
	if _talk:
		for k in 4:
			if not (_heroes[k] as Dictionary).is_empty():
				_act("hero:%d" % k, String(_heroes[k].cid), HERO_W, _hero_at(k), false)
		_make_turn_cards()
		return
	var cid := String(rc.final.get("cid", ""))
	if cid == "" or Cards.get_card(cid).is_empty():
		return
	card = CardActor.new()
	card.setup(table, cid, "show", CARD_W)
	card.art_play = false
	card.visible = false
	add_child(card)
	move_child(card, 0)                # 説明の層より下
	if cid == "_down":
		card.set_face_down(true)       # 伏せたままの駒：正体は出さない（札の裏だけ）。大きい札も出さない
		return
	big = CardActor.new()
	big.setup(table, cid, "show", BIG_W)
	big.art_play = bool(table.art_touch())
	big.visible = false
	add_child(big)                     # いちばん上（触れたときだけ）


func _card_rect() -> Rect2:
	var r := _res_rect()
	return Rect2(r.position.x + 792.0, r.position.y + 240.0, CARD_W, roundf(CARD_W * 1.4))


func _place() -> void:
	for d in _acts:
		d.a.position = _act_rect(d).get_center()
	if card != null and is_instance_valid(card):
		var cr := _card_rect()
		card.position = cr.get_center()
		if big != null and is_instance_valid(big):
			var bh := roundf(BIG_W * 1.4)
			big.position = Vector2(cr.position.x - 30.0 - BIG_W * 0.5, clampf(cr.get_center().y, bh * 0.5 + 12.0, float(table.sz.y) - bh * 0.5 - 12.0))


func _sync_cards() -> void:
	if _talk:
		_sync_talk()
		return
	if card == null or not is_instance_valid(card):
		return
	var on: bool = _open and not _peek and (_t - _wait) >= T_CARD
	if on and not card.visible:
		card.visible = true
		if not _card_in and _t < _t_end:
			card.art_mosaic(12.0, 0.0, 0.3)
			card.punch(0.1, 0.22)
		_card_in = true
	elif not on and card.visible:
		card.visible = false
	if big != null and is_instance_valid(big):
		big.visible = on and _hot == "card"


# ================================================================ 配置
func _o() -> Vector2:
	var sz: Vector2 = table.sz
	return Vector2(roundf(maxf(0.0, sz.x - BASE.x) / 6.0) * 3.0, roundf(maxf(0.0, sz.y - BASE.y) / 6.0) * 3.0)


func _res_rect() -> Rect2:
	return Rect2(_o() + Vector2(390.0 if _ser.is_empty() else 108.0, TOP), RES_TALK if _talk else RES)


func _stand_rect() -> Rect2:
	var r := _res_rect()
	return Rect2(r.end.x + GAP, r.position.y, STAND_W, r.size.y)


func _zone(id: String, r: Rect2, btn: bool = false, key: int = 0) -> void:
	_zones.append({"id": id, "rect": r, "btn": btn, "key": key})


func _g3(v: float) -> float:
	return roundf(v / 3.0) * 3.0


# ================================================================ 描く
func _draw() -> void:
	U.up = table.ph != null
	_paint()
	U.up = false


## スマホの拡大で写す所：結果の板と、次の一手の列。
func roi() -> Rect2:
	if not _open or _peek:
		return Rect2()
	var a := _area()
	for ar in _action_rects(a):
		a = a.merge(ar[0])
	return a.grow(12.0)


func _paint() -> void:
	_zones.clear()
	if not _open or look == null or rc == null:
		return
	var sz: Vector2 = table.sz
	if _peek:
		_draw_peek(sz)
		return
	var bt := _t - _wait
	if bt < 0.0:
		return
	# 卓を沈める（網の濃さを段で上げる）
	look.dither_rect(self, Rect2(Vector2.ZERO, sz), 14 if bt >= 0.1 else (10 if bt >= 0.05 else 6), look.INK2)
	_draw_tbl_btns()
	var R := _res_rect()
	var S := _stand_rect()
	var ser := not _ser.is_empty()
	if bt < T_OPEN:
		_draw_opening(R, bt / T_OPEN)
		if ser:
			_draw_opening(S, bt / T_OPEN)
		return
	_draw_result(R, bt)
	if ser:
		_draw_stand(S, bt)
	if _t >= _t_end:
		_draw_actions(R.merge(S) if ser else R)


## 板が、まんなかの線から上下に開く（4段）。
func _draw_opening(r: Rect2, k: float) -> void:
	var step := ceilf(clampf(k, 0.05, 1.0) * 4.0) / 4.0
	var h := maxf(12.0, _g3(r.size.y * step * step))
	look.frame_box(self, Rect2(r.position.x, _g3(r.get_center().y - h * 0.5), r.size.x, h), 3.0, 1 if h < 30.0 else 3, look.INK2)


func _sep(a: Vector2, b: Vector2) -> void:
	look.dash_line(self, a, b, 3.0, 3.0, 9.0, Color(look.BONE, 0.3))


func _draw_result(R: Rect2, bt: float) -> void:
	var L = look
	var x0 := R.position.x
	var y0 := R.position.y
	L.board(self, R, "main")
	if bt >= T_HEAD:
		_draw_verdict(R, bt)
	if bt < T_KING:
		return
	_draw_kings(R, bt)
	_sep(Vector2(x0 + PAD, y0 + 186.0), Vector2(R.end.x - PAD, y0 + 186.0))
	if _talk:
		_draw_heroes(R, bt)
		if bt >= T_WORK:
			_draw_turns(R)
		if bt >= T_FOOT:
			_sep(Vector2(x0 + PAD, R.end.y - 63.0), Vector2(R.end.x - PAD, R.end.y - 63.0))
			_draw_foot(R)
		return
	_draw_chart(R, bt)
	_draw_final(R, bt)
	if bt < T_WORK:
		return
	_sep(Vector2(x0 + PAD, y0 + 486.0), Vector2(R.end.x - PAD, y0 + 486.0))
	_draw_work(R)
	_draw_words(R, bt)
	if bt < T_FOOT:
		return
	_sep(Vector2(x0 + PAD, y0 + 597.0), Vector2(R.end.x - PAD, y0 + 597.0))
	_draw_foot(R)


## 勝ち負け：勝ち＝骨色の板に紺の字（塗り）／負け＝枠だけ／引き分け＝点線の枠。色でなく形で分ける。
func _draw_verdict(R: Rect2, bt: float) -> void:
	var L = look
	var word := "勝ち" if _winner == 0 else ("負け" if _winner == 1 else "引き分け")
	var tw: float = U.tsize(L.f_head, word, 96).x + 6.0
	var pr := Rect2(L.snap(R.position + Vector2(PAD, 30.0)), L.snap(Vector2(tw + 72.0, 108.0)))
	var solid := _winner == 0
	if bt < T_HEAD + 0.07:
		solid = not solid         # 出た瞬間だけ、裏返しで1コマ
	var kk := (bt - T_HEAD) / 0.34      # 押した印から、枠が外へ走る
	if kk < 1.0 and L.plate_kind == "frame":
		for i in 3:
			var q := kk * 1.5 - i * 0.2
			if q > 0.0 and q < 1.0:
				L.stair_frame(self, pr.grow(roundf(q * 12.0) * 3.0), 3.0, 3, Color(L.BONE if _winner != 1 else L.C_FOE, 1.0 - q))
	var wc := pr.get_center() - Vector2(0, 6.0)      # 字の見た目のまんなかは、行のまんなかより少し下にある
	if solid:
		L.stair(self, pr, 3.0, 3, L.BONE)
		L.tc_bold(self, L.f_head, wc, word, 96, L.INK2)
	else:
		L.stair(self, pr, 3.0, 3, L.INK2)
		if _winner < 0:
			L.dash_rect(self, pr, 3.0, 9.0, 6.0, L.BONE)
		else:
			L.stair_frame(self, pr, 3.0, 3, L.BONE)
		L.tc_bold(self, L.f_head, wc, word, 96, L.BONE)
	var line: Array = BloodView.end_line(_winner) if BloodView.on() else TideView.end_line(_winner) if TideView.on() else MitoriView.end_line(_winner)      # 看取られた太陽：決着の一言（2行。王の残りに当たるときは出さない）
	for i in line.size():
		if pr.end.x + 36.0 + U.tsize(L.f_head, String(line[i]), 32).x < R.end.x - PAD - 550.0:
			L.tl(self, L.f_head, Vector2(pr.end.x + 36.0, wc.y - 12.0 + i * 39.0), String(line[i]), 32, L.BONE)
	# 添え書き：手番の数・パターン・作り方
	var pat := _pattern()
	var bits: Array = ["%d 手番" % rc.rounds()]
	if _g != null and String(_g.s.get("why", "")) == "concede":
		bits.append("投了")      # f-battle の投了（g.s.why。無ければ出さない）
	if bool(_ser.get("two", false)):
		bits.append("二番勝負 %d戦目" % (int(_ser.i) + 1))
	elif not _ser.is_empty():
		bits.append("総当たり 第%d戦" % (int(_ser.i) + 1))
	bits.append(String(pat.name) + " " + PoolVer.tag(Cards.pool_id()))
	if _ser.is_empty():
		bits.append(_build_name())
	L.tl(self, L.f_body, Vector2(pr.position.x + 3.0, R.position.y + 162.0), L.clip16("　／　".join(PackedStringArray(bits)), R.size.x - PAD * 2.0 - 450.0), 16, L.BONE_SOFT)


## 両チームの王の残り：大きい数字と、1点ずつの升の棒。倒れた王は、王冠が横倒しになる。
func _draw_kings(R: Rect2, bt: float) -> void:
	var L = look
	var start := maxi(1, int(rc.start_life))
	var cell := clampf(floorf(270.0 / float(start) / 3.0) * 3.0, 3.0, 12.0)      # 1点の升（ライフ 30 で 9px）
	var gap := 3.0 if cell >= 6.0 else 0.0                                       # 升が細いときは、すき間なし
	var kx := R.end.x - PAD - 269.0 - cell * float(start) + gap
	for team in 2:
		var cy := R.position.y + 57.0 + team * 66.0
		var col: Color = L.C_ALLY if team == 0 else L.C_FOE
		var life := maxi(0, _life_now(team, bt))
		var dead: bool = life <= 0
		var cc := Vector2(kx + 30.0, cy)
		if dead:
			draw_set_transform(cc + Vector2(0, 6.0), PI * 0.5, Vector2.ONE)
			L._crown_pix(self, Vector2.ZERO, 4.0, 0.5, false, true)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			L._crown_pix(self, cc, 4.0, 1.0, false, true)
		L.tl(self, L.f_body, Vector2(kx + 78.0, cy), "味方の王" if team == 0 else "敵の王", 16, col)
		var ns := str(life)
		var nsz: Vector2 = L.pnum_size(ns, 7.0)
		L.pnum(self, Vector2(kx + 245.0 - nsz.x * 0.5, cy), ns, 7.0, Color(L.BONE, 0.45) if dead else L.BONE)
		# 棒：1点が1升。残っているぶんは塗り、失ったぶんは点
		var bx := kx + 269.0
		for i in start:
			var r := Rect2(bx + i * cell, cy - 12.0, cell - gap, 24.0)
			if i < life:
				draw_rect(r, col)
			else:
				draw_rect(Rect2(r.position.x, cy - 1.5, r.size.x, 3.0), Color(col, 0.45))


## それぞれの一枚：4人に1枚ずつ、いちばん働いた札と、その働き（重い順に3つまで）。左の二人が味方、右の二人が敵。
func _draw_heroes(R: Rect2, bt: float) -> void:
	var L = look
	L.tl(self, L.f_body, R.position + Vector2(PAD, 204.0), "それぞれの一枚", 16, L.BONE_SOFT)
	for k in 4:
		if bt < _hero_at(k):
			return
		var cr := _hero_rect(k)
		var tx := cr.end.x + 12.0
		var tw := 267.0 - HERO_W - 24.0
		var who: String = L.clip16(_seat_name(k), tw - 18.0)
		var tr: Rect2 = L.col_tag(self, Vector2(tx + (L.tw16(who) + 18.0) * 0.5, cr.position.y + 12.0), who, 16, L.C_ALLY if k < 2 else L.C_FOE)
		_zone("work:%d" % k, tr.grow(6.0))
		var c: Dictionary = _heroes[k]
		if c.is_empty():
			L.dash_rect(self, cr, 3.0, 6.0, 6.0, Color(L.BONE, 0.35))
			L.tl(self, L.f_body, Vector2(tx, cr.position.y + 45.0), "札は出ず", 16, L.BONE_SOFT)
			continue
		var ty := cr.position.y + 42.0
		for ln in (L.split_name(_cname(String(c.cid)), maxi(4, int(tw / U.tsize(L.f_head, "あ", 16).x))) as Array).slice(0, 2):
			L.tl(self, L.f_head, Vector2(tx, ty), L.clip16(String(ln), tw), 16, L.BONE)
			ty += 21.0
		ty = cr.position.y + 93.0
		var rows: Array = rc.deeds(c)
		if int(c.fin) > 0:
			L.inv_tag(self, Vector2(tx + 33.0, ty), "決め手", 16)
			ty += 27.0
		for row in rows.slice(0, 2 if int(c.fin) > 0 else 3):
			var ns := str(int(row[1]))
			var nw: float = L.pnum_size(ns, 3.0).x
			var lab: String = L.clip16(String(row[0]), tw - nw)
			L.tl(self, L.f_body, Vector2(tx, ty), lab, 16, L.BONE_SOFT)
			var nx := maxf(tw - nw * 0.5, U.tsize(L.f_body, lab, 16).x + 9.0 + nw * 0.5)      # スマホの字（22）では「受けた攻撃」が右の端まで来る
			L.pnum(self, Vector2(tx + nx, ty), ns, 3.0, L.C_ATK if String(row[0]) == "王へ" else L.BONE)
			ty += 27.0
		_zone("hero:%d" % k, cr)


## 分かれ目をたどる：手番の列（高さ＝動きの大きさ、色＝動いた側、三角＝分かれ目）と、選んだ手番に出た札。
func _draw_turns(R: Rect2) -> void:
	var L = look
	_sep(R.position + Vector2(PAD, 417.0), Vector2(R.end.x - PAD, R.position.y + 417.0))
	L.tl(self, L.f_body, R.position + Vector2(PAD, 432.0), "分かれ目をたどる", 16, L.BONE_SOFT)
	L.t_r(self, L.f_body, Vector2(R.end.x - PAD, R.position.y + 432.0), "手番を押すと、出た札が見える", 16, Color(L.BONE, 0.45))
	var n: int = rc.turns.size()
	if n == 0:
		return
	var S := _strip_rect()
	var step := minf(60.0, S.size.x / float(n))
	var most := 1.0
	for i in n:
		most = maxf(most, rc.impact(i))
	for i in n:
		var x := _g3(S.position.x + i * step)
		var w := _g3(S.position.x + (i + 1) * step) - x - 3.0
		var cell := Rect2(x, S.position.y, w, S.size.y)
		var col: Color = L.C_ALLY if int(rc.turns[i].team) == 0 else L.C_FOE
		var on := i == _sel
		draw_rect(cell, Color(L.BONE, 0.2 if on else (0.13 if _hot == "turn:%d" % i else 0.05)))
		var h := maxf(3.0, _g3(rc.impact(i) / most * 30.0))
		draw_rect(Rect2(x, S.end.y - h, w, h), col if on or _peaks.has(i) else Color(col, 0.5))
		if on:
			L.stair_frame(self, cell.grow(3.0), 3.0, 0, L.BONE)
		if _peaks.has(i):
			for q in 3:      # 下向きの三角（列のすぐ上）
				draw_rect(Rect2(_g3(cell.get_center().x) - 7.5 + q * 3.0, S.position.y - 12.0 + q * 3.0, 15.0 - q * 6.0, 3.0), L.BONE)
		_zone("turn:%d" % i, Rect2(x, S.position.y - 9.0, w + 3.0, S.size.y + 15.0), true)
	# 選んだ手番
	var t: Dictionary = rc.turns[_sel]
	var tx := R.position.x + PAD
	var ty := R.position.y + 531.0
	var ours := int(t.team) == 0
	L.tl(self, L.f_head, Vector2(tx, ty), "%d 手番目　%s" % [_sel / 2 + 1, "味方の番" if ours else "敵の番"], 16, L.C_ALLY if ours else L.C_FOE)
	ty += 27.0
	var ser: Array = rc.life_series()
	var any := false
	for team in [1, 0]:
		var a := maxi(0, int(ser[team][_sel]))
		var b := maxi(0, int(ser[team][_sel + 1]))
		if a != b:
			any = true
			L.tl(self, L.f_body, Vector2(tx, ty), "%s　%d → %d" % ["味方の王" if team == 0 else "敵の王", a, b], 16, L.BONE)
			ty += 24.0
	for team in [1, 0]:
		if int(t.lost[team]) > 0:
			any = true
			L.tl(self, L.f_body, Vector2(tx, ty), "%s　%d 体倒れた" % ["味方の駒" if team == 0 else "敵の駒", int(t.lost[team])], 16, L.BONE_SOFT)
			ty += 24.0
	if not any:
		L.tl(self, L.f_body, Vector2(tx, ty), "王も駒も無傷", 16, L.BONE_SOFT)
	var ps: Array = t.plays
	if ps.is_empty():
		L.tl(self, L.f_body, R.position + Vector2(330.0, 570.0), "札は出なかった", 16, L.BONE_SOFT)
	for j in ps.size():
		var cr := _turn_rect(j, ps.size())
		var seat := int(ps[j].seat)
		var gap := (_turn_rect(1, ps.size()).position.x - _turn_rect(0, ps.size()).position.x) if ps.size() > 1 else 84.0
		if seat >= 0:
			L.tl(self, L.f_body, Vector2(cr.position.x, cr.end.y + 15.0), L.clip16(_seat_name(seat), gap - 6.0), 16, L.C_ALLY if seat < 2 else L.C_FOE)
		_zone("tcard:%d" % j, cr)


func _plot_rect(R: Rect2) -> Rect2:
	return Rect2(R.position + Vector2(96.0, 279.0), PLOT)


## ライフの流れ：手番ごとの両チームのライフ（味方＝水色、敵＝赤）。左から描かれる。
func _draw_chart(R: Rect2, bt: float) -> void:
	var L = look
	var P := _plot_rect(R)
	var soft := Color(L.BONE, 0.45)
	L.tl(self, L.f_body, Vector2(R.position.x + PAD, R.position.y + 216.0), "ライフの流れ", 16, L.BONE_SOFT)
	# 色の意味は、ここで一度だけ
	var lx := P.end.x + 3.0
	L.t_r(self, L.f_body, Vector2(lx, R.position.y + 216.0), "敵", 16, L.BONE_SOFT)
	lx -= 16.0 + 9.0 + 12.0
	draw_rect(Rect2(lx, R.position.y + 216.0 - 6.0, 12.0, 12.0), L.C_FOE)
	lx -= 18.0
	L.t_r(self, L.f_body, Vector2(lx, R.position.y + 216.0), "味方", 16, L.BONE_SOFT)
	lx -= 32.0 + 9.0 + 12.0
	draw_rect(Rect2(lx, R.position.y + 216.0 - 6.0, 12.0, 12.0), L.C_ALLY)
	# 軸：上の点線が最初のライフ、下の線が 0
	L.dash_line(self, P.position, Vector2(P.end.x, P.position.y), 3.0, 3.0, 9.0, Color(L.BONE, 0.22))
	draw_rect(Rect2(P.position.x, P.end.y, P.size.x + 3.0, 3.0), Color(L.BONE, 0.6))
	L.t_r(self, L.f_body, Vector2(P.position.x - 12.0, P.position.y + 3.0), str(int(_ch.max)), 16, soft)
	L.t_r(self, L.f_body, Vector2(P.position.x - 12.0, P.end.y - 3.0), "0", 16, soft)
	var n := int(_ch.n)
	if n <= 0:
		return
	for i in range(0, n + 1, 2):
		draw_rect(Rect2(_g3(P.position.x + float(i) / float(n) * P.size.x), P.end.y + 3.0, 3.0, 6.0), Color(L.BONE, 0.4))
	L.tl(self, L.f_body, Vector2(P.position.x, P.end.y + 27.0), "はじめ", 16, soft)
	L.t_r(self, L.f_body, Vector2(P.end.x + 3.0, P.end.y + 27.0), "%d 手番" % rc.rounds(), 16, soft)
	_zone("chart", P.grow(6.0))
	if bt < T_CHART0:
		return
	var prog := _chart_prog(bt)
	var ya: PackedFloat32Array = _ch.ya
	var yb: PackedFloat32Array = _ch.yb
	var cols := ya.size() - 1
	var upto := int(floorf(float(cols) * prog))
	# いちばん大きく動いた手番（線が届いたら出る。線の下に点線を敷く）
	var sw_on := false
	var sx := 0.0
	var sw_col: Color = L.BONE
	if not _swing.is_empty():
		var frac := (float(int(_swing.i)) + 0.5) / float(n)
		sx = _g3(P.position.x + frac * P.size.x)
		sw_on = prog >= frac
		var seat := int(_swing.seat)
		sw_col = L.BONE if seat < 0 else (L.C_ALLY if seat < 2 else L.C_FOE)
		if sw_on:
			L.dash_line(self, Vector2(sx, R.position.y + 264.0), Vector2(sx, P.end.y), 3.0, 3.0, 6.0, Color(sw_col, 0.7))
	# 折れ線（3px の升で階段に。二本が重なる所は、交互に見せる）
	for c in upto + 1:
		var x := P.position.x + c * 3.0
		var p := maxi(0, c - 1)
		var same: bool = ya[c] == yb[c] and ya[p] == yb[p]
		for team in [1, 0]:
			if same and team == 0 and (c / 3) % 2 == 1:
				continue
			var ys: PackedFloat32Array = ya if team == 0 else yb
			var y0 := minf(ys[p], ys[c])
			var y1 := maxf(ys[p], ys[c]) + LINE_T
			draw_rect(Rect2(x, P.position.y + y0, 6.0, y1 - y0), L.C_ALLY if team == 0 else L.C_FOE)
	# 線の先
	var ea := P.position.y + ya[upto]
	var eb := P.position.y + yb[upto]
	var hx := P.position.x + upto * 3.0
	if prog < 1.0:
		draw_rect(Rect2(hx, eb - 3.0, 6.0, 12.0), L.BONE)
		draw_rect(Rect2(hx, ea - 3.0, 6.0, 12.0), L.BONE)
	else:
		draw_rect(Rect2(hx - 3.0, eb - 3.0, 9.0, 12.0), L.C_FOE)
		draw_rect(Rect2(hx - 3.0, ea - 3.0, 9.0, 12.0), L.C_ALLY)
		# 終わりの値（近いときは上下に離す）
		var la := ea + 3.0
		var lb := eb + 3.0
		if absf(la - lb) < 27.0:
			var mid := (la + lb) * 0.5
			var up_a := la < lb or (la == lb and _winner != 1)
			la = _g3(mid + (-13.5 if up_a else 13.5))
			lb = _g3(mid + (13.5 if up_a else -13.5))
		var sa := str(maxi(0, int(_life[0])))
		var sb := str(maxi(0, int(_life[1])))
		L.pnum(self, Vector2(P.end.x + 21.0 + L.pnum_size(sa, 3.0).x * 0.5, la), sa, 3.0, L.C_ALLY)
		L.pnum(self, Vector2(P.end.x + 21.0 + L.pnum_size(sb, 3.0).x * 0.5, lb), sb, 3.0, L.C_FOE)
	if sw_on:
		var nm := "山切れ" if String(_swing.cid) == "" else _cname(String(_swing.cid))
		var text := "%s　-%d" % [L.clip_chars(nm, 14), int(_swing.n)]
		var tw: float = L.tw16(text) + 18.0
		var cx := clampf(sx + 1.5, P.position.x + tw * 0.5, P.end.x - tw * 0.5)
		var cr: Rect2 = L.col_tag(self, Vector2(cx, R.position.y + 249.0), text, 16, sw_col)
		_zone("swing", cr)


## 決め手：最後に王を 0 にした札の小さい絵・名前・何で何点・出した人。
func _draw_final(R: Rect2, bt: float) -> void:
	var L = look
	var cr := _card_rect()
	var x := cr.position.x
	_sep(Vector2(x - 24.0, R.position.y + 207.0), Vector2(x - 24.0, R.position.y + 465.0))
	L.tl(self, L.f_body, Vector2(x, R.position.y + 216.0), "決め手", 16, L.BONE_SOFT)
	if bt < T_CARD:
		return
	var f: Dictionary = rc.final
	var tx := cr.end.x + 18.0
	var tw := R.end.x - PAD - tx
	var ty := cr.position.y + 12.0
	if f.is_empty():
		L.dash_rect(self, cr, 3.0, 6.0, 6.0, Color(L.BONE, 0.35))
		L.tl(self, L.f_body, Vector2(tx, ty), "—", 16, L.BONE_SOFT)
		return
	if String(f.get("kind", "")) == "fatigue":
		# 札ではなく、山切れで倒れた
		L.dash_rect(self, cr, 3.0, 6.0, 6.0, Color(L.BONE, 0.5))
		L.tc_bold(self, L.f_head, cr.get_center() - Vector2(0, 9.0), "山切れ", 32, L.BONE)
		L.tc(self, L.f_body, cr.get_center() + Vector2(0, 30.0), "引く札が無い", 16, L.BONE_SOFT)
		L.tl(self, L.f_head, Vector2(tx, ty), "山が尽きて、", 16, L.BONE)
		L.tl(self, L.f_head, Vector2(tx, ty + 24.0), "王が倒れた", 16, L.BONE)
		return
	if card == null or not is_instance_valid(card):
		# 元の札が分からない効果（札の絵は出さず、何点だったかだけ）
		L.dash_rect(self, cr, 3.0, 6.0, 6.0, Color(L.BONE, 0.35))
		L.tc(self, L.f_body, cr.get_center(), "—", 16, L.BONE_SOFT)
	else:
		for ln in L.split_name(_cname(String(f.cid)), maxi(4, int(tw / 16.0))):
			L.tl(self, L.f_head, Vector2(tx, ty), L.clip16(String(ln), tw), 16, L.BONE)
			ty += 24.0
		ty += 18.0
	# 何で、何点
	L.tl(self, L.f_body, Vector2(tx, ty), "攻撃で" if String(f.kind) == "attack" else "効果で", 16, L.BONE_SOFT)
	var ns := str(int(f.n))
	L.pnum(self, Vector2(tx + (60.0 if not U.up else 78.0) + L.pnum_size(ns, 4.0).x * 0.5, ty), ns, 4.0, L.C_ATK)
	ty += 45.0
	# だれが
	var seat := int(f.seat)
	if seat >= 0:
		var who: String = L.clip16(_seat_name(seat), tw - 18.0)
		var ww: float = L.tw16(who) + 18.0
		var wr: Rect2 = L.col_tag(self, Vector2(tx + ww * 0.5, ty), who, 16, L.C_ALLY if seat < 2 else L.C_FOE)
		if wr.end.x + 6.0 + 32.0 <= R.end.x - PAD:
			L.tl(self, L.f_body, Vector2(wr.end.x + 6.0, ty), "の札", 16, L.BONE_SOFT)
	_zone("card", cr)


func _icon(kind: String, p: Vector2, col: Color) -> float:
	var rows: Array = ICON[kind]
	var o := Vector2(p.x, p.y - rows.size() * 1.5)
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			if row[x] == "X":
				draw_rect(Rect2(o + Vector2(x, y) * 3.0, Vector2(3.0, 3.0)), col)
	return float(String(rows[0]).length()) * 3.0


func _stat(kind: String, x: float, y: float, n: int, col: Color) -> float:
	x += _icon(kind, Vector2(x, y), Color(look.BONE, 0.7)) + 9.0
	var ns := str(n)
	var w: float = look.pnum_size(ns, 3.0).x
	look.pnum(self, Vector2(x + w * 0.5, y), ns, 3.0, col)
	return x + w


## 味方ひとりぶんの幅（名前の札＋印と数字3つ）。名前は chars 字まで。
func _work_w(seat: int, chars: int) -> float:
	var L = look
	var st: Dictionary = rc.seats[seat]
	var w: float = L.tw16(L.clip_chars(_seat_name(seat), chars)) + 18.0
	w += 15.0 + 27.0 + 9.0 + L.pnum_size(str(int(st.face)), 3.0).x
	w += 18.0 + 21.0 + 9.0 + L.pnum_size(str(int(st.kills)), 3.0).x
	w += 18.0 + 18.0 + 9.0 + L.pnum_size(str(int(st.plays)), 3.0).x
	return w


## 二人の働き：味方の二人に、印＋数字を3つずつ（王に与えたダメージ・倒した駒・出した札）。敵の二人は、触れたときだけ。
func _draw_work(R: Rect2) -> void:
	var L = look
	var y := R.position.y + 522.0
	L.tl(self, L.f_body, Vector2(R.position.x + PAD, y), "二人の働き", 16, L.BONE_SOFT)
	var x := R.position.x + ROW_X + (36.0 if U.up else 0.0)
	# 名前が長いときは、1行に入るまで短くする（[味方の字数, 敵の字数]）
	var cut: Array = [8, 8]
	for c in [[8, 8], [8, 4], [6, 4], [5, 3], [4, 3], [3, 2]]:
		cut = c
		var need := _work_w(0, int(c[0])) + 36.0 + _work_w(1, int(c[0])) + 24.0
		for seat in [2, 3]:
			need += L.tw16(L.clip_chars(_seat_name(seat), int(c[1]))) + 18.0 + 12.0
		if need <= R.end.x - PAD - x:
			break
	for seat in [0, 1]:
		var st: Dictionary = rc.seats[seat]
		var nm: String = L.clip_chars(_seat_name(seat), int(cut[0]))
		var w: float = L.tw16(nm) + 18.0
		var tr: Rect2 = L.col_tag(self, Vector2(x + w * 0.5, y), nm, 16, L.C_ALLY)
		var xe := _stat("crown", tr.end.x + 15.0, y, int(st.face), L.C_ATK)
		xe = _stat("kill", xe + 18.0, y, int(st.kills), L.BONE)
		xe = _stat("card", xe + 18.0, y, int(st.plays), L.BONE)
		_zone("work:%d" % seat, Rect2(tr.position.x - 6.0, y - 18.0, xe - tr.position.x + 12.0, 36.0))
		x = xe + 36.0
	var fx := R.end.x - PAD
	for seat in [3, 2]:
		var fn: String = L.clip_chars(_seat_name(seat), int(cut[1]))
		var fw: float = L.tw16(fn) + 18.0
		var fr := Rect2(L.snap(Vector2(fx - fw, y - 12.0)), Vector2(_g3(fw), 24.0))
		var hot := _hot == "foe:%d" % seat
		L.stair_frame(self, fr, 3.0, 1, L.C_FOE if hot else Color(L.C_FOE, 0.55))
		L.tc(self, L.f_head, fr.get_center(), fn, 16, L.C_FOE if hot else Color(L.C_FOE, 0.7))
		_zone("foe:%d" % seat, fr.grow(6.0))
		fx = fr.position.x - 12.0


## この箱の言葉：条件つきの効果と新しいキーワードが、この試合で何回働いたか。0 回は薄く。
## 1列に入りきらないぶんは「…」にまとめ、触れると残りが出る（_words_shown＝列に出ている数）。
func _draw_words(R: Rect2, bt: float) -> void:
	var L = look
	var y := R.position.y + 564.0
	L.tl(self, L.f_body, Vector2(R.position.x + PAD, y), "この箱の言葉", 16, L.BONE_SOFT)
	var x := R.position.x + ROW_X + (36.0 if U.up else 0.0)
	var lim := R.end.x - PAD
	_words_shown = _words.size()
	if _words.is_empty():
		L.tl(self, L.f_body, Vector2(x, y), "この箱に、条件つきの言葉は無い", 16, Color(L.BONE, 0.4))
		return
	# 回数は両チーム4人の計（一人の成果に見せない）。列の右端に小さく
	var note := "回数は4人計"
	lim -= L.tw16(note) + 24.0
	if bt >= T_WORDS:
		L.t_r(self, L.f_body, Vector2(R.end.x - PAD, y), note, 16, Color(L.BONE, 0.45))
	var step := minf(0.07, (T_FOOT - T_WORDS) / float(_words.size()))      # いくつあっても、感想の帯が出るまでに出そろう
	for k in _words.size():
		if bt < T_WORDS + k * step:
			break
		var wd: Dictionary = _words[k]
		var nm := String(wd.name)
		var on: bool = int(wd.n) > 0
		var tw: float = L.tw16(nm) + 18.0
		var ns := str(int(wd.n))
		var nw: float = L.pnum_size(ns, 3.0).x
		var more := 0.0 if k == _words.size() - 1 else 48.0      # あとに続くなら、「…」の場所を残す
		if x + tw + 9.0 + nw + 19.0 + more > lim:
			_words_shown = k
			var mr := Rect2(L.snap(Vector2(x, y - 12.0)), Vector2(36.0, 24.0))
			var hot := _hot == "words_more"
			L.stair_frame(self, mr, 3.0, 1, L.BONE if hot else Color(L.BONE, 0.45))
			for d in 3:
				draw_rect(Rect2(mr.position.x + 9.0 + d * 6.0, mr.get_center().y - 1.5, 3.0, 3.0), L.BONE)
			_zone("words_more", mr.grow(6.0))
			break
		var r: Rect2
		if on:
			r = L.inv_tag(self, Vector2(x + tw * 0.5, y), nm, 16)
		else:
			r = Rect2(L.snap(Vector2(x, y - 12.0)), Vector2(_g3(tw), 24.0))
			L.dash_rect(self, r, 3.0, 3.0, 3.0, Color(L.BONE, 0.4))
			L.tc(self, L.f_head, r.get_center(), nm, 16, Color(L.BONE, 0.45))
		L.pnum(self, Vector2(r.end.x + 9.0 + nw * 0.5, y), ns, 3.0, L.BONE if on else Color(L.BONE, 0.35))
		L.tl(self, L.f_body, Vector2(r.end.x + 9.0 + nw + 3.0, y + 3.0), "回", 16, Color(L.BONE, 0.6 if on else 0.3))
		_zone("word:%d" % k, Rect2(r.position.x - 3.0, y - 18.0, r.size.x + 9.0 + nw + 25.0, 36.0))
		x = r.end.x + 9.0 + nw + 19.0 + 27.0


## 小さいボタン（感想・記録・盤を見る）。on＝選んでいる。min_w＝字が変わっても幅を保つとき。戻り値は四角。
func _small_btn(id: String, x: float, y: float, label: String, on: bool, from_right: bool = false, min_w: float = 0.0) -> Rect2:
	var L = look
	var w := _g3(maxf(min_w, L.tw16(label) + 30.0))
	var r := Rect2(L.snap(Vector2(x - w if from_right else x, y - 18.0)), Vector2(w, 36.0))
	var hot := _hot == id
	L.m_btn(self, r, label, "on" if on else "tab", hot)
	_zone(id, r, true)
	return r


## 板の下の帯：感想（押さなくても進める）と、遊んだ記録のコピー、盤を見る。
func _draw_foot(R: Rect2) -> void:
	var L = look
	var y := R.end.y - 30.0
	var x := R.position.x + PAD
	if _log_id != "":
		L.tl(self, L.f_body, Vector2(x, y), "この試合は", 16, L.BONE_SOFT)
		x += 96.0 if not U.up else U.tsize(L.f_body, "この試合は", 16).x + 15.0
		for f in PlayLog.FEELS:
			x = _small_btn("feel:" + String(f), x, y, String(PlayLog.FEEL_NAME[f]), _feel == String(f)).end.x + 9.0
	var rx := R.end.x - PAD
	var copy_s := "記録をコピー（%d戦）" % PlayLog.count()
	rx = _small_btn("copy", rx, y, "コピーした" if _copied_t > 0.0 else copy_s, _copied_t > 0.0, true, L.tw16(copy_s) + 30.0).position.x - 9.0
	_small_btn("peek", rx, y, "盤を見る", false, true)


## 次の一手 [{label, sub, key, go}]。キーは今までどおり（R・T・Y）。
func _actions() -> Array:
	var ser := not _ser.is_empty()
	var more: bool = ser and not bool(_ser.last)
	var again := {"label": "同じ山でもう一戦", "sub": "R", "key": KEY_R, "go": true}
	if more:
		again = {"label": "次の試合へ", "sub": "R　%s" % String(_ser.next_text), "key": KEY_R, "go": true}
	if more and bool(_ser.get("two", false)):
		# 二番勝負：全員が押すと2戦目。押さない人がいても 30 秒で進む（§7.2【1.1】）
		var left_s := maxi(0, int(ceilf(TWO_AUTO - _two_t)))
		var sub := "R　%s　あと %d 秒" % [String(_ser.next_text), left_s]
		var v: Array = table.series_votes() if table.has_method("series_votes") else [0, 0, false]
		if bool(table.online) and int(v[1]) > 0:
			sub = "押した %d/%d　あと %d 秒" % [int(v[0]), int(v[1]), left_s]
		again = {"label": "押した。待っている" if bool(v[2]) else "2戦目へ", "sub": sub, "key": KEY_R, "go": not bool(v[2])}
	var out: Array = []
	if bool(table.online):
		if not bool(table.spectator):
			if more or not ser:
				out.append(again)
			out.append({"label": "待ち合わせへ戻る", "sub": "Y　パターンや作り方を変える", "key": KEY_Y, "go": ser and not more})
		out.append({"label": "部屋を出る", "sub": "T", "key": KEY_T, "go": false})
	else:
		if more or not ser:
			out.append(again)
		if more:
			out.append({"label": "二番勝負をやめる" if bool(_ser.get("two", false)) else "総当たりをやめる", "sub": "T　ホームへ", "key": KEY_T, "go": false})
		else:
			# 題の画面（UI-C のパターン選び）へ。前の山はそこで捨てる（table._key の KEY_T → title_enter）
			out.append({"label": "パターン・山を選び直す", "sub": "T　ホームへ", "key": KEY_T, "go": ser})
	if table.ph != null:
		for x in out:      # スマホ：キーの名前は書かない
			x.sub = String(x.sub).substr(1).strip_edges() if String(x.sub).substr(0, 1) in ["R", "T", "Y"] else String(x.sub)
	return out


## 次の一手のボタンの四角 [[Rect2, 中身], …]（板の下に横一列。まんなか寄せ）。
func _action_rects(area: Rect2) -> Array:
	var L = look
	var acts := _actions()
	var ws: Array = []
	var total := GAP * float(acts.size() - 1)
	for a in acts:
		var w := maxf(318.0, maxf(U.tsize(L.f_head, String(a.label), 32).x + 2.0, L.tw16(String(a.sub))) + 84.0)
		w = ceilf(w / 6.0) * 6.0
		ws.append(w)
		total += w
	var x := _g3(area.get_center().x - total * 0.5)
	var y := area.end.y + 30.0
	var out: Array = []
	for i in acts.size():
		out.append([Rect2(x, y, float(ws[i]), ACT_H), acts[i]])
		x += float(ws[i]) + GAP
	return out


## 板と順位の板をあわせた四角（次の一手の列は、この下）。
func _area() -> Rect2:
	return _res_rect().merge(_stand_rect()) if not _ser.is_empty() else _res_rect()


## この画面の持ち場（結果の板・順位の板・次の一手の列・見るだけの人への一言）。卓のボタンは、ここと重なると出さない。
func _occupied() -> Array:
	var area := _area()
	var out: Array = [_res_rect()]
	if not _ser.is_empty():
		out.append(_stand_rect())
	for ar in _action_rects(area):
		out.append(ar[0])
	if bool(table.online) and bool(table.spectator):
		out.append(Rect2(area.position.x, area.end.y + 30.0 + ACT_H, area.size.x, 48.0))
	return out


## 卓の小さなボタン（table.ui_btns）のうち、この画面の持ち場と重ならないもの。
func _tbl_btns() -> Array:
	var out: Array = []
	var list = table.get("ui_btns")
	if not (list is Array) or (list as Array).is_empty():
		return out
	var occ := _occupied()
	for d in list:
		var r: Rect2 = (d.rect as Rect2).grow(9.0)
		var free := true
		for o in occ:
			if (o as Rect2).intersects(r):
				free = false
				break
		if free:
			out.append(d)
	return out


## p にある卓の小さなボタンの番号（_tbl_btns の何番目か。無ければ -1）。
func _tbl_at(p: Vector2) -> int:
	var bs := _tbl_btns()
	for i in bs.size():
		if (bs[i].rect as Rect2).has_point(p):
			return i
	return -1


## 卓の小さなボタンを、網の上へ描き直す（押せる物は暗くしない）。描き方は卓と同じ look2.draw_ui_btns を、重ならない物だけで呼ぶ。
func _draw_tbl_btns() -> void:
	var keep := _tbl_btns()
	if keep.is_empty():
		return
	var all: Array = table.ui_btns
	table.ui_btns = keep
	look.draw_ui_btns(self)
	table.ui_btns = all


func _draw_actions(area: Rect2) -> void:
	var L = look
	var y := area.end.y + 30.0
	var ars := _action_rects(area)
	for i in ars.size():
		var a: Dictionary = ars[i][1]
		var r: Rect2 = ars[i][0]
		var id := "act:%d" % i
		var hot := _hot == id
		var go := bool(a.go)
		var bx: Array = L.btn_box(self, r, "go" if go else "", hot)
		var q: Rect2 = bx[0]
		var fg: Color = bx[1]
		var two := String(a.sub) != ""      # 2行：枠の内側（18〜78）に、大きい字と小さい字（スマホは小さい字が 22）
		L.tc_bold(self, L.f_head, Vector2(q.get_center().x, q.position.y + ((38.0 if not U.up else 35.0) if two else q.size.y * 0.5)), String(a.label), 32, fg)
		L.tc(self, L.f_body, Vector2(q.get_center().x, q.end.y - (30.0 if not U.up else 32.0)), String(a.sub), 16, Color(fg, 0.75))
		_zone(id, r, true, int(a.key))
	if bool(table.online) and bool(table.spectator):
		# 見ているだけの人へ（卓の絵の上に重なるので、紺の板を敷く）
		var note := "次の試合は、席にいる人が始める"
		var nw := _g3(L.tw16(note) + 36.0)
		var nr := Rect2(L.snap(Vector2(area.get_center().x - nw * 0.5, y + ACT_H + 9.0)), Vector2(nw, 30.0))
		L.stair(self, nr, 3.0, 1, L.INK2)
		L.tc(self, L.f_body, nr.get_center(), note, 16, L.BONE_SOFT)


## 盤を見ている間：板をどけて、戻るボタンだけ（まんなかの線の上）。
func _draw_peek(sz: Vector2) -> void:
	var L = look
	var c := Vector2(sz.x * 0.5, float(table.mid_y()))
	var r := Rect2(L.snap(c - Vector2(111.0, 24.0)), Vector2(222.0, 48.0))
	var hot := _hot == "peek"
	L.m_btn(self, r, "結果へ戻る", "go", hot, 32)
	_zone("peek", r, true)


# ---------------------------------------------------------------- 総当たりの順位の板
func _pips(x: float, y: float, s: float, marks: Array, games: int = 3) -> void:
	# 3戦ぶんの小さな四角：勝ち＝塗り／負け＝枠／引き分け＝点線の枠／まだ＝点（二番勝負は 2 つ）
	var L = look
	for j in games:
		var r := Rect2(x + j * (s + 6.0), y, s, s)
		match int(marks[j]) if j < marks.size() else -2:
			1:
				draw_rect(r, L.BONE)
			0:
				L.stair_frame(self, r, 3.0, 0, Color(L.BONE, 0.6))
			-1:
				L.dash_rect(self, r, 3.0, 3.0, 3.0, Color(L.BONE, 0.6))
			_:
				draw_rect(Rect2(r.get_center() - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), Color(L.BONE, 0.35))


## 人 p の、試合ごとの印（1 勝ち／0 負け／-1 引き分け）。
func _marks_of(p: int) -> Array:
	var out: Array = []
	for g in _ser.results:
		var w := int(g.winner)
		out.append(-1 if w < 0 else (1 if (g.teams[w] as Array).has(p) else 0))
	return out


func _draw_stand(S: Rect2, bt: float) -> void:
	if bool(_ser.get("two", false)):
		_draw_two(S, bt)
		return
	var L = look
	var sx := S.position.x
	var sy := S.position.y
	var last: bool = bool(_ser.last)
	var played := int(_ser.i) + 1
	var wins_rule := String(_ser.rule) == "wins"
	L.frame_box(self, S, 3.0, 3, L.INK2)
	if bt < T_HEAD:
		return
	L.tl_bold(self, L.f_head, Vector2(sx + 36.0, sy + 57.0), "総当たり", 32, L.BONE)
	# 何戦目まで来たか：四角3つ
	for j in 3:
		var pr := Rect2(S.end.x - 36.0 - (3 - j) * 24.0 + 6.0, sy + 36.0, 18.0, 18.0)
		if j < played:
			draw_rect(pr, L.BONE)
		else:
			L.stair_frame(self, pr, 3.0, 0, Color(L.BONE, 0.5))
	L.t_r(self, L.f_body, Vector2(S.end.x - 36.0, sy + 75.0), "最終の順位" if last else "第%d戦まで" % played, 16, L.BONE if last else L.BONE_SOFT)
	L.tl(self, L.f_body, Vector2(sx + 36.0, sy + 99.0), "勝ち数 → 勝った試合の残りライフの合計 → 後の勝ち" if wins_rule else "勝つと 1戦目 1点・2戦目 2点・3戦目 3点", 16, Color(L.BONE, 0.45))
	_sep(Vector2(sx + 36.0, sy + 120.0), Vector2(S.end.x - 36.0, sy + 120.0))
	var rows: Array = _ser.rows
	var shared := String(_ser.cond_all)
	var t0 := T_FOOT
	var row_y := sy + 132.0
	var pitch := 84.0 if shared == "" else 75.0
	if last:
		row_y = sy + 321.0
		pitch = 78.0
		# 1位の人を大きく（順位が下から出そろってから）
		if bt >= t0 + 1.3:
			var names: PackedStringArray = []
			for d in rows:
				if int(d.rank) == 1:
					names.append(_pn(int(d.p)))
			var cx := S.get_center().x
			L._crown_pix(self, Vector2(cx, sy + 171.0), 6.0, 1.0, false, true)
			L.inv_tag(self, Vector2(cx, sy + 222.0), "1位", 16)
			var who := "・".join(names)
			var fs := 48
			while fs > 16 and U.tsize(L.f_head, who, fs).x > S.size.x - 84.0:
				fs = 32 if fs == 48 else 16
			L.tc_bold(self, L.f_head, Vector2(cx, sy + 267.0), L.clip_n(who, fs, S.size.x - 84.0), fs, L.BONE)
		_sep(Vector2(sx + 36.0, sy + 306.0), Vector2(S.end.x - 36.0, sy + 306.0))
	for k in rows.size():
		# 途中：上から順に／最後：下の順位から順に
		var at := t0 + (0.3 * float(rows.size() - 1 - k) if last else 0.1 * float(k))
		if bt < at:
			continue
		_draw_stand_row(S, row_y + k * pitch, rows[k], last or shared != "", wins_rule)
	if last or bt < t0 + 0.4:
		return
	if shared != "":
		L.tl(self, L.f_body, Vector2(sx + 96.0, row_y + 4.0 * pitch + 9.0), "4人とも　%s" % shared, 16, L.BONE)
	# 次の試合の組み合わせ：席の絵（下が自分の組）
	_sep(Vector2(sx + 36.0, sy + 477.0), Vector2(S.end.x - 36.0, sy + 477.0))
	L.tl(self, L.f_body, Vector2(sx + 36.0, sy + 501.0), "次の試合", 16, L.BONE_SOFT)
	L.tl(self, L.f_head, Vector2(sx + 36.0 + 64.0 + 12.0, sy + 501.0), "第%d戦" % (played + 1), 16, L.BONE)
	if not wins_rule:
		L.t_r(self, L.f_body, Vector2(S.end.x - 36.0, sy + 501.0), "勝つと %d点" % (played + 1), 16, L.BONE_SOFT)
	var teams: Array = _ser.next
	if teams.size() < 2:
		return
	var me_p := int(_ser.me)
	var cx2 := S.get_center().x
	var ty := sy + 579.0
	var tr := Rect2(L.snap(Vector2(cx2 - 135.0, ty - 15.0)), Vector2(270.0, 30.0))
	L.frame_box(self, tr, 3.0, 1, L.INK)
	L.dash_line(self, Vector2(tr.position.x + 12.0, ty - 1.5), Vector2(tr.end.x - 12.0, ty - 1.5), 3.0, 6.0, 6.0, Color(L.BONE, 0.45))
	for side in 2:
		var pair: Array = teams[side]
		var yy := ty + (42.0 if side == 0 else -42.0)
		for j in 2:
			var p := int(pair[j])
			if side == 0 and me_p >= 0 and int(pair[1]) == me_p:
				p = int(pair[1 - j])       # 自分を左に
			var nm: String = L.clip_chars(_pn(p), 8)
			var c := Vector2(cx2 + (-81.0 if j == 0 else 81.0), yy)
			if me_p < 0:
				L.inv_tag(self, c, nm, 16)
			else:
				L.col_tag(self, c, nm, 16, L.C_ALLY if side == 0 else L.C_FOE)


## 二番勝負の板：1戦目のあと＝中間発表（勝ち組は1位か2位・負け組は3位か4位・2戦目の組）、2戦目のあと＝最終順位。
func _draw_two(S: Rect2, bt: float) -> void:
	var L = look
	var sx := S.position.x
	var sy := S.position.y
	var last: bool = bool(_ser.last)
	L.frame_box(self, S, 3.0, 3, L.INK2)
	if bt < T_HEAD:
		return
	L.tl_bold(self, L.f_head, Vector2(sx + 36.0, sy + 57.0), "二番勝負", 32, L.BONE)
	L.t_r(self, L.f_body, Vector2(S.end.x - 36.0, sy + 57.0), "最終順位" if last else "1戦目の結果", 16, L.BONE if last else L.BONE_SOFT)
	var sep := sy + (120.0 if not U.up else 132.0)
	if U.up:      # スマホの字（22）では1行に入らない
		L.tl(self, L.f_body, Vector2(sx + 36.0, sy + 90.0), "勝ち勝ち 1位・勝ち負け 2位", 16, Color(L.BONE, 0.45))
		L.tl(self, L.f_body, Vector2(sx + 36.0, sy + 114.0), "負け勝ち 3位・負け負け 4位", 16, Color(L.BONE, 0.45))
	else:
		L.tl(self, L.f_body, Vector2(sx + 36.0, sy + 99.0), "勝ち勝ち 1位・勝ち負け 2位・負け勝ち 3位・負け負け 4位", 16, Color(L.BONE, 0.45))
	_sep(Vector2(sx + 36.0, sep), Vector2(S.end.x - 36.0, sep))
	if not bool(_ser.full) or bt < T_FOOT:
		return
	var rows: Array = _ser.rows
	var me_p := int(_ser.me)
	if last:
		for k in rows.size():
			var d: Dictionary = rows[k]
			var y0 := sy + 144.0 + k * 84.0
			var p := int(d.p)
			var rb := Rect2(sx + 36.0, y0 + 6.0, 48.0, 48.0)
			if int(d.rank) == 1:
				L.stair(self, rb, 3.0, 1, L.BONE)
				L.pnum(self, rb.get_center(), str(int(d.rank)), 4.0, L.INK2)
			else:
				L.stair_frame(self, rb, 3.0, 1, Color(L.BONE, 0.55))
				L.pnum(self, rb.get_center(), str(int(d.rank)), 4.0, L.BONE)
			var right := S.end.x - 36.0
			_pips(right - 36.0, y0 + 22.5, 15.0, _marks_of(p), 2)
			L.tl_bold(self, L.f_head, Vector2(sx + 102.0, y0 + 30.0), L.clip_n(_pn(p), 32, right - 60.0 - (sx + 102.0)), 32, L.BONE)
			if p == me_p:
				L.stair_frame(self, Rect2(sx + 24.0, y0, S.size.x - 48.0, 60.0), 3.0, 1, L.C_ALLY)
			_zone("row:%d" % p, Rect2(sx + 30.0, y0, S.size.x - 60.0, 60.0))
		L.tl(self, L.f_body, Vector2(sx + 36.0, sy + 495.0), "右の四角：1戦目・2戦目（塗り＝勝ち%s）" % ("・枠＝負け" if not U.up else ""), 16, L.BONE_SOFT)
		return
	# 中間発表
	var res: Dictionary = (_ser.results as Array)[0]
	var w := maxi(0, int(res.winner))
	var y := sy + 168.0
	for side in 2:
		var t := w if side == 0 else 1 - w
		var pair: Array = res.teams[t]
		var lab := "勝ち" if side == 0 else "負け"
		var tr := Rect2(sx + 36.0, y - 18.0, 66.0, 36.0)
		if side == 0:
			L.stair(self, tr, 3.0, 1, L.BONE)
			L.tc_bold(self, L.f_head, tr.get_center(), lab, 16, L.INK2)
		else:
			L.stair_frame(self, tr, 3.0, 1, L.BONE)
			L.tc_bold(self, L.f_head, tr.get_center(), lab, 16, L.BONE)
		var nm := "%s・%s" % [L.clip_chars(_pn(int(pair[0])), 6), L.clip_chars(_pn(int(pair[1])), 6)]
		L.tl_bold(self, L.f_head, Vector2(sx + 120.0, y), nm, 16, L.BONE)
		L.t_r(self, L.f_head, Vector2(S.end.x - 36.0, y), "→ 1位か2位" if side == 0 else "→ 3位か4位", 16, L.BONE if side == 0 else L.BONE_SOFT)
		y += 54.0
	_sep(Vector2(sx + 36.0, sy + 288.0), Vector2(S.end.x - 36.0, sy + 288.0))
	L.tl(self, L.f_body, Vector2(sx + 36.0, sy + 315.0), "2戦目の組", 16, L.BONE_SOFT)
	var teams: Array = _ser.next
	if teams.size() == 2:
		var a0: Array = teams[0]
		var a1: Array = teams[1]
		L.tc_bold(self, L.f_head, Vector2(S.get_center().x, sy + 366.0), "%s・%s　対　%s・%s" % [L.clip_chars(_pn(int(a0[0])), 5), L.clip_chars(_pn(int(a0[1])), 5),
			L.clip_chars(_pn(int(a1[0])), 5), L.clip_chars(_pn(int(a1[1])), 5)], 16, L.BONE)
	if me_p >= 0:
		var won := (res.teams[w] as Array).has(me_p)
		var txt := "あなた：勝てば %d位 ／ 負ければ %d位" % ([1, 2] if won else [3, 4])
		L.tc_bold(self, L.f_head, Vector2(S.get_center().x, sy + 432.0), txt, 16, L.C_ALLY)


## 順位の1行。bare＝1位の条件の行を付けない（最後の試合のあと／4人とも同じで、下に1行でまとめるとき）。
func _draw_stand_row(S: Rect2, y0: float, d: Dictionary, bare: bool, wins_rule: bool) -> void:
	var L = look
	var sx := S.position.x
	var p := int(d.p)
	var me: bool = p == int(_ser.me)
	var first: bool = int(d.rank) == 1
	var mid := y0 + 30.0
	# 順位の札：1位＝塗り、ほかは枠
	var rb := Rect2(sx + 36.0, y0 + 6.0, 48.0, 48.0)
	var rs := str(int(d.rank))
	if first:
		L.stair(self, rb, 3.0, 1, L.BONE)
		L.pnum(self, rb.get_center(), rs, 4.0, L.INK2)
	else:
		L.stair_frame(self, rb, 3.0, 1, Color(L.BONE, 0.55))
		L.pnum(self, rb.get_center(), rs, 4.0, L.BONE)
	if me:
		draw_rect(Rect2(sx + 18.0, y0 + 6.0, 6.0, 48.0), L.BONE)      # 自分の行の目印
	# 点（勝ち数の決め方なら、勝ち数と残りライフ）
	var right := S.end.x - 36.0
	var score := str(int(d.wins)) if wins_rule else str(int(d.pts))
	var unit := "勝" if wins_rule else "点"
	L.t_r(self, L.f_body, Vector2(right, mid + 6.0), unit, 16, L.BONE_SOFT)
	var ssz: Vector2 = L.pnum_size(score, 5.0)
	L.pnum(self, Vector2(right - 22.0 - ssz.x * 0.5, mid), score, 5.0, L.BONE)
	if wins_rule and bool(_ser.full):
		L.t_r(self, L.f_body, Vector2(right, y0 + 66.0), "残りライフ %d" % int(d.life), 16, L.BONE_SOFT)      # 勝った試合の残りライフの合計
	# 3戦の勝ち負け
	var px := right - 22.0 - 33.0 - 18.0 - 57.0      # 点は1けた（勝ち点は最大 6・勝ちは最大 3）
	if bool(_ser.full):
		_pips(px, mid - 7.5, 15.0, _marks_of(p))
	# 名前
	var nm := _pn(p)
	L.tl_bold(self, L.f_head, Vector2(sx + 96.0, mid), L.clip_n(nm, 32, px - 17.0 - (sx + 96.0)), 32, L.BONE)
	# 1位の条件
	if not bare:
		var cond := String(_ser.conds.get(p, ""))
		if cond != "":
			var dim: bool = cond == "もう届かない"
			L.tl(self, L.f_body, Vector2(sx + 96.0, y0 + 66.0), cond, 16, Color(L.BONE, 0.35) if dim else (L.BONE if me else L.BONE_SOFT))
	_zone("row:%d" % p, Rect2(sx + 30.0, y0, S.size.x - 60.0, 60.0 if bare else 78.0))


# ================================================================ 触れたときの説明（札より上の層）
func _tip_lines(id: String) -> Array:
	if id.begins_with("hero:"):
		var c: Dictionary = _heroes[int(id.get_slice(":", 1))]
		var hl: Array = ["%s　%d 手番目から" % [_cname(String(c.cid)), int(c.at) / 2 + 1]]
		for row in rc.deeds(c):
			hl.append("%s　%d" % [String(row[0]), int(row[1])])
		if not (c.kills as Array).is_empty():
			var ks: PackedStringArray = []
			for x in c.kills:
				ks.append("伏せた駒" if String(x) == "_down" else _cname(String(x)))
			hl.append_array(Array(U.wrap_text(look.f_body, 16, "倒した相手：" + "、".join(ks), 432.0)))
		return hl
	if id.begins_with("work:") or id.begins_with("foe:"):
		var seat := int(id.get_slice(":", 1))
		var st: Dictionary = rc.seats[seat]
		var lines: Array = [_seat_name(seat), "王に与えたダメージ　%d" % int(st.face), "倒した駒　%d" % int(st.kills), "出した札　%d" % int(st.plays)]
		if _own_on:
			lines.append("　うち自分のゴールドを使った札　%d 枚" % rc.own_plays(seat))
		return lines
	if id.begins_with("word:"):
		var wd: Dictionary = _words[int(id.get_slice(":", 1))]
		var out: Array = ["%s　この試合で %d 回（4人計）" % [String(wd.name), int(wd.n)]]
		if String(wd.desc) != "":
			out.append_array(Array(U.wrap_text(look.f_body, 16, String(wd.desc), 432.0)))
		return out
	if id == "words_more":
		var rest: PackedStringArray = []
		for k in range(_words_shown, _words.size()):
			rest.append("%s %d" % [String(_words[k].name), int(_words[k].n)])
		var out2: Array = ["ほかの言葉（この試合で働いた回数・4人計）"]
		out2.append_array(Array(U.wrap_text(look.f_body, 16, "　".join(rest), 432.0)))
		return out2
	if id == "swing":
		var i := int(_swing.i)
		return ["いちばん大きく動いた手番", "%d 手番目（%s）　王へ %d" % [i / 2 + 1, "あなたたち" if int(_swing.team) == 0 else "敵チーム", int(_swing.total)]]
	if id == "copy":
		return ["遊んだ記録をコピーする", "パターンごとの回数・勝ち負け・言葉の回数・感想"]
	if id.begins_with("row:") and bool(_ser.get("full", false)):
		var p := int(id.get_slice(":", 1))
		for d in _ser.rows:
			if int(d.p) != p:
				continue
			if not bool(_ser.get("two", false)):
				return [_pn(p), "勝ち %d　／　勝ち点 %d" % [int(d.wins), int(d.pts)], "勝った試合の残りライフ　%d" % int(d.life)]
			var out3: Array = [_pn(p)]      # 二番勝負の行は {p, rank, marks, now}。勝ち点も残りライフも無い
			for k in (d.marks as Array).size():
				out3.append("%d戦目　%s" % [k + 1, "勝ち" if int(d.marks[k]) == 1 else "負け"])
			return out3
	return []


func _draw_tip(lines: Array, anchor: Rect2) -> void:
	if lines.is_empty():
		return
	var L = look
	var w := 0.0
	for ln in lines:
		w = maxf(w, U.tsize(L.f_body, String(ln), 16).x)
	var sz: Vector2 = table.sz
	var size := Vector2(_g3(w + 36.0), _g3(24.0 + lines.size() * 24.0))
	var pos := Vector2(anchor.get_center().x - size.x * 0.5, anchor.position.y - size.y - 9.0)
	if pos.y < 6.0:
		pos.y = anchor.end.y + 9.0
	if _hot.begins_with("hero:"):      # 大きい札と重ならない側へ寄せる
		pos.x = anchor.end.x - size.x if _big_right(anchor) else anchor.position.x
	pos.x = clampf(pos.x, 6.0, sz.x - size.x - 6.0)
	var r := Rect2(L.snap(pos), size)
	L.frame_box(top, r, 3.0, 1, L.INK)
	var y := r.position.y + 24.0
	for k in lines.size():
		L.tl(top, L.f_head if k == 0 else L.f_body, Vector2(r.position.x + 18.0, y), String(lines[k]), 16, L.BONE if k == 0 else L.BONE_SOFT)
		y += 24.0


func _draw_top() -> void:
	U.up = table.ph != null
	_paint_top()
	U.up = false


func _paint_top() -> void:
	if not _open or _peek or look == null or rc == null or _hot == "" or _t < _t_end:
		return
	var anchor := Rect2()
	for z in _zones:
		if String(z.id) == _hot:
			anchor = z.rect
	if _hot == "chart":
		# その手番の帯と、その手番の中身
		var P := _plot_rect(_res_rect())
		var n := int(_ch.n)
		if n <= 0:
			return
		var i := clampi(int((_mouse.x - P.position.x) / P.size.x * float(n)), 0, n - 1)
		var x0 := _g3(P.position.x + float(i) / float(n) * P.size.x)
		var x1 := _g3(P.position.x + float(i + 1) / float(n) * P.size.x)
		top.draw_rect(Rect2(x0, P.position.y, x1 - x0, P.size.y), Color(look.BONE, 0.14))
		var tr: Dictionary = rc.turns[i]
		var lines: Array = ["%d 手番目（%s）" % [i / 2 + 1, "あなたたち" if int(tr.team) == 0 else "敵チーム"],
			"味方の王 %d　／　敵の王 %d" % [maxi(0, int(tr.life[0])), maxi(0, int(tr.life[1]))]]
		for team in [1, 0]:
			if int(tr.hit[team]) > 0:
				lines.append("%sへ %d" % ["味方の王" if team == 0 else "敵の王", int(tr.hit[team])])
		var tp: Dictionary = rc.top_of(i)
		if not tp.is_empty():
			lines.append("いちばんは %s（%d）" % ["山切れ" if String(tp.cid) == "" else _cname(String(tp.cid)), int(tp.n)])
		_draw_tip(lines, Rect2(x0, P.position.y, x1 - x0, P.size.y))
		return
	if anchor.size.x > 0.0:
		_draw_tip(_tip_lines(_hot), anchor)
