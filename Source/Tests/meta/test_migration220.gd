extends SceneTree
## A profile with the same envelope and sections as the 2.1 writer.
const SaveScript := preload("res://Scripts/meta/save.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Harness := preload("res://Tests/meta/harness.gd")
var t := Harness.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	t.check(Files.is_temporary(), "only use disposable directories")
	if Files.is_temporary():
		for source in ["", ".bak1", ".bak2", ".tmp"]:
			_upgrade(source)
	t.finish(self)


func _upgrade(source: String) -> void:
	var save := SaveScript.new()
	save.dir = Files.base() + "v21" + source + "/"
	DirAccess.make_dir_recursive_absolute(save.dir)
	var path := save.dir + SaveScript.FILE
	var previous := Files.read_text("res://Tests/meta/fixtures/profile-2.0.0.sav")
	var old := SaveScript._clean(SaveScript._decode_document(previous))
	old.erase("endless")
	old.erase("arenas")
	old.schema = 5
	old.revision = 27
	old.founders_claimed_at = 1800000000
	old.gear.kyle = {"badge":"og", "nameplate":"og", "outfit":"tank"}
	old.owned_items["badge:og"] = true
	old.owned_items["nameplate:og"] = true
	old.achievements = {"unlocked":{"solo":1800000000}, "receipts":{"match:92":1}}
	old.promotions = {"fixture".sha256_text():1}
	old.gifts = {"history":[{"tx":"sample", "amount":500}]}
	old.showcase = {"pins":["solo"], "public_stats":false}
	old.minigames = {"played":12, "wins":4}
	old.story.stars["c6m15"] = 3
	old.inventory.mastergeorge = ["grandmaster"]
	old.inventory.noel = Array(SaveScript.RARITY_ORDER)
	var body := JSON.stringify(old)
	var envelope := JSON.stringify({"format":SaveScript.FORMAT, "schema":5, "sha256":SaveScript._digest(body), "data":body})
	Files.write_checked(path + ".pre-2.1.0", previous)
	Files.write_checked(path + source, envelope)
	save.load_profile()
	var label := "2.1.0 " + source
	t.check(save.load_status == ("ok" if source.is_empty() else "recovered"), label + " loads")
	t.check(Files.read_text(path + ".pre-2.2.0") == envelope, label + " exact pre-upgrade archive")
	t.check(Files.read_text(path + ".pre-2.1.0") == previous, label + " previous archive retained")
	old.schema = 6
	old.revision += 1
	old.endless = {}
	old.arenas = {}
	t.check(save.profile == old, label + " all fields preserved including custom slots and claims")
	save.load_profile()
	t.check(save.profile == old, label + " second boot does not repeat the migration")
	Files.remove_dir(save.dir)
	save.free()
