extends RefCounted
## 拡張の窓口。ext_list.gd の各モジュール（src/tag/ext/*.gd）を起動時に1つずつ作り、
## 「どのモジュールがどの口を持つか」を表にしておく（毎回 has_method を引かない。口を持つモジュールが無ければ、呼び出しは空の繰り返しだけ）。
## 口の名前と引数は src/tag/ext/_template.gd。ルール（game.gd）・札（cards.gd）・ボット（bot.gd）がここを呼ぶ。
## モジュールは状態を持たない。ルールの状態は全部 g.s（駒は u.flags、手番の中は s.teams[t].turn・s.seats[i].turn）に置く。

const ExtList = preload("ext_list.gd")

const HOOKS := ["cond", "summoned", "can_attack", "max_attacks", "attack_targets", "targetable", "before_attack", "counter",
	"damage", "damaged", "face_damaged", "lethal", "gain", "after_attack", "died", "turn_start", "turn_end", "played",
	"op", "targets", "pick_list", "unit_value", "card_rate", "team_value", "before_best", "attack_note", "mate_say",
	"face_damage", "king_down", "sprung", "ride", "op_value", "play_op", "triggered", "after_play", "start_board", "next_team", "settle_entries", "unit_changed",
	"play_block", "redirect_unit", "unit_left"]

static var _h: Dictionary = {}       # 口 → その口を持つモジュールの並び（下の _<口> と同じ中身）
static var _pool_hooks: Dictionary = {}   # 使う箱だけで呼ぶ口。定義・カードの値打ちはどの箱からでも読める。
static var _cond: Array = []
static var _summoned: Array = []
static var _can_attack: Array = []
static var _max_attacks: Array = []
static var _attack_targets: Array = []
static var _targetable: Array = []
static var _before_attack: Array = []
static var _counter: Array = []
static var _damage: Array = []
static var _damaged: Array = []
static var _face_damaged: Array = []
static var _lethal: Array = []
static var _gain: Array = []
static var _after_attack: Array = []
static var _died: Array = []
static var _turn_start: Array = []
static var _turn_end: Array = []
static var _played: Array = []
static var _op: Array = []
static var _targets: Array = []
static var _pick_list: Array = []
static var _unit_value: Array = []
static var _card_rate: Array = []
static var _team_value: Array = []
static var _before_best: Array = []
static var _attack_note: Array = []
static var _mate_say: Array = []
static var _face_damage: Array = []
static var _king_down: Array = []
static var _sprung: Array = []
static var _ride: Array = []
static var _op_value: Array = []
static var _play_op: Array = []
static var _triggered: Array = []
static var _after_play: Array = []
static var _kw: Dictionary = {}      # キーワード → {name, desc, mark, value}
static var _trig: Dictionary = {}    # 条件のキー → {name, desc}
static var _trig_keys: Array = []
static var _words := {"ops": [], "targets": [], "fx": []}   # モジュールの words() が名乗る効果 op・対象の言葉・札の効果欄のキー（札の検査に使う）
static var _fx_rate: Dictionary = {}     # 拡張の効果欄のキー → Cards.rate での重み（words() の fx_rate。既定 0.6）
static var _kw_unit: Dictionary = {}    # キーワード → [定数, 攻撃力あたり, 体力あたり(, 駒のこの値が真のときだけ)]（盤の駒の値打ち）
static var _kw_rate: Dictionary = {}    # キーワード → [定数, 攻撃力あたり, 体力あたり]（札の目安）
static var _kw_attacks: Dictionary = {}  # キーワード → 1手番に増える攻撃の回数（kw_defs の attacks）
static var _kw_no_counter: Array = []    # 攻撃するとき反撃を受けないキーワード（kw_defs の no_counter）
static var _kw_taunt: Array = []         # 相手はこれを持つ駒を先に攻撃しなければならない（kw_defs の taunt）
static var _kw_deadly: Array = []        # これを持つ駒がダメージを与えた駒は倒れる（kw_defs の deadly）
static var _kw_down: Array = []          # これを持つ駒は伏せて出せる（kw_defs の down）
static var _kw_ride: Array = []          # これを持つ駒は味方の駒に乗せて出せる（kw_defs の ride）


