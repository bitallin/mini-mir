shader_type spatial;
render_mode diffuse_burley, specular_disabled;

// Local occluder cutaway for the map meshes that sit between the fixed
// gameplay camera and the hero. The map GLB is merged per palette material, so
// cutaway is done in world space: any tall fragment above the hero-to-camera
// sight line inside a tapered corridor is removed with a stable screen-space
// Bayer dither. Ground, cloth, water and emissive surfaces stay untouched.

uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float roughness = 0.86;
uniform vec2 focus_xz = vec2(0.0, 0.0);
uniform vec2 camera_dir_xz = vec2(0.0, 1.0);
uniform float hero_height_m = 0.9;
uniform float camera_tan = 1.4826;
uniform float cutout_radius_m = 1.8;
uniform float cutout_cone = 0.14;
uniform float cutout_reach_m = 12.0;
uniform float cutout_strength = 1.0;

varying vec3 world_pos;

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

float bayer4(vec2 a) {
	return bayer2(0.5 * a) * 0.25 + bayer2(a);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = tint.rgb;
	ROUGHNESS = roughness;
	vec2 dir = normalize(camera_dir_xz + vec2(1e-5, 0.0));
	vec2 rel = world_pos.xz - focus_xz;
	float along = dot(rel, dir);
	float lateral = abs(dot(rel, vec2(-dir.y, dir.x)));
	float radius = cutout_radius_m + max(along, 0.0) * cutout_cone;
	float corridor = smoothstep(-0.25, 0.2, along)
		* (1.0 - smoothstep(cutout_reach_m * 0.86, cutout_reach_m, along));
	corridor *= 1.0 - smoothstep(radius * 0.72, radius, lateral);
	// Keep only the strip of world space whose parallel view rays pass
	// through the hero silhouette (feet ray to head ray), plus a soft margin.
	float ray_base = max(along, 0.0) * camera_tan;
	float lower = ray_base - 0.24;
	float upper = ray_base + hero_height_m + 0.24;
	float blocks = smoothstep(lower - 0.04, lower + 0.22, world_pos.y)
		* (1.0 - smoothstep(upper - 0.22, upper + 0.04, world_pos.y));
	float cut = clamp(corridor * blocks * cutout_strength, 0.0, 1.0);
	if (cut > bayer4(FRAGCOORD.xy)) {
		discard;
	}
}
