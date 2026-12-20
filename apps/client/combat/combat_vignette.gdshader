shader_type canvas_item;
render_mode unshaded;

// Edge shading plus low-life/hurt crimson pulse, computed in one canvas pass
// instead of stacked band quads. Distances are in logical viewport pixels so
// ultrawide and notched layouts keep the same safe-edge depth.
uniform vec2 view_size = vec2(960.0, 540.0);
uniform float edge_depth = 42.0;
uniform float low_life = 0.0;
uniform float hurt = 0.0;
uniform float reduce_flash = 0.0;

void fragment() {
	vec2 px = UV * view_size;
	float edge = min(min(px.x, view_size.x - px.x), min(px.y, view_size.y - px.y));
	float t = clamp(1.0 - edge / max(edge_depth, 1.0), 0.0, 1.0);
	float weight = pow(t, 1.7);
	float pulse = mix(0.76 + 0.24 * sin(TIME * 6.5), 1.0, reduce_flash);
	float danger = clamp(low_life * 0.72 * pulse + hurt * mix(0.78, 0.0, reduce_flash), 0.0, 1.0);
	vec3 shade = mix(vec3(0.015, 0.022, 0.028), vec3(0.62, 0.035, 0.045), clamp(danger * 0.85, 0.0, 1.0));
	COLOR = vec4(shade, clamp(weight * (0.20 + 0.52 * danger), 0.0, 0.9));
}
