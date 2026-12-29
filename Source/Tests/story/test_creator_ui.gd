extends SceneTree
## Exercise the real controls, private drafts, close-up, animated previews and
## catalogue integration without sending keyboard, pointer or controller input.
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Harness = preload("res://Tests/meta/harness.gd")
var t := Harness.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	var screen = load("res://UI/Screens/creator.tscn").instantiate()
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	screen.enter({"slot":2, "from":"select"})
	screen._cards[1].pressed.emit()
	await process_frame
	await process_frame
	t.check(screen._index == 2 and screen._from_select and not screen._has_changes(), "open requested slot with clean defaults")
	t.check(screen._stage.size.y >= 260 and screen._rows.base.size.x >= 380, "portrait and editor fit the game canvas")
	print("Stage ", screen._stage.size, ", edit row ", screen._rows.base.size, ", stars ", screen._ratings.jump.size)
	screen._choose("kaden", "base")
	screen._choose(178, "height_cm")
	screen._choose("lean", "build")
	screen._choose("long_legs", "proportions")
	screen._section.select(1)
	screen._page(1)
	screen._choose("tapered", "face")
	screen._choose("focused", "eyes")
	screen._choose("amber", "eye_color")
	screen._choose("bold", "brows")
	screen._choose("swept", "hair")
	screen._choose("long", "hair_length")
	screen._choose("wheat", "hair_color")
	screen._choose("stud", "accessory")
	t.check(screen._mode.value() == "detail" and screen._fighter.height == 178.0 and screen._fighter.scale.x > 2.0, "face controls enter close-up")
	screen._choose("two_tone", "uniform")
	screen._choose("ivory", "primary")
	screen._choose("crimson", "secondary")
	screen._choose("black", "belt")
	screen._choose("gavin", "moveset")
	t.check(screen._mode.value() == "attack" and screen._fighter.def.moves == root.get_node("Content").character("gavin").moves, "attack preview uses the chosen technique")
	screen._choose("owen", "ultimate")
	t.check(screen._fighter.char_id == "kaden" and screen._fighter.ultimate_id == "owen", "cast preview keeps body")
	screen._adjust(3, "weight")
	t.check(screen._save.disabled and screen._remaining.text.begins_with("1 / 44"), "remaining star and incomplete save state")
	screen._adjust(5, "jump")
	t.check(not screen._save.disabled and screen._draft.stats.jump == 5, "budget restored")
	screen._apply_preset("Aerial Specialist")
	var before: Dictionary = screen._draft.duplicate(true)
	screen._choose("spear", "weapon")
	t.check(screen._mode.value() == "weapon" and screen._save.disabled and screen._locked.id == "spear", "preview unowned gear without granting it")
	screen._choose("", "weapon")
	t.check(screen._fighter.weapon.loadout_id() == Custom.Loadout.default_weapon("gavin", root.get_node("Content").weapons), "signature weapon follows technique donor")
	t.check(screen._store_current() and not screen._has_changes(), "normalized draft saves without false dirty state")
	screen._randomize()
	t.check(screen._draft.stats == before.stats and screen._draft.ultimate == "owen" and screen._draft.moveset == "gavin", "randomize only appearance")
	screen._reset_look()
	t.check(screen._draft == before, "reset returns to the saved look")
	screen._copy_slot()
	screen._choose("blue", "eye_color")
	t.check(screen._index != 2 and screen._drafts[2] == before and screen._has_changes(), "copy is independent and unsaved")
	screen._open(2)
	t.check(screen._draft == before and screen._has_changes(2), "switching slots retains drafts")
	for i in screen.PAGES.size():
		screen._section.select(i)
		screen._page(i)
		await process_frame
		t.check(screen._groups[i].is_visible_in_tree() and screen._rows[screen.PAGES[i][1][0]].size.x > 300, screen.PAGES[i][0] + " page fits")
	for mode: Array in screen.MODES:
		screen._show_mode(mode[0])
		screen._fighter._process(0.16)
		t.check(not screen._fighter._cur.is_empty() and screen._fighter.char_id == "kaden", mode[0] + " draws the custom bank")
	screen.leave()
	screen.free()
	Files.cleanup()
	t.finish(self)
