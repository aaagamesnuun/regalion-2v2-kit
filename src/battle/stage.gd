extends RefCounted
## 卓（b＝src/tag/table.gd）の出来事の再生のうち、演出の中身：
## 攻撃（引く→当てる→止める→のけぞる→戻る）・ダメージ・王・倒れる・駒が出る・呪文・強化・言葉・条件つきの効果・とどめ。
## 待ちは b._wait()（演出の速さに掛かる）。--auto（b.instant）では待たずに数字だけ進む。
## 描くのは見た目（b.look＝src/tag/look2.gd）。つまみは tune.gd（LAB の見出し「演出」）。
##
## 出来事は1つずつ来るが、同じ瞬間に見せたいもの（当たりと反撃・続けて倒れる駒）は、先の出来事を覗いて一緒に見せ、
## あとから来た本体は飛ばす（skip）。覗くだけで、卓の再生の順番（b.ev_i）は動かさない。

const Tune = preload("tune.gd")

var b
var atk: Dictionary = {}       # いま攻撃している駒 {a, uid, home, team, target, dir, hit_i, counter_i}（当てた所で止まっている間）
var src: Dictionary = {}       # 効果の出どころ {pos, uid}（ここから対象へ細い線を引く）
var skip: Dictionary = {}      # まとめて見せた出来事の番号
var dead_at: Dictionary = {}   # 倒れた駒の場所（"札|席" → 場所。「倒れたとき」の線の始点）
var king: Array = []           # 王の板の演出（チームごと）{t: 始まってからの秒（-1＝なし）, kind: hold｜hit｜heal｜final, amp, dur}
var king_out := [false, false] # とどめを受けた王
var mana_t := -1.0             # マナが増えた瞬間からの秒（増えた升を光らせる）
var mana_n := 0
var finals := 0
var _wired := -9


func setup(battle) -> void:
	b = battle
	reset()


func reset() -> void:
	atk = {}
	src = {}
	skip = {}
	dead_at = {}
	king = [{"t": -1.0, "kind": "", "amp": 0.0, "dur": 0.0}, {"t": -1.0, "kind": "", "amp": 0.0, "dur": 0.0}]
	king_out = [false, false]
	mana_t = -1.0
	finals = 0
	_wired = -9


func tick(delta: float) -> void:
	var dt: float = delta * float(b.speed)
	var live := false
	for t in 2:
		var kf: Dictionary = king[t]
		if float(kf.t) >= 0.0:
			kf.t = float(kf.t) + dt
			if float(kf.t) >= float(kf.dur):
				kf.t = -1.0
			live = true
	if mana_t >= 0.0:
		mana_t += dt
		if mana_t > 0.36:
			mana_t = -1.0
		live = true
	if live:
		b.lay_hud.queue_redraw()


func _alive(a) -> bool:
	return a != null and is_instance_valid(a) and not a.gone


func _unit(uid: int):
	var a = b.units.get(uid)
	return a if _alive(a) else null


## 次の出来事（k 個先。無ければ {}）。
func _next(k: int = 0) -> Dictionary:
	var i: int = int(b.ev_i) + k
	return b.g.events[i] if i < (b.g.events as Array).size() else {}


func _king_fx(team: int, kind: String, dur: float, amp: float = 1.0) -> void:
	king[team] = {"t": 0.0, "kind": kind, "amp": amp, "dur": dur}
	b.lay_hud.queue_redraw()


## 攻撃している駒が、当てた所で止まっているか（列の並べ直しは、この駒を動かさない）。
func holds(a) -> bool:
	return not atk.is_empty() and atk.get("a") == a


## 攻撃の途中を片づける（当てた所で止まっている駒を、置き場へ戻す）。
func settle(dur: float = 0.16) -> void:
	if not atk.is_empty():
		_atk_return(dur, false)


func pump_end() -> void:
	settle(0.16)
	src = {}
	skip = {}


func _atk_return(dur: float, knocked: bool) -> void:
	var a = atk.get("a")
	var home: Vector2 = atk.get("home", Vector2.ZERO)
	atk = {}
	if _alive(a):
		home = b.slot_of(a)
		a.z_index = 1
		a.go(home, 0.0, 1.0, dur, Tween.TRANS_BACK if knocked else Tween.TRANS_CUBIC, Tween.EASE_OUT)


## 効果の出どころから対象へ、細い線。引いたら true（続けて同じ出どころから引くときは、待ちを重ねない）。
func _wire(to: Vector2, col = null) -> bool:
	if b.instant or not src.has("pos"):
		return false
	var from: Vector2 = src.pos
	if from.distance_to(to) < 70.0:
		return false
	b.fx.add({"kind": "wire", "pos": from, "to": to, "col": b.look.BONE if col == null else col, "dur": 0.42})
	var first: bool = _wired != int(b.ev_i) - 2
	_wired = int(b.ev_i) - 1
	return first


## ダメージの数字の札（跳ねて落ちる）。hold＝当たりの止めの秒：その間は出た所で大きいまま止まっていて、止めが明けてから跳ねる
## （当たった瞬間に、止め・音・数字がそろって出る）。on＝この駒に付いて動く（当てて戻る駒の反撃の数字は、駒といっしょに帰る）。
func _num(pos: Vector2, n: int, vx: float, big: bool = false, hold: float = 0.0, on = null) -> void:
	if b.instant or not Tune.dmg_num() or n == 0:
		return
	var c := 5.0 if absi(n) < 5 else 6.0
	if big:
		c = 8.0
	var d := {"kind": "hop", "pos": pos, "text": "%+d" % n, "vx": vx, "vy": 300.0 if not big else 340.0, "floor": 26.0 if not big else 44.0,
		"c": c, "heal": n > 0, "hold": hold, "dur": (0.86 if not big else 1.1) + hold}
	if _alive(on):
		d["unit"] = on
		d["off"] = pos - (on.position as Vector2)
	b.fx.add(d)


