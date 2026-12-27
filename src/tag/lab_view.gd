extends Node2D
## LAB の画面（題の画面と、対戦・デッキ作りの最中の両方から開く重ね画面）。卓（table.gd）は lab_open() で呼ぶだけ。
## 項目は Lab.items()：どの担当が登録したものも、見出し（group）ごとに出る。数値は −／＋（押しっぱなしで送る）、真偽は 切／入、選択は横並び。
## 変えた値はその場で効き（changed を卓が受ける）、この端末に残る。項目ごとと、ぜんぶの「初期値に戻す」がある。
## 「Agent用にコピー」と「.txt保存」は同じ本文（Lab.report）。コピーできない環境のために、全文を選べる欄にも出す。
## 本文に入るのは、ゲーム名・版・いまのパターン・調整項目だけ（名前や端末の場所は入れない）。どこへも自動では送らない。

signal changed(id: String)        # 値が変わった（"" は全部）

const Lab = preload("lab.gd")
const U = preload("res://src/battle/util.gd")
const PLAY_LOG := "res://src/tag/play_log.gd"     # 別の担当の「遊んだ記録」（PlayLog.text()・copy()）。あれば、ここからも出せる
const PER_PAGE := 9
const X0 := 210.0
const Y0 := 90.0
const W := 1500.0
const H := 900.0

var t                             # 卓（table.gd）
var look
var shown := false
var tab := ""                     # 見ている見出し
var page := 0
var view := "items"               # items＝調整項目｜text＝全文を選べる欄
var note := ""                    # 下の一言（コピーした、など）
var hot := ""
var box: TextEdit
var save_dir := ""                # .txt の保存先（"" ならダウンロード。試験のときだけ差しかえる）
var last_text := ""               # 最後にコピーした本文（試験が読む）
var last_path := ""               # 最後に保存した .txt（試験が読む）
var _hits: Array = []
var _mp := Vector2(-1.0, -1.0)    # 最後に見たマウスの場所
var _rep := ""                    # 押しっぱなしで送っているボタン
var _rep_t := 0.0


func setup(table) -> void:
	t = table
	look = table.look
	z_index = 120
	box = TextEdit.new()
	box.add_theme_font_override("font", look.f_body)
	box.add_theme_font_size_override("font_size", 16)
	box.add_theme_color_override("font_color", look.BONE)
	box.add_theme_color_override("font_selected_color", look.INK2)
	box.add_theme_color_override("selection_color", look.BONE)
	box.add_theme_color_override("caret_color", look.BONE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = look.INK2
	sb.border_color = look.BONE
	sb.set_border_width_all(3)
	sb.set_content_margin_all(15.0)
	box.add_theme_stylebox_override("normal", sb)
	box.add_theme_stylebox_override("focus", sb)
	box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.hide()
	add_child(box)
	set_process(true)


# ================================================================ 卓から呼ぶ
func open() -> void:
	shown = true
	view = "items"
	note = ""
	hot = ""
	_mp = Vector2(-1.0, -1.0)
	_rep = ""
	box.hide()
	if not Lab.groups().has(tab):
		tab = String(Lab.groups()[0]) if not Lab.groups().is_empty() else ""
	page = 0
	queue_redraw()


func close() -> void:
	shown = false
	_rep = ""
	box.hide()
	box.release_focus()
	queue_redraw()


func is_open() -> bool:
	return shown


## コピーと保存の本文（頭の行は卓が作る：ゲーム名・版・いまのパターン）。
func report_text() -> String:
	return Lab.report(t.lab_head())


## 本文をクリップボードへ（Web は、ブラウザの口も使う）。できたかどうかは、デスクトップでは読み戻して確かめる。
static func copy_text(text: String) -> bool:
	if OS.has_feature("web"):
		DisplayServer.clipboard_set(text)
		JavaScriptBridge.eval("navigator.clipboard&&navigator.clipboard.writeText(%s)" % JSON.stringify(text), true)
		return true
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return false              # 画面のない起動（試験）など。全文を選べる欄から取れる
	DisplayServer.clipboard_set(text)
	return DisplayServer.clipboard_get() == text


## 本文を UTF-8 の .txt にする。Web はダウンロード、ほかは dir（"" ならダウンロードのフォルダ）へ。戻り値は書いた場所（Web と失敗は ""）。
static func write_txt(text: String, dir: String = "") -> String:
	var fname := "regalion-2v2-lab-%s.txt" % Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), fname, "text/plain")
		return ""
	if dir == "":
		dir = OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path := dir.path_join(fname)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(text)
	f.close()
	return path


