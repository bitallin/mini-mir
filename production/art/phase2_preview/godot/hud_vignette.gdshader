shader_type canvas_item;

// Edge shading plus low-life/hurt crimson pulse driven from authoritative HP.
uniform float low_life = 0.0;
uniform float hurt = 0.0;
uniform float reduce_flash = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 edge = abs(p);
	float side_shade = smoothstep(0.38, 1.03, edge.x) * 0.25;
	float upper_shade = smoothstep(0.64, 1.0, 1.0 - UV.y) * 0.34;
	float lower_shade = smoothstep(0.76, 1.0, UV.y) * 0.48;
	float shade_alpha = 1.0 - (1.0 - side_shade) * (1.0 - upper_shade - lower_shade);
	float edge_distance = min(1.0 - edge.x, 1.0 - edge.y);
	float rim = 1.0 - smoothstep(0.0, 0.46, edge_distance);
	rim *= rim;
	float wave = mix(0.72 + 0.28 * sin(TIME * 6.5), 1.0, reduce_flash);
	float pulse = mix(1.0, wave, 1.0 - smoothstep(0.82, 1.0, low_life));
	float danger = rim * low_life * pulse;
	float flash = rim * hurt * (1.0 - reduce_flash);
	float tint = clamp(danger * 0.85 + flash * 0.72, 0.0, 1.0);
	vec3 shade = mix(vec3(0.014, 0.026, 0.035), vec3(0.42, 0.012, 0.018), tint);
	COLOR = vec4(shade, clamp(shade_alpha + danger * 0.38 + flash * 0.34, 0.0, 0.94));
}
