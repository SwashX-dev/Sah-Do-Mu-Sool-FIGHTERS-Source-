extends SceneTree
## Compile the external live observer and exercise its shop and save assertions
## before publishing. The real old binaries still run in the post-release jobs.

const Files = preload("res://Scripts/meta/user_files.gd")
const Smoke = preload("res://Scripts/update/smoke_test.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not Files.is_temporary() or not Files.base().begins_with("user://test_runs/"):
		print("FAIL expected a disposable test profile")
		quit(1)
		return
	var path := ProjectSettings.globalize_path("res://").path_join("../Tools/build/previous_client/driver.gd").simplify_path()
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(path)
	if script.source_code.is_empty() or script.reload() != OK:
		print("FAIL could not compile the live updater observer")
		quit(1)
		return
	var probe: Node = script.new()
	probe._events = Files.base() + "events.txt"
	probe._snapshot = Files.base() + "seed.json"
	probe._previous = "1.1.1"
	probe._expected = "1.1.2"
	var passed := _check_reload(probe)
	probe.free()
	print(("PASS " if passed else "FAIL ") + "1.1.1 shop receipts and schema 3 save survive repeated loads")
	quit(0 if passed else 1)


func _check_reload(probe: Node) -> bool:
	var save := root.get_node("Save")
	var settings := root.get_node("Settings")
	var controls := root.get_node("Controls")
	if save.dir != Files.base() or settings.dir != Files.base() or controls.dir != Files.base():
		return false
	save.profile.coins = 12345
	save.grant("kyle", "rare")
	if not probe._seed_expansion(save, controls) or not settings.save_file() or not controls.save_bindings() \
			or not save.commit() or not probe._seed_snapshot(save, settings, controls):
		return false
	for _i in 3:
		save.load_profile()
		settings.load_file()
		controls.load_bindings()
		if not probe._verify_profile(save, settings, controls):
			return false
	return true
