extends "side_packs.gd"
## Web：つかんで傾けた札の窓を、その角度から描き直すための「止まった1コマの記録」（stills/<id>.still。1枚 約 0.4〜1.5MB）の案内役。
## 一覧（stills/index.json）を読み、手札にある札の分を、触れる前に取りに行かせる。受け取りと描画は src/splat/splat_play.gd。
## 順番は「箱の絵（札そのものの絵。art_packs.gd）→ 触れた札の記録 → 手札の残りを1枚ずつ」。触れた札だけは、箱の絵の途中でも待たせない。
## 前は左右の視点の絵（sides/。全部で 156MB・左右だけ・最初の100枚だけ）を順に載せていた。この記録に替えた（12-22）。
## Web 以外では何もしない（art/still をそのまま読む）。

const SplatPlay = preload("res://src/splat/splat_play.gd")

var table
var _t := 0.0


func _ready() -> void:
	set_process(false)
	if not OS.has_feature("web"):
		return
	_sweep()
	var location := JavaScriptBridge.get_interface("location")
	var base := String((JavaScriptBridge.create_object("URL", "stills/", location.href) as JavaScriptObject).href)
	var http := HTTPRequest.new()
	http.timeout = 10.0
	http.accept_gzip = false
	http.body_size_limit = 256 * 1024
	add_child(http)
	for attempt in RETRIES + 1:
		var reply := await _request(http, base + "index.json")
		var failure := _http_failure(reply)
		var ids: Variant = JSON.parse_string((reply[3] as PackedByteArray).get_string_from_utf8()) if failure.is_empty() else null
		if ids is Array:
			SplatPlay.set_still_ids(ids)
			print("STILLS %d" % ids.size())
			set_process(true)
			if table != null and is_instance_valid(table.hover) and table.hover != null:
				table.hover.redraw()      # 一覧より先に触れていた札
			await _moves(http, base)
			break
		print("STILLS index %s" % (failure if not failure.is_empty() else "invalid"))
		await get_tree().create_timer(RETRY_DELAY, true, false, true).timeout
	http.queue_free()


## 塗りの絵の動き（moves/<id>.move。骨・ループ・演技）がある札の一覧。読めなければ、動かないまま遊べる。
func _moves(http: HTTPRequest, base: String) -> void:
	var reply := await _request(http, base.trim_suffix("stills/") + "moves/index.json")
	var ids: Variant = JSON.parse_string((reply[3] as PackedByteArray).get_string_from_utf8()) if _http_failure(reply).is_empty() else null
	if ids is Array:
		SplatPlay.set_move_ids(ids)
		print("MOVES %d" % ids.size())


func _process(delta: float) -> void:
	_t += delta
	if _t < 0.5 or table == null:
		return
	_t = 0.0
	if hold:
		return
	for a in table.hand:
		if is_instance_valid(a) and a.art.visible:
			SplatPlay.warm(String(a.art.ink))
