extends RefCounted
## 看取られた太陽（pools/night_m.gd）の見せ方。石になる・白む（居なかったことにする）・目配せ・数え唄の灯・手渡し。
## 卓（b＝src/tag/table.gd）とのつなぎ目（どれも1行。night_view.gd と同じ所）：
##   ・_show(e)：`if await mitori.feed(e): return` ／ _sync()：`mitori.sync()`
##   ・look2.gd：draw_hud の終わりに `b.mitori.draw_hud(ci)`、draw_fx の知らない種類は `b.mitori.draw_fx(ci, it)`
## 灯の色は、見ている者の数と色の対応そのもの（1青・2緑・3紫・4赤・5黄）。画面では説明しない。
## ルールの状態は持たない。ほかの箱では何も描かない。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const Colors = preload("colors.gd")
const SONG := ["ひとつ　ひとりは　ゆめのうち", "ふたつ　ふたりで　ここにおる", "みっつ　みたりは　ひとごろし", "よっつ　よたりで　いくさして", "いつつ　いしなる　みやこかな"]
const HUE := ["u", "g", "p", "r", "y"]
const GROUP := "看取られた太陽"
const PX := 3.0
## 灯（9×9）：取っ手が2つ。.＝なし、#＝枠、o＝火
const LAMP := [".##...##.", "#..#.#..#", "#..#.#..#", ".#######.", ".#.....#.", ".#.ooo.#.", ".#.ooo.#.", ".#.ooo.#.", ".#######."]
## 目（13×7）：#＝縁、w＝白目。黒目は動かして重ねる
const EYE := ["...#######...", ".##wwwwwww##.", "#wwwwwwwwwww#", "#wwwwwwwwwww#", "#wwwwwwwwwww#", ".##wwwwwww##.", "...#######..."]
const EYE_SHUT := ["", "", "", "##.........##", "..##.....##..", "....#####....", ""]

var b
var plus := 0            # この手番の「数を多く数える」


static func reg() -> void:
	Lab.reg_bool("mi_lamps", "数え唄の灯", true, GROUP)
	Lab.reg_bool("mi_song", "数えたとき、唄が出る", true, GROUP)
	Lab.reg_bool("mi_eyes", "目配せで、目が合う", true, GROUP)
	Lab.reg_bool("mi_lines", "始まりと終わりの一言", true, GROUP)
	Lab.reg("mi_pale", "白んで消えるまで", 1.0, 0.3, 2.5, 0.1, GROUP, "×")


func setup(battle) -> void:
	b = battle
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--mitori_demo="):      # 撮影用：始まって3秒で、いまの盤の駒を使って出来事だけを流す（stone,pale,gaze,count3,toss）
			b.get_tree().create_timer(3.0).timeout.connect(_demo.bind(String(a).substr(14).split(",")))


static func on() -> bool:
	return Cards.uses("gaze") or Cards.uses("count1") or Cards.uses("count2") or Cards.uses("count3")


## 対戦の始まりの一言（ほかの箱・LAB で切ったときは ""）。
static func open_line() -> String:
	return "お天道様は、もう見ていない。" if on() and bool(Lab.val("mi_lines", true)) else ""


## 決着の一言。winner＝0 味方・1 敵・-1 引き分け。
static func end_line(winner: int) -> Array:
	if not (on() and bool(Lab.val("mi_lines", true))):
		return []
	return ["ふたりとも、", "まだ居る。"] if winner == 0 else (["もう、だれも", "見ていない。"] if winner == 1 else ["四人とも、", "目をとじた。"])


func _demo(list: Array) -> void:
	if b.g == null:
		return
	var foes: Array = b.g.board(1)
	var allies: Array = b.g.board(0)
	for x in list:
		match String(x):
			"stone":
				for u in foes:
					b.g.events.append({"t": "kwfx", "uid": int(u.uid), "kw": "stone", "text": "石にする"})
			"pale":
				if not foes.is_empty():
					b.g.events.append({"t": "vanish", "uid": int(foes[0].uid)})
			"gaze":
				if not allies.is_empty():
					b.g.events.append({"t": "kwfx", "uid": int(allies[-1].uid), "kw": "gaze", "text": "目配せ"})
			"toss":
				b.g.events.append({"t": "gain", "seat": 1, "cid": String(b.g.s.seats[0].hand[0])})
			_ when String(x).begins_with("count"):
				b.g.events.append({"t": "kwfx", "uid": int(allies[-1].uid) if not allies.is_empty() else 0, "kw": String(x), "text": "数え"})
	b._pump()


