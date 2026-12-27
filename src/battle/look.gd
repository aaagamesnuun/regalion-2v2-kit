extends RefCounted
## 見た目（ルック）の土台。対戦画面（battle.gd）は配置と進行だけを持ち、描くところは全部ここを通る。
## 新しい見た目は、このファイルを継いで draw_* と色・字形・背景を差し替える（src/looks/*.gd）。
##
## 決まり：
##   ・札は中心が原点。大きさは a.w × a.w*1.4。draw_card の中で draw_set_transform は使わない（傾きのシェーダーが頂点を動かすため）。
##   ・ここで作ったノード（背景・仕上げ）は teardown で消す。
##   ・エンジン（battle.g）は読むだけ。

const U = preload("util.gd")
const SD = preload("skin_data.gd")
const L = preload("layout.gd")

const CARD_SHADER := """
shader_type canvas_item;
uniform vec2 tilt = vec2(0.0);
uniform vec2 half = vec2(98.0, 137.0);
uniform float lift = 0.0;
uniform float flash = 0.0;
uniform float dim = 0.0;
uniform float dissolve = 0.0;
uniform vec4 flash_col : source_color = vec4(1.0);
uniform vec4 burn_col : source_color = vec4(1.0, 0.5, 0.1, 1.0);
varying vec2 lp;
void vertex() {
	lp = VERTEX;
	vec2 n = VERTEX / half;
	float z = n.x * tilt.x + n.y * tilt.y;
	VERTEX = VERTEX * vec2(1.0 - abs(tilt.x) * 0.12, 1.0 - abs(tilt.y) * 0.12) / (1.0 - z * 0.2);
}
void fragment() {
	vec4 c = COLOR;
	float g = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	c.rgb = mix(c.rgb, mix(vec3(g), c.rgb, 0.4) * 0.6, dim);
	c.rgb = mix(c.rgb, flash_col.rgb, flash * 0.85);
	if (dissolve > 0.0) {
		float n = fract(sin(dot(floor(lp / 5.0), vec2(12.9898, 78.233))) * 43758.5453);
		float k = dissolve * 1.15;
		if (n < k - 0.08) { c.a = 0.0; }
		else if (n < k) { c.rgb = burn_col.rgb; }
	}
	COLOR = c;
}
"""

var id := "base"
var title := "土台"
var note := ""
var card_style := 0             # 札のデザインの番号（見比べ用。C キーで替える。使う見た目だけが card_styles に名前を並べる）
var card_styles: Array = []     # 札のデザインの名前（空なら切り替えなし）
var music := ""                # この見た目の対戦曲（WAV の場所。空なら共通の曲 audio/battle.wav）
var art_set := "wood"          # この見た目で最初に使う絵の組（wood｜cel）
var battle
var nodes: Array = []          # setup で作ったノード（teardown で消す）
var pal := {
	"bg": Color("14161c"), "panel": Color("23262f"), "panel2": Color("30343f"), "line": Color("e8e2d0"),
	"text": Color("f1ead8"), "text_dim": Color("a79f8c"), "ink": Color("15141a"), "paper": Color("efe6cf"),
	"accent": Color("d8432b"), "gold": Color("e0a526"), "good": Color("49a078"), "bad": Color("d8432b"),
	"atk": Color("d8432b"), "hp": Color("15141a"), "cost": Color("e0a526"),
}
var seat_cols := [Color("efe6cf"), Color("d8432b"), Color("49a078"), Color("8c6bb1"), Color("3d7fc4")]
var f_head: Font
var f_body: Font
var f_num: Font
var _shader: Shader
## 動きの数字（見た目ごとに変えてよい）。
## hover_grow＝触れた手札を、拡大ではなく幅を hover_scale 倍に広げて描き直す（ドットの字と線をにじませない見た目用）。
## 足してよい鍵：hand_w（手札の札の幅。既定 196）・hand_pitch（札の間隔の上限 152）・hand_span（両端の中心の幅の上限 800）・hand_push（触れた札のとなりを寄せる幅 26）・hand_rest（自分が動けない間、手札を下げる幅。既定 0）。
var M := {"tap_rot": PI * 0.5, "tap_scale": 0.84, "tap_shift": Vector2(0, 12), "hover_scale": 1.3, "hover_grow": false, "move": 0.24, "hit_stop": 0.05}


func _init() -> void:
	f_head = load("res://fonts/ShipporiMincho-ExtraBold.ttf")
	f_body = load("res://fonts/ZenKakuGothicNew-Bold.ttf")
	f_num = load("res://fonts/Anton-Regular.ttf")


# ================================================================ 出し入れ
func setup(b) -> void:
	battle = b
	make_bg(battle.lay_bg)
	make_post(battle.lay_post)


