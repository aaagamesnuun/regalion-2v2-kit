extends "charm_view.gd"
## 相方チャームの、試合の卓での見せ方（決まりは charm.gd の「相方チャーム」。山づくりは mate_view.gd）。使う・裏返すは無いので、見せるだけ。
##   ・右の列の板に2段：上＝相方のチャーム（あなたの札に効く）・下＝あなたのチャーム（相方の札に効く）。敵の2人のは、それぞれの席の右。
##   ・効いている間は点り、効いていない間は沈む（動きの6つ。呪文＝持ち主が札を出すまで・大物＝持ち主の駒が倒れた手番・こだま＝持ち主が呪文を使った手番 など）。点いた瞬間に輪が広がる。
##   ・力は手札の数字とコストにもう乗っている。出した駒には、持ち主の丸い札が飛ぶ。
##   ・丸い札は油絵なので、ドットの字とは別の層（なめらかに縮める）に描く。触れると、説明の板の中で立体の札が傾く。

const Charm3D = preload("charm3d.gd")
const MateView = preload("mate_view.gd")
const Round = preload("charm_round.gd")
const BloodView = preload("blood_view.gd")      # 広がる輪

const ROW := 60.0                 # 1段の高さ（PC）
const FLY_T := 0.30               # 出した駒へ飛ぶ秒
const POP_T := 0.55               # 点いたときの輪の秒
## 1段目の下の、いつ・どの札に効くか（スマホの6字）
const COND := {"plain": "能力の無い駒", "tough": "体力＞攻撃力", "sharp": "攻撃力＞体力", "spell": "札を出すまで", "heavy": "駒が倒れたら", "small": "傷ついた敵を倒す" if Charm.MATE_HIT >= Charm.SLAY else "傷ついた敵へ",
	"twin": "山に2枚の駒", "even": "攻撃力＝体力", "blood": "血を払うと", "mid": "札を%d枚出したら" % Charm.MID_NEED, "fire": "駒が攻撃したら", "echo": "呪文を使ったら"}

var low: Node2D                   # 板と席の横の丸い札
var air: Node2D                   # 飛ぶ丸い札・輪・説明の板の立体（手札より上）
var live
var is_lit := [true, true, true, true]
var shine := [1.0, 1.0, 1.0, 1.0]
var pops := {}                    # 席 → 点いてからの秒
var flies: Array = []             # [{id, from, to, t}]
var _dt := 0.0


func setup(battle) -> void:
	super(battle)
	low = Node2D.new()
	air = Node2D.new()
	air.z_index = 13
	for n in [low, air]:
		Charm3D.soft(n)
	b.lay_hud.add_child(low)
	b.add_child(air)
	low.draw.connect(_draw_low)
	air.draw.connect(_draw_air)
	b.lay_hud.draw.connect(low.queue_redraw)
	live = Round.new()
	air.add_child(live)
	Charm3D.warm(b)


func drop() -> void:
	low.queue_free()
	air.queue_free()


func reset() -> void:
	super()
	pops = {}
	flies = []
	live.clear()
	low.queue_redraw()
	air.queue_redraw()


# ---------------------------------------------------------------- 使う物は無い
func usable(_seat: int) -> bool:
	return false


func down(p: Vector2) -> bool:
	if not on() or String(b.phase) != "play":
		return false
	var seat := at(p)
	if b.ph != null and (seat >= 0 or hov >= 0):      # スマホ：触れると説明が出て、どこかを触ると消える
		hov = seat if seat != hov else -1
		_cover()
		b.lay_hud.queue_redraw()
		b._mark()
		if hov >= 0:
			b._set_hover(null)
	return seat >= 0


func up(_p: Vector2) -> bool:
	return false


func _cover() -> void:
	if b.ph != null:
		b.recent.modulate.a = 0.0 if hov >= 0 else 1.0


func hl_of(_uid: int, was: String) -> String:
	return was


## 相方のチャームに触れている間は、合う手札だけを光らせる
func hand_hl(i: int, was: String) -> String:
	if hov < 0 or hov ^ 1 != int(b.me) or i >= b.hand.size():
		return was
	return "target" if Charm.suits(b.g, int(b.me), now_id(hov), b.hand[i].card) else ""


func draw_top(_ci: CanvasItem) -> void:
	pass


func draw_fx(_ci: CanvasItem, _it: Dictionary) -> bool:
	return false


func hand_mark(ci: CanvasItem, p: Vector2, id: String) -> void:
	MateView.disc(b.look, ci, p, id, 0, 2.0)


