shader_type spatial;

uniform vec4 stone_tint : source_color;
varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float layer = sin(point.y * 52.0 + sin(point.x * 6.0 - point.z * 4.0) * 1.9);
	float swath = sin(point.x * 8.0 + point.z * 12.0 + cos(point.y * 11.0));
	float cavities = smoothstep(.66, 1.0, sin(point.x * 25.0 + point.z * 43.0) * cos(point.y * 36.0 + point.z * 14.0));
	ALBEDO = stone_tint.rgb * (.91 + .05 * swath + .021 * layer - .09 * cavities);
	ROUGHNESS = .86;
}
