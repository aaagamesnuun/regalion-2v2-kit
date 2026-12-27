extends Node2D
## 札の窓の中身：Ink Studio の動く立体の絵（焼いた連続画像＋奥行き）。札（card_actor）の子で、札の描画の「うしろ」に出る。
## 札の枠は窓の所を塗らずに空けておく（look の draw_card が U.frame_fill で描く）。
## 傾けると、奥行きの絵を使って窓の奥が手前と奥でずれる。タップして横倒しの札では、中の世界は立ったまま（横長に切って見せる）。
## 見本の札と触れている手札（use_sides）は、カメラを左右へ振って焼いた絵の中から、傾きにいちばん近い1枚へ切り替える。

const InkSheets = preload("ink_sheets.gd")

## シェーダーは3つに分けてある：HEAD（絵を取る所）＋仕上げ（見た目ごと。look.ink_post_code()）＋TAIL。
## 仕上げ＝「使えない札・当たった瞬間・てり・倒れるときの抜け方」。札の枠のシェーダーと同じ描き方にそろえると、
## 枠と窓がひと続きに見える（同じ札の座標 p で書くこと）。
const HEAD := """
shader_type canvas_item;
uniform sampler2D idx_tex : filter_nearest, repeat_disable;
uniform sampler2D dep_tex : filter_nearest, repeat_disable;
uniform sampler2D pal_tex : filter_nearest, repeat_disable;
uniform float sides = 0.0;            // 1＝idx_tex に「その角度から見た絵」が入っている（見本の札・触れている手札）。ずらさずに出す
uniform vec2 grid = vec2(10.0, 8.0);  // コマの並び（列・段）
uniform vec2 cell_px = vec2(150.0, 155.0);
uniform float frames = 80.0;
uniform float fps = 10.0;
uniform float tloc = 0.0;             // この札の時刻（秒）。動いている間だけ進む（止めると、その姿のまま止まる）
uniform vec2 art_c = vec2(0.0);       // 絵の基準点（札の座標。ふつうは窓の真ん中）
uniform vec2 art_size = vec2(100.0, 103.0);        // コマ1枚ぶんの絵を、札の上でどの大きさで見せるか（幅, 高さ）
uniform vec2 art_uv = vec2(0.5, 0.5); // 基準点に来る絵の場所（コマの中の 0〜1）
uniform float rot = 0.0;              // 打ち消す札の回転（ラジアン）。場のユニットは倒れても、中の世界は立ったまま
uniform vec2 tilt = vec2(0.0);
uniform vec2 half = vec2(98.0, 137.0);
uniform float lift = 0.0;
uniform float flash = 0.0;
uniform float dim = 0.0;
uniform float dissolve = 0.0;
uniform float depth = 0.16;           // 奥のずれやすさ
uniform float pivot = 0.3;            // ずれない深さ（主役のあたり）
uniform vec4 tint : source_color = vec4(1.0);      // 見た目ごとの色がけ（rgb を掛ける）
uniform vec4 sleep_col : source_color = vec4(0.35, 0.42, 0.6, 1.0);   // 止まっている札の色（asleep で混ぜる）
uniform float asleep = 0.0;
uniform float stone = 0.0;            // 石になった割合（足もとから上へのぼる。1＝全部石）
uniform float pale = 0.0;             // 白んだ割合（紙の色へ抜ける）
uniform sampler2D live_tex : filter_nearest, repeat_disable;   // 生の3D（粒を GPU で描いた絵。SplatPlay）
uniform float live = 0.0;             // 1＝live_tex を出す（つかんだ札・大きい札。傾きに合わせて、その角度から描き直した絵）。途中の値は焼いた絵との混ぜ
uniform vec2 win_c = vec2(0.0);       // 窓の真ん中と半分の大きさ（札の座標）。下の「窓の厚み」が使う
uniform vec2 win_h = vec2(50.0, 50.0);
uniform vec2 eye = vec2(0.0);         // 札をどちら側から覗いているか（-1〜1。x＝右、y＝上）
uniform float wall = 0.0;             // 窓の厚み（札の座標での px）。0＝厚みを描かない
uniform vec4 wall_col : source_color = vec4(0.08, 0.1, 0.2, 1.0);
uniform float paint = 0.0;            // 1＝塗りの絵（色数を決めない高い解像度の絵。ink-figures/noir）
uniform sampler2D col_tex : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D low_tex : filter_linear_mipmap_anisotropic, repeat_disable;     // 灯が弱まったときの絵（low_ratio＝ふだんの絵との明るさの比。半分の大きさ）
uniform float low_ratio = 0.0;
uniform sampler2D near_tex : filter_linear, repeat_disable;     // 塗りの絵の奥行き
uniform float flick = 0.0;            // 0＝明るい 〜 1＝弱まりきった（GDScript が時刻から決める）
uniform float live_v = 0.738;         // live_tex の縦のうち、窓に使う割合（焼いた絵と同じ上 74%）
uniform float skew = 1.0;             // 傾きで札の形をゆがめる強さ（札の枠のシェーダーと同じ値に。0＝形は動かさず、窓の奥だけが動く）
uniform float mosaic = 0.0;           // 2 以上＝その数のドットをひとまとめにした粗い絵（現れる・消えるときの演出。0 と 1 はそのまま）
uniform float far_max = 1.0;           // ★の絵を枠の中に収めるとき、上の帯の「何も無い」奥行き（1）を、背景の奥行きにそろえる
uniform float pop = 0.0;              // ★の札：窓の上へはみ出す高さ（札の座標の px）。帯の中は、主役だけが見える
varying vec2 lp;

void vertex() {
	lp = VERTEX;
	vec2 n = VERTEX / half;
	float z = n.x * tilt.x + n.y * tilt.y;
	VERTEX = VERTEX * vec2(1.0 - abs(tilt.x) * 0.12 * skew, 1.0 - abs(tilt.y) * 0.12 * skew) / (1.0 - z * 0.2 * skew);
}

vec3 pal_at(sampler2D tex, vec2 cell, vec2 texel) {
	ivec2 c = ivec2(cell * cell_px + clamp(texel, vec2(0.0), cell_px - 1.0));
	float i = texelFetch(tex, c, 0).r;
	return texelFetch(pal_tex, ivec2(int(i * 255.0 + 0.5), 0), 0).rgb;
}

float dep_at(sampler2D tex, vec2 cell, vec2 p) {
	ivec2 c = ivec2(cell * cell_px + clamp(floor(p * cell_px), vec2(0.0), cell_px - 1.0));
	return texelFetch(tex, c, 0).r;
}

// ずらさずに、その場の色を取る（ドットの縁は、画面の1画素ぶんだけなめらかにする）
vec3 flat_col(sampler2D itex, vec2 cell, vec2 st, vec2 fw) {
	vec2 px = st * cell_px - 0.5;
	vec2 ip = floor(px);
	vec2 fr = clamp((px - ip - 0.5) / max(fw, vec2(0.0001)) + 0.5, 0.0, 1.0);
	vec3 a = pal_at(itex, cell, ip);
	vec3 b = pal_at(itex, cell, ip + vec2(1.0, 0.0));
	vec3 c = pal_at(itex, cell, ip + vec2(0.0, 1.0));
	vec3 d = pal_at(itex, cell, ip + vec2(1.0, 1.0));
	return mix(mix(a, b, fr.x), mix(c, d, fr.x), fr.y);
}

// 塗りの絵を、平らなまま動かす「ずれの絵」（ink-figures の noir/tools/loop_map.js）：xy＝ずれ、z＝明るさの倍率
uniform sampler2D loop_tex : filter_linear, repeat_disable;
uniform float loop_len = 0.0;      // ループの秒（0＝無し）
uniform float loop_k = 0.0;        // 効かせる割合
vec3 loop_one(vec2 st, float f) {
	vec2 c = vec2(mod(f, 5.0), floor(f / 5.0));
	vec2 p = (c * vec2(75.0, 78.0) + clamp(st * vec2(75.0, 78.0), vec2(0.5), vec2(74.5, 77.5))) / vec2(375.0, 936.0);
	return vec3(texture(loop_tex, p).r, texture(loop_tex, p + vec2(0.0, 1.0 / 3.0)).r, texture(loop_tex, p + vec2(0.0, 2.0 / 3.0)).r);
}
vec3 loop_at(vec2 st) {
	float f = fract(tloc / loop_len) * 20.0;
	vec3 v = (mix(loop_one(st, floor(f)), loop_one(st, mod(floor(f) + 1.0, 20.0)), fract(f)) * 255.0 - 128.0) / 127.0 * loop_k;
	return vec3(v.xy * 0.12, exp2(v.z));
}

// 塗りの絵：奥行きの絵を手前から奥へたどり、ずれた先の色を取る。灯のゆらぎは、弱まった絵と混ぜて出す
vec3 paint_col(vec2 st, vec2 mv, out float cut) {
	float glow_up = 1.0;
	if (loop_len > 0.0 && loop_k > 0.0) {
		vec3 lp3 = loop_at(st);
		st += lp3.xy;
		glow_up = lp3.z;
	}
	vec2 base = st - mv * pivot;
	vec2 p = base + mv;
	float prev = 0.0;
	for (int i = 0; i < 24; i++) {
		float s = (float(i) + 0.5) / 24.0;
		if (min(texture(near_tex, base + mv * s).r, far_max) <= s) {
			float lo = prev;
			float hi = s;
			for (int j = 0; j < 4; j++) {
				float mid = (lo + hi) * 0.5;
				if (min(texture(near_tex, base + mv * mid).r, far_max) <= mid) { hi = mid; } else { lo = mid; }
			}
			p = base + mv * hi;
			break;
		}
		prev = s;
	}
	cut = 1.0 - smoothstep(0.86, 0.96, texture(near_tex, p).r);
	vec3 hi = texture(col_tex, p).rgb, lo = texture(low_tex, p).rgb;
	return mix(hi, low_ratio > 0.5 ? hi * lo : lo, flick) * glow_up;
}

// 1つの視点の絵から、ずれた先の色を取る（mv＝奥行き 0→1 のあいだのずれ。pivot の深さは動かない）。
// 奥行きの絵を手前から奥へたどって、その画素に見えているものを探す。ドットの縁は、画面の1画素ぶんだけなめらかにする
vec3 view_col(sampler2D itex, sampler2D dtex, vec2 cell, vec2 st, vec2 mv, vec2 fw) {
	vec2 base = st - mv * pivot;
	vec2 p = base;
	float prev = 0.0;
	for (int i = 0; i < 48; i++) {
		float s = (float(i) + 0.5) / 48.0;
		p = base + mv * s;
		if (dep_at(dtex, cell, p) <= s) {
			// 1段戻って、半分の刻みで詰める
			float lo = prev;
			float hi = s;
			for (int j = 0; j < 4; j++) {
				float mid = (lo + hi) * 0.5;
				if (dep_at(dtex, cell, base + mv * mid) <= mid) { hi = mid; } else { lo = mid; }
			}
			p = base + mv * hi;
			break;
		}
		prev = s;
	}
	vec2 px = p * cell_px - 0.5;
	vec2 ip = floor(px);
	vec2 fr = clamp((px - ip - 0.5) / max(fw, vec2(0.0001)) + 0.5, 0.0, 1.0);
	vec3 a = pal_at(itex, cell, ip);
	vec3 b = pal_at(itex, cell, ip + vec2(1.0, 0.0));
	vec3 c = pal_at(itex, cell, ip + vec2(0.0, 1.0));
	vec3 d = pal_at(itex, cell, ip + vec2(1.0, 1.0));
	return mix(mix(a, b, fr.x), mix(c, d, fr.x), fr.y);
}

"""

