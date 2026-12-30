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


func button(index: JoyButton, device: int = 0) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = index
	e.pressed = true
	return e


func next(slot: int) -> int:
	await physics_frame
	return c.sample(slot)


func check_legacy_layouts(again: ControlsScript) -> void:
	var old := {}
	for profile: String in c.profiles():
		old[profile] = ControlsScript.default_bindings(profile)
		old[profile].erase("weapon")
		old[profile].erase("ultimate")
	# A player already used the new defaults, including keys on the other half of the keyboard.
	old["kb_solo"]["light"] = [ControlsScript.event_from_input(key(KEY_Q)), ControlsScript.event_from_input(key(KEY_U))]
	old["kb1"]["grab"] = [ControlsScript.event_from_input(key(KEY_P))]
	old["kb2"]["sprint"] = [ControlsScript.event_from_input(key(KEY_Y))]
	old["pad"]["heavy"] = [ControlsScript.event_from_input(button(JOY_BUTTON_RIGHT_STICK))]
	old["pad"]["dodge"] = [ControlsScript.event_from_input(button(JOY_BUTTON_BACK))]
	for action: String in ["left", "right", "up", "down"]:
		var stick: Dictionary = old["pad"][action][0].duplicate()
		stick["a"] = JOY_AXIS_RIGHT_X if action in ["left", "right"] else JOY_AXIS_RIGHT_Y
		old["pad"][action].append(stick)
	var saved := JSON.stringify({"schema": 1, "profiles": old})
	var path := again.dir + ControlsScript.FILE
	t.check(Files.write_atomic(path, saved), "write a pre-expansion layout")
	again.load_bindings()
	var preserved := true
	var distinct := true
	for profile: String in c.profiles():
		for action: String in old[profile]:
			preserved = preserved and again.binding(profile, action) == old[profile][action]
		for action: String in ["weapon", "ultimate"]:
			distinct = distinct and not again.binding(profile, action).is_empty()
			for event: Dictionary in again.binding(profile, action):
				distinct = distinct and again.conflicts(profile, action, event).is_empty()
	t.check(preserved and Files.read_text(path) == saved, "adding actions preserves every old binding and leaves the file untouched")
	t.check(distinct and again.shared_keyboard_conflicts().is_empty(), "new actions use free inputs across both keyboard halves and on gamepads")
	again.handle_event(key(KEY_Q))
	t.check(again._read_raw(0) == C.IN_LIGHT, "a custom Q still triggers only its original action")


