extends "res://UI/widgets/row.gd"
## One action of a control layout with its keys. Accept waits for a new key, menu_alt clears extra keys.

signal rebound(swapped: PackedStringArray)

var profile := "kb_solo"
var action := "jump"
var slot := 0
var _listening := false
var _since := 0


static func make(for_profile: String, for_action: String, text: String) -> Control:
	var r: Control = (load("res://UI/widgets/binding_row.gd") as GDScript).new()
	r.set(&"profile", for_profile)
	r.set(&"action", for_action)
	r.set(&"label_text", text)
	r.set(&"value_width", 660.0)
	return r


func listening() -> bool:
	return _listening


func _cell(i: int) -> Rect2:
	var r := value_rect()
	var w := (r.size.x - 24.0) / 3.0
	return Rect2(r.position.x + i * (w + 12.0), 10, w, size.y - 20)


func _step(dir: int) -> void:
	slot = clampi(slot + dir, 0, mini(2, Controls.binding(profile, action).size()))
	AudioDirector.play_ui(&"move")
	queue_redraw()


func _activate() -> void:
	_listening = true
	_since = Time.get_ticks_msec()
	AudioDirector.play_ui(&"confirm")
	queue_redraw()


func _mouse(e: InputEventMouse) -> void:
	var b := e as InputEventMouseButton
	if b == null or not b.pressed or b.button_index != MOUSE_BUTTON_LEFT:
		return
	for i in 3:
		if _cell(i).has_point(b.position) and i <= Controls.binding(profile, action).size():
			slot = i
			_activate()
	accept_event()


func _process(_delta: float) -> void:
	if _listening and Time.get_ticks_msec() - _since > 6000:
		_stop()


func _stop() -> void:
	_listening = false
	queue_redraw()


func _input(e: InputEvent) -> void:
	if not _listening:
		return
	if e is InputEventMouseMotion:
		return
	if e is InputEventMouseButton:
		if e.is_pressed():
			_stop()
			get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	# The press that started listening is still held for a moment.
	if Time.get_ticks_msec() - _since < 180 or e.is_echo():
		return
	if e is InputEventKey and (e as InputEventKey).keycode == KEY_ESCAPE and e.is_pressed() and action != "pause":
		_stop()
		return
	if not e.is_pressed() and not (e is InputEventJoypadMotion):
		return
	var ev: Dictionary = Controls.event_from_input(e)
	if ev.is_empty():
		return
	var res: Dictionary = Controls.rebind(profile, action, slot, e)
	if bool(res.get("ok", false)):
		_stop()
		AudioDirector.play_ui(&"confirm")
		rebound.emit(PackedStringArray(res.get("swapped", [])))


func clear_extra() -> void:
	var ev: Array = Controls.binding(profile, action)
	if ev.size() > 1:
		ev.remove_at(mini(slot, ev.size() - 1))
		Controls.set_binding(profile, action, ev)
		slot = 0
		queue_redraw()


func _draw_value(_r: Rect2, col: Color) -> void:
	var events: Array = Controls.binding(profile, action)
	var family := "generic"
	if profile == "pad":
		family = "ps5" if App.gamepad_is_playstation() else "xbox"
	for i in 3:
		var c := _cell(i)
		var here := has_focus() and i == slot
		# Free places only show on the focused row, so the table stays quiet.
		if i > events.size() or (i == events.size() and not has_focus()):
			continue
		draw_rect(c, T.INK if i < events.size() else Color(T.INK, 0.4))
		draw_rect(c, T.PAPER if here else T.LINE, false, 2.0)
		var text := ""
		if here and _listening:
			text = "Press a button" if profile == "pad" else "Press a key"
		elif i < events.size():
			text = Controls.event_label(events[i], family)
		elif here:
			text = "Add"
		if here and _listening:
			draw_rect(c, T.RED)
		draw_text(text, Vector2(c.position.x + 8, 0), c.size.x - 16, HORIZONTAL_ALIGNMENT_CENTER, T.PAPER if here else col, &"body")
