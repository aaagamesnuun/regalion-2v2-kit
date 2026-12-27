extends RefCounted
## 血盟で払う血と、「味方が血を払うたび」の効果。

const F = preload("_fire.gd")
const Cards = preload("../cards.gd")
const MAX_ATTACKS := 3


func pool_word() -> String:
	return "_blood"


func words() -> Dictionary:
	return {"ops": ["pay_blood"], "targets": ["pick_enemy_take"],
		"fx": ["each_blood"], "fx_rate": 1.4}


func op(g, o: Array, seat: int, _self_uid: int, _picked: int) -> bool:
	if String(o[0]) != "pay_blood":
		return false
	var n := int(o[2])
	var team := F.team_of(seat)
	var king: Dictionary = g.s.teams[team]
	king.life = int(king.life) - n
	g._ev({"t": "pay", "team": team, "seat": seat, "n": n, "life": int(king.life)})
	F.team(g, team, "each_blood")
	g._reap()
	return true


func can_attack(_g, u: Dictionary) -> bool:
	return int(u.attacks) < MAX_ATTACKS


func pick_list(g, pick: String, seat: int):
	if pick != "pick_enemy_take":
		return null
	var team := F.team_of(seat)
	return [] if (g.board(team) as Array).size() >= int(g.cfg.board_max) else g._pick_list(seat, "pick_enemy_unit")


func targets(g, who: String, seat: int, self_uid: int, picked: int):
	if who != "pick_enemy_take":
		return null
	return g._targets("pick_enemy_unit", seat, self_uid, picked)


func card_rate(c: Dictionary) -> float:
	return -0.85 * float(c.get("blood", 0))


## 味方の王が追い詰められるほど、血の支払いを重く見る。すぐに回復できる札を持っていれば少し緩める。
static func play_value(g, after, seat: int, card: Dictionary) -> float:
	var blood := int(card.get("blood", 0))
	if blood == 0 or bool(after.s.over):
		return 0.0
	var team := F.team_of(seat)
	var king: Dictionary = after.s.teams[team]
	var life := int(king.life)
	var danger := 0
	if not king.has("phoenix") and not (after.board(team) as Array).any(func(u): return (u.kw as Array).has("guard")):
		for foe in after.board(1 - team):
			if int(foe.sleep) == 0:
				danger += int(foe.atk)
	var recovery := false
	for player in [seat, seat ^ 1]:
		for cid in after.s.seats[player].hand:
			var c := Cards.get_card(String(cid))
			if int(c.cost) <= int(after.mana_for(player)) and ((c.kw as Array).has("drain") or (c.on as Array).any(func(o): return String(o[0]) == "heal")):
				recovery = true
				break
	var risk := 0.35 + 0.13 * float(maxi(0, 12 - life))
	if recovery:
		risk *= 0.5
	if life <= danger and danger < int(g.s.teams[team].life):
		return -100.0
	return -float(blood) * risk


## 王の立て直しは、今にも倒れそうなときほど優先する。
func team_value(g, team: int) -> float:
	var king: Dictionary = g.s.teams[team]
	return 0.0 if not king.has("phoenix") else clampf((15.0 - float(king.life)) * 0.8, -8.0, 5.0)