func run() -> void:
	await process_frame
	c = root.get_node("/root/Controls")
	var settings := root.get_node("/root/Settings")
	for profile: String in c.profiles():
		var seen := {}
		var clean := true
		for action: String in c.actions():
			if action == "discard":
				clean = clean and c.binding(profile, action).is_empty()
				continue
			clean = clean and not c.binding(profile, action).is_empty() and c.glyph(profile, action) != ""
			for event: Dictionary in c.binding(profile, action):
				var group := "menu" if action.begins_with("menu_") else "fight"
				clean = clean and not seen.has(group + str(event))
				seen[group + str(event)] = true
		t.check(clean, "%s: required actions are bound, optional discard is combined, no conflicts within a context" % profile)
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

	var paused: Array = []
	c.pause_pressed.connect(func(slot: int) -> void: paused.append(slot))
	c.handle_event(key(KEY_Q))
	c.handle_event(key(KEY_Q, false))
	t.check(await next(0) == C.IN_WEAPON and paused.is_empty(), "a quick pickup or discard tap does not pause")
	c.handle_event(key(KEY_U))
	t.check(await next(0) == C.IN_ULTIMATE and paused.is_empty(), "ultimate has its own match input")
	c.handle_event(key(KEY_U, false))
	c.handle_event(key(KEY_ESCAPE))
	t.check(await next(0) == 0 and paused == [0], "pause stays out of match inputs")
	c.handle_event(key(KEY_ESCAPE, false))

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
	settings.call("set_value", "toggle_block", true)
	for action: String in ["weapon", "ultimate"]:
		var bit: int = ControlsScript.BITS[action]
		c._shape(0, C.IN_BLOCK)
		t.check(c._shape(0, 0) == C.IN_BLOCK and c._shape(0, bit) == bit, "pressing %s releases a toggled block" % action)
	settings.call("set_value", "toggle_block", false)

	# Two on one keyboard.
	c.assign(0, ControlsScript.keyboard_device("kb1"))
	c.assign(1, ControlsScript.keyboard_device("kb2"))
	c.handle_event(key(KEY_F))
	c.handle_event(key(KEY_LEFT))
	c.handle_event(key(KEY_KP_2))
	t.check(await next(0) == C.IN_LIGHT and c.sample(1) == (C.IN_LEFT | C.IN_HEAVY) and c.sample(2) == 0, "two players share a keyboard")
	c.release_all()
	t.check(await next(1) == 0, "losing focus releases every key")
	c.handle_event(key(KEY_Y))
	c.handle_event(key(KEY_KP_9))
	t.check(await next(0) == C.IN_ULTIMATE and c.sample(1) == C.IN_WEAPON, "split keyboard ultimate and pickup stay on separate slots")
	c.release_all()
	c.handle_event(key(KEY_Q))
	c.handle_event(key(KEY_KP_ADD))
	t.check(await next(0) == C.IN_WEAPON and c.sample(1) == C.IN_ULTIMATE and c.glyph_for_slot(1, "ultimate") == "Num +", "split keyboard pickup and ultimate also work in reverse")
	c.release_all()
	c.handle_event(key(KEY_ENTER))
	c.handle_event(key(KEY_P))
	t.check(await next(0) == 0 and c.sample(1) == (C.IN_WEAPON | C.IN_ULTIMATE), "the right player can use both actions without a number pad")
	c.release_all()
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
	t.check(ControlsScript.pad_family("Wireless Controller (STANDARD GAMEPAD Vendor: 054c Product: 0ce6)") == "ps5" and ControlsScript.pad_family("054c-09cc-Wireless Controller") == "ps4", "browser USB descriptors distinguish PlayStation controllers")
	t.check(ControlsScript.pad_family("057e-2009-Pro Controller") == "switch" and ControlsScript.pad_family("Gamepad (Vendor: 045e Product: 02fd)") == "xbox", "browser names identify Nintendo and Microsoft pads")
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
	c.handle_event(button(JOY_BUTTON_RIGHT_STICK, 44))
	c.handle_event(button(JOY_BUTTON_BACK, 41))
	t.check(await next(1) == C.IN_WEAPON and c.sample(2) == C.IN_ULTIMATE and paused == [0], "gamepad pickup and ultimate reach the correct players without pausing")
	t.check(c.glyph_for_slot(1, "weapon") == "R3" and c.glyph_for_slot(2, "ultimate") == "View" and c.glyph("pad:ps4", "ultimate") == "Share" and c.glyph("pad:switch", "ultimate") == "Minus", "new action prompts match the controller family")
	c.assign(3, c.assigned(2))
	t.check(c.assigned(2).is_empty() and c.assigned(3)["id"] == 41, "a gamepad cannot hold two slots")
	c.remove_pad(41)
	c.remove_pad(44)
	for slot: int in ControlsScript.MAX_SLOTS:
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
	c.rebind("kb_solo", "weapon", 0, key(KEY_U))
	c.rebind("pad", "ultimate", 0, button(JOY_BUTTON_RIGHT_STICK))
	t.check(c.glyph("kb_solo", "weapon") == "U" and c.glyph("kb_solo", "ultimate") == "Q", "keyboard pickup and ultimate can be swapped")
	t.check(c.glyph("pad:ps5", "weapon") == "Create" and c.glyph("pad:ps5", "ultimate") == "R3", "gamepad pickup and ultimate can be swapped")
	var again := ControlsScript.new()
	again.dir = c.dir
	again.load_bindings()
	var same := true
	for profile: String in c.profiles():
		for action: String in c.actions():
			same = same and again.binding(profile, action) == c.binding(profile, action)
	t.check(same, "bindings survive a restart")
	check_legacy_layouts(again)
	var f := FileAccess.open(c.dir + ControlsScript.FILE, FileAccess.WRITE)
	f.store_string("{\"profiles\":{\"pad\":{\"jump\":[{\"t\":\"btn\",\"b\":900},7]},\"kb1\":4}}")
	f.close()
	again.load_bindings()
	t.check(again.binding("pad", "jump") == ControlsScript.default_bindings("pad")["jump"], "bad bindings fall back to the defaults")
	again.free()
	c.reset_bindings("kb_solo")
	t.check(c.glyph("kb_solo", "weapon") == "Q" and c.glyph("kb_solo", "ultimate") == "U" and c.glyph("pad:ps5", "ultimate") == "R3", "resetting the keyboard leaves the controller remap alone")
	c.reset_bindings("")
	t.check(c.glyph("kb_solo", "light") == "J" and c.glyph("pad:ps5", "jump") == "Cross", "reset restores the defaults")
	await check_expansion_controls()
	await check_every_binding()
	await check_profile_audit()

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


