// 深度パスの B へ、手前に見えるガラスの厚みを加える。
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
#include "splat.gdshaderinc"

void fragment() {
	float gg = splat_weight();
	float a = v_col.a >= 1.0 ? 0.99 * smoothstep(0.38, 0.62, gg) : min(0.99, gg);
	a *= v_coverage;
	if (a < 0.004) { discard; }
	ALBEDO = vec3(0.0, 0.0, 0.5);
	ALPHA = a;
}
