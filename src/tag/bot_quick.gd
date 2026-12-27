extends RefCounted
## 早指し：打てる手を1つずつ試した盤を「目」（bot_eye.gd）で見て、いちばん見込みの高い手を打つ。先読みはしない。
## 1手番 0.01 秒ほど。手番を読む bot_yomi.gd より強い。スマホ・Web の既定。口は bot_max.gd と同じ（begin・step・take・look・keep・forget・busy・rush）。

const Bot = preload("bot.gd")
const Cards = preload("cards.gd")
const Game = preload("game.gd")
const EyeBase = preload("eye_base.gd")
const Charm = preload("charm.gd")
const CHARM_EYE := 0.09          # チャームの値打ち（bot.gd の物差し）を、目の物差しへ直す倍率（bot_max.gd の _look と同じ）

var eye = null
var _a := {}


func _init() -> void:
	eye = EyeBase.all.get(Cards.pool_id())


func best(g, seats: Array, cap: int = -1, hold_link: bool = false) -> Dictionary:
	if bool(g.s.over) or g.s.has("pend"):
		return {}
	var team: int = Game.team_of(int(seats[0]))
	var root = g.clone()
	root.s.rng = 1 + int(g.s.turn_no)
	for i in [team * 2, team * 2 + 1]:      # 山の順は知らない
		root.hide_deck(i)
	var top: float = _look(root, team, true)
	var out := {}
	for seat in seats:
		for a in Bot.actions(root, int(seat), cap):
			if hold_link and String(a.k) == "play" and Cards.has_link(Cards.get_card(String(a.cid))) and not root.linked(int(seat)):
				continue
			var c = root.clone()
			if not Bot.apply(c, a):
				continue
			if c.s.has("pend"):
				Bot.settle(c, false)
			var v := 0.0
			if bool(c.s.over):
				v = 30.0 if int(c.s.winner) == team else (0.0 if int(c.s.winner) < 0 else -30.0)
			else:
				v = _look(c, team, false)
			if v > top:
				top = v
				out = a
	return out


func _look(g, team: int, end: bool) -> float:
	var x := float(eye.value(g, team, end))
	if g.cfg.has("charm"):      # 目はチャームを知らないので、上を向いているチャームのぶんだけ足す
		x += (Charm.team_value(g, team) - Charm.team_value(g, 1 - team)) * CHARM_EYE
	return x


func begin(g, seats: Array, cap: int = -1, hold_link: bool = false) -> void:
	_a = best(g, seats, cap, hold_link)


func step(_ms: float) -> bool:
	return true


func busy() -> bool:
	return false


func take() -> Dictionary:
	return _a


func look(g, seats: Array, cap: int = -1, hold_link: bool = false) -> Dictionary:
	return best(g, seats, cap, hold_link)


func rush() -> void:
	pass


func keep() -> void:
	pass


func forget() -> void:
	pass
