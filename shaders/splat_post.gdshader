// 仕上げ：陰（まわりより奥まった所を暗く）→ 輪郭（奥行きの段差）→ 網点 → 色の表のいちばん近い色。元の描画器の2回目の工程と同じ順
shader_type canvas_item;
render_mode blend_disabled;
#include "splat_depth.gdshaderinc"
#include "splat_atmosphere.gdshaderinc"
uniform sampler2D col_tex : filter_nearest, repeat_disable;
uniform sampler2D dep_tex : filter_nearest, repeat_disable;
uniform sampler2D pal_tex : filter_nearest, repeat_disable;
uniform sampler2D pal_out : filter_nearest, repeat_disable;
uniform int np = 1;
uniform float dith = 0.03;
uniform float edge = 0.0;
uniform vec3 line_col = vec3(0.0);
uniform float ao_k = 0.0;
uniform float ao_r = 1.0;
uniform float refract = 0.0;
uniform bool use_glint = false;
uniform vec2 res = vec2(150.0, 210.0);
uniform bool raw = false;
uniform float pop_v = 0.0;           // ★の札：上の帯は、粒の無い所を透かす
uniform float expo = 1.0;            // 塗りの絵の明るさ（演技の間だけ変わる）
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

vec2 pixel_uv(vec2 px) {
	return (clamp(px, vec2(0.0), res - 1.0) + 0.5) / res;
}

float D(vec2 px) {
	return normalized_depth(unpack_depth(texture(dep_tex, pixel_uv(px)).rg));
}

float glass_depth(vec2 px) {
	return texture(dep_tex, pixel_uv(px)).b;
}

vec3 sample_color(vec2 px) {
	vec2 uv = pixel_uv(px);
	vec3 c = texture(col_tex, uv).rgb;
	if (volume_count > 0) {
		float stop_depth = atmosphere_stop(unpack_depth(texture(dep_tex, uv).rg));
		c = atmosphere(c, uv, res, stop_depth);
	}
	return c;
}

void fragment() {
	vec2 px = floor(UV * res);
	vec2 color_px = px;
	if (!raw && refract != 0.0) {
		float gx = glass_depth(px + vec2(1.0, 0.0)) - glass_depth(px - vec2(1.0, 0.0));
		float gy = glass_depth(px - vec2(0.0, 1.0)) - glass_depth(px + vec2(0.0, 1.0));
		vec2 shift = floor(vec2(gx, gy) * refract + 0.5);
		color_px += vec2(shift.x, -shift.y);
	}
	vec3 c = sample_color(color_px);
	float dc = D(px);
	if (!raw && ao_k > 0.0) {
		float occ = 0.0;
		vec2 taps[8] = vec2[](vec2(2.0, 0.0), vec2(-2.0, 0.0), vec2(0.0, 2.0), vec2(0.0, -2.0), vec2(1.0, 1.0), vec2(-1.0, 1.0), vec2(1.0, -1.0), vec2(-1.0, -1.0));
		for (int i = 0; i < 8; i++) {
			float dd = (dc - D(px + taps[i])) / ao_r;
			if (dd > 0.08 && dd < 3.0) { occ += min(1.0, dd); }
		}
		c *= 1.0 - ao_k * min(1.0, occ / 4.0);
	}
	if (raw) {
		COLOR = vec4(clamp(c * expo, 0.0, 1.0), UV.y < pop_v ? texture(col_tex, pixel_uv(px)).a : 1.0);
	} else {
		float step_back = max(2.0 * dc - D(px - vec2(1.0, 0.0)) - D(px + vec2(1.0, 0.0)), 2.0 * dc - D(px - vec2(0.0, 1.0)) - D(px + vec2(0.0, 1.0)));
		if (edge > 0.0 && step_back > edge) {
			c = line_col;
		} else if (!use_glint || glass_depth(px) < 0.5) {
			int bx = int(px.x) & 3;
			int by = int(res.y - 1.0 - px.y) & 3;
			c = clamp(c + ((BAYER[bx + by * 4] + 0.5) / 16.0 - 0.5) * dith, 0.0, 1.0);
		}
		float bd = 1e9;
		int bi = 0;
		for (int i = 0; i < 96; i++) {
			if (i >= np) { break; }
			vec3 e = c - texelFetch(pal_tex, ivec2(i, 0), 0).rgb;
			float dd = dot(e * e, vec3(0.3, 0.55, 0.15));
			if (dd < bd) { bd = dd; bi = i; }
		}
		COLOR = vec4(texelFetch(pal_out, ivec2(bi, 0), 0).rgb, 1.0);
	}
}
