extends RefCounted
## Ink Studio の札の、焼いた連続画像（tools/ink_bake.js の出力）を読んで持っておく所。
##   InkSheets.get_sheet("k501") → {"idx": 色の番号の絵, "dep": 奥行きの絵, "pal": 色の表, "meta": json} ／ 無ければ {}
## 1枚＝色の番号（1画素1バイト）＋奥行き（同）＋色の表（256×1）。使っていない札は古い順に手放す（KEEP 枚まで）。

const DIR := "res://art/ink/"
const DIR5 := "res://art/ink5/"      # 五夜の箱で増えた絵（左右の視点なし。リンクの張り方は tools/wt.sh）
const KEEP := 48
const PRE_KEEP := 24           # 裏で読んで、まだ出していない札の数の上限（1枚 約3MB）

const SIDE_KEEP := 6           # 左右の視点を持っておく札の数（1枚ぶん＝絵8枚＝約15MB）
const SIDE_LOADS := 2          # 裏で同時に読む札の数（頼んだまま離れた札の絵が、読み終えて溜まらないように）
const RETRY_MS := 3000         # 読めなかった絵を、もう一度試すまでの間（焼き直しの途中の絵を読んだときに戻れるように）

static var _sheets: Dictionary = {}
static var _order: Array = []
static var _missing: Dictionary = {}
static var _keep_limit := KEEP
static var _pins: Dictionary = {}         # スマホだけ：描画ノードが使っている札は、棚から追い出さない。
static var _full_colors: Dictionary = {}  # 大きい見本の色は、表示する材質だけが保持する。
static var bytes := 0          # いま持っている絵の大きさ（画素＝バイト）の合計
static var _sides: Dictionary = {}         # id → [左端の視点 … 真ん中 … 右端の視点]（Texture2D）
static var _side_order: Array = []
static var _side_none: Dictionary = {}     # 左右の視点が無い札（id → 分かった時刻）
static var _side_wait: Dictionary = {}     # 裏で読んでいる最中の札（id → WorkerThreadPool の仕事の番号）
static var _side_done: Dictionary = {}     # 裏で読み終えた絵（id → [Image…]。左→右、真ん中は抜き）。_mx で守る
static var _side_part: Dictionary = {}     # スレッドの無い Web で、1枚ずつ読んでいる途中 {id, imgs, at}
static var _mx := Mutex.new()
static var _pre: Dictionary = {}           # 先に裏で読んでいる札（id → WorkerThreadPool の仕事の番号）
static var _pre_done: Dictionary = {}      # 読み終えた物（id → _read の返り）。_mx で守る
static var side_packs_loading := false     # Web で待っている間は、札をつかんだままでも到着を待つ。


static func set_phone_limit(limit: int) -> void:
	_keep_limit = limit


static func compact() -> bool:
	return _keep_limit != KEEP


static func pin(id: String) -> void:
	if not id.is_empty():
		_pins[id] = int(_pins.get(id, 0)) + 1


static func unpin(id: String) -> void:
	if not _pins.has(id):
		return
	var remaining := int(_pins[id]) - 1
	if remaining > 0:
		_pins[id] = remaining
	else:
		_pins.erase(id)
		_trim()


## その札の絵がある場所（最初の100枚は art/ink、あとから増えた絵は art/ink5）。
static func at(id: String) -> String:
	return DIR5 if not FileAccess.file_exists(DIR + id + ".json") and FileAccess.file_exists(DIR5 + id + ".json") else DIR


static func has_sheet(id: String) -> bool:
	if id == "":
		return false
	if _sheets.has(id):
		return true
	if _missing.has(id):
		if Time.get_ticks_msec() - int(_missing[id]) < RETRY_MS:
			return false
		_missing.erase(id)
	if FileAccess.file_exists(at(id) + id + ".json"):
		return true
	_missing[id] = Time.get_ticks_msec()
	return false


## 1画素1バイトの絵を読む（取り込みを通さず、PNG を直接読む。書き出した版でも同じ道で読める）。
static func _gray_image(path: String) -> Image:
	var buf := FileAccess.get_file_as_bytes(path)
	if buf.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(buf) != OK:
		return null
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	return img


static func get_sheet(id: String) -> Dictionary:
	if _sheets.has(id):
		_order.erase(id)
		_order.append(id)
		return _sheets[id]
	if not has_sheet(id):
		return {}
	if not _pre.has(id):
		return _keep(id, _make(_read(at(id), id)))
	return _keep(id, _make(_take(id)))


