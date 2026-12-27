// R と G から、粒の深度を復元する。大気を描く窓では、地平までの距離も残す。
uniform bool axial_depth = false;
uniform float eye_depth = 20.0;
uniform float scene_radius = 30.0;

float unpack_depth(vec2 rg) {
	return rg.r + rg.g / 255.0;
}

float normalized_depth(float packed_depth) {
	if (!axial_depth || packed_depth >= 1.0) { return packed_depth; }
	float z = packed_depth * (eye_depth + 4.0 * scene_radius + 50.0);
	return clamp((z - (eye_depth - scene_radius)) / (2.0 * scene_radius), 0.0, 1.0);
}

float atmosphere_stop(float packed_depth) {
	if (packed_depth >= 1.0) { return eye_depth + 2.0 * scene_radius; }
	return packed_depth * (eye_depth + 4.0 * scene_radius + 50.0);
}
