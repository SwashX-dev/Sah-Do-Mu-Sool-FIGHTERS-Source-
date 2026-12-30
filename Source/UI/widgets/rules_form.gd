extends VBoxContainer
## Full host rules, with bounded scrolling that follows keyboard/controller focus.

const T := preload("res://UI/theme/ui_theme.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Model := preload("res://Scripts/meta/match_rules.gd")
const Proto := preload("res://Networking/protocol.gd")
const Btn := preload("res://UI/widgets/button.gd")
const Modal := preload("res://UI/widgets/modal.gd")
const Field := preload("res://UI/widgets/text_field.gd")
const Picker := preload("res://UI/widgets/arena_picker.gd")
const Book := preload("res://Scripts/meta/arena_book.gd")

const ARENA_MODES := [["host", "Host selects"], ["vote", "Players vote"], ["random", "Random"]]
const ARENA_POOLS := [["all", "All arenas"], ["favorites", "Host's favorites"], ["custom", "Custom map pool"], ["competitive", "Competitive maps only"]]

signal rules_changed(settings: Dictionary)
signal preset_applied(id: String)

var rules: Dictionary = Model.DEFAULTS.duplicate()
## A room starts with custom fighters switched off, an offline match with them allowed.
var online := false
var requested_slots := 0
var viewport_height := 356.0
var _rows: Dictionary = {}
var _list: VBoxContainer
var _scroll: ScrollContainer
var _editable := true
var _preset := "custom"
var _actions: HBoxContainer
var _apply: Button
var _delete: Button
var _maps: Button


static func arena_options() -> Array:
	var out: Array = []
	for id in Content.arena_ids():
		out.append([id, str(Content.arena(id).get("name", id.capitalize()))])
	if out.is_empty():
		out.append(["dojo", "Sah Do Mu Sul • O'Fallon"])
	out.append(["random", "Random arena"])
	return out


static func time_text(seconds: int) -> String:
	return "No limit" if seconds <= 0 else "%d:%02d" % [seconds / 60, seconds % 60]


static func george_text(mode: int) -> String:
	return str({0: "off", 1: "ON (no Master George)", 2: "ON (no Georges)"}[clampi(mode, 0, 2)])


static func summary(settings: Dictionary, room: bool = false) -> String:
	var r := Model.normalize(settings, room)
	var arena := str(r.arena)
	for o: Array in arena_options():
		if o[0] == arena:
			arena = o[1]
	if room and r.arena_mode != "host":
		var pool: String = {"all": "", "favorites": ", host's favorites", "custom": ", custom map pool", "competitive": ", competitive maps"}[r.arena_pool]
		arena = ("Arena vote" if r.arena_mode == "vote" else "Random arena") + (" on three maps" if r.arena_mode == "vote" and r.arena_count == 3 else "") + pool
	return "%d %s  /  %s  /  %s\nWeapons %s  /  Ultimates %s  /  Rarity %s  /  Gear bonuses %s  /  Friendly fire %s\nNo George Mode %s  /  Custom fighters %s" % [
		r.stocks, "stock" if r.stocks == 1 else "stocks", time_text(r.time), arena,
		"on" if r.weapons else "OFF", "on" if r.ultimates else "off", "off" if r.balanced else "on",
		"on" if r.bonuses else "off", "on" if r.friendly_fire else "off",
		george_text(r.no_george), "allowed" if r.custom_fighters else "not allowed"]


func _init() -> void:
	add_theme_constant_override(&"separation", 8)


func load_rules(settings: Dictionary, editable: bool = true) -> void:
	rules = Model.normalize(settings, online)
	_editable = editable
	if _rows.is_empty():
		_list = T.vbox(0)
		_scroll = T.scroll(_list)
		_scroll.custom_minimum_size.y = viewport_height
		_scroll.focus_mode = Control.FOCUS_ALL
		_scroll.focus_entered.connect(func() -> void:
			if _editable:
				(_rows.weapons as Control).grab_focus())
		add_child(_scroll)
		_row("weapons", "Weapons", [[true, "On"], [false, "Off - unarmed"]])
		# Browsing must not broadcast changes or add five CPUs on the way to another preset.
		var presets := Cycler.make("Ruleset", _options(), _preset, func(id: String) -> void:
			_preset = id
			_refresh()) as Cycler
		_rows.preset = presets
		_list.add_child(presets)
		_actions = T.hbox(6)
		_list.add_child(_actions)
		_apply = Btn.make("Apply", &"secondary", func() -> void: _apply_preset(_preset))
		_delete = Btn.make("Delete", &"ghost", _delete_preset)
		for button: Button in [_apply, Btn.make("Save rules", &"secondary", _save_preset), _delete]:
			button.clip_text = true
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.add_theme_font_size_override(&"font_size", mini(T.fs(&"button"), 26))
			_actions.add_child(button)
		_row("no_george", "No George Mode", Model.GEORGE_MODES)
		_row("custom_fighters", "Custom fighters", Model.CUSTOM_MODES)
		_row("ultimates", "Ultimates", [[true, "On"], [false, "Off"]])
		_row("balanced", "Rarity bonuses", [[false, "On"], [true, "Off - equal stats"]])
		_row("bonuses", "Gear bonuses", [[true, "On"], [false, "Off - cosmetics only"]])
		_row("friendly_fire", "Friendly fire", [[false, "Off"], [true, "On"]])
		var stocks: Array = []
		for i in range(1, 11):
			stocks.append([i, str(i)])
		_row("stocks", "Stocks", stocks)
		_row("time", "Time limit", [[180, "3:00"], [300, "5:00"], [420, "7:00"], [480, "8:00"], [600, "10:00"], [0, "No limit"]])
		if online:
			_row("arena_mode", "Arena choice", ARENA_MODES)
		_row("arena", "Arena", arena_options())
		if online:
			_row("arena_pool", "Map pool", ARENA_POOLS)
			_maps = Btn.make("", &"secondary", _choose_maps)
			_list.add_child(_maps)
			_row("arena_fresh", "Recently played maps", [[false, "Allowed"], [true, "Avoid"]])
			_row("arena_count", "Maps to vote on", [[0, "The whole pool"], [3, "Three random maps"]])
			_row("vote_time", "Voting time", Proto.VOTE_TIMES.map(func(s: int) -> Array: return [s, "%d s" % s]))
		var levels: Array = []
		for id: String in Model.LEVELS:
			levels.append([id, id.capitalize()])
		_row("difficulty", "CPU level", levels)
		_row("weapon_interval", "New weapon", [[10, "Every 10 s"], [20, "Every 20 s"], [30, "Every 30 s"]])
		_list.add_child(T.paragraph("Choose a slot to set its team, fighter and CPU level. Turning gear bonuses off keeps cosmetics.", 0, &"small", T.PAPER_MUTE))
	_refresh()


func _refresh() -> void:
	_actions.visible = _editable
	_apply.disabled = _preset == "custom"
	_delete.visible = _preset.begins_with("slot_")
	for key: String in _rows:
		var c: Cycler = _rows[key]
		if key == "preset":
			c.select(_preset)
		else:
			# Preserve legacy custom durations that are not among the quick choices.
			if key == "time" and not c.options.any(func(o: Array) -> bool: return int(o[0]) == int(rules.time)):
				c.options.append([rules.time, time_text(rules.time)])
			c.select(rules[key])
		c.disabled = not _editable or (key == "weapon_interval" and not rules.weapons) or (online and _arena_row_unused(key))
	if _maps != null:
		_maps.visible = rules.arena_mode != "host" and rules.arena_pool == "custom"
		_maps.disabled = not _editable
		_maps.text = "Choose maps (%s)" % ("all" if rules.arena_list.is_empty() else str(rules.arena_list.size()))


func _arena_row_unused(key: String) -> bool:
	match key:
		"arena": return rules.arena_mode != "host"
		"arena_pool", "arena_fresh": return rules.arena_mode == "host"
		"arena_count", "vote_time": return rules.arena_mode != "vote"
	return false


func _choose_maps() -> void:
	var list: Variant = await Picker.choose(rules.arena_list)
	if not list is Array or not _editable or not is_inside_tree():
		return
	rules.arena_list = list
	_preset = "custom"
	_refresh()
	rules_changed.emit(rules.duplicate(true))


func _options() -> Array:
	var options := [["custom", "Custom"]]
	for i in range(1, Model.PRESET_SLOTS + 1):
		var record := Model.saved_preset(i, online)
		if not record.is_empty():
			options.append(["slot_%d" % i, "%d · %s" % [i, record.name]])
	options.append_array(Model.PRESETS)
	return options


func _save_preset() -> void:
	if not _editable:
		return
	var selected := _preset.trim_prefix("slot_").to_int() if _preset.begins_with("slot_") else 0
	var slots := []
	for i in range(1, Model.PRESET_SLOTS + 1):
		var record := Model.saved_preset(i, online)
		slots.append([i, "%d · %s" % [i, record.get("name", "Empty")]])
		if selected == 0 and record.is_empty():
			selected = i
	var snapshot := rules.duplicate()
	var dialog := Modal.new()
	dialog.setup("Save current rules", "Use these rules offline or in a private room. Players and teams stay separate.",
		[["Save", true, &"primary"], ["Cancel", false]], 780)
	var field := Field.make("Optional name", Model.PRESET_NAME_LIMIT)
	var picker := Cycler.make("Save slot", slots, maxi(1, selected)) as Cycler
	dialog.content.add_child(picker)
	dialog.content.add_child(field)
	dialog._first = picker
	App.push_modal(dialog)
	var accepted: Variant = await dialog.answered
	var slot := int(picker.value())
	var title := field.text.strip_edges()
	App.close_modal(dialog)
	if accepted != true or not _editable:
		return
	var previous := Model.saved_preset(slot, online)
	if not previous.is_empty():
		if not await App.confirm("Replace preset?", "Replace %s with the current rules?" % previous.name, "Replace"):
			return
		if title.is_empty():
			title = previous.name
	if not _editable:
		return
	if not Model.save_preset(slot, title, snapshot, online):
		App.toast("Could not save preset.")
		return
	_rows.preset.options = _options()
	_preset = "slot_%d" % slot
	_refresh()
	App.toast("Saved %s" % Model.saved_preset(slot, online).name)


func _delete_preset() -> void:
	if not _editable or not _preset.begins_with("slot_"):
		return
	var slot := _preset.trim_prefix("slot_").to_int()
	var record := Model.saved_preset(slot, online)
	if record.is_empty() or not await App.confirm("Delete preset?", "Remove %s from your saved rules?" % record.name, "Delete"):
		return
	if not _editable:
		return
	if not Model.delete_preset(slot):
		App.toast("Could not delete preset.")
		return
	_rows.preset.options = _options()
	_preset = "custom"
	_refresh()


func _row(key: String, label_text: String, options: Array) -> void:
	var c := Cycler.make(label_text, options, rules[key], func(value: Variant) -> void:
		if not _editable:
			return
		rules[key] = value
		if key == "arena_pool" and value == "favorites":
			rules.arena_list = Book.favorites(Save)
			if rules.arena_list.is_empty():
				App.toast("You have no favorite arenas yet, so all of them are used. Mark some during a vote.")
		_preset = "custom"
		_refresh()
		rules_changed.emit(rules.duplicate(true))) as Cycler
	_rows[key] = c
	_list.add_child(c)


func _apply_preset(id: String) -> void:
	if not _editable:
		return
	if id == "custom":
		_preset = id
		_refresh()
		return
	rules = Model.preset(id, rules, online)
	_preset = id
	requested_slots = 6 if id == "chaos" else 0
	_refresh()
	rules_changed.emit(rules.duplicate(true))
	preset_applied.emit(id)
	if is_inside_tree():
		App.toast("Rules applied")
