extends "res://UI/widgets/row.gd"
## Slider row. const Slider = preload("res://UI/widgets/slider.gd"); Slider.make("Music", 0, 1, 0.05, 0.8, "%")

var min_value := 0.0
var max_value := 1.0
var step := 0.05
var value := 0.0
var unit := "%"
var _drag := false


static func make(text: String, lo: float, hi: float, inc: float, val: float, unit_text: String = "%", on_change: Callable = Callable()) -> Control:
	var s: Control = (load("res://UI/widgets/slider.gd") as GDScript).new()
	s.set(&"label_text", text)
	s.set(&"min_value", lo)
	s.set(&"max_value", hi)
	s.set(&"step", inc)
	s.set(&"value", clampf(val, lo, hi))
	s.set(&"unit", unit_text)
	if on_change.is_valid():
		s.connect(&"value_changed", on_change)
	return s


func set_value(v: float) -> void:
	v = clampf(snappedf(v, step), min_value, max_value)
	if is_equal_approx(v, value):
		return
	value = v
	value_changed.emit(value)
	queue_redraw()


func _step(dir: int) -> void:
	var before := value
	set_value(value + step * dir)
	if not is_equal_approx(before, value):
		AudioDirector.play_ui(&"move")


func _activate() -> void:
	pass


func _number_width() -> float:
	return T.fs(&"label") * 3.4


func _track() -> Rect2:
	var r := value_rect()
	return Rect2(r.position.x + 16, size.y * 0.5 - 4, maxf(1, r.size.x - 34 - _number_width()), 8)


func _mouse(e: InputEventMouse) -> void:
	var b := e as InputEventMouseButton
	if b != null and b.button_index == MOUSE_BUTTON_LEFT:
		_drag = b.pressed and value_rect().has_point(b.position)
	if _drag:
		var t := _track()
		set_value(lerpf(min_value, max_value, clampf((e.position.x - t.position.x) / t.size.x, 0.0, 1.0)))
		accept_event()


func _draw_value(_r: Rect2, col: Color) -> void:
	var t := _track()
	var k := inverse_lerp(min_value, max_value, value)
	draw_rect(t, Color("75676b"))
	draw_rect(Rect2(t.position, Vector2(t.size.x * k, t.size.y)), T.RED_HOT)
	var x := t.position.x + t.size.x * k
	var thumb := Rect2(x - 9, size.y * 0.5 - 18, 18, 36)
	draw_rect(thumb.grow(3), T.INK)
	draw_rect(thumb, T.PAPER if has_focus() else T.PAPER_DIM)
	draw_text(_value_label(), Vector2(size.x - 24 - _number_width(), 0), _number_width(), HORIZONTAL_ALIGNMENT_RIGHT, col)


func _value_label() -> String:
	return "%d%%" % roundi(value * 100.0) if unit == "%" else ("%s%s" % [String.num(value, 2), unit])
