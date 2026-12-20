shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

// Ground ring used for loot beacons, pickup absorption and level-up bursts.
// The quad spans 2 metres at scale 1; UV centre is the ring centre.
uniform vec4 tint : source_color = vec4(0.51, 0.80, 1.0, 1.0);
uniform float radius = 0.38;
uniform float width = 0.045;
uniform float pulse = 0.0;
uniform float fill = 0.0;
uniform float opacity = 1.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float dist = length(p);
	float aa = max(fwidth(dist), 0.0025);
	float ring = 1.0 - smoothstep(width, width + aa, abs(dist - radius));
	float halo = exp(-abs(dist - radius) * 8.5) * 0.42;
	float wave_r = mix(radius, 0.96, clamp(pulse, 0.0, 1.0));
	float wave = (1.0 - smoothstep(width * 0.7, width * 2.6 + aa, abs(dist - wave_r))) * (1.0 - clamp(pulse, 0.0, 1.0));
	float core = (1.0 - smoothstep(radius * 0.72, radius, dist)) * clamp(fill, 0.0, 1.0) * 0.30;
	float alpha = clamp(ring + halo + wave + core, 0.0, 1.0) * opacity;
	ALBEDO = tint.rgb * (0.78 + 0.55 * ring + 0.50 * wave + 0.25 * core);
	ALPHA = alpha * smoothstep(1.0, 0.94, dist);
}
