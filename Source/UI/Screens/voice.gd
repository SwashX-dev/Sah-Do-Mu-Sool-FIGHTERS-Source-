extends "res://UI/widgets/screen.gd"
## The same screen opens over the lobby or pause menu without replacing the match.
const Service := preload("res://Scripts/voice/voice.gd")
const Microphone := preload("res://Scripts/voice/voice_input.gd")
const Tabs := preload("res://UI/widgets/tabs.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const SliderRow := preload("res://UI/widgets/slider.gd")
const Toggle := preload("res://UI/widgets/toggle.gd")

var embedded := false
@onready var _voice: Service = get_node("/root/Voice")
var _tabs: Tabs
var _rows: VBoxContainer
var _state: Label
var _headline: Label
var _hint: Label
var _details: Label
var _meter: ProgressBar
var _level: Label
var _listeners: Label
var _join: Button
var _mic: Button
var _mode: Button
var _test: Button
var _devices: Cycler
var _mute_buttons := {}
var _update_at := 0
var _pad_in_use := false


func _ready() -> void:
	bg = &"dim"
	if embedded:
		mouse_filter = Control.MOUSE_FILTER_STOP
		var shade := ColorRect.new()
		shade.color = Color(T.INK, 0.96)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		T.full(shade)
		add_child(shade)
	_state = T.label("", &"h3", T.GOLD)
	_state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header("Voice chat").add_child(_state)
	_tabs = Tabs.new()
	_tabs.position = Vector2(T.MARGIN_X, 166)
	add_child(_tabs)
	_tabs.setup(["Room", "Microphone", "Players"])
	_tabs.tab_changed.connect(_switch_tab)
	var row := T.hbox(46)
	body(0, 258).add_child(row)
	_rows = T.vbox(8)
	var scroll := T.scroll(_rows)
	scroll.size_flags_stretch_ratio = 1.52
	row.add_child(scroll)
	var info := T.vbox(16)
	var panel := Panel2.make(T.scroll(info), &"top", Vector2(32, 22))
	panel.set(&"accent", T.RED)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(panel)
	_headline = T.paragraph("", 0, &"h3", T.PAPER)
	info.add_child(_headline)
	_level = T.label("", &"small", T.PAPER_DIM)
	info.add_child(_level)
	_meter = ProgressBar.new()
	_meter.min_value = -72
	_meter.max_value = 0
	_meter.step = 0.1
	_meter.show_percentage = false
	_meter.custom_minimum_size.y = 14
	_meter.add_theme_stylebox_override(&"background", T.flat(T.LINE))
	_meter.add_theme_stylebox_override(&"fill", T.flat(T.GOLD))
	info.add_child(_meter)
	_hint = T.paragraph("", 0, &"body", T.PAPER)
	info.add_child(_hint)
	_details = T.paragraph("", 0, &"small")
	info.add_child(_details)
	info.add_child(T.label("IN THIS ROOM", &"small", T.GOLD))
	_listeners = T.paragraph("", 0, &"small", T.PAPER_DIM)
	info.add_child(_listeners)
	footer([[&"nav", "Move / adjust"], [&"ui_accept", "Choose"], [&"ui_cancel", "Back", cancel]])
	_voice.changed.connect(_refresh)
	_voice.roster_changed.connect(_roster)
	Controls.bindings_changed.connect(_refresh)
	Controls.pads_changed.connect(_refresh)
	_build()


func first_focus() -> Control:
	for row: Control in _rows.get_children():
		if row.focus_mode != Control.FOCUS_NONE and not (row is Button and row.disabled):
			return row
	return null


func _unhandled_input(event: InputEvent) -> void:
	# The shared tabs handle standalone screens. The in-room copy is a modal.
	if not embedded or not is_visible_in_tree():
		return
	if event.is_action_pressed(&"menu_tab_prev") or event.is_action_pressed(&"menu_tab_next"):
		get_viewport().set_input_as_handled()
		_tabs.select(_tabs.current + (-1 if event.is_action_pressed(&"menu_tab_prev") else 1))


func cancel() -> void:
	_voice.stop_test()
	if embedded:
		App.close_modal(self)
	else:
		App.back()


func leave() -> void:
	_voice.stop_test()


func _exit_tree() -> void:
	if is_instance_valid(_voice):
		_voice.stop_test()


func _switch_tab(_tab: int) -> void:
	_voice.stop_test()
	_build()
	var first := first_focus()
	if first != null:
		first.grab_focus()


func _build() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_join = null
	_mic = null
	_mode = null
	_test = null
	_devices = null
	_mute_buttons.clear()
	match _tabs.current:
		0:
			_room_tab()
		1:
			_input_tab()
		2:
			_players_tab()
	_refresh()


func _room_tab() -> void:
	_join = Btn.make("", &"primary", func() -> void: _voice.set_enabled(not _voice.enabled))
	_rows.add_child(_join)
	var choice := Cycler.make("Audience", [[false, "Whole room"], [true, "Team only"]], _voice.prefs.team_only,
			func(v: bool) -> void: _voice.set_preference("team_only", v))
	_rows.add_child(choice)
	_mic = Btn.make("", &"secondary", func() -> void: _voice.set_mic_muted(not _voice.mic_muted))
	_rows.add_child(_mic)
	_mode = Btn.make("", &"secondary", _change_mode)
	_rows.add_child(_mode)
	_rows.add_child(Cycler.make("Controller talk", Service.BUTTONS, _voice.prefs.pad,
			func(v: int) -> void: _voice.set_preference("pad", v)))
	_rows.add_child(SliderRow.make("Voice output", 0, 2, 0.05, _voice.prefs.output, "%",
			func(v: float) -> void: _voice.set_preference("output", v)))
	_rows.add_child(Toggle.make("Mute all players", _voice.prefs.mute_all,
			func(v: bool) -> void: _voice.set_preference("mute_all", v)))
	_rows.add_child(Toggle.make("Fade distant players", _voice.prefs.proximity,
			func(v: bool) -> void: _voice.set_preference("proximity", v)))
	_rows.add_child(Btn.make("Set up microphone", &"ghost", _tabs.select.bind(1)))


func _change_mode() -> void:
	if _voice.open_mic:
		_voice.set_open_mic(false)
		return
	var audience := "your teammates" if _voice.prefs.team_only else "the whole room"
	if await App.confirm("Use open mic?", "Sounds above the threshold will go to %s without holding a button. Use headphones to prevent echo. F7 mutes your mic." % audience, "Use open mic", "Cancel"):
		_voice.set_open_mic(true)


func _input_tab() -> void:
	_test = Btn.make("", &"primary", _test_input)
	_rows.add_child(_test)
	_devices = Cycler.make("Microphone", [[_voice.device, _voice.device]], _voice.device, _voice.select_device) as Cycler
	_rows.add_child(_devices)
	_rows.add_child(Btn.make("Find microphones", &"secondary", _find_devices))
	_rows.add_child(SliderRow.make("Input gain", 0, 2, 0.05, _voice.prefs.input, "%",
			func(v: float) -> void: _voice.set_preference("input", v)))
	_rows.add_child(SliderRow.make("Open mic threshold", -60, -12, 1, _voice.prefs.threshold, " dB",
			func(v: float) -> void: _voice.set_preference("threshold", v)))
	_rows.add_child(T.paragraph("The meter stays local. Testing stops open mic and ends after 10 seconds or when you leave this tab.", 0, &"small"))
	_rows.add_child(T.paragraph(Microphone.permission_hint(), 0, &"small"))
	_rows.add_child(Btn.make("Back to room settings", &"ghost", _tabs.select.bind(0)))


func _find_devices() -> void:
	var options := [[Microphone.DEFAULT, "System default"]]
	for item in Microphone.devices():
		if item != Microphone.DEFAULT:
			options.append([item, item])
	if _voice.device != Microphone.DEFAULT and not options.any(func(row: Array) -> bool: return row[0] == _voice.device):
		options.append([_voice.device, "Disconnected"])
	_devices.options = options
	_devices.select(_voice.device)
	_devices.grab_focus()
	_voice.notice = "Only the system default is available." if options.size() == 1 else ""
	_refresh()


func _test_input() -> void:
	if _voice.testing:
		_voice.stop_test()
	else:
		_voice.start_test()


func _players_tab() -> void:
	if _voice.peers().is_empty():
		_rows.add_child(T.paragraph("Players appear here when they join your private room.", 0))
	for p in _voice.peers():
		var id: String = p.id
		var button := Btn.make("", &"secondary", _toggle_player.bind(id))
		button.clip_text = true
		_mute_buttons[id] = button
		_rows.add_child(button)
		_rows.add_child(SliderRow.make("Player %d volume" % (p.slot + 1), 0, 2, 0.05, _voice.player_volume(id), "%", _change_volume.bind(id)))
	_rows.add_child(Btn.make("Back to room settings", &"ghost", _tabs.select.bind(0)))


func _toggle_player(id: String) -> void:
	_voice.set_muted(id, not _voice.muted(id))


func _change_volume(value: float, id: String) -> void:
	_voice.set_player_volume(id, value)


func _roster() -> void:
	if _tabs.current == 2:
		var focus := get_viewport().gui_get_focus_owner()
		var index := focus.get_index() if focus != null and focus.get_parent() == _rows else -1
		_build()
		if index >= 0 and is_visible_in_tree():
			_rows.get_child(mini(index, _rows.get_child_count() - 1)).grab_focus()
	else:
		_refresh()


func _refresh() -> void:
	_pad_in_use = _voice.pad_conflict()
	_state.text = "LOCAL TEST" if _voice.testing else "VOICE OFF" if not _voice.enabled else "TEAM ONLY" if _voice.prefs.team_only else "WHOLE ROOM"
	if _join != null:
		_join.disabled = not _voice.in_room()
		_join.text = "Leave voice" if _voice.enabled else "Enable voice for this room" if not _join.disabled else "Join a private room to enable voice"
		_mic.disabled = not _voice.enabled
		_mic.text = "Unmute my mic" if _voice.mic_muted else "Mute my mic"
		_mode.disabled = not _voice.enabled or _voice.mic_muted or (not _voice.open_mic and not _voice.talk_problem().is_empty())
		_mode.text = "Switch to push-to-talk" if _voice.open_mic else "Use open mic..."
	for p in _voice.peers():
		if _mute_buttons.has(p.id):
			var button: Button = _mute_buttons[p.id]
			button.disabled = _voice.silenced(p.id)
			var action := "Muted in chat" if button.disabled else "Unmute" if _voice.muted(p.id) else "Mute"
			button.text = "%s   /   P%d   %s" % [action, p.slot + 1, _voice.display_name(p)]
	_update_at = 0


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _update_at or not is_visible_in_tree():
		return
	_update_at = now + 75
	if _test != null:
		_test.text = "Stop local test   /   %d s" % _voice.test_seconds() if _voice.testing else "Test microphone for 10 seconds"
	_meter.value = _voice.level
	_level.text = "INPUT   %s      GATE   %d dB" % ["Quiet" if _voice.level < -72 else "%d dB" % roundi(_voice.level), roundi(_voice.prefs.threshold)]
	_headline.text = "Local test" if _voice.testing else "Voice off" if not _voice.enabled else "Speaking" if _voice.speaking() else "Mic muted" if _voice.mic_muted else "Open mic" if _voice.open_mic else "Push-to-talk"
	var hint := _voice.notice
	if hint.is_empty() and _voice.testing:
		hint = "Speak normally. Set the gate above room noise and below your speaking level."
	elif hint.is_empty() and _voice.enabled:
		hint = _voice.talk_problem()
		if hint.is_empty():
			hint = "Sounds above the gate are shared. F7 mutes your mic." if _voice.open_mic else "Hold V or your bound controller button to speak. F7 mutes your mic."
	elif hint.is_empty():
		hint = "Enable voice in a private room to listen. Your microphone stays off until you hold V, allow open mic or start a local test."
	_hint.text = hint
	if _tabs.current == 1:
		_details.text = "Find microphones to choose a device. The selection lasts until you quit. With headphones, set input gain so loud words stay below 0 dB."
	elif _tabs.current == 2:
		_details.text = "Player volume and voice mutes last for this room. Unmute chat or remove a block in Social first. Distance fading applies during a match."
	elif _pad_in_use:
		_details.text = "That button already controls the game. Pick a spare button or free it in Settings > Buttons. V still works on the keyboard."
	else:
		_details.text = "F6 opens these controls. Team audio passes through the room host. The game never saves voice and turns it off when you leave the room."
	var lines := PackedStringArray()
	for p in _voice.peers():
		var status := "Away" if not p.connected else "Muted" if _voice.muted(p.id) or _voice.prefs.mute_all else "Speaking" if _voice.speaking(p.id) else "Listening" if p.get("voice", false) else "Off"
		lines.append("P%d   %s   /   %s" % [p.slot + 1, _voice.display_name(p), status])
	_listeners.text = "\n".join(lines) if not lines.is_empty() else "No other players"
