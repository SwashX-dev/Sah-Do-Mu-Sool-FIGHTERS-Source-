extends SceneTree
## Exercise the actual shop controls against an isolated player file.
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
var t := Harness.new()
var screen: Control


func _initialize() -> void:
	run.call_deferred()


func _filter(key: String) -> void:
	var selector: OptionButton = screen._filter
	for i in selector.item_count:
		if selector.get_item_metadata(i) == key:
			selector.select(i)
			selector.item_selected.emit(i)
			return
	t.check(false, "Missing filter " + key)


func run() -> void:
	await process_frame
	create_timer(45).timeout.connect(func() -> void:
		print("FAIL shop 2.1 test timed out")
		quit(1))
	t.check(Files.is_temporary(), "isolated profile")
	var script: GDScript = load("res://UI/Screens/shop.gd")
	t.check(script != null and script.can_instantiate(), "shop UI compiles with autoloads")
	if t.failed:
		t.finish(self)
		return
	var save := root.get_node("Save")
	save.profile.favorites["noel:standard"] = true
	save.profile.coins = 999999
	var before: Dictionary = save.profile.duplicate(true)
	screen = script.new()
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	screen.enter({"char": "noel", "category": "badge", "item": "og"})
	t.check(screen.shop.errors.is_empty() and screen._item_buttons.has("og"), "catalog and new slots loaded")
	if t.failed:
		print(screen.shop.errors)
		screen.free()
		t.finish(self)
		return
	t.check(screen.selected.id == "og" and screen._preview.gear.badge == "og", "direct badge preview")
	await _check_layout()
	for group: String in Exclusive.GROUPS:
		for item: String in Exclusive.items_for(group):
			var category := item.get_slice(":", 0)
			var id := item.get_slice(":", 1)
			_filter(Exclusive.source(item))
			screen._show_category(category)
			screen._select_item(id)
			var correct := true
			for shown: String in screen._item_buttons:
				correct = correct and Exclusive.source(category + ":" + shown) == Exclusive.source(item)
			t.check(correct and screen._preview.gear.get(category) == id and screen._buy.disabled
				and screen._buy.text == "Locked" and screen._availability.text.contains(screen.selected.unlock),
				"source, unlock and read-only preview " + item)
			await process_frame
			screen._activate()
			screen._compare.button_pressed = true
			screen._toggle_compare()
			t.check(screen._preview.current and not screen._preview.gear.has(category), "compare " + item)
			await process_frame
	screen._show_category("outfit")
	_filter("owned")
	t.check(screen._item_buttons.has("classic") and not screen._item_buttons.has("og"), "owned includes default")
	_filter("unowned")
	t.check(not screen._item_buttons.has("classic") and screen._item_buttons.has("og"), "unowned excludes equipped")
	_filter("compatible")
	t.check(not screen._item_buttons.has("quarter_zip") and screen._item_buttons.has("og"), "compatibility excludes Kyle's uniform on Noel")
	var ids: PackedStringArray = root.get_node("Content").character_ids()
	screen._change_character(ids.find("kyle"))
	t.check(screen._item_buttons.has("quarter_zip"), "compatibility follows preview fighter")
	screen._change_character(ids.find("noel"))
	_filter("favorites")
	t.check(screen.selected.is_empty() and not screen._right.visible and screen._buy.disabled, "empty result clears stale actions")
	screen._show_category("token")
	t.check(not screen._filter.visible and not screen._favorite.visible and screen._item_buttons.size() == 9, "consumables stay separate")
	t.check(save.profile == before, "browsing, comparing and attempted locked purchases leave the save unchanged")
	await _check_favorites(save)
	await _check_equipment(save)
	screen.leave()
	screen.free()
	var settings := root.get_node("Settings")
	settings.set_value("ui_text_scale", 1.5)
	screen = script.new()
	root.add_child(screen)
	screen.enter({"char": "noel", "category": "outfit", "item": "grandmaster_slayer"})
	await _check_layout()
	screen.leave()
	screen.free()
	t.finish(self)


