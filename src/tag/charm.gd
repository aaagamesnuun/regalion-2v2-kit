extends RefCounted
## チャーム。形は2つある（部屋のつまみ「チャーム」）。
## ■ 相方チャーム（12-27。いまの既定）：1人に1つ、開封の前に配る（画面ではカプセルガチャ）。組んでいる相方の札だけに、試合の間ずっと効く。使う・裏返すは無い。
##   ・12種類。
##   ・いつも効く6つ（丸腰・籠城・捨て身・双子・天秤・道連れ）：相方の札が、いつでも強い。
##   ・動きの6つ（MOVES。呪文・大物・小兵・中堅・火攻め・こだま）：持ち主が何をしたかで、効いたり効かなかったりする（2人で順番を相談するきっかけ）。
##   ・席ごとの cfg.charm が1つだけの試合（lone）が、この形。数字は MATE_*。
## ■ 2つ持ち。1人が2つ持つ：1つは自分用、1つは相方用。組は FIRST の6つだけ。
##   ・上を向いている1つだけが働く。その間に出した札に「上を向いている間」の力が乗る（出したあとも残る）。
##   ・手番ごとに、チームのどちらか1人だけが「使う」。使うと、その人のチャームがもう1つに切り替わる（同じ物は2手番続けて使えない）。
##   ・使っても何も起きない盤なら、代わりに1枚引く。
## id＝組の名前（plain など）。頭に m_ が付くと相方用（力も効果も、相方の札と駒に効く）。
## 状態：cfg.charm＝席ごとの [自分用, 相方用]／cfg.pairs＝席ごとの、山に2枚ある駒（双子。begin が試合の頭で数える）／s.seats[i].ci＝上を向いている方（0・1）／s.seats[i].turn.charm＝この手番に使った／
##       s.seats[i].turn.sp＝この手番に使った呪文の数／…turn.hits＝駒が攻撃した回数／…turn.fell＝倒れた駒の数／…turn.cut＝次の重い札の値引き
## 数字は下の表だけ。画面の文もここから作る。決まりのエンジン（game.gd）・ボット・山づくり（swap.gd）・画面が、同じ表を読む。

const Cards = preload("cards.gd")

const FIRST := ["plain", "small", "tough", "spell", "heavy", "sharp"]      # はじめの6つ（12-26）
const DECKS := ["plain", "small", "tough", "spell", "heavy", "sharp", "twin", "even", "blood", "mid", "fire", "echo"]
## 並べて見せる順：コストで3つ・数字で3つ・札の種類で6つ
const SHOW := ["small", "mid", "heavy", "tough", "even", "sharp", "plain", "twin", "spell", "echo", "fire", "blood"]
const NAMES := {"plain": "丸腰", "small": "小兵", "tough": "籠城", "spell": "呪文", "heavy": "大物", "sharp": "捨て身",
	"twin": "双子", "even": "天秤", "blood": "道連れ", "mid": "中堅", "fire": "火攻め", "echo": "こだま"}
## 組に入る札の呼び方（文の中で使う）
const GROUP := {"plain": "能力の無い駒", "small": "コスト2以下の駒", "tough": "体力が攻撃力より大きい駒",
	"spell": "呪文", "heavy": "コスト4以上の札", "sharp": "攻撃力が体力より大きい駒",
	"twin": "山に2枚入れた駒", "even": "攻撃力と体力が同じ駒", "blood": "血を払う札", "mid": "コスト3の札",
	"fire": "ダメージと書かれた札", "echo": "「出たとき」か「連携」のある札"}
const LIGHT := 2      # 小兵：このコスト以下
const MID := 3        # 中堅：ちょうどこのコスト
const BIG := 4        # 大物：このコスト以上
## 上を向いている間：駒の組は、出したときの +攻撃力/+体力。札の組は、コストの引き
## 数字は 12-26 に自動対戦で合わせた（前の数字・測り方・比べた案は design/charm/README.md）。変えたら tools/botlab/charm.mjs で測り直す
const UP := {"plain": [3, 2], "small": [2, 1], "tough": [1, 3], "sharp": [3, 1]}
const CUT := {"spell": 1, "heavy": 1}
const CUT_MIN := {"spell": 1, "heavy": 0, "mid": 0}      # コストの引きで、これより下げない（はじめから低い札は、そのまま）
## 使ったときの数字
const USE_SMALL := 1       # 小兵：+n/+n
const USE_SPELL := 1       # 呪文：1つにつき敵の王に n
const USE_CUT := 2         # 大物（相方用）：次の重い札のコスト -n
const USE_THROW := 4       # 大物（自分用）：重い札を1枚捨てて、敵の駒1体に n ダメージ


