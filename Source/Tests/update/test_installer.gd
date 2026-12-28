extends SceneTree
## Unpacking, swapping and restoring files in a throwaway folder. No game is started.

const Installer = preload("res://Scripts/update/installer.gd")
const Updater = preload("res://Scripts/update/updater.gd")

var _failed := false
var _root := ""
var _running := 0
var _most := 0


func _initialize() -> void:
	_root = ProjectSettings.globalize_path("user://installer_test")
	Installer.remove_tree(_root)
	_swap()
	_rollback()
	_cut_off()
	_bad_packages()
	_lost_files()
	_journal()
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
	i.root = _root.path_join(name)
	i.exe_path = i.root.path_join(Installer.EXE_NAME)
	DirAccess.make_dir_recursive_absolute(i.root.path_join("Licenses"))
	for file: String in [Installer.EXE_NAME, Installer.PCK_NAME, "Licenses/a.txt"]:
		_put(i.root.path_join(file), "old " + file)
	return i


func _put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _package(name: String, files: PackedStringArray) -> String:
	var path := _root.path_join(name + ".zip")
	var zip := ZIPPacker.new()
	zip.open(path)
	for file in files:
		zip.start_file(file)
		zip.write_file(("new " + file.trim_prefix("Game/")).to_utf8_buffer())
		zip.close_file()
	zip.close()
	return path


func _good() -> PackedStringArray:
	return PackedStringArray(["Game/" + Installer.EXE_NAME, "Game/" + Installer.PCK_NAME, "Game/Licenses/a.txt", "Game/added.dll"])


func _is(i: Installer, age: String) -> bool:
	for file: String in [Installer.EXE_NAME, Installer.PCK_NAME, "Licenses/a.txt"]:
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
	DirAccess.rename_absolute(i.exe_path, i.work().path_join("new").path_join(Installer.EXE_NAME))
	_check(i.journal_phase() == "swapping" and i.rollback().is_empty() and _is(i, "old"), "an update that was cut off is undone")


func _bad_packages() -> void:
	var i := _install("bad")
	_put(_root.path_join("text.zip"), "not a zip")
	_check(not i.stage(_root.path_join("text.zip"), "1.0.1").is_empty(), "a file that is not a zip is refused")
	_check(not i.stage(_package("empty", ["Game/readme.txt"]), "1.0.1").is_empty(), "a package without the game is refused")
	_check(not i.stage(_package("nopck", ["Game/" + Installer.EXE_NAME]), "1.0.1").is_empty(), "a package without game data is refused")
	for name: String in ["Game/../../escaped.txt", "Game/C:/escaped.txt", "Game/..\\escaped.txt"]:
		_check(not i.stage(_package("path", _good() + PackedStringArray([name])), "1.0.1").is_empty(), "refused file name: " + name)
	_check(i.staged_version().is_empty() and _is(i, "old") and not FileAccess.file_exists(_root.path_join("escaped.txt")),
		"refused packages change nothing")


func _lost_files() -> void:
	for file: String in [Installer.EXE_NAME, Installer.PCK_NAME]:
		var i := _install("lost")
		i.stage(_package("good", _good()), "1.0.1")
		DirAccess.remove_absolute(i.work().path_join("new").path_join(file))
		_check(i.staged_version().is_empty(), "an unpacked update without %s is downloaded again" % file)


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
