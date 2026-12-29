extends RefCounted
## Opt-in public room. The shared discovery topic is public by design. Only fresh
## public keys and individually sealed WebRTC negotiations ever go on that topic.
## Chat travels on the reliable DTLS channels. Each signed message may take one
## extra hop, so two players behind incompatible NATs can share a mutual peer.

const Signaling := preload("res://Networking/signaling.gd")
const Link := preload("res://Networking/peer_link.gd")
const Box := preload("res://Networking/crypto_box.gd")
const Proto := preload("res://Networking/protocol.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const FriendWire := preload("res://Scripts/social/friend_wire.gd")
const Config := preload("res://Networking/net_config.gd")
const TOPIC := "sdmsf/social/global/1"
const MAX_LINKS := 8
const MAX_KNOWN := 64
const MAX_AGE := 120
const RENDEZVOUS := {
	"here": {"pub": ["s", 520]},
	"link": {"src": ["h", 32], "dst": ["h", 32], "key": ["s", 350], "signature": ["s", 350], "box": ["s", 9500]},
}
const DATA := {
	"badge": {"name": ["s", 16], "char": ["id", 32]},
	"say": {"name": ["s", 16], "char": ["id", 32], "pub": ["s", 520], "mid": ["h", 32], "stamp": ["i", 0, 1 << 40],
			"text": ["s", Proto.TEXT_MAX], "signature": ["s", 350], "hop": ["i", 0, 1]},
}

signal changed()
signal received(player: Dictionary, text: String, mid: String)

var me := {}
var failure := ""
var blocked: Callable
var contact: Callable
var _cfg := {}
var _sig: RefCounted
var _thread: Thread
var _key: CryptoKey
var _pub := ""
var _links := {} # peer fingerprint -> pending or live connection
var _known := {} # bounded discovery / recently active relay speakers
var _seen := {}
var _limits := {}
var _announce_at := 0
var _online := false
var _started := 0
var _timed_out := false


func start(profile: Dictionary, cfg: Dictionary) -> void:
	_cfg = cfg
	me = {"name": Proto.clean_name(profile.name), "char": profile.char, "id": "", "self": true}
	_started = Time.get_ticks_msec()
	_thread = Thread.new()
	if _thread.start(_generate_key) != OK:
		_thread = null
		failure = "Could not start private key generation."


static func _generate_key() -> CryptoKey:
	return Crypto.new().generate_rsa(Box.RSA_BITS)


func _open() -> void:
	_key = _thread.wait_to_finish()
	_thread = null
	if _key == null:
		failure = "Could not secure this connection."
		return
	_pub = _key.save_to_string(true)
	me.id = _pub.sha256_text().left(32)
	_sig = Signaling.new()
	_sig.schema = RENDEZVOUS
	_sig.message.connect(_signal_received)
	_sig.route_ready.connect(_route_ready)
	_sig.open(_cfg, PackedStringArray(["h", "j"]))
	_sig.set_room({"master": TOPIC.sha256_buffer(), "topic": TOPIC.sha256_text().left(32)})
	if _sig.route_count() == 0:
		failure = "No discovery service configured."


func close() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	if _sig != null:
		_sig.close()
		_sig = null
	for a: Dictionary in _links.values():
		a.link.close()
	_links.clear()
	_known.clear()
	_seen.clear()
	_limits.clear()
	_key = null
	_pub = ""
	me.clear()


func status() -> String:
	if failure != "":
		return failure
	if _thread != null:
		return "Preparing an encrypted connection…"
	var count := direct_count()
	if count > 0:
		return "%d direct peer%s  ·  %s" % [count, "" if count == 1 else "s", "Encrypted" if _online else "Discovery interrupted"]
	if not _online:
		return "Discovery unavailable. Retrying…" if _timed_out else "Connecting to discovery…"
	if not _links.is_empty():
		return "Connecting to players…"
	return "Looking for reachable players…"


func direct_count() -> int:
	var n := 0
	for a: Dictionary in _links.values():
		if a.link.is_open and a.has("player"):
			n += 1
	return n


func players() -> Array:
	var out := [me]
	for a: Dictionary in _links.values():
		if a.has("player") and a.link.is_open:
			out.append(a.player)
	for k: Dictionary in _known.values():
		if k.has("via") and not _connected(k.via.id):
			out.append(k.via)
	return out


func _connected(id: String) -> bool:
	return _links.has(id) and _links[id].link.is_open and _links[id].has("player")


func _route_ready(_count: int) -> void:
	_announce_at = 0


func poll() -> void:
	if _thread != null and not _thread.is_alive():
		_open()
		changed.emit()
	if _sig == null:
		return
	_sig.poll()
	var now := Time.get_ticks_msec()
	if _online != (_sig.ready_count() > 0):
		_online = not _online
		_started = now
		_timed_out = false
		changed.emit()
	if not _online and not _timed_out and now - _started > 16000:
		_timed_out = true
		changed.emit()
	if _online and now >= _announce_at:
		_sig.send("h", {"t": "here", "pub": _pub})
		_announce_at = now + 9000
	for id: String in _links.keys():
		var a: Dictionary = _links[id]
		var link: RefCounted = a.link
		link.poll()
		if link.is_dead() or (not a.has("player") and now - link.created_ms > 18000) or now - a.last > 30000:
			_disconnect_peer(id)
		elif link.is_open:
			if now >= a.badge_at:
				var badge := {"t": "badge", "name": me.name, "char": me.char}
				# Optional, session-bound proof for this direct peer only. Never
				# added to public discovery or included in relayed text messages.
				if contact.is_valid() and (not a.has("player") or not _is_blocked(a.player)):
					var card: Dictionary = contact.call(me.id)
					if not card.is_empty():
						badge["contact"] = card
				link.send_ctl(Proto.encode_ctl(badge))
				a.badge_at = now + 8000
		elif a.has("sdp") and now >= a.send_at and _online:
			_send_description(id, a)
			a.send_at = now + 2200
	for id: String in _known.keys():
		var known: Dictionary = _known[id]
		if known.has("via") and now >= known.expires:
			known.erase("via")
			changed.emit()
		if now - known.last > 45000 and not _links.has(id):
			_known.erase(id)


func _disconnect_peer(id: String) -> void:
	_links[id].link.close()
	_links.erase(id)
	if _known.has(id):
		_known[id].retry = Time.get_ticks_msec() + 6000
	changed.emit()


# Fixed capacity token buckets. Keys include per-link and per-speaker limits as
# well as an aggregate bound, so rotating IDs cannot bypass the receive budget.
func _allow(key: String, burst: int, per_second: float) -> bool:
	var now := Time.get_ticks_msec()
	if not _limits.has(key):
		if _limits.size() >= 192:
			_limits.erase(_limits.keys().front())
		_limits[key] = {"at": now, "n": float(burst)}
	var b: Dictionary = _limits[key]
	b.n = minf(burst, b.n + (now - b.at) * per_second / 1000.0)
	b.at = now
	if b.n < 1.0:
		return false
	b.n -= 1.0
	return true


func _remember_key(pub: String) -> String:
	var id := pub.sha256_text().left(32)
	if id == me.id:
		return ""
	if not _known.has(id):
		if _known.size() >= MAX_KNOWN or not pub.begins_with("-----BEGIN PUBLIC KEY-----") or not _allow("keys", 16, 3):
			return ""
		var key := CryptoKey.new()
		if key.load_from_string(pub, true) != OK or key.save_to_string(true) != pub:
			return ""
		_known[id] = {"key": key, "retry": 0}
	_known[id].last = Time.get_ticks_msec()
	return id


func _signal_received(m: Dictionary) -> void:
	if m.t == "here":
		var id := _remember_key(m.pub)
		if id.is_empty() or _links.has(id) or _links.size() >= MAX_LINKS or Time.get_ticks_msec() < _known[id].retry:
			return
		# Deterministic offerer. A new arrival may have missed our last beacon.
		if _allow("reply", 1, 0.5):
			_announce_at = 0
		if id < me.id:
			return
		if not _allow("attempt", MAX_LINKS, 1):
			return
		var secret := Crypto.new().generate_random_bytes(32)
		var wrapped := Crypto.new().encrypt(_known[id].key, secret)
		if wrapped.size() != 256:
			return
		var key := Marshalls.raw_to_base64(wrapped)
		_connect_peer(id, secret, key, _sign(_offer_proof(me.id, id, key)))
	elif m.t == "link" and m.dst == me.id and _known.has(m.src) and _allow("signal", 40, 16):
		_accept_description(m)


static func _offer_proof(src: String, dst: String, key: String) -> PackedByteArray:
	return (TOPIC + "/offer/" + src + "/" + dst + "/" + key).sha256_buffer()


func _sign(digest: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256, digest, _key))


