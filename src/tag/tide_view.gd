extends Node2D
## 満潮（pools/night_u.gd）の見せ方。浮上を待つ駒の水・上がる・沈む・沖に立つ波・引き潮・底なしの胃袋・口をあけて待つ・引かれるたびに噛むもの。
## 卓（b＝src/tag/table.gd）とのつなぎ目は blood_view.gd と同じ _show の1行と、look2 の _art の1か所だけ。
## 読む値：駒の pub.tide・ate・bite（この手番に、あと何回起きるか。pub_add が作る）／チームの v.wave・again・mouth（口の残り。使ったチームの側）。
## 水の壁と札は、この節（盤の地の上・駒の下）と front（駒の上）に自分で描く。ルールの状態は持たない。ほかの箱では何も描かない。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const U = preload("res://src/battle/util.gd")
const GROUP := "満潮"
const FOAM := Color8(0xcd, 0xf0, 0xda)
const TEAL := Color8(0x4f, 0xb0, 0x9c)
const SEA := Color8(0x0b, 0x4a, 0x4d)
const ABYSS := Color8(0x02, 0x14, 0x1b)
const GLOW := Color8(0xb8, 0xff, 0x9e)      # 燐光（枠の印と同じ色）
const PALE := Color8(0x9a, 0xe6, 0xff)      # 口の縁の青白い光
const BITES := 2          # 噛むものが1手番に起きる回数（ext/tide.gd と同じ）
const STEP := 0.12        # 水の線を動かす間（秒）。毎コマは描き直さない
const COL := 12.0         # 大きな水の、柱1本の幅

var b
var front: Node2D         # 駒の上を通る水（波・引き潮・泡）
var items: Array = []     # {kind, t, dur, …}
var wall := [0.0, 0.0]    # 立っている壁の高さ（狙われる側のチームごと、0〜1）
var gape := [0.0, 0.0]    # 口の開きぐあい（狙われる側のチームごと、0〜1）
var snap := [false, false]      # いま、とじている
var again_team := -1      # いま「もう一度の手番」をしているチーム
var phase := 0
var _acc := 0.0
var _sig := ""


static func reg() -> void:
	Lab.reg_bool("ti_sway", "水の線が揺れる", true, GROUP)
	Lab.reg_bool("ti_moves", "波と引き潮が、盤を通りぬける", true, GROUP)
	Lab.reg_bool("ti_lines", "満潮の、始まりと終わりの一言", true, GROUP)


## 始まりと決着の一言（blood_view.gd と同じ置き場所）。
static func open_line() -> String:
	return "海は、まだ高くなる。" if on() and bool(Lab.val("ti_lines", true)) else ""


static func end_line(winner: int) -> Array:
	if not (on() and bool(Lab.val("ti_lines", true))):
		return []
	return ["敵の王は沈んだ。", "海は、また高くなる。"] if winner == 0 else (["王は沈んだ。", "海は、また高くなる。"] if winner == 1 else ["水が、引いていく。", "綱は、もう引かれない。"])


static func on() -> bool:
	return Cards.pool_id() == "night_u"


static func sway() -> bool:
	return bool(Lab.val("ti_sway", true))


static func moves() -> bool:
	return bool(Lab.val("ti_moves", true))


## 卓の _pub から：噛むものの、残りの回数（出したばかりの間は無い）。
static func pub_add(u: Dictionary, pub: Dictionary) -> void:
	var fl: Dictionary = u.flags
	if on() and (Cards.get_card(String(u.cid)).has("tide_bite") or fl.has("bites")) and not fl.has("bite_fresh"):
		pub["bite"] = maxi(0, BITES - int(fl.get("bites", 0)))


func setup(battle) -> void:
	b = battle
	b.add_child(self)
	b.move_child(self, b.lay_units.get_index())      # 盤の地と王の板の上、駒の下
	front = Node2D.new()
	front.z_index = 9      # 駒の上。火花と数字（10）の下
	front.draw.connect(_draw_front)
	add_child(front)
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--tide_demo="):      # 撮影用：始まって3秒で、その場面を作って流す（rise,sink,wave,wave_us,again,ate,ate_back,mouth,mouth_us,bite,draw）
			b.get_tree().create_timer(3.0).timeout.connect(_demo.bind(String(a).substr(12)))


# ================================================================ 浮上を待つ駒
## まだ起きていない浮上を持っているか。出た直後（pub に印がまだ無い間）は、札に浮上があれば待っている。
static func waiting(a) -> bool:
	return on() and String(a.mode) == "unit" and not a.face_down and bool(a.pub.get("tide", a.card.has("rise")))


## 絵のすぐ上・名前と数字の下に描く（look2 の _art から）。
func on_unit(a, win: Rect2) -> void:
	if not on() or String(a.mode) != "unit" or a.face_down:
		return
	if waiting(a) or a.fxv.has("tide_out") or a.fxv.has("tide_sink"):
		_water(a, win)
	var nums: Array = []      # [字, 数, 数の色]
	if not (a.pub.get("ate", []) as Array).is_empty():
		nums.append(["腹", (a.pub.ate as Array).size(), GLOW])
	if a.pub.has("bite") and a.has_meta("team") and int(a.get_meta("team")) == int(b.v.get("turn_team", -1)):
		nums.append(["起", int(a.pub.bite), PALE if int(a.pub.bite) > 0 else TEAL])
	if not nums.is_empty():
		_num_chips(a, nums)


