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
const ControllerTest := preload("res://UI/widgets/controller_test.gd")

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
	"rumble_strength": ["Vibration strength", "Scales gameplay vibration. Changing this value does not vibrate the controller."],
	"reduce_flashing": ["Reduce flashing", "Softer hit flashes and knockout effects."],
	"reduce_aura": ["Reduce aura", "Dim the Grandmaster’s glow and limit energy trails."],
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
	"pad": "Default gamepad layout. Use Controls → Controller test & profiles to give a controller its own saved layout.",
}
const ACTION_HINTS := {
	"weapon": "Press near a pickup to equip your weapon. Press again to discard it.",
	"discard": "Optional. Leave this empty to use the pickup button for both actions. With a separate binding, pickup works while unarmed and discard works while armed.",
	"menu_accept": "Confirmation in menus. Menu bindings are separate from combat bindings. Keep at least one confirmation input.",
	"menu_cancel": "Back in menus. Menu bindings are separate from combat bindings. Keep at least one cancellation input.",
	"ultimate": "Press on the ground with a full meter. Hold left or right to choose which way to face.",
}

var embedded := false
signal answered(value: Variant)

var _tabs: Tabs
var _heading: Label
var _box: VBoxContainer
var _hint_title: Label
var _hint: Label
var _profile := "kb_solo"
var _section := 0
var _testing := false
var _test_device := -1
var _capture_test := false
var _test_hold := 0.0
var _gameplay_entry := false


func _ready() -> void:
	bg = &"dim"
	if embedded:
		mouse_filter = Control.MOUSE_FILTER_STOP
		var shade := ColorRect.new()
		shade.color = Color(T.INK, 0.95)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		T.full(shade)
		add_child(shade)
	_heading = header("Settings").get_child(0)
	_tabs = Tabs.new()
	_tabs.embedded = embedded
	_tabs.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_tabs.position = Vector2(T.MARGIN_X, 176)
	add_child(_tabs)
	_tabs.setup(SECTIONS.map(func(s: Array) -> String: return s[1]))
	_tabs.tab_changed.connect(_show)

	var row := T.hbox(32)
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
	var tip := Panel2.make(side, &"top", Vector2(30, 28))
	tip.set(&"accent", T.RED_HOT)
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(tip)
	_hint_title = T.label("", &"h3")
	_hint_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_hint_title)
	_hint = T.paragraph("", 420)
	side.add_child(_hint)
	get_viewport().gui_focus_changed.connect(_on_focus)
	Controls.pads_changed.connect(_devices_changed)
	Controls.save_failed.connect(func() -> void: App.toast("Could not save controls. The previous configuration is still active.", &"error"))
	_show(0)


func enter(args: Dictionary) -> void:
	_gameplay_entry = args.get("gameplay", false)
	for i in SECTIONS.size():
		if SECTIONS[i][0] == args.get("tab", ""):
			_tabs.select(i, true)


func first_focus() -> Control:
	if _gameplay_entry and not _testing:
		for row in _box.get_children():
			if row.get_meta(&"title", "") == TEXT.tap_sprint[0]:
				return row
	for c in _box.get_children():
		if c is Control and (c as Control).focus_mode == Control.FOCUS_ALL:
			return c
	return null


## Back closes the controller test first, both on its own screen and from the pause menu.
func handle_back() -> bool:
	if not _testing or String(SECTIONS[_section][0]) != "controls":
		return false
	_testing = false
	Controls.release_all()
	AudioDirector.play_ui(&"back")
	_show(_section)
	return true


func cancel() -> void:
	if handle_back():
		return
	AudioDirector.play_ui(&"back")
	answered.emit(false)


func _on_focus(c: Control) -> void:
	if not is_visible_in_tree():
		return
	if c != null and _box.is_ancestor_of(c):
		_hint_title.text = String(c.get_meta(&"title", ""))
		_hint.text = String(c.get_meta(&"hint", ""))


func _show(i: int) -> void:
	_capture_test = false
	_section = i
	var id := String(SECTIONS[i][0])
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_hint_title.text = ""
	_hint.text = ""
	match id:
		"buttons": _build_buttons()
		"controls":
			if _testing:
				_build_test()
			else:
				_build_controls()
		"game": _build_game()
		_:
			for key: String in Settings.SPEC:
				if T.mobile and key in ["window_mode", "resolution", "vsync"]:
					continue
				if Settings.SPEC[key]["section"] == id:
					var hint := str(TEXT.get(key, ["", ""])[1])
					if key == "graphics_quality" and OS.has_feature("web"):
						hint = "On iPhone and iPad, reopen the game to apply a new resolution."
					_add(_row_for(key), TEXT.get(key, [key.capitalize(), ""])[0], hint)
	if id == "audio":
		load("res://Audio/music_controls.gd").populate(_box)
	if id == "online":
		_sync_delay()
	_update_footer()
	if is_inside_tree():
		_grab.call_deferred()


