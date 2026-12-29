extends Control
## Room code entry with six cells. Type or paste (Ctrl+V) on a keyboard. On a gamepad: left and right pick
## the cell, up and down change the letter, accept moves on.

const T := preload("res://UI/theme/ui_theme.gd")
const ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const LENGTH := 6
const CELL := Vector2(104, 132)
const GAP := 14.0

signal completed(code: String)
signal code_changed(code: String)

var cells: PackedStringArray = PackedStringArray(["", "", "", "", "", ""])
var cursor := 0
var _blink := 0.0
var _mobile_edit: LineEdit


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_IBEAM
	custom_minimum_size = Vector2(CELL.x * LENGTH + GAP * (LENGTH - 1) + 24, CELL.y)


func _ready() -> void:
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	if T.mobile:
		# A real LineEdit gives Android IME composition, paste, delete and submit.
		# The six-cell rendering stays available to connected gamepads.
		_mobile_edit = LineEdit.new()
		_mobile_edit.set_meta(&"uppercase", true)
		_mobile_edit.placeholder_text = "Tap to enter code"
		_mobile_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_mobile_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
		_mobile_edit.add_theme_font_override(&"font", T.font(&"display"))
		_mobile_edit.add_theme_font_size_override(&"font_size", 62)
		_mobile_edit.clear_button_enabled = true
		_mobile_edit.focus_mode = FOCUS_CLICK
		add_child(T.full(_mobile_edit))
		_mobile_edit.text_changed.connect(func(value: String) -> void:
			var clean := ""
			for ch in value.to_upper():
				if ALPHABET.contains(ch) and clean.length() < LENGTH:
					clean += ch
			if clean.is_empty():
				clear()
			else:
				set_code(clean))
		_mobile_edit.text_submitted.connect(func(_value: String) -> void:
			if is_complete():
				completed.emit(code()))
		_mobile_edit.visible = not App.using_gamepad()
		App.device_kind_changed.connect(func(pad: bool) -> void:
			var editing := _mobile_edit.has_focus()
			_mobile_edit.visible = not pad
			if pad and is_visible_in_tree() and editing:
				grab_focus()
			queue_redraw())


func code() -> String:
	return "".join(cells)


func is_complete() -> bool:
	return code().length() == LENGTH


func clear() -> void:
	cells = PackedStringArray(["", "", "", "", "", ""])
	cursor = 0
	_changed()


## Accepts pasted text with spaces or dashes and ignores letters a code never contains.
func set_code(text: String) -> void:
	var out := ""
	for ch in text.to_upper():
		if ALPHABET.contains(ch) and out.length() < LENGTH:
			out += ch
	if out == "":
		return
	for i in LENGTH:
		cells[i] = out[i] if i < out.length() else ""
	cursor = mini(out.length(), LENGTH - 1)
	_changed()


func _changed() -> void:
	if _mobile_edit and _mobile_edit.text != code():
		var caret := _mobile_edit.caret_column
		_mobile_edit.text = code()
		_mobile_edit.caret_column = caret if _mobile_edit.has_focus() else code().length()
	queue_redraw()
	code_changed.emit(code())


func _process(delta: float) -> void:
	if has_focus():
		var before := _blink < 0.5
		_blink = fmod(_blink + delta, 1.0)
		if before != (_blink < 0.5):
			queue_redraw()


func _cell_rect(i: int) -> Rect2:
	var x := i * (CELL.x + GAP) + (24.0 if i >= 3 else 0.0)
	return Rect2(Vector2(x, 0), CELL)


func _gui_input(e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	if mb != null and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			grab_focus()
			for i in LENGTH:
				if _cell_rect(i).has_point(mb.position):
					cursor = i
			queue_redraw()
		return
	if e.is_action_pressed(&"ui_paste"):
		set_code(DisplayServer.clipboard_get())
		accept_event()
		return
	var k := e as InputEventKey
	if k != null and k.pressed and not k.ctrl_pressed and not k.meta_pressed:
		if k.keycode == KEY_BACKSPACE:
			if cells[cursor] == "" and cursor > 0:
				cursor -= 1
			cells[cursor] = ""
			_changed()
			accept_event()
			return
		if k.keycode == KEY_DELETE:
			cells[cursor] = ""
			_changed()
			accept_event()
			return
		if k.unicode > 32:
			# Letters never leave this control, so W, A, S and D type instead of moving the focus.
			var ch := String.chr(k.unicode).to_upper()
			if ALPHABET.contains(ch):
				cells[cursor] = ch
				cursor = mini(cursor + 1, LENGTH - 1)
				AudioDirector.play_ui(&"move")
				_changed()
			accept_event()
			return
	if e.is_action_pressed(&"ui_left", true):
		cursor = maxi(cursor - 1, 0)
		queue_redraw()
		accept_event()
	elif e.is_action_pressed(&"ui_right", true):
		cursor = mini(cursor + 1, LENGTH - 1)
		queue_redraw()
		accept_event()
	elif App.using_gamepad() and e.is_action_pressed(&"ui_up", true):
		_spin(1)
		accept_event()
	elif App.using_gamepad() and e.is_action_pressed(&"ui_down", true):
		_spin(-1)
		accept_event()
	elif e.is_action_pressed(&"ui_accept"):
		if is_complete():
			completed.emit(code())
		elif cells[cursor] != "" and cursor < LENGTH - 1:
			cursor += 1
			queue_redraw()
		accept_event()


func _spin(dir: int) -> void:
	var i := ALPHABET.find(cells[cursor]) if cells[cursor] != "" else (-1 if dir > 0 else 0)
	cells[cursor] = ALPHABET[posmod(i + dir, ALPHABET.length())]
	AudioDirector.play_ui(&"move")
	_changed()


func _draw() -> void:
	if _mobile_edit and _mobile_edit.visible:
		return
	var f := T.font(&"poster")
	for i in LENGTH:
		var r := _cell_rect(i)
		var here := has_focus() and i == cursor
		draw_rect(r, T.INK_4 if here else T.INK)
		draw_rect(r, T.PAPER if here else T.LINE, false, 3.0 if here else 2.0)
		if cells[i] != "":
			var w := f.get_string_size(cells[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 76).x
			draw_string(f, Vector2(r.position.x + (r.size.x - w) * 0.5, r.get_center().y + (f.get_ascent(76) - f.get_descent(76)) * 0.5), cells[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 76, T.PAPER)
		elif here and _blink < 0.5:
			draw_rect(Rect2(r.position.x + 30, r.end.y - 34, r.size.x - 60, 5), T.RED)
		else:
			draw_rect(Rect2(r.position.x + 36, r.end.y - 32, r.size.x - 72, 3), T.LINE)
		if here and App.using_gamepad():
			var c := r.position.x + r.size.x * 0.5
			draw_colored_polygon(PackedVector2Array([Vector2(c, 8), Vector2(c + 9, 18), Vector2(c - 9, 18)]), T.PAPER)
			draw_colored_polygon(PackedVector2Array([Vector2(c, r.end.y - 8), Vector2(c + 9, r.end.y - 18), Vector2(c - 9, r.end.y - 18)]), T.PAPER)