## 駒の数字を進める（体力・不屈・猛毒で倒れた印）。by＝与えた駒（効果なら null）。
func _apply_dmg(a, e: Dictionary, by = null) -> void:
	var before := int(a.pub.get("hp", 0))
	a.pub["hp"] = int(e.hp)
	if bool(e.get("tough", false)):
		# 不屈：体力1で残った。小札は使い終わりの形になる
		a.pub["tough"] = false
		b.look.stamp(a.position + Vector2(0, -a.w * 0.42), b.Cards.kw_name("tough"), b.look.BONE, 32, 0.9)
		b.sfx.play("armor", -2.0)
		if b.look.has_method("shell_break"):
			b.look.shell_break(a)
		a.fxv["chip_k"] = "tough"
		a.fx_run("chip_pop", 1.0, 0.0, 0.34)
	elif int(e.hp) <= 0 and int(e.n) < before and _alive(by) and ((by.pub.get("kw", []) as Array).has("poison")):
		# 猛毒：与えたダメージより体力が残っていても倒れる
		b.look.stamp(a.position + Vector2(0, -a.w * 0.42), b.Cards.kw_name("poison"), b.look.BONE, 32, 0.9)
		b.sfx.play("poison", -2.0)
		by.fxv["chip_k"] = "poison"
		by.fx_run("chip_pop", 1.0, 0.0, 0.34)
	a.fx_run("pop_hp", 1.0, 0.0, 0.28)
	a.queue_redraw()


# ================================================================ 攻撃
## この攻撃の「当たり」と「反撃」の出来事の番号を、先に探す（無ければ -1）。
func _scan_attack(uid: int, tgt: int) -> Dictionary:
	var ev: Array = b.g.events
	var hit := -1
	var counter := -1
	var i: int = int(b.ev_i)
	while i < ev.size():
		var x: Dictionary = ev[i]
		var t := String(x.get("t", ""))
		if t in ["attack", "play", "turn", "end", "over", "die", "ask", "resume", "bounce", "steal", "flip"]:
			break
		if tgt < 0 and t == "face" and int(x.team) == -1 - tgt and String(x.get("why", "")) == "attack":
			hit = i
		elif tgt > 0 and t == "dmg" and int(x.uid) == tgt:
			hit = i
			counter = -1
		elif t == "dmg" and int(x.uid) == uid and hit >= 0:
			counter = i
		i += 1
	return {"hit": hit, "counter": counter}


## 攻撃：少し引いてから当てる（0.22 秒）。当てた所で止まり、次の「当たり」の出来事で数字が動く。
func attack(e: Dictionary) -> void:
	settle(0.14)
	src = {}
	var a = _unit(int(e.uid))
	if a == null:
		return
	var team := int(a.get_meta("team"))
	var home: Vector2 = b.slot_of(a)
	var tgt := int(e.target)
	var to: Vector2 = b.target_pos(tgt)
	var half_t := Vector2(180.0, 48.0)
	var ta = _unit(tgt) if tgt > 0 else null
	if ta != null:
		to = b.slot_of(ta)
		half_t = ta.size() * 0.5
	elif tgt < 0:
		half_t = (b.king_rect(-1 - tgt) as Rect2).size * 0.5
	var dist := home.distance_to(to)
	var dir := (to - home) / dist if dist > 1.0 else Vector2(0, -1.0 if team == 0 else 1.0)
	# 当てる所：縁が少し重なるまで
	var half_a: Vector2 = a.size() * 0.5
	var touch := INF
	if absf(dir.x) > 0.001:
		touch = minf(touch, (half_a.x + half_t.x) / absf(dir.x))
	if absf(dir.y) > 0.001:
		touch = minf(touch, (half_a.y + half_t.y) / absf(dir.y))
	# 重ねる深さ：駒どうしは縁が少し重なるまで。ただし下から当てるときは浅く（相手の下の端の攻撃力・体力の札が、
	# 当たった瞬間に替わるのを隠さない）。王の板は縁に触れるだけ（ライフの数字を隠さない。とどめは長く止まるので特に）。
	var bite := 6.0 if tgt < 0 or dir.y < -0.3 else 36.0
	var reach := clampf(dist - touch + bite, 30.0, maxf(30.0, dist))
	var stop := home + dir * reach
	var scan := _scan_attack(int(e.uid), tgt)
	atk = {"a": a, "uid": int(e.uid), "home": home, "team": team, "target": tgt, "dir": dir, "hit_i": int(scan.hit), "counter_i": int(scan.counter)}
	a.z_index = 3
	b.look.attack_fx(a, to)
	b.sfx.play("slide", -3.0)
	a.go(home - dir * 22.0, 0.0, 1.05, 0.10, Tween.TRANS_QUAD, Tween.EASE_OUT)
	await b._wait(0.10)
	if not _alive(a) or not holds(a):
		return
	a.go(stop, 0.0, 1.05, 0.11, Tween.TRANS_QUART, Tween.EASE_IN)
	await b._wait(0.12)
	if int(scan.hit) < 0 and holds(a) and String(_next().get("t", "")) in ["die", "attack", "play", "turn", "end", "over", ""]:
		_atk_return(0.2, false)      # 何にも当たらなかった（攻撃するときの効果で倒れた、など）


