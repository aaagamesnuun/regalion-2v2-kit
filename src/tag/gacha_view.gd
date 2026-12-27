extends Node2D
## 相方チャームのカプセルガチャ（開封の前に、4人が1人1回ずつ）。何が出るかは swap.gd の _deal_mate で、もう決まっている。ここは見せ方だけ。
##   台が落ちてくる → 取っ手を一回転（指で回す・押すだけ・「回す」）→ 自分のカプセルが取り出し口から出る → 台がひとりでに3回まわり、左・右・向かいの人の分が飛ぶ
##   → 台が上へ抜ける → 自分の（押して開ける）・左・右 の順に割れ、中から立体のチャームが出て、受け皿が丸い札の枠になる → 「パックを開ける」で棚へ
## 台の中のカプセルは、その卓に出てくる種類の数（12。つまみで6）で、色が全部違う（同じ物は出ない、が見て分かる）。だれも引かなかった分は、台の中に残る。
## 台・カプセル・チャームは油絵のまま（frames/charm3d/）。字と枠と光の粒は、ほかの画面と同じドット。mate_view.gd が作り、毎コマ step() を呼ぶ。

const Charm = preload("charm.gd")
const Charm3D = preload("charm3d.gd")
const Cap = preload("charm_cap.gd")
const Stage = preload("pack_stage.gd")      # 光の板（Glow）
const Lab = preload("lab.gd")

const F := 820.0 / 900.0                    # 台の絵（高さ 900 で測った数）→ 画面
const SIZE := Vector2(683.0, 1024.0) * (820.0 / 1024.0)
const M := Vector2(960, 510)                # 台の真ん中
const BALL := Vector2(0, -168.6)            # ガラスの球（ここから下の数は、台の真ん中から）
const BALL_R := Vector2(170, 129)
const CRANK := Vector2(1.8, 120.3)
const CRANK_R := 90.0
const MOUTH := Vector2(0, 288)              # 取り出し口
const FILL := 45.0                          # 球の中のカプセルの半径（6つのとき。数が増えたら、同じかさになるまで小さくする）
const R := 162.0                            # 丸い札の枠の外側の半径
const R_OPP := 48.0
const SPOT := {"me": Vector2(960, 471), "left": Vector2(360, 471), "right": Vector2(1560, 471), "opp": Vector2(1794, 159)}
const WAIT := Vector2(960, 893)             # 出てきた自分のカプセルが、台の前で待つ所
const TEETH := 12                           # 一回転の歯の数
const SHAKE := 0.42                         # 割れる前に震える秒
const AIR := {"me": 1.15, "left": 0.66, "right": 0.66, "opp": 0.30}      # 割れてから、チャームが宙で回って見える秒（背景なし）
const DOCK := 0.22                          # 受け皿がこちらを向いて、枠になる秒

var v                                       # swap_view
var L
var mv                                      # mate_view（力の板を描いてもらう）
var st := "in"                              # in 落ちてくる｜turn 回す｜drop 出てくる｜part 台が抜ける｜open 割れる｜hold 全部見えた｜done
var t := 0.0
var clock := 0.0
var rush := 1.0                             # 早送り
var ang := 0.0                              # 取っ手
var slack := 0.0                            # 逆へ回したときの、わずかなあそび
var self_turn := -1.0                       # ひとりでに回り始めてからの秒（-1＝回っていない）
var grab := false
var grab_a := 0.0
var grab_d := 0.0                           # つかんでから動かした長さ
var tick := 0
var quake := 0.0
var heat := 0.0                             # 球の中の明かり
var spins: Array = []                       # 台がひとりでに回る予定 [{t0, slot, on}]
var slots: Array = []                       # [{who, seat, id, cap, glass, b0, b1, ch, glow, p, r, fly, st（wait まだ｜fly｜idle｜open｜done）, t, turn, ev, spin}]
var balls: Array = []                       # 球の中 [{d, cap, p, v, rot, sink}]
var parts: Array = []
var rings: Array = []
var held := -1                              # 回して眺めている丸い札
var _said := {}
var warm := 3
var small := FILL

var glow
var back: Node2D
var mach: Node2D
var inner: Node2D
var shell: Node2D
var crank: Node2D
var front: Node2D