func _update_footer() -> void:
	var id := String(SECTIONS[_section][0])
	var list: Array = [[&"nav", "Move"], [&"nav_h", "Change"], [&"ui_cancel", "Back", App.back]]
	if id == "buttons":
		list = [[&"ui_accept", "Set button"], [&"menu_extra", "Remove button", _remove_binding], [&"menu_alt", "Reset layout", _reset], [&"ui_cancel", "Back", App.back]]
	elif id == "game":
		list[1] = [&"ui_accept", "Select"]
	elif not (id == "controls" and _testing):
		list.insert(2, [&"menu_alt", "Reset this tab", _reset])
	footer(list)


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
			_refresh_type.call_deferred()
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


## Keep the active slider alive through key repeat and pointer capture.
func _refresh_type() -> void:
	theme = T.theme()
	T.style_label(_heading, &"title")
	T.style_label(_hint_title, &"h3")
	T.style_label(_hint, &"body", T.PAPER_DIM)
	_tabs.setup(SECTIONS.map(func(s: Array) -> String: return s[1]), _section)
	for row in _box.get_children():
		if row is Row:
			row.refresh_type()
	_update_footer()


func _restyle() -> void:
	_refresh_type()
	_show(_section)


func _build_buttons() -> void:
	var layouts: Array = []
	for p: String in Controls.profiles():
		layouts.append([p, Controls.profile_name(p)])
	var layout := Cycler.make("Layout", layouts, _profile)
	layout.connect(&"value_changed", func(v: Variant) -> void:
		_profile = String(v)
		layout.set_meta(&"hint", LAYOUT_HINTS.get(_profile, "Saved gamepad profile. Assign it to a controller from Controls → Controller test & profiles."))
		_on_focus(layout)
		_fill_bindings())
	_add(layout, "Layout", LAYOUT_HINTS.get(_profile, "Saved gamepad profile. Assign it to a controller from Controls → Controller test & profiles."))
	_fill_bindings()


func _fill_bindings() -> void:
	for c in _box.get_children():
		if c is BindingRow:
			_box.remove_child(c)
			c.queue_free()
	for a: String in Controls.ACTIONS:
		var text := String(Controls.ACTION_NAMES.get(a, a.capitalize()))
		var r := BindingRow.make(_profile, a, text)
		r.connect(&"capture_status", func(message: String) -> void:
			_hint_title.text = "Binding"
			_hint.text = message)
		r.connect(&"rebound", func(swapped: PackedStringArray) -> void:
			if not swapped.is_empty():
				var names: Array = []
				for s in swapped:
					names.append(String(Controls.ACTION_NAMES.get(s, s)))
				App.toast("Also changed: " + ", ".join(names))
			_warn_shared(a)
			_redraw_rows())
		_add(r, text, ACTION_HINTS.get(a, "Up to three inputs. If an input is already used, review the warning and press it again to confirm a swap."))


## Two players on one keyboard would both react to a key that both layouts use.
func _warn_shared(action: String) -> void:
	if not _profile in ["kb1", "kb2"]:
		return
	var mine := 0 if _profile == "kb1" else 1
	var names: PackedStringArray = []
	for pair: Array in Controls.shared_keyboard_conflicts():
		if pair[mine] == action:
			names.append(String(Controls.ACTION_NAMES.get(pair[1 - mine], pair[1 - mine])))
	if not names.is_empty():
		_hint.text = "Binding saved. %s also uses this key for %s, so both players react to it on a shared keyboard." % [
			Controls.profile_name("kb2" if mine == 0 else "kb1"), ", ".join(names)]


func _build_controls() -> void:
	_button_row("Controller test & profiles", "Open", "See live buttons, sticks, triggers, connection status, and the active mapping. Save a separate layout for each controller.", func() -> void:
		_testing = true
		_show(_section))
	_button_row("Keyboard & controller bindings", "Open", "Remap movement, attacks, weapon actions, pause and menu buttons.", func() -> void: _tabs.select(3))
	for key: String in Settings.SPEC:
		if Settings.SPEC[key]["section"] == "controls":
			var shared := " A controller with its own saved profile uses the value of that profile." if key in Controls.SHARED_OPTIONS else ""
			_add(_row_for(key), TEXT[key][0], TEXT[key][1] + shared)


func _devices_changed() -> void:
	if _testing and String(SECTIONS[_section][0]) == "controls" and not _capture_test:
		_refresh_test.call_deferred()


func _refresh_test() -> void:
	if is_inside_tree() and _testing and String(SECTIONS[_section][0]) == "controls":
		_show(_section)


