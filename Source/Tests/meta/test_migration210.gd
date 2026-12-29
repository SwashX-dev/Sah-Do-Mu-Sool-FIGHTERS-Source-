extends SceneTree
## Synthetic profile written with the v2.0.0 save script, starting from the 1.1.2 fixture.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Exclusive = preload("res://Scripts/meta/exclusive.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const LEGACY := "res://Tests/meta/fixtures/profile-2.0.0.sav"
const PREVIOUS := "res://Tests/meta/fixtures/profile-1.1.2.sav"
const STAMP := 1_800_000_000
const SECTIONS := ["achievements", "gifts", "minigames", "promotions", "rule_presets", "showcase", "endless", "arenas"]

var t := Harness.new()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	t.check(Files.is_temporary(), "isolated profile directory")
	if Files.is_temporary():
		_upgrade("")
		_upgrade(".bak1")
		_upgrade(".pre-2.1.0")
		_blocked_archive()
		_round_trip()
		_bad_values()
	t.finish(self)


func _upgrade(source: String) -> void:
	var save := SaveScript.new()
	save.dir = Files.base() + "upgrade" + source + "/"
	DirAccess.make_dir_recursive_absolute(save.dir)
	var path := save.dir + SaveScript.FILE
	var original := Files.read_text(LEGACY)
	var previous := Files.read_text(PREVIOUS)
	var old := SaveScript._whole_numbers(SaveScript._read_document(LEGACY)) as Dictionary
	t.check(old.get("schema") == 4 and old.get("revision") == 5 and old.get("coins") == 7654, "valid schema 4 fixture")
	Files.write_checked(path + ".pre-2.0.0", previous)
	if source != "":
		Files.write_checked(path, "{broken")
	Files.write_checked(path + source, original)
	save.load_profile()
	var label := "2.0.0 from profile.sav" + source
	t.check(save.load_status == ("ok" if source == "" else "recovered") and save.profile.schema == SaveScript.SCHEMA
		and save.profile.revision == old.revision + 1, label + " upgrades once")
	var kept := save.profile.duplicate(true)
	for key: String in SECTIONS:
		t.check(kept.get(key) == {}, label + " initializes " + key)
		kept.erase(key)
	t.check(kept.get("founders_claimed_at") == 0 and kept.get("item_acquired") == {}, label + " invents no claims or dates")
	kept.erase("founders_claimed_at")
	kept.erase("item_acquired")
	kept.schema = old.schema
	kept.revision = old.revision
	t.check(kept == old, label + " preserves every previous field, including balances, receipts, stats and custom slots")
	var expected := save.profile.duplicate(true)
	save.load_profile()
	t.check(save.load_status == "ok" and save.profile == expected, label + " is stable on restart")
	t.check(save.commit() and save.commit() and Files.read_text(path + SaveScript.MIGRATION_BACKUP) == original
		and Files.read_text(path + ".pre-2.0.0") == previous, label + " keeps both archives intact through backup rotation")
	Files.remove_dir(save.dir)
	save.free()


func _blocked_archive() -> void:
	var save := SaveScript.new()
	save.dir = Files.base() + "blocked/"
	var path := save.dir + SaveScript.FILE
	var archive := path + SaveScript.MIGRATION_BACKUP
	DirAccess.make_dir_recursive_absolute(archive)
	Files.write_checked(archive + "/blocker", "test")
	var original := Files.read_text(LEGACY)
	Files.write_checked(path + ".bak1", original)
	save.load_profile()
	t.check(save.load_status == "migration_failed" and save.last_error == "migration_backup"
		and not FileAccess.file_exists(path) and Files.read_text(path + ".bak1") == original,
		"blocked archive leaves the only valid backup untouched and reports failed migration")
	Files.remove_dir(archive)
	t.check(save.commit() and Files.read_text(archive) == original and save.profile.revision == 6,
		"retry archives the validated 2.0.0 backup and upgrades once")
	Files.remove_dir(save.dir)
	save.free()


