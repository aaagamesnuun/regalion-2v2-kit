// Ink Studio の粒（楕円にひろがる点）を GPU で描く。元の描画器（cli/render.js）と同じ式で、粒の3Dのひろがりを画面の楕円に写す。
// 粒のデータは浮動小数の絵（data_tex）に、1粒＝横4画素で入っている。カメラは Godot のものを使わず、ここで自分で写す。
uniform sampler2D data_tex : filter_nearest, repeat_disable;
uniform sampler2D albedo_lut : filter_linear, repeat_disable;
#ifdef SORTED_BLEND
uniform sampler2D dyn_data_tex : filter_nearest, repeat_disable;
uniform sampler2D order_tex : filter_nearest, repeat_disable;
uniform int static_count = 0;
#endif
uniform vec3 target = vec3(0.0);
uniform float cam_dist = 20.0;
uniform float yaw = 0.0;
uniform float pitch = 0.0;
uniform float radius = 30.0;
uniform vec3 fog_col = vec3(0.0);
uniform float fog_start = 1.0;
uniform float fog_max = 0.0;
uniform vec2 res = vec2(150.0, 210.0);
uniform vec2 pan = vec2(0.0); // 窓を斜めから覗くぶんの絵のずれ（窓の幅・高さに対する割合。右と上が正）
uniform bool ortho = false;
uniform bool axial_depth = false;
uniform bool use_glint = false;
uniform float pop_v = 0.0;            // ★の札：絵の上のこの割合は、札の枠の外へ出る帯。帯の中では、部品（flags の 8）の粒だけを描く
// 演技の間、窓の面より手前へ来た部品だけを、枠の上の層に描く（splat_play.gd の vp_out）
uniform int front_on = 0;             // 0＝使わない　1＝手前の粒だけ描く（枠の上の層）　2＝手前の粒は描かない（窓の中の絵）
uniform vec3 plane_t = vec3(0.0);     // 窓の面：ここから、見ている側へ plane_d
uniform float plane_d = 1000000.0;
uniform float rest_dist = 20.0;       // 演技の寄りが入る前の、カメラまでの長さ
uniform float push = 0.0;             // 部品ぜんぶを、見ている側へ押し出す長さ
uniform vec2 out_res = vec2(0.0);     // 枠の上の層の大きさ（0＝窓の絵と同じ）と、その左下から見た窓の絵の左下
uniform vec2 out_off = vec2(0.0);
uniform int pass_mode = 0; // 0＝不透明の色　1＝半透明の色　2＝奥行き　3＝ガラスの厚み

uniform sampler2D mot_tex : filter_nearest, repeat_disable;     // 塗りの絵の動き：(種類×8＋位相, 速さ, 幅, もう1つ)
uniform float mot_on = 0.0;
uniform float mot_t = 0.0;
uniform float flick = 0.0;          // 灯のゆらぎ（0 明るい 〜 1 弱まりきった）。粒ごとの弱まり方は記録の12番目に入っている

// 塗りの絵の骨（src/splat/rig.gd。式は ink-figures/noir/lib/motion.js と同じ）
uniform sampler2D skin_tex : filter_nearest, repeat_disable;    // 面ごと：骨1・骨2・重さ・点る所・そよぎ
uniform int skin_rows = 0;          // 0＝骨なし
uniform vec4 bones[96];             // 骨ごとに3行（行列から 1 を引いた値）
uniform vec4 glob[16];              // 2〜5：光2つ（場所と届く長さ／色）　6〜13：点る所（足す色・掛ける強さ）　14：そよぎの強さ
uniform int lit_on = 0;             // 1＝光2つの当たり方（向きと影）を、粒ごとに持っている（面 5・6）
uniform int sway_n = 0;             // そよぎ（草・水面・葉・布の波）の組の数
uniform vec4 sway_k[4];             // 波の向きと細かさ・粒ごとのばらつき
uniform vec4 sway_d[4];             // ゆれる向きと幅・いまの位相（周）
uniform vec4 sway_c[4];             // 波の背で光る色
uniform float rig_w = 20.0;         // 窓の幅の長さ
#ifdef SPLAT_FX
uniform sampler2D fx_tex : filter_nearest, repeat_disable;      // 粒（炎・水・羽…）の値を面ごとに
uniform sampler2D ramp_tex : filter_linear, repeat_disable;
uniform int fx_rows = 1;
uniform int fx_first = 0;
uniform int fx_ramps = 1;
uniform float fx_t = -1.0;          // 演技の秒（演技でなければ負）
uniform float fx_loop = 0.0;        // ループの秒
uniform float fx_len = 6.0;
varying float v_add;
varying float v_hollow;            // 1＝中が抜けた粒（泡）
#endif