func _verified(id: String, digest: PackedByteArray, signature: String) -> bool:
	if signature.length() != 344:
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, digest, Marshalls.base64_to_raw(signature), _known[id].key)


func _connect_peer(id: String, secret: PackedByteArray, key: String, signature: String) -> void:
	var link := Link.new()
	var a := {"link": link, "key": key, "signature": signature, "box": Box.from_secret(secret, TOPIC),
			"candidates": [], "remote": [], "send_at": 0, "last": Time.get_ticks_msec(), "badge_at": 0}
	_links[id] = a
	link.local_description.connect(_description.bind(id))
	link.local_candidates.connect(_candidates.bind(id))
	link.ctl_packet.connect(_packet.bind(id))
	if not link.open(Config.ice_servers(_cfg, _sig.turn), _cfg.force_relay, me.id < id):
		failure = "WebRTC is unavailable on this device."
		_disconnect_peer(id)
		return
	changed.emit()


func _description(_kind: String, sdp: String, id: String) -> void:
	_links[id].sdp = sdp


func _candidates(list: Array, id: String) -> void:
	var a: Dictionary = _links[id]
	for c: Array in Link.clean_candidates(list):
		if a.candidates.size() < 16:
			a.candidates.append(c)
	a.send_at = 0


func _send_description(id: String, a: Dictionary) -> void:
	# Repeat a complete offer/answer with trickled ICE, so a dropped QoS 0
	# announcement never leaves a connection without its candidates.
	var body := {"sdp": a.sdp, "c": a.candidates.duplicate()}
	while true:
		var payload := Marshalls.raw_to_base64(a.box.seal_json(body, me.id + id))
		if payload.length() <= 9500:
			_sig.send("j", {"t": "link", "src": me.id, "dst": id, "key": a.key, "signature": a.signature, "box": payload})
			return
		if body.c.is_empty():
			return
		body.c.pop_front()


