extends Node2D
## 直前の数手の欄：だれが・何を・だれに、を小さな札の絵と矢印と数字で5行まで残す（いちばん新しい行が、いつも下の同じ所）。
## 卓（battle＝src/tag/table.gd）の右の列に置く。字の記録のかわり。行の中身は feed(e) が出来事から組む。
## 小さな札に触れると、左の見本札が出る（卓が pick で聞く）。LAB「直前の数手の欄」で切れる。
##
## 行＝{id, kind: play｜atk｜fx｜note, seat, team, cid, uid, src_n（出どころが受けたダメージ）, src_dead, tags: [[字, 色の名前]], items: […], turn, text}
## 対象＝{kind: unit｜king, uid, cid, team, n（体力・ライフの増減）, da, dh（強化）, chip（得た言葉の印）, mark（戻・眠 など1字）, dead}

const CardActor = preload("card_actor.gd")
const MAX := 5
const CharmView = preload("res://src/tag/charm_view.gd")
const ROW_H := 64.0
const NOTE_H := 28.0
const MINI_W := 42.0
const MORE_W := 26.0      # 載せきれなかった対象の数「他N」の幅
const WHO := ["自分", "相方", "敵A", "敵B"]

var battle
var rect := Rect2()          # 置き場（卓の座標。下の辺にそろえて積む）
var rows: Array = []
var cur = null               # いま足している行（次の行動が始まるまで、結果をここへ足す）
var turn_n := 0
var box: Node2D              # 小さな札を入れる層
var top: Node2D              # 札の上に描く層（数字・×）
var _minis: Dictionary = {}  # "行|場所" → 札
var _serial := 0


func setup(b) -> void:
	battle = b
	box = Node2D.new()
	add_child(box)
	top = Node2D.new()
	add_child(top)
	top.draw.connect(_draw_top)


func reset() -> void:
	rows.clear()
	cur = null
	turn_n = 0
	for k in _minis:
		if is_instance_valid(_minis[k]):
			if battle.hover == _minis[k]:
				battle.hover = null
			_minis[k].queue_free()
	_minis.clear()
	queue_redraw()
	top.queue_redraw()


func set_rect(r: Rect2) -> void:
	if r != rect:
		rect = r
		_relayout()


## p（卓の座標）にある小さな札。無ければ null。
func pick(p: Vector2):
	if not visible:
		return null
	p /= scale
	for k in _minis:
		var a = _minis[k]
		if is_instance_valid(a) and a.visible and a.hit(p):
			return a
	return null


## この欄の小さな札か。
func owns(a) -> bool:
	return _minis.values().has(a)


## 字だけの行（総当たりの何戦目か、など）。
func note(text: String) -> void:
	_push({"kind": "note", "seat": -1, "team": 0, "cid": "", "uid": 0, "text": text})
	cur = null
	_relayout()