# ---- 相方チャームの数字（測り方は tools/botlab/charm.mjs の --mode=3。変えたら design/charm/README.md の表も直す）
const MOVES := ["spell", "heavy", "small", "mid", "fire", "echo"]      # 持ち主の動きで変わる6つ
const MATE_UP := {"plain": [3, 2], "tough": [1, 2], "sharp": [3, 1], "twin": [2, 2]}
const MATE_CUT := {"spell": 1, "heavy": 3, "mid": 3}
const MID_NEED := 3        # 中堅：持ち主が、この手番に札を何枚出したら効くか
const MATE_BURN := 4       # 火攻め：札に書かれた、敵へのダメージに足す数
const MATE_BLEED := 2      # 道連れ：払った血の何倍を、敵の王に
const MATE_TIMES := 3      # こだま：「出たとき」と「連携」が起きる回数
const MATE_RUSH := 0       # 天秤：0＝突撃を持つ・1＝出した手番は、敵の駒だけを攻撃できる
const SLAY := 99
const MATE_HIT := SLAY     # 小兵：傷ついた敵の駒を攻撃するときの +攻撃力。SLAY なら「倒す」（足りないぶんだけ足す）
const MATE_CLEAN := 1      # 小兵：そのとき反撃を受けない（0 なら受ける）


## 部屋のつまみ o（room_opts.gd）とパターンから、その卓のチャームの形
static func mode_in(pattern: String, o: Dictionary) -> int:
	var m := int(o.get("charm", -1))
	return m if m >= 0 else default_mode(pattern)


## その形の卓に出てくる組を、見せる順で（題の画面・ガチャの台）
static func shown(m: int) -> Array:
	var all := kinds(m)
	return SHOW.filter(func(d): return all.has(d))


static func deck_of(id: String) -> String:
	return id.trim_prefix("m_")


static func for_mate(id: String) -> bool:
	return id.begins_with("m_")


static func name_of(id: String) -> String:
	return String(NAMES.get(deck_of(id), ""))


## その札が組に入るか。札に書かれた数字で見る（山づくりの印・出したときの力）。
static func fits(id: String, c: Dictionary) -> bool:
	if c.is_empty() or bool(c.token):
		return false
	var unit := String(c.kind) == "m"
	match deck_of(id):
		"plain":
			return unit and String(c.text) == "" and (c.kw as Array).is_empty()
		"small":
			return unit and int(c.cost) <= LIGHT
		"tough":
			return unit and int(c.hp) > int(c.atk)
		"spell":
			return String(c.kind) == "s"
		"heavy":
			return int(c.cost) >= BIG
		"sharp":
			return unit and int(c.atk) > int(c.hp)
		"even":      # もう突撃を持つ駒は、変わらないので入れない
			return unit and int(c.atk) == int(c.hp) and not (c.kw as Array).has("charge")
		"mid":
			return int(c.cost) == MID
		"blood":
			return int(c.get("blood", 0)) > 0
		"fire":
			return burns(c)
		"echo":
			return rings(c)
	return false


## 双子は、札だけでは決まらない（山に同じ札が2枚あるか）。山づくりは swap.gd の suits、試合はこの下の suits で聞く
static func by_deck(id: String) -> bool:
	return deck_of(id) == "twin"


## 試合：席 seat が手札から出す札 c に、チャーム id が効くか
static func suits(g, seat: int, id: String, c: Dictionary) -> bool:
	if not by_deck(id):
		return fits(id, c)
	return not c.is_empty() and String(c.kind) == "m" and (g.cfg.get("pairs", [{}, {}, {}, {}])[seat] as Dictionary).has(Cards.base_of(String(c.id)))


## 札に「3ダメージ」のように、数で書かれているか（「ダメージを受けるたび」と、味方の王が受ける物は入れない）
static func burns(c: Dictionary) -> bool:
	return not nums(String(c.text)).is_empty()


