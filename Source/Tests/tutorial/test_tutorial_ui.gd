extends SceneTree
## Isolated, headless integration only. qa111.py supplies private user data and Dummy audio.

var failed := 0
var screen: Control


func check(ok: bool, message: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", message])
	if not ok:
		failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	# Tests never send audio or haptics to the user's devices.
	var settings := root.get_node("Settings")
	settings.call(&"set_value", "rumble", false)
	settings.call(&"set_value", "master_volume", 0.0)
	var script := load("res://UI/Screens/tutorial.gd") as GDScript
	check(script != null and script.can_instantiate(), "tutorial screen parses")
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var save := root.get_node("Save")
	var before: Dictionary = save.get("profile").duplicate(true)
	var app := root.get_node("App")
	app.goto(&"tutorial", {"chapter": 3})
	for frame in 240:
		await process_frame
		if app.current == &"tutorial" and not app.is_blocked():
			break
	screen = app.screen
	check(screen != null and screen.get("chapter") == 3, "router enters requested chapter")
	if screen == null or screen.get("lesson") == null:
		quit(1)
		return
	check(screen.lesson.paused and screen.first_focus() == screen._primary, "chapter starts paused with controller focus")
	for index in 16:
		screen._select_chapter(index)
		await process_frame
		check(screen.view.sim != null and screen.lesson.chapter == index, "embedded actual MatchView chapter %d" % index)
		check(screen.view.hud_slot.visible == false, "compact tutorial owns its HUD %d" % index)
	check(save.get("profile") == before, "chapter selection and previews never change inventory, coins or progress")
	screen._select_chapter(1)
	screen._set_active(true)
	check(root.gui_get_focus_owner() == screen._play_focus, "playing owns input focus")
	var controls := root.get_node("Controls")
	var jump := InputEventKey.new()
	jump.physical_keycode = KEY_SPACE
	jump.keycode = KEY_SPACE
	jump.pressed = true
	Input.parse_input_event(jump)
	await process_frame
	jump.pressed = false
	Input.parse_input_event(jump)
	check(screen.chapter == 1 and screen._active, "gameplay jump cannot activate chapter/navigation buttons")
	var old_map: Array = controls.call(&"binding", "kb_solo", "jump")
	controls.call(&"set_binding", "kb_solo", "jump", [{"t": "key", "c": KEY_P, "l": 0}])
	check(screen._objective.text.contains("P"), "rebinding refreshes actual objective prompt")
	controls.call(&"set_binding", "kb_solo", "jump", old_map)
	screen._set_active(false)
	check(screen.lesson.paused, "tutorial pause freezes local session")
	screen.leave()
	check(screen.view == null and is_equal_approx(Engine.time_scale, 1.0), "leave cleans up match and restores time scale")
	# App still owns the shell node; it can dispose it through normal navigation.
	app.goto(&"menu")
	# Quitting while the menu is still loading prints errors that belong to nobody.
	await process_frame
	while bool(app.get("_busy")):
		await process_frame
	print("tutorial UI: %d failed" % failed)
	quit(1 if failed else 0)
