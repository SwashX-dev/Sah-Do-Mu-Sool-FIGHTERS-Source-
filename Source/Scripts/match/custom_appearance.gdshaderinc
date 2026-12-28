// Frame-local artist sockets follow the same UVs as the running and bowing meshes.
// The two open-arm cuts share one quarter-resolution coverage map per sheet.
// It also keeps medals off the foreground arm during guards and strikes.
uniform bool custom_bare = false;
uniform bool custom_tank = false;
uniform sampler2D custom_arms : filter_linear_mipmap, repeat_disable;
uniform bool custom_enabled = false;
uniform vec4 custom_head;   // visible eye, head radius, face visible
uniform vec4 custom_axes;   // face right, down (may be upside down or mirrored)
uniform vec4 custom_spine;  // belt knot and shoulder centre
uniform vec4 custom_face;   // jaw, expression, brow, torso
uniform vec4 custom_cut;    // style, length, accessory, shadow body
uniform int custom_uniform;
uniform vec4 custom_skin_tone;
uniform vec4 custom_hair_color;
uniform vec4 custom_eye_color;
uniform vec4 custom_belt;
uniform vec4 custom_primary;
uniform vec4 custom_secondary;

vec2 portrait_point(vec2 point) {
	vec2 local = (point - custom_head.xy) / max(1.0, custom_head.z);
	return vec2(dot(local, custom_axes.xy), dot(local, custom_axes.zw));
}

vec2 suit_point(vec2 point) {
	vec2 spine = custom_spine.xy - custom_spine.zw;
	vec2 offset = point - custom_spine.xy;
	return vec2(dot(offset, vec2(spine.y,-spine.x)), dot(offset,spine)) / max(900.0, dot(spine,spine));
}

vec2 custom_pose(vec2 uv, vec2 texel, vec4 bounds) {
	vec2 point = (uv - bounds.xy) / texel;
	vec2 offset = vec2(0.0);
	if (custom_face.w > 0.0) {
		// Shift the visual weight of the torso and the knee bend, tapering to
		// zero at the hands, shoulder line, belt socket and planted soles.
		vec2 body = suit_point(point);
		float band = sin(clamp(body.y, -1.0, 2.0) * 3.14159);
		float shape = (custom_face.w == 1.0 ? 0.057 : -0.057) * (1.0 - smoothstep(0.3, 1.1, abs(body.x)));
		offset += shape * band * (custom_spine.xy - custom_spine.zw);
	}
	if (custom_head.z > 0.0) {
		vec2 p = portrait_point(point);
		vec2 h = p + vec2(0.42, 0.17);
		float mask = 1.0 - smoothstep(0.86, 1.67, length(h));
		if (mask > 0.0) {
			vec2 d = vec2(0.0);
			float jaw = smoothstep(-0.2, 0.47, p.y);
			if (custom_face.x == 1.0) { d += vec2(-0.115, 0.10) * h; }
			if (custom_face.x == 2.0) { d.x += 0.21 * jaw * h.x; }
			if (custom_face.x == 3.0) { d.x -= 0.19 * jaw * h.x; }
			float crown = smoothstep(0.0, 0.72, -p.y + max(0.0,-p.x-0.5));
			if (custom_cut.y == 1.0 || custom_cut.x == 5.0) { d += h * crown * 0.19; }
			if (custom_cut.y == 2.0) { d -= vec2(0.17,0.12) * h * crown; }
			if (custom_cut.x == 1.0) { d.x += crown * 0.29; }
			if (custom_cut.x == 2.0) { d.y += crown * (0.065 + 0.11 * abs(sin(13.0*p.x + p.y*4.0))); }
			if (custom_cut.x == 3.0) { d += crown * vec2(0.075*sin(p.y*12.0), 0.082*cos(p.x*10.0)); }
			if (custom_face.y != 0.0) {
				float eye = 1.0 - smoothstep(0.09,0.33,length(p));
				d.y += eye * (custom_face.y == 1.0 ? -0.23*p.y : (custom_face.y == 2.0 ? 0.25*p.x : -0.20*p.x));
			}
			offset += mask * custom_head.z * (custom_axes.xy * d.x + custom_axes.zw * d.y);
		}
	}
	return uv + offset * texel;
}

float ink_edge(float distance_to_edge) {
	return 1.0 - smoothstep(-0.022, 0.022, distance_to_edge);
}

vec3 thread_tint(vec3 dye, float light) {
	return dye * clamp(0.28 + light * 3.3, 0.22, 1.16) + vec3(0.40 * max(light - 0.26, 0.0));
}

