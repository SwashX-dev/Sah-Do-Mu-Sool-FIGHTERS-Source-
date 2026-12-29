extends SceneTree
## Unpacking, swapping and restoring files in a throwaway folder. No game is started.

const Installer = preload("res://Scripts/update/installer.gd")
const Updater = preload("res://Scripts/update/updater.gd")

var _failed := false
var _linux := false
var _root := ""
var _running := 0
var _most := 0


func _initialize() -> void:
	_root = ProjectSettings.globalize_path("user://installer_test")
	Installer.remove_tree(_root)
	for linux: bool in [false, true]:
		_linux = linux
		print("--- %s package" % ("Linux" if linux else "Windows"))
		_swap()
		_rollback()
		_cut_off()
		_every_cut()
		_bad_packages()
		_lost_files()
		_renamed()
		_moved()
	_wrong_system()
	_permissions()
	_second_copy()
	_journal()
	_platforms()
	await _jobs()
	Installer.remove_tree(_root)
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	_failed = _failed or not ok


## An installed old version in its own folder.
func _install(name: String) -> Installer:
	var i := Installer.new()
	i.is_mac = false
	i.is_linux = _linux
	i.root = _root.path_join(name)
	Installer.remove_tree(i.root)
	i.exe_path = i.root.path_join(i.package_exe())
	DirAccess.make_dir_recursive_absolute(i.root.path_join("Licenses"))
	for file: String in [_exe(), Installer.PCK_NAME, "Licenses/a.txt"]:
		_put(i.root.path_join(file), "old " + file)
	return i


func _exe() -> String:
	return Installer.LINUX_EXE_NAME if _linux else Installer.EXE_NAME


func _put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _package(name: String, files: PackedStringArray, empty := "") -> String:
	var path := _root.path_join(name + ".zip")
	var zip := ZIPPacker.new()
	zip.open(path)
	for file in files:
		zip.start_file(file)
		if file != empty:
			zip.write_file(("new " + file.trim_prefix("Game/")).to_utf8_buffer())
		zip.close_file()
	zip.close()
	return path


func _good() -> PackedStringArray:
	return PackedStringArray(["Game/" + _exe(), "Game/" + Installer.PCK_NAME, "Game/Licenses/a.txt", "Game/added.dll"])


func _is(i: Installer, age: String) -> bool:
	for file: String in [_exe(), Installer.PCK_NAME, "Licenses/a.txt"]:
		if _text(i.root.path_join(file)) != age + " " + file:
			return false
	return FileAccess.file_exists(i.root.path_join("added.dll")) == (age == "new")


func _swap() -> void:
	var i := _install("swap")
	_check(i.staged_version().is_empty(), "nothing is staged at first")
	_check(i.stage(_package("good", _good()), "1.0.1").is_empty() and i.staged_version() == "1.0.1", "a package is unpacked")
	_check(_is(i, "old"), "unpacking leaves the game alone")
	_check(i.swap().is_empty() and _is(i, "new") and i.journal_phase() == "swapped", "the swap puts every new file in place")
	_check(i.clean() and _is(i, "new"), "leftovers are removed")


func _rollback() -> void:
	var i := _install("rollback")
	i.stage(_package("good", _good()), "1.0.1")
	i.swap()
	_check(i.rollback().is_empty() and _is(i, "old"), "a rollback restores every old file")
	_check(i.rollback().is_empty() and _is(i, "old"), "a second rollback changes nothing")
	_check(i.staged_version() == "1.0.1", "the update can be tried again without a new download")


## The computer switched off after some of the files were moved.
func _cut_off() -> void:
	var i := _install("cut")
	i.stage(_package("good", _good()), "1.0.1")
	i.swap()
	Installer._write_json(i.work().path_join("journal.json"), {"phase": "swapping", "pairs": i._pairs() + [
		["added.dll", "added.dll"], ["Licenses", "Licenses"], [Installer.PCK_NAME, Installer.PCK_NAME]]})
	DirAccess.rename_absolute(i.exe_path, i.work().path_join("new").path_join(_exe()))
	_check(i.journal_phase() == "swapping" and i.rollback().is_empty() and _is(i, "old"), "an update that was cut off is undone")


