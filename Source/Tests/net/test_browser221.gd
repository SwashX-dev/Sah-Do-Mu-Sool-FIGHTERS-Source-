extends SceneTree
## The parts of browser support that behave the same in every build: keys made by a page, room keys in steps,
## route rules, reconnects after a stall, and messages. Tests/net/browser221/run.mjs covers a real browser. No sockets
## leave this machine.

const Box := preload("res://Networking/crypto_box.gd")
const Browser := preload("res://Networking/browser.gd")
const KeyWork := preload("res://Networking/key_work.gd")
const NetConfig := preload("res://Networking/net_config.gd")
const NetScript := preload("res://Networking/net.gd")
const PeerLink := preload("res://Networking/peer_link.gd")
const Proto := preload("res://Networking/protocol.gd")
const Signaling := preload("res://Networking/signaling.gd")
const Ws := preload("res://Networking/ws_signal_client.gd")
const Mqtt := preload("res://Networking/mqtt_client.gd")

## crypto.subtle.deriveBits for the code K7MX42.
const PAGE_MASTER := "ztUynpPYrrtce1eJnEa1/SpNegfGdfpBpqq8iNHPxt8="

var fails := 0


class Wire extends RefCounted:
	var last_rx_ms := 0
	var is_open := true
	var sent: Array = []
	func send_ctl(b: PackedByteArray) -> bool:
		sent.append(Proto.parse_ctl(b).get("t"))
		return true
	func send_input(_b: PackedByteArray) -> bool: return true
	func poll() -> void: pass
	func close() -> void: is_open = false
	func is_dead() -> bool: return not is_open


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	await process_frame
	_keys()
	await _work()
	_rules()
	_messages()
	_stall()
	await _routes()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)


## A key in the form WebCrypto exports: PKCS#8 around what the engine writes. Never the same key twice.
func _page_key() -> String:
	var lines := Array(Crypto.new().generate_rsa(Box.RSA_BITS).save_to_string().strip_edges().split("\n"))
	var inner := Marshalls.base64_to_raw("".join(lines.slice(1, -1)))
	var body := PackedByteArray([2, 1, 0, 0x30, 13, 6, 9, 0x2A, 0x86, 0x48, 0x86, 0xF7, 13, 1, 1, 1, 5, 0, 4, 0x82, inner.size() >> 8, inner.size() & 255])
	body.append_array(inner)
	var der := PackedByteArray([0x30, 0x82, body.size() >> 8, body.size() & 255])
	der.append_array(body)
	return "-----BEGIN PRIVATE KEY-----\n" + Marshalls.raw_to_base64(der) + "\n-----END PRIVATE KEY-----\n"


func _keys() -> void:
	var key: Variant = KeyWork.read_key(_page_key())
	check(key is CryptoKey, "a private key exported by a browser loads")
	if key is CryptoKey:
		var pub := CryptoKey.new()
		var text: String = key.save_to_string(true)
		check(text.begins_with("-----BEGIN PUBLIC KEY-----") and text.length() <= Proto.SIGNAL_SCHEMA.find.pub[1] and pub.load_from_string(text, true) == OK, "its public half fits a search message")
		var secret := Crypto.new().generate_random_bytes(32)
		check(Crypto.new().decrypt(key, Crypto.new().encrypt(pub, secret)) == secret, "a native host can wrap the session secret for it")
		check((key.save_to_string() as String).begins_with("-----BEGIN RSA PRIVATE KEY-----"), "friend profiles store it in their usual form")
	for bad: String in ["", "null", "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n"]:
		check(KeyWork.read_key(bad) == null, "an unusable answer is no key (%d characters)" % bad.length())
	var native := Box.derive_room("K7MX42")
	check(KeyWork.read_master(PAGE_MASTER) == native, "WebCrypto and the engine give the same room keys")
	check(KeyWork.read_master("") == null and KeyWork.read_master(PAGE_MASTER.left(40)) == null, "a short room key is refused")
	var steps := KeyWork.new()
	steps.in_steps("K7MX42")
	var calls := 0
	var worst := 0
	while true:
		var began := Time.get_ticks_usec()
		var busy: bool = steps.is_alive()
		worst = maxi(worst, Time.get_ticks_usec() - began)
		calls += 1
		if not busy:
			break
	check(steps.wait_to_finish() == native and calls > 5, "room keys in %d steps are the same, longest step %.1f ms" % [calls, worst / 1000.0])


