extends SceneTree
## Integration checks for the fitting room, Collection, selection and arena paging.

const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
var t := Harness.new()
var ids: PackedStringArray
var screen: Control


func _initialize() -> void:
	run.call_deferred()


func open_screen(id: String, args: Dictionary) -> void:
	if screen != null:
		screen.call("leave")
		screen.free()
	screen = load("res://UI/Screens/%s.tscn" % id).instantiate()
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.call("enter", args)
	await process_frame
	await process_frame


func run() -> void:
	await process_frame
	create_timer(90).timeout.connect(func() -> void:
		print("FAIL gear preview test timed out")
		quit(1))
	t.check(Files.is_temporary() and ProjectSettings.globalize_path("user://").contains("SDMS_QA_111_"), "isolated QA profile")
	if t.failed > 0:
		t.finish(self)
		return
	var content := root.get_node("Content")
	var save := root.get_node("Save")
	root.size = Vector2i(1920, 1080)
	ids = content.call("character_ids")
	t.check(ids.size() == 15, "all fifteen fighters installed")
	root.get_node("Settings").call("set_value", "reduce_motion", true)
	var profile: Dictionary = save.get("profile")
	for id in ids:
		if id == "mastergeorge":
			save.call("grant", id, "grandmaster")
		else:
			save.call("grant", id, "standard")
			save.call("grant", id, "uncommon")
		profile.gear[id] = {"outfit":"tank", "weapon":"batons", "skin":"emerald", "effect":"lotus", "victory":"bow", "animation":"defensive", "style":"kick", "attribute":"guard", "banner":"dragon"}
		for key: String in profile.gear[id]:
			profile.owned_items[key + ":" + str(profile.gear[id][key])] = true
	profile.equipped = {"char":"isaiah", "rarity":"uncommon"}
	var before := profile.duplicate(true)
	await open_screen("shop", {})
	var preview: Control = screen._preview
	t.check(screen.selected.id == "tank" and preview.current and preview.fighter.rarity_id == "uncommon", "shop opens on equipped look and Green Isaiah")
	for key: String in profile.gear.isaiah:
		screen.call("_show_category", key)
		t.check(screen.selected.id == profile.gear.isaiah[key] and preview.current and preview.fighter.gear == profile.gear.isaiah, "starts on equipped " + key)
		t.check(screen._list.get_child(0).item_id == screen.selected.id and row_ids(screen._list) == sorted_ids(screen.shop.items(key, "isaiah")), "equipped row is first and never duplicated for " + key)
	screen.call("_show_category", "token")
	screen.call("_change_character", ids.find("kaden"))
	t.check(not preview.fighter.visible and not preview.fighter.is_processing(), "token browser suspends hidden fighter")
	screen.call("_show_category", "skin")
	t.check(preview.fighter.char_id == "kaden" and preview.fighter.gear.skin == "emerald", "leaving tokens refreshes the fighter and finish")
	preview.play_mode("run")
	t.check(preview.fighter._solo_weapon and preview.fighter.anim == "run", "running skin preview retains the pickup")
	screen.call("_show_category", "outfit")
	screen.call("_select_item", "quarter_zip")
	t.check(screen._buy.disabled and preview.gear.outfit == "tank", "exclusive jacket cannot replace Kaden's outfit")
	screen.call("_change_character", ids.find("kyle"))
	screen.call("_select_item", "classic")
	t.check(preview.fighter.gear.outfit == "classic", "Kyle can try on the traditional jacket")
	screen.call("_show_category", "effect")
	screen.call("_select_item", "frost")
	for id in ids:
		screen.call("_change_character", ids.find(id))
		t.check(preview.fighter.char_id == id and preview.fighter.gear.effect == "frost" and preview.fighter._solo_ultimate and preview.fighter.ultimate_id == id and preview.fighter._ult_stage > 0, "real cast and trial accent for " + id)
		screen._compare.button_pressed = true
		screen.call("_toggle_compare")
		t.check(preview.fighter.gear.effect == "lotus", "compare restores equipped accent for " + id)
		screen._compare.button_pressed = false
		screen.call("_toggle_compare")
	await open_screen("collection", {"char":"isaiah"})
	screen._tabs.select(3)
	screen.call("_preview_gear", "ultimate")
	screen.call("_pick_variant", "standard")
	t.check(screen._preview.equipment_mode == "ultimate" and screen._preview._view.rarity_id == "standard", "Gear keeps its preview mode across rarity changes")
	screen.call("_preview_gear", "weapon")
	var batons: Dictionary = (content.weapons.weapons as Array).filter(func(w: Dictionary) -> bool: return w.id == "batons")[0]
	for id in ids:
		screen.call("_pick", id)
		preview = screen._preview
		t.check(preview._view.char_id == id and preview._view.gear == profile.gear[id] and preview._view._solo_weapon, "gear tab renders actual pickup on " + id)
		# The seconds must be those of the real match, where a specialty makes the pickup last longer.
		var carried: Dictionary = content.call("loadout", id, "standard", false, profile.gear[id]).weapon
		var title: String = content.call("character", id).weapon if content.weapons.defaults.get(id, "") == "batons" else batons.name
		var seconds := roundi(float(carried.duration) / 60.0)
		t.check(carried.id == "batons" and seconds >= int(batons.duration_seconds) and screen._skill_titles.weapon.text == title and screen._skill_details.weapon.text.contains("Durability · %d s" % seconds) and screen._skill_details.weapon.text.contains("Emerald"), "weapon guide reflects equipped gear on " + id)
		preview.preview_equipment("ultimate", true)
		t.check(preview._view._solo_ultimate and preview._view.ultimate_id == id and preview._view._ult_stage > 0 and not preview._view.is_processing(), "collection holds a still of the ultimate with reduced motion for " + id)
		preview.preview_equipment("victory", true)
		t.check(preview._view.anim == "victory" and not preview._view._solo_ultimate and preview._view._ult_stage == 0 and preview._view.is_processing(), "cast stops cleanly for victory on " + id)
		preview.play_combo()
		t.check(not preview._view.weapon.visible and not preview._view._solo_weapon, "pickup hidden during unarmed combo on " + id)
	screen._tabs.select(0)
	await open_screen("select", {"mode":"solo"})
	for id in ids:
		screen.call("_point", 0, screen._ids.find(id))
		screen.call("_refresh")
		var side: Control = screen._sides[0]
		var config: Dictionary = screen.call("build_config")
		t.check(side.preview._view.gear == config.players[0].gear and config.players[0].gear == profile.gear[id] and config.players[1].gear.is_empty(), "selection matches player gear and CPU defaults for " + id)
		t.check(side._move.text.contains("Tank") and side._move.text.contains("Emerald"), "selection captions the look on " + id)
		side.preview.next_demo()
		side.preview.next_demo()
		t.check(side.preview._view._solo_weapon and side.preview._view.gear.skin == "emerald", "selection demos equipped weapon for " + id)
		side.preview.preview_equipment("ultimate", true)
		t.check(side.preview._view._solo_ultimate and side.preview._view.ultimate_id == id and side.preview._view._ult_stage > 0 and side.preview._view.scale.y <= side.preview.weapon_zoom_limit + 0.001, "selection shows the whole ultimate at a size that fits for " + id)
		t.check(side._sheet.z_index > side.preview._view._aura.z_index and side._sheet.z_index < side.preview._view._body.z_index, "ultimate effects stay behind the sheet for " + id)
	var arenas: PackedStringArray = content.call("arena_ids")
	t.check(arenas.size() == 40 and arenas.has("original") and arenas.has("crimson") and arenas.has("market") and arenas.has("observatory") and arenas.has("skyline"), "all 40 arena definitions loaded")
	var setup: Control = screen._setup
	for mode: String in ["solo", "training", "local", "online"]:
		setup.setup(mode, {})
		setup.apply({"arena": arenas[0]})
		check_arena_pages(setup, arenas, mode)
	t.check((content.call("arena_ids") as PackedStringArray) == arenas and not arenas.has("random"), "picker leaves content list untouched")
	t.check(save.get("profile") == before, "all previews leave profile untouched")
	screen.free()
	t.finish(self)