func _round_trip() -> void:
	var save := SaveScript.new()
	save.dir = Files.base() + "services/"
	DirAccess.make_dir_recursive_absolute(save.dir)
	Files.write_checked(save.dir + SaveScript.FILE, Files.read_text(LEGACY))
	save.load_profile()
	var data := save.profile
	var worn := {"outfit": "tank", "skin": "gold", "badge": "og", "nameplate": "og"}
	data.gear.kyle = worn.duplicate()
	data.loadouts.kyle[1] = worn.duplicate()
	data.custom_fighters.slots[2].gear = worn.duplicate()
	t.check(save.gear_for("kyle") == {"outfit": "tank", "skin": "gold"}, "unowned exclusives stay hidden without changing old gear")
	for item: String in Exclusive.items_for("og"):
		data.owned_items[item] = true
		data.item_acquired[item] = STAMP
	data.founders_claimed_at = STAMP
	data.favorites["cosmetic:badge:og"] = true
	data.tokens.merge({"char_gold": 5, "rarity_gold": 5})
	data.achievements = {"unlocked": {"solo": STAMP}, "weapons": {"staff": true}, "receipts": {"match:1": 1}}
	data.boss["claims"] = {"solo": true, "coop": false}
	data.promotions["synthetic".sha256_text()] = 1
	data.gifts = {"history": [{"tx": "example", "amount": 500}], "outbox": {"example": {"amount": 100}},
		"decisions": {"example": "accepted"}, "private": "synthetic\nmultiline\n"}
	data.minigames = {"wins": 1, "played": 3, "coins": 25, "modes": {"dodge": {"wins": 1, "played": 3, "best": 62}}}
	data.showcase = {"pins": ["solo"], "public_stats": false}
	data.rule_presets = {"Sparring": {"stocks": 3, "teams": [1, 2, 1, 2], "weapons": false}}
	data.story.stars["c6m15"] = 3
	var expected := data.duplicate(true)
	expected.revision += 1
	t.check(save.commit(), "commit combined rewards, gear and service data")
	save.load_profile()
	t.check(save.profile == expected, "all service data and original fields survive a disk round trip")
	t.check(save.profile.gifts.history[0].amount is int and save.profile.founders_claimed_at is int
		and save.profile.item_acquired["badge:og"] is int, "nested counts and timestamps stay integers")
	t.check(save.gear_for("kyle") == worn and save.profile.loadouts.kyle[1] == worn
		and Custom.local_build(save.profile.custom_fighters.slots[2], save.profile).get("gear") == worn,
		"badge and nameplate coexist with older equipment on roster, saved loadout and custom fighter")
	save.profile.owned_items.erase("badge:og")
	t.check(not save.gear_for("kyle").has("badge") and save.gear_for("kyle").get("nameplate") == "og",
		"ownership is per profile and category even with matching item ids")
	Files.remove_dir(save.dir)
	save.free()


func _bad_values() -> void:
	var data := SaveScript._new_profile()
	for key: String in SECTIONS:
		data[key] = []
	data.gear = {"kyle": {"badge": true, "nameplate": [], "outfit": "tank"}}
	data.loadouts = {"kyle": [{"badge": 2, "nameplate": {}, "extension": 42}]}
	data.item_acquired = {"badge:og": STAMP, "bad": -1, "fraction": 2.5, "": 42, "text": "invalid"}
	data.founders_claimed_at = -1
	var clean := SaveScript._clean(data)
	for key: String in SECTIONS:
		t.check(clean.get(key) == {}, key + " recovers from a malformed section")
	t.check(clean.gear.kyle == {"outfit": "tank"} and clean.loadouts.kyle[0] == {"extension": 42},
		"invalid badge and nameplate values are discarded without erasing other fields")
	t.check(clean.item_acquired == {"badge:og": STAMP} and clean.founders_claimed_at == 0, "invalid timestamps are discarded")
