extends "res://src/tag/game.gd"
## 書きとめつきの試合。ルールは1つも変えない：山の上から引いた札・出した札・手番の終わりの体力を、横で控えるだけ。
## ボットの写し（clone）は log_on が false なので、何も控えない。

var lots: Array = []      # 山の上から引いた札 [手番, 席, 札, 手札がいっぱいで燃えた=1]。手番 0 は最初の手札
var casts: Array = []     # 出した札 [手番, 席, 札]
var lifes: Array = []     # 手番の終わりの両王 [チーム0, チーム1]（最後の手番のぶんは core.gd が足す）


func life_now() -> Array:
	return [int(s.teams[0].life), int(s.teams[1].life)]


func _draw(seat: int, quiet: bool) -> void:
	if log_on:
		var st: Dictionary = s.seats[seat]
		var deck: Array = st.deck
		if not deck.is_empty():
			lots.append([int(s.turn_no), seat, String(deck[deck.size() - 1]), 1 if (st.hand as Array).size() >= int(cfg.hand_max) else 0])
	super(seat, quiet)


func _start_turn(team: int) -> void:
	if log_on and int(s.turn_no) > 0:
		lifes.append(life_now())
	super(team)


func play(seat: int, hi: int, target: int = 0, opts = null) -> bool:
	if not log_on:
		return super(seat, hi, target, opts)
	var hand: Array = s.seats[seat].hand
	var cid := String(hand[hi]) if hi >= 0 and hi < hand.size() else ""
	var at := int(s.turn_no)
	var ok: bool = super(seat, hi, target, opts)
	if ok and cid != "":
		casts.append([at, seat, cid])
	return ok
