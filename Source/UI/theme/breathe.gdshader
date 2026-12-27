shader_type canvas_item;
// Slow breathing for painted character art: the chest line lifts slightly, the feet stay still.
uniform float t = 0.0;
uniform float amount = 1.0;
uniform float rim = 0.0;
uniform sampler2D dummy : repeat_enable;

void fragment() {
	vec2 uv = UV;
	float k = smoothstep(0.95, 0.25, uv.y);
	uv.y += sin(t * 1.5) * 0.0035 * k * amount;
	uv.x += (uv.x - 0.5) * sin(t * 1.5) * -0.004 * smoothstep(0.7, 0.4, abs(uv.y - 0.42) * 2.0) * amount;
	vec4 c = texture(TEXTURE, uv);
	// Feet fade into the ground mist.
	c.rgb *= mix(1.0, 0.35, smoothstep(0.70, 1.0, uv.y));
	c.a *= 1.0 - smoothstep(0.90, 1.0, uv.y);
	COLOR = c * COLOR;
}