func _work() -> void:
	var rsa := KeyWork.rsa()
	var room := KeyWork.room("K7MX42")
	check(rsa.is_alive() and room.is_alive(), "key work does not block")
	while rsa.is_alive() or room.is_alive():
		await process_frame
	check(rsa.wait_to_finish() is CryptoKey and room.wait_to_finish() == Box.derive_room("K7MX42"), "worker threads deliver both kinds of keys")
	check(KeyWork.rsa().wait_to_finish() is CryptoKey, "waiting for a worker thread works as with a Thread")
	var none := KeyWork.nothing()
	check(not none.is_alive() and none.wait_to_finish() == null, "empty work is finished")


func _rules() -> void:
	check(not Browser.active() and Browser.page() == null and Browser.has_webrtc() and not Browser.offline() and not Browser.secure_page(), "native builds never ask a page")
	check(not Browser.can_dial("ws://play.example.org", true) and Browser.can_dial("wss://play.example.org", true) and Browser.can_dial("ws://play.example.org", false), "a secure page only opens secure sockets")
	var entry := {"urls": ["turns:relay.example.org:443?transport=tcp", "turn:relay.example.org:3478"], "username": "u", "credential": "c"}
	check(NetConfig.clean_turn([entry], true)[0].urls == entry.urls, "a browser uses the TLS relay")
	check(NetConfig.clean_turn([entry], false)[0].urls == ["turn:relay.example.org:3478"], "other builds leave it out")
	check(NetConfig.clean({"stun": ["stun:a:1"], "mqtt_brokers": ["ws://plain"], "signaling_url": "javascript:1"}, true).mqtt_brokers.is_empty(), "a browser accepts no plain broker either")
	var line := "candidate:1 1 UDP 2122317823 8a9b0c1d-0000-4000-8000-000000000000.local 50000 typ host"
	check(PeerLink.clean_candidates([["0", 0, "a=" + line], ["0", 0, line]]) == [["0", 0, line], ["0", 0, line]], "candidates reach a browser in the bare form, hidden addresses included")
	check(PeerLink.clean_candidates([["0", 0, ""], ["0", 0, line + "\na=x"], ["0", 0, "x" + line]]).is_empty(), "end marks and injected lines are dropped")
	var sig := Signaling.new()
	sig.open({"signaling_url": "", "mqtt_brokers": []}, PackedStringArray(["h"]))
	check(sig.is_hopeless(), "no routes at all is recognised")
	sig.close()


func _messages() -> void:
	for key: String in NetScript.TEXT:
		for web: bool in [false, true]:
			var text: String = NetScript.message_for(key, "2.2.1", "2.2.0", web)
			check(text.length() > 10 and not text.contains("%"), "%s message, web %s" % [key, web])
	check(NetScript.message_for("version", "2.2.1", "2.2.0", false) == "Different game versions. Yours is 2.2.1, the host has 2.2.0.", "native version text is unchanged")
	check(NetScript.message_for("version", "2.2.9", "2.2.10", true).ends_with("Reload this page to update."), "an old page asks for a reload")
	check(NetScript.message_for("version", "2.2.10", "2.2.9", true).ends_with("The host has to update."), "a newer page does not")


