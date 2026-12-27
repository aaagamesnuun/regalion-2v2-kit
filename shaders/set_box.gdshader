shader_type spatial;
render_mode unshaded, cull_back;
// 弾の箱（set_row.gd）：印刷した厚紙。面ごとの明るさ・つやの帯・角のすれ・厚紙の切り口を、絵の上に足す。
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec4 region = vec4(0.0, 0.0, 1.0, 1.0);   // 展開図の中の、この面の場所
uniform vec4 edge : source_color = vec4(1.0);
uniform float dim = 1.0;
uniform float gloss = 1.0;
uniform float plain = 0.0;                         // 1＝印刷の無い面（箱の内側）
uniform float lamp = 0.0;                          // 中からの光
varying vec3 wn;
varying vec3 wp;

void vertex() {
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(FRONT_FACING ? wn : -wn);
	vec3 v = normalize(CAMERA_POSITION_WORLD - wp);
	vec3 c = mix(texture(tex, region.xy + UV * region.zw).rgb, edge.rgb * 0.10, plain);
	vec3 l = normalize(vec3(-0.45, 0.75, 0.75));
	float lit = 0.36 + 0.86 * max(0.0, dot(n, l));
	// 角のすれ：ふちの細い所だけ、紙の地が出る
	vec2 e = min(UV, 1.0 - UV);
	float rim = 1.0 - smoothstep(0.0, 0.012, min(e.x, e.y));
	c = mix(c, vec3(0.75, 0.68, 0.58), rim * 0.35 * (1.0 - plain));
	c *= lit * (1.0 - 0.22 * smoothstep(0.75, 0.0, UV.y < 0.5 ? 1.0 : (1.0 - UV.y) * 4.0));
	// つや：斜めの光の帯。箱が回ると流れる
	float s = dot(reflect(-v, n), l);
	float band = pow(max(0.0, s), 18.0) + 0.35 * smoothstep(0.05, 0.0, abs(UV.x + UV.y * 0.35 - 0.9 - n.x * 1.7));
	c += vec3(1.0, 0.95, 0.88) * band * 0.22 * gloss * (1.0 - plain);
	c += edge.rgb * lamp * (0.25 + 0.75 * plain);
	ALBEDO = c * dim;
}
