extends RefCounted
## 遊んだ記録。1戦ごとに1行を user://play_log.json に貯める（どのパターンを残すかを、あとで選ぶ材料）。
## ルールには使わない。オンラインでも各自の手元だけ（送らない）。名前・部屋の番号・端末の場所は入れない。
## どれも静的な関数（結果の画面からも LAB の画面からも呼べる）：
##   PlayLog.add(row) -> id          1戦ぶんを足す（同じ試合を二度足さない）。row は下の ROW の形
##   PlayLog.set_feel(id, feel)      感想を付ける（"again" また遊びたい ／ "ok" ふつう ／ "no" もういい ／ "" 取り消し）
##   PlayLog.text() -> String        パターンごとのまとめ（遊んだ回数・勝ち負け・平均の手番・言葉ごとの平均の発動回数（4人計）・
##                                   自分のマナを使った札の平均枚数（4人計。その決まりがある試合だけ）・感想の数）
##   PlayLog.copy() -> bool          まとめをクリップボードへ
##   PlayLog.save_txt() -> String    まとめを user://play_log.txt に書く（書けたら場所、だめなら ""。Web は "" ＝コピーだけ）
##   PlayLog.can_save() -> bool      保存を出してよいか（Web は false）
##   PlayLog.count() -> int          貯まっている試合の数

const Version = preload("res://version.gd")

const PATH := "user://play_log.json"
const TXT_PATH := "user://play_log.txt"
const MAX_ROWS := 3000
const FEELS := ["again", "ok", "no"]
const FEEL_NAME := {"again": "また遊びたい", "ok": "ふつう", "no": "もういい"}
## 1行の形（足りない項目は add が埋める）。
const ROW := {
	"id": "",            # 同じ試合を見分ける字（種・出来事の数など。空なら日時から作る）
	"at": "",            # 日時（その端末の時計。空なら今）
	"ver": "",           # 版（空なら今の版）
	"pattern": "",       # パターンの id（分からなければ箱の id）
	"pattern_name": "",  # その名前（まとめの見出し）
	"pool": "",          # 箱の id
	"build": "",         # 作り方の id（preset・sealed・draft・round …）
	"build_name": "",    # その名前
	"online": false,
	"game": 0,           # 総当たりの何戦目か（総当たりでなければ 0）
	"result": "",        # win｜lose｜draw
	"turns": 0,          # 手番の数
	"life": [0, 0],      # 残りライフ [味方, 敵]
	"words": {},         # 言葉の名前 → この試合で働いた回数（4人の計。結果の画面の「この箱の言葉」と同じ並び）
	"own": -1,           # 自分のマナを使って出した札の枚数（4人の計）。その決まりが無い試合は -1
	"feel": "",          # 感想
}

static var _rows: Array = []
static var _loaded := false
static var path := PATH      # 試験でファイルまで確かめるときは、別の名前にする


## 画面のない起動（試験・自動対戦）は、作者の記録を読まないし、書かない。
static func _hands_off() -> bool:
	return path == PATH and DisplayServer.get_name() == "headless"


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_rows = []
	if _hands_off() or not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if data is Array:
		for r in data:
			if r is Dictionary:
				_rows.append(r)


static func _save() -> void:
	if _hands_off():
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_rows))


static func _now() -> String:
	var d := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d %02d:%02d" % [int(d.year), int(d.month), int(d.day), int(d.hour), int(d.minute)]


static func count() -> int:
	_load()
	return _rows.size()


static func rows() -> Array:
	_load()
	return _rows.duplicate(true)


## 1戦ぶんを足して、その行の id を返す。同じ id の行がもうあれば、足さずにその id を返す（つなぎ直し・開き直し）。
static func add(row: Dictionary) -> String:
	_load()
	var r: Dictionary = ROW.duplicate(true)
	for k in row:
		if r.has(k):
			r[k] = row[k]
	if String(r.at) == "":
		r.at = _now()
	if String(r.ver) == "":
		r.ver = Version.VERSION
	if String(r.id) == "":
		r.id = "%s#%d" % [String(r.at), _rows.size()]
	for old in _rows:
		if String(old.get("id", "")) == String(r.id):
			return String(r.id)
	_rows.append(r)
	while _rows.size() > MAX_ROWS:
		_rows.pop_front()
	_save()
	return String(r.id)


static func feel_of(id: String) -> String:
	_load()
	for r in _rows:
		if String(r.get("id", "")) == id:
			return String(r.get("feel", ""))
	return ""


static func set_feel(id: String, feel: String) -> void:
	_load()
	if feel != "" and not FEELS.has(feel):
		return
	for r in _rows:
		if String(r.get("id", "")) == id:
			r["feel"] = feel
			_save()
			return


# ---------------------------------------------------------------- 文字にする
static func _num(x: float) -> String:
	return ("%.1f" % x).trim_suffix(".0")