# ---------------------------------------------------------------- 出来事から行を組む
func feed(e: Dictionary) -> void:
	var t := String(e.get("t", ""))
	match t:
		"turn":
			cur = null
			turn_n += 1
			return
		"end", "over":
			cur = null
			return
		"play":
			cur = _push({"kind": "play", "seat": int(e.seat), "team": _team(int(e.seat)), "cid": String(e.cid), "uid": 0})
			if int(e.get("target", 0)) != 0:
				_item(int(e.target))
		"charm":      # チャームを使った（捨てた札があれば、その札も）
			cur = _push({"kind": "charm", "seat": int(e.seat), "team": _team(int(e.seat)), "cid": String(e.get("cid", "")), "uid": 0, "charm": String(e.id)})
		"attack":
			var a = battle.units.get(int(e.uid))
			var ok: bool = a != null and is_instance_valid(a)
			var seat: int = int(a.pid) if ok else int(e.get("seat", 0))
			cur = _push({"kind": "atk", "seat": seat, "team": _team(seat), "cid": String(a.cid) if ok else "", "uid": int(e.uid)})
			_item(int(e.target))
		"trigger":
			var uid := int(e.get("uid", 0))
			if cur != null and uid > 0 and int(cur.uid) == uid:
				return      # 攻撃するときの効果：攻撃の行に続ける
			cur = _push({"kind": "fx", "seat": int(e.seat), "team": _team(int(e.seat)), "cid": String(e.cid), "uid": uid})
		"summon":
			if cur == null:
				return
			if String(cur.kind) == "play" and int(cur.uid) == 0 and (cur.items as Array).is_empty() and _same_card(String(cur.cid), String(e.cid)):
				cur["uid"] = int(e.uid)      # 出した駒そのもの
				return
			_item(int(e.uid), String(e.cid), int(e.team))
		"dmg":
			if cur == null:
				return
			if int(cur.uid) == int(e.uid):
				cur["src_n"] = int(cur.src_n) - int(e.n)
			else:
				var it := _item(int(e.uid))
				it["n"] = int(it.n) - int(e.n)
		"face":
			var tired: bool = String(e.get("why", "")) == "fatigue"
			if cur == null or tired:
				# 山切れ：だれの行動でもない
				cur = _push({"kind": "fx", "seat": -1, "team": int(e.team), "cid": "", "uid": 0, "text": "山切れ" if tired else ""})
			var k := _item(-1 - int(e.team))
			k["n"] = int(k.n) - int(e.n)
			if tired:
				cur = null
		"heal":
			if cur == null:
				return
			var k2 := _item(-1 - int(e.team))
			k2["n"] = int(k2.n) + int(e.n)
		"buff":
			if cur == null:
				return
			var it2 := _own(int(e.uid))
			it2["da"] = int(it2.get("da", 0)) + int(e.da)
			it2["dh"] = int(it2.get("dh", 0)) + int(e.dh)
		"kw":
			if cur == null:
				return
			_own(int(e.uid))["chip"] = String(battle.kw_mark_of(String(e.kw)))
		"sleep":
			if cur == null:
				return
			_own(int(e.uid))["mark"] = "眠"
		"bounce":
			if cur == null:
				return
			_own(int(e.uid), String(e.get("cid", "")))["mark"] = "戻"
		"die":
			if cur == null:
				return
			if int(cur.uid) == int(e.uid):
				cur["src_dead"] = true
			else:
				_item(int(e.uid))["dead"] = true
		"link":
			if cur != null:
				_tag(String(battle.Cards.trig_name("link")), "act")
		"kwfx":
			if cur != null and String(e.get("text", "")) != "":
				_tag(String(e.text), "act" if (battle.Cards.pool_trigs() as Array).has(String(e.get("kw", ""))) else "bone")
		"mana":
			if cur != null:
				_tag("ゴールド%+d" % int(e.n), "mana")
		"draw", "gain":
			if cur != null and String(cur.kind) != "atk":
				cur["drawn"] = int(cur.get("drawn", 0)) + 1
		"offer", "take", "morph", "strip":
			if cur == null:
				return
			_own(int(e.uid))["mark"] = {"offer": "捧", "take": "奪", "morph": "変", "strip": "消"}[t]
		"ride":
			if cur == null:
				return
			var it3 := _item(int(e.uid))
			it3["da"] = int(it3.get("da", 0)) + int(e.da)
			it3["dh"] = int(it3.get("dh", 0)) + int(e.dh)
		"crown":
			if cur != null:
				_tag("王冠", "atk")
		"dice":
			if cur != null:
				_tag("目 %d" % int(e.sum), "atk")
		_:
			return
	_relayout()


func _team(seat: int) -> int:
	return 0 if seat < 2 else 1


func _same_card(a: String, b: String) -> bool:
	return a == b


