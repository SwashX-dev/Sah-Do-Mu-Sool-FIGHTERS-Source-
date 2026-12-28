extends SceneTree
## Persistence across two real processes. Run twice with the same profile:
##   Tools/gd.sh test res://Tests/meta/test_restart.gd --profile=restart_test write
##   Tools/gd.sh test res://Tests/meta/test_restart.gd --profile=restart_test read
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var t := Harness.new()
	var save := root.get_node("/root/Save")
	var eco := root.get_node("/root/Economy")
	var settings := root.get_node("/root/Settings")
	var args := OS.get_cmdline_user_args()
	if not Files.base().begins_with("user://profiles/"):
		print("PASS skipped: needs --profile=NAME and write or read")
		quit(0)
		return
	if args.has("write"):
		save.profile["coins"] = 777
		save.call("grant", "kaden", "legendary")
		save.call("equip", "kaden", "legendary")
		save.call("grant", "jonathan", "transcendent")
		save.profile["gear"] = {"kaden": {"outfit": "tank", "skin": "gold"}}
		save.profile["loadouts"] = {"kaden": [{"outfit": "tank"}, {"skin": "gold"}, {}]}
		save.profile["owned_items"] = {"outfit:tank": true, "skin:gold": true}
		save.profile["tokens"] = {"protection": 3}
		save.profile["pity"] = {"rare": 9, "epic": 24}
		save.profile["favorites"] = {"jonathan:transcendent": true}
		save.profile["tutorial"] = {"completed": ["movement", "combat"], "rewarded": true}
		save.profile["lounge"] = {"receipts": {"round:7": {"settled": true, "payout": 200}}}
		save.profile["shop_sequence"] = 3
		save.profile["shop_transactions"] = {"shop:3": {"item": "token:protection", "price": 900}}
		save.profile["last_crate"] = {"transaction_id": "crate:9", "char": "jonathan", "rarity": "transcendent"}
		save.profile["crates_opened"] = 9
		save.profile["stats"]["total"]["damage_taken"] = 230
		t.check(save.call("commit"), "expansion progress committed atomically")
		settings.call("set_value", "sfx_volume", 0.4)
		t.check(eco.call("coins") == 777, "written")
	else:
		t.check(eco.call("coins") == 777 and save.call("equipped") == {"char": "kaden", "rarity": "legendary"}, "coins and equipped character survive a new process")
		t.check(save.profile["schema"] == SaveScript.SCHEMA and save.call("owns", "jonathan", "transcendent")
			and save.call("gear_for", "kaden") == {"outfit": "tank", "skin": "gold"}, "new fighter, rarity and equipment survive a new process")
		t.check(save.profile["tokens"]["protection"] == 3 and save.profile["pity"] == {"rare": 9, "epic": 24}
			and save.profile["tutorial"]["rewarded"] and save.call("is_favorite", "jonathan", "transcendent"), "consumables, pity and one-time tutorial reward survive a new process")
		t.check(save.profile["shop_sequence"] == 3 and save.profile["shop_transactions"]["shop:3"]["price"] == 900
			and save.profile["last_crate"]["transaction_id"] == "crate:9" and save.profile["crates_opened"] == 9
			and save.profile["lounge"]["receipts"]["round:7"]["settled"] and save.profile["stats"]["total"]["damage_taken"] == 230,
			"all service receipts and expanded statistics survive a new process")
		var before: Dictionary = save.profile.duplicate(true)
		save.call("load_profile")
		t.check(save.profile == before and eco.call("coins") == 777, "repeated loading grants no duplicate coins or items")
		t.check(is_equal_approx(settings.call("get_value", "sfx_volume"), 0.4), "a setting changed just before quitting was saved")
		Files.remove_dir(Files.base())
	t.finish(self)