## A machine that slept, or a tab that was hidden in a match, comes back with old clocks.
func _stall() -> void:
	for host: bool in [true, false]:
		var net: Node = NetScript.new()
		root.add_child(net)
		net.set_process(false)
		net.set_physics_process(false)
		net.config = {"signaling_url": "", "mqtt_brokers": [], "stun": [], "turn": [], "force_relay": false}
		var link := Wire.new()
		var now := Time.get_ticks_msec()
		link.last_rx_ms = now - 20000
		net.state = net.S.LOBBY
		net._host = host
		net._phase = "open"
		net.lobby = {"players": [{"slot": 0, "connected": true, "ready": false}, {"slot": 1, "connected": true, "ready": false}]}
		var lost: Array = []
		net.peer_left.connect(func(why: String) -> void: lost.append(why))
		if host:
			net._peers[1] = {"slot": 1, "link": link, "token": "t", "cid": "c", "pub": "p", "interrupted": false, "lost": 0, "ping": -1.0, "jitter": 0.0, "ping_at": 0, "bad": 0, "ctl_window": 0, "ctl_count": 0}
		else:
			net._link = link
			net._welcomed = true
			net._token = "t"
			net._slot = 1
		net._poll_at = now - 20000
		net._poll()
		check(lost.is_empty() and not net._any_interrupted() and net.state == net.S.LOBBY, "%s gives nobody up right after 20 s of sleep" % ("host" if host else "guest"))
		net._awake_at = now - 1600
		net._poll()
		check(net._any_interrupted() and lost.is_empty(), "real silence afterwards still counts")
		var since: int = net._peers[1].lost if host else net._lost_since
		check(since >= now - 1600, "and the time to reconnect starts at waking up")
		# What piled up during the stall arrives in one frame and must not look like a flood.
		net._after_stall(Time.get_ticks_msec(), 15000)
		var flood: int = NetScript.MAX_CTL_PER_SECOND * (3 if host else 3 * Proto.MAX_PLAYERS)
		for _i in flood:
			net._on_ctl_channel(link, Proto.encode_ctl({"t": "ready", "on": false} if host else {"t": "unsaid", "why": "x"}))
		check(not lost.has("protocol"), "%d waiting messages after a stall are fine" % flood)
		net._awake_at = Time.get_ticks_msec() - 60000
		if host:
			net._peers[1].ctl_window = 0
		else:
			net._ctl_window = 0
		for _i in flood:
			if host and not net._peers.has(1) or not host and net._link == null:
				break
			net._on_ctl_channel(link, Proto.encode_ctl({"t": "ready", "on": false} if host else {"t": "unsaid", "why": "x"}))
		check(lost.has("protocol") if host else net._link == null, "the same amount at any other time still is a flood")
		net.free()


## A server on this machine that accepts sockets and can go silent, as after a change of network.
func _routes() -> void:
	for mqtt: bool in [false, true]:
		var name := "mqtt" if mqtt else "server"
		var tcp := TCPServer.new()
		tcp.listen(0, "127.0.0.1")
		var peers: Array = []
		var state := {"answer": true, "connects": 0}
		var client: RefCounted = Mqtt.new() if mqtt else Ws.new()
		client.open("ws://127.0.0.1:%d" % tcp.get_local_port(), PackedStringArray(["sdmsf/1/%s/h" % "a".repeat(32)]))
		var turn := func() -> void:
			if tcp.is_connection_available():
				var ws := WebSocketPeer.new()
				ws.supported_protocols = PackedStringArray(["mqtt"]) if mqtt else PackedStringArray()
				ws.accept_stream(tcp.take_connection())
				peers.append(ws)
				state.connects += 1
			for ws: WebSocketPeer in peers:
				ws.poll()
				while ws.get_available_packet_count() > 0:
					var b := ws.get_packet()
					if not state.answer:
						continue
					if mqtt:
						match b[0] >> 4:
							1: ws.send(PackedByteArray([0x20, 2, 0, 0]))
							8: ws.send(PackedByteArray([0x90, 3, 0, 1, 0]))
							12: ws.send(PackedByteArray([0xD0, 0]))
					else:
						ws.send_text('{"op":"ok"}' if b.get_string_from_utf8().contains("sub") else '{"op":"pong"}')
			client.poll()
		var until := func(done: Callable, ms: int) -> bool:
			var end := Time.get_ticks_msec() + ms
			while Time.get_ticks_msec() < end:
				turn.call()
				if done.call():
					return true
				await process_frame
			return false
		check(await until.call(func() -> bool: return client.ready, 5000), name + " connects")
		client.recheck()
		await until.call(func() -> bool: return false, 300)
		check(client.ready and client._check_at == 0 and state.connects == 1, name + " route that answers is kept")
		state.answer = false
		client.recheck()
		var asked := Time.get_ticks_msec()
		client.recheck()
		check(await until.call(func() -> bool: return state.connects == 2, 6500), name + " route that went silent is replaced after %d ms" % (Time.get_ticks_msec() - asked))
		state.answer = true
		check(await until.call(func() -> bool: return client.ready, 6000) if client._ws != null else false, name + " route works again")
		client._drop("test")
		client._next_try = Time.get_ticks_msec() + 20000
		client.recheck()
		check(await until.call(func() -> bool: return client.ready, 2500), name + " route does not sit out a long pause when somebody is missing")
		client.close()
		client.recheck()
		check(client._ws == null, name + " stays closed once closed")
		tcp.stop()