func teardown() -> void:
	for nd in nodes:
		if is_instance_valid(nd):
			nd.queue_free()
	nodes.clear()


## 背景。作ったノードは nodes に入れる。
func make_bg(parent: Node) -> void:
	var r := ColorRect.new()
	r.color = pal.bg
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	nodes.append(r)


## 画面全体の仕上げ（紙の目・走査線など）。要らなければ何もしない。
func make_post(_parent: Node) -> void:
	pass


## 画面の大きさが変わった。
func resized(_sz: Vector2) -> void:
	pass


## 毎フレーム（背景のシェーダーへ値を送るなど）。
func tick(_delta: float) -> void:
	pass


func full_rect(parent: Node, shader_code: String, params: Dictionary = {}) -> ColorRect:
	var r := ColorRect.new()
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = shader_code
	var m := ShaderMaterial.new()
	m.shader = sh
	for k in params:
		m.set_shader_parameter(k, params[k])
	r.material = m
	parent.add_child(r)
	nodes.append(r)
	return r


# ================================================================ 札の材料
func card_shader_code() -> String:
	return CARD_SHADER


func card_material(_a) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = card_shader_code()
	var m := ShaderMaterial.new()
	m.shader = _shader
	return m


func shadow_offset(a) -> Vector2:
	return Vector2(3.0, 5.0) * (1.0 + a.lift * 3.0) * (a.w / 196.0)


func rim_alpha(_a, t: float) -> float:
	return 0.72 + 0.28 * sin(t * 5.0)


## 攻撃の矢の見込みの字（ar.note）を、見た目が自分の draw_arrow で描くか。true なら土台は描かない。
func draws_arrow_note() -> bool:
	return false


## 縁（draw_card_rim）を毎フレーム描き直すか。流れる点線のように、時間で形が変わる縁のときだけ true。
## 描くときの時計は a._clock（縁が出ている間だけ進む）。
func rim_live(_a) -> bool:
	return false


## 名札の中心から見た、レガリアのとまる場所。
func crown_offset(pl) -> Vector2:
	if pl.is_me:
		return Vector2(-pl.box.x * 0.5 + 58.0, -pl.box.y * 0.5 - 16.0)
	return Vector2(-pl.box.x * 0.5 - 46.0, -6.0)


func seat_col(pid: int) -> Color:
	if battle == null:
		return seat_cols[0]
	var k: int = 0 if pid == battle.me else 1 + (battle.opp_index(pid) % (seat_cols.size() - 1))
	return seat_cols[k]


## 窓の中が Ink の絵のとき、その窓の場所（札の座標）と見せ方。draw_card は、ここを塗らずに空ける（body_fill）。
##   rect＝窓／upright＝札が横倒しでも中の世界は立てたまま見せる／cy＝絵の縦のどこを中心に切るか（0 上〜1 下。主役は 0.2〜0.9 にいる）
func ink_window(a) -> Dictionary:
	var s: Vector2 = a.size()
	var u: float = a.w / 100.0
	var r := Rect2(-s * 0.5, s)
	match String(a.mode):
		"unit":
			if a.tapped:
				return {"rect": r.grow(-3.5 * u), "upright": true, "cy": 0.56}
			return {"rect": Rect2(r.position + Vector2(3.5 * u, 3.5 * u), Vector2(s.x - 7.0 * u, s.y - 38.0 * u)), "upright": false, "cy": 0.56}
		"trap":
			return {"rect": Rect2(r.position + Vector2(4.0 * u, 4.0 * u), Vector2(s.x - 8.0 * u, s.x - 8.0 * u)), "upright": false, "cy": 0.56}
	return {"rect": Rect2(r.position + Vector2(4.0 * u, 4.0 * u), Vector2(s.x - 8.0 * u, 73.0 * u)), "upright": false, "cy": 0.54}



## Ink の絵の「仕上げ」のシェーダー（GLSL の関数 vec4 ink_post(vec3 col, vec2 p) を1つ書く。"" なら既定）。
## 札の枠のシェーダー（card_shader_code）と同じ「使えない札・当たった瞬間・てり・倒れるときの抜け方」を書くと、
## 枠と窓がひと続きに見える。p は札の座標（枠のシェーダーの lp と同じ）。自分の uniform は ink_style で値を入れる。
func ink_post_code() -> String:
	return ""

## Ink の絵のシェーダーへ、見た目ごとの値を送る（色がけ tint・止まっている札の色 sleep_col と混ぜ具合 asleep・奥のずれやすさ depth）。
func ink_style(a, m: ShaderMaterial) -> void:
	m.set_shader_parameter("tint", Color.WHITE)
	m.set_shader_parameter("asleep", 0.5 if (String(a.mode) == "unit" and a.tapped) else 0.0)
	ink_state(a, m)


