shader_type canvas_item;
render_mode unshaded;

// Worn stone lip inside the map frame. Keep the centre fully transparent.
void fragment() {
	vec2 p = UV * vec2(696.0, 458.0);
	vec2 margin = min(UV, 1.0 - UV) * vec2(696.0, 458.0);
	float edge = min(margin.x, margin.y);
	float corner = max(0.0, 1.0 - (margin.x + margin.y) / 95.0);
	float depth = edge - 10.0 * corner;
	vec4 result = vec4(0.0);
	if (depth < 38.0) {
		vec2 cell = floor(p);
		float grit = fract(52.982 * fract(dot(cell, vec2(0.06711, 0.00584))));
		float worn = sin(p.x * 0.31 + p.y * 0.18) * sin(p.x * 0.08 - p.y * 0.25);
		float d = depth + worn * 2.0 + grit * 2.5;
		float relief = 0.49 + grit * 0.46 + worn * 0.14;
		float stone = 1.0 - smoothstep(5.0, 18.0, d);
		vec3 color = mix(vec3(0.021, 0.018, 0.022), vec3(0.36, 0.316, 0.267) * relief, stone);
		result = vec4(color, 1.0 - smoothstep(7.0, 38.0, d));
	}
	COLOR = result;
}
