shader_type canvas_item;
// 封をしたパックの表：絵の上に、箔の皺・ふくらみ・傾きで走る照りを足す。形（切り口・めくれ）は pack_stage.gd が頂点で作る。
uniform vec2 tilt = vec2(0.0);
uniform float sweep = -1.0;   // 照りの帯が通る位置（0〜1 を左上から右下へ。外なら見えない）
uniform float lit = 0.0;      // 中から漏れる光
uniform vec4 lit_col : source_color = vec4(1.0);
uniform float dim = 0.0;
uniform vec2 px = vec2(120.0, 168.0);
varying vec4 vc;

void vertex() { vc = COLOR; }

float h21(vec2 q) { return fract(sin(dot(q, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
// 箔の皺：上下の口からまん中へ走る、縦長の折れ。丸い模様にならないよう、縦に引きのばして少しだけ曲げる。
float height(vec2 u) {
	float x = u.x + (vn(u * 3.0) - 0.5) * 0.12;
	float ends = smoothstep(0.05, 0.5, abs(u.y - 0.5));
	float fold = 1.0 - abs(vn(vec2(x * 13.0, u.y * 1.6 + 7.0)) * 2.0 - 1.0);
	return vn(u * vec2(2.4, 1.6) + 3.0) * 0.55 + fold * (0.1 + 0.3 * ends);
}

void fragment() {
	vec3 c = texture(TEXTURE, UV).rgb;
	vec2 u = (floor(UV * px) + 0.5) / px;
	float e = 0.02;
	vec2 g = vec2(height(u + vec2(e, 0.0)) - height(u - vec2(e, 0.0)), height(u + vec2(0.0, e)) - height(u - vec2(0.0, e)));
	bool crimp = u.y < 0.135 || u.y > 0.94;
	// ふくらみ：両わきと上下の口へ向かって暗くなる
	vec2 w = abs(u - 0.5) * 2.0;
	float puff = 1.0 - 0.5 * pow(w.x, 6.0) - 0.25 * pow(w.y, 8.0);
	float slope = (u.x - 0.5) * 1.1 + tilt.x * 1.6 + (0.5 - u.y) * 0.5 - tilt.y * 1.6 + g.x * 2.2 + g.y * 1.6;
	float sp = pow(max(0.0, 1.0 - abs(slope + 0.38) * 3.2), 2.0) * 0.55 + pow(max(0.0, 1.0 - abs(slope - 0.62) * 5.0), 2.0) * 0.35;
	if (crimp) {
		float r = abs(fract(u.y * 42.0 + 0.125) - 0.5) * 2.0;
		c *= 0.7 + 0.6 * r;
		sp *= 0.5 + r;
	}
	float band = (u.x + u.y * 0.45) / 1.45;
	sp += pow(max(0.0, 1.0 - abs(band - sweep) * 7.0), 2.0) * 0.9;
	sp = floor(sp * 7.0 + 0.35) / 7.0;
	c *= puff * (1.0 + (g.x - g.y) * 0.9);
	c += vec3(1.0, 0.95, 0.86) * sp * 0.5;
	c += lit_col.rgb * lit * smoothstep(0.45, 0.14, u.y) * (crimp ? 0.25 : 0.8);
	c *= 1.0 - dim;
	COLOR = vec4(c * vc.rgb, vc.a);
}
