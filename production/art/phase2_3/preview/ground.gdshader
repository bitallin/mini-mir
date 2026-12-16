shader_type spatial;

uniform vec4 earth : source_color = vec4(0.573, 0.443, 0.298, 1.0);
uniform vec4 verge : source_color = vec4(0.38, 0.451, 0.294, 1.0);
varying vec3 ground_position;

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = mix(earth.rgb, verge.rgb, smoothstep(0.0, 1.0, COLOR.r));
	vec2 uv = ground_position.xz;
	float grain = fract(sin(dot(floor(uv * 37.0), vec2(12.9898, 78.233))) * 43758.5453);
	float mottle = sin(uv.x * 3.0 + cos(uv.y * 2.1)) * cos(uv.y * 4.1 - uv.x * 1.8);
	ALBEDO = base * (COLOR.g + 0.052 * mottle + 0.036 * grain);
	ROUGHNESS = 0.95;
}
