extends Node
## Checks GitHub Releases on launch and updates the game in place on Windows, macOS and Linux.
##
## The game never waits for this. The normal order is
##   CHECKING -> UP_TO_DATE, or AVAILABLE -> download() -> DOWNLOADING -> READY -> install_and_restart() -> INSTALLING.
## FAILED sets `error`, a sentence for the player. If `latest` is empty the check itself failed (usually offline),
## and there is nothing to show. After a failed download or install, download() tries again.
## Other systems, other processors on Linux, and the game running from the editor, go to UNSUPPORTED and stay silent.

const Feed = preload("res://Scripts/update/release_feed.gd")
const Downloader = preload("res://Scripts/update/downloader.gd")
const Installer = preload("res://Scripts/update/installer.gd")
const SMOKE_TEST := "res://Scripts/update/smoke_test.gd"

const REPOSITORY := "https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-"
const CHECK_TIMEOUT_S := 8.0
const STALL_TIMEOUT_S := 20.0
const DOWNLOAD_TRIES := 6
const START_TIMEOUT_MS := 60000
## Set only on the export of Tools/build/update_test. The game's own presets do not have it.
const TEST_FEATURE := "updater_test"

enum S { IDLE, CHECKING, UP_TO_DATE, AVAILABLE, DOWNLOADING, READY, INSTALLING, FAILED, UNSUPPORTED }

signal state_changed(state: int)
signal progress(done_bytes: int, total_bytes: int)

var state: int = S.IDLE
## {"version","minimum_version","name","size","sha256","notes"} of the newest release, or {}.
var latest: Dictionary = {}
var error: String = ""
## True when the newest release changed online play, so this version can no longer play online.
var mandatory := false

var _test_mode := false
var _base := REPOSITORY
var _installer: Installer
var _downloader: Downloader
var _run := 0
var _thread_busy := false
var _android_build := 0
var _bridge: Object
var _activity: Object
var _apk := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _has_argument("--smoke-test"):
		state = S.UNSUPPORTED # A package test must not offer or install a different release.
		var smoke: Node = (load(SMOKE_TEST) as GDScript).new()
		add_child(smoke)
		return
	if not is_supported():
		_set_state(S.UNSUPPORTED)
		return
	_test_mode = OS.has_feature(TEST_FEATURE)
	if _test_mode:
		_base = OS.get_environment("SDMS_UPDATE_BASE")
	if OS.get_name() == "Android":
		_activity = Engine.get_singleton("AndroidRuntime").getActivity()
		_bridge = Engine.get_singleton("JavaClassWrapper").wrap("com.swashx.fighters.AndroidUpdate")
		if _bridge == null or _activity == null:
			_set_state(S.UNSUPPORTED)
			return
		_android_build = _bridge.installed(_activity)
		_apk = ProjectSettings.globalize_path("user://updates/verified.apk")
		DirAccess.remove_absolute(_apk)
	else:
		_installer = Installer.new()
		_finish_previous_update()
	if DisplayServer.get_name() != "headless" and not _test_mode:
		check.call_deferred()


static func is_supported() -> bool:
	return not platform_key(OS.get_name(), Engine.get_architecture_name()).is_empty() and not OS.has_feature("editor")


## The entry of update.json for a system, or "" when no package is published for it.
static func platform_key(system: String, architecture: String) -> String:
	if system == "Android" and architecture in ["arm64", "x86_64"]:
		return "android"
	if system == "Linux":
		return "linux" if architecture == "x86_64" else ""
	return {"Windows": "windows", "macOS": "macos"}.get(system, "")


func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version"))


