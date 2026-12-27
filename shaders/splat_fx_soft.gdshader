// 塗りの絵の粒のうち「ぼけた光・もや」。v_add＝1 なら足し算（後ろを隠さない）
shader_type spatial;
render_mode unshaded, cull_disabled, blend_premul_alpha, depth_draw_never;
#define SPLAT_FX
#include "splat.gdshaderinc"
void fragment() {
	float a = splat_weight();
	ALBEDO = splat_albedo(v_col.rgb * a);
	ALPHA = a * (1.0 - v_add);
}