func _push(row: Dictionary) -> Dictionary:
	_serial += 1
	row["id"] = _serial
	row["turn"] = turn_n
	row["src_n"] = 0
	row["src_dead"] = false
	row["tags"] = []
	row["items"] = []
	rows.append(row)
	while rows.size() > (4 if battle.get("charm_view") != null and battle.charm_view.on() else MAX):
		rows.pop_front()
	return row


func _tag(text: String, col: String) -> void:
	var tags: Array = cur.tags
	for x in tags:
		if String(x[0]) == text:
			return
	if tags.size() < 2:
		tags.append([text, col])


## いまの行の対象（target＝駒の uid、王は -1 味方・-2 敵）。無ければ足す。
func _item(target: int, cid: String = "", team: int = -1) -> Dictionary:
	var items: Array = cur.items
	if target < 0:
		for it in items:
			if String(it.kind) == "king" and int(it.team) == -1 - target:
				return it
		var k := {"kind": "king", "uid": 0, "cid": "", "team": -1 - target, "n": 0, "dead": false}
		items.append(k)
		return k
	for it in items:
		if String(it.kind) == "unit" and int(it.uid) == target:
			return it
	var a = battle.units.get(target)
	if a != null and is_instance_valid(a):
		if cid == "":
			cid = String(a.cid)
		if team < 0 and a.has_meta("team"):
			team = int(a.get_meta("team"))
	var u := {"kind": "unit", "uid": target, "cid": cid, "team": maxi(0, team), "n": 0, "dead": false}
	items.append(u)
	return u


## 強化・言葉など：出どころの駒そのものへの効果は、行の頭の札に付ける。
func _own(uid: int, cid: String = "") -> Dictionary:
	if int(cur.uid) == uid and uid > 0:
		if not cur.has("self"):
			cur["self"] = {"kind": "self", "n": 0}
		return cur["self"]
	return _item(uid, cid)


# ---------------------------------------------------------------- 並べる
func _mini(key: String, cid: String, team: int):
	var a = _minis.get(key)
	if a == null or not is_instance_valid(a):
		a = CardActor.new()
		a.setup(battle, cid, "mini", MINI_W)
		a.set_meta("team", team)
		a.art_play = false
		box.add_child(a)
		_minis[key] = a
	return a