## Looks for a newer release. Returns at once and reports through `state_changed`.
func check() -> void:
	if state in [S.CHECKING, S.DOWNLOADING, S.READY, S.INSTALLING, S.UNSUPPORTED]:
		return
	_run += 1
	var run := _run
	error = ""
	_set_state(S.CHECKING)
	_downloader = Downloader.new(get_tree(), _test_mode)
	var url := _base + "/releases/latest/download/update.json"
	if _android_build > 0:
		url = _base + "/releases/latest/download/android.json"
	var answer: Dictionary = await _downloader.fetch_bytes(url, 65536, CHECK_TIMEOUT_S)
	if run != _run:
		return
	if answer.has("error"):
		_fail("Could not check for updates.")
		return
	var body: PackedByteArray = answer["body"]
	var found := Feed.parse_manifest(body, platform_key(OS.get_name(), Engine.get_architecture_name()))
	if found.has("error"):
		_fail(found["error"])
		return
	latest = found
	mandatory = Feed.compare_versions(latest["minimum_version"], current_version()) > 0
	if not _newer():
		_set_state(S.UP_TO_DATE)
	elif _installer != null and _installer.staged_version() == latest["version"]:
		_set_state(S.READY)
	else:
		_set_state(S.AVAILABLE)


func _newer() -> bool:
	var comparison := Feed.compare_versions(latest["version"], current_version())
	if _android_build > 0:
		return comparison >= 0 and latest["version_code"] > _android_build
	return comparison > 0


## Downloads the release and verifies it before staging. Android keeps a single private APK.
func download() -> void:
	if latest.is_empty() or not state in [S.AVAILABLE, S.FAILED, S.IDLE]:
		return
	if not _newer():
		return
	if _installer != null and _installer.staged_version() == latest["version"]:
		_set_state(S.READY) # Unpacked earlier, for example when the last install attempt could not start.
		return
	_run += 1
	var run := _run
	error = ""
	_set_state(S.DOWNLOADING)
	var problem := _installer.location_problem() if _installer != null else ""
	if not problem.is_empty():
		_fail(problem)
		return
	var size: int = latest["size"]
	var folder := ProjectSettings.globalize_path("user://updates")
	if _test_mode:
		# OS profile APIs can ignore a temporary HOME or APPDATA. Keep
		# parallel fixture games from deleting each other's partial downloads.
		folder = _installer.root.get_base_dir().path_join("home/updates")
	DirAccess.make_dir_recursive_absolute(folder)
	var file_name := "%s-%s.part" % [str(latest["sha256"]).left(16), latest["name"]]
	for other in DirAccess.get_files_at(folder):
		if other != file_name:
			DirAccess.remove_absolute(folder.path_join(other))
	if _free_space(folder) < size + 100000000 or (_installer != null and _free_space(_installer.root) < size * 3):
		_fail("There is not enough free disk space for the update.")
		return
	var path := folder.path_join(file_name)
	# A damaged file is thrown away and fetched once more from the start before giving up.
	for _attempt in 2:
		var reason: String = await _download_with_retries(path, size, run)
		if run != _run:
			return
		if not reason.is_empty():
			_fail(reason)
			return
		var sha: String = await _on_thread(Installer.file_sha256.bind(path))
		if run != _run:
			return
		if sha == latest["sha256"]:
			if _android_build > 0:
				if DirAccess.rename_absolute(path, _apk) != OK:
					_fail("The verified APK could not be saved.")
				else:
					_set_state(S.READY)
				return
			problem = await _on_thread(_installer.stage.bind(path, str(latest["version"])))
			if run != _run:
				return
			DirAccess.remove_absolute(path)
			if problem.is_empty():
				_set_state(S.READY)
			else:
				_fail(problem)
			return
		DirAccess.remove_absolute(path)
	_fail("The download was damaged. Nothing was changed. Try again later.")