## 「出たとき」か「連携」で何かが起きる札か（血を払うだけの駒は入れない）
static func rings(c: Dictionary) -> bool:
	return (String(c.kind) == "m" and not (c.on as Array).is_empty()) or not (c.get("link", []) as Array).is_empty()


## 場の駒が組に入るか。籠城・捨て身は、いまの数字で見る（傷つくと入る・外れる）。
static func fits_unit(id: String, u: Dictionary) -> bool:
	var c: Dictionary = Cards.get_card(String(u.cid))
	match deck_of(id):
		"plain":
			return String(c.text) == "" and (c.kw as Array).is_empty()
		"small":
			return int(c.cost) <= LIGHT
		"tough":
			return int(u.hp) > int(u.atk)
		"sharp":
			return int(u.atk) > int(u.hp)
	return false


# ---------------------------------------------------------------- 読む
static func on(g) -> bool:
	return g.cfg.has("charm")


## 小兵は「倒す」の形か（MATE_HIT が SLAY）
static func slays() -> bool:
	return MATE_HIT >= SLAY


## 相方チャームの試合か（1人1つ・ずっと効く）
static func lone(g) -> bool:
	var a: Array = g.cfg.get("charm", [])
	return a.size() == 4 and (a[0] as Array).size() == 1


## 相方チャーム：持ち主 owner の id の力が、いま効くか。持ち主の動きで変わる6つ（MOVES。小兵はどの手番でも使える力なので true）のほかは、いつも。
## 敵の手番の間は「次の味方の手番の頭ではどうなるか」で答える（手札のコストを、敵の手番のうちから正しく見せるため）
static func lit(g, owner: int, id: String) -> bool:
	var ours: bool = int(g.s.turn_team) == owner >> 1
	match deck_of(id):
		"spell":
			return not ours or not bool(g.s.seats[owner].played)      # 「連携」のちょうど逆（連携と同じ数え方。コインも1枚と数える）
		"heavy":
			return ours and _did(g, owner, "fell") > 0
		"mid":
			return ours and _did(g, owner, "played") >= MID_NEED
		"fire":
			return ours and _did(g, owner, "hits") > 0
		"echo":
			return ours and _did(g, owner, "sp") > 0
	return true


## 持ち主が、この手番に何回それをしたか（fell 駒が倒れた・played 札を出した・hits 駒が攻撃した・sp 呪文を使った）
static func _did(g, owner: int, what: String) -> int:
	return int((g.s.seats[owner].get("turn", {}) as Dictionary).get(what, 0))


## 相方チャーム：いま引くコスト
static func cut(g, owner: int, d: String) -> int:
	return int(MATE_CUT[d]) if MATE_CUT.has(d) and lit(g, owner, d) else 0


## 中堅が効くまで、持ち主があと何枚出すか（効いていれば 0）
static func need(g, owner: int) -> int:
	return maxi(0, MID_NEED - _did(g, owner, "played")) if int(g.s.turn_team) == owner >> 1 else MID_NEED


## 試合の頭（game.gd の setup）。席ごとに、山に同じ名前で2枚ある駒を数えておく（双子が読む。試合の間は変わらない）
static func begin(g) -> void:
	if not lone(g):
		return
	var out: Array = []
	for i in 4:
		var n := {}
		var two_ := {}
		for cid in g.s.seats[i].deck:
			var b := Cards.base_of(String(cid))
			n[b] = int(n.get(b, 0)) + 1
			if int(n[b]) == 2 and String(Cards.get_card(b).kind) == "m":
				two_[b] = true
		out.append(two_)
	g.cfg["pairs"] = out


## 席 seat の札に効いている相方のチャームが d で、いま効くか。効くなら持ち主の席、効かなければ -1
static func by(g, seat: int, d: String) -> int:
	return seat ^ 1 if lone(g) and deck_of(up(g, seat ^ 1)) == d and lit(g, seat ^ 1, d) else -1


## 火攻め：札に書かれたダメージに足す数（game.gd の "dmg"。敵が受けるときだけ足す）
static func burn(g, seat: int) -> int:
	return MATE_BURN if by(g, seat, "fire") >= 0 else 0


