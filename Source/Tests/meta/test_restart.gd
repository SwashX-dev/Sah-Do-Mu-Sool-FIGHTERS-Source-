extends SceneTree
## Persistence across two real processes. Run twice with the same profile:
##   Tools/gd.sh test res://Tests/meta/test_restart.gd --profile=restart_test write
##   Tools/gd.sh test res://Tests/meta/test_restart.gd --profile=restart_test read
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")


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
		settings.call("set_value", "sfx_volume", 0.4)
		t.check(eco.call("coins") == 777, "written")
	else:
		t.check(eco.call("coins") == 777 and save.call("equipped") == {"char": "kaden", "rarity": "legendary"}, "coins and equipped character survive a new process")
		t.check(is_equal_approx(settings.call("get_value", "sfx_volume"), 0.4), "a setting changed just before quitting was saved")
		Files.remove_dir(Files.base())
	t.finish(self)