## 駒の様子で変わる色（石になっている・白んで消えかけ）。ink_style を書き直す見た目も、これを呼ぶ
## （呼ばないと、手札に戻した札に石の色が残り、作り直した札には石の色が付かない）。
func ink_state(a, m: ShaderMaterial) -> void:
	m.set_shader_parameter("stone", float(a.fxv.get("stone_k", 1.0 if (String(a.mode) == "unit" and bool(a.pub.get("stone", false))) else 0.0)))
	m.set_shader_parameter("pale", float(a.fxv.get("pale_k", 0.0)))


## Ink の絵の代表の色。key＝"avg"（全体の平均の色）／"glow"（明るく色のある所の平均＝窓からもれる光の色）。
## Ink の絵でない札・古い焼きで色が入っていない札は fallback。
func ink_color(a, key: String, fallback: Color) -> Color:
	if a.art != null and a.ink():
		var m: Dictionary = a.art.sheet.get("meta", {})
		if m.has(key):
			return Color("#" + String(m[key]))
	return fallback


## Ink の絵でよく使われている色を、多い順に n 色まで（かけら・粒の色に）。Ink の絵でなければ空。
func ink_palette(a, n: int) -> Array:
	var out: Array = []
	if a.art != null and a.ink():
		var pl: Array = a.art.sheet.get("meta", {}).get("palette", [])
		for i in mini(n, pl.size()):
			out.append(Color("#" + String(pl[i])))
	return out


## 名札の「相棒の窓」（その人の看板ユニットの小さな Ink の絵）。使うなら {"rect": 名札の座標の四角, "cy": 絵の縦の中心, "zoom": 拡大（既定 1.8）,
## "front": true なら名札の描画の上に出す（既定は下。名札の側が窓の所を塗らずに空けておく）} を返す。{} なら窓なし。手番の人の窓だけ動く。
func plate_window(_pl) -> Dictionary:
	return {}


## 相棒の窓の色がけ（m は絵のシェーダー材料。手番でない人・脱落した人を沈める、など）。
func plate_art_style(_pl, _m: ShaderMaterial) -> void:
	pass


## 札の下の層（卓に落ちる光など）。同じ層のほかの札より下に出る。札の傾きのシェーダーは掛からない。
## under_material が返す材質が、その層に付く（null なら素のまま）。使わない見た目は何も描かない。
func under_material(_a) -> ShaderMaterial:
	return null


func draw_card_under(_ci: CanvasItem, _a) -> void:
	pass


## 札の地を塗る。窓の中が Ink の絵のときは、窓の所を塗らずに空ける。
func body_fill(a, r: Rect2, rad: float, col: Color) -> void:
	if a.ink():
		U.frame_fill(a, r, rad, ink_window(a).rect as Rect2, col)
	else:
		U.fill(a, U.rrect(r, rad), col)


func art_of(a) -> Texture2D:
	return SD.art(a.cid, battle.art_set) if a.cid != "" else null


func art_src(a, aspect: float, fy: float = 0.28) -> Rect2:
	return U.crop(SD.art_area(a.cid, battle.art_set), aspect, fy)


func name_of(a) -> String:
	return SD.name_of(a.cid, battle.art_set)


func body_of(a) -> String:
	return SD.body(a.cid)


## いま見せるキーワード（場のユニットは場で得たものも）。
func kws_of(a) -> Array:
	if not a.pub.is_empty():
		return a.pub.get("kw", [])
	return a.card.get("kw", [])


## 数字の状態：{"atk", "hp", "atk_up"（-1 下がった／0／1 上がった）, "hurt"（傷ついている）, "hp_up"}
func stats_of(a) -> Dictionary:
	var c: Dictionary = a.card
	var out := {"atk": int(c.get("atk", 0)), "hp": int(c.get("hp", 0)), "atk_up": 0, "hurt": false, "hp_up": false}
	if not a.pub.is_empty():
		out.atk = int(a.pub.atk)
		out.hp = int(a.pub.hp)
		out.atk_up = signi(int(a.pub.atk) - int(c.get("atk", 0)))
		out.hurt = int(a.pub.hp) < int(a.pub.max_hp)
		out.hp_up = int(a.pub.max_hp) > int(c.get("hp", 0)) and not out.hurt
	return out


## 札の本文の頭に付けるキーワードの並び（「突撃・不屈」）。
func kw_line(a) -> String:
	var names: Array = []
	for k in kws_of(a):
		names.append(SD.kw_name(String(k), battle.pool))
	return "・".join(names)


# ================================================================ 描く：札
func draw_card_shadow(ci: CanvasItem, a) -> void:
	var s: Vector2 = a.size()
	U.fill(ci, U.rrect(Rect2(-s * 0.5, s), 8.0), Color(0, 0, 0, 0.35))


