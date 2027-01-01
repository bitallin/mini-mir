shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

// Procedural encounter sigils. One screen-facing unit quad carries the whole
// floor ritual so all five bosses stay draw-call cheap on mobile GPUs.
uniform vec4 tint : source_color = vec4(0.24, 0.92, 0.80, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.95, 0.78, 1.0);
uniform float time = 0.0;
uniform float reveal = 1.0;
uniform float energy = 1.0;
uniform float spin = 0.28;
uniform float fracture = 0.0;
uniform int motif = 0;
uniform int mode = 0;

float stroke(float distance_to_line, float width) {
	return 1.0 - smoothstep(width, width + 0.018, distance_to_line);
}

float ring(float radius, float target, float width) {
	return stroke(abs(radius - target), width);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;
	float radius = length(p);
	float angle = atan(p.y, p.x) + time * spin;
	float wave = 0.82 + 0.18 * sin(time * 2.6 - radius * 11.0);
	float figure = 0.0;
	float accents = 0.0;

	if (mode == 1) {
		// Relic reveal: a split crown of rising rays around a gold double-diamond.
		float diamond = abs(p.x) + abs(p.y * 0.86);
		figure += ring(diamond, 0.34, 0.018) * 0.86;
		figure += ring(diamond, 0.62, 0.012) * 0.52;
		float rays = pow(max(0.0, cos(angle * 8.0)), 26.0);
		figure += rays * smoothstep(0.37, 0.48, radius) * (1.0 - smoothstep(0.82, 0.98, radius));
		accents += ring(radius, 0.78 + 0.025 * sin(time * 3.2), 0.014);
		accents += pow(max(0.0, cos(angle * 4.0 + 0.8)), 42.0) * smoothstep(0.54, 0.65, radius);
	} else {
		if (motif == 0) {
			// Watch-Legion reliquary: cathedral compass and suspended crescent.
			figure += ring(radius, 0.78, 0.026) + ring(radius, 0.65, 0.012);
			float spoke = pow(abs(cos(angle * 6.0)), 34.0);
			figure += spoke * smoothstep(0.24, 0.32, radius) * (1.0 - smoothstep(0.65, 0.74, radius));
			float cross_bar = stroke(abs(p.x), 0.024) * (1.0 - smoothstep(0.12, 0.17, abs(p.y)));
			figure += cross_bar * 0.72;
			accents += ring(radius, 0.88, 0.012) * (0.35 + 0.65 * step(0.0, sin(angle * 12.0)));
		} else if (motif == 1) {
			// Miasma maw: swollen lobes, spores and hooked thorn rings.
			float lobes = 0.66 + 0.055 * cos(angle * 6.0);
			figure += ring(radius, lobes, 0.025) + ring(radius, 0.39, 0.018);
			float hooks = pow(abs(sin(angle * 6.0)), 18.0);
			accents += hooks * smoothstep(0.42, 0.5, radius) * (1.0 - smoothstep(0.72, 0.8, radius));
			float dots = pow(max(0.0, cos(angle * 12.0)), 90.0);
			accents += dots * ring(radius, 0.82 + 0.035 * sin(angle * 3.0), 0.035) * 1.5;
			figure += stroke(abs(fract(radius * 7.0 - time * 0.18) - 0.5), 0.05) * 0.16
				* smoothstep(0.25, 0.4, radius) * (1.0 - smoothstep(0.8, 0.94, radius));
		} else if (motif == 2) {
			// Cinder foundry: toothed gear, heat seams and broken anvil cross.
			float teeth = 0.72 + 0.075 * step(0.42, fract(angle * 16.0 / 6.2831853));
			figure += ring(radius, teeth, 0.028) + ring(radius, 0.46, 0.026);
			float spoke = pow(abs(cos(angle * 4.0)), 44.0);
			figure += spoke * smoothstep(0.18, 0.29, radius) * (1.0 - smoothstep(0.68, 0.78, radius));
			accents += pow(max(0.0, cos(angle * 8.0 + 0.39)), 32.0)
				* smoothstep(0.48, 0.53, radius) * (1.0 - smoothstep(0.68, 0.76, radius));
			float heat = sin(angle * 8.0 + sin(radius * 14.0) * 0.6);
			accents += smoothstep(0.88, 0.99, heat) * smoothstep(0.22, 0.35, radius)
				* (1.0 - smoothstep(0.52, 0.68, radius)) * 0.72;
		} else if (motif == 3) {
			// Frostcrow keep: paired feather vanes circling a diamond talon.
			float feather = pow(abs(sin(angle * 5.0)), 10.0);
			float vane = 0.51 + 0.25 * feather;
			figure += ring(radius, 0.77, 0.02);
			figure += stroke(abs(radius - vane), 0.025) * (0.45 + 0.55 * feather);
			float quills = pow(abs(cos(angle * 5.0)), 40.0);
			figure += quills * smoothstep(0.25, 0.36, radius) * (1.0 - smoothstep(0.72, 0.84, radius));
			accents += ring(radius, 0.89, 0.012) * (0.45 + 0.55 * step(0.0, sin(angle * 20.0)));
		} else {
			// Eclipse mausoleum: broken lunar orbit and eight-star compass.
			float gap = smoothstep(0.25, 0.52, abs(sin(angle * 0.5 + 0.25)));
			figure += ring(radius, 0.78, 0.028) * gap;
			figure += ring(radius, 0.66, 0.012) * (1.0 - gap * 0.45);
			float star = pow(abs(cos(angle * 4.0)), 24.0);
			figure += star * smoothstep(0.2, 0.3, radius) * (1.0 - smoothstep(0.64, 0.76, radius));
			accents += ring(radius, 0.9, 0.013) * (0.4 + 0.6 * step(0.0, sin(angle * 8.0)));
			accents += ring(radius, 0.35, 0.02) * (0.65 + 0.35 * sin(time * 2.1));
		}
	}

	float couronne = smoothstep(0.15, 0.34, radius) * (1.0 - smoothstep(0.72, 0.9, radius));
	figure = clamp(figure, 0.0, 1.8);
	accents = clamp(accents, 0.0, 1.7);
	float reveal_edge = 1.0 - smoothstep(max(0.0, reveal - 0.035), reveal + 0.012, radius);
	float broken_mask = 1.0;
	if (fracture > 0.001) {
		// Phase-two fractures widen with age while preserving the outer silhouette.
		float crack = abs(sin(angle * 11.0 + sin(radius * 17.0) * 1.3));
		broken_mask = mix(1.0, smoothstep(fracture - 0.08, fracture + 0.08, crack), fracture);
	}
	float rim_flash = ring(radius, reveal * 0.94, 0.018) * (1.0 - smoothstep(0.92, 1.0, reveal)) * 1.3;
	float glow = (figure * 0.78 + accents * 0.52 + rim_flash) * wave * reveal_edge * broken_mask;
	float core = clamp(figure * 0.8 + ring(radius, 0.92, 0.01) * (1.0 - reveal) * 0.0, 0.0, 1.0);
	ALBEDO = mix(tint.rgb, hot.rgb, core * 0.74 + couronne * 0.08);
	ALPHA = clamp(glow * energy, 0.0, 1.0);
}
