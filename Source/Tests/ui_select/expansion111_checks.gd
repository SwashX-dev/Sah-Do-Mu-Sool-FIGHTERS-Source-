extends RefCounted
## The checks of test_expansion111.gd.
const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Harness = preload("res://Tests/meta/harness.gd")
const Selection = preload("res://UI/Screens/select.gd")
const Collection = preload("res://UI/Screens/collection.gd")
const Stats = preload("res://UI/Screens/stats.gd")
const Picker = preload("res://UI/Screens/select_variants.gd")
const Frame = preload("res://UI/widgets/rarity_frame.gd")

var t := Harness.new()
var tree: SceneTree
var root: Window:
	get:
		return tree.root
var save: Node
var settings: Node


func settle() -> void:
	await tree.process_frame
	await tree.process_frame


func open(script: GDScript, args: Dictionary) -> Control:
	var screen: Control = script.new()
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.call("enter", args)
	await settle()
	return screen


func close(screen: Control) -> void:
	screen.call("leave")
	screen.queue_free()
	await settle()


func run() -> void:
	await tree.process_frame
	t.check(ProjectSettings.globalize_path("user://").contains("SDMS_QA_111_"), "test profile is isolated")
	if t.failed > 0:
		t.finish(tree)
		return
	root.size = Vector2i(1920, 1080)
	save = root.get_node("Save")
	settings = root.get_node("Settings")
	settings.call("set_value", "reduce_motion", true)
	var content := root.get_node("Content")
	var ids: PackedStringArray = content.call("character_ids")
	t.check(ids.size() == 15, "all fifteen fighter definitions are installed")
	t.check((content.call("arena_ids") as PackedStringArray).size() == 22, "all 22 arenas installed")
	t.check(Rarity.ids().size() == 19 and Rarity.tier("transcendent") == 18, "nineteen ordinary rarity ranks, Transcendent on top")
	for id in Rarity.ids():
		t.check(Rarity.info(id).get("multiplier", 0.0) > 0 and Rarity.color(id).a == 1.0, "rarity metadata and colour: " + id)
	t.check(Rarity.color("celestial", 0.0) != Rarity.color("celestial", 0.8) and Rarity.color("transcendent", 0.0) != Rarity.color("transcendent", 0.8), "new highest rarities have animated palettes")
	var profile: Dictionary = save.get("profile")
	profile["inventory"] = {"noel": ["standard"], "jonathan": Array(Rarity.ids()), "nolan": ["standard"], "mason": ["standard"]}
	profile["equipped"] = {"char": "jonathan", "rarity": "celestial"}
	profile["favorites"] = {"jonathan:transcendent": true, "mason:standard": true}
	profile["gear"] = {"jonathan": {"outfit": "tank", "weapon": "batons", "skin": "emerald"}}
	profile["owned_items"] = {"outfit:tank": true, "weapon:batons": true, "skin:emerald": true}
	t.check(save.call("commit"), "fixture profile saves in isolated directory")
	t.check(Kit.roster_ids()[0] in ["jonathan", "mason"] and Kit.preferred_rarity("jonathan") == "celestial", "favorites sort first and owned equipped variant is preserved")
	var picker := Picker.new()
	root.add_child(picker)
	picker.size = Vector2(292, 74)
	picker.show_variants(PackedStringArray(["transcendent", "standard", "shattered"]), "standard")
	t.check(picker.step(1) == "transcendent" and picker.step(-1) == "shattered", "rarity navigation sorts owned variants and skips missing ones")
	var spots_ok := true
	for i in 19:
		var p: Vector2 = picker.call("_spot", i)
		spots_ok = spots_ok and p.x > 20 and p.x < picker.size.x - 20 and p.y > 34 and p.y < picker.size.y - 4
		spots_ok = spots_ok and picker.call("spot_at", p) == i and picker.call("_pitch") >= 20.0
	t.check(spots_ok, "all nineteen rarity hit targets are separate, wide enough and within the picker")
	picker.queue_free()
	await selection_checks(ids)
	await collection_checks(ids)
	await stats_checks(ids)
	t.finish(tree)


