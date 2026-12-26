shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Sampled blade ribbon: geometry is rebuilt every frame from the real weapon
// tip / base world positions, so the ribbon is the weapon's actual path.
// UV.x runs along the blade (0 hilt-side, 1 tip), UV.y is the sample age
// (0 newest, 1 fully faded).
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
	float v = clamp(UV.x, 0.0, 1.0);
	float age = clamp(UV.y, 0.0, 1.0);
	float fade = pow(1.0 - age, 1.55);
	float band = smoothstep(0.0, 0.62, v) * (1.0 - smoothstep(0.975, 1.0, v));
	float edge = smoothstep(0.82, 0.975, v) * (1.0 - smoothstep(0.975, 1.0, v));
	float detail = low_quality > 0.5 ? 0.8 : 0.62 + 0.38 * grain(vec2(v * 11.0, age * 22.0));
	vec3 col = mix(accent.rgb, tint_a.rgb, smoothstep(0.04, 0.72, v));
	col = mix(col, tint_b.rgb, clamp(edge * 0.55, 0.0, 1.0));
	float alpha = (band * 0.18 + edge * 0.55) * detail * fade;
	ALBEDO = col * (1.0 + 0.14 * edge);
	ALPHA = clamp(alpha * intensity, 0.0, 1.0);
}
