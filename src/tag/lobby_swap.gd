extends RefCounted
## 待ち合わせ：席の入れ替え（埋まっている席でも、座っている人に頼んで入れ替える）と「くじで席を決める」。
## 卓（table.gd）の「オンライン」節から呼ぶ。部屋の状態は卓の lob（全員が同じ順で同じ記録を当てる）に置く：
##   lob.swaps = {頼んだ人の印: 頼まれた人の印}
## 中継に流す形（記録される。入り直した人にも同じ順で届く）：
##   {k:"swap", seat}          座っている人が、人の座っている席 seat に入れ替えを頼む
##   {k:"swap_ok", req}        頼まれた人が受ける → 二人の席が入れ替わる（二人とも、まだその席にいれば）
##   {k:"swap_no", req}        頼まれた人が断る／頼んだ人（req が自分）が取り消す
##   {k:"shuffle", seed}       パターンを選ぶ人（親）が、4つの席を混ぜる（どの画面でも同じ並びになる）
## 15 秒の期限は画面ごとの時計で数える（ルールには使わない）：頼まれた側は板を閉じ、頼んだ側は自分で取り消しを流す。
## 決まり（ver0.6.3）を守る：対戦中は入れ替えない・頼めるのは座っている人だけ・相手が切れていれば普通に座れる（ここは通らない）。

const ASK_MS := 15000

var seen: Dictionary = {}     # 頼みを受け取った（出した）時刻 {頼んだ人の印: ミリ秒}。画面ごと


static func reset(lob: Dictionary) -> void:
	lob["swaps"] = {}


static func _swaps(lob: Dictionary) -> Dictionary:
	if not lob.has("swaps"):
		lob["swaps"] = {}
	return lob.swaps


## その人が関わる頼みを消す（席を移った・抜けた）。
static func drop(lob: Dictionary, who: String) -> void:
	var sw := _swaps(lob)
	for k in sw.keys():
		if String(k) == who or String(sw[k]) == who:
			sw.erase(k)


## 届いた形を部屋の状態に当てる。戻り値：{ok: 当てたか, swapped: [席, 席]（入れ替わったとき）}。
## host＝いまの親の印（くじを引けるのは親だけ）。
static func apply(lob: Dictionary, from: String, d: Dictionary, host: String) -> Dictionary:
	if bool(lob.get("started", false)):
		return {"ok": false}
	var seats: Array = lob.seats
	var on: Dictionary = lob.on
	var sw := _swaps(lob)
	match String(d.get("k", "")):
		"swap":
			var st := int(d.get("seat", -1))
			if st < 0 or st >= 4 or not seats.has(from):
				return {"ok": false}
			var x := String(seats[st])
			if x == "" or x == from or not on.has(x):
				return {"ok": false}
			sw[from] = x
			return {"ok": true}
		"swap_ok":
			var req := String(d.get("req", ""))
			if String(sw.get(req, "")) != from:
				return {"ok": false}
			sw.erase(req)
			var a := seats.find(req)
			var b := seats.find(from)
			if a < 0 or b < 0:
				return {"ok": false}
			seats[a] = from
			seats[b] = req
			drop(lob, req)
			drop(lob, from)
			return {"ok": true, "swapped": [a, b]}
		"swap_no":
			var req2 := String(d.get("req", ""))
			if not sw.has(req2) or (from != req2 and String(sw[req2]) != from):
				return {"ok": false}
			sw.erase(req2)
			return {"ok": true}
		"shuffle":
			if host == "" or from != host:
				return {"ok": false}
			var next := shuffled(seats, int(d.get("seed", 1)))
			for i in 4:
				seats[i] = next[i]
			sw.clear()
			return {"ok": true}
	return {"ok": false}


## 4つの席を混ぜた並び（種が同じなら、どの画面でも同じ）。今と同じ並びになったら1つずらす＝押すたびに変わる。
static func shuffled(seats: Array, seed_v: int) -> Array:
	var out: Array = seats.duplicate()
	var r := maxi(1, absi(seed_v)) & 0x7fffffff
	for i in range(3, 0, -1):
		r = (r * 1103515245 + 12345) & 0x7fffffff
		var j := (r >> 8) % (i + 1)
		var t = out[i]
		out[i] = out[j]
		out[j] = t
	if out == seats:
		out = [seats[1], seats[2], seats[3], seats[0]]
	return out


# ---------------------------------------------------------------- 画面ごと（時計・板）
## 頼まれている頼み（いちばん新しいもの）の頼んだ人の印。無い・期限切れなら ""。
func asked_by(lob: Dictionary, me: String) -> String:
	var best := ""
	var best_t := -1
	var now := Time.get_ticks_msec()
	for req in _swaps(lob):
		if String(lob.swaps[req]) != me or not seen.has(req):
			continue
		var t := int(seen[req])
		if now - t < ASK_MS and t > best_t:
			best = String(req)
			best_t = t
	return best


## 残りの秒数（板に出す）。
func left_sec(req: String) -> int:
	if not seen.has(req):
		return 0
	return maxi(0, int(ceil(float(ASK_MS - (Time.get_ticks_msec() - int(seen[req]))) / 1000.0)))


## 届いたとき（記録の読み直しでないとき）：頼まれた・頼んだ時刻を覚える。
func note(d: Dictionary, from: String) -> void:
	if String(d.get("k", "")) == "swap":
		seen[from] = Time.get_ticks_msec()


## 毎コマ：自分の頼みが 15 秒たったら取り消しを返す（戻り値＝流す形。無ければ {}）。変わったら changed を true に。
func tick(lob: Dictionary, me: String) -> Dictionary:
	var sw := _swaps(lob)
	for k in seen.keys():
		if not sw.has(k):
			seen.erase(k)
	if not sw.has(me):
		return {}
	if not seen.has(me):
		seen[me] = Time.get_ticks_msec()      # 入り直したとき：記録にある自分の頼みも、いまから 15 秒で取り消す
		return {}
	if Time.get_ticks_msec() - int(seen[me]) >= ASK_MS:
		seen[me] = Time.get_ticks_msec() + 600000      # 返事が届くまで、二度は送らない
		return {"k": "swap_no", "req": me}
	return {}


## 頼まれている間の板（席の上に重ねる）。r＝板の四角。ボタンは卓の ui_btns（入れ替える・このまま）が上に描く。
func draw_panel(ci: CanvasItem, L, full: Rect2, r: Rect2, who: String, mine_team: int, their_team: int, sec: int) -> void:
	L.dither_rect(ci, full, 8, L.INK2)
	L.stair(ci, r.grow(3.0), 3.0, 2, L.INK2)
	L.frame_box(ci, r, 3.0, 2, L.INK)
	L.stair_frame(ci, r.grow(6.0), 3.0, 2, L.C_ACT)
	var cx := r.get_center().x
	L.tc_bold(ci, L.f_head, Vector2(cx, r.position.y + 48.0), "%s が席の入れ替えを頼んでいる" % who, 32, L.BONE)
	L.tc(ci, L.f_body, Vector2(cx, r.position.y + 96.0), "入れ替えると：あなた → チーム%d　／　%s → チーム%d" % [their_team + 1, who, mine_team + 1], 16, L.BONE)
	L.tc(ci, L.f_body, Vector2(cx, r.end.y - 24.0), "あと %d 秒で消える" % sec, 16, L.BONE_SOFT)
