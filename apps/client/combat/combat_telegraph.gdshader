shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

// Ground cone for an authoritative wind-up. Local +Z is the locked aim
// direction; UV maps a square covering 2 * radius_m in world metres.
uniform float radius_m = 1.6;
uniform float half_angle_rad = 0.5585;
uniform float progress = 0.0;
uniform float opacity = 1.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(2.0 * radius_m, -2.0 * radius_m);
	float dist = length(p);
	float side = cos(half_angle_rad) * p.y - sin(half_angle_rad) * abs(p.x);
	float inside = min(side, radius_m - dist);
	float aa = max(fwidth(inside), 0.003);
	float sector = smoothstep(-aa, aa, inside);
	float rim = 1.0 - smoothstep(0.018, 0.075 + aa, abs(inside));
	float sweep = clamp(progress, 0.0, 1.0);
	float fill_radius = radius_m * mix(0.12, 1.0, sweep);
	float fill_inside = min(side, fill_radius - dist);
	float fill = smoothstep(-aa, aa, fill_inside);
	float lead = 1.0 - smoothstep(0.015, 0.06 + aa, abs(dist - fill_radius));
	float chevron = abs(dist - radius_m * (0.40 + 0.16 * sweep));
	chevron = (1.0 - smoothstep(0.012, 0.036 + aa, chevron)) * step(0.0, side) * 0.55;
	vec3 deep = vec3(0.46, 0.018, 0.024);
	vec3 hot = vec3(1.0, 0.27, 0.075);
	float edge = clamp(max(rim, max(lead, chevron)), 0.0, 1.0);
	ALBEDO = mix(deep, hot, edge);
	ALPHA = sector * opacity * (0.24 + 0.26 * fill + 0.62 * edge);
}