# ================================================================ 進行（−／＋ の押しっぱなし）
func _process(delta: float) -> void:
	if not shown or _rep == "":
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or hot != _rep:
		_rep = ""
		return
	_rep_t -= delta
	if _rep_t <= 0.0:
		_rep_t = 0.08
		_click(_rep, true)


# ================================================================ 操作（卓の _unhandled_input が先に渡す。開いている間は、ぜんぶここで使う）
func input(ev: InputEvent) -> bool:
	if not shown:
		return false
	if ev is InputEventMouseMotion:
		_hover(ev.position)
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_hover(ev.position)
		if ev.pressed:
			if hot != "":
				_click(hot, false)
				if hot.begins_with("-:") or hot.begins_with("+:"):
					_rep = hot
					_rep_t = 0.4
		else:
			_rep = ""
	elif ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_WHEEL_UP or ev.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		_page_by(-1 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY_ESCAPE:
			if view == "text":
				_click("back", false)
			else:
				_click("close", false)
	return true


func _hover(p: Vector2) -> void:
	_mp = p
	var h := _hot_at(p)
	if h != hot:
		hot = h
		queue_redraw()


func _hot_at(p: Vector2) -> String:
	for i in range(_hits.size() - 1, -1, -1):
		if (_hits[i][1] as Rect2).has_point(p):
			return String(_hits[i][0])
	return ""


## 当たりの印から四角を引く（試験が、押す場所を知るために使う）。
func rect_of(id: String) -> Rect2:
	for h in _hits:
		if String(h[0]) == id:
			return h[1]
	return Rect2()


func _click(id: String, repeat: bool) -> void:
	if id.begins_with("x:"):
		return                    # いまは押せないボタン
	if not repeat:
		t.sfx.play("pick")
	var arg := id.substr(id.find(":") + 1) if id.contains(":") else ""
	if id == "close":
		close()
		return
	if id == "back":
		view = "items"
		box.hide()
		box.release_focus()
		note = ""
	elif id.begins_with("tab:"):
		tab = arg
		page = 0
		view = "items"
		note = ""
		box.hide()
		box.release_focus()
	elif id == "pg-":
		_page_by(-1)
	elif id == "pg+":
		_page_by(1)
	elif id.begins_with("-:") or id.begins_with("+:"):
		note = ""
		if Lab.nudge(arg, -1 if id.begins_with("-:") else 1):
			changed.emit(arg)
	elif id.begins_with("set:"):
		# set:<項目>=<値>（真偽は 0／1、選択は選択肢）
		var cut := arg.rfind("=")
		var key := arg.substr(0, cut)
		var raw := arg.substr(cut + 1)
		var it := Lab.get_item(key)
		note = ""
		if not it.is_empty():
			Lab.set_val(key, (raw == "1") if String(it.kind) == "bool" else raw)
			changed.emit(key)
	elif id.begins_with("reset:"):
		Lab.reset(arg)
		changed.emit(arg)
		note = "初期値に戻した。"
	elif id == "reset_all":
		Lab.reset()
		changed.emit("")
		note = "ぜんぶ初期値に戻した。"
	elif id == "copy":
		var text := box.text if view == "text" else report_text()
		last_text = text
		var ok := copy_text(text)
		_show_text(text)
		note = "コピーした。Agent に貼って、末尾の「要望：」に書き足す。" if ok else "コピーできなかった。下の欄の文を選んでコピーする。"
	elif id == "save":
		var text2 := box.text if view == "text" else report_text()
		last_text = text2
		last_path = write_txt(text2, save_dir)
		_show_text(text2)
		if OS.has_feature("web"):
			note = ".txt をダウンロードした。中身は下の欄と同じ。"
		else:
			note = ("ダウンロードのフォルダに保存した：%s" % last_path.get_file()) if last_path != "" else "保存できなかった。下の欄の文を選んでコピーする。"
	elif id == "playlog":
		_play_log()
	queue_redraw()


func _page_by(n: int) -> void:
	if view != "items":
		return
	var p := clampi(page + n, 0, maxi(0, _pages() - 1))
	if p != page:
		page = p
		queue_redraw()


func _tab_items() -> Array:
	var out: Array = []
	for it in Lab.items():
		if Lab.group_of(it) == tab:
			out.append(it)
	return out


func _pages() -> int:
	return maxi(1, int(ceil(_tab_items().size() / float(PER_PAGE))))


## 全文を、選べる欄に出す（ぜんぶ選んだ状態で）。
func _show_text(text: String) -> void:
	view = "text"
	var o := _o()
	box.position = o + Vector2(X0 + 36.0 + 312.0, Y0 + 156.0)
	box.size = Vector2(W - 312.0 - 72.0, 588.0)
	box.text = text
	box.show()
	box.grab_focus()
	# ぜんぶ選ぶ。選び終わりを頭に置く（select_all だと末尾へ送られて、頭の行が隠れる）
	var last := box.get_line_count() - 1
	box.select(last, box.get_line(last).length(), 0, 0)
	box.set_deferred("scroll_vertical", 0.0)


## 別の担当の「遊んだ記録」があれば、その文を出してコピーする。
func _play_log() -> void:
	if not ResourceLoader.exists(PLAY_LOG):
		return
	var pl = load(PLAY_LOG)
	var text := String(pl.text())
	last_text = text
	var ok := copy_text(text)
	_show_text(text)
	note = "遊んだ記録をコピーした。" if ok else "コピーできなかった。下の欄の文を選んでコピーする。"


# ================================================================ 描く
func _o() -> Vector2:
	return Vector2(roundf((float(t.sz.x) - 1920.0) * 0.5), roundf((float(t.sz.y) - 1080.0) * 0.5))


func _add(id: String, r: Rect2) -> bool:
	_hits.append([id, r])
	return hot == id


func _draw() -> void:
	U.up = t != null and t.ph != null
	_paint()
	U.up = false


## 板の場所（スマホの拡大が読む）。
func roi() -> Rect2:
	return Rect2(_o() + Vector2(X0, Y0), Vector2(W, H)).grow(6.0)


func _paint() -> void:
	_hits = []
	if not shown or t == null or look == null:
		return
	var L = look
	var o := _o()
	L.m_dim(self, true)
	var pr := Rect2(o + Vector2(X0, Y0), Vector2(W, H))
	L.frame_box(self, pr, 3.0, 3, L.INK2)
	var x := pr.position.x + 36.0
	L.tl_bold(self, L.f_head, Vector2(x, pr.position.y + 54.0), "LAB", 48, L.BONE)
	L.tl(self, L.f_body, Vector2(x + 132.0, pr.position.y + 60.0), "調整。変えた値はその場で効いて、この端末に残る。", 16, L.BONE_SOFT)
	var cr := Rect2(pr.end.x - 36.0 - 150.0, pr.position.y + 27.0, 150.0, 48.0)
	L.m_btn(self, cr, "とじる", "", _add("close", cr))
	var head: Array = t.lab_head()
	L.tl(self, L.f_body, Vector2(x, pr.position.y + 105.0), "　／　".join(PackedStringArray(head)), 16, L.BONE)
	L.dash_line(self, Vector2(x, pr.position.y + 129.0), Vector2(pr.end.x - 36.0, pr.position.y + 129.0), 3.0, 3.0, 9.0, Color(L.BONE, 0.3))
	# ---- 見出し（左）。変えた項目がある見出しには、その数
	var gy := pr.position.y + 156.0
	# 見出しが増えても、下の段（ぜんぶ初期値に戻す）に重ならないように詰める
	var gp := minf(57.0, floorf((H - 156.0 - 150.0) / maxf(1.0, Lab.groups().size()) / 3.0) * 3.0)
	for g in Lab.groups():
		var gname := String(g)
		var n_ch := 0
		for it in Lab.items():
			if Lab.group_of(it) == gname and Lab.is_changed(String(it.id)):
				n_ch += 1
		var gr := Rect2(x, gy, 276.0, minf(48.0, gp - 3.0))
		var on := gname == tab and view == "items"
		var hov := _add("tab:" + gname, gr)
		L.m_btn(self, gr, gname, "on" if on else "tab", hov)
		if n_ch > 0:
			L.t_r(self, L.f_head, Vector2(gr.end.x - 15.0, gr.get_center().y), "■%d" % n_ch, 16, L.INK2 if (on or hov) else L.BONE)
		gy += gp
	if view == "items":
		_draw_items(pr)
	else:
		var br := Rect2(x, pr.position.y + 156.0 + 588.0 - 48.0, 276.0, 48.0)
		L.m_btn(self, br, "← 調整にもどる", "", _add("back", br))
	# ---- 下の段
	var by := pr.end.y - 36.0 - 54.0
	L.dash_line(self, Vector2(x, by - 48.0), Vector2(pr.end.x - 36.0, by - 48.0), 3.0, 3.0, 9.0, Color(L.BONE, 0.3))
	L.tl(self, L.f_body, Vector2(x, by - 21.0), note, 16, L.BONE)
	var ra := Rect2(x, by, 276.0, 54.0)
	L.m_btn(self, ra, "ぜんぶ初期値に戻す", "" if not Lab.changed().is_empty() else "off", _add("reset_all" if not Lab.changed().is_empty() else "x:reset_all", ra))
	var rx := pr.end.x - 36.0
	var rc := Rect2(rx - 300.0, by, 300.0, 54.0)
	L.m_btn(self, rc, "この文をコピー" if view == "text" else "Agent用にコピー", "go", _add("copy", rc))
	var rs := Rect2(rc.position.x - 12.0 - 180.0, by, 180.0, 54.0)
	L.m_btn(self, rs, ".txt保存", "", _add("save", rs))
	if ResourceLoader.exists(PLAY_LOG):
		var rl := Rect2(rs.position.x - 12.0 - 264.0, by, 264.0, 54.0)
		L.m_btn(self, rl, "遊んだ記録をコピー", "", _add("playlog", rl))
	var h := _hot_at(_mp)
	if h != hot:
		hot = h
		queue_redraw()


## −／＋ のボタン。記号は升目で描く（字形の有る無しや太さに頼らない）。
func _sign(r: Rect2, plus: bool, off: bool, hov: bool) -> void:
	var L = look
	L.m_btn(self, r, "", "off" if off else "", hov)
	var col: Color = Color(L.BONE, 0.4) if off else (L.INK2 if hov else L.BONE)
	var o: Vector2 = L.snap(r.get_center() - Vector2(10.5, 10.5), 3.0)      # 21×21（3px の升が 7×7）
	draw_rect(Rect2(o.x, o.y + 9.0, 21.0, 3.0), col)
	if plus:
		draw_rect(Rect2(o.x + 9.0, o.y, 3.0, 21.0), col)


func _draw_items(pr: Rect2) -> void:
	var L = look
	var x := pr.position.x + 36.0 + 312.0
	var x1 := pr.end.x - 36.0
	var items := _tab_items()
	page = clampi(page, 0, _pages() - 1)
	var y := pr.position.y + 156.0
	for i in range(page * PER_PAGE, mini(items.size(), (page + 1) * PER_PAGE)):
		var it: Dictionary = items[i]
		var id := String(it.id)
		var ch := Lab.is_changed(id)
		var cy := y + 24.0
		# 名前（変えた項目は、頭に■）
		if ch:
			draw_rect(Rect2(x, cy - 6.0, 12.0, 12.0), L.BONE)
		L.tl(self, L.f_body, Vector2(x + 24.0, cy), L.clip16(String(it.label), 450.0), 16, L.BONE)
		var cx := x + 486.0
		var extra := 0.0
		match String(it.kind):
			"num":
				var rm := Rect2(cx, y, 54.0, 48.0)
				var at_lo := float(it.value) <= float(it.lo) + 0.00001
				var at_hi := float(it.value) >= float(it.hi) - 0.00001
				_sign(rm, false, at_lo, _add(("x:" if at_lo else "-:") + id, rm))
				L.tc_bold(self, L.f_head, Vector2(cx + 54.0 + 72.0, cy), Lab.text_of(it), 32, L.BONE)
				var rp := Rect2(cx + 54.0 + 144.0, y, 54.0, 48.0)
				_sign(rp, true, at_hi, _add(("x:" if at_hi else "+:") + id, rp))
			"bool":
				for k in 2:
					var rb := Rect2(cx + k * 90.0, y, 84.0, 48.0)
					var on := bool(Lab.val(id)) == (k == 1)
					L.m_btn(self, rb, "入" if k == 1 else "切", "on" if on else "tab", _add("set:%s=%d" % [id, k], rb))
			"pick":
				# 選択肢が多いと右の「初期値」に届くので、折り返して次の段へ（12-19 BGM の曲が 7 つになった）
				var px := cx
				var lim := x1 - 240.0
				for opt in it.opts:
					var nm := Lab.pick_name(it, String(opt))
					var pw := maxf(84.0, L.m_chip_w(nm) + 24.0)
					if px > cx and px + pw > lim:
						px = cx
						extra += 54.0
					var rk := Rect2(px, y + extra, pw, 48.0)
					L.m_btn(self, rk, nm, "on" if String(Lab.val(id)) == String(opt) else "tab", _add("set:%s=%s" % [id, String(opt)], rk))
					px += pw + 6.0
		# 初期値と、その項目だけ戻すボタン
		L.t_r(self, L.f_body, Vector2(x1 - 108.0, cy), "初期値 %s" % Lab.text_of(it, it.def), 16, L.BONE_SOFT)
		if ch:
			var rr := Rect2(x1 - 96.0, y, 96.0, 48.0)
			L.m_btn(self, rr, "戻す", "", _add("reset:" + id, rr))
		y += 60.0 + extra
	if items.is_empty():
		L.tl(self, L.f_body, Vector2(x + 24.0, y + 24.0), "この見出しの項目は、まだ無い。", 16, L.BONE_SOFT)
	if _pages() > 1:
		var py := pr.position.y + 156.0 + PER_PAGE * 60.0 + 3.0
		var r1 := Rect2(x1 - 96.0 - 6.0 - 96.0, py, 96.0, 42.0)
		var r2 := Rect2(x1 - 96.0, py, 96.0, 42.0)
		L.m_btn(self, r1, "▲ 前", "" if page > 0 else "off", _add("pg-" if page > 0 else "x:pg-", r1))
		L.m_btn(self, r2, "▼ 次", "" if page < _pages() - 1 else "off", _add("pg+" if page < _pages() - 1 else "x:pg+", r2))
		L.t_r(self, L.f_body, Vector2(r1.position.x - 15.0, py + 21.0), "%d / %d" % [page + 1, _pages()], 16, L.BONE_SOFT)
