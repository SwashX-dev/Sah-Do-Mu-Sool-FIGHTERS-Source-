extends "res://UI/widgets/screen.gd"
## A private entry field and controller keypad. Never echo the code in a result,
## clipboard write, toast, navigation argument or diagnostic.

const Service := preload("res://Scripts/promo/redemption.gd")
const Field := preload("res://UI/widgets/text_field.gd")
const HINT := "Type or paste your code. Spaces and dashes are optional."
const ERRORS := {
	"invalid": "We couldnâ€™t find that code. Check all 28 characters and try again.",
	"used": "Youâ€™ve already used this code.",
	"early": "This code isnâ€™t active yet.",
	"expired": "This code has expired.",
	"disabled": "This code is no longer available.",
	"account": "This code belongs to another account.",
	"offline": "This code needs online account verification. Try again when the service is available.",
	"limit": "This code has reached its redemption limit.",
	"content": "This reward is unavailable. Check for a game update.",
	"full": "Make room for the full reward by spending coins or using crate tokens first.",
	"busy": "Another transaction is in progress. Try again in a moment.",
	"save": "Your reward couldnâ€™t be saved. Check your save and try the same code again.",
}

var _service := Service.new()
var _field: LineEdit
var _counter: Label
var _status: Label
var _scroll: ScrollContainer
var _redeem: Button
var _back: Button
var _keys: GridContainer
var _busy := false


func _ready() -> void:
	bg = &"dim"
	header("Redeem Code", true)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])
	var row := T.hbox(48)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	body().add_child(row)
	var form := T.vbox(20)
	var panel := Panel2.make(form, &"top", Vector2(40, 36))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_FILL
	panel.set(&"accent", T.RED)
	row.add_child(panel)
	var heading := T.hbox()
	heading.add_child(T.label("Your code", &"h2"))
	heading.add_child(T.grow())
	_counter = T.label("", &"num", T.PAPER_DIM)
	heading.add_child(_counter)
	form.add_child(heading)
	# Leave a sentinel character beyond the service limit so a truncated paste
	# cannot accidentally become a valid code.
	_field = Field.make("Enter a private code", Service.INPUT_LIMIT + 1)
	_field.secret = true
	_field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
	_field.context_menu_enabled = false
	_field.text_changed.connect(_changed)
	_field.text_change_rejected.connect(_overflow)
	_field.text_submitted.connect(func(_value: String) -> void: _submit())
	form.add_child(_field)
	var actions := T.hbox(16)
	_redeem = Btn.make("Redeem", &"primary", _submit)
	_redeem.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_redeem.set(&"press_sound", &"")
	actions.add_child(_redeem)
	actions.add_child(Btn.make("Paste", &"secondary", _paste))
	_back = Btn.make("Back", &"secondary", App.back)
	_back.set(&"press_sound", &"")
	actions.add_child(_back)
	form.add_child(actions)
	form.add_child(Belt.make())
	_status = T.paragraph("", 0, &"body")
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll = T.scroll(_status)
	_scroll.custom_minimum_size.y = 192
	form.add_child(_scroll)
	_keypad(row)
	_changed("")


func _keypad(row: HBoxContainer) -> void:
	var pad := T.vbox(20)
	var panel := Panel2.make(pad, &"top", Vector2(32, 36))
	panel.custom_minimum_size.x = 776
	panel.size_flags_vertical = Control.SIZE_FILL
	row.add_child(panel)
	pad.add_child(T.label("Keypad", &"h2"))
	_keys = GridContainer.new()
	_keys.columns = 8
	_keys.add_theme_constant_override(&"h_separation", 14)
	_keys.add_theme_constant_override(&"v_separation", 14)
	pad.add_child(_keys)
	# Alphabetical order, with numbers in the last row.
	for ch: String in Service.ALPHABET.substr(8) + Service.ALPHABET.left(8):
		var key := Btn.make(ch, &"secondary", _append.bind(ch))
		key.set(&"press_sound", &"move")
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_keys.add_child(key)
		for style: StringName in [&"normal", &"hover", &"pressed"]:
			var box := key.get_theme_stylebox(style).duplicate() as StyleBoxFlat
			box.content_margin_left = 4
			box.content_margin_right = 4
			key.add_theme_stylebox_override(style, box)
	var actions := T.hbox(16)
	for button: Button in [Btn.make("Erase", &"secondary", _erase), Btn.make("Clear", &"secondary", _clear)]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(button)
	pad.add_child(actions)


func enter(_args: Dictionary) -> void:
	AudioDirector.play_music(&"menu")


func first_focus() -> Control:
	return _keys.get_child(0) if App.using_gamepad() else _field


func leave() -> void:
	_field.text = ""


func handle_back() -> bool:
	return _busy


func _count(value: String) -> int:
	var count := 0
	for ch: String in value:
		if ch not in ["-", " ", "\t", "\r", "\n"]:
			count += 1
	return count


func _changed(value: String) -> void:
	var length := _count(value)
	_counter.text = "%d / %d" % [length, Service.LENGTH]
	_redeem.disabled = _busy or length == 0
	_message(HINT, T.PAPER_DIM)


func _message(value: String, color := T.PAPER) -> void:
	_status.add_theme_color_override(&"font_color", color)
	_status.text = value
	_scroll.scroll_vertical = 0


func _append(ch: String) -> void:
	if _busy or _count(_field.text) >= Service.LENGTH:
		return
	_field.text += ch
	_changed(_field.text)
	if _count(_field.text) == Service.LENGTH:
		_redeem.grab_focus()


func _erase() -> void:
	if not _busy:
		_field.text = _field.text.rstrip("- \t\r\n").left(-1)
		_changed(_field.text)


func _clear() -> void:
	if not _busy:
		_field.text = ""
		_changed("")


func _overflow(_extra: String) -> void:
	_clear()
	_message("That entry was too long. Paste only your code.")


func _paste() -> void:
	if _busy:
		return
	var value := DisplayServer.clipboard_get()
	if value.length() > Service.INPUT_LIMIT:
		_overflow("")
		return
	_field.text = value
	_changed(value)
	if value.is_empty():
		_message("Copy a code before using Paste.")
	else:
		_redeem.grab_focus()


func _submit() -> void:
	if _busy or _field.text.is_empty():
		return
	var value := _field.text
	_clear()
	_busy = true
	_field.editable = false
	_message("Checking your codeâ€¦", T.PAPER_DIM)
	var result := await _service.redeem(value)
	_busy = false
	_field.editable = true
	if result.ok:
		_message("Reward claimed\n" + "\n".join(result.rewards), T.GOLD)
		AudioDirector.play_ui(&"confirm")
		_back.grab_focus()
	else:
		_message(ERRORS.get(result.reason, ERRORS.invalid))
		AudioDirector.play_ui(&"error")
		first_focus().grab_focus()
