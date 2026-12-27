extends RefCounted
## BGM の「おまかせ」（全部の曲からランダム）と、曲ごとの Good／Bad（2026-12-26 作者「色々用意して、ランダムに流してもいいかも。
## bgmをオンオフするボタンの近くにbgmのgoodとbadを押せるようにして統計を取る」）。
## 曲の一覧は audio/bgm/bgm.json（tools/bgm_sets.py）。鳴らすのは卓の music、ここは「次に何を流すか」と「票」だけ。
## - 一回りするまで同じ曲は出ない。Bad を付けた曲は次から出ない（LAB で切れる）。Good／Bad は同じボタンをもう一度押すと取り消し。
## - Web は曲を1つずつ取りに行き、流れている間に次の1曲を用意しておく。
## - 票は端末の user://bgm_votes.json に残し、記録（telemetry の ui：bgm_play・bgm_vote）でも送る。まとめは node tools/history.mjs bgm。
## 乱数はゲームと別（試合の決定性に触らない）。

const Tele = preload("telemetry.gd")
const Lab = preload("lab.gd")
const SidePacks = preload("side_packs.gd")
const MAX_BYTES := 12000000
const MIX := "mix"
const MIX_NAME := "おまかせ（全部の曲からランダム）"
const SKIP := ["tavern"]          # 作者が「ピクセルに合わない」とした前の曲は混ぜない（LAB では選べる）
const PATH := "user://bgm_votes.json"
const SHORT := 75.0               # これより短い曲は、続けて何回か流す（秒）
const HEARD := 10.0               # これだけ聞いたら「流れた」と数える（秒）

var b                             # 卓
var path := PATH
var votes := {}                   # 曲の印 → {v: 1｜-1, sec, title}
var plays := {}                   # 曲の印 → 流れた回数
var rep := 0                      # いまの曲を、あと何回続けるか
var heard := 0.0
var _rng := RandomNumberGenerator.new()
var _bag: Array = []
var _next: Dictionary = {}        # 用意のできた次の曲 {info, stream}
var _want := false                # 用意ができたら、すぐ流す
var _busy := false
var _gen := 0                     # 選び直したら増える（前の取りかけを捨てる印）
var _last := ""
var _sig := ""
var _dead := {}                   # 取れなかった曲


func _init(table) -> void:
	b = table
	_rng.randomize()
	_load()


# ================================================================ 曲
static func info_of(st: Dictionary, tr: Dictionary) -> Dictionary:
	return {"key": "%s/%s" % [st.id, String(tr.file).get_basename()], "set": String(st.id), "file": String(tr.file), "dir": String(st.dir),
		"title": String(tr.get("title", st.title)), "own": bool(st.get("own", false)), "db": float(tr.get("db", 0.0)), "sec": float(tr.get("sec", 0.0))}


func all() -> Array:
	var out: Array = []
	for st in b._bgm_list():
		if not SKIP.has(String(st.id)):
			for tr in st.get("tracks", []):
				out.append(info_of(st, tr))
	return out


func cur() -> Dictionary:
	return b._track_info[b._track_i] if b._track_i < b._track_info.size() else {}


## Good／Bad を出すか（曲が聞こえているはずのときだけ）。
func showing() -> bool:
	return b.bgm_on and not b.muted and not cur().is_empty()


static func name_of(i: Dictionary) -> String:
	return String(i.get("title", "")) + ("（自作）" if bool(i.get("own", false)) else "")


func vote_of(key: String) -> int:
	return int((votes.get(key, {}) as Dictionary).get("v", 0))


