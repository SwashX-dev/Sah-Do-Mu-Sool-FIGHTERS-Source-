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
	# The autoloads use the same disposable test_runs directory for this process.
	var settings := root.get_node("/root/Settings")
	var save := root.get_node("/root/Save")
	save.set("load_status", "ok")
	var main := (load("res://UI/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await idle()
	var limit := Time.get_ticks_msec() + 15000
	while current() != "title" and Time.get_ticks_msec() < limit:
		await process_frame
	await idle()
	check(current() == "title", "Main boots to the title screen by itself (%s)" % current())
	await key(KEY_SPACE, 32)
	await idle(6)
	check(current() == "menu", "any key leaves the title (%s)" % current())
	check(focus_text() == "Play", "menu focuses Play (%s)" % focus_text())
	for category: String in ["Play", "Story", "Fighters", "Competition", "Shop", "Social", "Settings"]:
		if category != "Play":
			await key(KEY_DOWN)
		check(focus_text() == category, "category reachable: " + category)
		await key(KEY_RIGHT)
		var page: int = app.screen._page
		for i in app.screen.ROUTES[page].size():
			if i > 0:
				await key(KEY_DOWN)
			var entry: String = app.screen.ROUTES[page][i][0]
			check(focus_text() == entry, "menu reaches %s (%s)" % [entry, focus_text()])
		if category != "Settings":
			await key(KEY_LEFT)
	await key(KEY_E)
	check(focus_text() == "Minigames", "next category wraps and restores the last Play entry")
	await key(KEY_Q)
	check(focus_text() == "Exit Game", "previous category restores Settings")
	await key(KEY_F)
	for i in 3:
		await key(KEY_RIGHT)
	check(focus_text() == "Settings", "settings shortcut reachable")
	await key(KEY_ENTER)
	check(current() == "settings", "accept opens settings")
	await key(KEY_ESCAPE)
	check(current() == "menu" and focus_text() == "Settings", "back returns and restores focus (%s, %s)" % [current(), focus_text()])

	# Gamepad through the settings. Its menu buttons work once it is connected, like a real one.
	root.get_node("/root/Controls").call("add_pad", 0, "Gamepad", "")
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
	# Z is free: one press takes it.
	await key(KEY_Z, 122)
	var ev: Array = root.get_node("/root/Controls").call("binding", "kb_solo", "left")
	check(not ev.is_empty() and int(ev[0].get("c", 0)) == KEY_Z, "a free key is bound at once %s" % [ev])
	# K belongs to the heavy attack: the first press asks, the second one swaps.
	await pad(JOY_BUTTON_A)
	await create_timer(0.25).timeout
	await key(KEY_K, 107)
	ev = root.get_node("/root/Controls").call("binding", "kb_solo", "left")
	check(int(ev[0].get("c", 0)) == KEY_Z, "a used key is not taken without asking")
	await key(KEY_K, 107)
	ev = root.get_node("/root/Controls").call("binding", "kb_solo", "left")
	var heavy: Array = root.get_node("/root/Controls").call("binding", "kb_solo", "heavy")
	check(int(ev[0].get("c", 0)) == KEY_K and not heavy.is_empty() and int(heavy[0].get("c", 0)) == KEY_Z, "a second press swaps the two keys %s %s" % [ev, heavy])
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
		await interrupted_starts()
	print("%s: ui flow, %d failed" % ["FAIL" if failed > 0 else "PASS", failed])
	# Let deferred screen removals and the audio fade finish before the renderer exits.
	app._close_screen()
	app._set_backdrop(&"none")
	root.get_node("AudioDirector").stop_music(0.01)
	main.queue_free()
	await create_timer(0.25).timeout
	quit(1 if failed > 0 else 0)


## Deliver a real Net event during the transition to a match, without needing the public brokers.
func interrupted_starts() -> void:
	var net := root.get_node("/root/Net")
	var save := root.get_node("/root/Save")
	var before: Dictionary = save.stats().online
	for event: String in ["start_fail", "guest_left", "host_left", "select_closed", "rules_closed"]:
		net._host = event in ["start_fail", "guest_left"]
		net.lobby = {"code": "ABCDEF", "host_slot": 0, "settings": net.DEFAULT_SETTINGS.duplicate(), "players": [
			{"slot": 0, "name": "Alpha", "char": "noel", "rarity": "standard", "ready": true, "connected": true},
			{"slot": 1, "name": "Bravo", "char": "kyle", "rarity": "standard", "ready": true, "connected": true}]}
		net._welcomed = true
		net._set_state(net.S.LOBBY)
		await app.goto(&"lobby")
		if event.ends_with("_closed"):
			if event == "select_closed":
				await app.goto(&"select", {"mode": "online", "slots": 1})
			else:
				app.screen._open_rules()
			net._on_message({"t": "bye", "why": "left"})
			await idle()
			check(current() == "online" and app._modals.is_empty(), "%s closes the room and its dialogs" % event)
			await key(KEY_ESCAPE)
			check(current() == "menu", "%s cannot reopen a closed room via Back" % event)
			continue
		if event == "guest_left":
			net._peers[1] = {"slot": 1, "link": null}
		net._enter_match(net._build_cfg(net.lobby, 7), 5)
		check(app._busy and app.match_view == null, "%s arrives before the match scene exists" % event)
		if event == "start_fail":
			net._on_message({"t": "start_fail", "mid": 5, "why": "mismatch"})
		else:
			net._on_message({"t": "bye", "why": "left"}, 1 if event == "guest_left" else 0)
		await idle()
		var target := "online" if event == "host_left" else "lobby"
		check(current() == target and app.match_view == null and app._queued.is_empty(), "%s returns to %s without a stalled match" % [event, target])
		net.leave_room()
		if current() == "online":
			await key(KEY_ESCAPE)
	check(save.stats().online == before, "an interrupted start never records a win or loss")
