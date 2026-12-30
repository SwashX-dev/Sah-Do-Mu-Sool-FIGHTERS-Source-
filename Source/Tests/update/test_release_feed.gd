extends SceneTree
## Version comparison, allowed addresses and update.json validation.

const Feed = preload("res://Scripts/update/release_feed.gd")

var _failed := false


func _initialize() -> void:
	_versions()
	_urls()
	_manifest()
	_android()
	_release_manifest("1.1.1", "Sah Do Mu Sool: FIGHTERS — The Expansion & Customization Update", ["1.0.0", "1.1.0"])
	_release_manifest("1.1.2", "Sah Do Mu Sool: FIGHTERS — Completion & Stability Update", ["1.0.0", "1.1.0", "1.1.1"])
	_release_manifest("2.0.0", "Sah Do Mu Sool: FIGHTERS — The Legacy Update", ["1.0.0", "1.1.0", "1.1.1", "1.1.2"])
	_release_manifest("2.1.0", "Sah Do Mu Sool: FIGHTERS — Rivals & Legacy", ["1.0.0", "1.1.0", "1.1.1", "1.1.2", "2.0.0"])
	_release_manifest("2.2.0", "Sah Do Mu Sool: FIGHTERS — Beyond the Dojo", ["1.0.0", "1.1.0", "1.1.1", "1.1.2", "2.0.0", "2.1.0"], true)
	_release_manifest("2.2.1", "Sah Do Mu Sool: FIGHTERS — Community Polish (1/3)", ["1.0.0", "1.1.0", "1.1.1", "1.1.2", "2.0.0", "2.1.0", "2.2.0"], true)
	_no_linux_package()
	_package_limit()
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	_failed = _failed or not ok


func _versions() -> void:
	var ordered: Array[String] = ["0.9.9", "1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta.2",
		"1.0.0-beta.11", "1.0.0", "1.0.1", "1.0.10", "1.1.0", "1.1.1", "1.1.2", "1.2.0", "2.0.0", "2.1.0", "2.2.0", "10.0.0"]
	var ok := true
	for i in ordered.size():
		for j in ordered.size():
			ok = ok and Feed.compare_versions(ordered[i], ordered[j]) == signi(i - j)
	_check(ok, "semantic versions sort correctly")
	_check(Feed.compare_versions("v1.2.3", "1.2.3+build.5") == 0, "leading v and build data are ignored")
	_check(Feed.compare_versions("latest", "1.0.0") == 0 and Feed.compare_versions("9.9", "1.0.0") == 0, "unreadable versions never win")


func _urls() -> void:
	var good := ["https://github.com/a/b/releases/latest/download/update.json", "https://release-assets.githubusercontent.com/x?y=z"]
	var bad := ["http://github.com/a", "https://github.com.evil.example/a", "https://evil.example/github.com", "https://github.com:8443/a",
		"https://github.com@evil.example/a", "file:///C:/a", "https://raw.githubusercontent.com/a", "http://127.0.0.1/a", ""]
	for url: String in good:
		_check(Feed.url_allowed(url, false), "allowed: " + url)
	for url: String in bad:
		_check(not Feed.url_allowed(url, false), "refused: " + url)
	_check(Feed.url_allowed("http://127.0.0.1:8000/a", true) and not Feed.url_allowed("http://10.0.0.1/a", true), "the test mode adds only this computer")


func _manifest() -> void:
	var entry := {"name": "Game-Windows.zip", "size": 10, "sha256": "a".repeat(64)}
	var base := {"version": "1.1.0", "minimum_version": "1.0.0", "files": {"windows": entry}}
	_check(Feed.parse_manifest(JSON.stringify(base).to_utf8_buffer(), "windows").get("version") == "1.1.0", "a valid update.json is accepted")
	_check(Feed.parse_manifest(JSON.stringify(base).to_utf8_buffer(), "macos").has("error"), "a missing platform is refused")
	_check(Feed.parse_manifest("<html>".to_utf8_buffer(), "windows").has("error"), "a page that is not JSON is refused")
	for change: Dictionary in [{"name": "../x.zip"}, {"name": "x.exe"}, {"size": 0}, {"size": "10"}, {"size": 1e12}, {"sha256": "abc"}]:
		var copy := base.duplicate(true)
		(copy["files"]["windows"] as Dictionary).merge(change, true)
		_check(Feed.parse_manifest(JSON.stringify(copy).to_utf8_buffer(), "windows").has("error"), "refused: %s" % change)


