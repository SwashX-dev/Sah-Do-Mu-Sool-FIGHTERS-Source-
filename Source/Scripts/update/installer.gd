extends RefCounted
## Puts a verified package in place of the running game, and puts the old one back if anything goes wrong.
##
## Everything happens inside WORK_DIR next to the game, so each step is a rename on the same disk:
##   new/  the unpacked update        old/  the replaced files        journal.json  what was swapped
## Windows allows a running .exe or .dll to be renamed but not overwritten, which is why nothing is
## ever written over an existing file. On macOS the whole .app bundle is one entry.
## Published 2.0 and 2.1 games swap in this version with their own copy of this file, so the names in WORK_DIR
## and the handshake argument must stay the same.

const WORK_DIR := ".sdms-update"
const EXE_NAME := "SahDoMuSoolFighters.exe"
const LINUX_EXE_NAME := "SahDoMuSoolFighters.x86_64"
const PCK_NAME := "SahDoMuSoolFighters.pck"
const EXECUTABLE_MODE := 493 # 0755
const IN_USE := "A game file is in use by another program. The current version was kept. Close other copies of the game and try again."
const UNINSTALL_KEY := "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{7E0B5C0B-54B7-4C2C-9E1E-6B0C7C0F5A11}_is1"

var is_mac := false
var is_linux := false
var exe_path := ""
var root := "" ## folder that holds the replaceable entries
var bundle := "" ## macOS: name of the .app, whatever the player renamed it to
var _unpacked := {} ## file name in new/ -> size, for the package that stage() is unpacking


func _init() -> void:
	is_mac = OS.get_name() == "macOS"
	is_linux = OS.get_name() == "Linux"
	exe_path = OS.get_executable_path().replace("\\", "/")
	if is_mac:
		var app := exe_path.get_base_dir().get_base_dir().get_base_dir()
		if app.get_extension().to_lower() == "app":
			bundle = app.get_file()
			root = app.get_base_dir()
	else:
		root = exe_path.get_base_dir()


func work() -> String:
	return root.path_join(WORK_DIR)


## Name of the executable inside a Windows or Linux package.
func package_exe() -> String:
	return LINUX_EXE_NAME if is_linux else EXE_NAME


## "" when this copy of the game can be replaced, otherwise what the player should do.
func location_problem() -> String:
	if is_mac:
		if bundle.is_empty():
			return "The game is not running from its app bundle, so it cannot update itself."
		if exe_path.contains("/AppTranslocation/"):
			return "Move the game to your Applications folder, open it from there, and it can update itself."
	# Linux and macOS allow the folder of a running game to be moved. The old place must not be created again.
	if not FileAccess.file_exists(exe_path):
		return "The game was moved while it was running. Restart it and try again."
	DirAccess.make_dir_recursive_absolute(work())
	var probe := work().path_join("write_test")
	var file := FileAccess.open(probe, FileAccess.WRITE)
	if file == null:
		if is_mac:
			return "The game cannot change the folder it is in. Move it to your Applications folder, or download the new version."
		if is_linux:
			return "The game folder is read-only. Move the game to a folder you own, or download the new version."
		return "The game folder is read-only. Move the game to a folder you own, or download the new installer."
	file.close()
	DirAccess.remove_absolute(probe)
	if DirAccess.get_files_at(work()).is_empty() and DirAccess.get_directories_at(work()).is_empty():
		DirAccess.remove_absolute(work())
	return ""


func staged_version() -> String:
	# A virus scanner or a cleaning tool can take files out again. Then the update has to be downloaded once more.
	var info := _read_json(work().path_join("staged.json"))
	var files: Variant = info.get("files", {}) # 2.1 and older did not list them
	return str(info.get("version", "")) if _is_staged(files if files is Dictionary else {}) else ""


func _is_staged(files: Dictionary) -> bool:
	var fresh := work().path_join("new")
	if is_mac:
		return not _find_app(fresh).is_empty()
	for name: String in files:
		if _size(fresh.path_join(name)) != int(files[name]):
			return false
	return FileAccess.file_exists(fresh.path_join(package_exe())) and FileAccess.file_exists(fresh.path_join(PCK_NAME)) \
			and _can_run(fresh.path_join(package_exe()))


static func file_sha256(path: String) -> String:
	return FileAccess.get_sha256(path)


