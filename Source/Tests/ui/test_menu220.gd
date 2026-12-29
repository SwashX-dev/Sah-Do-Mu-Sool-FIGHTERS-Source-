extends SceneTree
## Headless menu regression. All mutations are confined to the script's temporary test profile.
## Includes real InputMap dispatch. No room creation, external links or online discovery.

const Daily := preload("res://Scripts/story/daily.gd")

var app: Node
var controls: Node
var save: Node
var settings: Node
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1


func _idle() -> void:
	for frame in 3:
		await process_frame
	var deadline := Time.get_ticks_msec() + 45000
	while app._busy or app._wipe.visible:
		await process_frame
		if Time.get_ticks_msec() > deadline:
			_check(false, "Transition timeout on " + str(app.current))
			quit(1)
			return


func _press(code: int, pad := true) -> void:
	for down in [true, false]:
		var event: InputEvent
		if pad:
			event = InputEventJoypadButton.new()
			event.device = 17
			event.button_index = code
		else:
			event = InputEventKey.new()
			event.keycode = code
			event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		await process_frame
	await _idle()


func _focused() -> String:
	var f := root.gui_get_focus_owner()
	return str(f.get_meta(&"label", "")) if f else ""


func _row(group: int, index: int) -> void:
	app.screen._categories[group].grab_focus()
	app.screen._groups[group][index].grab_focus()
	await _press(JOY_BUTTON_A)


func _run() -> void:
	await process_frame
	app = root.get_node("App")
	controls = root.get_node("Controls")
	settings = root.get_node("Settings")
	save = root.get_node("Save")
	if not load("res://Scripts/meta/user_files.gd").is_temporary():
		quit(1)
		return
	settings._values.reduce_motion = true
	app.set_meta(&"hold_boot", true)
	controls.add_pad(17, "DualSense", "")
	await app.goto(&"menu")
	await _idle()
	_check(_focused() == "Play", "Initial category is Play")
	if _focused() != "Play":
		quit(1)
		return
	_check(app.screen._art.char_id == save.equipped().char and app.screen._art._rect.texture != null, "Equipped key art loads")
	_check(app.screen._profile._player == save.username() and app.screen._profile._portrait != null, "Profile and equipped portrait")
	_check(app.screen._links[0].text.contains(root.get_node("Content").game_version()), "Release version links to patch notes")
	_check(app.screen._shortcuts[2].note == "+1,000", "Daily reward available on a new profile")
	var friends := root.get_node("Friends")
	_check(not friends.is_online() and not app.screen._profile._online and app.screen._shortcuts[1].note == "0", "No fabricated friends or presence offline")
	var original: Dictionary = save.profile.duplicate(true)
	var cfg: Dictionary = app.screen._quick_match()
	_check(cfg.mode == "solo" and cfg.players.size() == 2 and cfg.players[0].char == save.equipped().char
		and cfg.players[0].gear == save.gear_for(cfg.players[0].char) and cfg.players[1].kind == "cpu"
		and cfg.difficulty == "easy" and root.get_node("Content").arena_ids().has(cfg.arena)
		and original == save.profile, "Quick Play uses legal solo settings and leaves the profile untouched")
	await _navigation()
	await _dialogs()
	await _routing()
	await _layout_checks()
	print("MENU 2.2   ", failures, " failures")
	app._close_screen()
	app._set_backdrop(&"none")
	root.get_node("AudioDirector").stop_music(0.01)
	await create_timer(0.3).timeout
	quit(1 if failures else 0)