func axis(index: JoyAxis, value: float, device: int) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = index
	e.axis_value = value
	e.device = device
	return e


func check_expansion_controls() -> void:
	c.release_all()
	c.use_single_player_devices()
	# Separate discard remains a local interpretation of the original network input.
	t.check(c.set_binding("kb_solo", "discard", [key(KEY_V)]), "optional separate discard can be assigned")
	c.handle_event(key(KEY_Q))
	await physics_frame
	t.check(c.sample(0, false) == C.IN_WEAPON, "pickup binding sends the original weapon bit while unarmed")
	await physics_frame
	t.check(c.sample(0, true) == 0, "holding pickup cannot discard an equipped weapon in separate mode")
	c.release_all()
	c.handle_event(key(KEY_V))
	await physics_frame
	t.check(c.sample(0, false) == 0, "discard cannot pick up a weapon")
	await physics_frame
	t.check(c.sample(0, true) == C.IN_WEAPON, "discard sends the same original weapon bit while armed")
	c.release_all()
	t.check(c.set_binding("kb_solo", "discard", []), "separate discard may be cleared")
	c.handle_event(key(KEY_Q))
	await physics_frame
	t.check(c.sample(0, true) == C.IN_WEAPON, "clearing discard restores legacy combined behavior")
	c.release_all()
	c.set_weapon_equipped(0, false)

	# Menu bindings are allowed to overlap combat, but not one another.
	c.set_binding("pad", "menu_accept", [button(JOY_BUTTON_X)])
	t.check(c.glyph("pad:xbox", "menu_accept") == "X" and c.glyph("pad:xbox", "light") == "X", "menu confirmation remap preserves the combat action on that button")
	c.set_binding("pad", "menu_cancel", [button(JOY_BUTTON_X)])
	t.check(c.glyph("pad:xbox", "menu_accept") == "B" and c.glyph("pad:xbox", "menu_cancel") == "X", "menu conflicts swap within the menu context")
	t.check(not c.set_binding("pad", "menu_cancel", []), "menu cancellation cannot be removed")
	c.reset_bindings("pad")
	var before := c._bindings.duplicate(true)
	t.check(not c.set_binding("kb_solo", "discard", [key(KEY_J), key(KEY_K)]) and c._bindings == before, "failed multi-conflict rebind is atomic")
	t.check(not c.set_binding("pad", "jump", [{"t": "btn", "b": "bad"}]), "malformed button zero is rejected instead of rebinding South")
	t.check(not c.set_binding("pad", "jump", [axis(JOY_AXIS_TRIGGER_LEFT, -1.0, 60)]), "negative trigger direction is rejected")

	# Six fully isolated simulated devices, without Input.parse_input_event or physical polling.
	for slot: int in 6:
		c.add_pad(60 + slot, "Test gamepad %d" % slot, "test-guid-%d" % slot)
		c.assign(slot, {"type": "pad", "id": 60 + slot})
		c.handle_event(button(JOY_BUTTON_X, 60 + slot))
	await physics_frame
	var all_six := true
	for slot: int in 6:
		all_six = all_six and c.sample(slot) == C.IN_LIGHT and c.slot_of_pad(60 + slot) == slot
	t.check(all_six and c.sample(6) == 0 and c.sample(-1) == 0, "all six seats receive only their assigned controller input")
	c.release_all()
	c.handle_event(button(JOY_BUTTON_A, 65))
	await physics_frame
	t.check(c.sample(5) == C.IN_JUMP and c.sample(0) == 0, "sixth controller never leaks input into seat one")
	t.check(c.menu_action_for_event(button(JOY_BUTTON_A, 65)) == &"ui_accept" and button(JOY_BUTTON_A, 65).is_action_pressed(&"ui_accept"), "mapped menu confirmation reaches Godot UI actions")
	c.release_all()

	var profile := c.create_pad_profile("Sixth player", "pad")
	t.check(profile != "" and c.set_pad_profile(65, profile), "a named saved profile can be assigned to the sixth controller")
	c.set_binding(profile, "light", [button(JOY_BUTTON_Y)])
	c.set_binding(profile, "menu_accept", [button(JOY_BUTTON_RIGHT_SHOULDER)])
	c.set_pad_option(profile, "stick_deadzone", 0.45)
	c.set_pad_option(profile, "trigger_deadzone", 0.65)
	c.set_pad_option(profile, "rumble", false)
	c.set_pad_option(profile, "rumble_strength", 0.35)
	t.check(c.glyph_for_slot(5, "light") == "Button 4" and c.glyph_for_slot(0, "light") == "Button 3", "different controllers retain separate action bindings")
	t.check(c.menu_action_for_event(button(JOY_BUTTON_RIGHT_SHOULDER, 65)) == &"ui_accept" and c.menu_action_for_event(button(JOY_BUTTON_RIGHT_SHOULDER, 60)) == &"", "menu events respect per-controller profiles")
	t.check(button(JOY_BUTTON_RIGHT_SHOULDER, 65).is_action_pressed(&"ui_accept") and not button(JOY_BUTTON_RIGHT_SHOULDER, 60).is_action_pressed(&"ui_accept"), "InputMap remaps are device specific")
	c.handle_event(axis(JOY_AXIS_LEFT_X, 0.35, 65))
	c.handle_event(axis(JOY_AXIS_TRIGGER_LEFT, 0.5, 65))
	t.check(await next(5) == 0, "saved stick and trigger thresholds reject subthreshold values")
	c.handle_event(axis(JOY_AXIS_TRIGGER_LEFT, 0.8, 65))
	t.check(await next(5) == C.IN_BLOCK, "a trigger above its profile threshold activates block")
	var snapshot := c.pad_snapshot(65)
	t.check(snapshot["simulated"] and snapshot["profile_name"] == "Sixth player" and is_equal_approx(snapshot["axes"][JOY_AXIS_TRIGGER_LEFT], 0.8) and "Block" in snapshot["actions"], "live telemetry includes connection, active profile, axes and mapped actions")
	c.remove_pad(65)
	t.check(c.sample(5) == 0 and not c.assigned(5)["connected"] and not c.pad_snapshot(65)["connected"], "disconnect clears cached inputs immediately and reports disconnected telemetry")
	c.add_pad(66, "Unrelated pad", "different-guid")
	t.check(not c.assigned(5)["connected"], "unrelated hotplug never steals a disconnected player's seat")
	c.add_pad(67, "Test gamepad 5", "test-guid-5")
	t.check(c.assigned(5)["id"] == 67 and c.assigned(5)["profile"] == profile and c.pad_options(profile)["trigger_deadzone"] == 0.65, "reconnect restores the same seat, bindings and thresholds under a new device id")

	var restored := ControlsScript.new()
	restored.dir = c.dir
	restored.load_bindings()
	restored.add_pad(80, "Test gamepad 5", "test-guid-5")
	t.check(restored.profile_name(profile) == "Sixth player" and restored.devices()[-1]["profile"] == profile and restored.binding(profile, "light") == c.binding(profile, "light") and not restored.pad_options(profile)["rumble"], "profile names, bindings, thresholds, vibration and device choices survive restart")
	var before_write := c._bindings.duplicate(true)
	var original_dir := c.dir
	c.dir = "res://project.godot/invalid/"
	t.check(not c.set_binding("pad", "light", [button(JOY_BUTTON_Y)]) and c._bindings == before_write, "failed control persistence rolls back the entire rebind")
	c.dir = original_dir
	restored.free()

	var changes: Array = [0]
	var listener := func() -> void: changes[0] += 1
	c.prompts_changed.connect(listener)
	c.add_pad(68, "Xbox Series Controller", "test-xbox")
	c.add_pad(69, "Nintendo Switch Pro Controller", "test-switch")
	c.handle_event(button(JOY_BUTTON_A, 68))
	var xbox: Dictionary = c.prompt_binding("ui_accept")
	var initial: int = changes[0]
	c.handle_event(button(JOY_BUTTON_A, 69))
	var nintendo: Dictionary = c.prompt_binding("ui_accept")
	t.check(changes[0] > initial and xbox["label"] == "A" and nintendo["label"] == "B", "prompts switch Xbox to Nintendo without a keyboard event")
	t.check(c.prompt_binding("menu_alt").get("label") == "Y" and c.prompt_binding("menu_tab_next").get("label") == "R", "Nintendo shortcut prompts use the installed face and shoulder buttons")
	t.check(c.set_pad_profile(67, "pad") and c.set_pad_profile(68, profile) and c.glyph(profile, "light") == "Y" and c.glyph("pad", "jump") == "B", "profile picker uses the matching connected pad for each remap")
	c.handle_event(button(JOY_BUTTON_A, 68))
	t.check(c.prompt_binding("ui_accept").get("label") == "RB" and c.prompt_binding("light").get("label") == "Y", "named controller prompts show its saved bindings")
	c.remove_pad(68)
	t.check(not c.last_input_is_gamepad() and c.prompt_device().get("type") == "keyboard", "unplugging the active controller clears stale prompts")
	t.check(ControlsScript.pad_family("Joy-Con (L)") == "switch" and ControlsScript.pad_family("DirectInput USB Gamepad") == "generic", "Joy-Con and generic HID names retain appropriate mapping-based labels")
	c.handle_event(key(KEY_J))
	t.check(c.prompt_binding("light")["label"] == "J", "gameplay glyphs follow the actual last keyboard binding")
	t.check(c.prompt_binding("menu_tab_prev").get("event", {}).get("c") == KEY_Q, "tab hint follows the installed physical keyboard shortcut")
	c.prompts_changed.disconnect(listener)
	for id: int in range(60, 70):
		c.remove_pad(id)
	c.release_all()
	c.use_single_player_devices()
	c.reset_bindings("")