## 仕上げの既定（見た目が何も指定しないとき）。col＝絵の色、p＝札の座標（中心が原点）。戻り値は色と不透明度。
## 使える uniform：tilt・half・lift・flash・dim・dissolve・TIME。自分の uniform や関数を足してもよい。
const POST_DEFAULT := """
vec4 ink_post(vec3 col, vec2 p) {
	float g = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, mix(vec3(g), col, 0.4) * 0.6, dim);
	col = mix(col, vec3(1.0), flash * 0.85);
	float a = 1.0;
	if (dissolve > 0.0) {
		float n = fract(sin(dot(floor(p / 5.0), vec2(12.9898, 78.233))) * 43758.5453);
		if (n < dissolve * 1.15) { a = 0.0; }
	}
	return vec4(col, a);
}
"""

const TAIL := """
void fragment() {
	float f = mod(floor(tloc * fps), frames);
	vec2 cell = vec2(mod(f, grid.x), floor(f / grid.x));
	// 札の回転を打ち消して、画面の向きにそろえたずれ（基準点から）で絵を引く。はみ出した所は端の色をのばす
	float cr = cos(rot);
	float sr = sin(rot);
	vec2 d = lp - art_c;
	vec2 st = clamp(art_uv + vec2(d.x * cr - d.y * sr, d.x * sr + d.y * cr) / art_size, 0.0, 1.0);
	vec2 fw = fwidth(st * cell_px);
	if (mosaic > 1.5) {
		vec2 cp = paint > 0.5 ? vec2(150.0, 155.0) : cell_px;
		st = (floor(st * cp / mosaic) + 0.5) * mosaic / cp;
		fw = vec2(0.0);
	}
	vec2 tl = vec2(tilt.x * cr - tilt.y * sr, tilt.x * sr + tilt.y * cr);
	vec3 col = vec3(0.0);
	// 窓の厚み：札の板を切り抜いた穴の内がわ。覗いている側と反対の壁が見え、奥の口（back）の中にだけ世界がある
	float side = 0.0;      // 壁なら、その面の明るさ
	float ao = 1.0;
	bool above = pop > 0.0 && lp.y < win_c.y - win_h.y;      // 窓の上の帯
	float seen = 1.0;
	if (wall > 0.01 && !above) {
		vec2 q = (lp - win_c) / win_h;
		vec2 wn = vec2(wall) / win_h;
		vec2 bc = vec2(eye.x, -eye.y) * wn;          // 奥の口の真ん中（覗いている側へずれて見える）
		vec2 bh = vec2(1.0) - wn * 0.3;
		vec2 lo = bc - bh;
		vec2 hi = bc + bh;
		// それぞれの壁：0＝奥の口の縁、1＝手前（札の面）。いちばん大きい壁が見えている（角は斜めに合わさる）
		vec2 wl = vec2(1.0) + lo;
		vec2 wh = vec2(1.0) - hi;
		float kl = wl.x > 0.0 ? (lo.x - q.x) / wl.x : -1.0;
		float kr = wh.x > 0.0 ? (q.x - hi.x) / wh.x : -1.0;
		float kt = wl.y > 0.0 ? (lo.y - q.y) / wl.y : -1.0;
		float kb = wh.y > 0.0 ? (q.y - hi.y) / wh.y : -1.0;
		float k = max(max(kl, kr), max(kt, kb));
		if (k > 0.0) {
			side = k == kl ? 0.85 : (k == kr ? 0.65 : (k == kt ? 0.45 : 1.25));
			side *= k < 0.45 ? 0.7 : 1.0;            // 奥ほど暗い（2段）
		} else {
			// 口のすぐ内がわに落ちる板の影（光は左上から。覗いて見えている壁のそばは広い）
			vec2 da = (q - lo) * win_h;
			vec2 db = (hi - q) * win_h;
			float sh = max(step(da.x, wall * (0.45 + 0.5 * max(eye.x, 0.0))), step(da.y, wall * 0.8));
			sh = max(sh, step(db.x, wall * 0.7 * max(-eye.x, 0.0)));
			ao = 1.0 - 0.3 * sh;
		}
	}
	if (side > 0.0) {
		COLOR = ink_post(wall_col.rgb * side, lp);
	} else {
	if (live < 0.999) {
	if (paint > 0.5) {
		vec2 tls = tl * min(1.0, 0.3 / max(length(tl), 0.0001));
		float cut;
		col = paint_col(st, -tls * depth, cut);
		if (above) { seen = cut; }
	} else if (sides > 0.5) {
		// 見本の札・触れている手札：カメラを左右へ振って焼いた絵の中から、傾きにいちばん近い1枚を GDScript が idx_tex に入れている。
		// 1枚の絵をずらして間を埋めると、ものの裏が伸びて破れるので、ずらさない（コマ送りの回り込み）
		col = flat_col(idx_tex, cell, st, fw);
	} else {
		// 卓と手札の札：ひかえめなずれ（1枚の絵だけで、破れずに出せる範囲）
		// 傾きが大きいと、1枚の絵のずらしでは物の裏が帯に伸びる。ずらしに使う傾きは 0.3 まで（生の3Dに切り替わるまでのつなぎでも破れない）
		vec2 tls = tl * min(1.0, 0.3 / max(length(tl), 0.0001));
		col = view_col(idx_tex, dep_tex, cell, st, -tls * depth, fw);
	}
	}
	if (live > 0.001) {
		// 生の3D：カメラの回り込みは描く側（SplatPlay）がやっているので、そのまま出す
		vec4 lc = texture(live_tex, vec2(st.x, st.y * live_v));
		col = mix(col, lc.rgb, live);
		if (above) { seen = mix(live < 0.999 ? seen : 0.0, lc.a, live); }
	}
	col *= tint.rgb * ao;
	float g = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, mix(sleep_col.rgb * 0.55, sleep_col.rgb * 1.35, g), asleep);
	if (stone > 0.0) {
		float h = 0.5 - (lp.y - win_c.y) / (2.0 * win_h.y);      // 0＝窓の下 1＝上
		float j = fract(sin(floor(lp.x / 9.0) * 12.9898) * 43758.5453) + 0.5 * fract(sin(floor(lp.x / 3.0) * 78.233) * 43758.5453);
		float front = stone * 1.2 - 0.1 + (j - 0.75) * 0.1;
		vec3 sc = mix(vec3(0.21, 0.2, 0.22), vec3(0.97, 0.93, 0.81), smoothstep(0.02, 0.82, g));
		col = h < front ? sc : (h < front + 0.022 && stone < 0.999 ? vec3(1.0, 0.86, 0.46) : col);
	}
	col = mix(col, mix(vec3(0.74, 0.735, 0.72), vec3(0.985, 0.975, 0.945), smoothstep(0.0, 0.5, g)), pale);
	COLOR = ink_post(col, lp);
	COLOR.a *= seen;
	}
}
"""

