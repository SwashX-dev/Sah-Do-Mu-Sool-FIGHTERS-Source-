shader_type canvas_item;
// Afterimage: the frame's silhouette in one colour, keeping a hint of its inner drawing.
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float l = dot(c.rgb, vec3(0.3, 0.6, 0.1));
	COLOR = vec4(COLOR.rgb * (0.55 + l * 0.9), c.a * COLOR.a);
}
