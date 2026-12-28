extends Node
## Temporary autoload in a disposable copy of each release. The real boot scene
## discovers the update and opens its own prompt. No feed or updater is mocked.

const TITLES := {
	"1.1.0": "Character Expansion Pack & Ultimate Update",
	"1.1.1": "Sah Do Mu Sool: FIGHTERS — The Expansion & Customization Update",
}

var _events := OS.get_environment("SDMS_EVENTS")
var _install := OS.get_environment("SDMS_INSTALL")
var _expected := OS.get_environment("SDMS_EXPECTED")
var _previous := OS.get_environment("SDMS_PREVIOUS")
var _snapshot := OS.get_environment("SDMS_SNAPSHOT")
var _progress := 0
var _states: Array[String] = []


func _write(message: String) -> void:
	var file := FileAccess.open(_events, FileAccess.READ_WRITE if FileAccess.file_exists(_events) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(message)
	file.close()


func _fail(message: String) -> void:
	_write("FAIL " + message)
	get_tree().quit(1)


func _ready() -> void:
	if OS.get_environment("RUNNER_ENVIRONMENT") != "github-hosted" or _install.is_empty() \
			or not OS.get_environment("SDMS_PROFILE").begins_with("sdms-previous-") \
			or OS.get_user_data_dir().replace("\\", "/").get_file() != OS.get_environment("SDMS_PROFILE") \
			or not OS.get_executable_path().replace("\\", "/").begins_with(_install + "/") \
			or DisplayServer.get_name() != "headless" or OS.has_feature("updater_test") or OS.has_feature("editor"):
		push_error("Expected an isolated, headless release client")
		get_tree().quit(1)
		return
	var updater := get_node("/root/Updater")
	var save := get_node("/root/Save")
	var settings := get_node("/root/Settings")
	var controls := get_node("/root/Controls")
	var version: String = updater.call("current_version")
	_write("Running v%s, pid %d" % [version, OS.get_process_id()])
	if save.dir != "user://" or settings.dir != "user://" or controls.dir != "user://" or not TITLES.has(_expected):
		_fail("Unexpected profile location")
		return
	if str(ProjectSettings.get_setting("application/config/name")) != "Sah Do Mu Sool: FIGHTERS":
		_fail("Unexpected game title")
		return
	if OS.get_environment("SDMS_RECHECK") == "1":
		_restart(version, save, settings, controls)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--update-handshake="):
			_relaunched(arg.trim_prefix("--update-handshake="), version, save, settings, controls)
			return
	if version != OS.get_environment("SDMS_PREVIOUS") or save.load_status != "new" or settings.load_status != "new":
		_fail("Expected a clean previous release and a fresh disposable profile")
		return
	save.profile.username = "Upgrade Test"
	save.profile.coins = 12345
	save.grant("kyle", "rare")
	save.grant("kaden", "legendary")
	if _previous == "1.1.0":
		save.grant("gavin", "uncommon")
		save.grant("isaiah", "epic")
		save.grant("logan", "mythical")
	save.record_match({"mode": "solo", "winner": 0, "players": [{"char": "kaden", "kos": 3}]})
	save.equip("kaden", "legendary")
	save.profile.first_crate_opened = true
	save.profile.crates_opened = 7
	settings.set_value("master_volume", 0.0)
	settings.set_value("music_volume", 0.35)
	settings.set_value("tap_jump", true)
	settings.set_value("stick_deadzone", 0.3)
	settings.set_value("rumble", false)
	controls.set_binding("kb_solo", "light", [{"t": "key", "c": KEY_P, "l": 0}])
	controls.set_binding("pad", "heavy", [{"t": "btn", "b": JOY_BUTTON_RIGHT_STICK}])
	if not save.commit() or not settings.save_file() or not controls.save_bindings() or not _seed_snapshot(save, settings, controls):
		_fail("Could not seed profile, settings and bindings")
		return
	_write("Seeded v%s profile" % version)
	updater.state_changed.connect(func(state: int) -> void:
		var label: String = updater.S.find_key(state)
		_states.append(label)
		_write(label)
		if _states == ["CHECKING", "UP_TO_DATE"] or _states == ["CHECKING", "FAILED"]:
			_write("RETRY live feed check: " + str(updater.latest.get("version", updater.error)))
			get_tree().quit(2)
		elif state == updater.S.FAILED:
			_fail(updater.error)
	)
	updater.progress.connect(func(done: int, _total: int) -> void: _progress = maxi(_progress, done))
	_follow_prompt.call_deferred(updater)


func _follow_prompt(updater: Node) -> void:
	var tree := get_tree()
	var deadline := Time.get_ticks_msec() + 30000
	var button: Button
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if updater.state != updater.S.AVAILABLE:
			continue
		for control: Button in tree.root.find_children("*", "Button", true, false):
			if control.is_visible_in_tree() and control.text == "Update now" and not control.disabled:
				button = control
				break
		if button != null:
			break
	if button == null or _states != ["CHECKING", "AVAILABLE"]:
		_fail("No boot update notification, states " + str(_states))
		return
	var info: Dictionary = updater.latest
	var title: String = TITLES[_expected]
	var notified := false
	var titled := _previous == "1.0.0" # This client did not render the notes heading.
	for label: Label in tree.root.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == "Version %s is available" % _expected:
			notified = true
		if label.is_visible_in_tree() and label.text.contains(title):
			titled = true
	if not notified or not titled or info.version != _expected or str(info.notes).get_slice("\n", 0) != title \
			or info.minimum_version != _expected or not updater.mandatory \
			or info.name != "SahDoMuSoolFighters-%s.zip" % OS.get_name():
		_fail("Unexpected update prompt or release metadata for v" + _expected)
		return
	_write("Prompt for v%s, online minimum %s, title %s" % [_expected, info.minimum_version, title])
	button.pressed.emit()
	while updater.state == updater.S.DOWNLOADING:
		await tree.process_frame
	if updater.state != updater.S.READY or _progress != info.size or button.disabled or button.text != "Install and restart":
		_fail("The update was not downloaded, verified and staged")
		return
	_write("Verified %s, %d bytes, SHA-256 %s" % [info.name, _progress, info.sha256])
	# Windows keeps the test config during the swap. macOS replaces the entire
	# bundle, so carry this one observer config across AFTER codesign verification.
	# The new process removes it before the final signature and smoke checks.
	if OS.get_name() == "macOS":
		var config := OS.get_executable_path().get_base_dir().path_join("override.cfg")
		var target := _install.path_join(".sdms-update/new/SahDoMuSoolFighters.app/Contents/MacOS/override.cfg")
		if FileAccess.file_exists(target) or DirAccess.copy_absolute(config, target) != OK:
			_fail("Failed to attach the macOS relaunch observer")
			return
	button.pressed.emit()


func _relaunched(token: String, version: String, save: Node, settings: Node, controls: Node) -> void:
	var override := OS.get_executable_path().get_base_dir().path_join("override.cfg")
	if DirAccess.remove_absolute(override) != OK or version != _expected or token.length() != 32:
		_fail("Unexpected relaunch")
		return
	var tree := get_tree()
	var work := _install.path_join(".sdms-update")
	var started := work.path_join("started")
	for i in 10:
		await tree.process_frame
		if FileAccess.file_exists(started) and FileAccess.get_file_as_string(started) == token:
			break
		if i == 9:
			_fail("The relaunched client did not acknowledge the installer's token")
			return
	if not _verify_profile(save, settings, controls) or not _verify_content():
		return
	_write("Relaunch handshake confirmed, profile and expansion content verified")
	var deadline := Time.get_ticks_msec() + 65000
	while DirAccess.dir_exists_absolute(work) or get_node("/root/App").current != &"title":
		if Time.get_ticks_msec() > deadline:
			_fail("Waiting for title screen and installer cleanup timed out")
			return
		await tree.process_frame
	_write("RELAUNCH PASS")
	tree.quit(0)


func _seed_snapshot(save: Node, settings: Node, controls: Node) -> bool:
	var values := {}
	for key: String in settings.keys():
		values[key] = settings.get_value(key)
	var bindings := {}
	for profile: String in controls.profiles():
		bindings[profile] = {}
		for action: String in controls.actions():
			bindings[profile][action] = controls.binding(profile, action)
	var saved: Dictionary = save.profile.duplicate(true)
	saved.erase("schema")
	saved.erase("revision")
	var file := FileAccess.open(_snapshot, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(JSON.stringify({"profile": saved, "settings": values, "controls": bindings,
		"original_sha256": FileAccess.get_sha256("user://profile.sav")}))
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	return ok


## Migration may add fields, but every old value and every inventory entry must survive.
func _preserved(actual: Variant, expected: Variant) -> bool:
	if expected is Dictionary:
		if not actual is Dictionary:
			return false
		for key: Variant in expected:
			if not actual.has(key) or not _preserved(actual[key], expected[key]):
				return false
		return true
	if expected is Array:
		if not actual is Array or actual.size() != expected.size():
			return false
		for i in expected.size():
			if not _preserved(actual[i], expected[i]):
				return false
		return true
	if typeof(actual) != typeof(expected):
		# JSON parses numbers as floats; all other type changes are data loss.
		if (actual is int or actual is float) and (expected is int or expected is float):
			return float(actual) == float(expected)
		return false
	return actual == expected


func _verify_profile(save: Node, settings: Node, controls: Node) -> bool:
	var snapshot: Variant = JSON.parse_string(FileAccess.get_file_as_string(_snapshot))
	if not snapshot is Dictionary or not snapshot.has_all(["profile", "settings", "controls", "original_sha256"]):
		_fail("Missing original profile snapshot")
		return false
	if save.load_status != "ok" or settings.load_status != "ok" \
			or not _preserved(save.profile, snapshot.profile) or save.profile.inventory != snapshot.profile.inventory:
		_fail("The player, currency, collection, rarity, equipment or progress changed")
		return false
	for key: String in snapshot.settings:
		if not _preserved(settings.get_value(key), snapshot.settings[key]):
			_fail("Changed setting " + key)
			return false
	for profile: String in snapshot.controls:
		for action: String in snapshot.controls[profile]:
			if not _preserved(controls.binding(profile, action), snapshot.controls[profile][action]):
				_fail("Changed binding %s/%s" % [profile, action])
				return false
	if _expected == "1.1.1" and FileAccess.get_sha256("user://profile.sav.pre-1.1.1") != snapshot.original_sha256:
		_fail("The original profile was not backed up before migration")
		return false
	return true


func _verify_content() -> bool:
	var content := get_node("/root/Content")
	var fighters := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan"]
	if _expected == "1.1.1":
		fighters.append_array(["nolan", "mason", "owen", "jonathan"])
		if content.character_ids().size() != 10 or content.arena_ids().size() != 19 or content.rarity_ids().size() != 12:
			_fail("The expansion must contain 10 fighters, 19 maps and 12 rarities")
			return false
		for id: String in ["shop", "battle", "lounge", "tutorial"]:
			if not ResourceLoader.exists("res://UI/Screens/%s.tscn" % id):
				_fail("Missing expansion screen " + id)
				return false
	for id: String in fighters:
		if content.character(id).is_empty():
			_fail("Missing fighter " + id)
			return false
	return true


func _restart(version: String, save: Node, settings: Node, controls: Node) -> void:
	var override := OS.get_executable_path().get_base_dir().path_join("override.cfg")
	if DirAccess.remove_absolute(override) != OK or version != _expected:
		_fail("Unexpected second launch")
		return
	for _i in 3:
		if not _verify_profile(save, settings, controls):
			return
		save.load_profile()
		settings.load_file()
		controls.load_bindings()
	if not _verify_profile(save, settings, controls) or not _verify_content():
		return
	_write("RESTART PASS: original values and inventory preserved across repeated loads")
	get_tree().quit(0)
