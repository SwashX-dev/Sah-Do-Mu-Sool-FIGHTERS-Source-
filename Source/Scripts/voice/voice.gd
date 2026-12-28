extends Node
## Private room only. No ambient recording, audio files or automatic opt-in.
## Net authenticates and routes frames. All media work runs outside the match simulation.

signal changed()
signal roster_changed()

const Codec := preload("res://Scripts/voice/voice_codec.gd")
const Playout := preload("res://Scripts/voice/voice_playout.gd")
const Microphone := preload("res://Scripts/voice/voice_input.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const T := preload("res://UI/theme/ui_theme.gd")
const DEFAULTS := {
	"input": 1.0, "output": 0.8, "threshold": -42.0, "pad": -1,
	"team_only": false, "mute_all": false, "proximity": false,
}
# Directions and shoulders are reserved by App, even on remapped combat profiles.
const BUTTONS := [
	[-1, "Off"], [JOY_BUTTON_MISC1, "Share / Misc"], [JOY_BUTTON_TOUCHPAD, "Touchpad"],
	[JOY_BUTTON_PADDLE1, "Paddle 1"], [JOY_BUTTON_PADDLE2, "Paddle 2"],
	[JOY_BUTTON_PADDLE3, "Paddle 3"], [JOY_BUTTON_PADDLE4, "Paddle 4"],
	[JOY_BUTTON_LEFT_STICK, "L3"], [JOY_BUTTON_RIGHT_STICK, "R3"],
	[JOY_BUTTON_BACK, "View / Select"],
]
const TEST_MS := 10000
const HOLD_MS := 140
const NEW_LISTENER := "A listener joined. Hold talk again or confirm open mic to include them."

var prefs := DEFAULTS.duplicate()
var enabled := false
var mic_muted := false
var open_mic := false
var testing := false
var device := Microphone.DEFAULT
var level := -96.0
var notice := ""

var _net: Node
var _save: Node
var _social: Node
var _mic := Microphone.new()
var _visit_id := "" # Local seat id survives interruptions, slot moves and leaving voice.
var _muted := {}
var _volumes := {}
var _speakers := {}
var _held := {}
var _capturing := false
var _focused := true
var _test_until := 0
var _gate_until := 0
var _speaking_until := 0
var _last_check := 0
var _last_frame := 0
var _heard_signal := false
var _capture_team := 0
var _capture_listeners := {}
var _audience := ""
var _overlay: CanvasLayer
var _indicator: Label
var _refresh_at := 0
var _dialog: Control


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	if _net == null:
		_net = get_node_or_null("/root/Net")
		_save = get_node_or_null("/root/Save")
		_social = get_node_or_null("/root/Social")
	if _save != null:
		var stored: Variant = _save.profile.get("voice", {})
		if stored is Dictionary:
			for key: String in DEFAULTS:
				prefs[key] = _clean(key, stored.get(key, DEFAULTS[key]))
	if _net != null:
		_visit_id = _visit()
		_net.connect(&"voice_packet", _receive)
		_net.connect(&"lobby_changed", _room_changed)
		_net.connect(&"state_changed", _room_changed)
	if _social != null:
		_social.connect(&"changed", _moderation_changed)
	get_tree().root.window_input.connect(_input_event)
	if DisplayServer.get_name() != "headless":
		Input.joy_connection_changed.connect(_pad_changed)
	set_process(false)


func _exit_tree() -> void:
	_stop_input()
	_silence()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_focused = false
		_stop_input()
		_silence()
		changed.emit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_focused = true


static func _clean(key: String, value: Variant) -> Variant:
	if DEFAULTS[key] is bool:
		return value if value is bool else DEFAULTS[key]
	if not (value is float or value is int) or not is_finite(float(value)):
		return DEFAULTS[key]
	match key:
		"threshold":
			return clampf(float(value), -60.0, -12.0)
		"pad":
			for pair: Array in BUTTONS:
				if value == pair[0]:
					return pair[0]
			return -1
	return clampf(float(value), 0.0, 2.0)


func set_preference(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		return
	prefs[key] = _clean(key, value)
	if key in ["team_only", "pad"] or (key == "input" and prefs.input == 0.0 and not testing):
		_stop_input()
		notice = ""
	if key == "team_only" or prefs.mute_all or prefs.output == 0.0:
		_silence()
	if _save != null:
		_save.profile.voice = prefs.duplicate()
		_save.mark_dirty()
	changed.emit()


func _person(slot: int) -> Dictionary:
	var players: Array = _net.lobby.get("players", [])
	if slot < 0 or slot >= players.size():
		return {}
	var p: Dictionary = players[slot]
	if p.get("kind") != "human" or p.get("slot", -1) != slot or not p.get("connected", false):
		return {}
	return p


func in_room() -> bool:
	if _net == null or not _net.in_room():
		return false
	var id: String = _person(_net.local_slot()).get("id", "")
	return not id.is_empty() and not _person(0).is_empty() and (_visit_id.is_empty() or _visit_id == id)


## A temporarily missing host stops the live channel but does not end this visit.
func _visit() -> String:
	if _net.state == _net.S.OFFLINE:
		return ""
	var id: String = _person(_net.local_slot()).get("id", "")
	return _visit_id if id.is_empty() else id


func peers() -> Array[Dictionary]:
	var people: Array[Dictionary] = []
	if in_room():
		for p: Dictionary in _net.lobby.players:
			if p.get("kind") == "human" and p.slot != _net.local_slot():
				people.append(p)
	return people


func display_name(p: Dictionary) -> String:
	return Policy.display(Policy.safe_name(p.get("name", "")), _social == null or _social.option("filter"))


func _room_changed(_value: Variant) -> void:
	var id := _visit()
	var changed_visit := id != _visit_id
	if changed_visit:
		_visit_id = id
		_muted.clear()
		_volumes.clear()
		mic_muted = false
	if enabled and (changed_visit or not in_room()):
		set_enabled(false)
	if not in_room() and is_instance_valid(_dialog):
		_dialog.cancel()
	_prune()
	roster_changed.emit()


func _moderation_changed() -> void:
	if enabled:
		_prune()


func _prune() -> void:
	for id: String in _speakers.keys():
		if not _can_hear(id):
			_drop(id)
	if _capturing and not testing:
		var reason := talk_problem()
		if not reason.is_empty():
			_stop_input()
			if reason == NEW_LISTENER:
				notice = reason
		else:
			# A returning listener must be treated like any new arrival.
			_bind_listeners()
	changed.emit()


func set_enabled(on: bool) -> void:
	if on == enabled or (on and not in_room()):
		return
	_stop_input()
	_silence()
	notice = ""
	enabled = on
	if on:
		_visit_id = _visit()
	_net.set_voice(on)
	set_process(on)
	if not on and _overlay != null:
		_overlay.visible = false
	changed.emit()


func set_mic_muted(on: bool) -> void:
	_stop_input()
	mic_muted = on
	notice = ""
	changed.emit()


func select_device(name_: String) -> void:
	_stop_input()
	device = name_
	notice = ""
	changed.emit()


func same_team(p: Dictionary) -> bool:
	var team: int = _person(_net.local_slot()).get("team", 0)
	return team > 0 and p.get("team", 0) == team


func _bind_listeners() -> void:
	_capture_listeners.clear()
	# Net also checks this snapshot on arrival, before the host forwards a delayed frame.
	_audience = _net.voice_audience()
	for p in peers():
		if p.connected and p.get("voice", false) and (not prefs.team_only or same_team(p)):
			_capture_listeners[p.id] = true


func talk_problem() -> String:
	if not enabled or not _focused or not in_room() or testing:
		return "Room microphone off"
	if mic_muted or prefs.input == 0.0:
		return "Microphone muted"
	if prefs.team_only and not _net.can_team_talk():
		return "Waiting for a teammate"
	if prefs.team_only and _capturing and _capture_team != _person(_net.local_slot()).get("team", 0):
		return "Team changed. Start talking again to use the new team."
	var listener := false
	for p in peers():
		# All traffic goes through the host, including frames for another team.
		if p.slot == 0 and _social != null and _social.is_blocked(p.id):
			return "The room host is blocked"
		if not p.connected or (prefs.team_only and not same_team(p)):
			continue
		if _social != null and _social.is_blocked(p.id):
			return "A blocked player is in this channel"
		if p.get("voice", false):
			if _capturing and not _capture_listeners.has(p.id):
				return NEW_LISTENER
			listener = true
	return "" if listener else "Waiting for a listener"


func set_open_mic(on: bool) -> void:
	_stop_input()
	notice = ""
	if on and talk_problem().is_empty():
		open_mic = _start_input()
	changed.emit()


func start_test() -> void:
	_stop_input()
	if _focused and _start_input():
		testing = true
		_test_until = Time.get_ticks_msec() + TEST_MS
	changed.emit()


func test_seconds() -> int:
	return maxi(0, ceili((_test_until - Time.get_ticks_msec()) / 1000.0)) if testing else 0


func stop_test() -> void:
	if testing:
		_stop_input()
		changed.emit()


func _start_input() -> bool:
	if enabled:
		_bind_listeners()
	notice = _mic.start(self, device)
	if not notice.is_empty():
		_stop_input()
		return false
	_capturing = true
	_capture_team = int(_person(_net.local_slot()).get("team", 0)) if enabled else 0
	_last_frame = Time.get_ticks_msec()
	_last_check = _last_frame
	_heard_signal = false
	set_process(true)
	return true


func _stop_input() -> void:
	_held.clear()
	_capture_listeners.clear()
	_audience = ""
	testing = false
	open_mic = false
	_gate_until = 0
	_speaking_until = 0
	level = -96.0
	if _capturing:
		_capturing = false
		_mic.stop()
	set_process(enabled)


func _pad_changed(id: int, connected: bool) -> void:
	if not connected and _held.has(id):
		_release(id)


func _release(id: int) -> void:
	if _held.erase(id) and _held.is_empty():
		_stop_input()
		changed.emit()


func _editing() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


func binding_used(profile: String, button: Dictionary) -> bool:
	var controls := get_node_or_null("/root/Controls")
	return controls != null and (not controls.conflicts(profile, "voice", button).is_empty() or not controls.conflicts(profile, "menu_voice", button).is_empty())


func pad_conflict() -> bool:
	var controls := get_node_or_null("/root/Controls")
	if controls == null or prefs.pad < 0:
		return false
	var profile: String = controls.prompt_device().get("profile", "pad")
	return binding_used(profile if profile.begins_with("pad") else "pad", {"t": "btn", "b": prefs.pad})


## Observe window releases even if a menu consumes the event. Never consume gameplay input.
func _input_event(event: InputEvent) -> void:
	if not _focused or event.is_echo():
		return
	var id := -1
	if event is InputEventKey:
		if event.pressed and event.physical_keycode == KEY_F6 and in_room() and not _editing():
			open_room()
			return
		if event.pressed and event.physical_keycode == KEY_F7 and enabled:
			# The safety shortcut must work while typing, but never unmute a text field.
			set_mic_muted(_editing() or not mic_muted)
			return
		if event.physical_keycode != KEY_V:
			return
	elif event is InputEventJoypadButton:
		if prefs.pad < 0 or event.button_index != prefs.pad:
			return
		id = event.device
	else:
		return
	if not event.is_pressed():
		_release(id)
		return
	if not enabled or testing or open_mic or _editing() or mic_muted:
		return
	if event is InputEventKey and (event.ctrl_pressed or event.meta_pressed or event.alt_pressed):
		return
	var controls := get_node_or_null("/root/Controls")
	if controls != null:
		var profile: String = controls.device_for_event(event).get("profile", "pad") if id != -1 else "kb_solo"
		var button := {"t": "btn", "b": prefs.pad} if id != -1 else {"t": "key", "c": KEY_V, "l": 0}
		if binding_used(profile, button):
			notice = "Talk button in use. Free it in Settings > Buttons."
			changed.emit()
			return
	notice = ""
	if talk_problem().is_empty() and (_capturing or _start_input()):
		_held[id] = true
	changed.emit()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if enabled and not in_room():
		_room_changed(null)
		return
	if _capturing:
		_capture(now)
	for id: String in _speakers.keys():
		var speaker: Playout = _speakers[id]
		if now - speaker.last_rx > 500 or not _can_hear(id):
			_drop(id)
		else:
			speaker.mix(self, prefs.output * player_volume(id) * _attenuation(id), now)
	if enabled and now >= _refresh_at:
		_refresh_at = now + 80
		_draw_indicator()


func _capture(now: int) -> void:
	var test_done := testing and now >= _test_until
	var released := not open_mic and (_held.is_empty() or _editing())
	var reason := "" if testing else talk_problem()
	if not _focused or test_done or (not testing and released) or not reason.is_empty():
		if reason == NEW_LISTENER:
			notice = reason
		if test_done and not _heard_signal:
			notice = "No signal detected. Check the input gain and selected mic. " + Microphone.permission_hint()
		_stop_input()
		changed.emit()
		return
	if now - _last_check >= 1000:
		_last_check = now
		if not _mic.healthy() or now - _last_frame >= 5000:
			notice = "No microphone signal. " + Microphone.permission_hint()
			_stop_input()
			changed.emit()
			return
	for i in 3:
		var source := _mic.read_frame()
		if source.is_empty():
			break
		_last_frame = now
		var pcm := Codec.downmix(source, prefs.input)
		level = Codec.level_db(pcm)
		if level > -90.0:
			_heard_signal = true
		if testing or level < -85.0:
			continue
		if level >= prefs.threshold:
			_gate_until = now + HOLD_MS
		if open_mic and now >= _gate_until:
			continue
		if _net.send_voice(Codec.encode(pcm), prefs.team_only, _audience):
			_speaking_until = now + 220


func _peer(id: String) -> Dictionary:
	for p in peers():
		if p.id == id:
			return p
	return {}


func silenced(id: String) -> bool:
	return _social != null and _social.is_silenced(id)


func muted(id: String) -> bool:
	return _muted.has(id) or silenced(id)


func set_muted(id: String, on: bool) -> void:
	if _peer(id).is_empty():
		return
	if on:
		_muted[id] = true
		_drop(id)
	else:
		_muted.erase(id)
	changed.emit()


func player_volume(id: String) -> float:
	return _volumes.get(id, 1.0)


func set_player_volume(id: String, volume: float) -> void:
	if not _peer(id).is_empty() and is_finite(volume):
		_volumes[id] = clampf(volume, 0.0, 2.0)
		if _volumes[id] == 0.0:
			_drop(id)
		changed.emit()


func _can_hear(id: String) -> bool:
	if not enabled or not _focused or prefs.mute_all or prefs.output <= 0 or player_volume(id) <= 0 or muted(id):
		return false
	var p := _peer(id)
	if _speakers.has(id) and _speakers[id].teams != _teams(p):
		return false
	return p.get("voice", false) and p.get("connected", false) and (not prefs.team_only or same_team(p))


func _teams(p: Dictionary) -> Vector2i:
	return Vector2i(_person(_net.local_slot()).get("team", 0), p.get("team", 0))


func _receive(sender: int, id: String, seq: int, payload: PackedByteArray, team_only: bool) -> void:
	if not enabled or not Codec.valid(payload) or not in_room() or sender == _net.local_slot():
		return
	var p := _person(sender)
	if id.is_empty() or p.get("id") != id or (team_only and not same_team(p)) or not _can_hear(id):
		return
	if not _speakers.has(id):
		_speakers[id] = Playout.new()
		# Both chat scopes share a generator. Never carry its buffers into a new team.
		_speakers[id].teams = _teams(p)
	_speakers[id].push(seq, payload, Time.get_ticks_msec())


func _attenuation(id: String) -> float:
	if not prefs.proximity or _net.state != _net.S.IN_MATCH:
		return 1.0
	var app := get_node_or_null("/root/App")
	if app == null or not is_instance_valid(app.match_view):
		return 1.0
	var fighters: Array = app.match_view.fighters
	var a: int = _net.local_slot()
	var b: int = _peer(id).get("slot", -1)
	if a < 0 or b < 0 or maxi(a, b) >= fighters.size():
		return 1.0
	var distance: float = fighters[a].position.distance_to(fighters[b].position)
	return lerpf(1.0, 0.25, smoothstep(220.0, 1500.0, distance))


func _drop(id: String) -> void:
	if _speakers.has(id):
		_speakers[id].close()
		_speakers.erase(id)


func _silence() -> void:
	for id: String in _speakers.keys():
		_drop(id)


func speaking(id: String = "") -> bool:
	var now := Time.get_ticks_msec()
	if id.is_empty():
		return _speaking_until > now
	return _speakers.has(id) and _speakers[id].speaking_until > now


func open_room() -> void:
	var app := get_node_or_null("/root/App")
	if app == null or not in_room() or app.is_blocked() or app.current == &"voice" or is_instance_valid(_dialog):
		return
	if app.match_view != null:
		app.open_pause()
	_dialog = (load("res://UI/Screens/voice.tscn") as PackedScene).instantiate()
	_dialog.set(&"embedded", true)
	app.push_modal(_dialog)


func _draw_indicator() -> void:
	if _overlay == null:
		_overlay = CanvasLayer.new()
		_overlay.layer = 80
		add_child(_overlay)
		_indicator = T.label("", &"small")
		_indicator.add_theme_stylebox_override(&"normal", T.flat(Color(T.INK, 0.88), 14, 5))
		_overlay.add_child(_indicator)
		_indicator.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_indicator.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var app := get_node_or_null("/root/App")
	_overlay.visible = _focused and (app == null or app.current != &"voice")
	var state := "Hold V"
	if mic_muted or prefs.input == 0.0:
		state = "Mic muted"
	elif testing:
		state = "Local test"
	elif speaking():
		state = "Speaking"
	elif open_mic:
		state = "Open mic"
	elif _capturing:
		state = "Mic live"
	elif notice == NEW_LISTENER:
		state = "New listener / Mic off"
	elif not notice.is_empty():
		state = "Check mic"
	var active := PackedStringArray()
	for p in peers():
		if speaking(p.id):
			active.append(display_name(p))
	_indicator.text = "%s   /   %s   /   F6 Voice   F7 %s" % ["Team" if prefs.team_only else "Room", state, "Unmute" if mic_muted else "Mute"]
	if not active.is_empty():
		_indicator.text += "\nTalking   " + ", ".join(active)
	_indicator.reset_size()
	_indicator.position = Vector2(get_viewport().get_visible_rect().size.x - _indicator.size.x - 20, 10)
	_indicator.add_theme_color_override(&"font_color", T.GOLD if _capturing else T.PAPER)