## 火攻めが効いているときの、席 seat の手札の文（出したときの数にする。あとで起きる「倒れたとき」などは、そのまま）
static func burnt(g, seat: int, text: String) -> String:
	var more := burn(g, seat)
	if more == 0 or not text.contains("ダメージ"):
		return text
	var rows: Array = []
	for r in text.split("\n"):
		var row := String(r)
		var h := row.find("：")
		if h < 0 or row.left(h) in ["出たとき", "連携"]:
			for q in nums(row):
				row = row.left(q[0]) + str(int(row.substr(q[0], q[1])) + more) + row.substr(int(q[0]) + int(q[1]))
		rows.append(row)
	return "\n".join(rows)


## 文の中の、敵が受ける「Nダメージ」の数字の場所 [[何字目, 何字], …]。うしろから（書きかえても、前の場所がずれない）
static func nums(t: String) -> Array:
	var out: Array = []
	var i := t.find("ダメージ")
	while i > 0:
		var j := i
		while j > 0 and "0123456789".contains(t.substr(j - 1, 1)):
			j -= 1
		if j < i and not t.left(j).ends_with("味方の王に"):
			out.push_front([j, i - j])
		i = t.find("ダメージ", i + 1)
	return out


## こだま：その札の「出たとき」と「連携」が起きる回数（血を払うのは、何回起きても1回）
static func times(g, seat: int) -> int:
	return MATE_TIMES if by(g, seat, "echo") >= 0 else 1


## こだま：もう1回起きる（game.gd の _play_rest が、2回目からの前に呼ぶ）
static func again(g, seat: int, uid: int) -> void:
	g._reap()      # 1回目で倒れた駒を片づけてから
	g._ev({"t": "charm_again", "seat": seat ^ 1, "id": up(g, seat ^ 1), "uid": uid, "to": seat})


## 天秤（MATE_RUSH が 1 のとき）：出した手番は、王を攻撃できない
static func rushing(g, u: Dictionary) -> bool:
	return MATE_RUSH > 0 and int(u.flags.get("rush_turn", -1)) == int(g.s.turn_no)


## 駒が攻撃した（game.gd の attack）。火攻めが読む
static func attacked(g, owner: int) -> void:
	if lone(g):
		var turn: Dictionary = g.seat_turn(owner)
		turn["hits"] = int(turn.get("hits", 0)) + 1


## 席 seat が血を n 払った。道連れ：敵の王にも、同じ数のダメージ
static func bled(g, seat: int, n: int) -> void:
	var o := by(g, seat, "blood")
	if o >= 0:
		g._ev({"t": "charm_king", "seat": o, "id": up(g, o), "team": 1 - (seat >> 1), "n": n * MATE_BLEED})
		g._run([["dmg", "enemy_king", n * MATE_BLEED]], seat, 0, 0)


## 手番の側の駒が倒れた（game.gd の _reap）。大物が読む
static func fell(g, owner: int) -> void:
	if lone(g) and owner >> 1 == int(g.s.turn_team):
		var turn: Dictionary = g.seat_turn(owner)
		turn["fell"] = int(turn.get("fell", 0)) + 1


## 小兵：駒 u が敵の駒 d を攻撃すると、力が効くか（攻撃が当たる前に聞く）
static func stab(g, u: Dictionary, d: Dictionary) -> bool:
	if not lone(g) or u.is_empty() or d.is_empty() or int(d.hp) >= int(d.max_hp) or not fits_unit("small", u):
		return false
	return now_on(g, int(u.owner)).any(func(w): return deck_of(String(w[1])) == "small")


## 小兵：足される攻撃力
static func hit(g, u: Dictionary, d: Dictionary) -> int:
	if not stab(g, u, d):
		return 0
	return maxi(0, int(d.hp) - int(u.atk)) if slays() else MATE_HIT


## 小兵：反撃を受けないか
static func clean(g, u: Dictionary, d: Dictionary) -> bool:
	return MATE_CLEAN > 0 and stab(g, u, d)


static func two(g, seat: int) -> Array:
	var a: Array = g.cfg.get("charm", [])
	return a[seat] if a.size() == 4 else []


static func side(g, seat: int) -> int:
	return int(g.s.seats[seat].get("ci", 0))