## 裏で読んだ物を受け取る（たいていもう終わっている。途中なら、終わるまで待つ）。
static func _take(id: String) -> Dictionary:
	WorkerThreadPool.wait_for_task_completion(int(_pre[id]))
	_pre.erase(id)
	_mx.lock()
	var got: Dictionary = _pre_done.get(id, {})
	_pre_done.erase(id)
	_mx.unlock()
	return got


## これから出す札の絵を、裏で先に読んでおく（1枚 20〜40ms。めくる瞬間に表で読むと、演出が引っかかる）。
## 出すときの get_sheet は、読み終えた絵を渡すだけになる。Web には裏の糸が無いので、何もしない（呼ぶ側が1コマに1枚ずつ読む）。
static func warm(ids: Array) -> void:
	if OS.has_feature("web"):
		return
	for i in ids:
		var id := String(i)
		if id == "" or _sheets.has(id) or _pre.has(id) or not has_sheet(id):
			continue
		if _pre.size() >= PRE_KEEP:      # 出さないまま溜まった分は、古い順に捨てる
			var old: String = _pre.keys()[0]
			if reading(old):
				return
			_take(old)
		_pre[id] = WorkerThreadPool.add_task(_read_later.bind(at(id), id))


## まだ裏で読んでいる途中か。
static func reading(id: String) -> bool:
	return _pre.has(id) and not WorkerThreadPool.is_task_completed(int(_pre[id]))


## 塗りの絵を平らなまま動かす「ずれの絵」（<id>_m.webp。無ければ null）。札の絵と一緒に手放す。
static func loop_map(id: String) -> Texture2D:
	var sh := get_sheet(id)
	if sh.is_empty() or float(sh.meta.get("loop", 0.0)) <= 0.0:
		return null
	if not sh.has("loop"):
		var buf := FileAccess.get_file_as_bytes(at(id) + id + "_m.webp")
		var img := Image.new()
		if buf.is_empty() or img.load_webp_from_buffer(buf) != OK or img.get_size() != Vector2i(375, 936):
			sh["loop"] = null
		else:
			img.convert(Image.FORMAT_R8)
			sh["loop"] = ImageTexture.create_from_image(img)
	return sh["loop"]


static func is_paint(id: String) -> bool:
	return bool(get_sheet(id).get("paint", false))


## 大きい見本では、奥行きと暗い色を小札と共有し、明るい色だけを元の解像度で持つ。
static func full_color(id: String) -> Texture2D:
	var memo: WeakRef = _full_colors.get(id)
	var tex: Texture2D = memo.get_ref() if memo != null else null
	if tex != null:
		return tex
	var img := _webp(at(id) + id + ".webp")
	if img == null:
		return null
	tex = ImageTexture.create_from_image(img)
	_full_colors[id] = weakref(tex)
	return tex


static func _read_later(dir: String, id: String) -> void:
	var got := _read(dir, id)
	_mx.lock()
	_pre_done[id] = got
	_mx.unlock()


## 絵と json を読む（裏の糸でも動く。テクスチャは作らない）。読めなければ {}。
static func _read(dir: String, id: String) -> Dictionary:
	var meta = JSON.parse_string(FileAccess.get_file_as_string(dir + id + ".json"))
	if typeof(meta) != TYPE_DICTIONARY or not _meta_ok(meta):
		return {}
	var paint := bool(meta.get("paint", false))
	var a := _webp(dir + id + ".webp", not compact()) if paint else _gray_image(dir + id + ".png")
	var b := _webp(dir + id + "_b.webp") if paint else null
	var d := _gray_image(dir + id + "_d.png")
	# 絵の大きさが json と合わないもの（焼いている途中・壊れた絵）は使わない（シェーダーが絵の外を引かないように）
	if a == null or d == null or (paint and b == null) or not _size_ok(a.get_size(), meta) or (not paint and not _size_ok(d.get_size(), meta)):
		return {}
	if paint and String(meta.get("low", "")) != "ratio" and not _size_ok(b.get_size(), meta):
		return {}
	if paint and compact():
		# 塗りの色だけを半分にする。色番号の連続画像、奥行きと暗い色の絵はそのまま。
		a.resize(maxi(1, a.get_width() / 2), maxi(1, a.get_height() / 2), Image.INTERPOLATE_BILINEAR)
		a.generate_mipmaps()
	return {"meta": meta, "paint": paint, "a": a, "b": b, "d": d}


