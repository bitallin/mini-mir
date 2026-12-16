shader_type spatial;

// Shared painted material for characters, equipment and monsters.
// Vertex colour carries linear albedo; alpha marks metal cloth/metal kit.
uniform float plain_roughness = 0.76;
uniform float metal_roughness = 0.42;
uniform float metal_amount = 0.2;
uniform bool dye_enabled = false;
uniform vec4 dye_from_a = vec4(0.0);
uniform vec4 dye_from_b = vec4(0.0);
uniform vec4 dye_to_a = vec4(0.0);
uniform vec4 dye_to_b = vec4(0.0);

void fragment() {
	vec3 albedo = COLOR.rgb;
	if (dye_enabled) {
		if (distance(albedo, dye_from_a.rgb) < 0.002) {
			albedo = dye_to_a.rgb;
		}
		if (distance(albedo, dye_from_b.rgb) < 0.002) {
			albedo = dye_to_b.rgb;
		}
	}
	ALBEDO = albedo;
	float metal = COLOR.a;
	METALLIC = metal_amount * metal;
	ROUGHNESS = mix(plain_roughness, metal_roughness, metal);
}
