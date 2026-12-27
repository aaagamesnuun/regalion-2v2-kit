extends Node
## つかんだ札・出した駒の絵を「その場で動かす」口。Ink Studio の場面を別の所で動かし、粒だけ受け取る（描くのは splat_play.gd）。
## ・Web：ブラウザのワーカー（ink/engine.js と ink/s/<id>.js。作るのは tools/ink_live/build.js）
## ・デスクトップ：同じ engine.js を node で動かす（tools/ink_live/host.js）。node が無い PC では、止まった1コマ（art/still）のまま
## 前は動きを丸ごと記録した 27〜140MB/枚 のファイルが要り、Web では絵が動かなかった。場面の元は 1枚 約40KB。

const JS := """if (!window.r2v2LiveBoot) { window.r2v2LiveBoot = 1; const s = document.createElement('script'); s.src = new URL('ink/pool.js', location.href).href; document.head.appendChild(s); }"""
const ENGINE := "res://art/live/engine.js"      # デスクトップ：art/live は ../regalion-2v2-art/live へのリンク

static var _off := false              # この PC では動かせない（node・部品が無い）
static var _want := ""                # 先に作っておく札（warm）
# デスクトップ：node とのつながりは、全部の口で1本
static var _srv: TCPServer
static var _sock: StreamPeerTCP
static var _pid := -1
static var _buf := PackedByteArray()
static var _out: Array = []           # つながるまでに送りたかった行
static var _feeds: Array = []

var id := ""
var running := false
var failed := ""
var _o = null                    # Web：口（pool.js の channel）
var _due := false                # Web：pool.js が届くまで待っている start
var _c := 0                      # デスクトップ：何本目の口か
var _n := 0
var _got := {}
var _full := false
var _orbit := Vector2(99, 99)
var _orbit_ms := 0


func _init() -> void:
	_c = _feeds.size()
	_feeds.append(self)


func _exit_tree() -> void:
	if _pid > 0:
		OS.kill(_pid)
		_pid = -1
		_srv = null
		_sock = null


static func _js_pool():
	if not Engine.has_meta("ink_live_js"):
		JavaScriptBridge.eval(JS, true)
		Engine.set_meta("ink_live_js", true)
	if not Engine.has_meta("ink_live_ok"):
		if not bool(JavaScriptBridge.eval("!!window.r2v2Live", true)):
			return null      # まだ読みこみ中
		Engine.set_meta("ink_live_ok", true)
	return JavaScriptBridge.get_interface("r2v2Live")


## 動かす係を起こす。
static func boot() -> void:
	if OS.has_feature("web"):
		_js_pool()
		return
	if _srv != null or _off:
		return
	var node := _node()
	var host := ProjectSettings.globalize_path("res://tools/ink_live/host.js")
	_off = (DisplayServer.get_name() == "headless" and OS.get_environment("INK_LIVE") == "") or node == "" or not FileAccess.file_exists(ENGINE) or not FileAccess.file_exists(host)
	if _off:
		return
	_srv = TCPServer.new()
	_off = _srv.listen(0, "127.0.0.1") != OK
	if not _off:
		_pid = OS.create_process(node, [host, str(_srv.get_local_port()), ProjectSettings.globalize_path("res://art/live")])


## 手札の札の場面を、つかむ前に作っておく（大事な順）。
static func warm(ids: Array) -> void:
	var s := ",".join(ids)
	if s == _want or _off:
		return
	if OS.has_feature("web"):
		var p = _js_pool()
		if p == null:
			return      # pool.js が届いてから
		p.warm(s)
	else:
		boot()
		if _off:
			return
		_say({"t": "warm", "ids": s})
	_want = s