func selection_checks(ids: PackedStringArray) -> void:
	var s := await open(Selection, {"mode": "solo", "difficulty": "hard"})
	var roster: Control = s.get("_roster")
	t.check(roster.get("ids").size() == 21, "roster includes fifteen fighters, Random and five creator slots")
	for id in ids:
		var index: int = (roster.get("ids") as PackedStringArray).find(id)
		var tile: Rect2 = roster.call("rect_of", index)
		t.check(roster.call("index_at", tile.get_center()) == index and Rect2(Vector2.ZERO, roster.size).encloses(tile), "reachable roster tile: " + id)
		s.call("_point", 0, index)
		s.call("_refresh")
		var side: Control = s.get("_sides")[0]
		t.check(side.get("stars").get("rows").size() == 11, "complete stat sheet: " + id)
		var effect: Label = side.get("_effect")
		t.check(effect.position.y + effect.size.y <= side.size.y + 2.0, "ultimate description fits: " + id)
	var mine: int = (s.get("_ids") as PackedStringArray).find("jonathan")
	s.call("_point", 0, mine)
	s.call("_point", 1, mine)
	s.call("_refresh")
	var config: Dictionary = s.call("build_config")
	t.check(config["players"][0]["gear"].get("outfit") == "tank" and config["players"][1]["gear"].is_empty(), "solo carries human gear and keeps CPU defaults")
	config["players"][0]["gear"]["outfit"] = "white"
	t.check(Kit.gear_for("jonathan").get("outfit") == "tank", "match gear is copied, never mutates saved gear")
	var setup: Control = s.get("_setup")
	t.check(setup.get("_rows")[0] == "weapons", "weapons for all is the first rules control")
	setup.call("command", "right")
	config = s.call("build_config")
	t.check(not config["weapons"] and config["ultimates"] and config["bonuses"], "one action disables weapons with other gameplay defaults retained")
	setup.call("apply", {"balanced": true, "bonuses": false, "ultimates": false})
	config = s.call("build_config")
	t.check(config["balanced"] and not config["bonuses"] and not config["ultimates"], "rules propagate separately to the match config")
	var seen := {}
	for page in setup.call("page_count"):
		for i in (setup.get("_arenas") as PackedStringArray).size():
			var rect: Rect2 = setup.call("_arena_rect", i)
			if rect.has_area():
				seen[setup.get("_arenas")[i]] = true
				t.check(rect.size.x > 100 and Rect2(Vector2.ZERO, setup.size).encloses(rect), "arena card has positive readable bounds")
		setup.call("command", "page_next")
	var installed: PackedStringArray = root.get_node("Content").call("arena_ids")
	t.check(seen.size() == installed.size() + 1 and seen.has("random") and Array(installed).all(func(id: String) -> bool: return seen.has(id)), "all installed maps and Random are reachable by paging")
	setup.call("apply", {"arena": "random"})
	t.check((root.get_node("Content").call("arena_ids") as PackedStringArray).has(s.call("build_config")["arena"]), "Random resolves before starting a match")
	await close(s)
	s = await open(Selection, {"mode": "local"})
	s.call("_join", "kb1")
	s.call("_join", "pad3")
	mine = (s.get("_ids") as PackedStringArray).find("jonathan")
	s.call("_point", 0, mine)
	s.call("_point", 1, mine)
	config = s.call("build_config")
	t.check(config["players"][0]["gear"] == config["players"][1]["gear"] and config["players"][1]["local_slot"] == 1, "both local humans retain equipped gear and independent slots")
	s.get("_setup").call("command", "left")
	t.check(not s.call("build_config")["weapons"], "local mode also disables weapons in one action")
	await close(s)


func collection_checks(ids: PackedStringArray) -> void:
	for scale: float in [1.0, 1.5]:
		settings.call("set_value", "ui_text_scale", scale)
		var s := await open(Collection, {"char": "jonathan"})
		t.check(s.get("_variants").size() == 19 and s.get("_chars").size() == 15, "collection includes all fighters and rarities at scale %.1f" % scale)
		var seen := {}
		for page in s.call("page_count"):
			for tile: Control in s.get("_variants"):
				if tile.visible:
					seen[tile.get("rarity")] = true
					t.check(tile.size.x >= 140 and Rect2(Vector2.ZERO, s.size).encloses(tile.get_rect()), "rarity card stays readable and on screen")
			s.call("_turn_page", 1)
			await settle()
			t.check(root.gui_get_focus_owner().is_visible_in_tree(), "paging always leaves focus on a visible control")
		t.check(seen.size() == 19, "paging reaches all nineteen rarity cards")
		s.call("_pick_variant", "transcendent")
		s.call("_on_equip")
		t.check(save.call("equipped").get("rarity") == "transcendent", "owned highest rarity can be equipped")
		s.call("_toggle_favorite")
		t.check(not Kit.is_favorite("jonathan", "transcendent"), "favorite toggle persists removal")
		s.call("_toggle_favorite")
		t.check(Kit.is_favorite("jonathan", "transcendent"), "favorite toggle persists addition")
		for id in ids:
			s.call("_pick", id)
			t.check(s.get("_stars").call("row_count") == (12 if id == "gavin" else 11), "collection stat count: " + id)
		s.call("_pick", "jonathan")
		s.get("_tabs").call("select", 3)
		await settle()
		t.check(s.get("_gear_scroll").visible and s.get("_gear").get("weapon") == "batons", "gear tab uses the saved character loadout")
		for tab in 4:
			s.get("_tabs").call("select", tab)
			await settle()
			t.check(s.get("_tabs").size.x <= s.size.x - s.get("_tabs").position.x, "tab strip fits at text scale %.1f" % scale)
		s.call("_cycle_filter")
		s.call("_cycle_filter")
		var filtered := true
		for card: Control in s.get("_chars"):
			filtered = filtered and (not card.visible or card.get("favorite"))
		t.check(filtered, "favorites filter hides non-favorite fighters")
		await close(s)
	settings.call("set_value", "ui_text_scale", 1.0)


func stats_checks(ids: PackedStringArray) -> void:
	var before: Dictionary = save.call("stats")
	var s := await open(Stats, {})
	var labels: PackedStringArray = []
	for label: Label in s.find_children("*", "Label", true, false):
		labels.append(label.text)
	for id in ids:
		t.check(labels.has(Kit.char_name(id)), "statistics includes unplayed fighter: " + id)
	for label in ["Damage received", "Damage avoided", "Successful combos", "Ultimates used", "Weapons collected"]:
		t.check(labels.has(label), "statistics exposes " + label)
	t.check(before == save.call("stats"), "browsing statistics never changes counters")
	await close(s)