static var _shaders := {}      # 仕上げのコード → Shader（見た目ごとに1つ）

var actor
var ink := ""
var sheet: Dictionary = {}
var _pinned := ""
var _full_color := false
var rect := Rect2(-50, -70, 100, 100)      # いまの窓（描く四角。札の座標）
var _w0 := Rect2(-50, -70, 100, 100)       # 立っているときの窓と、絵の縦のどこを中心に切るか（0 上〜1 下）
var _cy0 := 0.5
var _w1 := Rect2(-50, -70, 100, 100)       # 倒れきったとき（タップ）の窓
var _cy1 := 0.5
var _follow := false       # 札の回転を打ち消して、中の世界を立てたままにする（場のユニット）
var _rot := 0.0
var pop_on := false:       # 窓の上へはみ出してよい形か（手札・見本。場の駒や小さな札では出さない）
	set(v):
		if v != pop_on:
			pop_on = v
			_place()
			queue_redraw()
var zoom := 1.0            # 絵の拡大（1＝窓を覆う大きさ。名札の小さな窓は、主役に寄せるため大きくする）
var mat: ShaderMaterial
var t := 0.12              # この札の時刻（秒）
var playing := true
var _post := ""
var _want_sides := false
var _has_sides := false
var _views: Array = []     # 左右の視点の絵（左端 … 真ん中 … 右端）
var _view := -1            # いま出している視点（_views の番号）
var _tilt_x := 0.0
var _tilt_y := 0.0

