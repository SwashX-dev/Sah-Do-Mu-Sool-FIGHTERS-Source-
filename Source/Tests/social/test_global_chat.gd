extends SceneTree
## Three real WebRTC peers inside this process. Discovery uses the real seal /
## validate path over in-memory routes. No public broker, STUN or TURN endpoint.
const GlobalChat := preload("res://Scripts/social/global_chat.gd")
const Config := preload("res://Networking/net_config.gd")
const Proto := preload("res://Networking/protocol.gd")
const FriendWire := preload("res://Scripts/social/friend_wire.gd")

class LocalRoute extends RefCounted:
	var out := []
	var ready := true

	func publish(topic: String, payload: PackedByteArray) -> bool:
		out.append([topic, payload])
		return true

	func poll() -> void:
		pass

	func close() -> void:
		out.clear()
		ready = false


var fails := 0
var clients: Array[GlobalChat] = []
var routes: Array[LocalRoute] = []
var inbox := [[], [], []]
var leaked := false
var last_packet := PackedByteArray()
var _card_key: CryptoKey


func _profile_card(session: String) -> Dictionary:
	return FriendWire.sign_card(_card_key, "global/" + session)


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		fails += 1


func _on_signal(message: Dictionary) -> void:
	if message.t not in ["here", "link"] or message.has("name") or message.has("text") or message.has("sdp"):
		leaked = true


func _on_message(player: Dictionary, words: String, mid: String, index: int) -> void:
	inbox[index].append([player, words, mid])


func _pump() -> void:
	for i in 3:
		clients[i].poll()
	for i in 3:
		for packet: Array in routes[i].out:
			# A and C cannot discover each other. B can see both.
			for j in 3:
				if absi(i - j) == 1:
					clients[j]._sig._on_received(packet[0], packet[1])
		routes[i].out.clear()


func _initialize() -> void:
	await process_frame
	var config := Config.clean({})
	check(config.signaling_url == "" and config.mqtt_brokers.is_empty() and Config.ice_servers(config).is_empty(), "No external endpoints")
	_card_key = Crypto.new().generate_rsa(2048)
	for i in 3:
		var peer := GlobalChat.new()
		if i == 0:
			peer.contact = _profile_card
		peer.received.connect(_on_message.bind(i))
		peer.start({"name": "Player %d" % i, "char": "noel"}, config)
		clients.append(peer)
		routes.append(LocalRoute.new())
	for i in 3:
		var peer := clients[i]
		while peer._thread != null and peer._thread.is_alive():
			await process_frame
		peer.poll()
		check(peer.failure.contains("No discovery") and peer.direct_count() == 0, "Disconnected with no simulated players")
		peer._sig._routes.append(routes[i])
		peer._sig.message.connect(_on_signal)
		peer.failure = ""
	var until := Time.get_ticks_msec() + 27000
	while Time.get_ticks_msec() < until:
		_pump()
		if clients[0].direct_count() == 1 and clients[1].direct_count() == 2 and clients[2].direct_count() == 1:
			break
		await process_frame
	check(clients[1].direct_count() == 2 and clients[0].direct_count() == 1 and clients[2].direct_count() == 1, "Encrypted local WebRTC chain A-B-C")
	if fails == 0:
		await _exercise()
	else:
		for client: GlobalChat in clients:
			print(client.status())
	for peer: GlobalChat in clients:
		peer.close()
		check(peer._links.is_empty() and peer._sig == null and peer._key == null, "Leave releases links and keys")
	print("Global chat failures = ", fails)
	quit(1 if fails else 0)


func _exercise() -> void:
	var a := clients[0]
	var b := clients[1]
	var c := clients[2]
	var shared: Dictionary = b._links[a.me.id].player
	check(shared.get("friend_code") == FriendWire.fingerprint(_card_key.save_to_string(true)), "Direct profile opt-in carries a verified code")
	check(not b._links[c.me.id].player.has("friend_code"), "Private global chat profile shares no code")
	b._links[a.me.id].link.ctl_packet.connect(func(bytes: PackedByteArray) -> void: last_packet = bytes)
	check(a.send("Local hello!") == "", "Send to connected peer")
	var until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < until and inbox[2].is_empty():
		_pump()
		await process_frame
	check(inbox[0].size() == 1 and inbox[1].size() == 1 and inbox[2].size() == 1, "One local echo, one direct, one relay")
	check(not leaked, "Discovery carries no messages, profiles or plain SDP")
	if inbox[2].is_empty() or last_packet.is_empty():
		return
	var entry: Array = inbox[2][0]
	check(not entry[0].has("friend_code"), "Direct profile never included in a relayed chat message")
	check(entry[0].name == "Player 0" and entry[0].relayed and entry[1] == "Local hello!" and entry[2] == inbox[0][0][2], "Relay preserves signed sender and ID")
	b._packet(last_packet, a.me.id)
	check(inbox[1].size() == 1, "Duplicate ID dropped")
	var msg: Dictionary = JSON.parse_string(last_packet.get_string_from_utf8())
	msg.mid = "1".repeat(32)
	msg.text = "forged"
	b._packet(Proto.encode_ctl(msg), a.me.id)
	msg.hop = 2
	b._packet(Proto.encode_ctl(msg), a.me.id)
	b._packet(PackedByteArray([255]), a.me.id)
	b._packet("z".repeat(3073).to_utf8_buffer(), a.me.id)
	check(inbox[1].size() == 1, "Reject tampering, excessive hops, malformed and oversized packets")
	c.blocked = func(player: Dictionary) -> bool: return player.name == "Player 0"
	check(a.send("Hidden") == "", "Send second message")
	until = Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < until:
		_pump()
		await process_frame
	check(inbox[1].size() == 2 and inbox[2].size() == 1, "A blocked origin stays hidden through a relay")
	check(a.send("x".repeat(241)) != "" and a.send("") != "", "Global length limit")
	check(a.send("192.0.2.88") == "private" and a.send("line\nbreak") != "", "Private details and unclean lines never enter the mesh")
	var n := 0
	for i in 10:
		if a.send("Test %d" % i) == "":
			n += 1
	check(n <= 4, "Global send budget")