## いま上を向いているチャーム（無ければ ""）
static func up(g, seat: int) -> String:
	var a := two(g, seat)
	return String(a[side(g, seat) % a.size()]) if not a.is_empty() else ""


## 次に上を向くチャーム
static func other(g, seat: int) -> String:
	var a := two(g, seat)
	return String(a[(side(g, seat) + 1) % a.size()]) if a.size() > 1 else ""


## この手番に使った席（まだなら -1）
static func used_by(g, team: int) -> int:
	for i in [team * 2, team * 2 + 1]:
		if bool((g.s.seats[i].get("turn", {}) as Dictionary).get("charm", false)):
			return i
	return -1


## その席が出す札に、いま効いている力 [[持ち主の席, id], …]（自分の自分用と、相方の相方用。上を向いている物だけ）
static func now_on(g, seat: int) -> Array:
	var out: Array = []
	var a := up(g, seat)
	if a != "" and not for_mate(a):
		out.append([seat, a])
	var b := up(g, seat ^ 1)
	if b != "" and for_mate(b):
		out.append([seat ^ 1, b])
	return out


## いま出すときのコスト
static func cost(g, seat: int, c: Dictionary, base: int) -> int:
	if bool(c.token):
		return base
	var n := base
	var turn: Dictionary = g.s.seats[seat].get("turn", {})
	if turn.has("cut") and int(c.cost) >= BIG:
		n -= int(turn.cut)
	var one := lone(g)
	for w in now_on(g, seat):
		var d := deck_of(String(w[1]))
		if (MATE_CUT if one else CUT).has(d) and fits(d, c):
			n = mini(n, maxi(int(CUT_MIN[d]), n - (cut(g, int(w[0]), d) if one else int(CUT[d]))))
	return maxi(0, n)


# ---------------------------------------------------------------- 動かす（game.gd から）
## 手札から出した駒が場に出た直後。上を向いているチャームの力を乗せる。
static func entered(g, seat: int, uid: int, c: Dictionary) -> void:
	var tab := ups(g)
	for w in now_on(g, seat):
		var d := deck_of(String(w[1]))
		if not (tab.has(d) or d == "even") or not suits(g, seat, d, c):
			continue
		g._ev({"t": "charm_up", "seat": int(w[0]), "id": String(w[1]), "uid": uid})
		if tab.has(d):
			g._run([["buff", "picked", int(tab[d][0]), int(tab[d][1])]], seat, 0, uid)
		elif MATE_RUSH == 0:
			g._run([["kw", "picked", "charge"]], seat, 0, uid)
		else:
			var u: Dictionary = g.find_unit(uid)
			u.sick = false
			u.flags["rush_turn"] = int(g.s.turn_no)


## 出した駒に付く +攻撃力/+体力 の表（この試合の形の）
static func ups(g) -> Dictionary:
	return MATE_UP if lone(g) else UP


## 手札から札を出したあとの覚え（呪文の数・値引きを使い切る）。turn＝その席の手番の覚え
static func played(g, seat: int, c: Dictionary) -> void:
	if bool(c.token):
		return
	var turn: Dictionary = g.seat_turn(seat)
	if String(c.kind) == "s":
		turn["sp"] = int(turn.get("sp", 0)) + 1
	if int(c.cost) >= BIG and turn.has("cut"):
		turn.erase("cut")


static func _own(g, who: int) -> Array:
	return (g.board(who >> 1) as Array).filter(func(u): return int(u.owner) == who)


## そのチャームの使い方 [[味方の駒, 敵の駒, 手札の番号], …]。空＝何も起きない盤（代わりに1枚引く）
static func ways(g, seat: int, id: String) -> Array:
	var out: Array = []
	var who := seat ^ 1 if for_mate(id) else seat
	match deck_of(id):
		"small":
			for u in _own(g, who):
				if fits_unit(id, u):
					return [[0, 0, -1]]
		"plain", "tough":
			for u in _own(g, who):
				if fits_unit(id, u):
					out.append([int(u.uid), 0, -1])
		"sharp":
			for u in _own(g, who):
				if fits_unit(id, u):
					for t in g._pick_list(seat, "pick_enemy_unit"):
						out.append([int(u.uid), int(t), -1])
		"spell":
			if int((g.s.seats[who].get("turn", {}) as Dictionary).get("sp", 0)) > 0:
				return [[0, 0, -1]]
		"heavy":
			if who != seat:
				return [[0, 0, -1]]      # 相方の手札は見えないので、いつでも使える
			var hand: Array = g.s.seats[seat].hand
			for hi in hand.size():
				if not fits(id, Cards.get_card(String(hand[hi]))):
					continue
				for t in g._pick_list(seat, "pick_enemy_unit"):
					out.append([0, int(t), int(hi)])
	return out


