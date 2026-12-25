shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Speed silhouette used for dash and heavy-skill afterimages. Tinted rim keeps
// the ghost readable against both dark monsters and pale ground.
uniform vec4 tint : source_color = vec4(1.0, 0.62, 0.28, 1.0);
uniform float alpha = 0.5;

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 1.7);
	float body = 0.52 + 0.48 * rim;
	vec3 col = mix(tint.rgb, vec3(1.0), rim * 0.30) * (1.15 + 0.55 * body);
	ALBEDO = col;
	ALPHA = clamp(alpha * (0.36 + 0.64 * rim), 0.0, 1.0);
}
