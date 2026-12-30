extends Node
## Keyboard and gamepad reading, device assignment, hot-plug and remapping.
##
## Bindings belong to a profile: "kb_solo" (one player, both hands), "kb1" (left side), "kb2" (arrows and
## number pad), "pad" (every gamepad, by button position). Each action holds up to MAX_EVENTS events:
##   {"t":"key","c":physical key code,"l":0 any|1 left|2 right}  {"t":"btn","b":JoyButton}  {"t":"axis","a":JoyAxis,"s":1|-1}
##
## A device is {"type":"keyboard"|"pad","profile","id" (-1 for keyboards),"name","family","guid","connected"}.
## Slot 0 without an assigned device is automatic: "kb_solo" plus whichever free gamepad was used last.

signal device_changed(slot: int, device: Dictionary)
signal bindings_changed()
## The player switched between keyboard and gamepad. Button prompts should be drawn again.
signal input_kind_changed(is_gamepad: bool)
## The pause action was pressed by this slot.
signal pause_pressed(slot: int)
## An assigned gamepad was unplugged, or came back.
signal device_lost(slot: int)
signal device_restored(slot: int)
signal pads_changed()
signal prompts_changed()
signal save_failed()

const C = preload("res://Scripts/sim/sim_const.gd")
const Files = preload("res://Scripts/meta/user_files.gd")

const FILE := "controls.json"
const SCHEMA := 2
const MAX_SLOTS := 6
const MAX_PAD_PROFILES := 12
const MAX_EVENTS := 3
const DOUBLE_TAP_TICKS := 14
const CHARGE_TOGGLE_TICKS := 70
## The default gamepad profile and the Controls tab share these values. Other profiles keep their own.
const SHARED_OPTIONS: Array[String] = ["stick_deadzone", "trigger_deadzone", "run_threshold", "rumble_strength"]
const PROFILES: Array[String] = ["kb_solo", "kb1", "kb2", "pad"]
const PROFILE_NAMES := {"kb_solo": "Keyboard", "kb1": "Keyboard left", "kb2": "Keyboard right", "pad": "Gamepad"}
const ACTIONS: Array[String] = [
	"left", "right", "up", "down", "jump", "light", "heavy", "special", "block", "grab", "dodge", "weapon", "ultimate",
	"walk", "sprint", "pause", "discard", "menu_accept", "menu_cancel",
]
const ACTION_NAMES := {
	"left": "Move left", "right": "Move right", "up": "Up", "down": "Down", "jump": "Jump", "light": "Light attack",
	"heavy": "Heavy attack", "special": "Special", "block": "Block", "grab": "Grab", "dodge": "Dodge",
	"weapon": "Pick up / discard weapon", "ultimate": "Ultimate", "walk": "Walk (hold)", "sprint": "Sprint (hold)", "pause": "Pause",
	"discard": "Separate weapon discard", "menu_accept": "Menu confirmation", "menu_cancel": "Menu cancellation",
}
const BIT_PAUSE := 1 << 16 ## Local only, outside the 16-bit match input.
const BIT_DISCARD := 1 << 17
const BIT_PICKUP := 1 << 18
const MENU_ACTIONS := {"menu_accept": &"ui_accept", "menu_cancel": &"ui_cancel", "pause": &"menu_pause"}
const BITS := {
	"left": C.IN_LEFT, "right": C.IN_RIGHT, "up": C.IN_UP, "down": C.IN_DOWN, "jump": C.IN_JUMP, "light": C.IN_LIGHT,
	"heavy": C.IN_HEAVY, "special": C.IN_SPECIAL, "block": C.IN_BLOCK, "grab": C.IN_GRAB, "dodge": C.IN_DODGE,
	"weapon": C.IN_WEAPON, "ultimate": C.IN_ULTIMATE,
	"walk": C.IN_WALK, "sprint": C.IN_SPRINT, "pause": BIT_PAUSE,
	"discard": BIT_DISCARD, "menu_accept": 0, "menu_cancel": 0,
}
const LOCATED_KEYS: Array[int] = [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]
const STICK_AXES: Array[int] = [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]

const PAD_LABELS := {
	"ps5": ["Cross", "Circle", "Square", "Triangle", "Create", "PS", "Options", "L3", "R3", "L1", "R1", "D-pad up", "D-pad down", "D-pad left", "D-pad right", "Mute", "", "", "", "", "Touchpad"],
	"ps4": ["Cross", "Circle", "Square", "Triangle", "Share", "PS", "Options", "L3", "R3", "L1", "R1", "D-pad up", "D-pad down", "D-pad left", "D-pad right", "", "", "", "", "", "Touchpad"],
	"xbox": ["A", "B", "X", "Y", "View", "Xbox", "Menu", "LS", "RS", "LB", "RB", "D-pad up", "D-pad down", "D-pad left", "D-pad right", "Share", "P1", "P2", "P3", "P4", ""],
	"switch": ["B", "A", "Y", "X", "Minus", "Home", "Plus", "Left stick press", "Right stick press", "L", "R", "D-pad up", "D-pad down", "D-pad left", "D-pad right", "Capture", "", "", "", "", ""],
	"generic": ["Button 1", "Button 2", "Button 3", "Button 4", "Back", "Guide", "Start", "L3", "R3", "L1", "R1", "D-pad up", "D-pad down", "D-pad left", "D-pad right", "", "", "", "", "", ""],
}
const TRIGGER_LABELS := {"ps5": ["L2", "R2"], "ps4": ["L2", "R2"], "xbox": ["LT", "RT"], "switch": ["ZL", "ZR"], "generic": ["L2", "R2"]}

## Where controls.json lives. Tests may point it elsewhere before calling load_bindings().
var dir := ""

var _bindings: Dictionary = {}
var _compiled: Dictionary = {}
var _slots: Array[Dictionary] = [{}, {}, {}, {}, {}, {}]
var _auto_pad := -1
var _pads: Dictionary = {}
var _keys_down: Dictionary = {}
var _gamepad_last := false
var _last_family := "generic"
var _last_pad := -1
var _active_keyboard := "kb_solo"
var _profile_names: Dictionary = {}
var _profile_options: Dictionary = {}
var _device_profiles: Dictionary = {}
var _pad_state: Dictionary = {}
var _equipped := PackedByteArray([0, 0, 0, 0, 0, 0])
var load_status := "new"
## The phone is a second source for the first local slot, including online guests.
## Its buttons use the exact same input shaping, simulation bits and rollback path.
var touch: CanvasLayer

var _stick_dead := 0.25
var _trigger_dead := 0.3
var _run_at := 0.7
var _tap_sprint := true
var _tap_jump := false
var _toggle_charge := false
var _toggle_block := false

# Per slot sampling state.
var _frame := PackedInt64Array([-1, -1, -1, -1, -1, -1])
var _cached := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _raw_prev := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _latch := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _latch_frame := PackedInt64Array([-10, -10, -10, -10, -10, -10])
var _tap_dir := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _tap_age := PackedInt32Array([99, 99, 99, 99, 99, 99])
var _sprinting := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _charge_held := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _block_held := PackedInt32Array([0, 0, 0, 0, 0, 0])


func _init() -> void:
	for profile: String in PROFILES:
		_bindings[profile] = default_bindings(profile)
	_compile()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if dir == "":
		dir = Files.base()
	load_bindings()
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		settings.connect("changed", _on_setting_changed)
		# Older saves kept a second copy of these values, which left the Controls tab without effect.
		var stored: Dictionary = (_profile_options.get("pad", {}) as Dictionary).duplicate()
		for key: String in SHARED_OPTIONS:
			if stored.has(key):
				settings.call("set_value", key, stored[key])
				_drop_default_option(key)
		_read_settings(settings)
	# This signal comes before any screen can consume the event, so a key release is never missed.
	get_tree().root.window_input.connect(handle_event)
	if preload("res://UI/theme/ui_theme.gd").mobile:
		touch = load("res://UI/mobile/touch_controls.gd").new()
		add_child(touch)
	# Headless QA never discovers, polls or vibrates the user's physical controllers.
	if DisplayServer.get_name() != "headless":
		Input.joy_connection_changed.connect(_on_joy_connection_changed)
		for id: int in Input.get_connected_joypads():
			_add_pad(id)
	apply_menu_bindings.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		release_all()