static func _make(got: Dictionary) -> Dictionary:
	if got.is_empty():
		return {}
	var a: Image = got.a
	var dep := ImageTexture.create_from_image(got.d)
	if bool(got.paint):
		# 塗りの絵（ink-figures/noir。色数を決めず、そのままの色で持つ）。col＝ふだんの絵、low＝灯が弱まったときの絵（json の low が ratio なら、ふだんの絵との明るさの比）。混ぜると、灯がゆらぐ。
		var size := a.get_width() * a.get_height() * 5
		if compact():
			size = a.get_data().size() + got.b.get_data().size() + got.d.get_data().size()
		return {"paint": true, "col": ImageTexture.create_from_image(a), "low": ImageTexture.create_from_image(got.b), "dep": dep, "meta": got.meta, "size": size}
	var pimg := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	var plist: Array = got.meta.get("palette", [])
	for i in mini(256, plist.size()):
		pimg.set_pixel(i, 0, Color("#" + String(plist[i])))
	return {"idx": ImageTexture.create_from_image(a), "dep": dep, "pal": ImageTexture.create_from_image(pimg), "meta": got.meta, "size": a.get_width() * a.get_height() * 2}


static func _keep(id: String, sh: Dictionary) -> Dictionary:
	if sh.is_empty():
		_missing[id] = Time.get_ticks_msec()
		return {}
	_sheets[id] = sh
	_order.append(id)
	bytes += int(sh.size)
	_trim(id)
	return sh


static func _trim(newest := "") -> void:
	if _order.size() <= _keep_limit:
		return
	var i := 0
	while _order.size() > _keep_limit and i < _order.size():
		var id: String = _order[i]
		if _pins.has(id) or id == newest:
			i += 1
			continue
		_order.remove_at(i)
		bytes -= int(_sheets[id].size)
		_sheets.erase(id)
		_full_colors.erase(id)


static func _webp(path: String, mips := true) -> Image:
	var buf := FileAccess.get_file_as_bytes(path)
	if buf.is_empty():
		return null
	var img := Image.new()
	if img.load_webp_from_buffer(buf) != OK:
		return null
	img.convert(Image.FORMAT_RGB8)
	if mips:
		img.generate_mipmaps()      # 手札や場では縮めて出すので、ちらつかないように
	return img


static func _meta_ok(meta: Dictionary) -> bool:
	for k in ["frames", "fps", "cols", "rows", "w", "h", "palette"]:
		if not meta.has(k):
			return false
	return int(meta.frames) >= 1 and int(meta.cols) >= 1 and int(meta.rows) >= 1 and int(meta.w) >= 1 and int(meta.h) >= 1 \
		and int(meta.cols) * int(meta.rows) >= int(meta.frames) and float(meta.fps) > 0.0


static func _size_ok(size: Vector2, meta: Dictionary) -> bool:
	return int(size.x) == int(meta.cols) * int(meta.w) and int(size.y) == int(meta.rows) * int(meta.h)


## 持っている絵を全部手放す（終わるとき）。
static func clear() -> void:
	for k in _pre:
		WorkerThreadPool.wait_for_task_completion(int(_pre[k]))
	_pre.clear()
	_pre_done.clear()
	_sheets.clear()
	_order.clear()
	_full_colors.clear()
	_sides.clear()
	_side_order.clear()
	_side_part = {}
	bytes = 0


