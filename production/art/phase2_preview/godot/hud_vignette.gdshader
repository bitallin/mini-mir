shader_type canvas_item;

void fragment() {
	vec2 edge = abs(UV * 2.0 - 1.0);
	float side_shade = smoothstep(0.38, 1.03, edge.x) * 0.25;
	float upper_shade = smoothstep(0.64, 1.0, 1.0 - UV.y) * 0.34;
	float lower_shade = smoothstep(0.76, 1.0, UV.y) * 0.48;
	COLOR = vec4(0.014, 0.026, 0.035, 1.0 - (1.0 - side_shade) * (1.0 - upper_shade - lower_shade));
}
