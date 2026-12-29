extends Control
## Left-side overlay. The live stage remains visible while mixing a color.
const T = preload("res://UI/theme/ui_theme.gd")
const Panel2 = preload("res://UI/widgets/panel.gd")
const Tools = preload("res://UI/Screens/creator_tools.gd")

signal picked(key: String, value: String)
signal preview(hex: String)
signal dismissed

const MAX_SAVED := 12
static var copied := ""
var _first: Control
var _list: VBoxContainer
var _filter: LineEdit
var _items: Array
var _owned: CheckButton
var _key := ""
var _sample: ColorRect
var _hex: LineEdit
var _rgb: Array[LineEdit] = []
var _sliders: Array[HSlider] = []
var _apply: Button
var _paste: Button
var _save: Button
var _swatches: GridContainer
var _status: Label
var _current := ""
var _closed := false


func _panel(title: String) -> VBoxContainer:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(T.INK, 0.33)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(T.full(shade))
	var col := T.vbox(12)
	var panel := Panel2.make(col, &"full", Vector2(26, 24))
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_top = 26 if T.mobile else 86
	panel.offset_bottom = -26 if T.mobile else -86
	panel.offset_left = T.MARGIN_X - 8
	panel.offset_right = T.MARGIN_X + (788 if T.mobile else 578)
	add_child(panel)
	col.add_child(Tools.line(title.to_upper(), T.GOLD, &"label"))
	return col


func first_focus() -> Control:
	return _first


