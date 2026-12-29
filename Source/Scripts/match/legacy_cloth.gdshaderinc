// The basis is the painted spine, normalized so shoulders sit at y = -0.44.
// Keep the same pattern on bent, flipped and stretched poses. Colours are
// supplied by LegacyGear.FABRICS. Only the parent cloth mask can accept dye.
float sewn_diamond(vec2 p, float radius) {
	return fabric_line(abs(p.x) + abs(p.y) - radius, 0.004);
}

float broken_cane(vec2 p) {
	vec2 h = vec2(p.x + 0.44 * p.y, p.y - 0.44 * p.x);
	float stick = fabric_line(h.x - 0.018 - 0.011 * step(0.0, h.y), 0.006)
			* step(-0.039, h.y) * step(h.y, 0.066) * step(0.011, abs(h.y + 0.41 * h.x));
	float hook = fabric_line(length(h + vec2(0.006, 0.039)) - 0.024, 0.006) * step(h.y, -0.037);
	return max(stick, hook);
}

vec3 legacy_cloth(vec2 p, float jacket) {
	float x = abs(p.x);
	float y = p.y;
	vec3 top = cloth_top;
	vec3 legs = cloth_legs;
	vec3 edge = cloth_edge;
	float lapel = x + 0.45 * (y + 0.213);
	float seam = cloth_back ? x - 0.18 : lapel;
	float facing = fabric_line(seam, 0.011) * jacket;
	float side = x - 0.216;
	float piping = fabric_line(side, 0.007);
	float detail = 0.0;
	float t = cloth_time;
	if (cloth_style == 11) {
		// Slayer. Crimson brocade, stepped epaulettes, hand-sewn facing
		// and the two halves of the snapped cane stamped on the skirt.
		vec3 crimson = vec3(0.81, 0.048, 0.16);
		float shoulder = y + 0.39 - 0.32 * x;
		float panel = smoothstep(0.105, 0.143, x) * (1.0 - smoothstep(0.0, 0.029, shoulder));
		top = mix(top, crimson * 0.64, panel);
		float stitches = fabric_line(seam - 0.034, 0.005) * step(0.36, fract(y * 33.0));
		float fold = fabric_line(shoulder - 0.043, 0.009) * smoothstep(0.115, 0.145, x);
		top = mix(top, crimson, max(stitches, max(fold, fabric_line(seam + 0.021, 0.009))));
		legs = mix(legs, crimson, piping * 0.67);
		detail = max(facing, fabric_line(shoulder, 0.008) * smoothstep(0.11, 0.14, x));
		detail += 0.9 * broken_cane(p - vec2(-0.127, -0.145));
		if (cloth_back) { detail += broken_cane((p + vec2(0.0, 0.257)) * 0.60); }
	} else if (cloth_style == 12) {
		// The two braid strands cross at the edge of each sleeve.
		float cord = 0.034 * sin(34.0 * y);
		top = mix(top, vec3(0.39, 0.034, 0.115), smoothstep(-0.019, 0.014, side));
		detail = max(facing, fabric_line(abs(side) - abs(cord), 0.007));
	} else if (cloth_style == 13) {
		float bar = y + 0.352 - 0.31 * x;
		top = mix(top, vec3(0.39, 0.19, 0.25), smoothstep(0.02, 0.04, -bar));
		detail = facing + fabric_line(abs(bar) - 0.022, 0.008) + 0.68 * piping;
		detail += sewn_diamond(vec2(side, fract((y + 0.06) * 6.0) / 6.0 - 0.083), 0.036);
	} else if (cloth_style == 14) {
		float wing = y + 0.22 + x * 0.54;
		top = mix(top, legs, 0.81 * smoothstep(0.12, 0.19, x) * (1.0 - smoothstep(0.0, 0.09, wing)));
		detail = facing + fabric_line(abs(wing) - 0.047, 0.011) * jacket + piping * 0.62;
	} else if (cloth_style == 15 || cloth_style == 16) {
		// A sunburst on ivory, or a necklace of pearls on lapis.
		float arc = length(vec2(p.x * 0.83, y + 0.48));
		if (cloth_style == 15) {
			float rays = pow(abs(cos(atan(y + 0.48, x + 0.0001) * 12.0)), 9.0);
			detail = 0.58 * rays * (1.0 - smoothstep(0.25, 0.47, arc)) + fabric_line(arc - 0.22, 0.009);
		} else {
			float a = atan(y + 0.48, x + 0.0001);
			detail = fabric_line(arc - 0.26, 0.003);
			detail += 1.0 - smoothstep(0.013, 0.023, length(vec2(arc - 0.26, sin(a * 17.0) * 0.04)));
			detail += sewn_diamond(vec2(x, y + 0.16), 0.044);
		}
		detail += facing + 0.68 * piping;
	} else if (cloth_style == 17) {
		float block = floor(y * 31.0);
		float shift = fract(sin(block * 23.0 + floor(t * 2.0)) * 73.69);
		float scan = smoothstep(0.84, 0.94, shift);
		float glitch = fabric_line(x - 0.14 - 0.092 * shift, 0.01 + 0.065 * scan);
		detail = glitch * (0.38 + 0.54 * shift) + 0.74 * facing;
		detail += 0.27 * scan * step(0.68, fract(p.x * 12.0 + shift));
	} else if (cloth_style == 18) {
		float shock = length(vec2(x - 0.18, y + 0.33));
		top *= 0.8 + 0.4 * smoothstep(0.03, 0.17, shock);
		detail = fabric_line(abs(shock - 0.142) - 0.041, 0.009) + 0.67 * facing;
		detail += 0.75 * fabric_line(x - 0.18 - 0.034 * abs(fract(y * 5.0) - 0.5), 0.008);
	} else if (cloth_style == 19 || cloth_style == 20) {
		detail = facing + piping * 0.61;
		if (cloth_style == 19) {
			detail += 0.66 * fabric_line(seam - 0.032, 0.003) * jacket;
		} else {
			detail += 0.59 * sewn_diamond(vec2(p.x, y + 0.319), 0.183);
			detail += 0.47 * fabric_line(y + 0.375 - 0.22 * x, 0.01);
		}
	} else if (cloth_style == 21) {
		float split = p.x + 0.073 * sin(y * 8.0 + t * 1.7);
		vec3 rival = mix(top, legs, smoothstep(-0.01, 0.01, split));
		legs = mix(legs, top, 0.57 * smoothstep(0.025, 0.05, side));
		top = rival;
		detail = fabric_line(split, 0.009) * jacket + piping * 0.77;
	} else if (cloth_style == 22 || cloth_style == 23 || cloth_style == 26) {
		// High Honor's woven lattice, Completionist's shifting opal and
		// Legend's gold feather mantle share a ceremonial double facing.
		vec2 cell = abs(fract(p * 8.0) - 0.5);
		float thread = 1.0 - smoothstep(0.041, 0.106, abs(cell.x + cell.y - 0.43));
		detail = facing + fabric_line(seam - 0.043, 0.005) * jacket + 0.72 * piping;
		if (cloth_style == 22) {
			detail += 0.36 * thread * jacket;
		} else if (cloth_style == 23) {
			top = mix(top, vec3(0.50, 0.25, 0.71), 0.5 + 0.5 * sin(t + y * 8.3 + p.x * 5.0));
			float light = pow(0.5 + 0.5 * cos(t * 1.65 - y * 10.0 - x * 5.5), 6.0);
			detail += (0.20 + 0.58 * light) * thread + 0.18 * light;
		} else {
			float mantle = y + 0.36 - 0.42 * x;
			top = mix(top, vec3(0.95, 0.53, 0.16), 1.0 - smoothstep(-0.02, 0.03, mantle));
			detail += fabric_line(mantle, 0.009) + fabric_line(mantle - 0.046, 0.008);
			detail += 0.30 * thread * smoothstep(0.24, 0.35, -y);
		}
	} else if (cloth_style == 24 || cloth_style == 25) {
		float chevron = y + 0.274 + 0.68 * x;
		detail = facing + fabric_line(abs(chevron) - 0.029, 0.009) + piping * 0.62;
		if (cloth_style == 24) {
			detail += fabric_line(x - 0.069, 0.009) * step(0.56, fract(y * 22.0)) * jacket;
		} else {
			float sweep = pow(0.5 + 0.5 * cos(y * 11.0 + p.x * 4.0 - t * 1.9), 9.0);
			edge = mix(edge, vec3(1.0, 0.97, 0.8), sweep);
			detail += 0.49 * fabric_line(chevron - 0.089, 0.015) + 0.11 * sweep;
		}
	} else if (cloth_style == 27) {
		detail = 0.59 * fabric_line(p.x, 0.006) * jacket + 0.53 * fabric_line(side + 0.033, 0.005);
		top *= 0.91 + 0.15 * step(0.68, fract(y * 27.0 + x * 14.0));
	} else if (cloth_style == 28) {
		float crest = abs(x - 0.19) + 0.38 * abs(y + 0.289);
		detail = facing + 0.87 * fabric_line(crest - 0.066, 0.009) + piping * 0.48;
		top = mix(top, legs, 1.0 - smoothstep(0.039, 0.076, crest));
	} else if (cloth_style == 30) {
		float curl = side + 0.053 * sin(y * 25.0 + sin(y * 9.0));
		detail = facing + fabric_line(curl, 0.013) + fabric_line(curl - 0.036, 0.004);
		top *= 0.94 + 0.13 * sin(y * 68.0 + 1.53 * cos(x * 67.0));
	} else if (cloth_style == 31) {
		float crown = y + 0.26 + abs(x - 0.12) * 0.78;
		detail = fabric_line(crown, 0.011) + sewn_diamond(vec2(x - 0.12, y + 0.31), 0.045);
		detail += facing + 0.7 * piping;
	} else if (cloth_style == 33) {
		float yoke = y + 0.33 - x * 0.31;
		top = mix(top, edge, 1.0 - smoothstep(-0.01, 0.01, yoke));
		top = mix(top, vec3(0.89, 0.08, 0.18), fabric_line(abs(yoke - 0.024) - 0.023, 0.009));
		detail = 0.82 * facing + piping;
	} else if (cloth_style == 34) {
		float ridge = y + 0.29 - abs(x - 0.13) * 0.76;
		top = mix(top, legs, smoothstep(-0.04, 0.04, ridge));
		detail = fabric_line(ridge, 0.014) + 0.52 * fabric_line(ridge - 0.057, 0.006);
		detail += piping * step(0.42, fract(y * 19.0));
	} else if (cloth_style == 35) {
		float reed = side + 0.042 * sin(y * 13.0);
		top = mix(top, vec3(1.0, 0.95, 0.84), smoothstep(0.005, 0.023, reed));
		detail = facing + fabric_line(reed, 0.013) + fabric_line(reed + 0.039, 0.004);
	} else if (cloth_style == 36) {
		float ribbon = x + 0.53 * (y + 0.19);
		top = mix(top, legs, fabric_line(ribbon, 0.032));
		float medal = length(p + vec2(0.0, 0.18));
		detail = fabric_line(abs(ribbon) - 0.022, 0.005) * jacket;
		detail += 1.0 - smoothstep(0.041, 0.051, medal);
		detail += fabric_line(medal - 0.066, 0.005) + piping;
	} else if (cloth_style == 37) {
		float stripe = y + 0.30 - p.x * 0.51;
		top = mix(top, vec3(0.95, 0.16, 0.23), fabric_line(stripe, 0.016));
		top = mix(top, vec3(0.17, 0.55, 1.0), fabric_line(stripe - 0.053, 0.016));
		detail = fabric_line(stripe - 0.106, 0.016) * jacket + 0.69 * piping;
	} else if (cloth_style == 38) {
		top = mix(top, legs, fabric_line(seam, 0.037));
		detail = facing + fabric_line(abs(seam) - 0.04, 0.005) * jacket;
		detail += sewn_diamond(vec2(side, mod(y, 0.095) - 0.0475), 0.057);
	} else if (cloth_style == 39) {
		float veil = 0.5 + 0.5 * sin(13.0 * y + sin(p.x * 9.0 + t) + t * 1.3);
		top = mix(top, vec3(0.1, 0.78, 0.86), veil * veil);
		vec2 sky = abs(fract(vec2(p.x + y * 0.36, y) * 6.0) - 0.5);
		float star = 1.0 - smoothstep(0.031, 0.058, sky.x * sky.y + 0.12 * length(sky));
		detail = facing + star * (0.42 + 0.58 * veil) + 0.74 * piping;
	} else if (cloth_style >= 40 && cloth_style <= 42) {
		// One, two and three stripes distinguish the metals even in grayscale.
		float bar = y + 0.36 - x * 0.48;
		top = mix(top, legs, 0.83 * smoothstep(-0.012, 0.012, -bar + 0.13));
		detail = fabric_line(bar, 0.011);
		if (cloth_style >= 41) { detail += fabric_line(bar - 0.052, 0.011); }
		if (cloth_style == 42) { detail += fabric_line(bar - 0.104, 0.011); }
		detail = detail * jacket + facing + piping * 0.71;
	} else if (cloth_style == 43) {
		float phase = p.x * 16.0 - t * 1.75;
		float stream = y + 0.25 + 0.068 * sin(phase);
		top = mix(top, vec3(0.06, 0.47, 0.58), 1.0 - smoothstep(0.01, 0.22, abs(stream)));
		detail = facing + fabric_line(stream, 0.011) + fabric_line(stream - 0.105 * sin(phase), 0.006);
		detail += 0.75 * fabric_line(side + 0.04 * sin(y * 20.0 - t * 1.75), 0.006);
	} else if (cloth_style == 44) {
		float tide = y * 6.0 + 0.35 * sin(12.0 * p.x + t);
		float swell = length(vec2(fract(p.x * 5.0 + t * 0.15) - 0.5, fract(tide) - 0.86));
		detail = facing + 0.75 * fabric_line(abs(swell - 0.37) * 0.17 - 0.015, 0.003);
		detail += 0.65 * piping;
	} else {
		// Phantom and Specter. Smoked, curling hems in opposing colours.
		float smoke = sin(x * 29.0 + sin(y * 27.0 + 0.94 * t));
		float mist = y + 0.135 + 0.057 * smoke;
		top = mix(top, legs, smoothstep(-0.079, 0.017, mist));
		detail = 0.87 * fabric_line(mist, 0.007) + 0.72 * facing + 0.48 * piping;
	}
	return mix(mix(legs, top, jacket), edge, clamp(detail, 0.0, 1.0));
}
