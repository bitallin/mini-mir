shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform float age = 0.;
uniform bool healing = false;
void fragment() {
	vec2 p = UV * 2. - 1.;
	float r = length(p);
	float a = atan(p.y,p.x) + age*.4;
	float radius = smoothstep(0.,.37,age)*.93;
	float ring = 1.-smoothstep(.0,.032,abs(r-radius));
	float rune = 1.-smoothstep(.0,.031,abs(r-.65-.15*cos(a*6.)));
	float spokes = pow(abs(sin(a*6.)),18.)*smoothstep(.16,.52,r);
	vec2 v = abs(p);
	float cross = (1.-smoothstep(.04,.055,min(v.x,v.y)))*(1.-smoothstep(.18,.20,max(v.x,v.y)));
	float glyph = healing ? cross+rune*.8 : spokes+rune;
	ALBEDO = healing ? vec3(.08,.98,.53) : vec3(.12,.52,1.);
	ALBEDO += vec3(.56)*ring;
	ALPHA = clamp(ring+glyph*.85+.32*(1.-r),0.,1.)*(1.-smoothstep(.60,1.,age))*(1.-smoothstep(radius,radius+.06,r));
}