func _input(event: InputEvent) -> void:
	if _closed or not is_visible_in_tree() or event.is_echo():
		return
	if event.is_action_pressed(&"ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		cancel()


func cancel() -> void:
	if _closed:
		return
	_closed = true
	App.close_modal(self)
	dismissed.emit()


func _pick(key: String, value: String) -> void:
	if _closed:
		return
	_closed = true
	App.close_modal(self)
	picked.emit(key, value)


func catalog(items: Array) -> void:
	var col := _panel("Cosmetics")
	_items = items
	_filter = Tools.field("Search by name or category", 42)
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(_search)
	_filter.text_submitted.connect(func(_query: String) -> void:
		if _list.get_child(0) is Button:
			_list.get_child(0).grab_focus())
	col.add_child(_filter)
	_owned = CheckButton.new()
	_owned.text = "Owned only"
	_owned.button_pressed = true
	_owned.add_theme_font_size_override(&"font_size", 24)
	_owned.toggled.connect(func(_on: bool) -> void: _search(_filter.text))
	col.add_child(_owned)
	_list = T.vbox(6)
	col.add_child(T.scroll(_list))
	col.add_child(Tools.button("Back", cancel))
	_first = _filter
	_search("")


func _search(query: String) -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for item: Dictionary in _items:
		if _owned.button_pressed and not item.owned:
			continue
		if not query.strip_edges().is_empty() and item.title.findn(query.strip_edges()) < 0:
			continue
		var b := Tools.button(item.title, _pick.bind(item.key, item.id))
		b.clip_text = true
		b.tooltip_text = item.title
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_list.add_child(b)
	if _list.get_child_count() == 0:
		_list.add_child(T.paragraph("No matching items. Try another name or include shop previews.", 0, &"small"))
	(_list.get_parent() as ScrollContainer).scroll_vertical = 0


func color_editor(key: String, title: String, initial: Color) -> void:
	_key = key
	var col := _panel(title + "  /  Color")
	_sample = ColorRect.new()
	_sample.custom_minimum_size.y = 76
	col.add_child(_sample)
	var row := T.hbox(12)
	col.add_child(row)
	row.add_child(T.label("HEX", &"small"))
	_hex = Tools.field("#RRGGBB", 7)
	_hex.text_changed.connect(_parse_hex)
	_hex.text_submitted.connect(_parse_hex)
	row.add_child(_hex)
	_first = _hex
	for i in 3:
		var channel := T.hbox(12)
		col.add_child(channel)
		var letter := T.label(["R", "G", "B"][i], &"label")
		letter.custom_minimum_size.x = 40
		letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		channel.add_child(letter)
		var slider := HSlider.new()
		slider.max_value = 255
		slider.step = 1
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value_changed.connect(_slide.bind(i))
		_sliders.append(slider)
		channel.add_child(slider)
		var value := Tools.field("0", 3)
		value.custom_minimum_size.x = 136 if T.mobile else 110
		if T.mobile:
			value.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		value.size_flags_horizontal = Control.SIZE_FILL
		value.text_changed.connect(_parse_rgb)
		value.text_submitted.connect(_parse_rgb)
		_rgb.append(value)
		channel.add_child(value)
	var tools := T.hbox(10)
	col.add_child(tools)
	tools.add_child(Tools.button("Copy", _copy))
	_paste = Tools.button("Paste", func() -> void: _set_color(copied))
	_paste.disabled = copied.is_empty()
	tools.add_child(_paste)
	_save = Tools.button("Save color", _save_preset)
	tools.add_child(_save)
	col.add_child(Tools.line("SAVED COLORS", T.PAPER_DIM, &"label"))
	_swatches = GridContainer.new()
	_swatches.columns = 6
	_swatches.add_theme_constant_override(&"h_separation", 10)
	_swatches.add_theme_constant_override(&"v_separation", 10)
	col.add_child(_swatches)
	_refresh_swatches()
	_status = T.paragraph("", 0, &"small")
	col.add_child(_status)
	col.add_child(T.grow())
	var actions := T.hbox(10)
	_apply = Tools.button("Apply color", func() -> void: _pick(_key, _current), true)
	actions.add_child(_apply)
	actions.add_child(Tools.button("Back", cancel))
	col.add_child(actions)
	_set_color("#" + initial.to_html(false))


func _invalid(message: String) -> void:
	_status.text = message
	_apply.disabled = true
	_save.disabled = true


func _parse_hex(value: String) -> void:
	var code := "#" + value.strip_edges().trim_prefix("#")
	if code.length() == 7 and Color.html_is_valid(code):
		_set_color(code, _hex)
	else:
		_invalid("Use six hexadecimal digits, for example #245A76.")


func _parse_rgb(_text: String) -> void:
	var color := Color.BLACK
	for i in 3:
		var value := _rgb[i].text
		if not value.is_valid_int() or value.to_int() < 0 or value.to_int() > 255:
			_invalid("Enter a number from 0 to 255 for each channel.")
			return
		color[i] = value.to_float() / 255.0
	_set_color("#" + color.to_html(false), get_viewport().gui_get_focus_owner())


func _slide(value: float, i: int) -> void:
	var color := Color.html(_current)
	color[i] = value / 255.0
	_set_color("#" + color.to_html(false))


func _set_color(value: String, source: Control = null) -> void:
	_current = value.to_lower()
	_sample.color = Color.html(_current)
	if source != _hex:
		_hex.text = _current.to_upper()
	for i in 3:
		var channel := roundi(_sample.color[i] * 255)
		if source != _rgb[i]:
			_rgb[i].text = str(channel)
		_sliders[i].set_value_no_signal(channel)
	_status.text = "Save up to 12 colors across all your fighters."
	_apply.disabled = false
	_save.disabled = false
	preview.emit(_current)


func _copy() -> void:
	copied = _current
	_paste.disabled = false
	_status.text = "Copied %s. Choose Paste on another color." % copied.to_upper()


static func saved_colors() -> Array:
	var result := []
	var raw: Variant = Save.profile.get("custom_fighters", {}).get("colors")
	if raw is Array:
		for value: Variant in raw:
			if value is String and value.length() == 7 and value.begins_with("#") and Color.html_is_valid(value):
				result.append(value)
				if result.size() == MAX_SAVED:
					break
	return result


func _save_preset() -> void:
	var colors := saved_colors()
	colors.erase(_current)
	colors.push_front(_current)
	if colors.size() > MAX_SAVED:
		colors.pop_back()
	var before: Dictionary = Save.profile.duplicate(true)
	var state: Dictionary = Save.profile.get("custom_fighters", {}).duplicate(true)
	state["colors"] = colors
	Save.profile["custom_fighters"] = state
	if not Save.commit():
		Save.profile = before
		_status.text = "Color could not be saved."
		return
	_status.text = "Saved %s to your palette." % _current.to_upper()
	_refresh_swatches()


func _refresh_swatches() -> void:
	for child in _swatches.get_children():
		_swatches.remove_child(child)
		child.queue_free()
	for value: String in saved_colors():
		var chip := Button.new()
		chip.tooltip_text = value.to_upper()
		chip.custom_minimum_size = Vector2(77, 50)
		chip.pressed.connect(_set_color.bind(value))
		for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
			var border := T.LINE if state == &"normal" else T.PAPER
			chip.add_theme_stylebox_override(state, T.outlined(Color.html(value), border, 4))
		_swatches.add_child(chip)