func draw_card_rim(ci: CanvasItem, a) -> void:
	var s: Vector2 = a.size()
	var col: Color = pal.gold
	if a.hl == "target":
		col = pal.accent
	elif a.hl == "select":
		col = pal.line
	elif a.hl == "block":
		col = pal.good
	U.stroke(ci, U.rrect(Rect2(-s * 0.5, s).grow(5.0), 12.0), col, 6.0)


func draw_card(a) -> void:
	var s: Vector2 = a.size()
	var r := Rect2(-s * 0.5, s)
	if a.face_down:
		U.shape(a, U.rrect(r, 8.0), pal.panel2, pal.line, 2.0)
		return
	body_fill(a, r, 8.0, pal.paper)
	U.stroke(a, U.rrect(r, 8.0), pal.ink, 2.0)
	var t := art_of(a)
	var ar := Rect2(r.position + Vector2(6, 6), Vector2(s.x - 12, s.x - 12))
	if a.ink():
		ar = ink_window(a).rect
	elif t != null:
		a.draw_texture_rect_region(t, ar, art_src(a, 1.0))
	U.text_fit(a, f_head, Vector2(0, ar.end.y + s.y * 0.07), name_of(a), int(s.x * 0.09), s.x - 14, pal.ink)
	if String(a.card.get("kind", "")) == "m":
		var st := stats_of(a)
		U.text_c(a, f_num, Vector2(-s.x * 0.36, s.y * 0.42), str(st.atk), int(s.x * 0.16), pal.atk)
		U.text_c(a, f_num, Vector2(s.x * 0.36, s.y * 0.42), str(st.hp), int(s.x * 0.16), pal.hp)


# ================================================================ 描く：名札・王冠・卓
func draw_plate(pl) -> void:
	var r := Rect2(-pl.box * 0.5, pl.box)
	var col := seat_col(pl.pid)
	U.shape(pl, U.rrect(r, 10.0), pal.panel, col if pl.active else Color(pal.line, 0.4), 3.0 if pl.active else 1.5)
	U.text_l(pl, f_head, Vector2(r.position.x + 16, r.position.y + 26), pl.pname, 22, pal.text)
	U.text_r(pl, f_num, Vector2(r.end.x - 16, 0), str(pl.hp()), 54, pal.text)
	U.text_l(pl, f_body, Vector2(r.position.x + 16, r.end.y - 22), "金 %d　手札 %d　山 %d" % [int(pl.d.get("mana", 0)), int(pl.d.get("hand", 0)), int(pl.d.get("deck", 0))], 16, pal.text_dim)
	if pl.hl == "target":
		U.stroke(pl, U.rrect(r.grow(5.0), 13.0), pal.accent, 5.0)


func draw_crown(cr) -> void:
	var s: float = cr.size
	var pts := PackedVector2Array([Vector2(-0.5, 0.32), Vector2(-0.56, -0.2), Vector2(-0.26, 0.06), Vector2(0, -0.42),
		Vector2(0.26, 0.06), Vector2(0.56, -0.2), Vector2(0.5, 0.32)])
	for i in pts.size():
		pts[i] *= s
	U.shape(cr, pts, pal.gold, pal.ink, 2.5)


## 卓の下絵（席の区切りなど）。battle.lay_table の _draw。
func draw_table(_ci: CanvasItem) -> void:
	pass


# ================================================================ 描く：案内・ボタン・ログ
## 真ん中の案内。battle.guide ＝ {"title", "sub", "kind"（turn｜wait｜block｜aim｜over）}
func draw_guide(ci: CanvasItem) -> void:
	var gd: Dictionary = battle.guide
	if String(gd.get("title", "")) == "":
		return
	var c: Vector2 = L.guide_pos(battle.sz)
	var strong: bool = String(gd.get("kind", "")) in ["block", "aim"]
	if String(gd.get("kind", "")) == "block":
		# 攻撃されたとき：箱に入れて右へ寄せる（攻撃してきたユニットは左に止まる）
		var r: Rect2 = L.prompt_rect(battle.sz)
		U.shape(ci, U.rrect(r, 12.0), Color(pal.ink, 0.92), pal.accent, 3.0)
		U.text_fit(ci, f_head, r.get_center() + Vector2(0, -20), String(gd.title), 30, r.size.x - 40.0, pal.text)
		U.text_fit(ci, f_body, r.get_center() + Vector2(0, 24), String(gd.get("sub", "")), 18, r.size.x - 40.0, pal.text_dim)
		return
	U.text_c(ci, f_head, c + Vector2(0, -16), String(gd.title), 34 if strong else 28, Color(pal.text, 1.0 if strong else 0.7), 6, Color(pal.bg, 0.8))
	U.text_c(ci, f_body, c + Vector2(0, 22), String(gd.get("sub", "")), 19, Color(pal.text_dim, 0.95), 5, Color(pal.bg, 0.8))