## Forgets every held key. Called when the window loses focus.
func release_all() -> void:
	if touch != null:
		touch.reset()
	_keys_down.clear()
	_pad_state.clear()
	for slot: int in MAX_SLOTS:
		_clear_slot_state(slot)


func _clear_slot_state(slot: int) -> void:
	_frame[slot] = -1
	_cached[slot] = 0
	_latch[slot] = 0
	_latch_frame[slot] = -10
	_raw_prev[slot] = 0
	_sprinting[slot] = 0
	_charge_held[slot] = 0
	_block_held[slot] = 0
	_tap_dir[slot] = 0
	_tap_age[slot] = 99


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key in SHARED_OPTIONS:
		_drop_default_option(key)
	_read_settings(get_node("/root/Settings"))


func _drop_default_option(key: String) -> void:
	var options: Dictionary = _profile_options.get("pad", {})
	if not options.has(key):
		return
	options = options.duplicate()
	options.erase(key)
	_profile_options["pad"] = options
	if dir != "" and not save_bindings():
		save_failed.emit()


func _read_settings(settings: Node) -> void:
	_stick_dead = settings.call("get_value", "stick_deadzone", 0.25)
	_trigger_dead = settings.call("get_value", "trigger_deadzone", 0.3)
	_run_at = maxf(float(settings.call("get_value", "run_threshold", 0.7)), _stick_dead + 0.05)
	_tap_sprint = settings.call("get_value", "tap_sprint", true)
	_tap_jump = settings.call("get_value", "tap_jump", false)
	_toggle_charge = settings.call("get_value", "toggle_charge", false)
	_toggle_block = settings.call("get_value", "toggle_block", false)


# ---- Sampling ----

## The input bits of a local slot for this tick. Repeated calls in one physics tick return the same value.
func sample(local_slot: int, equipped: Variant = null) -> int:
	if local_slot < 0 or local_slot >= MAX_SLOTS:
		return 0
	if equipped is bool:
		set_weapon_equipped(local_slot, equipped)
	var frame := Engine.get_physics_frames()
	if _frame[local_slot] != frame:
		_frame[local_slot] = frame
		_cached[local_slot] = _shape(local_slot, _read_raw(local_slot))
	return _cached[local_slot]


func set_weapon_equipped(local_slot: int, equipped: bool) -> void:
	if local_slot >= 0 and local_slot < MAX_SLOTS:
		_equipped[local_slot] = 1 if equipped else 0


## Buttons that are down now, plus any that were pressed and released since the last tick.
func _read_raw(slot: int) -> int:
	var bits := 0
	var device := _slots[slot]
	if device.is_empty():
		if slot != 0:
			return 0
		bits = _read_keys("kb_solo")
		if _auto_pad >= 0:
			bits |= _read_pad(_auto_pad)
	elif device["type"] == "keyboard":
		bits = _read_keys(device["profile"])
	elif device.get("connected", false):
		bits = _read_pad(device["id"])
	if slot == 0 and touch != null:
		bits |= touch.sample()
	if Engine.get_physics_frames() - _latch_frame[slot] <= 2:
		bits |= _latch[slot]
	_latch[slot] = 0
	return bits


func _read_keys(profile: String) -> int:
	if _keys_down.is_empty():
		return 0
	var bits := 0
	var map: Dictionary = _compiled[profile]["keys"]
	for code: int in _keys_down:
		bits |= int(map.get(code, 0))
	return bits


func _read_pad(id: int) -> int:
	if not _pads.has(id):
		return 0
	return _pad_bits(id, _state_for_pad(id, false))


func _pad_bits(id: int, state: Dictionary) -> int:
	var bits := 0
	var profile := str((_pads.get(id, {}) as Dictionary).get("profile", "pad"))
	var options := pad_options(profile)
	var map: Dictionary = _compiled.get(profile, _compiled["pad"])
	var buttons: Dictionary = map["buttons"]
	var down: Dictionary = state.get("buttons", {})
	var axes: Dictionary = state.get("axes", {})
	for button: int in buttons:
		if down.get(button, false):
			bits |= int(buttons[button])
	for entry: Array in map["triggers"]:
		if float(axes.get(entry[0], 0.0)) > float(options["trigger_deadzone"]):
			bits |= int(entry[1])
	for entry: Array in map["sticks"]:
		var value := Vector2(float(axes.get(entry[0], 0.0)), float(axes.get(entry[1], 0.0)))
		bits |= stick_bits(value, entry[2], options["stick_deadzone"], options["run_threshold"])
	return bits


## Turns a stick position into bits. `map` holds the bits for left, right, up and down.
## Round dead zone, eight directions, and a light push walks. Only a stick that moves the fighter can walk.
static func stick_bits(value: Vector2, map: PackedInt32Array, dead: float, run_at: float) -> int:
	var length := value.length()
	if length <= 0.0 or length < dead:
		return 0
	var bits := 0
	var unit := value / length
	# 0.42 is about 25 degrees, so a run with a slightly tilted thumb is not also "up" or "down".
	if absf(unit.x) > 0.42:
		bits |= map[0] if unit.x < 0.0 else map[1]
	if absf(unit.y) > 0.42:
		bits |= map[2] if unit.y < 0.0 else map[3]
	if length < run_at and bits & (C.IN_LEFT | C.IN_RIGHT):
		bits |= C.IN_WALK
	return bits


## Adds tap-to-sprint and the accessibility toggles.
func _shape(slot: int, raw: int) -> int:
	# Separate bindings are gated locally; the simulation still receives only IN_WEAPON.
	if (raw & BIT_DISCARD and _equipped[slot] != 0) or (raw & BIT_PICKUP and _equipped[slot] == 0):
		raw |= C.IN_WEAPON
	raw &= ~(BIT_DISCARD | BIT_PICKUP)
	var pressed := raw & ~_raw_prev[slot]
	_raw_prev[slot] = raw
	var out := raw
	# Opposite directions cancel out.
	if out & C.IN_LEFT and out & C.IN_RIGHT:
		out &= ~(C.IN_LEFT | C.IN_RIGHT)
	if out & C.IN_UP and out & C.IN_DOWN:
		out &= ~(C.IN_UP | C.IN_DOWN)

	_tap_age[slot] = mini(_tap_age[slot] + 1, 99)
	var direction := out & (C.IN_LEFT | C.IN_RIGHT)
	if _tap_sprint:
		var tapped := pressed & direction
		if tapped != 0:
			if _tap_dir[slot] == tapped and _tap_age[slot] <= DOUBLE_TAP_TICKS:
				_sprinting[slot] = tapped
			_tap_dir[slot] = tapped
			_tap_age[slot] = 0
		if _sprinting[slot] != 0:
			if direction == _sprinting[slot]:
				out |= C.IN_SPRINT
			else:
				_sprinting[slot] = 0
	if out & C.IN_SPRINT:
		out &= ~C.IN_WALK
	if _tap_jump and out & C.IN_UP:
		out |= C.IN_JUMP

	if _toggle_charge:
		# First press starts the charge, the next one lets go.
		if pressed & C.IN_HEAVY:
			_charge_held[slot] = 0 if _charge_held[slot] > 0 else CHARGE_TOGGLE_TICKS
		out &= ~C.IN_HEAVY
		if _charge_held[slot] > 0:
			_charge_held[slot] -= 1
			out |= C.IN_HEAVY
	if _toggle_block:
		if pressed & C.IN_BLOCK:
			_block_held[slot] = 1 - _block_held[slot]
		elif pressed & (C.IN_JUMP | C.IN_LIGHT | C.IN_HEAVY | C.IN_SPECIAL | C.IN_WEAPON | C.IN_ULTIMATE):
			_block_held[slot] = 0
		out &= ~C.IN_BLOCK
		if _block_held[slot] == 1:
			out |= C.IN_BLOCK

	if pressed & BIT_PAUSE:
		pause_pressed.emit(slot)
	return out & C.IN_MASK


