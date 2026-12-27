extends RefCounted
## 総当たりの順位と、試合前の交換。人の番号は試合の席替えにかかわらず 0..3。
## 試合の番号 i と last_win は 0 始まり。

const Cards = preload("cards.gd")

var s: Dictionary = {}


static func pairings(x: int) -> Array:
	var y := 5 - x
	return [{"teams": [[0, 1], [2, 3]]}, {"teams": [[0, x], [1, y]]}, {"teams": [[0, y], [1, x]]}]


## 二番勝負（連戦の型 "two"。設計書 design/formats/niban.md §1・§2）：輪 P0–P1–P2–P3。
## 1戦目 P0・P1 対 P2・P3、2戦目 P0・P3 対 P1・P2（どちらの組も、1戦目の勝者1人＋敗者1人）。
static func pairings_two() -> Array:
	return [{"teams": [[0, 1], [2, 3]]}, {"teams": [[0, 3], [1, 2]]}]


## 連戦の型ごとの組み合わせ（type＝"round"｜"two"）。
static func pairings_of(type: String, x: int) -> Array:
	return pairings_two() if type == "two" else pairings(x)


## 連戦の試合の数。
static func games_of(type: String) -> int:
	return 2 if type == "two" else 3


## 二番勝負の決着の読み方：両方の王が同時に倒れた（winner＜0）ときは、その手番を動かしていなかったチームの勝ち（§2）。
## winner・turn_team は同じ向き（どちらも共通のチームの順か、どちらも画面のチームの順）で渡す。
static func two_winner(winner: int, turn_team: int) -> int:
	return winner if winner >= 0 else 1 - turn_team


## 二番勝負の順位（同点なし）：1位＝勝ち勝ち／2位＝勝ち負け／3位＝負け勝ち／4位＝負け負け。
## results は standings と同じ形（試合ごとの {teams, winner, life}。winner は引き分けを読みかえたあと）。
## 戻り値 [{p, rank, marks（試合ごとの 1 勝ち／0 負け）, now（1戦目だけ終えたときの「1位か2位」｜「3位か4位」）}]（順位の順）。
static func standings_two(results: Array) -> Array:
	var rows: Array = []
	for p in 4:
		var marks: Array = []
		for g in results:
			var w := int(g.winner)
			marks.append(1 if w >= 0 and (g.teams[w] as Array).has(p) else 0)
		var key := 0
		if marks.size() >= 1:
			key = (0 if int(marks[0]) == 1 else 2) + (0 if marks.size() < 2 or int(marks[1]) == 1 else 1)
		rows.append({"p": p, "rank": key + 1, "marks": marks, "now": ("1位か2位" if marks.size() >= 1 and int(marks[0]) == 1 else "3位か4位") if marks.size() == 1 else ""})
	rows.sort_custom(func(a, b): return int(a.rank) < int(b.rank) if int(a.rank) != int(b.rank) else int(a.p) < int(b.p))
	if results.size() == 1:
		# 中間：勝った二人が 1位、負けた二人が 3位（どちらも「か」つき）
		for r in rows:
			r.rank = 1 if int(r.marks[0]) == 1 else 3
	return rows


static func standings(results: Array, rule: String) -> Array:
	var rows: Array = []
	for p in 4:
		rows.append({"p": p, "rank": 1, "wins": 0, "pts": 0, "life": 0, "last_win": -1})
	for i in results.size():
		var game: Dictionary = results[i]
		var w := int(game.winner)
		if w < 0:
			continue
		for p in game.teams[w]:
			var row: Dictionary = rows[int(p)]
			row.wins += 1
			row.pts += i + 1
			row.life += int(game.life[w])
			row.last_win = i
	rows.sort_custom(func(a, b):
		var order := _compare(a, b, rule)
		return order > 0 if order != 0 else int(a.p) < int(b.p))
	for i in range(1, rows.size()):
		rows[i].rank = rows[i - 1].rank if _compare(rows[i - 1], rows[i], rule) == 0 else i + 1
	return rows


