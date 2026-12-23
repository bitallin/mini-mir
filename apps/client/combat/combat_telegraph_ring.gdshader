shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

// Ground ring for ring-shaped or nova wind-ups. UV maps a square covering
// 2 * radius_m in world metres; progress fills the telegraph from the centre.
uniform float radius_m = 3.0;
uniform float progress = 0.0;
uniform float opacity = 1.0;
uniform float nova = 0.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(2.0 * radius_m, -2.0 * radius_m);
	float dist = length(p);
	float outer = radius_m - dist;
	float aa = max(fwidth(outer), 0.003);
	float disc = smoothstep(-aa, aa, outer);
	float rim = 1.0 - smoothstep(0.022, 0.085 + aa, abs(outer));
	float sweep = clamp(progress, 0.0, 1.0);
	float fill_radius = radius_m * mix(0.08, 1.0, sweep);
	float fill_inside = smoothstep(-aa, aa, fill_radius - dist);
	float lead = 1.0 - smoothstep(0.018, 0.065 + aa, abs(dist - fill_radius));
	float inner = 1.0 - smoothstep(0.012, 0.04 + aa, abs(dist - radius_m * 0.52));
	float spokes = (1.0 - smoothstep(0.012, 0.045 + aa, abs(sin(atan(p.y, p.x) * 4.0)) * dist)) * 0.32 * nova;
	vec3 deep = vec3(0.46, 0.018, 0.024);
	vec3 hot = vec3(1.0, 0.27, 0.075);
	float edge = clamp(max(rim, max(lead, max(inner * 0.45, spokes))), 0.0, 1.0);
	ALBEDO = mix(deep, hot, edge);
	ALPHA = disc * opacity * (0.20 + 0.24 * fill_inside + 0.62 * edge);
}
