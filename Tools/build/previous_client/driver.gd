extends Node
## Temporary autoload in a disposable copy of each release. The real boot scene
## discovers the update and opens its own prompt. No updater is mocked. Before a
## release, SDMS_CANDIDATE points it at the unpublished files on this machine.

const TITLES := {
	"1.1.0": "Character Expansion Pack & Ultimate Update",
	"1.1.1": "Sah Do Mu Sool: FIGHTERS — The Expansion & Customization Update",
	"1.1.2": "Sah Do Mu Sool: FIGHTERS — Completion & Stability Update",
	"2.0.0": "Sah Do Mu Sool: FIGHTERS — The Legacy Update",
	"2.1.0": "Sah Do Mu Sool: FIGHTERS — Rivals & Legacy",
	"2.2.0": "Sah Do Mu Sool: FIGHTERS — Beyond the Dojo",
	"2.2.1": "Sah Do Mu Sool: FIGHTERS — Community Polish (1/3)",
}
## Every published version, oldest first. _since() reads the order from here.
const SAVE_SCHEMAS := {"1.0.0": 2, "1.1.0": 2, "1.1.1": 3, "1.1.2": 3, "2.0.0": 4, "2.1.0": 5, "2.2.0": 6, "2.2.1": 6}
## The copy of the old profile that the first save of each version keeps.
const MIGRATION_BACKUPS := {"1.1.1": "profile.sav.pre-1.1.1", "1.1.2": "profile.sav.pre-1.1.1",
	"2.0.0": "profile.sav.pre-2.0.0", "2.1.0": "profile.sav.pre-2.1.0", "2.2.0": "profile.sav.pre-2.2.0",
	"2.2.1": "profile.sav.pre-2.2.0"}
const BEYOND_MISSION := "c7m01"
const FIRST_FIGHTERS: Array[String] = ["noel", "kyle", "kaden", "gavin", "isaiah", "logan"]
const EXPANSION_FIGHTERS: Array[String] = ["nolan", "mason", "owen", "jonathan"]
const LEGACY_FIGHTERS: Array[String] = ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]

var _events := OS.get_environment("SDMS_EVENTS")
var _install := OS.get_environment("SDMS_INSTALL")
var _expected := OS.get_environment("SDMS_EXPECTED")
var _previous := OS.get_environment("SDMS_PREVIOUS")
var _snapshot := OS.get_environment("SDMS_SNAPSHOT")
var _progress := 0
var _states: Array[String] = []


