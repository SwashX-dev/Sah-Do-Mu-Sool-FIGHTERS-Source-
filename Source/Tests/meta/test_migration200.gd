extends SceneTree
## Upgrades from files written by the real save code of each 1.x release (see fixtures/),
## plus the 19 ordinary rarities, the separate Grandmaster form and recovery from the migration archive.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const FIXTURES := "res://Tests/meta/fixtures/profile-%s.sav"
const RELEASES := ["1.0.0", "1.1.0", "1.1.1", "1.1.2"]
const OLD_ORDER := ["shattered", "cursed", "weakened", "worn", "standard", "uncommon", "rare", "epic", "legendary", "mythical", "celestial", "transcendent"]

var t := Harness.new()
var base := ""


func _initialize() -> void:
	run.call_deferred()


func boot(at: String) -> SaveScript:
	var s := SaveScript.new()
	s.dir = at
	s.load_profile()
	return s


func place(at: String, file: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(at)
	var f := FileAccess.open(at + file, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func envelope(data: Dictionary) -> String:
	var text := JSON.stringify(data, "", true, true)
	return JSON.stringify({"format": SaveScript.FORMAT, "schema": data["schema"], "sha256": SaveScript._digest(text), "data": text})


func run() -> void:
	await process_frame
	t.check(Files.is_temporary(), "tests use a throwaway directory")
	if not Files.is_temporary():
		t.finish(self)
		return
	base = Files.base() + "migration/"
	for release: String in RELEASES:
		_upgrade(release)
		_upgrade_from_backup(release)
	_archive_recovery()
	_rarities()
	_grandmaster()
	_sections()
	t.finish(self)


func _upgrade(release: String) -> void:
	var at := base + release + "/"
	var path := at + SaveScript.FILE
	var original := Files.read_text(FIXTURES % release)
	place(at, SaveScript.FILE, original)
	var old: Dictionary = SaveScript._whole_numbers(SaveScript._read_document(path))
	t.check(old["coins"] == 7654 and old["schema"] == (2 if release < "1.1.1" else 3), release + ": the fixture is a valid file of that release")
	var s := boot(at)
	t.check(s.load_status == "ok" and s.profile["schema"] == SaveScript.SCHEMA and s.profile["revision"] == old["revision"] + 1, release + ": upgrades once")
	t.check(Files.read_text(path + SaveScript.MIGRATION_BACKUP) == original and Files.read_text(path + ".bak1") == original, release + ": the exact old file is kept twice")
	var kept := true
	for key: String in old:
		if not key in ["schema", "revision", "stats"] and s.profile.get(key) != old[key]:
			kept = false
			print("  changed: ", key, " ", old[key], " -> ", s.profile.get(key))
	t.check(kept, release + ": every saved value is unchanged")
	var total: Dictionary = s.stats()["total"]
	t.check(total["wins"] == 1 and total["kos"] == 3 and total["damage"] == 340 and s.stats()["difficulty_wins"]["hard"] == 1, release + ": statistics are unchanged")
	var added := true
	for key: String in SaveScript.SECTIONS:
		added = added and s.profile.get(key) is Dictionary and (old.has(key) or (s.profile[key] as Dictionary).is_empty())
	t.check(added, release + ": the new sections start empty")
	t.check(not s.owns("mastergeorge") and s.owned_characters().size() == (old["inventory"] as Dictionary).size(), release + ": no fighter is given away")
	var after := s.profile.duplicate(true)
	s.free()
	for n in 2:
		s = boot(at)
		t.check(s.load_status == "ok" and s.profile == after, "%s: start %d changes nothing" % [release, n + 2])
		s.free()
	Files.remove_dir(at)


## The main file is damaged on first start, so the upgrade has to begin from an old backup.
func _upgrade_from_backup(release: String) -> void:
	var at := base + release + "-backup/"
	var original := Files.read_text(FIXTURES % release)
	place(at, SaveScript.FILE, original.left(original.length() / 2))
	place(at, SaveScript.FILE + ".bak1", original)
	var s := boot(at)
	t.check(s.load_status == "recovered" and s.profile["coins"] == 7654 and s.owns("kaden", "mythical") and s.equipped() == {"char": "kyle", "rarity": "epic"},
		release + ": upgrades from a backup when the main file is damaged")
	t.check(Files.read_text(at + SaveScript.FILE + SaveScript.MIGRATION_BACKUP) == original and Files.read_text(at + SaveScript.FILE + ".bak1") == original,
		release + ": the backup that was used is archived and not overwritten")
	s.free()
	Files.remove_dir(at)


## Main and both backups are lost. The archive from before the upgrade is better than an empty profile.
func _archive_recovery() -> void:
	for suffix: String in SaveScript.ARCHIVES:
		var at := base + "archive" + suffix + "/"
		var original := Files.read_text(FIXTURES % "1.1.0")
		for file: String in ["", ".bak1", ".bak2"]:
			place(at, SaveScript.FILE + file, "{broken")
		place(at, SaveScript.FILE + suffix, original)
		var s := boot(at)
		t.check(s.load_status == "recovered" and s.owns("noel", "legendary") and s.profile["coins"] == 7654, "with every other file lost, %s is used" % suffix)
		t.check(Files.read_text(at + SaveScript.FILE + suffix) == original, "%s itself stays unchanged" % suffix)
		s.free()
		Files.remove_dir(at)


func _rarities() -> void:
	var order := Array(SaveScript.RARITY_ORDER)
	t.check(order.size() == 19 and not order.has("grandmaster") and order.back() == "transcendent", "19 ordinary rarities, Transcendent stays the highest")
	t.check(order.filter(func(id: String) -> bool: return id in OLD_ORDER) == OLD_ORDER, "the twelve existing rarities keep their relative order")
	var content := root.get_node_or_null("/root/Content")
	if content != null:
		t.check(Array(content.call("rarity_ids")) == order, "the save and the rarity data agree: %s" % [content.call("rarity_ids")])
	var at := base + "rarities/"
	var s := boot(at)
	var shuffled := order.duplicate()
	shuffled.reverse()
	for id: String in shuffled:
		t.check(s.grant("natalie", id) and not s.grant("natalie", id), "natalie " + id + " is granted once")
	t.check(s.commit(), "all rarities save")
	s.free()
	s = boot(at)
	t.check(Array(s.owned_rarities("natalie")) == order, "all 19 survive a restart, weakest first")
	for id: String in ["jovanni", "annemarie", "younggeorge"]:
		t.check(s.grant(id, "ethereal") and s.owns(id, "ethereal"), id + " can be owned")
	s.equip("natalie", "divine")
	t.check(s.toggle_favorite("natalie", "divine") and s.equipped() == {"char": "natalie", "rarity": "divine"}, "new rarities can be equipped and marked as favorite")
	s.free()
	Files.remove_dir(at)


func _grandmaster() -> void:
	var at := base + "grandmaster/"
	var s := boot(at)
	var refused := true
	for id: String in SaveScript.RARITY_ORDER:
		refused = refused and not s.grant("mastergeorge", id)
	t.check(refused and not s.owns("mastergeorge"), "Master George refuses every ordinary rarity")
	t.check(not s.grant("noel", "grandmaster") and not s.grant("younggeorge", "grandmaster") and not s.grant("", "grandmaster"), "nobody else can be Grandmaster")
	t.check(s.grant("mastergeorge", "grandmaster") and not s.grant("mastergeorge", "grandmaster"), "his only form is granted once")
	s.equip("mastergeorge", "grandmaster")
	t.check(s.toggle_favorite("mastergeorge", "grandmaster"), "he can be a favorite")
	s.free()
	s = boot(at)
	t.check(s.owned_rarities("mastergeorge") == PackedStringArray(["grandmaster"]) and s.equipped() == {"char": "mastergeorge", "rarity": "grandmaster"}
		and s.is_favorite("mastergeorge", "grandmaster"), "he survives a restart")
	s.free()
	Files.remove_dir(at)
	place(at, SaveScript.FILE, envelope({"schema": 4, "revision": 3, "username": "Edited", "coins": 5,
		"inventory": {"noel": ["standard", "grandmaster"], "mastergeorge": ["transcendent"], "kyle": ["divine"]},
		"equipped": {"char": "mastergeorge", "rarity": "transcendent"}}))
	s = boot(at)
	t.check(not s.owns("mastergeorge") and s.owned_rarities("noel") == PackedStringArray(["standard"]) and s.owns("kyle", "divine")
		and s.equipped() == SaveScript.STARTER, "impossible forms in a file are dropped without touching the rest")
	s.free()
	Files.remove_dir(at)


## What the 2.0.0 services store must come back exactly, at any depth.
func _sections() -> void:
	var at := base + "sections/"
	var s := boot(at)
	var stored := {
		"story": {"stars": {"c1_m01": 3, "c3_m15": 1}, "flags": {"rival": "spared"}, "secret": true},
		"boss": {"records": {"survival": 91.5}, "badges": ["iron"]},
		"custom_fighters": {"active": 2, "slots": [null, {"name": "Test"}, {"name": "Ka\u00ebl", "stats": {"jump": 6}}, null, null]},
		"mastery": {"xp": {"kyle": 550}, "receipts": {"story:a:1": {"sequence": 1, "xp": 200}}},
		"daily_login": {"last": 20815, "days": [20814, 20815], "claims": 2},
		"social": {"muted": {"0123456789abcdef": true}}, "voice": {"input": 0.75}, "patch_notes": {"seen": "2.0.0"},
	}
	for key: String in stored:
		s.profile[key] = (stored[key] as Dictionary).duplicate(true)
	s.profile["gear"] = {"kyle": {"icon": "mastery_kyle", "frame": "mastery_kyle", "title": "mastery_kyle", "intro": "salute", "trail": 5}}
	t.check(s.commit(), "2.0.0 sections save")
	s.free()
	s = boot(at)
	for key: String in stored:
		t.check(s.profile[key] == stored[key], key + " survives a restart")
	t.check(s.gear_for("kyle") == {"icon": "mastery_kyle", "frame": "mastery_kyle", "title": "mastery_kyle", "intro": "salute"}, "new equipment slots survive, damaged values do not")
	s.free()
	Files.remove_dir(at)
	place(at, SaveScript.FILE, envelope({"schema": 4, "revision": 1, "story": [], "mastery": 5, "custom_fighters": "x", "social": null}))
	s = boot(at)
	t.check(s.load_status == "ok" and s.profile["story"] == {} and s.profile["mastery"] == {} and s.profile["custom_fighters"] == {} and s.profile["social"] == {},
		"damaged sections fall back to empty ones")
	s.free()
	Files.remove_dir(at)
