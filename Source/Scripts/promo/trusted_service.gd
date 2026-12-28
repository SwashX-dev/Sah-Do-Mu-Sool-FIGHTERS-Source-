extends RefCounted
## Optional integration for authenticated accounts. Configure only from a trusted
## login adapter, never from save data, a voucher, a lobby or a remote manifest.
## The session callback supplies an opaque account fingerprint and a short-lived
## bearer token. Neither is written to the profile or included in diagnostics.

const Files := preload("res://Scripts/meta/user_files.gd")
static var endpoint := ""
static var session := Callable()


static func fingerprint(value: Variant) -> bool:
	return value is String and value.length() == 64 and value == value.to_lower() \
		and value.is_valid_hex_number(false) and not value.begins_with("-") and not value.begins_with("+")


func _credentials() -> Dictionary:
	if not endpoint.begins_with("https://") or not session.is_valid():
		return {}
	var auth: Variant = session.call()
	if not auth is Dictionary or not fingerprint(auth.get("account")) or not auth.get("token") is String:
		return {}
	if auth.token.is_empty() or "\r" in auth.token or "\n" in auth.token:
		return {}
	return auth


func account() -> String:
	return _credentials().get("account", "")


## Server verifies the proof against its own allowlist, checks account, UTC and
## caps, and atomically records the request. An exact retry after a lost reply or
## failed save must return the original receipt without consuming another use.
## Never accept rewards from HTTP. All grants come from the packaged catalogue.
func authorize(proof: String, owner: String, client: String, ordinal: int) -> String:
	var auth := _credentials()
	if owner.is_empty() or auth.get("account") != owner:
		return "offline"
	var digest := proof.sha256_text()
	var tx := ("%s/%s/%s/%d" % [digest, owner, client, ordinal]).sha256_text()
	var reply := await _post({"proof": proof, "account": owner, "request_id": tx}, auth.token)
	if account() != owner:
		return "account"
	if not reply.get("ok") is bool:
		return "offline"
	if not reply.ok:
		if reply.get("reason") is String and reply.reason in ["disabled", "early", "expired", "used", "account", "limit"]:
			return reply.reason
		return "offline"
	if not is_same(reply.get("account"), owner) or not is_same(reply.get("commitment"), digest) \
			or not is_same(reply.get("request_id"), tx):
		return "offline"
	return "authorized"


func _post(body: Dictionary, token: String) -> Dictionary:
	if Files.is_temporary():
		return {}
	var request := HTTPRequest.new()
	request.max_redirects = 0
	request.timeout = 10.0
	request.body_size_limit = 4096
	(Engine.get_main_loop() as SceneTree).root.add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json", "Cache-Control: no-store",
		"Authorization: Bearer " + token])
	var reply: Array = []
	if request.request(endpoint, headers, HTTPClient.METHOD_POST, JSON.stringify(body)) == OK:
		reply = await request.request_completed
	request.queue_free()
	if reply.size() != 4 or reply[0] != HTTPRequest.RESULT_SUCCESS or reply[1] != 200:
		return {}
	var parsed: Variant = Files.parse(reply[3].get_string_from_utf8())
	return parsed if parsed is Dictionary else {}
