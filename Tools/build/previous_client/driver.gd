extends Node
## Temporary autoload in a disposable copy of each release. The real boot scene
## discovers the update and opens its own prompt. No feed or updater is mocked.

const TITLE := "Character Expansion Pack & Ultimate Update"

var _events := OS.get_environment("SDMS_EVENTS")
var _install := OS.get_environment("SDMS_INSTALL")
var _expected := OS.get_environment("SDMS_EXPECTED")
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
	var version: String = updater.call("current_version")
	_write("Running v%s, pid %d" % [version, OS.get_process_id()])
	if save.dir != "user://" or settings.dir != "user://":
		_fail("Unexpected profile location")
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--update-handshake="):
			_relaunched(arg.trim_prefix("--update-handshake="), version, save, settings)
			return
	if version != OS.get_environment("SDMS_PREVIOUS") or save.load_status != "new" or settings.load_status != "new":
		_fail("Expected a clean previous release and a fresh disposable profile")
		return
	save.profile.username = "Upgrade Test"
	save.profile.coins = 12345
	save.grant("kyle", "rare")
	save.grant("kaden", "legendary")
	save.record_match({"mode": "solo", "winner": 0, "players": [{"char": "kaden", "kos": 3}]})
	save.equip("kaden", "legendary")
	settings.set_value("music_volume", 0.35)
	settings.set_value("tap_jump", true)
	if not save.commit() or not settings.save_file():
		_fail("Could not seed profile and settings")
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
	var notified := false
	for label: Label in tree.root.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == "Version %s is available" % _expected:
			notified = true
	# v1.0.0 displays the version and size. Only its parsed notes carry the title.
	if not notified or info.version != _expected or not str(info.notes).contains(TITLE) \
			or info.name != "SahDoMuSoolFighters-%s.zip" % OS.get_name():
		_fail("Unexpected update prompt or release metadata for v" + _expected)
		return
	_write("Prompt for v%s, notes contain %s" % [_expected, TITLE])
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


func _relaunched(token: String, version: String, save: Node, settings: Node) -> void:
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
	if save.load_status != "ok" or settings.load_status != "ok" or save.username() != "Upgrade Test" \
			or save.profile.coins != 12345 or not save.owns("kyle", "rare") or not save.owns("noel", "standard") \
			or save.equipped() != {"char": "kaden", "rarity": "legendary"} \
			or save.stats().total.wins != 1 or save.stats().chars.kaden.kos != 3 \
			or not is_equal_approx(settings.get_value("music_volume"), 0.35) or not settings.get_value("tap_jump"):
		_fail("The player, currency, collection, rarity, equipment, progress or settings changed")
		return
	for id: String in ["gavin", "isaiah", "logan"]:
		if get_node("/root/Content").character(id).is_empty():
			_fail("Missing fighter " + id)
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
