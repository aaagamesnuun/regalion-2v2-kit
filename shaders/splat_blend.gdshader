// 半透明の粒と不透明の粒の縁を、不透明の芯の上に重ねる。
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
#define SORTED_BLEND
#include "splat.gdshaderinc"
void fragment() {
	float gg = splat_weight();
	bool solid = v_col.a >= 1.0;
	if (solid && v_coverage == 1.0 && gg >= 0.62) { discard; }
	float a = solid ? 0.99 * smoothstep(0.38, 0.62, gg) : min(0.99, gg);
	a *= v_coverage;
	if (a < 0.004) { discard; }
	ALBEDO = splat_albedo(v_col.rgb);
	ALPHA = a;
}