func setup(view, mate, list: Array) -> void:
	v = view
	mv = mate
	L = v.look
	glow = Stage.Glow.new(0, Vector2(760, 620), 560.0)
	add_child(glow)
	back = _lay(_draw_back)
	mach = Node2D.new()
	add_child(mach)
	inner = _lay(_draw_inner, mach)
	var kinds := Charm.kinds(v.build.charm_mode())
	small = roundf(FILL * sqrt(6.0 / maxf(6.0, kinds.size())) * 1.03)
	var cols := 3 if kinds.size() <= 6 else 4
	for i in kinds.size():
		var d := String(kinds[i])
		var c = _cap(d)
		c.r = small
		mach.add_child(c)
		var row := i / cols
		balls.append({"d": d, "cap": c, "p": Vector2((i % cols - (cols - 1) * 0.5) * small * 1.9 + row * small * 0.44, (row - (kinds.size() / cols - 1) * 0.5) * small * 1.7), "v": Vector2.ZERO, "sink": -1.0,
			"rot": Basis(Vector3(_h(i * 5 + 1) - 0.5, _h(i * 5 + 2) - 0.5, _h(i * 5 + 3) - 0.5).normalized(), _h(i * 5 + 4) * TAU)})
	shell = _lay(func(): _pic(shell, "machine", Vector2.ZERO, SIZE), mach)
	crank = _lay(_draw_crank, mach)
	crank.position = CRANK
	var phone: bool = v.table.ph != null
	for e in list:
		var who := String(e.who)
		var id := String(e.id)
		var s := {"who": who, "seat": int(e.seat), "id": id, "p": M + MOUTH, "r": 30.0, "st": "wait", "t": 0.0, "fly": {}, "turn": Basis.IDENTITY, "ev": 0, "spin": Vector2.ZERO, "look": Vector2.ZERO, "R": R_OPP if who == "opp" else R}
		s["glow"] = Stage.Glow.new(0, Vector2(420, 420) if who != "opp" else Vector2(150, 150), 330.0 if who != "opp" else 120.0)
		add_child(s.glow)
		s["b0"] = _cap(id, 2, 1)
		add_child(s.b0)
		s["ch"] = null
		if who != "opp":
			s.ch = Charm3D.new()
			s.ch.setup(id, 360 if phone else 560, Viewport.MSAA_2X if phone else Viewport.MSAA_4X)
			add_child(s.ch)
		s["b1"] = _cap(id, 2, 2)
		add_child(s.b1)
		s["cap"] = _cap(id)
		add_child(s.cap)
		s["glass"] = _cap(id, 1)
		add_child(s.glass)
		for k in ["b0", "b1", "cap", "glass"]:
			s[k].visible = false
		slots.append(s)
	front = _lay(_draw_front)
	mach.position = M + Vector2(0, -1000)
	_snd("slide", -2.0, 0.7)


func _cap(id: String, part: int = 0, side: int = 0) -> Node2D:
	var c := Cap.new()
	c.setup(id, part, side)
	return c


func _lay(f: Callable, on: Node = self) -> Node2D:
	var n := Node2D.new()
	Charm3D.soft(n)
	n.draw.connect(f)
	on.add_child(n)
	return n


func _h(i: int) -> float:
	return v.U.hash01(i + int(v.table.bld_seed) % 997)


func _pic(ci: CanvasItem, name: String, c: Vector2, s: Vector2, a: Color = Color.WHITE) -> void:
	var tx := Charm3D.tex(name)
	if tx != null:
		ci.draw_texture_rect(tx, Rect2(c - s * 0.5, s), false, a)


func _act(name: String, vol: float = 0.0, pitch: float = 1.0) -> void:
	v.table.sfx.play_act(name, vol, pitch)


func _snd(name: String, vol: float = 0.0, pitch: float = 1.0) -> void:
	v.table.sfx.play(name, vol, pitch)


func _slot(who: String) -> Dictionary:
	for s in slots:
		if String(s.who) == who:
			return s
	return {}


func _go(s: String) -> void:
	st = s
	t = 0.0
	rush = 1.0
	_said = {}
	v._redraw()


## 割れてから、枠に収まるまでの秒
func _land(s: Dictionary) -> float:
	return float(AIR[s.who]) + DOCK


## 割れ始めから、文まで読めるようになる秒
func _shown(s: Dictionary) -> float:
	return SHAKE + _land(s) + 0.45


## その場面で1回だけ、時間が来たら true。
func _once(key: String, at: float) -> bool:
	if t < at or _said.has(key):
		return false
	_said[key] = true
	return true


## 見ているだけの人・自動で進む席。
func _auto() -> bool:
	return not v._can_act()


func _ball(id: String) -> Dictionary:
	for b in balls:
		if String(b.d) == Charm.deck_of(id):
			return b
	return {}


