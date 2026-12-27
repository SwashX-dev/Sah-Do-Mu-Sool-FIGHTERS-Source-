shader_type canvas_item;
render_mode unshaded;

// This pass sits between the painted scenery and the collision surfaces. One copy
// serves every caster. No TIME uniform, so pausing or rewinding also holds the tear.
uniform sampler2D scenery : hint_screen_texture, repeat_disable, filter_linear;
uniform float digital = 0.0;
uniform float stasis = 0.0;
uniform float tick = 0.0;
uniform float motion = 1.0;
uniform vec4 ripple = vec4(0.0); // normalized centre, radius and strength (in screen heights)

float hash1(float x) {
	return fract(sin(x * 87.157) * 4375.101);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 delta = (uv - ripple.xy) * aspect;
	float dist = length(delta);
	float wave = (1.0 - smoothstep(0.0, 0.055, abs(dist - ripple.z))) * ripple.w;
	uv += motion * wave * delta / max(dist, 0.001) / aspect;
	float band = 0.0;
	float grid = 0.0;
	if (digital > 0.0) {
		vec2 p = uv * aspect * 17.0;
		float strip = floor(p.y * 5.0);
		float rnd = hash1(strip + floor(tick * 0.12) * 37.0);
		band = smoothstep(0.93, 1.0, rnd) * motion;
		uv.x += digital * band * (hash1(strip) - 0.5) * 0.014;
		vec2 cell = abs(fract(p) - 0.5);
		grid = smoothstep(0.478, 0.50, max(cell.x, cell.y));
	}
	vec3 paint = textureLod(scenery, uv, 0.0).rgb;
	float v = dot(paint, vec3(0.27, 0.61, 0.12));
	float edge = smoothstep(0.31, 1.1, length((uv - 0.5) * aspect));
	vec3 twilight = mix(paint * vec3(0.85, 0.78, 0.95), v * vec3(0.84, 0.82, 1.0), 0.42);
	paint = mix(paint, twilight * (1.0 - edge * 0.33), stasis);
	vec3 code = paint * vec3(0.08, 0.24, 0.17) + vec3(0.005, 0.075, 0.064);
	code += vec3(0.04, 0.7, 0.40) * (0.088 * grid + 0.12 * band + v * v * 0.25);
	code *= 1.0 - 0.65 * edge;
	COLOR = vec4(mix(paint, code, digital * 0.82), 1.0);
}
