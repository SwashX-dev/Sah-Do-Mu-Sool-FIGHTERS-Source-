extends SceneTree
## Headless structure / preview isolation checks. Actual visual review belongs to the integration runner.
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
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
	t.check(screen.shop.categories().size() == 21 and screen._category.item_count == 21, "all categories including badges and nameplates are reachable")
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
	screen.call("_select_item", "wood_staff")
	var weapon: Dictionary = root.get_node("Content").loadout("noel", "standard", false, {"weapon":"wood_staff"}).weapon
	var duration := String.num(float(weapon.duration) / 60.0, 2)
	t.check(screen._preview.mode == "weapon" and screen._comparison.text.contains(duration + "s"), "weapon preview displays central durability with specialty and weapon mode")
	for row: Dictionary in screen.shop.items("weapon"):
		screen.call("_select_item", row.id)
		screen._preview.play_mode("weapon_attack")
		t.check(screen._preview._kit.weapon.id == row.id and not screen._preview._move.is_empty(), "compiled attack preview " + row.id)
		if row.id in ["short_bow", "longbow"]:
			var extra: Dictionary = screen._preview._move.extra
			t.check(extra.has("projectile") and extra.bow.draw < extra.bow.full and extra.bow.release == extra.projectile.at, "preview draws before releasing " + row.id)
			screen._preview._attack_age = float(extra.bow.release)
			screen._preview._sample_attack(0.0)
			t.check(screen._preview._arrow.visible, "arrow appears at release for " + row.id)
			await process_frame
		for step in 8:
			screen._preview._sample_attack(0.125)
	for category: Dictionary in screen.shop.categories():
		screen.call("_show_category", category.id)
		var mismatch := false
		for row: Dictionary in screen.shop.items(category.id, "noel"):
			if not screen.shop.eligible(category.id, row.id, "noel"):
				continue
			screen.call("_select_item", row.id)
			if row.has("mastery"):
				mismatch = mismatch or not screen._buy.disabled or not screen._buy.text.contains("Mastery")
			if category.id != "token":
				mismatch = mismatch or screen.shop.effective_id("noel", category.id, screen._preview.gear) != row.id
		t.check(not mismatch, "previews every eligible item and protects mastery rewards in " + category.id)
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
	screen.call("_select_item", "ceremonial_gold")
	var george := (root.get_node("Content").call("character_ids") as PackedStringArray).find("mastergeorge")
	screen.call("_change_character", george)
	t.check(screen._preview.fighter.rarity_id == "grandmaster" and screen._variants.item_count == 1 and screen._preview.gear.get("outfit") == "ceremonial_gold", "swapping fighters keeps an eligible preview and uses only Grandmaster on Master George")
	t.check(screen._item_buttons.has("mastery_mastergeorge") and not screen._item_buttons.has("mastery_noel"), "fighter-specific mastery rows switch with the fighter")
	t.check(save.get("profile") == before, "category, fighter, item and comparison browsing never changes profile")
	var draft := {"name":"Blue Jay", "base":"noel", "moveset":"kaden", "ultimate":"isaiah", "gear":{}, "stats":Custom.preset("Balanced Fighter")}
	save.profile.custom_fighters = {"active":0, "slots":[draft]}
	var custom_before: Dictionary = save.profile.duplicate(true)
	screen.call("enter", {"char":"custom:0", "category":"weapon"})
	t.check(screen._character.item_count == root.get_node("Content").call("character_ids").size() + 1 and screen._custom_slot == 0, "saved custom slots join the fitting room")
	t.check(screen._preview.fighter.char_id == "noel" and screen._preview.fighter.ultimate_id == "isaiah" and screen._preview.fighter.weapon.loadout_id() == "dual_swords", "custom art, ultimate and weapon donor stay independent")
	screen.call("_select_item", "longbow")
	t.check(screen._preview._kit.weapon.id == "longbow" and screen._preview._move.extra.has("projectile"), "custom bow preview draws and shoots with compiled data")
	screen.call("_show_category", "accessory")
	screen.call("_select_item", "glasses")
	t.check(screen._preview.gear.accessory == "glasses" and save.profile == custom_before, "trying an accessory leaves the creation untouched")
	save.profile = before
	screen.call("leave")
	t.check(not screen._preview.fighter.is_processing(), "leaving shop stops preview work")
	screen.free()
	t.finish(self)
