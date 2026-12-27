// 光線が通る区間を求め、重なる媒質の密度と色を距離順に積分する。
const int MAX_VOLUMES = 16;
uniform int volume_count = 0;
uniform vec4 volume_shape[16]; // 種別、near、far、半径
uniform vec4 volume_light[16]; // RGB、密度
uniform vec4 volume_a[16];     // 位置・下限、または柱の始点と長さ
uniform vec4 volume_b[16];     // 上限、または柱の軸
uniform vec3 camera_target;
uniform float camera_dist;
uniform float camera_yaw;
uniform float camera_pitch;
uniform bool ortho = false;
uniform vec2 pan = vec2(0.0);

bool slab(inout vec2 range, float p, float d, float low, float high) {
	if (abs(d) < 1e-10) { return p > low && p < high; }
	float a = (low - p) / d;
	float b = (high - p) / d;
	range = vec2(max(range.x, min(a, b)), min(range.y, max(a, b)));
	return range.y > range.x;
}

bool radial(inout vec2 range, float a, float b, float c) {
	if (a < 1e-10) { return c < 0.0; }
	float det = b * b - a * c;
	if (!(det > 0.0)) { return false; }
	float w = sqrt(det);
	range = vec2(max(range.x, (-b - w) / a), min(range.y, (-b + w) / a));
	return range.y > range.x;
}

bool volume_interval(int i, vec3 origin, vec3 d, float stop, out vec2 interval) {
	vec4 s = volume_shape[i];
	vec4 a = volume_a[i];
	vec3 b = volume_b[i].xyz;
	interval = vec2(s.y, min(stop, s.z));
	if (interval.x >= interval.y) { return false; }
	if (s.x == 0.0) { return slab(interval, origin.y, d.y, a.y, b.y); }
	if (s.x == 1.0) {
		vec3 delta = origin - a.xyz;
		return radial(interval, 1.0, dot(delta, d), dot(delta, delta) - s.w * s.w);
	}
	if (s.x == 2.0) {
		for (int axis = 0; axis < 3; axis++) {
			if (!slab(interval, origin[axis], d[axis], a[axis], b[axis])) { return false; }
		}
		return true;
	}
	vec3 delta = origin - a.xyz;
	float p = dot(delta, b);
	float axis_d = dot(d, b);
	if (!slab(interval, p, axis_d, 0.0, a.w)) { return false; }
	return radial(interval, 1.0 - axis_d * axis_d, dot(delta, d) - p * axis_d, dot(delta, delta) - p * p - s.w * s.w);
}

vec3 atmosphere(vec3 color, vec2 uv, vec2 size, float stop_depth) {
	if (volume_count == 0) { return color; }
	float cp = cos(camera_pitch);
	vec3 z = vec3(cp * sin(camera_yaw), sin(camera_pitch), cp * cos(camera_yaw));
	vec3 x = normalize(vec3(z.z, 0.0, -z.x));
	vec3 y = cross(z, x);
	float eye_dist = camera_dist + (ortho ? 2.0 * scene_radius + 4.0 : 0.0);
	vec3 origin = camera_target + eye_dist * z;
	vec2 off = (vec2(uv.x - 0.5, 0.5 - uv.y) - pan) * size / size.y * (2.0 * tan(0.66322512 * 0.5));
	vec3 shift = off.x * x + off.y * y;
	float axial = ortho ? 1.0 : inversesqrt(1.0 + dot(off, off));
	vec3 ray = ortho ? -z : (shift - z) * axial;
	if (ortho) { origin += camera_dist * shift; }
	float stop = stop_depth / axial;
	float times[32];
	int crossings[32];
	int n = 0;
	for (int i = 0; i < MAX_VOLUMES; i++) {
		if (i >= volume_count) { break; }
		vec2 span;
		if (!volume_interval(i, origin, ray, stop, span)) { continue; }
		for (int edge = 0; edge < 2; edge++) {
			int k = n;
			while (k > 0) {
				if (times[k - 1] <= span[edge]) { break; }
				times[k] = times[k - 1];
				crossings[k] = crossings[k - 1];
				k--;
			}
			times[k] = span[edge];
			crossings[k] = edge == 0 ? i + 1 : -i - 1;
			n++;
		}
	}
	float last = 0.0;
	float transmission = 1.0;
	vec3 emitted = vec3(0.0);
	vec4 active_light = vec4(0.0);
	for (int j = 0; j < 32; j++) {
		if (j >= n) { break; }
		float t = times[j];
		if (active_light.a > 1e-10 && t > last) {
			float alpha = 1.0 - exp(-active_light.a * (t - last));
			emitted += transmission * alpha * active_light.rgb / active_light.a;
			transmission *= 1.0 - alpha;
		}
		int crossing = crossings[j];
		vec4 light = volume_light[abs(crossing) - 1];
		active_light += float(sign(crossing)) * vec4(light.rgb * light.a, light.a);
		last = t;
	}
	return emitted + transmission * color;
}