# ================================================================ 時間
func step(dt: float) -> void:
	if warm > 0:      # はじめの数コマは、描き方の準備で止まる。台が落ち始める前に済ませる
		warm -= 1
		_place()
		return
	var k := dt * rush / clampf(float(Lab.val("mate_lot_len", 1.0)), 0.3, 3.0)
	clock += dt
	t += k
	match st:
		"in":
			var e := minf(1.0, t / 0.30)
			mach.position = M + Vector2(0, -1000.0 * (1.0 - e * e))
			if _once("land", 0.30):
				quake = 14.0
				_act("thud", 3.0, 0.75)
				_act("metal", -5.0, 0.7)
				for b in balls:
					b.v = Vector2(randf_range(-260, 260), randf_range(-620, -260))
				for i in 26:
					var sx := -1.0 if i % 2 == 0 else 1.0
					_part(M + Vector2(sx * randf_range(170, 260), 405), Vector2(sx * randf_range(80, 520), randf_range(-240, -20)), 0.55, L.LINE, [3.0, 6.0, 9.0][i % 3], 700.0)
			if t >= 0.62:
				_go("turn")
		"turn":
			_step_turn(k)
		"drop":
			_step_drop(k)
		"part":
			var e2 := minf(1.0, t / 0.42)
			mach.position = M + Vector2(0, 14.0 * sin(minf(1.0, e2 * 4.0) * PI) - 1080.0 * e2 * e2 * e2)
			if _once("up", 0.0):
				_snd("slide", 0.0, 0.6)
				_act("chain", -4.0, 0.9)
				var me := _slot("me")
				_fly(me, SPOT.me, R * 0.93, 0.5, 60.0, 0.0)
			if t >= 0.60:
				mach.visible = false
				_go("open")
		"open":
			_step_open(k)
		"hold":
			if _auto() and t > 3.0:
				leave()
	heat = move_toward(heat, ang / TAU if st == "turn" else (0.7 if st == "drop" else 0.0), k * 2.4)
	quake = maxf(0.0, quake - dt * 30.0)
	if mach.visible:
		_phys(dt * rush)
	for s in slots:
		_step_slot(s, k, dt)
	_step_parts(dt)
	_place()


func _step_turn(k: float) -> void:
	if self_turn < 0.0 and _auto() and t > 0.5:
		self_turn = 0.0
	if self_turn >= 0.0:
		self_turn += k
		ang = minf(TAU, ang + k * TAU / 0.85)
	_ticks()
	if ang >= TAU - 0.001:
		ang = 0.0
		tick = 0
		slack = 0.0
		grab = false
		self_turn = -1.0
		_eject(_slot("me"))
		_go("drop")
		var at := 0.95
		for who in ["left", "right", "opp"]:
			spins.append({"t0": at, "slot": _slot(who), "on": false})
			at += 0.46 if who == "left" else 0.40


## 取っ手の歯：1つごとに鳴って、球の中がゆれる。3分の1ごとに重い音
func _ticks() -> void:
	var n := int(floorf(ang / TAU * TEETH + 0.0001))
	while tick < n:
		tick += 1
		_act("gear", -5.0 + 3.0 * tick / TEETH, 0.8 + 0.35 * tick / TEETH)
		_snd("pick", -10.0, 0.7 + 0.05 * tick)
		quake = maxf(quake, 2.0)
		if tick % 4 == 0:
			_act("metal", -6.0, 0.7 + 0.1 * tick / 4.0)
			quake = maxf(quake, 7.0)
		_stir(150.0 + 22.0 * tick)


## 球の中をゆらす
func _stir(f: float) -> void:
	for b in balls:
		b.v += Vector2(randf_range(-1, 1), randf_range(-1.5, -0.2)) * f


## カプセルが1つ、球の底から取り出し口へ落ちて、外へ出る
func _eject(s: Dictionary) -> void:
	var b := _ball(String(s.id))
	if not b.is_empty():
		b.sink = 0.0
	_act("metal", 0.0, 0.62 if String(s.who) == "me" else 0.9)
	_act("wood", -2.0, 0.8)
	quake = maxf(quake, 12.0 if String(s.who) == "me" else 7.0)
	_stir(320.0 if String(s.who) == "me" else 190.0)
	s.st = "chute"
	s.t = 0.0


func _step_drop(k: float) -> void:
	for e in spins:
		var u: float = (t - float(e.t0)) / 0.26
		if u < 0.0:
			continue
		if u < 1.0:
			ang = TAU * u
			_ticks()
		elif not bool(e.on):
			e.on = true
			ang = 0.0
			tick = 0
			_eject(e.slot)
	if not spins.is_empty() and t > float(spins[-1].t0) + 0.26 + 0.85 and slots.all(func(s): return String(s.st) == "idle"):
		spins.clear()
		_go("part")


func _step_open(k: float) -> void:
	var me := _slot("me")
	if String(me.st) == "idle":
		if t > (0.5 if _auto() else 5.0):
			open(me)
		return
	if String(me.st) == "done":
		var l := _slot("left")
		if String(l.st) == "idle" and float(me.t) > _shown(me) + 0.25:
			open(l)
			open(_slot("opp"))
	var lf := _slot("left")
	var rt := _slot("right")
	if String(lf.st) == "done" and String(rt.st) == "idle" and float(lf.t) > _shown(lf):
		open(rt)
	if slots.all(func(s): return String(s.st) == "done"):
		_go("hold")


func open(s: Dictionary) -> void:
	if String(s.st) != "idle":
		return
	s.st = "open"
	s.t = 0.0
	s.ev = 0


# ================================================================ カプセル1つの動き
func _fly(s: Dictionary, to: Vector2, r: float, dur: float, h: float, spin: float) -> void:
	s.st = "fly"
	s.fly = {"from": s.p, "to": to, "r0": s.r, "r1": r, "t": 0.0, "dur": dur, "h": h, "spin": spin, "rot": s.turn}