## Unpacks a package that has already passed the size and hash check. Safe to run on a thread.
func stage(package: String, version: String) -> String:
	remove_tree(work().path_join("new"))
	DirAccess.remove_absolute(work().path_join("staged.json"))
	var target := work().path_join("new")
	if DirAccess.make_dir_recursive_absolute(target) != OK:
		return "There is no space or no permission to unpack the update."
	_unpacked = {}
	var problem := _unpack_mac(package, target) if is_mac else _unpack_zip(package, target)
	if not problem.is_empty():
		remove_tree(target)
		return problem
	if not _write_json(work().path_join("staged.json"), {"version": version, "files": _unpacked}):
		return "The disk is full."
	return ""


func _unpack_mac(package: String, target: String) -> String:
	var out: Array = []
	# ditto keeps executable bits, symbolic links and the signature. A plain unzip does not.
	if OS.execute("/usr/bin/ditto", ["-x", "-k", package, target], out, true) != 0:
		return "The update could not be unpacked."
	var app := _find_app(target)
	if app.is_empty():
		return "The update does not contain the game."
	if OS.execute("/usr/bin/codesign", ["--verify", "--deep", "--strict", target.path_join(app)], out, true) != 0:
		return "The update has a damaged signature."
	return ""


func _find_app(folder: String) -> String:
	# The installer moves the bundle out of new/ during a successful swap.
	if not DirAccess.dir_exists_absolute(folder):
		return ""
	for name in DirAccess.get_directories_at(folder):
		if name.ends_with(".app") and DirAccess.dir_exists_absolute(folder.path_join(name).path_join("Contents/MacOS")):
			return name
	return ""


## Windows and Linux.
func _unpack_zip(package: String, target: String) -> String:
	var exe := package_exe()
	var zip := ZIPReader.new()
	if zip.open(package) != OK:
		return "The update could not be unpacked."
	var names := zip.get_files()
	var prefix := "?"
	for name in names:
		if name.get_file() == exe:
			prefix = name.left(name.length() - exe.length())
	if prefix == "?" or not names.has(prefix + PCK_NAME):
		return "The update does not contain the game."
	for name in names:
		if not name.begins_with(prefix) or name.ends_with("/"):
			continue
		var relative := name.substr(prefix.length())
		if relative.contains("\\") or relative.contains(":") or relative.begins_with("/") or relative.split("/").has(".."):
			return "The update contains an invalid file name."
		var path := target.path_join(relative)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var data := zip.read_file(name)
		if data.is_empty() and relative in [exe, PCK_NAME]:
			return "The update could not be unpacked." # An entry that cannot be read comes back empty.
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null or not file.store_buffer(data):
			return "The disk is full."
		file.close()
		# Writes are buffered, so a full disk can show only after closing.
		if _size(path) != data.size():
			return "The disk is full."
		_unpacked[relative] = data.size()
	# ZIPReader does not restore Unix permissions. A disk that cannot store them may still run every file.
	if is_linux and OS.get_name() != "Windows":
		FileAccess.set_unix_permissions(target.path_join(exe), EXECUTABLE_MODE)
		if not _can_run(target.path_join(exe)):
			return "The new version could not be made executable. Move the game to another folder and try again."
	return ""


func _can_run(path: String) -> bool:
	if not is_linux or OS.get_name() == "Windows":
		return true
	return FileAccess.get_unix_permissions(path) & FileAccess.UNIX_EXECUTE_OWNER != 0


static func _size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file != null else -1


## [[name in new/, name in the game folder]], executable last so that it only changes once the rest is there.
func _pairs() -> Array:
	var fresh := work().path_join("new")
	if is_mac:
		return [[_find_app(fresh), bundle]]
	var pairs: Array = []
	for name in DirAccess.get_directories_at(fresh):
		pairs.append([name, name])
	for name in DirAccess.get_files_at(fresh):
		if name == PCK_NAME:
			pairs.append([name, exe_path.get_file().get_basename() + ".pck"]) # Godot looks for <exe name>.pck
		elif name != package_exe():
			pairs.append([name, name])
	pairs.append([package_exe(), exe_path.get_file()])
	return pairs


## Windows refuses to rename the game data while a second copy has it open. Linux does not, and that copy would
## then read the new data with the old index. /proc shows only the player's own processes, which is enough here.
func _other_copy_running() -> bool:
	var proc := DirAccess.open("/proc") if is_linux and OS.get_name() == "Linux" else null
	if proc == null:
		return false
	for pid in proc.get_directories():
		if pid.is_valid_int() and pid.to_int() != OS.get_process_id() and proc.read_link("/proc/%s/exe" % pid) == exe_path:
			return true
	return false