static func _compare(a: Dictionary, b: Dictionary, rule: String) -> int:
	if rule != "wins":
		return int(a.pts) - int(b.pts)
	for key in ["wins", "life", "last_win"]:
		var diff := int(a[key]) - int(b[key])
		if diff != 0:
			return diff
	return 0


static func _sole_first(results: Array, rule: String, p: int) -> bool:
	var rows := standings(results, rule)
	return int(rows[0].p) == p and int(rows[1].rank) > 1


static func _team_of(teams: Array, p: int) -> int:
	return 0 if p in teams[0] else 1


static func _outcome(teams: Array, winner: int, life: int) -> Dictionary:
	return {"teams": teams, "winner": winner, "life": [life if winner == 0 else 0, life if winner == 1 else 0]}


## x を省いた場合、第2戦の記録から復元する。第1戦だけなら両方の組み合わせを調べる。
static func can_still_win(results: Array, rule: String, p: int, x: int = -1) -> Dictionary:
	var out := {"possible": false, "need_win": false, "need_life": 0, "clinched": false}
	var n := results.size()
	if n >= 3:
		out.possible = _sole_first(results, rule, p)
		out.clinched = out.possible
		return out
	if n == 0:
		out.possible = true
		return out
	if n == 1:
		var options := [x] if x in [2, 3] else [2, 3]
		var can_without_next_win := false
		out.clinched = true
		for partner in options:
			var games := pairings(partner)
			var next_team := _team_of(games[1].teams, p)
			for w1 in 2:
				for w2 in 2:
					var best := results.duplicate()
					var worst := results.duplicate()
					for i in [1, 2]:
						var w := w1 if i == 1 else w2
						var won := w == _team_of(games[i].teams, p)
						# 自分が勝つ試合のライフを増やしても、同じ試合の相方との差は変わらない。
						best.append(_outcome(games[i].teams, w, 30 if won else 1))
						worst.append(_outcome(games[i].teams, w, 1 if won else 30))
					if _sole_first(best, rule, p):
						out.possible = true
						can_without_next_win = can_without_next_win or w1 != next_team
					out.clinched = bool(out.clinched) and _sole_first(worst, rule, p)
		out.need_win = bool(out.possible) and not can_without_next_win
		return out

	var second: Array = results[1].teams
	var pair: Array = second[_team_of(second, 0)]
	var partner := int(pair[0]) + int(pair[1])
	var final_teams: Array = pairings(partner)[2].teams
	var team := _team_of(final_teams, p)
	var can_without_win := _sole_first(results + [_outcome(final_teams, -1, 0)], rule, p)
	var min_life := 0
	out.clinched = can_without_win
	for life in range(1, 31):
		var if_win := _sole_first(results + [_outcome(final_teams, team, life)], rule, p)
		var if_lose := _sole_first(results + [_outcome(final_teams, 1 - team, life)], rule, p)
		if if_win and min_life == 0:
			min_life = life
		can_without_win = can_without_win or if_lose
		out.clinched = bool(out.clinched) and if_win and if_lose
	out.possible = can_without_win or min_life > 0
	out.need_win = bool(out.possible) and not can_without_win
	if out.need_win and min_life > 1:
		out.need_life = min_life
	return out


# ---------------------------------------------------------------- 試合前の交換
## teams は pairings(x)[i].teams。cfg.i に 0 始まりの試合番号を渡す。
func setup(decks_v: Array, teams: Array, cfg: Dictionary) -> void:
	var n := clampi(int(cfg.get("trade_n", 1)), 0, 3)
	var skip := n == 0 or int(cfg.get("i", 0)) >= 2
	s = {"step": "done" if skip else "offer", "n": n, "cost": clampi(int(cfg.get("trade_cost", 0)), 0, 1),
		"decks": decks_v.duplicate(true), "teams": teams.duplicate(true),
		"offers": [null, null, null, null], "agree": [null, null, null, null],
		"results": [false, false] if skip else [null, null]}


