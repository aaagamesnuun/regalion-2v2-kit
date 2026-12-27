// ガチャのカプセル：正面の絵を球に貼って、その場で回す。3Dの場面は作らず、板1枚の上で、球・帯・口・内側の壁へ線を当てて描く。
//   part 0＝丸ごと　1＝上の黒いガラスの半分　2＝下の受け皿（鉄の帯つき。口を手前へ向けると、丸い札の枠になる）
//   side 0＝全部　1＝奥（内側の壁と口）だけ　2＝手前の外の壁だけ … 間にチャームを挟むため
// 物の向き：x 右・y 上（ガラスの側）・z 手前。描くのは src/tag/charm3d.gd の Cap。
shader_type canvas_item;
uniform sampler2D pic : filter_linear_mipmap, repeat_disable;      // カプセルを正面から見た絵（capsule.png）
uniform sampler2D bowl : filter_linear_mipmap, repeat_disable;     // 受け皿を口の側から見た絵（shell_<id>.png。色は塗り替え済み）
uniform vec3 tint = vec3(0.74, 0.06, 0.06);
uniform mat3 rot = mat3(1.0);
uniform int part = 0;
uniform int side = 0;
uniform float ext = 1.1;        // 板の半分の幅（球の半径＝1）
uniform float px = 100.0;       // 球の半径（画面の px）
uniform float dim = 1.0;        // 暗く沈める（0 まっ黒 〜 1）
uniform float hot = 0.0;        // 中の明かりが、合わせ目から漏れる（0〜1）
const float HB = 0.085;         // 帯の高さの半分
const float RC = 1.03;          // 帯の半径
const float HOLE = 0.815;       // 口の内側の半径
const float DEEP = 0.95;        // 内側の深さ
const vec3 SUN = vec3(-0.5204, 0.6605, 0.5404);
varying vec2 p;

void vertex() { p = (UV * 2.0 - 1.0) * vec2(ext, -ext); }

vec2 at(vec2 q) { return vec2(q.x, -q.y) * 0.5 + 0.5; }
float lit(vec3 n) { return 0.40 + 0.80 * max(0.0, dot(n, SUN)); }

vec3 paint(vec3 c) {      // 血の赤の塗りだけを、そのチャームの色に（tools/charm3d/build.py の tint と同じ式）
	float w = smoothstep(0.03, 0.14, c.r - max(c.g, c.b));
	float hi = smoothstep(0.55, 1.0, c.g);
	float mx = max(tint.r, max(tint.g, tint.b));
	vec3 t = tint / mx * (0.62 + 0.38 * mx);
	return mix(c, (c.r * 0.95 + 0.02) * t * (1.0 - hi) + c * hi, w);
}

// 中の明かり。y＝合わせ目からの高さ、thin＝その面がどれだけ光を通すか
vec3 leak(vec3 c, float y, float thin) {
	float s = exp(-pow(abs(y) / (0.05 + 0.42 * hot), 1.6));
	vec3 warm = mix(tint * 1.5 + 0.12, vec3(1.0, 0.94, 0.80), s * hot);
	return c + warm * (s * 1.5 + thin) * hot;
}

// 球の外側の面。o＝物の向きでの場所、n＝見ている側での向き
vec3 skin(vec3 o, vec3 n, float lod) {
	float y = o.y > 0.0 ? 0.06 + (o.y - HB) * 0.92 / (1.0 - HB) : -0.14 + (o.y + HB) * 0.84 / (1.0 - HB);      // 絵の中の高さ（帯をよける）
	vec3 w = pow(abs(o), vec3(5.0));
	w /= w.x + w.y + w.z;
	vec3 c = vec3(0.0);
	float k = 0.0;
	vec2 q[3] = vec2[](vec2(o.z * sign(o.x) * 0.95, y), vec2(o.x * 0.6, (o.y > 0.0 ? 0.42 : -0.50) + o.z * 0.32), vec2(o.x * sign(o.z + 0.0001) * 0.95, y));
	for (int i = 0; i < 3; i++) {
		if (w[i] < 0.02) { continue; }
		vec3 m = vec3(q[i], sqrt(max(0.02, 1.0 - dot(q[i], q[i]))));
		c += textureLod(pic, at(q[i]), lod).rgb * w[i] * clamp(lit(n) / lit(m), 0.45, 2.0);
		k += w[i];
	}
	c /= k;
	if (o.y > 0.0) {      // 黒いガラス：絵に描いてある照りは抑えて、動かない照りをのせる
		c = min(c, vec3(0.30));
		float s = smoothstep(0.86, 0.97, dot(n, normalize(vec3(-0.50, 0.58, 0.64))) + (c.r - 0.12) * 0.25);
		c += vec3(0.80, 0.76, 0.68) * s * 0.85;
		c += vec3(0.16, 0.20, 0.24) * pow(1.0 - n.z, 3.0) * max(0.0, n.x);
		return c;
	}
	c = paint(c);
	c += vec3(0.75, 0.70, 0.62) * smoothstep(0.93, 0.99, dot(n, normalize(vec3(-0.50, 0.58, 0.64)))) * 0.35;
	return c;
}