func _relayout() -> void:
	if battle == null:
		return
	var used := {}
	var y := rect.end.y
	for ri in range(rows.size() - 1, -1, -1):
		var row: Dictionary = rows[ri]
		var is_note: bool = String(row.kind) == "note"
		var h := NOTE_H if is_note else ROW_H
		y -= h
		row["y"] = y
		row["old"] = ri < rows.size() - 2
		row["top"] = []        # 札の上に描くもの
		row["base"] = []       # 札の下に描くもの
		if is_note:
			continue
		var cy := roundf(y + h * 0.5)
		var x := rect.position.x + 50.0
		var x_end := rect.end.x
		var old: bool = row.old
		# 出どころ
		if row.has("charm"):
			(row.base as Array).append({"k": "charm", "pos": Vector2(x + 24.0, cy), "id": String(row.charm)})
			x += 48.0 + 6.0
		if String(row.cid) != "":
			var m = _mini("%d|s" % int(row.id), String(row.cid), int(row.team))
			m.position = Vector2(x + MINI_W * 0.5, cy)
			m.set_dim(0.5 if old else 0.0)
			used["%d|s" % int(row.id)] = true
			if int(row.src_n) != 0:
				(row.top as Array).append({"k": "num", "pos": Vector2(x + MINI_W * 0.5, cy + 20.0), "n": int(row.src_n), "c": 2.0})
			if bool(row.src_dead):
				(row.top as Array).append({"k": "x", "pos": Vector2(x + MINI_W * 0.5, cy)})
			x += MINI_W + 5.0
			if row.has("self"):
				x = _plates(row, row["self"], x, cy)
		elif String(row.get("text", "")) != "":
			(row.base as Array).append({"k": "text", "pos": Vector2(x, cy), "text": String(row.text)})
			x += String(row.text).length() * 16.0 + 8.0
		# 起きた条件・働いた言葉
		for tg in row.tags:
			var tw := String(tg[0]).length() * 16.0 + 12.0
			if x + tw > x_end:
				break
			(row.base as Array).append({"k": "tag", "pos": Vector2(x + tw * 0.5, cy), "text": String(tg[0]), "col": String(tg[1])})
			x += tw + 5.0
		if int(row.get("drawn", 0)) > 0 and x + 46.0 <= x_end:
			(row.base as Array).append({"k": "drawn", "pos": Vector2(x, cy), "n": int(row.drawn)})
			x += 46.0
		# 矢印と対象
		var items: Array = row.items
		if not items.is_empty() and x + 24.0 + MINI_W <= x_end:
			(row.base as Array).append({"k": "arrow", "pos": Vector2(x, cy), "atk": String(row.kind) == "atk"})
			x += 24.0
			var shown := 0
			for ii in items.size():
				var it: Dictionary = items[ii]
				var need := MINI_W + _plates_w(it) + 5.0
				# 載せきれない分があるときは、「他N」を置く場所を先に空けておく（12-27：前の札の数字に重なって「か2」と読めていた）
				var room := MORE_W if shown > 0 and shown + 1 < items.size() else 0.0
				if x + need + room > x_end + 4.0 or shown >= 2:
					break
				var key := "%d|%d" % [int(row.id), ii]
				if String(it.kind) == "king":
					(row.base as Array).append({"k": "king", "pos": Vector2(x + MINI_W * 0.5, cy), "team": int(it.team)})
				elif String(it.cid) != "":
					var m2 = _mini(key, String(it.cid), int(it.team))
					m2.position = Vector2(x + MINI_W * 0.5, cy)
					m2.set_dim(0.5 if (old or bool(it.dead)) else 0.0)
					used[key] = true
				if bool(it.dead):
					(row.top as Array).append({"k": "x", "pos": Vector2(x + MINI_W * 0.5, cy)})
				x += MINI_W + 3.0
				x = _plates(row, it, x, cy) + 3.0
				shown += 1
			if shown < items.size():
				(row.base as Array).append({"k": "more", "pos": Vector2(minf(x, x_end - MORE_W), cy), "n": items.size() - shown})
	for k in _minis.keys():
		if not used.has(k):
			if is_instance_valid(_minis[k]):
				if battle.hover == _minis[k]:
					battle._set_hover(null)
				_minis[k].queue_free()
			_minis.erase(k)
	queue_redraw()
	top.queue_redraw()


func _plates_w(it: Dictionary) -> float:
	var w := 0.0
	if int(it.get("n", 0)) != 0:
		w = maxf(w, _num_w(int(it.n), 3.0))
	if int(it.get("da", 0)) != 0 or int(it.get("dh", 0)) != 0:
		w = maxf(w, maxf(_num_w(int(it.get("da", 0)), 2.0), _num_w(int(it.get("dh", 0)), 2.0)))
	if String(it.get("chip", "")) != "" or String(it.get("mark", "")) != "":
		w = maxf(w, 24.0)
	return w


func _num_w(n: int, c: float) -> float:
	var k := ("%+d" % n).length()
	return k * 5.0 * c + (k - 1) * c + c * 2.0