func _step_slot(s: Dictionary, k: float, dt: float) -> void:
	s.t = float(s.t) + k
	var big: bool = String(s.who) != "opp"
	match String(s.st):
		"chute":      # 取り出し口の暗がりから、転がり出る
			var e := minf(1.0, float(s.t) / 0.34)
			s.p = M + MOUTH + Vector2(0, lerpf(-20.0, 14.0, e))
			s.r = lerpf(34.0, 45.0, e)
			s.turn = Basis(Vector3.RIGHT, (1.0 - e) * -4.0) * Basis(Vector3.BACK, (1.0 - e) * 0.6)
			if float(s.t) >= 0.34:
				match String(s.who):
					"me": _fly(s, WAIT, 90.0, 0.34, 70.0, TAU)
					"left": _fly(s, SPOT.left, R * 0.93, 0.46, 150.0, -TAU * 1.5)
					"right": _fly(s, SPOT.right, R * 0.93, 0.46, 150.0, TAU * 1.5)
					"opp": _fly(s, SPOT.opp, R_OPP * 0.93, 0.46, 60.0, TAU * 1.5)
		"fly":
			var f: Dictionary = s.fly
			f.t = float(f.t) + k
			var u := clampf(float(f.t) / float(f.dur), 0.0, 1.0)
			s.p = (f.from as Vector2).lerp(f.to, u) + Vector2(0, -float(f.h) * 4.0 * u * (1.0 - u))
			s.r = lerpf(f.r0, f.r1, u)
			s.turn = Basis(Vector3.BACK, -float(f.spin) * (1.0 - u)) * Basis(Vector3.RIGHT, float(f.spin) * 0.5 * (1.0 - u))
			if u >= 1.0:
				s.st = "idle"
				s.t = 0.0
				_act("thud", -2.0 if big else -8.0, 1.15 if String(s.who) == "me" else 1.0)
				_snd("place", -4.0 if big else -10.0, 0.85)
				quake = maxf(quake, 5.0 if big else 2.0)
				_burst((s.p as Vector2) + Vector2(0, float(s.r) * 0.9), 8, L.LINE, 260.0)
		"idle":      # 着いた弾み → 静かにゆれる
			var w := exp(-float(s.t) * 6.0)
			s.turn = Basis(Vector3.BACK, 0.22 * w * sin(float(s.t) * 22.0) + 0.05 * sin(clock * 1.6 + float(s.seat))) * Basis(Vector3.UP, 0.25 * sin(clock * 0.8 + float(s.seat) * 2.0))
		"open":
			_opening(s, float(s.t))
			if float(s.t) >= _shown(s):
				s.st = "done"
		"done":
			if s.ch != null:
				var i := slots.find(s)
				var tgt := Vector2(0.34 * sin(clock * 0.85 + float(s.seat) * 1.7), 0.07 * sin(clock * 0.6 + float(s.seat)))
				if held != i:
					var d: Vector2 = v._mouse - (s.p as Vector2)
					if held < 0 and d.length() < R * 1.1 and v.table.ph == null:
						tgt = Vector2(d.x / R * 0.75, d.y / R * 0.35)
					s.look = (s.look as Vector2).lerp(tgt, 1.0 - exp(-dt * 7.0))


## 割れる：震える → 口が開いて光る → 上の殻が飛び、受け皿がこちらを向き、チャームが回りながら出て枠に収まる
func _opening(s: Dictionary, u: float) -> void:
	var big: bool = String(s.who) != "opp"
	var vol := 0.0 if big else -12.0
	if u < SHAKE:
		var e := u / SHAKE
		s.turn = Basis(Vector3.BACK, sin(u * 62.0) * 0.16 * e) * Basis(Vector3.UP, 0.25 * (1.0 - e))
		if int(e * 4.0) >= int(s.ev):
			s.ev = int(s.ev) + 1
			_snd("pick", -5.0 + vol, 0.8 + 0.2 * int(s.ev))
			_act("glass", -13.0 + vol, 1.2 + 0.15 * int(s.ev))
		return
	var w := u - SHAKE
	if int(s.ev) < 10:
		s.ev = 10
		_act("glass", 1.0 + vol, 0.9)
		_act("metal", -5.0 + vol, 1.15)
		_snd("armor", -3.0 + vol)
		if big:
			_act("magic", -7.0, 1.0)
		quake = maxf(quake, 12.0 if big else 2.0)
		_burst(s.p, 34 if big else 10, Charm3D.tint(String(s.id)).lightened(0.25), 760.0 if big else 260.0)
		rings.append({"c": s.p, "r": float(s.R) * 2.1, "t": 0.0})
	if w >= _land(s) and int(s.ev) < 11:
		s.ev = 11
		_snd("stamp", -1.0 + vol, 0.9)
		_act("bell", -7.0 + vol, 0.9 if String(s.who) == "me" else (1.0 if String(s.who) == "left" else 1.12))
		quake = maxf(quake, 7.0 if big else 1.0)
		rings.append({"c": s.p, "r": float(s.R) * 1.5, "t": 0.0})


static func _back(x: float) -> float:      # 行きすぎて戻る
	var y := x - 1.0
	return 1.0 + 2.2 * y * y * y + 1.2 * y * y