# 生の3D。
# 同時に VIEWS 枚まで：足りないときは、いちばん前から使っている札がゆずって平らに戻る。記録が無い札は、焼いた絵のまま
const SplatPlay = preload("res://src/splat/splat_play.gd")
const LIVE_YAW := 0.6       # 傾き 1 あたりのカメラの回り込み（rad）。焼いた左右の視点と同じ（傾き 0.5＝0.3rad）
const LIVE_PITCH := 0.3     # 上下。Ink Studio の札は ±0.1rad の範囲で作ってある（傾き 0.42 で 0.126rad）
const VIEWS := 2             # 同時に生の3Dで描く窓の数（手に持った札と、出したばかりの駒）
const FADE := 0.16           # 平らな絵と生の3Dの入れ替わりの秒
static var views_max := VIEWS     # 撮影の舞台（pv_stage.gd）だけが増やす
static var _views_live: Array = []
var _lv: Node = null         # いま借りている描画
var _live_k := 0.0           # 混ぜる割合（0 平ら 〜 1 生の3D）
var _letting := false        # 返す前の、平らへ戻る間
var motion := false          # 絵をその場で動かすか（持っている間・出した直後）
var depth_on := 0.0          # 窓の厚みと、主役を窓の奥へ下げるぶん（0〜1。持ち上げるほど深くなる）
var orbit := Vector2.INF     # 札の本当の向き（rad。paper.gd が入れる）。INF なら傾き（tilt）から決める
var _live_age := 0.0
var keep := false            # 親を付けかえる間（手札 → 場）、描画を手放さない
var _was_live := false
var _phase := randf() * 40.0      # 光のゆらぎの、札ごとのずれ


static func _pool() -> Array:
	_views_live = _views_live.filter(func(v): return is_instance_valid(v))
	while _views_live.size() < views_max:
		var v := SplatPlay.new()
		_views_live.append(v)
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(v)
	return _views_live


static func _held(v) -> bool:
	return v.holder != null and is_instance_valid(v.holder)


## 手札の札の場面を、つかむ前に作っておく（大事な順の ink の id）。塗りの絵は、動きも粒の表の中にあるので、記録を読んでおくだけ。
static func warm(ids: Array) -> void:
	var have := ids.filter(func(i): return SplatPlay.has_still(i))
	if not OS.has_feature("web"):      # Web は stills.gd が頼んでいる
		for i in have.slice(0, SplatPlay.STILL_KEEP - 2):
			SplatPlay.warm(i)
	SplatPlay.Feed.warm(have.filter(func(i): return not InkSheets.is_paint(i)))