static func _static_init() -> void:
	for h in HOOKS:
		_h[h] = []
	for script in ExtList.LIST:
		var m = script.new()
		var word := String(m.pool_word()) if m.has_method("pool_word") else ""
		for h in HOOKS:
			if not m.has_method(h):
				continue
			if word == "" or h in ["op_value", "card_rate"]:
				_h[h].append(m)
			else:
				if not _pool_hooks.has(word):
					_pool_hooks[word] = []
				_pool_hooks[word].append([h, m])
		if m.has_method("kw_defs"):
			var d: Dictionary = m.kw_defs()
			for k in d:
				_kw[k] = d[k]
				# value＝数（両方に同じ定数）か、unit・rate＝[定数, 攻撃力あたり, 体力あたり]
				var val = d[k].get("value", 0.0)
				var vv: Array = [float(val), 0.0, 0.0] if not (val is Array) else val
				var un: Array = d[k].get("unit", vv)
				var ra: Array = d[k].get("rate", vv)
				if un.size() >= 3 and (float(un[0]) != 0.0 or float(un[1]) != 0.0 or float(un[2]) != 0.0):
					_kw_unit[k] = un
				if int(d[k].get("attacks", 0)) != 0:
					_kw_attacks[k] = int(d[k].attacks)
				if bool(d[k].get("no_counter", false)):
					_kw_no_counter.append(k)
				if bool(d[k].get("taunt", false)):
					_kw_taunt.append(k)
				if bool(d[k].get("deadly", false)):
					_kw_deadly.append(k)
				if bool(d[k].get("down", false)):
					_kw_down.append(k)
				if bool(d[k].get("ride", false)):
					_kw_ride.append(k)
				if ra.size() >= 3 and (float(ra[0]) != 0.0 or float(ra[1]) != 0.0 or float(ra[2]) != 0.0):
					_kw_rate[k] = ra
		if m.has_method("words"):
			var w: Dictionary = m.words()
			_words.ops.append_array(w.get("ops", []))
			_words.targets.append_array(w.get("targets", []))
			for k in w.get("fx", []):
				_words.fx.append(String(k))
				_fx_rate[String(k)] = float(w.get("fx_rate", 0.6))
		if m.has_method("trig_defs"):
			var t: Dictionary = m.trig_defs()
			for k in t:
				if not _trig.has(k):
					_trig_keys.append(k)
				_trig[k] = t[k]
	_cond = _h["cond"]
	_summoned = _h["summoned"]
	_can_attack = _h["can_attack"]
	_max_attacks = _h["max_attacks"]
	_attack_targets = _h["attack_targets"]
	_targetable = _h["targetable"]
	_before_attack = _h["before_attack"]
	_counter = _h["counter"]
	_damage = _h["damage"]
	_damaged = _h["damaged"]
	_face_damaged = _h["face_damaged"]
	_lethal = _h["lethal"]
	_gain = _h["gain"]
	_after_attack = _h["after_attack"]
	_died = _h["died"]
	_turn_start = _h["turn_start"]
	_turn_end = _h["turn_end"]
	_played = _h["played"]
	_op = _h["op"]
	_targets = _h["targets"]
	_pick_list = _h["pick_list"]
	_unit_value = _h["unit_value"]
	_card_rate = _h["card_rate"]
	_team_value = _h["team_value"]
	_before_best = _h["before_best"]
	_attack_note = _h["attack_note"]
	_mate_say = _h["mate_say"]
	_face_damage = _h["face_damage"]
	_king_down = _h["king_down"]
	_sprung = _h["sprung"]
	_ride = _h["ride"]
	_op_value = _h["op_value"]
	_play_op = _h["play_op"]
	_triggered = _h["triggered"]
	_after_play = _h["after_play"]


static func set_pool_hooks(word: String, enabled: bool) -> void:
	for pair in _pool_hooks.get(word, []):
		var modules: Array = _h[pair[0]]
		if enabled:
			if not modules.has(pair[1]):
				modules.append(pair[1])
		else:
			modules.erase(pair[1])



static func has(hook: String) -> bool:
	return not (_h[hook] as Array).is_empty()


# ---------------------------------------------------------------- 言葉
static func kw_def(k: String) -> Dictionary:
	return _kw.get(k, {})


static func trig_def(t: String) -> Dictionary:
	return _trig.get(t, {})


## 知っている「条件つきの効果」のキー（モジュールの順。link が先頭）。
static func trig_keys() -> Array:
	return _trig_keys


## モジュールが足した効果 op と対象の言葉 {ops, targets}。
static func words() -> Dictionary:
	return _words


## 伏せて出せる札か（kw_defs の down を持つキーワードがある駒）。
static func can_down(c: Dictionary) -> bool:
	if String(c.kind) != "m":
		return false
	for k in _kw_down:
		if (c.kw as Array).has(k):
			return true
	return false


## 味方の駒に乗せて出せる札か（kw_defs の ride を持つキーワードがある駒）。
static func can_ride(c: Dictionary) -> bool:
	if String(c.kind) != "m":
		return false
	for k in _kw_ride:
		if (c.kw as Array).has(k):
			return true
	return false


