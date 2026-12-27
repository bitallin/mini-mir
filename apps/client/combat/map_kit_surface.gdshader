// 烬月大陆地图套件 · 通用表面（铺装/道路世界 XZ 平铺，墙石/岩/木/瓦三向投影）
// projection 0 = 地表平铺（可带地纹），projection 1 = 三向投影（参与遮挡剖切）。
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://combat/map_kit_common.gdshaderinc"

uniform sampler2D albedo_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D arm_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 tint = vec3(1.0);
uniform float brightness = 1.0;
uniform float saturation = 1.0;
uniform float contrast = 1.0;
uniform float tile_m = 4.0;
uniform float normal_strength = 0.7;
uniform int projection = 0;
uniform float macro_strength = 0.12;
uniform float roughness_scale = 1.0;
uniform float roughness_min = 0.58;
uniform float ao_strength = 1.0;
uniform float metallic_scale = 0.0;
uniform int inlay_mode = 0;
uniform vec2 inlay_center = vec2(0.0);
uniform vec3 inlay_color = vec3(1.0);
uniform float inlay_opacity = 0.0;
uniform float inlay_emit = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 albedo;
	vec3 arm;
	if (projection == 0) {
		vec2 uv = wpos.xz / tile_m;
		albedo = kit_decode(texture(albedo_tex, uv).rgb);
		vec3 nm = texture(normal_tex, uv).xyz * 2.0 - 1.0;
		arm = texture(arm_tex, uv).rgb;
		vec3 wn = kit_ground_normal(nm, normal_strength);
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	} else {
		vec3 n = normalize(wnrm);
		vec3 w = pow(abs(n), vec3(5.0));
		w = w / max(w.x + w.y + w.z, 0.0001);
		vec2 px = wpos.zy / tile_m;
		vec2 py = wpos.xz / tile_m;
		vec2 pz = wpos.xy / tile_m;
		albedo = kit_decode(texture(albedo_tex, px).rgb) * w.x
			+ kit_decode(texture(albedo_tex, py).rgb) * w.y
			+ kit_decode(texture(albedo_tex, pz).rgb) * w.z;
		arm = texture(arm_tex, px).rgb * w.x + texture(arm_tex, py).rgb * w.y + texture(arm_tex, pz).rgb * w.z;
	}
	float rnd = texture(albedo_tex, wpos.xz * 0.021 + vec2(0.37, 0.71)).g
		* 0.6 + texture(albedo_tex, wpos.xz.yx * 0.013 + vec2(0.19, 0.43)).g * 0.4;
	albedo *= 1.0 + (rnd - 0.5) * 2.0 * macro_strength;
	albedo = kit_grade(albedo, saturation, contrast) * tint * brightness;
	float inlay_mask = 0.0;
	if (inlay_mode > 0 && projection == 0) {
		vec2 p = wpos.xz - inlay_center;
		float wear = smoothstep(0.015, 0.17, texture(albedo_tex, p / (tile_m * 0.29) + vec2(0.13, 0.57)).g);
		inlay_mask = kit_inlay(inlay_mode, p) * mix(0.45, 1.0, wear) * inlay_opacity;
		albedo = mix(albedo, inlay_color, clamp(inlay_mask, 0.0, 1.0));
	}
	ALBEDO = albedo;
	ROUGHNESS = clamp(arm.g * roughness_scale, roughness_min, 1.0);
	METALLIC = clamp(arm.b * metallic_scale, 0.0, 1.0);
	AO = mix(1.0, arm.r, ao_strength);
	EMISSION = inlay_color * inlay_mask * inlay_emit;
	if (projection == 1 && cutout_strength > 0.001) {
		float cut = kit_cutaway(wpos);
		if (cut > kit_bayer4(FRAGCOORD.xy)) {
			discard;
		}
	}
}
