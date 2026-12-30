extends "res://UI/widgets/row.gd"
## One action of a control layout with its keys. Accept waits for a new key, menu_alt clears extra keys.

signal rebound(swapped: PackedStringArray)
signal capture_status(message: String)

var profile := "kb_solo"
var action := "jump"
var slot := 0
var _listening := false
var _since := 0
var _pending: InputEvent
var _pending_entry := {}
var _released := false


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


## Esc is a normal choice for these two keyboard actions. Everywhere else it cancels the capture.
func _esc_binds() -> bool:
	return action in ["pause", "menu_cancel"] and not Controls.is_pad_profile(profile)


func _activate() -> void:
	_listening = true
	_pending = null
	_pending_entry = {}
	_released = false
	_since = Time.get_ticks_msec()
	var prompt := "Press a button or move an axis." if Controls.is_pad_profile(profile) else "Press a key."
	capture_status.emit("%s %s cancels. Capture times out after 10 seconds." % [prompt, "A mouse click" if _esc_binds() else "Esc or a mouse click"])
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
	if _listening and Time.get_ticks_msec() - _since > 10000:
		_stop()
		capture_status.emit("No binding changed. Select the row to try again.")


func _stop() -> void:
	_listening = false
	_pending = null
	_pending_entry = {}
	Controls.release_all()
	queue_redraw()


func _input(e: InputEvent) -> void:
	if not _listening:
		return
	if e is InputEventMouseMotion or (T.mobile and (e is InputEventScreenTouch or e is InputEventScreenDrag)):
		return
	if e is InputEventMouseButton:
		if e.is_pressed():
			_stop()
			capture_status.emit("No binding changed.")
			get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	# The press that started listening is still held for a moment. A quick tap while
	# confirming a swap must count, so the wait only applies to the first press.
	if _pending == null and Time.get_ticks_msec() - _since < 180 or e.is_echo():
		return
	if e is InputEventKey and (e as InputEventKey).keycode == KEY_ESCAPE and e.is_pressed() and not _esc_binds():
		_stop()
		capture_status.emit("No binding changed.")
		return
	if _pending != null:
		if e is InputEventJoypadMotion and absf((e as InputEventJoypadMotion).axis_value) < 0.25:
			_released = true
		elif not e.is_pressed() and not (e is InputEventJoypadMotion):
			_released = true
	if not e.is_pressed() and not (e is InputEventJoypadMotion):
		return
	var ev: Dictionary = Controls.event_from_input(e)
	if ev.is_empty():
		return
	if (ev.get("t") == "key") == Controls.is_pad_profile(profile):
		capture_status.emit("This is a controller profile." if Controls.is_pad_profile(profile) else "This is a keyboard profile.")
		return
	var taken: PackedStringArray = Controls.conflicts(profile, action, ev)
	if not taken.is_empty() and not (_pending != null and _released and ev == _pending_entry):
		_pending = e.duplicate()
		_pending_entry = ev
		_released = false
		_since = Time.get_ticks_msec()
		var names: PackedStringArray = []
		for other: String in taken:
			names.append(str(Controls.ACTION_NAMES.get(other, other)))
		capture_status.emit("Already used by %s. Release and press the same input again to swap, or Esc/click to cancel." % ", ".join(names))
		queue_redraw()
		return
	var res: Dictionary = Controls.rebind(profile, action, slot, e)
	if bool(res.get("ok", false)):
		_stop()
		AudioDirector.play_ui(&"confirm")
		capture_status.emit("Binding saved.")
		rebound.emit(PackedStringArray(res.get("swapped", [])))
	else:
		_stop()
		capture_status.emit("Binding was not changed. Keep a button for every required action; replace an existing binding to swap.")


func clear_extra() -> void:
	var ev: Array = Controls.binding(profile, action)
	if ev.size() > 1 or (action == "discard" and not ev.is_empty()):
		ev.remove_at(mini(slot, ev.size() - 1))
		if not Controls.set_binding(profile, action, ev):
			capture_status.emit("Could not save the binding. Your previous layout is still active.")
		slot = 0
		queue_redraw()


func _value_label() -> String:
	var events: Array = Controls.binding(profile, action)
	if slot >= events.size():
		return "Add binding" if has_focus() else "Combined"
	var family := str(Controls.prompt_device().get("family", "generic")) if Controls.is_pad_profile(profile) else "generic"
	return Controls.event_label(events[slot], family)


func _draw_value(_r: Rect2, col: Color) -> void:
	var events: Array = Controls.binding(profile, action)
	var family := "generic"
	if Controls.is_pad_profile(profile):
		family = str(Controls.prompt_device().get("family", "generic"))
	for i in 3:
		var c := _cell(i)
		var here := has_focus() and i == slot
		# Free places only show on the focused row, so the table stays quiet.
		if i > events.size() or (i == events.size() and not has_focus() and not (i == 0 and action == "discard")):
			continue
		draw_rect(c, T.INK if i < events.size() else Color(T.INK, 0.4))
		draw_rect(c, T.PAPER if here else T.LINE, false, 2.0)
		var text := ""
		if here and _listening:
			text = "Confirm swap" if _pending != null else ("Press input" if Controls.is_pad_profile(profile) else "Press a key")
		elif i < events.size():
			text = Controls.event_label(events[i], family)
		elif here:
			text = "Add"
		elif i == 0 and action == "discard":
			text = "Combined"
		if here and _listening:
			draw_rect(c, T.RED)
		draw_text(text, Vector2(c.position.x + 8, 0), c.size.x - 16, HORIZONTAL_ALIGNMENT_CENTER, T.PAPER if here else col, &"body")
