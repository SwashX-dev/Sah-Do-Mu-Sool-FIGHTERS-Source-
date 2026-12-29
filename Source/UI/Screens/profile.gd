extends "res://UI/widgets/screen.gd"
## The public view is for showing this screen locally. It never joins a room or publishes data.
const ProfileData := preload("res://UI/Screens/profile_data.gd")
const Card := preload("res://UI/Screens/profile_card.gd")
const EventsLink := preload("res://UI/Screens/events_link.gd")

var model := ProfileData.new()
var _card := Card.new()
var _links := T.hbox(16)
var _actions := T.hbox(16)
var _details := T.vbox(8)
var _public := false
var _editing := false
var _edit: Button
var _preview: Button
var _privacy: Button
var _picker := {}
var _count: Label
var _picker_focus: Button


func _ready() -> void:
	bg = &"dim"
	var top := header("Player profile")
	top.add_child(_links)
	_links.size_flags_vertical = SIZE_SHRINK_CENTER
	_links.add_child(EventsLink.make())
	_links.add_child(_button("Send gold", App.goto.bind(&"gifts")))
	_links.add_child(_button("Achievements", App.goto.bind(&"achievements")))
	footer([[&"nav", "Navigate"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])


func enter(_args: Dictionary) -> void:
	model.refresh()
	var row := T.hbox(52)
	body(0, 166).add_child(row)
	var stage := T.vbox(16)
	stage.custom_minimum_size.x = 620
	row.add_child(stage)
	stage.add_child(_card)
	stage.add_child(_actions)
	_actions.add_child(_button("Change fighter", App.goto.bind(&"collection"), true))
	_actions.add_child(_button("Equip cosmetics", App.goto.bind(&"shop"), true))
	_details.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(_details)
	_show_profile()


func _button(caption: String, action: Callable, stretch := false, primary := false) -> Button:
	var button := Btn.make(caption, &"primary" if primary else &"secondary", action)
	button.add_theme_font_size_override(&"font_size", mini(T.fs(&"button"), 34))
	button.size_flags_vertical = SIZE_SHRINK_CENTER
	if stretch:
		button.size_flags_horizontal = SIZE_EXPAND_FILL
	return button


func _label(value: String, style: StringName, limit: int, color := T.PAPER) -> Label:
	var label := T.label(value, style, color)
	label.add_theme_font_size_override(&"font_size", mini(T.fs(style), limit))
	label.size_flags_vertical = SIZE_SHRINK_CENTER
	return label


func _clear_details() -> void:
	for child in _details.get_children():
		_details.remove_child(child)
		child.queue_free()
	_picker.clear()


func _show_profile() -> void:
	_clear_details()
	_editing = false
	_links.visible = not _public
	_actions.visible = not _public
	var data := model.card(_public)
	_card.show_card(data)
	var head := T.hbox(16)
	_details.add_child(head)
	head.add_child(_label("PUBLIC VIEW" if _public else "FIGHT RECORD", &"h2", 48))
	head.add_child(T.grow())
	if _public:
		_preview = _button("Return to profile", _toggle_view)
		head.add_child(_preview)
	else:
		head.add_child(_button("Full statistics", App.goto.bind(&"stats")))
	if data.has("stats"):
		var s: Dictionary = data.stats
		_metrics(["Victories", "Matches", "Favorite fighter", "Mastery"], [
			Coins.grouped(s.wins), Coins.grouped(s.matches), s.favorite, "Level %d" % s.mastery])
		_metrics(["Story missions", "Grandmaster", "Minigame wins", "Achievements"], [
			s.story, s.trials, Coins.grouped(s.mini), s.achievements])
	else:
		_details.add_child(_label("Statistics are private", &"body", 29, T.PAPER_DIM))
		_gear_row(data.labels, ["outfit", "badge", "victory"])
		_gear_row(data.labels, ["banner", "frame", "icon"])
	_details.add_child(T.grow())
	var belt := Belt.make(400)
	belt.size_flags_horizontal = SIZE_EXPAND_FILL
	_details.add_child(belt)
	var heading := T.hbox(16)
	_details.add_child(heading)
	heading.add_child(_label("PINNED ACHIEVEMENTS", &"h3", 39))
	heading.add_child(T.grow())
	if not _public:
		_edit = _button("Edit pins", _open_picker, false, true)
		heading.add_child(_edit)
	for i in ProfileData.LIMIT:
		if i < data.pins.size():
			_pin_row(i, data.pins[i])
		elif not _public:
			_pin_row(i, {})
	if _public and data.pins.is_empty():
		_details.add_child(_label("No achievements pinned", &"body", 29, T.PAPER_DIM))
	_details.add_child(T.grow())
	if not _public:
		_details.add_child(_label("Public view shows this card on your screen. Nothing is posted online.", &"small", 26, T.PAPER_DIM))
		var controls := T.hbox(16)
		_details.add_child(controls)
		_privacy = _button(_privacy_label(), _toggle_privacy, true)
		controls.add_child(_privacy)
		_preview = _button("Public view", _toggle_view, true)
		controls.add_child(_preview)
		controls.add_child(_button("Add friend", Friends.open_overlay.bind("requests")))


func _gear_row(labels: Dictionary, slots: Array) -> void:
	var keys: Array = []
	var values: Array = []
	for slot: String in slots:
		keys.append(slot.capitalize())
		values.append(labels.get(slot, "Default"))
	_metrics(keys, values)


func _metrics(keys: Array, values: Array) -> void:
	var row := T.hbox(18)
	row.custom_minimum_size.y = 94
	_details.add_child(row)
	for i in keys.size():
		var col := T.vbox(1)
		col.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(col)
		col.add_child(_label(keys[i], &"small", 26, T.PAPER_DIM))
		var value := _label(str(values[i]), &"h2", 46, T.GOLD if keys[i] == "Victories" else T.PAPER)
		value.clip_text = true
		value.resized.connect(_fit.bind(value))
		col.add_child(value)


func _fit(label: Label) -> void:
	var font := label.get_theme_font(&"font")
	var px := mini(T.fs(&"h2"), 46)
	while px > 17 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > label.size.x:
		px -= 1
	if label.get_theme_font_size(&"font_size") != px:
		label.add_theme_font_size_override(&"font_size", px)


func _pin_row(index: int, pin: Dictionary) -> void:
	var panel := PanelContainer.new()
	var filled := not pin.is_empty()
	panel.add_theme_stylebox_override(&"panel", T.flat(T.INK_4 if filled else T.INK_2, 20, 8))
	panel.custom_minimum_size.y = 64
	_details.add_child(panel)
	var line := T.hbox(24)
	panel.add_child(line)
	line.add_child(_label("%02d" % (index + 1), &"num", 37, T.GOLD if filled else T.PAPER_MUTE))
	line.add_child(_label(pin.get("name", "Empty slot"), &"h3", 37, T.PAPER if filled else T.PAPER_MUTE))
	line.add_child(T.grow())
	if filled:
		line.add_child(_label(str(pin.rarity).to_upper(), &"small", 26, T.GOLD))
	elif index == 0:
		line.add_child(_label("Choose up to three earned achievements", &"small", 25, T.PAPER_DIM))


func _privacy_label() -> String:
	return "Public stats  /  Visible" if model.public_stats() else "Public stats  /  Hidden"


func _toggle_privacy() -> void:
	if model.toggle_stats():
		_privacy.text = _privacy_label()
	else:
		App.toast("Could not save privacy settings.", &"error")


func _toggle_view() -> void:
	_public = not _public
	_show_profile()
	_preview.grab_focus()


func _open_picker() -> void:
	_clear_details()
	_editing = true
	var head := T.hbox(18)
	_details.add_child(head)
	_count = _label("", &"h2", 48)
	head.add_child(_count)
	head.add_child(T.grow())
	var done := _button("Done", _close_picker)
	head.add_child(done)
	var first := done
	if model.earned.is_empty():
		_details.add_child(_label("Earn an achievement to pin it here.", &"body", 32, T.PAPER_DIM))
		first = _button("Browse achievements", App.goto.bind(&"achievements"), false, true)
		_details.add_child(first)
	else:
		_details.add_child(_label("Select to pin or remove. Pins appear in the order you choose.", &"small", 27, T.PAPER_DIM))
		var list := T.vbox(14)
		var scroll := T.scroll(list)
		_details.add_child(scroll)
		for id: String in model.earned:
			var button := _button("", _toggle_pin.bind(id))
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			if _picker.is_empty():
				first = button
			_picker[id] = button
			list.add_child(button)
	_update_picker()
	_picker_focus = first
	first.grab_focus()


func _update_picker() -> void:
	var pins := model.pins()
	_count.text = "SHOWCASE    %d / %d" % [pins.size(), ProfileData.LIMIT]
	for id: String in _picker:
		var index := pins.find(id)
		var button: Button = _picker[id]
		button.text = ("PIN %d     " % (index + 1) if index >= 0 else "+    ") + str(model.earned[id].name)
		button.add_theme_color_override(&"font_color", T.GOLD if index >= 0 else T.PAPER)


func _toggle_pin(id: String) -> void:
	var pins := model.pins()
	if pins.size() == ProfileData.LIMIT and not pins.has(id):
		App.toast("Remove a pin before adding another.")
	elif not model.toggle_pin(id):
		App.toast("Could not save that pin.", &"error")
	else:
		_update_picker()


func _close_picker() -> void:
	_show_profile()
	_edit.grab_focus()


func first_focus() -> Control:
	if _editing:
		return _picker_focus
	return _preview if _public else _edit


func handle_back() -> bool:
	if _editing:
		_close_picker()
	elif _public:
		_toggle_view()
	else:
		return false
	return true