func step() -> String:
	return String(s.get("step", ""))


## 自分の伏せ札を読む。未提出は null、辞退は []。
func offer_of(p: int) -> Variant:
	var offer = s.offers[p]
	return null if offer == null else offer.duplicate()


func seen_by(p: int) -> Array:
	if step() == "offer" or step() == "":
		return []
	var other = offer_of(_partner(p))
	return [] if other == null else other


## 未決着は null、決着後は成立したかどうか。
func result(team: int) -> Variant:
	return s.results[team]


func decks() -> Array:
	return s.decks.duplicate(true)


func finished() -> bool:
	return step() == "done"


func digest() -> String:
	return JSON.stringify(s).md5_text().substr(0, 8)


func extra_over(team: int) -> Dictionary:
	return {"first_mana_cut": 1} if result(team) == true and int(s.cost) == 1 else {}


func _partner(p: int) -> int:
	var team: Array = s.teams[_team_of(s.teams, p)]
	return int(team[1]) if int(team[0]) == p else int(team[0])


func apply(a: Dictionary) -> bool:
	var p := int(a.get("p", -1))
	if p < 0 or p >= 4 or s.is_empty():
		return false
	match a.get("k"):
		"offer":
			var cards = a.get("cards")
			return cards is Array and _offer(p, cards)
		"agree":
			var on = a.get("on")
			return on is bool and _agree(p, on)
	return false


func _offer(p: int, cards: Array) -> bool:
	if step() != "offer" or s.offers[p] != null or (not cards.is_empty() and cards.size() != int(s.n)):
		return false
	var mine: Array = s.decks[p]
	var chosen: Array = []
	for cid in cards:
		if not (cid is String) or cid not in mine or cid in chosen:
			return false
		chosen.append(cid)
	chosen.sort()
	s.offers[p] = chosen
	if null not in s.offers:
		for t in 2:
			var pair: Array = s.teams[t]
			if s.offers[pair[0]].is_empty() or s.offers[pair[1]].is_empty():
				s.results[t] = false
		s.step = "reveal" if null in s.results else "done"
	return true


func _can_agree(p: int) -> bool:
	return step() in ["reveal", "agree"] and s.agree[p] == null \
		and result(_team_of(s.teams, p)) == null


func _agree(p: int, on: bool) -> bool:
	if not _can_agree(p):
		return false
	s.step = "agree"
	s.agree[p] = on
	var mate := _partner(p)
	if s.agree[mate] != null:
		var success: bool = on and bool(s.agree[mate])
		s.results[_team_of(s.teams, p)] = success
		if success:
			_swap_offers(p, mate)
	if null not in s.results:
		s.step = "done"
	return true


func _swap_offers(a: int, b: int) -> void:
	# 各山の元の位置で入れ替える。先に見つけた交換札が後の検索に影響しないようにする。
	for p in [mini(a, b), maxi(a, b)]:
		var before: Array = s.decks[p]
		var after := before.duplicate()
		var other: Array = s.offers[_partner(p)]
		for i in int(s.n):
			after[before.find(s.offers[p][i])] = other[i]
		s.decks[p] = after


static func _rate_sum(cards: Array) -> int:
	var total := 0
	for cid in cards:
		total += _rate(cid)
	return total


static func _rate(cid: String) -> int:
	return roundi(Cards.rate(cid) * 1000000.0)


func bot_action(p: int, human: Array) -> Dictionary:
	if p < 0 or p >= 4 or bool(human[p]):
		return {}
	if step() == "offer" and s.offers[p] == null:
		var cards: Array = s.decks[p].duplicate()
		cards.sort_custom(func(a, b):
			var ra := _rate(a)
			var rb := _rate(b)
			return ra < rb if ra != rb else a < b)
		return {"k": "offer", "p": p, "cards": cards.slice(0, int(s.n))}
	if _can_agree(p):
		return {"k": "agree", "p": p, "on": _rate_sum(seen_by(p)) >= _rate_sum(offer_of(p))}
	return {}
