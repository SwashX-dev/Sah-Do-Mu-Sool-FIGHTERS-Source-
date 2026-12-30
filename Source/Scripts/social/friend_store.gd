extends RefCounted
## Separate from progression and the gift ledger. Nothing in this file gets
## merged into loadouts, network diagnostics or the public player profile.
const Files := preload("res://Scripts/meta/user_files.gd")
const Proto := preload("res://Networking/protocol.gd")
const Wire := preload("res://Scripts/social/friend_wire.gd")
const LIMITS := {"friends":32, "incoming":24, "outgoing":12, "blocked":128, "recent":32, "closed":192}
const OPTIONS := {
	"enabled":[false, true], "status":["online", "dnd", "invisible"], "activity":[true, false],
	"requests":[true, false], "join":[false, true], "invites":[true, false], "alerts":[true, false],
	"global":[false, true], "room":[true, false], "remember":[true, false],
	"keyboard":["Shift + Tab", "F6", "Shift + F6", "Off"],
	"pad":["Right stick", "Left stick", "Back / Select", "Off"]
}

var key: CryptoKey
var id := ""
var data := {}
var error := ""
var _file := ""
var _disk := ""
var _saved := {}


static func valid_option(k: String, v: Variant) -> bool:
	return OPTIONS.has(k) and typeof(v) == typeof(OPTIONS[k][0]) and v in OPTIONS[k]


func _init() -> void:
	data = {"format":1, "options":{}}
	for k: String in OPTIONS:
		data.options[k] = OPTIONS[k][0]
	for bucket: String in LIMITS:
		data[bucket] = {}


func _valid_entry(bucket: String, peer: Variant, record: Variant) -> bool:
	if not Proto.is_hex(peer, 20) or not record is Dictionary:
		return false
	if bucket not in ["blocked", "recent"] and not Proto.is_hex(record.get("token"), 32):
		return false
	if not Proto.is_int(record.get("at"), 0, 1 << 40):
		return false
	if bucket != "closed":
		if not record.get("name") is String or record.name.length() > 20 or not Proto.is_id(record.get("char"), 32) \
				or not record.get("title") is String or record.title.length() > 48:
			return false
	if bucket in ["friends", "incoming", "outgoing", "closed"]:
		if not record.get("pub") is String or record.pub.length() > 512:
			return false
		if record.pub == "":
			return bucket in ["outgoing", "closed"]
		if Wire.fingerprint(record.pub) != peer or Wire.public_key(record.pub) == null:
			return false
	return true


func _read(raw: String) -> bool:
	var root: Variant = Files.parse(raw)
	if not root is Dictionary or root.get("format") != 1 or not root.get("options") is Dictionary:
		return false
	for bucket: String in LIMITS:
		if not root.get(bucket) is Dictionary or root[bucket].size() > LIMITS[bucket]:
			return false
		for peer: Variant in root[bucket]:
			if not _valid_entry(bucket, peer, root[bucket][peer]):
				return false
	for k: String in OPTIONS:
		if root.options.has(k) and not valid_option(k, root.options[k]):
			return false
		if not root.options.has(k):
			root.options[k] = OPTIONS[k][0]
	if not root.get("private") is String or not root.private.begins_with("-----BEGIN RSA PRIVATE KEY-----"):
		return false
	var loaded := CryptoKey.new()
	if loaded.load_from_string(root.private) != OK or root.get("id") != Wire.fingerprint(loaded.save_to_string(true)):
		return false
	root.erase("private")
	id = root.id
	key = loaded
	data = root
	_disk = raw.sha256_text()
	_saved = data.duplicate(true)
	return true


static func needs_key(dir: String) -> bool:
	return not FileAccess.file_exists(dir.path_join("friends-v1.json"))


# Executed once on a worker, before use. Never rotate or overwrite a damaged key.
# `made`: a new key made elsewhere, where there are no workers. See needs_key().
func start(dir: String, made: CryptoKey = null) -> void:
	error = "Friend profile unavailable. Check storage or close the other copy of the game."
	if dir.is_empty() or DirAccess.make_dir_recursive_absolute(dir) != OK:
		return
	_file = dir.path_join("friends-v1.json")
	if FileAccess.file_exists(_file):
		var file := FileAccess.open(_file, FileAccess.READ)
		if file == null or file.get_length() > 1024 * 1024:
			return
		file.close()
		if _read(Files.read_text(_file)):
			error = ""
		return
	key = made if made != null else Crypto.new().generate_rsa(2048)
	if not key:
		return
	id = Wire.fingerprint(key.save_to_string(true))
	data.id = id
	if not commit():
		key = null
		id = ""


func commit() -> bool:
	var ok := false
	if key:
		var lock := _file + ".lock"
		var owner := Files.acquire_lock(lock)
		if owner != "":
			var unchanged := not FileAccess.file_exists(_file) if _disk == "" else Files.read_text(_file).sha256_text() == _disk
			if unchanged:
				var text := JSON.stringify(data.merged({"private":key.save_to_string()}), "", false)
				ok = Files.write_atomic(_file, text)
				if ok:
					if OS.get_name() in ["Linux", "macOS"]:
						FileAccess.set_unix_permissions(_file, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
					_disk = text.sha256_text()
					_saved = data.duplicate(true)
			Files.release_lock(lock, owner)
	if not ok and not _saved.is_empty():
		data = _saved.duplicate(true)
	error = "" if ok else "Friend changes couldn’t be saved. Check storage or close other game windows."
	return ok
