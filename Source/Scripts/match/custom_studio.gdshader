shader_type canvas_item;
// A lightweight variant of the stage lighting for the cutout atlas.
// Limit the outline at internal overlaps so it doesn't read as stitching.
uniform vec3 stage_light = vec3(1.0);
uniform vec4 flash = vec4(0.0);
uniform vec4 rim_color = vec4(1.0, 0.86, 0.62, 0.2);
uniform vec2 rim_dir = vec2(-0.7, -0.7);
uniform vec4 line_color = vec4(0.72, 0.78, 0.87, 0.24);
uniform float line_px = 0.8;
varying vec4 tint;
void vertex() {
	tint = COLOR;
}
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 d = min(fwidth(UV) * line_px, TEXTURE_PIXEL_SIZE * 4.2);
	float near_edge = max(max(texture(TEXTURE, UV + vec2(d.x, 0.0)).a,
		texture(TEXTURE, UV - vec2(d.x, 0.0)).a), max(texture(TEXTURE, UV + vec2(0.0, d.y)).a,
		texture(TEXTURE, UV - vec2(0.0, d.y)).a));
	float la = near_edge * line_color.a * (1.0 - c.a);
	vec3 light = c.rgb * stage_light * tint.rgb;
	light += rim_color.rgb * rim_color.a * (1.0 - texture(TEXTURE, UV + rim_dir*d*1.6).a);
	float a = c.a + la;
	light = (light*c.a + line_color.rgb*la) / max(a, 0.001);
	COLOR = vec4(mix(light, flash.rgb, flash.a), a * tint.a);
}
