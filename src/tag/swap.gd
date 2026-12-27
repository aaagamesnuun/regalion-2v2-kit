extends "build.gd"
## 交換シールド（二番勝負の山づくり。設計書 design/formats/niban.md v1.1 §3〜§8）。画面なしで動く・決定的（乱数は種から。時計は使わない）。
## build.gd を継ぐ（乱数・箔・並べ方・開封の出来事の形を共有する。画面の開封 build_view.gd の S1 がそのまま読める）。
## 席は「共通の席」0..3（＝人の番号。二番勝負の輪 P0–P1–P2–P3）。
##   左どなり＝1戦目の相方 left_of(p)＝p^1／右どなり＝2戦目の相方 right_of(p)＝3-p／向かい＝2戦とも敵 p^2。
## 札は現物ごとの通し番号 uid（s.cards の添え字。§4【1.1】）で指す。同じ名前・箔のあり／なしを取り違えない。
##   s.cards[uid] = {cid, own（持ち主の席）, at（"deck" 山｜"hand" 手元｜"show" 見せ札｜"box" 箱）, to（箱の相手の席。箱でなければ -1）,
##                   got（交換でもらった札＝もう人に渡せない）, slot（見せ札・箱の中の位置。持ち主が動かさないかぎり詰めない）}
## 置き場＝だれに見えるか（§5）：山・手元＝自分だけ／見せ札＝自分＋両どなり／箱＝自分＋その相手。向かいには1枚も見えない。
## 流れ：phase "open"（開封。全員共通で最大 240 秒）→ "trade"（交換と山づくり。時計つき。残り 60 秒で交換を締め切る）。
## 行動（共通の席で書く。オンラインは行動だけを流す）：
##   {k:"open",seat[,all]}・{k:"move",seat,uid,to[,with]}（to＝deck|hand|show|box。box は with＝相手の席）
##   {k:"want",seat,uid,on}（両どなりの見せ札に「欲しい」の印）・{k:"agree",seat,with,on[,v]}（v＝箱の版。古い版の合意は捨てる）
##   {k:"ready",seat,on}（山がちょうど 20 枚のときだけ。押すと自分の箱は閉じる）・{k:"auto",seat[,show]}（おまかせで山を組む）
##   {k:"clock",seat,left}（残りの秒。親の画面が時々流す）・{k:"bot_trade",seat,with,give,take}（ボットどうしの1対1）
##   {k:"say",seat,to,text}（ボットのひとこと「足りない」）
##   {k:"color",seat,c,on}（使う色に入れる／外す。外すと、その色の札は山から手元へ戻る）
##   {k:"charm",seat,id,on[,say]}（開けたチャームから選ぶ／外す）
## 山の色（cfg.colors。0＝決まりなし・design/formats/colors.md）：s.seats[p].cols＝使う色（自分だけの物。画面はほかの人に見せない）、
##   s.seats[p].cap＝その人が使える色の数（ふつう colors。2色＋無色で 20 枚に届かない開封の人だけ 1 つ多い）。
## チャーム（cfg.charm。0＝なし・1＝自分用と相方用を1つずつ・2＝6つから好きな2つ・3＝相方チャーム・4＝相方チャームのはじめの6種類。charm.gd）：
##   1・2：パックに1つずつ入っている（札の枠は使わない）。1人の6パックに6つの組が1つずつ、どれか3つが自分用、のこり3つが相方用。
##   s.seats[p].charms＝開けた物、s.seats[p].pick＝選んだ2つ（"" はまだ）。選んだ物は両どなりに見える。人に渡せない。「できた」までは選び直せる。
##   3（相方チャーム・いまの既定）：開封の前に、1人に1つ（画面ではカプセルガチャ）。4人とも見える。選ぶ・替えるは無い。pick＝["m_組"] の1つだけ。
##     交換の上限は、つまみで決めなければ無し（あげるだけも可）。自分のチャームに合う札は、自分では強くならず、両どなりが欲しがる。
## 終わり：finished(human)＝全員「できた」（ボットは人が全員押したあと）か、時間切れ。
## 組み直し（retune）：2戦目の前に、自分の札だけで山を組み直す（交換・見せ札・箱は使えない）。setup_retune。

const OWN := ["deck", "hand", "show", "box"]
const BOT_SHOW := 6            # ボットの見せ札：山に入らなかった札を点の高い順にここまで
const BOT_PAIR_TRADES := 2     # ボットどうしの交換：各ペアここまで
const BOT_GIVE_DECK := 5       # ボットどうしの交換で、出す候補に入れる山の札（点の低いほうから）
const NONE_V := -1000000        # 組めない色の組の点
const BOT_CURVE_W := 12        # 山の点＝札の点（百分位）の合計 − コストの形のずれ × これ（§8【1.1】）
const CLOCK_EVERY := 15        # 親の画面が残りの秒を流す間（秒）
const OPEN_SECS := 240         # 開封の時間（全員共通・最大。1パックずつ自分でめくるので 45 → 240 秒。12-26）。ひとり用は無制限（table.gd の _build_tick）
const CUT_SECS := 60           # 交換の締め切り：残りこの秒で「交換はここまで」（§6【1.1】）
const NAME_MAX := 2            # 山に入る同じ名前の札（箔のあり／なしは同じ名前）
const Colors = preload("colors.gd")
const Charm = preload("charm.gd")
const BOT_REPICK := 2          # ボットが、人のとなりに合わせて相方用のチャームを選び直す回数の上限
const TRADE_MAX := 3           # 片隣から受け取れる札の合計（部屋のつまみ trade_cap。0＝無制限）
const BOT_MATE_TRADES := 5     # 相方チャームの卓：ボットどうしの交換は、各ペアここまで（上限の無い卓なので多め）
const BOT_WANT := 8            # 相方チャームの卓のボット：山の点がこれ以上よくなる人の見せ札に「欲しい」を付ける
const BOT_WANTS := 2           # 同じく、1人の見せ札に付ける「欲しい」の数

var _pct := {}                 # 札の点（箱の中の百分位）の控え


static func left_of(p: int) -> int:
	return p ^ 1


static func right_of(p: int) -> int:
	return 3 - p


static func is_neighbor(a: int, b: int) -> bool:
	return a != b and (b == left_of(a) or b == right_of(a))


## ペアの鍵（若い席が先）。
static func pair_key(a: int, b: int) -> String:
	return "%d-%d" % [mini(a, b), maxi(a, b)]


## setup(sd, "swap", over)：over に pack_mode（"each"｜"slot"）・secs（時間。0＝なし）・trade_max・bot_trade（ボットどうしの交換）・taba_foil。
func setup(seed_v: int, mode_v: String, over: Dictionary = {}) -> void:
	cfg = CFG.duplicate()
	for k in over:
		cfg[k] = over[k]
	if Cards.uncolored():
		cfg.colors = 0
	var pd: Dictionary = Cards.pack_def(String(cfg.get("pack_mode", "each")), color_base())
	cfg["sealed_packs"] = int(pd.packs)
	cfg["pack"] = int(pd.size)
	s = {"mode": "swap", "rng": maxi(1, seed_v), "phase": "open", "seats": [], "cards": [],
		"agree": {}, "boxv": {}, "recv": {}, "want": {}, "bt": {}, "said": {}, "trades": 0,
		"secs": int(cfg.get("secs", 0)), "left": int(cfg.get("secs", 0)), "open_left": OPEN_SECS,
		"timeup": false, "cut": false, "retune": false, "bt_first": 0}
	for _i in 4:
		s.seats.append({"packs": [], "ready": false, "dirty": true, "cols": [], "cap": 0})
	for k in [pair_key(0, 1), pair_key(2, 3), pair_key(0, 3), pair_key(1, 2)]:
		s.agree[k] = [false, false]
		s.boxv[k] = 0
		s.bt[k] = 0
	var sides: Array = Cards.sides().duplicate()
	if not sides.is_empty():
		_shuffle(sides)      # 夜は席ごとに1つずつ。だから、左どなりと右どなりは必ずちがう夜
	for p in 4:
		if not sides.is_empty():
			s.seats[p]["side"] = String(sides[p].id)
		s.seats[p].packs = _draw_packs(pd, {}, sides[p] if not sides.is_empty() else {})
		var got: Array = []
		for pk in s.seats[p].packs:
			got.append_array(pk.cards)
		s.seats[p].cap = _need_cap(got)
	s.bt_first = _rand(2)
	if charm_mode() > 0:
		_deal_charms()      # 札のくじを引き終わってから（同じ種なら、チャームがあっても無くても同じ札が出る）


## チャームをパックに1つずつ入れる：1人に6つの組が1つずつ。どれか3つが自分用、のこりが相方用。
func _deal_charms() -> void:
	if is_mate():
		_deal_mate()
		return
	for p in 4:
		var ids: Array = Charm.FIRST.duplicate()
		_shuffle(ids)
		var mate: Array = [false, false, false, true, true, true]
		_shuffle(mate)
		var packs: Array = s.seats[p].packs
		for i in packs.size():
			packs[i]["charm"] = ("m_" if bool(mate[i % 6]) else "") + String(ids[i % 6])
		s.seats[p]["charms"] = []
		s.seats[p]["pick"] = ["", ""]


## 相方チャーム：12種類（つまみで、はじめの6種類）のうち4つを、くじで1人に1つずつ。いつも効く物から2つ、持ち主の動きで変わる物から2つ。
## 1戦目の相方どうしが同じ側になる（どちらの側かもくじ）＝だれの山にも、片方の相方からいつも効く力・もう片方から動きで変わる力が来る（1人が同じ晩に両方をくらべられる）。
func _deal_mate() -> void:
	var all := Charm.kinds(charm_mode())
	var still: Array = all.filter(func(d): return not Charm.MOVES.has(d))
	var moves: Array = all.filter(func(d): return Charm.MOVES.has(d))
	_shuffle(still)
	_shuffle(moves)
	var side := _rand(2)
	for p in 4:
		var id := "m_" + String((still if p >> 1 == side else moves)[p & 1])
		s.seats[p]["charms"] = [id]
		s.seats[p]["pick"] = [id]