func _navigation() -> void:
	var menu: Control = app.screen
	var expected := ["Play", "Story", "Fighters", "Competition", "Shop", "Social", "Settings"]
	var destinations := 0
	for i in expected.size():
		_check(_focused() == expected[i], "D-pad category " + expected[i])
		await _press(JOY_BUTTON_A)
		var reachable := true
		for j in menu._groups[i].size():
			if j:
				await _press(JOY_BUTTON_DPAD_DOWN)
			reachable = reachable and menu._groups[i][j].has_focus() and menu._hint.text == menu._groups[i][j].hint
			destinations += 1
		_check(reachable, "All destinations and descriptions in " + expected[i])
		await _press(JOY_BUTTON_B)
		_check(menu._categories[i].has_focus(), "Cancel stays on " + expected[i])
		if i + 1 < expected.size():
			await _press(JOY_BUTTON_DPAD_DOWN)
	_check(destinations >= 50, "All major modes reachable")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	_check(_focused() == "Minigames", "Right shoulder wraps to previous Play selection")
	await _press(JOY_BUTTON_LEFT_SHOULDER)
	_check(_focused() == "Exit Game", "Left shoulder restores previous Settings selection")
	await _press(JOY_BUTTON_Y)
	for i in menu._shortcuts.size():
		_check(menu._shortcuts[i].has_focus(), "Quick link " + menu._shortcuts[i].caption)
		if i + 1 < menu._shortcuts.size():
			await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_A)
	_check(_focused() == "Play", "Main Menu shortcut returns to categories")
	await _press(KEY_RIGHT, false)
	_check(_focused() == "Minigames", "Keyboard enters the remembered choice")
	var prior: Array = controls.binding("pad", "menu_cancel")
	_check(controls.set_binding("pad", "menu_cancel", [{"t":"btn", "b":JOY_BUTTON_X}]), "Remap Cancel")
	await _press(JOY_BUTTON_X)
	_check(_focused() == "Play", "Remapped Cancel returns to the active category")
	controls.set_binding("pad", "menu_cancel", prior)
	await _press(KEY_F, false)
	await _press(KEY_ESCAPE, false)
	_check(_focused() == "Play", "Escape leaves Quick Access")
	await _press(JOY_BUTTON_DPAD_UP)
	_check(menu._top[0].has_focus(), "Events shortcut is reachable by controller")
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check(menu._profile.has_focus(), "Controller reaches the profile")
	await _press(JOY_BUTTON_DPAD_UP)
	_check(menu._links[1].has_focus(), "Controller reaches official Discord without opening it")
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check(menu._links[0].has_focus(), "Controller reaches patch notes")
	await _press(JOY_BUTTON_B)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(4, 3)
	motion.position = menu._categories[4].get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	await _idle()
	_check(_focused() == "Shop" and menu._panels[4].visible, "Pointer hover changes the active category")
	menu._categories[0].grab_focus()
	settings._values.reduce_motion = false
	for i in 8:
		await _press(KEY_E, false)
	await create_timer(0.28).timeout
	var visible := 0
	for panel: Control in menu._panels:
		visible += int(panel.visible)
	var story: Control = menu._panels[1]
	_check(visible == 1 and story.visible and is_equal_approx(story.position.x, menu._sub_x) and story.modulate.a == 1.0, "Rapid page changes settle with a single visible menu")
	settings._values.reduce_motion = true


func _dialogs() -> void:
	await _row(1, 5)
	_check(app._modals.size() == 1 and app._modals.back()._missions.is_empty(), "Fresh Story Recap has no spoilers")
	await _press(JOY_BUTTON_B)
	var saved_story: Dictionary = save.profile.get("story", {}).duplicate(true)
	save.profile.story = {"stars":{"c1m01":3, "c1m02":1}}
	await _row(1, 5)
	var dialog: Control = app._modals.back()
	_check(dialog._missions.size() == 1 and dialog._mission.value() == "c1m02" and dialog._speech.text != "", "Recap opens the latest completed mission")
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check(dialog._mission.value() == "c1m01", "Pad can revisit a completed mission")
	await _press(JOY_BUTTON_B)
	save.profile.story = saved_story
	_check(_focused() == "Story Recap", "Back from recap restores the selected row")
	var saved_runs: Dictionary = save.profile.get("endless", {}).duplicate(true)
	save.profile.endless = {"solo":{"wave":13, "kos":17}, "coop":{"wave":9, "kos":12}}
	await _row(3, 4)
	var records: VBoxContainer = app._modals.back().content
	_check(records.get_child_count() == 6 and records.get_child(4).get_child(-1).text.contains("Wave 13")
		and records.get_child(5).get_child(-1).text.contains("Wave 9"), "Challenge records include trials and both Endless Dojo bests")
	save.profile.endless = saved_runs
	await _press(KEY_ESCAPE, false)
	await _row(6, 10)
	_check(app._modals.size() == 1, "Exit asks first")
	await _press(KEY_ESCAPE, false)
	_check(_focused() == "Exit Game", "Decline exit restores focus")