func _unit(uid: int):
	return b.stage._unit(uid) if uid > 0 else null


## この箱の音（tools/mitori_audio.js）。音の組に無ければ、ほかの音で代える（代えが無ければ鳴らさない）。
func _se(name: String, db: float = 0.0, pitch: float = 1.0, alt: String = "", alt_db: float = 0.0, alt_pitch: float = 1.0) -> void:
	if b.sfx.pack.has(name):
		b.sfx.play(name, db, pitch)
	elif alt != "":
		b.sfx.play(alt, alt_db, alt_pitch)


func _ok(a) -> bool:
	return b.stage._alive(a)


func sync() -> void:
	plus = 0
	if b.g != null and int(b.g.s.turn_team) == 0:
		plus = int((b.g.s.teams[0].get("turn", {}) as Dictionary).get("countplus", 0))


# ================================================================ 出来事
## true を返したら、卓は何もしない。
func feed(e: Dictionary) -> bool:
	match String(e.get("t", "")):
		"kwfx":
			var kw := String(e.get("kw", ""))
			if kw == "stone":
				await _stone(e)
				return true
			if kw == "gaze" and bool(Lab.val("mi_eyes", true)):
				_eyes(e)
			elif kw.begins_with("count") and kw.length() == 6:
				_sing(int(kw.substr(5)), _seat_of(e) < 2)
		"vanish":
			await _pale(e)
			return true
		"gain":
			if int(e.seat) != int(b.me) and on():
				await _toss(e)
	return false


func _seat_of(e: Dictionary) -> int:
	if e.has("seat"):
		return int(e.seat)
	var a = _unit(int(e.get("uid", 0)))
	return int(a.pid) if a != null else 0


