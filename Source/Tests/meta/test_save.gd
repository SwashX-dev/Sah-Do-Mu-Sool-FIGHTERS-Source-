extends SceneTree
## Persistence across restarts, damaged files, migration, settings file.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const SettingsScript = preload("res://Scripts/core/settings.gd")
const Files = preload("res://Scripts/meta/user_files.gd")

class ReplaceFailureSave extends SaveScript:
	var fail_replace := false
	func _promote(pending: String, path: String) -> bool:
		return false if fail_replace else super._promote(pending, path)

## Holds one file open during the rename, as a virus scanner does. Windows then refuses to move or delete it.
class ScannedSave extends SaveScript:
	var target := ""
	var held_tries := 0
	var remove_main := false
	func _promote(pending: String, path: String) -> bool:
		if held_tries <= 0:
			return super._promote(pending, path)
		held_tries -= 1
		if remove_main:
			# The same end state on every system: the old file is gone and the new one did not move.
			DirAccess.remove_absolute(path)
			return false
		var handle := FileAccess.open(pending if target == "pending" else path, FileAccess.READ)
		var ok := super._promote(pending, path)
		handle.close()
		return ok

var t := Harness.new()
var dir := ""


func _initialize() -> void:
	run.call_deferred()


func boot(at: String = "") -> SaveScript:
	var s := SaveScript.new()
	s.dir = dir if at == "" else at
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
	_expansion_migration()
	_failed_writes()
	_migration_failure()
	_future_schema()
	_types_and_stats()
	_conflict_guards()
	_held_files()
	await _exclusive_reader()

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


func _envelope(data: Dictionary) -> String:
	var text := JSON.stringify(data, "", true, true)
	return JSON.stringify({"format": SaveScript.FORMAT, "schema": data.get("schema", 1), "sha256": SaveScript._digest(text), "data": text})


func _fixture_dir(name: String) -> String:
	var at := dir + name + "/"
	DirAccess.make_dir_recursive_absolute(at)
	return at


func _expansion_migration() -> void:
	var at := _fixture_dir("expansion")
	var path := at + SaveScript.FILE
	var legacy := {
		"schema": 2, "revision": 71, "username": "Fixture111", "coins": 54321,
		"inventory": {"noel": ["standard", "legendary"], "nolan": ["shattered", "worn", "celestial", "transcendent"]},
		"equipped": {"char": "noel", "rarity": "legendary"},
		"first_crate_opened": true, "crates_opened": 18, "daily_win_date": "2026-12-26",
		"last_crate": {"char": "nolan", "rarity": "celestial", "transaction_id": "crate:18", "receipt": {"price": 5000}},
		"gear": {"noel": {"outfit": "tank", "skin": "gold", "extension": {"v": 1}}},
		"loadouts": {"noel": [{"outfit": "tank"}, {"skin": "gold"}, {"animation": "traditional", "extra": {"pose": 2}}]},
		"owned_items": {"outfit:tank": true, "skin:gold": true}, "tokens": {"char_bronze": 3, "protection": 2, "future_token": 4},
		"pity": {"rare": 9, "epic": 24, "extension": {"version": 4}}, "favorites": {"nolan:celestial": true},
		"tutorial": {"completed": ["movement", 2], "rewarded": true, "receipt": {"coins": 100, "id": "tutorial:1"}},
		"lounge": {"pending": {"round:7": {"phase": "locked", "stake": 200}}, "receipts": {"round:6": {"payout": 300}}},
		"rules": {"teams": [1, 2, 1, 2, 1, 2], "arena": "dojo", "extension": {"timer": 90}},
		"shop_sequence": 991, "shop_transactions": {"shop:991": {"item": "token:protection", "price": 900}},
		"stats": {"total": {"wins": 9, "damage_taken": 750, "future_counter": 17}, "chars": {"noel": {"pickups": 7, "extra": {"count": 3}}},
			"difficulty_wins": {"future_level": 2}, "extension": {"seasons": [1, 2]}},
		"future_account": {"id": "synthetic", "progress": [2, 3]},
	}
	var original := _envelope(legacy)
	scribble(path, original)
	var s := boot(at)
	t.check(s.load_status == "ok" and s.profile["schema"] == SaveScript.SCHEMA and s.profile["revision"] == 72, "schema 2 upgrades to the current schema exactly once")
	t.check(Files.read_text(path + SaveScript.MIGRATION_BACKUP) == original, "migration preserves the exact old envelope before replacing it")
	for key: String in ["username", "coins", "inventory", "equipped", "first_crate_opened", "crates_opened", "daily_win_date", "last_crate",
		"gear", "loadouts", "owned_items", "tokens", "pity", "favorites", "tutorial", "lounge", "rules", "shop_sequence", "shop_transactions", "future_account"]:
		t.check(s.profile[key] == legacy[key], "migration retains " + key)
	t.check(s.stats()["total"]["future_counter"] == 17 and s.stats()["chars"]["noel"]["extra"]["count"] == 3
		and s.stats()["extension"] == legacy["stats"]["extension"], "unknown nested statistics survive migration")
	var expected := s.profile.duplicate(true)
	s.free()
	for iteration: int in 3:
		s = boot(at)
		t.check(s.profile == expected, "repeated load %d changes no balance, reward, receipt or revision" % iteration)
		s.free()
	s = boot(at)
	var gear := s.gear_for("noel")
	gear["outfit"] = "hoodie"
	t.check(s.gear_for("noel") == {"outfit": "tank", "skin": "gold"} and s.gear_for("missing").is_empty(), "gear accessor returns independent strings with safe defaults")
	t.check(s.toggle_favorite("nolan", "celestial") and not s.is_favorite("nolan", "celestial"), "favorite removal reports successful persistence")
	t.check(s.toggle_favorite("nolan", "transcendent") and s.is_favorite("nolan", "transcendent"), "expanded rarity favorites persist")
	t.check(not s.toggle_favorite("owen", "epic"), "an unowned variant cannot be favorited")
	t.check(s.commit() and s.commit() and Files.read_text(path + SaveScript.MIGRATION_BACKUP) == original, "rotating saves never replace the migration archive")
	s.free()
	s = boot(at)
	t.check(s.is_favorite("nolan", "transcendent") and s.owned_rarities("nolan") == PackedStringArray(["shattered", "worn", "celestial", "transcendent"]), "four new rarity tiers survive restart")
	s.free()
	Files.remove_dir(at)