## 手番を終える／通す。battle.btn ＝ {"rect", "label", "sub", "state"（go｜idle｜wait｜pass）, "hover"}
func draw_end_button(ci: CanvasItem) -> void:
	var b: Dictionary = battle.btn
	var r: Rect2 = b.rect
	var st := String(b.state)
	var col: Color = pal.panel2
	if st == "go":
		col = pal.accent
	elif st == "pass":
		col = pal.good
	elif st == "idle":
		col = pal.panel2.lightened(0.12)
	if bool(b.hover) and st != "wait":
		col = col.lightened(0.12)
	U.shape(ci, U.rrect(r, 14.0), col, pal.line if st != "wait" else Color(pal.line, 0.3), 2.5)
	U.text_c(ci, f_head, r.get_center() + Vector2(0, -8 if String(b.sub) != "" else 0), String(b.label), 30, pal.text if st != "wait" else pal.text_dim)
	U.text_c(ci, f_body, r.get_center() + Vector2(0, 26), String(b.sub), 15, Color(pal.text, 0.75))


func log_col(key: String) -> Color:
	match key:
		"gold":
			return pal.gold
		"bad":
			return pal.bad.lightened(0.25)
		"good":
			return pal.good.lightened(0.2)
		"dim":
			return pal.text_dim
	return pal.text


## ログ。battle.log_lines ＝ [{"text", "col"}]（新しいものが後ろ）
func draw_log(ci: CanvasItem) -> void:
	var r: Rect2 = L.log_rect(battle.sz)
	var lines: Array = battle.log_lines
	var y := r.end.y - 14.0
	var i := lines.size() - 1
	var shown := 0
	while i >= 0 and y > r.position.y + 10.0:
		var ln: Dictionary = lines[i]
		var rows := U.wrap_text(f_body, 15, String(ln.text), r.size.x - 20.0)
		for j in range(rows.size() - 1, -1, -1):
			if y < r.position.y + 10.0:
				break
			var fade := clampf((y - r.position.y) / 90.0, 0.0, 1.0) * (1.0 if shown < 3 else 0.72)
			U.text_l(ci, f_body, Vector2(r.position.x + 10.0, y), rows[j], 15, Color(log_col(String(ln.col)), fade), 4, Color(pal.bg, 0.55 * fade))
			y -= 20.0
		y -= 3.0
		shown += 1
		i -= 1


## 山札。
func draw_deck(ci: CanvasItem) -> void:
	var p: Vector2 = L.deck_pos(battle.sz)
	var n := int(battle.vp[battle.me].get("deck", 0)) if battle.me < battle.vp.size() else 0
	var s := Vector2(66, 92)
	for i in mini(3, maxi(1, n / 8 + 1)):
		U.shape(ci, U.rrect(Rect2(p - s * 0.5 - Vector2(i * 2.5, i * 2.5), s), 5.0), pal.panel2, pal.line, 1.5)
	U.text_c(ci, f_num, p + Vector2(-5, -4), str(n), 30, pal.text)
	U.text_c(ci, f_body, p + Vector2(-5, 62), "山札", 14, pal.text_dim)


## 言葉の説明の箱。entries ＝ [[名前, 説明]…]。r は置き場（高さは中身に合わせて使う）。
func draw_glossary(ci: CanvasItem, entries: Array, r: Rect2) -> void:
	if entries.is_empty():
		return
	var y := r.position.y
	for e in entries:
		var rows := U.wrap_text(f_body, 15, String(e[1]), r.size.x - 24.0)
		var h := 34.0 + rows.size() * 19.0
		var box := Rect2(r.position.x, y, r.size.x, h)
		U.shape(ci, U.rrect(box, 8.0), Color(pal.ink, 0.94), Color(pal.line, 0.5), 1.5)
		U.text_l(ci, f_head, box.position + Vector2(12, 17), String(e[0]), 17, pal.gold)
		var yy := box.position.y + 39.0
		for row in rows:
			U.text_l(ci, f_body, Vector2(box.position.x + 12, yy), row, 15, pal.paper)
			yy += 19.0
		y += h + 6.0


func draw_toast(ci: CanvasItem, text: String, alpha: float) -> void:
	if text == "" or alpha <= 0.0:
		return
	var c := Vector2(battle.sz.x * 0.5, L.hand_y(battle.sz) - 196.0)
	var w := U.tsize(f_body, text, 20).x + 44.0
	U.shape(ci, U.rrect(Rect2(c - Vector2(w * 0.5, 21), Vector2(w, 42)), 21.0), Color(pal.ink, 0.9 * alpha), Color(pal.line, 0.6 * alpha), 1.5)
	U.text_c(ci, f_body, c, text, 20, Color(pal.paper, alpha))