## 石になる：足もとから石がのぼる。続けて何体も石になるときは、少しずつ重ねる。
func _stone(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	a.pub["stone"] = true
	a.pub["asleep"] = false
	_se("stone", 0.0, 1.0, "stamp", -3.0, 0.5)
	if not b.instant:
		var m: ShaderMaterial = a.art.mat
		a.fxv["stone_k"] = 0.0
		m.set_shader_parameter("stone", 0.0)
		var tw: Tween = a.create_tween()
		tw.tween_method(func(x: float) -> void:
			a.fxv["stone_k"] = x
			m.set_shader_parameter("stone", x), 0.0, 1.0, b.D(0.62)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		tw.tween_callback(func() -> void:
			a.fxv.erase("stone_k")
			_se("stoned", 0.0, 1.0, "place", -2.0, 0.55)
			a.shake(3.0)
			a.redraw())
		b.look.ctag_fx(a.position + Vector2(0, -a.w * 0.42), "石になる", Colors.EDGE.y, 32, 1.0)
	var next: Dictionary = b.stage._next()
	if String(next.get("t", "")) == "kwfx" and String(next.get("kw", "")) == "stone":
		await b._wait(0.12)
		return
	await b._wait(0.7)
	if _ok(a):
		a.redraw()


## 居なかったことにする：色が抜けて紙の白になり、点線の跡だけが少し残る。倒れたときの音は鳴らさない。
func _pale(e: Dictionary) -> void:
	var a = _unit(int(e.uid))
	if a == null:
		return
	var k := clampf(float(Lab.val("mi_pale", 1.0)), 0.3, 2.5)
	var team := int(a.get_meta("team")) if a.has_meta("team") else 0
	b.units.erase(int(e.uid))
	if b.stage.holds(a):
		b.stage.atk = {}
	if b.hover == a:
		b.hover = null
	a.set_hl("")
	_se("pale", 0.0, 1.0, "slide", -4.0, 0.55)
	if not b.instant:
		var m: ShaderMaterial = a.art.mat
		var tw: Tween = a.create_tween()
		tw.tween_method(func(x: float) -> void:
			a.fxv["pale_k"] = x
			m.set_shader_parameter("pale", x), 0.0, 1.0, b.D(0.5 * k))
		b.fx.add({"kind": "mi_gone", "pos": a.position, "size": a.size(), "dur": 1.25 * k + 0.35, "delay": 0.45 * k})
	await b._wait(0.62 * k)
	if is_instance_valid(a):
		a.vanish(0.3)
	await b._wait(0.3)
	b._layout_row(team, 0.3)
	b.lay_hud.queue_redraw()


## 目配せ：相方の席と、出した札の所で、二つの目がひらいて、互いを見る。
func _eyes(e: Dictionary) -> void:
	if b.instant:
		return
	var seat := _seat_of(e)
	var a = _unit(int(e.get("uid", 0)))
	var here: Vector2 = a.position + Vector2(0, -a.w * 0.98) if a != null else b.seat_spot(seat) + Vector2(0, -190.0 if seat == int(b.me) else 0.0)
	var mate: int = seat ^ 1
	var r: Rect2 = b.seat_rect(mate)
	var there := r.position + Vector2(258.0, 78.0) if mate == 1 else (Vector2(b.sz.x * 0.5, b.hand_top() - 40.0) if mate == 0 else Vector2(r.get_center().x, r.end.y + 30.0))
	here.y = maxf(here.y, 40.0)
	_se("gaze")
	b.fx.add({"kind": "mi_eyes", "pos": there, "to": here, "col": b.look.C_ALLY if seat < 2 else b.look.C_FOE, "dur": 1.0})


## 数えの効果が起きた：その数の灯が強くともり、数え唄の一行が出る。
func _sing(n: int, ours: bool) -> void:
	if b.instant or n < 1 or n > 5:
		return
	if ours and bool(Lab.val("mi_lamps", true)):
		b.fx.add({"kind": "mi_flare", "pos": _lamp_pos(n - 1), "col": Colors.EDGE[HUE[n - 1]], "dur": 0.7})
	_se("count", 0.0, 1.0 + (n - 1) * 0.06)
	if bool(Lab.val("mi_song", true)):
		b.fx.add({"kind": "mi_song", "pos": Vector2(603.0 if ours else 1146.0, b.mid_y()), "n": n, "dur": 2.2})


## 手渡し：札が相方の席へ飛ぶ（自分が受け取るときは、手札に増える動きがある）。
func _toss(e: Dictionary) -> void:
	if b.instant:
		return
	var from: Vector2 = b.stage.src.get("pos", Vector2(b.sz.x * 0.5, b.mid_y()))
	var a = b._make_hand(String(e.cid), from)
	a.set_w(120.0)
	a.z_index = 40
	b.sfx.play("slide", -2.0, 1.1)
	a.go(b.seat_spot(int(e.seat)), 0.0, 0.5, 0.34, Tween.TRANS_CUBIC, Tween.EASE_IN_OUT)
	await b._wait(0.34)
	if is_instance_valid(a):
		a.queue_free()


# ================================================================ 数え唄の灯（まんなかの線の左）
func _lamp_pos(i: int) -> Vector2:
	return Vector2(429.0 + i * 33.0, b.mid_y())


## いま見えている味方の駒の数（「数を多く数える」も入れて）。
func count() -> int:
	var n := plus
	for uid in b.units:
		var a = b.units[uid]
		if is_instance_valid(a) and a.has_meta("team") and int(a.get_meta("team")) == 0:
			n += 1
	return n


func draw_hud(ci: CanvasItem) -> void:
	if b.g == null or b.v.is_empty() or bool(b.v.over) or not on() or not bool(Lab.val("mi_lamps", true)):
		return
	var L = b.look
	var n := count()
	var next: bool = int(b.v.turn_team) == 0 and b.hover != null and is_instance_valid(b.hover) and b.hand.has(b.hover) and String(b.hover.card.get("kind", "")) == "m"
	ci.draw_rect(Rect2(_lamp_pos(0).x - 21.0, b.mid_y() - 21.0, 33.0 * 4.0 + 42.0, 42.0), L.INK)
	for i in 5:
		_lamp(ci, _lamp_pos(i), Colors.EDGE[HUE[i]], "on" if i < n else ("next" if next and i == n else "off"))


func _lamp(ci: CanvasItem, c: Vector2, col: Color, state: String) -> void:
	var L = b.look
	var o: Vector2 = L.snap(c - Vector2(4.5, 4.5) * PX)
	var line: Color = col if state != "off" else Color(L.BONE_SOFT, 0.42)
	if state == "on":
		ci.draw_rect(Rect2(o + Vector2(2, 4) * PX, Vector2(5, 4) * PX), L.INK2.lerp(col, 0.42))
	for y in 9:
		for x in 9:
			var ch: String = LAMP[y][x]
			if ch == "#":
				ci.draw_rect(Rect2(o + Vector2(x, y) * PX, Vector2(PX, PX)), line)
			elif ch == "o" and state == "on":
				ci.draw_rect(Rect2(o + Vector2(x, y) * PX, Vector2(PX, PX)), col.lightened(0.55) if x == 4 else col)


# ================================================================ 演出を描く
func draw_fx(ci: CanvasItem, it: Dictionary) -> bool:
	var L = b.look
	var k := clampf(float(it.t) / maxf(0.01, float(it.dur)), 0.0, 1.0)
	match String(it.kind):
		"mi_gone":
			# 居た跡：点線の枠が残り、下の辺から消えていく
			var s: Vector2 = it.size
			var r := Rect2(L.snap(it.pos - s * 0.5), L.snap(s))
			var c := Color(L.BONE, clampf((1.0 - k) * 2.2, 0.0, 0.85))
			L.dash_rect(ci, r, 3.0, 6.0, 9.0, c)
			L.tc(ci, L.f_body, r.get_center(), "居なかった", 16, c)
			return true
		"mi_flare":
			var g := 15.0 + floorf(k * 7.0) * 6.0
			L.stair_frame(ci, Rect2(L.snap(it.pos) - Vector2(g, g), Vector2(g, g) * 2.0), 3.0, 2, Color(it.col, 1.0 - k))
			return true
		"mi_song":
			var line: String = SONG[int(it.n) - 1]
			var col: Color = Colors.EDGE[HUE[int(it.n) - 1]]
			var shown := line.left(int(clampf(k / 0.42, 0.0, 1.0) * line.length()))
			var w: float = L.U.tsize(L.f_body, line, 16).x
			var fade := clampf((1.0 - k) / 0.16, 0.0, 1.0)
			ci.draw_rect(Rect2(L.snap(it.pos + Vector2(-9.0, -15.0)), Vector2(w + 18.0, 30.0)), L.INK)      # 字が消えきるまで、まんなかの点線をかくしておく
			L.tl(ci, L.f_body, it.pos, shown, 16, Color(col.lightened(0.25), fade))
			return true
		"mi_eyes":
			_draw_eyes(ci, it, k)
			return true
	return false


func _draw_eyes(ci: CanvasItem, it: Dictionary, k: float) -> void:
	var L = b.look
	var open := k > 0.1 and k < 0.8
	var p: Vector2 = it.pos
	var q: Vector2 = it.to
	var look := clampf((k - 0.2) / 0.16, 0.0, 1.0)      # 黒目が、相手のほうへ動く
	if open and k > 0.34:      # 目が合ったら、あいだに点線が通る
		var d := p.distance_to(q)
		var dir := (q - p) / maxf(d, 1.0)
		var reach := clampf((k - 0.34) / 0.14, 0.0, 1.0) * d * 0.5
		var x := 48.0
		while x < reach:
			for s in [p + dir * x, q - dir * x]:
				ci.draw_rect(Rect2(L.snap(s) - Vector2(1.5, 1.5), Vector2(3, 3)), it.col)
			x += 15.0
	for side in 2:
		var c: Vector2 = p if side == 0 else q
		var to: Vector2 = q if side == 0 else p
		_eye(ci, c, (to - c).normalized() * look, open)


func _eye(ci: CanvasItem, c: Vector2, dir: Vector2, open: bool) -> void:
	var L = b.look
	var u := 5.0
	var o: Vector2 = L.snap(c - Vector2(6.5, 3.5) * u)
	var rows: Array = EYE if open else EYE_SHUT
	for y in rows.size():
		for x in String(rows[y]).length():
			var ch: String = rows[y][x]
			if ch != ".":
				var r := Rect2(o + Vector2(x, y) * u, Vector2(u, u))
				if ch == "#":
					ci.draw_rect(r.grow(2.0), L.INK2)
	for y in rows.size():
		for x in String(rows[y]).length():
			var ch: String = rows[y][x]
			if ch != ".":
				ci.draw_rect(Rect2(o + Vector2(x, y) * u, Vector2(u, u)), L.INK2 if ch == "#" and open else L.BONE)
	if open:
		var m := Vector2(roundf(dir.x * 3.0), roundf(dir.y * 1.0))
		ci.draw_rect(Rect2(o + (Vector2(5, 2) + m) * u, Vector2(3, 3) * u), L.INK2)
		ci.draw_rect(Rect2(o + (Vector2(5, 2) + m) * u, Vector2(1, 1) * u), L.BONE)
