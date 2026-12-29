extends RefCounted
## Turns raw input events into menu commands with a device key, so two people can choose at the same time.
## In shared mode every device drives the same cursor. In split mode the keyboard counts as two devices.

const SPLIT := {
	KEY_W: ["kb1", "up"], KEY_S: ["kb1", "down"], KEY_A: ["kb1", "left"], KEY_D: ["kb1", "right"],
	KEY_SPACE: ["kb1", "accept"], KEY_Q: ["kb1", "cancel"], KEY_R: ["kb1", "preview"],
	KEY_F: ["kb1", "setup"], KEY_KP_1: ["kb2", "setup"],
	KEY_UP: ["kb2", "up"], KEY_DOWN: ["kb2", "down"], KEY_LEFT: ["kb2", "left"], KEY_RIGHT: ["kb2", "right"],
	KEY_ENTER: ["kb2", "accept"], KEY_KP_ENTER: ["kb2", "accept"], KEY_BACKSPACE: ["kb2", "cancel"], KEY_KP_0: ["kb2", "preview"],
	KEY_SHIFT: ["kb2", "preview"],
}
const PAD := {
	JOY_BUTTON_A: "accept", JOY_BUTTON_B: "cancel", JOY_BUTTON_X: "preview", JOY_BUTTON_Y: "setup", JOY_BUTTON_START: "accept",
	JOY_BUTTON_DPAD_UP: "up", JOY_BUTTON_DPAD_DOWN: "down", JOY_BUTTON_DPAD_LEFT: "left", JOY_BUTTON_DPAD_RIGHT: "right",
	JOY_BUTTON_LEFT_SHOULDER: "page_prev", JOY_BUTTON_RIGHT_SHOULDER: "page_next",
}
const SHARED: Array = [
	[&"ui_left", "left"], [&"ui_right", "right"], [&"ui_up", "up"], [&"ui_down", "down"],
	[&"ui_accept", "accept"], [&"ui_cancel", "cancel"], [&"menu_alt", "preview"], [&"menu_extra", "setup"],
	[&"menu_tab_prev", "page_prev"], [&"menu_tab_next", "page_next"],
]

var split := false
var _axis: Dictionary = {}


## Returns ["device", "command"], or [] when the event is not a menu command.
func read(e: InputEvent) -> Array:
	if e is InputEventKey:
		var k := e as InputEventKey
		if not k.pressed:
			return []
		var code_page := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		if code_page in [KEY_PAGEUP, KEY_PAGEDOWN] and not k.echo:
			return ["any", "page_prev" if code_page == KEY_PAGEUP else "page_next"]
		if split:
			var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
			if code == KEY_ESCAPE:
				return [] if k.echo else ["any", "cancel"]
			if not SPLIT.has(code):
				return []
			var hit: Array = SPLIT[code]
			if k.echo and hit[1] in ["accept", "cancel", "preview", "setup"]:
				return []
			return hit.duplicate()
		for a: Array in SHARED:
			if k.is_action_pressed(a[0], a[1] in ["left", "right", "up", "down"]):
				return ["any", a[1]]
		return []
	if e is InputEventJoypadButton:
		var b := e as InputEventJoypadButton
		if not b.pressed:
			return []
		var device := "pad%d" % b.device if split else "any"
		# Prefer the actual device profile, including swapped confirm/cancel.
		# An unbound physical A or B must not shadow a different assignment.
		if not Controls.device_for_event(b).is_empty():
			match Controls.menu_action_for_event(b):
				&"ui_cancel":
					return [device, "cancel"]
				&"ui_accept":
					return [device, "accept"]
			if b.button_index in [JOY_BUTTON_A, JOY_BUTTON_B]:
				return []
		if PAD.has(b.button_index):
			return [device, PAD[b.button_index]]
		return []
	if e is InputEventJoypadMotion:
		var m := e as InputEventJoypadMotion
		if m.axis != JOY_AXIS_LEFT_X and m.axis != JOY_AXIS_LEFT_Y:
			return []
		var key := "%d:%d" % [m.device, m.axis]
		var was := int(_axis.get(key, 0))
		var now := was
		if absf(m.axis_value) > 0.6:
			now = 1 if m.axis_value > 0.0 else -1
		elif absf(m.axis_value) < 0.35:
			now = 0
		_axis[key] = now
		if now == was or now == 0:
			return []
		var cmd := ("right" if now > 0 else "left") if m.axis == JOY_AXIS_LEFT_X else ("down" if now > 0 else "up")
		return ["pad%d" % m.device if split else "any", cmd]
	return []


static func device_label(key: String, slot := 0) -> String:
	if OS.has_feature("android") and slot == 0 and key in ["kb1", "kb2", "kb_solo"]:
		return "Touch"
	if key == "kb1":
		return "Keyboard left"
	if key == "kb2":
		return "Keyboard right"
	if key.begins_with("pad"):
		return "Gamepad %d" % (int(key.substr(3)) + 1)
	return ""
