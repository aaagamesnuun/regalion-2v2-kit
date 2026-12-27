extends RefCounted
## 部屋のつまみ（設計書 design/formats/niban.md §9）。どの箱・どの作り方でも使える、試合とデッキ作りの決まりの上書き。
## 題の画面・待ち合わせの「ルールのつまみ」から開く板（menu_view.gd）で変える。変えられるのはパターンを選ぶ人（いちばん若い席）。
## オンラインは部屋の設定 {k:"opt", "ro": {…}} で全員に同じ値を流す（table.gd の _lob_opt）。ひとり用は設定に残す。
## 足すときは LIST に1行（1つまみ1行）。
##   id＝鍵、name＝画面の名前、vals＝選べる値（"" は「パターンのまま」＝上書きしない）、names＝値の画面の名前、def＝既定。
##   game＝true なら Game.setup の上書きへ重ねる（rules_over）。only＝その作り方のときだけ意味がある（画面で薄くする）。

const Lab = preload("lab.gd")

const LIST := [
	{"id": "personal_mana", "name": "自分のゴールド", "vals": ["", 0, 1], "names": ["パターンのまま（1）", "なし（ver0.16 までの決まり）", "1"], "def": "", "game": true, "only": ""},
	{"id": "coins", "name": "後攻のコイン", "vals": ["", 0, 1, 2], "names": ["パターンのまま", "なし", "チームで1枚", "1人1枚ずつ"], "def": "", "game": true, "only": ""},
	{"id": "life", "name": "王のライフ", "vals": ["", 20, 25, 30], "names": ["パターンのまま", "20", "25", "30"], "def": "", "game": true, "only": ""},
	{"id": "draw_mode", "name": "引き方", "vals": ["both", "alt"], "names": ["二人とも引く", "交互に引く"], "def": "both", "game": true, "only": ""},
	{"id": "colors", "name": "山の色", "vals": ["", 0, 2, 3], "names": ["パターンのまま", "制限なし", "2色まで", "3色まで"], "def": "", "game": true, "only": ""},
	{"id": "build_min", "name": "デッキ作りの時間", "vals": [-1, 0, 5, 8, 10, 12, 15], "names": ["作り方の既定", "なし", "5分", "8分", "10分", "12分", "15分"], "def": -1, "game": false, "only": ""},
	{"id": "pack_mode", "name": "封入のしかた", "vals": ["each", "slot"], "names": ["1枚ごとに抽選", "枠を決める"], "def": "each", "game": false, "only": "swap"},
	{"id": "retune_min", "name": "2戦目の前の組み直し", "vals": [0, 2], "names": ["なし", "2分"], "def": 0, "game": false, "only": "swap"},
	{"id": "trade_cap", "name": "交換の上限", "vals": [-1, 3, 5, 0], "names": ["パターンのまま", "片隣 3 枚まで・同数", "片隣 5 枚まで・同数", "無制限（あげるだけも可）"], "def": -1, "game": false, "only": "swap"},
	{"id": "charm", "name": "チャーム", "vals": [-1, 0, 3, 4, 1, 2], "names": ["パターンのまま", "なし", "相方用を1つずつ（ガチャ・12種類）", "相方用を1つずつ（はじめの6種類）", "自分用と相方用を1つずつ（使うと、もう1つに）", "6つから好きな2つ"], "def": -1, "game": false, "only": "swap"},
	{"id": "plus_pct", "name": "箔（＋）", "vals": [0, 10], "names": ["なし", "10%で付く（ver0.21.1 までの決まり）"], "def": 0, "game": false, "only": ""},
	{"id": "taba_foil", "name": "束そろえ", "vals": [0, 4], "names": ["なし", "4枚で箔"], "def": 0, "game": false, "only": "swap"},
]
## 作り方ごとの「デッキ作りの時間」の既定（分。0＝なし）。二番勝負は 10 分（設計書 §3・§9）。
const BUILD_MIN_DEFAULT := {"swap": 10}
const BUILD_MIN_CHARM := 3      # チャームのある部屋は、この分だけ長い（12-26 の4人の試遊では、交換が締め切り直前になった。相方チャームは選ぶ時間が要らない代わりに、渡す相手の相談が増える）