func _check_layout() -> void:
	var event: Button
	var redeem: Button
	for button: Button in screen.find_children("*", "Button", true, false):
		if button.text == "REDEEM CODE":
			redeem = button
		if button.tooltip_text == "OG Founders Event":
			event = button
	t.check(event != null and redeem != null, "event clock and code buttons in shop")
	if not event or not redeem:
		return
	var heading: HBoxContainer = event.get_parent()
	heading.get_child(-1).set_amount(999999999)
	for viewport: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]:
		screen.size = viewport
		screen._layout()
		await process_frame
		await process_frame
		var bounds := Rect2(Vector2.ZERO, viewport)
		for control: Control in [heading, event, redeem, screen._filter, screen._favorite, screen._buy]:
			t.check(bounds.encloses(control.get_global_rect()), "%s %s fits %s" % [control.name, control.get_global_rect(), viewport])
		t.check(screen._detail_scroll.get_global_rect().encloses(screen._favorite.get_global_rect()), "favorite fits preview controls")
		t.check(not event.get_global_rect().intersects(redeem.get_global_rect()), "header actions separated")


func _check_favorites(save: Node) -> void:
	_filter("all")
	for category: String in ["outfit", "badge", "skin", "victory", "frame", "title"]:
		screen._show_category(category, "og")
		screen._favorite.pressed.emit()
		await process_frame
		t.check(screen._item_buttons.og._favorite and not screen.shop.owns(category, "og"), "favorite without granting " + category)
	save.load_profile()
	_filter("favorites")
	t.check(screen._item_buttons.keys() == ["og"] and save.profile.favorites.has("noel:standard"), "favorites survive reload alongside fighter favorites")
	screen._favorite.grab_focus()
	screen._favorite.pressed.emit()
	await process_frame
	t.check(screen.selected.is_empty() and screen._filter.has_focus() and save.profile.favorites.has("cosmetic:badge:og"), "removal updates filter and restores focus, other categories preserved")
	screen._show_category("badge")
	var previous: Dictionary = save.profile.duplicate(true)
	var dir: String = save.dir
	save.dir = ""
	screen._favorite.pressed.emit()
	save.dir = dir
	t.check(save.profile == previous and screen._is_favorite("og"), "failed favorite write rolls back")


func _check_equipment(save: Node) -> void:
	var now := int(Time.get_unix_time_from_system())
	t.check(Exclusive.grant(Exclusive.items_for("og") + Exclusive.items_for("solo") + Exclusive.items_for("coop") + ["badge:founder_approved"]), "stage test rewards")
	save.profile.item_acquired["badge:og"] = now - 60
	save.profile.item_acquired["badge:grandmaster"] = now - 1
	save.profile.item_acquired["badge:brothers_in_arms"] = now - 8 * 86400
	save.profile.item_acquired["badge:founder_approved"] = now + 3600
	t.check(save.commit(), "save test rewards")
	await process_frame
	_filter("recent")
	t.check(screen._item_buttons.keys() == ["grandmaster", "og"], "recent matches owned, dated entries in descending order")
	_filter("event")
	var coins: int = save.profile.coins
	for category: String in ["outfit", "badge", "nameplate"]:
		screen._show_category(category)
		t.check(not screen._buy.disabled and screen._buy.text == "Equip for free", "earned item can equip " + category)
		screen._buy.pressed.emit()
		await process_frame
	var gear: Dictionary = screen.shop.gear_for("noel")
	t.check(gear.get("outfit") == "og" and gear.get("badge") == "og" and gear.get("nameplate") == "og" and save.profile.coins == coins, "independent free reward slots")
	screen._show_category("badge")
	screen._default.pressed.emit()
	await process_frame
	gear = screen.shop.gear_for("noel")
	t.check(not gear.has("badge") and gear.get("outfit") == "og" and gear.get("nameplate") == "og", "reset affects badge alone")
	var draft := {"name":"Blue Jay", "base":"noel", "moveset":"kaden", "ultimate":"isaiah", "gear":{"outfit":"og"}, "stats":Custom.preset("Balanced Fighter")}
	save.profile.custom_fighters = {"active":0, "slots":[draft]}
	screen.enter({"char":"custom:0", "category":"badge", "item":"og"})
	screen._buy.pressed.emit()
	await process_frame
	t.check(Custom.slot(0).gear.get("badge") == "og" and Custom.slot(0).gear.get("outfit") == "og" and screen.shop.gear_for("noel") == gear, "custom slot independent of roster")
	screen._show_category("outfit")
	_filter("unowned")
	t.check(screen.shop.purchase("outfit", "tank", screen.shop.new_transaction_id(), "noel").ok, "purchase fixture")
	await process_frame
	t.check(not screen._item_buttons.has("tank"), "purchase removes item from unowned list")
