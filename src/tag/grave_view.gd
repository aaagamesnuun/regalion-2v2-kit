extends Node2D
## 墓地：この対戦で倒れて、まだ戻っていない駒を、両チームぶん見る板（12-26 の試遊で2回「墓地、見れないんだっけ」）。
## 「墓地 8」のボタンで開き、もう一度押す・板の外を押す・Esc で閉じる。見ている間も試合は進み、倒れた駒はその場で足される。
## 左はしがいちばん新しい（「最後に倒れた味方の駒」は、下の段の左はし）。札に触れると、いつもの大きな見本が出る。
## 出すのは、倒れた駒を戻す札のある箱だけ（ルールの側が g.s.teams[t].grave に残している。src/tag/ext/feast.gd）。見るだけで、ルールには触らない。

const Cards = preload("cards.gd")
const BuildView = preload("build_view.gd")
const Tele = preload("telemetry.gd")

var b                          # 卓（table.gd）
var open := false
var cards: Array = [[], []]    # チームごとの札（新しい順）
var _tw: Tween
var _told := ""                # ボタンに出ている字（変わったら描き直す）


func setup(table) -> void:
	b = table
	z_index = 13               # 手札（0〜8）・演出（10）・チャームの印（12）より上、スマホの大きな見本（65）とボタンより下
	visible = false


func on() -> bool:
	return b.phase == "play" and b.g != null and b.throne == null and Cards.uses("regrave")


## そのチームの倒れた駒（新しい順）：[{seat, turn, cid}]
func list(team: int) -> Array:
	var out: Array = []
	for x in b.g.s.teams[team].get("grave", []):
		var p := String(x).split(",")
		out.append({"seat": int(p[0]), "turn": int(p[1]), "cid": String(p[3])})
	out.reverse()
	return out


func count() -> int:
	return 0 if b.g == null else (b.g.s.teams[0].get("grave", []) as Array).size() + (b.g.s.teams[1].get("grave", []) as Array).size()


## ボタンの字（ボタンを並べ直す合図にもなる）。
func label() -> String:
	return "墓地 %d" % count() if on() else ""


func btn() -> Rect2:
	var e: Rect2 = b.emote_rect()
	if b.ph != null:
		return Rect2(b.ph.x0(), e.end.y + 15.0, e.end.x - b.ph.x0(), 78.0)
	return Rect2(e.end.x + 12.0, e.position.y, e.size.x, e.size.y)


# ---------------------------------------------------------------- 置き場
func _w() -> float:
	return 120.0 if b.ph == null else 144.0


func _row_h() -> float:
	return 36.0 + _w() * 1.4 + (27.0 if b.ph == null else 33.0)


func panel() -> Rect2:
	var h := roundf(_row_h() * 2.0 + 51.0)
	if b.ph != null:
		return Rect2(b.ph.cx() - 690.0, 126.0, 1380.0, h)
	return Rect2(roundf(b.sz.x * 0.5) - 555.0, 135.0, 1110.0, h)


func _row_y(team: int) -> float:
	return panel().position.y + 18.0 + (0.0 if team == 1 else _row_h() + 15.0)


## i 番目（0＝いちばん新しい）の札のまんなか。入りきらない時は、新しい1枚だけ残して、あとを重ねる。
func _slot(team: int, i: int, n: int) -> Vector2:
	var r := panel()
	var w := _w()
	var y := _row_y(team) + 36.0 + w * 0.7
	var x := r.position.x + 24.0 + w * 0.5
	if i == 0:
		return Vector2(x, y)
	var step := w + 9.0
	var room := r.size.x - 48.0 - w - step
	return Vector2(x + step + (i - 1) * _pitch(n, room, step), y)


func _pitch(n: int, room: float, step: float) -> float:
	return step if n < 3 else minf(step, floorf(room / (n - 2)))


