extends RefCounted
## Where player files live, and safe reading and writing of them.
## Usage: const Files = preload("res://Scripts/meta/user_files.gd")
##
## - Normal play uses user://.
## - `-- --profile=NAME` uses user://profiles/NAME/, so two copies of the game can run on one computer.
## - Test scripts (`-s`) use a throwaway directory, so a test never touches the real profile.

static var _base := ""
static var _temporary := false
static var _held_tokens: Dictionary = {}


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
	# This staging suffix must not be treated as a committed recovery candidate.
	var tmp := path + ".writing.%d" % OS.get_process_id()
	if not write_checked(tmp, text):
		DirAccess.remove_absolute(tmp)
		return false
	var ok := DirAccess.rename_absolute(tmp, path) == OK
	if not ok:
		DirAccess.remove_absolute(tmp)
	return ok


static func write_checked(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(text)
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	return ok and read_text(path) == text


## Publish a nonempty lock directory atomically. Returns a unique ownership token,
## or "" when another process is saving. No live process is interrupted.
static func acquire_lock(path: String) -> String:
	var token := "owner_%d_%s" % [OS.get_process_id(), Crypto.new().generate_random_bytes(8).hex_encode()]
	var staging := path + "." + token
	if DirAccess.make_dir_absolute(staging) != OK:
		return ""
	if not write_checked(staging.path_join(token), "save-lock"):
		DirAccess.remove_absolute(staging.path_join(token))
		DirAccess.remove_absolute(staging)
		return ""
	var lock_dir := DirAccess.open(path)
	if lock_dir != null:
		var owners := lock_dir.get_files()
		var empty_subdirs := lock_dir.get_directories().is_empty()
		if owners.is_empty() and empty_subdirs:
			# A crash during release can leave an empty directory; published live
			# locks always contain their ownership file.
			DirAccess.remove_absolute(path)
		elif owners.size() == 1 and empty_subdirs:
			var match_owner := RegEx.create_from_string("^owner_([1-9][0-9]*)_[0-9a-f]{16}$").search(owners[0])
			if match_owner != null:
				var pid := int(match_owner.get_string(1))
				if pid > 0 and pid <= 2147483647 and pid != OS.get_process_id() and not OS.is_process_running(pid):
					# Delete only the observed dead owner's unique file. If a second
					# recovery process acquires the lock meanwhile, its different token
					# keeps the directory nonempty and protects the new live owner.
					DirAccess.remove_absolute(path.path_join(owners[0]))
					DirAccess.remove_absolute(path)
	lock_dir = null
	if DirAccess.rename_absolute(staging, path) == OK:
		if OS.get_name() == "Windows":
			# Windows may report a peer PID as dead. An open handle prevents
			# deletion of this exact ownership file until release or process exit.
			# If a contender won the race before open, we must not start writing.
			var held := FileAccess.open(path.path_join(token), FileAccess.READ)
			if held == null:
				release_lock(path, token)
				return ""
			_held_tokens[token] = held
		return token
	DirAccess.remove_absolute(staging.path_join(token))
	DirAccess.remove_absolute(staging)
	return ""


static func release_lock(path: String, token: String) -> void:
	if _held_tokens.has(token):
		_held_tokens[token].close()
		_held_tokens.erase(token)
	if token == "" or not FileAccess.file_exists(path.path_join(token)):
		return
	DirAccess.remove_absolute(path.path_join(token))
	DirAccess.remove_absolute(path)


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
		# Exclude overlong sequences, UTF-16 surrogate codepoints and values above U+10FFFF.
		var second := bytes[i + 1]
		if (b == 0xE0 and second < 0xA0) or (b == 0xED and second >= 0xA0):
			return false
		if (b == 0xF0 and second < 0x90) or (b == 0xF4 and second >= 0x90):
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
