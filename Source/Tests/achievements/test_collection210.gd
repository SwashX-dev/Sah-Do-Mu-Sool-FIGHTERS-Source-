extends SceneTree

const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const T := preload("res://UI/theme/ui_theme.gd")

var t := Harness.new()
var save: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "Temporary data required")
		t.finish(self)
		return
	save = root.get_node("Save")
	save.profile.stats.chars = {"kyle": {"wins": 50}}
	Achievements.sync()
	var shop := Shop.new()
	t.check(shop.equip("noel", "outfit", "holy_vanguard").ok, "The earned uniform can be equipped on a different fighter")
	for scale: float in [1.0, 1.5, 0.8]:
		root.get_node("Settings").set_value("ui_text_scale", scale)
		await _collection(scale)
		await _board(scale)
	Files.cleanup()
	t.finish(self)


func _collection(scale: float) -> void:
	var screen: Control = load("res://UI/Screens/achievements.tscn").instantiate()
	if not screen.has_method("enter"):
		t.check(false, "The collection loads")
		screen.free()
		return
	var profile: Dictionary = save.profile.duplicate(true)
	root.add_child(screen)
	var target := "coop" if scale == 1.0 else ("chapter_7" if scale > 1.0 else "wave_200")
	screen.enter({"id": target})
	await process_frame
	await process_frame
	t.check(screen._rows.size() == 33 and screen.first_focus().name == StringName("Goal_" + target),
		"Opens on " + target + " at " + str(scale))
	if target != "coop":
		var source := "CHAPTER 7" if target == "chapter_7" else "WAVE 200"
		t.check(source in screen.first_focus().accessibility_name, "Milestone source is readable for " + target)
	var fits := true
	var previews := 0
	var equipped := false
	var dates := false
	for i in screen._rows.size():
		var row: Dictionary = screen._rows[i]
		screen._entries[i].grab_focus()
		await process_frame
		await process_frame
		fits = fits and screen._selected == i and screen._goal.text == row.description
		fits = fits and screen._open.get_global_rect().end.y <= screen.size.y - T.MARGIN_BOTTOM
		fits = fits and screen._open.get_global_rect().end.x <= screen.size.x - T.MARGIN_X + 2
		fits = fits and screen._preview.size.y >= 295 and screen._preview.get_global_rect().end.x <= screen._open.global_position.x
		if row.id == "holy_vanguard":
			equipped = row.equipped == ["outfit:holy_vanguard"] and "EQUIPPED" in screen._rewards[0].accessibility_name
			dates = row.date in screen._date.text and row.date.length() == 10
		for j in row.items.size():
			var key: String = row.items[j]
			var entry: Button = screen._rewards[j]
			entry.grab_focus()
			await process_frame
			if entry.visible and screen._preview.gear.get(key.get_slice(":", 0)) == key.get_slice(":", 1):
				previews += 1
			else:
				print("Preview missing ", key)
			fits = fits and entry.get_node(entry.focus_neighbor_left) == screen._entries[i]
	t.check(previews == 53, "All reward previews use the selected shop gear at %s (%d)" % [scale, previews])
	t.check(fits, "No overflow and focus moves between both lists at " + str(scale))
	t.check(dates and equipped, "Collection shows equipped reward and completion date")
	t.check(save.profile == profile, "Browsing every reward does not grant or equip anything")
	screen.queue_free()
	await process_frame


func _board(scale: float) -> void:
	var board: Control = load("res://UI/Screens/boss.tscn").instantiate()
	root.add_child(board)
	board.enter({"mode": "duel"})
	await process_frame
	await process_frame
	t.check("50,000" in board._record.text, "Solo board gives the full first-win payout")
	board._select(3)
	await process_frame
	await process_frame
	t.check("25,000" in board._record.text, "Co-op board shows an independent payout")
	var fits: bool = board._record.get_global_rect().end.y <= board._art.get_global_rect().end.y + 2
	fits = fits and board._rewards.get_global_rect().end.x <= board.size.x - T.MARGIN_X + 2
	t.check(fits, "Challenge rewards fit the panel and header at " + str(scale))
	board.queue_free()
	await process_frame