## 矢印。ar ＝ {"from", "to", "col", "ok", "kind"（atk｜aim｜threat）, "t"（秒）}
func draw_arrow(ci: CanvasItem, ar: Dictionary) -> void:
	var a: Vector2 = ar.from
	var b: Vector2 = ar.to
	if a.distance_to(b) < 24.0:
		return
	var col: Color = ar.col
	if not bool(ar.get("ok", true)):
		col = Color(pal.text_dim, 0.8)
	var mid := (a + b) * 0.5 + Vector2(0, -minf(120.0, a.distance_to(b) * 0.22))
	var pts := PackedVector2Array()
	var steps := 22
	for i in steps + 1:
		var t := float(i) / steps
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	var dir := (pts[steps] - pts[steps - 2]).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var tip := b
	var base := b - dir * 34.0
	pts[steps] = base
	ci.draw_polyline(pts, Color(pal.ink, 0.9), 15.0, true)
	ci.draw_polyline(pts, col, 9.0, true)
	var head := PackedVector2Array([tip, base + nrm * 22.0, base - nrm * 22.0])
	U.shape(ci, head, col, Color(pal.ink, 0.9), 3.0)


# ================================================================ 描く：演出
func draw_fx(ci: CanvasItem, it: Dictionary) -> void:
	var k := float(it.t) / float(it.dur)
	var p: Vector2 = it.get("pos", Vector2.ZERO)
	var col: Color = it.get("col", pal.text)
	match String(it.kind):
		"num":
			var pop := U.ease_out_back(minf(1.0, k * 5.0), 2.6)
			var a := 1.0 - smoothstep(0.7, 1.0, k)
			var sz := int(float(it.get("size", 46)) * pop)
			U.text_c(ci, f_num, p + Vector2(0, -34.0 * k), String(it.text), sz, Color(col, a), 8, Color(pal.ink, a))
		"stamp":
			var pop2 := 1.0 + 0.6 * (1.0 - smoothstep(0.0, 0.12, k))
			var a2 := 1.0 - smoothstep(0.75, 1.0, k)
			var sz2 := int(float(it.get("size", 24)) * pop2)
			var tw := U.tsize(f_head, String(it.text), sz2).x + 22.0
			U.shape(ci, U.rrect(Rect2(p - Vector2(tw * 0.5, sz2 * 0.8), Vector2(tw, sz2 * 1.6)), 6.0), Color(pal.ink, 0.88 * a2), Color(col, a2), 2.5)
			U.text_c(ci, f_head, p, String(it.text), sz2, Color(col, a2))
		"ring":
			var rr := lerpf(float(it.get("r0", 10.0)), float(it.get("r", 80.0)), 1.0 - pow(1.0 - k, 3.0))
			ci.draw_arc(p, rr, 0.0, TAU, 48, Color(col, 1.0 - k), lerpf(float(it.get("w", 8.0)), 1.0, k), true)
		"burst":
			var cnt := int(it.get("n", 9))
			var e := 1.0 - pow(1.0 - k, 3.0)
			for i in cnt:
				var ang := TAU * (float(i) + U.hash01(int(it.seed) + i)) / cnt
				var d := Vector2(cos(ang), sin(ang))
				var r0 := float(it.get("r", 70.0)) * (0.35 + 0.65 * U.hash01(int(it.seed) * 3 + i)) * e
				var len := 20.0 * (1.0 - k) + 4.0
				ci.draw_line(p + d * r0, p + d * (r0 + len), Color(col, 1.0 - k * k), 5.0 * (1.0 - k) + 1.0, true)
		"dust":
			for i in 7:
				var ang2 := TAU * U.hash01(int(it.seed) + i * 7)
				var d2 := Vector2(cos(ang2), sin(ang2) * 0.45)
				ci.draw_circle(p + d2 * (20.0 + 46.0 * k), 6.0 * (1.0 - k) + 1.0, Color(col, 0.6 * (1.0 - k)))
		"line":
			var to: Vector2 = it.to
			var head := p.lerp(to, smoothstep(0.0, 0.45, k))
			var tail := p.lerp(to, smoothstep(0.3, 1.0, k))
			ci.draw_line(tail, head, Color(col, 1.0 - k * 0.5), 5.0, true)
		"flash":
			ci.draw_rect(Rect2(Vector2.ZERO, battle.sz), Color(col, float(it.get("a", 0.5)) * (1.0 - k)))
		"rays":
			var cnt2 := int(it.get("n", 16))
			var e2 := 1.0 - pow(1.0 - k, 2.0)
			for i in cnt2:
				var ang3 := TAU * float(i) / cnt2 + float(it.get("rot", 0.0)) + k * 0.4
				var d3 := Vector2(cos(ang3), sin(ang3))
				var r1 := float(it.get("r", 260.0)) * e2
				var wd := 0.09 * (1.0 - k)
				var d4 := Vector2(cos(ang3 + wd), sin(ang3 + wd))
				U.fill(ci, PackedVector2Array([p + d3 * r1 * 0.25, p + d3 * r1, p + d4 * r1, p + d4 * r1 * 0.25]), Color(col, 0.85 * (1.0 - k)))
		"banner":
			draw_banner(ci, it, k)


