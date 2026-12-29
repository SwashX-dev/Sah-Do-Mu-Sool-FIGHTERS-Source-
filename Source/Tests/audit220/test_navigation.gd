extends SceneTree
## Run with -s in an isolated headless project. Input goes through the viewport,
## including button activation, App history, modal handling and Controls bindings.
const Files = preload("res://Scripts/meta/user_files.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const PAD := 7
const CANCEL := JOY_BUTTON_RIGHT_STICK
var t := preload("res://Tests/meta/harness.gd").new()
var app
var save
var net
var controls


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if DisplayServer.get_name() != "headless" or not Files.is_temporary():
		quit(2)
		return
	create_timer(300).timeout.connect(func() -> void:
		print("FAIL navigation timeout")
		quit(1))
	root.size = Vector2i(1920, 1080)
	app = root.get_node("App")
	save = root.get_node("Save")
	net = root.get_node("Net")
	controls = root.get_node("Controls")
	controls.add_pad(PAD, "DualSense", "nav-qa")
	t.check(save.dir == Files.base() and Custom.slot(0).is_empty(), "fresh temporary profile")
	await app.goto(&"menu")
	await _menu()
	await _draft()
	for pad in [false, true]:
		await _story(pad)
		await _collection(pad)
		await _local(pad)
		await _online(pad)
	await _home()
	controls.remove_pad(PAD)
	app._close_screen()
	await process_frame
	await process_frame
	Files.cleanup()
	t.finish(self)


func _settle() -> void:
	await process_frame
	await process_frame
	while app._busy or app._wipe.visible:
		await process_frame
	await process_frame


func _tap(code: int, hold := false) -> void:
	for down in [true, false]:
		var e
		if code < 32:
			e = InputEventJoypadButton.new()
			e.device = PAD
			e.button_index = code
		else:
			e = InputEventKey.new()
			e.keycode = code
			e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		if down and hold:
			var start := Time.get_ticks_msec()
			while Time.get_ticks_msec() - start < 720:
				await process_frame
		await process_frame
	await _settle()


func _press(control: Control, pad: bool) -> void:
	if not is_instance_valid(control) or not control.is_visible_in_tree():
		t.check(false, "missing or hidden action on " + str(app.current))
		return
	control.grab_focus()
	t.check(root.gui_get_focus_owner() == control, "action takes focus on " + str(app.current))
	await _tap(JOY_BUTTON_A if pad else KEY_ENTER)


func _button(parent: Node, title: String) -> Button:
	for b: Button in parent.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text.to_lower() == title.to_lower():
			return b
	return null


func _at(id: StringName) -> bool:
	var ok: bool = app.current == id and not app.is_blocked()
	t.check(ok, "expected %s, got %s, modals %d" % [id, app.current, app._modals.size()])
	if ok and id == &"creator":
		for label in ["Back", "Return to Main Menu"]:
			var b := _button(app.screen, label)
			t.check(b != null and not b.disabled and root.get_visible_rect().encloses(b.get_global_rect()), label + " available")
	return ok


func _menu() -> void:
	for key in [KEY_ESCAPE, JOY_BUTTON_B, CANCEL]:
		if key == CANCEL:
			controls.remove_pad(PAD)
			controls.add_pad(PAD, "Xbox", "nav-xbox")
			t.check(controls.set_binding("pad", "menu_cancel", [{"t":"btn", "b":CANCEL}]), "remap cancel")
		await _press(app.screen._categories[2], key != KEY_ESCAPE)
		await _press(app.screen._groups[2][2], key != KEY_ESCAPE)
		if not _at(&"creator"):
			return
		t.check(app.screen._selecting and root.gui_get_focus_owner() == app.screen._cards[0], "fresh chooser focus")
		if key == CANCEL:
			await _tap(JOY_BUTTON_B)
			t.check(app.current == &"creator", "old cancel binding no longer exits")
		await _tap(key)
		if not _at(&"menu"):
			return
		t.check(root.gui_get_focus_owner() == app.screen._groups[2][2] and app._history.is_empty(), "menu row restored once")


func _prompt(can_save: bool) -> bool:
	if app._modals.size() != 1:
		t.check(false, "expected one unsaved prompt")
		return false
	var dialog: Control = app._modals[0]
	var commit := _button(dialog, "Save and Exit")
	var discard := _button(dialog, "Discard Changes")
	var stay := _button(dialog, "Continue Editing")
	t.check(commit != null and commit.disabled != can_save and discard != null and stay != null and root.gui_get_focus_owner() == stay, "unsaved actions and safe focus")
	return commit != null and discard != null and stay != null


func _draft() -> void:
	await _press(app.screen._groups[2][2], false)
	if not _at(&"creator"):
		return
	var s = app.screen
	await _tap(KEY_ENTER)
	t.check(s._original() and not s._selecting, "choose original base")
	s._change_base()
	await _tap(CANCEL)
	t.check(not s._selecting and root.gui_get_focus_owner() == s._section, "nested chooser cancels to editor")
	for i in s._groups.size():
		s._page(i)
		await _settle()
		t.check(s._groups[i].is_visible_in_tree(), "category %d visible" % i)
		_at(&"creator")
	for color in [false, true]:
		if color:
			s._edit_color("primary")
		else:
			s._catalog()
		await _settle()
		t.check(app._modals.size() == 1, "editor drawer opens")
		await _tap(CANCEL if color else KEY_ESCAPE)
		if app.is_blocked():
			await _tap(CANCEL if color else KEY_ESCAPE)
		t.check(not app.is_blocked() and app.screen == s and root.gui_get_focus_owner() == s._section, "drawer returns to category")
	seed(220)
	s._randomize()
	s._rename("Nav QA")
	var draft: Dictionary = s._draft.duplicate(true)
	await _press(s._practice_btn, true)
	t.check(s._practice != null, "practice opens")
	await _tap(CANCEL, true)
	t.check(s._practice == null and root.gui_get_focus_owner() == s._practice_btn, "practice cancel restores focus")
	await _tap(KEY_ESCAPE)
	if not _prompt(true):
		return
	await _tap(CANCEL)
	t.check(not app.is_blocked() and s._draft == draft and root.gui_get_focus_owner() == s._practice_btn, "modal cancel retains draft and focus")
	await _press(s._return_btn, false)
	if not _prompt(true):
		return
	await _tap(JOY_BUTTON_A)
	t.check(not app.is_blocked() and s._draft == draft, "continue editing")
	await _tap(CANCEL)
	if not _prompt(true):
		return
	save._read_only = true
	await _press(_button(app._modals[0], "Save and Exit"), true)
	save._read_only = false
	if not _at(&"creator"):
		return
	t.check(s._draft == draft and s._has_changes() and Custom.slot(0).is_empty(), "commit failure preserves draft and rolls back")
	await _tap(KEY_ESCAPE)
	if not _prompt(true):
		return
	await _press(_button(app._modals[0], "Save and Exit"), false)
	if not _at(&"menu"):
		return
	save.load_profile()
	t.check(save.load_status == "ok" and Custom.slot(0) == draft, "saved original and randomized appearance reload from disk")
	await _press(app.screen._groups[2][1], true)
	if not _at(&"creator"):
		return
	t.check(not app.screen._selecting and app.screen._draft == draft, "existing fighter opens directly")
	app.screen._rename("")
	await _tap(CANCEL)
	if not _prompt(false):
		return
	await _press(_button(app._modals[0], "Discard Changes"), true)
	save.load_profile()
	t.check(app.current == &"menu" and Custom.slot(0) == draft, "invalid edits discarded, saved fighter intact")


func _story(pad: bool) -> void:
	await app.goto(&"story")
	await _press(_button(app.screen, "My Fighter"), pad)
	if not _at(&"creator"):
		return
	await _tap(CANCEL if pad else KEY_ESCAPE)
	if _at(&"story"):
		t.check(root.gui_get_focus_owner() == _button(app.screen, "My Fighter"), "story focus restored")


func _collection(pad: bool) -> void:
	await app.goto(&"collection")
	var s = app.screen
	s._pick(s._chars[-2].char_id)
	s._tabs.select(1)
	if pad:
		s._cycle_filter()
	else:
		s._scroll.scroll_vertical = 192
	await _settle()
	var prior := [s.char_id, s._filter_mode, s._tabs.current, s._scroll.scroll_vertical]
	await _press(s._creator, pad)
	if not _at(&"creator"):
		return
	await _tap(CANCEL if pad else KEY_ESCAPE)
	if _at(&"collection"):
		s = app.screen
		t.check(root.gui_get_focus_owner() == s._creator, "collection focus restored")
		var after := [s.char_id, s._filter_mode, s._tabs.current, s._scroll.scroll_vertical]
		t.check(prior == after, "collection %s -> %s" % [prior, after])


func _local(pad: bool) -> void:
	await app.goto(&"select", {"mode":"local"})
	await _tap(KEY_SPACE)
	await _tap(JOY_BUTTON_A)
	var s = app.screen
	t.check(s.players[0].device == "kb1" and s.players[1].device == "pad%d" % PAD, "two local devices joined")
	s._setup.apply({"stocks":5})
	var slot := int(pad)
	s._point(slot, s._roster.ids.find("custom:2"))
	s._point(1 - slot, 3)
	s._refresh()
	var before: Array = s.players.duplicate(true)
	await _tap(JOY_BUTTON_Y if pad else KEY_F)
	if not _at(&"creator"):
		return
	t.check(app.screen._index == 2 and app.screen._selecting, "requested empty slot")
	if pad:
		await _press(app.screen._cards[1], true)
		t.check(not app.screen._original() and not app.screen._selecting, "roster base")
		for i in app.screen._groups.size():
			app.screen._page(i)
			await _settle()
			t.check(app.screen._groups[i].is_visible_in_tree(), "roster category %d visible" % i)
			_at(&"creator")
	await _tap(CANCEL if pad else KEY_ESCAPE)
	if _at(&"select"):
		s = app.screen
		t.check(s.mode == "local" and s.players == before and s._setup.values().stocks == 5, "local devices, cursors and rules restored")


func _online(pad: bool) -> void:
	# Exercise the guest branch with no transport. Change the remote player
	# while the editor is open to catch restoration of a stale room snapshot.
	net.set_process(false)
	net.set_physics_process(false)
	net._slot = 1
	net.state = net.S.LOBBY
	net.lobby = {"settings":{"custom_fighters":true}, "players":[
		{"slot":0, "name":"Host", "char":"noel", "rarity":"standard", "ready":false},
		{"slot":1, "name":"Guest", "char":"noel", "rarity":"standard", "ready":false}]}
	await app.goto(&"select", {"mode":"online"})
	var s = app.screen
	s._point(1, s._roster.ids.find("custom:0"))
	s._refresh()
	await _tap(JOY_BUTTON_Y if pad else KEY_F)
	if _at(&"creator"):
		net.lobby.players[0].char = "kaden"
		await _tap(CANCEL if pad else KEY_ESCAPE)
		if _at(&"select"):
			s = app.screen
			t.check(s.mode == "online" and s.players[1].char == "custom:0" and s.players[0].char == "kaden", "online cursor restored with current peer")
			await _tap(JOY_BUTTON_Y if pad else KEY_F)
			if not pad and _at(&"creator"):
				await _press(_button(app.screen, "Return to Main Menu"), false)
				t.check(app.current == &"menu" and app._history.is_empty() and net.state == net.S.OFFLINE, "main menu leaves active room")
	net.state = net.S.OFFLINE
	net.lobby = {}
	net._slot = 0
	if pad and _at(&"creator"):
		await _tap(CANCEL)
		t.check(app.current == &"online" and app._history.is_empty(), "lost room returns to online without stale history")
	net.set_process(true)
	net.set_physics_process(true)


func _home() -> void:
	await app.goto(&"story")
	await _press(_button(app.screen, "My Fighter"), false)
	if not _at(&"creator"):
		return
	app.screen._rename("Discard")
	await _press(_button(app.screen, "Return to Main Menu"), true)
	if not _prompt(true):
		return
	await _press(_button(app._modals[0], "Discard Changes"), false)
	t.check(app.current == &"menu" and app._history.is_empty() and not app.is_blocked(), "explicit main menu clears story history")