## Moves the old files out and the new ones in. On failure everything is moved back. Returns "" or the problem.
func swap() -> String:
	# The player may have waited for days since stage().
	if staged_version().is_empty():
		return "Some files of the update are missing. Try again to download it once more."
	if _other_copy_running():
		return IN_USE
	var fresh := work().path_join("new")
	var old := work().path_join("old")
	remove_tree(old)
	if DirAccess.dir_exists_absolute(old) or DirAccess.make_dir_recursive_absolute(old) != OK:
		return "The previous version is still in use. Restart the computer and try again."
	var pairs := _pairs()
	if not _write_json(work().path_join("journal.json"), {"phase": "swapping", "pairs": pairs}):
		return "The disk is full."
	for pair: Array in pairs:
		var place := root.path_join(pair[1])
		var ok := true
		if _exists(place):
			ok = DirAccess.rename_absolute(place, old.path_join(pair[1])) == OK
		if ok:
			ok = DirAccess.rename_absolute(fresh.path_join(pair[0]), place) == OK
		if not ok:
			var back := rollback()
			if not back.is_empty():
				return back
			return IN_USE
	_write_json(work().path_join("journal.json"), {"phase": "swapped", "pairs": pairs})
	return ""


## Restores everything the journal lists. Can be repeated safely.
func rollback() -> String:
	var journal := _read_json(work().path_join("journal.json"))
	var pairs: Array = journal.get("pairs", [])
	var fresh := work().path_join("new")
	var old := work().path_join("old")
	var failed := PackedStringArray()
	pairs.reverse()
	for pair: Array in pairs:
		var place := root.path_join(pair[1])
		var staged := fresh.path_join(pair[0])
		if _exists(place) and not _exists(staged):
			DirAccess.rename_absolute(place, staged)
		if _exists(old.path_join(pair[1])) and DirAccess.rename_absolute(old.path_join(pair[1]), place) != OK:
			failed.append(pair[1])
	if not failed.is_empty():
		return "Some files could not be restored (%s). Please install the game again." % ", ".join(failed)
	DirAccess.remove_absolute(work().path_join("journal.json"))
	return ""


func journal_phase() -> String:
	return str(_read_json(work().path_join("journal.json")).get("phase", ""))


## Starts the game that is now in place. Returns the process id, or -1.
func launch(token: String) -> int:
	var args := PackedStringArray()
	var headless := DisplayServer.get_name() == "headless"
	if headless:
		args.append("--headless")
	args.append_array(["--", "--update-handshake=" + token])
	# macOS waits for an application launch event that a headless process
	# never sends. Only windowed games should start through the .app bundle.
	var target := root.path_join(bundle) if is_mac and not headless else exe_path
	return OS.create_process(target, args)


func confirm_started(token: String) -> void:
	var file := FileAccess.open(work().path_join("started"), FileAccess.WRITE)
	if file != null:
		file.store_string(token)


func has_started(token: String) -> bool:
	var path := work().path_join("started")
	return FileAccess.file_exists(path) and FileAccess.get_file_as_string(path) == token


## Deletes all update leftovers. False while the previous version is still closing.
func clean() -> bool:
	remove_tree(work())
	return not DirAccess.dir_exists_absolute(work())


## Keeps the version shown in Windows' list of installed apps correct for installed copies.
func update_uninstall_entry(version: String) -> void:
	if not is_mac and not is_linux and FileAccess.file_exists(root.path_join("unins000.exe")):
		OS.execute("reg", ["add", UNINSTALL_KEY, "/v", "DisplayVersion", "/t", "REG_SZ", "/d", version, "/f"])


func _exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)


static func remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for name in dir.get_files():
		dir.remove(name)
	for name in dir.get_directories():
		if dir.is_link(name):
			dir.remove(name)
		else:
			remove_tree(path.path_join(name))
	DirAccess.remove_absolute(path)


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


static func _write_json(path: String, data: Dictionary) -> bool:
	var text := JSON.stringify(data)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or not file.store_string(text):
		return false
	file.close()
	# Reading it back matters: an empty journal after a full disk could not undo a swap.
	return FileAccess.get_file_as_string(path) == text
