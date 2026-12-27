extends RefCounted
## 配置の数字。構成は本線と同じ：相手は上に横一列（名札の下にユニット）、自分は下（ユニットの列 → 手札）。
## 画面の大きさ sz は論理の大きさ（基準 1920×1080。縦長の窓では縦が伸びる）。

const RATIO := 1.4
const OPP_W := 132.0
const MY_W := 168.0
const HAND_W := 196.0
const SHOW_W := 330.0
const TRAP_W := 92.0
const OPP_TRAP_W := 46.0
const PLATE := Vector2(432, 92)
const MARGIN := 28.0
const ZGAP := 18.0


## 相手の席（自分の次の人から時計回りに、左から右へ）。
static func opp_order(n: int, me: int) -> Array:
	var out: Array = []
	for i in range(1, n):
		out.append((me + i) % n)
	return out


static func zone(sz: Vector2, n: int, k: int) -> Rect2:
	var m := maxi(1, n - 1)
	var zw := (sz.x - MARGIN * 2.0 - ZGAP * (m - 1)) / m
	return Rect2(MARGIN + k * (zw + ZGAP), 12.0, zw, 326.0)


static func opp_plate(sz: Vector2, n: int, k: int) -> Vector2:
	var z := zone(sz, n, k)
	return Vector2(z.position.x + z.size.x * 0.5, 64.0)


static func opp_units_y(_sz: Vector2) -> float:
	return 234.0     # 名札と列の間を少し空ける（名札の下に出る札・説明が詰まらないように）


static func my_units_y(sz: Vector2) -> float:
	return sz.y - 468.0


## 手札の中心。札の下の辺（名前の帯）が画面の下で切れないように、下に 40px ほど空ける。
static func hand_y(sz: Vector2) -> float:
	return sz.y - 176.0


static func my_plate(sz: Vector2) -> Rect2:
	return Rect2(30.0, sz.y - 150.0, 344.0, 120.0)     # 低い名札


static func end_btn(sz: Vector2) -> Rect2:
	return Rect2(sz.x - 330.0, sz.y - 176.0, 296.0, 122.0)


static func log_rect(sz: Vector2) -> Rect2:
	return Rect2(sz.x - 338.0, 366.0, 308.0, sz.y - 366.0 - 204.0)


static func deck_pos(sz: Vector2) -> Vector2:
	return Vector2(62.0, sz.y - 226.0)     # 低くした名札の上の空き（左端）。手札の左の札と重ならない


static func guide_pos(sz: Vector2) -> Vector2:
	return Vector2(sz.x * 0.5, (338.0 + my_units_y(sz) - MY_W * RATIO * 0.5) * 0.5)


## 攻撃されたときの問いかけの箱（攻撃してきたユニットは左に止まるので、箱は右に寄せる）。
static func prompt_rect(sz: Vector2) -> Rect2:
	return Rect2(sz.x * 0.5 - 96.0, guide_pos(sz).y - 54.0, 660.0, 108.0)


static func switcher_rect(sz: Vector2) -> Rect2:
	return Rect2(30.0, 372.0, 216.0, 214.0)


## 横一列の置き場。戻り値 {"pos": [Vector2…], "scale": float}。
static func row(center: Vector2, count: int, pitch: float, avail: float) -> Dictionary:
	var out := {"pos": [], "scale": 1.0}
	if count <= 0:
		return out
	var p := pitch
	if count > 1 and p * count > avail:
		p = avail / count
		out.scale = clampf(p / pitch, 0.6, 1.0)
	for i in count:
		(out.pos as Array).append(center + Vector2((i - (count - 1) * 0.5) * p, 0))
	return out


static func opp_row(sz: Vector2, n: int, k: int, count: int) -> Dictionary:
	var z := zone(sz, n, k)
	return row(Vector2(z.position.x + z.size.x * 0.5, opp_units_y(sz)), count, OPP_W + 18.0, z.size.x - 4.0)


static func my_row(sz: Vector2, count: int) -> Dictionary:
	return row(Vector2(sz.x * 0.5, my_units_y(sz)), count, MY_W + 30.0, sz.x - 760.0)


static func opp_trap(sz: Vector2, n: int, k: int, i: int) -> Vector2:
	var z := zone(sz, n, k)
	return Vector2(z.end.x - 34.0 - i * 30.0, 62.0)


static func my_trap(sz: Vector2, i: int) -> Vector2:
	return Vector2(118.0 + i * 78.0, my_units_y(sz) + 30.0)


## 手札の札の間隔（pitch＝いちばん広いときの間隔、span＝両端の札の中心どうしの幅の上限）。
static func hand_spacing(count: int, pitch: float = 152.0, span: float = 800.0) -> float:
	return minf(pitch, span / maxf(1.0, count - 1.0))


## 手札の置き場。hover は触れている札の番号（無ければ -1）。戻り値 [{"pos", "rot"}…]
## pitch・span は間隔（hand_spacing）、push は触れた札のとなりを左右へ寄せる幅。見た目が M で変えられる（battle._hand_slots）。
static func hand(sz: Vector2, count: int, hover: int, lowered: float = 0.0, pitch: float = 152.0, span: float = 800.0, push: float = 26.0) -> Array:
	var out: Array = []
	if count <= 0:
		return out
	var spacing := hand_spacing(count, pitch, span)
	var total := spacing * (count - 1)
	for i in count:
		var t := i - (count - 1) * 0.5
		var x := sz.x * 0.5 - total * 0.5 + i * spacing
		var y := hand_y(sz) + t * t * 1.5 + lowered
		var rot := t * 0.032
		if hover >= 0 and i != hover:
			var d := i - hover
			x += signf(d) * push / (absf(d) * 0.75 + 0.25)
			# 端の札は外へ出さない（となりの山札・名札・ボタンに掛からないように。内側の札が詰まる）
			x = clampf(x, sz.x * 0.5 - total * 0.5, sz.x * 0.5 + total * 0.5)
		out.append({"pos": Vector2(x, y), "rot": rot})
	return out
