extends SceneTree
## Touch events pass through the same input dispatcher as Android. Run with
## -s and --headless only. Actual platform IME and lifecycle still require a device.
const T = preload("res://UI/theme/ui_theme.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
var t := preload("res://Tests/meta/harness.gd").new()
var app
var nav


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if DisplayServer.get_name() != "headless" or not Files.is_temporary():
		quit(2)
		return
	create_timer(100).timeout.connect(func() -> void:
		print("FAIL Android navigation timeout")
		quit(1))
	T.mobile = true
	root.size = Vector2i(1920, 1080)
	app = root.get_node("App")
	nav = app._mobile
	if nav == null:
		nav = load("res://UI/mobile/navigation.gd").new()
		app.add_child(nav)
		app._mobile = nav
	# Initialize shared menu resources without the boot screen's live updater.
	await app.goto(&"menu")
	await _settle()
	await app.goto(&"title")
	await _settle()
	nav.go_back()
	await _settle()
	t.check(not app._modals.is_empty(), "Back on title requests exit confirmation")
	nav.go_back()
	await _settle()
	t.check(app.current == &"title" and app._modals.is_empty(), "Back cancels exit")
	await _point(Vector2(960, 540))
	if not app._modals.is_empty():
		var first = app._modals.back()
		await _tap(first._field)
		t.check(first._field.has_focus(), "first-run username field accepts touch")
		nav._open_keyboard(first._field)
		await _settle()
		var keys = app._modals.back()
		await _tap(keys._keys[12])
		await _tap(keys._keys[13])
		await _tap(keys.content.get_child(-1).get_child(-1))
		t.check(first._field.text == "Er", "capitalized name returned to dialog")
		await _tap(first.buttons.get_child(0))
	t.check(app.current == &"menu", "tap to begin")
	var cutout := Rect2(110, 0, 2050, 1040)
	t.check(nav.design_rect(Vector2(2160, 1080), Vector2(2160, 1080), cutout) == cutout, "cutout coordinates")
	t.check(nav.design_rect(Vector2(2160, 1080), Vector2(1440, 720), Rect2(80, 0, 1360, 700)) == Rect2(120, 0, 2040, 1050), "cutout converted from pixels")
	nav._insets = Rect2(92, 0, 1828, 1050)
	nav.fit(app.screen)
	await _settle()
	var menu = app.screen
	var list = menu._panels[0]
	var category_center: Vector2 = menu._categories[2].get_global_rect().get_center()
	_finger(category_center, true)
	_finger(category_center, false, true)
	await _settle()
	t.check(menu._panels[0].visible, "canceled category press cannot change pages")
	await _swipe(category_center, category_center + Vector2(65, 0))
	t.check(menu._panels[0].visible, "swipe across a category is not a tap")
	_finger(category_center, true)
	nav._resize()
	_finger(category_center, false)
	await _settle()
	t.check(menu._panels[0].visible, "resize cancels the pending menu tap")
	nav._insets = Rect2(92, 0, 1828, 1050)
	nav.fit(menu)
	await _settle()
	var origin: Vector2 = list.get_global_rect().get_center()
	await _swipe(origin, origin - Vector2(0, 280))
	t.check(app.current == &"menu" and list.scroll_vertical > 200, "drag scrolls destinations without opening a match")
	if app.current == &"menu":
		await _tap(menu._categories[2])
		t.check(menu._panels[2].visible, "Fighters category")
		await _tap(menu._groups[2][2])
		t.check(app.current == &"creator", "creator from touch menu")
	if app.current == &"creator":
		await _tap(app.screen._cards[0])
		t.check(not app.screen._selecting, "choose Custom Base")
		await _tap(app.screen._section, Vector2(0.93, 0.5))
		t.check(app.screen._section.index == 1, "select next appearance category")
		await _tap(app.screen.prompts.get_child(1))
		t.check(app.screen._field.is_visible_in_tree() and not app.screen._section.is_visible_in_tree(), "name and stats worksheet")
		await _tap(app.screen.prompts.get_child(0))
		t.check(app.screen._section.index == 1, "worksheet changes preserve preview")
		await _tap(app.screen._return_btn)
		t.check(app.current == &"menu", "leave editor")
	await app.goto(&"online", {"pane":"join"})
	await _settle()
	await _tap(app.screen._list.get_child(0))
	t.check(app.screen._pane == 0, "select Create without immediately opening a room")
	await _tap(app.screen._list.get_child(2))
	t.check(app.screen._pane == 2, "private rules pane")
	await _tap(app.screen._list.get_child(1))
	t.check(app.screen._pane == 1, "join pane")
	var code = app.screen._code
	await _tap(code._mobile_edit)
	t.check(code._mobile_edit.has_focus(), "tapping digits opens a native text control")
	nav._open_keyboard(code._mobile_edit)
	await _settle()
	var keyboard = app._modals.back()
	for key in [12, 2, 26, 30, 3, 3]:
		await _tap(keyboard._keys[key])
	t.check(keyboard.draft.text == "E3JZ44", "type uppercase code with the in-game keyboard")
	await _tap(keyboard.content.get_child(-1).get_child(-1))
	t.check(app._modals.is_empty() and code.code() == "E3JZ44" and not app.screen._join_btn.disabled, "Done fills the room code without automatically joining")
	nav._open_keyboard(code._mobile_edit)
	await _settle()
	keyboard = app._modals.back()
	await _tap(keyboard.content.get_child(-1).get_child(3))
	t.check(keyboard.draft.text.is_empty(), "clear draft before entering a different code")
	nav.go_back()
	await _settle()
	t.check(app._modals.is_empty() and code.code() == "E3JZ44", "Back discards keyboard draft")
	code._mobile_edit.text_changed.emit("e3-jz44")
	t.check(code.code() == "E3JZ44" and not app.screen._join_btn.disabled, "normalize paste and enable Join")
	code._mobile_edit.text_changed.emit("")
	t.check(code.code().is_empty() and app.screen._join_btn.disabled, "clear pasted room code")
	nav.go_back()
	await _settle()
	t.check(app.current == &"menu", "system Back returns to menu")
	await app.goto(&"select", {"mode":"solo"})
	await _settle()
	var roster = app.screen._roster
	var index: int = roster.ids.find("noel")
	await _point(roster.get_global_transform_with_canvas() * roster.rect_of(index).get_center())
	t.check(app.screen.players[0].char == "noel" and app.screen.players[0].state == 3, "select starter")
	await _tap(app.screen._prompts.get_child(0))
	t.check(app.screen.players[1].state == 3, "touch Ready")
	await create_timer(0.90).timeout
	var rules = app.screen._setup
	t.check(rules.is_visible_in_tree(), "open arena and rules")
	for i in rules._rows.size():
		var rect: Rect2 = rules._row_rect(i)
		t.check(rect.size.y >= 70 and Rect2(Vector2.ZERO, rules.size).encloses(rect), "touch size for " + rules._rows[i])
		for j in i:
			t.check(not rules._row_rect(j).intersects(rect), "space between rule buttons")
	var page: int = rules._page
	await _point(rules.get_global_transform_with_canvas() * rules._page_rect(true).get_center())
	t.check(rules._page == (page + 1) % rules.page_count(), "page through arena thumbnails")
	var weapons: bool = rules.values().weapons
	await _point(rules.get_global_transform_with_canvas() * rules._row_rect(rules._rows.find("weapons")).get_center())
	t.check(rules.values().weapons != weapons, "toggle weapons")
	nav.go_back()
	await _settle()
	t.check(app.current == &"select" and app.screen.step == 0, "Back returns to fighter selection")
	await app.goto(&"select", {"mode":"local"})
	await _settle()
	await _tap(app.screen._prompts.get_child(0))
	t.check(app.screen.players[0].device == "kb1" and app.screen.players[1].state == 0, "join locally with a touch seat")
	await app.goto(&"shop")
	await _settle()
	await _tap(app.screen._character)
	t.check(not app._modals.is_empty(), "touch opens shop selector")
	if not app._modals.is_empty():
		var modal: Control = app._modals[-1]
		var choices: VBoxContainer = modal.content.get_child(0).get_child(0)
		await _tap(choices.get_child(1))
		t.check(app._modals.is_empty() and app.screen._character.selected == 1, "touch applies preview fighter")
	for id: String in ["menu", "shop", "collection", "story", "friends", "settings", "online", "creator", "crates", "select", "endless", "boss", "coop", "daily", "profile", "training", "battle", "gifts", "patch_notes"]:
		await app.goto(id)
		await _settle()
		t.check(app.current == StringName(id), "opens " + id)
		for item: Control in app.screen.find_children("*", "Control", true, false):
			if not item.is_visible_in_tree() or not (item is BaseButton or item is LineEdit):
				continue
			var parent := item.get_parent()
			while parent and not parent is ScrollContainer and parent != app.screen:
				parent = parent.get_parent()
			if parent is ScrollContainer:
				continue
			var bounds := item.get_global_rect()
			t.check(nav._insets.grow(2).encloses(bounds), "%s %s %s inside cutout" % [id, item.name, bounds])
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


func _tap(button: Control, fraction := Vector2(0.5, 0.5)) -> void:
	await _point(button.get_global_transform_with_canvas() * (button.size * fraction))


func _point(p: Vector2) -> void:
	_finger(p, true)
	await process_frame
	_finger(p, false)
	await _settle()


func _finger(p: Vector2, down: bool, canceled := false) -> void:
	var ev := InputEventScreenTouch.new()
	ev.pressed = down
	ev.canceled = canceled
	ev.position = p
	root.push_input(ev, true)


func _swipe(a: Vector2, b: Vector2) -> void:
	_finger(a, true)
	var ev := InputEventScreenDrag.new()
	ev.position = b
	ev.relative = b - a
	root.push_input(ev, true)
	_finger(b, false)
	await _settle()
