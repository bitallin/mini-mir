shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

// Short forward crescent for a confirmed melee swing; local +Z is the aim.
uniform float age = 0.0;
uniform float reach_m = 1.95;
uniform vec4 tint_a : source_color = vec4(1.0, 0.60, 0.22, 1.0);
uniform vec4 tint_b : source_color = vec4(1.0, 0.92, 0.68, 1.0);
uniform vec4 accent : source_color = vec4(0.65, 0.20, 0.08, 1.0);

void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(2.0 * reach_m, -2.0 * reach_m);
	float dist = length(p);
	float angle = atan(p.x, p.y);
	float arc = 1.0 - smoothstep(0.72, 1.12, abs(angle));
	float inner = reach_m * (0.36 + 0.10 * age);
	float outer = reach_m * (0.78 + 0.10 * age);
	float band = smoothstep(inner, inner + 0.18, dist) * (1.0 - smoothstep(outer - 0.14, outer, dist));
	float edge = smoothstep(inner + 0.18, outer - 0.04, dist);
	float fade = (1.0 - smoothstep(0.0, 1.0, age));
	vec3 ink = mix(accent.rgb, tint_a.rgb, clamp(band * 1.15, 0.0, 1.0));
	ink = mix(ink, tint_b.rgb, clamp(edge * 0.72, 0.0, 1.0));
	ALBEDO = ink;
	ALPHA = arc * band * fade * 0.82;
}