## その席がいま使える形 [[何番目のチャーム, 味方の駒, 敵の駒, 手札の番号], …]。使えないなら []
static func options(g, seat: int) -> Array:
	if not on(g) or lone(g) or bool(g.s.over) or seat >> 1 != int(g.s.turn_team) or g.s.has("pend") or used_by(g, seat >> 1) >= 0:
		return []
	var id := up(g, seat)
	if id == "":
		return []
	var n := side(g, seat)
	var w := ways(g, seat, id)
	if w.is_empty():
		return [[n, 0, 0, -1]]
	return w.map(func(x): return [n, int(x[0]), int(x[1]), int(x[2])])


## 使う。通らなければ false
static func use(g, seat: int, n: int, uid: int, target: int, hi: int) -> bool:
	if not options(g, seat).any(func(o): return int(o[0]) == n and int(o[1]) == uid and int(o[2]) == target and int(o[3]) == hi):
		return false
	var id := up(g, seat)
	var d := deck_of(id)
	var who := seat ^ 1 if for_mate(id) else seat
	var draw: bool = ways(g, seat, id).is_empty()
	g.seat_turn(seat)["charm"] = true
	var e := {"t": "charm", "seat": seat, "id": id, "n": n, "uid": uid, "target": target, "hi": hi, "draw": draw}
	if hi >= 0:
		e["cid"] = String(g.s.seats[seat].hand[hi])
	g._ev(e)
	if draw:
		g._run([["draw", "me", 1]], seat, 0, 0)
	else:
		match d:
			"small":
				for u in _own(g, who):
					if fits_unit(id, u):
						g._run([["buff", "picked", USE_SMALL, USE_SMALL]], seat, 0, int(u.uid))
			"plain":
				g._run([["ready", "picked"]], seat, 0, uid)
			"tough":
				var tu: Dictionary = g.find_unit(uid)
				g._run([["buff", "picked", int(tu.hp) - int(tu.atk), 0]], seat, 0, uid)
			"sharp":
				var hit := int(g.find_unit(uid).atk)
				g._run([["dmg", "pick_enemy_unit", hit]], seat, 0, target)
				g._run([["destroy", "picked"]], seat, 0, uid)
			"spell":
				g._run([["dmg", "enemy_king", USE_SPELL * int((g.s.seats[who].turn as Dictionary).sp)]], seat, 0, 0)
			"heavy":
				if who != seat:
					g.seat_turn(who)["cut"] = USE_CUT
				else:
					var hand: Array = g.s.seats[seat].hand
					hand.remove_at(hi)
					g._run([["dmg", "pick_enemy_unit", USE_THROW]], seat, 0, target)
	g.s.seats[seat]["ci"] = 1 - side(g, seat)
	g._ev({"t": "charm_flip", "seat": seat, "id": up(g, seat)})
	g._reap()
	g._check_over()
	return true


# ---------------------------------------------------------------- ボットの目安
## 上を向いているチャームの、次の手番からの値打ち。手札にある組の札の数で見る（1手先しか読まないボットが、切り替えの損得を知るため）
static func team_value(g, team: int) -> float:
	if not on(g) or lone(g):      # 相方チャームは裏返らないので、盤の良し悪しに足す物が無い
		return 0.0
	var v := 0.0
	for seat in [team * 2, team * 2 + 1]:
		var id := up(g, seat)
		if id == "":
			continue
		var d := deck_of(id)
		var n := 0
		for cid in g.s.seats[seat ^ 1 if for_mate(id) else seat].hand:
			if fits(d, Cards.get_card(String(cid))):
				n += 1
		var each := float(UP[d][0]) * 1.1 + float(UP[d][1]) * 0.9 if UP.has(d) else 1.6 * float(CUT[d])
		v += each * 0.45 * float(mini(n, 3))
	return v