func _routing() -> void:
	await _row(1, 1)
	_check(app._modals.size() == 1 and app._modals.back().content.get_child(0).get_child_count() == 12, "Chapter picker lists all twelve chapters")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_A)
	_check(app.current == &"story" and app.screen._mission.id == "c2m01", "Chapter link selects the right mission without unlocking it")
	await _press(JOY_BUTTON_B)
	_check(app.current == &"menu" and _focused() == "Chapter Selection", "Story browser restores the chapter picker row")
	await _row(1, 2)
	_check(app.current == &"coop" and app.screen.mode == "story" and app._args.mission == "c1m01", "Co-op opens on the next eligible story mission")
	await _press(JOY_BUTTON_B)
	await _row(1, 4)
	_check(app.current == &"achievements" and root.gui_get_focus_owner().name == "Goal_chapter_7", "Story rewards focus the new chapter collection")
	await _press(JOY_BUTTON_B)
	await _row(2, 2)
	_check(app.current == &"creator" and app._args.create and app.screen._selecting, "New character opens on the base chooser")
	await _press(JOY_BUTTON_B)
	_check(app.current == &"menu" and _focused() == "Create Character", "Untouched creator returns to the exact menu row")
	await _row(4, 0)
	_check(app._modals.size() == 1 and app._modals.back().content.get_child_count() == 4, "Featured catalog entries exist")
	await _press(JOY_BUTTON_A)
	_check(app.current == &"shop" and app.screen.selected.id == "dragon", "Featured item opens its real shop preview")
	await _press(JOY_BUTTON_B)
	_check(app.current == &"menu" and _focused() == "Featured Items", "Featured preview backs directly to Shop category")
	for link: Array in [[2, 3, "outfit", "owned"], [2, 4, "weapon", "owned"], [4, 3, "skin", "all"], [4, 5, "token", "all"], [4, 6, "accessory", "all"]]:
		await _row(link[0], link[1])
		_check(app.current == &"shop" and app.screen.category == link[2] and app.screen._filter_key() == link[3], "Shop opens %s / %s" % [link[2], link[3]])
		await _press(KEY_ESCAPE, false)
	await _row(2, 5)
	_check(app.current == &"shop" and app._modals.size() == 1, "Loadouts opens saved equipment presets")
	await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_B)
	_check(app.current == &"menu" and _focused() == "Loadouts", "Cancel after loadouts restores Fighters row")
	for tab: Array in [[0, "controls"], [1, "video"], [2, "audio"], [3, "buttons"], [4, "controls"], [5, "accessibility"], [6, "online"], [8, "game"]]:
		await _row(6, tab[0])
		_check(app.current == &"settings" and app.screen.SECTIONS[app.screen._section][0] == tab[1], "Settings opens " + tab[1])
		if tab[0] == 0:
			_check(root.gui_get_focus_owner().get_meta(&"title", "") == "Double tap to sprint", "Gameplay opens at movement settings")
		await _press(KEY_ESCAPE, false)
		_check(app.current == &"menu" and app.screen._groups[6][tab[0]].has_focus(), "Back restores source settings row")
	await _row(3, 3)
	_check(app.current == &"battle" and not app.screen.settings.ultimates and app.screen.settings.balanced, "Tournament uses the existing rules preset")
	await _press(JOY_BUTTON_B)
	if ResourceLoader.exists("res://UI/Screens/endless.tscn"):
		await _row(3, 1)
		_check(app.current == &"endless", "Competition opens Endless Dojo")
		await _press(JOY_BUTTON_B)
		_check(_focused() == "Endless Dojo", "Leaving Endless Dojo restores its row")
	else:
		print("SKIP Endless Dojo screen is not installed")
	await _row(0, 3)
	_check(app.current == &"online" and app.screen._code.has_focus(), "Join Room focuses the code field without joining")
	if app.screen._code.has_focus():
		await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_B)
	await _row(0, 2)
	_check(app.current == &"online" and app.screen._pane == 0 and root.get_node("Net").state == 0, "Create Room opens the host pane without connecting")
	await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_Y)
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_A)
	_check(app.current == &"friends" and app.screen._tab == "invites", "Quick access opens invitations")
	await _press(JOY_BUTTON_B)
	_check(_focused() == "Invitations", "Back restores the invitations shortcut")
	await _press(JOY_BUTTON_B)
	_check(_focused() == "Create Room", "Leaving shortcuts restores the last submenu even after a screen change")
	var balance := int(save.profile.coins)
	Daily.now_override = Daily.now()
	await _press(JOY_BUTTON_Y)
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_A)
	_check(app.current == &"daily" and app.screen._claim.has_focus(), "Daily shortcut focuses the available reward")
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_B)
	_check(_focused() == "Daily Reward" and app.screen._shortcuts[2].note == "Claimed"
		and save.profile.coins == balance + Daily.REWARD, "Claim updates the balance and shortcut on return")
	Daily.now_override += Daily.DAY_SECONDS
	await _idle()
	_check(app.screen._shortcuts[2].note == "+1,000", "New UTC day refreshes the available bonus in place")
	Daily.now_override = 0
	for link: Array in [[5, 0, "friends"], [5, 1, "requests"], [5, 2, "recent"], [6, 7, "privacy"]]:
		await _row(link[0], link[1])
		_check(app.current == &"friends" and app.screen._tab == link[2], "Friends opens " + link[2])
		await _press(JOY_BUTTON_B)