## パターンごとのまとめ。記録が無ければ、その旨の1行。
static func text() -> String:
	_load()
	var out: PackedStringArray = []
	out.append("%s　遊んだ記録（ver%s・%s・全 %d 戦）" % [Version.NAME, Version.VERSION, _now(), _rows.size()])
	if _rows.is_empty():
		out.append("まだ記録がない。")
		return "\n".join(out) + "\n"
	# パターンごとに集める（出てきた順）
	var order: Array = []
	var by: Dictionary = {}
	for r in _rows:
		var key := String(r.get("pattern", ""))
		if key == "":
			key = String(r.get("pool", "?"))
		if not by.has(key):
			order.append(key)
			by[key] = {"name": "", "n": 0, "win": 0, "lose": 0, "draw": 0, "turns": 0, "life": [0, 0], "words": {}, "word_order": [], "own": 0, "own_n": 0,
				"feel": {"again": 0, "ok": 0, "no": 0}, "builds": {}, "build_order": [], "vers": []}
		var b: Dictionary = by[key]
		if String(r.get("pattern_name", "")) != "":
			b.name = String(r.pattern_name)
		b.n = int(b.n) + 1
		match String(r.get("result", "")):
			"win":
				b.win = int(b.win) + 1
			"lose":
				b.lose = int(b.lose) + 1
			_:
				b.draw = int(b.draw) + 1
		b.turns = int(b.turns) + int(r.get("turns", 0))
		var life = r.get("life", [0, 0])
		if life is Array and life.size() >= 2:
			b.life[0] = int(b.life[0]) + int(life[0])
			b.life[1] = int(b.life[1]) + int(life[1])
		var words = r.get("words", {})
		if words is Dictionary:
			for w in words:
				if not b.words.has(w):
					b.words[w] = 0
					b.word_order.append(w)
				b.words[w] = int(b.words[w]) + int(words[w])
		if int(r.get("own", -1)) >= 0:
			b.own = int(b.own) + int(r.own)
			b.own_n = int(b.own_n) + 1
		var feel := String(r.get("feel", ""))
		if b.feel.has(feel):
			b.feel[feel] = int(b.feel[feel]) + 1
		var bn := String(r.get("build_name", r.get("build", "")))
		if bn != "":
			if not b.builds.has(bn):
				b.builds[bn] = 0
				b.build_order.append(bn)
			b.builds[bn] = int(b.builds[bn]) + 1
		var ver := String(r.get("ver", ""))
		if ver != "" and not (b.vers as Array).has(ver):
			b.vers.append(ver)
	for key in order:
		var b2: Dictionary = by[key]
		var n := float(int(b2.n))
		out.append("")
		var head := "■ %s（%s）　%d 戦　%d勝 %d敗" % [String(b2.name) if String(b2.name) != "" else String(key), String(key), int(b2.n), int(b2.win), int(b2.lose)]
		if int(b2.draw) > 0:
			head += " %d分" % int(b2.draw)
		out.append(head)
		var bs: PackedStringArray = []
		for bn2 in b2.build_order:
			bs.append("%s %d" % [String(bn2), int(b2.builds[bn2])])
		if not bs.is_empty():
			out.append("  作り方：%s" % "・".join(bs))
		out.append("  平均の手番：%s　／　残りライフの平均：味方 %s・敵 %s" % [_num(int(b2.turns) / n), _num(int(b2.life[0]) / n), _num(int(b2.life[1]) / n)])
		var ws: PackedStringArray = []
		for w2 in b2.word_order:
			ws.append("%s %s" % [String(w2), _num(int(b2.words[w2]) / n)])
		out.append("  言葉の発動（4人計・1戦平均の回数）：%s" % ("・".join(ws) if not ws.is_empty() else "—"))
		if int(b2.own_n) > 0:
			# 発動とは分ける（使った札の枚数。一人の成果ではない）
			out.append("  自分のゴールド使用　4人計・1戦平均 %s 枚" % _num(int(b2.own) / float(int(b2.own_n))))
		var answered := int(b2.feel.again) + int(b2.feel.ok) + int(b2.feel.no)
		out.append("  感想：また遊びたい %d・ふつう %d・もういい %d（押していない %d）" % [int(b2.feel.again), int(b2.feel.ok), int(b2.feel.no), int(b2.n) - answered])
		if (b2.vers as Array).size() > 1 or ((b2.vers as Array).size() == 1 and String(b2.vers[0]) != Version.VERSION):
			out.append("  遊んだ版：%s" % "・".join(PackedStringArray(b2.vers)))
	return "\n".join(out) + "\n"


static func _is_web() -> bool:
	return OS.has_feature("web")


static func can_save() -> bool:
	return not _is_web()


## まとめをクリップボードへ（Web はブラウザのクリップボード。押した操作の中で呼ぶこと）。
static func copy() -> bool:
	var t := text()
	if _is_web():
		JavaScriptBridge.eval("navigator.clipboard&&navigator.clipboard.writeText(%s).catch(function(){})" % JSON.stringify(t))
		return true
	DisplayServer.clipboard_set(t)
	return true


## まとめを user://play_log.txt に書く。書けたら "user://play_log.txt"、だめなら ""。Web では書かない（コピーだけ）。
static func save_txt() -> String:
	if _is_web():
		return ""
	var f := FileAccess.open(TXT_PATH, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(text())
	return TXT_PATH
