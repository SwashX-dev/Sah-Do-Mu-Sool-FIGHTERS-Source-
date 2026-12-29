extends Node
## Main scene script of the updater test project. Drives the real updater and writes what happens to SDMS_LOG.

var _log_path := _find_log()
var _version := str(ProjectSettings.get_setting("application/config/version"))
var _max_progress := 0


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--hold"):
		# On Linux a second running process can still be using the old PCK after a rename.
		_write("holding")
		await get_tree().create_timer(130.0).timeout
		get_tree().quit(0)
		return
	var updater := get_node("/root/Updater")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--update-handshake="):
			_write("started after update")
			await get_tree().create_timer(5.0).timeout
			_write("closing")
			get_tree().quit(0)
			return
	_write("running")
	updater.connect("state_changed", _on_state.bind(updater))
	updater.connect("progress", func(done: int, _total: int) -> void: _max_progress = maxi(_max_progress, done))
	updater.call("check")
	await get_tree().create_timer(100.0).timeout
	_write("TIMEOUT")
	get_tree().quit(3)


func _on_state(state: int, updater: Node) -> void:
	var names := ["IDLE", "CHECKING", "UP_TO_DATE", "AVAILABLE", "DOWNLOADING", "READY", "INSTALLING", "FAILED", "UNSUPPORTED"]
	_write("state %s mandatory=%s progress=%d %s" % [names[state], updater.get("mandatory"), _max_progress, updater.get("error")])
	match names[state]:
		"AVAILABLE":
			# The release-mode fixture checks the real feed. Never install a
			# published game over the fixture when a newer version is live.
			if not OS.has_feature("updater_test"):
				get_tree().quit(0)
				return
			updater.call_deferred("download")
		"READY":
			updater.call_deferred("install_and_restart")
		"UP_TO_DATE", "FAILED", "UNSUPPORTED":
			await get_tree().create_timer(0.3).timeout
			get_tree().quit(0)


func _write(text: String) -> void:
	var file := FileAccess.open(_log_path, FileAccess.READ_WRITE if FileAccess.file_exists(_log_path) else FileAccess.WRITE)
	file.seek_end()
	file.store_line("%s %s" % [_version, text])


## macOS starts an app bundle without passing the environment on, so the updated game finds the log by its own place.
func _find_log() -> String:
	var from_environment := OS.get_environment("SDMS_LOG")
	if not from_environment.is_empty():
		return from_environment
	var folder := OS.get_executable_path().get_base_dir()
	if OS.get_name() == "macOS":
		folder = folder.get_base_dir().get_base_dir().get_base_dir()
	return folder.get_base_dir().path_join("log.txt")