func _write(message: String) -> void:
	var file := FileAccess.open(_events, FileAccess.READ_WRITE if FileAccess.file_exists(_events) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(message)
	file.close()


func _fail(message: String) -> void:
	_write("FAIL " + message)
	if is_inside_tree():
		get_tree().quit(1)


func _ready() -> void:
	if OS.get_environment("RUNNER_ENVIRONMENT") != "github-hosted" or _install.is_empty() \
			or not OS.get_environment("SDMS_PROFILE").begins_with("sdms-previous-") \
			or OS.get_user_data_dir().replace("\\", "/").get_file() != OS.get_environment("SDMS_PROFILE") \
			or not OS.get_executable_path().replace("\\", "/").begins_with(_install + "/") \
			or DisplayServer.get_name() != "headless" or OS.has_feature("updater_test") or OS.has_feature("editor"):
		push_error("Expected an isolated, headless release client")
		get_tree().quit(1)
		return
	var updater := get_node("/root/Updater")
	var save := get_node("/root/Save")
	var settings := get_node("/root/Settings")
	var controls := get_node("/root/Controls")
	var version: String = updater.call("current_version")
	_write("Running v%s, pid %d" % [version, OS.get_process_id()])
	if save.dir != "user://" or settings.dir != "user://" or controls.dir != "user://" or not TITLES.has(_expected):
		_fail("Unexpected profile location")
		return
	if str(ProjectSettings.get_setting("application/config/name")) != "Sah Do Mu Sool: FIGHTERS":
		_fail("Unexpected game title")
		return
	if OS.get_environment("SDMS_RECHECK") == "1":
		_restart(version, save, settings, controls)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--update-handshake="):
			_relaunched(arg.trim_prefix("--update-handshake="), version, save, settings, controls)
			return
	if version != OS.get_environment("SDMS_PREVIOUS") or save.load_status != "new" or settings.load_status != "new":
		_fail("Expected a clean previous release and a fresh disposable profile")
		return
	save.profile.username = "Upgrade Test"
	save.profile.coins = 12345
	save.grant("kyle", "rare")
	save.grant("kaden", "legendary")
	if _previous != "1.0.0":
		save.grant("gavin", "uncommon")
		save.grant("isaiah", "epic")
		save.grant("logan", "mythical")
	if _has_shop(_previous) and not _seed_expansion(save, controls):
		_fail("Could not seed the shipped shop, collection and controller profile")
		return
	if _since(_previous, "2.0.0") and not _seed_legacy(save):
		_fail("Could not save a 2.0 fighter and story victory")
		return
	if _since(_previous, "2.1.0") and not _seed_rivals(save):
		_fail("Could not seed the 2.1 collection, custom slots, achievement and exclusive outfit")
		return
	if _since(_previous, "2.2.0") and not _seed_beyond(save):
		_fail("Could not seed the 2.2 original fighter, favorite arena, Invitation victory and Endless run")
		return
	save.record_match({"mode": "solo", "winner": 0, "players": [{"char": "kaden", "kos": 3}]})
	save.equip("kaden", "legendary")
	save.profile.first_crate_opened = true
	save.profile.crates_opened = 7
	settings.set_value("master_volume", 0.0)
	settings.set_value("music_volume", 0.35)
	settings.set_value("tap_jump", true)
	settings.set_value("stick_deadzone", 0.3)
	settings.set_value("rumble", false)
	controls.set_binding("kb_solo", "light", [{"t": "key", "c": KEY_P, "l": 0}])
	controls.set_binding("pad", "heavy", [{"t": "btn", "b": JOY_BUTTON_RIGHT_STICK}])
	if not save.commit() or not settings.save_file() or not controls.save_bindings() or not _seed_snapshot(save, settings, controls):
		_fail("Could not seed profile, settings and bindings")
		return
	_write("Seeded v%s profile" % version)
	var candidate := OS.get_environment("SDMS_CANDIDATE")
	if not candidate.is_empty():
		# The shipped client's own switch for a feed on this computer. The boot screen has not asked for updates yet.
		if not candidate.begins_with("http://127.0.0.1:") or updater.state != updater.S.IDLE:
			_fail("Unexpected candidate feed or updater state")
			return
		updater.set("_test_mode", true)
		updater.set("_base", candidate)
		_write("Candidate feed " + candidate)
	updater.state_changed.connect(func(state: int) -> void:
		var label: String = updater.S.find_key(state)
		_states.append(label)
		_write(label)
		if candidate.is_empty() and (_states == ["CHECKING", "UP_TO_DATE"] or _states == ["CHECKING", "FAILED"]):
			_write("RETRY live feed check: " + str(updater.latest.get("version", updater.error)))
			get_tree().quit(2)
		elif state == updater.S.FAILED or state == updater.S.UP_TO_DATE:
			_fail("%s: %s" % [label, updater.error])
	)
	updater.progress.connect(func(done: int, _total: int) -> void: _progress = maxi(_progress, done))
	_follow_prompt.call_deferred(updater)


## True when `version` is `first` or a later release.
func _since(version: String, first: String) -> bool:
	return SAVE_SCHEMAS.keys().find(version) >= SAVE_SCHEMAS.keys().find(first)


func _has_shop(version: String) -> bool:
	return _since(version, "1.1.1")


## These scripts first shipped in 2.0. Loading them only on that path keeps the observer usable by 1.x.
func _seed_legacy(save: Node) -> bool:
	var custom: GDScript = load("res://Scripts/story/custom_fighter.gd")
	var story: GDScript = load("res://Scripts/story/story_progress.gd")
	var draft := {"name": "Rival", "base": "gavin", "moveset": "kaden", "ultimate": "owen",
		"stats": custom.preset("Balanced Fighter"), "gear": {"outfit": "tank"}}
	return save.grant("jovanni", "ethereal") and custom.save_slot(2, draft) and story.complete(story.mission("c1m01"), 3)


func _verify_legacy() -> bool:
	var custom: GDScript = load("res://Scripts/story/custom_fighter.gd")
	var story: GDScript = load("res://Scripts/story/story_progress.gd")
	var fighter: Dictionary = custom.active()
	return custom.active_slot() == 2 and fighter.get("name") == "Rival" and fighter.get("gear", {}).get("outfit") == "tank" \
			and story.stars("c1m01") == 3 and story.unlocked("c1m02")


## Exercise every legal inventory pair, all five custom slots and a real achievement reward on the 2.1 client.
func _seed_rivals(save: Node) -> bool:
	for id: String in FIRST_FIGHTERS + EXPANSION_FIGHTERS + LEGACY_FIGHTERS:
		for rarity: String in save.RARITY_ORDER + [save.GRANDMASTER]:
			if save.rarity_allowed(id, rarity) and not save.owns(id, rarity) and not save.grant(id, rarity):
				return false
	var custom: GDScript = load("res://Scripts/story/custom_fighter.gd")
	for slot: int in [0, 1, 3, 4, 2]:
		var draft := {"name": "Rival" if slot == 2 else "Student %d" % slot, "base": "gavin", "moveset": "kaden",
			"ultimate": "owen", "stats": custom.preset("Balanced Fighter"), "gear": {"outfit": "tank"}}
		if not custom.save_slot(slot, draft):
			return false
	var achievements: GDScript = load("res://Scripts/meta/achievements.gd")
	var bout := {"mode": "solo", "match_id": "upgrade-test", "reason": "stocks", "local_slot": 0, "winner": 0,
		"duration_ticks": 2400, "players": [{"kind": "human", "char": "kaden", "stocks": 3, "falls": 0, "kos": 3},
		{"kind": "cpu", "char": "kyle", "stocks": 0}]}
	var award: Dictionary = achievements.stage_match(bout, {"paid": true, "won": true})
	if not award.saved or not award.unlocked.has("perfect_discipline") or not save.commit():
		return false
	var shop: RefCounted = (load("res://Scripts/meta/shop_service.gd") as GDScript).new()
	return shop.equip("noel", "outfit", "perfect_discipline").ok and _verify_rivals(save)


func _verify_rivals(save: Node) -> bool:
	if save.owned_characters().size() != 15 or not save.owns("mastergeorge", "grandmaster"):
		return false
	for id: String in save.owned_characters():
		if id != "mastergeorge" and save.owned_rarities(id).size() != 19:
			return false
	var custom: GDScript = load("res://Scripts/story/custom_fighter.gd")
	for slot in 5:
		if custom.slot(slot).get("name") != ("Rival" if slot == 2 else "Student %d" % slot):
			return false
	var achievements: GDScript = load("res://Scripts/meta/achievements.gd")
	var exclusive: GDScript = load("res://Scripts/meta/exclusive.gd")
	var shop: RefCounted = (load("res://Scripts/meta/shop_service.gd") as GDScript).new()
	return achievements.is_unlocked("perfect_discipline") and exclusive.owns("outfit:perfect_discipline") \
			and shop.gear_for("noel").get("outfit") == "perfect_discipline"


## 2.2 content through its own services: an original body in slot 4, a favorite arena, a mission of The Invitation and
## a suspended Endless run with one paid wave. The active slot stays on the 2.0 fighter.
func _seed_beyond(save: Node) -> bool:
	var custom: GDScript = load("res://Scripts/story/custom_fighter.gd")
	var look: GDScript = load("res://Scripts/story/custom_look.gd")
	var story: GDScript = load("res://Scripts/story/story_progress.gd")
	var arenas: GDScript = load("res://Scripts/meta/arena_book.gd")
	var run: GDScript = load("res://Scripts/endless/endless_run.gd")
	var records: GDScript = load("res://Scripts/endless/endless_records.gd")
	var draft := {"name": "Student 4", "base": "noel", "moveset": "kaden", "ultimate": "owen", "look": look.original("Ember"),
		"stats": custom.preset("Balanced Fighter"), "gear": {}}
	if not custom.save_slots({4: draft}, 2) or not arenas.toggle_favorite(save, "suspended"):
		return false
	# A mission opens after the one before it. Add the first six chapters at once, _seed_legacy has saved c1m01.
	var stars: Dictionary = save.profile.story.stars
	for chapter in range(1, 7):
		for number in range(1, 16):
			var id := "c%dm%02d" % [chapter, number]
			stars[id] = stars.get(id, 1)
	if not story.complete(story.mission(BEYOND_MISSION), 2):
		return false
	var endless: Dictionary = run.create("solo", [{"char": "kaden", "rarity": "legendary", "gear": {}, "name": "Upgrade Test", "kind": "human"}],
		221, "upgrade-test")
	if endless.is_empty():
		return false
	var wave := {"v": 1, "run": endless.id, "wave": endless.wave, "attempt": endless.attempt, "stalled": false, "cleared": true,
		"ticks": 1200, "foes": 2, "bosses": 0, "heroes": [{"stocks": endless.heroes[0].stocks, "damage": 100, "meter": 0,
		"weapon": [], "falls": 0, "kos": 1, "dealt": 900, "taken": 200, "combo": 4}]}
	return run.advance(endless, wave) and records.commit(endless, 0, wave).saved and _verify_beyond(save)


func _verify_beyond(save: Node) -> bool:
	var custom: GDScript = load("res://Scripts/story/custom_fighter.gd")
	var look: GDScript = load("res://Scripts/story/custom_look.gd")
	var story: GDScript = load("res://Scripts/story/story_progress.gd")
	var arenas: GDScript = load("res://Scripts/meta/arena_book.gd")
	var records: GDScript = load("res://Scripts/endless/endless_records.gd")
	return look.is_original(custom.slot(4).get("look")) and arenas.favorites(save) == ["suspended"] \
			and story.stars(BEYOND_MISSION) == 2 and records.best("solo").get("wave") == 1 \
			and records.suspended().get("id") == "upgrade-test"


## Use the shipped shop service, including its real purchase receipts. Older PCKs
## have no shop, so this script must be loaded only on clients that include it.
func _seed_expansion(save: Node, controls: Node) -> bool:
	var shop: RefCounted = (load("res://Scripts/meta/shop_service.gd") as GDScript).new()
	for pair: Array in [["nolan", "shattered"], ["mason", "worn"], ["owen", "celestial"], ["jonathan", "transcendent"]]:
		if not save.grant(pair[0], pair[1]):
			return false
	if not save.toggle_favorite("jonathan", "transcendent"):
		return false
	for pair: Array in [["outfit", "classic"], ["outfit", "tank"], ["weapon", "batons"], ["token", "char_bronze"]]:
		if not shop.purchase(pair[0], pair[1], shop.new_transaction_id()).get("ok", false):
			return false
	var pad: String = controls.create_pad_profile("Upgrade Test")
	return not pad.is_empty() and controls.set_pad_option(pad, "rumble_strength", 0.5) \
			and shop.equip("kyle", "outfit", "classic").ok and shop.equip("jonathan", "outfit", "tank").ok \
			and shop.equip("jonathan", "weapon", "batons").ok and shop.save_loadout("jonathan", 2).ok


func _verify_expansion(save: Node, controls: Node) -> bool:
	var shop: RefCounted = (load("res://Scripts/meta/shop_service.gd") as GDScript).new()
	var gear := {"outfit": "tank", "weapon": "batons"}
	return save.is_favorite("jonathan", "transcendent") and shop.token_count("char_bronze") == 1 \
			and shop.gear_for("kyle").get("outfit") == "classic" and shop.gear_for("jonathan") == gear \
			and shop.loadouts_for("jonathan")[2] == gear and controls.profile_name("pad_1") == "Upgrade Test" \
			and controls.pad_options("pad_1").get("rumble_strength") == 0.5


func _follow_prompt(updater: Node) -> void:
	var tree := get_tree()
	var deadline := Time.get_ticks_msec() + 30000
	var button: Button
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if updater.state != updater.S.AVAILABLE:
			continue
		for control: Button in tree.root.find_children("*", "Button", true, false):
			if control.is_visible_in_tree() and control.text == "Update now" and not control.disabled:
				button = control
				break
		if button != null:
			break
	if button == null or _states != ["CHECKING", "AVAILABLE"]:
		_fail("No boot update notification, states " + str(_states))
		return
	var info: Dictionary = updater.latest
	var title: String = TITLES[_expected]
	var notified := false
	var titled := _previous == "1.0.0" # This client did not render the notes heading.
	for label: Label in tree.root.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == "Version %s is available" % _expected:
			notified = true
		if label.is_visible_in_tree() and label.text.contains(title):
			titled = true
	if not notified or not titled or info.version != _expected or str(info.notes).get_slice("\n", 0) != title \
			or info.minimum_version != _expected or not updater.mandatory \
			or info.name != "SahDoMuSoolFighters-%s.zip" % OS.get_name():
		_fail("Unexpected update prompt or release metadata for v" + _expected)
		return
	_write("Prompt for v%s, online minimum %s, title %s" % [_expected, info.minimum_version, title])
	button.pressed.emit()
	while updater.state == updater.S.DOWNLOADING:
		await tree.process_frame
	if updater.state != updater.S.READY or _progress != info.size or button.disabled or button.text != "Install and restart":
		_fail("The update was not downloaded, verified and staged")
		return
	_write("Verified %s, %d bytes, SHA-256 %s" % [info.name, _progress, info.sha256])
	# Windows keeps the test config during the swap. macOS replaces the entire
	# bundle, so carry this one observer config across AFTER codesign verification.
	# The new process removes it before the final signature and smoke checks.
	if OS.get_name() == "macOS":
		var config := OS.get_executable_path().get_base_dir().path_join("override.cfg")
		var target := _install.path_join(".sdms-update/new/SahDoMuSoolFighters.app/Contents/MacOS/override.cfg")
		if FileAccess.file_exists(target) or DirAccess.copy_absolute(config, target) != OK:
			_fail("Failed to attach the macOS relaunch observer")
			return
	button.pressed.emit()


func _relaunched(token: String, version: String, save: Node, settings: Node, controls: Node) -> void:
	var override := OS.get_executable_path().get_base_dir().path_join("override.cfg")
	if DirAccess.remove_absolute(override) != OK or version != _expected or token.length() != 32:
		_fail("Unexpected relaunch")
		return
	var tree := get_tree()
	var work := _install.path_join(".sdms-update")
	var started := work.path_join("started")
	for i in 10:
		await tree.process_frame
		if FileAccess.file_exists(started) and FileAccess.get_file_as_string(started) == token:
			break
		if i == 9:
			_fail("The relaunched client did not acknowledge the installer's token")
			return
	if not _verify_profile(save, settings, controls) or not _verify_content():
		return
	_write("Relaunch handshake confirmed, profile and expansion content verified")
	var deadline := Time.get_ticks_msec() + 65000
	var app := get_node("/root/App")
	while DirAccess.dir_exists_absolute(work) or app.current != &"title":
		_read_welcome(app)
		if Time.get_ticks_msec() > deadline:
			_fail("Waiting for title screen and installer cleanup timed out")
			return
		await tree.process_frame
	_write("RELAUNCH PASS")
	tree.quit(0)


## 2.2.1 opens a community welcome once, before the title. Read both pages with its own button, as a player does.
func _read_welcome(app: Node) -> void:
	if app.current != &"dedication" or app.is_blocked():
		return
	for button: Button in app.get_tree().root.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text in ["Continue", "To title screen"]:
			_write("Welcome: " + button.text)
			button.pressed.emit()
			return


func _seed_snapshot(save: Node, settings: Node, controls: Node) -> bool:
	if save.profile.schema != SAVE_SCHEMAS[_previous] or FileAccess.file_exists(save.dir + MIGRATION_BACKUPS[_expected]):
		return false
	var original := FileAccess.get_sha256(save.dir + "profile.sav")
	if original.length() != 64:
		return false
	var values := {}
	for key: String in settings.keys():
		values[key] = settings.get_value(key)
	var bindings := {}
	for profile: String in controls.profiles():
		bindings[profile] = {}
		for action: String in controls.actions():
			bindings[profile][action] = controls.binding(profile, action)
	var saved: Dictionary = save.profile.duplicate(true)
	saved.erase("schema")
	saved.erase("revision")
	var file := FileAccess.open(_snapshot, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(JSON.stringify({"profile": saved, "settings": values, "controls": bindings,
		"original_sha256": original}))
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	return ok


## Migration may add fields, but every old value and every inventory entry must survive.
func _preserved(actual: Variant, expected: Variant) -> bool:
	if expected is Dictionary:
		if not actual is Dictionary:
			return false
		for key: Variant in expected:
			if not actual.has(key) or not _preserved(actual[key], expected[key]):
				return false
		return true
	if expected is Array:
		if not actual is Array or actual.size() != expected.size():
			return false
		for i in expected.size():
			if not _preserved(actual[i], expected[i]):
				return false
		return true
	if typeof(actual) != typeof(expected):
		# JSON parses numbers as floats; all other type changes are data loss.
		if (actual is int or actual is float) and (expected is int or expected is float):
			return float(actual) == float(expected)
		return false
	return actual == expected


func _verify_profile(save: Node, settings: Node, controls: Node) -> bool:
	var snapshot: Variant = JSON.parse_string(FileAccess.get_file_as_string(_snapshot))
	if not snapshot is Dictionary or not snapshot.has_all(["profile", "settings", "controls", "original_sha256"]):
		_fail("Missing original profile snapshot")
		return false
	if save.load_status != "ok" or settings.load_status != "ok" \
			or not _preserved(save.profile, snapshot.profile) or save.profile.inventory != snapshot.profile.inventory:
		_fail("The player, currency, collection, rarity, equipment or progress changed")
		return false
	for key: String in snapshot.settings:
		if not _preserved(settings.get_value(key), snapshot.settings[key]):
			_fail("Changed setting " + key)
			return false
	for profile: String in snapshot.controls:
		for action: String in snapshot.controls[profile]:
			if not _preserved(controls.binding(profile, action), snapshot.controls[profile][action]):
				_fail("Changed binding %s/%s" % [profile, action])
				return false
	if save.profile.schema != SAVE_SCHEMAS[_expected]:
		_fail("Unexpected upgraded save schema")
		return false
	if SAVE_SCHEMAS[_previous] < SAVE_SCHEMAS[_expected]:
		if FileAccess.get_sha256(save.dir + MIGRATION_BACKUPS[_expected]) != snapshot.original_sha256:
			_fail("The original profile was not backed up before migration")
			return false
	elif FileAccess.file_exists(save.dir + MIGRATION_BACKUPS[_expected]) or FileAccess.get_sha256(save.dir + "profile.sav") != snapshot.original_sha256:
		_fail("A profile with the current schema was unnecessarily migrated or rewritten")
		return false
	if _has_shop(_previous):
		if not _verify_expansion(save, controls):
			_fail("Purchased gear, preset, token, favorite or controller options were lost")
			return false
		_write("Schema %d to %d, purchases, preset, token, favorite and controller profile verified" % [
			SAVE_SCHEMAS[_previous], SAVE_SCHEMAS[_expected]])
	if _since(_previous, "2.0.0"):
		if not _verify_legacy():
			_fail("Custom fighter, mission rating or unlocked next mission lost")
			return false
		_write("Active custom fighter, gear, story stars and next mission verified")
	if _since(_previous, "2.1.0"):
		if not _verify_rivals(save):
			_fail("Lost a 2.1 character, rarity, custom slot, achievement or equipped reward")
			return false
		_write("All 267 inventory pairs, five custom fighters, achievement and equipped reward verified")
	if _since(_previous, "2.2.0"):
		if not _verify_beyond(save):
			_fail("Lost a 2.2 original fighter, favorite arena, mission or suspended Endless run")
			return false
		_write("Original fighter, favorite arena, Invitation mission and suspended Endless run verified")
	return true


func _verify_content(content: Node = null) -> bool:
	if content == null:
		content = get_node("/root/Content")
	var fighters := FIRST_FIGHTERS.duplicate()
	var arenas := 0
	var rarities := 0
	var screens: Array[String] = []
	if _since(_expected, "1.1.1"):
		fighters += EXPANSION_FIGHTERS
		arenas = 19 if _expected == "1.1.1" else 22
		rarities = 12
		screens = ["shop", "battle", "lounge", "tutorial"]
	if _since(_expected, "2.0.0"):
		fighters += LEGACY_FIGHTERS
		rarities = 19
		screens += ["story", "dojo_hub", "creator", "mastery", "social", "voice", "daily", "patch_notes"] as Array[String]
	if _since(_expected, "2.1.0"):
		screens += ["events", "achievements", "redeem", "minigames", "profile", "gifts"] as Array[String]
	if _since(_expected, "2.2.0"):
		arenas = 40
		screens += ["friends", "coop", "endless"] as Array[String]
	if arenas > 0 and (content.character_ids().size() != fighters.size() or content.arena_ids().size() != arenas
			or content.rarity_ids().size() != rarities):
		_fail("Expected %d fighters, %d maps and %d rarities, found %d, %d and %d" % [fighters.size(), arenas, rarities,
			content.character_ids().size(), content.arena_ids().size(), content.rarity_ids().size()])
		return false
	for id: String in screens:
		if not ResourceLoader.exists("res://UI/Screens/%s.tscn" % id):
			_fail("Missing screen " + id)
			return false
	for id: String in fighters:
		if content.character(id).is_empty():
			_fail("Missing fighter " + id)
			return false
	if _since(_expected, "2.0.0") and (content.rarity_ids().has("grandmaster") or content.rarity("grandmaster").is_empty()):
		_fail("Grandmaster must exist outside the ordinary rarities")
		return false
	return true


func _restart(version: String, save: Node, settings: Node, controls: Node) -> void:
	var override := OS.get_executable_path().get_base_dir().path_join("override.cfg")
	if DirAccess.remove_absolute(override) != OK or version != _expected:
		_fail("Unexpected second launch")
		return
	for _i in 3:
		if not _verify_profile(save, settings, controls):
			return
		save.load_profile()
		settings.load_file()
		controls.load_bindings()
	if not _verify_profile(save, settings, controls) or not _verify_content():
		return
	# This probe starts as an autoload. Quitting here used to tear down
	# the macOS process while the boot scene was still loading resources.
	# Require the second launch to finish, including the saved welcome flag.
	var app := get_node("/root/App")
	var deadline := Time.get_ticks_msec() + 65000
	while app.current != &"title" or app.is_blocked():
		if app.current == &"dedication":
			_fail("Community welcome was not remembered after restart")
			return
		if Time.get_ticks_msec() > deadline:
			_fail("Waiting for the title after restart timed out")
			return
		await get_tree().process_frame
	get_node("/root/AudioDirector").stop_music(0.0)
	await get_tree().create_timer(0.6).timeout
	_write("RESTART PASS: original values and inventory preserved across repeated loads")
	get_tree().quit(0)
