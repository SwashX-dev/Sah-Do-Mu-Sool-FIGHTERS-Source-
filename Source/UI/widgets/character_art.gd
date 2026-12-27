extends Control
## Painted key art of a character with slow breathing. Draws nothing when the art is missing.
## kind: "select" (tall) or "bust".

const T := preload("res://UI/theme/ui_theme.gd")
const SHADER := preload("res://UI/theme/breathe.gdshader")

var char_id := ""
var _rect: TextureRect
var _t := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect = TextureRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	T.full(_rect)
	var m := ShaderMaterial.new()
	m.shader = SHADER
	_rect.material = m
	add_child(_rect)


## Returns false when there is no art for this character yet.
func show_character(id: String, kind: String = "select") -> bool:
	char_id = id
	_rect.texture = T.portrait(id, kind)
	if _rect.texture != null and is_inside_tree() and not T.reduced_motion():
		modulate.a = 0.0
		position.x += 40
		var tw := create_tween().set_parallel()
		tw.tween_property(self, "modulate:a", 1.0, 0.35)
		tw.tween_property(self, "position:x", position.x - 40, 0.45).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	return _rect.texture != null


func _process(delta: float) -> void:
	if T.reduced_motion():
		return
	_t += delta
	(_rect.material as ShaderMaterial).set_shader_parameter(&"t", _t)