## Every input event of the window arrives here first.
func handle_event(event: InputEvent) -> void:
	if touch != null and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		if event is InputEventScreenTouch and event.pressed and not event.canceled:
			touch.using_pad(false)
			_note_kind(false)
		touch.handle_touch(event)
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		var code := _key_id(key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode, key.location)
		if key.pressed:
			if key.echo:
				return
			_keys_down[code] = true
			for seat: int in MAX_SLOTS:
				var layout := _keyboard_profile(seat)
				if layout != "" and (_compiled[layout]["keys"] as Dictionary).has(code):
					if _active_keyboard != layout:
						_active_keyboard = layout
						apply_menu_bindings()
						prompts_changed.emit()
					break
			_note_kind(false)
			for slot: int in MAX_SLOTS:
				var profile := _keyboard_profile(slot)
				if profile != "":
					_add_latch(slot, int((_compiled[profile]["keys"] as Dictionary).get(code, 0)))
		else:
			_keys_down.erase(code)
	elif event is InputEventJoypadButton:
		var button := event as InputEventJoypadButton
		if not _pads.has(button.device):
			return
		var state := _observed_state(button.device)
		if button.pressed:
			state["buttons"][int(button.button_index)] = true
		else:
			state["buttons"].erase(int(button.button_index))
		if button.pressed:
			_note_pad(button.device)
			var slot := slot_of_pad(button.device)
			if slot >= 0:
				var profile := str(_pads[button.device].get("profile", "pad"))
				_add_latch(slot, int((_compiled[profile]["buttons"] as Dictionary).get(button.button_index, 0)))
	elif event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if not _pads.has(motion.device) or not is_finite(motion.axis_value):
			return
		var axes: Dictionary = _observed_state(motion.device)["axes"]
		var before := float(axes.get(int(motion.axis), 0.0))
		axes[int(motion.axis)] = clampf(motion.axis_value, -1.0, 1.0)
		if motion.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
			if motion.axis_value > before:
				_latch_trigger(motion.device, int(motion.axis), before, motion.axis_value)
		elif motion.axis in STICK_AXES and absf(motion.axis_value) > 0.5:
			# Ignore jitter from a held stick when a finger takes over.
			var profile := str(_pads[motion.device]["profile"])
			var threshold := maxf(0.5, pad_options(profile)["stick_deadzone"])
			if absf(motion.axis_value) > threshold and (absf(before) <= threshold or before * motion.axis_value < 0):
				_note_pad(motion.device)
	elif event is InputEventMouseButton:
		_note_kind(false)
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length_squared() > 9.0:
		_note_kind(false)


## Block and dodge sit on the triggers by default. A quick tap must count there too, as it does on a button.
func _latch_trigger(id: int, axis: int, before: float, now: float) -> void:
	var profile := str(_pads[id].get("profile", "pad"))
	var dead := float(pad_options(profile)["trigger_deadzone"])
	if before > dead or now <= dead:
		return
	_note_pad(id)
	var slot := slot_of_pad(id)
	if slot < 0:
		return
	for entry: Array in _compiled[profile]["triggers"]:
		if int(entry[0]) == axis:
			_add_latch(slot, int(entry[1]))


func _add_latch(slot: int, bits: int) -> void:
	if bits == 0:
		return
	var frame := Engine.get_physics_frames()
	if frame - _latch_frame[slot] > 2:
		_latch[slot] = 0
	_latch[slot] |= bits
	_latch_frame[slot] = frame


func _note_pad(id: int) -> void:
	if not _pads.has(id):
		_add_pad(id)
		if not _pads.has(id):
			_note_kind(true)
			return
	var different := _last_pad != id or _last_family != str(_pads[id]["family"])
	_last_pad = id
	_last_family = _pads[id]["family"]
	var free := true
	for device: Dictionary in _slots:
		if not device.is_empty() and device["type"] == "pad" and device["id"] == id:
			free = false
	if free and _auto_pad != id:
		_auto_pad = id
		if _slots[0].is_empty():
			device_changed.emit(0, assigned(0))
	if touch != null and slot_of_pad(id) == 0:
		touch.using_pad(true)
	_note_kind(true)
	if different:
		prompts_changed.emit()


func _note_kind(gamepad: bool) -> void:
	if _gamepad_last != gamepad:
		_gamepad_last = gamepad
		input_kind_changed.emit(gamepad)
		prompts_changed.emit()


func last_input_is_gamepad() -> bool:
	return _gamepad_last


