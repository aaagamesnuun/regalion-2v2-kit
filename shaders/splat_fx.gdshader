// 塗りの絵の粒（炎・水・羽…）のうち「筆の跡」：不透明で、ふちが立つ。奥行きの比べで手前が勝つ
shader_type spatial;
render_mode unshaded, cull_disabled;
#define SPLAT_FX
#include "splat.gdshaderinc"
void fragment() {
	if (splat_weight() < 0.62 || fx_hole()) { discard; }
	ALBEDO = splat_albedo(v_col.rgb);
}
