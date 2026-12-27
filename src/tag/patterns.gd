extends RefCounted
## パターン＝「どの箱（札の組）で・どのルールで遊ぶか」に名前を付けたもの。題の画面と待ち合わせで選ぶ。
## 足すときは LIST に1行（合流でぶつからないよう、1パターン1行で書く）。
##   pool＝箱の id（src/tag/pools/<id>.gd）。rules＝Game.CFG への上書き。by＝作った人（Fable・Codex など。画面に出す）。
##   builds＝選べるデッキの作り方。40枚の箱は ["preset"] だけ。status＝"ok" 遊べる／"wip" 作りかけ（LAB で出す）。
##   kws＝そのパターンで新しく試すキーワードや決まりの名前（題の画面の札に出す短い言葉。3つまで）。

const Cards = preload("cards.gd")
const Lab = preload("lab.gd")
const Game = preload("game.gd")      # いつもの決まり（Game.CFG）を、画面の「ふだんは」に使う

const LIST := [
	{"id": "night_k", "name": "血盟", "pool": "night_k", "rules": {}, "by": "Opus 5.6", "kws": ["突撃", "連携", "血を払う"], "note": "王の血を分け合い、誓いを果たす。", "builds": ["preset", "swap"], "status": "ok"},
	{"id": "night_u", "name": "満潮", "pool": "night_u", "rules": {}, "by": "Claude Code", "kws": ["浮上", "貫通", "連撃"], "note": "浮上を待ち、二人で潮を引き寄せる。", "builds": ["preset", "swap", "sealed"], "status": "ok"},
	{"id": "night_s", "name": "凶星", "pool": "night_s", "rules": {}, "by": "Claude Code", "kws": ["めくる", "なだれ", "土壇場"], "note": "相方の山札をめくり、土壇場でひっくり返す。", "builds": ["preset", "swap", "sealed"], "status": "ok"},
	{"id": "charm", "name": "チャームの試作", "pool": "night_k", "rules": {"life": 30, "hand_second": 3}, "by": "Claude Code", "kws": ["突撃", "連携", "血を払う"], "note": "第四弾の下じき。1人1つのチャームが、相方の札だけを強くする。", "builds": ["swap"], "status": "ok"},
	{"id": "v040", "name": "いつもの箱", "pool": "v040", "rules": {}, "by": "", "kws": ["連携"], "note": "ver0.4.0 と同じ100枚。くらべるための基準。", "builds": ["preset", "sealed", "taba", "draft", "round", "swap"], "status": "ok"},
	{"id": "steal", "name": "横取りの卓", "pool": "v040", "rules": {"steal_rights": 2, "hand_second": 3}, "by": "", "kws": ["横取り権"], "note": "敵が出した大きな駒を奪う権利が、チームで2回。", "builds": ["preset", "sealed", "taba", "draft", "round", "swap"], "status": "ok"},
	{"id": "order", "name": "順番の箱", "pool": "order", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["先陣", "締め", "挟撃"], "note": "どっちが先に出す？　どっちが先に殴る？", "builds": ["preset"], "status": "ok"},
	#
	{"id": "purse", "name": "財布の箱", "pool": "purse", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["前借り", "差し入れ", "倹約"], "note": "相方に渡す？　使い切る？　最後の1を残す？", "builds": ["preset"], "status": "ok"},
	#
	{"id": "clash", "name": "戦いの箱", "pool": "clash", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["奇襲", "貫通", "道連れ"], "note": "その敵、どっちが倒す？　反撃と王に通る点を二人で読む。", "builds": ["preset"], "status": "ok"},
	#
	{"id": "edge", "name": "崖っぷちの箱", "pool": "edge", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["契約", "逆境", "救護"], "note": "王のライフを2払う前に、相方の一手を聞こう。", "builds": ["preset"], "status": "ok"},
	#
	{"id": "time", "name": "時間の箱", "pool": "time", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["夜明け", "残り火", "夜番"], "note": "次の手番まで守るか、今のうちに倒してもらうか。", "builds": ["preset"], "status": "ok"},
	#
	{"id": "polish", "name": "磨いた箱", "pool": "polish", "rules": {}, "by": "Codex 6.3 astra", "kws": ["号令", "差し入れ"], "note": "相方にゴールドを渡し、出たばかりの駒に突撃を与えて攻める。", "builds": ["preset", "sealed", "taba", "draft", "round", "swap"], "status": "ok"},
	#
	# --- duo（この行を自分の1行に置きかえる。ほかの行は触らない）
	#
	{"id": "secret", "name": "内緒の箱", "pool": "secret", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["罠", "伏せ", "耳打ち"], "note": "罠を使わずに見送った間が、次の一手を二人で組み直す手がかりになるか。", "builds": ["preset"], "status": "ok"},
	#
	{"id": "bond", "name": "絆の箱", "pool": "bond", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["共闘", "身代わり", "引き継ぎ"], "note": "その駒、守ろうか？　それとも次はこっちで使う？", "builds": ["preset"], "status": "ok"},
	#
	{"id": "encore", "name": "二戦の箱", "pool": "encore", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["初戦", "再戦", "奇襲"], "note": "左の人と守った駒で、今度は右の人と攻める。", "builds": ["swap", "preset", "sealed", "taba", "draft", "round"], "status": "ok"},
	{"id": "hue", "name": "五色の箱", "pool": "hue", "rules": {}, "by": "6.3 astra＋Fable", "kws": ["山は2色まで"], "note": "山は二色まで。使わない色の切り札をどちらの隣へ渡す？", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	# --- 五夜の箱（同じ4人で a → e と遊んでいく。各150種。design/sets/README.md）
	{"id": "night_a", "name": "第一夜 はじまりの国", "pool": "night_a", "rules": {}, "by": "6.3 astra＋Opus 5.6", "kws": ["連携", "山は2色まで"], "note": "どっちが先に出す？　相方が先に札を出せば、自分の「連携」が働く。", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	{"id": "night_b", "name": "第二夜 月夜の王冠", "pool": "night_b", "rules": {}, "by": "6.3 astra＋Opus 5.6", "kws": ["王冠", "戴冠", "貫通"], "note": "王冠、どっちが取る？　守れる？", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	{"id": "night_c", "name": "第三夜 真夜中の縁日", "pool": "night_c", "rules": {}, "by": "6.3 astra＋Opus 5.6", "kws": ["飴玉", "にぎわい3", "連撃"], "note": "あと1枚、何かある？", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	{"id": "night_d", "name": "第四夜 冥府の晩餐", "pool": "night_d", "rules": {}, "by": "6.3 astra＋Opus 5.6", "kws": ["捧げる", "弔い", "吸血"], "note": "その駒、もらっていい？", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	{"id": "night_e", "name": "第五夜 竜と迷宮", "pool": "night_e", "rules": {}, "by": "6.3 astra＋Opus 5.6", "kws": ["宝", "罠", "騎乗"], "note": "宝と罠、どうする？　竜に乗っていい？", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	# --- 看取られた太陽（五夜とは別の、1箱だけの世界。design/mitori/）
	{"id": "night_m", "name": "看取られた太陽", "pool": "night_m", "rules": {}, "by": "Opus 5.6＋6.3 astra", "kws": ["目配せ", "数え3", "石にする"], "note": "お天道様は、もう見ていない。だから、ふたりで見る。相方のすぐあとに出すと「目配せ」、味方の駒がちょうど N 体なら「数え N」。", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	# >>> boxes（tools/box.py が書く。手で直さない）
	{"id": "mihon", "name": "見本の箱", "pool": "mihon", "rules": {}, "by": "見本", "kws": ["突撃", "守護", "不屈"], "note": "書き方の見本。血盟から40枚。", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	{"id": "tameshi", "name": "<b>試し|の箱", "pool": "tameshi", "rules": {}, "by": "見本", "kws": ["突撃", "守護", "不屈"], "note": "書き方の見本。血盟から40枚。", "builds": ["swap", "preset", "sealed"], "status": "ok"},
	# <<< boxes
]


## 自分のマナが無かったころ（ver0.16.1 まで）の決まり。部屋のつまみ「自分のマナ」を「なし」にしたとき、箱の決まりの上に重ねる
## （マナの始まりと後攻の埋め合わせも、いっしょに元へ戻す）。箱の id → 作り方 → 上書き。作り方が無ければ "preset"。
## ここに無い箱（財布・二戦・五色・五夜・看取られた太陽）は、はじめから自分のマナ 1 だったので、つまみは自分のマナだけを消す。
const SHARED_ONLY := {
	"night_k": {"preset": {"mana_first": 2, "second_coin": 3, "coins": 0, "hand_second": 4}, "swap": {"mana_first": 2, "second_coin": 1, "coins": 0, "hand_second": 4}, "sealed": {"mana_first": 2, "second_coin": 1, "coins": 0, "hand_second": 4}},
	"v040": {"preset": {"second_coin": 2, "coins": 0, "hand_second": 4}},
	"order": {"preset": {"second_coin": 3, "coins": 0}},
	"clash": {"preset": {"second_coin": 2, "coins": 0, "hand_second": 4}},
	"edge": {"preset": {"second_coin": 3, "coins": 0}},
	"time": {"preset": {"second_coin": 2, "coins": 0, "hand_second": 4}},
	"polish": {"preset": {"second_coin": 2, "coins": 0, "hand_second": 4}},
	"secret": {"preset": {"second_coin": 2, "coins": 0, "hand_second": 4}},
	"bond": {"preset": {"second_coin": 3, "coins": 0}},
}
## 「チャームの試作」で、つまみを「2つ持つ」形（1・2）にしたときの数字。その形で合わせた物（design/charm/README.md）
const CHARM_TWO := {"life": 35, "hand_second": 4}
## 無くしたパターン → 代わり（設定に残っている人のため）。own1「いつもの箱＋自分のマナ」は、いつもの箱と同じになった。
const RENAMED := {"own1": "v040"}


static func ids() -> Array:
	var out: Array = []
	for d in LIST:
		out.append(String(d.id))
	return out


## 無い id なら最初のパターンを返す。
static func get_def(id: String) -> Dictionary:
	for d in LIST:
		if String(d.id) == id:
			return d
	return LIST[0]


## 箱を切り替えて、その試合のルールの上書き（Game.setup の over に足すもの）を返す。Game.setup の前に呼ぶ。
## 上書きは「箱に付いてくる決まり（箱の RULES）」に「パターンの rules」を重ねたもの（パターンが勝つ）。
static func apply(id: String, build: String = "preset") -> Dictionary:
	var d := get_def(id)
	Cards.use(String(d.pool))
	var out := Cards.pool_rules(build)
	for k in d.rules:
		out[k] = d.rules[k]
	return out


## apply に、部屋のつまみの上書き（RoomOpts.rules_over の戻り）を重ねたもの。試合はこれで始める。
static func apply_room(id: String, build: String, room: Dictionary) -> Dictionary:
	var out := apply(id, build)
	if int(room.get("personal_mana", -1)) == 0:
		var old: Dictionary = SHARED_ONLY.get(String(get_def(id).pool), {})
		out.merge(old.get(build, old.get("preset", {})), true)
	out.merge(room, true)
	if Cards.pool_id() == "night_u":
		Cards.next_tide_again = bool(room[Lab.TIDE_AGAIN]) if room.has(Lab.TIDE_AGAIN) else bool(Lab.val(Lab.TIDE_AGAIN))
		out[Lab.TIDE_AGAIN] = Cards.next_tide_again
	else:
		out.erase(Lab.TIDE_AGAIN)
	return out


# ---------------------------------------------------------------- 画面の読み口（題・待ち合わせ・「この箱のことば」）
## ルールの上書き（rules のキー）に付ける、画面用の名前と1文。足すときは1キー1行で。
## 文の %s には、そのパターンの値が入る（真偽の決まりは %s を書かない）。ここに無いキーは、キーと値をそのまま出す。
## 数の決まりは、いつもの値（Game.CFG）とちがえば「（ふだんは N）」を足す（rule_desc）。後攻の最初のマナは、出来上がりの数で書く。
const RULE_NAME := {
	"personal_mana": "自分のゴールド",
	"life": "王のライフ",
	"mana_first": "最初のゴールド",
	"mana_max": "ゴールドの上限",
	"hand_first": "先攻の手札",
	"hand_second": "後攻の手札",
	"second_mana": "後攻のゴールド",
	"second_coin": "後攻の最初のゴールド",
	"coins": "後攻のコイン",
	"board_max": "場の広さ",
	"hand_max": "手札の上限",
	"shared_units": "駒は二人のもの",
	"steal_rights": "横取り権",
	"trap_max": "罠の数",
	"colors": "山は%s色まで",
}
const RULE_DESC := {
	"personal_mana": "共有のゴールドとは別に、その人だけが使えるゴールドが毎手番 %s（持ち越さない）。",
	"life": "王のライフは %s から始まる。",
	"mana_first": "最初の手番のゴールドは %s。",
	"mana_max": "ゴールドは %s まで増える。",
	"hand_first": "先に動くチームは、最初の手札が1人 %s 枚。",
	"hand_second": "後から動くチームは、最初の手札が1人 %s 枚。",
	"second_mana": "後から動くチームは、毎手番ゴールドが %s 多い。",
	"second_coin": "後から動くチームの最初の手番は、ゴールドが %s。",
	"coins": "後から動くチームは、コインを%s持って始める（0ゴールド。使った手番だけ、共有ゴールド+1）。",
	"board_max": "場に出せる駒は、チームで %s 体まで。",
	"hand_max": "手札は %s 枚まで。",
	"shared_units": "相方が出した駒も、自分で動かせる。",
	# 横取りされても「出した1枚」（12-17 astra-lead r2 ②・B3）：戻るのはマナだけ。奪われた札自身の「出たとき」・条件の効果は起きない
	"steal_rights": "敵がコスト4以上の駒を出したとき、チームで試合に %s 回、その駒を奪える。奪われた側にはゴールドが戻り、奪われた札は出した扱い（相方の連携は成立する）。",
	"trap_max": "伏せて置ける罠は、チームで %s 枚まで。",
	"colors": "山に入れられる色は%sつまで。無色は数えない。",
}
## 「（ふだんは N）」に付ける数え方（無いキーは数だけ）。
const RULE_UNIT := {"hand_first": " 枚", "hand_second": " 枚", "hand_max": " 枚", "board_max": " 体", "trap_max": " 枚"}
## 画面に出さない上書き（釣り合いを取るための裏の数字）。
const RULE_HIDE := ["first_mana_cut", "tide_again"]
## キーワードでも条件でもない、札に動きをじかに書いた効果の呼び名（パターンの kws に書く名前）の1文。
## 箱の言葉（Cards.kw_name・trig_name）に同じ名前があれば、そちらが先。足すときは1語1行で。
const WORD_DESC := {
	"号令": "駒1体に突撃を与えて、今起こす。起きている駒なら、攻撃が1回増える。",
	"差し入れ": "この手番に、相方だけが使えるゴールドを渡す（相方は共有のゴールドより先に払う）。",
}


## 新しく足した物（題の画面と待ち合わせに「新」を出す）。前から遊んでいる人がこの版を初めて開いたときだけ、NEW_PICK を選んでおく
## （はじめての人は LIST の先頭と、用意された山）。空にすれば何も起きない。
const NEW_VER := "v0220"
const NEW_PATTERNS := ["night_u", "night_s", "charm"]
const NEW_BUILDS := []
const NEW_PICK := {"pattern": "night_u", "build": "preset"}


static func is_new(id: String) -> bool:
	return NEW_PATTERNS.has(id)


static func build_is_new(mode: String) -> bool:
	return NEW_BUILDS.has(mode)


## 新しい版を初めて開いた人に選んでおく物（選ばないときは空）。seen＝保存してある「見た版」、played＝前から遊んでいる。
static func new_pick(seen: String, played: bool) -> Dictionary:
	if seen == NEW_VER or not played:
		return {}
	var np := String(NEW_PICK.get("pattern", ""))
	var nb := String(NEW_PICK.get("build", ""))
	if not has(np) or not builds_of(np).has(nb):
		return {}
	return {"pattern": np, "build": nb}


static func default_id() -> String:
	return String(LIST[0].id)


static func has(id: String) -> bool:
	return ids().has(id)


static func name_of(id: String) -> String:
	return String(get_def(id).get("name", id))


## 題の画面と待ち合わせに並べるパターン。作りかけ（status "wip"）は show_wip のときだけ。keep＝いま選んでいる id（作りかけでも残す）。
static func shown(show_wip: bool, keep: String = "") -> Array:
	var out: Array = []
	for d in LIST:
		if show_wip or String(d.get("status", "ok")) != "wip" or String(d.id) == keep:
			out.append(d)
	return out


## そのパターンで選べるデッキの作り方（何も書いていなければ、用意された山だけ）。
static func builds_of(id: String) -> Array:
	var b: Array = get_def(id).get("builds", [])
	return ["preset"] if b.is_empty() else b.duplicate()


## 名前に値が入る決まり（「山は2色まで」）は、value を渡すとその数で出す。
static func rule_name(key: String, value = null) -> String:
	var nm := String(RULE_NAME.get(key, key))
	if not nm.contains("%s"):
		return nm
	return nm % ("2" if value == null else _num_text(value))


## 画面や紙に出さない上書きか（裏の数字と、試合の素の値と同じ値。例：自分のマナ 0・後攻のマナ +0）。
static func quiet(key: String, value) -> bool:
	if RULE_HIDE.has(key) or (key == "colors" and int(value) <= 0):
		return true
	if key == "second_coin" and int(value) == 0:
		return true
	return key != "second_coin" and Game.CFG.has(key) and str(Game.CFG[key]) == str(value)   # 後攻の最初のマナは、ほかの決まりと合わせた数なので出す


## over＝その試合の上書きぜんぶ（apply の戻り）。ほかのキーと合わせて読む文（後攻の最初のマナ）に使う。
static func rule_desc(key: String, value, over: Dictionary = {}) -> String:
	if key == "second_coin":
		return _first_mana_desc(over.merged({key: value}, true))
	if key == "coins":
		return String(RULE_DESC.coins) % ("1人1枚ずつ" if int(value) >= 2 else "どちらか1人が1枚")
	var v := _num_text(value)
	if not RULE_DESC.has(key):
		return "%s＝%s" % [key, v]
	var t := String(RULE_DESC[key])
	t = t % v if t.contains("%s") else t
	# いつもの値とちがう数なら「（ふだんは N）」（いつもが 0・切の決まりは、足さない）
	var usual = Game.CFG.get(key)
	if (usual is int or usual is float) and float(usual) != 0.0 and (value is int or value is float) and not is_equal_approx(float(value), float(usual)):
		t = t.trim_suffix("。") + "（ふだんは %s%s）。" % [_num_text(usual), String(RULE_UNIT.get(key, ""))]
	return t


## 後攻チームの最初の手番に使えるマナ（出来上がりの数。自分のマナがあれば、共有＋自分）。
static func _first_mana_desc(over: Dictionary) -> String:
	var shared_now := int(_cfg(over, "mana_first")) + int(_cfg(over, "second_mana")) + int(_cfg(over, "second_coin"))
	var own := int(_cfg(over, "personal_mana"))
	if own > 0:
		return "後から動くチームの最初の手番は、共有のゴールド %d＋自分のゴールド %d。" % [shared_now, own]
	return "後から動くチームの最初の手番は、ゴールドが %d。" % shared_now


static func _cfg(over: Dictionary, key: String):
	return over.get(key, Game.CFG.get(key, 0))


static func _num_text(value) -> String:
	if value is float and is_equal_approx(float(value), roundf(float(value))):
		return str(int(value))
	return str(value)


## 名前の比べ方：数を受ける言葉（「前借り N」）は、数の印を外して比べる。
static func bare(nm: String) -> String:
	return nm.trim_suffix(" N").trim_suffix(" X").strip_edges()


## いまの箱に罠（札の種 "t"）があるか。
static func _pool_has_trap() -> bool:
	for cid in Cards.all_ids():
		if String(Cards.get_card(String(cid)).get("kind", "")) == "t":
			return true
	return false


## いまの箱の言葉ぜんぶ（駒のキーワード → 条件つきの効果 → 罠 → 箱の言葉（WORDS） → ルールの上書き、の順）。
## 先に apply(id) で箱を切り替えておくこと（読むのは「いまの箱」）。over＝apply(id) の戻り（省けば、パターンの rules）。
## 1つぶん：{kind："kw"｜"trig"｜"card"｜"word"｜"rule", key, name, desc, new＝このパターンで新しく試す言葉か}
static func glossary(id: String, over = null) -> Array:
	var d := get_def(id)
	var fresh: Array = d.get("kws", [])
	var rules: Dictionary = over if over is Dictionary else (d.get("rules", {}) as Dictionary)
	var out: Array = []
	for k in Cards.pool_kws():
		var nm := Cards.kw_name(String(k))
		out.append({"kind": "kw", "key": String(k), "name": nm, "desc": Cards.kw_desc(String(k)), "new": fresh.has(bare(nm))})
	for t in Cards.pool_trigs():
		var nm2 := Cards.trig_name(String(t))
		out.append({"kind": "trig", "key": String(t), "name": nm2, "desc": Cards.trig_desc(String(t)), "new": fresh.has(bare(nm2))})
	if _pool_has_trap():
		var tn := String(Cards.RULE_NAME.get("trap", "罠"))
		out.append({"kind": "card", "key": "trap", "name": tn, "desc": String(Cards.RULE_DESC.get("trap", "")), "new": fresh.has(tn)})
	var pw := Cards.pool_words()
	for w in pw:
		out.append({"kind": "word", "key": String(w), "name": String(w), "desc": String(pw[w]), "new": fresh.has(String(w))})
	for r in rules:
		if quiet(String(r), rules[r]):
			continue
		out.append({"kind": "rule", "key": String(r), "name": rule_name(String(r), rules[r]), "desc": rule_desc(String(r), rules[r], rules), "new": true})
	return out


## 「この箱のことば」：そのパターンで新しく試す言葉を 3 つまで（kws に書いた順。足りなければ、ルールの上書きで埋める）。
## 形と前提は glossary と同じ。kws の言葉は、箱の言葉 → WORD_DESC の順に探す（どちらにも無ければ、desc は ""）。
static func words(id: String, over = null) -> Array:
	var all := glossary(id, over)
	var out: Array = []
	var used: Array = []
	for nm in get_def(id).get("kws", []):
		if out.size() >= 3:
			break
		if used.has(String(nm)):
			continue
		used.append(String(nm))
		var hit := {"kind": "word", "key": "", "name": String(nm), "desc": String(WORD_DESC.get(String(nm), "")), "new": true}
		for e in all:
			if bare(String(e.name)) == String(nm):
				hit = e      # 名前は箱の言葉のまま（「前借り N」。1文の N が、札に書いた数だと読める）
				break
		out.append(hit)
	for e in all:
		if out.size() >= 3:
			break
		if String(e.kind) == "rule" and not used.has(String(e.name)):
			used.append(String(e.name))
			out.append(e)
	return out


## 「この箱のことば」の3つに入らなかった、ルールの上書き（後攻の最初のマナ・手札の数など）。札の下に小さく出す。
static func rules_extra(id: String, over = null) -> Array:
	var shown_names: Array = []
	for e in words(id, over):
		shown_names.append(String(e.name))
	var out: Array = []
	for e in glossary(id, over):
		if String(e.kind) == "rule" and not shown_names.has(String(e.name)):
			out.append(e)
	return out