## 帯（手番・罠・決着）。it ＝ {"title", "sub", "col"}、k は 0..1。
func draw_banner(ci: CanvasItem, it: Dictionary, k: float) -> void:
	var sz: Vector2 = battle.sz
	var open := smoothstep(0.0, 0.14, k) * (1.0 - smoothstep(0.86, 1.0, k))
	var h := 118.0 * open
	var y := float(it.get("y", L.guide_pos(sz).y))     # y：置く高さ（既定は案内の高さ）
	var col: Color = it.get("col", pal.accent)
	ci.draw_rect(Rect2(0, y - h * 0.5, sz.x, h), Color(pal.ink, 0.86))
	ci.draw_rect(Rect2(0, y - h * 0.5, sz.x, 4.0), col)
	ci.draw_rect(Rect2(0, y + h * 0.5 - 4.0, sz.x, 4.0), col)
	if open > 0.6:
		var slide := (1.0 - smoothstep(0.0, 0.3, k)) * 80.0
		U.text_c(ci, f_head, Vector2(sz.x * 0.5 - slide, y - (12.0 if String(it.get("sub", "")) != "" else 0.0)), String(it.title), 54, col)
		U.text_c(ci, f_body, Vector2(sz.x * 0.5 + slide, y + 34.0), String(it.get("sub", "")), 21, pal.text)


## 決着の紙。info ＝ {"won", "winner_name", "rows": [{"name","hp","alive","win"}], "hover"}。r は置き場。
func draw_result(ci: CanvasItem, info: Dictionary, r: Rect2) -> void:
	ci.draw_rect(Rect2(Vector2.ZERO, battle.sz), Color(pal.bg, 0.72))
	U.shape(ci, U.rrect(r, 18.0), pal.panel, pal.gold if bool(info.won) else pal.line, 3.0)
	U.text_c(ci, f_head, Vector2(r.get_center().x, r.position.y + 70), "戴冠" if bool(info.won) else "敗北", 64, pal.gold if bool(info.won) else pal.text)
	U.text_c(ci, f_body, Vector2(r.get_center().x, r.position.y + 128), "%s がレガリアを戴いた" % String(info.winner_name), 22, pal.text_dim)
	var y := r.position.y + 190.0
	for row in info.rows:
		var col: Color = pal.gold if bool(row.win) else (pal.text if bool(row.alive) else pal.text_dim)
		U.text_l(ci, f_head, Vector2(r.position.x + 70, y), String(row.name), 24, col)
		U.text_r(ci, f_num, Vector2(r.end.x - 70, y), str(maxi(0, int(row.hp))), 30, col)
		y += 44.0
	var br: Rect2 = info.btn
	U.shape(ci, U.rrect(br, 12.0), pal.accent.lightened(0.1) if bool(info.hover) else pal.accent, pal.line, 2.5)
	U.text_c(ci, f_head, br.get_center(), "もう一戦（R）", 28, pal.text)


## ドラフトの画面（src/draft/draft_view.gd が呼ぶ）。dv はドラフトの画面、front＝札より上に描く層か。
## いまの様子は dv.info()、ボタンは dv.btn（battle.btn と同じ形）。既定は字だけの最小。
func draw_draft(ci: CanvasItem, dv, front: bool) -> void:
	if not front:
		return
	var info: Dictionary = dv.info()
	U.text_l(ci, f_head, Vector2(40, 52), "ドラフト", 44, pal.text)
	U.text_l(ci, f_body, Vector2(300, 52), "%d束目　%d / %d 枚目" % [info.round, info.pick_in, info.pack], 22, pal.text_dim)
	U.text_l(ci, f_body, Vector2(40, 140), "取った札　%d / %d" % [(info.picked as Array).size(), info.total], 22, pal.text)
	if bool(info.waiting):
		U.text_c(ci, f_body, (info.pack_area as Rect2).get_center(), "束を待っています…", 26, pal.text_dim)
	if bool(info.done):
		U.text_c(ci, f_head, (info.pack_area as Rect2).get_center(), "デッキ完成", 64, pal.gold)
	draw_glossary(ci, info.gloss, Rect2((info.right as Rect2).position + Vector2(0, 500), Vector2((info.right as Rect2).size.x, 300)))
	draw_end_button(ci)     # battle はこの画面（dv）。dv.btn を読む


