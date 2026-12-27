extends RefCounted
## 五夜の箱のボットの目（値踏みだけ。決まりと画面には関わらない）。箱の印 FLAGS.bot_eyes がある箱だけで働く。
## ボットは1手先しか試さないので、あとから効いてくるものを、ここで先に数える。
##   眠っている駒は、次の一撃のぶん安い／毎手番・〜たび・攻撃するとき・倒れたときの効果を持つ駒は、そのぶん高い（自分のは残す・敵のは先に倒す）
##   手札は、3枚までは1枚ずつが重く、4枚目からは軽い（手札が少ないときに引く・多いときは出しきる）／王を守る札は、敵の攻撃力のぶん
## 「出したおかげで攻撃できるようになった駒の一撃」は bot.gd の _follow が読む（同じ印）。

const Cards = preload("../cards.gd")

const SLEEP_V := 0.7         # 眠っている駒：攻撃力1点につき
const AURA := {"end": 0.8, "start": 0.55, "attack": 0.45, "die": 0.55}      # 残っていると効いてくる効果（効果の点に掛ける）
const AURA_EACH := 0.6       # 〜たび
const AURA_MAX := 5.0
const HAND_NEAR := 0.6       # 手札3枚目まで：1枚につき、もとの値打ち（bot.gd の HAND_V）に足す
const HAND_FAR := -0.3       # 4枚目から

static var _pool := "?"
static var _on := false
static var _aura: Dictionary = {}     # 札 → 残っていると効いてくるぶん


static func on() -> bool:
	var p := Cards.pool_id()
	if p != _pool:
		_pool = p
		_on = Cards.flag("bot_eyes")
		_aura = {}
	return _on


static func aura(cid: String) -> float:
	if _aura.has(cid):
		return _aura[cid]
	var c := Cards.get_card(cid)
	var v := 0.0
	for k in c:
		if not (c[k] is Array) or (c[k] as Array).is_empty() or not (c[k][0] is Array):
			continue
		var w := float(AURA.get(k, AURA_EACH if String(k).begins_with("each_") else 0.0))
		if w > 0.0:
			v += clampf(Cards._fx_value(c[k]), 0.0, 9.0) * w
	_aura[cid] = minf(v, AURA_MAX)
	return _aura[cid]


func unit_value(_g, u: Dictionary) -> float:
	if not on():
		return 0.0
	var v := aura(String(u.cid))
	if int(u.get("sleep", 0)) > 0:
		v -= SLEEP_V * float(u.atk)
	return v


func team_value(g, team: int) -> float:
	if not on():
		return 0.0
	var v := 0.0
	for seat in [team * 2, team * 2 + 1]:
		var n := 0
		for cid in g.s.seats[seat].hand:
			if not bool(Cards.get_card(String(cid)).token):
				n += 1
		v += HAND_NEAR * float(mini(n, 3)) + HAND_FAR * float(maxi(0, n - 3))
	if g.s.teams[team].has("ward"):
		var hit := 0
		for u in g.board(1 - team):
			if int(u.get("sleep", 0)) <= 0:
				hit += int(u.atk)
		v += clampf(0.5 * float(hit) - 3.0, -1.5, 8.0)      # 3.0 は night.gd の team_value が足している
	return v