## 駒へのダメージ。攻撃の当たりなら「止め」が入る。
func dmg(e: Dictionary) -> void:
	var i: int = int(b.ev_i) - 1
	if skip.has(i):
		skip.erase(i)
		return
	var a = _unit(int(e.uid))
	if a == null:
		return
	if not atk.is_empty() and i == int(atk.hit_i):
		await _clash(e, a)
		return
	var back: bool = not atk.is_empty() and i == int(atk.counter_i) and holds(a)
	# 効果のダメージ（呪文・出たとき・倒れたとき）：出どころから細い線が走ってから
	if not back and _wire(a.position):
		await b._wait(0.08)
		if not _alive(a):
			return
	var n := int(e.n)
	a.flash(1.0, 0.22)
	b.look.hit_spark(a.position, n)
	b.sfx.play("hit", clampf(-5.0 + n, -5.0, 1.0), clampf(1.1 - n * 0.03, 0.82, 1.1))
	_apply_dmg(a, e, atk.get("a") if back else null)
	if back:
		# 遅れて来た反撃（あいだに別の出来事が入ったとき）：受けて、置き場へ戻る
		var d: Vector2 = atk.dir
		_num(a.position + Vector2(0, -a.w * 0.2), -n, -70.0 if d.x >= 0.0 else 70.0)
		_atk_return(0.3, true)
	else:
		_num(a.position + Vector2(0, -a.w * 0.2), -n, 50.0)
		a.knock(b.slot_of(a), Vector2.ZERO)
	# 続けて別の駒へのダメージ（全体へ、など）は、少しずつずらして重ねる
	var nx := _next()
	var more: bool = String(nx.get("t", "")) == "dmg" and (atk.is_empty() or (int(b.ev_i) != int(atk.hit_i) and int(b.ev_i) != int(atk.counter_i)))
	await b._wait(0.07 if more else 0.34)


## 攻撃が当たった瞬間：白く抜ける・火花・音・数字（体力の札も替わる）が同じフレームに出て、そのまま止まる
## → 止めが明けたら数字が跳ね、相手がのけぞる → 攻撃した駒が戻る（反撃なしは、そのまま離れる）。
func _clash(e: Dictionary, t) -> void:
	var at = atk.get("a")
	var dir: Vector2 = atk.dir
	var n := int(e.n)
	var ce: Dictionary = {}
	var ci := int(atk.counter_i)
	if ci == int(b.ev_i) and _alive(at):
		ce = b.g.events[ci]      # すぐ続く反撃は、同じ瞬間に見せる
		skip[ci] = true
	var contact: Vector2 = (at.position + t.position) * 0.5 if _alive(at) else t.position
	var lethal: bool = int(e.hp) <= 0 and not bool(e.get("tough", false))
	var stop: float = Tune.hit_stop() * (1.6 if lethal else 1.0)
	var vx := 80.0 if dir.x >= 0.0 else -80.0
	t.flash(1.0, 0.26, stop)
	b.look.hit_spark(contact, n + (int(ce.n) if not ce.is_empty() else 0))
	b.sfx.play("hit", clampf(-4.0 + n * 1.2, -4.0, 3.0), clampf(1.08 - n * 0.035, 0.78, 1.08))
	if ci < 0:
		b.sfx.play("first", -7.0, 1.1)      # 反撃なし：切り抜ける音
	_apply_dmg(t, e, at)
	_num(t.position + Vector2(0, -t.w * 0.2), -n, vx, false, stop, t)
	if not ce.is_empty():
		at.flash(1.0, 0.26, stop)
		_apply_dmg(at, ce, t)
		_num(at.position + Vector2(0, -at.w * 0.2), -int(ce.n), -vx, false, stop, at)
	await b._wait(stop)
	if _alive(t):
		t.knock(b.slot_of(t), dir * (10.0 + minf(float(n), 6.0) * 3.0), 0.05, 0.24)
	if not ce.is_empty() and _alive(at):
		_atk_return(0.3, true)
	elif ci < 0:
		_atk_return(0.24, false)
	await b._wait(0.3)


# ================================================================ 王
## 王へのダメージ：当たった瞬間に止めて、板が揺れ、数字が大きくなる。ライフが尽きる一撃は「とどめ」。
func face(e: Dictionary) -> void:
	var team := int(e.team)
	var n := int(e.n)
	var i: int = int(b.ev_i) - 1
	var main: bool = not atk.is_empty() and i == int(atk.hit_i)
	var rect: Rect2 = b.king_rect(team)
	var c := rect.get_center()
	if not main and _wire(c):
		await b._wait(0.08)
	if String(e.get("why", "")) == "fatigue" and not b.instant:
		b.look.stamp(c + Vector2(0, 84.0 if team == 1 else -84.0), "山切れ", b.look.BONE, 16, 1.0)
	if int(e.life) <= 0 and not bool(king_out[team]):
		await _final(e, main)
		return
	var edge := c + (Vector2(0, rect.size.y * 0.5) if team == 1 else Vector2(0, -rect.size.y * 0.5))
	if main and _alive(atk.get("a")):
		edge.x = clampf(float(atk.a.position.x), rect.position.x + 30.0, rect.end.x - 30.0)
	# 当たった瞬間：板が白く抜けて新しいライフが出る・火花・音・数字が同じフレーム → 止め → 板が揺れて数字が跳ねる
	var stop: float = Tune.hit_stop() * 1.25
	b.v.life[team] = int(e.life)
	_king_fx(team, "hold", 0.4)
	b.look.hit_spark(edge, n)
	b.sfx.play("hit_face", clampf(-5.0 + n, -5.0, 2.0), clampf(1.1 - n * 0.025, 0.85, 1.1))
	_num(_king_num_pos(team), -n, 60.0, true, stop)
	b.lay_hud.queue_redraw()
	await b._wait(stop)
	_king_fx(team, "hit", 0.5, 0.6 + minf(float(n), 8.0) * 0.12)
	if main:
		_atk_return(0.28, true)
	b.lay_hud.queue_redraw()
	await b._wait(0.4)


