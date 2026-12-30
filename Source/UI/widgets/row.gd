extends Control
## Base for settings rows: label on the left, value on the right, the whole row takes focus.
## Left and right change the value, accept activates. Subclasses override _step, _activate, _draw_value.

const T := preload("res://UI/theme/ui_theme.gd")

signal value_changed(value: Variant)

var label_text: String = ""
var hint: String = ""
var disabled: bool = false:
	set(v):
		disabled = v
		focus_mode = Control.FOCUS_NONE if v else Control.FOCUS_ALL
		queue_redraw()
## Share of the row used by the value.
var value_width: float = 520.0


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	custom_minimum_size.y = maxf(custom_minimum_size.y, _row_height())
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	accessibility_description = String(get_meta(&"hint", hint))
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	resized.connect(queue_redraw)


func refresh_type() -> void:
	custom_minimum_size.y = _row_height()
	queue_redraw()


func _row_height() -> float:
	return maxf(86 if T.mobile else T.ROW_H, T.fs(&"label") * 1.9)


func value_rect() -> Rect2:
	var w := minf(value_width, size.x * 0.52)
	return Rect2(size.x - w - 20.0, 0, w, size.y)


func _gui_input(e: InputEvent) -> void:
	if disabled:
		return
	if e.is_action_pressed(&"ui_left", true):
		_step(-1)
		accept_event()
	elif e.is_action_pressed(&"ui_right", true):
		_step(1)
		accept_event()
	elif e.is_action_pressed(&"ui_accept"):
		_activate()
		accept_event()
	elif e is InputEventMouse:
		if e is InputEventMouseMotion and e.relative != Vector2.ZERO and e.button_mask == 0 and not has_focus():
			grab_focus()
		_mouse(e as InputEventMouse)


func _step(_dir: int) -> void:
	pass


func _activate() -> void:
	_step(1)


func _mouse(e: InputEventMouse) -> void:
	var b := e as InputEventMouseButton
	if b != null and b.pressed and b.button_index == MOUSE_BUTTON_LEFT:
		var r := value_rect()
		if r.has_point(b.position):
			_step(-1 if b.position.x < r.position.x + r.size.x * 0.5 else 1)
			accept_event()


func _draw() -> void:
	var on := has_focus()
	var value := _value_label()
	accessibility_name = label_text if value.is_empty() else "%s, %s" % [label_text, value]
	if on:
		draw_rect(Rect2(Vector2.ZERO, size), T.INK_4)
		draw_rect(Rect2(0, 0, 9, size.y), T.RED_HOT)
		T.draw_stitch(self, Vector2(4, 4), Vector2(4, size.y - 4), T.PAPER_DIM, 2, 7, 5)
	draw_line(Vector2(0, size.y - 1), Vector2(size.x, size.y - 1), T.LINE_SOFT, 1.0)
	var col := T.PAPER if on else T.PAPER_DIM
	if disabled:
		col = T.PAPER_MUTE
	draw_text(label_text, Vector2(24, 0), size.x - value_rect().size.x - 60.0, HORIZONTAL_ALIGNMENT_LEFT, col)
	_draw_value(value_rect(), col)


func _draw_value(_r: Rect2, _col: Color) -> void:
	pass


func _value_label() -> String:
	return ""


## Text centred vertically in the row.
func draw_text(text: String, at: Vector2, width: float, align: HorizontalAlignment, col: Color, style: StringName = &"label") -> void:
	var f := T.style_font(style)
	var px := T.fs(style)
	# Long labels shrink instead of being cut.
	while px > 16 and f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	var y := (size.y + f.get_ascent(px) - f.get_descent(px)) * 0.5
	draw_string(f, Vector2(at.x, y), text, align, width, px, col)


func draw_arrow(centre: Vector2, dir: float, col: Color) -> void:
	draw_polyline(PackedVector2Array([centre + Vector2(-5 * dir, -10), centre + Vector2(6 * dir, 0), centre + Vector2(-5 * dir, 10)]), col, 3.0, true)