## 絵の下半分の水。tide_out（0→1）＝引く、tide_dip（1→0）＝一度だけ下がって戻る、tide_sink（0→1）＝上まで満ちる。
func _water(a, win: Rect2) -> void:
	var cp: float = b.look._cp(a)
	var ph := float(phase) + float(int(a.uid) * 5 % 17)
	var line := win.position.y + win.size.y * 0.5 + (sin(ph * 0.42) * cp * 1.3 if sway() else 0.0)
	line += win.size.y * 0.3 * sin(clampf(float(a.fxv.get("tide_dip", 0.0)), 0.0, 1.0) * PI)
	line = lerpf(line, win.end.y + cp * 2.0, clampf(float(a.fxv.get("tide_out", 0.0)), 0.0, 1.0))
	line = lerpf(line, win.position.y - cp * 2.0, clampf(float(a.fxv.get("tide_sink", 0.0)), 0.0, 1.0))
	line = roundf(line / cp) * cp
	var w := cp * 2.0
	var n := int(ceilf(win.size.x / w))
	for i in n:
		var x := win.position.x + i * w
		var ww := minf(w, win.end.x - x)
		var y := clampf(line + roundf(sin(i * 0.62 + ph * 0.5) + sin(i * 0.23 - ph * 0.31) * 0.7) * cp, win.position.y, win.end.y)
		if y >= win.end.y:
			continue
		a.draw_rect(Rect2(x, y, ww, win.end.y - y), Color(SEA, 0.62))
		a.draw_rect(Rect2(x, y, ww, minf(cp, win.end.y - y)), FOAM)
		if (i + int(ph) / 3) % 5 < 3 and y + cp * 2.0 < win.end.y:      # 線の下に、切れ切れの照り
			a.draw_rect(Rect2(x, y + cp, ww, cp), Color(TEAL, 0.75))
	# 深いほど暗い（2段）
	for q in [0.16, 0.32]:
		var y2 := roundf((line + win.size.y * q) / cp) * cp
		if y2 < win.end.y and y2 > win.position.y:
			a.draw_rect(Rect2(win.position.x, y2, win.size.x, win.end.y - y2), Color(ABYSS, 0.36))
	# のぼる泡
	for i in 4:
		var u := fposmod(float(i) * 0.27 + ph * 0.035, 1.0)
		var by := lerpf(win.end.y - cp * 3.0, line + cp * 3.0, u)
		if by > line + cp * 2.0 and by < win.end.y - cp:
			var bx := win.position.x + win.size.x * (0.16 + 0.22 * i) + sin(ph * 0.4 + i) * cp
			a.draw_rect(Rect2((Vector2(bx, by) / cp).round() * cp, Vector2(cp, cp)), Color(FOAM, 0.7))


## 数の付いた小札（飲みこんだ数・あと何回起きるか）：言葉の小札の並びの、つぎの場所から。入りきらなければ1段上へ。
func _num_chips(a, nums: Array) -> void:
	var look = b.look
	var cp: float = look._cp(a)
	var s: Vector2 = a.size()
	var r := Rect2(-s * 0.5, s)
	var chips: Array = look._unit_chips2(a, r, cp)
	var st: Dictionary = look.stats_of(a)
	var dc = look._unit_dc(a)
	const W := 60.0      # 札の幅（字32・数）
	var gap := cp * 2.0
	var foot: float = look._unit_foot(a, r) if look.has_method("_unit_foot") else r.end.y
	var c := Vector2.ZERO      # 札の左のまんなか
	if chips.is_empty():
		var sa: Vector2 = look.tag_size(str(maxi(0, int(st.atk))), cp, dc, "atk")
		c = Vector2(r.position.x + cp * 4.0 + sa.x, foot - cp - 18.0)
	else:
		c = (chips.back().c as Vector2) + Vector2(18.0 + gap, 0)
	for q in nums:
		var low := c.y > foot - cp - 36.0      # いちばん下の段：体力の札に隠れるなら、1段上の左端へ
		var sh: float = look.tag_size(str(maxi(0, int(st.hp))), cp, dc, "hp").x if low else 0.0
		if c.x + W > r.end.x - sh - cp * (4.0 if low else 3.0) + 0.5:
			c = Vector2(r.position.x + cp * 3.0, c.y - 36.0 - gap)
		var t := Rect2((c - Vector2(0, 18)).round(), Vector2(W, 36))
		look.stair(a, t.grow(cp), cp, 1, look.INK2)
		look.stair(a, t, cp, 1, SEA)
		look.tc(a, look.f_head, t.position + Vector2(19, 18), String(q[0]), 32, FOAM)
		look.pnum(a, t.position + Vector2(47, 18), str(q[1]), 2.0 if int(q[1]) > 9 else 3.0, q[2])
		c.x += W + gap