## 2戦目の前の組み直し：前の山づくりの終わりの札（own と at）から始める。交換は無し。開封も無し。
func setup_retune(seed_v: int, prev_cards: Array, secs_v: int, over: Dictionary = {}) -> void:
	setup(seed_v, "swap", over)
	for p in 4:
		s.seats[p].packs = []
		s.seats[p].dirty = false
		if charm_mode() > 0:      # チャームは1戦目のまま（組み直せるのは山だけ）
			s.seats[p]["pick"] = (over.get("picks", [["", ""], ["", ""], ["", ""], ["", ""]])[p] as Array).duplicate()
			s.seats[p]["charms"] = (s.seats[p].pick as Array).duplicate()
	s.cards = []
	for c in prev_cards:
		s.cards.append({"cid": String(c.cid), "own": int(c.own), "at": "deck" if String(c.at) == "deck" else "hand", "to": -1,
			"got": bool(c.get("got", false)), "slot": -1})
	for p in 4:
		# 使う色は、前の山の色から。色を多く使えた人は、そのまま（前の山がそのまま合格するように）
		s.seats[p].cols = Cards.colors_in(deck(p)) if color_base() > 0 else []
		s.seats[p].cap = maxi(_need_cap(cids_of(uids(p))), (s.seats[p].cols as Array).size())
	s.retune = true
	s.phase = "trade"
	s.secs = secs_v
	s.left = secs_v


func trade_max() -> int:
	return int(cfg.get("trade_max", 0 if is_mate() else TRADE_MAX))


# ---------------------------------------------------------------- チャーム（charm.gd）
func charm_mode() -> int:
	return int(cfg.get("charm", 0))


## 相方チャームの卓か（1人1つ・組む相方の札だけに効く）
func is_mate() -> bool:
	return Charm.mate_mode(charm_mode())


## 席 p のチャーム（相方チャームの卓だけ。ほかの卓は ""）
func mate_charm(p: int) -> String:
	return String(pick_of(p)[0]) if is_mate() else ""


## その席の山に入ったとき、札 cid が強くなる相方の向き [左と組む試合, 右と組む試合]（相方チャームの卓だけ）。mine＝その席がもう持っている札か
func fits_mates(cid: String, seat: int, mine: bool = true) -> Array:
	if not is_mate() or seat < 0:
		return [false, false]
	return [suits(mate_charm(left_of(seat)), cid, seat, mine), suits(mate_charm(right_of(seat)), cid, seat, mine)]


## 札 cid が席 seat の山に入ると、チャーム id で強くなるか。双子だけは札の面では決まらない：同じ駒が2枚そろうか（mine＝その札をもう持っているか）
func suits(id: String, cid: String, seat: int, mine: bool = true) -> bool:
	var c: Dictionary = Cards.get_card(cid)
	if not Charm.by_deck(id):
		return Charm.fits(id, c)
	return not c.is_empty() and String(c.kind) == "m" and _have(seat, cid) >= (2 if mine else 1)


## 席の持ち札に、その名前の札が何枚あるか
func _have(seat: int, cid: String) -> int:
	var b := Cards.base_of(cid)
	var n := 0
	for c in s.cards:
		n += int(int(c.own) == seat and Cards.base_of(String(c.cid)) == b)
	return n


## 札の束 cids のうち、チャーム id で強くなる枚数
func fit_n(id: String, cids: Array) -> int:
	if not Charm.by_deck(id):
		return cids.filter(func(x): return Charm.fits(id, Cards.get_card(String(x)))).size()
	var names := cids.map(func(x): return Cards.base_of(String(x)))
	return names.filter(func(b): return names.count(b) > 1 and String(Cards.get_card(b).kind) == "m").size()


## 開けたチャーム（パックを開けた順）
func charms_of(seat: int) -> Array:
	return s.seats[seat].get("charms", [])


## 選んだ2つ。1つずつの決まりでは [自分用, 相方用]。まだの所は ""
func pick_of(seat: int) -> Array:
	return s.seats[seat].get("pick", ["", ""])


func charm_ok(seat: int) -> bool:
	return charm_mode() <= 0 or not pick_of(seat).has("")


## 選んだとき、どこに入るか（1つずつの決まりでは、自分用＝0・相方用＝1。好きな2つなら、空いている所。無ければ -1）
func _pick_slot(seat: int, id: String) -> int:
	return int(Charm.for_mate(id)) if charm_mode() == 1 else pick_of(seat).find("")


func can_charm(seat: int, id: String, on: bool = true) -> bool:
	if charm_mode() <= 0 or is_mate() or bool(s.timeup) or bool(s.retune) or not charms_of(seat).has(id) or pick_of(seat).has(id) == on:
		return false
	return not on or _pick_slot(seat, id) >= 0


func _set_charm(seat: int, id: String, on: bool, say: String = "") -> bool:
	if not can_charm(seat, id, on):
		return false
	var now: Array = s.seats[seat].pick
	if on:
		now[_pick_slot(seat, id)] = id
	else:
		now[now.find(id)] = ""
	s.seats[seat].dirty = true
	if Charm.for_mate(id) or charm_mode() == 2:      # 相方用が変わると、両どなりの札の値打ちも変わる
		for nb in [left_of(seat), right_of(seat)]:
			s.seats[nb].dirty = true
	if is_ready(seat):
		s.seats[seat].ready = false
		_ev({"t": "ready", "seat": seat, "on": false})
	var e := {"t": "charm", "seat": seat, "id": id, "on": on}
	if say != "":
		e["say"] = say
	_ev(e)
	return true


## 4人が選んだチャーム [[自分用, 相方用] ×4]（共通の席の順）。チャームの無い卓は []
func charms() -> Array:
	return range(4).map(func(p): return pick_of(p).duplicate()) if charm_mode() > 0 else []


## その席の山に入る札へ効くチャーム [[組, 重み], …]：自分の自分用は2戦とも、となりの相方用は組む1戦だけ
func _charms_on(seat: int) -> Array:
	var out: Array = []
	if charm_mode() <= 0:
		return out
	for id in pick_of(seat):
		if String(id) != "" and not Charm.for_mate(String(id)):
			out.append([String(id), 1.0])
	for nb in [left_of(seat), right_of(seat)]:
		for id in pick_of(nb):
			if Charm.for_mate(String(id)):
				out.append([Charm.deck_of(String(id)), 0.5])
	return out


## その席から見た札の点（百分位）。チャームに合う札は、合うぶんを足してから並べ直した順位。
## two＝同じ駒が2枚そろうか（双子だけが読む。-1 なら、その席の持ち札として数える）
func worth(cid: String, seat: int, two: int = -1) -> int:
	if seat < 0 or charm_mode() <= 0:
		return pct(cid)
	var add := 0.0
	var c: Dictionary = Cards.get_card(cid)
	for w in _charms_on(seat):
		var id := String(w[0])
		if Charm.fits(id, c) if not Charm.by_deck(id) else (suits(id, cid, seat) if two < 0 else two > 0 and String(c.kind) == "m"):
			add += float((Charm.MATE_POINT if is_mate() else Charm.FIT_POINT)[w[0]]) * float(w[1])
	return pct(cid) if add <= 0.0 else _rank(rate_i(cid) + int(roundf(add * 100.0)))


## その席の山に、双子が効く試合があるか
func _twins_at(seat: int) -> bool:
	return is_mate() and seat >= 0 and (Charm.by_deck(mate_charm(left_of(seat))) or Charm.by_deck(mate_charm(right_of(seat))))


## 開けた中で、いちばん良いチャーム（無ければ ""）。
##   自分用：それで組める山がいちばん良くなる物。
##   相方用：両どなりの自分用と同じ組の物 → 自分の山に入らない札に、合う札が多い物（＝渡せる札が多い）
func best_charm(seat: int, mate: bool) -> String:
	var now: Array = s.seats[seat].pick
	var best := ""
	var best_v := -1.0e9
	var cids := cids_of(uids(seat))
	var spare := cids.duplicate()
	if mate:
		var cap := color_cap(seat)
		var ch: Array = _best_colored(cids, cap, [], seat).get("ch", []) if cap > 0 else build_best(cids, [], seat)
		for i in ch:
			spare[int(i)] = ""
	for id in charms_of(seat):
		if Charm.for_mate(String(id)) != mate:
			continue
		var v := 0.0
		if mate:
			for nb in [left_of(seat), right_of(seat)]:
				if pick_of(nb).has(Charm.deck_of(String(id))):
					v += 10.0
			var n := spare.filter(func(cid): return String(cid) != "" and Charm.fits(String(id), Cards.get_card(String(cid)))).size()
			v += float(mini(n, 6)) * float(Charm.FIT_POINT[Charm.deck_of(String(id))])
		else:
			var was: String = now[0]
			now[0] = String(id)
			v = float(best_val(cids, [], color_cap(seat), seat))
			now[0] = was
		if v > best_v:
			best_v = v
			best = String(id)
	return best


## ボット（と自動の席）が次に選ぶチャーム。{} なら、いまのままでよい
func _charm_action(seat: int, human: Array) -> Dictionary:
	if charm_mode() <= 0 or is_mate() or bool(s.retune) or packs_left(seat) > 0:
		return {}
	var now := pick_of(seat)
	for k in 2:
		if String(now[k]) == "":
			var id := best_charm(seat, k == 1)
			return {} if id == "" or not can_charm(seat, id) else {"k": "charm", "seat": seat, "id": id, "on": true}
	# 人のとなりが自分用を決めたあと：合わせられる相方用を持っていれば、選び直す（声を掛け合うかわり）
	if charm_mode() != 1 or bool(s.cut) or is_ready(seat) or int(s.seats[seat].get("repick", 0)) >= BOT_REPICK:
		return {}
	for nb in [left_of(seat), right_of(seat)]:
		var want := "m_" + String(pick_of(nb)[0])
		if bool(human[nb]) and want != "m_" and charms_of(seat).has(want) and String(now[1]) != want:
			var keep := false      # いまの相方用が、もう片方のとなりに合っているなら替えない
			for o in [left_of(seat), right_of(seat)]:
				keep = keep or String(now[1]) == "m_" + String(pick_of(o)[0])
			if not keep:
				return {"k": "charm", "seat": seat, "id": want, "on": true, "say": "%sでいくなら、相方用を%sに替える" % [Charm.name_of(want), Charm.name_of(want)]}
	return {}


# ---------------------------------------------------------------- 読む
func mode() -> String:
	return "swap"


## "open"（開封）｜"trade"（交換と山づくり）｜"cut"（交換の締め切りのあと。山を直すだけ）｜"retune"（組み直し）。
func phase() -> String:
	if bool(s.retune):
		return "retune"
	if String(s.phase) == "trade" and bool(s.cut):
		return "cut"
	return String(s.phase)


