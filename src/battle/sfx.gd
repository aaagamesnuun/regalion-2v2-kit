extends Node
## 効果音。もとの音は全部コードで合成する（紙・木・真鍮・炎の音）。
## 音声セット（audio/sets/<id>/。フリー素材から tools/audio_sets.py が組み立てる）を選ぶと、
## その組にある音は素材の音に替わる。組に無い音は、もとの合成の音が鳴る。
##   sfx.play("hit")  /  sfx.play("bell", -3.0)  /  sfx.set_pack(dir, spec.sfx)  /  sfx.set_pack("", {})

const RATE := 22050

var streams: Dictionary = {}
var players: Array = []
var on := true
var _next := 0
var _seed := 12345
var pack: Dictionary = {}       # 音の名前 → [{"stream", "pitch"}]（音声セットの音。空ならもとの音）
var _last: Dictionary = {}      # 音の名前 → 前に鳴らした番号（同じ音を続けない）
static var _file_cache: Dictionary = {}


func _ready() -> void:
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		players.append(p)
	_build()
	_paper()


## pitch＝音の高さの倍率（1.0 がそのまま。大きい当たりは低く、続けて鳴らす鐘は高く、など）。
func play(name: String, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	if not on or not (streams.has(name) or pack.has(name)):
		return
	var p: AudioStreamPlayer = players[_next]
	_next = (_next + 1) % players.size()
	var pitch := 1.0
	if pack.has(name):
		var vs: Array = pack[name]
		var i := randi() % vs.size()
		if vs.size() > 1 and i == int(_last.get(name, -1)):
			i = (i + 1) % vs.size()
		_last[name] = i
		p.stream = vs[i].stream
		pitch = float(vs[i].pitch)
	else:
		p.stream = streams[name]
	p.volume_db = -9.0 + vol_db
	p.pitch_scale = pitch * pitch_mul * (1.0 + (randf() - 0.5) * 0.06)
	p.play()


## 音声セットの効果音に替える。dir＝その組のフォルダ、spec＝set.json の "sfx"（空ならもとの音へ戻す）。
func set_pack(dir: String, spec: Dictionary) -> void:
	pack = {}
	_last = {}
	for name in spec:
		var vs: Array = []
		for e in spec[name]:
			var st := load_wav(dir.path_join(String(e.file)))
			if st != null:
				vs.append({"stream": st, "pitch": float(e.get("pitch", 1.0))})
		if not vs.is_empty():
			pack[String(name)] = vs
	_paper()


## 絵の演技の音（audio/acts/<名前>_<番号>.ogg。フリー素材から tools/act_audio.js が組む）。使う物だけ、最初に鳴らすときに読む。
const ACTS := "res://audio/acts/"
static var _acts: Dictionary = {}


func play_act(name: String, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	if not on:
		return
	if not _acts.has(name):
		var vs: Array = []
		for i in 4:
			if FileAccess.file_exists(ACTS + "%s_%d.ogg" % [name, i]):
				vs.append(AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(ACTS + "%s_%d.ogg" % [name, i])))
		_acts[name] = vs
	var list: Array = _acts[name]
	if list.is_empty():
		return
	var p: AudioStreamPlayer = players[_next]
	_next = (_next + 1) % players.size()
	p.stream = list[randi() % list.size()]
	p.volume_db = -9.0 + vol_db
	p.pitch_scale = pitch_mul * (1.0 + (randf() - 0.5) * 0.06)
	p.play()


## シャカパチの音は紙そのものなので、どの音の組でも素材の音を使う（合成の代わりは無い）。
func _paper() -> void:
	for name in ["shaka", "pachi"]:
		if pack.has(name):
			continue
		var vs: Array = []
		for i in 3:
			var st := load_wav("res://audio/sets/tavern/sfx/%s_%d.wav" % [name, i])
			if st != null:
				vs.append({"stream": st, "pitch": 1.0})
		if not vs.is_empty():
			pack[name] = vs


## 取りこみを通さない WAV（16bit の PCM）を読む。
static func load_wav(path: String, loop: bool = false) -> AudioStreamWAV:
	var key := path + ("#loop" if loop else "")
	if _file_cache.has(key):
		return _file_cache[key]
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 44 or b.slice(0, 4).get_string_from_ascii() != "RIFF":
		return null
	var pos := 12
	var ch := 1
	var rate := 44100
	var data := PackedByteArray()
	while pos + 8 <= b.size():
		var id := b.slice(pos, pos + 4).get_string_from_ascii()
		var n := b.decode_u32(pos + 4)
		if id == "fmt ":
			ch = b.decode_u16(pos + 10)
			rate = b.decode_u32(pos + 12)
			if b.decode_u16(pos + 22) != 16:
				return null
		elif id == "data":
			data = b.slice(pos + 8, mini(pos + 8 + n, b.size()))
		pos += 8 + n + (n & 1)
	if data.is_empty():
		return null
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.stereo = ch == 2
	st.mix_rate = rate
	st.data = data
	if loop:
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_begin = 0
		st.loop_end = data.size() / (2 * ch)
	_file_cache[key] = st
	return st


# =====================================================================
# 合成
# =====================================================================
func _rnd() -> float:
	_seed = (_seed * 1103515245 + 12345) & 0x7FFFFFFF
	return float(_seed) / 1073741824.0 - 1.0


func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))
	return b