## 対象の右どなりに、数字などの小さな板を縦に積む。戻り値は次の x。
func _plates(row: Dictionary, it: Dictionary, x: float, cy: float) -> float:
	var list: Array = []
	if int(it.get("n", 0)) != 0:
		list.append({"k": "num", "n": int(it.n), "c": 3.0, "h": 27.0})
	if int(it.get("da", 0)) != 0:
		list.append({"k": "num", "n": int(it.da), "c": 2.0, "h": 18.0, "col": "atk"})
	if int(it.get("dh", 0)) != 0:
		list.append({"k": "num", "n": int(it.dh), "c": 2.0, "h": 18.0, "col": "hp"})
	if String(it.get("chip", "")) != "":
		list.append({"k": "chip", "text": String(it.chip), "h": 22.0})
	if String(it.get("mark", "")) != "":
		list.append({"k": "mark", "text": String(it.mark), "h": 22.0})
	if list.is_empty():
		return x
	while list.size() > 2:
		list.pop_back()
	var tot := 0.0
	for d in list:
		tot += float(d.h) + 3.0
	tot -= 3.0
	var yy := cy - tot * 0.5
	var w := _plates_w(it)
	for d in list:
		d["pos"] = Vector2(roundf(x + w * 0.5), roundf(yy + float(d.h) * 0.5))
		(row.top as Array).append(d)
		yy += float(d.h) + 3.0
	return x + w


# ---------------------------------------------------------------- 描く
func _col(name: String) -> Color:
	var L = battle.look
	match name:
		"act":
			return L.C_ACT
		"mana":
			return L.mana_col("share") if L.has_method("mana_col") else L.C_MANA      # この欄に出るのは共有マナの増減だけ
		"atk":
			return L.C_ATK
		"hp":
			return L.C_HP
	return L.BONE


func _draw() -> void:
	if battle == null or battle.look == null or rows.is_empty():
		return
	var L = battle.look
	for ri in rows.size():
		var row: Dictionary = rows[ri]
		if not row.has("y"):
			continue
		var y: float = row.y
		var old: bool = row.old
		# 手番が替わった境目に、細い点線
		if ri > 0 and int(rows[ri - 1].turn) != int(row.turn):
			L.dash_line(self, Vector2(rect.position.x, y - 1.0), Vector2(rect.end.x, y - 1.0), 2.0, 4.0, 6.0, L.BONE_SOFT)
		if String(row.kind) == "note":
			L.tl(self, L.f_body, Vector2(rect.position.x, y + NOTE_H * 0.5), L.clip16(String(row.text), rect.size.x), 16, L.BONE_SOFT)
			continue
		var cy := roundf(y + ROW_H * 0.5)
		var side: Color = L.C_ALLY if int(row.team) == 0 else L.C_FOE
		var who := String(WHO[int(row.seat)]) if int(row.seat) >= 0 and int(row.seat) < 4 else ("味方" if int(row.team) == 0 else "敵")
		var wr: Rect2 = L.col_tag(self, Vector2(rect.position.x + 22.0, cy), who, 16, Color(side, 0.55) if old else side, 2.0)
		if old:
			L.stair_frame(self, wr, 2.0, 1, side)
		for d in row.base:
			var p: Vector2 = d.pos
			match String(d.k):
				"text":
					L.tl(self, L.f_body, p, String(d.text), 16, L.BONE_SOFT if old else L.BONE)
				"charm":
					CharmView.pic(L, self, String(d.id), p, 48, 1.0, Color(1, 1, 1, 0.55) if old else Color.WHITE)
				"tag":
					var tcol: Color = _col(String(d.col))
					if old:
						var tw := String(d.text).length() * 16.0 + 12.0
						var tr := Rect2(L.snap(p - Vector2(tw, 22.0) * 0.5, 1.0), Vector2(tw, 22.0))
						L.stair_frame(self, tr, 2.0, 1, tcol)
						L.tc(self, L.f_head, tr.get_center(), String(d.text), 16, tcol)
					else:
						L.col_tag(self, p, String(d.text), 16, tcol, 2.0)
				"drawn":
					# 札を引いた：小さな裏の札と枚数
					var br := Rect2(p + Vector2(2.0, -11.0), Vector2(15.0, 22.0))
					L.stair(self, br, 2.0, 1, L.INK)
					L.stair_frame(self, br, 2.0, 1, L.BONE_SOFT if old else L.BONE)
					L.pnum(self, p + Vector2(32.0, 0), "+%d" % int(d.n), 2.0, L.BONE_SOFT if old else L.BONE)
				"arrow":
					var ac: Color = L.C_ATK if bool(d.atk) else L.BONE
					if old:
						ac = Color(ac, 0.6)
					var th := 4.0 if bool(d.atk) else 2.0
					draw_rect(Rect2(p.x + 2.0, cy - th * 0.5, 10.0, th), ac)
					for i in 4:
						draw_rect(Rect2(p.x + 12.0 + i * 2.0, cy - 7.0 + i * 2.0, 2.0, 14.0 - i * 4.0), ac)
				"king":
					var kr := Rect2(L.snap(p - Vector2(21.0, 21.0), 1.0), Vector2(42.0, 42.0))
					var kc: Color = L.C_ALLY if int(d.team) == 0 else L.C_FOE
					L.stair(self, kr, 3.0, 1, L.INK)
					L.stair_frame(self, kr, 3.0, 1, Color(kc, 0.6) if old else kc)
					L._crown_pix(self, kr.get_center(), 2.0, 0.6 if old else 1.0, false, true)
				"more":
					# 載せきれなかった対象の数（「+4」だと点数に見えるので、字で）
					L.tl(self, L.f_body, p + Vector2(0, 0), "他%d" % int(d.n), 16, L.BONE_SOFT)