## Injects one binding as an event and returns whether only this action answers.
func answers(profile: String, action: String, entry: Dictionary) -> bool:
	c.release_all()
	c._active_keyboard = profile if not c.is_pad_profile(profile) else "kb_solo"
	c.apply_menu_bindings()
	var event := c._input_event(entry, 95)
	if not event is InputEventJoypadMotion:
		event.set(&"pressed", true)
	if ControlsScript.MENU_ACTIONS.has(action):
		if not event.is_action_pressed(ControlsScript.MENU_ACTIONS[action]):
			return false
	c.handle_event(event)
	var raw := c._read_raw(0)
	c.release_all()
	if action.begins_with("menu_"):
		return true
	var bit := int(ControlsScript.BITS[action])
	if action == "weapon" and not c.binding(profile, "discard").is_empty():
		bit = ControlsScript.BIT_PICKUP
	return raw == bit


## All actions of all layouts, with their default inputs and after a remap to a spare input.
func check_every_binding() -> void:
	c.add_pad(95, "Test gamepad", "sweep-guid")
	for profile: String in ControlsScript.PROFILES:
		c.assign(0, ControlsScript.keyboard_device(profile) if profile != "pad" else {"type": "pad", "id": 95})
		var bad: Array = []
		var tested := 0
		for action: String in ControlsScript.ACTIONS:
			for entry: Dictionary in c.binding(profile, action):
				tested += 1
				if not answers(profile, action, entry):
					bad.append(action + " default")
			var spare: Dictionary = ControlsScript._k(KEY_F13) if profile != "pad" else ControlsScript._b(JOY_BUTTON_PADDLE1)
			tested += 1
			if not c.set_binding(profile, action, [spare]) or not answers(profile, action, spare):
				bad.append(action + " remapped")
			c.reset_bindings(profile)
		t.check(bad.is_empty(), "%s: all %d default and remapped inputs reach their action %s" % [profile, tested, bad])
	c.remove_pad(95)
	c.assign(0, {})