## Sorted, so a missing, foreign or repeated row shows up whatever the order is.
func row_ids(list: Node) -> Array:
	var out := list.get_children().map(func(row: Node) -> String: return str(row.get("item_id")))
	out.sort()
	return out


func sorted_ids(rows: Array) -> Array:
	var out := rows.map(func(row: Dictionary) -> String: return str(row.id))
	out.sort()
	return out


func check_arena_pages(setup: Control, arenas: PackedStringArray, mode: String) -> void:
	var seen: Array[String] = []
	var within := true
	for page in setup.page_count():
		for i in setup._arenas.size():
			var card: Rect2 = setup._arena_rect(i)
			if card.has_area():
				seen.append(setup._arenas[i])
				within = within and Rect2(Vector2.ZERO, setup.size).encloses(card) and card.size.x > 100
		setup.command("page_next")
	var expected := arenas.duplicate()
	if mode != "online":
		expected.append("random")
	t.check(PackedStringArray(seen) == expected and within and setup.values().arena == arenas[0], "%s pages reach %d arenas and wrap" % [mode, arenas.size()])
	t.check(setup.page_label().begins_with("%d arenas" % arenas.size()), "%s counts only real arenas" % mode)
	setup.apply({"arena": arenas[-1]})
	t.check(setup._arena_rect(arenas.size() - 1).has_area(), "%s reveals final arena when settings change" % mode)