func is_retune() -> bool:
	return bool(s.retune)


func is_cut() -> bool:
	return bool(s.cut)


func card(uid: int) -> Dictionary:
	return s.cards[uid] if uid >= 0 and uid < (s.cards as Array).size() else {}


## その席の札の番号（置き場 at。"" なら全部）。手に入れた順。
func uids(seat: int, at: String = "", with: int = -1) -> Array:
	var out: Array = []
	for i in (s.cards as Array).size():
		var c: Dictionary = s.cards[i]
		if int(c.own) == seat and (at == "" or String(c.at) == at) and (with < 0 or int(c.to) == with):
			out.append(i)
	return out


func cids_of(list: Array) -> Array:
	var out: Array = []
	for u in list:
		out.append(String(s.cards[int(u)].cid))
	return out


## 持ち札の枚数（置き場を問わず）。
func owned(seat: int) -> int:
	return uids(seat).size()


## その席の山（札の id。手に入れた順）。
func deck(seat: int) -> Array:
	return cids_of(uids(seat, "deck"))


func count(seat: int) -> int:
	return uids(seat, "deck").size()


## 山にある、その名前の札の枚数（箔のあり／なしは同じ名前）。
func name_in_deck(seat: int, cid: String) -> int:
	var b := Cards.base_of(cid)
	var n := 0
	for u in uids(seat, "deck"):
		if Cards.base_of(String(s.cards[int(u)].cid)) == b:
			n += 1
	return n


## だれに見えるか（§5）。
func visible_to(uid: int, viewer: int) -> bool:
	var c := card(uid)
	if c.is_empty():
		return false
	var own := int(c.own)
	if own == viewer:
		return true
	match String(c.at):
		"show":
			return is_neighbor(own, viewer)
		"box":
			return int(c.to) == viewer
	return false


## a と b の箱の中身 [a が出した札, b が出した札]（uid。位置の順）。
func box(a: int, b: int) -> Array:
	return [_by_slot(uids(a, "box", b)), _by_slot(uids(b, "box", a))]


func _by_slot(list: Array) -> Array:
	var a := list.duplicate()
	a.sort_custom(func(x, y):
		var sx := int(s.cards[int(x)].slot)
		var sy := int(s.cards[int(y)].slot)
		return sx < sy if sx != sy else int(x) < int(y))
	return a


## 見せ札・箱の中の位置（詰めない。§5【1.1】）。
func slot_of(uid: int) -> int:
	return int(card(uid).get("slot", -1))


func box_empty(a: int, b: int) -> bool:
	var bx := box(a, b)
	return (bx[0] as Array).is_empty() and (bx[1] as Array).is_empty()


## 箱の版（中身が変わるたびに 1 増える。合意はこの版に結ぶ）。
func box_ver(a: int, b: int) -> int:
	return int(s.boxv.get(pair_key(a, b), 0))


func agreed(seat: int, with: int) -> bool:
	var k := pair_key(seat, with)
	if not s.agree.has(k):
		return false
	return bool(s.agree[k][0 if seat < with else 1])


## 「欲しい」の印をつけている席（uid → [席…]）。
func wants(uid: int) -> Array:
	return (s.want.get(str(uid), []) as Array).duplicate()


## receiver が giver から、これまでに受け取った枚数。
func received(receiver: int, giver: int) -> int:
	return int(s.recv.get("%d<%d" % [receiver, giver], 0))


## receiver が giver から、あと何枚受け取れるか（-1＝無制限）。箱の上の「あと 2 枚」。
func recv_left(receiver: int, giver: int) -> int:
	var m := trade_max()
	if m <= 0:
		return -1
	return maxi(0, m - received(receiver, giver))


# ---------------------------------------------------------------- 山の色（colors.md）
## 部屋の決まり「山の色」（0＝なし）。
func color_base() -> int:
	return int(cfg.get("colors", 0))


## その人が山に使える色の数（0＝決まりなし）。
func color_cap(seat: int) -> int:
	return int(s.seats[seat].cap)


## その人が選んでいる「使う色」（五色の順）。
func cols(seat: int) -> Array:
	return Colors.sorted(s.seats[seat].cols)


## その色の札を山に入れられるか（無色はいつでも。使う色に空きがあれば、入れたときに使う色になる）。
func color_ok(seat: int, c: String) -> bool:
	var cap := color_cap(seat)
	return cap <= 0 or c == "" or (s.seats[seat].cols as Array).has(c) or (s.seats[seat].cols as Array).size() < cap


func color_full(seat: int) -> bool:
	return color_cap(seat) > 0 and (s.seats[seat].cols as Array).size() >= color_cap(seat)


## 開けた札で 20 枚に届く色の数（ふつうは決まりのまま。届く組が1つも無いときだけ 1 つずつ増やす。§4-6）。
func _need_cap(cids: Array) -> int:
	var cap := color_base()
	if cap <= 0:
		return 0
	while cap < Colors.ORDER.size() and not _formable(cids, cap):
		cap += 1
	return cap


static func _in_set(cids: Array, set_v: Array) -> Array:
	return cids.filter(func(cid): return Cards.color(String(cid)) == "" or set_v.has(Cards.color(String(cid))))


static func _has_all(set_v: Array, must: Array) -> bool:
	return must.all(func(c): return set_v.has(c))


## 色の組それぞれで山を組み、山の点がいちばん高いもの：{ch（添え字）, cols, v}。must＝必ず入れる色。無ければ {}。
func _best_colored(cids: Array, cap: int, must: Array = [], seat: int = -1) -> Dictionary:
	var best := {}
	for st in Colors.sets(cap):
		if not _has_all(st, must):
			continue
		var e := _set_side(cids, st, seat)
		if not (e.ch as Array).is_empty() and (best.is_empty() or int(e.v) > int(best.v)):
			best = {"ch": e.ch, "cols": (st as Array).duplicate(), "v": int(e.v)}
	return best


## 色の組 1 つぶん：{set, ix（元の添え字）, cids, warm（ix の中の番号）, ch（元の添え字）, v}。20 枚に届かなければ ch＝[]。
func _set_side(cids: Array, st: Array, seat: int = -1) -> Dictionary:
	var ix: Array = []
	var sub: Array = []
	for i in cids.size():
		var c := Cards.color(String(cids[i]))
		if c == "" or st.has(c):
			ix.append(i)
			sub.append(cids[i])
	var out := {"set": st, "ix": ix, "cids": sub, "warm": [], "ch": [], "v": NONE_V}
	if _formable(sub):
		var ar := _arrays(sub, seat)
		out.warm = _climb(ar[0], ar[1], ar[2], sub, [])
		out.v = _score_of(ar[0], ar[1], out.warm)
		out.ch = (out.warm as Array).map(func(k): return ix[int(k)])
	return out


func _set_color(seat: int, c: String, on: bool) -> bool:
	if String(s.phase) != "trade" or bool(s.timeup) or color_cap(seat) <= 0 or not Colors.ORDER.has(c):
		return false
	var mine: Array = s.seats[seat].cols
	if mine.has(c) == on or (on and mine.size() >= color_cap(seat)):
		return false
	if on:
		mine.append(c)
	else:
		mine.erase(c)
		for u in uids(seat, "deck"):
			if Cards.color(String(s.cards[int(u)].cid)) == c:
				s.cards[int(u)].at = "hand"
				if is_ready(seat):
					s.seats[seat].ready = false
					_ev({"t": "ready", "seat": seat, "on": false})
	_ev({"t": "color", "seat": seat, "c": c, "on": on, "cols": cols(seat)})
	return true


## 札の束から、同じ名前を 2 枚まで（cap があれば、色も cap 種類まで）にして 20 枚の山を組めるか。
func _formable(cids: Array, cap: int = 0) -> bool:
	if cap > 0:
		return Colors.sets(cap).any(func(st): return _formable(_in_set(cids, st)))
	var n := {}
	var k := 0
	for cid in cids:
		var b := Cards.base_of(String(cid))
		if int(n.get(b, 0)) < NAME_MAX:
			n[b] = int(n.get(b, 0)) + 1
			k += 1
	return k >= deck_size()


## 交換のあとの持ち札（札の id）。
func _after(seat: int, give: Array, take: Array) -> Array:
	var out: Array = []
	for u in uids(seat):
		if not give.has(u):
			out.append(String(s.cards[int(u)].cid))
	out.append_array(cids_of(take))
	return out


## 合意できない理由（"" なら合意できる）。
func agree_why(seat: int, with: int) -> String:
	if bool(s.retune) or String(s.phase) != "trade" or bool(s.timeup):
		return "いまは交換できない"
	if bool(s.cut):
		return "交換はここまで"
	if not is_neighbor(seat, with):
		return "交換できるのは両どなりだけ"
	if is_ready(with):
		return "相手はもう「できた」"
	if box_empty(seat, with):
		return "箱に札が無い"
	var bx := box(seat, with)
	var give: Array = bx[0]
	var take: Array = bx[1]
	if trade_max() > 0:
		if give.size() != take.size():
			return "同じ枚数にする"
		if take.size() > recv_left(seat, with):
			return "受け取れるのは あと %d 枚" % recv_left(seat, with)
		if give.size() > recv_left(with, seat):
			return "相手が受け取れるのは あと %d 枚" % recv_left(with, seat)
	var d := deck_size()
	var mine := _after(seat, give, take)
	var theirs := _after(with, take, give)
	if mine.size() < d:
		return "交換すると、あなたの札が %d 枚を切る" % d
	if theirs.size() < d:
		return "交換すると、相手の札が %d 枚を切る" % d
	var rule := "同じ名前は2枚まで" if color_base() <= 0 else "使える色の札が %d 枚に足りない" % d
	if not _formable(mine, color_cap(seat)):
		return "交換すると、あなたの山が組めない（%s）" % rule
	if not _formable(theirs, color_cap(with)):
		return "交換すると、相手の山が組めない（%s）" % rule
	return ""


func can_agree(seat: int, with: int) -> bool:
	return agree_why(seat, with) == ""