func _accept_description(m: Dictionary) -> void:
	var id: String = m.src
	if not _links.has(id):
		if id >= me.id or _links.size() >= MAX_LINKS or Time.get_ticks_msec() < _known[id].retry:
			return
		if m.key.length() != 344 or not _allow("attempt", MAX_LINKS, 1) or not _verified(id, _offer_proof(id, me.id, m.key), m.signature):
			return
		var secret := Crypto.new().decrypt(_key, Marshalls.base64_to_raw(m.key))
		if secret.size() != 32:
			return
		_connect_peer(id, secret, "", "")
		if not _links.has(id):
			return
	var a: Dictionary = _links[id]
	if a.link.is_open:
		return
	var data: Dictionary = a.box.open_json(Marshalls.base64_to_raw(m.box), id + me.id)
	var sdp: Variant = data.get("sdp")
	if not (sdp is String) or sdp.length() > Proto.SDP_MAX or not sdp.begins_with("v=0"):
		return
	if not a.link.remote_set and not a.link.set_remote("offer" if id < me.id else "answer", sdp):
		return
	for c: Array in Link.clean_candidates(data.get("c")):
		if c[2] not in a.remote and a.remote.size() < Link.MAX_REMOTE_CANDIDATES:
			a.remote.append(c[2])
			a.link.add_remote_candidate(c[0], c[1], c[2])