func _live_claim() -> void:
	_letting = false
	if not SplatPlay.has_scene(ink):
		return
	if _lv != null and is_instance_valid(_lv) and _lv.holder == self:
		return
	var best: Node = null
	for v in _pool():
		if v.id == ink and (not _held(v) or v.holder._letting):
			best = v
			break
	if best == null:
		for v in _pool():
			if not _held(v):
				best = v
				break
	if best == null:
		for v in _pool():
			if best == null or int(v.claimed_ms) < int(best.claimed_ms):
				best = v
	if _held(best) and best.holder != self:
		best.holder._live_drop()
	best.holder = self
	best.claimed_ms = Time.get_ticks_msec()
	_lv = best
	_live_age = 0.0
	_was_live = false
	set_process(true)


## 描画を手放す（すぐ平らに戻る）。
func _live_drop() -> void:
	if _lv != null and is_instance_valid(_lv) and _lv.holder == self:
		_lv.holder = null
	_lv = null
	_live_k = 0.0
	_letting = false
	_act_wait = 0.0
	_cues = []
	mat.set_shader_parameter("live", 0.0)
	_front_step(null)
	if not playing and not paint() and not (_want_sides and not _has_sides):
		set_process(false)


func _live_release(now: bool = false) -> void:
	if _lv == null or not is_instance_valid(_lv) or _lv.holder != self:
		_live_drop()
	elif now or _live_k <= 0.0 or not is_visible_in_tree():
		var v := _lv
		_live_drop()
		v.stop_scene()
	else:
		_letting = true
		set_process(true)


func _enter_tree() -> void:
	if not sheet.is_empty():
		_pin_sheet()


func _exit_tree() -> void:
	if keep:
		return
	_unpin_sheet()
	if _lv != null:
		_live_release(true)


func _pin_sheet() -> void:
	if InkSheets.compact() and _pinned.is_empty() and is_inside_tree():
		InkSheets.pin(ink)
		_pinned = ink


func _unpin_sheet() -> void:
	InkSheets.unpin(_pinned)
	_pinned = ""


## 生の3Dを、同じ絵の別の窓へ渡す（手札の札 → 出てきた駒）。絵は途切れずに動き続ける。
func hand_to(other) -> void:
	if other == null or other == self or other.ink != ink or _lv == null or not is_instance_valid(_lv) or _lv.holder != self:
		return
	if other._lv != null:
		other._live_release(true)
	other._act_wait = _act_wait
	other._act_vol = _act_vol
	other._cues = _cues
	_act_wait = 0.0
	_cues = []
	var v := _lv
	v.holder = other
	v.claimed_ms = Time.get_ticks_msec()
	other._lv = v
	other._live_k = _live_k
	other._letting = false
	other.motion = motion
	other.set_process(true)
	_lv = null
	_live_k = 0.0
	mat.set_shader_parameter("live", 0.0)


func is_live() -> bool:
	return _lv != null and is_instance_valid(_lv) and _lv.live and _lv.id == ink


func set_motion(on: bool) -> void:
	motion = on
	if _lv != null:
		set_process(true)


## 絵の中の主役に、場面の特別な演技をさせる。
func poke() -> void:
	if is_live():
		_lv.poke()


# ───────── 演技（塗りの絵。クリックしたとき・場に出たとき）─────────
var _act_wait := 0.0         # 頼まれたが、まだ描けていない（記録が届いたら演じる。あきらめるまでの秒）
var _act_vol := 0.0
var _cues: Array = []        # まだ鳴らしていない音 [名前, 秒, 高さ, 大きさ dB]


## その札ならではの演技を1回。描ける札なら true（まだ届いていなければ、届いたら演じる）。vol＝音の大きさ（dB。-60 以下は鳴らさない）。
func act(vol: float = 0.0) -> bool:
	if _lv == null or not paint() or not SplatPlay.has_move(ink):
		return false
	if not acting():
		_act_vol = vol
		_act_wait = 3.0
	return true


func acting() -> bool:
	return _act_wait > 0.0 or (is_live() and _lv.act_t >= 0.0)


## 演技の長さ（秒）。まだ届いていなければ、およその長さ。
func act_len() -> float:
	return _lv.rig.act_len if is_live() and _lv.has_act() else 2.6


func _act_step(v, delta: float) -> void:
	if _act_wait > 0.0:
		_act_wait -= delta
		if v.live and v.id == ink and v.has_act():
			_act_wait = 0.0
			if v.act() > 0.0:
				_cues = (v.rig.note.act.get("sound", []) as Array).duplicate()
	if _cues.is_empty():
		return
	if v.act_t < 0.0:
		_cues = []
		return
	while not _cues.is_empty() and float(_cues[0][1]) <= v.act_t:
		var c: Array = _cues.pop_front()
		if _act_vol > -60.0 and actor != null and actor.battle != null:
			actor.battle.sfx.play_act(String(c[0]), _act_vol + (float(c[3]) if c.size() > 3 else 0.0), float(c[2]) if c.size() > 2 else 1.0)


