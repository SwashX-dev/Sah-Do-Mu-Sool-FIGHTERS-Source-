extends "res://UI/widgets/row.gd"
## On/off row. const Toggle = preload("res://UI/widgets/toggle.gd"); Toggle.make("VSync", true, callable)

var on := false
var _knob := 0.0


static func make(text: String, val: bool, on_change: Callable = Callable()) -> Control:
	var s: Control = (load("res://UI/widgets/toggle.gd") as GDScript).new()
	s.set(&"label_text", text)
	# The switch and its text need only the right edge. Give long names the rest.
	s.set(&"value_width", 226.0)
	s.set(&"on", val)
	s.set(&"_knob", 1.0 if val else 0.0)
	if on_change.is_valid():
		s.connect(&"value_changed", on_change)
	return s


func set_on(v: bool) -> void:
	if v == on:
		return
	on = v
	AudioDirector.play_ui(&"move")
	value_changed.emit(on)
	if T.reduced_motion():
		_set_knob(1.0 if on else 0.0)
	else:
		create_tween().tween_method(_set_knob, _knob, 1.0 if on else 0.0, T.FAST)


func _set_knob(v: float) -> void:
	_knob = v
	queue_redraw()


func _step(dir: int) -> void:
	set_on(dir > 0)


func _activate() -> void:
	set_on(not on)


func _mouse(e: InputEventMouse) -> void:
	var b := e as InputEventMouseButton
	if b != null and b.pressed and b.button_index == MOUSE_BUTTON_LEFT:
		set_on(not on)
		accept_event()


func _value_label() -> String:
	return "On" if on else "Off"


func _draw_value(_r: Rect2, col: Color) -> void:
	var box := Rect2(size.x - 24 - 76, size.y * 0.5 - 17, 76, 34)
	draw_rect(box, T.LINE_SOFT.lerp(T.RED, _knob))
	draw_rect(box, T.PAPER if has_focus() else T.PAPER_MUTE, false, 2.0)
	draw_rect(Rect2(box.position.x + 5 + _knob * 36.0, box.position.y + 5, 30, 24), T.PAPER if on else T.PAPER_MUTE)
	draw_text(_value_label(), Vector2(box.position.x - 116, 0), 100, HORIZONTAL_ALIGNMENT_RIGHT, col)