func _draw() -> Dictionary:
	if _bag.is_empty():
		var a := all().filter(func(i): return not _dead.has(i.key))
		if bool(Lab.val("bgm_skip_bad", true)):
			var good := a.filter(func(i): return vote_of(i.key) >= 0)
			if not good.is_empty():
				a = good
		for i in range(a.size() - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var x = a[i]
			a[i] = a[j]
			a[j] = x
		if a.size() > 1 and String(a[-1].key) == _last:      # 一回りの境目で、同じ曲を続けない
			a.push_front(a.pop_back())
		_bag = a
	return {} if _bag.is_empty() else _bag.pop_back()


## おまかせを始める（組を替えたとき）。
func start() -> void:
	_gen += 1
	_bag = []
	_next = {}
	_busy = false
	step()


func stop() -> void:
	_gen += 1
	_next = {}
	_want = false
	_busy = false
	rep = 0


## 次の曲へ。用意ができていなければ、できしだい流す。
func step() -> void:
	b.music.stop()
	b._tracks = []
	b._track_db = []
	b._track_info = []
	b._track_i = 0
	heard = 0.0
	rep = 0
	_want = true
	if not _next.is_empty():
		_put()
	else:
		_prepare()


func _put() -> void:
	var i: Dictionary = _next.info
	b._tracks = [_next.stream]
	b._track_db = [float(i.db)]
	b._track_info = [i]
	_next = {}
	_want = false
	_last = String(i.key)
	rep = maxi(0, ceili(SHORT / float(i.sec)) - 1) if float(i.sec) > 0.0 else 0
	b._music_sync()
	_prepare()


func _prepare() -> void:
	if _busy or not _next.is_empty():
		return
	var i := _draw()
	if i.is_empty():
		return
	if vote_of(i.key) < 0 and bool(Lab.val("bgm_skip_bad", true)) and not _bag.is_empty():      # 袋に入れたあとで Bad が付いた
		_prepare()
		return
	_busy = true
	var gen := _gen
	var s: AudioStream = null
	if b._is_web():
		s = await grab(b.get_tree(), b._js("new URL('bgm/', location.href).href") + String(i.set) + "/" + String(i.file))
		if gen != _gen:
			return
	else:
		s = AudioStreamOggVorbis.load_from_file(String(i.dir).path_join(String(i.file)))
	_busy = false
	if s == null:
		_dead[i.key] = true
		print("BGM fail ", i.key)
		if _dead.size() < 6:
			_prepare()
		return
	_next = {"info": i, "stream": s}
	if _want:
		_put()


## Web：1曲を受け取る。ブラウザの側で最後まで受け取ってから渡す（エンジンの HTTPRequest は1コマに約 4KB しか読めず、1曲に10秒近くかかる。side_packs.gd）。
static func grab(tree: SceneTree, url: String) -> AudioStream:
	JavaScriptBridge.eval(SidePacks.GRAB_JS, true)
	var job = JavaScriptBridge.get_interface("window").r2v2Grab(url, MAX_BYTES, 90000)
	while int(job.state) == 0:
		await tree.process_frame
	if int(job.state) != 1:
		print("BGM fail %s %s" % [url.get_file(), job.note])
		return null
	return AudioStreamOggVorbis.load_from_buffer(JavaScriptBridge.js_buffer_to_packed_byte_array(job.cut(0, int(job.got))))


## 毎コマ：曲が替わったらボタンを並べ直し、聞いた長さを数える。
func tick(delta: float) -> void:
	var now := sig()
	if now != _sig:
		_sig = now
		b._ui_check()
		b.lay_over.queue_redraw()
	if not b.music.playing or cur().is_empty():
		return
	var was := heard
	heard += delta
	if was < HEARD and heard >= HEARD:
		var i := cur()
		plays[i.key] = int(plays.get(i.key, 0)) + 1
		_save()
		Tele.ui("bgm_play", {"key": i.key})


# ================================================================ Good／Bad
## v＝1（Good）｜-1（Bad）。同じ物をもう一度で取り消し。Bad を付けたら次の曲へ。
func vote(v: int) -> void:
	var i := cur()
	if i.is_empty():
		return
	var now := 0 if vote_of(i.key) == v else v
	if now == 0:
		votes.erase(i.key)
	else:
		votes[i.key] = {"v": now, "sec": int(heard), "title": i.title}
	_save()
	Tele.ui("bgm_vote", {"key": i.key, "v": now, "sec": int(heard), "phase": String(b.phase)})
	b.sfx.play("pick")
	b._toast(("取り消し：" if now == 0 else "Good：" if now > 0 else "Bad：") + name_of(i) + ("　次の曲へ" if now < 0 else ""))
	if now < 0:
		b._bgm_skip()


## 卓の小さなボタンを2つ並べる（r＝2つぶんの場所）。home＝PC のホームの描き方。
func ui(r: Rect2, home: bool = false) -> void:
	if not showing():
		return
	var i := cur()
	var w := floorf((r.size.x - 6.0) * 0.5)
	for d in [["Good", 1, r.position.x], ["Bad", -1, r.end.x - w]]:
		b._ui_add(Rect2(d[2], r.position.y, w, r.size.y), d[0], KEY_NONE, "on" if vote_of(i.key) == int(d[1]) else "tab", vote.bind(int(d[1])))
		b.ui_btns[-1]["tip"] = "いまの曲：" + name_of(i)
		if home:
			b.ui_btns[-1]["home"] = ""


## ボタンを並べ直す目印（曲・票・聞こえるか）。
func sig() -> String:
	return "%s%d" % [cur().key, vote_of(cur().key)] if showing() else ""


# ================================================================ 残す
func _load() -> void:
	if DisplayServer.get_name() == "headless" and path == PATH:
		return      # 試験や自動の対戦は、作者の票を読まない・書かない
	var j = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if j is Dictionary:
		votes = j.get("votes", {})
		plays = j.get("plays", {})


func _save() -> void:
	if DisplayServer.get_name() == "headless" and path == PATH:
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"sid": Tele._sid, "votes": votes, "plays": plays}, " "))
