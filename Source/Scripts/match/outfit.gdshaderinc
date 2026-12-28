// Cloth-only color. The original cast has two perfectly aligned paintings
// of each pose. Their difference excludes skin, belt, letters and weapons,
// even after an independent weapon finish has replaced the displayed texture.
uniform int cloth_style = 0;
uniform bool cloth_paired = false;
uniform bool cloth_back = false;
uniform sampler2D cloth_mask : filter_linear_mipmap, repeat_disable;
uniform sampler2D cloth_cut : filter_linear_mipmap, repeat_disable;
uniform vec3 cloth_top;
uniform vec3 cloth_legs;
uniform vec3 cloth_edge;
uniform vec2 cloth_origin;
uniform vec2 cloth_axis;
uniform vec3 cloth_head;
uniform float cloth_time = 0.0;

float fabric_line(float dist, float width) {
	return 1.0 - smoothstep(width, width + 0.009, abs(dist));
}

#include "res://Scripts/match/legacy_cloth.gdshaderinc"

vec3 outfit_paint(vec3 source, vec2 uv, vec2 texel) {
	vec2 d = uv / texel - cloth_origin;
	vec2 p = vec2(dot(d, cloth_axis), dot(d, vec2(-cloth_axis.y, cloth_axis.x)));
	float x = abs(p.x);
	float y = p.y;
	vec3 ink = source;
	float mask = 0.0;
	float shade = 1.0;
	if (cloth_paired) {
		vec3 paper = texture(cloth_mask, uv).rgb;
		ink = texture(cloth_cut, uv).rgb;
		// Positive difference only. Lettering reverses from white to charcoal.
		float change = dot(paper - ink, vec3(0.22, 0.56, 0.22));
		mask = smoothstep(0.075, 0.31, change);
		float gold = smoothstep(0.12, 0.29, ink.r - ink.b);
		mask *= 1.0 - gold;
		shade = 0.14 + 0.72 * smoothstep(0.31, 0.91, paper.g) + min(0.31, ink.g * 0.83);
	} else {
		// New black uniforms. Keep the warm tones, rank, highlights and ink
		// lines of the source. Anchor all cuts in the pose's belt coordinates.
		float hi = max(ink.r, max(ink.g, ink.b));
		float lo = min(ink.r, min(ink.g, ink.b));
		float neutral = 1.0 - smoothstep(0.055, 0.15, hi - lo);
		float band = (1.0 - smoothstep(0.036, 0.073, abs(y))) * (1.0 - smoothstep(0.23, 0.32, x));
		float head = cloth_head.z > 1.0
			? 1.0 - smoothstep(1.04, 1.42, length(uv / texel - cloth_head.xy) / cloth_head.z)
			: (1.0 - smoothstep(-0.63, -0.53, y)) * (1.0 - smoothstep(0.16, 0.32, x));
		mask = smoothstep(0.037, 0.108, hi) * (1.0 - smoothstep(0.46, 0.69, hi));
		mask *= neutral * (1.0 - band) * (1.0 - head);
		shade = clamp(ink.g * 3.4 + 0.17, 0.12, 1.33);
	}
	float jacket = 1.0 - smoothstep(0.002, 0.071, y);
	if (cloth_style >= 11) {
		vec3 dyed = legacy_cloth(p, jacket);
		return mix(source, clamp(dyed * shade, vec3(0.0), vec3(1.0)), mask);
	}
	float front = jacket * (cloth_back ? 0.0 : smoothstep(-0.52, -0.41, y));
	float trim = 0.0;
	vec3 top = cloth_top;
	if (cloth_style == 1) {
		trim = fabric_line(x + 0.43 * (y + 0.23), 0.011) * front;
	} else if (cloth_style == 2 || cloth_style == 7) {
		// A small diamond repeat, brighter along the facing.
		vec2 cell = abs(fract(p * 9.0) - 0.5);
		float thread = fabric_line(cell.x + cell.y - 0.38, 0.044);
		trim = (0.16 * thread + 0.72 * fabric_line(x + 0.43 * (y + 0.23), 0.009)) * front;
		if (cloth_style == 7) {
			trim += 0.57 * fabric_line(x - 0.15 - 0.022 * sin(y * 55.0), 0.005) * jacket;
		}
	} else if (cloth_style == 3) {
		float panel = x - 0.19 + 0.04 * cos(5.0 * y);
		top = mix(top, cloth_legs, 0.56 * smoothstep(0.0, 0.013, panel));
		trim = 0.87 * fabric_line(panel, 0.006) * jacket;
	} else if (cloth_style == 4) {
		trim = 0.5 * fabric_line(y + 0.091, 0.008);
	} else if (cloth_style == 5 || cloth_style == 9) {
		float sleeve = x - (cloth_style == 9 ? 0.275 : 0.207);
		top = mix(top, cloth_style == 9 ? cloth_edge : cloth_legs, smoothstep(-0.008, 0.008, sleeve));
		trim = 0.51 * fabric_line(sleeve, 0.006) * jacket;
	} else if (cloth_style == 6 || cloth_style == 10) {
		trim = fabric_line(p.x, 0.009) * front;
		if (cloth_style == 6) {
			top *= 0.93 + 0.07 * cos(y * 81.0 + 2.0 * x);
		}
	}
	if (cloth_style == 8 || (cloth_style == 5 && !cloth_paired)) {
		trim += 0.85 * fabric_line(x - 0.062, 0.005) * front * smoothstep(0.19, 0.23, -y);
	}
	vec3 dye = mix(mix(cloth_legs, top, jacket), cloth_edge, clamp(trim, 0.0, 1.0));
	return mix(source, clamp(dye * shade, vec3(0.0), vec3(1.0)), mask);
}