func can_put(seat: int, uid: int, to: String, with: int = -1) -> bool:
	if String(s.phase) != "trade" or bool(s.timeup):
		return false
	var c := card(uid)
	if c.is_empty() or int(c.own) != seat or not OWN.has(to):
		return false
	if to in ["show", "box"]:
		if bool(s.retune) or bool(s.cut) or bool(c.get("got", false)):
			return false      # もらった札は、もう人に渡せない（§5【1.1】）
	if to == "box":
		if not is_neighbor(seat, with) or is_ready(with):
			return false
		if String(c.at) == "box" and int(c.to) == with:
			return false
		var room := recv_left(with, seat)
		if room >= 0 and (uids(seat, "box", with) as Array).size() >= room:
			return false      # 相手がもう受け取れない
	elif String(c.at) == to:
		return false
	if to == "deck" and not (can_add(deck(seat), String(c.cid)) and color_ok(seat, Cards.color(String(c.cid)))):
		return false
	return true


# ---------------------------------------------------------------- 山の合否（1か所。§13 v1.2：「できた」・時間切れの自動補充・ボットの山がここを通る）
## 山 cids の合否（"" なら合格）：ちょうど 20 枚・同じ名前は 2 枚まで（箔のあり／なしは同じ名前）・色は cap 種類まで（Cards.color_why）。
## cap＝その人の使える色の数（color_cap(seat)。省けば部屋の決まりのまま）。
func deck_check(cids: Array, cap: int = -1) -> String:
	if cids.size() != deck_size():
		return "山を %d 枚にする（いま %d 枚）" % [deck_size(), cids.size()]
	var n := {}
	for cid in cids:
		var b := Cards.base_of(String(cid))
		n[b] = int(n.get(b, 0)) + 1
		if int(n[b]) > NAME_MAX:
			return "同じ名前の札は山に %d 枚まで" % NAME_MAX
	return Cards.color_why(cids, color_base() if cap < 0 else cap)


## 山 cids に cid を1枚足せるか（枚数と同じ名前）。
func can_add(cids: Array, cid: String) -> bool:
	if cids.size() >= deck_size():
		return false
	var b := Cards.base_of(cid)
	var k := 0
	for c in cids:
		if Cards.base_of(String(c)) == b:
			k += 1
	return k < NAME_MAX


## 山に置けない理由（画面の字。"" なら置ける）。
func deck_why(seat: int, uid: int) -> String:
	var c := card(uid)
	if c.is_empty():
		return ""
	if not color_ok(seat, Cards.color(String(c.cid))):
		return "使う色は%dつまで" % color_cap(seat)
	if count(seat) >= deck_size():
		return "山は %d 枚まで" % deck_size()
	if name_in_deck(seat, String(c.cid)) >= NAME_MAX:
		return "同じ名前の札は山に %d 枚まで" % NAME_MAX
	return ""


func can_ready(seat: int) -> bool:
	return String(s.phase) == "trade" and deck_check(deck(seat), color_cap(seat)) == "" and charm_ok(seat)


func is_ready(seat: int) -> bool:
	return bool(s.seats[seat].ready)


func ready_n() -> int:
	var n := 0
	for p in 4:
		if is_ready(p):
			n += 1
	return n


func packs_left(seat: int) -> int:
	return (s.seats[seat].packs as Array).size()


func team_packs_left(_team: int) -> int:
	return 0


func all_opened() -> bool:
	for p in 4:
		if packs_left(p) > 0:
			return false
	return true


## いまの時計の長さ（秒。0＝時計なし）。開封の間は開封の時間。
func secs() -> int:
	return OPEN_SECS if String(s.phase) == "open" else int(s.secs)


func left() -> int:
	return int(s.open_left) if String(s.phase) == "open" else int(s.left)


func timed_up() -> bool:
	return bool(s.timeup)


func finished(_human: Array) -> bool:
	if bool(s.timeup):
		return true
	if String(s.phase) != "trade":
		return false
	for p in 4:
		if not is_ready(p):
			return false
	return true


## 4人の山（共通の席の順）。束そろえ（taba_foil）が入なら、同じ束が山に4枚以上ある札に箔（＋）を1つ（箔の無い札だけ）。
func decks() -> Array:
	var out: Array = []
	for p in 4:
		var d := deck(p)
		if int(cfg.get("taba_foil", 0)) > 0:
			var n := {}
			for cid in d:
				var tb: Dictionary = Cards.taba_of(String(cid))
				if not tb.is_empty():
					n[String(tb.id)] = int(n.get(String(tb.id), 0)) + 1
			for i in d.size():
				var tb2: Dictionary = Cards.taba_of(String(d[i]))
				if not tb2.is_empty() and int(n[String(tb2.id)]) >= int(cfg.taba_foil) and Cards.plus_of(String(d[i])) == 0:
					d[i] = String(d[i]) + "+"
		out.append(d)
	return out


## チームの、山に入れなかった札（遊んだ記録が読む）。
func bench(team: int) -> Array:
	var out: Array = []
	for u in (s.cards as Array).size():
		if team_of(int(s.cards[u].own)) == team and String(s.cards[u].at) != "deck":
			out.append(String(s.cards[u].cid))
	return out


## 札の今（組み直しへ渡す）：[{cid, own, at, got}]。
func cards_now() -> Array:
	var out: Array = []
	for c in s.cards:
		out.append({"cid": String(c.cid), "own": int(c.own), "at": String(c.at), "got": bool(c.get("got", false))})
	return out


# ---------------------------------------------------------------- 山の点（ボットと時間切れの物差し。§8【1.1】山ごとの値踏み）
## 札の点：build.gd の点（Cards.rate を整数にしたもの）を、箱の中の順位（0〜100 の百分位）に直した物。
func pct(cid: String) -> int:
	if not _pct.has(cid):
		_pct[cid] = _rank(rate_i(cid))
	return int(_pct[cid])


## 点 r（rate_i と同じ単位）は、箱の中で下から何 % の所か。
func _rank(r: int) -> int:
	if not _pct.has("_sorted"):
		var rs: Array = []
		for b in Cards.box():
			rs.append(rate_i(String(b)))
		rs.sort()
		_pct["_sorted"] = rs
	var sorted: Array = _pct["_sorted"]
	var below := sorted.bsearch(r, true)
	return clampi(int(roundf(100.0 * float(below) / float(maxi(1, sorted.size() - 1)))), 0, 100)


static func band(cid: String) -> int:
	var c := int(Cards.get_card(cid).cost)
	return 0 if c <= 1 else (1 if c <= 4 else 2)


## 山の点＝20 枚の点の合計 −（コストの形の目標とのずれ × 12）。ずれ＝3 つの帯の「目標との差の絶対値」の合計。
func deck_score(cids: Array, seat: int = -1) -> int:
	var want: Array = Cards.bot_curve()
	var n := [0, 0, 0]
	var sum := 0
	var ar := _arrays(cids, seat)
	for i in cids.size():
		sum += int(ar[0][i])
		n[int(ar[1][i])] += 1
	var dev := 0
	for i in 3:
		dev += absi(int(n[i]) - int(want[i]))
	return sum - dev * BOT_CURVE_W


## 札の束から、山の点がいちばん高くなる 20 枚（添え字）。点の高い順に入れ（同じ名前は 2 枚まで）、
## 形のずれが減る入れ替えを、山の点が上がるかぎり繰り返す。どの機械でも同じ答え（同じ点は id → 添え字の順）。
## ボットが何百回も呼ぶので、札ごとの点・帯・名前は先に整数の配列にしてから回す。
func build_best(cids: Array, warm: Array = [], seat: int = -1) -> Array:
	var ar := _arrays(cids, seat)
	return _climb(ar[0], ar[1], ar[2], cids, warm)


## 札の束 → [点, コストの帯, 名前の番号] の整数の配列。seat＝その席から見た点（チャームに合う札は高い）。
## with＝この束をもらう側の持ち札（双子：どちらかの束に同じ駒があれば「そろう」。省くと、この束の中だけで数える）
func _arrays(cids: Array, seat: int = -1, with: Array = []) -> Array:
	var n := cids.size()
	var pv := PackedInt32Array()
	var bv := PackedInt32Array()
	var nv := PackedInt32Array()
	pv.resize(n)
	bv.resize(n)
	nv.resize(n)
	var names := {}
	if _twins_at(seat):
		for x in (cids if with.is_empty() else with):
			var b := Cards.base_of(String(x))
			names[b] = int(names.get(b, 0)) + 1
	for i in n:
		var info: Array = _info(String(cids[i]))
		pv[i] = int(info[0]) if seat < 0 else worth(String(cids[i]), seat, int(int(names.get(Cards.base_of(String(cids[i])), 0)) > (1 if with.is_empty() else 0)))
		bv[i] = int(info[1])
		nv[i] = int(info[2])
	return [pv, bv, nv]


