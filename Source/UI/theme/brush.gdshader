shader_type canvas_item;
// Dry brush stroke. Fills from the left, ragged at the right end, slightly uneven along the long edges.
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float fill : hint_range(0.0, 1.0) = 1.0;
uniform vec2 size_px = vec2(600.0, 70.0);
uniform float ragged = 90.0;
uniform float edge = 5.0;
uniform float seed = 0.0;

void fragment() {
	vec2 px = UV * size_px;
	float bristle = texture(noise_tex, vec2(px.x * 0.0006 + seed, px.y * 0.021 + seed)).r;
	float broad = texture(noise_tex, vec2(seed, px.y * 0.004 + seed * 3.0)).r;
	float end = size_px.x * fill - ragged * (bristle * 1.15 + broad * 0.35) * step(0.001, fill);
	float a = 1.0 - smoothstep(end - 3.0, end + 1.0, px.x);
	// Dry streaks appear towards the end of the stroke.
	float dry = smoothstep(size_px.x * 0.45, size_px.x, px.x);
	a *= 1.0 - dry * smoothstep(0.55, 0.62, texture(noise_tex, vec2(px.x * 0.0011, px.y * 0.03) + seed).r) * 0.75;
	float n_top = texture(noise_tex, vec2(px.x * 0.004 + seed, 0.2)).r * edge;
	float n_bot = texture(noise_tex, vec2(px.x * 0.004 + seed, 0.7)).r * edge;
	a *= smoothstep(n_top - 0.8, n_top + 0.8, px.y) * smoothstep(n_bot - 0.8, n_bot + 0.8, size_px.y - px.y);
	COLOR = vec4(COLOR.rgb, COLOR.a * a);
}