## The same, stopped after each single rename.
func _every_cut() -> void:
	var ok := true
	var total := 1
	var done := 0
	while done <= total:
		var i := _install("every_cut")
		i.stage(_package("good", _good()), "1.0.1")
		var old := i.work().path_join("old")
		DirAccess.make_dir_recursive_absolute(old)
		var pairs := i._pairs()
		var moves: Array = []
		for pair: Array in pairs:
			var place := i.root.path_join(pair[1])
			if i._exists(place):
				moves.append([place, old.path_join(pair[1])])
			moves.append([i.work().path_join("new").path_join(pair[0]), place])
		total = moves.size()
		Installer._write_json(i.work().path_join("journal.json"), {"phase": "swapping", "pairs": pairs})
		for move: Array in moves.slice(0, done):
			ok = ok and DirAccess.rename_absolute(move[0], move[1]) == OK
		ok = ok and i.rollback().is_empty() and _is(i, "old") and i.journal_phase().is_empty()
		ok = ok and i.staged_version() == "1.0.1" and i.swap().is_empty() and _is(i, "new")
		done += 1
	_check(ok and total == 7, "an update cut off at any of %d renames is undone and can be installed again" % total)


func _bad_packages() -> void:
	var i := _install("bad")
	_put(_root.path_join("text.zip"), "not a zip")
	_check(not i.stage(_root.path_join("text.zip"), "1.0.1").is_empty(), "a file that is not a zip is refused")
	_check(not i.stage(_package("empty", ["Game/readme.txt"]), "1.0.1").is_empty(), "a package without the game is refused")
	_check(not i.stage(_package("nopck", ["Game/" + _exe()]), "1.0.1").is_empty(), "a package without game data is refused")
	for name: String in ["Game/../../escaped.txt", "Game/C:/escaped.txt", "Game/..\\escaped.txt"]:
		_check(not i.stage(_package("path", _good() + PackedStringArray([name])), "1.0.1").is_empty(), "refused file name: " + name)
	for file: String in [_exe(), Installer.PCK_NAME]:
		_check(not i.stage(_package("hollow", _good(), "Game/" + file), "1.0.1").is_empty(), "a package with an empty %s is refused" % file)
	_check(i.staged_version().is_empty() and _is(i, "old") and not FileAccess.file_exists(_root.path_join("escaped.txt")),
		"refused packages change nothing")


func _lost_files() -> void:
	for file: String in [_exe(), Installer.PCK_NAME, "added.dll", "Licenses/a.txt"]:
		var i := _install("lost")
		i.stage(_package("good", _good()), "1.0.1")
		DirAccess.remove_absolute(i.work().path_join("new").path_join(file))
		_check(i.staged_version().is_empty(), "an unpacked update without %s is downloaded again" % file)
		_check(not i.swap().is_empty() and _is(i, "old") and i.journal_phase().is_empty(), "it is not installed either")
	var i := _install("lost")
	i.stage(_package("good", _good()), "1.0.1")
	_put(i.work().path_join("new").path_join(Installer.PCK_NAME), "")
	_check(i.staged_version().is_empty(), "an unpacked update with an emptied file is downloaded again")
	i.stage(_package("good", _good()), "1.0.1")
	Installer._write_json(i.work().path_join("staged.json"), {"version": "1.0.1"})
	_check(i.staged_version() == "1.0.1", "an update that 2.1 or older unpacked is still accepted")


## Godot looks for the game data under the name of the executable, so a renamed game keeps working.
func _renamed() -> void:
	var i := _install("renamed")
	var name := "My Game" + (".x86_64" if _linux else ".exe")
	DirAccess.rename_absolute(i.exe_path, i.root.path_join(name))
	DirAccess.rename_absolute(i.root.path_join(Installer.PCK_NAME), i.root.path_join("My Game.pck"))
	i.exe_path = i.root.path_join(name)
	i.stage(_package("good", _good()), "1.0.1")
	_check(i.swap().is_empty() and _text(i.exe_path) == "new " + _exe() and _text(i.root.path_join("My Game.pck")) == "new " + Installer.PCK_NAME
			and not FileAccess.file_exists(i.root.path_join(_exe())), "a renamed game keeps its name")
	_check(i.rollback().is_empty() and _text(i.exe_path) == "old " + _exe() and _text(i.root.path_join("My Game.pck")) == "old " + Installer.PCK_NAME,
			"a renamed game is restored under its name")


func _moved() -> void:
	var i := _install("moved")
	_check(i.location_problem().is_empty() and not DirAccess.dir_exists_absolute(i.work()), "a writable folder is accepted and left clean")
	i.stage(_package("good", _good()), "1.0.1")
	Installer.remove_tree(_root.path_join("elsewhere"))
	DirAccess.rename_absolute(i.root, _root.path_join("elsewhere"))
	_check(not i.location_problem().is_empty() and not i.swap().is_empty() and not DirAccess.dir_exists_absolute(i.root),
			"a game that was moved while running does not come back in the old place")