func _climb(pv: PackedInt32Array, bv: PackedInt32Array, nv: PackedInt32Array, cids: Array, warm: Array) -> Array:
	var n := pv.size()
	var chosen: Array = []
	var rest: Array = []
	var nm := PackedInt32Array()
	nm.resize(int(_pct.get("_names", {}).size()) + 1)
	var dsz := deck_size()
	if not warm.is_empty():
		# 温めた始まり（ボットの交換の見積もり）：前の山から始めて登る。同じ名前が 3 枚になる始まりは使わない
		var inw := {}
		for i in warm:
			inw[int(i)] = true
		var bad := false
		for i in n:
			if inw.has(i):
				chosen.append(i)
				nm[nv[i]] += 1
				bad = bad or nm[nv[i]] > NAME_MAX
			else:
				rest.append(i)
		if bad or chosen.size() != mini(dsz, n):
			chosen = []
			rest = []
			nm.fill(0)
	if chosen.is_empty():
		var idx: Array = range(n)
		idx.sort_custom(func(x, y):
			if pv[x] != pv[y]:
				return pv[x] > pv[y]
			if String(cids[x]) != String(cids[y]):
				return String(cids[x]) < String(cids[y])
			return x < y)
		for i in idx:
			if chosen.size() < dsz and nm[nv[i]] < NAME_MAX:
				chosen.append(i)
				nm[nv[i]] += 1
			else:
				rest.append(i)
	var want: Array = Cards.bot_curve()
	var w0 := int(want[0])
	var w1 := int(want[1])
	var w2 := int(want[2])
	var c3 := [0, 0, 0]
	for i in chosen:
		c3[bv[i]] += 1
	# 登る：帯ごとに「山のいちばん点の低い札」と「外のいちばん点の高い札（同じ名前が 2 枚の札は除く）」だけを比べれば足りる
	for _it in 40:
		var dev0: int = absi(int(c3[0]) - w0) + absi(int(c3[1]) - w1) + absi(int(c3[2]) - w2)
		var lo_a := [-1, -1, -1]
		var hi_r := [-1, -1, -1]
		for a in chosen.size():
			var ia: int = chosen[a]
			var k: int = bv[ia]
			if lo_a[k] < 0 or pv[ia] < pv[chosen[lo_a[k]]]:
				lo_a[k] = a
		for r in rest.size():
			var jr: int = rest[r]
			if nm[nv[jr]] >= NAME_MAX:
				continue
			var k2: int = bv[jr]
			if hi_r[k2] < 0 or pv[jr] > pv[rest[hi_r[k2]]]:
				hi_r[k2] = r
		var best_d := 0
		var bi := -1
		var bj := -1
		for ba in 3:
			if lo_a[ba] < 0:
				continue
			for bb in 3:
				if hi_r[bb] < 0:
					continue
				var dev1 := dev0
				if ba != bb:
					var k0: int = int(c3[0]) - (1 if ba == 0 else 0) + (1 if bb == 0 else 0)
					var k1: int = int(c3[1]) - (1 if ba == 1 else 0) + (1 if bb == 1 else 0)
					var kk: int = int(c3[2]) - (1 if ba == 2 else 0) + (1 if bb == 2 else 0)
					dev1 = absi(k0 - w0) + absi(k1 - w1) + absi(kk - w2)
				var dlt: int = pv[rest[hi_r[bb]]] - pv[chosen[lo_a[ba]]] - (dev1 - dev0) * BOT_CURVE_W
				if dlt > best_d:
					best_d = dlt
					bi = lo_a[ba]
					bj = hi_r[bb]
		if bi < 0:
			break
		var out_i: int = chosen[bi]
		var in_i: int = rest[bj]
		chosen[bi] = in_i
		rest[bj] = out_i
		c3[bv[out_i]] -= 1
		c3[bv[in_i]] += 1
		nm[nv[out_i]] -= 1
		nm[nv[in_i]] += 1
	return chosen


## 配列のまま山の点（交換の見積もり用）。
func _score_of(pv: PackedInt32Array, bv: PackedInt32Array, chosen: Array) -> int:
	var want: Array = Cards.bot_curve()
	var c3 := [0, 0, 0]
	var sum := 0
	for i in chosen:
		sum += pv[i]
		c3[bv[i]] += 1
	var dev := 0
	for k in 3:
		dev += absi(int(c3[k]) - int(want[k]))
	return sum - dev * BOT_CURVE_W


## 札ごとの [点, コストの帯, 名前の番号]（控え）。
func _info(cid: String) -> Array:
	var k := "i:" + cid
	if not _pct.has(k):
		if not _pct.has("_names"):
			_pct["_names"] = {}
			for b0 in Cards.box():
				_pct["_names"][Cards.base_of(String(b0))] = (_pct["_names"] as Dictionary).size()
		var names: Dictionary = _pct["_names"]
		var bn := Cards.base_of(cid)
		if not names.has(bn):
			names[bn] = names.size()
		_pct[k] = [pct(cid), band(cid), int(names[bn])]
	return _pct[k]


## その札の束で組める、いちばん良い山の点（warm＝登り始める山の添え字。空なら点の高い順から）。
func best_val(cids: Array, warm: Array = [], cap: int = 0, seat: int = -1) -> int:
	if cap > 0:
		return int(_best_colored(cids, cap, [], seat).get("v", NONE_V))
	var ar := _arrays(cids, seat)
	return _score_of(ar[0], ar[1], _climb(ar[0], ar[1], ar[2], cids, warm))


## 点の高い順に並べた uid（同じ点は id → uid の順。どの機械でも同じ順）。
func _by_pct_u(list: Array, seat: int = -1) -> Array:
	var a := list.duplicate()
	a.sort_custom(func(x, y):
		var cx := String(s.cards[int(x)].cid)
		var cy := String(s.cards[int(y)].cid)
		var rx := worth(cx, seat)
		var ry := worth(cy, seat)
		if rx != ry:
			return rx > ry
		if cx != cy:
			return cx < cy
		return int(x) < int(y))
	return a


# ---------------------------------------------------------------- 動かす
func apply(a: Dictionary) -> bool:
	var seat := int(a.get("seat", -1))
	if seat < 0 or seat > 3:
		return false
	match String(a.get("k", "")):
		"open":
			return _open(seat, bool(a.get("all", false)))
		"move":
			return _move_u(seat, int(a.get("uid", -1)), String(a.get("to", "")), int(a.get("with", -1)))
		"want":
			return _want(seat, int(a.get("uid", -1)), bool(a.get("on", true)))
		"agree":
			return _agree(seat, int(a.get("with", -1)), bool(a.get("on", true)), int(a.get("v", -1)))
		"color":
			return _set_color(seat, String(a.get("c", "")), bool(a.get("on", true)))
		"ready":
			return _set_ready(seat, bool(a.get("on", true)))
		"auto":
			if String(s.phase) == "trade" and not bool(s.timeup) and packs_left(seat) == 0:
				for k in (pick_of(seat) as Array).size():      # おまかせ：まだ選んでいないチャームも入れる（選んである物は変えない）
					if charm_mode() > 0 and not bool(s.retune) and String(pick_of(seat)[k]) == "":
						_set_charm(seat, _rest_charm(seat, k), true)
			if not _auto_deck(seat, bool(a.get("show", false))):
				return false
			s.seats[seat]["mine"] = not bool(a.get("show", false))      # 人が押した「おまかせ」は、その人の山
			return true
		"fill":
			return _fill_mine(seat)
		"clock":
			return _clock(int(a.get("left", -1)))
		"bot_trade":
			return _bot_trade(seat, int(a.get("with", -1)), int(a.get("give", -1)), int(a.get("take", -1)))
		"say":
			return _say(seat, int(a.get("to", -1)), String(a.get("text", "")))
		"charm":
			if a.has("say") and bool(a.get("on", true)) and can_charm(seat, String(a.get("id", ""))):
				s.seats[seat]["repick"] = int(s.seats[seat].get("repick", 0)) + 1
			return _set_charm(seat, String(a.get("id", "")), bool(a.get("on", true)), String(a.get("say", "")))
	return false


func _open(seat: int, all: bool) -> bool:
	if String(s.phase) != "open":
		return false
	var packs: Array = s.seats[seat].packs
	if packs.is_empty():
		return false
	while not packs.is_empty():
		var pk: Dictionary = packs.pop_front()
		for cid in pk.cards:
			s.cards.append({"cid": String(cid), "own": seat, "at": "hand", "to": -1, "got": false, "slot": -1})
		var e := {"t": "open", "seat": seat, "cards": (pk.cards as Array).duplicate(), "taba": "", "left": packs.size()}
		if pk.has("charm"):
			s.seats[seat].charms.append(String(pk.charm))
			e["charm"] = String(pk.charm)
		_ev(e)
		if not all:
			break
	s.seats[seat].dirty = true
	if all_opened():
		_to_trade()
	return true


## 開封が終わった（全員が開け終わったか、時間切れ）：そろって交換と山づくりへ。
func _to_trade() -> void:
	s.phase = "trade"
	s.left = int(s.secs)
	_ev({"t": "phase", "phase": "trade"})


## 見せ札・箱の空いている位置（いちばん小さい番号）。
func _free_slot(seat: int, at: String, with: int) -> int:
	var used := {}
	for u in uids(seat, at, with if at == "box" else -1):
		used[int(s.cards[int(u)].slot)] = true
	var i := 0
	while used.has(i):
		i += 1
	return i


## 箱の中身が変わった：版を上げ、その二人の合意を外す。
func _box_changed(a: int, b: int) -> void:
	var k := pair_key(a, b)
	s.boxv[k] = int(s.boxv.get(k, 0)) + 1
	if s.agree.has(k) and (bool(s.agree[k][0]) or bool(s.agree[k][1])):
		s.agree[k] = [false, false]
		_ev({"t": "agree", "a": mini(a, b), "b": maxi(a, b), "on": false, "seat": -1})


func _move_u(seat: int, uid: int, to: String, with: int) -> bool:
	if not can_put(seat, uid, to, with):
		return false
	var c: Dictionary = s.cards[uid]
	var from := String(c.at)
	var from_to := int(c.to)
	if from == "box":
		_box_changed(seat, from_to)
	c.at = to
	c.to = with if to == "box" else -1
	c.slot = -1
	if to in ["show", "box"]:
		c.slot = _free_slot(seat, to, with)
	if to == "deck" or from == "deck":
		s.seats[seat]["mine"] = true      # 人が自分で組んでいる山（ボットは、山の札を1枚ずつ動かさない）
	if to == "deck" and color_cap(seat) > 0 and Cards.color(String(c.cid)) != "" and not (s.seats[seat].cols as Array).has(Cards.color(String(c.cid))):
		_set_color(seat, Cards.color(String(c.cid)), true)      # 色つきの札を山へ：その色が使う色に入る
	if to == "box":
		_box_changed(seat, with)
	if to != "show":
		s.want.erase(str(uid))
	if is_ready(seat):
		s.seats[seat].ready = false
		_ev({"t": "ready", "seat": seat, "on": false})
	_ev({"t": "move", "seat": seat, "uid": uid, "cid": String(c.cid), "from": from, "from_to": from_to, "to": to, "with": int(c.to)})
	return true


func _want(seat: int, uid: int, on: bool) -> bool:
	var c := card(uid)
	if c.is_empty() or bool(s.retune) or String(s.phase) != "trade" or bool(s.timeup) or bool(s.cut):
		return false
	if not is_neighbor(int(c.own), seat) or String(c.at) != "show":
		return false
	var key := str(uid)
	var list: Array = s.want.get(key, [])
	if on == list.has(seat):
		return false
	if on:
		list.append(seat)
		list.sort()
	else:
		list.erase(seat)
	if list.is_empty():
		s.want.erase(key)
	else:
		s.want[key] = list
	_ev({"t": "want", "seat": seat, "uid": uid, "own": int(c.own), "on": on})
	return true


