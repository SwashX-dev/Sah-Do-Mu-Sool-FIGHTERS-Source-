shader_type canvas_item;

uniform vec3 stage_light = vec3(1.0);
uniform vec4 flash = vec4(0.0);

// Shade the ribbon's ink and stitches like the fighter, keeping the feathered edges.
void vertex() {
	COLOR.rgb = mix(COLOR.rgb * stage_light, flash.rgb, flash.a);
}
