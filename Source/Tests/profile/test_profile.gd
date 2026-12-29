extends SceneTree

const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Story := preload("res://Scripts/story/story_progress.gd")
const Badge := preload("res://Scripts/meta/shop_badge.gd")
const T := preload("res://UI/theme/ui_theme.gd")
var t := Harness.new()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	create_timer(60).timeout.connect(func() -> void:
		print("FAIL profile timed out")
		quit(1))
	t.check(Files.is_temporary() and "SDMS_QA_111_" in str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")), "isolated profile test")
	if t.failed:
		t.finish(self)
		return
	var save := root.get_node("Save")
	var before: Dictionary = save.profile.duplicate(true)
	var capture: GDScript = load("res://Tests/profile/capture.gd")
	t.check(capture != null and capture.can_instantiate(), "render runner compiles")
	var host := Control.new()
	host.size = Vector2(1920, 1080)
	root.add_child(host)
	var scene: PackedScene = load("res://UI/Screens/profile.tscn")
	var screen := scene.instantiate()
	if not screen.has_method("enter"):
		screen.free()
		t.check(false, "profile compiles")
		t.finish(self)
		return
	screen.theme = T.theme()
	host.add_child(screen)
	screen.enter({})
	await _settle()
	t.check(not screen.model.public_stats() and not screen.model.card(true).has("stats"), "default view keeps statistics private")
	t.check(screen.model.card(false).stats.mastery == 1 and screen.model.pins().is_empty(), "new player has starter mastery and no pins")
	t.check(before == save.profile, "viewing the profile never awards items or changes the save")
	save.profile.username = "192.0.2.1"
	save.profile.equipped.char = "retired"
	t.check(screen.model.card(true).name == "Player" and screen.model.card(true).char == "noel", "public view filters contact names and unknown roster keys")
	save.profile = before.duplicate(true)
	screen._edit.pressed.emit()
	t.check(screen._editing and screen._picker.is_empty() and screen.handle_back(), "new player can exit empty picker")
	t.check(screen.first_focus().has_focus(), "back restores pin editor focus")
	_check_bounds(screen)
	screen.queue_free()
	await process_frame
	save.profile["username"] = "Player012345678"
	save.profile["minigames"] = {"wins": 3}
	save.profile["stats"].total.merge({"matches": 81, "wins": 72}, true)
	save.profile["stats"].chars = {"kyle":{"matches": 45}, "noel":{"matches": 36}}
	save.profile["achievements"] = {"unlocked":{"solo":1, "coop":2, "skybreaker":3, "legend_of_the_dojo":4}}
	save.profile["founders_claimed_at"] = 123
	save.profile["social"] = {"internal":"sensitive_field"}
	save.profile["showcase"] = {"pins":[null, "solo", "solo", "locked", "veteran", "coop", "skybreaker", "legend_of_the_dojo"], "public_stats":"true"}
	for group: String in ["og", "solo", "legend_of_the_dojo", "the_original_rival", "last_second", "developer",
			"chapter_7", "chapter_10", "chapter_12", "wave_200"]:
		t.check(Exclusive.grant(Exclusive.items_for(group)), "synthetic grant " + group)
	save.profile["gear"] = {"noel":{"outfit":"og", "badge":"og", "frame":"og", "title":"legend", "nameplate":"og", "banner":"rivalry", "icon":"broken_cane", "skin":"og"}}
	var settings := root.get_node("Settings")
	settings.set_value("ui_text_scale", 1.5)
	settings.set_value("reduce_motion", true)
	screen = scene.instantiate()
	screen.theme = T.theme()
	host.add_child(screen)
	screen.enter({})
	await _settle()
	_check_bounds(screen)
	var model: RefCounted = screen.model
	t.check(model.pins() == ["solo", "coop", "skybreaker"], "only three distinct earned pins survive malformed data")
	var card: Dictionary = model.card(true)
	t.check(not card.has("stats") and not JSON.stringify(card).contains("sensitive_field"), "malformed privacy fails closed")
	t.check(card.keys().size() == 8 and card.pins.size() == 3 and card.pins[0].size() == 2, "public allowlist excludes dates, wallet, inventory and identifiers")
	t.check(card.og and card.gear.size() == 8 and screen._card.fighter.gear == card.gear, "OG status and actual owned cosmetics on fighter")
	t.check(Badge.banner("rivalry").a > 0 and Badge.banner("original_player").a > 0, "fitting room recognizes the new banners")
	var sample := Control.new()
	root.add_child(sample)
	sample.draw.connect(_paint.bind(sample, card.gear))
	sample.queue_redraw()
	await _settle()
	sample.queue_free()
	t.check(not screen._card.is_processing() and not screen._card.fighter.is_processing(), "reduced motion freezes showcase")
	t.check(not model.toggle_pin("veteran") and not model.toggle_pin("legend_of_the_dojo"), "locked and fourth pins rejected")
	var dir: String = save.dir
	save.dir = ""
	var snapshot: Dictionary = save.profile.duplicate(true)
	t.check(not model.toggle_stats() and not model.toggle_pin("solo") and save.profile == snapshot, "failed privacy and pin commits restore snapshot")
	save.dir = dir
	screen._edit.pressed.emit()
	t.check(screen._picker.size() == 4, "only earned achievements in picker")
	await _settle()
	t.check(screen.first_focus().has_focus() and screen._picker.solo.has_focus(), "picker starts on the first earned achievement")
	screen._picker.solo.pressed.emit()
	screen._picker.legend_of_the_dojo.pressed.emit()
	t.check(model.pins() == ["coop", "skybreaker", "legend_of_the_dojo"], "picker removes and appends in chosen order")
	screen.handle_back()
	screen._preview.pressed.emit()
	await _settle()
	t.check(screen._public and not screen._card.data.has("stats") and not screen._links.visible, "public mode hides stats and account actions")
	_check_bounds(screen)
	screen.handle_back()
	screen._privacy.pressed.emit()
	save.load_profile()
	card = model.card(true)
	t.check(model.public_stats() and card.has("stats") and card.pins.size() == 3 and card.pins[0].name == "Brothers in Arms", "privacy and pins persist after reload")
	if card.has("stats"):
		t.check(card.stats.matches == 81 and card.stats.wins == 72 and card.stats.mini == 3 and card.stats.favorite == "Kyle", "match totals, favorite by plays and separate minigame wins")
		t.check(card.stats.trials == "Solo + Co-op" and card.stats.story == "0 / %d" % Story.missions().size(), "independent Grandmaster records and live campaign size")
	screen._preview.pressed.emit()
	await _settle()
	t.check(screen._card.data.has("stats") and screen.handle_back(), "public stats opt-in and return")
	screen._privacy.pressed.emit()
	t.check(not model.card(true).has("stats"), "revoking access hides statistics immediately")
	for id: String in ["heartbeat", "crimson", "legend", "developers_choice", "golden_legacy", "infinite_dojo"]:
		save.profile.gear.noel.frame = id
		save.profile.gear.noel.banner = "original_player"
		if id in ["golden_legacy", "infinite_dojo"]:
			settings.set_value("reduce_motion", id == "golden_legacy")
			save.profile.gear.noel.banner = "championship"
			save.profile.gear.noel.title = "representing_dojo"
		screen._card.show_card(model.card(false))
		await process_frame
		t.check(screen._card.data.gear.get("frame") == id, "equipped frame " + id)
		if id in ["golden_legacy", "infinite_dojo"]:
			t.check(screen._card.data.gear.get("banner") == "championship" and screen._card.data.labels.title == "Representing the Dojo"
				and screen._card.is_processing() == (id == "infinite_dojo"), "Banner, title and motion preference with " + id)
	screen.queue_free()
	await process_frame
	save.profile = before
	t.check(save.commit(), "test data restored")
	t.finish(self)


func _settle() -> void:
	for i in 5:
		await process_frame


func _paint(sample: Control, gear: Dictionary) -> void:
	for dimensions: Vector2 in [Vector2(60, 68), Vector2(540, 360)]:
		Badge.draw(sample, Rect2(Vector2.ZERO, dimensions), gear, T.font(&"display"))


func _check_bounds(screen: Node) -> void:
	var details: Rect2 = screen._details.get_global_rect()
	var stage: Rect2 = screen._card.get_global_rect()
	t.check(screen.size == Vector2(1920, 1080) and details.end.y <= screen.size.y - 104 and details.end.x <= screen.size.x - 110 and stage.end.x < details.position.x and stage.size.y > 500, "content fits safe area " + str(details))
	if screen._links.visible:
		t.check(screen._links.get_global_rect().end.x <= 1810, "header actions fit the canvas")
