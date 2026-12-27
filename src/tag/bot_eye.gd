extends "eye_base.gd"
## 盤を見る「目」（Godot）。盤を行の番号の並びに変え、小さな網で「そのチームが勝つ見込み」を出す。
## 正は tools/botlab/eye.mjs（同じ計算。食い違いは tools/botlab/eye_check.mjs で見る）。重みは eye.bin（tools/botlab/eye_pack.mjs が作る）。
## 網は 64 本の数を4つずつ（Vector4）足す。1つずつ足すより5倍ほど速い。
## 覗かない：相手の手札と山は枚数だけ。伏せた駒の表と、敵の罠の中身は見ない。

const Cards = preload("cards.gd")
const Ext = preload("ext.gd")
const Bot = preload("bot.gd")
static var path := "res://src/tag/eye.bin"
const V := 16           # 1行の Vector4 の数
const DYN := 13
const T_BASE := {"life": 1, "mana": 1, "mana_max": 1, "board": 1, "turns": 1, "turn": 1, "grave": 1}

static var _head := {}
static var _raw := PackedByteArray()
static var _at := 0
static var _done := {}      # {箱: 目}

var F := 0                  # 札の行の始まり（行の番号）
var N := {}                 # 数の行 {名前: 始まり}
var T := PackedVector4Array()
var W2 := PackedVector4Array()
var B := PackedVector4Array()
var VE := PackedVector4Array()
var B2 := PackedVector4Array()
var O := PackedVector4Array()
var S := PackedFloat32Array()
var C := PackedFloat32Array()
var _ids := {}              # 札の id → 箱の中の番号
var _info := {}             # 札の id（箔つきも）→ [行, コスト, 箔, 連携]
var _kw := [{}, {}]
var _fl := [{}, {}]
var _dyn := {"mT": {}, "fT": {}, "mU": {}, "mS": {}, "fS": {}}
var _decks := {}


## その箱を見る目（無ければ null）。
static func of(pool: String):
	if _head.is_empty():
		_head = {"pools": {}}
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return null
		_raw = f.get_buffer(f.get_length())
		var n := _raw.decode_u32(0)
		_head = JSON.parse_string(_raw.slice(4, 4 + n).get_string_from_utf8())
		_at = 4 + n
	if not (_head.pools as Dictionary).has(pool):
		return null
	if not _done.has(pool):
		var e = new()
		e._load(pool)
		_done[pool] = e
	return _done[pool]