func _draw_top() -> void:
	if battle == null or battle.look == null:
		return
	var L = battle.look
	for row in rows:
		if not row.has("top"):
			continue
		var old: bool = row.old
		for d in row.top:
			var p: Vector2 = d.pos
			match String(d.k):
				"num":
					var c := float(d.c)
					var n := int(d.n)
					var txt := "%+d" % n
					var ns: Vector2 = L.pnum_size(txt, c)
					var pr := Rect2(L.snap(p - ns * 0.5 - Vector2(c, c), 1.0), ns + Vector2(c * 2.0, c * 2.0))
					var kind := String(d.get("col", "hp"))
					var plate: Color = L.C_ATK if kind == "atk" else L.C_HP
					L.stair(top, pr.grow(2.0), 2.0, 1, L.INK2)
					if n < 0 or kind == "atk":
						L.stair(top, pr, 2.0, 1, Color(plate, 0.7) if old else plate)
						L.pnum(top, pr.get_center(), txt, c, L.INK2 if kind == "atk" else L.BONE)
					else:
						# 回復・体力の強化：骨色の板に赤い数字
						L.stair(top, pr, 2.0, 1, L.BONE_SOFT if old else L.BONE)
						L.pnum(top, pr.get_center(), txt, c, L.C_HP)
				"chip":
					var cr := Rect2(L.snap(p - Vector2(11.0, 11.0), 1.0), Vector2(22.0, 22.0))
					L.stair(top, cr.grow(2.0), 2.0, 1, L.INK2)
					L.stair(top, cr, 2.0, 1, L.BONE_SOFT if old else L.BONE)
					L.tc(top, L.f_head, cr.get_center(), String(d.text), 16, L.INK)
				"mark":
					var mr := Rect2(L.snap(p - Vector2(11.0, 11.0), 1.0), Vector2(22.0, 22.0))
					L.stair(top, mr.grow(2.0), 2.0, 1, L.INK2)
					L.stair(top, mr, 2.0, 2, L.INK)
					L.stair_frame(top, mr, 2.0, 2, L.BONE_SOFT if old else L.BONE)
					L.tc(top, L.f_head, mr.get_center(), String(d.text), 16, L.BONE_SOFT if old else L.BONE)
				"x":
					# 倒れた：赤い×
					for i in range(-4, 5):
						for sg in [-1.0, 1.0]:
							var q := p + Vector2(i * 4.0, i * 4.0 * sg)
							top.draw_rect(Rect2(q - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), L.INK2)
					for i in range(-4, 5):
						for sg in [-1.0, 1.0]:
							var q2 := p + Vector2(i * 4.0, i * 4.0 * sg)
							top.draw_rect(Rect2(q2 - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), L.C_HP)
