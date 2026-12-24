shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

// Procedural ground effects for warrior skills. Every quad is aligned so local
// +Y is the aim direction; VERTEX coordinates are converted to metres using the
// node's world scale, keeping visuals tied to the authoritative hit geometry.
// mode: 0 arc, 1 line, 2 burst, 3 aura
uniform int mode = 0;
uniform int style = 0;
uniform float age = 0.0;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform vec4 tint_a : source_color = vec4(1.0, 0.62, 0.24, 1.0);
uniform vec4 tint_b : source_color = vec4(1.0, 0.93, 0.72, 1.0);
uniform vec4 accent : source_color = vec4(1.0, 0.36, 0.14, 1.0);
uniform float range_m = 2.4;
uniform float half_angle = 1.3;
uniform float length_m = 3.2;
uniform float width_m = 0.9;
uniform float inner_ratio = 0.28;
uniform float radius_m = 1.8;
uniform float intensity = 1.0;
uniform float low_quality = 0.0;

varying vec2 local_m;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise21(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	local_m = VERTEX.xy * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
}

void fragment() {
	vec2 p = local_m;
	float r = length(p);
	float ang = atan(p.x, p.y);
	vec3 col = vec3(0.0);
	float t = clamp(age, 0.0, 1.0);
	bool simple = low_quality > 0.5;

	if (mode == 0) {
		// Sweeping arcs: flame wheel, half moon, shadow moon or a basic slash.
		float a_abs = abs(ang);
		float expand = smoothstep(0.0, 0.42, t);
		float outer = range_m * mix(0.72, 1.0, expand);
		float inner = outer - range_m * mix(0.55, 0.30, t);
		if (style == 2) {
			inner = outer - range_m * 0.38;
		}
		inner = max(inner, range_m * 0.10);
		float band = smoothstep(inner, inner + range_m * 0.10, r) * (1.0 - smoothstep(outer - range_m * 0.07, outer + 0.015, r));
		float hot = smoothstep(outer - range_m * 0.18, outer - 0.05, r) * band;
		float sweep_mask = 1.0 - smoothstep(half_angle - 0.05, half_angle + 0.05, a_abs);
		float streak = 1.0 - smoothstep(0.0, 0.035, abs(r - mix(inner, outer, 0.58)));
		float fade = pow(1.0 - t, 1.35) * mix(0.55, 1.0, smoothstep(0.0, 0.12, t));
		if (style == 1) {
			float flicker = noise21(vec2(ang * 5.0 + seed, time * 4.0));
			float tongue = noise21(vec2(ang * 13.0 - seed, time * 7.0));
			outer *= 0.86 + 0.22 * flicker;
			float w_band = smoothstep(inner, inner + range_m * 0.14, r) * (1.0 - smoothstep(outer - range_m * 0.06, outer + 0.02, r));
			float core = smoothstep(inner + range_m * 0.12, outer - range_m * 0.05, r) * w_band;
			col = mix(accent.rgb, tint_a.rgb, w_band) * w_band * 0.8;
			col += mix(tint_a.rgb, tint_b.rgb, core) * core * (0.85 + 0.45 * tongue);
			col += tint_b.rgb * pow(tongue, 3.0) * w_band * 0.55;
			col *= sweep_mask * fade * 1.25;
		} else if (style == 2) {
			// 半月弯刀: broad azure crescent with a deep body, bright rim and echo.
			float rim = 1.0 - smoothstep(0.0, range_m * 0.11, abs(r - outer + range_m * 0.085));
			float echo = 1.0 - smoothstep(0.0, range_m * 0.065, abs(r - outer * 0.68));
			float flow = simple ? 0.7 : 0.58 + 0.42 * noise21(vec2(ang * 11.0, t * 2.0 + seed));
			float body = band * (0.82 + 0.18 * flow);
			col = mix(accent.rgb, tint_a.rgb, smoothstep(0.0, 0.55, body)) * body * 0.95;
			col += mix(tint_a.rgb, tint_b.rgb, hot) * (band * 0.55 + hot * 0.85);
			col += tint_b.rgb * rim * 1.7 + tint_a.rgb * echo * 0.65;
			col *= sweep_mask * fade * 1.08;
		} else if (style == 3) {
			// 月弧斩: narrow shadow slash with violet edge and trailing echo.
			float rim = 1.0 - smoothstep(0.0, range_m * 0.08, abs(r - outer + range_m * 0.06));
			float echo = 1.0 - smoothstep(0.0, range_m * 0.05, abs(r - outer * 0.62));
			float ghost = 0.6 + 0.4 * noise21(vec2(ang * 9.0, t * 3.0 + seed));
			col = mix(accent.rgb, tint_a.rgb, band) * band * 0.8 * ghost;
			col += tint_b.rgb * (hot * 0.9 + rim * 1.2) + tint_a.rgb * echo * 0.45;
			col *= sweep_mask * fade;
		} else {
			float g = simple ? 0.6 : noise21(vec2(ang * 8.0 + seed, t * 3.0));
			col = mix(accent.rgb, tint_a.rgb, band) * band * (0.75 + 0.35 * g);
			col += tint_b.rgb * (hot + streak * 0.35) * 0.95;
			col *= sweep_mask * fade;
		}
	} else if (mode == 1) {
		// Straight lanes: local +Y is forward, v_m.y spans -length/2..+length/2.
		float along = clamp(p.y / max(length_m, 0.001) + 0.5, 0.0, 1.0);
		float lat = p.x;
		if (style == 0) {
			// 刺杀剑术: fast silver thrust with a bright tip and thin sheath.
			float reach = mix(0.25, 1.0, smoothstep(0.0, 0.30, t));
			float mask_along = smoothstep(0.0, 0.04, along) * (1.0 - smoothstep(reach - 0.03, reach + 0.02, along));
			float core = exp(-pow(abs(lat) / (width_m * 0.18), 2.0));
			float sheath = exp(-pow(abs(lat) / (width_m * 0.62), 2.0)) * 0.42;
			float tip = exp(-pow((along - reach) * length_m / 0.34, 2.0)) * (1.0 - smoothstep(0.45, 0.95, t));
			float speed_line = simple ? 0.0 : noise21(vec2(along * 26.0 - t * 34.0, lat * 3.5)) * 0.35 * (1.0 - smoothstep(0.0, width_m, abs(lat)));
			float fade = pow(1.0 - t, 1.35);
			col = mix(tint_a.rgb, tint_b.rgb, core) * (core * 1.25 + sheath + tip * 1.5 + speed_line);
			col *= mask_along * fade;
		} else if (style == 1) {
			// 开天斩: heavy jagged gold-white cleave beam.
			float trail_front = mix(0.12, 1.03, smoothstep(0.0, 0.24, t));
			float mask_along = smoothstep(-0.01, 0.04, along) * (1.0 - smoothstep(trail_front - 0.02, trail_front + 0.04, along));
			float jag = (noise21(vec2(along * 17.0 + seed, floor(time * 30.0))) - 0.5) * 0.55;
			float jag2 = (noise21(vec2(along * 43.0, 2.0 + seed)) - 0.5) * 0.30;
			float w_eff = max(0.05, width_m * (0.86 + jag + jag2));
			float core = exp(-pow(abs(lat) / (w_eff * 0.22), 2.0));
			float body = 1.0 - smoothstep(w_eff * 0.20, w_eff, abs(lat));
			float crack = simple ? 0.0 : pow(noise21(vec2(along * 64.0 + seed, lat * 10.0)), 4.0) * 0.8;
			float fade = pow(1.0 - t, 0.9);
			col = mix(tint_a.rgb, tint_b.rgb, smoothstep(0.35, 0.95, core)) * (core * 1.5 + body * 0.58 + crack * 0.45);
			col *= mask_along * fade * 1.2;
		} else if (style == 2) {
			// 逐日剑法: rolling flame wave that surges down the lane.
			float wave_front = mix(0.10, 1.04, smoothstep(0.0, 0.30, t));
			float wave_tail = max(0.0, wave_front - 0.46);
			float envelope = smoothstep(wave_tail, wave_tail + 0.12, along) * (1.0 - smoothstep(wave_front - 0.02, wave_front + 0.03, along));
			float turbulence = noise21(vec2(along * 9.0 - t * 5.0 + seed, lat * 2.4 + time * 3.0));
			float flame = noise21(vec2(along * 23.0 - t * 8.0, lat * 5.0 - time * 4.0));
			float w_eff = width_m * (0.62 + 0.50 * turbulence);
			float body = 1.0 - smoothstep(w_eff * 0.12, w_eff, abs(lat));
			float crest = smoothstep(wave_front - 0.10, wave_front, along) * (1.0 - smoothstep(wave_front, wave_front + 0.03, along));
			float core = exp(-pow(abs(lat) / (w_eff * 0.30), 2.0));
			float fade = mix(1.0, 0.30, smoothstep(0.62, 1.0, t)) * smoothstep(0.0, 0.05, t);
			col = mix(accent.rgb, tint_a.rgb, body) * body * 0.72;
			col += mix(tint_a.rgb, tint_b.rgb, 0.72 + flame * 0.28) * (core * 1.25 + crest * 1.65) * (simple ? 1.0 : 1.15);
			col *= envelope * fade;
		} else {
			// 野蛮冲撞: low rush lane with dark dust body, bright chevrons and streaks.
			float fade = pow(1.0 - t, 1.05);
			float streaks = simple ? 0.4 : pow(noise21(vec2(lat * 4.0 + seed, along * 5.5 - t * 9.0)), 2.4);
			float chev = pow(max(0.0, sin(along * 15.0 - t * 34.0) * 0.5 + 0.5), 5.0);
			float lane = 1.0 - smoothstep(width_m * 0.10, width_m, abs(lat));
			float rail = exp(-pow(abs(abs(lat) - width_m * 0.78) / (width_m * 0.09), 2.0));
			col = mix(accent.rgb, tint_a.rgb, 0.25 + 0.5 * streaks) * (lane * 0.95 + streaks * 0.55);
			col += tint_b.rgb * (lane * chev * 1.35 + rail * 0.55);
			col *= fade * smoothstep(0.0, 0.06, along) * (1.0 - smoothstep(0.96, 1.0, along));
		}
	} else if (mode == 2) {
		// Expanding ground bursts: fire detonation, impact shock or ward pulse.
		float wave_r = radius_m * mix(0.14, 1.0, 1.0 - pow(1.0 - t, 2.2));
		float ring_w = radius_m * (style == 1 ? 0.12 : 0.20) * (1.0 - 0.45 * t);
		float ring = 1.0 - smoothstep(ring_w, ring_w * 1.9 + 0.02, abs(r - wave_r));
		float core = (1.0 - smoothstep(0.0, wave_r * 0.92, r)) * (1.0 - smoothstep(0.22, 0.82, t));
		float noise_fire = simple ? 0.5 : noise21(vec2(ang * 5.0 + seed, r * 3.0 - time * 4.0));
		float ray_count = style == 1 ? 8.0 : 13.0;
		float rays = pow(max(0.0, sin(ang * ray_count + seed)), 6.0) * (1.0 - smoothstep(0.0, wave_r, r)) * (1.0 - smoothstep(0.35, 0.95, t));
		float pulse = 0.92 + 0.16 * sin(time * 22.0 + seed);
		if (style == 0) {
			vec3 body = mix(accent.rgb, tint_a.rgb, clamp(ring * 0.9 + core * 0.55, 0.0, 1.0));
			col = body * (ring * 1.55 + core * (0.55 + noise_fire * 0.55) + rays * 1.05) * pulse;
			col += tint_b.rgb * ring * ring * 0.45;
		} else {
			col = mix(tint_a.rgb, tint_b.rgb, ring) * (ring * 1.4 + rays * 0.6 + core * 0.24) * pulse;
		}
		col *= pow(1.0 - t, 1.05);
	} else {
		// Persistent aura ring under the actor (fire blade / battle trance).
		float edge = radius_m;
		float ring = 1.0 - smoothstep(0.04, 0.09, abs(r - edge));
		float spin = ang + time * (style == 0 ? 1.6 : -1.25);
		float ticks = pow(max(0.0, sin(spin * 6.0 + seed)), 8.0) * smoothstep(edge * 0.52, edge * 0.96, r) * (1.0 - smoothstep(edge * 0.96, edge, r));
		float glow = (1.0 - smoothstep(0.0, edge, r)) * 0.14 * (0.7 + 0.3 * sin(time * 3.0 + seed));
		float flicker = style == 0 ? (0.72 + 0.28 * noise21(vec2(spin * 2.0, time * 5.0))) : 1.0;
		col = mix(tint_a.rgb, tint_b.rgb, ring) * (ring * 1.2 + ticks * 0.85 + glow * 2.0) * flicker * intensity;
	}

	// Normal alpha blending keeps saturated hues readable on the bright sand
	// and stone of the game world, where pure additive washes out to white.
	// Brightness drives opacity so hot cores stay opaque while bodies tint.
	vec3 rgb = max(col * intensity, vec3(0.0));
	float peak = max(rgb.r, max(rgb.g, rgb.b));
	if (peak < 0.002) {
		ALBEDO = vec3(0.0);
		ALPHA = 0.0;
	} else {
		ALBEDO = rgb / peak;
		ALPHA = clamp(1.0 - exp(-peak * 1.55), 0.0, 0.94);
	}
}
