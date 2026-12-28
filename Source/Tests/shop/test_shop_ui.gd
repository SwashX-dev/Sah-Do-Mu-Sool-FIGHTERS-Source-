extends SceneTree
## Headless structure / preview isolation checks. Actual visual review belongs to the integration runner.
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
var t := Harness.new()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	create_timer(45).timeout.connect(func() -> void:
		print("FAIL shop UI test timed out")
		quit(1))
	t.check(Files.is_temporary() and "SDMS_QA_111_" in str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")), "UI test uses isolated QA profile")
	if t.failed > 0:
		t.finish(self)
		return
	var save := root.get_node("Save")
	var before: Dictionary = save.get("profile").duplicate(true)
	var screen_script: GDScript = load("res://UI/Screens/shop.gd")
	t.check(screen_script != null and screen_script.can_instantiate(), "shop and its preview scripts compile with autoloads")
	if screen_script == null or not screen_script.can_instantiate():
		t.finish(self)
		return
	var screen: Control = screen_script.new()
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	screen.call("enter", {"char":"noel"})
	await process_frame
	await process_frame
	t.check(screen.shop.categories().size() == 10 and screen._category.item_count == 10, "all ten categories are reachable")
	t.check(screen._character.item_count == root.get_node("Content").call("character_ids").size(), "all installed fighters can be previewed")
	t.check(screen._rail_scroll.visible and not screen._category.visible, "wide screen shows category rail")
	t.check(screen._preview.fighter.char_id == "noel" and screen._preview.fighter.rarity_id == "standard", "preview uses shared fighter and rarity rendering")
	screen.call("_select_item", "tank")
	t.check(screen._preview.gear.get("outfit") == "tank" and screen._comparison.text.contains("+0%") and screen._comparison.text.contains("+2%"), "unowned outfit previews with exact before/after bonus")
	screen._compare.button_pressed = true
	screen.call("_toggle_compare")
	t.check(screen._preview.current and screen._preview.gear.is_empty(), "current comparison shows saved defaults without a purchase")
	screen.call("_show_category", "token")
	t.check(screen._item_buttons.size() == 9 and screen._animation.disabled and not screen._default.visible, "token catalog has all consumables and no equip controls")
	screen.call("_show_category", "weapon")
	t.check(screen._preview.mode == "weapon" and screen._comparison.text.contains("54s"), "weapon preview displays central durability and weapon mode")
	screen.call("_show_category", "outfit")
	screen.call("_select_item", "quarter_zip")
	t.check(screen._buy.disabled and screen._availability.text.contains("exclusive"), "Kyle-exclusive default is clearly unavailable on Noel")
	for viewport: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]:
		screen.size = viewport
		screen.call("_layout")
		await process_frame
		await process_frame
		var buy: Control = screen._buy
		var rect := buy.get_global_rect()
		t.check(rect.end.x <= viewport.x and rect.end.y <= viewport.y and rect.position.x >= 0 and rect.position.y >= 0, "purchase control fits %dx%d" % [int(viewport.x), int(viewport.y)])
		t.check(screen._list_scroll.follow_focus and screen._detail_scroll.follow_focus, "controller focus scrolls catalog and details at %dpx" % int(viewport.x))
	screen.size = Vector2(1280, 720)
	screen.call("_layout")
	t.check(not screen._rail_scroll.visible and screen._category.visible, "compact viewport swaps rail for category selector")
	t.check(save.get("profile") == before, "category, fighter, item and comparison browsing never changes profile")
	screen.call("leave")
	t.check(not screen._preview.fighter.is_processing(), "leaving shop stops preview work")
	screen.free()
	t.finish(self)
