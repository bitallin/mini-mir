// 烬月大陆地图套件 · 共用函数（地表与结构着色器）
// 世界空间量单位均为米；运行时 JPG 贴图按 sRGB 字节读取后在这里手动转线性。

uniform vec2 focus_xz = vec2(0.0, 0.0);
uniform vec2 camera_dir_xz = vec2(0.0, 1.0);
uniform float hero_height_m = 1.86;
uniform float camera_tan = 1.4826;
uniform float cutout_radius_m = 1.8;
uniform float cutout_cone = 0.14;
uniform float cutout_reach_m = 12.0;
uniform float cutout_strength = 0.0;

vec3 kit_decode(vec3 srgb) {
	return pow(max(srgb, vec3(0.0)), vec3(2.2));
}

vec3 kit_grade(vec3 c, float saturation, float contrast) {
	float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(vec3(luma), c, saturation);
	c = (c - vec3(0.18)) * contrast + vec3(0.18);
	return max(c, vec3(0.0));
}

// XZ 地面投影的切线法线转世界空间法线：x 沿世界 X，y 沿世界 -Z。
vec3 kit_ground_normal(vec3 nm, float strength) {
	return normalize(vec3(nm.x * strength, max(nm.z, 0.05), -nm.y * strength));
}

float kit_line(float d, float half_width) {
	return 1.0 - smoothstep(half_width, half_width * 1.7 + 0.004, abs(d));
}

float kit_ring(float r, float radius, float half_width) {
	return kit_line(r - radius, half_width);
}

float kit_gap(float angle, float center, float half_width) {
	float d = abs(mod(angle - center + PI, TAU) - PI);
	return smoothstep(half_width, half_width * 1.4, d);
}

float kit_spoke(float angle, float period, float half_width, float r, float r0, float r1) {
	float cell = mod(angle + period * 0.5, period) - period * 0.5;
	float arc = abs(cell) * max(r, 0.01);
	float spoke = 1.0 - smoothstep(half_width, half_width * 1.7 + 0.003, arc);
	return spoke * smoothstep(r0 - 0.015, r0 + 0.015, r) * (1.0 - smoothstep(r1 - 0.015, r1 + 0.015, r));
}

// 地纹：0 无 · 1 缺月双环 · 2 烬日轮 · 3 残月
float kit_inlay(int mode, vec2 p) {
	float r = length(p);
	float a = atan(p.y, p.x);
	float m = 0.0;
	if (mode == 1) {
		float ring = max(kit_ring(r, 5.10, 0.032), kit_ring(r, 4.56, 0.024));
		float open = kit_gap(a, 0.66, 0.24);
		m = max(m, ring * mix(0.30, 1.0, open));
		m = max(m, kit_spoke(a, TAU / 12.0, 0.024, r, 4.62, 5.04) * open);
		float node = (1.0 - smoothstep(0.07, 0.11, abs(r - 5.10))) * kit_spoke(a, TAU / 4.0, 0.09, r, 5.0, 5.2);
		m = max(m, node * open);
	} else if (mode == 2) {
		m = max(m, kit_ring(r, 4.55, 0.042));
		m = max(m, kit_ring(r, 5.46, 0.028));
		m = max(m, kit_spoke(a, TAU / 24.0, 0.032, r, 4.64, 5.36));
		m = max(m, kit_ring(r, 3.05, 0.024) * 0.65);
		m = max(m, kit_spoke(a, TAU / 8.0, 0.050, r, 3.05, 4.48) * 0.55);
	} else if (mode == 3) {
		float band = kit_ring(r, 4.88, 0.085);
		float carve = smoothstep(-0.10, 0.10, length(p - vec2(0.85, 0.78)) - 4.88);
		m = max(m, band * carve);
		m = max(m, kit_ring(r, 5.62, 0.022) * 0.8);
		m = max(m, kit_spoke(a, TAU / 6.0, 0.034, r, 5.64, 6.02) * 0.75);
	}
	return m;
}

float kit_bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

float kit_bayer4(vec2 a) {
	return kit_bayer2(0.5 * a) * 0.25 + kit_bayer2(a);
}

// 与 map_cutaway.gdshader 相同的主角视线走廊剖切，返回 0..1 的剔除权重。
float kit_cutaway(vec3 world_pos) {
	vec2 dir = normalize(camera_dir_xz + vec2(1e-5, 0.0));
	vec2 rel = world_pos.xz - focus_xz;
	float along = dot(rel, dir);
	float lateral = abs(dot(rel, vec2(-dir.y, dir.x)));
	float radius = cutout_radius_m + max(along, 0.0) * cutout_cone;
	float corridor = smoothstep(-0.25, 0.2, along)
		* (1.0 - smoothstep(cutout_reach_m * 0.86, cutout_reach_m, along));
	corridor *= 1.0 - smoothstep(radius * 0.72, radius, lateral);
	float ray_base = max(along, 0.0) * camera_tan;
	float lower = ray_base - 0.24;
	float upper = ray_base + hero_height_m + 0.24;
	float blocks = smoothstep(lower - 0.04, lower + 0.22, world_pos.y)
		* (1.0 - smoothstep(upper - 0.22, upper + 0.04, world_pos.y));
	return clamp(corridor * blocks * cutout_strength, 0.0, 1.0);
}
