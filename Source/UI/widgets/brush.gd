extends ColorRect
## Red dry-brush stroke used behind the focused entry of a list.

const T := preload("res://UI/theme/ui_theme.gd")
const SHADER := preload("res://UI/theme/brush.gdshader")

var _tween: Tween = null


func _init(tint: Color = T.RED, ragged: float = 90.0) -> void:
	color = tint
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"noise_tex", T.noise())
	m.set_shader_parameter(&"fill", 0.0)
	m.set_shader_parameter(&"ragged", ragged)
	m.set_shader_parameter(&"seed", randf())
	material = m
	resized.connect(_sync_size)


func _sync_size() -> void:
	(material as ShaderMaterial).set_shader_parameter(&"size_px", size)


func set_fill(v: float) -> void:
	(material as ShaderMaterial).set_shader_parameter(&"fill", v)


func paint(on: bool) -> void:
	if _tween != null:
		_tween.kill()
	var m := material as ShaderMaterial
	var target := 1.0 if on else 0.0
	if T.reduced_motion() or not is_inside_tree():
		m.set_shader_parameter(&"fill", target)
		return
	_tween = create_tween()
	_tween.tween_property(m, "shader_parameter/fill", target, 0.22 if on else 0.12).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