## 合意：v＝押したときの箱の版（-1＝今の版）。中身が変わったあとに届いた古い合意は捨てる（§6【1.1】）。
func _agree(seat: int, with: int, on: bool, v: int) -> bool:
	var k := pair_key(seat, with)
	if not s.agree.has(k) or agreed(seat, with) == on:
		return false
	if on and v >= 0 and v != box_ver(seat, with):
		return false
	if on and not can_agree(seat, with):
		return false
	s.agree[k][0 if seat < with else 1] = on
	_ev({"t": "agree", "a": mini(seat, with), "b": maxi(seat, with), "seat": seat, "on": on})
	if on and bool(s.agree[k][0]) and bool(s.agree[k][1]):
		_trade(seat, with)
	return true


## 二人とも合意：成立の直前に、通し番号の順でもう一度確かめる。だめなら成立させず合意を外す。
## 出し分を入れ替える。受け取った札は受け取った人の手元へ（非公開。もう人に渡せない）。
func _trade(a: int, b: int) -> void:
	var bx := box(a, b)
	var ga: Array = (bx[0] as Array).duplicate()
	var gb: Array = (bx[1] as Array).duplicate()
	ga.sort()
	gb.sort()
	var ok := agree_why(a, b) == "" and agree_why(b, a) == ""
	for u in ga:
		var c := card(int(u))
		ok = ok and int(c.own) == a and String(c.at) == "box" and int(c.to) == b and not bool(c.got)
	for u in gb:
		var c := card(int(u))
		ok = ok and int(c.own) == b and String(c.at) == "box" and int(c.to) == a and not bool(c.got)
	if not ok:
		s.agree[pair_key(a, b)] = [false, false]
		_ev({"t": "agree", "a": mini(a, b), "b": maxi(a, b), "on": false, "seat": -1})
		return
	for u in ga:
		_hand_over(int(u), b)
	for u in gb:
		_hand_over(int(u), a)
	s.recv["%d<%d" % [b, a]] = received(b, a) + ga.size()
	s.recv["%d<%d" % [a, b]] = received(a, b) + gb.size()
	var k := pair_key(a, b)
	s.agree[k] = [false, false]
	s.boxv[k] = int(s.boxv.get(k, 0)) + 1
	s.trades = int(s.trades) + 1
	s.seats[a].dirty = true
	s.seats[b].dirty = true
	_ev({"t": "trade", "a": a, "b": b, "ga": ga, "gb": gb})


func _hand_over(uid: int, to_seat: int) -> void:
	var c: Dictionary = s.cards[uid]
	c.own = to_seat
	c.at = "hand"
	c.to = -1
	c.slot = -1
	c.got = true
	s.want.erase(str(uid))


## 「できた」：自分の箱は閉じる（出していた札は手元へ戻る）。やり直すで開く。
func _set_ready(seat: int, on: bool) -> bool:
	if is_ready(seat) == on or (on and not can_ready(seat)) or bool(s.timeup):
		return false
	if on:
		_take_back(seat)
		for nb in [left_of(seat), right_of(seat)]:
			if agreed(nb, seat):
				_box_changed(seat, nb)
	s.seats[seat].ready = on
	_ev({"t": "ready", "seat": seat, "on": on})
	return true


## 箱に出している自分の札を、手元へ戻す（その合意は消える）。
func _take_back(seat: int) -> void:
	for u in uids(seat, "box"):
		var c: Dictionary = s.cards[int(u)]
		_box_changed(seat, int(c.to))
		c.at = "hand"
		c.to = -1
		c.slot = -1


## おまかせで山を組む：手元・見せ札・山のうち（箱の札は除く）山の点がいちばん高くなる 20 枚を山へ。
## 箱に札を出しすぎて、残りではどの色の組でも 20 枚に届かないときは、箱の自分の札を戻してから組む（持ち札の全部なら、開封と合意の決まりで必ず組める）。
## show＝ボット：残りを点の高い順に見せ札へ（もらった札は除く。6 枚まで）。人のときは、外れた山の札だけ手元へ。
func _auto_deck(seat: int, show: bool) -> bool:
	if String(s.phase) != "trade" or bool(s.timeup) or packs_left(seat) > 0:
		return false
	var pool: Array = []
	for u in uids(seat):
		if String(s.cards[int(u)].at) != "box":
			pool.append(u)
	pool.sort()
	if not _formable(cids_of(pool), color_cap(seat)):
		if pool.size() == owned(seat) or not _formable(cids_of(uids(seat)), color_cap(seat)):
			return false
		_take_back(seat)
		return _auto_deck(seat, show)
	var ch: Array = []
	if color_cap(seat) > 0:
		# 色の組それぞれで組んで、山の点がいちばん高い組。人がもう使う色を選んでいれば、その色を入れた組から（無理なら全部の組から）
		var bc := _best_colored(cids_of(pool), color_cap(seat), [] if show else cols(seat), seat)
		if bc.is_empty():
			bc = _best_colored(cids_of(pool), color_cap(seat), [], seat)
		ch = bc.ch
		s.seats[seat].cols = bc.cols
	else:
		ch = build_best(cids_of(pool), [], seat)
	var in_deck := {}
	for i in ch:
		in_deck[int(pool[i])] = true
	var showable := show and not bool(s.retune) and not bool(s.cut)
	var shown := 0
	var order := _by_pct_u(pool) if charm_mode() <= 0 or not show else _by_offer(seat, pool)
	# 先に置き場を決めてから位置を振る（見せ札の位置は、残る札はそのまま）
	for u in order:
		var c: Dictionary = s.cards[int(u)]
		var to := String(c.at)
		if in_deck.has(int(u)):
			to = "deck"
		elif show:
			to = "show" if (showable and shown < BOT_SHOW and not bool(c.got) and not _useful(seat, String(c.cid))) else "hand"
			if to == "show":
				shown += 1
		elif to == "deck":
			to = "hand"
		if String(c.at) != to:
			c.at = to
			c.slot = -1
			if to != "show":
				s.want.erase(str(u))
	for u in order:
		var c: Dictionary = s.cards[int(u)]
		if String(c.at) == "show" and int(c.slot) < 0:
			c.slot = _free_slot(seat, "show", -1)
	s.seats[seat].dirty = false
	if is_ready(seat):
		s.seats[seat].ready = false
	_ev({"t": "auto", "seat": seat})
	return true


## 見せ札に並べる順（チャームのある卓のボット）：両どなりのどちらかが高く見る札から（＝相手に渡したい札）。
func _by_offer(seat: int, list: Array) -> Array:
	var v := {}
	for u in list:
		var cid := String(s.cards[int(u)].cid)
		for nb in [left_of(seat), right_of(seat)]:
			v[u] = maxi(int(v.get(u, 0)), worth(cid, nb, int(_twins_at(nb) and _have(nb, cid) > 0)))
	var a := list.duplicate()
	a.sort_custom(func(x, y): return int(v[x]) > int(v[y]) if int(v[x]) != int(v[y]) else int(x) < int(y))
	return a


## 色の決まりがあるとき：その札が、いまの使う色（か無色）か。ボットの見せ札は、使わない色の札だけにする（colors.md §6）。
func _useful(seat: int, cid: String) -> bool:
	var c := Cards.color(cid)
	return color_cap(seat) > 0 and (c == "" or (s.seats[seat].cols as Array).has(c))


## 残りの秒（親の画面が流す）。
##   開封の間：0 で、まだのパックを全部開けて交換へ。
##   交換の間：残り 60 秒で交換を締め切る（成立していない箱の札は持ち主の手元へ）。0 で時間切れ：山が 20 枚でない人は自動でそろえる。
func _clock(left_v: int) -> bool:
	if left_v < 0 or bool(s.timeup):
		return false
	if String(s.phase) == "open":
		s.open_left = left_v
		if left_v > 0:
			_ev({"t": "clock", "left": left_v})
			return true
		for p in 4:
			if packs_left(p) > 0:
				_open(p, true)
		if String(s.phase) == "open":
			_to_trade()
		return true
	if int(s.secs) <= 0:
		return false
	s.left = left_v
	if left_v <= CUT_SECS and not bool(s.cut) and not bool(s.retune) and int(s.secs) > CUT_SECS:
		_cut_trading()
	if left_v > 0:
		_ev({"t": "clock", "left": left_v})
		return true
	for p in 4:      # まだ選んでいないチャームは、おまかせで
		for k in (pick_of(p) as Array).size():
			if charm_mode() > 0 and String(pick_of(p)[k]) == "":
				s.seats[p].pick[k] = _rest_charm(p, k)
	s.timeup = true
	_return_boxes()
	for p in 4:
		_fill_deck(p)
		s.seats[p].ready = true
	_ev({"t": "timeup"})
	return true


func _rest_charm(seat: int, k: int) -> String:
	if charm_mode() == 1:
		return best_charm(seat, k == 1)
	for id in charms_of(seat):
		if not pick_of(seat).has(id):
			return String(id)
	return ""


## 交換の締め切り（「交換はここまで」）：箱の札を持ち主の手元へ。合意と「欲しい」の印を外す。
func _cut_trading() -> void:
	s.cut = true
	_return_boxes()
	s.want = {}
	_ev({"t": "cut"})


func _return_boxes() -> void:
	for u in (s.cards as Array).size():
		var c: Dictionary = s.cards[u]
		if String(c.at) == "box":
			c.at = "hand"
			c.to = -1
			c.slot = -1
	for k in s.agree:
		s.agree[k] = [false, false]
		s.boxv[k] = int(s.boxv.get(k, 0)) + 1


## 山を 20 枚にそろえる（足りなければ手元と見せ札から点の高い順に足す。同じ名前は 2 枚まで。多ければ点の低い順に外す）。
func _fill_deck(seat: int) -> void:
	var d := deck_size()
	var dk := uids(seat, "deck")
	if color_cap(seat) > 0:
		_fill_colored(seat)
	elif dk.size() < d:
		var rest: Array = _by_pct_u(uids(seat, "hand") + uids(seat, "show"), seat)
		for u in rest:
			if count(seat) >= d:
				break
			if can_add(deck(seat), String(s.cards[int(u)].cid)):
				s.cards[int(u)].at = "deck"
				s.cards[int(u)].slot = -1
	elif dk.size() > d:
		var sorted := _by_pct_u(dk, seat)
		for i in range(d, sorted.size()):
			s.cards[int(sorted[i])].at = "hand"


## 切れたまま戻らない人の席：その人が組みかけた山を残して、足りない分だけ足す（12-26 の試遊で、開き直した人の山が丸ごと組み直されていた）。
func _fill_mine(seat: int) -> bool:
	if String(s.phase) != "trade" or bool(s.timeup) or packs_left(seat) > 0 or count(seat) == deck_size():
		return false
	_take_back(seat)
	_fill_deck(seat)
	if deck_check(deck(seat), color_cap(seat)) != "":
		s.seats[seat]["mine"] = false      # 足すだけでは合格しない山は、おまかせに任せる
	_ev({"t": "auto", "seat": seat})
	return true