varying vec2 v_d;
varying vec3 v_conic;
varying vec4 v_col;
varying float v_dn;
varying float v_coverage;
varying float v_glint;
varying float v_up;                 // 絵の中の高さ（0 下 〜 1 上）
varying float v_part;               // 1＝部品の粒（帯の中でも描く）

const float FOVV = 0.66322512; // 縦 38°

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

mat4 splat_record(sampler2D data, int id) {
	ivec2 b = ivec2((id % 256) * 4, id / 256);
	return mat4(texelFetch(data, b, 0), texelFetch(data, b + ivec2(1, 0), 0),
		texelFetch(data, b + ivec2(2, 0), 0), texelFetch(data, b + ivec2(3, 0), 0));
}

// 粒の動き（ink-studio の cli/render.js と同じ種類・同じ式）。w＝動き始めの重み（止まった姿からなめらかに入る）
void splat_move(int id, inout vec3 p, inout float al, inout float sc, inout float add) {
	vec4 m = texelFetch(mot_tex, ivec2(id % 256, id / 256), 0);
	if (m.x < 7.5) { return; }
	int kind = int(m.x / 8.0);
	float ph = m.x - float(kind) * 8.0, sp = m.y, rg = m.z, ex = m.w, t = mot_t, w = smoothstep(0.0, 0.8, t);
	if (kind == 1) { al *= mix(1.0, 0.62 + 0.38 * sin(t * sp + ph), w); }
	else if (kind == 2) { float f = t * sp / rg + ph; float pr = f - floor(f); p.y -= pr * rg * w; al *= mix(1.0, 1.0 - pr * pr, w); sc *= mix(1.0, 1.0 + pr * ex, w); }
	else if (kind == 3) { float f = t * sp / rg + ph; float pr = f - floor(f); p.y += pr * rg * w; p.x += sin(pr * 7.0 + ph * 50.0) * 0.25 * pr * w; al *= mix(1.0, (1.0 - pr) * smoothstep(0.0, 0.1, pr), w); sc *= mix(1.0, 0.6 + pr * ex, w); }
	else if (kind == 4) { add = 0.3 * smoothstep(0.75, 1.0, sin(t * sp + ph)) * w; }
	else if (kind == 5) { float a = t * sp; p.xz = vec2(cos(a) * p.x + sin(a) * p.z, -sin(a) * p.x + cos(a) * p.z); }
	else if (kind == 6) { p.y += sin(t * sp + ph) * rg * w; }
	else if (kind == 7) { al *= mix(1.0, 0.82 + 0.18 * sin(t * sp + ph), w); }
	else if (kind == 9) { float k = 1.0 + rg * sin(t * sp + ph - p.y * ex) * w; p.xz *= k; }
	else if (kind == 11) { float x0 = p.x; p.x += rg * sin(t * sp + p.y * 1.3 + p.z * 0.9 + ph) * w; p.y += rg * 0.6 * sin(t * sp * 1.3 + x0 * 1.1 + ph) * w; }
	else if (kind == 14) { float hg = max(0.0, p.y - ex); p.x += rg * hg * sin(t * sp + ph) * w; p.z += rg * 0.6 * hg * sin(t * sp * 0.73 + ph * 1.7) * w; }
	else if (kind == 15) { float f = t * sp / rg + ph; float pr = f - floor(f); p.y -= pr * rg * w; p.x += sin(pr * 11.0 + ph * 40.0) * ex * w; p.z += cos(pr * 7.0 + ph * 23.0) * ex * 0.6 * w; al *= mix(1.0, smoothstep(0.0, 0.05, pr) * (1.0 - smoothstep(0.92, 1.0, pr)), w); }
}

