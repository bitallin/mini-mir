shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform float radius;
uniform float inner;
uniform float progress;

void fragment() {
	vec2 p = (UV - .5) * 2.0 * radius;
	float r = length(p);
	float edge = radius - r;
	if (inner > .0) {
		edge = min(edge, r - inner);
	}
	float aa = max(fwidth(r), .005);
	float rim = 1.0 - smoothstep(.025, .064 + aa, edge);
	float wave = abs(r - mix(radius, inner, progress));
	float pulse = 1.0 - smoothstep(.012, .052 + aa, wave);
	float arc = atan(p.y, p.x + .0001);
	float marks = smoothstep(.80, .97, cos(arc * 24.)) * (1.0 - smoothstep(.065,.18,edge));
	float hot = max(rim, max(marks, pulse * .75));
	ALBEDO = mix(vec3(.62, .006, .012), vec3(1., .32, .067), hot);
	ALPHA = smoothstep(-aa, aa, edge) * (.32 + .16 * progress + .51 * hot);
}
