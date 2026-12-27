extends RefCounted
## Small HTTP client for the updater. Follows redirects itself so that every address is checked first,
## and continues a partial file with a Range request. Runs on the main thread without blocking it.

const Feed = preload("res://Scripts/update/release_feed.gd")
const MAX_REDIRECTS := 6
const FRAME_BUDGET_US := 5000

signal progress(done: int)

var test_mode := false
var cancelled := false
var _tree: SceneTree


func _init(tree: SceneTree, allow_local: bool) -> void:
	_tree = tree
	test_mode = allow_local


## Downloads a small file into memory. {"error"} or {"body"}. `timeout_s` covers the whole request.
func fetch_bytes(url: String, max_bytes: int, timeout_s: float) -> Dictionary:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	var r: Dictionary = await _open(url, 0, deadline)
	if r.has("error"):
		return r
	if r["code"] != 200:
		return {"error": "http", "code": r["code"]}
	var http: HTTPClient = r["http"]
	var body := PackedByteArray()
	while http.get_status() == HTTPClient.STATUS_BODY:
		http.poll()
		var chunk := http.read_response_body_chunk()
		if chunk.is_empty():
			if Time.get_ticks_msec() > deadline:
				return {"error": "timeout"}
			await _tree.process_frame
			continue
		body.append_array(chunk)
		if body.size() > max_bytes:
			return {"error": "too_large"}
	var length := http.get_response_body_length()
	http.close()
	if length >= 0 and body.size() != length:
		return {"error": "interrupted"}
	return {"body": body}


## Downloads to `path`, continuing whatever is already there. Returns "" on success, otherwise a reason.
## An interrupted download leaves the partial file in place, so the next call resumes it.
func fetch_file(url: String, path: String, expected_size: int, stall_timeout_s: float) -> String:
	var have := 0
	if FileAccess.file_exists(path):
		var old := FileAccess.open(path, FileAccess.READ)
		have = old.get_length() if old != null else 0
		old = null
	if have > expected_size:
		DirAccess.remove_absolute(path)
		have = 0
	if have == expected_size:
		return ""
	var stall_ms := int(stall_timeout_s * 1000.0)
	var r: Dictionary = await _open(url, have, Time.get_ticks_msec() + stall_ms)
	if r.has("error"):
		return r["error"]
	var http: HTTPClient = r["http"]
	var code: int = r["code"]
	if code == 416:
		DirAccess.remove_absolute(path)
		return "interrupted"
	if code == 206:
		var range_header: String = r["headers"].get("content-range", "")
		if not range_header.begins_with("bytes %d-" % have):
			DirAccess.remove_absolute(path)
			return "interrupted"
	elif code == 200:
		have = 0
	else:
		return "http %d" % code
	var file := FileAccess.open(path, FileAccess.READ_WRITE if have > 0 else FileAccess.WRITE)
	if file == null:
		return "disk"
	file.seek(have)
	var last_data := Time.get_ticks_msec()
	while http.get_status() == HTTPClient.STATUS_BODY:
		if cancelled:
			http.close()
			return "cancelled"
		var frame_end := Time.get_ticks_usec() + FRAME_BUDGET_US
		var got := false
		while http.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_usec() < frame_end:
			http.poll()
			if http.get_status() != HTTPClient.STATUS_BODY:
				break
			var chunk := http.read_response_body_chunk()
			if chunk.is_empty():
				break
			got = true
			have += chunk.size()
			if have > expected_size:
				file.close()
				http.close()
				DirAccess.remove_absolute(path)
				return "size"
			if not file.store_buffer(chunk):
				return "disk"
		if got:
			last_data = Time.get_ticks_msec()
			progress.emit(have)
		elif Time.get_ticks_msec() - last_data > stall_ms:
			http.close()
			return "timeout"
		await _tree.process_frame
	http.close()
	file.close()
	return "" if have == expected_size else "interrupted"


## Sends the request and follows redirects. {"http","code","headers"} or {"error"}.
func _open(url: String, offset: int, deadline: int) -> Dictionary:
	for _i in MAX_REDIRECTS:
		if not Feed.url_allowed(url, test_mode):
			return {"error": "blocked_url"}
		var u := Feed.parse_url(url)
		var http := HTTPClient.new()
		http.read_chunk_size = 262144
		var tls: TLSOptions = TLSOptions.client() if u["scheme"] == "https" else null
		if http.connect_to_host(u["host"], u["port"], tls) != OK:
			return {"error": "offline"}
		while http.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
			http.poll()
			if cancelled or Time.get_ticks_msec() > deadline:
				return {"error": "cancelled" if cancelled else "timeout"}
			await _tree.process_frame
		if http.get_status() != HTTPClient.STATUS_CONNECTED:
			return {"error": "offline"}
		var headers := PackedStringArray(["User-Agent: SahDoMuSoolFighters-Updater", "Accept: */*"])
		if offset > 0:
			headers.append("Range: bytes=%d-" % offset)
		if http.request(HTTPClient.METHOD_GET, u["path"], headers) != OK:
			return {"error": "offline"}
		while http.get_status() == HTTPClient.STATUS_REQUESTING:
			http.poll()
			if cancelled or Time.get_ticks_msec() > deadline:
				return {"error": "cancelled" if cancelled else "timeout"}
			await _tree.process_frame
		if not http.has_response():
			return {"error": "interrupted"}
		var answer := {}
		for line in http.get_response_headers():
			var colon := line.find(":")
			if colon > 0:
				answer[line.left(colon).strip_edges().to_lower()] = line.substr(colon + 1).strip_edges()
		var code := http.get_response_code()
		if code in [301, 302, 303, 307, 308]:
			var target: String = answer.get("location", "")
			http.close()
			if target.begins_with("/"):
				var port := "" if u["port"] in [80, 443] else ":%d" % u["port"]
				target = "%s://%s%s%s" % [u["scheme"], u["host"], port, target]
			url = target
			continue
		return {"http": http, "code": code, "headers": answer}
	return {"error": "redirects"}