## 拡張の効果 op 1つの値打ち（ドラフトの目安。最初に 0 でない答えを返したモジュール）。
static func op_value(op: Array) -> float:
	for m in _op_value:
		var r: float = m.op_value(op)
		if r != 0.0:
			return r
	return 0.0


## 盤の駒のキーワードの値打ち（kw_defs の unit / value）。
static func kw_unit_value(u: Dictionary) -> float:
	var v := 0.0
	for k in u.kw:
		var d = _kw_unit.get(k)
		if d != null and (d.size() < 4 or bool(u.get(d[3], false))):
			v += float(d[0]) + float(u.atk) * float(d[1]) + float(u.hp) * float(d[2])
	return v


## 札のキーワードの値打ち（kw_defs の rate / value。駒だけ）。
static func kw_rate_value(c: Dictionary) -> float:
	if String(c.kind) != "m":
		return 0.0
	var v := 0.0
	for k in c.kw:
		var d = _kw_rate.get(k)
		if d != null:
			v += float(d[0]) + float(c.atk) * float(d[1]) + float(c.hp) * float(d[2])
	return v


# ---------------------------------------------------------------- 口
## 条件が合うか：1／0。どのモジュールも知らない言葉なら 0。
static func cond(g, name: String, seat: int, c: Dictionary, ctx: Dictionary) -> int:
	for m in _cond:
		var r: int = m.cond(g, name, seat, c, ctx)
		if r >= 0:
			return r
	return 0


static func summoned(g, u: Dictionary, c: Dictionary) -> void:
	for m in _summoned:
		m.summoned(g, u, c)


static func can_attack(g, u: Dictionary) -> bool:
	for m in _can_attack:
		if not m.can_attack(g, u):
			return false
	return true


static func max_attacks(g, u: Dictionary, n: int) -> int:
	for k in _kw_attacks:
		if (u.kw as Array).has(k):
			n += int(_kw_attacks[k])
	for m in _max_attacks:
		n = m.max_attacks(g, u, n)
	return n


static func attack_targets(g, u: Dictionary, list: Array) -> Array:
	if not _kw_taunt.is_empty():
		var guards: Array = []
		for e in g.board(1 if int(u.owner) < 2 else 0):
			for k in _kw_taunt:
				if (e.kw as Array).has(k):
					if list.has(int(e.uid)):
						guards.append(int(e.uid))
					break
		if not guards.is_empty():
			list = guards
	for m in _attack_targets:
		list = m.attack_targets(g, u, list)
	return list


static func targetable(g, u: Dictionary, by_seat: int) -> bool:
	for m in _targetable:
		if not m.targetable(g, u, by_seat):
			return false
	return true


static func before_attack(g, u: Dictionary, target: int) -> void:
	for m in _before_attack:
		m.before_attack(g, u, target)


## false＝攻撃した側は反撃を受けない（どれか1つでも false なら受けない）。
static func counter(g, u: Dictionary, d: Dictionary) -> bool:
	for k in _kw_no_counter:
		if (u.kw as Array).has(k):
			return false
	for m in _counter:
		if not m.counter(g, u, d):
			return false
	return true


static func damage(g, src: Dictionary, u: Dictionary, n: int) -> int:
	for m in _damage:
		n = m.damage(g, src, u, n)
	return n


static func damaged(g, src: Dictionary, u: Dictionary, n: int) -> void:
	if not src.is_empty():
		for k in _kw_deadly:
			if (src.kw as Array).has(k):
				u.hp = mini(int(u.hp), 0)
				break
	for m in _damaged:
		m.damaged(g, src, u, n)


static func face_damaged(g, src: Dictionary, team: int, n: int) -> void:
	for m in _face_damaged:
		m.face_damaged(g, src, team, n)


## 王が受ける量を変える（0 なら何も起きない＝与えたことにもならない）。src＝与えた駒（効果・疲労なら {}）。
static func face_damage(g, src: Dictionary, team: int, n: int) -> int:
	for m in _face_damage:
		n = m.face_damage(g, src, team, n)
	return n


## 王の体力が 0 以下になった（勝敗を決める直前）。体力を 1 以上に戻せば、試合は続く。
static func king_down(g, team: int) -> void:
	for m in _king_down:
		m.king_down(g, team)


## 罠が開いて、効果が終わった直後。seat＝伏せた人。
static func sprung(g, seat: int, cid: String) -> void:
	for m in _sprung:
		m.sprung(g, seat, cid)


## 騎乗：駒を出すかわりに、味方の駒 uid に乗せる。戻り値は合体した駒の uid（乗せられなければ 0）。
static func ride(g, seat: int, c: Dictionary, uid: int) -> int:
	for m in _ride:
		return int(m.ride(g, seat, c, uid))
	return 0


