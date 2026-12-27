extends RefCounted
## 二戦の箱（design/pools/encore.md §9）の言葉：条件 初戦 first・再戦 second、対象 mate_units・mate_one。新しい効果 op は無い。
## 試合番号は g.s.series_game（1＝二番勝負の1戦目・2＝2戦目・0＝二番勝負でない）。入れるのは二番勝負の側。ここは読むだけ（無ければ 0）。
##   初戦の行は 0 と 1、再戦の行は 2 のときだけ起きる。手番の先頭の ctx.first とは別もの。
## 奇襲は ext/clash.gd、守護・連携は ext/core.gd の言葉を使う。


func trig_defs() -> Dictionary:
	return {
		"first": {"name": "初戦", "desc": "二番勝負の1戦目と、二番勝負以外の全試合でこの行を使う。", "mark": "初"},
		"second": {"name": "再戦", "desc": "二番勝負の2戦目だけこの行を使う。", "mark": "再"},
	}


## いまの試合で働く行（"first" か "second"）。画面（手札・盤・履歴・詳しい説明）とボットが同じ行を読むための口。
static func line_now(g) -> String:
	if g == null:
		return "first"
	return "second" if int(g.s.get("series_game", 0)) == 2 else "first"


## 行の条件か（手番や出した札に関係なく、試合番号だけで決まる条件）。
static func is_line(key: String) -> bool:
	return key == "first" or key == "second"


## 対戦中の閉じた札に出す文：いまの試合で働かない行を抜く（「初戦：A\n再戦：B」→ 1戦目と連戦でない遊び方は「初戦：A」、2戦目は「再戦：B」）。
## 二行の札でなければ、文をそのまま返す。
static func text_now(g, c: Dictionary, text: String) -> String:
	if not c.has("first") and not c.has("second"):
		return text
	var rows: Array = []
	for r in text.split("\n"):
		if row_line(String(r)) in ["", line_now(g)]:
			rows.append(r)
	return "\n".join(rows)


## 文の1行が、どちらの行の頭か（"first"・"second"。どちらでもなければ ""）。
static func row_line(row: String) -> String:
	if row.begins_with("初戦："):
		return "first"
	return "second" if row.begins_with("再戦：") else ""


func cond(g, name: String, _seat: int, _c: Dictionary, _ctx: Dictionary) -> int:
	match name:
		"first":
			return 1 if line_now(g) == "first" else 0
		"second":
			return 1 if line_now(g) == "second" else 0
	return -1


## mate_units：今の相方が持ち主の盤上の駒すべて（トークン込み。王と自分の駒・この駒自身は除く）。uid の昇順で一度だけ。
## mate_one：そのうち解決時の攻撃力がちょうど1の駒すべて。
func targets(g, who: String, seat: int, self_uid: int, _picked: int):
	if who != "mate_units" and who != "mate_one":
		return null
	var mate := seat ^ 1
	var out: Array = []
	for u in g.board(0 if seat < 2 else 1):
		if int(u.owner) != mate or int(u.uid) == self_uid:
			continue
		if who == "mate_one" and int(u.atk) != 1:
			continue
		out.append(int(u.uid))
	out.sort()
	return out


## 札の目安（ドラフト・シールド）：二行の札は、両戦の平均で数える（設計書 §9 ボット「両行の効果を重ねて加点しない」）。
## Cards.rate は条件の行をそれぞれ ×0.6 で足すので、ここで 1 行あたり ×0.5 になるよう -0.1 ずつ戻す（必ずどちらか1行は起きる）。
func card_rate(c: Dictionary) -> float:
	var f: Array = c.get("first", [])
	var s: Array = c.get("second", [])
	if f.is_empty() and s.is_empty():
		return 0.0
	var CardsX = preload("../cards.gd")
	return -0.1 * (CardsX._fx_value(f) + CardsX._fx_value(s))


func words() -> Dictionary:
	return {"targets": ["mate_units", "mate_one"]}