# ---------------------------------------------------------------- 開け閉め
func toggle() -> void:
	if open:
		shut()
	elif on():
		open = true
		visible = true
		b.sfx.play("pick")
		b._set_hover(null)
		Tele.ui("grave", {"n": count()})
		_fill()
		modulate.a = 0.0
		if _tw != null:
			_tw.kill()
		_tw = create_tween()
		_tw.tween_property(self, "modulate:a", 1.0, 0.1)
		b._redraw()


func shut() -> void:
	if not open:
		return
	open = false
	visible = false
	if b.hover != null and is_instance_valid(b.hover) and b.hover.get_parent() == self:
		b._set_hover(null)
	for t in 2:
		for a in cards[t]:
			a.queue_free()
		cards[t] = []
	b._redraw()


## 盤が進んだ（卓の _sync）。
func sync() -> void:
	if _told != label():
		_told = label()
		b.lay_over.queue_redraw()
	if open and not on():
		shut()
	elif open:
		_fill()


func _fill() -> void:
	for t in 2:
		var l := list(t)
		while cards[t].size() > l.size():
			var gone = cards[t].pop_back()
			if b.hover == gone:
				b._set_hover(null)
			gone.queue_free()
		for i in l.size():
			var id := String(l[i].cid)
			var a = cards[t][i] if i < cards[t].size() else null
			if a == null:
				a = BuildView.BCard.new()
				a.setup(b, id, "hand", _w())
				a.set_meta("team", t)
				a.art_play = false
				add_child(a)
				cards[t].append(a)
			elif String(a.cid) != id:
				a.cid = id
				a.card = Cards.get_card(id)
				a.redraw()
			a.pid = int(l[i].seat)
			a.mine = t == 0
			a.position = _slot(t, i, l.size())
	queue_redraw()


# ---------------------------------------------------------------- 指・マウス（true＝ここで受けた）
func pick(p: Vector2):
	for t in 2:
		for i in range(cards[t].size() - 1, -1, -1):
			if cards[t][i].hit(p):
				return cards[t][i]
	return null


func move(p: Vector2) -> bool:
	if not open or not panel().has_point(p):
		return false
	b._set_hover(pick(p))
	return true


func down(p: Vector2) -> bool:
	if not open:
		return false
	if panel().has_point(p):
		b._set_hover(pick(p))
	else:
		shut()
	return true


# ---------------------------------------------------------------- 描く
func _draw() -> void:
	if not open:
		return
	var L = b.look
	var r := panel()
	L.plate(self, r, L.LINE, "mana")
	for t in 2:
		var l := list(t)
		var y := _row_y(t)
		var col: Color = L.C_ALLY if t == 0 else L.C_FOE
		var head := "倒れた味方の駒" if t == 0 else "倒れた敵の駒"
		var w: float = L.U.tsize(L.f_head, head, 16).x + 18.0
		L.col_tag(self, Vector2(r.position.x + 24.0 + w * 0.5, y + 15.0), head, 16, col)
		L.tl(self, L.f_body, Vector2(r.position.x + 24.0 + w + 12.0, y + 15.0), "%d体%s" % [l.size(), "　左はしが、最後に倒れた駒" if l.size() > 1 else ""] if not l.is_empty() else "まだいない", 16, L.BONE_SOFT)
		if t == 1:
			L.dash_line(self, Vector2(r.position.x + 24.0, y + _row_h() + 6.0), Vector2(r.end.x - 24.0, y + _row_h() + 6.0), 3.0, 6.0, 6.0, Color(L.BONE, 0.3))
		var wide := l.size() < 3 or _slot(t, 2, l.size()).x - _slot(t, 1, l.size()).x > _w() * 0.75
		for i in l.size():
			if i > 0 and not wide:
				break
			var c := _slot(t, i, l.size())
			L.tc(self, L.f_body, Vector2(c.x, c.y + _w() * 0.7 + (15.0 if b.ph == null else 18.0)), L.clip_n(String(b.seat_name(int(l[i].seat))), 16, _w()), 16, Color(col, 0.9))