## 山づくりで、組に合う札1枚につき増える点（札の点と同じ物差し＝勝率のポイント）。
## 12-26 に血盟で7万戦を読むボットに打たせ、自分用と相方用の実測を平均した値（design/consult/1226-charm）。効果の数字を変えたら測り直す
const FIT_POINT := {"plain": 2.9, "small": 1.25, "tough": 1.2, "spell": 1.6, "heavy": 1.8, "sharp": 1.2}


## 相方チャームの同じ点（1.0＝組む相方の試合だけで見た点。山は2戦ぶんなので、swap.gd が半分にして足す）
const MATE_POINT := {"plain": 2.9, "small": 1.7, "tough": 1.9, "spell": 1.7, "heavy": 2.0, "sharp": 2.8, "twin": 2.4, "even": 2.4, "blood": 2.8, "mid": 2.0, "fire": 2.4, "echo": 2.4}


## 部屋のつまみが「パターンのまま」のときの決まり（0＝なし・1＝自分用と相方用を1つずつ・2＝6つから好きな2つ・3＝相方チャーム・4＝相方チャームの、はじめの6種類だけ）
static func default_mode(pattern: String) -> int:
	return MATE if pattern == "charm" else 0      # 「チャームの試作」だけ。血盟そのものは、なし（12-26 試遊で第1弾と第4弾を選び分けるため）


const MATE := 3      # 相方チャーム（1人1つ・12種類）
const MATE6 := 4     # 同じ形で、はじめの6種類だけ（ver0.23.0 までの決まり）


## 相方チャームの形か（つまみの値）
static func mate_mode(m: int) -> bool:
	return m == MATE or m == MATE6


## そのつまみの値で、くじに入っている組
static func kinds(m: int) -> Array:
	return DECKS if m == MATE else FIRST


# ---------------------------------------------------------------- 画面の文
## who＝効く人の呼び名（「あなた」「ボットA」…）。省くと、持ち主から見た「自分」「相方」
static func _who(id: String, who: String) -> String:
	return who if who != "" else ("相方" if for_mate(id) else "自分")


## 駒の組の力の書き方（「+3/+3」「体力+3」「攻撃力+2」）
static func plus(d: String, tab: Dictionary = UP) -> String:
	var a := int(tab[d][0])
	var h := int(tab[d][1])
	return "体力+%d" % h if a == 0 else ("攻撃力+%d" % a if h == 0 else "+%d/+%d" % [a, h])


## 相方チャームの1文。own＝持ち主の呼び名・to＝効く人の呼び名（見ている人から見て「あなた」「相方」。山づくりでは名前）
static func text_mate(id: String, own: String = "あなた", to: String = "相方") -> String:
	var d := deck_of(id)
	match d:
		"spell":
			return "毎手番、%sが札を出すまで、%sの呪文のコスト-%d（下限%d）。" % [own, to, MATE_CUT.spell, CUT_MIN.spell]
		"heavy":
			return "%sの駒が倒れた手番、%sのコスト%d以上の札のコスト-%d。" % [own, to, BIG, MATE_CUT.heavy]
		"small":
			return "%sのコスト%d以下の駒は、傷ついた敵の駒を攻撃すると%s倒す。" % [to, LIGHT, "、反撃を受けずに" if MATE_CLEAN > 0 else ""] if slays() else "%sのコスト%d以下の駒は、傷ついた敵の駒を攻撃するとき攻撃力+%d。" % [to, LIGHT, MATE_HIT]
		"mid":
			return "%sが札を%d枚出した手番、%sのコスト%dの札はコスト%d。" % [own, MID_NEED, to, MID, MID - MATE_CUT.mid]
		"fire":
			return "%sの駒が攻撃した手番、%sの札に書かれたダメージは+%d。" % [own, to, MATE_BURN]
		"echo":
			return "%sが呪文を使った手番、%sの「出たとき」と「連携」は%d回起きる。" % [own, to, MATE_TIMES]
		"even":
			return "%sが出す、%sは%s。" % [to, GROUP[d], "突撃を持つ" if MATE_RUSH == 0 else "、出した手番から敵の駒を攻撃できる"]
		"blood":
			return "%sが血を払うと、敵の王にも%sダメージ。" % [to, "同じ数の" if MATE_BLEED == 1 else "%d倍の" % MATE_BLEED]
	return "%sが出す、%sは%s。" % [to, GROUP[d], plus(d, MATE_UP)] if MATE_UP.has(d) else ""


