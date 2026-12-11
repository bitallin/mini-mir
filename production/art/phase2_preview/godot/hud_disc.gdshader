shader_type canvas_item;

void fragment() {
	float distance_from_center = length(UV - vec2(0.5));
	float feather = max(fwidth(distance_from_center), 0.002);
	COLOR.a *= 1.0 - smoothstep(0.5 - feather, 0.5, distance_from_center);
}