## 手札の札に、いま乗る力（相方のチャームだけ）
func hand_plus(a) -> Array:
	var out := [0, 0, []]
	if not on() or String(b.phase) != "play":
		return out
	for w in Charm.now_on(b.g, int(b.me)):
		var id := String(w[1])
		var d := Charm.deck_of(id)
		if not Charm.suits(b.g, int(b.me), id, a.card) or not Charm.lit(b.g, int(w[0]), d):
			continue
		if Charm.MATE_UP.has(d):
			out[0] += int(Charm.MATE_UP[d][0])
			out[1] += int(Charm.MATE_UP[d][1])
		(out[2] as Array).append(id)
	return out


## 手札の文：火攻めが効いている間は、書かれたダメージを、いま出したときの数にする
func hand_text(t: String) -> String:
	return Charm.burnt(b.g, int(b.me), t) if on() and String(b.phase) == "play" else t


# ---------------------------------------------------------------- 進める
func sync() -> void:
	if b.g == null or not Charm.on(b.g):
		return
	for i in 4:
		is_lit[i] = Charm.lit(b.g, i, now_id(i))
		shine[i] = 1.0 if is_lit[i] else 0.0
	low.queue_redraw()


func tick(delta: float) -> void:
	if b.g == null or not on():
		live.clear()
		return
	var dt := delta * float(b.speed)
	if not b.busy:      # 出来事の再生が、いまの盤に追いついてから
		for i in 4:
			var now: bool = Charm.lit(b.g, i, now_id(i))
			if now != bool(is_lit[i]):
				is_lit[i] = now
				_hands()
				b.lay_hud.queue_redraw()
				if now and i >> 1 == int(b.g.s.turn_team):
					pops[i] = 0.0
					b.sfx.play("armor", -6.0 if i < 2 else -11.0, 1.2)
	for i in 4:
		var to := 1.0 if is_lit[i] else 0.0
		if not is_equal_approx(float(shine[i]), to):
			shine[i] = move_toward(float(shine[i]), to, delta * 4.0)
			low.queue_redraw()
	if not pops.is_empty() or not flies.is_empty():
		for s in pops.keys():
			pops[s] = float(pops[s]) + dt
			if float(pops[s]) >= POP_T:
				pops.erase(s)
		for f in flies:
			f.t = float(f.t) + dt
		flies = flies.filter(func(f): return float(f.t) < FLY_T)
		low.queue_redraw()
		air.queue_redraw()
	if hov >= 0 and String(b.phase) == "play":
		var d := _detail(hov)
		live.show_at(String(d.id), (d.at as Vector2) + MateView.DETAIL_C, MateView.DETAIL_R, delta)
	else:
		live.clear()


func feed(e: Dictionary) -> bool:
	if not on():
		return false
	match String(e.get("t", "")):
		"charm_up":
			await _fly(e)
		"charm_king":
			await _fly_king(e)
		"charm_again":
			await _ring_again(e)
		_:
			return false
	return true


## 道連れ：持ち主の丸い札が、敵の王へ飛ぶ（ダメージの数字は、すぐあとの出来事が出す）
func _fly_king(e: Dictionary) -> void:
	if b.instant:
		return
	flies.append({"id": String(e.id), "from": pos(int(e.seat)), "to": (b.king_rect(int(e.team)) as Rect2).get_center(), "t": 0.0})
	pops[int(e.seat)] = 0.0
	b.sfx.play("pick", -4.0, 0.9)
	await b._wait(FLY_T - 0.03)


## こだま：鐘が鳴って、もう1回起きる。駒なら、丸い札が駒へ飛ぶ（呪文や、1回目で倒れた駒なら、持ち主の丸い札が光るだけ）
func _ring_again(e: Dictionary) -> void:
	if b.instant:
		return
	b.sfx.play_act("bell", -6.0, 1.1)
	pops[int(e.seat)] = 0.0
	var a = b.units.get(int(e.uid))
	if a != null and is_instance_valid(a):
		flies.append({"id": String(e.id), "from": pos(int(e.seat)), "to": a.position, "t": 0.0})
	await b._wait(FLY_T)


## 出した駒に力が乗る：持ち主の丸い札が、駒へ飛ぶ
func _fly(e: Dictionary) -> void:
	var a = b.units.get(int(e.uid))
	if b.instant or a == null or not is_instance_valid(a):
		return
	flies.append({"id": String(e.id), "from": pos(int(e.seat)), "to": a.position, "t": 0.0})
	pops[int(e.seat)] = 0.0
	b.sfx.play("pick", -4.0, 1.3)
	await b._wait(FLY_T - 0.03)


