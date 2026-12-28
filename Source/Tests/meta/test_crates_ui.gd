extends SceneTree
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
var t := Harness.new()

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "temporary profile required")
		t.finish(self)
		return
	var settings := root.get_node("Settings")
	var save := root.get_node("Save")
	var old: Dictionary = save.profile.duplicate(true)
	save.profile["coins"] = 50000
	save.profile["first_crate_opened"] = true
	save.profile["pity"] = {"rare": 10, "epic": 25}
	save.profile["tokens"] = {"char_gold": 2, "rarity_gold": 2, "protection": 1, "discovery": 1, "swat": 1}
	# The screen needs the autoloads, so it is loaded now and not with this script.
	var screen: Variant = (load("res://UI/Screens/crates.gd") as GDScript).new()
	screen.size = Vector2(1920, 1080)
	root.add_child(screen)
	screen.enter({})
	await process_frame
	await process_frame
	t.check(screen._crate_buttons.size() == 7 and screen._quote["ok"], "all seven crate selections and initial quote build")
	for id: String in screen._crate_buttons:
		screen._select_crate(id)
		await process_frame
		t.check(str(screen._quote["crate"]["id"]) == id and screen._odds_box.get_child_count() >= 3, id + " renders its exact probability rows")
		screen._show_characters = true
		screen._draw_probability_rows()
		t.check(screen._odds_box.get_child_count() == (7 if id == "swat" else 11), id + " shows every eligible fighter")
		screen._show_characters = false
	screen._options = {"character_token": "char_gold", "character": "kyle", "rarity_token": "rarity_gold", "rarity": "transcendent"}
	screen._refresh()
	t.check(screen._quote["ok"] and screen._effects.text.contains("8x relative"), "combined token effects stay visible")
	for scale: float in [1.0, 1.5]:
		settings.call("set_value", "ui_text_scale", scale)
		screen._refresh()
		await process_frame
		await process_frame
		t.check(screen._idle_box.get_global_rect().end.x <= 1920.0 and screen._idle_box.get_global_rect().end.y <= 1080.0, "selection uses safe canvas bounds at text scale " + str(scale))
	settings.call("set_value", "ui_text_scale", 1.0)
	save.profile = old
	screen.queue_free()
	await process_frame
	t.finish(self)