# ================================================================ 出来事
## true を返したら、卓は何もしない。
func feed(e: Dictionary) -> bool:
	if not on():
		return false
	match String(e.get("t", "")):
		"rise":
			await _rise(e)
			return true
		"die":
			return await _sink(e)
		"eat":
			await _eat(e)
			return true
		"wave_up":
			await _wave_up(int(e.team))
			return true
		"wave_fall":
			await _wave_fall(int(e.team))
			return true
		"again":
			await _again(int(e.team))
			return true
		"mouth_up":
			await _mouth_up(int(e.team))
			return true
		"summon":
			if _to_mouth(int(e.uid)):      # 口に取られる駒：口へ落ちてから、いつもの出し方で反対の場へ
				await _mouth(1 - int(e.team))
		"mouth_take":
			_mouth_set(int(e.team), int(e.mouth))
			return true
		"ready":
			_bite(e)      # 引かれて起きた：綱の光と数だけ足す。起きる動きは、いつもどおり卓が
		"bounce":
			var full = _unit(int(e.uid))      # 腹に駒を持ったまま手札へ：中身は、いた所から出る
			if full != null and not (full.pub.get("ate", []) as Array).is_empty():
				b.stage.dead_at["%s|%d" % [String(full.cid), int(full.pid)]] = b.slot_of(full)
				b.stage.src = {"pos": b.slot_of(full), "uid": 0}
		"turn":
			if int(e.team) != again_team:
				again_team = -1
		"over":
			if int(e.winner) < 0 and not b.instant and String(e.get("why", "")) != "concede":
				await _drawn()
	return false


func _unit(uid: int):
	var a = b.units.get(uid)
	return a if a != null and is_instance_valid(a) and not a.gone else null


