extends RefCounted
## LAB の調整項目の置き場（画面は別。どこからでも Lab.reg… で足して Lab.val で読む）。
## 変えた値だけを user://settings.cfg の [lab2] に残す。id は版をまたいで同じ意味で使う。
## kind："num"（数値。lo〜hi を step 刻み）／"bool"／"pick"（opts から選ぶ）。group＝画面でまとめる見出し。
## 画面は lab_view.gd（題の画面と対戦中の「LAB」）。コピーと .txt の本文は report() が作る。

const CFG_PATH := "user://settings.cfg"
const SECTION := "lab2"
const TIDE_AGAIN := "tide_again"

const FIRST_GROUP := "演出"      # LAB を開いたときの見出し（12-17。登録の順に頼らない）
static var _items: Dictionary = {}
static var _order: Array = []
static var _loaded := false
static var _saved: Dictionary = {}
static var _path := CFG_PATH
static var once: Dictionary = {}      # 引数 --lab=<id>:<0|1> の値（その起動だけ。保存しない。撮影と点検用）


static func _static_init() -> void:
	reg_bool(TIDE_AGAIN, "目玉：引き潮（前の形）", false, "パターン")


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(_path) == OK and cf.has_section(SECTION):
		for k in cf.get_section_keys(SECTION):
			_saved[k] = cf.get_value(SECTION, k)


static func _reg(id: String, it: Dictionary) -> void:
	_load()
	if not _items.has(id):
		_order.append(id)
	it["id"] = id
	it["value"] = _fit(it, _saved.get(id, it.def))
	_items[id] = it


static func reg(id: String, label: String, def: float, lo: float, hi: float, step: float, group: String = "", unit: String = "") -> void:
	_reg(id, {"kind": "num", "label": label, "def": def, "lo": lo, "hi": hi, "step": step, "group": group, "unit": unit})


static func reg_bool(id: String, label: String, def: bool, group: String = "") -> void:
	_reg(id, {"kind": "bool", "label": label, "def": def, "group": group})


## names＝画面に出す呼び名（opts と同じ並び。省けば opts をそのまま出す）。
static func reg_pick(id: String, label: String, def: String, opts: Array, group: String = "", names: Array = []) -> void:
	_reg(id, {"kind": "pick", "label": label, "def": def, "opts": opts, "group": group, "names": names})


static func _fit(it: Dictionary, v):
	match String(it.kind):
		"num":
			if not (v is float or v is int):
				v = it.def
			var x := clampf(float(v), float(it.lo), float(it.hi))
			var st := float(it.step)
			return snappedf(x, st) if st > 0.0 else x
		"bool":
			return bool(v) if v is bool else bool(it.def)
		"pick":
			return String(v) if (it.opts as Array).has(String(v)) else String(it.def)
	return v


## 登録していない id は fallback を返す（登録の前に読んでも落ちない）。
static func val(id: String, fallback = null):
	_load()
	if once.has(id):
		return once[id]
	if _items.has(id):
		return _items[id].value
	return _saved.get(id, fallback)


static func set_val(id: String, v) -> void:
	if not _items.has(id):
		return
	once.erase(id)      # 引数で決めた値より、いま選んだ値
	var it: Dictionary = _items[id]
	it.value = _fit(it, v)
	_save()


## id が "" なら全部を初期値に戻す。
static func reset(id: String = "") -> void:
	for k in _order:
		if id == "" or id == k:
			_items[k].value = _items[k].def
	_save()


static func items() -> Array:
	var out: Array = []
	for k in _order:
		out.append(_items[k])
	return out


static func changed() -> Array:
	var out: Array = []
	for k in _order:
		if is_changed(k):
			out.append(_items[k])
	return out


static func _save() -> void:
	var cf := ConfigFile.new()
	cf.load(_path)
	# まだ登録していない id の値は、そのまま残す（あとから登録する画面のぶんを消さない）
	var keep := {}
	for k in _saved:
		if not _items.has(k):
			keep[k] = _saved[k]
	if cf.has_section(SECTION):
		cf.erase_section(SECTION)
	_saved = keep.duplicate()
	for k in keep:
		cf.set_value(SECTION, k, keep[k])
	for k in _order:
		if is_changed(k):
			cf.set_value(SECTION, k, _items[k].value)
			_saved[k] = _items[k].value
	cf.save(_path)