## true＝倒れるのを1回防いだ（最初に true を返したモジュールで止まる）。
static func lethal(g, u: Dictionary) -> bool:
	for m in _lethal:
		if m.lethal(g, u):
			return true
	return false


## 効果でキーワード k を得たとき。true＝もう持っていても掛け直した（出来事を出す）。
static func gain(g, u: Dictionary, k: String) -> bool:
	var r := false
	for m in _gain:
		if m.gain(g, u, k):
			r = true
	return r


static func after_attack(g, u: Dictionary, target: int, killed: bool, excess: int) -> void:
	for m in _after_attack:
		m.after_attack(g, u, target, killed, excess)


static func died(g, u: Dictionary, killer: int) -> void:
	for m in _died:
		m.died(g, u, killer)


static func turn_start(g, team: int) -> void:
	for m in _turn_start:
		m.turn_start(g, team)


static func turn_end(g, team: int) -> void:
	for m in _turn_end:
		m.turn_end(g, team)


static func played(g, seat: int, c: Dictionary, uid: int) -> void:
	for m in _played:
		m.played(g, seat, c, uid)


## 芯の知らない効果 op。どれかが行ったら true。
static func op(g, o: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary = {}) -> bool:
	if not play_fx.is_empty():
		for m in _play_op:
			if m.play_op(g, o, seat, self_uid, picked, play_fx):
				return true
	for m in _op:
		if m.op(g, o, seat, self_uid, picked):
			return true
	return false


static func triggered(g, name: String, seat: int, uid: int) -> void:
	for m in _triggered:
		m.triggered(g, name, seat, uid)


static func after_play(g, seat: int, play_fx: Dictionary) -> void:
	for m in _after_play:
		m.after_play(g, seat, play_fx)


## 芯の知らない対象の言葉 → Array（だれも知らなければ []）。
static func targets(g, who: String, seat: int, self_uid: int, picked: int) -> Array:
	for m in _targets:
		var r = m.targets(g, who, seat, self_uid, picked)
		if r != null:
			return r
	return []


## 芯の知らない選ぶ対象（pick_…）→ 選べる対象の Array（だれも知らなければ []）。
static func pick_list(g, pick: String, seat: int) -> Array:
	for m in _pick_list:
		var r = m.pick_list(g, pick, seat)
		if r != null:
			return r
	return []


static func unit_value(g, u: Dictionary) -> float:
	var v := kw_unit_value(u)
	for m in _unit_value:
		v += m.unit_value(g, u)
	return v


static func card_rate(c: Dictionary) -> float:
	var v := kw_rate_value(c)
	for m in _card_rate:
		v += m.card_rate(c)
	return v


## チームまるごとの値打ち（前借り・差し入れ・持ち越しなど、駒に乗らないもの）。Bot.evaluate が味方ぶんを足し、敵ぶん×1.05 を引く。
static func team_value(g, team: int) -> float:
	var v := 0.0
	for m in _team_value:
		v += m.team_value(g, team)
	return v


## 拡張が名乗った札の効果欄のキー（words() の fx）。
static func fx_keys() -> Array:
	return _words.fx


## 攻撃先の一言（表示だけ）：駒 u で target を攻撃しようとしているとき、その相手のそばに出す短い言葉 {text, style}。口を持つ拡張の最初の空でないもの（無ければ {}）。
## style＝"good"（得：緑の実線）｜"warn"（注意：こちらも倒れる・狙えない理由。琥珀の点線）。画面は字を見て分けない（astra r3）。
## legal＝その相手を今攻撃できるか（画面は、攻撃できる相手ごとに true、狙えない相手に触れたとき false で呼ぶ）。
static func attack_note(g, u: Dictionary, target: int, legal: bool) -> Dictionary:
	for m in _attack_note:
		var r: Dictionary = m.attack_note(g, u, target, legal)
		if not r.is_empty():
			return r
	return {}


## 相方のひとこと（表示だけ）：味方の手番の頭に、ボットの席 seat が人に言いたい一言。口を持つ拡張の最初の空でない文。
## next＝卓が手番の頭に一度だけ読んだ、ボットの次の手（Bot.best の形 {k, seat, hi, cid, target, [down]}。打つ手が無ければ {}）。
## 次の手についての約束（「最初の1枚は任せて。」など）は、この手に合わせて言う（astra r3）。
static func mate_say(g, seat: int, next: Dictionary) -> String:
	for m in _mate_say:
		var r := String(m.mate_say(g, seat, next))
		if r != "":
			return r
	return ""
