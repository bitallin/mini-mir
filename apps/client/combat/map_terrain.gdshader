shader_type canvas_item;
render_mode unshaded;

uniform bool rendered_city;
uniform bool dungeon;

float grain(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise_at(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grain(i), grain(i + vec2(1, 0)), f.x),
		mix(grain(i + vec2(0, 1)), grain(i + vec2(1)), f.x), f.y);
}

void fragment() {
	vec3 ink = vec3(0.039, 0.059, 0.082);
	vec2 edge = min(UV, 1.0 - UV);
	float fade = smoothstep(0.0, 0.075, min(edge.x, edge.y));
	vec3 art = COLOR.rgb;
	if (dungeon) {
		// Surface detail follows the map, never the screen or the player.
		vec2 p = UV / TEXTURE_PIXEL_SIZE;
		float dust = grain(floor(p * 2.0));
		float stone = noise_at(p * 0.22);
		float cloud = noise_at(p * 0.048);
		float ridge = noise_at(p * vec2(0.85, 0.12));
		vec2 d = TEXTURE_PIXEL_SIZE * (2.2 + 3.2 * stone);
		vec2 e = vec2(d.x, -d.y);
		float ground = (texture(TEXTURE, UV + d).r + texture(TEXTURE, UV - d).r
			+ texture(TEXTURE, UV + e).r + texture(TEXTURE, UV - e).r) * 0.25;
		float ledge = texture(TEXTURE, UV - vec2(0.0, 2.0 + 7.0 * ridge) * TEXTURE_PIXEL_SIZE).r;
		vec3 fog = vec3(0.018, 0.017, 0.024) + vec3(0.055, 0.051, 0.06) * cloud * stone;
		vec3 cliff = vec3(0.36, 0.30, 0.22) * (0.19 + 0.5 * ridge + 0.25 * dust);
		vec3 floor_color = vec3(0.78, 0.665, 0.485) * (0.72 + 0.11 * dust + 0.12 * stone + 0.16 * cloud);
		floor_color *= 1.0 - (1.0 - ground) * (0.95 + 0.32 * ridge);
		art = mix(fog + cliff * (0.73 * ledge + 0.4 * ground), floor_color, art.r);
		ink = vec3(0.025, 0.025, 0.035);
		fade = max(COLOR.r, fade);
	} else if (rendered_city) {
		art *= 0.88;
	} else {
		// Keep the survey colours and road network readable under a weathered wash.
		vec2 p = UV / TEXTURE_PIXEL_SIZE;
		float grain_value = grain(floor(p));
		float rock = noise_at(p * 0.13) * 0.6 + noise_at(p * 0.036) * 0.4;
		float light = dot(art, vec3(0.3, 0.55, 0.15));
		float ground = smoothstep(0.145, 0.28, light);
		vec2 offset = TEXTURE_PIXEL_SIZE * (3.0 + rock * 12.0);
		float slope = dot(texture(TEXTURE, UV + offset).rgb - texture(TEXTURE, UV - offset).rgb, vec3(0.333));
		vec3 stone = mix(art, vec3(1.27, 1.05, 0.74) * light, 0.64);
		stone *= 0.60 + rock * 0.37 + grain_value * 0.13;
		art = mix(ink * (0.52 + rock * 0.92), stone, ground) + slope * (0.12 + rock * 0.42);
	}
	COLOR = vec4(mix(ink, art, fade), 1.0);
}
