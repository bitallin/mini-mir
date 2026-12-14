shader_type spatial;

uniform vec4 earth : source_color;
uniform vec4 verge : source_color;
varying vec2 terrain;

float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.1030,.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 uv) {
	vec2 cell = floor(uv);
	vec2 t = smoothstep(vec2(0.), vec2(1.), fract(uv));
	return mix(mix(hash(cell),hash(cell+vec2(1.,0.)), t.x),
		mix(hash(cell+vec2(0.,1.)),hash(cell+vec2(1.)),t.x), t.y);
}

void vertex() {
	terrain = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
}

void fragment() {
	float dirt = noise(terrain*2.)*.52 + noise(terrain*7.)*.31 + noise(terrain*24.)*.17;
	float bank = smoothstep(.04,.95,COLOR.r + (dirt-.5)*1.32);
	vec3 soil = mix(earth.rgb, verge.rgb, bank);
	float wet = smoothstep(.45,.74,noise(terrain*.93)+.19*dirt);
	float fleck = hash(floor(terrain*68.));
	ALBEDO = soil * (.58+.71*dirt+.065*fleck) * (1.-.21*wet);
	ROUGHNESS = .94-.44*wet;
}
