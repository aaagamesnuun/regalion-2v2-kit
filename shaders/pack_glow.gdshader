shader_type canvas_item;
// パック開封の光：mode 0＝丸い光、1＝札の形のオーラ（炎のように上へ揺れる）、2＝回る光の筋。どれも 3px のドットと段で描く。
render_mode blend_add;
uniform int mode = 0;
uniform vec4 col : source_color = vec4(1.0);
uniform float k = 1.0;       // 強さ
uniform float reach = 300.0; // 届く長さ（px）
uniform vec2 box = vec2(0.0);
uniform float tt = 0.0;
varying vec2 p;

void vertex() { p = VERTEX; }

float h21(vec2 q) { return fract(sin(dot(q, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float bayer(vec2 c) {
	vec2 a = mod(c, 2.0);
	vec2 b = mod(floor(c * 0.5), 2.0);
	float lo = a.x * 2.0 + a.y * 3.0 - a.x * a.y * 4.0;
	float hi = b.x * 2.0 + b.y * 3.0 - b.x * b.y * 4.0;
	return (lo * 4.0 + hi + 0.5) / 16.0;
}

void fragment() {
	vec2 cell = floor(p / 3.0);
	vec2 q = cell * 3.0 + 1.5;
	float v = 0.0;
	if (mode == 0) {
		v = pow(max(0.0, 1.0 - length(q) / reach), 2.0);
	} else if (mode == 1) {
		float d = length(max(abs(q) - box, vec2(0.0)));
		float n = vn(vec2(q.x * 0.022, q.y * 0.014 + tt * 1.7)) * 0.65 + vn(vec2(q.x * 0.06, q.y * 0.035 + tt * 3.1)) * 0.35;
		float up = mix(1.25, 0.8, smoothstep(-box.y, box.y, q.y));   // 上へ長く（まん中で段を作らない）
		v = pow(max(0.0, 1.0 - d / (reach * up * (0.45 + 0.9 * n))), 1.5);
	} else {
		float a = atan(q.y, q.x);
		float s = sin(a * 7.0 + tt * 0.5) * 0.5 + sin(a * 11.0 - tt * 0.33) * 0.35 + sin(a * 3.0 + tt * 0.21) * 0.3;
		v = smoothstep(0.1, 0.75, s) * pow(max(0.0, 1.0 - length(q) / reach), 1.2);
	}
	v = clamp(v * k, 0.0, 1.0);
	float lv = floor(v * 6.0 + bayer(cell)) / 6.0;
	vec3 c = mix(col.rgb, vec3(1.0, 0.97, 0.88), smoothstep(0.75, 1.0, lv) * 0.6);
	COLOR = vec4(c, lv * col.a);
}
