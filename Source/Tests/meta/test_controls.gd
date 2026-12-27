extends SceneTree
## Bindings round trip, conflicts, layouts, stick shaping, hot-plug, sampling cost.
const Harness = preload("res://Tests/meta/harness.gd")
const ControlsScript = preload("res://Scripts/core/controls.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const C = preload("res://Scripts/sim/sim_const.gd")

var t := Harness.new()
var c: ControlsScript


func _initialize() -> void:
	run.call_deferred()


func key(code: int, pressed: bool = true, location: int = 0) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	e.pressed = pressed
	e.location = location as KeyLocation
	return e


func next(slot: int) -> int:
	await physics_frame
	return c.sample(slot)


func run() -> void:
	await process_frame
	c = root.get_node("/root/Controls")
	var settings := root.get_node("/root/Settings")
	for profile: String in c.profiles():
		var seen := {}
		var clean := true
		for action: String in c.actions():
			clean = clean and not c.binding(profile, action).is_empty() and c.glyph(profile, action) != ""
			for event: Dictionary in c.binding(profile, action):
				clean = clean and not seen.has(str(event))
				seen[str(event)] = true
		t.check(clean, "%s: every action is bound, named and free of conflicts" % profile)
	t.check(c.shared_keyboard_conflicts().is_empty(), "the two-player layouts share no key")

	# Reading.
	c.handle_event(key(KEY_D))
	c.handle_event(key(KEY_J))
	t.check(await next(0) == (C.IN_RIGHT | C.IN_LIGHT), "keys become bits")
	t.check(c.sample(0) == (C.IN_RIGHT | C.IN_LIGHT), "sampling twice in a tick is stable")
	c.handle_event(key(KEY_A))
	t.check(await next(0) == C.IN_LIGHT, "left and right cancel out")
	for code: int in [KEY_A, KEY_D, KEY_J]:
		c.handle_event(key(code, false))
	t.check(await next(0) == 0, "released keys clear")
	c.handle_event(key(KEY_K))
	c.handle_event(key(KEY_K, false))
	t.check(await next(0) == C.IN_HEAVY, "a tap shorter than a tick still counts")
	t.check(await next(0) == 0, "and counts once")
	c.handle_event(key(KEY_SHIFT, true, 1))
	t.check(await next(0) == C.IN_BLOCK, "left Shift blocks")
	c.handle_event(key(KEY_SHIFT, false, 1))
	c.handle_event(key(KEY_SHIFT, true, 2))
	t.check(await next(0) == 0, "right Shift is a different key")
	c.handle_event(key(KEY_SHIFT, false, 2))

	# Double tap.
	c.handle_event(key(KEY_D))
	await next(0)
	c.handle_event(key(KEY_D, false))
	await next(0)
	c.handle_event(key(KEY_D))
	t.check(await next(0) == (C.IN_RIGHT | C.IN_SPRINT), "double tap sprints")
	t.check(await next(0) == (C.IN_RIGHT | C.IN_SPRINT), "and keeps sprinting while held")
	c.handle_event(key(KEY_D, false))
	await next(0)
	c.handle_event(key(KEY_W))
	t.check(await next(0) == C.IN_UP, "up does not jump by default")
	settings.call("set_value", "tap_jump", true)
	t.check(await next(0) == (C.IN_UP | C.IN_JUMP), "up jumps with tap jump")
	settings.call("set_value", "tap_jump", false)
	c.handle_event(key(KEY_W, false))
	settings.call("set_value", "toggle_charge", true)
	c.handle_event(key(KEY_K))
	await next(0)
	c.handle_event(key(KEY_K, false))
	t.check(await next(0) == C.IN_HEAVY, "charge toggle keeps heavy held")
	c.handle_event(key(KEY_K))
	t.check(await next(0) == 0, "a second press releases it")
	c.handle_event(key(KEY_K, false))
	settings.call("set_value", "toggle_charge", false)

	# Two on one keyboard.
	c.assign(0, ControlsScript.keyboard_device("kb1"))
	c.assign(1, ControlsScript.keyboard_device("kb2"))
	c.handle_event(key(KEY_F))
	c.handle_event(key(KEY_LEFT))
	c.handle_event(key(KEY_KP_2))
	t.check(await next(0) == C.IN_LIGHT and c.sample(1) == (C.IN_LEFT | C.IN_HEAVY) and c.sample(2) == 0, "two players share a keyboard")
	c.release_all()
	t.check(await next(1) == 0, "losing focus releases every key")
	c.use_single_player_devices()
	c.handle_event(key(KEY_J))
	t.check(await next(0) == C.IN_LIGHT and c.assigned(1).is_empty(), "leaving shared keyboard play restores the solo layout")
	c.release_all()
	c.assign(0, ControlsScript.keyboard_device("kb1"))
	c.assign(1, ControlsScript.keyboard_device("kb2"))
	c.assign(2, ControlsScript.keyboard_device("kb_solo"))
	t.check(c.slot_of(ControlsScript.keyboard_device("kb1")) == -1 and c.assigned(1)["profile"] == "kb2", "the one-player layout takes over from the left layout only")
	c.assign(2, {})

	# Sticks.
	var map := PackedInt32Array([C.IN_LEFT, C.IN_RIGHT, C.IN_UP, C.IN_DOWN])
	t.check(ControlsScript.stick_bits(Vector2(0.2, 0.1), map, 0.25, 0.7) == 0, "inside the dead zone nothing happens")
	t.check(ControlsScript.stick_bits(Vector2(0.45, 0.0), map, 0.25, 0.7) == (C.IN_RIGHT | C.IN_WALK), "a light push walks")
	t.check(ControlsScript.stick_bits(Vector2(-0.95, 0.2), map, 0.25, 0.7) == C.IN_LEFT, "a full push runs, a small tilt is ignored")
	t.check(ControlsScript.stick_bits(Vector2(0.7, -0.7), map, 0.25, 0.7) == (C.IN_RIGHT | C.IN_UP), "diagonals work")

	# Families and names.
	t.check(ControlsScript.pad_family("DualSense Wireless Controller", 0x054c, 0x0ce6) == "ps5", "DualSense is recognised")
	t.check(ControlsScript.pad_family("Wireless Controller", 0x054c, 0x09cc) == "ps4", "DualShock 4 is recognised")
	t.check(ControlsScript.pad_family("Xbox Series X Controller") == "xbox" and ControlsScript.pad_family("USB Gamepad") == "generic", "Xbox and generic are recognised")
	t.check(c.glyph("pad:ps5", "jump") == "Cross" and c.glyph("pad:xbox", "jump") == "A" and c.glyph("pad:ps4", "block") == "L2" and c.glyph("pad:xbox", "block") == "LT", "names follow the gamepad")

	# Hot-plug.
	var lost: Array = []
	c.device_lost.connect(func(slot: int) -> void: lost.append(slot))
	c.add_pad(40, "DualSense", "guid-a", 0x054c, 0x0ce6)
	c.add_pad(41, "Xbox Controller", "guid-b", 0x045e, 0x0b12)
	for device: Dictionary in c.devices():
		if device["id"] == 40:
			c.assign(1, device)
		elif device["id"] == 41:
			c.assign(2, device)
	c.remove_pad(40)
	t.check(lost == [1] and c.assigned(1)["connected"] == false, "an unplugged gamepad is reported and keeps its slot")
	var late := InputEventJoypadButton.new()
	late.device = 40
	late.button_index = JOY_BUTTON_A
	late.pressed = true
	c.handle_event(late)
	t.check(not c.assigned(1)["connected"] and await next(1) == 0, "late input cannot restore an unplugged controller")
	c.add_pad(44, "DualSense", "guid-a", 0x054c, 0x0ce6)
	t.check(c.assigned(1)["id"] == 44 and c.assigned(1)["connected"] and c.assigned(2)["id"] == 41, "it returns to the same slot under a new id")
	t.check(c.glyph_for_slot(1, "light") == "Square" and c.glyph_for_slot(2, "light") == "X", "prompts follow the slot")
	c.assign(3, c.assigned(2))
	t.check(c.assigned(2).is_empty() and c.assigned(3)["id"] == 41, "a gamepad cannot hold two slots")
	c.remove_pad(41)
	c.remove_pad(44)
	for slot: int in 4:
		c.assign(slot, {})

	# Remapping.
	var changes: Array = [0]
	c.bindings_changed.connect(func() -> void: changes[0] += 1)
	c.set_binding("kb_solo", "light", [key(KEY_K)])
	t.check(c.glyph("kb_solo", "light") == "K" and c.glyph("kb_solo", "heavy") == "J", "a taken key swaps")
	t.check(c.rebind("kb_solo", "dodge", 1, key(KEY_P)) == {"ok": true, "swapped": PackedStringArray()} and c.binding("kb_solo", "dodge").size() == 2, "a second key can be added")
	var swap := c.rebind("kb_solo", "grab", 0, key(KEY_O))
	t.check(swap["ok"] and swap["swapped"] == PackedStringArray(["dodge"]) and c.binding("kb_solo", "dodge").size() == 1, "a key moves away from an action with two")
	var pad_event := InputEventJoypadButton.new()
	pad_event.button_index = JOY_BUTTON_B
	pad_event.pressed = true
	t.check(not c.rebind("kb_solo", "jump", 0, pad_event)["ok"], "a gamepad button does not fit a keyboard layout")
	c.rebind("pad", "jump", 0, pad_event)
	t.check(c.glyph("pad:ps5", "jump") == "Circle" and c.glyph("pad:ps5", "special") == "Cross", "gamepad buttons remap")
	c.set_binding("kb_solo", "jump", [])
	t.check(not c.binding("kb_solo", "jump").is_empty() and changes[0] == 4, "an action cannot be left without a key")
	var again := ControlsScript.new()
	again.dir = c.dir
	again.load_bindings()
	var same := true
	for profile: String in c.profiles():
		for action: String in c.actions():
			same = same and again.binding(profile, action) == c.binding(profile, action)
	t.check(same, "bindings survive a restart")
	var f := FileAccess.open(c.dir + ControlsScript.FILE, FileAccess.WRITE)
	f.store_string("{\"profiles\":{\"pad\":{\"jump\":[{\"t\":\"btn\",\"b\":900},7]},\"kb1\":4}}")
	f.close()
	again.load_bindings()
	t.check(again.binding("pad", "jump") == ControlsScript.default_bindings("pad")["jump"], "bad bindings fall back to the defaults")
	again.free()
	c.reset_bindings("")
	t.check(c.glyph("kb_solo", "light") == "J" and c.glyph("pad:ps5", "jump") == "Cross", "reset restores the defaults")

	# Cost.
	c.add_pad(50, "DualSense", "guid-c")
	c.assign(1, c.devices()[-1])
	c.handle_event(key(KEY_D))
	c.handle_event(key(KEY_J))
	# The best of many short batches, so other programs on the computer do not count.
	var cost := 1.0e9
	for batch: int in 50:
		var start := Time.get_ticks_usec()
		for i: int in 100:
			c._shape(0, c._read_raw(0))
			c._shape(1, c._read_raw(1))
		cost = minf(cost, float(Time.get_ticks_usec() - start) / 100.0)
	t.check(cost < 60.0, "sampling a keyboard and a gamepad costs %.1f us" % cost)
	t.finish(self)