func _failed_writes() -> void:
	var at := _fixture_dir("failure")
	var path := at + SaveScript.FILE
	var s := ReplaceFailureSave.new()
	s.dir = at
	s.load_profile()
	s.profile["coins"] = 1000
	s.profile["tokens"] = {"protection": 2}
	t.check(s.commit(), "transaction failure fixture saves")
	var before := s.profile.duplicate(true)
	var original := Files.read_text(path)
	s.fail_replace = true
	s.profile["coins"] = 700
	s.profile["tokens"]["protection"] = 1
	s.profile["owned_items"] = {"outfit:tank": true}
	s.profile["shop_sequence"] = 1
	s.profile["shop_transactions"] = {"shop:1": {"item": "outfit:tank", "price": 300}}
	s.profile["tutorial"]["rewarded"] = true
	var attempted := _envelope(s.profile)
	t.check(not s.commit() and s.last_error == "replace" and s.profile["revision"] == before["revision"], "failed promotion does not advance the transaction revision")
	s.profile = before.duplicate(true)
	s._process(30.0)
	t.check(Files.read_text(path) == original, "failed transaction and caller rollback leave the committed file unchanged")
	t.check(not s.toggle_favorite("noel", "standard") and not s.is_favorite("noel", "standard"), "failed favorite persistence rolls back")
	s.set_username("Unsaved")
	t.check(s.username() == before["username"], "failed account change rolls back")
	s.free()
	var reopened := boot(at)
	t.check(reopened.profile == before, "restart restores the whole committed transaction without a second reward")
	reopened.free()
	# Simulate a process dying before it could remove an uncommitted staging file.
	scribble(path + ".pending.abandoned", attempted)
	scribble(path, "{broken")
	reopened = boot(at)
	t.check(reopened.profile["coins"] == 1000 and reopened.profile["tokens"]["protection"] == 2
		and not reopened.profile["tutorial"]["rewarded"], "recovery ignores a complete but uncommitted transaction staging file")
	reopened.free()
	Files.remove_dir(at)

	# An actual filesystem backup failure must abort before replacing the main file.
	at = _fixture_dir("backup_failure")
	path = at + SaveScript.FILE
	reopened = boot(at)
	original = Files.read_text(path)
	DirAccess.make_dir_absolute(path + ".bak1")
	scribble(path + ".bak1/blocker", "test")
	reopened.profile["coins"] = 400
	t.check(not reopened.commit() and reopened.last_error == "backup" and Files.read_text(path) == original, "backup write failure preserves the committed main file")
	Files.remove_dir(path + ".bak1")
	t.check(reopened.commit(), "a failed write can be retried after the filesystem recovers")
	reopened.free()
	reopened = boot(at)
	t.check(reopened.profile["coins"] == 400, "retry commits the change once")
	reopened.free()
	Files.remove_dir(at)


