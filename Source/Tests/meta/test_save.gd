extends SceneTree
## Persistence across restarts, damaged files, migration, settings file.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const SettingsScript = preload("res://Scripts/core/settings.gd")
const Files = preload("res://Scripts/meta/user_files.gd")

var t := Harness.new()
var dir := ""


func _initialize() -> void:
	run.call_deferred()


func boot() -> SaveScript:
	var s := SaveScript.new()
	s.dir = dir
	s.load_profile()
	return s


func scribble(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func run() -> void:
	await process_frame
	t.check(Files.is_temporary(), "tests use a throwaway directory: " + Files.base())
	if not Files.is_temporary():
		t.finish(self)
		return
	dir = Files.base() + "save/"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir + SaveScript.FILE

	var s := boot()
	t.check(s.load_status == "new", "first launch makes a new profile")
	t.check(s.owned_characters() == PackedStringArray(["noel"]) and s.owned_rarities("noel") == PackedStringArray(["standard"]), "starts with Noel standard only")
	t.check(s.equipped() == {"char": "noel", "rarity": "standard"}, "Noel standard is equipped")
	t.check(RegEx.create_from_string("^Player\\d{4}$").search(s.username()) != null, "default name is Player plus digits: " + s.username())
	t.check(int(s.profile["coins"]) == 0, "starts with no coins")

	s.set_username("  <b>Ka\u00ebl</b> \n 99 ")
	t.check(s.username() == "bKa\u00ebl" + "b 99", "name is cleaned: " + s.username())
	s.set_username("///")
	t.check(s.username() != "", "an empty name is refused")
	s.set_username("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
	t.check(s.username().length() == 16, "a name has at most 16 characters")
	t.check(s.grant("kyle", "epic") and s.grant("kyle", "cursed") and not s.grant("kyle", "epic"), "grant reports duplicates")
	t.check(s.owned_rarities("kyle") == PackedStringArray(["cursed", "epic"]), "rarities are sorted")
	s.equip("kaden", "standard")
	t.check(s.equipped()["char"] == "noel", "a character that is not owned cannot be equipped")
	s.equip("kyle", "epic")
	s.profile["coins"] = 1234
	t.check(s.commit(), "commit succeeds")
	var saved := s.profile.duplicate(true)
	s.free()

	s = boot()
	t.check(s.load_status == "ok" and s.profile == saved, "the whole profile survives a restart")
	var other := boot()
	s.profile["coins"] = 1300
	s.commit()
	other.profile["coins"] = 0
	t.check(not other.commit() and not other.commit(), "an older copy cannot overwrite a newer profile on retry")
	other.load_profile()
	t.check(other.profile["coins"] == 1300 and other.owns("kyle", "epic"), "the latest profile survives a stale save")
	other.free()
	s.free()

	scribble(path, FileAccess.get_file_as_string(path).replace("1300", "9999"))
	s = boot()
	t.check(s.load_status == "recovered" and int(s.profile["coins"]) == 1234, "an edited file fails the checksum, backup 1 is used")
	s.free()

	var whole := FileAccess.get_file_as_bytes(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(whole.slice(0, whole.size() / 2))
	f.close()
	s = boot()
	t.check(s.load_status == "recovered" and s.owns("kyle", "epic"), "a half-written file recovers")
	s.commit()
	s.commit()
	s.free()

	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(PackedByteArray([0, 255, 254, 13, 200, 0, 1]))
	f.close()
	scribble(path + ".bak1", "")
	s = boot()
	t.check(s.load_status == "recovered" and s.owns("kyle", "epic"), "with the main file and backup 1 damaged, backup 2 is used")
	s.commit()
	s.free()

	DirAccess.rename_absolute(path, path + ".tmp")
	s = boot()
	t.check(s.load_status == "recovered" and s.owns("kyle", "epic"), "a crash before the final rename loses nothing")
	s.free()

	for suffix: String in ["", ".bak1", ".bak2", ".tmp"]:
		scribble(path + suffix, "{broken")
	s = boot()
	t.check(s.load_status == "reset" and s.owns("noel", "standard") and not s.owns("kyle"), "with every file damaged the game starts fresh")
	s.free()

	var old := JSON.stringify({"schema": 1, "revision": 7, "username": "Old", "coins": 350.0, "first_crate": true,
		"inventory": [{"char": "noel", "rarity": "standard"}, {"char": "kaden", "rarity": "rare"}, {"char": "kaden", "rarity": "bogus"}],
		"equipped": {"char": "kaden", "rarity": "rare"}, "future_key": 5, "stats": {"total": {"wins": 3.0, "losses": -4}}}, "", true, true)
	scribble(path, JSON.stringify({"format": SaveScript.FORMAT, "schema": 1, "sha256": SaveScript._digest(old), "data": old}))
	s = boot()
	t.check(s.load_status == "ok" and s.owned_rarities("kaden") == PackedStringArray(["rare"]) and s.profile["first_crate_opened"] == true
		and int(s.profile["coins"]) == 350 and s.equipped()["char"] == "kaden", "a schema 1 profile migrates")
	t.check(int(s.stats()["total"]["wins"]) == 3 and int(s.stats()["total"]["losses"]) == 0, "bad counters are cleaned")
	t.check(s.profile.has("future_key") and s.profile["coins"] is int, "unknown keys are kept and numbers are whole")
	s.free()
	_previous_release(path)

	# Settings file.
	var a := SettingsScript.new()
	a.dir = dir
	a.load_file()
	a.set_value("music_volume", 0.35)
	a.set_value("master_volume", 7.0)
	a.set_value("resolution", "1280x720")
	a.set_value("fps_cap", 144)
	a.set_value("vsync", "nonsense")
	a.set_value("ui_text_scale", 1.25)
	t.check(is_equal_approx(a.get_value("master_volume"), 1.0) and a.get_value("vsync") == "on", "settings are clamped and checked")
	a.save_file()
	a.save_file()
	a.free()
	a = SettingsScript.new()
	a.dir = dir
	a.load_file()
	t.check(a.load_status == "ok" and is_equal_approx(a.get_value("music_volume"), 0.35) and a.get_value("fps_cap") == 144
		and a.get_value("resolution") == "1280x720" and is_equal_approx(a.get_value("ui_text_scale"), 1.25), "settings survive a restart")
	a.free()
	scribble(dir + "settings.cfg", "[video\nresolution=Object(Node)\n\u0001")
	a = SettingsScript.new()
	a.dir = dir
	a.load_file()
	t.check(a.load_status == "recovered" and a.get_value("fps_cap") == 144, "a damaged settings file falls back to its backup")
	a.free()
	scribble(dir + "settings.cfg", "garbage")
	scribble(dir + "settings.cfg.bak", "garbage")
	a = SettingsScript.new()
	a.dir = dir
	a.load_file()
	t.check(a.load_status == "reset" and a.get_value("fps_cap") == 0, "with both damaged the defaults are used")
	a.free()
	t.check(SettingsScript.window_size_for("3840x2160", Vector2i(1920, 1040)).y <= 1040, "a window never exceeds the screen")
	t.check(SettingsScript.window_size_for("auto", Vector2i(3024, 1890)).x > 2200, "auto size fills a Retina screen: %s" % SettingsScript.window_size_for("auto", Vector2i(3024, 1890)))
	for bus: String in ["Music", "SFX", "UI"]:
		t.check(AudioServer.get_bus_index(bus) > 0, "audio bus exists: " + bus)
	root.get_node("/root/Settings").call("set_value", "music_volume", 0.0)
	t.check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "volume applies at once")
	Files.remove_dir(dir)
	t.finish(self)


## Synthetic 1.0 save. Noel variants earned under the old crate rules stay playable.
func _previous_release(path: String) -> void:
	var legacy := {
		"schema": 2, "revision": 41, "username": "Fixture_1", "coins": 4321,
		"inventory": {"noel": ["standard", "legendary"], "kyle": ["cursed", "epic"], "kaden": ["rare", "mythical"]},
		"equipped": {"char": "noel", "rarity": "legendary"},
		"first_crate_opened": true, "crates_opened": 17, "daily_win_date": "2026-03-09",
		"last_crate": {"char": "noel", "rarity": "legendary", "duplicate": false, "refund": 0},
		"stats": {"total": {"matches": 24, "wins": 15}, "online": {"matches": 10, "wins": 6},
			"solo": {"matches": 14, "wins": 9}, "chars": {"kyle": {"kos": 21}}, "difficulty_wins": {"hard": 5}},
	}
	var data := JSON.stringify(legacy, "", true, true)
	scribble(path, JSON.stringify({"format": "sdms-profile", "schema": 2, "sha256": SaveScript._digest(data), "data": data}))
	var s := boot()
	t.check(s.load_status == "ok" and s.profile["inventory"] == legacy["inventory"] and s.equipped() == legacy["equipped"],
		"pre-expansion rarities and equipped Legendary Noel load intact")
	var last: Dictionary = s.profile["last_crate"]
	t.check(s.username() == legacy["username"] and s.profile["coins"] == legacy["coins"]
		and s.profile["first_crate_opened"] and s.profile["crates_opened"] == 17
		and s.profile["daily_win_date"] == legacy["daily_win_date"] and last["char"] == "noel"
		and last["rarity"] == "legendary" and not last["duplicate"] and int(last["refund"]) == 0,
		"pre-expansion account, balance, daily bonus and crate history survive")
	var stats := s.stats()
	t.check(stats["total"]["wins"] == 15 and stats["online"]["wins"] == 6 and stats["solo"]["wins"] == 9
		and stats["chars"]["kyle"]["kos"] == 21 and stats["difficulty_wins"]["hard"] == 5, "legacy match statistics survive")
	var expected := s.profile.duplicate(true)
	for id: String in ["gavin", "isaiah", "logan"]:
		s.grant(id, "epic")
		expected["inventory"][id] = ["epic"]
	expected["revision"] += 1
	t.check(s.commit(), "the expanded inventory saves")
	s.free()
	s = boot()
	t.check(s.load_status == "ok" and s.profile == expected and s.owns("noel", "legendary"),
		"all six fighters persist after restart without changing existing progress")
	s.free()
