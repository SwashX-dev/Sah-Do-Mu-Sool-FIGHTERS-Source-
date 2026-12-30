extends RefCounted
## Loads network_config.json, applies user://network_config.json on top and drops anything malformed.
##
## Relays must speak TURN over UDP ("turn:"). The WebRTC library does not support TURN over TCP or TLS.
## Browsers do, so "turns:" addresses in the same entry are used there and ignored by every other build.
## TURN entry: {"urls": ["turn:relay.example.org:3478"], "username": "..", "credential": ".."}

const SHIPPED := "res://Networking/network_config.json"
const OVERRIDE := "user://network_config.json"
const DEFAULTS := {
	"signaling_url": "",
	"mqtt_brokers": ["wss://broker.emqx.io:8084/mqtt", "wss://broker.hivemq.com:8884/mqtt", "wss://test.mosquitto.org:8081/mqtt"],
	"stun": ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302", "stun:stun.cloudflare.com:3478"],
	"turn": [],
	"force_relay": false,
}


static func load_config() -> Dictionary:
	var merged := DEFAULTS.duplicate(true)
	for path: String in [SHIPPED, OVERRIDE]:
		if not FileAccess.file_exists(path):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			for k: String in DEFAULTS:
				if (parsed as Dictionary).has(k):
					merged[k] = parsed[k]
	return clean(merged)


static func clean(raw: Dictionary, web: bool = OS.has_feature("web")) -> Dictionary:
	var out := {"signaling_url": "", "mqtt_brokers": [], "stun": [], "turn": [], "force_relay": raw.get("force_relay") == true}
	var url := str(raw.get("signaling_url", ""))
	if url.begins_with("wss://") or url.begins_with("ws://"):
		out.signaling_url = url
	for b: Variant in _array(raw.get("mqtt_brokers")):
		if b is String and (b as String).begins_with("wss://") and out.mqtt_brokers.size() < 5:
			out.mqtt_brokers.append(b)
	for s: Variant in _array(raw.get("stun")):
		if s is String and (s as String).begins_with("stun:") and out.stun.size() < 6:
			out.stun.append(s)
	out.turn = clean_turn(raw.get("turn"), web)
	return out


## Also used for relay credentials handed out by a self-hosted signaling server.
static func clean_turn(raw: Variant, web: bool = OS.has_feature("web")) -> Array:
	var out := []
	for t: Variant in _array(raw):
		if not (t is Dictionary) or out.size() >= 2:
			continue
		var urls := []
		for u: Variant in _array((t as Dictionary).get("urls")):
			if u is String and (u as String).length() < 200 and ((u as String).begins_with("turn:") or web and (u as String).begins_with("turns:")) and urls.size() < 3:
				urls.append(u)
		var user: Variant = (t as Dictionary).get("username", "")
		var cred: Variant = (t as Dictionary).get("credential", "")
		if not urls.is_empty() and user is String and cred is String and (user as String).length() < 256 and (cred as String).length() < 256:
			out.append({"urls": urls, "username": user, "credential": cred})
	return out


static func ice_servers(cfg: Dictionary, extra_turn: Array = []) -> Array:
	var servers := []
	for s: String in cfg.stun:
		servers.append({"urls": [s]})
	servers.append_array(cfg.turn)
	servers.append_array(extra_turn)
	return servers


static func _array(v: Variant) -> Array:
	return v if v is Array else []