## 王の数字の札が出る所：板の右寄り（ライフの数字の右。止めの間に大きくなっても、新しいライフを隠さない）。
func _king_num_pos(team: int) -> Vector2:
	var rect: Rect2 = b.king_rect(team)
	return Vector2(rect.end.x - 80.0, rect.get_center().y + (36.0 if team == 1 else -36.0))


## とどめ：最後の一撃だけ長く止めて、王の板が割れ、決着の印。（約 2 秒。1試合に1回）
func _final(e: Dictionary, main: bool) -> void:
	var team := int(e.team)
	var n := int(e.n)
	var rect: Rect2 = b.king_rect(team)
	finals += 1
	king_out[team] = true
	if b.instant:
		b.v.life[team] = int(e.life)
		if main:
			_atk_return(0.0, false)
		return
	var first := finals == 1
	var stop := 0.5 if first else 0.2
	# 最後の一撃も、当たった瞬間に新しいライフと数字を出して、長く止める → 板が割れる
	b.v.life[team] = int(e.life)
	_king_fx(team, "hold", 1.0)
	b.fx_top.add({"kind": "flash", "col": b.look.BONE, "a": 0.5, "dur": 0.4})
	b.sfx.play("hit_face", 3.0, 0.72)
	_num(_king_num_pos(team), -n, 60.0, true, stop)
	b.lay_hud.queue_redraw()
	await b._wait(stop)
	_king_fx(team, "final", 1.0, 2.0)
	b.look.king_break_fx(rect)
	b.sfx.play("crown", 0.0)
	if main:
		_atk_return(0.3, true)
	b.lay_hud.queue_redraw()
	await b._wait(0.4)
	if first:
		b.look.fx_banner("決着", "", b.look.BONE if team == 1 else b.look.C_FOE, {"style": "flank", "tsize": 96, "dur": 1.25})
		await b._wait(1.1)


## 回復：下から数字が上がる。
func heal(e: Dictionary) -> void:
	var team := int(e.team)
	var rect: Rect2 = b.king_rect(team)
	_wire(rect.get_center())
	b.v.life[team] = int(e.life)
	_king_fx(team, "heal", 0.36)
	if not b.instant and Tune.dmg_num():
		b.fx.add({"kind": "hop", "pos": Vector2(rect.end.x - 96.0, rect.get_center().y + (30.0 if team == 1 else -42.0)), "text": "%+d" % int(e.n), "rise": true, "c": 6.0, "heal": true, "dur": 0.9})
	b.sfx.play("bell", -3.0, 1.3)
	b.lay_hud.queue_redraw()
	await b._wait(0.35)


# ================================================================ 倒れる
## 白く抜けて、割れて落ちる（0.36 秒）。続けて倒れる駒は、同じ瞬間にまとめる。
func die(e: Dictionary) -> void:
	var i: int = int(b.ev_i) - 1
	if skip.has(i):
		skip.erase(i)
		return
	var list: Array = [e]
	var j: int = int(b.ev_i)
	var ev: Array = b.g.events
	while j < ev.size() and String(ev[j].get("t", "")) == "die":
		list.append(ev[j])
		skip[j] = true
		j += 1
	var fallen: Array = []
	var teams := {}
	for d in list:
		var a = b.units.get(int(d.uid))
		if a == null or not is_instance_valid(a):
			continue
		dead_at["%s|%d" % [String(a.cid), int(a.pid)]] = b.slot_of(a)
		b.units.erase(int(d.uid))
		teams[int(d.team)] = true
		if holds(a):
			atk = {}
		if b.hover == a:
			b.hover = null
		a.set_hl("")
		a.flash(1.0, 0.4)
		fallen.append(a)
	if fallen.is_empty():
		return
	b.sfx.play("burn", -3.0)
	await b._wait(0.1)
	for a in fallen:
		if is_instance_valid(a):
			b.look.crumble_fx(a)
			a.vanish(0.12)
	b.sfx.play("stamp", -7.0, 0.66)
	await b._wait(0.26)
	for t in teams:
		b._layout_row(int(t), 0.25)


