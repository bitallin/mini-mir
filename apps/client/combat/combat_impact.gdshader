shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Camera-facing impact flash for confirmed hits: hot core, four-point weapon
// star and an expanding shock ring. Age 0 -> 1 over a short ~0.2 s lifetime.
uniform vec4 tint_a : source_color = vec4(1.0, 0.70, 0.36, 1.0);
uniform vec4 tint_b : source_color = vec4(1.0, 0.96, 0.84, 1.0);
uniform vec4 accent : source_color = vec4(1.0, 0.40, 0.16, 1.0);
uniform float age = 0.0;
uniform float seed = 0.0;
uniform float intensity = 1.0;
uniform float low_quality = 0.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float reach = mix(0.34, 0.96, smoothstep(0.0, 0.42, age));
	float spikes = pow(abs(cos(ang * 2.0 + seed * 3.1)), 20.0)
		+ 0.55 * pow(abs(sin(ang * 2.0 - seed * 1.7)), 26.0);
	spikes *= 1.0 - 0.25 * low_quality;
	float streak = spikes * (1.0 - smoothstep(reach * 0.25, reach, r));
	float core = exp(-r * r * 20.0) * (1.0 - smoothstep(0.12, 0.44, age));
	float ring_r = reach * 0.54;
	float ring = (1.0 - smoothstep(0.0, 0.055, abs(r - ring_r))) * smoothstep(0.03, 0.20, age);
	float fade = pow(1.0 - clamp(age, 0.0, 1.0), 1.35);
	float heat = clamp(core * 1.35 + streak * 0.55 + ring * 0.45, 0.0, 1.0);
	vec3 col = mix(tint_a.rgb, tint_b.rgb, smoothstep(0.35, 0.95, heat));
	col = mix(accent.rgb, col, clamp(heat * 1.35, 0.0, 1.0));
	ALBEDO = col * (1.0 + 0.2 * heat);
	ALPHA = clamp((streak * 0.95 + core * 0.95 + ring * 0.5) * fade * intensity, 0.0, 1.0);
}