## 位置・向き・明るさを、絵に出す
func _place() -> void:
	var q := Vector2(roundf(randf_range(-1, 1) * quake / 3.0) * 3.0, roundf(randf_range(-1, 1) * quake / 3.0) * 3.0) if quake > 1.0 else Vector2.ZERO
	position = q
	glow.lay(M + BALL, Color(0.75, 0.36, 0.16), 0.0 if not mach.visible else (0.16 + 0.34 * heat) * clampf(1.0 - absf(mach.position.y - M.y) / 500.0, 0.0, 1.0), clock)
	if mach.visible:
		crank.rotation = ang + slack
		for b in balls:
			var c = b.cap
			c.position = BALL + (b.p as Vector2)
			c.turn = b.rot
			c.dim = 0.78 if float(b.sink) < 0.0 else maxf(0.0, 0.78 - float(b.sink) * 5.0)
			c.lay(float(b.sink) < 0.17)
		inner.queue_redraw()
		crank.queue_redraw()
	for s in slots:
		var on: bool = String(s.st) != "wait"
		var w: float = float(s.t) - SHAKE if String(s.st) in ["open", "done"] else -1.0
		var rr: float = float(s.R) / 1.03
		var c: Vector2 = s.p
		var col: Color = Charm3D.tint(String(s.id)).lightened(0.2)
		# 丸ごとのカプセル
		s.cap.position = c + (Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 7.0 * clampf(float(s.t) / SHAKE, 0.0, 1.0) if String(s.st) == "open" and w < 0.0 else Vector2.ZERO)
		s.cap.r = float(s.r)
		s.cap.turn = s.turn
		s.cap.dim = clampf(float(s.t) / 0.22, 0.0, 1.0) if String(s.st) == "chute" else 1.0
		s.cap.hot = pow(clampf(float(s.t) / SHAKE, 0.0, 1.0), 1.6) if String(s.st) == "open" and w < 0.0 else 0.0
		s.cap.lay(on and w < 0.0)
		var g := 0.0
		if String(s.st) == "open" and w < 0.0:
			g = 0.55 * clampf(float(s.t) / SHAKE, 0.0, 1.0)
		elif w >= 0.0:
			g = maxf(0.30, 1.1 - w * 1.1) if w < _land(s) else maxf(0.30, 0.75 - (w - _land(s)) * 1.6)
		s.glow.lay(c, col, g, clock)
		if w < 0.0:
			for k in ["glass", "b0", "b1"]:
				s[k].visible = false
			if s.ch != null:
				s.ch.lay(false)
			continue
		# 上の殻：回りながら、外の上へ飛んで消える
		var z := float(s.R) / R
		var side := -1.0 if String(s.who) == "left" else 1.0
		s.glass.position = c + Vector2(side * 520.0 * w, -1300.0 * w + 1150.0 * w * w) * z
		s.glass.r = rr
		s.glass.turn = Basis(Vector3.BACK, -side * w * 6.0) * Basis(Vector3.RIGHT, w * 4.0)
		s.glass.fade = clampf((0.62 - w) * 5.0, 0.0, 1.0)
		s.glass.lay(w < 0.62)
		# 受け皿：下で口を開けて待つ → こちらを向いて、丸い枠になる
		var land := _land(s)
		var d := clampf((w - float(AIR[s.who])) / DOCK, 0.0, 1.0)
		var de := d * d * (3.0 - 2.0 * d)
		var sit := 1.0 - pow(1.0 - clampf(w / 0.26, 0.0, 1.0), 3.0)
		var tilt: Vector2 = (s.look as Vector2) * 0.42
		var bt := Basis(Vector3.RIGHT, lerpf(0.42 * sit, PI * 0.5, de)) if d < 1.0 else Charm3D.facing(tilt)
		var pop := 1.0 + (0.08 * (1.0 - clampf((w - land) / 0.16, 0.0, 1.0)) if d >= 1.0 else 0.0)
		for k in ["b0", "b1"]:
			s[k].position = c + Vector2(0, (116.0 * sit * (1.0 - de) + 3.0 * sin(w * 7.0) * (1.0 - d)) * z)
			s[k].r = lerpf(float(s.r), rr, de) * pop
			s[k].turn = bt
			s[k].hot = maxf(0.0, 1.0 - w * 2.6) if d < 1.0 else maxf(0.0, 0.6 - (w - land) * 5.0)
			s[k].lay(true)
		if s.ch == null:
			continue
		# チャーム：受け皿の中から上がり、宙で一回転して（背景なし）、枠に収まる
		var a := clampf(w / 0.30, 0.0, 1.0)
		var up_ := 1.0 - pow(1.0 - a, 3.0)
		var turn_ := clampf(w / (float(AIR[s.who]) * 0.92), 0.0, 1.0)
		s.ch.position = c + Vector2(0, lerpf(70.0, -42.0 + 6.0 * sin(w * 5.0), up_) * (1.0 - de))
		s.ch.px = R * 2.0 * Charm3D.IN_COIN * lerpf(lerpf(0.30, 1.10, _back(a)), 1.0, de) * pop
		s.ch.yaw = (1.0 - turn_ * (2.0 - turn_)) * -TAU * (1.25 if String(s.who) == "me" else 1.0) + (s.look as Vector2).x
		s.ch.pitch = (s.look as Vector2).y + 0.16 * sin(turn_ * PI)
		s.ch.roll = 0.10 * sin(w * 8.0) * (1.0 - turn_)
		s.ch.flash = clampf(1.0 - w / 0.22, 0.0, 1.0) if d < 1.0 else 0.35 * clampf(1.0 - (w - land) / 0.14, 0.0, 1.0)
		s.ch.shade = clampf((d - 0.5) * 2.0, 0.0, 1.0)
		s.ch.lay()
	back.queue_redraw()
	front.queue_redraw()


