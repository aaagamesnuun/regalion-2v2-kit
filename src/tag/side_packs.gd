extends Node
## Web で、最初の pck から外した札の左右の視点を順に載せる。

const RETRIES := 3
const RETRY_DELAY := 3.0
const PACK_LIMIT := 23_000_000
const WRITE_CHUNK := 1024 * 1024
const TIMEOUT_MS := 120_000
## 置き場はページを閉じると消える所（user:// はブラウザに残り、次に開くたびに全部読み戻される）。
const PLACE := "/tmp/"
## 受け取りはブラウザの側で最後まで進め、1MB ずつゲームへ渡す。エンジンの HTTPRequest（4.7.2 の Web）は、画面の更新1回につき
## 「届いた1かたまり」しか読まない。本物の回線の1かたまりは平均 4KB ほどなので、毎秒 5MB の回線でも 0.25MB しか出なかった（12-22 に公開先で測った）。
const GRAB_JS := """window.r2v2Grab = function (url, limit, ms) {
	const o = { got: 0, state: 0, note: '', all: null }, stop = new AbortController();
	const timer = setTimeout(function () { stop.abort(); }, ms);
	o.cut = function (at, n) { return o.all.buffer.slice(at, at + n); };
	(async function () {
		const r = await fetch(url, { signal: stop.signal });
		if (r.status !== 200) throw new Error('http=' + r.status);
		const parts = [], rd = r.body.getReader();
		for (;;) {
			const x = await rd.read();
			if (x.done) break;
			parts.push(x.value);
			o.got += x.value.length;
			if (o.got > limit) { stop.abort(); throw new Error('longer than ' + limit); }
		}
		const all = new Uint8Array(o.got);
		let at = 0;
		for (const p of parts) { all.set(p, at); at += p.length; }
		o.all = all;
		o.state = 1;
	})().catch(function (e) { o.note = String((e && e.message) || e).slice(0, 80); o.state = 2; }).finally(function () { clearTimeout(timer); });
	return o;
};"""
const InkSheets = preload("res://src/battle/ink_sheets.gd")

static var hold := false      # true の間は、次のパックを取りに行かない（箱の絵を先に読む。art_packs.gd）

var loaded := 0
var total := 0
var _job = null               # 受け取っている途中のもの（ブラウザの側の物。got＝届いたバイト数）


func _ready() -> void:
	if not OS.has_feature("web"):
		return
	var location := JavaScriptBridge.get_interface("location")
	var folder: JavaScriptObject = JavaScriptBridge.create_object("URL", "sides/", location.href)
	var http := HTTPRequest.new()
	http.timeout = 10.0
	http.accept_gzip = false  # Web ではブラウザが HTTP の圧縮を解く。
	add_child(http)
	_sweep()
	InkSheets.side_packs_loading = true
	await _load_packs(http, String(folder.href))
	InkSheets.side_packs_loading = false
	http.queue_free()


func _load_packs(http: HTTPRequest, base: String) -> void:
	http.body_size_limit = 256 * 1024
	var reply := await _request(http, base + "index.json")
	var failure := _http_failure(reply)
	if not failure.is_empty():
		print("SIDES fail index.json %s" % failure)
		return
	var index: Variant = JSON.parse_string(reply[3].get_string_from_utf8())
	if not index is Dictionary or not index.get("packs") is Array:
		print("SIDES fail index.json invalid")
		return
	var packs: Array = index.packs
	total = packs.size()
	for i in total:
		while hold:
			await get_tree().create_timer(0.3, true, false, true).timeout
		var filename := "sides_%02d.pck" % (i + 1)
		var pack: Variant = packs[i]
		if not pack is Dictionary or pack.get("file") != filename or not pack.get("ids") is Array:
			print("SIDES fail %s invalid index entry" % filename)
			continue
		var length: Variant = pack.get("bytes")
		if not (length is float or length is int) or length <= 0 or length > PACK_LIMIT:
			print("SIDES fail %s invalid size" % filename)
			continue
		for attempt in RETRIES + 1:
			failure = await _download_and_mount(base + filename, PLACE + filename, int(length))
			if failure.is_empty():
				InkSheets.side_pack_mounted(pack.ids)
				loaded += 1
				print("SIDES %d/%d" % [loaded, total])
				if loaded == 1 and not pack.ids.is_empty():
					var first := "res://art/ink/%s_l1.png" % pack.ids[0]
					print("SIDES check exists=%s" % FileAccess.file_exists(first))
				break
			print("SIDES fail %s attempt %d/%d %s" % [filename, attempt + 1, RETRIES + 1, failure])
			if attempt < RETRIES:
				await get_tree().create_timer(RETRY_DELAY, true, false, true).timeout
	print("SIDES done")


## 1つ受け取って載せる。うまくいけば ""、だめなら理由。
func _download_and_mount(url: String, path: String, expected_bytes: int) -> String:
	JavaScriptBridge.eval(GRAB_JS, true)
	_job = JavaScriptBridge.get_interface("window").r2v2Grab(url, expected_bytes, TIMEOUT_MS)
	while int(_job.state) == 0:
		await get_tree().process_frame
	var failure := String(_job.note) if int(_job.state) != 1 else ""
	if failure.is_empty() and int(_job.got) != expected_bytes:
		failure = "size %d, expected %d" % [int(_job.got), expected_bytes]
	if failure.is_empty():
		var err := await _save_job(path, expected_bytes)
		if err != OK:
			failure = "cannot save download: %s" % error_string(err)
	_job = null
	if not failure.is_empty():
		return failure
	# 最後の書きこみと、索引を載せる処理を別のコマにする。
	await get_tree().process_frame
	if not ProjectSettings.load_resource_pack(path, false):
		return "cannot mount"
	return ""


## 受け取った物を、1コマに 1MB ずつファイルへ写す（絵を止めない）。
func _save_job(path: String, size: int) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	for at in range(0, size, WRITE_CHUNK):
		await get_tree().process_frame
		if not file.store_buffer(JavaScriptBridge.js_buffer_to_packed_byte_array(_job.cut(at, WRITE_CHUNK))):
			return file.get_error()
	file.flush()
	return file.get_error()


## 前の版が user:// に残したパックを消す（ブラウザに残っていて、開くたびに読み戻されていた。もう使わない）。
func _sweep() -> void:
	for f in DirAccess.get_files_at("user://"):
		if f.ends_with(".pck"):
			DirAccess.remove_absolute("user://" + f)


func _request(http: HTTPRequest, url: String) -> Array:
	var err := http.request(url)
	if err != OK:
		return [-err, 0]
	return await http.request_completed


func _http_failure(reply: Array) -> String:
	if reply[0] == HTTPRequest.RESULT_SUCCESS and reply[1] == 200:
		return ""
	return "result=%d http=%d" % [reply[0], reply[1]]
