shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform float age : hint_range(0, 1) = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float heat = sin(11.*a + r*13. - age*5.) * sin(7.*a - r*26. + age*8.);
	float shock = smoothstep(0., .53, age);
	float rim = 1. - smoothstep(.0, .038, abs(r - .96));
	float fire = 1. - smoothstep(.0, .14, abs(r + heat*.085 - shock*.92));
	float rays = pow(abs(cos(9.*a + .3*sin(a*6.))), 18.) * smoothstep(.56,.82,r);
	float pulse = (1.-r) * (1.-age);
	vec3 amber = mix(vec3(1.,.125,.012),vec3(1.,.69,.20),fire);
	ALBEDO = amber;
	ALPHA = clamp(rim*.80+fire*.71+rays*.75+pulse*.55,0.,1.) * (1.-smoothstep(.46,1.,age)) * (1.-smoothstep(.94,1.,r));
}