func _migration_failure() -> void:
	var at := _fixture_dir("migration_failure")
	var path := at + SaveScript.FILE
	var legacy := _envelope({"schema": 2, "revision": 8, "username": "Legacy", "coins": 1200, "tutorial": {"rewarded": true}})
	scribble(path, legacy)
	DirAccess.make_dir_absolute(path + SaveScript.MIGRATION_BACKUP)
	scribble(path + SaveScript.MIGRATION_BACKUP + "/blocker", "test")
	var s := boot(at)
	t.check(s.load_status == "migration_failed" and s.last_error == "migration_backup" and Files.read_text(path) == legacy,
		"migration refuses to replace the source when the pre-migration backup fails")
	t.check(s.profile["coins"] == 1200 and s.profile["tutorial"]["rewarded"], "failed migration retains in-memory progress and reward flags")
	Files.remove_dir(path + SaveScript.MIGRATION_BACKUP)
	t.check(s.commit() and Files.read_text(path + SaveScript.MIGRATION_BACKUP) == legacy, "migration retry first creates a verified archive")
	s.free()
	Files.remove_dir(at)


func _future_schema() -> void:
	var at := _fixture_dir("future")
	var path := at + SaveScript.FILE
	var future := _envelope({"schema": 99, "revision": 90, "username": "Future", "coins": 1900, "future_inventory": {"item": true}})
	scribble(path, future)
	var s := boot(at)
	s.profile["coins"] = 0
	t.check(s.load_status == "unsupported" and not s.commit() and Files.read_text(path) == future, "a future schema is never downgraded, reset or overwritten")
	s.free()
	DirAccess.rename_absolute(path, path + ".bak1")
	scribble(path, "broken")
	s = boot(at)
	t.check(s.load_status == "unsupported" and not s.commit() and Files.read_text(path + ".bak1") == future,
		"future-schema recovery copies are protected too")
	s.free()
	Files.remove_dir(at)