## 減衰する正弦（f0→f1 へ滑らせられる）。
func _tone(b: PackedFloat32Array, at: float, f0: float, f1: float, dur: float, amp: float, decay: float) -> void:
	var n := int(dur * RATE)
	var s := int(at * RATE)
	var ph := 0.0
	for i in n:
		if s + i >= b.size():
			break
		var k := float(i) / n
		ph += TAU * lerpf(f0, f1, k) / RATE
		b[s + i] += sin(ph) * amp * exp(-k * decay) * minf(1.0, i / 40.0)


## 雑音（lp＝こもらせる量 0..1、hp＝低い音を削る量 0..1）。env は山なり（rise 0..1 の位置が頂点）。
func _noise(b: PackedFloat32Array, at: float, dur: float, amp: float, lp: float, hp: float, rise: float = 0.0, decay: float = 4.0) -> void:
	var n := int(dur * RATE)
	var s := int(at * RATE)
	var low := 0.0
	var prev := 0.0
	for i in n:
		if s + i >= b.size():
			break
		var k := float(i) / n
		var x := _rnd()
		low += (x - low) * (1.0 - lp)
		var y := low - prev * hp
		prev = low
		var env := (k / maxf(rise, 0.001)) if k < rise else exp(-(k - rise) * decay)
		b[s + i] += y * amp * env