vec4 shade(vec2 q, float lod) {
	vec3 V = vec3(rot[0].z, rot[1].z, rot[2].z);                   // 見ている側への向き（物の向きで）
	vec3 O = q.x * vec3(rot[0].x, rot[1].x, rot[2].x) + q.y * vec3(rot[0].y, rot[1].y, rot[2].y);
	float best = -9.0;
	vec4 col = vec4(0.0);
	float r2 = dot(q, q);
	bool lo = part != 1, up = part != 2;
	// 外の壁（球の手前）
	if (r2 < 1.0 && side != 1) {
		float z = sqrt(1.0 - r2);
		vec3 o = O + V * z;
		if ((o.y > HB && up) || (o.y < -HB && lo)) {
			best = z;
			col = vec4(leak(skin(o, vec3(q, z), lod), abs(o.y) - HB, o.y < 0.0 ? 0.55 : 0.10), 1.0);
		}
	}
	if (lo) {
		// 鉄の帯（筒の手前）
		float a = V.x * V.x + V.z * V.z, b = O.x * V.x + O.z * V.z, c = O.x * O.x + O.z * O.z - RC * RC;
		float d = b * b - a * c;
		if (a > 0.0001 && d > 0.0 && side != 1) {
			float t = (-b + sqrt(d)) / a;
			vec3 o = O + V * t;
			if (abs(o.y) < HB && t > best) {
				best = t;
				vec2 u = vec2((abs(o.z) > abs(o.x) ? o.x * sign(o.z + 0.0001) : o.z * sign(o.x)) / RC * 0.97, -0.040 + o.y / HB * 0.082);
				vec3 n = rot * normalize(vec3(o.x, 0.0, o.z));
				vec3 m = vec3(u.x, 0.0, sqrt(max(0.02, 1.0 - u.x * u.x)));
				col = vec4(textureLod(pic, at(u), lod).rgb * clamp(lit(n) / lit(m), 0.4, 2.0), 1.0);
				col.rgb = leak(col.rgb, (HB - o.y) * 0.6, 0.2);
			}
		}
		// 口：縁と、内側の壁（口がこちらを向いているときだけ）
		if (part == 2 && V.y > 0.02 && side != 2) {
			float t = (HB - O.y) / V.y;
			vec3 o = O + V * t;
			float r = length(o.xz);
			if (r < RC && t > best) {
				vec2 u = o.xz;
				float k = 1.0;
				if (r < HOLE) {      // 内側の壁：奥の丸みに当たる所の絵を見る
					vec3 s = vec3(HOLE, DEEP, HOLE);
					vec3 oo = vec3(O.x, O.y - HB, O.z) / s, vv = V / s;
					float A = dot(vv, vv), B = dot(oo, vv), C = dot(oo, oo) - 1.0;
					float D = max(0.0, B * B - A * C);
					u = (O + V * ((-B - sqrt(D)) / A)).xz;
					k = mix(0.55, 1.0, V.y);
				}
				col = vec4(textureLod(bowl, vec2(u.x, u.y) / RC * 0.5 + 0.5, max(0.0, lod - 0.4)).rgb * k, 1.0);
				col.rgb = leak(col.rgb, r < HOLE ? 0.0 : 0.25, 0.3);
				best = t;
			}
		}
	}
	// ガラスの半分の、口と内側
	if (part == 1 && V.y < -0.02 && side != 2) {
		float t = (HB - O.y) / V.y;
		vec3 o = O + V * t;
		float r = length(o.xz);
		if (r < 0.997 && t > best) {
			col = r > 0.93 ? vec4(0.34, 0.32, 0.30, 1.0) : vec4(vec3(0.085, 0.07, 0.065) * (0.6 + 0.8 * r), 0.9);
			best = t;
		}
	}
	return vec4(col.rgb * col.a, col.a);
}

void fragment() {
	float lod = max(0.0, log2(256.0 / px));
	float e = 0.25 / px;
	vec4 c = shade(p + vec2(-e, -e * 0.4), lod) + shade(p + vec2(e * 0.4, -e), lod) + shade(p + vec2(e, e * 0.4), lod) + shade(p + vec2(-e * 0.4, e), lod);
	c *= 0.25;
	if (c.a < 0.004) { discard; }
	COLOR = vec4(min(c.rgb * dim / c.a, vec3(1.0)), c.a);
}