## 「倒れたとき」「手番の始め・終わり」「攻撃するとき」の効果：ここから先の効果は、この駒（倒れた所）から線が出る。
func trigger(e: Dictionary) -> void:
	var uid := int(e.get("uid", 0))
	var a = _unit(uid) if uid > 0 else null
	var at := Vector2.INF
	if a != null:
		at = a.position
		a.punch(0.08, 0.2)
		b.look.pulse_fx(a)
	else:
		at = dead_at.get("%s|%d" % [String(e.cid), int(e.seat)], Vector2.INF)
		if at == Vector2.INF:
			at = Vector2(b.sz.x * 0.5, b.row_y(0 if int(e.seat) < 2 else 1))
		b.look.ghost_fx(at, int(e.seat))
	src = {"pos": at, "uid": uid}
	b.sfx.play("pick", -6.0, 0.8)
	await b._wait(0.2)


# ================================================================ 出す
## 条件つきの効果の小札（札の上の辺）。on_keys＝合っている条件。新しく点いた条件があれば true。
func set_trigs(a, c: Dictionary, on_keys: Array, pop: bool = false) -> bool:
	var ts: Array = b.Cards.trigs_of(c)
	if ts.is_empty():
		if a.has_meta("trigs"):
			a.remove_meta("trigs")
			a.queue_redraw()
		return false
	var out: Array = []
	var was: Array = a.get_meta("trigs") if a.has_meta("trigs") else []
	var lit := false
	for k in ts:
		var on: bool = on_keys.has(k)
		out.append([String(k), on])
		if on:
			var old := false
			for w in was:
				if String(w[0]) == String(k) and bool(w[1]):
					old = true
			if not old:
				lit = true
	if out != was:
		a.set_meta("trigs", out)
		a.queue_redraw()
		if lit and pop:
			a.fx_run("tab_pop", 1.0, 0.0, 0.3)
	return lit


## 札を出す：だれが何を出したかを、読める大きさで見せる（自分の札は短く）。対象があれば、線が走る。
func play(e: Dictionary) -> void:
	settle(0.14)
	src = {}
	var seat := int(e.seat)
	var cid := String(e.cid)
	var c: Dictionary = b.Cards.get_card(cid)
	b.v.mana = int(e.mana)
	b.v.hand_n[seat] = maxi(0, int(b.v.hand_n[seat]) - 1)
	var a = null
	var hi := int(e.get("hi", -1))
	if seat == b.me and hi >= 0 and hi < (b.hand as Array).size() and is_instance_valid(b.hand[hi]) and String(b.hand[hi].cid) == cid:
		a = b.hand[hi]
		b.hand.remove_at(hi)
		if b.hover == a:
			b.hover = null
	else:
		a = b._make_hand(cid, b.seat_spot(seat))
		a.set_w(60.0)
	if b.holder != null:
		b.holder.played(a)
	a.mode = "show"
	a.set_open(false)
	a.set_dim(0.0)
	a.set_hl("")
	a.set_tilt(Vector2.ZERO)
	a.z_index = 4
	a.set_art_play(b.art_live)
	a.set_meta("team", 0 if seat < 2 else 1)
	set_trigs(a, c, e.get("conds", []), false)
	b.pending = a
	b.sfx.play("play")
	b._layout_hand(0.2)
	b.lay_hud.queue_redraw()
	# 支払いの表示（上の共有マナの数・下の払い方の内訳）と、手札の条件の札の点け替えは同じ瞬間に
	# （astra r3：払って 4/6 になったのに、手札の先陣・締めが緑のまま残っていた。連携が点いたときの小さな音は、ここで1回だけ）
	if seat < 2 and b.has_method("mark_trigs_hand"):
		b.mark_trigs_hand(seat != b.me)      # 味方が出した所で、手札の条件の札を点け替える（相方が出した → 連携が点いて、小さな音）
	# 払い方の内訳（差し入れ・自分のマナを使ったときだけ）。言葉は「差し入れ −1」にそろえる（astra r3）
	var paid: Dictionary = e.get("paid", {})
	var notes: Array = []
	if int(paid.get("gift", 0)) > 0:
		notes.append("差し入れ −%d" % int(paid.gift))
	if int(paid.get("own", 0)) > 0:
		notes.append("自分のゴールド −%d" % int(paid.own))
	if not notes.is_empty() and not b.instant:
		b.look.stamp(_seat_note_pos(seat, "gift"), "　".join(notes), b.look.BONE, 16, 1.0)
	var mine: bool = seat == b.me and not b.auto_me
	var spot := Vector2(b.sz.x * 0.5, b.mid_y() + (40.0 if seat < 2 else -40.0))
	var rw: float = float(b.REVEAL_W) if not mine else 200.0
	a.set_w(rw)
	if a.has_meta("from_paper"):      # 手に持っていた紙の所から、そのまま続ける
		var fp: Array = a.get_meta("from_paper")
		a.remove_meta("from_paper")
		a.stop_move()
		a.position = fp[0]
		a.scale = Vector2.ONE * (float(fp[1]) / rw)
	a.redraw()
	if _show_on():
		b.holder.show_card(a)
	a.go(spot, 0.0, 1.0, 0.22)
	await b._wait(0.25)
	if not mine:
		b.look.who_fx(spot + Vector2(0, -rw * 0.7 - 24.0), b.seat_name(seat), seat)
		await b._wait(0.95)
	else:
		await b._wait(0.12)
	if int(e.get("target", 0)) != 0 and is_instance_valid(a):
		var to: Vector2 = b.target_pos(int(e.target))
		if not b.instant:
			b.fx.add({"kind": "shot", "pos": a.position, "to": to, "col": b.look.C_ACT if (c.get("kw", []) as Array).has("ride") else b.look.C_ATK, "dur": 0.36})
		b.sfx.play("first", -6.0, 1.15)
		await b._wait(0.24)
	if String(c.get("kind", "m")) != "m":
		b.pending = null
		src = {"pos": spot, "uid": 0}
		if is_instance_valid(a):
			if b.holder != null:
				b.holder.show_end(a)
			a.vanish(0.4)
		await b._wait(0.2)