func rumble(local_slot: int, weak: float, strong: float, seconds: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var settings := get_node_or_null("/root/Settings")
	if settings != null and not settings.call("get_value", "rumble", true):
		return
	var device := assigned(local_slot)
	if device.get("type", "") == "pad" and device.get("connected", false) and not device.get("simulated", true):
		var options := pad_options(str(device.get("profile", "pad")))
		if not options["rumble"]:
			return
		var strength := float(options["rumble_strength"])
		Input.start_joy_vibration(device["id"], clampf(weak * strength, 0.0, 1.0), clampf(strong * strength, 0.0, 1.0), clampf(seconds, 0.01, 2.0))


# ---- Devices ----

## Everything a player can choose: the keyboard layouts, then each connected gamepad.
func devices() -> Array[Dictionary]:
	var out: Array[Dictionary] = [keyboard_device("kb_solo"), keyboard_device("kb1"), keyboard_device("kb2")]
	var ids := _pads.keys()
	ids.sort()
	for id: int in ids:
		out.append((_pads[id] as Dictionary).duplicate())
	return out


static func keyboard_device(profile: String) -> Dictionary:
	return {
		"type": "keyboard", "profile": profile, "id": -1, "name": PROFILE_NAMES[profile], "family": "keyboard",
		"guid": "", "connected": true,
	}


## A split keyboard or a second pad belongs only to the local versus match and its rematches.
func use_single_player_devices() -> void:
	# Free the other slots before slot 0 chooses its fallback controller.
	for slot in range(MAX_SLOTS - 1, -1, -1):
		if not _slots[slot].is_empty():
			_set_slot(slot, {})
	_equipped.fill(0)
	if _active_keyboard != "kb_solo":
		_active_keyboard = "kb_solo"
		apply_menu_bindings()
		prompts_changed.emit()


## Gives a device to a slot. An empty dictionary frees the slot. A device that another slot holds moves here.
func assign(local_slot: int, device: Dictionary) -> void:
	if local_slot < 0 or local_slot >= MAX_SLOTS:
		return
	var next := {}
	if device.get("type", "") == "pad":
		var id := int(device.get("id", -1))
		next = (_pads[id] as Dictionary).duplicate() if _pads.has(id) else device.duplicate()
		next.merge({"name": "Gamepad", "guid": "", "family": "generic"})
		next["profile"] = str(next.get("profile", "pad")) if _bindings.has(str(next.get("profile", "pad"))) else "pad"
		next["connected"] = _pads.has(id)
	elif device.get("type", "") == "keyboard" and str(device.get("profile", "")) in ["kb_solo", "kb1", "kb2"]:
		next = keyboard_device(device["profile"])
	if not next.is_empty():
		for other: int in MAX_SLOTS:
			if other != local_slot and _collides(_slots[other], next):
				_set_slot(other, {})
	_set_slot(local_slot, next)


func _set_slot(slot: int, device: Dictionary) -> void:
	_slots[slot] = device
	_clear_slot_state(slot)
	if device.get("type", "") == "pad" and device["id"] == _auto_pad:
		_auto_pad = -1
	if slot == 0 and device.is_empty() and _auto_pad < 0:
		_auto_pad = _first_free_pad()
	device_changed.emit(slot, assigned(slot))
	prompts_changed.emit()


## The one-player layout and the left layout share keys, so only one of them can be in use.
static func _collides(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or a["type"] != b["type"]:
		return false
	if a["type"] == "pad":
		return a["id"] == b["id"]
	return a["profile"] == b["profile"] or (a["profile"] != "kb2" and b["profile"] != "kb2")


## The device of a slot, or {}. For an automatic slot 0 this is the device used last, with "auto": true.
func assigned(local_slot: int) -> Dictionary:
	if local_slot < 0 or local_slot >= MAX_SLOTS:
		return {}
	var device := _slots[local_slot]
	if device.is_empty() and local_slot == 0:
		var auto := keyboard_device("kb_solo")
		if _gamepad_last and _pads.has(_auto_pad):
			auto = (_pads[_auto_pad] as Dictionary).duplicate()
		auto["auto"] = true
		return auto
	return device.duplicate()


## The device behind an input event, for "press a button to join". {} when it is not a button press.
## Keyboard events return "kb1" or "kb2" by the side of the key, or "kb_solo" for a key only that layout uses.
func device_for_event(event: InputEvent) -> Dictionary:
	if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed and _pads.has(event.device):
		return (_pads[event.device] as Dictionary).duplicate()
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key := event as InputEventKey
		var code := _key_id(key.physical_keycode, key.location)
		for profile: String in ["kb1", "kb2", "kb_solo"]:
			if (_compiled[profile]["keys"] as Dictionary).has(code):
				return keyboard_device(profile)
	return {}


## The slot that holds this device, or -1.
func slot_of(device: Dictionary) -> int:
	for slot: int in MAX_SLOTS:
		var held := _slots[slot]
		if not held.is_empty() and held["type"] == device.get("type") and held["id"] == device.get("id") and held["profile"] == device.get("profile"):
			return slot
	return -1


## The slot a gamepad plays for, including the automatic slot 0. -1 when it is free.
func slot_of_pad(id: int) -> int:
	if not _pads.has(id):
		return -1
	for slot: int in MAX_SLOTS:
		if not _slots[slot].is_empty() and _slots[slot]["type"] == "pad" and _slots[slot]["id"] == id:
			return slot
	return 0 if _slots[0].is_empty() and id == _auto_pad else -1


func _keyboard_profile(slot: int) -> String:
	if _slots[slot].is_empty():
		return "kb_solo" if slot == 0 else ""
	return _slots[slot]["profile"] if _slots[slot]["type"] == "keyboard" else ""


func _first_free_pad() -> int:
	var ids := _pads.keys()
	ids.sort()
	for id: int in ids:
		if slot_of_pad(id) < 0:
			return id
	return -1


func _add_pad(id: int) -> void:
	# Synthetic events and buffered input after an unplug have no live device to query.
	if DisplayServer.get_name() == "headless" or not Input.get_connected_joypads().has(id):
		return
	var info := Input.get_joy_info(id)
	var pad_name := Input.get_joy_name(id)
	add_pad(id, pad_name if pad_name != "" else "Gamepad", Input.get_joy_guid(id), int(info.get("vendor_id", 0)), int(info.get("product_id", 0)), Input.is_joy_known(id), false)


## Reconnect only to a matching identity. An unrelated controller never steals a missing player's seat.
## Direct registrations default to simulated, so unit tests never poll or vibrate physical hardware.
func add_pad(id: int, pad_name: String, guid: String, vendor: int = 0, product: int = 0, known: bool = false, simulated: bool = true) -> void:
	var profile := str(_device_profiles.get(guid, "pad")) if guid != "" else "pad"
	if not _bindings.has(profile):
		profile = "pad"
	var pad := {
		"type": "pad", "profile": profile, "id": id, "name": pad_name, "guid": guid,
		"family": pad_family(pad_name, vendor, product), "connected": true, "known": known, "simulated": simulated,
	}
	_pads[id] = pad
	_pad_state.erase(id)
	var waiting := -1
	for slot: int in MAX_SLOTS:
		var held := _slots[slot]
		if held.is_empty() or held["type"] != "pad" or held["connected"]:
			continue
		if (guid != "" and held.get("guid", "") == guid) or (guid == "" and held.get("guid", "") == "" and held.get("name", "") == pad_name):
			waiting = slot
			break
	if waiting >= 0:
		var restored_profile := str(_slots[waiting].get("profile", profile))
		pad["profile"] = restored_profile if _bindings.has(restored_profile) else "pad"
		_set_slot(waiting, pad.duplicate())
		device_restored.emit(waiting)
	elif _auto_pad < 0:
		_auto_pad = id
	apply_menu_bindings()
	pads_changed.emit()
	prompts_changed.emit()


func remove_pad(id: int) -> void:
	if touch != null and slot_of_pad(id) == 0:
		touch.using_pad(false)
	# Player one normally has no assigned device. Losing the controller they are playing with still counts.
	var in_use := _slots[0].is_empty() and _auto_pad == id and _last_pad == id and _gamepad_last
	_pads.erase(id)
	_pad_state.erase(id)
	if _last_pad == id:
		_last_pad = -1
		_last_family = "generic"
		_note_kind(false)
	if _auto_pad == id:
		_auto_pad = _first_free_pad()
		if _slots[0].is_empty():
			device_changed.emit(0, assigned(0))
	if in_use:
		_clear_slot_state(0)
		device_lost.emit(0)
	for slot: int in MAX_SLOTS:
		if not _slots[slot].is_empty() and _slots[slot]["type"] == "pad" and _slots[slot]["id"] == id:
			_slots[slot]["connected"] = false
			_clear_slot_state(slot)
			device_changed.emit(slot, assigned(slot))
			device_lost.emit(slot)
	apply_menu_bindings()
	pads_changed.emit()
	prompts_changed.emit()


func _on_joy_connection_changed(id: int, connected: bool) -> void:
	if connected:
		_add_pad(id)
	else:
		remove_pad(id)


static func pad_family(pad_name: String, vendor: int = 0, product: int = 0) -> String:
	var lower := pad_name.to_lower()
	# Some browsers report only the Gamepad API name and USB IDs.
	if vendor == 0:
		for code: String in ["054c", "057e", "045e"]:
			if lower.begins_with(code + "-") or lower.contains("vendor: " + code):
				vendor = code.hex_to_int()
				break
	var sony5 := vendor == 0x054c and (product in [0x0ce6, 0x0df2] or lower.contains("0ce6") or lower.contains("0df2"))
	if sony5 or lower.contains("dualsense") or lower.contains("dual sense") or lower.contains("ps5") or lower.contains("playstation 5"):
		return "ps5"
	if vendor == 0x054c or lower.contains("dualshock") or lower.contains("dual shock") or lower.contains("ps4") or lower.contains("playstation") or lower.contains("sony"):
		return "ps4"
	if vendor == 0x057e or lower.contains("nintendo") or lower.contains("switch") or lower.contains("joy-con"):
		return "switch"
	if vendor == 0x045e or lower.contains("xbox") or lower.contains("xinput") or lower.contains("x360") or lower.contains("x-box"):
		return "xbox"
	return "generic"


# ---- Bindings ----

func actions() -> PackedStringArray:
	return PackedStringArray(ACTIONS)


func profiles() -> PackedStringArray:
	return PackedStringArray(_bindings.keys())


static func is_pad_profile(profile: String) -> bool:
	return profile == "pad" or profile.begins_with("pad_")


func profile_name(profile: String) -> String:
	return str(PROFILE_NAMES.get(profile, _profile_names.get(profile, "Gamepad profile")))


static func default_bindings(profile: String) -> Dictionary:
	match profile:
		"kb_solo":
			return {
				"left": [_k(KEY_A)], "right": [_k(KEY_D)], "up": [_k(KEY_W)], "down": [_k(KEY_S)], "jump": [_k(KEY_SPACE)],
				"light": [_k(KEY_J)], "heavy": [_k(KEY_K)], "special": [_k(KEY_L)], "block": [_k(KEY_SHIFT, 1)],
				"grab": [_k(KEY_I)], "dodge": [_k(KEY_O)], "weapon": [_k(KEY_Q)], "ultimate": [_k(KEY_U)],
				"walk": [_k(KEY_CTRL, 1)], "sprint": [_k(KEY_E)], "pause": [_k(KEY_ESCAPE)],
				"discard": [], "menu_accept": [_k(KEY_ENTER), _k(KEY_SPACE), _k(KEY_KP_ENTER)], "menu_cancel": [_k(KEY_ESCAPE)],
			}
		"kb1":
			return {
				"left": [_k(KEY_A)], "right": [_k(KEY_D)], "up": [_k(KEY_W)], "down": [_k(KEY_S)], "jump": [_k(KEY_SPACE)],
				"light": [_k(KEY_F)], "heavy": [_k(KEY_G)], "special": [_k(KEY_H)], "block": [_k(KEY_SHIFT, 1)],
				"grab": [_k(KEY_R)], "dodge": [_k(KEY_T)], "weapon": [_k(KEY_Q)], "ultimate": [_k(KEY_Y)],
				"walk": [_k(KEY_CTRL, 1)], "sprint": [_k(KEY_E)], "pause": [_k(KEY_ESCAPE)],
				"discard": [], "menu_accept": [_k(KEY_ENTER), _k(KEY_SPACE), _k(KEY_KP_ENTER)], "menu_cancel": [_k(KEY_ESCAPE)],
			}
		"kb2":
			# The second key of each pair is for keyboards without a number pad.
			return {
				"left": [_k(KEY_LEFT)], "right": [_k(KEY_RIGHT)], "up": [_k(KEY_UP)], "down": [_k(KEY_DOWN)],
				"jump": [_k(KEY_KP_0), _k(KEY_SHIFT, 2)], "light": [_k(KEY_KP_1), _k(KEY_COMMA)], "heavy": [_k(KEY_KP_2), _k(KEY_PERIOD)],
				"special": [_k(KEY_KP_3), _k(KEY_SLASH)], "block": [_k(KEY_KP_4), _k(KEY_SEMICOLON)],
				"grab": [_k(KEY_KP_5), _k(KEY_APOSTROPHE)], "dodge": [_k(KEY_KP_6), _k(KEY_BRACKETLEFT)],
				"weapon": [_k(KEY_KP_9), _k(KEY_ENTER)], "ultimate": [_k(KEY_KP_ADD), _k(KEY_P)],
				"walk": [_k(KEY_KP_7), _k(KEY_CTRL, 2)], "sprint": [_k(KEY_KP_8), _k(KEY_BRACKETRIGHT)], "pause": [_k(KEY_KP_ENTER), _k(KEY_BACKSPACE)],
				"discard": [], "menu_accept": [_k(KEY_ENTER), _k(KEY_SPACE), _k(KEY_KP_ENTER)], "menu_cancel": [_k(KEY_ESCAPE)],
			}
	return {
		"left": [_a(JOY_AXIS_LEFT_X, -1), _b(JOY_BUTTON_DPAD_LEFT)], "right": [_a(JOY_AXIS_LEFT_X, 1), _b(JOY_BUTTON_DPAD_RIGHT)],
		"up": [_a(JOY_AXIS_LEFT_Y, -1), _b(JOY_BUTTON_DPAD_UP)], "down": [_a(JOY_AXIS_LEFT_Y, 1), _b(JOY_BUTTON_DPAD_DOWN)],
		"jump": [_b(JOY_BUTTON_A)], "light": [_b(JOY_BUTTON_X)], "heavy": [_b(JOY_BUTTON_Y)], "special": [_b(JOY_BUTTON_B)],
		"block": [_a(JOY_AXIS_TRIGGER_LEFT, 1)], "grab": [_b(JOY_BUTTON_RIGHT_SHOULDER)], "dodge": [_a(JOY_AXIS_TRIGGER_RIGHT, 1)],
		"weapon": [_b(JOY_BUTTON_RIGHT_STICK)], "ultimate": [_b(JOY_BUTTON_BACK)],
		"walk": [_b(JOY_BUTTON_LEFT_STICK)], "sprint": [_b(JOY_BUTTON_LEFT_SHOULDER)], "pause": [_b(JOY_BUTTON_START)],
		"discard": [], "menu_accept": [_b(JOY_BUTTON_A)], "menu_cancel": [_b(JOY_BUTTON_B)],
	}


static func _k(code: int, location: int = 0) -> Dictionary:
	return {"t": "key", "c": code, "l": location}


static func _b(button: int) -> Dictionary:
	return {"t": "btn", "b": button}


static func _a(axis: int, direction: int) -> Dictionary:
	return {"t": "axis", "a": axis, "s": direction}


## The events of an action. A copy.
func binding(profile: String, action: String) -> Array:
	return ((_bindings.get(profile, {}) as Dictionary).get(action, []) as Array).duplicate(true)


## Replaces the events of an action and saves. InputEvents are accepted too.
## An event that another action of the same profile uses moves here. If that leaves the other action empty,
## it receives the events this action gives up, so nothing ends up without a button.
func set_binding(profile: String, action: String, events: Array) -> bool:
	if not _bindings.has(profile) or not action in ACTIONS:
		return false
	var clean: Array = []
	for event: Variant in events:
		var entry := _clean_event(profile, event_from_input(event as InputEvent) if event is InputEvent else event)
		if not entry.is_empty() and _fits(profile, entry) and _index_of(clean, entry) < 0 and clean.size() < MAX_EVENTS:
			clean.append(entry)
	if clean.is_empty() and action != "discard":
		return false
	# Work on a copy: a later conflict or failed write must not partially change another action.
	var before: Dictionary = _bindings[profile]
	var map: Dictionary = before.duplicate(true)
	var spare: Array = []
	for old: Dictionary in map[action]:
		if _index_of(clean, old) < 0:
			spare.append(old)
	for other: String in ACTIONS:
		if other == action or not _same_context(action, other):
			continue
		var kept: Array = []
		for entry: Dictionary in map[other]:
			if _index_of(clean, entry) < 0:
				kept.append(entry)
		if kept.size() == (map[other] as Array).size():
			continue
		if kept.is_empty() and other != "discard":
			if spare.is_empty():
				# Nothing to trade. Refuse, because `other` would lose its last button.
				return false
			kept.append(spare.pop_front())
		map[other] = kept
	map[action] = clean
	_bindings[profile] = map
	if dir != "" and not save_bindings():
		_bindings[profile] = before
		save_failed.emit()
		return false
	_bindings_updated()
	return true


## Replaces one event of an action (index 0, 1 or 2), for a "press a key" prompt.
## Returns {"ok", "swapped": actions that changed}.
func rebind(profile: String, action: String, index: int, event: InputEvent) -> Dictionary:
	var entry := event_from_input(event)
	if entry.is_empty() or not _bindings.has(profile) or not action in ACTIONS or not _fits(profile, entry):
		return {"ok": false, "swapped": PackedStringArray()}
	var swapped := conflicts(profile, action, entry)
	var events := binding(profile, action)
	var existing := _index_of(events, entry)
	if existing >= 0:
		return {"ok": true, "swapped": PackedStringArray()}
	if index >= 0 and index < events.size():
		events[index] = entry
	elif events.size() < MAX_EVENTS:
		events.append(entry)
	else:
		events[MAX_EVENTS - 1] = entry
	var ok := set_binding(profile, action, events)
	return {"ok": ok, "swapped": swapped if ok else PackedStringArray()}


## The other actions of this profile that use the event.
func conflicts(profile: String, action: String, event: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for other: String in ACTIONS:
		if other != action and _same_context(action, other) and _index_of(binding(profile, other), event) >= 0:
			out.append(other)
	return out


static func _same_context(a: String, b: String) -> bool:
	return a.begins_with("menu_") == b.begins_with("menu_")


## Keys that both two-player layouts use, as [["kb1 action", "kb2 action"], ..]. Empty when all is well.
func shared_keyboard_conflicts() -> Array:
	var out: Array = []
	for action: String in ACTIONS:
		if action.begins_with("menu_"):
			continue
		for event: Dictionary in binding("kb1", action):
			for other: String in conflicts("kb2", "", event):
				out.append([action, other])
	return out


## Resets one profile, or every profile when `profile` is "".
func reset_bindings(profile: String) -> bool:
	var before := _bindings.duplicate(true)
	for id: String in profiles():
		if profile == "" or profile == id:
			_bindings[id] = default_bindings(id)
	if dir != "" and not save_bindings():
		_bindings = before
		save_failed.emit()
		return false
	_bindings_updated()
	return true


func _bindings_updated() -> void:
	_compile()
	release_all()
	apply_menu_bindings()
	bindings_changed.emit()
	prompts_changed.emit()


## Turns a pressed key, button, trigger or stick into a binding event. {} when it cannot be bound.
static func event_from_input(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var key := event as InputEventKey
		var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		if not key.pressed or key.echo or code == KEY_NONE:
			return {}
		return _k(code, key.location if code in LOCATED_KEYS else 0)
	if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
		return _b((event as InputEventJoypadButton).button_index)
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.6:
		var motion := event as InputEventJoypadMotion
		return _a(motion.axis, 1 if motion.axis_value > 0.0 else -1)
	return {}


static func _fits(profile: String, event: Dictionary) -> bool:
	return (event["t"] == "key") == (not is_pad_profile(profile))


static func _clean_event(profile: String, data: Variant) -> Dictionary:
	if not data is Dictionary:
		return {}
	var event := data as Dictionary
	var out := {}
	match str(event.get("t", "")):
		"key":
			if _number(event.get("c")) > 0:
				out = _k(_number(event.get("c")), clampi(_number(event.get("l")), 0, 2))
		"btn":
			if _valid_number(event.get("b")) and _number(event["b"]) in range(0, JOY_BUTTON_MAX):
				out = _b(_number(event["b"]))
		"axis":
			if _valid_number(event.get("a")) and _number(event["a"]) in range(0, JOY_AXIS_SDL_MAX) and _number(event.get("s")) in [-1, 1]:
				out = _a(_number(event["a"]), _number(event["s"]))
				if out["a"] in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT] and out["s"] != 1:
					return {}
	return out if not out.is_empty() and _fits(profile, out) else {}


static func _number(value: Variant) -> int:
	return int(value) if _valid_number(value) else 0


static func _valid_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value))


static func _index_of(events: Array, event: Dictionary) -> int:
	for i: int in events.size():
		var entry: Dictionary = events[i]
		if entry["t"] != event.get("t"):
			continue
		if entry["t"] == "key" and entry["c"] == event["c"] and (entry["l"] == event["l"] or entry["l"] == 0 or event["l"] == 0):
			return i
		if entry["t"] == "btn" and entry["b"] == event["b"]:
			return i
		if entry["t"] == "axis" and entry["a"] == event["a"] and entry["s"] == event["s"]:
			return i
	return -1


static func _key_id(code: int, location: int) -> int:
	return code * 4 + (location if code in LOCATED_KEYS else 0)


## Builds the lookup tables that sample() reads.
func _compile() -> void:
	_compiled.clear()
	for profile: String in profiles():
		var key_bits := {}
		var button_bits := {}
		var triggers: Array[Array] = []
		var axis_bits := {}
		for action: String in ACTIONS:
			var bit: int = BITS[action]
			if bit == 0:
				continue
			if action == "weapon" and not (_bindings[profile]["discard"] as Array).is_empty():
				bit = BIT_PICKUP
			for event: Dictionary in _bindings[profile][action]:
				match str(event["t"]):
					"key":
						var locations := [event["l"]] if event["l"] != 0 else [0, 1, 2]
						for location: int in locations:
							var code := _key_id(event["c"], location)
							key_bits[code] = int(key_bits.get(code, 0)) | bit
					"btn":
						button_bits[event["b"]] = int(button_bits.get(event["b"], 0)) | bit
					"axis":
						if event["a"] in STICK_AXES:
							axis_bits[Vector2i(event["a"], event["s"])] = int(axis_bits.get(Vector2i(event["a"], event["s"]), 0)) | bit
						else:
							triggers.append([event["a"], bit])
		var sticks: Array[Array] = []
		for pair: Vector2i in [Vector2i(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y), Vector2i(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)]:
			var map := PackedInt32Array([
				axis_bits.get(Vector2i(pair.x, -1), 0), axis_bits.get(Vector2i(pair.x, 1), 0),
				axis_bits.get(Vector2i(pair.y, -1), 0), axis_bits.get(Vector2i(pair.y, 1), 0),
			])
			if map != PackedInt32Array([0, 0, 0, 0]):
				sticks.append([pair.x, pair.y, map])
		_compiled[profile] = {"keys": key_bits, "buttons": button_bits, "triggers": triggers, "sticks": sticks}


func load_bindings() -> void:
	_bindings.clear()
	_profile_names.clear()
	_profile_options.clear()
	_device_profiles.clear()
	for profile: String in PROFILES:
		_bindings[profile] = default_bindings(profile)
	var data: Variant = Files.parse(Files.read_text(dir + FILE))
	load_status = "ok" if data is Dictionary and data.get("profiles") is Dictionary else "new"
	if load_status != "ok":
		data = Files.parse(Files.read_text(dir + FILE + ".bak"))
		if data is Dictionary and data.get("profiles") is Dictionary:
			load_status = "recovered"
		elif FileAccess.file_exists(dir + FILE):
			load_status = "reset"
	if data is Dictionary and (data as Dictionary).get("profiles") is Dictionary:
		var names: Variant = data.get("profile_names", {})
		if names is Dictionary:
			for id: Variant in names:
				if id is String and id.begins_with("pad_") and id.length() <= 32 and _profile_names.size() < MAX_PAD_PROFILES and data["profiles"].get(id) is Dictionary and names[id] is String:
					_bindings[id] = default_bindings(id)
					_profile_names[id] = str(names[id]).strip_edges().left(40)
		var options: Variant = data.get("profile_options", {})
		if options is Dictionary:
			for id: String in profiles():
				if is_pad_profile(id) and options.get(id) is Dictionary:
					_profile_options[id] = _clean_options(options[id])
		var linked: Variant = data.get("device_profiles", {})
		if linked is Dictionary:
			for guid: Variant in linked:
				if guid is String and guid != "" and guid.length() <= 128 and linked[guid] is String and _bindings.has(linked[guid]) and is_pad_profile(linked[guid]) and _device_profiles.size() < 128:
					_device_profiles[guid] = linked[guid]
		# Restore every saved layout before choosing keys for actions missing from older saves.
		var pending: Array[Array] = []
		for profile: String in profiles():
			for action: String in ["weapon", "ultimate"]:
				pending.append([profile, action, _bindings[profile][action]])
				_bindings[profile][action] = []
			var saved: Variant = data["profiles"].get(profile)
			if not saved is Dictionary:
				continue
			for action: String in ACTIONS:
				if not (saved as Dictionary).get(action) is Array:
					continue
				var events: Array = []
				for entry: Variant in saved[action]:
					var clean := _clean_event(profile, entry)
					if not clean.is_empty() and events.size() < MAX_EVENTS and _index_of(events, clean) < 0:
						events.append(clean)
				if not events.is_empty():
					_bindings[profile][action] = events
		for item: Array in pending:
			var events: Array = _bindings[item[0]][item[1]]
			if events.is_empty():
				for preferred: Dictionary in item[2]:
					var free := _free_default(item[0], preferred)
					if not free.is_empty():
						events.append(free)
	_compile()
	apply_menu_bindings()


## A custom layout may already use the new key, even on the other half of a shared keyboard.
## Never swap away an existing binding during migration.
func _free_default(profile: String, preferred: Dictionary) -> Dictionary:
	var layouts := [profile]
	var choices := [preferred]
	match "pad" if is_pad_profile(profile) else profile:
		"pad":
			choices.append_array([_a(JOY_AXIS_RIGHT_Y, -1), _a(JOY_AXIS_RIGHT_Y, 1), _a(JOY_AXIS_RIGHT_X, 1), _a(JOY_AXIS_RIGHT_X, -1)])
		"kb2":
			layouts.append_array(["kb1", "kb_solo"])
			if preferred["c"] in [KEY_KP_9, KEY_KP_ADD]:
				choices.append_array([_k(KEY_KP_SUBTRACT), _k(KEY_KP_MULTIPLY), _k(KEY_KP_DIVIDE)])
			else:
				choices.append_array([_k(KEY_BACKSLASH), _k(KEY_EQUAL), _k(KEY_MINUS), _k(KEY_0), _k(KEY_9)])
		_:
			layouts.append("kb2")
			choices.append_array([_k(KEY_V), _k(KEY_B), _k(KEY_C), _k(KEY_X), _k(KEY_Z), _k(KEY_2), _k(KEY_3)])
	# A player may have assigned the entire right stick or the usual spare keys.
	# Consider original controls they freed up, except the always-active menu pause button.
	var defaults := default_bindings(profile)
	for action: String in ACTIONS:
		if action not in ["weapon", "ultimate", "pause", "menu_accept", "menu_cancel"]:
			choices.append_array(defaults[action])
	for candidate: Dictionary in choices:
		var taken := false
		for layout: String in layouts:
			if not conflicts(layout, "", candidate).is_empty():
				taken = true
				break
		if not taken:
			return candidate
	return {}


func save_bindings() -> bool:
	if dir == "":
		return false
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir + FILE
	var previous: Variant = Files.parse(Files.read_text(path))
	if previous is Dictionary and previous.get("profiles") is Dictionary:
		if not Files.write_atomic(path + ".bak", JSON.stringify(previous, "\t")):
			return false
	return Files.write_atomic(path, JSON.stringify({"schema": SCHEMA, "profiles": _bindings, "profile_names": _profile_names, "profile_options": _profile_options, "device_profiles": _device_profiles}, "\t"))


# ---- Saved controller profiles and read-only diagnostics ----

func create_pad_profile(title: String, source: String = "pad") -> String:
	if not _bindings.has(source) or not is_pad_profile(source) or _profile_names.size() >= MAX_PAD_PROFILES:
		return ""
	var index := 1
	while _bindings.has("pad_%d" % index):
		index += 1
	var id := "pad_%d" % index
	_bindings[id] = (_bindings[source] as Dictionary).duplicate(true)
	_profile_names[id] = title.strip_edges().left(40) if title.strip_edges() != "" else "Controller profile %d" % index
	_profile_options[id] = pad_options(source)
	if dir != "" and not save_bindings():
		_bindings.erase(id)
		_profile_names.erase(id)
		_profile_options.erase(id)
		save_failed.emit()
		return ""
	_bindings_updated()
	return id


## Removes a saved profile. Controllers that used it return to the default gamepad layout.
func delete_pad_profile(profile: String) -> bool:
	if not _profile_names.has(profile) or not _bindings.has(profile):
		return false
	var before: Array[Dictionary] = [_bindings.duplicate(), _profile_names.duplicate(), _profile_options.duplicate(), _device_profiles.duplicate()]
	_bindings.erase(profile)
	_profile_names.erase(profile)
	_profile_options.erase(profile)
	for guid: String in _device_profiles.keys():
		if _device_profiles[guid] == profile:
			_device_profiles.erase(guid)
	if dir != "" and not save_bindings():
		_bindings = before[0]
		_profile_names = before[1]
		_profile_options = before[2]
		_device_profiles = before[3]
		save_failed.emit()
		return false
	for id: int in _pads:
		if _pads[id]["profile"] == profile:
			_pads[id]["profile"] = "pad"
	var moved: Array[int] = []
	for slot: int in MAX_SLOTS:
		if _slots[slot].get("profile", "") == profile:
			_slots[slot]["profile"] = "pad"
			moved.append(slot)
	_bindings_updated()
	for slot: int in moved:
		device_changed.emit(slot, assigned(slot))
	pads_changed.emit()
	return true


func set_pad_profile(id: int, profile: String) -> bool:
	if not _pads.has(id) or not _bindings.has(profile) or not is_pad_profile(profile):
		return false
	var previous := _device_profiles.duplicate()
	var guid := str(_pads[id].get("guid", ""))
	if guid != "":
		_device_profiles[guid] = profile
	if dir != "" and not save_bindings():
		_device_profiles = previous
		save_failed.emit()
		return false
	_pads[id]["profile"] = profile
	for slot: int in MAX_SLOTS:
		if _slots[slot].get("type", "") == "pad" and int(_slots[slot].get("id", -1)) == id:
			_slots[slot]["profile"] = profile
			_clear_slot_state(slot)
			device_changed.emit(slot, assigned(slot))
	apply_menu_bindings()
	pads_changed.emit()
	prompts_changed.emit()
	return true


func pad_options(profile: String = "pad") -> Dictionary:
	var settings := get_node_or_null("/root/Settings") if is_inside_tree() else null
	var defaults := {"stick_deadzone": _stick_dead, "trigger_deadzone": _trigger_dead, "run_threshold": _run_at,
		"rumble": true, "rumble_strength": 1.0}
	if settings != null:
		defaults["rumble"] = settings.call("get_value", "rumble", true)
		defaults["rumble_strength"] = settings.call("get_value", "rumble_strength", 1.0)
	defaults.merge(_profile_options.get(profile, {}), true)
	defaults["run_threshold"] = maxf(float(defaults["run_threshold"]), float(defaults["stick_deadzone"]) + 0.05)
	return defaults


static func _clean_options(raw: Dictionary) -> Dictionary:
	var out := {}
	for key: String in ["stick_deadzone", "trigger_deadzone", "run_threshold", "rumble_strength"]:
		var value: Variant = raw.get(key)
		if (value is float or value is int) and is_finite(float(value)):
			var limits: Array = {"stick_deadzone": [0.05, 0.7], "trigger_deadzone": [0.05, 0.9], "run_threshold": [0.3, 0.95], "rumble_strength": [0.0, 1.0]}[key]
			out[key] = clampf(float(value), limits[0], limits[1])
	if raw.get("rumble") is bool:
		out["rumble"] = raw["rumble"]
	return out


func set_pad_option(profile: String, key: String, value: Variant) -> bool:
	if not _bindings.has(profile) or not is_pad_profile(profile):
		return false
	var clean := _clean_options({key: value})
	if clean.is_empty():
		return false
	var settings := get_node_or_null("/root/Settings") if is_inside_tree() else null
	if profile == "pad" and key in SHARED_OPTIONS and settings != null:
		settings.call("set_value", key, clean[key])
		_drop_default_option(key)
		_bindings_updated()
		return true
	var previous := _profile_options.duplicate(true)
	var options: Dictionary = _profile_options.get(profile, {}).duplicate()
	options.merge(clean, true)
	_profile_options[profile] = options
	if dir != "" and not save_bindings():
		_profile_options = previous
		save_failed.emit()
		return false
	_bindings_updated()
	return true


func _observed_state(id: int) -> Dictionary:
	if not _pad_state.has(id):
		_pad_state[id] = {"buttons": {}, "axes": {}}
	return _pad_state[id]


func _state_for_pad(id: int, all_buttons: bool = true) -> Dictionary:
	var state := _observed_state(id)
	if _pads[id].get("simulated", true) or DisplayServer.get_name() == "headless":
		return state
	# Godot's established mapping database supplies normalized buttons and axes.
	state["buttons"].clear()
	var buttons: Array = range(JOY_BUTTON_MAX) if all_buttons else (_compiled[str(_pads[id].get("profile", "pad"))]["buttons"] as Dictionary).keys()
	for button: int in buttons:
		if Input.is_joy_button_pressed(id, button as JoyButton):
			state["buttons"][button] = true
	for axis: int in JOY_AXIS_SDL_MAX:
		state["axes"][axis] = Input.get_joy_axis(id, axis as JoyAxis)
	return state


func pad_snapshot(id: int) -> Dictionary:
	if not _pads.has(id):
		return {"id": id, "name": "No controller connected", "connected": false, "buttons": {}, "axes": {}, "actions": []}
	var out: Dictionary = _pads[id].duplicate(true)
	var state := _state_for_pad(id)
	out.merge(state.duplicate(true))
	out["profile_name"] = profile_name(str(out.get("profile", "pad")))
	out["options"] = pad_options(str(out.get("profile", "pad")))
	var raw := _pad_bits(id, state)
	var active: Array[String] = []
	for action: String in ACTIONS:
		var bit := int(BITS[action])
		if action == "weapon":
			bit |= BIT_PICKUP
		if bit != 0 and raw & bit:
			active.append(str(ACTION_NAMES[action]))
	out["actions"] = active
	return out


# ---- Menu bindings and prompts ----

func prompt_device(local_slot: int = -1) -> Dictionary:
	if local_slot >= 0:
		return assigned(local_slot)
	if _gamepad_last and _pads.has(_last_pad):
		return _pads[_last_pad].duplicate()
	return keyboard_device(_active_keyboard)


func prompt_binding(action: String, local_slot: int = -1) -> Dictionary:
	var mapped := {"ui_accept": "menu_accept", "ui_cancel": "menu_cancel", "menu_pause": "pause"}
	var actual := str(mapped.get(action, action))
	var device := prompt_device(local_slot)
	var entries := binding(str(device.get("profile", "kb_solo")), actual)
	# The app installs shortcuts separately from the remappable menu actions.
	# Use their physical keys too, so AZERTY/QWERTZ labels follow the OS.
	if entries.is_empty() and action in ["menu_alt", "menu_extra", "menu_tab_prev", "menu_tab_next"] and InputMap.has_action(action):
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey and device.get("type") == "keyboard":
				entries.append(_k(event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode, event.location))
			elif event is InputEventJoypadButton and device.get("type") == "pad" and event.device in [-1, device.id]:
				entries.append(_b(event.button_index))
	if entries.is_empty():
		return {}
	return {"event": entries[0], "family": str(device.get("family", "keyboard")), "label": event_label(entries[0], str(device.get("family", "keyboard")))}


func _input_event(entry: Dictionary, device: int = -1) -> InputEvent:
	match str(entry["t"]):
		"key":
			var key := InputEventKey.new()
			key.physical_keycode = int(entry["c"]) as Key
			key.location = int(entry.get("l", 0)) as KeyLocation
			return key
		"btn":
			var button := InputEventJoypadButton.new()
			button.device = device
			button.button_index = int(entry["b"]) as JoyButton
			return button
	var axis := InputEventJoypadMotion.new()
	axis.device = device
	axis.axis = int(entry["a"]) as JoyAxis
	axis.axis_value = float(entry["s"])
	return axis


## Install after App creates its menu actions. Device-specific maps preserve different pad profiles.
func apply_menu_bindings() -> void:
	if not is_inside_tree():
		return
	for action: String in MENU_ACTIONS:
		var menu: StringName = MENU_ACTIONS[action]
		if not InputMap.has_action(menu):
			InputMap.add_action(menu, 0.5)
		InputMap.action_erase_events(menu)
		for entry: Dictionary in binding(_active_keyboard, action):
			InputMap.action_add_event(menu, _input_event(entry))
		for id: int in _pads:
			for entry: Dictionary in binding(str(_pads[id].get("profile", "pad")), action):
				InputMap.action_add_event(menu, _input_event(entry, id))


func menu_action_for_event(event: InputEvent) -> StringName:
	var entry := event_from_input(event)
	if entry.is_empty():
		return &""
	var profile := _active_keyboard
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if not _pads.has(event.device):
			return &""
		profile = str(_pads[event.device].get("profile", "pad"))
	for action: String in MENU_ACTIONS:
		if _index_of(binding(profile, action), entry) >= 0:
			return MENU_ACTIONS[action]
	return &""


# ---- Names on buttons ----

## The bindings screen can be opened by mouse or keyboard. Prefer a controller
## using this profile, even if a different device is navigating the menu.
func family_for_profile(profile: String) -> String:
	if not is_pad_profile(profile):
		return "keyboard"
	if _pads.has(_last_pad) and _pads[_last_pad]["profile"] == profile:
		return _last_family
	for device: Dictionary in _pads.values():
		if device["profile"] == profile:
			return device["family"]
	return "generic"


## The name of the first button of an action, such as "J" or "Cross".
## For "pad" it follows the gamepad used last. "pad:ps5", "pad:ps4", "pad:xbox", "pad:switch" and "pad:generic" choose one.
func glyph(profile: String, action: String) -> String:
	var family := family_for_profile(profile)
	var id := profile
	if profile.begins_with("pad:"):
		family = profile.trim_prefix("pad:")
		id = "pad"
	var events := binding(id, action)
	return event_label(events[0], family) if not events.is_empty() else ""


## The name of the button this slot would press now.
func glyph_for_slot(local_slot: int, action: String) -> String:
	if local_slot == 0 and touch != null and not touch.pad_active:
		return touch.glyph(action)
	var device := assigned(local_slot)
	if device.is_empty():
		return ""
	var events := binding(str(device.get("profile", "pad")), action)
	return event_label(events[0], str(device.get("family", "generic"))) if not events.is_empty() else ""


static func event_label(event: Dictionary, family: String = "generic") -> String:
	var brand := family if PAD_LABELS.has(family) else "generic"
	match str(event.get("t", "")):
		"key":
			return _key_label(event["c"], event["l"])
		"btn":
			var labels: Array = PAD_LABELS[brand]
			var index: int = event["b"]
			return labels[index] if index >= 0 and index < labels.size() and labels[index] != "" else "Button %d" % (index + 1)
		"axis":
			match int(event["a"]):
				JOY_AXIS_TRIGGER_LEFT:
					return TRIGGER_LABELS[brand][0]
				JOY_AXIS_TRIGGER_RIGHT:
					return TRIGGER_LABELS[brand][1]
				JOY_AXIS_LEFT_X:
					return "Left stick left" if event["s"] < 0 else "Left stick right"
				JOY_AXIS_LEFT_Y:
					return "Left stick up" if event["s"] < 0 else "Left stick down"
				JOY_AXIS_RIGHT_X:
					return "Right stick left" if event["s"] < 0 else "Right stick right"
				JOY_AXIS_RIGHT_Y:
					return "Right stick up" if event["s"] < 0 else "Right stick down"
	return ""


## Follows the player's own keyboard layout, so the key left of S reads "Q" on a French keyboard.
static func _key_label(code: int, location: int) -> String:
	if code >= KEY_KP_0 and code <= KEY_KP_9:
		return "Num %d" % (code - KEY_KP_0)
	if code == KEY_KP_ENTER:
		return "Num Enter"
	var pad_keys := {KEY_KP_ADD: "Num +", KEY_KP_SUBTRACT: "Num -", KEY_KP_MULTIPLY: "Num *", KEY_KP_DIVIDE: "Num /", KEY_KP_PERIOD: "Num ."}
	if pad_keys.has(code):
		return pad_keys[code]
	if code in LOCATED_KEYS:
		var key_name := OS.get_keycode_string(code)
		if code == KEY_META and OS.get_name() == "macOS":
			key_name = "Command"
		elif code == KEY_ALT and OS.get_name() == "macOS":
			key_name = "Option"
		elif code == KEY_META and OS.get_name() == "Windows":
			key_name = "Windows"
		elif code == KEY_META and OS.get_name() == "Linux":
			key_name = "Super"
		return ["", "Left ", "Right "][location] + key_name
	var label := code
	if code < KEY_SPECIAL and DisplayServer.get_name() != "headless":
		label = DisplayServer.keyboard_get_label_from_physical(code as Key)
		if label == KEY_NONE:
			label = code
	var symbols := {
		KEY_COMMA: ",", KEY_PERIOD: ".", KEY_SLASH: "/", KEY_SEMICOLON: ";", KEY_APOSTROPHE: "'", KEY_BRACKETLEFT: "[",
		KEY_BRACKETRIGHT: "]", KEY_MINUS: "-", KEY_EQUAL: "=", KEY_BACKSLASH: "\\", KEY_QUOTELEFT: "`", KEY_ESCAPE: "Esc",
	}
	return symbols[label] if symbols.has(label) else OS.get_keycode_string(label)
