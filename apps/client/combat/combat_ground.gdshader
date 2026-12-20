shader_type spatial;

uniform vec4 earth : source_color = vec4(0.545, 0.435, 0.290, 1.0);
uniform vec4 verge : source_color = vec4(0.369, 0.451, 0.278, 1.0);
uniform vec4 road : source_color = vec4(0.690, 0.573, 0.384, 1.0);
uniform vec4 paving : source_color = vec4(0.612, 0.541, 0.455, 1.0);
varying vec3 ground_position;

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = ground_position.xz;
	float mottle = sin(uv.x * 1.7 + cos(uv.y * 1.3)) * cos(uv.y * 2.3 - uv.x * 0.9);
	float grain = fract(sin(dot(floor(uv * 29.0), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 wild = mix(verge.rgb, earth.rgb, clamp(0.10 + 0.16 * mottle + 0.08 * grain, 0.0, 1.0));
	vec3 base = mix(wild, road.rgb, smoothstep(0.25, 0.95, COLOR.r));
	base = mix(base, paving.rgb * 0.82, smoothstep(0.35, 0.92, COLOR.b));
	ALBEDO = base * (COLOR.g + 0.045 * mottle + 0.03 * grain);
	ROUGHNESS = 0.95;
}