func _show_on() -> bool:
	return b.holder != null and b.holder.paper_on() and bool(b.Lab.val("hold_show", true))


## 駒が出る：置き場の上へ来て、落ちて、止まった瞬間に細い輪（0.45 秒）。
func summon(e: Dictionary) -> void:
	var uid := int(e.uid)
	var team := int(e.team)
	var cid := String(e.cid)
	var c: Dictionary = b.Cards.get_card(cid)
	var a = null
	if b.pending != null and is_instance_valid(b.pending) and String(b.pending.cid) == cid:
		a = b.pending
		b.pending = null
		if b.holder != null:
			b.holder.show_end(a)
		a.art.keep = true        # 生の3Dを手放さずに、場へ移す
		a.get_parent().remove_child(a)
		b.lay_units.add_child(a)
		a.art.keep = false
		a.mode = "unit"
		if a.has_meta("trigs"):
			a.remove_meta("trigs")
	else:
		a = b.CardActor.new()
		a.setup(b, cid, "unit", b.row_w(team))
		# 効果で出る駒：出どころから飛んでくる
		a.position = src.get("pos", Vector2(b.sz.x * 0.5, b.row_y(team)))
		a.scale = Vector2(0.5, 0.5)
		b.lay_units.add_child(a)
	a.uid = uid
	a.pid = int(e.seat)
	a.mine = team == 0
	a.set_meta("mate", int(e.seat) == 1)
	a.set_meta("team", team)
	var kw: Array = (c.get("kw", []) as Array).duplicate()
	a.pub = {"atk": int(c.get("atk", 0)), "hp": int(c.get("hp", 0)), "max_hp": int(c.get("hp", 0)), "kw": kw, "sick": not kw.has("charge"), "tough": kw.has("tough"), "crowned": false, "asleep": false}
	b.units[uid] = a
	var slot: Vector2 = b._layout_row(team, 0.2, a)
	var w: float = b.row_w(team)
	if not is_equal_approx(a.w, w):
		var k: float = a.w / w * a.scale.x
		a.set_w(w)
		a.scale = Vector2(k, k)
	a.redraw()
	b.look.summon_begin(a)
	a.z_index = 2
	a.go(slot + Vector2(0, -52.0), 0.0, 1.14, 0.16)
	await b._wait(0.16)
	if not _alive(a):
		return
	a.go(slot, 0.0, 1.0, 0.09, Tween.TRANS_QUAD, Tween.EASE_IN)
	await b._wait(0.09)
	if not _alive(a):
		return
	a.z_index = 0
	b.look.land_fx(a, slot)
	b.sfx.play("place")
	if _show_on():
		# 着地の瞬間、場面の見せ場の演技（あれば）
		if not (bool(b.Lab.val("act_land", true)) and a.act_show(-5.0)):
			a.showoff(1.9)
			a.art.poke()
	src = {"pos": slot, "uid": uid}      # このあとの「出たとき」の効果は、この駒から
	await b._wait(0.2)


# ================================================================ 条件つきの効果・言葉
## 席ごとの知らせを出す場所（マナの言葉はマナの欄のそば）。
func _seat_note_pos(seat: int, kw: String) -> Vector2:
	var sz: Vector2 = b.sz
	if kw in ["gift", "debt", "save"]:
		if seat < 2:
			return (b.mana_rect() as Rect2).position + Vector2(165.0, -42.0)
		return (b.king_rect(1) as Rect2).get_center() + Vector2(0, 90.0)
	match b.vseat(seat):
		0:
			return Vector2(sz.x * 0.5, b.hand_top() - 70.0)
		1:
			return (b.mate_rect() as Rect2).position + Vector2(165.0, -30.0)
	return Vector2((b.seat_rect(seat) as Rect2).get_center().x, 156.0)


## 連携：相方の席からその札へ細い線が走り、名前の印（0.5 秒）。
func link(e: Dictionary) -> void:
	var seat := int(e.seat)
	var uid := int(e.get("uid", 0))
	var a = _unit(uid) if uid > 0 else null
	var to: Vector2 = src.get("pos", Vector2(b.sz.x * 0.5, b.mid_y()))
	var tag_at := to + Vector2(0, -60.0)
	if a != null:
		to = a.position
		tag_at = a.position + Vector2(0, -a.w * 0.42)
	var side: Color = b.look.C_ALLY if seat < 2 else b.look.C_FOE
	if not b.instant:
		b.fx.add({"kind": "wire", "pos": b.seat_spot(seat ^ 1), "to": to, "col": side, "dur": 0.6, "thick": true})
	b.sfx.play("bell", -3.0, 1.0)
	await b._wait(0.14)
	b.look.ctag_fx(tag_at, b.Cards.trig_name("link"), b.look.C_ACT, 32, 0.9)
	b.sfx.play("bell", -2.0, 1.26)
	if _alive(a):
		a.punch(0.08, 0.2)
	await b._wait(0.36)


