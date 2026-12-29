extends SceneTree
## Run headlessly with -s. Uses only the temporary profile and simulated device events.
const Files = preload("res://Scripts/meta/user_files.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Look = preload("res://Scripts/story/custom_look.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Harness = preload("res://Tests/meta/harness.gd")
var t := Harness.new()
var app: Node
var save: Node
var controls: Node
var studio: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary() or DisplayServer.get_name() != "headless":
		quit(2)
		return
	root.size = Vector2i(1920, 1080)
	save = root.get_node("Save")
	controls = root.get_node("Controls")
	app = root.get_node("App")
	root.get_node("Settings").set_value("reduce_motion", true)
	controls.add_pad(62, "Xbox", "studio-sim-62")
	controls.add_pad(63, "DualSense", "studio-sim-63")
	await app.goto(&"menu")
	await _enter({"create":true})
	t.check(studio._selecting and root.gui_get_focus_owner() == studio._cards[0], "fresh profile starts on Custom Base with both exits")
	_key(KEY_ESCAPE)
	await _arrive(&"menu")
	t.check(Custom.active().is_empty(), "leave an empty slot without selecting a base")
	await _enter({"create":true})
	studio._cards[0].pressed.emit()
	await process_frame
	await _editor()
	await _practice()
	await _navigation()
	await _layout()
	app._close_screen()
	await process_frame
	await process_frame
	Files.cleanup()
	t.finish(self)


func _enter(args: Dictionary) -> void:
	await app.goto(&"creator", args)
	studio = app.screen
	await process_frame
	t.check(studio._return_btn.is_visible_in_tree(), "Back is visible")


func _arrive(target: StringName) -> void:
	for i in 180:
		await process_frame
		if app.current == target and not app.is_blocked():
			break
	t.check(app.current == target and not app.is_blocked(), "returned to " + str(target))
	await process_frame


func _key(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		root.push_input(event, true)


func _pad(id: int, button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = id
		event.button_index = button
		event.pressed = pressed
		root.push_input(event, true)


func _editor() -> void:
	t.check(studio._original() and studio._draft.gear.is_empty(), "independent body without borrowed equipment")
	t.check(studio._rows.hair.options.size() >= 25, "25 or more hairstyles")
	await process_frame
	var list: ScrollContainer = studio._ratings.reach.get_parent().get_parent()
	t.check(list.get_global_rect().encloses(studio._ratings.reach.get_global_rect()), "all eleven stat rows fit at default text size")
	for title: String in Look.PRESETS:
		var tile: Button = studio._portraits[title]
		t.check(tile.icon != null and tile.size.x >= 60, title + " has a selectable illustrated portrait")
		tile.pressed.emit()
		t.check(studio._draft.look == Look.original(title) and not studio._save.disabled, "usable preset " + title)
	var initial: Dictionary = studio._draft.duplicate(true)
	for i in studio._pages.size():
		studio._page(i)
		await process_frame
		t.check(studio._groups[i].is_visible_in_tree() and studio._groups[i].size.x >= 380, "page " + studio._pages[i][0])
		if i == 1:
			await process_frame
			t.check(studio._scroll.get_global_rect().encloses(studio._rows.beard.get_global_rect()), "face options fit without a partial last row")
		studio._randomize(true)
		t.check(not Custom.local_build(studio._draft, save.profile, true).is_empty(), "owned choices on page %d" % i)
		studio._history_step(false)
		t.check(studio._draft == initial, "undo selected category %d" % i)
	studio._randomize()
	var shuffled: Dictionary = studio._draft.duplicate(true)
	t.check(shuffled.stats == initial.stats and shuffled.moveset == initial.moveset and shuffled.ultimate == initial.ultimate, "shuffle preserves combat")
	studio._history_step(false)
	studio._history_step(true)
	t.check(shuffled == studio._draft, "redo entire look")
	studio._reset_look()
	t.check(studio._draft.look == Look.original(), "reset to the original baseline")
	studio._page(2)
	studio._choose("braided", "hair")
	studio._choose("tips", "highlights")
	studio._page(1)
	studio._choose("dense", "freckles")
	studio._reset_look(true)
	t.check(studio._draft.look.freckles == "none" and studio._draft.look.hair == "braided", "category reset leaves hair intact")
	studio._page(3)
	studio._rows.primary.grab_focus()
	studio._rows.primary._activate()
	await process_frame
	var wheel: Control = app._modals.back()
	wheel._parse_hex("bad")
	t.check(wheel._apply.disabled, "reject invalid hex")
	wheel._parse_hex("#B5316A")
	t.check(wheel._rgb[0].text == "181", "hex to RGB")
	wheel._rgb[1].text = "70"
	wheel._parse_rgb("70")
	t.check(wheel._current == "#b5466a", "RGB to hex")
	wheel._copy()
	wheel._save_preset()
	wheel._apply.pressed.emit()
	await process_frame
	t.check(studio._draft.look.primary == "#b5466a" and root.gui_get_focus_owner() == studio._rows.primary, "apply mixed dye and restore focus")
	studio._edit_color("secondary")
	await process_frame
	wheel = app._modals.back()
	wheel._paste.pressed.emit()
	t.check(wheel._current == "#b5466a" and wheel.saved_colors() == ["#b5466a"], "copy, paste and saved color")
	_pad(63, JOY_BUTTON_B)
	await process_frame
	t.check(not app.is_blocked() and studio._draft.look.secondary != "#b5466a", "Circle dismisses the drawer without applying")
	studio._catalog()
	await process_frame
	var drawer: Control = app._modals.back()
	drawer._owned.button_pressed = false
	drawer._search("spear")
	t.check(drawer._list.get_child(0) is Button, "search compatible shop previews")
	drawer.cancel()
	await process_frame
	studio._choose("kaden", "moveset")
	studio._choose("owen", "ultimate")
	studio._choose(178, "height_cm")
	studio._choose("lean", "build")
	studio._choose("curly", "hair")
	studio._choose("chestnut", "hair_color")
	studio._choose("green", "eye_color")
	studio._choose("sleeveless", "uniform")
	studio._apply_preset("Aerial Specialist")
	studio._rename("Lark")
	studio._show_mode("weapon")
	t.check(studio._fighter.weapon.loadout_id() == "dual_swords" and studio._summary.text.contains("178 cm") and studio._summary.text.contains("5' 10"), "moveset weapon and dual height units")
	save.profile.coins = 5000
	t.check(save.commit(), "fund isolated test wallet")
	studio._choose("batons", "weapon")
	t.check(studio._save.disabled and studio._buy.visible, "weapon preview cannot unlock gear")
	studio._buy.pressed.emit()
	await process_frame
	app._modals.back().buttons.get_child(0).pressed.emit()
	await process_frame
	studio._show_mode("weapon")
	t.check(not studio._save.disabled and studio._fighter.weapon.loadout_id() == "batons" and save.profile.coins < 5000, "owned Dual Short Staffs in preview")
	var facing: float = studio._fighter.facing
	studio._flip()
	t.check(studio._fighter.facing == -facing, "facing control")
	for mode: Array in studio.MODES:
		studio._show_mode(mode[0])
		t.check(not studio._fighter._cur.is_empty(), "custom " + str(mode[0]) + " preview")


func _practice() -> void:
	var before: Dictionary = studio._draft.duplicate(true)
	var previous: Dictionary = save.profile.duplicate(true)
	controls.assign(1, controls.keyboard_device("kb2"))
	studio._practice_btn.grab_focus()
	studio._practice_btn.pressed.emit()
	await process_frame
	var view: Node = studio._practice.view
	var sim: RefCounted = view.sim
	t.check(sim.loadouts[0].custom == before and sim.S[C.H.SIZE + C.F.WEAPON] == 1, "practice equips unsaved build")
	t.check(sim.loadouts[0].weapon.id == "batons" and sim.loadouts[0].ultimate_id == "owen" and before.stats.jump == 6, "practice uses chosen weapon, ultimate and star distribution")
	t.check(view._gather_inputs()[1] == 0 and view.training.dummy == "stand", "training dummy")
	sim.S[C.H.SIZE + C.F.ULT_METER] = 0
	await physics_frame
	await physics_frame
	t.check(sim.S[C.H.SIZE + C.F.ULT_METER] == C.ULT_MAX, "unlimited charge")
	var x: int = sim.S[C.H.SIZE + C.F.X]
	view.input_override = func(_tick: int, _sim: RefCounted) -> PackedInt32Array: return PackedInt32Array([C.IN_RIGHT, 0])
	for i in 5:
		await physics_frame
	t.check(sim.S[C.H.SIZE + C.F.X] > x, "practice movement")
	view.input_override = func(_tick: int, _sim: RefCounted) -> PackedInt32Array: return PackedInt32Array([C.IN_LIGHT, 0])
	for i in 4:
		await physics_frame
	t.check(sim.S[C.H.SIZE + C.F.MOVE] >= 0, "practice attack")
	_pad(62, JOY_BUTTON_START)
	await process_frame
	t.check(studio._practice == null and studio._draft == before and root.gui_get_focus_owner() == studio._practice_btn, "instant return to exact draft and focus")
	t.check(controls.assigned(1).get("profile") == "kb2" and save.profile == previous, "preserve multiplayer seats and profile")


func _navigation() -> void:
	studio._field.grab_focus()
	_key(KEY_ESCAPE)
	await process_frame
	t.check(app._modals.size() == 1 and app._modals[0].buttons.get_child_count() == 3, "cancel from text editing gives three choices")
	_pad(62, JOY_BUTTON_B)
	await process_frame
	t.check(not app.is_blocked() and studio._draft.name == "Lark", "B continues editing without losing changes")
	studio._copy_slot()
	studio._rename("Echo")
	_pad(63, JOY_BUTTON_B)
	await process_frame
	app._modals[0].buttons.get_child(0).pressed.emit()
	await _arrive(&"menu")
	save.load_profile()
	t.check(Custom.slot(0).name == "Lark" and Custom.slot(1).name == "Echo" and Custom.active_slot() == 1, "atomic Save and Exit commits both drafts")
	t.check(Custom.slot(0).look.primary == "#b5466a" and save.profile.custom_fighters.colors == ["#b5466a"], "mixed dye and palette persist")
	await app.goto(&"collection")
	app.screen._creator.grab_focus()
	app.screen._creator.pressed.emit()
	await _arrive(&"creator")
	studio = app.screen
	studio._adjust(3, "speed")
	studio._rename("Discard me")
	_pad(62, JOY_BUTTON_B)
	await process_frame
	t.check(app._modals[0].buttons.get_child(0).disabled, "unfinished build can still discard")
	app._modals[0].buttons.get_child(1).pressed.emit()
	await _arrive(&"collection")
	t.check(Custom.slot(1).name == "Echo", "discard protects saved character")
	t.check(root.gui_get_focus_owner() == app.screen._creator, "restore prior collection focus")
	await _enter({"slot":0})
	studio._rename("Wren")
	studio._save_as_new()
	t.check(Custom.slot(0).name == "Lark" and Custom.slot(2).name == "Wren" and not studio._has_changes(), "Save as new preserves original")
	studio.exit(true)
	await _arrive(&"menu")
	t.check(app._history.is_empty(), "Return to Main Menu clears history")
	await app.goto(&"story")
	await _enter({"slot":0})
	_pad(63, JOY_BUTTON_B)
	await _arrive(&"story")
	await app.goto(&"select", {"mode":"local"})
	await _enter({"slot":0, "from":"select"})
	_key(KEY_ESCAPE)
	await _arrive(&"select")
	controls.set_binding("pad", "menu_cancel", [{"t":"btn","b":JOY_BUTTON_Y}])
	await _enter({"slot":2})
	_pad(62, JOY_BUTTON_Y)
	await _arrive(&"select")


func _layout() -> void:
	root.get_node("Settings").set_value("ui_text_scale", 1.5)
	await _enter({"create": true})
	await process_frame
	var area := root.get_visible_rect()
	t.check(area.encloses(studio._chooser.get_global_rect()) and area.encloses(studio._return_btn.get_parent().get_global_rect()), "largest text fits both base cards and navigation")
	_pad(62, JOY_BUTTON_A)
	await process_frame
	await process_frame
	t.check(area.encloses(studio._editor.get_global_rect()) and area.encloses(studio.prompts.get_global_rect()), "largest text fits editor and control hints")
	t.check(studio._stage.size.x >= 360 and studio._stage.size.y >= 360, "large-text live preview remains usable")
	_pad(62, JOY_BUTTON_RIGHT_SHOULDER)
	t.check(root.gui_get_focus_owner() == studio._mode, "controller changes panel")
	_pad(62, JOY_BUTTON_LEFT_SHOULDER)
	t.check(root.gui_get_focus_owner() == studio._section, "controller returns to categories")
	_pad(62, JOY_BUTTON_DPAD_RIGHT)
	await process_frame
	t.check(studio._section.value() == 1, "D-pad changes category")
	_pad(62, JOY_BUTTON_DPAD_DOWN)
	await process_frame
	t.check(root.gui_get_focus_owner() == studio._rows.skin_tone, "D-pad reaches the first visible appearance control")
	_pad(62, JOY_BUTTON_A)
	await process_frame
	t.check(app.is_blocked(), "controller opens color mixer")
	_pad(62, JOY_BUTTON_Y)
	await process_frame
	t.check(not app.is_blocked() and root.gui_get_focus_owner() == studio._rows.skin_tone, "mapped cancel restores the color row")
	studio._edit_color("primary")
	await process_frame
	await process_frame
	var drawer: Control = app._modals.back()
	t.check(area.encloses(drawer._apply.get_global_rect()), "largest text keeps Apply visible")
	_key(KEY_ESCAPE)
	await process_frame
	t.check(not app.is_blocked(), "Escape inside color field closes the drawer")
	studio._rename("Unsaved")
	studio.exit()
	await process_frame
	await process_frame
	var prompt: Control = app._modals.back()
	t.check(area.encloses(prompt.buttons.get_global_rect()), "largest text fits exit actions")
	prompt.cancel()
	await process_frame