## Swaps the game files and starts the new version. The old one closes only after the new one reports that it runs.
func install_and_restart() -> void:
	if state != S.READY:
		return
	_set_state(S.INSTALLING)
	await get_tree().process_frame
	await get_tree().process_frame
	if _android_build > 0:
		var message: String = _bridge.open(_activity, _apk, latest["version_code"])
		if message == "permission":
			error = "Allow this app as an install source, then tap Install again."
		elif message.is_empty():
			error = "Confirm in Android. After installation, open FIGHTERS."
		else:
			_fail(message)
			return
		_set_state(S.READY)
		return
	var problem := _installer.swap()
	if not problem.is_empty():
		_fail(problem)
		return
	# From here until quit or rollback no game file may be loaded, because the files on disk belong to the new
	# version. That is why this waits in a loop instead of letting frames run.
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	var pid := _installer.launch(token)
	var deadline := Time.get_ticks_msec() + START_TIMEOUT_MS
	var started := false
	while pid > 0 and not started and Time.get_ticks_msec() < deadline:
		OS.delay_msec(50)
		DisplayServer.process_events()
		var running := OS.is_process_running(pid)
		started = _installer.has_started(token)
		if not running:
			break
	if started:
		get_tree().quit()
		return
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
		OS.delay_msec(500)
	problem = _installer.rollback()
	DirAccess.remove_absolute(_installer.work().path_join("staged.json"))
	_fail(problem if not problem.is_empty() else "The new version did not start, so the current version was kept.")


## "Later". Stops a running download (it resumes next time) and leaves the current version alone.
func skip() -> void:
	if state in [S.INSTALLING, S.UNSUPPORTED]:
		return
	_run += 1
	if _downloader != null:
		_downloader.cancelled = true
	_set_state(S.IDLE)


func _download_with_retries(path: String, size: int, run: int) -> String:
	var url := "%s/releases/download/v%s/%s" % [_base, latest["version"], latest["name"]]
	var wait := 1.0
	for attempt in DOWNLOAD_TRIES:
		_downloader = Downloader.new(get_tree(), _test_mode)
		_downloader.progress.connect(func(done: int) -> void: progress.emit(done, size))
		var reason: String = await _downloader.fetch_file(url, path, size, STALL_TIMEOUT_S)
		if run != _run or reason.is_empty():
			return ""
		if reason == "disk":
			return "The update could not be saved. Check the free disk space."
		if reason in ["blocked_url", "size"]:
			return "The update came from an unexpected place, so it was not used."
		if attempt < DOWNLOAD_TRIES - 1:
			await get_tree().create_timer(wait, true, false, true).timeout
			if run != _run:
				return ""
			wait = minf(wait * 2.0, 8.0)
	return "The download was interrupted. Try again and it continues where it stopped."


## Runs when the game starts: reports success to the previous version, repairs a swap that was cut off, cleans up.
func _finish_previous_update() -> void:
	var token := _argument_value("--update-handshake=")
	if not token.is_empty():
		# Two frames in, the engine, the main scene and every autoload are known to work.
		await get_tree().process_frame
		await get_tree().process_frame
		_installer.confirm_started(token)
		_installer.update_uninstall_entry(current_version())
	elif _installer.journal_phase() == "swapping":
		push_warning("An update was cut off. Restoring the previous version.")
		if _installer.rollback().is_empty() and _installer.launch("restored") > 0:
			get_tree().quit()
		return
	elif _installer.journal_phase().is_empty():
		return # Nothing was swapped. A finished download stays there for next time.
	for _i in 60:
		await get_tree().create_timer(1.0, true, false, true).timeout
		if state in [S.DOWNLOADING, S.READY, S.INSTALLING] or _installer.clean():
			return


## One job at a time. A skipped update can still be unpacking when the player starts it again.
func _on_thread(job: Callable) -> Variant:
	while _thread_busy:
		await get_tree().process_frame
	_thread_busy = true
	var thread := Thread.new()
	thread.start(job)
	while thread.is_alive():
		await get_tree().process_frame
	var result: Variant = thread.wait_to_finish()
	_thread_busy = false
	return result


func _free_space(folder: String) -> int:
	var dir := DirAccess.open(folder)
	return dir.get_space_left() if dir != null else 0


func _fail(message: String) -> void:
	error = message
	_set_state(S.FAILED)


func _set_state(value: int) -> void:
	state = value
	state_changed.emit(value)


static func _has_argument(name: String) -> bool:
	return OS.get_cmdline_user_args().has(name) or OS.get_cmdline_args().has(name)


static func _argument_value(prefix: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.substr(prefix.length())
	return ""