# ================================================================ 球の中のカプセル（丸。重さ・押し合い・楕円の壁）
func _phys(dt: float) -> void:
	var h := minf(dt, 0.05) / 4.0
	var ax := BALL_R - Vector2(small, small)
	for b in balls:
		if float(b.sink) >= 0.0:
			b.sink = float(b.sink) + dt
			b.p = (b.p as Vector2).lerp(Vector2(0, BALL_R.y + 6.0), 1.0 - exp(-dt * 22.0))
	var live: Array = balls.filter(func(b): return float(b.sink) < 0.0)
	for _k in 4:
		for b in live:
			b.v = ((b.v as Vector2) + Vector2(0, 2100.0) * h) * exp(-h * 1.1)
			b.p += (b.v as Vector2) * h
		for i in live.size():
			for j in range(i + 1, live.size()):
				var d: Vector2 = (live[j].p as Vector2) - (live[i].p as Vector2)
				var l := maxf(0.01, d.length())
				if l >= small * 2.0:
					continue
				var u := d / l
				var o := (small * 2.0 - l) * 0.5
				live[i].p -= u * o
				live[j].p += u * o
				var rel: float = ((live[j].v as Vector2) - (live[i].v as Vector2)).dot(u)
				if rel < 0.0:
					live[i].v += u * rel * 0.62
					live[j].v -= u * rel * 0.62
		for b in live:
			var q := Vector2((b.p as Vector2).x / ax.x, (b.p as Vector2).y / ax.y)
			var l := q.length()
			if l > 1.0:
				b.p = q / l * ax
				var n := Vector2(q.x / ax.x, q.y / ax.y).normalized()
				var vn: float = (b.v as Vector2).dot(n)
				if vn > 0.0:
					b.v -= n * vn * 1.32
					if vn > 260.0 and st != "in":
						_act("glass", -17.0 + minf(6.0, vn / 200.0), 1.25)
				b.v *= 0.985
	for b in live:
		var vel: Vector2 = b.v
		if vel.length() < 16.0:
			b.v = vel * 0.7
			continue
		b.rot = (Basis(Vector3(vel.y * 0.6, vel.x * 0.4, -vel.x).normalized(), minf(0.5, vel.length() / small * dt * 0.8)) * (b.rot as Basis)).orthonormalized()


# ================================================================ 操作
func _crank_at() -> Vector2:
	return position + mach.position + CRANK


## 押した。この画面の間は、いつも使い切る。
func down(p: Vector2) -> void:
	match st:
		"turn":
			if self_turn >= 0.0:
				return
			var d := p - _crank_at()
			if d.length() < CRANK_R * 1.9:
				grab = true
				grab_a = d.angle()
				grab_d = 0.0
				_snd("pick", -3.0, 0.8)
			elif Rect2(M - SIZE * 0.5, SIZE).has_point(p):
				spin()
		"drop", "part":
			rush = 3.0
		"open":
			var me := _slot("me")
			if String(me.st) == "idle":
				open(me)
			else:
				rush = 2.6
		"hold":
			for i in slots.size():
				if slots[i].ch != null and p.distance_to(slots[i].p) < R:
					held = i
					grab_d = 0.0
					_snd("pick", -8.0)
					return
			if t > 0.4:
				leave()


func move(p: Vector2, was: Vector2) -> void:
	if grab and st == "turn":
		var d := p - _crank_at()
		if d.length() < 12.0:
			return
		var da := wrapf(d.angle() - grab_a, -PI, PI)
		grab_a = d.angle()
		grab_d += absf(da)
		if da > 0.0:
			slack = minf(0.0, slack + da)
			if slack >= 0.0:
				ang = minf(TAU, ang + minf(da, 0.9))
		else:
			slack = maxf(-0.10, slack + da)      # 逆へは回らない（歯が止める）
	elif held >= 0 and st == "hold":
		var m := p - was
		grab_d += m.length()
		slots[held].look = Vector2((slots[held].look as Vector2).x + m.x / 90.0, clampf((slots[held].look as Vector2).y + m.y / 160.0, -0.6, 0.6))


func up() -> void:
	if grab:
		grab = false
		if grab_d < 0.12:      # 押しただけ：ひとりでに一回転
			spin()
	if held >= 0:
		var s: Dictionary = slots[held]
		s.look = Vector2(wrapf((s.look as Vector2).x, -PI, PI), (s.look as Vector2).y)
		held = -1