static func _node() -> String:
	for p in [OS.get_environment("HOME") + "/.local/bin/node", "/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]:
		if FileAccess.file_exists(p):
			return p
	return ""


func start(scene_id: String, run: bool) -> void:
	boot()
	id = scene_id
	running = run
	failed = ""
	_got = {}
	_full = false
	_orbit = Vector2(99, 99)
	if _off:
		return
	if OS.has_feature("web"):
		_due = true
		_web_start()
	else:
		_n += 1
		_say({"t": "start", "c": _c, "n": _n, "id": scene_id, "run": run})


func _web_start() -> void:
	if _o == null:
		var p = _js_pool()
		if p == null:
			return
		_o = p.channel()
	_due = false
	_o.start(id, running)


func set_run(on: bool) -> void:
	if running == on or id == "":
		return
	running = on
	if _o != null and not _due:
		_o.run(on)
	elif _srv != null:
		_say({"t": "run", "c": _c, "on": on})


func stop() -> void:
	if id == "":
		return
	id = ""
	running = false
	_due = false
	if _o != null:
		_o.stop()
	elif _srv != null:
		_say({"t": "stop", "c": _c})


## 重なりの順と、つや（材質）を、いまの向きに合わせる。0.08 秒に1回まで。
func set_orbit(y: float, p: float) -> void:
	var now := Time.get_ticks_msec()
	if id == "" or not running or now - _orbit_ms < 80 or _orbit.distance_to(Vector2(y, p)) < 0.01:
		return
	_orbit_ms = now
	_orbit = Vector2(y, p)
	if _o != null:
		_o.orbit(y, p)
	elif _srv != null:
		_say({"t": "orbit", "c": _c, "y": y, "p": p})


## 窓の中の (u, v)（-1〜1、右と上が正）をつつく：場面の特別な演技が出る。
func poke(u: float, v: float) -> void:
	if id == "":
		return
	if _o != null:
		_o.poke(u, v, 0.0, 0.0)
	elif _srv != null:
		_say({"t": "poke", "c": _c, "u": u, "v": v})


## 届いた物を取り出す：{"note", "stat", "frame", "atmo"}（あるものだけ）。無ければ空。
func take() -> Dictionary:
	if OS.has_feature("web"):
		if _due:
			_web_start()
		if _o == null or _due:
			return {}
		if String(_o.fail) != "":
			failed = String(_o.fail)
			_o.fail = ""
			print("LIVE fail %s %s" % [id, failed])
		if not bool(_o.has):
			return {}
		var out := {"frame": JavaScriptBridge.js_buffer_to_packed_byte_array(_o.frame)}
		if String(_o.note) != "":
			out["note"] = String(_o.note)
		if _o.stat != null:
			out["stat"] = JavaScriptBridge.js_buffer_to_packed_byte_array(_o.stat)
		if String(_o.atmo) != "":
			out["atmo"] = String(_o.atmo)
		_o.done()
		return out
	_read()
	if not _full:
		return {}
	var got := _got
	_got = {}
	_full = false
	_say({"t": "ack", "c": _c})
	return got


# ───────── デスクトップ（node）─────────
static func _say(d: Dictionary) -> void:
	_out.append(JSON.stringify(d) + "\n")
	_flush()


static func _flush() -> void:
	if _sock == null and _srv != null and _srv.is_connection_available():
		_sock = _srv.take_connection()
		_sock.set_no_delay(true)
	if _sock == null:
		return
	_sock.poll()
	if _sock.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	for s in _out:
		_sock.put_data(String(s).to_utf8_buffer())
	_out = []


## 並び：[u32 長さ][u8 種類][u8 口][u32 番号][中身]（tools/ink_live/host.js）
static func _read() -> void:
	_flush()
	if _sock == null:
		return
	var n := _sock.get_available_bytes()
	if n > 0:
		_buf.append_array(_sock.get_data(n)[1])
	var pos := 0
	while _buf.size() - pos >= 10:
		var ln := _buf.decode_u32(pos)
		if _buf.size() - pos < 4 + ln:
			break
		var c := _buf[pos + 5]
		var f = _feeds[c] if c < _feeds.size() else null
		if f != null and is_instance_valid(f) and _buf.decode_u32(pos + 6) == f._n:
			f._put(_buf[pos + 4], _buf.slice(pos + 10, pos + 4 + ln))
		pos += 4 + ln
	if pos > 0:
		_buf = _buf.slice(pos)


func _put(kind: int, body: PackedByteArray) -> void:
	match kind:
		2: _got["note"] = body.get_string_from_utf8()
		3: _got["stat"] = body
		5: _got["atmo"] = body.get_string_from_utf8()
		4:
			_got["frame"] = body
			_full = true
		6:
			failed = body.get_string_from_utf8()
			print("LIVE fail %s %s" % [id, failed])
