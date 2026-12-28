extends VBoxContainer
## Full host rules, with bounded scrolling that follows keyboard/controller focus.

const T := preload("res://UI/theme/ui_theme.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Model := preload("res://Scripts/meta/match_rules.gd")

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


static func arena_options() -> Array:
	var out: Array = [["random", "Random arena"]]
	for id in Content.arena_ids():
		out.append([id, str(Content.arena(id).get("name", id.capitalize()))])
	if out.size() == 1:
		out.append(["dojo", "Mountain Dojo"])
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
		var presets := Cycler.make("Ruleset", [["custom", "Custom"], ["classic", "Classic"], ["unarmed", "Unarmed"],
			["competitive", "Competitive"], ["chaos", "Chaos - six fighters"]], _preset, _apply_preset) as Cycler
		_rows.preset = presets
		_list.add_child(presets)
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
		_row("arena", "Arena", arena_options())
		var levels: Array = []
		for id: String in Model.LEVELS:
			levels.append([id, id.capitalize()])
		_row("difficulty", "CPU level", levels)
		_row("weapon_interval", "New weapon", [[10, "Every 10 s"], [20, "Every 20 s"], [30, "Every 30 s"]])
		_list.add_child(T.paragraph("Choose a slot to set its team, fighter and CPU level. Turning gear bonuses off keeps cosmetics.", 0, &"small", T.PAPER_MUTE))
	_refresh()


func _refresh() -> void:
	for key: String in _rows:
		var c: Cycler = _rows[key]
		if key == "preset":
			c.select(_preset)
		else:
			# Preserve legacy custom durations that are not among the quick choices.
			if key == "time" and not c.options.any(func(o: Array) -> bool: return int(o[0]) == int(rules.time)):
				c.options.append([rules.time, time_text(rules.time)])
			c.select(rules[key])
		c.disabled = not _editable or (key == "weapon_interval" and not rules.weapons)


func _row(key: String, label_text: String, options: Array) -> void:
	var c := Cycler.make(label_text, options, rules[key], func(value: Variant) -> void:
		if not _editable:
			return
		rules[key] = value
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
