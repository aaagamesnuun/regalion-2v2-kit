// チャームの立体：正面から見える面は、元の絵をそのまま貼る。横と裏は、近くの色に光を当て直して作る。
// 形と絵は tools/charm3d/build.py が作る。描くのは src/tag/charm3d.gd。
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, ambient_light_disabled, fog_disabled;
uniform sampler2D pic : filter_linear_mipmap, repeat_disable;      // 正面の絵（縁の外まで色をのばしてある）
uniform sampler2D hgt : filter_linear, repeat_disable;             // 正面から見た、いちばん手前の面の高さ（-0.8〜0.8）
uniform float dist = 3.5;
uniform float glow = 1.0;       // 赤く光る所（呪文の目）の明るさ
uniform float flash = 0.0;      // 白く光る（カプセルから出た瞬間）
varying vec3 o;
varying vec3 n0;
varying vec3 n1;
const vec3 SUN = vec3(-0.5204, 0.6605, 0.5404);

void vertex() {
	o = VERTEX;
	n0 = NORMAL;
	n1 = mat3(MODEL_MATRIX) * NORMAL;
	VERTEX.xy *= (dist - VERTEX.z) / dist;      // 正面から見ると、元の絵とぴったり重なる
}

float luma(vec3 c) { return dot(c, vec3(0.30, 0.55, 0.15)); }

vec2 at(vec2 q) { return vec2(q.x, -q.y) * 0.5 + 0.5; }

// 筆の跡だけ（まわりの平均で割った明るさ）
float grain(vec2 q) {
	return luma(textureLod(pic, at(q), 1.0).rgb) / max(0.035, luma(textureLod(pic, at(q), 4.5).rgb));
}

float lit(vec3 n) { return 0.36 + 0.85 * max(0.0, dot(n, SUN)); }

void fragment() {
	vec3 n = normalize(n0);
	vec3 m = normalize(n1);
	vec3 front = texture(pic, at(o.xy)).rgb;
	float top = texture(hgt, at(o.xy)).r * 1.6 - 0.8;
	float seen = smoothstep(0.10, 0.035, top - o.z) * smoothstep(-0.05, 0.22, n.z);
	// 正面の絵：回したぶんだけ、光の当たり方を変える（正面を向いているときは、元の絵のまま）
	float turn = clamp(lit(m) / lit(n), 0.5, 1.75);
	float ember = smoothstep(0.62, 0.9, front.r - front.b) * smoothstep(0.75, 0.95, front.r);
	vec3 a = front * mix(turn, glow, ember);
	// 横と裏：少し内側の、ぼかした色 × 筆の跡 × 光
	vec3 soft = textureLod(pic, at(o.xy - n.xy * 0.07), 4.0).rgb;
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	float gr = grain(vec2(o.z * 0.9 + 0.02, o.y * 0.95)) * w.x + grain(vec2(-o.x, o.y * 0.97 + 0.01)) * w.z + grain(vec2(o.x, o.z * 0.9)) * w.y;
	float hid = smoothstep(0.03, 0.24, top - o.z) * step(-0.2, n.z);
	vec3 b = soft * clamp(gr, 0.45, 1.9) * (lit(m) + 0.10 * max(0.0, -n.z)) * (1.0 - 0.6 * hid);
	vec3 c = mix(b, a, seen);
	// 金物の照り：回すと走る
	float moved = 1.0 - clamp(dot(m, n), 0.0, 1.0);
	float g = luma(front) - luma(textureLod(pic, at(o.xy), 3.0).rgb);
	vec3 h = normalize(SUN + vec3(0.0, 0.0, 1.0));
	float s = pow(max(0.0, dot(normalize(m + vec3(g, g, 0.0) * 1.2), h)), 26.0);
	c += vec3(1.0, 0.93, 0.80) * s * smoothstep(0.0, 0.12, moved) * (0.10 + 0.55 * luma(c));
	c += vec3(0.07, 0.12, 0.17) * pow(1.0 - abs(m.z), 2.5) * max(0.0, m.x) * smoothstep(0.0, 0.1, moved);
	c = mix(c, vec3(1.0, 0.95, 0.84), flash);
	c = clamp(c, vec3(0.0), vec3(1.0));
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