## 言葉が働いた：駒の上に名前の小札がぽん（条件つきの効果なら緑。0.35 秒）。
func kwfx(e: Dictionary) -> void:
	var kw := String(e.get("kw", ""))
	var a = _unit(int(e.uid)) if e.has("uid") else null
	var at := Vector2.INF
	if a == null and e.has("seat"):
		at = _seat_note_pos(int(e.seat), kw)
	kw_chip(kw, String(e.get("text", "")), a, at)
	await b._wait(0.35)


## 言葉の小札を1つ出す（待たない）。出来事の kwfx と、ほかの持ち場（UI-F の攻撃のヒントなど）が同じ形で使う：
##   b.stage.kw_chip("charge")                    … 名前は Cards.kw_name。場所は画面のまんなか
##   b.stage.kw_chip("guard", "", 駒)             … 駒の上に出て、駒の小札も跳ねる
##   b.stage.kw_chip("", "反撃なし", 駒, Vector2.INF, false, "good") … 字だけ・音なし・緑の細い線
## style＝""（kw が条件つきの効果 Cards.pool_trigs なら緑の札、ほかは骨色の判子）｜"trig"（緑の札）｜"kw"（骨色の判子）
##   ｜"good"（得になる一言：紺の板に緑の細い線）｜"warn"（注意の一言：紺の板に琥珀の点線）。at を渡せば、駒より優先してそこへ出す。
##   good・warn の色と線は look2.gd の hint_style（1か所）。dur・size＝出ている秒と字の大きさ（UI-F の出せない理由は 1.4 秒・16）。
func kw_chip(kw: String, text: String = "", a = null, at: Vector2 = Vector2.INF, sound: bool = true, style: String = "", dur: float = 0.9, size: int = 32) -> void:
	var is_trig: bool = kw != "" and (b.Cards.pool_trigs() as Array).has(kw)
	if text == "":
		text = String(b.Cards.trig_name(kw) if is_trig else b.Cards.kw_name(kw))
	if not _alive(a):
		a = null
	if at == Vector2.INF:
		at = a.position + Vector2(0, -a.w * 0.42) if a != null else Vector2(b.sz.x * 0.5, b.mid_y())
	if style in ["good", "warn"]:
		var hs: Array = b.look.hint_style(style)
		b.look.ctag_fx(at, text, hs[0], size, dur, "dash" if bool(hs[1]) else "line")
		if sound:
			b.sfx.play("pick", -4.0, 1.2 if style == "good" else 0.85)
	elif style == "trig" or (style == "" and is_trig):
		b.look.ctag_fx(at, text, b.look.C_ACT, size, dur)
		if sound:
			b.sfx.play("bell", -3.0, 1.0)
			b.sfx.play("bell", -3.0, 1.26)
	else:
		b.look.stamp(at, text, b.look.BONE, size, dur)
		if sound:
			b.sfx.play("stamp", -2.0, 1.15)
		if a != null and kw != "" and ((a.pub.get("kw", []) as Array).has(kw)):
			a.fxv["chip_k"] = kw
			a.fx_run("chip_pop", 1.0, 0.0, 0.34)
	if a != null:
		a.punch(0.06, 0.18)
	b.lay_hud.queue_redraw()