## 色の決まりがあるときの時間切れ：いまの山を残したまま、色の組ごとに 20 枚まで足して、山の点がいちばん高いもの。
## 組は「選んだ色を全部含む組」→「山の札の色を含む組」の順に探す。どれも 20 枚に届かなければ、全部の札から組み直す（開封と交換の決まりで、必ず組める）。
func _fill_colored(seat: int) -> void:
	var d := deck_size()
	if deck_check(deck(seat), color_cap(seat)) == "":
		return
	var dk := uids(seat, "deck")
	var rest: Array = _by_pct_u(uids(seat, "hand") + uids(seat, "show"), seat)
	var best: Array = []
	var best_set: Array = []
	var best_v := NONE_V
	for must in [cols(seat), Cards.colors_in(deck(seat))]:
		for st in Colors.sets(color_cap(seat)):
			if not _has_all(st, must):
				continue
			var list: Array = dk.duplicate()
			var cids := cids_of(list)
			for u in rest:
				var cid := String(s.cards[int(u)].cid)
				if (Cards.color(cid) == "" or st.has(Cards.color(cid))) and can_add(cids, cid):
					list.append(u)
					cids.append(cid)
			if list.size() == d and deck_score(cids, seat) > best_v:
				best_v = deck_score(cids, seat)
				best = list
				best_set = st
		if not best.is_empty():
			break
	if best.is_empty():
		var all: Array = uids(seat)
		var bc := _best_colored(cids_of(all), color_cap(seat), [], seat)
		if bc.is_empty():
			return
		best = (bc.ch as Array).map(func(i): return all[int(i)])
		best_set = bc.cols
	for u in dk:
		if not best.has(u):
			s.cards[int(u)].at = "hand"
	for u in best:
		s.cards[int(u)].at = "deck"
		s.cards[int(u)].slot = -1
	s.seats[seat].cols = best_set.duplicate()


func _bt_max() -> int:
	return BOT_MATE_TRADES if is_mate() else BOT_PAIR_TRADES


## ボットどうしの1対1（give＝seat が出す札、take＝with が出す札）。give＜0 は「このペアはもう探さない」。
func _bot_trade(seat: int, with: int, give: int, take: int) -> bool:
	var k := pair_key(seat, with)
	if bool(s.retune) or bool(s.cut) or String(s.phase) != "trade" or not s.bt.has(k) or int(s.bt[k]) >= _bt_max() or not is_neighbor(seat, with):
		return false
	if give < 0:
		s.bt[k] = _bt_max()
		return true
	var cg := card(give)
	var ct := card(take)
	if cg.is_empty() or ct.is_empty() or int(cg.own) != seat or int(ct.own) != with or String(cg.at) == "box" or String(ct.at) == "box":
		return false
	if bool(cg.got) or bool(ct.got) or recv_left(seat, with) == 0 or recv_left(with, seat) == 0:
		return false
	_hand_over(give, with)
	_hand_over(take, seat)
	s.recv["%d<%d" % [with, seat]] = received(with, seat) + 1
	s.recv["%d<%d" % [seat, with]] = received(seat, with) + 1
	s.bt[k] = int(s.bt[k]) + 1
	s.trades = int(s.trades) + 1
	s.seats[seat].dirty = true
	s.seats[with].dirty = true
	_ev({"t": "trade", "a": seat, "b": with, "ga": [give], "gb": [take], "bot": true})
	return true


func _say(seat: int, to: int, text: String) -> bool:
	if text == "" or not is_neighbor(seat, to):
		return false
	s.said[pair_key(seat, to) + ":%d" % seat] = _box_sig(seat, to)
	_ev({"t": "say", "seat": seat, "to": to, "text": text})
	return true


## 箱の中身の印（同じ中身に「足りない」を2度言わない）。
func _box_sig(a: int, b: int) -> String:
	var bx := box(a, b)
	return "%s|%s" % [str(bx[0]), str(bx[1])]


# ---------------------------------------------------------------- ボット（§8【1.1】。決定的に）
## 1対1で、両方の山の点が上がる入れ替え（無ければ []）。二人の伸びの小さいほうがいちばん大きいもの。
## 出す札は、山に入っていない札と、山の点の低い札（もらった札・箱の札は除く）から探す。
func _best_swap(a: int, b: int) -> Array:
	if color_base() > 0:
		return _best_swap_colored(a, b)
	var ua: Array = uids(a)
	var ub: Array = uids(b)
	ua.sort()
	ub.sort()
	var ca := cids_of(ua)
	var cb := cids_of(ub)
	var ara := _arrays(ca, a)
	var arb := _arrays(cb, b)
	var for_a := _arrays(cb, a, ca)      # b の札を、a から見た点（チャームがあると、二人で値打ちが違う）
	var for_b := _arrays(ca, b, cb)
	var two_a := _twos(ca, a)            # 双子の効く人だけ：1枚のとき・2枚そろったときの点
	var two_b := _twos(cb, b)
	var wa := _climb(ara[0], ara[1], ara[2], ca, [])
	var wb := _climb(arb[0], arb[1], arb[2], cb, [])
	var base_a := _score_of(ara[0], ara[1], wa)
	var base_b := _score_of(arb[0], arb[1], wb)
	var sa := _spares(ua, ca, wa)
	var sb := _spares(ub, cb, wb)
	var best: Array = []
	var best_v := 0
	for i in sa:
		for j in sb:
			if int(ara[2][i]) == int(arb[2][j]):
				continue
			var pa: PackedInt32Array = (ara[0] as PackedInt32Array).duplicate()
			var ba: PackedInt32Array = (ara[1] as PackedInt32Array).duplicate()
			var na: PackedInt32Array = (ara[2] as PackedInt32Array).duplicate()
			pa[i] = for_a[0][j]
			ba[i] = arb[1][j]
			na[i] = arb[2][j]
			if not two_a.is_empty():
				pa = _retwin(pa, na, i, int(ara[2][i]), two_a)
			var ga := _score_of(pa, ba, _climb(pa, ba, na, ca, wa)) - base_a
			if ga <= best_v:
				continue
			var pb: PackedInt32Array = (arb[0] as PackedInt32Array).duplicate()
			var bb: PackedInt32Array = (arb[1] as PackedInt32Array).duplicate()
			var nb: PackedInt32Array = (arb[2] as PackedInt32Array).duplicate()
			pb[j] = for_b[0][i]
			bb[j] = ara[1][i]
			nb[j] = ara[2][i]
			if not two_b.is_empty():
				pb = _retwin(pb, nb, j, int(arb[2][j]), two_b)
			var gb := _score_of(pb, bb, _climb(pb, bb, nb, cb, wb)) - base_b
			var v := mini(ga, gb)
			if ga > 0 and gb > 0 and v > best_v:
				best_v = v
				best = [ua[i], ub[j]]
	return best


## 双子の効く席の、札ごとの [1枚のときの点, 2枚そろったときの点]。効かない席は []
func _twos(cids: Array, seat: int) -> Array:
	return [cids.map(func(x): return worth(String(x), seat, 0)), cids.map(func(x): return worth(String(x), seat, 1))] if _twins_at(seat) else []


## at 番の札が替わったあと、そろった相手の点を上げ、片割れになった札の点を下げる。gone＝出ていった札の名前の番号
func _retwin(pv: PackedInt32Array, nv: PackedInt32Array, at: int, gone: int, two: Array) -> PackedInt32Array:
	var left := -1
	var many := 0
	for k in nv.size():
		if k == at:
			continue
		if nv[k] == nv[at]:
			pv[k] = int(two[1][k])
		elif nv[k] == gone:
			left = k
			many += 1
	if many == 1:
		pv[left] = int(two[0][left])
	return pv


## 色の決まりがあるときの1対1：取り替える前と後で、それぞれ色の組から選び直した山の点を比べる（colors.md §6）。
## 使わない色の札は点が付かないので、自然に手放す。先に「もらうだけ」の伸び（出す札の損を見ない上限）で並べ、見込みの高い組から確かめる。
func _best_swap_colored(a: int, b: int) -> Array:
	var ua: Array = uids(a)
	var ub: Array = uids(b)
	ua.sort()
	ub.sort()
	var ca := cids_of(ua)
	var cb := cids_of(ub)
	var A := _sides(ca, color_cap(a), a)
	var B := _sides(cb, color_cap(b), b)
	if int(A.v) == NONE_V or int(B.v) == NONE_V:
		return []
	var sa := _spares(ua, ca, A.ch)
	var sb := _spares(ub, cb, B.ch)
	var up_a := {}
	var up_b := {}
	for j in sb:
		up_a[j] = _val_with(A, String(cb[j]), -1) - int(A.v)
	for i in sa:
		up_b[i] = _val_with(B, String(ca[i]), -1) - int(B.v)
	var pairs: Array = []
	for i in sa:
		for j in sb:
			var up := mini(int(up_a[j]), int(up_b[i]))
			if up > 0 and Cards.base_of(String(ca[i])) != Cards.base_of(String(cb[j])):
				pairs.append([up, i, j])
	pairs.sort_custom(func(x, y):
		if x[0] != y[0]:
			return x[0] > y[0]
		return x[1] < y[1] if x[1] != y[1] else x[2] < y[2])
	var best: Array = []
	var best_v := 0
	for p in pairs:
		if int(p[0]) <= best_v:
			break
		var ga := _val_with(A, String(cb[p[2]]), int(p[1])) - int(A.v)
		if ga <= best_v:
			continue
		var gb := _val_with(B, String(ca[p[1]]), int(p[2])) - int(B.v)
		if gb > best_v:
			best_v = mini(ga, gb)
			best = [ua[p[1]], ub[p[2]]]
	return best


## 色の組ぜんぶ：{sets: [_set_side…], v（いちばん高い点）, ch（その山の添え字）}。
func _sides(cids: Array, cap: int, seat: int = -1) -> Dictionary:
	var out := {"sets": [], "v": NONE_V, "ch": [], "seat": seat}
	for st in Colors.sets(cap):
		var e := _set_side(cids, st, seat)
		out.sets.append(e)
		if int(e.v) > int(out.v):
			out.v = int(e.v)
			out.ch = e.ch
	return out


