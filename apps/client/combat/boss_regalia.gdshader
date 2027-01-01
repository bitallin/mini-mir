shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D grain : source_color, filter_linear_mipmap, repeat_enable;
uniform float metal = 0.4;
uniform vec3 edge : source_color;
uniform vec3 fury_tint : source_color = vec3(1.0, 0.32, 0.18);
uniform float fury = 0.0;
uniform float dissolve = 0.0;

void fragment() {
	// GLB vertex pigments are linear. Compatibility shades in display space.
	vec3 pigment = OUTPUT_IS_SRGB ? sqrt(COLOR.rgb) : COLOR.rgb;
	vec2 grain_uv = UV + vec2(0.0, TIME * 0.012 * fury);
	float wear = texture(grain, grain_uv).r;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	if (dissolve > 0.001) {
		float ash = texture(grain, UV * 2.37 + vec2(0.17, 0.43)).g;
		if (ash < dissolve * 0.82) {
			discard;
		}
	}
	float pulse = 0.5 + 0.5 * sin(TIME * 5.2);
	ALBEDO = pigment * (0.76 + 0.27 * wear) * (1.0 - dissolve * 0.35);
	METALLIC = metal;
	ROUGHNESS = 0.56 - 0.21 * wear;
	EMISSION = pigment * 0.18 + edge * rim * (OUTPUT_IS_SRGB ? 0.29 : 0.1);
	EMISSION += edge * rim * fury * (0.62 + pulse * 0.28);
	EMISSION += fury_tint * fury * (0.08 + rim * 0.68 + wear * 0.08);
	EMISSION += fury_tint * dissolve * (0.25 + rim * 0.9);
}