func _live_step(delta: float) -> void:
	var v = _lv
	if v == null or not is_instance_valid(v) or not v.is_inside_tree():
		return
	if v.id != ink:
		if _letting:
			_live_drop()
			return
		v.show_scene(ink, playing)
	if not playing and not _letting:
		_live_age += delta
		if (motion or _live_age > 0.12) and not paint():      # 触れて通りすぎただけの札は、場面を作らない。塗りの絵は、動きも粒の表の中にある
			v.live_start(motion)
	v.set_pop(pop_on)
	v.set_time(t)
	if paint():
		v.rig_run = motion or playing
		_act_step(v, delta)
		v.set_flick(flick_at(String(sheet.meta.get("flick", "sun")), t + _phase))
	var o := orbit if orbit.is_finite() else Vector2(_tilt_x * LIVE_YAW, -_tilt_y * LIVE_PITCH)
	v.set_orbit(o.x, o.y)
	var e := Vector2(clampf(o.x / 0.34, -1.0, 1.0), clampf(o.y / 0.2, -1.0, 1.0))
	v.set_pan(Vector2(e.x * 0.055, e.y * 0.03) * depth_on)
	mat.set_shader_parameter("eye", e)
	# 絵を動かしているのに、止まった記録しか無い札：傾けている間だけ替える（まっすぐのときは、動く絵のまま）
	var frozen: bool = playing and not v.moving and bool(v.info.get("still", false)) and v.rig == null and o.length() < 0.02
	var want: bool = v.live and v.id == ink and not frozen and not _letting
	_live_k = move_toward(_live_k, 1.0 if want else 0.0, delta / FADE)
	if want:
		if not _was_live and (OS.has_environment("SPLAT_LOG") or OS.has_feature("web")):
			print("LIVE on %s t=%d" % [ink, Time.get_ticks_msec()])
		_was_live = true
		mat.set_shader_parameter("live_tex", v.texture())
		mat.set_shader_parameter("live_v", float(sheet.meta.h) / float(sheet.meta.get("full_h", sheet.meta.h)))
	mat.set_shader_parameter("live", _live_k)
	_front_step(v if want else null)
	if _letting and _live_k <= 0.0:
		_live_release(true)


# ───────── 枠の手前へ飛び出す─────────
const FrontPlan = preload("res://src/splat/front_plan.gd")
const FRONT := """
shader_type canvas_item;
render_mode blend_premul_alpha;
uniform vec2 drop = vec2(0.02, 0.03);      // 影の落ちる先（絵に対する割合）
uniform float dark = 0.5;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float a = 0.0;
	for (int i = -2; i <= 2; i++) { for (int j = -2; j <= 2; j++) {
		a += min(texture(TEXTURE, UV - drop + vec2(float(i), float(j)) * drop.y * 0.28).a, 1.0);
	} }
	a = a / 25.0 * dark * (1.0 - min(c.a, 1.0));
	vec2 e = smoothstep(vec2(0.0), vec2(0.07), min(UV, 1.0 - UV));      // 層の端で、切り口を見せない
	COLOR = vec4(c.rgb, max(c.a, a)) * COLOR.a * e.x * e.y;
}
"""
static var _front_sh: Shader
static var front_ok := true      # LAB「クリックの演技で、枠の手前へ飛び出す」
var front: Node2D = null     # 枠と字の上に重ねる層（紙に写した札では、紙の側が重ねる）


static func front_shader() -> Shader:
	if _front_sh == null:
		_front_sh = Shader.new()
		_front_sh.code = FRONT
	return _front_sh


func _front_step(v) -> void:
	if v == null:
		if front != null:
			front.visible = false
		return
	var on: bool = front_ok and paint() and acting()
	if on and not v.out_want:
		v.out_plan = FrontPlan.of(ink)
		v.out_pivot = float(sheet.meta.get("pivot", 0.2))
	v.out_want = on and float(v.out_plan[4]) >= 0.0
	if actor == null or actor.t_paper:
		return
	if v.out_on and front == null:
		front = Node2D.new()
		front.z_index = 6
		front.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var m := ShaderMaterial.new()
		m.shader = front_shader()
		front.material = m
		front.draw.connect(_front_draw)
		actor.add_child(front)
	if front != null:
		front.visible = v.out_on
		if v.out_on:
			front.queue_redraw()


func _front_draw() -> void:
	var q := front_now()
	if not q.is_empty():
		front.draw_texture_rect(q[0], q[1], false)


## 枠の上に重ねる絵と、その場所（札の座標）。無ければ []。
func front_now() -> Array:
	if not is_live() or not _lv.out_on or _lv.vp_out == null:
		return []
	var o: Rect2 = _lv.out_rect()
	var res := Vector2(float(_lv.info.size[0]), float(_lv.info.size[1]) * float(sheet.meta.h) / float(sheet.meta.get("full_h", sheet.meta.h)))
	var size: Vector2 = mat.get_shader_parameter("art_size")
	var uv: Vector2 = mat.get_shader_parameter("art_uv")
	var c: Vector2 = mat.get_shader_parameter("art_c")
	return [_lv.vp_out.get_texture(), Rect2((o.position / res - uv) * size + c, o.size / res * size)]


## 窓の厚み（0〜1）。look が窓の大きさから px に直す。
func set_depth(k: float, col: Color = Color(0.08, 0.1, 0.2)) -> void:
	depth_on = k
	mat.set_shader_parameter("wall", rect.size.x * 0.055 * k)
	mat.set_shader_parameter("wall_col", col)


static func shader_for(post: String) -> Shader:
	if not _shaders.has(post):
		var sh := Shader.new()
		sh.code = HEAD + (POST_DEFAULT if post == "" else post) + TAIL
		_shaders[post] = sh
	return _shaders[post]


func _init() -> void:
	show_behind_parent = true
	mat = ShaderMaterial.new()
	mat.shader = shader_for("")
	material = mat
	mat.set_shader_parameter("tloc", t)


## 仕上げ（見た目ごとのシェーダーの差し替え部分）を替える。値（uniform）は材質が持ったまま。
func set_post(code: String) -> void:
	if code == _post:
		return
	_post = code
	mat.shader = shader_for(code)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		if _lv != null:
			_live_release(true)
		return
	if playing or paint():
		t += delta
		mat.set_shader_parameter("tloc", t)
	if paint() and (playing or _loop_k > 0.0):
		_loop_step(delta)
	if paint():
		mat.set_shader_parameter("flick", flick_at(String(sheet.meta.get("flick", "sun")), t + _phase))
	if _lv != null:
		_live_step(delta)
	if _want_sides and not _has_sides:
		_try_sides()
	elif not playing and _lv == null and not paint():
		set_process(false)


