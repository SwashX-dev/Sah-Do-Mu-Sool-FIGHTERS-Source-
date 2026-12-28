extends Control
## Read-only live controller diagnostics. Never starts vibration or changes hardware mappings.

const T := preload("res://UI/theme/ui_theme.gd")
var device_id := -1
var _snapshot := {}
var _elapsed := 1.0
var _details: Label


func _ready() -> void:
	custom_minimum_size = Vector2(0, 510)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_details = T.paragraph("", 0, &"small")
	_details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_details)
	resized.connect(_layout)
	_layout()
	_refresh()


func _layout() -> void:
	if _details == null:
		return
	_details.position = Vector2(size.x * 0.46, 20)
	_details.size = Vector2(maxf(100, size.x * 0.54 - 24), size.y - 32)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_elapsed += delta
	if _elapsed >= 0.05:
		_elapsed = 0.0
		_refresh()


func _refresh() -> void:
	_snapshot = Controls.pad_snapshot(device_id)
	var connected := bool(_snapshot.get("connected", false))
	if not connected:
		_details.text = "Disconnected\n\nConnect a controller, then choose it above. A disconnected controller keeps its player seat until it reconnects or you assign a replacement."
		queue_redraw()
		return
	var family := str(_snapshot.get("family", "generic"))
	var buttons: Dictionary = _snapshot.get("buttons", {})
	var axes: Dictionary = _snapshot.get("axes", {})
	var pressed: PackedStringArray = []
	var ordered := buttons.keys()
	ordered.sort()
	for button: int in ordered:
		if buttons[button]:
			pressed.append(Controls.event_label({"t": "btn", "b": button}, family))
	var actions: Array = _snapshot.get("actions", [])
	var mapping := "Standard button layout" if _snapshot.get("known", false) else "Unknown model. Check every button."
	if _snapshot.get("simulated", false):
		mapping = "Simulated input"
	_details.text = "%s · Connected\n%s\nProfile: %s\n\nButtons: %s\nLeft stick: %+.2f, %+.2f\nRight stick: %+.2f, %+.2f\nTriggers: %.2f / %.2f\n\nActions: %s" % [
		str(_snapshot.get("name", "Controller")), mapping, str(_snapshot.get("profile_name", "Gamepad")),
		", ".join(pressed) if not pressed.is_empty() else "None",
		float(axes.get(JOY_AXIS_LEFT_X, 0.0)), float(axes.get(JOY_AXIS_LEFT_Y, 0.0)),
		float(axes.get(JOY_AXIS_RIGHT_X, 0.0)), float(axes.get(JOY_AXIS_RIGHT_Y, 0.0)),
		float(axes.get(JOY_AXIS_TRIGGER_LEFT, 0.0)), float(axes.get(JOY_AXIS_TRIGGER_RIGHT, 0.0)),
		", ".join(actions) if not actions.is_empty() else "None",
	]
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), T.INK_4)
	var scale_factor := minf(1.15, (size.x * 0.44 - 24) / 360.0)
	draw_set_transform(Vector2(16, 70), 0.0, Vector2.ONE * scale_factor)
	var outline := PackedVector2Array([Vector2(38, 34), Vector2(132, 20), Vector2(228, 20), Vector2(322, 34), Vector2(350, 150), Vector2(333, 238), Vector2(295, 244), Vector2(245, 192), Vector2(115, 192), Vector2(65, 244), Vector2(27, 238), Vector2(10, 150), Vector2(38, 34)])
	draw_colored_polygon(outline, T.INK)
	draw_polyline(outline, T.PAPER_MUTE, 2.0, true)
	var family := str(_snapshot.get("family", "generic"))
	for item: Array in [[JOY_BUTTON_A, Vector2(272, 122)], [JOY_BUTTON_B, Vector2(303, 91)], [JOY_BUTTON_X, Vector2(241, 91)], [JOY_BUTTON_Y, Vector2(272, 60)]]:
		_button(item[0], item[1], family)
	for item: Array in [[JOY_BUTTON_DPAD_UP, Vector2(77, 62), "↑"], [JOY_BUTTON_DPAD_DOWN, Vector2(77, 116), "↓"], [JOY_BUTTON_DPAD_LEFT, Vector2(50, 89), "←"], [JOY_BUTTON_DPAD_RIGHT, Vector2(104, 89), "→"]]:
		_button(item[0], item[1], family, item[2], 14)
	_button(JOY_BUTTON_BACK, Vector2(153, 87), family, "−", 13)
	_button(JOY_BUTTON_START, Vector2(207, 87), family, "+", 13)
	_shoulder(JOY_BUTTON_LEFT_SHOULDER, Rect2(46, -22, 94, 30), family)
	_shoulder(JOY_BUTTON_RIGHT_SHOULDER, Rect2(220, -22, 94, 30), family)
	_stick(Vector2(128, 161), JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_BUTTON_LEFT_STICK)
	_stick(Vector2(232, 161), JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_BUTTON_RIGHT_STICK)
	_trigger(Rect2(30, 275, 140, 16), JOY_AXIS_TRIGGER_LEFT, family)
	_trigger(Rect2(190, 275, 140, 16), JOY_AXIS_TRIGGER_RIGHT, family)
	_caption("Live input", Vector2(180, 335), T.PAPER_MUTE, 19)
	draw_set_transform(Vector2.ZERO)


