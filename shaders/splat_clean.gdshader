// パレット確定後に、同じ色の近傍を見て一画素だけの突起や穴を整える。
shader_type canvas_item;
render_mode blend_disabled;
#include "splat_depth.gdshaderinc"
uniform sampler2D color_tex : filter_nearest, repeat_disable;
uniform sampler2D depth_tex : filter_nearest, repeat_disable;
uniform float keep = 0.3;
uniform bool use_glint = false;

const ivec2 NEIGHBORS[8] = {
	ivec2(-1, 0), ivec2(1, 0), ivec2(0, -1), ivec2(0, 1),
	ivec2(-1, -1), ivec2(1, -1), ivec2(-1, 1), ivec2(1, 1)
};

vec3 rgb(ivec2 p, ivec2 last) {
	return texelFetch(color_tex, clamp(p, ivec2(0), last), 0).rgb;
}

float depth(ivec2 p, ivec2 last) {
	vec2 rg = texelFetch(depth_tex, clamp(p, ivec2(0), last), 0).rg;
	return normalized_depth(unpack_depth(rg));
}

int likes(ivec2 p, ivec2 last, vec3 color, out ivec2 one) {
	int n = 0;
	one = p;
	for (int i = 0; i < 8; i++) {
		ivec2 q = p + NEIGHBORS[i];
		if (rgb(q, last) == color) {
			n++;
			one = q;
		}
	}
	return n;
}

vec3 clean(ivec2 p, ivec2 last) {
	vec3 old = rgb(p, last);
	if (use_glint && texelFetch(depth_tex, p, 0).b > 0.5) { return old; }
	float original_depth = depth(p, last);
	bool empty = original_depth >= 0.995;
	int empty_count = 0;
	int first_empty = -1;
	vec3 nearby[8];
	bool empty_nearby[4];
	for (int i = 0; i < 8; i++) {
		ivec2 q = p + NEIGHBORS[i];
		nearby[i] = rgb(q, last);
		if (i < 4) {
			bool e = depth(q, last) >= 0.995;
			empty_nearby[i] = e;
			if (e) {
				empty_count++;
				if (first_empty == -1) { first_empty = i; }
			}
		}
	}
	if (empty && empty_count <= 1) {
		int votes = 0;
		vec3 selected = old;
		for (int i = 0; i < 4; i++) {
			if (empty_nearby[i]) { continue; }
			int count = 0;
			for (int j = 0; j < 4; j++) {
				if (nearby[i] == nearby[j]) { count++; }
			}
			if (count > votes) {
				votes = count;
				selected = nearby[i];
			}
		}
		return selected;
	}
	if (!empty && empty_count >= 3) { return nearby[first_empty]; }
	ivec2 one;
	ivec2 other;
	int n = likes(p, last, old, one);
	if (n > 1 || (n == 1 && likes(one, last, old, other) != 1)) { return old; }
	int best = -1;
	int votes = 0;
	for (int i = 0; i < 8; i++) {
		if (nearby[i] == old) { continue; }
		int count = 0;
		for (int j = 0; j < 8; j++) {
			if (nearby[i] == nearby[j]) { count++; }
		}
		if (count > votes) {
			votes = count;
			best = i;
		}
	}
	if (votes < 3) { return old; }
	vec3 candidate = nearby[best];
	if (abs(depth(p + NEIGHBORS[best], last) - original_depth) > 0.03 ||
		abs(dot(old - candidate, vec3(0.3, 0.55, 0.15))) >= keep) { return old; }
	return candidate;
}

void fragment() {
	ivec2 size = textureSize(color_tex, 0);
	COLOR = vec4(clean(ivec2(UV * vec2(size)), size - ivec2(1)), 1.0);
}
