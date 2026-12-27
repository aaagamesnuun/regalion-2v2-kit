// 筆の跡の粒の縁を、なめらかにする
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
#define SPLAT_FX
#include "splat.gdshaderinc"
void fragment() {
	float gg = splat_weight();
	if (gg >= 0.62 || gg < 0.38) { discard; }
	ALBEDO = splat_albedo(v_col.rgb);
	ALPHA = 0.99 * smoothstep(0.38, 0.62, gg);
}