func _make(b: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(b.size() * 2)
	for i in b.size():
		data.encode_s16(i * 2, int(clampf(b[i], -1.0, 1.0) * 32000.0))
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = RATE
	st.stereo = false
	st.data = data
	return st


func _build() -> void:
	var b: PackedFloat32Array
	# 紙をつまむ
	b = _buf(0.09)
	_noise(b, 0.0, 0.08, 0.5, 0.3, 0.8, 0.1, 7.0)
	streams["pick"] = _make(b)
	# ボタンに触れた（爪の先が鉄に当たる、ごく小さい音）
	b = _buf(0.05)
	_tone(b, 0.0, 2300.0, 1900.0, 0.03, 0.22, 7.0)
	_noise(b, 0.0, 0.012, 0.25, 0.1, 0.9, 0.05, 9.0)
	streams["tick"] = _make(b)
	# ボタンを押した（留め金が落ちる：低い当たり＋金属の短い響き）
	b = _buf(0.22)
	_tone(b, 0.0, 170.0, 85.0, 0.09, 0.8, 6.0)
	_noise(b, 0.0, 0.02, 0.5, 0.25, 0.5, 0.03, 9.0)
	for f in [940.0, 1710.0]:
		_tone(b, 0.012, f, f * 0.99, 0.18, 0.12, 8.0)
	streams["press"] = _make(b)
	# 鉄の扉が合わさる（場面の切りかわり）
	b = _buf(0.5)
	_tone(b, 0.0, 78.0, 42.0, 0.3, 1.0, 5.0)
	_noise(b, 0.0, 0.05, 0.6, 0.4, 0.3, 0.02, 8.0)
	for f in [410.0, 663.0, 1190.0, 1880.0]:
		_tone(b, 0.0, f, f * 0.995, 0.45, 0.12, 6.0)
	streams["gate"] = _make(b)
	# 引く（紙が滑る）
	b = _buf(0.16)
	_noise(b, 0.0, 0.15, 0.4, 0.5, 0.7, 0.5, 5.0)
	streams["draw"] = _make(b)
	# 配る
	b = _buf(0.4)
	for i in 4:
		_noise(b, i * 0.07, 0.06, 0.4, 0.3, 0.8, 0.1, 8.0)
	streams["deal"] = _make(b)
	# 札を出す（紙＋木）
	b = _buf(0.2)
	_noise(b, 0.0, 0.07, 0.5, 0.4, 0.6, 0.05, 8.0)
	_tone(b, 0.01, 150.0, 90.0, 0.12, 0.5, 6.0)
	streams["play"] = _make(b)
	# 卓に置く
	b = _buf(0.22)
	_tone(b, 0.0, 110.0, 70.0, 0.18, 0.8, 7.0)
	_noise(b, 0.0, 0.03, 0.4, 0.2, 0.3, 0.05, 10.0)
	streams["place"] = _make(b)
	# 卓を滑る
	b = _buf(0.24)
	_noise(b, 0.0, 0.22, 0.35, 0.75, 0.5, 0.6, 4.0)
	streams["slide"] = _make(b)
	# 手下に当たる
	b = _buf(0.24)
	_tone(b, 0.0, 95.0, 55.0, 0.2, 0.9, 6.0)
	_noise(b, 0.0, 0.05, 0.6, 0.35, 0.3, 0.02, 9.0)
	streams["hit"] = _make(b)
	# 顔に当たる（重い）
	b = _buf(0.36)
	_tone(b, 0.0, 70.0, 40.0, 0.3, 1.0, 5.0)
	_tone(b, 0.0, 180.0, 120.0, 0.1, 0.4, 8.0)
	_noise(b, 0.0, 0.08, 0.6, 0.55, 0.2, 0.02, 7.0)
	streams["hit_face"] = _make(b)
	# 鎧が防ぐ（金属）
	b = _buf(0.45)
	for f in [820.0, 1370.0, 2210.0, 3140.0]:
		_tone(b, 0.0, f, f * 0.995, 0.4, 0.22, 7.0)
	_noise(b, 0.0, 0.03, 0.5, 0.1, 0.9, 0.02, 12.0)
	streams["armor"] = _make(b)
	# 先制（鋭い）
	b = _buf(0.14)
	_tone(b, 0.0, 2000.0, 500.0, 0.11, 0.35, 5.0)
	_noise(b, 0.0, 0.05, 0.3, 0.1, 0.9, 0.05, 9.0)
	streams["first"] = _make(b)
	# 猛毒（泡）
	b = _buf(0.4)
	for i in 5:
		_tone(b, i * 0.06, 220.0 + i * 60.0, 420.0 + i * 70.0, 0.07, 0.3, 4.0)
	_noise(b, 0.0, 0.35, 0.12, 0.2, 0.9, 0.3, 3.0)
	streams["poison"] = _make(b)
	# 焦げる
	b = _buf(0.55)
	_noise(b, 0.0, 0.5, 0.35, 0.25, 0.85, 0.15, 3.0)
	for i in 6:
		_noise(b, 0.05 + i * 0.07, 0.015, 0.5, 0.1, 0.5, 0.1, 10.0)
	streams["burn"] = _make(b)
	# ベル
	b = _buf(1.5)
	for q in [[784.0, 0.5, 3.0], [1568.0 * 1.006, 0.3, 4.0], [2352.0 * 0.994, 0.2, 5.0], [3140.0, 0.12, 7.0], [392.0, 0.15, 5.0]]:
		_tone(b, 0.0, q[0], q[0], 1.4, q[1], q[2])
	_noise(b, 0.0, 0.02, 0.4, 0.1, 0.9, 0.02, 12.0)
	streams["bell"] = _make(b)
	# 王冠が動く（明るい三つの音）
	b = _buf(0.9)
	var i2 := 0
	for f in [587.33, 880.0, 1174.66]:
		_tone(b, i2 * 0.09, f, f, 0.6, 0.35, 5.0)
		_tone(b, i2 * 0.09, f * 2.01, f * 2.01, 0.4, 0.12, 7.0)
		i2 += 1
	streams["crown"] = _make(b)
	# 威光（和音がふくらむ）
	b = _buf(1.6)
	for f in [293.66, 440.0, 587.33, 739.99, 880.0]:
		_tone(b, 0.0, f, f, 1.5, 0.2, 2.2)
		_tone(b, 0.12, f * 2.0, f * 2.0, 1.2, 0.07, 3.0)
	_noise(b, 0.0, 0.5, 0.06, 0.1, 0.95, 0.4, 3.0)
	streams["glory"] = _make(b)
	# 手番（低い鐘）
	b = _buf(0.9)
	_tone(b, 0.0, 196.0, 196.0, 0.85, 0.5, 4.0)
	_tone(b, 0.0, 294.0, 294.0, 0.7, 0.25, 5.0)
	_tone(b, 0.0, 588.5, 588.5, 0.4, 0.1, 7.0)
	streams["turn"] = _make(b)
	# 判を押す（木）
	b = _buf(0.1)
	_tone(b, 0.0, 320.0, 200.0, 0.07, 0.6, 7.0)
	_noise(b, 0.0, 0.02, 0.3, 0.2, 0.5, 0.05, 10.0)
	streams["stamp"] = _make(b)
	# できない
	b = _buf(0.26)
	_tone(b, 0.0, 150.0, 120.0, 0.08, 0.6, 6.0)
	_tone(b, 0.12, 120.0, 95.0, 0.1, 0.6, 6.0)
	streams["deny"] = _make(b)
	# 脱落
	b = _buf(1.1)
	var i3 := 0
	for f in [392.0, 311.13, 233.08, 174.61]:
		_tone(b, i3 * 0.2, f, f * 0.98, 0.5, 0.35, 4.0)
		i3 += 1
	streams["out"] = _make(b)
