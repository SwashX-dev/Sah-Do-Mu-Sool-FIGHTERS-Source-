extends RefCounted
## GitHub supplies both ends of the clock comparison. The device's timezone is
## for display only. A successful claim is durable per local save, not across
## restored backups, deleted profiles or other devices without an account service.

const Files := preload("res://Scripts/meta/user_files.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const TAG := "v2.1.0"
const API := "https://api.github.com/repos/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/tags/" + TAG
const WEEK := 7 * 86400
const GOLD := 50000
const TOKENS := ["char_gold", "rarity_gold"]
const KEY := "founders_claimed_at"
const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const DAYS := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

static var _start := 0
static var _server := 0
static var _sample_ms := 0
static var _next_ms := 0
static var _checking := false
static var _state := "offline"
## Only read in disposable script runs. Same parsing, validation and commit path.
static var test_response: Array = []


static func _save() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Save")


static func status() -> Dictionary:
	var ends := _start + WEEK if _start > 0 else 0
	var now := _server + (Time.get_ticks_msec() - _sample_ms) / 1000
	var remaining := maxi(0, ends - now)
	var state := _state
	if state == "active" and remaining == 0:
		state = "ended"
	elif _checking and state != "active":
		state = "checking"
	return {"state": state, "remaining": remaining, "ends": ends, "checking": _checking,
		"claimed": int(_save().profile.get(KEY, 0)) > 0}


static func countdown(seconds: int) -> String:
	return "%dd %02d:%02d:%02d" % [seconds / 86400, seconds / 3600 % 24, seconds / 60 % 60, seconds % 60]


static func caption() -> String:
	var s := status()
	if s.claimed:
		return "OG • Claimed"
	match s.state:
		"active": return "OG • " + countdown(s.remaining)
		"ended": return "OG • Ended"
		"pending": return "OG • Soon"
	return "OG Founders"


static func local_end(stamp: int) -> String:
	# Godot exposes the system's current UTC offset, not a historical timezone database.
	var bias := int(Time.get_time_zone_from_system().bias)
	var local := Time.get_datetime_dict_from_unix_time(stamp + bias * 60)
	return "%s %d, %d  %02d:%02d:%02d  (UTC%s%02d:%02d)" % [
		MONTHS[local.month - 1], local.day, local.year, local.hour, local.minute,
		local.second, "-" if bias < 0 else "+", absi(bias) / 60, absi(bias) % 60]


## Normal refreshes coalesce and cache a session sample. A claim always forces
## a new HTTPS response, even after suspension or an apparently valid countdown.
static func refresh(force := false) -> bool:
	if _checking or (not force and Time.get_ticks_msec() < _next_ms):
		return false
	if _state == "ended" or (not force and status().state == "ended"):
		return false
	_checking = true
	var response := await _fetch()
	_checking = false
	_next_ms = Time.get_ticks_msec() + 300000
	_state = "offline"
	if response.size() != 4 or response[0] != HTTPRequest.RESULT_SUCCESS:
		return false
	if response[1] == 404 and _start == 0:
		_state = "pending"
		return false
	if response[1] != 200:
		return false
	var sample := parse_release(response[2], response[3])
	if sample.is_empty() or (_start != 0 and _start != sample.start) or sample.now < _server:
		return false
	_start = sample.start
	_server = sample.now
	_sample_ms = Time.get_ticks_msec()
	_state = "ended" if _server >= _start + WEEK else "active"
	return _state == "active"


static func _fetch() -> Array:
	if Files.is_temporary():
		return test_response
	if DisplayServer.get_name() == "headless" or OS.has_feature("updater_test") or OS.has_feature("editor"):
		return []
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	var request := HTTPRequest.new()
	request.timeout = 8.0
	request.max_redirects = 0
	request.body_size_limit = 1048576
	tree.root.add_child(request)
	var headers := PackedStringArray(["User-Agent: SDMS-Fighters", "Accept: application/vnd.github+json",
		"Cache-Control: no-cache, no-store"])
	var response: Array = []
	# Distinct request URLs avoid serving a previous response's Date at the deadline.
	if request.request(API + "?check=%d" % Time.get_ticks_usec(), headers) == OK:
		response = await request.request_completed
	request.queue_free()
	return response


static func parse_release(headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var release: Dictionary = json.data
	if release.get("tag_name") != TAG or not is_same(release.get("draft"), false) or not is_same(release.get("prerelease"), false):
		return {}
	var published: Variant = release.get("published_at")
	if not published is String:
		return {}
	var iso := RegEx.create_from_string("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")
	if published.length() != 20 or iso.search(published) == null:
		return {}
	var start := _utc(published.left(4), published.substr(5, 2).to_int(), published.substr(8, 2), published.substr(11, 8))
	var date := ""
	for header in headers:
		var name := header.get_slice(":", 0).strip_edges().to_lower()
		var value := header.substr(header.find(":") + 1).strip_edges()
		if name == "age" and value != "0":
			return {}
		if name == "date":
			if date != "" or value == "":
				return {}
			date = value
	var parts := date.split(" ")
	if parts.size() != 6 or parts[5] != "GMT":
		return {}
	var now := _utc(parts[3], MONTHS.find(parts[2]) + 1, parts[1], parts[4])
	if start <= 0 or now < start or parts[0] != DAYS[Time.get_date_dict_from_unix_time(now).weekday] + ",":
		return {}
	return {"start": start, "now": now}


static func _utc(year: String, month: int, day: String, clock: String) -> int:
	if month < 1 or month > 12 or year.to_int() < 1970 or year.length() != 4 or day.length() != 2:
		return 0
	var iso := "%s-%02d-%sT%s" % [year, month, day, clock]
	if RegEx.create_from_string("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}$").search(iso) == null:
		return 0
	# Only pass a known-valid first day to Godot. Round-trip the offsets to
	# reject impossible calendar dates and clock fields without engine errors.
	var value := Time.get_unix_time_from_datetime_string("%s-%02d-01T00:00:00" % [year, month])
	value += (day.to_int() - 1) * 86400 + clock.left(2).to_int() * 3600
	value += clock.substr(3, 2).to_int() * 60 + clock.right(2).to_int()
	return value if Time.get_datetime_string_from_unix_time(value) == iso else 0


static func claim() -> String:
	if status().claimed:
		return "already"
	if _checking:
		return "checking"
	if not await refresh(true):
		return status().state
	var save := _save()
	var current := status()
	if current.claimed:
		return "already"
	if current.state != "active":
		return current.state
	var balance := int(save.profile.coins)
	if balance > save.COIN_LIMIT - GOLD:
		return "full"
	for token in TOKENS:
		if int(save.profile.tokens.get(token, 0)) > Shop.TOKEN_LIMIT - 5:
			return "full"
	var before: Dictionary = save.profile.duplicate(true)
	var items := Exclusive.items_for("og")
	if items.size() != 9 or not Exclusive.grant(items):
		save.profile = before
		return "catalog"
	for token in TOKENS:
		save.profile.tokens[token] = int(save.profile.tokens.get(token, 0)) + 5
	save.profile.coins = balance + GOLD
	save.profile[KEY] = _server
	if not save.commit():
		save.profile = before
		return "save"
	var economy := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Economy")
	if economy != null:
		economy.emit_signal("coins_changed", balance + GOLD, GOLD)
	return "claimed"