func _layout_checks() -> void:
	save.profile.username = "WWWWWWWWWWWWWWWW"
	save.profile.coins = 999999999
	var updater := root.get_node("Updater")
	updater.state = updater.S.AVAILABLE
	for text_size: float in [0.8, 1.0, 1.5]:
		settings._values.ui_text_scale = text_size
		await app.goto(&"menu")
		await _idle()
		var menu: Control = app.screen
		menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
		for canvas: Vector2 in [Vector2(1920, 1080), Vector2(1920, 1440), Vector2(2560, 1080)]:
			menu.size = canvas
			await _idle()
			var bounds := Rect2(Vector2.ZERO, canvas)
			var ok := true
			var art: Rect2 = menu._art.get_global_rect()
			ok = bounds.encloses(art) and not art.intersects(menu._quick.get_global_rect()) and not art.intersects(menu._profile.get_global_rect())
			for i in menu._categories.size():
				menu._categories[i].grab_focus()
				await _idle()
				var primary: Rect2 = menu._categories[i].get_global_rect()
				var panel: Rect2 = menu._panels[i].get_global_rect()
				var hint: Rect2 = menu._hint.get_global_rect()
				ok = ok and bounds.encloses(primary) and not primary.intersects(panel) and not panel.intersects(hint) and not panel.intersects(art)
				ok = ok and not hint.intersects(menu._quick.get_global_rect()) and not primary.intersects(hint)
				for row: Button in menu._groups[i]:
					ok = ok and bounds.encloses(row.get_global_rect()) and not row.get_global_rect().intersects(hint)
				for b: Control in menu._top + menu._links + menu._shortcuts:
					ok = ok and bounds.encloses(b.get_global_rect())
				ok = ok and not menu._footer.get_global_rect().intersects(menu._quick.get_global_rect())
			_check(ok, "Bounds, large balance, update and all categories %s / %.1fx" % [str(canvas), text_size])
			if not ok:
				print("Header ", menu._profile.get_global_rect(), " nav ", menu._nav.get_global_rect(), " list ", menu._panels[6].get_global_rect(),
					" hint ", menu._hint.get_global_rect(), " quick ", menu._quick.get_global_rect(), " footer ", menu._footer.get_global_rect())
