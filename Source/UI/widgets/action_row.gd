extends "res://UI/widgets/row.gd"
## Row that opens something: label left, current value and an arrow right.

signal pressed()

var value_text := ""


func _step(_dir: int) -> void:
	pass


func _value_label() -> String:
	return value_text


func _activate() -> void:
	AudioDirector.play_ui(&"confirm")
	pressed.emit()


func _mouse(e: InputEventMouse) -> void:
	var b := e as InputEventMouseButton
	if b != null and b.pressed and b.button_index == MOUSE_BUTTON_LEFT:
		_activate()
		accept_event()


func _draw_value(r: Rect2, col: Color) -> void:
	draw_text(value_text, r.position, r.size.x - 34, HORIZONTAL_ALIGNMENT_RIGHT, col)
	draw_arrow(Vector2(r.end.x - 10, size.y * 0.5), 1, T.PAPER if has_focus() else T.PAPER_MUTE)