func _pressed(button: int) -> bool:
	return bool((_snapshot.get("buttons", {}) as Dictionary).get(button, false))


func _button(button: int, center: Vector2, family: String, label: String = "", radius: float = 20) -> void:
	var active := _pressed(button)
	draw_circle(center, radius, T.RED if active else T.INK_4, true, -1, true)
	draw_arc(center, radius, 0, TAU, 28, T.PAPER if active else T.PAPER_MUTE, 1.5, true)
	if label == "":
		label = Controls.event_label({"t": "btn", "b": button}, family)
		label = {"Cross": "×", "Circle": "○", "Square": "□", "Triangle": "△"}.get(label, label)
		if family == "generic":
			label = str(button + 1)
	_caption(label, center + Vector2(0, 6), T.PAPER, 19)


func _shoulder(button: int, rect: Rect2, family: String) -> void:
	draw_rect(rect, T.RED if _pressed(button) else T.INK)
	draw_rect(rect, T.PAPER_MUTE, false, 1)
	_caption(Controls.event_label({"t": "btn", "b": button}, family), rect.get_center() + Vector2(0, 6), T.PAPER, 17)


func _stick(center: Vector2, x: int, y: int, button: int) -> void:
	var axes: Dictionary = _snapshot.get("axes", {})
	var value := Vector2(float(axes.get(x, 0.0)), float(axes.get(y, 0.0))).limit_length()
	var dead := float((_snapshot.get("options", {}) as Dictionary).get("stick_deadzone", 0.25))
	draw_circle(center, 31, T.INK_4, true, -1, true)
	draw_arc(center, 31 * dead, 0, TAU, 32, T.PAPER_MUTE, 1, true)
	draw_line(center, center + value * 25, T.PAPER_DIM, 2, true)
	draw_circle(center + value * 25, 9, T.RED if _pressed(button) or value.length() > dead else T.PAPER_DIM, true, -1, true)


func _trigger(rect: Rect2, axis: int, family: String) -> void:
	var value := clampf(float((_snapshot.get("axes", {}) as Dictionary).get(axis, 0.0)), 0, 1)
	var threshold := float((_snapshot.get("options", {}) as Dictionary).get("trigger_deadzone", 0.3))
	draw_rect(rect, T.INK)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * value, rect.size.y)), T.RED if value > threshold else T.PAPER_MUTE)
	var x := rect.position.x + rect.size.x * threshold
	draw_line(Vector2(x, rect.position.y - 3), Vector2(x, rect.end.y + 3), T.PAPER, 2)
	_caption(Controls.event_label({"t": "axis", "a": axis, "s": 1}, family), rect.get_center() + Vector2(0, -19), T.PAPER, 18)


func _caption(text: String, center: Vector2, color: Color, font_size: int) -> void:
	var font := T.font(&"strong")
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, center - Vector2(width * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
