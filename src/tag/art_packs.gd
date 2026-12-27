extends "side_packs.gd"
## Web で、あとから増えた札の絵（art/ink5）を、その箱を選んだときだけ取りに行って載せる。Web 以外では何もしない。
## 置き場：arts/index.json（tools/pack_arts.gd が作る）。1つ 9MB ほどに分かれていて、届いた分から札に絵が出る。
## いま出ている札の絵が入ったパックから先に。読んでいる間は、左右の視点の絵（side_packs.gd）を待たせる。
## 箱は Cards.pool_id() を見て決める（題の画面で選んだ・部屋の箱が変わった・試合が始まった、のどれでも同じ道）。

const Cards = preload("cards.gd")
const INDEX_TRIES := 20        # 絵の一覧を取りに行く回数
const SETTLE := 0.6            # 箱を選びかえている間は取りに行かない（秒）

var table                      # 卓（絵が届いたら、札を描き直す）
var _index: Dictionary = {}    # 箱 → [{file, bytes, ids}]
var _have: Dictionary = {}     # 載せ終わったパックの名前
var _pool := ""
var _stay := 0.0
var _busy := false
var _base := ""
var _note: Node2D


func _ready() -> void:
	set_process(false)
	if not OS.has_feature("web"):
		return
	var location := JavaScriptBridge.get_interface("location")
	_base = String((JavaScriptBridge.create_object("URL", "arts/", location.href) as JavaScriptObject).href)
	hold = true                # 索引を読んで、いまの箱に要る絵が分かるまで、左右の視点の絵は待たせる
	var http := HTTPRequest.new()
	http.timeout = 10.0
	http.accept_gzip = false
	http.body_size_limit = 256 * 1024
	add_child(http)
	# 起動の直後は画面が止まりがちで、速い回線でも時間切れになることがある。ここで外すと札の絵が最後まで黒いままなので、読めるまでやり直す（12-26）
	var parsed: Variant = null
	for attempt in INDEX_TRIES:
		var reply := await _request(http, _base + "index.json")
		var failure := _http_failure(reply)
		parsed = JSON.parse_string((reply[3] as PackedByteArray).get_string_from_utf8()) if failure.is_empty() else null
		if parsed is Dictionary and parsed.get("pools") is Dictionary:
			break
		parsed = null
		print("ARTS index retry %d/%d %s" % [attempt + 1, INDEX_TRIES, failure if not failure.is_empty() else "invalid"])
		await get_tree().create_timer(minf(1.0 + attempt, 5.0), true, false, true).timeout
	http.queue_free()
	if parsed == null:
		hold = false
		return
	_index = parsed.pools
	_note = Node2D.new()
	_note.z_index = 4090
	_note.draw.connect(_draw_note)
	add_child(_note)
	set_process(true)


func _process(delta: float) -> void:
	var now := Cards.pool_id()
	if now != _pool:
		_pool = now
		_stay = 0.0
	_stay += delta
	hold = not _left(_pool).is_empty()
	if not _busy and _stay >= SETTLE and hold:
		_load_next()
	if _busy:
		_note.queue_redraw()


## その箱で、まだ載せていないパック。
func _left(pool: String) -> Array:
	return (_index.get(pool, []) as Array).filter(func(p): return not _have.has(String(p.file)))


## 次に取りに行くパック：探して無かった札の絵（InkSheets が覚えている）が、いちばん多く入っているもの。
func _next() -> Dictionary:
	var top := {}
	var top_n := -1
	for p in _left(_pool):
		var n: int = (p.ids as Array).filter(func(id): return InkSheets.is_missing(String(id))).size()
		if n > top_n:
			top_n = n
			top = p
	return top


## いま要る箱の次の1つを取りに行く（箱を替えたら、次からは新しい箱のぶん）。
func _load_next() -> void:
	_busy = true
	var pack := _next()
	var filename := String(pack.file)
	for attempt in RETRIES + 1:
		var failure := await _download_and_mount(_base + filename, PLACE + filename, int(pack.bytes))
		if failure.is_empty():
			InkSheets.arrived(pack.ids)
			_refresh()
			print("ARTS %s" % filename)
			break
		print("ARTS fail %s attempt %d/%d %s" % [filename, attempt + 1, RETRIES + 1, failure])
		if attempt < RETRIES:
			await get_tree().create_timer(RETRY_DELAY, true, false, true).timeout
	_have[filename] = true      # 何度も失敗したものは、開き直すまであきらめる（札は絵なしで遊べる）
	_busy = false
	_note.queue_redraw()


## 出ている札を、届いた絵で描き直す。
func _refresh() -> void:
	if table == null:
		return
	for a in table.find_children("*", "Node2D", true, false):
		if a.has_method("sync_art") and a.has_method("redraw"):
			a.redraw()


## いまの箱の絵が、何％まで載ったか（全部あれば 100）。
func percent() -> int:
	var all := 0
	var got := 0
	for p in _index.get(_pool, []):
		all += int(p.bytes)
		if _have.has(String(p.file)):
			got += int(p.bytes)
	if _busy and _job != null:
		got += int(_job.got)
	return 100 if all <= 0 else clampi(int(100.0 * got / all), 0, 100)


func _draw_note() -> void:
	if not _busy or table == null or table.look == null or _left(_pool).is_empty():
		return
	var L = table.look
	L.tl(_note, L.f_body, Vector2(42, float(table.sz.y) - 13.0), "札の絵を読みこみ中 %d%%" % percent(), 16, L.BONE_SOFT)