func check_profile_audit() -> void:
	var settings := root.get_node("/root/Settings")
	c.release_all()
	c.use_single_player_devices()
	var lost: Array = []
	var on_lost := func(slot: int) -> void: lost.append(slot)
	c.device_lost.connect(on_lost)
	c.add_pad(90, "Xbox Controller", "audit-a")
	c.handle_event(button(JOY_BUTTON_X, 90))
	c.remove_pad(90)
	t.check(lost == [0], "unplugging the automatic controller in use is reported for player one %s" % [lost])
	lost.clear()
	c.add_pad(91, "Xbox Controller", "audit-b")
	c.handle_event(key(KEY_J))
	c.handle_event(key(KEY_J, false))
	c.remove_pad(91)
	t.check(lost.is_empty(), "unplugging an idle controller does not interrupt a keyboard player")
	c.device_lost.disconnect(on_lost)

	c.add_pad(92, "Xbox Controller", "audit-c")
	c.handle_event(button(JOY_BUTTON_X, 92))
	c.release_all()
	await physics_frame
	c.handle_event(axis(JOY_AXIS_TRIGGER_RIGHT, 0.9, 92))
	c.handle_event(axis(JOY_AXIS_TRIGGER_RIGHT, 0.0, 92))
	t.check(await next(0) == C.IN_DODGE, "a trigger tap shorter than a tick still counts")
	t.check(await next(0) == 0, "and the trigger tap counts once")

	# The Controls tab and the default gamepad profile are two views of the same values.
	c.set_pad_option("pad", "stick_deadzone", 0.5)
	t.check(is_equal_approx(settings.call("get_value", "stick_deadzone"), 0.5), "default profile thresholds show in the Controls tab")
	var custom := c.create_pad_profile("Own thresholds")
	c.set_pad_option(custom, "stick_deadzone", 0.6)
	settings.call("set_value", "stick_deadzone", 0.1)
	t.check(is_equal_approx(c.pad_options("pad")["stick_deadzone"], 0.1), "the stick dead zone setting still works after the default profile was edited")
	t.check(is_equal_approx(c.pad_options(custom)["stick_deadzone"], 0.6), "a separate profile keeps its own dead zone")
	settings.call("reset_defaults", "controls")

	# Deleting.
	c.assign(0, {"type": "pad", "id": 92})
	c.set_pad_profile(92, custom)
	if t_has_delete():
		t.check(c.call(&"delete_pad_profile", custom), "a saved controller profile can be deleted")
		t.check(not custom in c.profiles() and c.assigned(0)["profile"] == "pad" and c.pad_snapshot(92)["profile"] == "pad", "its controller returns to the default layout")
		t.check(not c.call(&"delete_pad_profile", "pad") and not c.call(&"delete_pad_profile", "kb_solo"), "built-in layouts cannot be deleted")
		for i: int in ControlsScript.MAX_PAD_PROFILES:
			c.create_pad_profile("Fill %d" % i)
		t.check(c.create_pad_profile("One too many") == "", "the profile limit holds")
		var full := c.profiles()
		t.check(c.call(&"delete_pad_profile", full[-1]) and c.create_pad_profile("Room again") != "", "deleting a profile makes room at the limit")
		for id: String in c.profiles():
			if id.begins_with("pad_"):
				c.call(&"delete_pad_profile", id)
		var again := ControlsScript.new()
		again.dir = c.dir
		again.load_bindings()
		t.check(again.profiles() == c.profiles() and again.profiles().size() == 4, "deleted profiles stay deleted after a restart")
		again.free()
	c.remove_pad(92)
	c.use_single_player_devices()

	# Returning from a shared keyboard uses the one-player menu keys again.
	c.set_binding("kb2", "menu_accept", [key(KEY_BACKSLASH)])
	c.assign(0, ControlsScript.keyboard_device("kb1"))
	c.assign(1, ControlsScript.keyboard_device("kb2"))
	c.handle_event(key(KEY_LEFT))
	c.release_all()
	c.use_single_player_devices()
	t.check(key(KEY_ENTER).is_action_pressed(&"ui_accept"), "one-player menu confirmation returns after a shared keyboard match")
	c.reset_bindings("")
	var names: Array = [KEY_KP_SUBTRACT, KEY_KP_MULTIPLY, KEY_KP_DIVIDE, KEY_KP_PERIOD].map(func(code: int) -> String: return ControlsScript.event_label({"t": "key", "c": code, "l": 0}))
	t.check(names == ["Num -", "Num *", "Num /", "Num ."], "number pad operators have readable names %s" % [names])


func t_has_delete() -> bool:
	t.check(c.has_method(&"delete_pad_profile"), "saved controller profiles can be removed")
	return c.has_method(&"delete_pad_profile")
