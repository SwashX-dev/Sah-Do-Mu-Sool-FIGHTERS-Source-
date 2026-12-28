extends SceneTree
## The mastery screen and the results strip with the real autoloads: layout, focus, trying on, equipping and persistence.
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")

var t := Harness.new()
var screen: Control
var save: Node


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func() -> void:
		push_error("mastery UI test timed out")
		quit(1))
	run.call_deferred()


func settle(frames := 3) -> void:
	for i in frames:
		await process_frame


func run() -> void:
	await process_frame
	t.check(Files.is_temporary(), "tests use a throwaway directory")
	if not Files.is_temporary():
		t.finish(self)
		return
	save = root.get_node("/root/Save")
	var mastery: GDScript = load("res://Scripts/mastery/mastery.gd")
	save.grant("kyle", "epic")
	save.profile["mastery"] = {"xp": {"kyle": 9300, "noel": 700, "mastergeorge": 40}, "progress": {"kyle": {"rapid_hands": 120}}, "done": {"kyle": {"blink": true}}}
	for category: String in ["icon", "victory", "skin", "outfit", "frame", "title"]:
		save.profile["owned_items"][category + ":mastery_kyle"] = true
	save.profile["owned_items"]["icon:mastery_noel"] = true
	t.check(save.commit(), "fixture saves")
	root.size = Vector2i(1920, 1080)
	screen = (load("res://UI/Screens/mastery.tscn") as PackedScene).instantiate()
	root.add_child(screen)
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.size = Vector2(1920, 1080)
	screen.enter({"char": "kyle"})
	await settle()

	var rows: Dictionary = screen._rows
	t.check(rows.size() == 15 and rows.keys()[0] == root.get_node("/root/Content").character_ids()[0], "every fighter is listed (%d)" % rows.size())
	t.check(screen.char_id == "kyle" and screen.status.level == 25 and screen.first_focus() == rows["kyle"], "the requested fighter is selected and focused first")
	t.check(screen._level.text == "LEVEL 25" and screen._title.text == "Lightning Hands", "level 25 shows the earned title")
	t.check(screen._total.text.contains("of 375") and screen._total.text.contains("1 mastered"), "the header adds every level: " + screen._total.text)

	for view: Vector2 in [Vector2(1920, 1080), Vector2(1920, 1200), Vector2(2560, 1080)]:
		screen.size = view
		await settle()
		var bounds := Rect2(Vector2.ZERO, view)
		var ok := true
		var areas: Array[Rect2] = []
		for c: Control in [screen._scroll, screen._stage, screen._challenges, screen._rewards_head, screen._challenges_head, screen._note] + screen._cards:
			var r := Rect2(c.position, c.size)
			ok = ok and bounds.encloses(r) and r.size.x > 100 and r.size.y > 30 and r.end.y <= view.y - 104
			for other in areas:
				ok = ok and not other.grow(-1.0).intersects(r)
			areas.append(r)
		t.check(ok, "nothing overlaps or leaves the screen at %s" % view)
		t.check(screen._challenges.size.y >= 270 and screen._cards[0].size.y >= 168, "cards and challenges keep a readable size at %s" % view)
	screen.size = Vector2(1920, 1080)
	await settle()
	var fits := true
	for l: Label in [screen._name, screen._title, screen._next, screen._note]:
		fits = fits and l.get_minimum_size().x <= l.size.x + 1.0
	t.check(fits, "stage texts fit their boxes")

	rows["kyle"].grab_focus()
	rows["kyle"].opened.emit()
	await settle()
	var cards: Array = screen._cards
	t.check(cards[0].has_focus() and cards.all(func(c: Control) -> bool: return c.reward.unlocked), "accept moves into the rewards")
	var before: Dictionary = save.profile.duplicate(true)
	for card: Control in cards:
		card.grab_focus()
		await settle(1)
	t.check(save.profile == before, "trying every reward on saves nothing")
	t.check(screen._preview._gear.get("title") == "mastery_kyle", "the focused reward is worn in the preview")
	for card: Control in cards:
		card.grab_focus()
		card.pressed.emit()
		await settle(1)
	var worn: Dictionary = save.profile["gear"]["kyle"]
	t.check(worn.size() == 6 and worn.values().all(func(id: String) -> bool: return id == "mastery_kyle"), "all six rewards can be equipped: %s" % [worn])
	t.check(cards.all(func(c: Control) -> bool: return c.equipped), "cards show what is equipped")
	cards[3].grab_focus()
	cards[3].pressed.emit()
	await settle(1)
	t.check(not save.profile["gear"]["kyle"].has("outfit") and not cards[3].equipped, "selecting an equipped reward removes it")
	var disk: Node = (load("res://Scripts/meta/save.gd") as GDScript).new()
	disk.dir = save.dir
	disk.load_profile()
	t.check(disk.gear_for("kyle").get("frame") == "mastery_kyle" and not disk.gear_for("kyle").has("outfit"), "the choice is on disk")
	disk.free()

	t.check(screen.handle_back() and rows["kyle"].has_focus() and not screen.handle_back(), "back returns to the fighters first, then leaves")
	rows["noel"].grab_focus()
	await settle()
	t.check(screen.char_id == "noel" and screen.status.level == 5 and screen._level.text == "LEVEL 5", "moving through the list changes the fighter")
	cards[1].grab_focus()
	before = save.profile.duplicate(true)
	cards[1].pressed.emit()
	await settle(1)
	t.check(save.profile == before and screen._note.text.contains("level 10"), "a locked reward cannot be equipped: " + screen._note.text)
	rows["mastergeorge"].grab_focus()
	await settle()
	t.check(screen.char_id == "mastergeorge" and screen._preview._rarity == "grandmaster", "Master George is shown in his only form")

	# Results strip.
	var strip: Control = (load("res://UI/widgets/mastery_strip.gd") as GDScript).make()
	strip.size = Vector2(440, 84)
	root.add_child(strip)
	strip.show_fighter("noel")
	t.check(strip.summary() == "%d XP to level 6" % (550 + 200 - 700), "the strip shows what is missing: " + strip.summary())
	var gain: Dictionary = mastery.award_match({"mode": "solo", "match_id": "ui", "local_slot": 0, "difficulty": "normal",
		"players": [{"char": "noel", "hits": 5, "combos": 1, "falls": 1}]}, {"paid": true, "won": true})
	strip.show_gain(gain)
	t.check(gain.ok and strip.summary().begins_with("Match completed 60"), "and what was earned: " + strip.summary())
	await create_timer(2.2).timeout
	t.check(int(strip._shown) == int(gain.after.xp), "the count ends on the saved value")
	t.check(screen._rows["noel"].status.level == 6, "an open screen follows the profile")
	strip.free()
	screen.leave()
	screen.free()
	await settle()
	t.finish(self)