# ---------------------------------------------------------------- 置き場
func panel() -> Rect2:
	if b.ph != null:
		return rect(1).merge(rect(0))
	var m: Rect2 = b.mana_rect()
	var h := ROW * 2.0 + 9.0
	return Rect2(m.position.x, m.position.y - 21.0 - h, m.size.x, h)


func rect(seat: int) -> Rect2:
	if b.ph != null or seat >= 2:
		return super(seat)
	var p := panel()
	return Rect2(p.position.x, p.position.y + (3.0 if seat == 1 else ROW), p.size.x, ROW + 6.0)


## 丸い札の真ん中
func pos(seat: int) -> Vector2:
	var r := rect(seat)
	if b.ph != null:
		return r.position + (Vector2(54, 57) if seat < 2 else Vector2(r.size.x * 0.5, 30.0))
	return Vector2(r.position.x + 36.0, r.get_center().y) if seat < 2 else Vector2(r.get_center().x, r.position.y + 36.0)


func _r(seat: int) -> float:
	if b.ph != null:
		return 38.0 if seat < 2 else 27.0
	return 24.0 if seat < 2 else 32.0


# ---------------------------------------------------------------- 描く
## 持ち主・効く人の呼び名
func _call(seat: int) -> String:
	if duo_on() or b.spectator or seat > 1:
		return b.look.clip_chars(b.seat_name(seat), 6)
	return "あなた" if seat == int(b.me) else "相方"


func _draw_low() -> void:
	if not on():
		return
	for seat in 4:
		var id := now_id(seat)
		if id == "":
			continue
		var k := lerpf(0.34, 1.0, float(shine[seat]))
		var up_ := 1.0 + (0.14 * sin(PI * clampf(float(pops[seat]) / 0.26, 0.0, 1.0)) if pops.has(seat) else 0.0) + (0.06 if hov == seat else 0.0)
		Charm3D.coin(low, id, pos(seat), _r(seat) * up_, Color(k, k, k, 1.0))


func _draw_air() -> void:
	for s in pops:
		var k := float(pops[s]) / POP_T
		var col: Color = Charm3D.tint(now_id(int(s))).lightened(0.35)
		BloodView._ring(air, pos(int(s)), _r(int(s)) + 30.0 * (1.0 - pow(1.0 - k, 3.0)), 1.0, 3.0, Color(col, 1.0 - k), 1.0)
	for f in flies:
		var k := clampf(float(f.t) / FLY_T, 0.0, 1.0)
		var q: Vector2 = (f.from as Vector2).lerp(f.to, k * k * (3.0 - 2.0 * k)) + Vector2(0, -sin(k * PI) * 60.0)
		Charm3D.coin(air, String(f.id), q, 33.0 - 9.0 * k)


func draw_hud(ci: CanvasItem) -> void:
	if not on():
		return
	var L = b.look
	var p := panel()
	if b.ph == null:
		L.tl(ci, L.f_body, Vector2(p.position.x, p.position.y - 33.0), "チャーム", 16, L.BONE_SOFT)
	L.plate(ci, p, L.LINE, "mana")
	for seat in [1, 0]:
		if b.ph != null:
			_half(L, ci, seat)
		else:
			_row(L, ci, seat)
	if b.ph == null:
		L.dash_line(ci, Vector2(p.position.x + 15.0, p.get_center().y), Vector2(p.end.x - 15.0, p.get_center().y), 3.0, 6.0, 6.0, Color(L.BONE, 0.3))
	else:
		L.dash_line(ci, Vector2(p.get_center().x, p.position.y + 18.0), Vector2(p.get_center().x, p.end.y - 12.0), 3.0, 6.0, 6.0, Color(L.BONE, 0.3))
	for seat in [2, 3]:
		_foe(L, ci, seat)
	if hov >= 0 and String(b.phase) == "play":
		var d := _detail(hov)
		MateView.detail(L, ci, d.at, float(d.w), d)


## だれの札に効くか
func _for_tag(L, ci: CanvasItem, seat: int, c: Vector2, right: bool) -> void:
	var t := _call(seat ^ 1) + "の札"
	if right:
		c.x -= (L.tw16(t) + 18.0) * 0.5
	if seat ^ 1 == int(b.me) and not b.spectator:
		L.col_tag(ci, c, t, 16, L.C_ALLY)
	else:
		L.line_tag(ci, c, t, L.BONE_SOFT, false)


