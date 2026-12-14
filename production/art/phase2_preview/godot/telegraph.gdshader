shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

// Local XY is the horizontal plane, positive Y points toward the impact.
void fragment() {
	vec2 p = (UV - vec2(.5)) * vec2(5.6, -5.6);
	float radius = length(p);
	float side = p.y * .47 - abs(p.x) * .883;
	float inside = min(min(side, 2.66 - radius), radius - .64);
	float aa = max(fwidth(inside), .004);
	float rim = 1.0 - smoothstep(.015, .045 + aa, abs(inside));
	float chevron = abs(abs(p.x) + p.y - 2.26);
	chevron = min(chevron, abs(abs(p.x) + p.y - 2.04));
	float arrow = (1.0 - smoothstep(.016, .04 + aa, chevron)) * (1.0 - smoothstep(.12,.16,abs(p.x)));
	ALBEDO = mix(vec3(.53,.015,.028), vec3(1.,.18,.058), rim) + arrow*vec3(1.,.46,.14);
	ALPHA = smoothstep(-aa, aa, inside) * (.33 + .65 * max(rim,arrow));
}
