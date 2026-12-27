// 不透明の粒（色、または奥行き）。奥行きの比べで手前が勝つ
shader_type spatial;
render_mode unshaded, cull_disabled;
#include "splat.gdshaderinc"
void fragment() {
	float gg = splat_weight();
	if (gg < (pass_mode == 2 ? 0.5 : 0.62)) { discard; }
	if (pass_mode == 2) {
		// 奥行きを2つの色に分けて入れる（8ビット×2）
		float q = v_dn * 255.0;
		ALBEDO = vec3(floor(q) / 255.0, fract(q), v_glint);
	} else {
		ALBEDO = splat_albedo(v_col.rgb);
	}
}
