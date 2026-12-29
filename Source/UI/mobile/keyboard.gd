extends "res://UI/widgets/modal.gd"
## Used when a device has no active soft input method. Changes stay here until
## the player chooses Done, so system Back never edits a profile or sends text.
const LETTERS := ["1234567890", "qwertyuiop", "asdfghjkl-", "zxcvbnm"]
const SYMBOLS := ["!@#$%^&*()", "[]{}<>+=_|", ".,:;?'/~`-", "1234567"]
var draft := LineEdit.new()
var _keys: Array[Button] = []
var _caps := false
var _code := false
var _symbols := false
var _shift: Button
var _mode: Button


func build(field: LineEdit) -> void:
	setup("", "", [], 1520)
	content.add_theme_constant_override(&"separation", 14)
	draft.placeholder_text = field.placeholder_text
	draft.max_length = field.max_length
	draft.secret = field.secret
	draft.virtual_keyboard_enabled = false
	draft.context_menu_enabled = false
	draft.alignment = HORIZONTAL_ALIGNMENT_CENTER
	draft.custom_minimum_size.y = 104
	draft.add_theme_font_size_override(&"font_size", 42)
	draft.text = field.text
	draft.caret_column = field.caret_column
	if field.has_selection():
		draft.select(field.get_selection_from_column(), field.get_selection_to_column())
	draft.text_submitted.connect(func(_value: String) -> void: _answer(true))
	content.add_child(draft)
	_first = draft
	_code = field.get_meta(&"uppercase", false)
	_caps = _code or draft.text.is_empty()
	for i in LETTERS.size():
		var row := T.hbox(12)
		content.add_child(row)
		if i == 3:
			_shift = _key(row, "Shift", _toggle_shift, 1.5)
		for ch in LETTERS[i]:
			var btn := _key(row, ch, _type.bind(_keys.size()))
			_keys.append(btn)
		if i == 3:
			_key(row, "Erase", _erase, 1.5)
	var actions := T.hbox(12)
	content.add_child(actions)
	_mode = _key(actions, "#+=", _toggle_symbols)
	_key(actions, "Paste", _paste)
	_key(actions, "Space", draft.insert_text_at_caret.bind(" "), 3)
	_key(actions, "Clear", draft.clear)
	_key(actions, "Cancel", _answer.bind(false), 1.2)
	_key(actions, "Done", _answer.bind(true), 1.4, true)
	_labels()


func _key(row: HBoxContainer, label: String, action: Callable, weight := 1.0, primary := false) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = FOCUS_NONE
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.size_flags_stretch_ratio = weight
	b.custom_minimum_size.y = 104
	b.add_theme_font_override(&"font", T.font(&"strong"))
	b.add_theme_font_size_override(&"font_size", 45 if label.length() == 1 else 36)
	b.add_theme_stylebox_override(&"normal", T.outlined(T.RED if primary else T.INK_3, T.RED if primary else T.LINE, 2, 6, 4))
	b.add_theme_stylebox_override(&"hover", T.outlined(T.RED if primary else T.INK_4, T.PAPER_DIM, 2, 6, 4))
	b.add_theme_stylebox_override(&"pressed", T.outlined(T.RED_DEEP, T.RED_HOT, 2, 6, 4))
	b.pressed.connect(action)
	row.add_child(b)
	return b


func _labels() -> void:
	var chars := "".join(SYMBOLS if _symbols else LETTERS)
	for i in _keys.size():
		_keys[i].text = chars[i].to_upper() if _caps else chars[i]
	_mode.text = "ABC" if _symbols else "#+="
	_shift.text = "ABC" if _symbols else ("abc" if _caps else "ABC")


func _toggle_shift() -> void:
	if _symbols:
		_symbols = false
	else:
		_caps = not _caps
	_labels()


func _toggle_symbols() -> void:
	_symbols = not _symbols
	_labels()


func _type(i: int) -> void:
	var ch := _keys[i].text
	draft.insert_text_at_caret(ch)
	if _caps and not _code and ch.to_lower() != ch:
		_toggle_shift()


func _erase() -> void:
	if draft.has_selection():
		draft.delete_text(draft.get_selection_from_column(), draft.get_selection_to_column())
	else:
		draft.delete_char_at_caret()


func _paste() -> void:
	draft.insert_text_at_caret(DisplayServer.clipboard_get().replace("\n", " ").replace("\r", ""))
