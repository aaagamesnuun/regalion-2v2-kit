extends RefCounted
## 札の見た目の材料（絵・名前・言葉）。絵の組は3つ：
##   ink＝Ink Studio の動く立体の札（既定。牙と冠だけ。割り当ては ink_map.gd、絵は art/ink/）
##   wood＝本線の木版画／cel＝セル画の怪物（牙と冠だけ）。
const ART_SETS := ["ink", "wood", "cel"]
const ART_NAME := {"ink": "Ink の立体札", "wood": "木版画", "cel": "セル画の怪物"}

const Cards = preload("res://src/rules/cards.gd")
const AnimeNames = preload("anime_names.gd")
const InkMap = preload("ink_map.gd")
const InkSheets = preload("ink_sheets.gd")

const KIND_NAME := {"m": "ユニット", "s": "呪文", "t": "罠", "e": "刻印"}
const KIND_NAME_CEL := {"m": "モンスター", "s": "魔法", "t": "罠", "e": "刻印"}
## キーワードの呼び名の差し替え。
const KW_RENAME := {"忍び": "飛行"}
const KW_GLYPH := {"猛毒": "毒"}
const BOT_NAMES := ["錆びた伯爵", "沼の語り部", "片目の徴税人", "雪解けの巫女", "縫い目の傭兵", "月蝕の司祭", "麦わらの王子", "鐘守りの老婆"]
const CAST := [{"id": "kuroto", "name": "クロト"}, {"id": "homura", "name": "ホムラ"}, {"id": "serene", "name": "シオン"}, {"id": "gilbert", "name": "ギルバート"}]

static var _tex: Dictionary = {}


static func tex(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]


static func _cel_path(cid: String) -> String:
	if cid.length() == 4 and cid.begins_with("c"):
		var p := "res://art/cel/%s.jpg" % cid
		if ResourceLoader.exists(p):
			return p
	return ""


## その札にセル画の絵があるか。
static func has_cel(cid: String) -> bool:
	return _cel_path(cid) != ""


## その札の Ink の場面の id（絵の組が ink で、焼いた絵があるときだけ。無ければ ""）。
static func ink_of(cid: String, art_set: String) -> String:
	if art_set != "ink":
		return ""
	var m: Dictionary = InkMap.MAP.get(cid, {})
	var id := String(m.get("ink", ""))
	return id if InkSheets.has_sheet(id) else ""


## 札の絵（止め絵）。無ければ null。Ink の札は窓の中の絵が別にあるので、ここでは木版画を返す。
static func art(cid: String, art_set: String) -> Texture2D:
	if art_set == "cel":
		var p := _cel_path(cid)
		if p != "":
			return tex(p)
	var c: Dictionary = Cards.get_card(cid)
	return tex("res://art/wood/%s.jpg" % String(c.get("art", cid)))


## 絵の中の使ってよい範囲（画素）。木版画は下が紙の余白なので上の約8割。
static func art_area(cid: String, art_set: String) -> Rect2:
	var t := art(cid, art_set)
	if t == null:
		return Rect2(0, 0, 1, 1)
	var s := Vector2(t.get_size())
	if art_set == "cel" and has_cel(cid):
		return Rect2(Vector2.ZERO, s)
	return Rect2(0, s.y * 0.012, s.x, s.y * 0.80)


static func back(art_set: String) -> Texture2D:
	return tex("res://art/cel/back.jpg" if art_set == "cel" else "res://art/wood/back.jpg")


static func cast(i: int, crowned: bool) -> Texture2D:
	var c: Dictionary = CAST[i % CAST.size()]
	return tex("res://art/cast/%s_%s.jpg" % [String(c.id), "c" if crowned else "n"])


static func fix(s: String) -> String:
	for k in KW_RENAME:
		s = s.replace(k, KW_RENAME[k])
	return s


static func name_of(cid: String, art_set: String) -> String:
	if art_set == "ink":
		var nm := String((InkMap.MAP.get(cid, {}) as Dictionary).get("name", ""))
		if nm != "" and ink_of(cid, art_set) != "":
			return nm
	if art_set == "cel" and AnimeNames.NAME.has(cid) and has_cel(cid):
		return String(AnimeNames.NAME[cid])
	return String(Cards.get_card(cid).get("name", cid))


static func kind_name(kind: String, art_set: String) -> String:
	return String((KIND_NAME_CEL if art_set == "cel" else KIND_NAME).get(kind, ""))


## 本文（キーワードを除く）。
static func body(cid: String) -> String:
	return fix(String(Cards.get_card(cid).get("text", "")))


static func kw_name(kw: String, pool: String) -> String:
	if pool == "tag":
		return preload("res://src/tag/cards.gd").kw_name(kw)
	return fix(String(Cards.kw_names(pool).get(kw, kw)))


## キーワードの1文字の印（突・飛・毒・不・狩・連 …）。
static func kw_glyph(kw: String, pool: String) -> String:
	var nm := kw_name(kw, pool)
	return String(KW_GLYPH.get(nm, nm.substr(0, 1)))


## 説明の一覧 [[名前, 説明], …]。
static func glossary(cid: String, extra_kw: Array = []) -> Array:
	var out: Array = []
	for e in Cards.glossary(Cards.get_card(cid), extra_kw, true):
		out.append([fix(String(e[0])), fix(String(e[1]))])
	return out


## セル画の札のテーマ（機巧・猛獣 …）。
static func theme_of(cid: String) -> String:
	return String(AnimeNames.LINE_THEME.get(String(Cards.get_card(cid).get("line", "")), "crown"))
