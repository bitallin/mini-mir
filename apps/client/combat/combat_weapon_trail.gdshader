shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// World-space melee trail ribbon authored around the character's weapon path.
// UV.x runs along the sweep (arc angle or thrust length), UV.y across the band.
// shape: 0 arc sweep, 1 straight thrust lane. Age reveals a fast head with a
// fading tail; normal alpha keeps the colour readable over bright sand.
uniform float shape = 0.0;
uniform float age = 0.0;
uniform float flip = 0.0;
uniform float intensity = 1.0;
uniform float low_quality = 0.0;
uniform vec4 tint_a : source_color = vec4(1.0, 0.62, 0.24, 1.0);
uniform vec4 tint_b : source_color = vec4(1.0, 0.93, 0.72, 1.0);
uniform vec4 accent : source_color = vec4(1.0, 0.36, 0.14, 1.0);

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float grain(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	float u = UV.x;
	float v = clamp(UV.y, 0.0, 1.0);
	if (flip > 0.5 && shape < 0.5) {
		u = 1.0 - u;
	}
	float head = smoothstep(0.0, 0.40, age);
	float edge_head = head * 1.08;
	float reveal = 1.0 - smoothstep(edge_head - 0.16, edge_head + 0.01, u);
	float lead = (1.0 - smoothstep(0.0, 0.085, abs(u - edge_head))) * step(0.02, age);
	float fade = pow(1.0 - smoothstep(0.42, 1.0, age), 1.05);
	float detail = low_quality > 0.5 ? 0.78 : 0.66 + 0.34 * grain(vec2(u * 26.0, v * 5.0));

	float band = smoothstep(0.0, 0.52, v) * (1.0 - smoothstep(0.88, 1.0, v));
	float edge = smoothstep(0.60, 0.95, v) * (1.0 - smoothstep(0.955, 1.0, v) * 0.6);
	vec3 col = mix(accent.rgb, tint_a.rgb, smoothstep(0.04, 0.72, v));
	col = mix(col, tint_b.rgb, clamp(edge * 0.95 + lead * 0.55, 0.0, 1.0));
	float alpha = (band * 0.72 + edge * 0.55) * detail * reveal * fade;

	if (shape > 0.5) {
		// Thrust lane: bright core along the centerline, soft sheath and hot tip.
		float core_d = (v - 0.5) / 0.26;
		float sheath_d = (v - 0.5) / 0.50;
		float tip_d = (u - edge_head) / 0.075;
		float core = exp(-core_d * core_d);
		float sheath = exp(-sheath_d * sheath_d) * 0.5;
		float tip = exp(-tip_d * tip_d) * (1.0 - smoothstep(0.70, 0.98, age));
		col = mix(accent.rgb, tint_a.rgb, clamp(sheath + core, 0.0, 1.0));
		col = mix(col, tint_b.rgb, clamp(core * 0.9 + lead + tip, 0.0, 1.0));
		float edge_d = abs(v - 0.5) * 2.0;
		float feather = 1.0 - smoothstep(0.62, 1.0, edge_d);
		alpha = (core * 1.05 + sheath * 0.72 + tip * 1.15) * detail * reveal * fade * feather;
	}

	ALBEDO = col * (0.98 + 0.35 * edge + 0.25 * lead);
	ALPHA = clamp(alpha * intensity, 0.0, 1.0);
}