# ================================================================ 山場（差し替えてよい）
## 当たった瞬間。pos は当たった場所、face は顔かどうか。
func hit_fx(pos: Vector2, n: int, face: bool) -> void:
	battle.fx.add({"kind": "burst", "pos": pos, "col": pal.bad, "n": 8 + n, "r": 56.0 + n * 8.0, "dur": 0.34})
	battle.fx.add({"kind": "num", "pos": pos + Vector2(0, -26), "text": "-%d" % n, "col": pal.bad, "size": 54 if face else 44, "dur": 0.95})


func heal_fx(pos: Vector2, n: int) -> void:
	battle.fx.add({"kind": "num", "pos": pos + Vector2(0, -24), "text": "+%d" % n, "col": pal.good, "size": 38, "dur": 0.85})


## ユニットが場へ向かって動き出す瞬間（着いた瞬間は summon_fx）。着くまでの見せ方を仕込みたいときに使う。
func summon_begin(_a) -> void:
	pass


func summon_fx(a) -> void:
	battle.fx_low.add({"kind": "ring", "pos": a.position, "col": Color(pal.line, 0.8), "r0": a.w * 0.4, "r": a.w * 0.95, "w": 6.0, "dur": 0.36})
	battle.fx_low.add({"kind": "dust", "pos": a.position + Vector2(0, a.w * 0.6), "col": pal.line, "dur": 0.4})


func stamp(pos: Vector2, text: String, col: Color, size: int = 24, dur: float = 1.0) -> void:
	battle.fx.add({"kind": "stamp", "pos": pos, "text": text, "col": col, "size": size, "dur": dur})


## 手番の始まり。
## 手番が替わった瞬間（出来事の再生の中で呼ばれる。待たない）。既定は何もしない。
func turn_changed(_pid: int) -> void:
	pass


## 試合の始まり（札を配る前）。first＝最初に動く席。待ってよい（await）。既定は何もしない。
func start_moment(_first: int) -> void:
	pass


func turn_banner(pid: int) -> void:
	if pid == battle.me:
		battle.fx_top.add({"kind": "banner", "title": "あなたの手番", "sub": "%d 周目" % battle.v_round, "col": pal.gold, "dur": 1.15})
		await battle.wait(0.8)
	else:
		await battle.wait(0.22)


## レガリアが動く山場。from・to は席（-1 は卓の真ん中）。
func crown_moment(from: int, to: int) -> void:
	var dst: Vector2 = battle.crown_spot(to)
	battle.fx_top.add({"kind": "flash", "col": pal.gold, "a": 0.28, "dur": 0.4})
	battle.shake(0.5)
	await battle.fly_crown(dst, 0.55)
	battle.fx.add({"kind": "rays", "pos": dst, "col": pal.gold, "r": 300.0, "n": 18, "dur": 0.6})
	battle.fx.add({"kind": "ring", "pos": dst, "col": pal.gold, "r": 190.0, "w": 12.0, "dur": 0.5})
	if to >= 0:
		battle.plates[to].punch(0.16)
		var who: String = "あなた" if to == battle.me else String(battle.names[to])
		battle.fx_top.add({"kind": "banner", "title": "レガリア", "sub": "%s が奪った" % who if from >= 0 else "%s が手にした" % who, "col": pal.gold, "dur": 1.2})
	await battle.wait(0.75)


## 罠が開く。
func trap_moment(pid: int, card_id: String, manual: bool) -> void:
	var who: String = "あなた" if pid == battle.me else String(battle.names[pid])
	battle.fx_top.add({"kind": "banner", "title": "罠：%s" % SD.name_of(card_id, battle.art_set), "sub": who + ("が開いた" if manual else "の罠が開いた"), "col": pal.accent, "dur": 1.9})
	await battle.wait(0.3)


## 脱落。
func out_moment(pid: int) -> void:
	battle.shake(0.8)
	stamp(battle.plates[pid].position, "脱落", pal.bad, 40, 1.6)
	await battle.wait(0.8)


## 決着。
func over_moment(won: bool, winner: int) -> void:
	battle.fx_top.add({"kind": "flash", "col": pal.gold if won else pal.ink, "a": 0.5, "dur": 0.8})
	var who: String = "あなた" if winner == battle.me else (String(battle.names[winner]) if winner >= 0 else "？")
	battle.fx_top.add({"kind": "banner", "title": "戴冠" if won else "敗北", "sub": "%s の勝ち" % who, "col": pal.gold if won else pal.text, "dur": 2.0})
	await battle.wait(1.6)