## 強化・弱体：数字が1つずつ動く（0.32 秒。続けて別の駒が動くときは重ねる）。
func buff(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	if _wire(a.position):
		await b._wait(0.08)
		if not _alive(a):
			return
	var da := int(e.da)
	var dh := int(e.dh)
	a.fxv["atk_from"] = int(a.pub.atk)
	a.fxv["hp_from"] = int(a.pub.hp)
	a.pub["atk"] = int(e.atk)
	a.pub["hp"] = int(e.hp)
	a.pub["max_hp"] = int(a.pub.max_hp) + dh
	var steps := maxi(absi(da), absi(dh))
	var dur := clampf(0.07 * steps, 0.1, 0.3)
	a.fx_run("roll", 0.0, 1.0, dur)
	if da != 0:
		a.fx_run("pop_atk", 1.0, 0.0, dur + 0.16)
	if dh != 0:
		a.fx_run("pop_hp", 1.0, 0.0, dur + 0.16)
	b.look.delta_fx(a, da, dh)
	b.sfx.play("stamp", -3.0, 1.2 if da + dh >= 0 else 0.8)
	await b._wait(0.08 if String(_next().get("t", "")) == "buff" else 0.32)


## 言葉を得た：小札が飛んできて、並ぶ（0.32 秒）。
func kw_gain(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	var k := String(e.kw)
	if not (a.pub.kw as Array).has(k):
		(a.pub.kw as Array).append(k)
	if k == "tough":
		a.pub["tough"] = true
	if b.instant:
		a.queue_redraw()
		return
	var from: Vector2 = a.position + Vector2(0, -a.w * 0.95)
	if src.has("pos") and (src.pos as Vector2).distance_to(a.position) > 70.0:
		from = src.pos
	a.fxv["chip_hide"] = k
	a.queue_redraw()
	b.look.chip_fly_fx(a, k, from, 0.2)
	await b._wait(0.2)
	if _alive(a):
		a.fxv.erase("chip_hide")
		a.fxv["chip_k"] = k
		a.fx_run("chip_pop", 1.0, 0.0, 0.3)
		b.sfx.play("place", -3.0, 1.25)
	await b._wait(0.12)


func ready(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	a.pub["sick"] = false
	a.pub["asleep"] = false
	a.queue_redraw()
	a.punch(0.1)
	b.look.pulse_fx(a)
	await b._wait(0.2)


func sleep(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	if _wire(a.position):
		await b._wait(0.08)
		if not _alive(a):
			return
	a.pub["sick"] = true
	a.pub["asleep"] = true
	a.fxv["chip_k"] = "_sleep"
	a.fx_run("chip_pop", 1.0, 0.0, 0.34)
	b.look.stamp(a.position + Vector2(0, -a.w * 0.42), "眠っている", b.look.BONE, 16, 1.1)
	b.sfx.play("stamp", -4.0, 0.75)
	await b._wait(0.35)


func mana(e: Dictionary) -> void:
	b.v.mana = int(e.mana)
	var mine: bool = int(e.team) == 0
	mana_t = 0.0
	mana_n = int(e.n)
	var mp: Vector2 = (b.mana_rect() as Rect2).position + Vector2(165.0, -42.0) if mine else (b.king_rect(1) as Rect2).get_center() + Vector2(0, 90.0)
	b.look.stamp(mp, "ゴールド %+d" % int(e.n), b.look.BONE, 32, 1.0)
	b.sfx.play("bell", -2.0, 0.84)
	b.lay_hud.queue_redraw()
	await b._wait(0.35)


func bounce(e: Dictionary) -> void:
	var a = b.units.get(int(e.uid))
	if a == null or not is_instance_valid(a):
		return
	var seat := int(e.seat)
	b.units.erase(int(e.uid))
	if holds(a):
		atk = {}
	# 「手札へ」は戻っていく駒に付いて動き、駒と一緒に消える（astra r4 d：あとから同じ所へ詰めてきた駒に残らない）
	var off := Vector2(0, -a.w * 0.42)
	var tag: Dictionary = b.fx.add({"kind": "stamp", "pos": a.position + off, "text": "手札へ" if bool(e.back) else "消えた", "col": b.look.BONE, "size": 16, "dur": 0.5})
	if not b.instant:
		var follow := func(_v: float) -> void:
			if is_instance_valid(a):
				tag["pos"] = a.position + off * a.scale.y
		a.create_tween().tween_method(follow, 0.0, 1.0, b.D(0.5))
	b.sfx.play("slide")
	a.z_index = 3
	a.set_hl("")
	a.go(b.seat_spot(seat), 0.0, 0.5, 0.3)
	await b._wait(0.3)
	if is_instance_valid(a):
		a.vanish(0.2)
	if bool(e.back):
		b.v.hand_n[seat] = int(b.v.hand_n[seat]) + 1
		if seat == b.me:
			b.hand.append(b._make_my_hand(String(e.cid), b.seat_spot(b.me)))      # UI-E（astra r4 ②）：観戦なら裏のまま手札へ
			b._layout_hand(0.2)
	b._layout_row(int(e.team), 0.25)
	b.lay_hud.queue_redraw()


# ================================================================ 割りこみ・伏せた駒（W3 の出来事。聞く板は別の持ち場）
## 横取り：出てきた駒は、もう奪ったチームの列にいる。その上に印。
func steal(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	var at := Vector2(b.sz.x * 0.5, b.mid_y())
	if a != null:
		at = a.position + Vector2(0, -a.w * 0.42)
		a.punch(0.1, 0.22)
	b.look.ctag_fx(at, "横取り", b.look.C_ALLY if int(e.seat) < 2 else b.look.C_FOE, 32, 1.1)
	b.sfx.play("stamp", 0.0, 0.8)
	await b._wait(0.5)


## 横取りされた側に、払ったマナが戻る。
func refund(e: Dictionary) -> void:
	if int(e.team) == int(b.v.turn_team):
		b.v.mana = int(e.mana)
	if int(e.n) > 0 and not b.instant:
		b.look.stamp(_seat_note_pos(int(e.seat), "gift"), "ゴールド %+d" % int(e.n), b.look.BONE, 16, 1.0)
	b.lay_hud.queue_redraw()


## 伏せた駒が表になる：白く抜けて、元の札の絵と数字に替わる（受けたダメージと強化は残る）。
func flip(e: Dictionary) -> void:
	b.v.mana = int(e.mana)
	b.lay_hud.queue_redraw()
	var a = _unit(int(e.uid))
	if a == null:
		return
	a.flash(1.0, 0.3)
	b.sfx.play("play")
	await b._wait(0.1)
	if not _alive(a):
		return
	var c: Dictionary = b.Cards.get_card(String(e.cid))
	var grown: int = int(a.pub.get("max_hp", 0)) - int(a.card.get("hp", 0))
	a.cid = String(e.cid)
	a.card = c
	var kw: Array = (a.pub.get("kw", []) as Array).duplicate()
	for k in c.get("kw", []):
		if not kw.has(k):
			kw.append(k)
	a.pub["kw"] = kw
	a.pub["atk"] = int(e.atk)
	a.pub["hp"] = int(e.hp)
	a.pub["max_hp"] = int(c.get("hp", 0)) + grown
	a.pub["tough"] = kw.has("tough")
	a.redraw()
	b.look.land_fx(a, a.position)
	src = {"pos": a.position, "uid": int(e.uid)}
	await b._wait(0.3)


## 裏のまま倒れた駒の正体：倒れた所に、名前だけ出す。
func reveal(e: Dictionary) -> void:
	var at: Vector2 = dead_at.get("_down|%d" % int(e.seat), Vector2.INF)
	if at == Vector2.INF or b.instant:
		return
	b.look.stamp(at, String(b.Cards.get_card(String(e.cid)).get("name", "")), b.look.BONE, 16, 1.2)