static func get_def(id: String) -> Dictionary:
	for d in LIST:
		if String(d.id) == id:
			return d
	return {}


static func defaults() -> Dictionary:
	var out := {}
	for d in LIST:
		out[String(d.id)] = d.def
	return out


## 値を確かめて直す（知らない鍵は捨てる・選べない値は既定へ）。JSON を通った数（float）も、選べる値の形に戻す。
static func clean(opts) -> Dictionary:
	var out := defaults()
	if not (opts is Dictionary):
		return out
	for d in LIST:
		var k := String(d.id)
		if not opts.has(k):
			continue
		var i := index_of(k, opts[k])
		if i >= 0:
			out[k] = d.vals[i]
	if opts.get(Lab.TIDE_AGAIN) is bool:
		out[Lab.TIDE_AGAIN] = opts[Lab.TIDE_AGAIN]
	return out


## 選べる値の何番目か（無ければ -1）。数は数どうしで比べる（JSON で 1 が 1.0 になる）。
static func index_of(id: String, v) -> int:
	var d := get_def(id)
	var vals: Array = d.get("vals", [])
	for i in vals.size():
		var a = vals[i]
		if (a is int or a is float) and (v is int or v is float):
			if is_equal_approx(float(a), float(v)):
				return i
		elif typeof(a) == typeof(v) and a == v:
			return i
	return -1


## 次の値へ（板のボタンを押したとき。最後の次は最初）。
static func cycle(opts: Dictionary, id: String) -> Dictionary:
	var out := clean(opts)
	var d := get_def(id)
	if d.is_empty():
		return out
	var vals: Array = d.vals
	var i := maxi(0, index_of(id, out[id]))
	out[id] = vals[(i + 1) % vals.size()]
	return out


static func value_name(id: String, v) -> String:
	var d := get_def(id)
	var i := index_of(id, v)
	return String(d.names[i]) if i >= 0 else str(v)


## Game.setup の上書きへ重ねる分（「パターンのまま」の鍵は上書きしない）。
## draw_mode は Game.CFG.draw_mode（"both"｜"alt"）、life の既定 25 は f-battle の game.gd が持つ。ここは鍵を渡すだけ。
static func rules_over(opts) -> Dictionary:
	var o := clean(opts)
	var out := {}
	for d in LIST:
		if not bool(d.game):
			continue
		var k := String(d.id)
		var v = o[k]
		if v is String and String(v) == "":
			continue
		if k == "draw_mode" and String(v) == "both":
			continue      # 既定（二人とも引く）は上書きしない＝今のルールのまま
		out[k] = v
	if o.has(Lab.TIDE_AGAIN):
		out[Lab.TIDE_AGAIN] = o[Lab.TIDE_AGAIN]
	return out


## その作り方のデッキ作りの時間（秒。0＝なし）。charm＝チャームのある部屋（既定のときだけ長くする。つまみで決めた時間は、そのまま）。
static func build_secs(opts, build: String, charm: bool = false) -> int:
	var m := int(clean(opts).build_min)
	if m < 0:
		m = int(BUILD_MIN_DEFAULT.get(build, 0))
		if charm and m > 0:
			m += BUILD_MIN_CHARM
	return maxi(0, m) * 60


## 「ふだんと違う」の1行（既定と違う項目だけ。無ければ ""）。例「ふだんと違う：ライフ 20・自分のマナ 1」。
static func text(opts) -> String:
	var o := clean(opts)
	var parts: PackedStringArray = []
	for d in LIST:
		var k := String(d.id)
		if index_of(k, o[k]) == index_of(k, d.def):
			continue
		parts.append("%s %s" % [String(d.name), value_name(k, o[k])])
	return "" if parts.is_empty() else "ふだんと違う：" + "・".join(parts)
