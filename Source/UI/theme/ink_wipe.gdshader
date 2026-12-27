shader_type canvas_item;
// Screen transition: one wide dry-brush stroke of ink with a red stroke running ahead of it.
// cover 0 -> 1 hides the screen, reveal 0 -> 1 clears it. Same bristles as brush.gdshader, screen sized.
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float cover = 0.0;
uniform float reveal = 0.0;
uniform vec3 ink = vec3(0.027, 0.024, 0.031);
uniform vec3 red = vec3(0.70, 0.07, 0.106);

// Above 0 where the stroke has passed. The ragged part is 0.42 screens long.
float stroke(vec2 uv, float t, float salt, float lead) {
	float hair = texture(noise_tex, vec2(uv.x * 0.35 + salt, uv.y * 14.0 + salt)).r;
	float tuft = texture(noise_tex, vec2(uv.x * 0.12 + salt, uv.y * 3.2)).r;
	float arc = sin(uv.y * 3.14159) * 0.10;
	return t * 1.70 - 0.16 + arc + lead - hair * 0.26 - tuft * 0.24 - uv.x;
}

float dry(vec2 uv, float d, float salt) {
	// Gaps between the bristles close behind the front.
	float streak = texture(noise_tex, vec2(uv.x * 0.5 + salt, uv.y * 18.0 + salt)).r;
	return smoothstep(0.0, 0.004, d) * (1.0 - smoothstep(0.52, 0.58, streak) * (1.0 - smoothstep(0.05, 0.22, d)));
}

void fragment() {
	float ink_in = cover >= 1.0 ? 1.0 : dry(UV, stroke(UV, cover, 0.13, 0.0), 0.31);
	float red_in = cover >= 1.0 ? 1.0 : dry(UV, stroke(UV, cover, 0.47, 0.12), 0.77);
	float ink_out = reveal <= 0.0 ? 0.0 : dry(UV, stroke(UV, reveal, 0.61, 0.08), 0.53);
	float red_out = reveal <= 0.0 ? 0.0 : dry(UV, stroke(UV, reveal, 0.29, -0.04), 0.19);
	if (cover <= 0.0) { ink_in = 0.0; red_in = 0.0; }
	if (reveal >= 1.0) { ink_out = 1.0; red_out = 1.0; }
	float i = ink_in * (1.0 - ink_out);
	float r = red_in * (1.0 - red_out);
	COLOR = vec4(mix(red, ink, i), max(i, r));
}
