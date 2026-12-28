extends SceneTree
## Compile the external live observer and exercise its shop and save assertions
## before publishing. The real old binaries still run in the post-release jobs.

const Files = preload("res://Scripts/meta/user_files.gd")
const Smoke = preload("res://Scripts/update/smoke_test.gd")

var _failed := false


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
	probe._previous = "1.1.2"
	probe._expected = "2.0.0"
	probe.name = "Probe"
	root.add_child(probe) # _ready refuses to run outside GitHub's machines and asks to quit, the checks below still run.
	_check(root.get_node("Updater").current_version() == Smoke.RELEASE_VERSION and probe.TITLES.has(Smoke.RELEASE_VERSION),
		"the observer and the self-check know this version")
	_check(_check_reload(probe), "1.1.2 purchases and a schema 3 save survive the migration and repeated loads")
	_check(probe._verify_content(), "the observer finds the content of this version")
	if _failed:
		print(FileAccess.get_file_as_string(probe._events))
	probe.free()
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	_failed = _failed or not ok


func _check_reload(probe: Node) -> bool:
	var save := root.get_node("Save")
	var settings := root.get_node("Settings")
	var controls := root.get_node("Controls")
	if save.dir != Files.base() or settings.dir != Files.base() or controls.dir != Files.base():
		return false
	save.profile.coins = 12345
	save.grant("kyle", "rare")
	if not probe._seed_expansion(save, controls) or not settings.save_file() or not controls.save_bindings() \
			or not save.commit() or not _write_schema_3(save) or not probe._seed_snapshot(save, settings, controls):
		return false
	for _i in 3:
		save.load_profile()
		settings.load_file()
		controls.load_bindings()
		if not probe._verify_profile(save, settings, controls):
			return false
	return true


## Puts the same profile on disk the way 1.1.2 wrote it: schema 3, without the sections and gear slots of 2.0.
func _write_schema_3(save: Node) -> bool:
	var old: Dictionary = save.profile.duplicate(true)
	old.schema = 3
	for section: String in ["story", "custom_fighters", "mastery", "daily_login", "social", "voice", "patch_notes"]:
		old.erase(section)
	var data := JSON.stringify(old, "", true, true)
	var envelope := {"format": save.FORMAT, "schema": 3, "sha256": save._digest(data), "data": data}
	if not Files.write_atomic(save.dir + save.FILE, JSON.stringify(envelope)):
		return false
	save.profile = old
	return true