func spin() -> void:
	if st == "turn" and self_turn < 0.0:
		self_turn = 0.0


func leave() -> void:
	if st == "hold":
		st = "done"
		mv.gacha_done(true)


func btns() -> Array:
	var r := Rect2(780, 954, 360, 66)
	match st:
		"turn":
			if self_turn < 0.0:
				return [{"rect": r, "label": "回す", "go": true, "on": true, "call": spin}]
		"open":
			if String(_slot("me").st) == "idle":
				return [{"rect": r, "label": "開ける", "go": true, "on": true, "call": open.bind(_slot("me"))}]
		"hold":
			return [{"rect": r, "label": "パックを開ける", "go": true, "on": true, "call": leave}]
	return []


# ================================================================ 粒と輪
func _part(p: Vector2, vel: Vector2, life: float, col: Color, s: float, g: float) -> void:
	if parts.size() < 260:
		parts.append({"p": p, "v": vel, "t": 0.0, "l": life * randf_range(0.7, 1.2), "c": col, "s": s, "g": g})


func _burst(p: Vector2, n: int, col: Color, sp: float) -> void:
	for i in n:
		var a := randf() * TAU
		_part(p, Vector2(cos(a), sin(a)) * sp * randf_range(0.25, 1.0), 0.6, L.BONE if i % 4 == 0 else col, [3.0, 6.0, 6.0, 9.0][i % 4], 700.0)


func _step_parts(dt: float) -> void:
	for q in parts:
		q.t += dt
		q.v = (q.v as Vector2) * exp(-dt * 1.8) + Vector2(0, float(q.g) * dt)
		q.p += (q.v as Vector2) * dt
	parts = parts.filter(func(q): return q.t < q.l)
	for r in rings:
		r.t += dt
	rings = rings.filter(func(r): return r.t < 0.5)


# ================================================================ 描く
## 台の前：左と右の、これから入る所（点線の丸）と、だれの物か
func _draw_back() -> void:
	for s in slots:
		if String(s.who) == "me" and not (st in ["open", "hold"]):
			continue
		var c: Vector2 = SPOT[s.who]
		var k: float = 1.0 if st != "in" else clampf(t / 0.4, 0.0, 1.0)
		if String(s.st) in ["wait", "chute", "fly"]:
			var n := 30 if String(s.who) != "opp" else 14
			for i in n:
				var a := (i + 0.25 * sin(clock * 0.8)) / n * TAU
				back.draw_rect(Rect2(L.snap(c + Vector2(cos(a), sin(a)) * (float(s.R) - 6.0)) - Vector2(3, 3), Vector2(6, 6)), Color(L.BONE, 0.30 * k))


## 球の中の明かり（奥）
func _draw_inner() -> void:
	var n := 40
	var r := Vector2(196, 149)
	var c0 := Color(0.20, 0.105, 0.07).lerp(Color(0.62, 0.30, 0.12), heat * 0.75)
	for i in n:
		var a0 := float(i) / n * TAU
		var a1 := float(i + 1) / n * TAU
		var pts := PackedVector2Array([BALL + Vector2(0, 26), BALL + Vector2(cos(a0), sin(a0)) * r, BALL + Vector2(cos(a1), sin(a1)) * r])
		var cols := PackedColorArray([c0, Color(0.02, 0.012, 0.012), Color(0.02, 0.012, 0.012)])
		inner.draw_polygon(pts, cols)


func _draw_crank() -> void:
	var w := CRANK_R * 2.0
	crank.draw_set_transform(Vector2(5, 8).rotated(-crank.rotation), 0.0, Vector2.ONE)
	_pic(crank, "crank", Vector2.ZERO, Vector2(w, w), Color(0, 0, 0, 0.5))
	crank.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_pic(crank, "crank", Vector2.ZERO, Vector2(w, w))


func _draw_front() -> void:
	if st == "turn" and self_turn < 0.0:
		_draw_hint()
	if st in ["in", "turn", "drop"]:
		var a := clampf(t / 0.4, 0.0, 1.0) if st == "in" else 1.0
		L.tc(front, L.f_body, Vector2(960, 1050), "1人に1つ。強くなるのは、組んでいる相方の札だけ", 32, Color(L.BONE_SOFT, a))
	elif st in ["open", "hold"]:
		L.tc(front, L.f_body, Vector2(960, 117), "1人に1つの持ち物。山札には入らない", 32, L.BONE)
		L.tc(front, L.f_body, Vector2(960, 165), "強くなるのは、組んでいる相方の札だけ", 32, L.BONE)
	for s in slots:
		_draw_words(s)
	for r in rings:
		var k: float = r.t / 0.5
		var e := 1.0 - pow(1.0 - k, 3.0)
		Stage.BloodView._ring(front, r.c, float(r.r) * e, 1.0, 9.0 if k < 0.4 else 6.0, Color(L.BONE, 1.0 - k), 1.0)
	for q in parts:
		var k: float = q.t / q.l
		var w := maxf(3.0, roundf(float(q.s) * (1.0 - k * 0.7) / 3.0) * 3.0)
		front.draw_rect(Rect2(L.snap(q.p), Vector2(w, w)), Color(q.c, 1.0 if k < 0.7 else (1.0 - k) / 0.3))


