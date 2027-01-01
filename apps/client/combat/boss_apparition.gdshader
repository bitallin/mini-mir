shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec4 tint : source_color = vec4(0.4, 0.95, 0.86, 1.0);
uniform float opacity = 1.0;
uniform float heat = 0.35;

void fragment() {
	vec3 pigment = COLOR.rgb;
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.7);
	ALBEDO = pigment + tint.rgb * (rim * 0.42 + heat * 0.18);
	ALPHA = clamp(COLOR.a * opacity * (0.76 + rim * 0.55), 0.0, 1.0);
}
