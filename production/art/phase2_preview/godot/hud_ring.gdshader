shader_type canvas_item;

// Analytic replacement for the old multi-call ring drawing in hud_ring.gd.
uniform vec2 rect_size = vec2(64.0);
uniform float primary = 0.0;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

float disc(float r, float radius, float aa) {
	return 1.0 - smoothstep(radius - aa, radius + aa, r);
}

float stroke(vec2 p, float radius, float width, float mid, float half_span, float aa) {
	float r = length(p);
	float da = atan(p.y, p.x) - mid;
	da = mod(da + PI, 2.0 * PI) - PI;
	float angular = max(0.0, abs(da) - half_span) * r;
	float d = max(abs(r - radius) - width * 0.5, angular);
	return 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
}

void layer(inout vec4 dst, vec4 src, float coverage) {
	src.a *= coverage;
	dst.rgb = mix(dst.rgb, src.rgb, src.a);
	dst.a = dst.a + src.a * (1.0 - dst.a);
}

void fragment() {
	vec2 center = rect_size * 0.5;
	float radius = rect_size.x * 0.5;
	vec2 p = local_pos - center;
	float r = length(p);
	float aa = max(fwidth(r), 0.001);
	vec4 col = vec4(0.0);

	layer(col, vec4(0.043, 0.039, 0.035, 0.8), disc(length(p - vec2(0.0, 1.5)), radius, aa));
	layer(col, primary > 0.5 ? vec4(0.58, 0.439, 0.267, 1.0) : vec4(0.62, 0.475, 0.267, 1.0), disc(r, radius - 1.0, aa));
	layer(col, vec4(0.129, 0.106, 0.075, 1.0), disc(r, radius - 2.5, aa));

	// Nine concentric bands between radius-3 and 89.5% of it.
	float outer = radius - 3.0;
	float span = outer * 0.105;
	if (r <= outer) {
		float k = clamp(floor((outer - r) / span * 8.0), 0.0, 8.0);
		vec3 band = mix(vec3(0.165, 0.145, 0.106), vec3(0.094, 0.098, 0.086), k / 8.0);
		layer(col, vec4(band, 1.0), disc(r, outer, aa));
	}

	layer(col, vec4(1.0, 0.89, 0.627, 1.0), stroke(p, radius - 1.8, 1.15, -PI * 0.52, PI * 0.44, aa));
	layer(col, vec4(0.788, 0.592, 0.31, 1.0), stroke(p, radius - 1.6, 0.9, PI * 0.46, PI * 0.32, aa));
	if (primary > 0.5) {
		layer(col, vec4(0.91, 0.67, 0.267, 1.0), stroke(p, radius - 4.0, 1.25, 0.0, PI, aa));
		layer(col, vec4(1.0, 0.973, 0.796, 1.0), stroke(p, radius - 1.6, 2.2, -PI * 0.68, PI * 0.2, aa));
	}
	COLOR = col;
}
