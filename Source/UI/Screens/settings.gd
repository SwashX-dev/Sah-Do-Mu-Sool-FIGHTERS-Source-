extends "res://UI/widgets/screen.gd"
## All settings in tabs, built from Settings.SPEC, plus button layouts and the profile.
## Also opens as a dialog from the pause menu: set embedded = true before it enters the tree.

const Tabs := preload("res://UI/widgets/tabs.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const SliderRow := preload("res://UI/widgets/slider.gd")
const ToggleRow := preload("res://UI/widgets/toggle.gd")
const BindingRow := preload("res://UI/widgets/binding_row.gd")
const Row := preload("res://UI/widgets/row.gd")
const NamePrompt := preload("res://UI/widgets/name_prompt.gd")
const UpdatePrompt := preload("res://UI/widgets/update_prompt.gd")

const SECTIONS: Array = [["video", "Video"], ["audio", "Audio"], ["controls", "Controls"], ["buttons", "Buttons"], ["accessibility", "Accessibility"], ["online", "Online"], ["game", "Game"]]
## key -> [label, explanation]
const TEXT: Dictionary = {
	"window_mode": ["Display mode", "Borderless fills the screen and switches quickly to other windows."],
	"resolution": ["Window size", "Used in windowed mode. Full-screen modes use the size of your screen."],
	"vsync": ["VSync", "Stops tearing. Off gives the lowest input delay."],
	"fps_cap": ["Frame rate limit", "The fight itself always runs at 60 steps per second."],
	"graphics_quality": ["Graphics quality", "Lower this first if the game stutters."],
	"particle_quality": ["Particles", "The amount of dust, sparks and embers."],
	"screen_shake": ["Screen shake", "How strongly hits move the camera."],
	"damage_numbers": ["Damage numbers", "Shows the damage of each hit next to the fighter."],
	"master_volume": ["Overall volume", "Changes music and effects together."],
	"music_volume": ["Music", "The volume of the music."],
	"sfx_volume": ["Sound effects", "The volume of hits, voices and menu sounds."],
	"mute_unfocused": ["Mute in the background", "No sound while another window is active."],
	"stick_deadzone": ["Stick dead zone", "Raise this if a fighter moves on its own."],
	"trigger_deadzone": ["Trigger dead zone", "How far a trigger moves before it counts as pressed."],
	"run_threshold": ["Run threshold", "How far the stick moves before walking becomes running."],
	"tap_sprint": ["Double tap to sprint", "Tap a direction twice and hold it to sprint."],
	"tap_jump": ["Jump with up", "Pressing up also jumps."],
	"rumble": ["Vibration", "The controller vibrates on strong hits."],
	"reduce_flashing": ["Reduce flashing", "Softer hit flashes and knockout effects."],
	"reduce_motion": ["Reduce motion", "Turns off screen shake, parallax and moving transitions."],
	"colorblind_colors": ["Color-blind player colors", "Uses player colors that are easier to tell apart."],
	"ui_text_scale": ["Text size", "The size of text in menus."],
	"high_contrast_outlines": ["Fighter outlines", "Draws a strong outline around each fighter."],
	"toggle_charge": ["Toggle charge", "Press once to charge a heavy attack, press again to release it."],
	"toggle_block": ["Toggle block", "Press once to block, press again to stop."],
	"input_delay_auto": ["Automatic input delay", "Chooses the delay from the connection quality."],
	"input_delay": ["Input delay", "Frames of delay in online matches. More delay means fewer corrections."],
}
const OPTION_TEXT: Dictionary = {
	"fullscreen": "Full screen", "borderless": "Borderless", "windowed": "Windowed", "auto": "Automatic", "off": "Off", "on": "On",
	"adaptive": "Adaptive", "mailbox": "Fast", "low": "Low", "medium": "Medium", "high": "High",
}
const LAYOUT_HINTS := {
	"kb_solo": "Use this layout for solo, training and online matches.",
	"kb1": "Choose Keyboard left and Keyboard right to share a keyboard in local multiplayer.",
	"kb2": "Keyboard right uses the arrows. The default layout includes alternatives for keyboards without a number pad.",
	"pad": "All gamepads share this layout. Press the right stick for RS or R3. View is Minus on Switch and Share or Create on PlayStation.",
}
const ACTION_HINTS := {
	"weapon": "Press near a pickup to equip your weapon. Press again to discard it.",
	"ultimate": "Press on the ground with a full meter. Hold left or right to choose which way to face.",
}

var embedded := false
signal answered(value: Variant)

var _tabs: Tabs
var _box: VBoxContainer
var _hint_title: Label
var _hint: Label
var _profile := "kb_solo"
var _section := 0


func _ready() -> void:
	bg = &"dim"
	if embedded:
		mouse_filter = Control.MOUSE_FILTER_STOP
		var shade := ColorRect.new()
		shade.color = Color(T.INK, 0.95)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		T.full(shade)
		add_child(shade)
	header("Settings")
	_tabs = Tabs.new()
	_tabs.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_tabs.position = Vector2(T.MARGIN_X, 176)
	add_child(_tabs)
	_tabs.setup(SECTIONS.map(func(s: Array) -> String: return s[1]))
	_tabs.tab_changed.connect(_show)

	var row := T.hbox(72)
	body(0.0, 268).add_child(row)
	_box = T.vbox(0)
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override(&"margin_right", 24)
	pad.add_child(_box)
	var sc := T.scroll(pad)
	sc.size_flags_stretch_ratio = 2.6
	row.add_child(sc)
	var side := T.vbox(14)
	side.custom_minimum_size.x = 380
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(side)
	_hint_title = T.label("", &"h3")
	_hint_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_hint_title)
	_hint = T.paragraph("", 380)
	side.add_child(_hint)
	get_viewport().gui_focus_changed.connect(_on_focus)
	_show(0)


