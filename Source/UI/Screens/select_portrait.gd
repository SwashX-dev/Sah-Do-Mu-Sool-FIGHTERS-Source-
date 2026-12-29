extends Control
## Tall illustrated portrait. Enters with an ink wipe. Locked characters show as a silhouette.
## Without artwork it shows an ink figure, so the space is never empty.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")

const SHADER := "shader_type canvas_item;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float progress = 1.0;
uniform float locked = 0.0;
uniform float dir = 1.0;
uniform float fade_from = 0.62;
uniform vec4 rim : source_color = vec4(0.7, 0.07, 0.1, 1.0);
varying vec2 at;
void vertex() { at = UV; }
void fragment() {
	vec4 c = COLOR;
	float n = texture(noise_tex, SCREEN_UV * vec2(1.3, 3.2)).r;
	float x = dir > 0.0 ? SCREEN_UV.x * 2.0 : (1.0 - SCREEN_UV.x) * 2.0;
	float edge = progress * 1.7 - 0.35;
	float a = smoothstep(edge + 0.02, edge - 0.03, x + (n - 0.5) * 0.55);
	if (locked > 0.5) {
		vec2 px = TEXTURE_PIXEL_SIZE * 5.0;
		float inner = texture(TEXTURE, UV + vec2(px.x * dir, -px.y)).a;
		c.rgb = mix(vec3(0.035, 0.028, 0.035), rim.rgb * 0.55, clamp(c.a - inner, 0.0, 1.0));
	}
	COLOR = vec4(c.rgb, c.a * a);
}"

static var _shader: Shader = null

var mirrored := false
var kind := "select"
## True keeps the whole picture inside the box. False fills the box and may run past it.
var contain := false
var _tex: Texture2D = null
var _char := ""
var _locked := false
var _mat: ShaderMaterial
var _tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter("noise_tex", T.noise())
	material = _mat
	resized.connect(queue_redraw)


## A remote build has no local roster key. Identify its portrait by texture,
## so two different students sharing the neutral rig never share a cut-in.
func show_character(key: String, locked := false, remote: Dictionary = {}) -> void:
	var custom := Kit.custom_data(key) if remote.is_empty() else remote
	var art := preload("res://Scripts/match/custom_portrait.gd").texture(custom)
	var id := str(art.get_instance_id()) if art != null else Kit.art_id(key)
	if id == _char and locked == _locked:
		return
	var changed := id != _char
	_char = id
	_locked = locked
	_tex = art if art != null else Kit.portrait(id, kind)
	if _tex == null:
		_tex = Kit.portrait(id, "bust")
	_mat.set_shader_parameter("locked", 1.0 if locked and _tex != null else 0.0)
	_mat.set_shader_parameter("dir", -1.0 if mirrored else 1.0)
	queue_redraw()
	if _tween != null:
		_tween.kill()
	if changed and not Kit.reduced_motion() and is_inside_tree():
		_mat.set_shader_parameter("progress", 0.0)
		_tween = create_tween()
		_tween.tween_method(func(v: float) -> void: _mat.set_shader_parameter("progress", v), 0.0, 1.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		_mat.set_shader_parameter("progress", 1.0)


func _draw() -> void:
	if _char == "":
		return
	if _tex == null:
		var c := Color("191318") if _locked else Color("2a2127")
		var f := -1.0 if mirrored else 1.0
		Kit.figure(self, Vector2(size.x * 0.46 if not mirrored else size.x * 0.54, size.y * 1.62), size.y * 1.66, f, c, T.INK)
		return
	var ts := _tex.get_size()
	var k := minf(size.y / ts.y, size.x / ts.x) if contain else maxf(size.y / ts.y, size.x / ts.x * 0.98)
	var d := ts * k
	var x := (size.x - d.x) * 0.5
	# Artwork is never flipped: the uniforms carry Hangul and a flag.
	draw_texture_rect(_tex, Rect2(Vector2(x, size.y - d.y if contain else 0.0), d), false)