var _loop_k := 0.0           # 平らな塗りの絵のループの効き（0 止め絵 〜 1）
var _loop_ink := ""          # いま渡してある「ずれの絵」の札


## 場などで、平らな絵のままループで動かす（LAB「札の絵を動かす」）。小さな「ずれの絵」は、初めて動かすときに読む。
func _loop_step(delta: float) -> void:
	if _loop_ink != ink:
		_loop_ink = ink
		var tex: Texture2D = InkSheets.loop_map(ink) if playing else null
		mat.set_shader_parameter("loop_tex", tex)
		mat.set_shader_parameter("loop_len", float(sheet.meta.get("loop", 0.0)) if tex != null else 0.0)
	_loop_k = move_toward(_loop_k, 1.0 if playing else 0.0, delta / 0.4)
	mat.set_shader_parameter("loop_k", _loop_k)


## 塗りの絵（ink-figures/noir）か。
func paint() -> bool:
	return bool(sheet.get("paint", false))


## 光のゆらぎ（0 明るい 〜 1 弱まりきった）。lamp＝炎：速く小さく、ときどき大きく。sun＝日ざし：雲が通るように、ゆっくり。
static func flick_at(kind: String, x: float) -> float:
	if kind == "lamp":
		var a := 0.5 + 0.5 * sin(x * 7.3 + 1.7 * sin(x * 3.1))
		var b := 0.5 + 0.5 * sin(x * 17.0 + 2.0 * sin(x * 5.3))
		var gust := pow(0.5 + 0.5 * sin(x * 0.83 + 1.3 * sin(x * 0.37)), 8.0)
		return clampf(0.16 * a + 0.1 * b + 0.5 * gust * (0.6 + 0.4 * b), 0.0, 1.0)
	return clampf(pow(0.5 + 0.5 * sin(x * 0.52 + 1.1 * sin(x * 0.21)), 2.0), 0.0, 1.0) * 0.85


## 最初から演じ直す（場に出た瞬間など）。
func restart(at: float = 0.0) -> void:
	t = at
	mat.set_shader_parameter("tloc", t)


## 別の札と同じ時刻にそろえる（見本の札を、触れている札と同じ動きにする）。
func sync_to(other) -> void:
	t = other.t
	mat.set_shader_parameter("tloc", t)


func set_ink(id: String) -> void:
	if id == ink and not sheet.is_empty():
		return
	if _lv != null:
		_live_release(true)
	_unpin_sheet()
	if InkSheets.compact():
		# 材質が、前の札や別の描き方の画像を持ち続けないようにする。
		for param in ["col_tex", "low_tex", "near_tex", "idx_tex", "dep_tex", "pal_tex", "loop_tex"]:
			mat.set_shader_parameter(param, null)
		_full_color = false
	ink = id
	_loop_ink = ""
	_loop_k = 0.0
	mat.set_shader_parameter("loop_k", 0.0)
	sheet = InkSheets.get_sheet(id) if id != "" else {}
	visible = not sheet.is_empty()
	if sheet.is_empty():
		_want_sides = false
		_has_sides = false
		_views = []
		_view = -1
		for k in ["idx_tex", "dep_tex", "pal_tex"]:
			mat.set_shader_parameter(k, null)
		set_process(false)
		return
	_pin_sheet()
	var m: Dictionary = sheet.meta
	mat.set_shader_parameter("paint", 1.0 if paint() else 0.0)
	if paint():
		mat.set_shader_parameter("col_tex", sheet.col)
		mat.set_shader_parameter("low_tex", sheet.low)
		mat.set_shader_parameter("low_ratio", 1.0 if String(m.get("low", "")) == "ratio" else 0.0)
		mat.set_shader_parameter("near_tex", sheet.dep)
		_sync_color_resolution()
	else:
		mat.set_shader_parameter("idx_tex", sheet.idx)
		mat.set_shader_parameter("dep_tex", sheet.dep)
		mat.set_shader_parameter("pal_tex", sheet.pal)
	mat.set_shader_parameter("grid", Vector2(float(m.cols), float(m.rows)))
	mat.set_shader_parameter("cell_px", Vector2(float(m.w), float(m.h)))
	mat.set_shader_parameter("frames", float(m.frames))
	mat.set_shader_parameter("fps", float(m.fps))
	mat.set_shader_parameter("pivot", float(m.get("pivot", 0.3)))
	var again := _want_sides
	_want_sides = false
	_drop_views()
	set_process(playing or paint())
	if again:
		use_sides(true)
	_place()
	queue_redraw()


func _sync_color_resolution() -> void:
	if not InkSheets.compact() or not paint():
		return
	# 拡大見本、帳面の大札、手に取った紙だけは元の色の解像度を使う。
	var full: bool = actor != null and (actor.w >= 260.0 or actor.t_paper)
	if full == _full_color:
		return
	var tex: Texture2D = InkSheets.full_color(ink) if full else sheet.col
	if tex != null:
		mat.set_shader_parameter("col_tex", tex)
		_full_color = full


## 見本の札・触れている手札：左右の視点の絵があれば使う（左右から覗いても、ものの裏が伸びない）。
## 絵は裏で読むので、届くまでは真ん中の絵のずれで見せて、届いたコマから切り替える。
func use_sides(on: bool) -> void:
	if on and not sheet.is_empty():
		_live_claim()
	elif _lv != null:
		_live_release()
	var want := on and not sheet.is_empty() and InkSheets.has_sides(ink)
	if want == _want_sides and (not want or _has_sides):
		return
	_want_sides = want
	_drop_views()
	if _want_sides:
		_try_sides()
		if not _has_sides:
			set_process(true)