## 表のとき（上を向いている間）の力
static func text_up(id: String, who: String = "") -> String:
	var d := deck_of(id)
	var w := _who(id, who)
	if UP.has(d):
		return "%sが出す、%sは%s。" % [w, GROUP[d], plus(d)]
	return "%sの%sのコスト-%d%s。" % [w, GROUP[d], CUT[d], "（下限%d）" % CUT_MIN[d] if int(CUT_MIN[d]) > 0 else ""] if CUT.has(d) else ""


## 使ったとき
static func text_use(id: String, who: String = "") -> String:
	var w := _who(id, who)
	match deck_of(id):
		"plain":
			return "%sの能力の無い駒1体が、もう一度攻撃できる。" % w
		"small":
			return "%sのコスト%d以下の駒すべてに+%d/+%d。" % [w, LIGHT, USE_SMALL, USE_SMALL]
		"tough":
			return "%sの、体力が攻撃力より大きい駒1体の攻撃力を、体力と同じにする。" % w
		"spell":
			return "この手番に%sが使った呪文1つにつき、敵の王に%dダメージ。" % [w, USE_SPELL]
		"heavy":
			if for_mate(id):
				return "この手番、%sが次に出すコスト%d以上の札のコスト-%d。" % [w, BIG, USE_CUT]
			return "手札のコスト%d以上の札を1枚捨て、敵の駒1体に%dダメージ。" % [BIG, USE_THROW]
		"sharp":
			return "%sの、攻撃力が体力より大きい駒1体を倒し、敵の駒1体にその攻撃力分のダメージ。" % w
	return ""


## 1行の文（開封の棚・選ぶ板・卓の板）。だれの札に効くかは、そばの小札で言う
static func line_up(id: String) -> String:
	var d := deck_of(id)
	if UP.has(d):
		return "%sは%s" % [GROUP[d], plus(d)]
	return "%sのコスト-%d%s" % [GROUP[d], CUT[d], "（下限%d）" % CUT_MIN[d] if int(CUT_MIN[d]) > 0 else ""] if CUT.has(d) else ""


static func line_use(id: String) -> String:
	match deck_of(id):
		"plain":
			return "能力の無い駒1体が、もう一度攻撃"
		"small":
			return "コスト%d以下の駒すべてに+%d/+%d" % [LIGHT, USE_SMALL, USE_SMALL]
		"tough":
			return "その1体の攻撃力を、体力と同じにする"
		"spell":
			return "この手番の呪文1つにつき、敵の王に%dダメージ" % USE_SPELL
		"heavy":
			if for_mate(id):
				return "この手番、次のコスト%d以上の札のコスト-%d" % [BIG, USE_CUT]
			return "手札のコスト%d以上の札を1枚捨て、敵の駒1体に%dダメージ" % [BIG, USE_THROW]
		"sharp":
			return "その1体を倒し、敵の駒1体にその攻撃力分のダメージ"
	return ""


## 「使うと」を1行に収めた書き方：2つを選ぶ板（全角18字まで）。tight＝スマホの板（15字半まで）
static func line_short(id: String, tight: bool = false) -> String:
	match deck_of(id):
		"tough":
			if tight:
				return "攻撃力を、体力と同じにする"
		"spell":
			var n := "" if USE_SPELL == 1 else "×%d" % USE_SPELL
			return "この手番の呪文数%s、王にダメージ" % n if tight else "この手番の呪文の数%s王にダメージ" % ("だけ" if n == "" else n + "、")
		"heavy":
			if for_mate(id):
				return "この手番、次の大物のコスト-%d" % USE_CUT if tight else "この手番、次のコスト%d以上の札は-%d" % [BIG, USE_CUT]
			return "大物を捨て、敵の駒に%dダメージ" % USE_THROW if tight else "コスト%d以上を捨て、敵の駒に%dダメージ" % [BIG, USE_THROW]
		"sharp":
			return "1体を倒し、攻撃力分を敵の駒に" if tight else "その1体を倒し、攻撃力分を敵の駒に"
	return line_use(id)