func _build_test() -> void:
	var options: Array = []
	for device: Dictionary in Controls.devices():
		if device.get("type") == "pad":
			options.append([int(device["id"]), "%s · %d" % [str(device["name"]), int(device["id"]) + 1]])
	if _test_device < 0 and not options.is_empty():
		_test_device = int(options[0][0])
	var snapshot: Dictionary = Controls.pad_snapshot(_test_device)
	if not snapshot.get("connected", false):
		options.append([_test_device, "Disconnected" if _test_device >= 0 else "No controller connected"])
	_add(Cycler.make("Controller", options, _test_device, func(v: Variant) -> void:
		_test_device = int(v)
		_refresh_test.call_deferred()), "Test your controller", "Press the buttons, move both sticks and squeeze the triggers. The picture shows what the game receives.")
	var test := ControllerTest.new()
	test.device_id = _test_device
	_box.add_child(test)
	if not snapshot.get("connected", false):
		return
	_button_row("Test every button", "Start", "Press any button without moving through the menu. Hold both shoulder buttons for one second, or press Esc on the keyboard, to finish.", func() -> void:
		_capture_test = true
		_test_hold = 0.0
		_hint_title.text = "Testing buttons"
		_hint.text = "Press buttons, move both sticks and squeeze the triggers. Hold both shoulders for one second, or press Esc, to finish. This test does not vibrate the controller.")
	var profile := str(snapshot.get("profile", "pad"))
	var layouts: Array = []
	for id: String in Controls.profiles():
		if Controls.is_pad_profile(id):
			layouts.append([id, Controls.profile_name(id)])
	_add(Cycler.make("Active profile", layouts, profile, func(v: Variant) -> void:
		Controls.set_pad_profile(_test_device, str(v))), "Saved controller profile", "The choice returns when this controller model reconnects. Identical models share the saved default; connected controllers can use different profiles.")
	_button_row("Save as new profile", "Copy", "Copies these buttons and options into a new profile. You can save up to 12.", func() -> void:
		var id: String = Controls.create_pad_profile("", profile)
		if id != "":
			Controls.set_pad_profile(_test_device, id)
		else:
			App.toast("Could not create a profile. The limit is 12 saved controller profiles.", &"error"))
	_button_row("Edit this profile's buttons", "Open", "Set movement, combat and menu bindings for this profile.", func() -> void:
		_profile = profile
		_tabs.select(3))
	if profile != "pad":
		_button_row("Delete this profile", "Delete", "Controllers that use this profile return to the default gamepad layout.", func() -> void:
			if await App.confirm("Delete %s?" % Controls.profile_name(profile), "Its buttons and options are removed.", "Delete"):
				Controls.delete_pad_profile(profile))
	var saved_with := "Shared with the Controls tab. " if profile == "pad" else "Saved with this profile. "
	var values: Dictionary = Controls.pad_options(profile)
	for key: String in ["stick_deadzone", "trigger_deadzone", "run_threshold", "rumble_strength"]:
		var spec: Dictionary = Settings.SPEC[key]
		_add(SliderRow.make(str(TEXT[key][0]), spec["min"], spec["max"], spec["step"], values[key], "%", func(v: Variant) -> void:
			Controls.set_pad_option(profile, key, v)), str(TEXT[key][0]), saved_with + str(TEXT[key][1]))
	_add(ToggleRow.make("Profile vibration", bool(values["rumble"]), func(v: Variant) -> void:
		Controls.set_pad_option(profile, "rumble", v)), "Profile vibration", "The main Vibration setting must also be on. No vibration is played by this screen.")


func _input(event: InputEvent) -> void:
	if not _capture_test or not is_visible_in_tree():
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.is_pressed() and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_end_test_capture()


func _process(delta: float) -> void:
	if not _capture_test:
		return
	var snapshot: Dictionary = Controls.pad_snapshot(_test_device)
	if not snapshot.get("connected", false):
		_end_test_capture()
		_refresh_test.call_deferred()
		return
	var buttons: Dictionary = snapshot.get("buttons", {})
	if buttons.get(JOY_BUTTON_LEFT_SHOULDER, false) and buttons.get(JOY_BUTTON_RIGHT_SHOULDER, false):
		_test_hold += delta
		if _test_hold >= 1.0:
			_end_test_capture()
	else:
		_test_hold = 0.0


func _end_test_capture() -> void:
	_capture_test = false
	_test_hold = 0.0
	Controls.release_all()
	_hint_title.text = "Test finished"
	_hint.text = "Use the menu to choose a profile, adjust thresholds, or edit bindings. The picture keeps showing your input."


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
	if not embedded: # Not from the pause menu: installing restarts the game in the middle of a match.
		_button_row("Redeem code", "Open", "Claim a promotional reward.", func() -> void: App.goto(&"redeem"))
		if OS.has_feature("web"):
			_button_row("Version " + Content.game_version(), "Patch notes", "The game checks for updates each time you launch it online.", App.goto.bind(&"patch_notes"))
		else:
			_button_row("Updates", _update_text(), "The game also checks for updates when it starts.", _check_updates)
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
	var ask := "Reset the %s layout?" % Controls.profile_name(_profile) if id == "buttons" else "Reset the %s settings?" % String(SECTIONS[_section][1]).to_lower()
	if await App.confirm(ask, "They return to their defaults.", "Reset"):
		if id == "buttons":
			Controls.reset_bindings(_profile)
			_fill_bindings()
		else:
			Settings.reset_defaults(id)
			if id == "audio":
				AudioDirector.call("set_music_mode", &"auto")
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