static func _floats(sec: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(sec.n)
	out.resize(n)
	var at := _at + int(sec.at)
	var k := float(sec.k)
	for i in n:
		out[i] = float(_raw.decode_s16(at + i * 2)) * k
	return out


static func _vecs(sec: Dictionary) -> PackedVector4Array:
	return _floats(sec).to_byte_array().to_vector4_array()


func _load(pool: String) -> void:
	var p: Dictionary = _head.pools[pool]
	for k in p.num:
		N[k] = int(p.num[k])
	F = int(p.n)
	T = _vecs(p.free)
	T.append_array(_vecs(p.rows))
	for i in (p.ids as Array).size():
		_ids[String(p.ids[i])] = i
	for k in p.kws:
		_kw[0 if String(k)[0] == "m" else 1][String(k).substr(2)] = int(p.kws[k])
	for k in p.flags:
		_fl[0 if String(k)[0] == "m" else 1][String(k).substr(2)] = int(p.flags[k])
	for k in p.dyn:
		_dyn[String(k).left(2)][String(k).substr(3)] = int(p.dyn[k])
	W2 = _vecs(p.net.W2)
	B = _vecs(p.net.b)
	VE = _vecs(p.net.ve)
	B2 = _vecs(p.net.b2)
	O = _vecs(p.net.o)
	S = _floats(p.net.s)
	C = _floats(p.net.c)


func _card(cid: String) -> Array:
	var c: Dictionary = Cards.get_card(cid)
	var base := Cards.base_of(cid)
	var i := int(_ids.get(base, -1))
	var out := [-1 if i < 0 else F + i * 7, int(c.get("cost", 0)), mini(3, cid.length() - base.length()), not (c.get("link", []) as Array).is_empty(), (c.kw as Array).has("nadare")]
	_info[cid] = out
	return out


## 自分たちの山に残る札の、行の平均。順は関係ない（同じ中身なら控えを使う）。
func _deck(g, team: int) -> PackedVector4Array:
	var rows := PackedInt32Array()
	var key := 0
	for z in 2:
		for cid in g.s.seats[team * 2 + z].deck:
			var c: Array = _info.get(cid, [])
			if c.is_empty():
				c = _card(cid)
			var r := int(c[0])
			if r >= 0:
				rows.append((r + 3) * V)
				key += r * r * r + 17 * r
	key = key * 64 + rows.size()
	var have = _decks.get(key)
	if have != null:
		return have
	var D := PackedVector4Array()
	D.resize(V)
	for q in rows:
		for i in V:
			D[i] += T[q + i]
	if rows.size() > 0:
		var m := 1.0 / float(rows.size())
		for i in V:
			D[i] *= m
	if _decks.size() > 2000:
		_decks.clear()
	_decks[key] = D
	return D


func value(g, team: int, end: bool) -> float:
	var s: Dictionary = g.s
	var me: Dictionary = s.teams[team]
	var fo: Dictionary = s.teams[1 - team]
	var a := PackedInt32Array([int(N.p) + (1 if end else 0), int(N.ml) + clampi(int(me.life), 0, 30), int(N.fl) + clampi(int(fo.life), 0, 30),
		int(N.mm) + clampi(int(me.mana_max), 0, 10), int(N.fm) + clampi(int(fo.mana_max), 0, 10), int(N.t) + clampi(int(me.turns), 0, 14),
		int(N.mb) + clampi((me.board as Array).size(), 0, 8), int(N.fb) + clampi((fo.board as Array).size(), 0, 8)])
	if team == int(s.first):
		a.append(int(N.go1))
	# 駒
	var u := PackedInt32Array()
	var ue := PackedInt32Array()
	var now := 0
	var next0 := 0
	var next1 := 0
	var gate0 := 0
	var gate1 := 0
	for side in 2:
		var kwm: Dictionary = _kw[side]
		var flm: Dictionary = _fl[side]
		var p := "mu" if side == 0 else "fu"
		var Ba := int(N[p + "a"])
		var Be := int(N[p + "e"])
		var Bw := int(N[p + "w"])
		for x in (me if side == 0 else fo).board:
			var c: Array = _info.get(x.cid, [])
			if c.is_empty():
				c = _card(x.cid)
			if int(c[0]) >= 0:
				u.append(int(c[0]) + 5 + side)
			var fl: Dictionary = x.flags
			if side == 0 and fl.has("real"):
				var q: Array = _info.get(fl.real, [])
				if q.is_empty():
					q = _card(fl.real)
				if int(q[0]) >= 0:
					u.append(int(q[0]) + 4)
			var hp := int(x.hp)
			var atk := clampi(int(x.atk), 0, 15)
			u.append(Ba + atk)
			u.append(Be + clampi(hp, 0, 15))
			var hurt := clampi(int(x.max_hp) - hp, 0, 6)
			if hurt > 0:
				u.append(Bw + hurt)
			if int(x.sleep) > 0:
				u.append(int(N[p + "z"]) + mini(int(x.sleep), 2))
			elif side == 0:
				next0 += atk
			else:
				next1 += atk
			if bool(x.tough):
				u.append(int(N[p + "T"]))
			var wall := false
			for k in x.kw:
				if kwm.has(k):
					u.append(int(kwm[k]))
				wall = wall or Ext._kw_taunt.has(k)
			if wall:
				if side == 0:
					gate0 += hp
				else:
					gate1 += hp
			for k in fl:
				if flm.has(k):
					u.append(int(flm[k]))
			if not end and side == 0 and not bool(x.sick) and int(x.atk) > 0:
				var left := Ext.max_attacks(g, x, 1) + int(x.extra) - int(x.attacks)
				if left > 0 and (Ext._can_attack.is_empty() or Ext.can_attack(g, x)):
					u.append(int(N.c) + mini(left, 3))
					u.append(int(N.ca) + atk)
					now += atk * left
			ue.append(u.size())
	# 倒し切るまでの残りのめやす
	if not end:
		a.append(int(N.kn) + clampi(int(fo.life) - maxi(0, now - gate1), 0, 20))
	a.append(int(N.km) + clampi(int(fo.life) - maxi(0, next0 - gate1), 0, 20))
	a.append(int(N.kf) + clampi(int(me.life) - maxi(0, next1 - gate0), 0, 20))
	# 手札・山・マナ
	var mana := int(me.mana_max) + 1 if end else int(me.mana)
	var own := 0
	var played := 0
	var s0 := team * 2
	var tt: Dictionary = me.get("turn", {})
	var cut := 0 if end else int(tt.get("played", 0))
	for i in [s0, s0 + 1]:
		var st: Dictionary = s.seats[i]
		var mine := int(st.get("gift", 0)) + int(st.get("pmana", 0))
		own += mine
		var can := mana if end else mana + mine
		var linked: bool = not end and bool(s.seats[i ^ 1].played)
		played += int(bool(st.played))
		var hand: Array = st.hand
		a.append(int(N.mh) + mini(hand.size(), 10))
		a.append(int(N.md) + mini((st.deck as Array).size(), 20))
		if int(st.fatigue) > 0:
			a.append(int(N.mf) + mini(int(st.fatigue), 6))
		for cid in hand:
			var c: Array = _info.get(cid, [])
			if c.is_empty():
				c = _card(cid)
			var r := int(c[0])
			var lack := maxi(0, int(c[1]) - (cut if bool(c[4]) or (st.has("turn") and st.turn.has("tilt")) else 0)) - can
			if r >= 0:
				a.append(r)
				if not end and lack <= 0:
					a.append(r + 1)
					if linked and bool(c[3]):
						a.append(r + 2)
			a.append(int(N.hs) + clampi(lack, 0, 9))
			if int(c[2]) > 0:
				a.append(int(N.hq) + int(c[2]))
	if not end:
		a.append(int(N.ma) + clampi(int(me.mana), 0, 14))
		a.append(int(N.mp) + clampi(own, 0, 4))
		a.append(int(N.pl) + played)
	for i in [2 - s0, 3 - s0]:
		var st: Dictionary = s.seats[i]
		a.append(int(N.fh) + mini((st.hand as Array).size(), 10))
		a.append(int(N.fd) + mini((st.deck as Array).size(), 20))
		if int(st.fatigue) > 0:
			a.append(int(N.ff) + mini(int(st.fatigue), 6))
	# 箱ごとの仕組み
	for z in 2:
		var tm: Dictionary = me if z == 0 else fo
		if tm.size() > 5:
			var m: Dictionary = _dyn["mT" if z == 0 else "fT"]
			for k in tm:
				if not T_BASE.has(k) and m.has(k):
					a.append(int(m[k]) + clampi(int(tm[k]), 0, DYN - 1))
	if not end and me.has("turn"):
		for k in me.turn:
			if _dyn.mU.has(k):
				a.append(int(_dyn.mU[k]) + clampi(int(me.turn[k]), 0, DYN - 1))
	for i in 4:
		var m: Dictionary = _dyn["mS" if i >> 1 == team else "fS"]
		for k in m:
			if s.seats[i].has(k):
				var x = s.seats[i][k]
				a.append(int(m[k]) + (clampi(int(x), 0, DYN - 1) if x is int or x is float else 1))
	if int(s.get("crown", -1)) >= 0:
		a.append(int(N.mC) if int(s.crown) >> 1 == team else int(N.fC))
	if s.has("traps"):
		for tr in s.traps[team]:
			var c: Array = _info.get(tr.cid, [])
			if c.is_empty():
				c = _card(tr.cid)
			if int(c[0]) >= 0:
				a.append(int(c[0]) + 4)
		var n := (s.traps[1 - team] as Array).size()
		if n > 0:
			a.append(int(N.ft) + mini(n, 3))
	return _run(a, u, ue, _deck(g, team), clampf(Bot.evaluate(g, team), -80.0, 80.0) * 0.05, 1 if end else 0)


func _run(a: PackedInt32Array, u: PackedInt32Array, ue: PackedInt32Array, D: PackedVector4Array, x: float, p: int) -> float:
	var x0 := B[0] + D[0] + VE[0] * x
	var x1 := B[1] + D[1] + VE[1] * x
	var x2 := B[2] + D[2] + VE[2] * x
	var x3 := B[3] + D[3] + VE[3] * x
	var x4 := B[4] + D[4] + VE[4] * x
	var x5 := B[5] + D[5] + VE[5] * x
	var x6 := B[6] + D[6] + VE[6] * x
	var x7 := B[7] + D[7] + VE[7] * x
	var x8 := B[8] + D[8] + VE[8] * x
	var x9 := B[9] + D[9] + VE[9] * x
	var x10 := B[10] + D[10] + VE[10] * x
	var x11 := B[11] + D[11] + VE[11] * x
	var x12 := B[12] + D[12] + VE[12] * x
	var x13 := B[13] + D[13] + VE[13] * x
	var x14 := B[14] + D[14] + VE[14] * x
	var x15 := B[15] + D[15] + VE[15] * x
	for r in a:
		var q := r * V
		x0 += T[q + 0]; x1 += T[q + 1]; x2 += T[q + 2]; x3 += T[q + 3]; x4 += T[q + 4]; x5 += T[q + 5]; x6 += T[q + 6]; x7 += T[q + 7]
		x8 += T[q + 8]; x9 += T[q + 9]; x10 += T[q + 10]; x11 += T[q + 11]; x12 += T[q + 12]; x13 += T[q + 13]; x14 += T[q + 14]; x15 += T[q + 15]
	var at := 0
	for e in ue:
		var z0 := Vector4.ZERO
		var z1 := Vector4.ZERO
		var z2 := Vector4.ZERO
		var z3 := Vector4.ZERO
		var z4 := Vector4.ZERO
		var z5 := Vector4.ZERO
		var z6 := Vector4.ZERO
		var z7 := Vector4.ZERO
		var z8 := Vector4.ZERO
		var z9 := Vector4.ZERO
		var z10 := Vector4.ZERO
		var z11 := Vector4.ZERO
		var z12 := Vector4.ZERO
		var z13 := Vector4.ZERO
		var z14 := Vector4.ZERO
		var z15 := Vector4.ZERO
		while at < e:
			var q := u[at] * V
			at += 1
			z0 += T[q + 0]; z1 += T[q + 1]; z2 += T[q + 2]; z3 += T[q + 3]; z4 += T[q + 4]; z5 += T[q + 5]; z6 += T[q + 6]; z7 += T[q + 7]
			z8 += T[q + 8]; z9 += T[q + 9]; z10 += T[q + 10]; z11 += T[q + 11]; z12 += T[q + 12]; z13 += T[q + 13]; z14 += T[q + 14]; z15 += T[q + 15]
		x0 += z0.max(Vector4.ZERO); x1 += z1.max(Vector4.ZERO); x2 += z2.max(Vector4.ZERO); x3 += z3.max(Vector4.ZERO)
		x4 += z4.max(Vector4.ZERO); x5 += z5.max(Vector4.ZERO); x6 += z6.max(Vector4.ZERO); x7 += z7.max(Vector4.ZERO)
		x8 += z8.max(Vector4.ZERO); x9 += z9.max(Vector4.ZERO); x10 += z10.max(Vector4.ZERO); x11 += z11.max(Vector4.ZERO)
		x12 += z12.max(Vector4.ZERO); x13 += z13.max(Vector4.ZERO); x14 += z14.max(Vector4.ZERO); x15 += z15.max(Vector4.ZERO)
	var h0 := B2[0]
	var h1 := B2[1]
	var h2 := B2[2]
	var h3 := B2[3]
	var h4 := B2[4]
	var h5 := B2[5]
	var h6 := B2[6]
	var h7 := B2[7]
	var w := 0
	for v in [x0, x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15]:
		for j in 4:
			var y: float = v[j]
			if y > 0.0:
				h0 += W2[w] * y; h1 += W2[w + 1] * y; h2 += W2[w + 2] * y; h3 += W2[w + 3] * y
				h4 += W2[w + 4] * y; h5 += W2[w + 5] * y; h6 += W2[w + 6] * y; h7 += W2[w + 7] * y
			w += 8
	var o := p * 8
	var z := Vector4.ZERO
	return C[p] + S[p] * x + h0.max(z).dot(O[o]) + h1.max(z).dot(O[o + 1]) + h2.max(z).dot(O[o + 2]) + h3.max(z).dot(O[o + 3]) \
		+ h4.max(z).dot(O[o + 4]) + h5.max(z).dot(O[o + 5]) + h6.max(z).dot(O[o + 6]) + h7.max(z).dot(O[o + 7])


## 1手ずつ試して、いちばん見込みの高い手（終えるほうが良ければ {}）。相手役と、早指しが使う。
func move(g, team: int) -> Dictionary:
	var top := value(g, team, true)
	var best := {}
	for seat in [team * 2, team * 2 + 1]:
		for a in Bot.actions(g, seat):
			var c = g.clone()
			if not Bot.apply(c, a):
				continue
			if c.s.has("pend"):
				Bot.settle(c, false)
			var v := 0.0
			if bool(c.s.over):
				v = 30.0 if int(c.s.winner) == team else (0.0 if int(c.s.winner) < 0 else -30.0)
			else:
				v = value(c, team, false)
			if v > top:
				top = v
				best = a
	return best