## 取っ手のまわり：回した歯が点り、回す向きの矢が走る
func _draw_hint() -> void:
	var c := M + CRANK
	for i in TEETH:
		var a := (i + 0.5) / TEETH * TAU - PI * 0.5
		var p := c + Vector2(cos(a), sin(a)) * (CRANK_R + 21.0)
		var on := i < tick
		front.draw_rect(Rect2(L.snap(p) - Vector2(4.5, 4.5), Vector2(9, 9)), L.INK2)
		front.draw_rect(Rect2(L.snap(p) - Vector2(3, 3), Vector2(6, 6)), L.C_ACT if on else Color(L.BONE, 0.45))
	if grab:
		return
	var k := fmod(clock * 0.62, 1.0)
	var head := -PI * 0.75 + minf(1.0, k * 1.35) * PI * 1.35
	var al := (1.0 - clampf((k - 0.74) * 4.0, 0.0, 1.0)) * minf(1.0, k * 8.0)
	for j in 15:
		var a := head - j * 0.075
		if a < -PI * 0.75:
			break
		var p := c + Vector2(cos(a), sin(a)) * (CRANK_R + 48.0)
		var w := 15.0 if j == 0 else 9.0
		front.draw_rect(Rect2(L.snap(p) - Vector2(w, w) * 0.5, Vector2(w, w)), Color(L.C_ACT, al * (1.0 - j / 15.0)))
	var tip := Vector2(cos(head), sin(head))
	var fwd := Vector2(-tip.y, tip.x)
	for j in 4:
		for sd in [-1.0, 1.0]:
			var p: Vector2 = c + tip * (CRANK_R + 48.0 + sd * (j + 1) * 7.0) + fwd * (12.0 - j * 7.0)
			front.draw_rect(Rect2(L.snap(p) - Vector2(4.5, 4.5), Vector2(9, 9)), Color(L.C_ACT, al))


## だれの物か・名前・力・文
func _draw_words(s: Dictionary) -> void:
	var c: Vector2 = SPOT[s.who]
	var w: float = float(s.t) - SHAKE if String(s.st) in ["open", "done"] else -1.0
	var nm: String = L.clip_chars(v._who(int(s.seat)), 6)
	var id := String(s.id)
	if String(s.who) == "opp":
		var x := c.x - R_OPP - 21.0
		L.t_r(front, L.f_body, Vector2(x, c.y - 21.0), "向かい（2戦とも敵）", 16, L.BONE_SOFT)
		L.t_r(front, L.f_body, Vector2(x, c.y + 3.0), nm, 16, L.BONE_SOFT)
		if w > _land(s):
			L.t_r(front, L.f_head, Vector2(x, c.y + 30.0), Charm.name_of(id), 16, L.BONE)
			var cw := R_OPP * (1.0 + 1.6 * maxf(0.0, 0.16 - (w - _land(s))))
			Charm3D.coin(front, id, c, cw)
		return
	var y := c.y - R - 42.0
	if w >= 0.0 and w < _land(s):
		return      # チャームが宙にある間は、名札が重なるので消す（落ち着いたら、また出る）
	if String(s.who) == "me":
		if st in ["open", "hold"]:
			L.col_tag(front, Vector2(c.x, y), "あなた", 32, L.C_ALLY)
	else:
		var role := "1戦目の相方" if String(s.who) == "left" else "2戦目の相方"
		var w1: float = L.tw16(role) + 18.0
		var w2: float = L.U.tsize(L.f_head, nm, 32).x + 6.0
		var x0 := roundf(c.x - (w1 + 15.0 + w2) * 0.5)
		L.col_tag(front, Vector2(x0 + w1 * 0.5, y), role, 16, L.C_ALLY)
		L.tl_bold(front, L.f_head, Vector2(x0 + w1 + 15.0, y), nm, 32, L.BONE)
	if w < _land(s) + 0.06:
		return
	var plw: float = mv.plates_w(id, 4.0)
	var nw: float = L.U.tsize(L.f_head, Charm.name_of(id), 64).x + 4.0
	var xn := roundf(c.x - (nw + 21.0 + plw) * 0.5)
	var yn := c.y + R + 60.0
	L.tl_bold(front, L.f_head, Vector2(xn, yn), Charm.name_of(id), 64, L.BONE)
	mv.plates(front, Vector2(xn + nw + 21.0, yn), id, 4.0)
	if w < _land(s) + 0.24:
		return
	var text := Charm.text_mate(id, "あなた", "相方") if String(s.who) == "me" else Charm.text_mate(id, nm, "あなた")
	var yy := yn + 63.0
	for x in L.wrap_nice(L.f_body, 32, text, 528.0):
		L.tc(front, L.f_body, Vector2(c.x, yy), String(x), 32, L.BONE)
		yy += 42.0
