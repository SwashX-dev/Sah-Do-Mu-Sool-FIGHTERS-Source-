extends SceneTree
## Compile the external live observer and exercise its shop and save assertions
## before publishing. Hosted rehearsals and live checks use the real old binaries.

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
	# Keep the probe detached. Only the hosted, packaged client may execute its _ready().
	probe._previous = "2.2.0"
	for version: String in ["1.1.2", "2.0.0", "2.1.0"]:
		if OS.get_cmdline_user_args().has(version):
			probe._previous = version
	probe._expected = Smoke.RELEASE_VERSION
	_check(root.get_node("Updater").current_version() == Smoke.RELEASE_VERSION and probe.TITLES.has(Smoke.RELEASE_VERSION),
		"the observer and the self-check know this version")
	_check(_check_reload(probe), "%s purchases and progress survive migration and repeated loads" % probe._previous)
	_check(probe._verify_content(root.get_node("Content")), "the observer finds the content of this version")
	if _failed:
		print(FileAccess.get_file_as_string(probe._events))
	probe.free()
	Files.cleanup()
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
	if not probe._seed_expansion(save, controls) or not settings.save_file() or not controls.save_bindings():
		return false
	if probe._since(probe._previous, "2.0.0") and not probe._seed_legacy(save):
		return false
	if probe._since(probe._previous, "2.1.0") and not probe._seed_rivals(save):
		return false
	if probe._since(probe._previous, "2.2.0") and not probe._seed_beyond(save):
		return false
	if not save.commit() or not _write_previous(save, probe.SAVE_SCHEMAS[probe._previous]) or not probe._seed_snapshot(save, settings, controls):
		return false
	for _i in 3:
		save.load_profile()
		settings.load_file()
		controls.load_bindings()
		if not probe._verify_profile(save, settings, controls):
			return false
	return true


## Remove sections that did not exist in the previous save and recalculate the envelope checksum.
func _write_previous(save: Node, schema: int) -> bool:
	var old: Dictionary = save.profile.duplicate(true)
	old.schema = schema
	if schema < 6:
		for section: String in ["endless", "arenas"]:
			old.erase(section)
	if schema < 5:
		for section: String in ["achievements", "gifts", "promotions", "showcase", "minigames", "item_acquired", "founders_claimed_at", "rule_presets"]:
			old.erase(section)
	if schema == 3:
		for section: String in ["story", "custom_fighters", "mastery", "daily_login", "social", "voice", "patch_notes"]:
			old.erase(section)
	var data := JSON.stringify(old, "", true, true)
	var envelope := {"format": save.FORMAT, "schema": schema, "sha256": save._digest(data), "data": data}
	if not Files.write_atomic(save.dir + save.FILE, JSON.stringify(envelope)):
		return false
	save.profile = old
	return true