## The feed picks the package by system. The installer refuses the other one as well.
func _wrong_system() -> void:
	for linux: bool in [false, true]:
		_linux = not linux
		var other := _package("other", _good())
		_linux = linux
		var i := _install("other")
		_check(not i.stage(other, "1.0.1").is_empty() and i.staged_version().is_empty() and _is(i, "old"),
				"%s refuses the package of the other system" % ("Linux" if linux else "Windows"))


func _permissions() -> void:
	if OS.get_name() == "Windows":
		print("SKIP Unix permissions need Linux or macOS")
		return
	_linux = true
	var i := _install("mode")
	var zip := _package("good", _good())
	_check(i.stage(zip, "1.0.1").is_empty() and i.staged_version() == "1.0.1", "a Linux package is unpacked with Unix permissions")
	var fresh := i.work().path_join("new")
	_check(FileAccess.get_unix_permissions(fresh.path_join(_exe())) == Installer.EXECUTABLE_MODE, "the new executable has mode 0755")
	_check(FileAccess.get_unix_permissions(fresh.path_join(Installer.PCK_NAME)) & FileAccess.UNIX_EXECUTE_OWNER == 0, "the game data is not executable")
	FileAccess.set_unix_permissions(fresh.path_join(_exe()), 420)
	_check(i.staged_version().is_empty(), "an unpacked update that lost its permission is downloaded again")
	i.stage(zip, "1.0.1")
	_check(i.swap().is_empty() and FileAccess.get_unix_permissions(i.exe_path) == Installer.EXECUTABLE_MODE, "the installed executable has mode 0755")


func _second_copy() -> void:
	if OS.get_name() != "Linux":
		print("SKIP finding a second running copy needs Linux")
		return
	_linux = true
	var i := _install("second")
	i.stage(_package("good", _good()), "1.0.1")
	var pid := OS.create_process("/bin/sleep", ["30"])
	OS.delay_msec(500)
	var place := i.exe_path
	i.exe_path = DirAccess.open("/proc").read_link("/proc/%d/exe" % pid)
	_check(i.exe_path.is_absolute_path() and i.swap() == Installer.IN_USE, "a second running copy stops the swap")
	i.exe_path = place
	_check(_is(i, "old") and i.journal_phase().is_empty(), "nothing was moved")
	OS.kill(pid)
	_check(i.swap().is_empty() and _is(i, "new"), "without a second copy the swap goes on")


func _platforms() -> void:
	_check(Updater.platform_key("Windows", "x86_64") == "windows" and Updater.platform_key("macOS", "arm64") == "macos"
			and Updater.platform_key("macOS", "x86_64") == "macos", "Windows and macOS keep their entries")
	_check(Updater.platform_key("Linux", "x86_64") == "linux", "Linux has its own entry")
	_check(Updater.platform_key("Linux", "arm64").is_empty() and Updater.platform_key("FreeBSD", "x86_64").is_empty()
			and Updater.platform_key("Android", "arm32").is_empty(), "systems without a package stay silent")
	_check(Updater.platform_key("Android", "arm64") == "android" and Updater.platform_key("Android", "x86_64") == "android", "both Android ABIs share a signed APK")


func _journal() -> void:
	_check(not Installer._write_json(_root.path_join("missing/journal.json"), {"phase": "swapping"}), "a journal that cannot be saved stops the swap")
	var pairs := [["a", "b ü"]]
	_check(Installer._write_json(_root.path_join("journal.json"), {"pairs": pairs}) and
		Installer._read_json(_root.path_join("journal.json")).get("pairs") == pairs, "a journal is read back unchanged")


func _jobs() -> void:
	var updater: Node = Updater.new()
	root.add_child(updater)
	await process_frame
	_check(updater.state == updater.S.UNSUPPORTED, "the editor never updates itself")
	var done: Array[int] = []
	for n in 2:
		_start(updater, n, done)
	var until := Time.get_ticks_msec() + 5000
	while done.size() < 2 and Time.get_ticks_msec() < until:
		await process_frame
	_check(done == [0, 1] and _most == 1, "a second unpacking job waits for the first")
	updater.free()


func _start(updater: Node, n: int, done: Array[int]) -> void:
	done.append(await updater._on_thread(_job.bind(n)))


func _job(n: int) -> int:
	_running += 1
	_most = maxi(_most, _running)
	OS.delay_msec(150)
	_running -= 1
	return n