## 上がる：水が引き、駒が一度浮いて、落ちつく（0.6秒。0.4秒で効果へ進む）。extra＝呼ばれるまえに来る者の分：水は残る。
func _rise(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	var extra := bool(e.get("extra", false))
	b.stage.src = {"pos": b.slot_of(a), "uid": int(e.uid)}      # このあとの効果は、この駒から
	if not extra:
		a.pub["tide"] = false
	if b.instant:
		a.queue_redraw()
		return
	if extra:
		a.fx_run("tide_dip", 1.0, 0.0, 0.6)
	else:
		a.fx_run("tide_out", 0.0, 1.0, 0.45)
	var home: Vector2 = b.slot_of(a)
	a.z_index = 2
	a.go(home + Vector2(0, -21.0), 0.0, 1.06, 0.26)
	_add({"kind": "drops", "pos": home + Vector2(0, a.size().y * 0.2), "w": a.w, "dur": 0.6})
	b.look.ctag_fx(home + Vector2(0, -a.size().y * 0.5 + 54.0), "浮上", GLOW, 16, 0.8)
	b.sfx.play("place", -4.0, 0.62)
	await b._wait(0.26)
	if is_instance_valid(a) and not a.gone:
		a.go(b.slot_of(a), 0.0, 1.0, 0.34, Tween.TRANS_BACK)
		a.z_index = 0
	await b._wait(0.14)


## 上がる前に倒された：割れずに、水が上まで満ちて、下へ沈んで消える。まとめて倒れた中の、待っている駒だけを引き受ける
## （残りは卓の stage.die がいつもどおり割る。先に units から外すので、二重には描かれない）。
func _sink(e: Dictionary) -> bool:
	if b.instant or b.stage.skip.has(int(b.ev_i) - 1):
		return false
	var list: Array = [e]
	var ev: Array = b.g.events
	var j := int(b.ev_i)
	while j < ev.size() and String(ev[j].get("t", "")) == "die":
		list.append(ev[j])
		j += 1
	var down: Array = []
	var teams := {}
	var rest := false
	for d in list:
		var a = _unit(int(d.uid))
		if a == null:
			continue
		if not waiting(a):
			rest = true
			continue
		b.stage.dead_at["%s|%d" % [String(a.cid), int(a.pid)]] = b.slot_of(a)
		b.units.erase(int(d.uid))
		teams[int(d.team)] = true
		if b.stage.holds(a):
			b.stage.atk = {}
		if b.hover == a:
			b.hover = null
		a.set_hl("")
		down.append(a)
	if down.is_empty():
		return false
	for a in down:
		var at: Vector2 = a.position
		a.fx_run("tide_sink", 0.0, 1.0, 0.26, true)
		a.go(at + Vector2(0, 84.0), 0.0, 0.92, 0.72, Tween.TRANS_QUAD, Tween.EASE_IN)
		_fade(a)
		_add({"kind": "bubbles", "pos": at + Vector2(0, a.size().y * 0.3), "w": a.w, "dur": 0.95})
	b.sfx.play("slide", -2.0, 0.5)
	if rest:
		return false      # 割れる駒の待ちが、そのまま沈む時間になる。列は _sync がならす
	await b._wait(0.5)
	for t in teams:
		b._layout_row(int(t), 0.25)
	return true


## 水が満ちてから、下へ溶けて消える。
func _fade(a) -> void:
	a.gone = true
	a.z_index = 0      # 下げると、盤の地の裏に隠れて見えなくなる。ほかの駒より後ろへは、並びで
	b.lay_units.move_child(a, 0)
	a.shadow.visible = false
	var tw: Tween = a.create_tween()
	tw.tween_interval(b.D(0.36))
	tw.tween_method(a._set_both.bind("dissolve"), 0.0, 1.0, b.D(0.36))
	tw.tween_callback(a.queue_free)


## 飲みこまれる：胃袋へ吸いこまれ、腹の数が1つ増える。
func _eat(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	var by = _unit(int(e.by))
	if by != null:
		var ids: Array = (by.pub.get("ate", []) as Array).duplicate()
		ids.append(String(a.cid) if a != null else "")
		by.pub["ate"] = ids
		by.queue_redraw()
	if a == null:
		return
	b.units.erase(int(e.uid))
	if b.stage.holds(a):
		b.stage.atk = {}
	if b.hover == a:
		b.hover = null
	a.set_hl("")
	if b.instant or by == null:
		a.queue_free()
		return
	a.gone = true
	a.z_index = 3
	a.go(b.slot_of(by), 0.0, 0.12, 0.26, Tween.TRANS_QUAD, Tween.EASE_IN)
	a.create_tween().tween_callback(a.queue_free).set_delay(b.D(0.27))
	b.sfx.play("slide", -4.0, 0.7)
	await b._wait(0.2)
	if is_instance_valid(by):
		by.punch(0.1, 0.2)
	if String(b.stage._next().get("t", "")) != "eat":
		await b._wait(0.1)
		b._layout_row(int(e.team), 0.2)
		await b._wait(0.2)      # つぎの「+N」が、ならした後の場所に出るように


# ---------------------------------------------------------------- 沖に立つ波
func _wave_n(team: int) -> int:
	return int((b.v.get("wave", [0, 0]) as Array)[team])


func _wave_set(team: int, n: int) -> void:
	if not b.v.has("wave"):
		b.v["wave"] = [0, 0]
	b.v.wave[team] = maxi(0, n)


func _wave_up(team: int) -> void:
	_wave_set(team, _wave_n(team) + 1)
	if b.instant:
		return
	b.look.ctag_fx(Vector2(b.sz.x * 0.5, b.row_y(1 - team)), "沖に、波が立った", FOAM, 32, 1.2)
	b.sfx.play("turn", -3.0, 0.5)
	await b._wait(0.8)


## 壁が奥から走り、駒の列を呑んで、まんなかの線でくだける。呑んだ所で、倒れる駒の出来事へ進む。
func _wave_fall(team: int) -> void:
	_wave_set(team, _wave_n(team) - 1)
	if b.instant:
		return
	b.look.ctag_fx(Vector2(b.sz.x * 0.5, b.mid_y()), "波が来た", FOAM, 32, 1.0)
	b.sfx.play("hit_face", 1.0, 0.45)
	if moves():
		wall[1 - team] = 0.0
		_add({"kind": "wave", "team": 1 - team, "dur": 1.05})
	await b._wait(0.46)
	for a in _doomed():      # 呑まれて倒れる駒：王へのダメージの間、体力0のまま立って見えないように、水の色へ沈めておく
		a.create_tween().tween_property(a, "modulate", Color(0.16, 0.42, 0.42, 0.55), b.D(0.18))


## いまの波で倒れる駒（つぎの波か手番の区切りまでに die がある駒）。
func _doomed() -> Array:
	var out: Array = []
	for k in 200:
		var n: Dictionary = b.stage._next(k)
		if n.is_empty() or String(n.get("t", "")) in ["wave_fall", "turn"]:
			break
		if String(n.get("t", "")) == "die":
			var a = _unit(int(n.uid))
			if a != null and not out.has(a):
				out.append(a)
	return out


# ---------------------------------------------------------------- 引き潮
func _again(team: int) -> void:
	again_team = team
	if b.v.has("again"):
		b.v.again[team] = false
	if b.instant:
		return
	if moves():
		_add({"kind": "ebb", "dur": 0.95})
	b.look.ctag_fx(Vector2(b.sz.x * 0.5, b.mid_y() + 54.0), "潮が引く　もう一度", b.look.C_ALLY if team == 0 else b.look.C_FOE, 32, 1.1)
	b.sfx.play("slide", 0.0, 0.42)
	await b._wait(0.7)


## 引き分け：ゆっくり大きく水が引いてから、いつもの決着へ。
func _drawn() -> void:
	if moves():
		_add({"kind": "ebb", "dur": 2.4})
	var line := end_line(-1)      # 決着の板は「引き分け」の字が広くて一言が入らないので、ここで見せる
	if not line.is_empty():
		b.look.fx_banner(String(line[0]), String(line[1]), FOAM, {"tsize": 64, "dur": 2.2})
	b.sfx.play("slide", 1.0, 0.3)
	await b._wait(2.0)


# ---------------------------------------------------------------- 口をあけて待つ
func _mouth_n(team: int) -> int:
	return int((b.v.get("mouth", [0, 0]) as Array)[team])


func _mouth_set(team: int, n: int) -> void:
	if not b.v.has("mouth"):
		b.v["mouth"] = [0, 0]
	b.v.mouth[team] = maxi(0, n)


func _mouth_r() -> float:
	return 75.0


## 口の場所：狙われる列の、つぎに駒が出る所（右の端のとなり。列が長ければ、端の駒の下からのぞく）。
func _mouth_at(foe: int) -> Vector2:
	var n: int = b._row_ids(foe).size()
	var y: float = b.row_y(foe)
	if n == 0:
		return Vector2(b.sz.x * 0.5, y)
	var last: Vector2 = b.row_pos(foe, n - 1, n)
	var rr := _mouth_r()
	return Vector2(roundf(minf(last.x + b.row_w(foe) * 0.5 + 14.0 + rr, _span().y + 9.0 - rr)), y)


func _mouth_up(team: int) -> void:
	_mouth_set(team, _mouth_n(team) + 1)
	if b.instant:
		return
	b.look.ctag_fx(_mouth_at(1 - team) + Vector2(0, -_mouth_r() - 30.0), "口があいた", PALE, 16, 1.0)
	b.sfx.play("turn", -4.0, 0.6)
	await b._wait(0.5)


## この summon は、口に取られた駒か（すぐ後ろに mouth_take が続く）。
func _to_mouth(uid: int) -> bool:
	for k in 8:
		var n: Dictionary = b.stage._next(k)
		if n.is_empty() or String(n.get("t", "")) == "play":
			return false
		if String(n.get("t", "")) == "mouth_take":
			return int(n.uid) == uid
	return false


## 出した札が口へ落ち、口がとじる（0.4秒）。つづく summon が、口のあった所から反対の場へ落とす（0.25秒）。
func _mouth(foe: int) -> void:
	if b.instant:
		return
	var at := _mouth_at(foe)
	var a = b.pending if b.pending != null and is_instance_valid(b.pending) else null
	if a != null:
		a.go(at, 0.0, 0.42, 0.22, Tween.TRANS_QUAD, Tween.EASE_IN)
	b.sfx.play("slide", -2.0, 0.6)
	await b._wait(0.22)
	snap[foe] = true
	if a != null and is_instance_valid(a):
		a.go(at, 0.0, 0.08, 0.14, Tween.TRANS_QUAD, Tween.EASE_IN)
	_add({"kind": "bubbles", "pos": at, "w": 150.0, "dur": 0.7})
	b.look.ctag_fx(at + Vector2(0, -_mouth_r() - 30.0), "口がとじた", PALE, 16, 0.9)
	b.sfx.play("hit_face", -5.0, 0.7)
	await b._wait(0.18)
	b.stage.src = {"pos": at, "uid": 0}
	_mouth_set(1 - foe, _mouth_n(1 - foe) - 1)
	snap[foe] = false


# ---------------------------------------------------------------- 引かれるたびに噛むもの
func _bite(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	var was: Dictionary = b.g.events[int(b.ev_i) - 2] if int(b.ev_i) >= 2 else {}
	if a == null or int(a.pub.get("bite", 0)) <= 0 or String(was.get("t", "")) != "trigger" or int(was.get("uid", 0)) != int(e.uid):
		return      # ほかの札で起きた分は、回数に入らない
	a.pub["bite"] = int(a.pub.bite) - 1
	a.queue_redraw()
	if b.instant:
		return
	var to: Vector2 = b.slot_of(a)
	var from: Vector2 = b.seat_spot(int(a.pid) ^ 1)      # 綱は、引いた相方の席から
	_add({"kind": "rope", "from": from, "pos": to, "dur": 0.34})
	b.sfx.play("pick", -3.0, 0.6)


# ================================================================ 時間
func _add(d: Dictionary) -> void:
	d["t"] = 0.0
	d["seed"] = randi() % 1000
	items.append(d)


func _process(delta: float) -> void:
	if b == null:
		return
	var live: bool = on() and String(b.phase) in ["play", "over"] and b.g != null and not b.v.is_empty()
	visible = live
	if not live:
		items.clear()
		wall = [0.0, 0.0]
		gape = [0.0, 0.0]
		snap = [false, false]
		again_team = -1
		return
	var dt := delta * float(b.speed)
	if not items.is_empty():
		for it in items:
			it.t += dt
		items = items.filter(func(it): return float(it.t) < float(it.dur))
		front.queue_redraw()
	if not b.busy:      # 途中から見る・演出を飛ばしたとき：エンジンの今に合わせる
		again_team = -1
		for t in 2:
			if bool(b.g.s.teams[t].get("again_turn", false)):
				again_team = t
	for t in 2:      # 予約がある間、狙われる側の奥に立っている
		var want := 1.0 if _wave_n(1 - t) > 0 else 0.0
		wall[t] = want if b.instant else move_toward(wall[t], want, dt / 0.9)
		var open := 1.0 if _mouth_n(1 - t) > 0 and not snap[t] else 0.0
		gape[t] = open if b.instant else move_toward(gape[t], open, dt / (0.4 if open > 0.0 else 0.14))
	_acc += delta
	if _acc >= STEP:
		_acc = fmod(_acc, STEP)
		if sway():
			phase += 1
			for uid in b.units:
				var a = _unit(uid)
				if a != null and waiting(a):
					a.queue_redraw()
	var sig := "%d %s %s %s %d %s %s" % [phase if wall != [0.0, 0.0] or gape != [0.0, 0.0] else 0, wall, gape, _mouth_at(0) + _mouth_at(1) if gape != [0.0, 0.0] else 0, again_team, b.v.get("again"), [b.v.turn_team, b.v.turns, b.v.over, b.phase, b.sz, b.sel.is_empty()]]
	if sig != _sig:
		_sig = sig
		queue_redraw()


# ================================================================ 描く
func _draw() -> void:
	if b == null or b.look == null or b.v.is_empty() or not on():
		return
	U.up = b.get("ph") != null      # スマホ：小さな字を大きく
	for t in 2:
		if wall[t] > 0.0:
			_wall(t, wall[t])
	for t in 2:
		if gape[t] > 0.0:
			_maw(t, gape[t])
	if not bool(b.v.over):
		for t in 2:
			var n := _wave_n(1 - t)
			if n > 0:
				_wave_tag(t, n)
		_again_tag()
	U.up = false


## 盤の横の範囲。
func _span() -> Vector2:
	var side := 384.0 if b.get("ph") == null else maxf(0.0, b.ph.cx() - b.ph.row_half())
	return Vector2(side, b.sz.x - side)


## 立っている壁：狙われる列の奥から、まんなかへ向けて立つ暗い水。高さはそろえ、両はしは段々に薄くなって消える。
func _wall(team: int, k: float) -> void:
	var up: bool = team == 1
	var h: float = b.row_w(team) * 1.4
	var back: float = b.row_y(team) + (-h * 0.5 - 6.0 if up else h * 0.5 + 9.0)
	var dir := 1.0 if up else -1.0
	var sp := _span()
	var n := int((sp.y - sp.x) / COL)
	for i in n:
		var u := absf((i + 0.5) / n * 2.0 - 1.0)
		var al := ceilf(clampf((1.0 - u) / 0.22, 0.0, 1.0) * 5.0) / 5.0
		var sw := (sin(i * 0.31 + phase * 0.22) + sin(i * 0.13 - phase * 0.15)) * 9.0
		var hh := roundf(((h * 0.74 + sw) * k) / 3.0) * 3.0
		if hh <= 3.0:
			continue
		var x := sp.x + i * COL
		_bar(self, x, back, hh, dir, Color(SEA, 0.42 * al))
		_bar(self, x, back, roundf(hh * 0.62 / 3.0) * 3.0, dir, Color(ABYSS, 0.55 * al))
		_bar(self, x, back + dir * (hh - 3.0), 3.0, dir, Color(FOAM, (0.62 if (i + phase / 2) % 4 != 0 else 0.25) * al))
		if (i * 7 + phase / 3) % 11 < 3:
			_bar(self, x, back + dir * (hh - 12.0), 3.0, dir, Color(TEAL, 0.5 * al))


static func _bar(ci: CanvasItem, x: float, y: float, h: float, dir: float, col: Color, w: float = COL) -> void:
	ci.draw_rect(Rect2(x, y if dir > 0.0 else y - h, w, h), col)


## 開いた口：暗い穴と、青白い縁、内へ向いた歯。k＝開きぐあい（上下に開く）。
func _maw(foe: int, k: float) -> void:
	var c := (_mouth_at(foe) / 3.0).round() * 3.0
	var rx := _mouth_r()
	var ry := maxf(6.0, rx * k)
	var px := 6.0
	var beat := 0.5 + 0.5 * sin(phase * 0.35)
	var n := int(ceilf((ry + px * 2.0) / px))
	for j in range(-n, n):
		var y := (j + 0.5) * px
		var hw := func(ax: float, ay: float) -> float:
			var q := 1.0 - (y * y) / (ay * ay)
			return roundf(sqrt(q) * ax / px) * px if q > 0.0 else 0.0
		for ring in [[px * 2.0, Color(PALE, 0.10 + 0.10 * beat)], [0.0, Color(PALE, 0.95)], [-px, Color(TEAL, 0.9)], [-px * 2.0, ABYSS]]:
			var w: float = hw.call(rx + float(ring[0]), maxf(3.0, ry + float(ring[0])))
			if w > 0.0:
				draw_rect(Rect2(c.x - w, c.y + y - px * 0.5, w * 2.0, px), ring[1])
	if k < 0.2:
		return
	for i in 14:      # 歯
		var d := Vector2.from_angle(TAU * (i + 0.5) / 14.0)
		for m in 3:
			var q := Vector2(d.x * (rx - 15.0 - m * 6.0), d.y * (ry - 15.0 - m * 6.0))
			var z := 9.0 - m * 3.0
			draw_rect(Rect2(((c + q - Vector2(z, z) * 0.5) / 3.0).round() * 3.0, Vector2(z, z)), Color(FOAM, 0.85))
	if not bool(b.v.over):
		var left := _mouth_n(1 - foe)
		b.look.line_tag(self, c + Vector2(0, rx + 24.0), "最初の駒をとる" if left < 2 else "%d体めまでとる" % left, PALE, false)


## 狙われる王の札の縁に「つぎの手番に波」。
func _wave_tag(team: int, n: int) -> void:
	var s := "つぎの手番に波" + ("" if n < 2 else "×%d" % n)
	var r: Rect2 = b.king_rect(team)
	var w: float = U.tsize(b.look.f_head, s, 16).x + 18.0
	var c := Vector2(r.position.x + w * 0.5 - 6.0, r.end.y) if team == 1 else Vector2(r.end.x - w * 0.5 - 6.0, r.position.y)
	b.look.line_tag(self, c, s, FOAM, false)


## 手番の札の右：もう一度の手番なら「もう一度」、予約だけなら「このあと、もう一度」。
func _again_tag() -> void:
	var team := int(b.v.turn_team)
	var now := again_team == team
	if not now and not bool((b.v.get("again", [false, false]) as Array)[team]):
		return
	var col: Color = b.look.C_ALLY if team == 0 else b.look.C_FOE
	var s := "もう一度" if now else "このあと、もう一度"
	var w: float = U.tsize(b.look.f_head, s, 16).x + 18.0
	var x: float = b.sz.x * 0.5 + 186.0 + w * 0.5      # 「N 手番目」の右
	if b.get("ph") != null:
		x = b.sz.x * 0.5 + 170.0 + w * 0.5
	b.look.line_tag(self, Vector2(x, b.mid_y()), s, col, not now)


func _draw_front() -> void:
	for it in items:
		var k := clampf(float(it.t) / float(it.dur), 0.0, 1.0)
		match String(it.kind):
			"wave":
				_draw_wave(int(it.team), k)
			"ebb":
				_draw_ebb(k)
			"rope":      # 綱：たるみが一気に張って、光る
				var sag := 54.0 * (1.0 - smoothstep(0.0, 0.35, k))
				var al := 1.0 - smoothstep(0.6, 1.0, k)
				var span: Vector2 = it.pos - it.from
				var m := int(ceilf(span.length() / 6.0))
				for i in m + 1:
					var u := float(i) / m
					var p: Vector2 = it.from + span * u + Vector2(0, sin(u * PI) * sag)
					_dot(p, 18.0, Color(PALE, 0.22 * al))
					_dot(p, 9.0 if i % 3 != 0 else 6.0, Color(FOAM, al))
			"drops":      # 上がった駒から落ちる水
				for i in 12:
					var u := (i + 0.5) / 12.0 - 0.5
					var p: Vector2 = it.pos + Vector2(u * it.w * (1.0 + 0.3 * k), -absf(sin(i * 2.1)) * 34.0 * sin(k * PI) + 96.0 * k * k)
					_dot(p, 6.0 if i % 3 == 0 else 3.0, Color(FOAM if i % 2 == 0 else TEAL, 1.0 - k * k))
			"bubbles":      # 沈んだ所から、のぼる泡
				for i in 14:
					var d := U.hash01(int(it.seed) + i * 7)
					var kk := clampf(k * 1.35 - d * 0.35, 0.0, 1.0)
					if kk <= 0.0 or kk >= 1.0:
						continue
					var p: Vector2 = it.pos + Vector2((U.hash01(int(it.seed) + i * 3) - 0.5) * it.w * 0.8 + sin(kk * 9.0 + i) * 6.0, -130.0 * kk)
					_dot(p, 9.0 if i % 5 == 0 else (6.0 if i % 2 == 0 else 3.0), Color(FOAM, 0.85 * (1.0 - kk)))


func _dot(p: Vector2, s: float, col: Color) -> void:
	front.draw_rect(Rect2(((p - Vector2(s, s) * 0.5) / 3.0).round() * 3.0, Vector2(s, s)), col)


## 走る波：先（head）が奥からまんなかの線へ、尾（tail）が遅れて追う。
func _draw_wave(team: int, k: float) -> void:
	var dir := 1.0 if team == 1 else -1.0
	var h: float = b.row_w(team) * 1.4
	var back: float = b.row_y(team) - dir * (h * 0.5 + 12.0)
	var full := absf(b.mid_y() - back)
	var head := clampf(k / 0.46, 0.0, 1.0)
	head = head * head * (3.0 - 2.0 * head)
	var tail := clampf((k - 0.52) / 0.48, 0.0, 1.0)
	tail *= tail
	var fade := 1.0 - smoothstep(0.82, 1.0, k)
	var n := int(ceilf(b.sz.x / COL))
	for i in n:
		var jag := (sin(i * 0.43 + k * 9.0) + sin(i * 0.17 - k * 6.0) + sin(i * 1.3) * 0.5) * 12.0
		var y1 := clampf(full * head + jag * minf(1.0, head * 3.0), 0.0, full + 24.0)
		var y0 := clampf(full * tail + jag * tail, 0.0, y1)
		var len := roundf((y1 - y0) / 3.0) * 3.0
		if len <= 3.0:
			continue
		var x := i * COL
		var top := back + dir * y0
		_bar(front, x, top, len, dir, Color(SEA, 0.86 * fade))
		_bar(front, x, top, roundf(len * 0.55 / 3.0) * 3.0, dir, Color(ABYSS, 0.5 * fade))
		_bar(front, x, top + dir * maxf(0.0, len - 24.0), minf(24.0, len), dir, Color(TEAL, 0.6 * fade))
		_bar(front, x, top + dir * (len - 9.0), 9.0, dir, Color(FOAM, fade))
		if i % 3 == 0 and len > 60.0:
			_bar(front, x, top + dir * (len * (0.3 + 0.5 * U.hash01(i))), 6.0, dir, Color(FOAM, 0.35 * fade), COL * 2.0)
		if head >= 1.0 and i % 4 == 0:      # くだけて散る
			var q := (k - 0.46) / 0.54
			_dot(Vector2(x + sin(i * 3.0) * 20.0, b.mid_y() + dir * (sin(q * PI) * 54.0 * U.hash01(i + 5) - 6.0)), 6.0, Color(FOAM, 1.0 - q))


## 引き潮：盤を浸した水が、上（沖）へ引いていく。引いたあとに、濡れた線が少し残る。
func _draw_ebb(k: float) -> void:
	var top: float = b.row_y(1) - b.row_w(1) * 0.7 - 12.0
	var bot: float = b.row_y(0) + b.row_w(0) * 0.7 + 12.0
	var into := smoothstep(0.0, 0.16, k)
	var go := clampf((k - 0.2) / 0.8, 0.0, 1.0)
	var edge := (1.0 - go * go) * (bot - top)
	var n := int(ceilf(b.sz.x / COL))
	for i in n:
		var jag := (sin(i * 0.37 + k * 7.0) + sin(i * 0.14 - k * 4.0)) * 12.0
		var len := roundf(clampf(edge + jag, 0.0, bot - top) / 3.0) * 3.0
		var x := i * COL
		if len > 3.0:
			_bar(front, x, top, len, 1.0, Color(SEA, 0.52 * into))
			_bar(front, x, top + len - 6.0, 6.0, 1.0, Color(FOAM, 0.9 * into))
		for j in 3:      # 濡れた線
			var y := top + (bot - top) * (0.3 + 0.27 * j) + sin(i * 0.3 + j * 2.0) * 9.0
			if y > top + len and (i + j) % 3 != 0:
				front.draw_rect(Rect2(x, roundf(y / 3.0) * 3.0, COL, 3.0), Color(TEAL, 0.6 * (1.0 - go)))


# ================================================================ 撮影
## 場面を作って、少し見せてから、本物の決まり（ext/tide.gd）で出来事を起こす。
func _demo(what: String) -> void:
	if b.g == null:
		return
	var g = b.g
	while b.busy:
		await b.get_tree().process_frame
	b.busy = true      # 場面を見せている間、ボットを止める
	for t in 2:
		(g.board(t) as Array).clear()
	g.s.turn_team = 0
	var foes := ["nu104", "nu020", "nu087", "nu140"]
	var mine := ["nu087", "nu104", "nu020", "nu140"]
	if what == "bite":
		mine[3] = "nu181"
	if what in ["ate", "ate_back"]:
		mine = ["nu179", "nu020", "nu104", "nu140"]
	for i in 4:
		g._summon(2 + i / 2, foes[i])
		g._summon(1 - i / 2, mine[i])
	if what in ["mouth", "mouth_us"]:
		for t in 2:
			(g.board(t) as Array).pop_back()
		g.s.turn_team = 1 if what == "mouth" else 0
	elif what == "bite":
		g.board(0)[3].flags["bites"] = 0
		g.board(0)[3].flags.erase("bite_fresh")
	var tide = load("res://src/tag/ext/tide.gd").new()
	if what in ["mouth", "mouth_us"]:
		tide.op(g, ["tide_mouth", ""], 0 if what == "mouth" else 2, 0, 0)
		g.s.teams[0 if what == "mouth" else 1]["mouth_active"] = true
	var stomach := int(g.board(0)[0].uid)
	if what in ["wave", "wave_us"]:
		g.events.clear()
		b.ev_i = 0
		b._sync()
		g._run([["tide_wave", "", 6]], 0 if what == "wave" else 2, 0, 0)
	elif what == "again":
		g.s.teams[0]["again"] = true
	if not what in ["wave", "wave_us"]:
		g.events.clear()
		b.ev_i = 0
	b._sync()
	b.busy = false
	if what in ["wave", "wave_us"]:
		await b._pump()
	b.busy = true
	await b.get_tree().create_timer(2.5).timeout
	match what:
		"draw":
			for t in 2:
				g.s.teams[t].life = 0
			g._check_over()
		"rise":
			tide.start_board(g, 0)
		"sink":
			g._run([["destroy", "enemy_units"]], 0, 0, 0)
			g._reap()
		"wave", "wave_us":
			tide.start_board(g, 0 if what == "wave" else 1)
		"again":
			tide.next_team(g, 0, 1)
			g._ev({"t": "turn", "team": 0, "mana": g.mana()})
		"ate", "ate_back":
			g._run([["tide_eat", ""]], 1, stomach, 0)
			if what == "ate_back":
				g._bounce(stomach)
		"mouth", "mouth_us":
			var by := 2 if what == "mouth" else 1
			g._ev({"t": "play", "seat": by, "cid": "nu140", "hi": -1, "target": 0, "mana": g.mana()})
			tide.redirect_unit(g, by, "nu140")
		"bite":
			var biter: Dictionary = g.board(0)[3]
			for left in [1, 0]:
				biter.sick = false
				biter.flags["bites"] = BITES - left
				g._ev({"t": "trigger", "cid": String(biter.cid), "seat": int(biter.owner), "uid": int(biter.uid)})
				g._ev({"t": "ready", "uid": int(biter.uid)})
				b.busy = false
				await b._pump()
				b.busy = true
				await b.get_tree().create_timer(0.8).timeout
	b.busy = false
	b._pump()