# ---------------------------------------------------------------- 画面（lab_view.gd）と道具が使う読み口
static func has(id: String) -> bool:
	return _items.has(id)


static func get_item(id: String) -> Dictionary:
	return _items.get(id, {})


## 初期値から変わっているか（数値は誤差を見ない）。
static func is_changed(id: String) -> bool:
	if not _items.has(id):
		return false
	var it: Dictionary = _items[id]
	if String(it.kind) == "num":
		return not is_equal_approx(float(it.value), float(it.def))
	return it.value != it.def


## 見出しの並び（登録した順。見出しなしは "そのほか"）。
static func groups() -> Array:
	var out: Array = []
	for k in _order:
		var gname := group_of(_items[k])
		if not out.has(gname):
			out.append(gname)
	if out.has(FIRST_GROUP):      # 開いたときの見出しは固定（どの担当が先に登録したかに左右されない）
		out.erase(FIRST_GROUP)
		out.push_front(FIRST_GROUP)
	return out


static func group_of(it: Dictionary) -> String:
	var gname := String(it.get("group", ""))
	return "そのほか" if gname == "" else gname


## 1つ動かす。数値は dir×刻み、真偽は切り替え、選択は隣へ（端で止まる）。変わったら true。
static func nudge(id: String, dir: int) -> bool:
	if not _items.has(id):
		return false
	var it: Dictionary = _items[id]
	var before = it.value
	match String(it.kind):
		"num":
			set_val(id, float(it.value) + float(dir) * float(it.step))
		"bool":
			set_val(id, not bool(it.value))
		"pick":
			var opts: Array = it.opts
			set_val(id, opts[clampi(opts.find(String(it.value)) + dir, 0, opts.size() - 1)])
	if String(it.kind) == "num":
		return not is_equal_approx(float(before), float(it.value))
	return before != it.value


## 値の見せ方（単位つき。真偽は 入／切、選択は呼び名）。v を省くと、いまの値。
static func text_of(it: Dictionary, v = null) -> String:
	if v == null:
		v = it.value
	match String(it.kind):
		"num":
			var st := float(it.step)
			var dec := 0
			if st > 0.0 and st < 1.0:
				dec = 2 if absf(st * 10.0 - roundf(st * 10.0)) > 0.001 else 1
			var num := str(int(roundf(float(v))))
			if dec == 1:
				num = "%.1f" % float(v)
			elif dec == 2:
				num = "%.2f" % float(v)
			var unit := String(it.get("unit", ""))
			return (unit + num) if unit in ["×", "x", "＋", "+"] else (num + unit)
		"bool":
			return "入" if bool(v) else "切"
		"pick":
			return pick_name(it, String(v))
	return str(v)


static func pick_name(it: Dictionary, opt: String) -> String:
	var opts: Array = it.get("opts", [])
	var names: Array = it.get("names", [])
	var i := opts.find(opt)
	return String(names[i]) if i >= 0 and i < names.size() else opt


## 「Agent用にコピー」と「.txt保存」の本文（同じもの）。head＝頭の行（ゲーム名・版・いまのパターン。呼ぶ側が渡す）。
## 入れるのは登録した調整項目だけ（名前・端末の場所などは入れない）。末尾は要望を書く欄。
static func report(head: Array) -> String:
	var out: Array = []
	for h in head:
		out.append(String(h))
	out.append("")
	out.append("■ 初期値から変えた点（初期値 → いまの値）")
	var ch := changed()
	if ch.is_empty():
		out.append("なし")
	for it in ch:
		out.append("%s [%s]　%s → %s" % [String(it.label), String(it.id), text_of(it, it.def), text_of(it)])
	out.append("")
	out.append("■ 全設定")
	for gname in groups():
		out.append("［%s］" % gname)
		for it in items():
			if group_of(it) == gname:
				out.append("%s [%s] = %s%s" % [String(it.label), String(it.id), text_of(it), "　（変更）" if is_changed(String(it.id)) else ""])
	out.append("")
	out.append("要望：")
	out.append("")
	return "\n".join(out)


## 保存先を替えて読み直す（試験用。本番の設定を汚さない）。登録ずみの項目は、その保存先の値に合わせ直す。
static func use_file(path: String) -> void:
	_path = path
	_loaded = false
	_saved.clear()
	_load()
	for k in _order:
		var it: Dictionary = _items[k]
		it.value = _fit(it, _saved.get(k, it.def))