## cid を1枚もらい、drop 番の札を出した（-1＝出さない）あとの、いちばん高い山の点（色の組から選び直す）。
func _val_with(side: Dictionary, cid: String, drop: int) -> int:
	var c := Cards.color(cid)
	var out := NONE_V
	for e in side.sets:
		var gain: bool = c == "" or (e.set as Array).has(c)
		var at: int = (e.ix as Array).find(drop) if drop >= 0 else -1
		if not gain and at < 0:
			out = maxi(out, int(e.v))
			continue
		var sub: Array = (e.cids as Array).duplicate()
		var warm: Array = e.warm
		if at >= 0 and gain:
			sub[at] = cid
		elif gain:
			sub.append(cid)
		else:
			sub.remove_at(at)
			warm = []
		if _formable(sub):
			out = maxi(out, best_val(sub, warm, 0, int(side.seat)))
	return out


## 出してよい札（もらっていない・箱でない。山の外の札と、山の点の低い札）の添え字。
func _spares(list: Array, cids: Array, ch: Array) -> Array:
	var out: Array = []
	var low: Array = []
	for i in list.size():
		var c: Dictionary = s.cards[int(list[i])]
		if bool(c.got) or String(c.at) == "box":
			continue
		if not ch.has(i):
			out.append(i)
		else:
			low.append(i)
	# 山の札は、点の低いほうから BOT_GIVE_DECK 枚だけ候補にする（ボットの1手が重くならないように）
	var seat := int(s.cards[int(list[0])].own) if not list.is_empty() else -1
	low.sort_custom(func(x, y):
		var px := worth(String(cids[x]), seat)
		var py := worth(String(cids[y]), seat)
		return px < py if px != py else x < y)
	out.append_array(low.slice(0, BOT_GIVE_DECK))
	return out


## ボットが箱の中身に合意するか（§8）：交換のあとの自分の山の点が下がらない。
func bot_likes(seat: int, with: int) -> bool:
	if not can_agree(seat, with):
		return false
	var bx := box(seat, with)
	# 相方チャームの卓（枚数がちがってもよい）：ただであげるのは、自分のチャームに合う札だけ＝組む試合で自分にも返ってくる。ほかの札は、同じ枚数と引きかえ
	if is_mate():
		var plain: Array = (bx[0] as Array).filter(func(u): return not suits(mate_charm(seat), String(s.cards[int(u)].cid), with, false))
		if plain.size() > (bx[1] as Array).size():
			return false
	var now := cids_of(uids(seat))
	var cap := color_cap(seat)
	return best_val(_after(seat, bx[0], bx[1]), [], cap, seat) >= best_val(now, [], cap, seat)


## ボットが「欲しい」を付ける、人 nb の見せ札（無ければ -1）：もらうと山の点がいちばん上がる札。1人の見せ札に BOT_WANTS 枚まで。
var _want_seen := {}      # 同じ見せ札・同じ持ち札を、何度も見積もらないための控え（親の画面だけが使う。決まりの状態ではない）
func _bot_want(seat: int, nb: int) -> int:
	var show := uids(nb, "show")
	var n := 0
	for u in show:
		n += int(wants(int(u)).has(seat))
	if show.is_empty() or n >= BOT_WANTS:
		return -1
	var sig := "%s|%s|%d" % [str(uids(seat)), str(show), n]
	var key := "%d<%d" % [seat, nb]
	if String(_want_seen.get(key, "")) == sig:
		return -1
	var mine := cids_of(uids(seat))
	var cap := color_cap(seat)
	var base := best_val(mine, [], cap, seat)
	var best := -1
	var best_v := BOT_WANT - 1
	for u in show:
		if wants(int(u)).has(seat):
			continue
		var gain := best_val(mine + [String(s.cards[int(u)].cid)], [], cap, seat) - base
		if gain > best_v:
			best_v = gain
			best = int(u)
	if best < 0:
		_want_seen[key] = sig
	return best


## ボットの席の次の行動（無ければ {}）。human＝共通の席ごとに、人が座っているか。
func bot_action(seat: int, human: Array) -> Dictionary:
	if bool(s.timeup):
		return {}
	if packs_left(seat) > 0:
		return {"k": "open", "seat": seat, "all": true}
	var ch := _charm_action(seat, human)
	if not ch.is_empty():
		return ch      # 開けたらすぐ選ぶ（人が決めるときには、となりのチャームがもう見えている）
	if String(s.phase) != "trade":
		return {}
	var mine := bool(s.seats[seat].get("mine", false))      # 人が組みかけた山（切れたまま戻らない人の席）：組み直さない・札を勝手に交換しない
	if bool(s.seats[seat].dirty) and not mine:
		return {"k": "auto", "seat": seat, "show": true}
	if not bool(s.retune) and not bool(s.cut):
		var nbs := [left_of(seat), right_of(seat)]
		if int(s.bt_first) == 1:
			nbs.reverse()
		# ボットどうしの交換（開始の直後。両方の山の点が上がる1対1を各ペア2回まで。左右どちらからかは種で決める）
		if bool(cfg.get("bot_trade", true)) and not mine:
			for nb in nbs:
				if seat < nb and not bool(human[nb]) and packs_left(nb) == 0 and not bool(s.seats[nb].dirty) and not bool(s.seats[nb].get("mine", false)) \
						and int(s.bt[pair_key(seat, nb)]) < _bt_max():
					var sw: Array = [] if (recv_left(seat, nb) == 0 or recv_left(nb, seat) == 0) else _best_swap(seat, nb)
					if sw.is_empty():
						return {"k": "bot_trade", "seat": seat, "with": nb, "give": -1, "take": -1}
					return {"k": "bot_trade", "seat": seat, "with": nb, "give": int(sw[0]), "take": int(sw[1])}
		# 人に「欲しい」を押された見せ札は、その人との箱へ（相手が受け取れる枚数まで）
		for u in uids(seat, "show"):
			for w in wants(int(u)):
				if bool(human[int(w)]) and can_put(seat, int(u), "box", int(w)):
					return {"k": "move", "seat": seat, "uid": int(u), "to": "box", "with": int(w)}
		# 相方チャームの卓：人の見せ札に、自分の山がよくなる札があれば「欲しい」を付ける（声の代わり）
		if is_mate() and not mine:
			for nb in nbs:
				if bool(human[nb]):
					var wu := _bot_want(seat, nb)
					if wu >= 0:
						return {"k": "want", "seat": seat, "uid": wu, "on": true}
		# 人との箱：枚数が合っていて、山の点が下がらないなら合意。下がるなら「足りない」と一言（同じ中身に1回）
		for nb in nbs:
			if not bool(human[nb]) or box_empty(seat, nb):
				continue
			var bx := box(seat, nb)
			var even := trade_max() <= 0 or (bx[0] as Array).size() == (bx[1] as Array).size()      # 枚数が合ってから答える
			if bot_likes(seat, nb):
				if not agreed(seat, nb):
					return {"k": "agree", "seat": seat, "with": nb, "on": true, "v": box_ver(seat, nb)}
			else:
				if agreed(seat, nb):
					return {"k": "agree", "seat": seat, "with": nb, "on": false}
				if even and can_agree(seat, nb):
					if String(s.said.get(pair_key(seat, nb) + ":%d" % seat, "")) != _box_sig(seat, nb):
						return {"k": "say", "seat": seat, "to": nb, "text": "足りない"}
	# 山が 20 枚でなければ組み直す（受け取った札が入ったときなど）
	if count(seat) != deck_size():
		return {"k": "fill", "seat": seat} if mine else {"k": "auto", "seat": seat, "show": true}
	# 人が全員「できた」を押したら、すぐ「できた」
	if not is_ready(seat):
		for p in 4:
			if bool(human[p]) and not is_ready(p):
				return {}
		return {"k": "ready", "seat": seat, "on": true}
	return {}


## 人の席を自動で進めるときの次の行動（通しの確認・シミュ・オンラインの試験用）：開けて、おまかせで組んで、できた。
func pilot_action(seat: int) -> Dictionary:
	if bool(s.timeup):
		return {}
	if packs_left(seat) > 0:
		return {"k": "open", "seat": seat, "all": true}
	var ch := _charm_action(seat, [false, false, false, false])
	if not ch.is_empty():
		return ch
	if String(s.phase) != "trade":
		return {}
	if bool(s.seats[seat].dirty) or count(seat) != deck_size():
		return {"k": "auto", "seat": seat}
	if not is_ready(seat):
		return {"k": "ready", "seat": seat, "on": true}
	return {}


## 親の画面が流す残りの秒（無ければ {}）。local_left＝その画面の時計の残り（秒）。
## 前に流した値から CLOCK_EVERY 秒進んだか、締め切り（60 秒）を越えたか、0 になったら。
func clock_action(seat: int, local_left: float) -> Dictionary:
	if bool(s.timeup):
		return {}
	var l := maxi(0, int(ceilf(local_left)))
	if String(s.phase) == "open":
		if l == 0 or int(s.open_left) - l >= CLOCK_EVERY:
			return {"k": "clock", "seat": seat, "left": l}
		return {}
	if int(s.secs) <= 0 or String(s.phase) != "trade":
		return {}
	if l == 0 or int(s.left) - l >= CLOCK_EVERY or (l <= CUT_SECS and not bool(s.cut) and not bool(s.retune) and int(s.secs) > CUT_SECS):
		return {"k": "clock", "seat": seat, "left": l}
	return {}


## 画面なしで最後まで（シミュ用）。4席ともボット。
static func quick_swap(seed_v: int, over: Dictionary = {}) -> Array:
	return quick_table(seed_v, over).decks


## 同じく、チャーム（席ごとの [自分用, 相方用]。over.charm が 0 なら空）も返す。試合の決まり（cfg.charm）へは、席の順に並べて渡す
static func quick_table(seed_v: int, over: Dictionary = {}) -> Dictionary:
	var b = load("res://src/tag/swap.gd").new()
	b.log_on = false
	b.setup(seed_v, "swap", over)
	var human := [false, false, false, false]
	var guard := 0
	while not b.finished(human) and guard < 4000:
		guard += 1
		var moved := false
		for seat in 4:
			var a: Dictionary = b.bot_action(seat, human)
			if not a.is_empty() and b.apply(a):
				moved = true
		if not moved:
			break
	return {"decks": b.decks() if b.finished(human) else [], "charms": b.charms()}