func _types_and_stats() -> void:
	var cleaned := SaveScript._clean({"coins": -70, "tokens": {"protection": -1, "char_gold": "3", "char_silver": 2.9},
		"gear": {"noel": {"outfit": 5, "skin": "gold"}}, "loadouts": {"noel": [null]}, "owned_items": [], "favorites": [],
		"pity": {"rare": INF, "epic": -5}, "tutorial": {"completed": ["movement", "movement", 2.0, 2, null, {}, -1], "rewarded": true},
		"lounge": [], "rules": 5, "stats": {"total": {"wins": NAN, "losses": -6, "damage": 1e40}}})
	t.check(cleaned["coins"] == 0 and cleaned["tokens"] == {"protection": 0, "char_gold": 0, "char_silver": 2}
		and cleaned["pity"] == {"rare": 0, "epic": 0}, "invalid balances, token counts and pity counters are normalized without rewards")
	t.check(cleaned["gear"]["noel"] == {"skin": "gold"} and cleaned["loadouts"]["noel"] == [{}, {}, {}]
		and cleaned["owned_items"].is_empty() and cleaned["favorites"].is_empty(), "invalid customization containers have usable defaults")
	t.check(cleaned["tutorial"]["completed"] == ["movement", 2] and cleaned["tutorial"]["rewarded"]
		and cleaned["lounge"].is_empty() and cleaned["rules"].is_empty(), "tutorial ids deduplicate without resetting completion or replaying rewards")
	t.check(cleaned["stats"]["total"]["wins"] == 0 and cleaned["stats"]["total"]["losses"] == 0
		and cleaned["stats"]["total"]["damage"] == SaveScript.COUNTER_LIMIT, "nonfinite and overflowing statistics cannot wrap around")
	var partial := SaveScript._migrate({"schema": 1, "first_crate": false, "first_crate_opened": true})
	t.check(partial["first_crate_opened"] and SaveScript._migrate(partial) == partial, "partially migrated first-crate flags are idempotent")

	var at := _fixture_dir("stats")
	var s := boot(at)
	s.profile["stats"]["total"]["future_counter"] = 9
	var result := {"mode": "solo", "local_slot": 4, "winner": 1, "winner_team": 2, "duration_ticks": 1200, "difficulty": "expert", "players": [
		{"char": "noel"}, {"char": "kyle", "team": 2}, {"char": "kaden"}, {"char": "nolan"},
		{"char": "jonathan", "team": 2, "kos": 2, "falls": 1, "damage": 400, "damage_taken": 250, "damage_avoided": 80, "combos": 3, "ult_uses": 1, "pickups": 2},
		{"char": "owen"}]}
	s.record_match(result)
	var total: Dictionary = s.stats()["total"]
	t.check(total["wins"] == 1 and total["damage_taken"] == 250 and total["damage_avoided"] == 80 and total["combos"] == 3
		and total["ult_uses"] == 1 and total["pickups"] == 2 and total["future_counter"] == 9, "six-player teammate victories retain every expanded statistic")
	t.check(s.stats()["difficulty_wins"]["expert"] == 1 and s.stats()["chars"]["jonathan"]["wins"] == 1, "team wins update character and difficulty records")
	result["winner_team"] = 0
	result["players"][4]["team"] = 0
	s.record_match(result)
	t.check(s.stats()["total"]["losses"] == 1, "team zero is independent FFA, never an allied win")
	var before := s.profile.duplicate(true)
	s.record_match({"mode": "solo", "players": "invalid"})
	s.record_match({"mode": "solo", "players": [null]})
	result["reason"] = "no_contest"
	s.record_match(result)
	t.check(s.profile == before, "invalid and no-contest results cannot change statistics")
	t.check(s.commit(), "expanded statistics commit together")
	before = s.profile.duplicate(true)
	s.free()
	s = boot(at)
	t.check(s.profile == before, "expanded and unknown statistics survive restart")
	s.free()
	Files.remove_dir(at)

	t.check(Files._is_utf8("Kaël世界".to_utf8_buffer()) and not Files._is_utf8(PackedByteArray([0xE0, 0x80, 0x80]))
		and not Files._is_utf8(PackedByteArray([0xED, 0xA0, 0x80])) and not Files._is_utf8(PackedByteArray([0xF4, 0x90, 0x80, 0x80])),
		"damaged UTF-8 is rejected before decoding, including overlong/surrogate/out-of-range sequences")


func _conflict_guards() -> void:
	var at := _fixture_dir("conflicts")
	var path := at + SaveScript.FILE
	var s := boot(at)
	var other := s.profile.duplicate(true)
	other["coins"] = 80
	scribble(path, _envelope(other))
	t.check(not s.commit() and s.last_error == "conflict" and not s.commit(), "a changed main file conflicts even when its revision is unchanged")
	s.load_profile()
	t.check(s.profile["coins"] == 80 and s.commit(), "explicit reload permits saving the latest profile")
	var lock_path := path + ".lock"
	var owner := Files.acquire_lock(lock_path)
	t.check(owner != "" and not s.commit() and s.last_error == "busy", "a live writer holds an exclusive commit lock")
	t.check(Files.acquire_lock(lock_path) == "", "a second writer cannot replace a live lock directory")
	if OS.get_name() == "Windows":
		t.check(DirAccess.remove_absolute(lock_path.path_join(owner)) != OK, "a second writer cannot reclaim an open Windows token even if the PID looks dead")
	Files.release_lock(lock_path, owner)
	t.check(s.commit(), "a blocked commit succeeds after the other writer releases its lock")
	DirAccess.make_dir_absolute(lock_path)
	scribble(lock_path + "/owner_2147483647_0123456789abcdef", "save-lock")
	t.check(s.commit(), "a lock left by a dead process is recovered without interrupting any process")
	DirAccess.make_dir_absolute(lock_path)
	t.check(s.commit(), "a crash halfway through releasing a lock cannot block future saves")
	DirAccess.remove_absolute(path)
	t.check(not s.commit() and s.last_error == "conflict", "a deleted main file cannot be silently replaced by an older open instance")
	s.free()
	Files.remove_dir(at)