vec3 bone_off(int b, vec3 p) {
	vec4 q = vec4(p, 1.0);
	return vec3(dot(bones[b * 3 - 3], q), dot(bones[b * 3 - 2], q), dot(bones[b * 3 - 1], q));
}

float skin_at(int id, int k) {
	return texelFetch(skin_tex, ivec2(id % 256, id / 256 + k * skin_rows), 0).r;
}

// 筆の跡を骨で動かす。ひろがり（楕円）も一緒に回し、関節では少し大きくして隙間をふさぐ。光と点る所は、白く飛ばない式で足す
void splat_rig(int id, inout vec3 p, inout vec3 s0, inout vec3 s1, inout vec3 rgb) {
	int b1 = int(skin_at(id, 0) * 255.0 + 0.5), b2 = int(skin_at(id, 1) * 255.0 + 0.5), g = int(skin_at(id, 3) * 255.0 + 0.5);
	vec3 rest = p;
	if (b1 + b2 > 0) {
		float w = skin_at(id, 2);
		vec3 d1 = vec3(0.0), d2 = vec3(0.0);
		mat3 r1 = mat3(0.0), r2 = mat3(0.0);
		if (b1 > 0) { d1 = bone_off(b1, p); r1 = mat3(bones[b1 * 3 - 3].xyz, bones[b1 * 3 - 2].xyz, bones[b1 * 3 - 1].xyz); }
		if (b2 > 0) { d2 = bone_off(b2, p); r2 = mat3(bones[b2 * 3 - 3].xyz, bones[b2 * 3 - 2].xyz, bones[b2 * 3 - 1].xyz); }
		mat3 rt = mat3(1.0) + r1 * (1.0 - w) + r2 * w;
		float grow = 1.0 + min(0.45, w * (1.0 - w) * 4.0 * length(d1 - d2) / (rig_w * 0.16));
		mat3 cov = transpose(rt) * mat3(vec3(s0.x, s0.y, s0.z), vec3(s0.y, s1.x, s1.y), vec3(s0.z, s1.y, s1.z)) * rt * (grow * grow);
		s0 = vec3(cov[0][0], cov[1][0], cov[2][0]);
		s1 = vec3(cov[1][1], cov[2][1], cov[2][2]);
		p += mix(d1, d2, w);
	}
	rgb = min(rgb, vec3(1.0));
	int sw = sway_n > 0 ? int(skin_at(id, 4) * 255.0 + 0.5) : 0;
	if (sw % 64 > 0) {
		int j = sw / 64;
		float k = float(sw % 64) / 63.0 * glob[14][j];
		float a = (dot(sway_k[j].xyz, rest) - sway_d[j].w + sway_k[j].w * fract(float(id) * 0.61803399)) * 6.2831853;
		p += sway_d[j].xyz * (sin(a) + 0.35 * sin(2.0 * a + 1.3)) * k;
		rgb = 1.0 - (1.0 - rgb) * exp(-sway_c[j].rgb * pow(0.5 + 0.5 * sin(a + 1.1), 4.0) * k);
	}
	for (int i = 0; i < 2; i++) {
		vec4 l = glob[2 + i * 2];
		vec3 c = glob[3 + i * 2].rgb;
		if (c.r + c.g + c.b > 0.001) {
			vec3 d = p - l.xyz;
			float f = 1.0 + dot(d, d) / max(l.w * l.w, 0.0001);
			float lit = lit_on > 0 ? skin_at(id, 5 + i) * 2.00787 : 1.0;
			rgb = 1.0 - (1.0 - rgb) * exp(-(rgb + 0.06) * c * lit / (f * f));
		}
	}
	if (g % 32 > 0) {
		vec4 e = glob[6 + g / 32];
		float k = float(g % 32) / 31.0;
		rgb = 1.0 - (1.0 - min(rgb * (1.0 + e.a * k), vec3(1.0))) * exp(-e.rgb * k);
	}
}

#ifdef SPLAT_FX
float fxv(int id, int c) { return texelFetch(fx_tex, ivec2(id % 256, id / 256 + c * fx_rows), 0).r; }
vec3 fxv3(int id, int c) { return vec3(fxv(id, c), fxv(id, c + 1), fxv(id, c + 2)); }

