extends Node
## Cloudflare中継の順序つきログ。再接続時はログを先頭から再生する。
const Lab = preload("lab.gd")

signal entry(e: Dictionary, replay: bool)
signal replay_begin
signal status_changed(status: String)
signal session_ready
## 記録しない合図（触っている札など。見た目だけ。ルールに使わない）。from＝送った人の印（cid）。
signal soft(from: String, kind: String, data: Dictionary)

var ws := WebSocketPeer.new()
var status := "off"
var room := ""
var cid := ""
var base := ""
var _next := 0
var _silent := 0.0
var _ping := 0.0
var _elapsed := 0.0
var _retry := 0.0
var _attempt := 0
var _active := false
var _listed_only := false
var _tide_lab := {}
var _tide_lab_sent := false

func open(endpoint: String, room_code: String, client_id: String, listed_only := false) -> void:
	_listed_only = listed_only
	base = endpoint.trim_suffix("/")
	room = room_code
	cid = client_id
	_active = true
	_attempt = 0
	_connect()

func _connect() -> void:
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 1 << 24
	ws.outbound_buffer_size = 1 << 20
	_next = 0
	_silent = 0.0
	_elapsed = 0.0
	_ping = 0.0
	var err := ws.connect_to_url("%s/ws?room=%s&cid=%s" % [base, room.uri_encode(), cid.uri_encode()] + ("&listed=1" if _listed_only else ""))
	_set_status("connecting" if err == OK else "closed")
	if err != OK:
		_retry = 2.0

func send(data: Dictionary) -> bool:
	if status != "open" or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var carries_lab := String(data.get("k", "")) in ["here", "sit", "start", "lab"]
	var old_headliner := bool(Lab.val(Lab.TIDE_AGAIN)) if carries_lab else false
	if carries_lab:
		data = data.merged({Lab.TIDE_AGAIN: old_headliner}, true)
	var sent := ws.send_text(JSON.stringify({"t": "msg", "d": data})) == OK
	if sent and carries_lab:
		_tide_lab_sent = old_headliner
	return sent

## 記録しない合図を送る（中継は通し番号を振らず・記録せず、同じ部屋のほかの人へ配るだけ。自分には戻らない）。
## 1人あたり毎秒 10 通まで・512 バイトまで（超えた分は中継が捨てる）。再接続のログ再生には出てこない。
func send_soft(kind: String, data: Dictionary) -> bool:
	if status != "open" or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var text := JSON.stringify({"t": "soft", "k": kind, "d": data})
	if text.length() > 512:
		return false
	return ws.send_text(text) == OK


func _set_status(value: String) -> void:
	if status != value:
		status = value
		status_changed.emit(value)

func _process(delta: float) -> void:
	if not _active:
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSING:
			ws.poll()
		return
	if status == "closed":
		_retry -= delta
		if _retry <= 0.0:
			_connect()
		return
	ws.poll()
	if status == "open" and _tide_lab_sent != bool(Lab.val(Lab.TIDE_AGAIN)):
		var table := get_parent()
		if table.lob.get("pattern") == "night_u" and not bool(table.lob.started) and table._host_cid() == cid:
			send({"k": "lab"})
	_elapsed += delta
	_silent += delta
	# CLOSEDになったフレームにも、最後のpacketが残ることがある。
	while ws.get_available_packet_count() > 0:
		var data = JSON.parse_string(ws.get_packet().get_string_from_utf8())
		if not data is Dictionary:
			continue
		_silent = 0.0
		match String(data.get("t", "")):
			"unavailable":
				_active = false
				_set_status("unavailable")
			"log":
				_listed_only = false
				_next = 0
				_tide_lab.clear()
				replay_begin.emit()
				for e in data.get("log", []):
					_take(e, true)
				if status != "gap":
					_attempt = 0
					_set_status("open")
					session_ready.emit()
			"m":
				_take(data.get("e", {}), false)
			"s":
				var sd = data.get("d", {})
				if sd is Dictionary:
					soft.emit(String(data.get("from", "")), String(data.get("k", "")), sd)
			"full":
				_active = false
				_set_status("full")
	if not _active:
		return
	# 回線を失ってもブラウザ上では OPEN が続くことがある。pong も操作も来なければログから復帰。
	if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or (status == "connecting" and _elapsed > 20.0) or _silent > 35.0:
		ws.close()
		_attempt += 1
		_retry = minf(10.0, float(_attempt) * 2.0)
		_set_status("closed")
	elif ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ping += delta
		if _ping >= 10.0:
			_ping = 0.0
			ws.send_text('{"t":"ping"}')

func _take(e, replay: bool) -> void:
	if not e is Dictionary:
		return
	var seq := int(e.get("seq", -1))
	if seq < _next:
		return
	if seq != _next:
		_set_status("gap")
		ws.close()
		return
	_next += 1
	_apply_start_lab(e)
	entry.emit(e, replay)


## 親の LAB を部屋のルールに写してから開始を流す。途中参加も、同じログから同じ値を使う。
func _apply_start_lab(e: Dictionary) -> void:
	var data = e.get("d")
	if not (data is Dictionary) or not String(data.get("k", "")) in ["here", "sit", "start", "lab"]:
		return
	var from := String(e.get("from", ""))
	if data.get(Lab.TIDE_AGAIN) is bool:
		_tide_lab[from] = data[Lab.TIDE_AGAIN]
	if data.k != "start":
		return
	var table := get_parent()
	if from == "srv" or table == null or table.lob.get("pattern") != "night_u" or bool(table.lob.started) or not table.lob.seats.has(from):
		return
	var host: String = table._host_cid()
	if host == "":
		host = from
	var options: Dictionary = table.cur_room_opts()
	options[Lab.TIDE_AGAIN] = bool(_tide_lab.get(host, false))
	table._lob_opt(host, {"k": "opt", "ro": options})

func close() -> void:
	_active = false
	ws.close(1000, "bye")
	_set_status("off")
