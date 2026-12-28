shader_type canvas_item;
// Fighter body: a thin cool contour just outside the ink line, a faint key-side rim on dark cloth only,
// hit flash, stage light and rarity shimmer. Widths are in screen pixels (from the UV derivative), so the
// contour stays equally fine at every zoom.
// `region` is the frame's true rect in UV. The quad is a few pixels larger, so nothing clips or bleeds in.
uniform vec4 region = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 line_color = vec4(0.72, 0.78, 0.87, 0.6);
uniform float line_px = 1.25;
uniform vec4 flash = vec4(1.0, 1.0, 1.0, 0.0);
uniform vec4 rim_color = vec4(1.0, 0.86, 0.62, 0.2);
uniform vec2 rim_dir = vec2(-0.7, -0.7);
uniform vec3 stage_light = vec3(1.0);
uniform vec4 aura_a = vec4(0.0);
uniform vec4 aura_b = vec4(0.0);
uniform float aura = 0.0;
// Lettering on the clothes, in atlas pixels: centre and reading width, then reading height. When the fighter faces left the
// picture is mirrored, so the inside of these boxes is mirrored back and stays readable. Written by Tools/art/find_patches.py.
uniform int patches = 0;
uniform vec4 patch_a[3];
uniform vec4 patch_b[3];

#define BOXED(uv) (step(region.x, (uv).x) * step(region.y, (uv).y) * step((uv).x, region.z) * step((uv).y, region.w))
#define COVER(uv) (texture(TEXTURE, (uv)).a * BOXED(uv))

vec2 readable(vec2 uv, vec2 texel) {
	vec2 at = uv / texel;
	for (int i = 0; i < patches; i++) {
		vec2 d = at - patch_a[i].xy;
		vec2 a = patch_a[i].zw;
		vec2 b = patch_b[i].xy;
		float det = a.x * b.y - a.y * b.x;
		float s = (d.x * b.y - d.y * b.x) / det;
		float t = (a.x * d.y - a.y * d.x) / det;
		if (abs(s) < 0.5 && abs(t) < 0.5) {
			return (at - 2.0 * s * a) * texel;
		}
	}
	return uv;
}

void fragment() {
	vec2 sp = max(abs(dFdx(UV)) + abs(dFdy(UV)), TEXTURE_PIXEL_SIZE * 0.25);
	vec2 in_box = step(region.xy, UV) * step(UV, region.zw);
	vec4 c = texture(TEXTURE, UV);
	if (patches > 0) {
		// A back print's box can reach past the shoulder. Only swap cloth for cloth, so the outline never changes.
		vec4 turned = textureGrad(TEXTURE, readable(UV, TEXTURE_PIXEL_SIZE), dFdx(UV), dFdy(UV));
		c = c.a > 0.95 && turned.a > 0.95 ? turned : c;
	}
	c.a *= in_box.x * in_box.y;

	// average of a ring of samples: a soft, even line instead of a stair-stepped one
	float w = line_px * (1.0 + aura * 0.9);
	float n = 0.0;
	n += COVER(UV + sp * w * vec2(1.0, 0.0));
	n += COVER(UV - sp * w * vec2(1.0, 0.0));
	n += COVER(UV + sp * w * vec2(0.0, 1.0));
	n += COVER(UV - sp * w * vec2(0.0, 1.0));
	n += COVER(UV + sp * w * vec2(0.707, 0.707));
	n += COVER(UV + sp * w * vec2(-0.707, 0.707));
	n += COVER(UV + sp * w * vec2(0.707, -0.707));
	n += COVER(UV + sp * w * vec2(-0.707, -0.707));
	n = smoothstep(0.06, 0.62, n * 0.125);

	vec3 rgb = c.rgb * stage_light;
	float dark = 1.0 - smoothstep(0.09, 0.24, max(c.r, max(c.g, c.b)));
	float open = 1.0 - 0.5 * (COVER(UV + sp * rim_dir * 2.2) + COVER(UV + sp * rim_dir * 3.6));
	rgb += rim_color.rgb * rim_color.a * open * dark;

	vec4 line = line_color;
	if (aura > 0.0) {
		float s = 0.5 + 0.5 * sin(TIME * 3.2 + (UV.y / TEXTURE_PIXEL_SIZE.y) * 0.035 + (UV.x / TEXTURE_PIXEL_SIZE.x) * 0.015);
		line = mix(line, mix(aura_a, aura_b, s), aura);
	}
	rgb = mix(rgb, flash.rgb, flash.a);
	line.rgb = mix(line.rgb, flash.rgb, flash.a);
	float la = n * line.a * (1.0 - c.a);
	float a = c.a + la;
	COLOR = vec4((rgb * c.a + line.rgb * la) / max(a, 0.001), a * COLOR.a);
}
