#include "res://combat/map_kit_common.gdshaderinc"

uniform sampler2D earth_albedo : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D earth_normal : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D earth_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 earth_tint = vec3(1.0);
uniform float earth_brightness = 1.0;
uniform float earth_tile = 6.0;
uniform float earth_normal_strength = 0.8;
uniform float earth_saturation = 0.8;
uniform float earth_contrast = 1.0;

uniform sampler2D road_albedo : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D road_normal : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D road_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 road_tint = vec3(1.0);
uniform float road_brightness = 1.0;
uniform float road_tile = 3.6;
uniform float road_normal_strength = 0.9;
uniform float road_saturation = 0.8;
uniform float road_contrast = 1.0;

uniform sampler2D paving_albedo : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D paving_normal : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D paving_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 paving_tint = vec3(1.0);
uniform float paving_brightness = 1.0;
uniform float paving_tile = 4.6;
uniform float paving_normal_strength = 0.8;
uniform float paving_saturation = 0.8;
uniform float paving_contrast = 1.0;

uniform float lantern_gain = 0.0;
uniform vec3 lantern_color = vec3(1.0, 0.39, 0.075);
uniform float macro_strength = 0.12;
uniform float roughness_min = 0.6;

varying vec3 wpos;
varying vec4 vcol;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vcol = COLOR;
}

void fragment() {
	vec2 ep = wpos.xz / earth_tile;
	vec3 ea = kit_decode(texture(earth_albedo, ep).rgb);
	vec3 en = texture(earth_normal, ep).xyz * 2.0 - 1.0;
	vec3 er = texture(earth_arm, ep).rgb;

	vec2 rp = wpos.xz / road_tile;
	vec3 ra = kit_decode(texture(road_albedo, rp).rgb);
	vec3 rn = texture(road_normal, rp).xyz * 2.0 - 1.0;
	vec3 rr = texture(road_arm, rp).rgb;

	vec2 pp = wpos.xz / paving_tile;
	vec3 pa = kit_decode(texture(paving_albedo, pp).rgb);
	vec3 pn = texture(paving_normal, pp).xyz * 2.0 - 1.0;
	vec3 pr = texture(paving_arm, pp).rgb;

	float jitter = texture(earth_arm, wpos.xz * 0.061 + vec2(0.21, 0.63)).r - 0.5;
	float road_w = smoothstep(0.08, 0.62, vcol.r + jitter * 0.32);
	float pave_w = smoothstep(0.5, 0.95, vcol.b + jitter * 0.1);

	vec3 albedo = kit_grade(ea, earth_saturation, earth_contrast) * earth_tint * earth_brightness;
	vec3 arm = er;
	vec3 nm = en * earth_normal_strength / max(earth_tile, 0.1) * 8.0;

	vec3 rc = kit_grade(ra, road_saturation, road_contrast) * road_tint * road_brightness;
	albedo = mix(albedo, rc, road_w);
	arm = mix(arm, rr, road_w);
	nm = mix(nm, rn * road_normal_strength / max(road_tile, 0.1) * 8.0, road_w);

	vec3 pc = kit_grade(pa, paving_saturation, paving_contrast) * paving_tint * paving_brightness;
	albedo = mix(albedo, pc, pave_w);
	arm = mix(arm, pr, pave_w);
	nm = mix(nm, pn * paving_normal_strength / max(paving_tile, 0.1) * 8.0, pave_w);

	float rnd = texture(earth_arm, wpos.xz * 0.043 + vec2(0.37, 0.71)).r;
	albedo *= 1.0 + (rnd - 0.5) * 2.0 * macro_strength;

	vec3 wn = normalize(vec3(nm.x, 1.0, -nm.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ROUGHNESS = clamp(arm.g, roughness_min, 1.0);
#ifdef EVERNIGHT
	#include "res://combat/evernight_surface.gdshaderinc"
#else
	// Dungeon kits (military crypt, bone chasm, cinder forge, eclipse mausoleum) bake light pools into the unused green vertex channel.
	EMISSION = lantern_color * (0.04 + albedo.r) * vcol.g * lantern_gain;
#endif
	ALBEDO = albedo;
	METALLIC = 0.0;
	AO = arm.r;
}