## 2.1 had no Linux game. Its manifest must not send a Linux player to another system's package.
func _android() -> void:
	var file := {"name": "SahDoMuSoolFighters-Android.apk", "size": 1250000000, "sha256": "a".repeat(64), "version_code": 2020001}
	var data := {"version": "2.2.0", "minimum_version": "2.2.0", "files": {"android": file}}
	var body := JSON.stringify(data).to_utf8_buffer()
	_check(Feed.parse_manifest(body, "android").get("version_code") == 2020001, "Android build number independent of gameplay version")
	_check(Feed.parse_manifest(body, "windows").has("error"), "Android-only feed is not a desktop update")
	for change: Dictionary in [{"version_code": -1}, {"version_code": 5.1}, {"version_code": "7"}, {"version_code": 2100000001}, {"name": "other.apk"}, {"name": "../SahDoMuSoolFighters-Android.apk"}, {"name":"game.zip"}, {"sha256":"bad"}]:
		var altered := data.duplicate(true)
		altered.files.android.merge(change, true)
		_check(Feed.parse_manifest(JSON.stringify(altered).to_utf8_buffer(), "android").has("error"), "refuse malformed Android package " + str(change))


func _no_linux_package() -> void:
	var entry := {"name": "SahDoMuSoolFighters-Windows.zip", "size": 10, "sha256": "a".repeat(64)}
	var data := {"version": "2.1.0", "minimum_version": "2.1.0", "files": {"windows": entry, "macos": entry}}
	_check(Feed.parse_manifest(JSON.stringify(data).to_utf8_buffer(), "linux").has("error"), "a release without a Linux package offers nothing on Linux")


## The published clients refuse anything larger, so a release must never cross this line.
func _package_limit() -> void:
	var entry := {"name": "Game-Windows.zip", "size": Feed.MAX_PACKAGE_BYTES - 1, "sha256": "a".repeat(64)}
	var data := {"version": "2.1.0", "minimum_version": "2.1.0", "files": {"windows": entry}}
	_check(Feed.MAX_PACKAGE_BYTES == 2147483648, "the package limit is still 2 GiB")
	_check(Feed.parse_manifest(JSON.stringify(data).to_utf8_buffer(), "windows").get("size") == Feed.MAX_PACKAGE_BYTES - 1,
		"a package just under 2 GiB keeps its exact size")
	entry.size = Feed.MAX_PACKAGE_BYTES + 1
	_check(Feed.parse_manifest(JSON.stringify(data).to_utf8_buffer(), "windows").has("error"), "a package over 2 GiB is refused")


func _release_manifest(version: String, title: String, clients: Array, linux := false) -> void:
	var base := {"schema": 1, "version": version, "minimum_version": version, "title": title,
		"notes": title + "\n\nRelease details.", "files": {
			"windows": {"name": "SahDoMuSoolFighters-Windows.zip", "size": 320000000, "sha256": "b".repeat(64)},
			"macos": {"name": "SahDoMuSoolFighters-macOS.zip", "size": 350000000, "sha256": "c".repeat(64)},
		}}
	if linux:
		base.files["linux"] = {"name": "SahDoMuSoolFighters-Linux.zip", "size": 330000000, "sha256": "d".repeat(64)}
	_check(title.length() <= 64, "the release title fits the previous update prompts")
	for platform: String in base.files:
		var parsed := Feed.parse_manifest(JSON.stringify(base).to_utf8_buffer(), platform)
		_check(not parsed.has("error") and parsed.get("version") == version, platform + " accepts the " + version + " manifest")
		_check(parsed.get("minimum_version") == version, platform + " requires matching online versions")
		_check(str(parsed.get("notes", "")).get_slice("\n", 0) == title, platform + " preserves the title for old clients")
		_check(parsed.get("name") == base.files[platform].name, platform + " keeps its established package name")
		for previous: String in clients:
			_check(Feed.compare_versions(str(parsed.get("version", "")), previous) > 0 and
				Feed.compare_versions(str(parsed.get("minimum_version", "")), previous) > 0,
				"v%s discovers %s and requires it for online play (%s)" % [previous, version, platform])
		_check(Feed.compare_versions(str(parsed.get("version", "")), version) == 0,
			platform + " does not offer " + version + " to itself")
