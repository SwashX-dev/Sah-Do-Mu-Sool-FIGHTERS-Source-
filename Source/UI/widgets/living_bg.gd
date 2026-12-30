extends Control
## Living background behind the menu screens. Uses title_bg/menu_bg/menu_fg/vignette artwork when present
## and paints a night scene in ink otherwise. The router keeps one instance across screens.
## kind: &"title", &"menu", &"dim" (forms and lists: same scene, quieter)

const T := preload("res://UI/theme/ui_theme.gd")
const Embers := preload("res://UI/widgets/embers.gd")
const SCENE := preload("res://UI/theme/night_scene.gdshader")

var kind: StringName = &""
var _scene: ColorRect
var _roof: Control
var _art: TextureRect
var _art_next: TextureRect
var _fg: TextureRect
var _embers: Embers
var _scrim: TextureRect
var _shade: ColorRect
var _vignette: TextureRect
var _t := 0.0
var _look := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	T.full(self)


func _ready() -> void:
	_scene = ColorRect.new()
	_scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_scene)
	var m := ShaderMaterial.new()
	m.shader = SCENE
	m.set_shader_parameter(&"noise_tex", T.noise())
	_scene.material = m
	add_child(_scene)
	_roof = Control.new()
	_roof.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_roof)
	_roof.draw.connect(_draw_roof)
	add_child(_roof)
	_art = _image()
	_fg = _image()
	_embers = Embers.new()
	add_child(_embers)
	move_child(_fg, -1)
	# Dark side under the left-weighted lists.
	_scrim = _image()
	_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.34, 0.62, 1.0])
	g.colors = PackedColorArray([Color(T.INK, 0.94), Color(T.INK, 0.78), Color(T.INK, 0.12), Color(T.INK, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	_scrim.texture = gt
	_shade = ColorRect.new()
	_shade.color = Color(T.INK, 0.0)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_shade)
	add_child(_shade)
	_vignette = _image()
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.texture = T.ui_art("vignette.webp")
	if _vignette.texture == null:
		var vg := Gradient.new()
		vg.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		vg.colors = PackedColorArray([Color(T.INK, 0.0), Color(T.INK, 0.0), Color(T.INK, 0.72)])
		var vt := GradientTexture2D.new()
		vt.gradient = vg
		vt.fill = GradientTexture2D.FILL_RADIAL
		vt.fill_from = Vector2(0.5, 0.5)
		vt.fill_to = Vector2(1.0, 1.0)
		vt.width = 128
		vt.height = 128
		_vignette.texture = vt
	resized.connect(_fit)
	Settings.changed.connect(func(key: String, _v: Variant) -> void:
		if key in ["particle_quality", "graphics_quality", "reduce_motion"]:
			_fit())
	if kind != &"":
		var k := kind
		kind = &""
		set_kind(k)
	_fit()


func _image() -> TextureRect:
	var r := TextureRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	T.full(r)
	add_child(r)
	return r


func set_kind(k: StringName) -> void:
	if k == kind:
		return
	kind = k
	if not is_node_ready():
		return
	var painted := T.ui_art("title_bg.webp" if k == &"title" else "menu_bg.webp")
	_art.texture = painted
	_art.visible = painted != null
	_scene.visible = painted == null
	_roof.visible = painted == null
	_fg.texture = T.ui_art("menu_fg.webp") if k == &"menu" else null
	_fg.visible = _fg.texture != null
	_scrim.visible = k != &"title"
	var m := _scene.material as ShaderMaterial
	m.set_shader_parameter(&"moon", Vector2(0.66, 0.43) if k == &"title" else Vector2(0.71, 0.41))
	m.set_shader_parameter(&"moon_r", 0.38 if k == &"title" else 0.33)
	m.set_shader_parameter(&"strength", 1.0)
	_shade.color.a = 0.72 if k == &"dim" else 0.0
	_embers.modulate.a = 0.35 if k == &"dim" else 1.0
	if OS.has_feature("web"):
		_fit()
	_roof.queue_redraw()


func _fit() -> void:
	(_scene.material as ShaderMaterial).set_shader_parameter(&"size_px", size)
	if OS.has_feature("web") and kind == &"dim":
		# Skip the instanced particle pass behind text-heavy mobile panels.
		_embers.emitting = false
		_embers.visible = false
	else:
		_embers.fit(size)
	_roof.queue_redraw()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var still := T.reduced_motion()
	if not still:
		_t += delta
	var target := Vector2.ZERO
	if not still:
		if App.using_gamepad():
			target = Vector2(sin(_t * 0.13), cos(_t * 0.17)) * 0.6
		else:
			target = ((get_local_mouse_position() / size) * 2.0 - Vector2.ONE).clampf(-1.0, 1.0)
	_look = _look.lerp(target, 1.0 - exp(-delta * 2.2))
	var m := _scene.material as ShaderMaterial
	m.set_shader_parameter(&"t", _t)
	m.set_shader_parameter(&"shift", -_look * 0.018)
	_roof.position = -_look * Vector2(22, 8)
	_place(_art, 1.035, -_look * Vector2(14, 7))
	_place(_fg, 1.07, -_look * Vector2(38, 14))


func _place(r: TextureRect, zoom: float, offset: Vector2) -> void:
	if not r.visible:
		return
	var grown := size * (zoom - 1.0) * 0.5
	r.position = -grown + offset
	r.size = size * zoom


## Offset for art that a screen places on top, so it moves with the scene.
func look() -> Vector2:
	return _look


func _draw_roof() -> void:
	# Tiled dojo roof with raised eaves, seen from below on the right, in front of the moon.
	var h := size.y
	var cx := size.x * 0.80
	var y := h * 0.80
	_roof_tier(cx, y - h * 0.235, h * 0.30, h * 0.075, Color("0b080b"))
	_roof.draw_rect(Rect2(cx - h * 0.20, y - h * 0.24, h * 0.40, h * 0.12), Color("0b080b"))
	# Lit paper windows between the tiers.
	for i in 6:
		var wx := cx - h * 0.165 + i * h * 0.057
		_roof.draw_rect(Rect2(wx, y - h * 0.205, h * 0.042, h * 0.058), Color("6b3a22") if i in [1, 2, 4] else Color("2b1a18"))
		_roof.draw_line(Vector2(wx + h * 0.021, y - h * 0.205), Vector2(wx + h * 0.021, y - h * 0.147), Color("0b080b"), 3.0)
		_roof.draw_line(Vector2(wx, y - h * 0.176), Vector2(wx + h * 0.042, y - h * 0.176), Color("0b080b"), 3.0)
	_roof_tier(cx, y - h * 0.03, h * 0.47, h * 0.105, Color("080608"))
	_roof.draw_rect(Rect2(cx - h * 0.33, y - h * 0.035, h * 0.66, h * 0.4), Color("080608"))
	for i in 5:
		var px := cx - h * 0.27 + i * h * 0.118
		_roof.draw_rect(Rect2(px, y + h * 0.03, h * 0.066, h * 0.14), Color("5a2f1e") if i != 3 else Color("22161a"))
		for j in 3:
			_roof.draw_line(Vector2(px + h * 0.0165 * (j + 1), y + h * 0.03), Vector2(px + h * 0.0165 * (j + 1), y + h * 0.17), Color("080608"), 2.0)
		for j in 4:
			_roof.draw_line(Vector2(px, y + h * (0.058 + 0.028 * j)), Vector2(px + h * 0.066, y + h * (0.058 + 0.028 * j)), Color("080608"), 2.0)


func _roof_tier(cx: float, y: float, half: float, rise: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var edge := PackedVector2Array()
	var steps := 24
	for i in steps + 1:
		var u := float(i) / steps * 2.0 - 1.0
		# Hollow curve from the ridge down to the eaves, with the tips turned up.
		var drop := pow(absf(u), 0.62) * rise
		var tip := pow(absf(u), 9.0) * rise * 0.55
		pts.append(Vector2(cx + u * half, y - rise + drop - tip))
	edge = pts.duplicate()
	for i in range(steps, -1, -1):
		var u := float(i) / steps * 2.0 - 1.0
		pts.append(Vector2(cx + u * half * 0.985, y + rise * 0.16 - pow(absf(u), 7.0) * rise * 0.62))
	_roof.draw_colored_polygon(pts, col)
	_roof.draw_polyline(edge, Color(0.42, 0.10, 0.11, 0.55), 2.0, true)
	_roof.draw_rect(Rect2(cx - half * 0.16, y - rise - 7, half * 0.32, 10), col)
