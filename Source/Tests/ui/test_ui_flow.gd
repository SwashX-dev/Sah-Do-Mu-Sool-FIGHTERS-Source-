extends SceneTree
## Drives the menus with real input events: keyboard, gamepad, focus memory, tabs, code entry, a match with
## the pause menu, results and leaving. Runs headless: Tools/gd.sh test res://Tests/ui/test_ui_flow.gd

var app: Node
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		failed += 1


func idle(frames: int = 2) -> void:
	for i in frames:
		await process_frame
	while bool(app.get("_busy")) or (app.get("_wipe") != null and (app.get("_wipe") as Control).visible):
		await process_frame
	for i in frames:
		await process_frame


func key(code: Key, unicode: int = 0) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.unicode = unicode if down else 0
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await idle()


func pad(b: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await idle()


func focus_text() -> String:
	var f := root.gui_get_focus_owner()
	if f == null:
		return "<none>"
	if f.has_meta(&"label"):
		return str(f.get_meta(&"label"))
	return str(f.get("text")) if f is Button else str(f.get("label_text"))


func current() -> String:
	return str(app.get("current"))


func _run() -> void:
	await process_frame
	app = root.get_node("/root/App")
	var dir := OS.get_user_data_dir().path_join("ui_flow_%d/" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	for n: String in ["Save", "Settings", "Controls"]:
		root.get_node("/root/" + n).set("dir", dir)
	var settings := root.get_node("/root/Settings")
	var save := root.get_node("/root/Save")
	save.set("load_status", "ok")
	root.add_child((load("res://UI/Main.tscn") as PackedScene).instantiate())
	await idle()
	var limit := Time.get_ticks_msec() + 15000
	while current() != "title" and Time.get_ticks_msec() < limit:
		await process_frame
	await idle()
	check(current() == "title", "Main boots to the title screen by itself (%s)" % current())
	await key(KEY_SPACE, 32)
	await idle(6)
	check(current() == "menu", "any key leaves the title (%s)" % current())
	check(focus_text() == "Play Online", "menu focuses Play Online (%s)" % focus_text())
	for want: String in ["Single Player", "Local Multiplayer", "Character Collection", "Character Crates", "Training", "Statistics", "Settings", "Exit Game"]:
		await key(KEY_DOWN)
		check(focus_text() == want, "down reaches %s (%s)" % [want, focus_text()])
	await key(KEY_UP)
	await key(KEY_ENTER)
	check(current() == "settings", "accept opens settings")
	await key(KEY_ESCAPE)
	check(current() == "menu" and focus_text() == "Settings", "back returns and restores focus (%s, %s)" % [current(), focus_text()])

	# Gamepad through the settings.
	await key(KEY_ENTER)
	check(not bool(app.call("using_gamepad")), "keyboard prompts while typing")
	await pad(JOY_BUTTON_RIGHT_SHOULDER)
	check(bool(app.call("using_gamepad")), "prompts follow the gamepad")
	check(focus_text() == "Overall volume", "shoulder button opens Audio (%s)" % focus_text())
	var before := float(settings.call("get_value", "master_volume"))
	await pad(JOY_BUTTON_DPAD_LEFT)
	check(float(settings.call("get_value", "master_volume")) < before, "left lowers the volume")
	await pad(JOY_BUTTON_RIGHT_SHOULDER)
	await pad(JOY_BUTTON_RIGHT_SHOULDER)
	await pad(JOY_BUTTON_DPAD_DOWN)
	check(focus_text() == "Move left", "button list reachable (%s)" % focus_text())
	await pad(JOY_BUTTON_A)
	await create_timer(0.25).timeout
	await key(KEY_Z, 122)
	var ev: Array = root.get_node("/root/Controls").call("binding", "kb_solo", "left")
	check(not ev.is_empty() and int(ev[0].get("c", 0)) == KEY_Z, "a key can be rebound %s" % [ev])
	await pad(JOY_BUTTON_B)
	check(current() == "menu", "B goes back")

	# Room code entry.
	await app.goto(&"online")
	await idle()
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	var entry: Control = app.get("screen").get("_code")
	check(entry.has_focus(), "Join Room moves to the code cells")
	for ch in "w7sx":
		await key(OS.find_keycode_from_string(ch.to_upper()), ch.unicode_at(0))
	check(str(entry.call("code")) == "W7SX", "typing fills cells, W and S included (%s)" % entry.call("code"))
	await pad(JOY_BUTTON_DPAD_UP)
	await pad(JOY_BUTTON_DPAD_RIGHT)
	await pad(JOY_BUTTON_DPAD_DOWN)
	check(str(entry.call("code")) == "W7SXA9", "gamepad fills cells (%s)" % entry.call("code"))
	entry.call("set_code", " k7m-x42 ")
	check(str(entry.call("code")) == "K7MX42" and bool(entry.call("is_complete")), "pasted code is cleaned")
	await key(KEY_ESCAPE)
	check(current() == "online" and focus_text() == "Join Room", "back leaves the form first (%s)" % focus_text())
	await key(KEY_ESCAPE)
	check(current() == "menu", "second back opens the menu")

	# Dialogs keep the input.
	app.call("confirm", "Question", "Text", "Yes", "No")
	await idle(4)
	check(focus_text() == "Yes", "dialog takes focus (%s)" % focus_text())
	await key(KEY_ESCAPE)
	check((app.get("_modals") as Array).is_empty() and current() == "menu", "Esc closes only the dialog")

	# A real match.
	var ids: PackedStringArray = root.get_node("/root/Content").call("character_ids")
	if ids.is_empty() or not ResourceLoader.exists("res://Scripts/match/match_view.tscn"):
		print("SKIP match flow: no characters or match scene in this checkout")
	else:
		var cfg := {"seed": 7, "arena": "dojo", "stocks": 1, "time": 60, "balanced": false, "mode": "solo", "difficulty": "easy", "players": [
			{"name": "A", "char": ids[0], "rarity": "standard", "kind": "human", "local_slot": 0}, {"name": "B", "char": ids[0], "rarity": "standard", "kind": "cpu", "local_slot": 1}]}
		await app.start_match(cfg)
		await idle()
		check(app.get("match_view") != null and current() == "match", "start_match shows the match")
		await key(KEY_ESCAPE)
		check(app.get("_pause") != null and focus_text() == "Resume", "Esc opens the pause menu (%s)" % focus_text())
		check(bool(app.get("match_view").get("paused")), "the match is paused")
		await key(KEY_ESCAPE)
		check(app.get("_pause") == null and not bool(app.get("match_view").get("paused")), "Esc resumes")
		await pad(JOY_BUTTON_START)
		check(app.get("_pause") != null, "Start opens the pause menu again")
		await pad(JOY_BUTTON_B)
		check(app.get("_pause") == null, "B resumes")
		if ResourceLoader.exists("res://UI/Screens/results.tscn") and FileAccess.file_exists("res://UI/Screens/results.gd"):
			app.get("match_view").call("forfeit", 1)
			await idle(8)
			check(current() == "results", "a finished match opens results (%s)" % current())
			await app.start_match(cfg)
			await idle()
		else:
			print("SKIP results: screen not in this checkout")
		app.call("quit_match")
		await idle(4)
		check(current() == "menu" and app.get("match_view") == null, "leaving a match returns to the menu (%s)" % current())
		check(is_equal_approx(Engine.time_scale, 1.0) and not paused, "time runs normally afterwards")
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	print("%s: ui flow, %d failed" % ["FAIL" if failed > 0 else "PASS", failed])
	quit(1 if failed > 0 else 0)