func _held_files() -> void:
	for target: String in ["pending", "main", "removed"]:
		var at := _fixture_dir("held_" + target)
		var path := at + SaveScript.FILE
		var s := ScannedSave.new()
		s.dir = at
		s.load_profile()
		s.target = target
		s.remove_main = target == "removed"
		s.profile["coins"] = 500
		t.check(s.commit(), target + ": held-file fixture saves")
		var original := Files.read_text(path)
		s.held_tries = 2
		s.profile["coins"] = 450
		t.check(s.commit() and s.profile["coins"] == 450 and not s._conflict, target + ": a file held for a moment only delays the save")
		original = Files.read_text(path)
		var before := s.profile.duplicate(true)
		if target != "main":
			s.held_tries = SaveScript.HELD_TRIES
			s.remove_main = true
			s.profile["coins"] = 100
			t.check(not s.commit() and s.last_error == "replace" and Files.read_text(path) == original, target + ": a save that cannot finish puts the committed file back")
			s.profile = before.duplicate(true)
		s.profile["coins"] = 300
		t.check(s.commit() and s.last_error == "", target + ": the next save works, without a false conflict")
		s.free()
		var reopened := boot(at)
		t.check(reopened.load_status == "ok" and reopened.profile["coins"] == 300, target + ": restart loads the main file, not a backup")
		reopened.free()
		Files.remove_dir(at)


## Another program opens the profile and refuses to share it. Only Windows locks files in this way.
func _exclusive_reader() -> void:
	if OS.get_name() != "Windows":
		return
	var at := _fixture_dir("exclusive")
	var path := at + SaveScript.FILE
	var s := boot(at)
	var conflicts := [0]
	s.save_conflict.connect(func() -> void: conflicts[0] += 1)
	var marker := at + "held.txt"
	# Keep the handle until the assertion has actually run. A fixed sleep
	# can expire during a scheduling pause on busy hosted Windows runners.
	var release := at + "release.txt"
	var script := "$ErrorActionPreference='Stop'; $f=[IO.File]::Open('%s','Open','Read','None'); " % ProjectSettings.globalize_path(path).replace("'", "''")
	script += "try { [IO.File]::WriteAllText('%s','x'); " % ProjectSettings.globalize_path(marker).replace("'", "''")
	script += "$end=[DateTime]::UtcNow.AddSeconds(60); while (![IO.File]::Exists('%s') -and [DateTime]::UtcNow -lt $end) { Start-Sleep -Milliseconds 40 } } " % ProjectSettings.globalize_path(release).replace("'", "''")
	script += "finally { $f.Close(); [IO.File]::Delete('%s') }" % ProjectSettings.globalize_path(marker).replace("'", "''")
	var pid := OS.create_process("powershell.exe", ["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", script])
	var deadline := Time.get_ticks_msec() + 45000
	while pid > 0 and not FileAccess.file_exists(marker) and Time.get_ticks_msec() < deadline:
		await create_timer(0.05).timeout
	var held := FileAccess.file_exists(marker)
	t.check(held, "exclusive reader is ready before the commit")
	s.profile["coins"] = 70
	var saved := s.commit()
	scribble(release, "done")
	t.check(held and not saved and s.last_error == "held" and conflicts[0] == 0, "a locked profile is reported as held, never as another copy of the game (error=%s)" % s.last_error)
	deadline = Time.get_ticks_msec() + 15000
	while FileAccess.file_exists(marker) and Time.get_ticks_msec() < deadline:
		await create_timer(0.05).timeout
	t.check(not FileAccess.file_exists(marker), "reader released its handle")
	t.check(s.commit() and conflicts[0] == 0, "saving works again as soon as the other program lets go")
	s.free()
	s = boot(at)
	t.check(s.load_status == "ok" and s.profile["coins"] == 70, "the profile saved after the lock survives a restart")
	s.free()
	Files.remove_dir(at)
