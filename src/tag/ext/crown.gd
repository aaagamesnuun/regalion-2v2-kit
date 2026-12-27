extends RefCounted
## 王冠（五夜の箱 b「月夜の王冠」。設計書 design/sets/README.md §5）。
##   始めは誰も持っていない（g.s.crown が無い）。敵の王に駒でダメージを与えた人が取る（攻撃・貫通。二人のあいだでも最後に当てた人へ移る）。
##   b の箱（FLAGS.crown_open）は最初から取り合える。ほかの箱（e）は、だれかが札の効果で王冠を得てから動き出す（それまでは殴っても取れない）。
##   持ち主は、味方の手番の終わりに1枚引く（"crownup" のあとは g.s.crown_draw 枚）。戴冠＝味方のどちらかが持っている。
##   "each_crown"（味方が王冠を取るたび）・"each_uncrown"（敵が〜）は、チームの外から来たときだけ（二人のあいだの受け渡しでは起きない）。
##   取った駒があれば「その駒」（picked）。
## 状態：g.s.crown＝席（無ければキーごと無い）、g.s.crown_draw＝引く枚数（増えたときだけ）。王冠を使わない箱では何もしない。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const HOLD_V := 3.2      # 王冠1つの値打ち（ボット。毎手番1枚）


func trig_defs() -> Dictionary:
	return {
		"crowned": {"name": "戴冠", "desc": "味方のどちらかが王冠を持っていれば起きる。", "mark": "冠"},
		"usurp": {"name": "敵が王冠を持っていれば", "tab": "敵に王冠", "desc": "敵のどちらかが王冠を持っていれば起きる。", "mark": "奪"},
	}


func words() -> Dictionary:
	return {"ops": ["crown", "crownup", "judge"], "fx": ["each_crown", "each_uncrown"], "fx_rate": 1.0}


static func holder(g) -> int:
	return int(g.s.get("crown", -1))


## 王冠がもう卓にあるか（b の箱は最初から。ほかの箱は、だれかが得てから）。
static func in_play(g) -> bool:
	return holder(g) >= 0 or (Cards.flag("crown_open") and Cards.uses("crown"))


## そのチームが王冠を持っているか。
static func has_crown(g, team: int) -> bool:
	var h := holder(g)
	return h >= 0 and F.team_of(h) == team


func cond(g, name: String, seat: int, _c: Dictionary, _ctx: Dictionary) -> int:
	match name:
		"crowned":
			return 1 if has_crown(g, F.team_of(seat)) else 0
		"usurp":
			return 1 if has_crown(g, 1 - F.team_of(seat)) else 0
	return -1


func face_damaged(g, src: Dictionary, team: int, n: int) -> void:
	if n <= 0 or src.is_empty() or not in_play(g):
		return
	var seat := int(src.owner)
	if F.team_of(seat) != team:
		take(g, seat, int(src.uid))


## seat が王冠を取る。uid＝取った駒（効果で得たなら 0）。
static func take(g, seat: int, uid: int = 0) -> void:
	var was := holder(g)
	if was == seat:
		return
	var t := F.team_of(seat)
	g.s["crown"] = seat
	g._ev({"t": "crown", "seat": seat, "from": was, "uid": uid})
	if was >= 0 and F.team_of(was) == t:
		return
	# 取り合いが続くのを止める（「敵が王冠を取るたび、王冠を得る」が両方にあるとき）
	var depth := int(g.tmp.get("crown_depth", 0))
	if depth >= 4:
		return
	g.tmp["crown_depth"] = depth + 1
	F.team(g, t, "each_crown", uid)
	F.team(g, 1 - t, "each_uncrown", uid)
	g.tmp["crown_depth"] = depth


func turn_end(g, team: int) -> void:
	if not has_crown(g, team):
		return
	var h := holder(g)
	g._ev({"t": "kwfx", "seat": h, "kw": "crown", "text": "王冠で引く"})
	for _k in int(g.s.get("crown_draw", 1)):
		g._draw(h, false)


func op(g, o: Array, seat: int, _self_uid: int, picked: int) -> bool:
	match String(o[0]):
		"crown":
			var who := seat
			if String(o[1]) == "mate":
				who = seat ^ 1
			elif String(o[1]) == "picked":
				var u: Dictionary = g.find_unit(picked)
				if u.is_empty():
					return true
				who = int(u.owner)
			take(g, who)
			return true
		"crownup":
			g.s["crown_draw"] = maxi(int(o[2]), int(g.s.get("crown_draw", 1)))
			g._ev({"t": "kwfx", "seat": seat, "kw": "crown", "text": "王冠で%d枚引く" % int(o[2])})
			return true
		"judge":
			# 王冠を持っていないチームの駒をすべて倒す（誰も持っていなければ、両方）
			var list: Array = []
			for t in 2:
				if not has_crown(g, t):
					list.append_array(F.uids(F.alive(g, t)))
			list.sort()
			for x in list:
				var u2: Dictionary = g.find_unit(int(x))
				if not u2.is_empty():
					g._hit_unit(u2, maxi(1, int(u2.hp)), {}, true)
			return true
	return false


func team_value(g, team: int) -> float:
	return HOLD_V * (0.4 + 0.6 * float(g.s.get("crown_draw", 1))) if has_crown(g, team) else 0.0


func op_value(o: Array) -> float:
	match String(o[0]):
		"crown":
			return 2.6
		"crownup":
			return 2.0
		"judge":
			return 9.0
	return 0.0


# ---------------------------------------------------------------- 画面の手がかり（表示だけ）
func attack_note(g, u: Dictionary, target: int, legal: bool) -> Dictionary:
	if not legal or not in_play(g):
		return {}
	var seat := int(u.owner)
	if target < 0 and holder(g) != seat:
		return {"text": "王冠を取る", "style": "good"}
	return {}


func mate_say(g, seat: int, next: Dictionary) -> String:
	if not in_play(g):
		return ""
	var t := F.team_of(seat)
	if String(next.get("k", "")) == "atk" and int(next.get("target", 0)) < 0 and not has_crown(g, t):
		return "王冠、こっちで取る。"
	if has_crown(g, 1 - t):
		return "王冠を取り返そう。王に一発通して。"
	return ""