// 粒の、いまの姿。戻り値＝手前へ寄せる量（負なら出ていない）
float fx_record(int id, vec3 xax, vec3 yax, vec3 zax, out vec3 p, out vec3 s0, out vec3 s1, out vec4 col, out float add, out float hollow) {
	p = vec3(0.0); s0 = vec3(0.0); s1 = vec3(0.0); col = vec4(0.0); add = 0.0; hollow = 0.0;
	float fl = fxv(id, 23), life = fxv(id, 7), q = -fxv(id, 3);
	if (fl >= 8.0) { fl -= 8.0; hollow = 1.0; }
	if (fl >= 4.0) { fl -= 4.0; q = mod(fx_loop + q, fx_len); }
	else if (fx_t < 0.0) { return -1.0; }
	else { q += fx_t; }
	if (q < 0.0 || q >= life) { return -1.0; }
	bool soft = fl >= 2.0;
	float k = q / life, dr = fxv(id, 11), ex = exp(-dr * q), e = dr > 0.001 ? (1.0 - ex) / dr : q;
	float hz = fxv(id, 17), ph = fxv(id, 18), wob = fxv(id, 16) * min(1.0, q * 3.0);
	vec3 v0 = fxv3(id, 4), g = fxv3(id, 8), v = v0 * ex + g * q;
	p = fxv3(id, 0) + v0 * e + 0.5 * g * q * q + xax * sin(q * hz + ph) * wob + yax * sin(q * hz * 0.8 + ph * 1.7) * wob * 0.6;
	float c0 = fxv(id, 15), kc = soft ? k : c0 + (1.0 - c0) * k;
	vec4 rp = texture(ramp_tex, vec2((kc * 63.0 + 0.5) / 64.0, (fxv(id, 19) + 0.5) / float(fx_ramps)));
	float s = mix(fxv(id, 12), fxv(id, 13), sqrt(k)), S = s * s * (soft ? 1.0 : rp.a), flatk = fxv(id, 22);
	if (rp.a < 0.02) { return -1.0; }
	vec3 u = vec3(0.0), w;
	float m;
	if (flatk > 0.0) {
		float sp = fxv(id, 21), an = sp * q + ph, tl = sin(sp * 0.7 * q + ph * 2.3) * 1.2;
		u = xax * cos(an) + yax * sin(an);
		w = (yax * cos(an) - xax * sin(an)) * cos(tl) + zax * sin(tl);
		m = (flatk - 1.0) * (flatk - 1.0) * S;
		s0 = u.x * u * S + w.x * w * m;
		s1 = vec3(u.y * u.y, u.y * u.z, u.z * u.z) * S + vec3(w.y * w.y, w.y * w.z, w.z * w.z) * m;
	} else {
		float l = length(v), st = fxv(id, 14);
		w = l > 0.0000001 ? v / l : vec3(0.0, 1.0, 0.0);
		if (st < 0.0) { w = normalize(cross(w, st < -50.0 ? yax : zax)); if (st < -50.0) { st += 100.0; } } // 輪の筆：進む向きに直角
		m = st * st * S;
		s0 = vec3(S, 0.0, 0.0) + w.x * w * m;
		s1 = vec3(S, 0.0, S) + vec3(w.y * w.y, w.y * w.z, w.z * w.z) * m;
	}
	int b = int(fxv(id, 20)) + 1;
	if (b > 0) { p += bone_off(b, p); }
	add = soft ? fl - 2.0 : 0.0;
	col = vec4(rp.rgb, soft ? c0 * rp.a : 1.0);
	return soft ? 0.0 : (1.0 - kc) * 0.05 * rig_w;
}
#endif