## PC の1段：丸い札・名前・力・だれの札に・いつ
func _row(L, ci: CanvasItem, seat: int) -> void:
	var r := rect(seat)
	var id := now_id(seat)
	var lit: bool = is_lit[seat]
	if hov == seat:
		ci.draw_rect(r.grow_individual(-6.0, -6.0, -6.0, -6.0), Color(L.BONE, 0.08))
	var x := r.position.x + 69.0
	var y := r.get_center().y
	var nm := Charm.name_of(id)
	L.tl_bold(ci, L.f_head, Vector2(x, y - 12.0), nm, 16, L.BONE if lit else L.BONE_SOFT)
	MateView.plates_as(L, ci, Vector2(x + L.tw16(nm) + 12.0, y - 12.0), id, 2.0, not lit)
	_for_tag(L, ci, seat, Vector2(r.end.x - 15.0, y - 12.0), true)
	L.tl(ci, L.f_body, Vector2(x, y + 12.0), L.clip_n(_when(id, "自分" if seat == 0 else _call(seat)), 16, r.end.x - x - 9.0), 16, L.BONE if lit else L.BONE_SOFT)


func _when(id: String, own: String) -> String:
	match Charm.deck_of(id):
		"spell":
			return "呪文。%sが札を出すまで" % own
		"heavy":
			return "コスト%d以上。%sの駒が倒れたら" % [Charm.BIG, own]
		"small":
			return ("コスト%d以下が、傷ついた敵を倒す" if Charm.slays() else "コスト%d以下が、傷ついた敵へ") % Charm.LIGHT
		"mid":
			return "コスト%d。%sが札を%d枚出したら" % [Charm.MID, own, Charm.MID_NEED]
		"fire":
			return "ダメージ。%sの駒が攻撃したら" % own
		"echo":
			return "出たとき・連携。%sの呪文で" % own
		"blood":
			return "血を払うと、敵の王にも"
	return String(Charm.GROUP[Charm.deck_of(id)])


## スマホの半分：丸い札・名前・力・いつ（くわしい文は、触れたとき）
func _half(L, ci: CanvasItem, seat: int) -> void:
	var r := rect(seat)
	var id := now_id(seat)
	var lit: bool = is_lit[seat]
	var x := r.position.x + 105.0
	L.tl_bold(ci, L.f_head, Vector2(x, r.position.y + 39.0), Charm.name_of(id), 16, L.BONE if lit else L.BONE_SOFT)
	MateView.plates_as(L, ci, Vector2(x, r.position.y + 72.0), id, 2.0, not lit)
	L.tc(ci, L.f_body, Vector2(r.get_center().x, r.position.y + 111.0), String(COND[Charm.deck_of(id)]), 16, L.BONE if lit else L.BONE_SOFT)
	_for_tag(L, ci, seat, Vector2(r.get_center().x, r.position.y), false)


## 敵のチャーム：手札の右に、丸い札と名前
func _foe(L, ci: CanvasItem, seat: int) -> void:
	var id := now_id(seat)
	if id == "":
		return
	var c := pos(seat)
	var t := Charm.name_of(id)
	L.line_tag(ci, Vector2(c.x, c.y + _r(seat) + (12.0 if b.ph == null else 13.0)), t, L.BONE if is_lit[seat] else L.BONE_SOFT, false)


## 触れたときの説明の板 {id, at, w, head, text, foot}
func _detail(seat: int) -> Dictionary:
	var L = b.look
	var id := now_id(seat)
	var d := Charm.deck_of(id)
	var foot := ""
	if Charm.MOVES.has(d) and d != "small" and seat >> 1 == int(b.g.s.turn_team):
		foot = "いまは効いている。" if is_lit[seat] else "いまは効いていない。"
		if d == "mid" and not is_lit[seat]:
			foot = "あと%d枚で効く。" % Charm.need(b.g, seat)
	if seat == int(b.me) and not duo_on() and not b.spectator:
		foot = "あなたの札には効かない。" + foot
	var out := {"id": id, "head": "%sのチャーム" % _call(seat), "text": Charm.text_mate(id, _call(seat), _call(seat ^ 1)), "foot": foot, "at": Vector2.ZERO, "w": 330.0}
	if b.ph == null:
		out.at = (b.gloss_rect() as Rect2).position
		return out
	out.w = clampf(b.ph.x1() - b.ph.cx() - 605.0, 429.0, 540.0)
	var h: float = MateView.detail(L, b.lay_hud, Vector2.ZERO, float(out.w), out, false).size.y
	out.at = Vector2(b.ph.x1() - float(out.w), maxf(9.0, panel().position.y - 27.0 - h))
	return out