static func _message_digest(m: Dictionary) -> PackedByteArray:
	return JSON.stringify([TOPIC, m.pub, m.name, m.char, m.mid, m.stamp, m.text]).sha256_buffer()


func _remember(mid: String) -> void:
	if _seen.size() >= 2048:
		_seen.erase(_seen.keys().front())
	_seen[mid] = true


func send(text: String) -> String:
	if direct_count() == 0:
		return "offline"
	if text.is_empty() or text.length() > Proto.TEXT_MAX or Proto.clean_text(text) != text:
		return "empty"
	if Policy.contains_contact(text):
		return "private"
	if not _allow("out", 4, 0.75):
		return "rate"
	var msg := {"t": "say", "pub": _pub, "name": me.name, "char": me.char, "mid": Box.random_hex(16),
			"stamp": int(Time.get_unix_time_from_system()), "text": text, "hop": 0}
	msg.signature = _sign(_message_digest(msg))
	if not _broadcast(msg):
		return "offline"
	_remember(msg.mid)
	received.emit(me, text, msg.mid)
	return ""


func _broadcast(m: Dictionary, except: String = "") -> bool:
	var bytes := Proto.encode_ctl(m)
	var sent := false
	for id: String in _links:
		if id != except and _connected(id) and not _is_blocked(_links[id].player):
			if _links[id].link.send_ctl(bytes):
				sent = true
	return sent


func _is_blocked(player: Dictionary) -> bool:
	return blocked.is_valid() and blocked.call(player)


func _packet(bytes: PackedByteArray, from: String) -> void:
	if bytes.is_empty() or bytes.size() > 3072 or not _allow("link" + from, 24, 8) or not Proto.utf8_ok(bytes):
		return
	var parser := JSON.new()
	if parser.parse(bytes.get_string_from_utf8()) != OK:
		return
	var m := Proto.validate(parser.data, DATA)
	if m.is_empty():
		return
	var a: Dictionary = _links[from]
	var player := {"id": from, "name": Proto.clean_name(m.name), "char": m.char, "self": false}
	if m.t == "badge":
		a.last = Time.get_ticks_msec()
		if parser.data.get("contact") is Dictionary and _allow("profile" + from, 2, 0.5):
			var id := FriendWire.verify_card(parser.data.contact, "global/" + from)
			if id != "":
				player["friend_code"] = id
		if not a.has("player") or a.player != player:
			a.player = player
			_known[from].erase("via")
			changed.emit()
		return
	if not a.has("player") or _is_blocked(a.player) or _seen.has(m.mid) or m.text.is_empty():
		return
	if Proto.clean_text(m.text) != m.text or Policy.contains_contact(m.text):
		return
	if absi(m.stamp - int(Time.get_unix_time_from_system())) > MAX_AGE or not _allow("in", 24, 10):
		return
	var origin := _remember_key(m.pub)
	if origin.is_empty() or (m.hop == 0 and origin != from) or not _verified(origin, _message_digest(m), m.signature):
		return
	_remember(m.mid)
	player.id = origin
	if _connected(origin):
		player = _links[origin].player
	if _is_blocked(player) or not _allow("speaker" + origin, 5, 1):
		return
	if not _connected(origin):
		player.relayed = true
		_known[origin].via = player
		_known[origin].expires = Time.get_ticks_msec() + 30000
	if m.hop == 0 and _allow("forward", 12, 5):
		m.hop = 1
		_broadcast(m, from)
	received.emit(player, m.text, m.mid)
