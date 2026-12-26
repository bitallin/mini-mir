shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D stone : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 palette : source_color = vec3(0.62,0.64,0.67);
uniform vec2 origin;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float stroke(float distance_to_line, float width) {
	return 1.0-smoothstep(width, width+0.024, abs(distance_to_line));
}

void fragment() {
	vec2 p = world.xz - origin;
	float r = length(p);
	vec2 uv = world.xz / 6.8;
	vec3 rock = texture(stone, uv).rgb;
	float patina = texture(stone, uv.yx * 0.33 + 0.12).g;
	float wear = smoothstep(0.018, 0.18, patina);
	// Worn brass inlay around the arena. The centre stays quiet for telegraphs.
	float angle = atan(p.y,p.x);
	float notch = abs(sin(12.0*angle));
	float edge = max(stroke(r-5.25,0.025),stroke(r-4.67,0.025));
	float diamonds = stroke(abs(r-4.96) + 0.255*notch - 0.24,0.012);
	float compass = stroke(r-3.9,0.013) * smoothstep(0.45,0.8,abs(cos(4.0*angle)));
	float metal = max(max(edge,diamonds),compass) * smoothstep(0.025,0.12,rock.g);
	float shadow = 1.0 - 0.44*smoothstep(3.4,10.0,r) - stroke(r-4.97,0.32)*0.31;
	vec3 paving = rock * mix(vec3(0.39,0.58,0.84),vec3(0.77,0.88,1.04),wear)
		* mix(vec3(1.0),palette*2.0,0.17);
	ALBEDO = mix(paving*shadow,vec3(0.27,0.16,0.065),metal*0.72);
	ROUGHNESS = mix(0.91,0.57,wear) - metal*0.18;
}