void vertex() {
	int id = INSTANCE_ID;
	float cp = cos(pitch);
	vec3 zax = vec3(cp * sin(yaw), sin(pitch), cp * cos(yaw));
	vec3 xax = normalize(vec3(zax.z, 0.0, -zax.x));
	vec3 yax = cross(zax, xax);
	float hot = 0.0;
	bool own = false;
#ifdef SPLAT_FX
	vec3 fp, fs0, fs1;
	vec4 fc;
	float fadd, fhol;
	hot = fx_record(id + fx_first, xax, yax, zax, fp, fs0, fs1, fc, fadd, fhol);
	v_add = fadd;
	v_hollow = fhol;
	own = front_on > 0 && mod(fxv(id + fx_first, 23), 4.0) < 2.0 && mod(fxv(id + fx_first, 23), 8.0) < 4.0;      // ずっと漂う粒と、ぼけた煙や光は、窓の中のまま
	vec4 t0 = vec4(fp, hot < 0.0 ? 0.0 : fc.a), t1 = vec4(fs0, 0.0), t2 = vec4(fs1, 0.0), t3 = vec4(fc.rgb, 1.0);
#else
#ifdef SORTED_BLEND
	int index = int(texelFetch(order_tex, ivec2(id % 256, id / 256), 0).r);
	mat4 record = index < static_count
		? splat_record(data_tex, index)
		: splat_record(dyn_data_tex, index - static_count);
#else
	mat4 record = splat_record(data_tex, id);
#endif
	vec4 t0 = record[0], t1 = record[1], t2 = record[2], t3 = record[3];
	if (flick > 0.0) { t3.rgb *= mix(vec3(1.0), pow(vec3(1.0 - min(t2.a, 0.5) * 2.04), vec3(0.4545)), flick); }
	if (mot_on > 0.5) {
		float a1 = 1.0, s1 = 1.0, ad = 0.0;
		splat_move(id, t0.xyz, a1, s1, ad);
		if (t0.a < 1.0) { t0.a *= a1; }
		s1 *= s1;
		t1.xyz *= s1;
		t2.xyz *= s1;
		t3.rgb += ad;
	}
	vec3 at_rest = t0.xyz;
#ifdef SORTED_BLEND
	int sid = index;
#else
	int sid = id;
#endif
	if (skin_rows > 0) {
		splat_rig(id, t0.xyz, t1.xyz, t2.xyz, t3.rgb);
		own = front_on > 0 && skin_at(id, 0) + skin_at(id, 1) > 0.0;
	}
#endif
	float al = t0.a;
	int flags = int(t1.a + 0.5);
	bool solid = al >= 1.0;
	float coverage = mod(t3.a, 2.0);
	bool filled = solid && coverage == 1.0;
	bool ok = al > 0.0 && coverage > 0.0;
	if (front_on > 0) {
		bool front = false;
		if (own) {
			t0.xyz += zax * push;
			front = dot(zax, t0.xyz - plane_t) > plane_d;
#ifndef SPLAT_FX
			// もとから手前にある足もとの岩や梁：動いていなければ、窓の中のまま
			if (length(t0.xyz - at_rest) < rig_w * (0.05 + 0.04 * fract(float(sid) * 0.7548777))) { front = false; }
			// 絵の端で切れている体は、筆の跡ごとにばらばらに消して、切り口を見せない
			vec3 q = at_rest - plane_t;
			float dep0 = max(rest_dist - dot(zax, q), 0.1), k0 = 0.5 / (tan(FOVV * 0.5) * dep0);
			vec2 at0 = vec2(dot(xax, q) * res.y / res.x, dot(yax, q)) * k0 + 0.5;
			float rim = min(min(at0.x, 1.0 - at0.x) * res.x / res.y, at0.y);
			if (rim < 0.015 + 0.09 * fract(float(sid) * 0.61803399)) { front = false; }
#endif
		}
		if (front != (front_on == 1)) { ok = false; }
	}
	if (pass_mode == 0 && !filled) { ok = false; }
	if (pass_mode == 2 && (!filled || (flags & 1) != 0)) { ok = false; }
	if (pass_mode == 3 && ((flags & 16) == 0 || (filled && (flags & 1) == 0))) { ok = false; }

	float eye_dist = cam_dist + (ortho ? 2.0 * radius + 4.0 : 0.0);
	vec3 eye = target + eye_dist * zax;
	vec3 rel = t0.xyz - eye;
	float cx = dot(xax, rel);
	float cy = dot(yax, rel);
	float cz = dot(zax, rel);
	float near = max(0.4, 0.15 * cam_dist);
	if (cz > -near) { ok = false; cz = -near; }

	float th = tan(FOVV * 0.5);
	float focal = res.y * 0.5 / (th * (ortho ? cam_dist : 1.0));
	float iz = -1.0 / cz;
	vec2 lim = (front_on == 1 ? 2.6 : 1.3) * 0.5 * res / focal;
	float tx = clamp(cx * iz, -lim.x, lim.x) / iz;
	float ty = clamp(cy * iz, -lim.y, lim.y) / iz;
	float j00 = ortho ? focal : focal * iz;
	float j02 = ortho ? 0.0 : focal * tx * iz * iz;
	float j12 = ortho ? 0.0 : focal * ty * iz * iz;
	vec3 a = j00 * xax + j02 * zax;
	vec3 bb = j00 * yax + j12 * zax;
	mat3 S = mat3(vec3(t1.x, t1.y, t1.z), vec3(t1.y, t2.x, t2.y), vec3(t1.z, t2.y, t2.z));
	vec3 u = S * a;
	vec3 w = S * bb;
	float A = dot(a, u) + 0.15;
	float Bq = dot(bb, u);
	float C = dot(bb, w) + 0.15;
	float det = A * C - Bq * Bq;
	if (!(det > 0.0)) { ok = false; det = 1.0; }      // 数でない値（NaN）もここで落とす（<= だとすり抜けて、画面いっぱいに塗られる）
	v_conic = vec3(C, -Bq, A) / det;
	vec2 ext = min(3.0 * sqrt(vec2(A, C)), vec2(2048.0));
	vec2 s = vec2(cx, cy) * j00 + res * (0.5 + pan);
	if (t2.a > 0.5) { s = floor(s) + 0.5; }
	vec2 off = VERTEX.xy * 2.0 * (ext + 1.0);
	v_d = off;
	float dn = clamp((-cz - (eye_dist - radius)) / (2.0 * radius), 0.0, 1.0);
	float far = eye_dist + 4.0 * radius + 50.0;
	float z01 = clamp((-cz - max(hot, 0.0) - near) / (far - near), 0.0, 0.999);
	if ((flags & 4) != 0) { z01 = 0.9995; }
	vec3 c = t3.rgb;
	if ((flags & 2) == 0 && fog_max > 0.0 && fog_start < 1.0) {
		c = mix(c, fog_col, smoothstep(fog_start, 1.0, dn) * fog_max);
	}
	v_col = vec4(min(c, vec3(1.0)), al);
	v_coverage = coverage;
	v_glint = use_glint && t3.a >= 2.0 ? 1.0 : 0.0;
	v_dn = axial_depth ? min(-cz / far, 0.999) : dn;
	v_up = (s.y + off.y) / res.y;
	v_part = (flags & 8) != 0 ? 1.0 : 0.0;
#ifdef SPLAT_FX
	v_part = 1.0;
#endif
	vec2 ndc = (out_res.x > 0.0 ? (s + off + out_off) / out_res : (s + off) / res) * 2.0 - 1.0;
	POSITION = ok ? vec4(ndc.x, -ndc.y, 1.0 - z01, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}

#ifdef SPLAT_FX
// 泡：ふちと、左上の小さな照りだけを残す
bool fx_hole() {
	if (v_hollow < 0.5) { return false; }
	float qq = v_conic.x * v_d.x * v_d.x + v_conic.z * v_d.y * v_d.y + 2.0 * v_conic.y * v_d.x * v_d.y;
	vec2 r = sqrt(vec2(v_conic.z, v_conic.x) * 0.956 / max(v_conic.x * v_conic.z - v_conic.y * v_conic.y, 0.000001));
	return qq < 0.5 && length(v_d / r + vec2(0.36, -0.36)) > 0.2;
}
#endif

float splat_weight() {
	if (pop_v > 0.0 && v_part < 0.5 && v_up > 1.0 - pop_v) { discard; }
	float pw = -0.5 * (v_conic.x * v_d.x * v_d.x + v_conic.z * v_d.y * v_d.y) - v_conic.y * v_d.x * v_d.y;
	if (pw > 0.0 || pw < -4.5) { discard; }
	return v_col.a * exp(pw);
}

vec3 splat_albedo(vec3 color) {
	vec3 x = (clamp(color, vec3(0.0), vec3(1.0)) * 255.0 + 0.5) / 256.0;
	return vec3(texture(albedo_lut, vec2(x.r, 0.5)).r,
		texture(albedo_lut, vec2(x.g, 0.5)).r,
		texture(albedo_lut, vec2(x.b, 0.5)).r);
}
