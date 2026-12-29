extends RefCounted
## Rules for release data: version numbers, which addresses may be contacted, and the update.json format.

const ALLOWED_HOSTS: Array[String] = [
	"github.com",
	"objects.githubusercontent.com",
	"release-assets.githubusercontent.com",
	"github-releases.githubusercontent.com",
]
const MAX_PACKAGE_BYTES := 2147483648


## "1.2.3" or "1.2.3-beta.1", with an optional leading v. Returns [] when it is not a version.
static func parse_version(text: String) -> Array:
	var re := RegEx.create_from_string("^v?(\\d{1,6})\\.(\\d{1,6})\\.(\\d{1,6})(?:-([0-9A-Za-z.-]+))?(?:\\+[0-9A-Za-z.-]+)?$")
	var m := re.search(text)
	if m == null:
		return []
	return [m.get_string(1).to_int(), m.get_string(2).to_int(), m.get_string(3).to_int(), m.get_string(4)]


## -1, 0 or 1 by semantic version rules. Anything unreadable counts as equal, so it never triggers an update.
static func compare_versions(a: String, b: String) -> int:
	var va := parse_version(a)
	var vb := parse_version(b)
	if va.is_empty() or vb.is_empty():
		return 0
	for i in 3:
		if int(va[i]) != int(vb[i]):
			return 1 if int(va[i]) > int(vb[i]) else -1
	var pa: String = va[3]
	var pb: String = vb[3]
	if pa == pb:
		return 0
	if pa.is_empty() or pb.is_empty():
		return 1 if pa.is_empty() else -1
	var ia := pa.split(".")
	var ib := pb.split(".")
	for i in mini(ia.size(), ib.size()):
		if ia[i] == ib[i]:
			continue
		var na := ia[i].is_valid_int()
		var nb := ib[i].is_valid_int()
		if na and nb:
			return 1 if ia[i].to_int() > ib[i].to_int() else -1
		if na != nb:
			return -1 if na else 1
		return 1 if ia[i] > ib[i] else -1
	return signi(ia.size() - ib.size())


## {scheme, host, port, path} or {}.
static func parse_url(url: String) -> Dictionary:
	var re := RegEx.create_from_string("^(https?)://([A-Za-z0-9.-]+)(?::(\\d{1,5}))?(/[^\\s#]*)?(?:#.*)?$")
	var m := re.search(url)
	if m == null:
		return {}
	var scheme := m.get_string(1)
	var port := m.get_string(3).to_int() if not m.get_string(3).is_empty() else (443 if scheme == "https" else 80)
	var path := m.get_string(4) if not m.get_string(4).is_empty() else "/"
	return {"scheme": scheme, "host": m.get_string(2).to_lower(), "port": port, "path": path}


## Only https on GitHub. `test_mode` is true only in the updater test project and adds this computer itself.
static func url_allowed(url: String, test_mode: bool) -> bool:
	var u := parse_url(url)
	if u.is_empty():
		return false
	if test_mode and u["host"] == "127.0.0.1":
		return true
	return u["scheme"] == "https" and u["port"] == 443 and ALLOWED_HOSTS.has(u["host"])


## Checks update.json and returns the entry for one platform, or {"error": text}.
static func parse_manifest(body: PackedByteArray, platform: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {"error": "The update information could not be read."}
	var data: Dictionary = json.data
	var version := str(data.get("version", ""))
	var minimum := str(data.get("minimum_version", ""))
	if parse_version(version).is_empty() or parse_version(minimum).is_empty():
		return {"error": "The update information has no valid version."}
	var files: Variant = data.get("files")
	if not files is Dictionary or not (files as Dictionary).get(platform) is Dictionary:
		return {"error": "This release has no download for this system."}
	var file: Dictionary = files[platform]
	var name := str(file.get("name", ""))
	var sha := str(file.get("sha256", "")).to_lower()
	var size_value: Variant = file.get("size", 0)
	var size := int(size_value) if size_value is float or size_value is int else 0
	var android := platform == "android"
	var valid := name == "SahDoMuSoolFighters-Android.apk" if android else RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9._-]*\\.zip$").search(name) != null
	if not valid \
			or RegEx.create_from_string("^[0-9a-f]{64}$").search(sha) == null \
			or size <= 0 or size > MAX_PACKAGE_BYTES:
		return {"error": "The update information is incomplete."}
	var result := {
		"version": version.trim_prefix("v"), "minimum_version": minimum.trim_prefix("v"),
		"name": name, "size": size, "sha256": sha, "notes": str(data.get("notes", "")).left(4000),
	}
	if android:
		var code: Variant = file.get("version_code")
		if not (code is float or code is int) or code < 1 or code > 2100000000 or int(code) != code:
			return {"error": "The Android build number is invalid."}
		result["version_code"] = int(code)
	return result