## 左右に振った視点の絵（見本の札・触れている手札の回り込み用。色の番号だけ）。
## 返すのは [左端 … 真ん中 … 右端] の並び（枚数は焼いた視点の数＝json の views。9 なら 0.075rad きざみ）。
## まだ手元に無ければ、裏の糸で読み始めて [] を返す（読むのに数十ミリ秒かかるので、表の描画を止めない）。
## 呼ぶ側は、[] のあいだは真ん中の絵だけで描いて、次のコマでもう一度たずねる。焼いていない札は has_sides() が false。
static func sides(id: String) -> Array:
	if _sides.has(id):
		if _side_order.back() != id:
			_side_order.erase(id)
			_side_order.append(id)
		return _sides[id]
	if not _has_side_files(id):
		return []
	var half := side_half(id)
	# 読み終えた絵を受け取る。頼んだ札がもう別の札に替わっていたぶん（だれも受け取らない絵）は、ここで捨てる
	var mine = null
	_mx.lock()
	var done: Array = _side_done.keys()
	if _side_done.has(id):
		mine = _side_done[id]
	_side_done.clear()
	_mx.unlock()
	for k in done:
		if _side_wait.has(k):
			WorkerThreadPool.wait_for_task_completion(int(_side_wait[k]))    # 終わった仕事を片づける（もう終わっているので待たない）
			_side_wait.erase(k)
	if mine != null:
		var sh := get_sheet(id)
		var ok: bool = (mine as Array).size() == half * 2 and not sh.is_empty()
		if ok:
			for img in mine:
				if not _size_ok((img as Image).get_size(), sh.meta):
					ok = false
		if not ok:
			_side_none[id] = Time.get_ticks_msec()
			return []
		var out: Array = []
		for k in half:
			out.append(ImageTexture.create_from_image(mine[k]))
		out.append(sh.idx)
		for k in half:
			out.append(ImageTexture.create_from_image(mine[half + k]))
		_sides[id] = out
		_side_order.append(id)
		while _side_order.size() > SIDE_KEEP:
			_sides.erase(String(_side_order.pop_front()))
		return out
	if OS.has_feature("nothreads"):
		_side_step(id, half)
		return []
	if _side_wait.has(id) or _side_wait.size() >= SIDE_LOADS:
		return []
	_side_wait[id] = WorkerThreadPool.add_task(_load_sides.bind(id, half))
	return []


## 左右それぞれ何枚の視点があるか（json の views が 9 なら 4）。
static func side_half(id: String) -> int:
	var sh := get_sheet(id)
	if sh.is_empty():
		return 0
	return maxi(0, (int(sh.meta.get("views", 1)) - 1) / 2)


static func has_sides(id: String) -> bool:
	return _has_side_files(id) or (side_packs_loading and not id.is_empty() and side_half(id) > 0)


## 探して、無かった札か（まだ探していない札は false）。
static func is_missing(id: String) -> bool:
	return _missing.has(id)


## Web で、あとから載せた絵が届いた（無いと覚えていた札を、もう一度見に行く）。
static func arrived(ids: Array) -> void:
	for id in ids:
		_missing.erase(id)


static func side_pack_mounted(ids: Array) -> void:
	for id in ids:
		_side_none.erase(id)


static func _has_side_files(id: String) -> bool:
	if id == "":
		return false
	if _sides.has(id) or _side_wait.has(id):
		return true
	if _side_none.has(id):
		if Time.get_ticks_msec() - int(_side_none[id]) < RETRY_MS:
			return false
		_side_none.erase(id)
	if side_half(id) > 0 and FileAccess.file_exists(DIR + id + "_l1.png"):
		return true
	_side_none[id] = Time.get_ticks_msec()
	return false


## スレッドの無い Web では、裏の糸へ頼んでもその場で8枚読んでしまい、見本を開くたびに 0.4〜0.8 秒止まる。数コマおきに1枚ずつ読む。
static func _side_step(id: String, half: int) -> void:
	var f := Engine.get_process_frames()
	if String(_side_part.get("id", "")) != id:
		_side_part = {"id": id, "imgs": [], "at": f}
		return
	if f - int(_side_part.at) < 3:
		return
	_side_part.at = f
	var imgs: Array = _side_part.imgs
	var k := imgs.size()
	var img := _gray_image(DIR + id + ("_l%d" % (half - k) if k < half else "_r%d" % (k - half + 1)) + ".png")
	if img != null:
		imgs.append(img)
	if img == null or imgs.size() == half * 2:
		_side_done[id] = imgs
		_side_part = {}


## 裏の糸：左端（_l<half>）→ _l1、_r1 → 右端（_r<half>）の順に読む。
static func _load_sides(id: String, half: int) -> void:
	var imgs: Array = []
	var names: Array = []
	for k in half:
		names.append("_l%d" % (half - k))
	for k in half:
		names.append("_r%d" % (k + 1))
	for nm in names:
		var img := _gray_image(DIR + id + String(nm) + ".png")
		if img == null:
			break
		imgs.append(img)
	_mx.lock()
	_side_done[id] = imgs
	_mx.unlock()