// Keep the built-in atlas sampler in fragment(). Godot's compatibility
// backend cannot forward TEXTURE through a user-defined sampler argument.
#define custom_paint(pixel, sheet, at, step_px, rect) custom_inks(pixel, texture(sheet, at).rgb, at, step_px, rect)
vec4 custom_inks(vec4 c, vec3 ink, vec2 uv, vec2 texel, vec4 bounds) {
	vec2 point = (uv - bounds.xy) / texel;
	vec2 p = portrait_point(point);
	vec2 body = suit_point(point);
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	float chroma = max(c.r, max(c.g,c.b)) - min(c.r,min(c.g,c.b));
	bool head = custom_head.z > 0.0 && length((p+vec2(0.45,0.24))*vec2(0.84,1.0)) < 1.18;
	bool shadow = custom_cut.w > 0.0;
	bool skin = c.r > 0.38 && c.r > c.g*1.08 && c.g > c.b*1.07 && c.r < 1.95*c.g && c.g > 0.20 && c.b > c.g*0.43;
	bool hair = head && (p.y < -0.18 || (p.x < -0.75 && p.y < 0.37) || custom_head.w < 0.5);
	// Skin, cloth and the badge must all evaluate the deformed source UV.
	// Avoid a straight hairline across a bare or partially exposed forehead.
	vec2 covered = vec2(0.0);
	if (custom_bare || shadow) {
		covered = textureLod(custom_arms, custom_pose(uv, texel, bounds), 0.0).rg;
	}
	bool bare_arm = custom_bare && covered.r > (shadow ? 0.17 : 0.45);
	bool palm = shadow && covered.g > 0.38;
	// Preserve the outline and reflected white hair on a shadow fighter.
	// The open knit collar has a deeper scoop than the crossed lapels.
	vec2 throat = (body - vec2(0.015, -1.10)) / vec2(0.20, 0.36);
	bool collar = body.y < -0.96 - 0.82*abs(body.x) && abs(body.x) < 0.16 && body.y > -1.52;
	bool neck = shadow && (custom_tank ? dot(throat, throat) < 1.0 : collar) && lum < 0.21;
	// Curls and ponytails extend well past the face socket. Never dye
	// the upper hair mass as a side panel, even when the tips are dark.
	bool crown = custom_head.z > 0.0 && p.y < 0.86 && body.y < -1.08 && p.x < 0.52;
	if (bare_arm || palm || neck) {
		skin = true;
		hair = false;
	} else if (shadow && custom_hair_color.a <= 0.0) {
		hair = false;
	}
	// Reuse the fitting room's registered cloth pair for colored fabrics.
	// A gold jacket can share skin hues, but it changes between paintings.
	bool cloth = lum > 0.038 && chroma < 0.22 && (!shadow || lum > 0.105);
	if (cloth_style != 0 && !head && !palm && !neck) {
		if (cloth_paired) {
			vec3 paper = texture(cloth_mask,uv).rgb;
			cloth = dot(paper-ink,vec3(0.22,0.56,0.22)) > 0.12 && ink.r-ink.b < 0.18;
		} else {
			float hi = max(ink.r,max(ink.g,ink.b));
			cloth = hi > 0.05 && hi < 0.61 && hi-min(ink.r,min(ink.g,ink.b)) < 0.105;
		}
		if (cloth) {
			skin = false;
			lum = dot(ink,vec3(0.299,0.587,0.114));
		}
	}
	vec3 locks = custom_hair_color.a > 0.0 ? custom_hair_color.rgb : vec3(0.22,0.133,0.115);
	vec3 accent = custom_secondary.a > 0.0 ? custom_secondary.rgb : vec3(0.80,0.12,0.16);
	if (c.a > 0.0) {
		if (hair && (!skin || (p.y < -0.43 && lum < 0.43 && c.b < 0.30) || p.x < -1.17 || p.y < -0.78)) {
			if (custom_hair_color.a > 0.0) {
				float shine = clamp(lum * 2.8, 0.0, 1.28);
				c.rgb = locks * (0.14 + shine) + max(0.0,lum-0.46)*0.68;
			}
		} else if (skin || (head && shadow && lum < 0.36)) {
			if (custom_skin_tone.a > 0.0) {
				float shade = shadow ? min(1.24, 0.48 + lum * 1.6) : clamp(lum / 0.70, bare_arm ? 0.14 : 0.34, 1.20);
				c.rgb = custom_skin_tone.rgb * shade + max(0.0, lum-0.81)*0.49;
			}
		} else if (!head && !crown) {
			bool belt = abs(body.y) < 0.07 && abs(body.x) < 0.62;
			if (belt && custom_belt.a > 0.0) {
				c.rgb = thread_tint(custom_belt.rgb,lum);
			} else if (!belt && cloth && cloth_style < 11) {
				// Reward embroidery is part of the equipped jacket. Custom
				// physique, face and belt still apply around its own dyes.
				// Follow the grain and retain the ink, badges and painted fold highlights.
				vec3 base = custom_primary.a > 0.0 ? thread_tint(custom_primary.rgb, lum) : c.rgb;
				vec3 trim = custom_secondary.a > 0.0 ? thread_tint(accent,lum) : c.rgb;
				float mix_dye = smoothstep(0.52,0.59,abs(body.x)) * (1.0-smoothstep(0.0,0.09,body.y));
				if (custom_uniform == 1) { mix_dye = smoothstep(-0.03,0.03,body.y); }
				if (custom_uniform == 2) { mix_dye = smoothstep(0.24,0.31,abs(body.x)); }
				if (custom_uniform == 3) { mix_dye = smoothstep(-0.95,1.2,body.y); }
				if (custom_uniform == 4) { mix_dye = smoothstep(0.77,0.94,cos(body.x*49.0)); }
				if (custom_uniform > 0 && custom_secondary.a == 0.0) { trim = thread_tint(vec3(0.39,0.43,0.53),lum); }
				c.rgb = mix(base,trim,mix_dye);
			}
		}
	}
	if (custom_head.z > 0.0) {
		// Knots and plaits are drawn in the plane of the painted head. Keep
		// the braid behind the shoulders, with a dark contour and woven light.
		if (custom_cut.x == 4.0 || custom_cut.x == 6.0) {
			bool bun = custom_cut.x == 4.0;
			float extent = custom_cut.y == 2.0 ? 1.96 : (custom_cut.y == 1.0 ? 0.84 : 1.43);
			vec2 q = p + (bun ? vec2(1.26,0.83) : vec2(1.19,0.19));
			float strand = sin(q.y * 20.0);
			float edge = length(q) - 0.40;
			if (!bun) {
				q.x += 0.12*sin(q.y*2.0) + 0.04*strand - 0.38*(1.0-smoothstep(0.0,0.55,q.y));
				edge = length(vec2(q.x,q.y-clamp(q.y,0.0,extent))) - (0.208 - q.y*0.053 + 0.02*abs(strand));
			}
			float thread = ink_edge(edge) * (bun ? 1.0 : 1.0-c.a);
			float grain = bun ? sin(length(q+vec2(0.13,0.12))*48.0) : sin(q.y*29.0 + abs(q.x)*23.0);
			vec3 fiber = locks * (0.81 + 0.23*grain - q.x*0.62) + 0.065;
			if (!bun && abs(q.y-extent+0.06) < 0.074) { fiber = accent; }
			c.rgb = mix(c.a > 0.0 ? c.rgb : vec3(0.0),mix(vec3(0.06,0.039,0.06),fiber,ink_edge(edge+0.06)),thread);
			c.a = max(c.a,thread);
		}
		if (head && c.a > 0.55) {
			if (custom_cut.z == 4.0) {
				float band = abs(p.y+0.31+0.13*p.x);
				c.rgb = mix(c.rgb,accent * (0.64 + lum),ink_edge(band-0.10));
			}
			if (custom_head.w > 0.0) {
				if (custom_eye_color.a > 0.0) {
					float iris = ink_edge(length((p-vec2(0.015,0.0))*vec2(1.0,1.12))-0.080);
					c.rgb = mix(c.rgb, custom_eye_color.rgb*(0.66 + lum), iris);
				}
				if (custom_face.z > 0.0) {
					float x = (p.x+0.056)*5.1;
					float arc = custom_face.z == 1.0 ? -0.061 * x*x : 0.0;
					float brow = abs(p.y+0.155+arc - (custom_face.z == 3.0 ? 0.25*p.x : 0.0));
					c.rgb = mix(c.rgb,locks*0.38,ink_edge(brow+0.04*x*x-(custom_face.z == 3.0 ? 0.073 : 0.044)));
				}
				if (custom_cut.z == 1.0 || custom_cut.z == 2.0) {
					float y = p.y-0.25-0.26*p.x;
					float stripe = custom_cut.z == 1.0 ? abs(y) : abs(abs(y)-0.067);
					float stripe_mask = ink_edge(max(abs(p.x+0.15)-0.16,stripe-(custom_cut.z == 1.0 ? 0.066 : 0.035)));
					c.rgb = mix(c.rgb,custom_cut.z == 1.0 ? vec3(0.95,0.84,0.67) : accent,stripe_mask);
				}
				if (custom_cut.z == 5.0) {
					float lens = length((p+vec2(0.017,0.0))*vec2(0.77,1.07));
					float temple = max(abs(p.y+0.037)-0.024,abs(p.x+0.43)-0.23);
					c.rgb = mix(c.rgb,vec3(0.34,0.49,0.66),0.30*ink_edge(lens-0.175));
					c.rgb = mix(c.rgb,vec3(0.082,0.071,0.11),ink_edge(min(abs(lens-0.17)-0.026,temple)));
				}
				if (custom_cut.z == 3.0 || custom_cut.z == 6.0) {
					float r = length(p+vec2(0.72,-0.19));
					float metal = custom_cut.z == 3.0 ? r - 0.073 : abs(r-0.113)-0.035;
					c.rgb = mix(c.rgb,vec3(1.0,0.81,0.34),ink_edge(metal));
				}
			}
		}
	}
	return c;
}