func enter(args: Dictionary) -> void:
	for i in SECTIONS.size():
		if SECTIONS[i][0] == args.get("tab", ""):
			_tabs.select(i, true)


func first_focus() -> Control:
	for c in _box.get_children():
		if c is Control and (c as Control).focus_mode == Control.FOCUS_ALL:
			return c
	return null


func cancel() -> void:
	AudioDirector.play_ui(&"back")
	answered.emit(false)


func _on_focus(c: Control) -> void:
	if not is_visible_in_tree():
		return
	if c != null and _box.is_ancestor_of(c):
		_hint_title.text = String(c.get_meta(&"title", ""))
		_hint.text = String(c.get_meta(&"hint", ""))


func _show(i: int) -> void:
	_section = i
	var id := String(SECTIONS[i][0])
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_hint_title.text = ""
	_hint.text = ""
	match id:
		"buttons": _build_buttons()
		"game": _build_game()
		_:
			for key: String in Settings.SPEC:
				if Settings.SPEC[key]["section"] == id:
					_add(_row_for(key), TEXT.get(key, [key.capitalize(), ""])[0], TEXT.get(key, ["", ""])[1])
	if id == "online":
		_sync_delay()
	var list: Array = [[&"nav", "Move"], [&"nav_h", "Change"], [&"ui_cancel", "Back", App.back]]
	if id == "buttons":
		list = [[&"ui_accept", "Set button"], [&"menu_extra", "Remove button", _remove_binding], [&"menu_alt", "Reset layout", _reset], [&"ui_cancel", "Back", App.back]]
	elif id != "game":
		list.insert(2, [&"menu_alt", "Reset this tab", _reset])
	footer(list)
	if is_inside_tree():
		_grab.call_deferred()


func _grab() -> void:
	var f := first_focus()
	if f != null and is_visible_in_tree() and not (App.is_blocked() and not embedded):
		f.grab_focus()


func _add(c: Control, title: String, text: String) -> void:
	c.set_meta(&"title", title)
	c.set_meta(&"hint", text)
	_box.add_child(c)


func _row_for(key: String) -> Control:
	var spec: Dictionary = Settings.SPEC[key]
	var text := String(TEXT.get(key, [key.capitalize()])[0])
	var now: Variant = Settings.get_value(key, spec["default"])
	var apply := func(v: Variant) -> void:
		Settings.set_value(key, v)
		if key == "ui_text_scale":
			_restyle.call_deferred()
		elif key == "input_delay_auto":
			_sync_delay()
	match String(spec["type"]):
		"bool":
			return ToggleRow.make(text, bool(now), apply)
		"float":
			return SliderRow.make(text, spec["min"], spec["max"], spec["step"], float(now), "%", apply)
		"int":
			var steps: Array = []
			for n in range(int(spec["min"]), int(spec["max"]) + 1, int(spec["step"])):
				steps.append([n, "%d frame%s" % [n, "" if n == 1 else "s"]])
			return Cycler.make(text, steps, now, apply)
	var options: Array = []
	var values: Array = Array(Settings.available_resolutions()) if key == "resolution" else spec["options"]
	for o: Variant in values:
		var shown := String(OPTION_TEXT.get(str(o), str(o).replace("x", " x ")))
		if key == "fps_cap":
			shown = "No limit" if int(o) == 0 else "%d fps" % int(o)
		options.append([o, shown])
	return Cycler.make(text, options, now, apply)


## The manual delay only counts while the automatic one is off.
func _sync_delay() -> void:
	for c in _box.get_children():
		if c is Cycler and String(c.get_meta(&"title", "")) == String(TEXT["input_delay"][0]):
			(c as Cycler).disabled = bool(Settings.get_value("input_delay_auto", true))


