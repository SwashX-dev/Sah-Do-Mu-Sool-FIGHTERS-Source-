extends RefCounted
## Where player files live, and safe reading and writing of them.
## Usage: const Files = preload("res://Scripts/meta/user_files.gd")
##
## - Normal play uses user://.
## - `-- --profile=NAME` uses user://profiles/NAME/, so two copies of the game can run on one computer.
## - Test scripts (`-s`) use a throwaway directory, so a test never touches the real profile.

static var _base := ""
static var _temporary := false


static func base() -> String:
	if _base != "":
		return _base
	_base = "user://"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--profile="):
			var profile_name := arg.trim_prefix("--profile=").validate_filename().replace(".", "_")
			if profile_name != "":
				_base = "user://profiles/%s/" % profile_name
				DirAccess.make_dir_recursive_absolute(_base)
				return _base
	var args := OS.get_cmdline_args()
	if args.has("-s") or args.has("--script") or args.has("--smoke-test") or OS.get_cmdline_user_args().has("--smoke-test"):
		_base = "user://test_runs/%d/" % OS.get_process_id()
		_temporary = true
		DirAccess.make_dir_recursive_absolute(_base)
	return _base


static func is_temporary() -> bool:
	base()
	return _temporary


## Removes the throwaway test directory. Does nothing in normal play.
static func cleanup() -> void:
	if _temporary and _base.begins_with("user://test_runs/"):
		remove_dir(_base)


static func remove_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file: String in dir.get_files():
		dir.remove(file)
	DirAccess.remove_absolute(path)


## Writes to a temporary file, reads it back, then renames it over the target.
static func write_atomic(path: String, text: String) -> bool:
	var tmp := path + ".tmp"
	if not write_checked(tmp, text):
		return false
	return DirAccess.rename_absolute(tmp, path) == OK


static func write_checked(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(text)
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	return ok and read_text(path) == text


static func read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var bytes := FileAccess.get_file_as_bytes(path)
	# A damaged file can hold bytes that are not UTF-8. Decode only clean text, so nothing is logged as an error.
	if bytes.has(0) or not _is_utf8(bytes):
		return ""
	return bytes.get_string_from_utf8()


static func _is_utf8(bytes: PackedByteArray) -> bool:
	var i := 0
	var n := bytes.size()
	while i < n:
		var b := bytes[i]
		var extra := 0
		if b < 0x80:
			i += 1
			continue
		elif b >= 0xC2 and b <= 0xDF:
			extra = 1
		elif b >= 0xE0 and b <= 0xEF:
			extra = 2
		elif b >= 0xF0 and b <= 0xF4:
			extra = 3
		else:
			return false
		if i + extra >= n:
			return false
		for k: int in range(1, extra + 1):
			if (bytes[i + k] & 0xC0) != 0x80:
				return false
		i += extra + 1
	return true


## Parses JSON without logging an error. Returns null when it is not valid.
static func parse(text: String) -> Variant:
	if text.strip_edges() == "":
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data
