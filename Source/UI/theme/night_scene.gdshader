shader_type canvas_item;
// Painted night scene in ink: red moon in dry brush, ridges, drifting mist. Used until the artwork is in place
// and below it nothing else is needed. Three to eight noise lookups, no loops.
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec2 size_px = vec2(1920.0, 1080.0);
uniform vec2 moon = vec2(0.70, 0.43); // x in screen widths, y in heights
uniform float moon_r = 0.36;          // in heights
uniform float strength = 1.0;         // 1 = title and menu, lower on form screens
uniform vec2 shift = vec2(0.0);       // parallax, heights
uniform float t = 0.0;

float n(vec2 p) { return texture(noise_tex, p).r; }

float ridge(float x, float base, float amp, float freq, float salt) {
	return base - (n(vec2(x * freq + salt, salt)) - 0.35) * amp - (n(vec2(x * freq * 5.0, salt + 0.3)) - 0.5) * amp * 0.16;
}

void fragment() {
	float ar = size_px.x / size_px.y;
	vec2 p = vec2(UV.x * ar, UV.y);
	vec3 ink = vec3(0.027, 0.024, 0.031);
	vec3 col = mix(vec3(0.075, 0.060, 0.072), ink, smoothstep(0.0, 1.0, abs(UV.y - 0.45) * 1.5));
	float paper = n(p * 0.9) * 0.6 + n(p * 3.1) * 0.4;
	col += (paper - 0.5) * 0.030;

	// Moon: strokes follow the circle, the rim is broken by dry bristles.
	vec2 m = p - vec2(moon.x * ar, moon.y) - shift * 0.35;
	float d = length(m);
	float ang = atan(m.y, m.x) / 6.28318;
	float bristle = n(vec2(ang, d * 2.6)) * 0.7 + n(vec2(ang * 2.0 + 0.2, d * 7.0)) * 0.3;
	float rim = moon_r - (n(vec2(ang * 1.0, 0.4)) - 0.5) * 0.035;
	float disc = 1.0 - smoothstep(rim - 0.006, rim + 0.002, d);
	float gap = smoothstep(0.50, 0.66, bristle) * smoothstep(moon_r * 0.35, moon_r, d);
	vec3 red = mix(vec3(0.36, 0.030, 0.045), vec3(0.72, 0.075, 0.105), smoothstep(-0.9, 0.9, -m.y / moon_r + (bristle - 0.5)));
	col = mix(col, red, disc * (1.0 - gap * 0.72) * strength);
	col += vec3(0.30, 0.025, 0.035) * exp(-max(d - moon_r, 0.0) * 5.5) * (1.0 - disc) * 0.42 * strength;

	// Ridges, far to near, with mist pooling between them.
	float mist = n(vec2(p.x * 0.16 + t * 0.0045, p.y * 0.6)) * 0.6 + n(vec2(p.x * 0.35 - t * 0.008, p.y * 1.2 + 0.4)) * 0.4;
	float r1 = ridge(p.x - shift.x * 0.55, 0.70, 0.34, 0.20, 0.13);
	float r2 = ridge(p.x - shift.x * 0.80, 0.80, 0.30, 0.27, 0.47);
	float r3 = ridge(p.x - shift.x * 1.20, 0.93, 0.24, 0.36, 0.81);
	float a1 = smoothstep(r1 - 0.002, r1 + 0.003, p.y);
	vec3 c1 = mix(vec3(0.120, 0.062, 0.074), vec3(0.055, 0.043, 0.052), smoothstep(0.0, 0.16, p.y - r1));
	col = mix(col, c1, a1);
	col = mix(col, vec3(0.170, 0.105, 0.112), smoothstep(0.42, 0.75, mist) * smoothstep(0.50, 0.72, p.y) * (1.0 - smoothstep(0.74, 0.90, p.y)) * 0.65 * strength);
	float a2 = smoothstep(r2 - 0.002, r2 + 0.003, p.y);
	col = mix(col, mix(vec3(0.062, 0.042, 0.050), vec3(0.034, 0.028, 0.036), smoothstep(0.0, 0.14, p.y - r2)), a2);
	col = mix(col, vec3(0.110, 0.074, 0.082), smoothstep(0.45, 0.80, mist) * smoothstep(0.72, 0.86, p.y) * (1.0 - smoothstep(0.88, 1.0, p.y)) * 0.5 * strength);
	float a3 = smoothstep(r3 - 0.002, r3 + 0.003, p.y);
	col = mix(col, vec3(0.020, 0.017, 0.022), a3);

	COLOR = vec4(col, 1.0);
}