## Text size changes every label, so the screen is built again on the same tab.
func _restyle() -> void:
	if embedded:
		theme = T.theme()
		_show(_section)
	else:
		App.goto(&"settings", {"tab": String(SECTIONS[_section][0])})


func _build_buttons() -> void:
	var layouts: Array = []
	for p: String in Controls.PROFILES:
		layouts.append([p, Controls.PROFILE_NAMES[p]])
	var layout := Cycler.make("Layout", layouts, _profile)
	layout.connect(&"value_changed", func(v: Variant) -> void:
		_profile = String(v)
		layout.set_meta(&"hint", LAYOUT_HINTS[_profile])
		_on_focus(layout)
		_fill_bindings())
	_add(layout, "Layout", LAYOUT_HINTS[_profile])
	_fill_bindings()


func _fill_bindings() -> void:
	for c in _box.get_children():
		if c is BindingRow:
			_box.remove_child(c)
			c.queue_free()
	for a: String in Controls.ACTIONS:
		var text := String(Controls.ACTION_NAMES.get(a, a.capitalize()))
		var r := BindingRow.make(_profile, a, text)
		r.connect(&"rebound", func(swapped: PackedStringArray) -> void:
			if not swapped.is_empty():
				var names: Array = []
				for s in swapped:
					names.append(String(Controls.ACTION_NAMES.get(s, s)))
				App.toast("Also changed: " + ", ".join(names))
			_redraw_rows())
		_add(r, text, ACTION_HINTS.get(a, "Up to three buttons. A button that is already in use moves here."))


func _redraw_rows() -> void:
	for c in _box.get_children():
		(c as Control).queue_redraw()


func _remove_binding() -> void:
	var f := get_viewport().gui_get_focus_owner()
	if f is BindingRow:
		(f as BindingRow).clear_extra()


func _build_game() -> void:
	_button_row("Username", Save.username(), "Other players see this name in online rooms.", func() -> void:
		if await NamePrompt.open():
			_show(_section))
	_button_row("Updates", _update_text(), "The game also checks for updates when it starts.", _check_updates)
	if not embedded:
		_button_row("Credits and licenses", "Open", "Software and fonts used in this game.", func() -> void: App.goto(&"credits"))
	_button_row("Reset all settings", "Reset", "Every setting returns to its default. Your profile and buttons stay.", func() -> void:
		if await App.confirm("Reset all settings?", "Your profile and buttons are not changed.", "Reset"):
			Settings.reset_defaults()
			_restyle())


func _update_text() -> String:
	match Updater.state:
		Updater.S.CHECKING: return "Checking"
		Updater.S.AVAILABLE, Updater.S.DOWNLOADING, Updater.S.READY: return "Update available"
		Updater.S.UP_TO_DATE: return "Version %s, up to date" % Content.game_version()
	return "Version %s, check now" % Content.game_version()


func _check_updates() -> void:
	if Updater.state in [Updater.S.AVAILABLE, Updater.S.DOWNLOADING, Updater.S.READY]:
		UpdatePrompt.open()
		return
	Updater.check()
	while Updater.state == Updater.S.CHECKING:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	match Updater.state:
		Updater.S.AVAILABLE, Updater.S.READY: UpdatePrompt.open()
		Updater.S.FAILED: App.toast("Could not check for updates. Check your internet connection.", &"error")
		_: App.toast("You have the latest version.")
	if String(SECTIONS[_section][0]) == "game":
		_show(_section)


func _button_row(text: String, value: String, hint_text: String, action: Callable) -> void:
	var r: Control = (load("res://UI/widgets/action_row.gd") as GDScript).new()
	r.set(&"label_text", text)
	r.set(&"value_text", value)
	r.connect(&"pressed", action)
	_add(r, text, hint_text)


func _reset() -> void:
	var id := String(SECTIONS[_section][0])
	if id == "game":
		return
	var ask := "Reset the %s layout?" % Controls.PROFILE_NAMES[_profile] if id == "buttons" else "Reset the %s settings?" % String(SECTIONS[_section][1]).to_lower()
	if await App.confirm(ask, "They return to their defaults.", "Reset"):
		if id == "buttons":
			Controls.reset_bindings(_profile)
			_fill_bindings()
		else:
			Settings.reset_defaults(id)
			_show(_section)
			if id == "accessibility":
				_restyle()


func _unhandled_input(e: InputEvent) -> void:
	if not is_visible_in_tree() or (App.is_blocked() and not embedded):
		return
	if e.is_action_pressed(&"menu_alt"):
		get_viewport().set_input_as_handled()
		_reset()
	elif e.is_action_pressed(&"menu_extra"):
		get_viewport().set_input_as_handled()
		_remove_binding()
