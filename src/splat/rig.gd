extends RefCounted
## 塗りの絵の動き（art/move/<id>.move。ink-figures/noir/tools/bake_move.js が書く）。
## 描き終わった筆の跡を骨に付けて動かす：ループ（idle）と、クリックしたときの演技（act）。骨の姿を時刻から作り、粒（炎・水・羽…）の表を渡す。
## 式は ink-figures/noir/lib/motion.js と同じ。GPU の側は shaders/splat.gdshaderinc の splat_rig・fx_record。

const GLOB := 16            # 姿の表のうしろ：0 カメラのずれと寄り・1 明るさ・2〜5 光2つ・6〜13 点る所・14 そよぎの強さ・15 演技の間に余分に進む波
const FXN := 24

var note := {}
var skin: Image             # 骨の番号と重さ（面ごと：骨1・骨2・重さ・点る所・そよぎ）
var fx: Image               # 粒の値（面ごと）
var ramp: Image             # 粒の色の表（64 × 行）
var frames: Array = []      # 1コマ＝PackedVector4Array（骨×3 ＋ GLOB）
var bones := 0
var idle_len := 6.0
var idle_n := 1
var act_len := 0.0
var act_n := 0
var solid := 0              # 粒の数：筆の跡・ぼけた光
var soft := 0
var sway: Array = []        # そよぎ（草・水面・葉・布の波）：{k 波の向きと細かさ, j ばらつき, d ゆれる向き, n 1周に渡る波の数, c 光る色}


## ファイルの中身から（デスクトップ。裏の糸で呼んでよい）。読めなければ null。
static func parse(b: PackedByteArray):
	if b.size() < 18 or b.slice(0, 6).get_string_from_ascii() != "RMOV1\n":
		return null
	var at := 10 + b.decode_u32(6)
	return build(b.slice(10, at).get_string_from_utf8(), b.slice(at + 8, at + 8 + b.decode_u32(at)).decompress(b.decode_u32(at + 4), FileAccess.COMPRESSION_DEFLATE))


static func build(text: String, raw: PackedByteArray):
	var m: Variant = JSON.parse_string(text)
	if not m is Dictionary:
		return null
	var r = new()
	r.note = m
	r.bones = int(m.bones)
	r.idle_len = float(m.idle.len)
	r.idle_n = int(m.idle.n)
	r.act_len = float(m.act.len)
	r.act_n = int(m.act.n)
	r.solid = int(m.fx.solid)
	r.soft = int(m.fx.soft)
	var rows := int(m.rows)
	var cols := int(m.cols)
	var n: int = r.idle_n + r.act_n
	r.sway = m.get("sway", [])
	var planes := int(m.get("planes", 4))
	var a := rows * 256 * planes
	var z := a + n * cols * 8
	var y := z + int(m.fx.rows) * 512 * FXN
	if cols != r.bones * 3 + GLOB or raw.size() != y + int(m.ramps) * 256:
		return null
	r.skin = Image.create_from_data(256, rows * planes, false, Image.FORMAT_R8, raw.slice(0, a))
	r.fx = Image.create_from_data(256, int(m.fx.rows) * FXN, false, Image.FORMAT_RH, raw.slice(z, y))
	r.ramp = Image.create_from_data(64, int(m.ramps), false, Image.FORMAT_RGBA8, raw.slice(y))
	var img := Image.create_from_data(cols, n, false, Image.FORMAT_RGBAH, raw.slice(a, z))
	img.convert(Image.FORMAT_RGBAF)
	var all := img.get_data().to_vector4_array()
	for i in n:
		r.frames.append(all.slice(i * cols, (i + 1) * cols))
	return r


func _at(from: int, n: int, x: float) -> PackedVector4Array:
	var i := clampi(int(x), 0, n - 1)
	var a: PackedVector4Array = frames[from + i]
	var b: PackedVector4Array = frames[from + mini(i + 1, n - 1)]
	var k := x - float(i)
	var out := a.duplicate()
	for j in a.size():
		out[j] = a[j].lerp(b[j], k)
	return out


## そよぎの、いまの位相（周）。g＝姿の表のうしろ（GLOB 本）。
func sway_phase(idle_t: float, g: PackedVector4Array) -> Array:
	var out := []
	for i in sway.size():
		out.append(fposmod(float(sway[i].n) * fposmod(idle_t, idle_len) / idle_len + g[15][i], 1.0))
	return out


## 時刻 → 姿。act_t が負ならループだけ。演技の入りと戻りは、ループの姿と短く混ぜる。
## k＝ループの強さ（0＝描いたままの姿 〜 1）。平らな絵と入れ替わった直後に、姿が飛ばないようにする。
func pose(idle_t: float, act_t: float, k: float = 1.0) -> PackedVector4Array:
	var q := _at(0, idle_n, fposmod(idle_t, idle_len) / idle_len * float(idle_n - 1))
	if k < 1.0:
		for j in q.size():
			q[j] *= k
		q[bones * 3].w += 1.0 - k          # 寄りと明るさは、1 が「そのまま」
		q[bones * 3 + 1].x += 1.0 - k
	if act_t >= 0.0 and act_n > 1:
		var mix := smoothstep(0.0, 0.15, act_t) * (1.0 - smoothstep(act_len - 0.3, act_len, act_t))
		var a := _at(idle_n, act_n, clampf(act_t / act_len, 0.0, 1.0) * float(act_n - 1))
		for j in q.size():
			q[j] = q[j].lerp(a[j], mix)
		q[bones * 3 + 15] = a[bones * 3 + 15]
	return q
