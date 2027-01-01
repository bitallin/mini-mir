shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

// Ground ring for ring-shaped or nova wind-ups. UV maps a square covering
// 2 * radius_m in world metres; progress fills the telegraph from the centre.
uniform float radius_m = 3.0;
uniform float progress = 0.0;
uniform float opacity = 1.0;
uniform float nova = 0.0;

// Local metres resolved against world XZ, independent of quad UV orientation.
uniform int pattern = 0;
uniform vec2 attack_aim = vec2(1.0, 0.0);
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xz;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(2.0 * radius_m, -2.0 * radius_m);
	float dist = length(p);
	float outer = radius_m - dist;
	float side = abs(dot(ground, vec2(attack_aim.y, -attack_aim.x)));
	float forward_m = dot(ground, attack_aim);
	float along = abs(forward_m);
	// Positive values are dangerous. Match patternHit in ecology.go.
	if (pattern == 1) {
		outer = min(outer, min(0.85 - side, forward_m + 0.45));
	} else if (pattern == 2 || pattern == 3) {
		float cut = 0.72 - min(side, along);
		if (pattern == 3) { cut = max(cut, 0.70 - abs(side - along)); }
		outer = min(outer, cut);
	} else if (pattern == 4) {
		outer = radius_m * 0.53 - dist;
	} else if (pattern == 5) {
		outer = min(outer, max(radius_m * 0.38 - dist, dist - radius_m * 0.76));
	} else if (pattern == 6) {
		outer = min(outer, max(1.65 - dist, side - 0.85));
	} else if (pattern == 7) {
		outer = min(outer, dist - radius_m * 0.49);
	} else if (pattern == 8) {
		outer = min(outer, max(radius_m * 0.32 - dist, dist - radius_m * 0.72));
	}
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
	if (pattern == 4 || pattern == 5) {
		deep = vec3(0.23, 0.025, 0.32);
		hot = vec3(1.0, 0.36, 0.78);
	} else if (pattern == 6) {
		deep = vec3(0.04, 0.17, 0.45);
		hot = vec3(0.49, 0.93, 1.0);
	} else if (pattern >= 7) {
		deep = vec3(0.28, 0.02, 0.43);
		hot = vec3(0.94, 0.64, 1.0);
	}
	float edge = clamp(max(rim, max(lead, max(inner * 0.45, spokes))), 0.0, 1.0);
	// Double contour stays readable on both glowing lava and blue ice.
	float keyline = smoothstep(0.05, 0.10, outer) * (1.0 - smoothstep(0.10, 0.16, outer));
	float impact = smoothstep(0.77, 1.0, sweep);
	ALBEDO = mix(mix(deep, hot, edge), vec3(1.0, 0.83, 0.58), impact * 0.35);
	ALBEDO = mix(ALBEDO, vec3(0.04, 0.005, 0.03), keyline * 0.93);
	ALPHA = disc * opacity * min(1.0, 0.27 + 0.24 * fill_inside + 0.13 * impact + 0.62 * edge + 0.6 * keyline);
}