func _drop_views() -> void:
	_has_sides = false
	_views = []
	_view = -1
	if not sheet.is_empty() and not paint():
		mat.set_shader_parameter("idx_tex", sheet.idx)
	mat.set_shader_parameter("sides", 0.0)


func _try_sides() -> void:
	var v := InkSheets.sides(ink)
	if v.is_empty():
		if not InkSheets.has_sides(ink):
			_want_sides = false
		return
	_views = v
	_has_sides = true
	_view = -1
	mat.set_shader_parameter("sides", 1.0)
	_pick_view()


## 札の傾き（左右。-0.5〜0.5）。左右の視点の絵があれば、いちばん近い角度の1枚に切り替える。
func set_view_tilt(tx: float, ty: float = 0.0) -> void:
	_tilt_x = tx
	_tilt_y = ty
	if _has_sides:
		_pick_view()


func _pick_view() -> void:
	var half := (_views.size() - 1) / 2
	var y := clampf(_tilt_x / 0.5, -1.0, 1.0) * half + half     # 0 〜 枚数-1
	var v := _view
	# 境目で行ったり来たりしないように、いまの視点から半歩より少し余分に離れてから切り替える
	if v < 0 or absf(y - v) > 0.62:
		v = clampi(roundi(y), 0, _views.size() - 1)
	if v != _view:
		_view = v
		mat.set_shader_parameter("idx_tex", _views[v])


## 窓の場所（札の座標）。now＝いま描く窓。up／tap＝立っているとき／倒れきったとき（タップ）の窓と、絵の縦のどこを中心に切るか。
## follow＝札の回転を打ち消すか（場のユニット）。タップで札が回る途中も、中の世界は立ったまま、切り方だけがなめらかに移る。
func set_window(now: Rect2, up: Rect2, cy_up: float, tap: Rect2, cy_tap: float, follow: bool) -> void:
	_sync_color_resolution()
	if now == rect and up == _w0 and tap == _w1 and follow == _follow and is_equal_approx(cy_up, _cy0) and is_equal_approx(cy_tap, _cy1):
		return
	rect = now
	_w0 = up
	_cy0 = cy_up
	_w1 = tap
	_cy1 = cy_tap
	_follow = follow
	_place()
	queue_redraw()


## 絵の拡大を変える（名札の小さな窓など）。
func set_zoom(z: float) -> void:
	if not is_equal_approx(z, zoom):
		zoom = z
		_place()


## 札が動いた・回ったときに札（card_actor）が呼ぶ。回っている間（タップ・アンタップ）は、回転に合わせて置き直す。
func sync_rot() -> void:
	if _follow and actor != null and not is_equal_approx(actor.rotation, _rot):
		_place()


## 絵の置き方を材質へ送る：窓を覆う大きさで、基準点（窓の真ん中）に絵の (0.5, 縦の中心) を合わせる。
func _place() -> void:
	if sheet.is_empty():
		return
	var m: Dictionary = sheet.meta
	var ca := float(m.w) / float(m.h)
	_rot = float(actor.rotation) if (_follow and actor != null) else 0.0
	var k := clampf(absf(sin(_rot)), 0.0, 1.0)
	# 立っているとき：窓を覆う幅。倒れきったとき：画面では窓の縦横が入れ替わる
	var aw0 := maxf(_w0.size.x, _w0.size.y * ca)
	var aw1 := maxf(_w1.size.y, _w1.size.x * ca)
	var v0 := _center_v(_cy0, _w0.size.y * ca / aw0)
	var v1 := _center_v(_cy1, _w1.size.x * ca / aw1)
	var aw := lerpf(aw0, aw1, k) * zoom
	if zoom > 1.0:
		# 拡大しているぶん、縦に見える割合が減る。切る中心を、絵の中に収め直す
		v0 = _center_v(_cy0, _w0.size.y * ca / (aw0 * zoom))
		v1 = _center_v(_cy1, _w1.size.x * ca / (aw1 * zoom))
	var band := float(m.get("pop", 0.0)) if pop_on and _rot == 0.0 else 0.0
	if band > 0.0:      # ★：窓の上の辺が、絵の上から band の所に来るように置く
		aw = maxf(_w0.size.x, _w0.size.y * ca / (1.0 - band)) * zoom
		v0 = band + _w0.size.y * 0.5 * ca / aw
	_pop = band * aw / ca
	mat.set_shader_parameter("pop", _pop)
	mat.set_shader_parameter("far_max", 0.804 if float(m.get("pop", 0.0)) > 0.0 and band <= 0.0 else 1.0)
	mat.set_shader_parameter("art_c", _w0.get_center().lerp(_w1.get_center(), k))
	mat.set_shader_parameter("art_size", Vector2(aw, aw / ca))
	mat.set_shader_parameter("art_uv", Vector2(0.5, lerpf(v0, v1, k)))
	mat.set_shader_parameter("rot", _rot)


var _pop := 0.0            # いま窓の上へ出している高さ


## 縦に見える割合 frac のとき、切る中心を絵の中に収める。
func _center_v(cy: float, frac: float) -> float:
	frac = minf(frac, 1.0)
	return clampf(cy, frac * 0.5, 1.0 - frac * 0.5)


func set_play(on: bool) -> void:
	playing = on
	set_process((on or paint() or (_want_sides and not _has_sides) or _lv != null) and not sheet.is_empty())


func _draw() -> void:
	mat.set_shader_parameter("win_c", rect.get_center())
	mat.set_shader_parameter("win_h", rect.size * 0.5)
	if not sheet.is_empty():
		draw_rect(rect.grow_individual(0, _pop, 0, 0), Color.WHITE)
