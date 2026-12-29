extends "res://Tests/net/test_recovery112.gd"
## Real Net nodes over local in-memory links. Never opens a broker, microphone or network socket.

const Custom := preload("res://Scripts/story/custom_fighter.gd")
const CHALLENGE := {"kind": "challenge", "nonce": "0123456789abcdef0123456789abcdef"}
const SETUP := {"op": "setup", "mode": "dojo", "id": 1, "teams": false, "ready": 0}
const BEGIN_ROUND := {"op": "start", "id": 1, "seed": 2147483647}
const INPUT := {"op": "input", "id": 1, "bits": 32767}
const FRAME := {"op": "frame", "id": 1, "data": [-2147483648, 0, 2147483647]}
const READY := {"op": "ready", "id": 1, "yes": true}
const HELLO := {"op": "hello"}


class LocalHost extends "res://Networking/net.gd":
	# Discovery is the only part replaced. The real welcome, lobby and control parser run on each node.
	func _new_code() -> void:
		_room = {"code": _fixed_code}
		_open_room()


func _initialize() -> void:
	await process_frame
	wire_formats()
	await gifts()
	await interruptions()
	await minigames()
	await lock_and_resume()
	await cosmetics()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func decode(packet: Dictionary) -> Dictionary:
	return Proto.parse_ctl(Proto.encode_ctl(packet))


func transfer(kind: String = "give") -> Dictionary:
	return {"kind": kind, "tx": "a".repeat(32), "from": "b".repeat(64), "to": "c".repeat(64),
			"amount": 999999999, "sig": "A".repeat(342) + "=="}


func wire_formats() -> void:
	check(Proto.PROTOCOL == 7, "protocol 7")
	var crypto := Crypto.new()
	var key := crypto.generate_rsa(2048)
	var signature := crypto.sign(HashingContext.HASH_SHA256, "local test".sha256_buffer(), key)
	var proof := {"kind": "identity", "nonce": CHALLENGE.nonce, "pub": key.save_to_string(true), "sig": Marshalls.raw_to_base64(signature)}
	var envelope := {"t": "gift", "target": "1".repeat(16)}
	for msg: Dictionary in [CHALLENGE, proof, transfer(), transfer("receipt"), transfer("decline")]:
		var got := decode(envelope.merged({"message": msg})).get("message", {}) as Dictionary
		check(got == msg and (not msg.has("amount") or got.amount is int), "gift %s survives JSON intact" % msg.kind)
	var bad: Array = [null, 7, [], {}, {"kind": "unknown"}, CHALLENGE.merged({"nonce": "X".repeat(32)}, true),
			proof.merged({"pub": "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----"}, true),
			proof.merged({"sig": " ".repeat(344)}, true), proof.merged({"sig": "A".repeat(348)}, true)]
	for change: Dictionary in [{"amount": -1}, {"amount": 0}, {"amount": 1000000000}, {"amount": 0.1}, {"amount": true},
			{"amount": "10"}, {"balance": 10}, {"tx": "short"}, {"from": "c".repeat(64)}, {"to": "Q".repeat(64)}]:
		bad.append(transfer().merged(change, true))
	check(bad.all(func(m: Variant) -> bool: return decode(envelope.merged({"message": m})).is_empty()), "invalid gift fields, amount, self-transfer and private key refused")
	check(decode({"t": "gift", "target": "", "message": CHALLENGE}).is_empty(), "a gift always needs a visit ID")

	for mode: String in ["dojo", "dodge", "lava", "staff"]:
		var setup := SETUP.merged({"mode": mode, "ready": 63}, true)
		check(decode({"t": "minigame", "message": setup}).get("message") == setup, "%s and a six-player ready mask accepted" % mode)
	var data := []
	data.resize(210)
	data.fill(-2147483648)
	var longest := {"t": "minigame", "message": {"op": "frame", "id": 2147483647, "data": data}}
	var frame := decode(longest)
	check(frame == longest and frame.message.data[0] is int, "maximum minigame frame fits with integer values")
	bad = [null, {}, 3, HELLO.merged({"slot": 3}), INPUT.merged({"bits": 32768}, true), INPUT.merged({"bits": -1}, true),
			INPUT.merged({"bits": "0"}, true), READY.merged({"yes": 1}, true), BEGIN_ROUND.merged({"seed": 0}, true),
			SETUP.merged({"mode": "duel"}, true), SETUP.merged({"ready": 64}, true), SETUP.merged({"teams": 1}, true),
			FRAME.merged({"id": 0}, true), FRAME.merged({"id": 2147483648}, true), {"op": "reward", "amount": 50}]
	for payload: Variant in [[], "blob", [null], [false], [1.25], [2147483648], [-2147483649], data + [0]]:
		bad.append(FRAME.merged({"data": payload}, true))
	check(bad.all(func(m: Variant) -> bool: return decode({"t": "minigame", "message": m}).is_empty()), "malformed controls, modes, frame lengths and values refused")


func listen(group: Array) -> void:
	for net: Node in group:
		net.set_meta("gift", [])
		net.set_meta("mini", [])
		net.gift_message.connect(func(id: String, msg: Dictionary) -> void: net.get_meta("gift").append([id, msg]))
		net.minigame_message.connect(func(slot: int, msg: Dictionary) -> void: net.get_meta("mini").append([slot, msg]))


func drain() -> void:
	for i in 5:
		await process_frame


func gifts() -> void:
	var group := await room(4, 1)
	listen(group)
	var host: Node = group[0]
	var a: Node = group[1]
	var b: Node = group[2]
	var outsider: Node = group[3]
	var seat: Array = host.lobby.players
	check(not host.send_gift(seat[0].id, CHALLENGE) and not a.send_gift(seat[1].id, CHALLENGE) \
		and not a.send_gift(seat[4].id, CHALLENGE) and not a.send_gift("", CHALLENGE) \
		and not a.send_gift(seat[2].id, {"kind": "give"}), "no self, CPU, unaddressed or malformed gifts")
	check(host.send_gift(seat[1].id, CHALLENGE) and a.send_gift(seat[2].id, transfer()) \
		and b.send_gift(seat[0].id, transfer("receipt")), "all three gift routes queue")
	await drain()
	check(host.get_meta("gift") == [[seat[2].id, transfer("receipt")]] and a.get_meta("gift") == [[seat[0].id, CHALLENGE]] \
		and b.get_meta("gift") == [[seat[1].id, transfer()]] and outsider.get_meta("gift").is_empty(), "each transfer reaches only its intended visit, no local echo")
	a._send({"t": "gift", "id": seat[3].id, "target": seat[2].id, "message": CHALLENGE})
	a._send({"t": "gift_from", "id": seat[3].id, "target": seat[0].id, "message": CHALLENGE})
	host._send_to(2, {"t": "gift_from", "id": seat[0].id, "target": seat[3].id, "message": transfer()})
	await drain()
	check(b.get_meta("gift").slice(1) == [[seat[1].id, CHALLENGE]] and host.get_meta("gift").size() == 1, "forged sender and misaddressed delivery cannot redirect a gift")
	var queued := 0
	for i in 50:
		queued += int(outsider.send_gift(seat[0].id, CHALLENGE))
	check(queued >= 12 and queued < 50, "bounded gift burst allows the identity handshake")
	await close_all()


func interruptions() -> void:
	var group := await room(3)
	listen(group)
	var host: Node = group[0]
	var a: Node = group[1]
	var b: Node = group[2]
	var old_id: String = host.lobby.players[1].id
	var recipient: String = host.lobby.players[2].id
	cut(b)
	check(not host.send_gift(recipient, CHALLENGE), "failed link enqueue is reported to the caller")
	host._interrupt(2)
	b._interrupt()
	await drain()
	check(not a.send_gift(recipient, transfer()) and not b.send_gift(old_id, CHALLENGE), "interrupted visits cannot give or receive")
	resume(host, b)
	await settle(group)
	check(a.send_gift(recipient, transfer()), "same visit can retry after recovery")
	await drain()
	check(b.get_meta("gift") == [[old_id, transfer()]], "only the explicit retry reached the reconnected peer")
	a.leave_room()
	await drain()
	check(b.local_slot() == 1 and not host.send_gift(old_id, transfer()) and host.send_gift(recipient, CHALLENGE), "seat compaction never retargets a gift")
	await drain()
	check(b.get_meta("gift").size() == 2 and b.get_meta("gift")[-1][1] == CHALLENGE, "recipient retained its visit ID after a leave")
	await close_all()


func minigames() -> void:
	var group := await room(6)
	listen(group)
	var host: Node = group[0]
	var guest: Node = group[1]
	guest.set_ready(true)
	guest._send({"t": "minigame", "message": INPUT})
	await drain()
	check(not guest.send_minigame(HELLO) and not host.send_minigame(SETUP) and host.get_meta("mini").is_empty(), "ordinary fight rooms ignore minigame traffic")
	check(not guest.set_minigames(true) and host.set_minigames(true), "only host can enter minigames")
	await drain()
	for net: Node in group:
		net.set_ready(true)
	guest._send({"t": "ready", "on": true})
	await drain()
	check(group.all(func(n: Node) -> bool: return n.lobby.minigames and not n.lobby.players[n.local_slot()].ready and n.get_meta("starts") == 0), "six players see the new mode and normal Ready cannot launch combat")
	check(not host.send_minigame(INPUT) and not guest.send_minigame(FRAME) and not guest.send_minigame(INPUT, 3) \
		and not host.send_minigame(SETUP, 0) and not host.send_minigame(SETUP, 6), "role and destination enforced at send")
	guest._send({"t": "minigame", "message": FRAME})
	host._send_to(1, {"t": "minigame", "message": READY})
	guest._send({"t": "minigame", "message": HELLO, "slot": 4})
	await drain()
	check(host.get_meta("mini") == [[1, HELLO]] and guest.get_meta("mini").is_empty(), "receive checks roles and uses the authenticated slot")
	check(host.send_minigame(SETUP, 2), "one guest can request the rules")
	await drain()
	check(group[2].get_meta("mini") == [[0, SETUP]] and group[3].get_meta("mini").is_empty(), "setup was unicast")
	for net: Node in group:
		net.get_meta("mini").clear()
	var sent: bool = host.send_minigame(SETUP) and host.send_minigame(BEGIN_ROUND)
	for i in 30:
		for slot in range(1, 6):
			sent = group[slot].send_minigame(INPUT) and sent
		if i < 20:
			sent = host.send_minigame(FRAME) and sent
	await drain()
	var complete: bool = sent and host.get_meta("mini").size() == 150
	for slot in range(1, 6):
		var inbox: Array = group[slot].get_meta("mini")
		complete = complete and inbox.slice(0, 2) == [[0, SETUP], [0, BEGIN_ROUND]] and inbox.count([0, FRAME]) == 20 \
			and host.get_meta("mini").count([slot, INPUT]) == 30
	check(complete, "one second of six-player input and snapshots arrives ordered without cross-delivery")
	check(guest.send_minigame(READY) and host.send_minigame(BEGIN_ROUND.merged({"id": 2}, true)), "rematch controls use a separate budget")
	await drain()
	check(host.get_meta("mini")[-1] == [1, READY] and guest.get_meta("mini")[-1][1].id == 2, "next round ID delivered")
	host.set_minigames(false)
	await drain()
	check(await start(group) and await play(group, 20), "all six can start a normal fight after leaving minigames")
	await close_all()


func lock_and_resume() -> void:
	var host := LocalHost.new()
	root.add_child(host)
	nodes.append(host)
	prepare(host, "Host")
	host.create_room({"code": "ABC234", "minigames": true})
	var guest := make("Visitor")
	var group := [host, guest]
	listen(group)
	join(host, guest)
	await drain()
	check(guest.state == guest.S.LOBBY and guest.lobby.get("minigames") == true and guest.lobby.code == "ABC234", "dedicated room mode arrives with the welcome")
	check(Proto.clean_lobby(guest.lobby.merged({"lounge": true}, true)).is_empty() \
		and Proto.clean_lobby(host.lobby.merged({"minigames": 1}, true)).is_empty(), "room type must be unambiguous")
	host.add_cpu("noel", "normal")
	await drain()
	check(guest.lobby.players.size() == 3 and not host.send_minigame(SETUP, 2), "CPU takes a seat without a data channel")
	check(host.set_minigame_locked(true) and not guest.set_minigame_locked(false) and not host.set_minigames(false), "only host controls admission and mode stays fixed while locked")
	host.add_cpu("kyle", "easy")
	host.remove_cpu(2)
	guest._send({"t": "loadout", "name": "Late", "char": "kyle", "rarity": "standard"})
	var late := make("Late")
	var denied := []
	late.room_error.connect(func(kind: String, _text: String) -> void: denied.append(kind))
	join(host, late)
	await drain()
	check(denied == ["full"] and host.lobby.players.size() == 3 and host.lobby.players[1].name == "Visitor" \
		and host.lobby.players[2].char == "noel", "no late joins, seat edits or CPU changes during the round")
	var id: String = host.lobby.players[1].id
	cut(guest)
	host._interrupt(1)
	guest._interrupt()
	check(not host.send_minigame(FRAME) and not guest.send_minigame(INPUT), "no game traffic over interrupted links")
	resume(host, guest)
	await drain()
	check(guest.lobby.players[1].id == id and guest.send_minigame(HELLO) and host.send_minigame(FRAME), "lock still allows an existing player to reconnect")
	await drain()
	check(host.get_meta("mini") == [[1, HELLO]] and guest.get_meta("mini") == [[0, FRAME]], "both sides exchange state after resume")
	host.set_minigame_locked(false)
	join(host, late)
	await drain()
	check(late.state == late.S.LOBBY and late.lobby.players.size() == 4 and late.lobby.minigames, "joining reopens for the next round")
	host.set_minigame_locked(true)
	host.create_room({"code": "ABC234", "lounge": true})
	check(not host.set_minigames(true) and not host.send_minigame(SETUP) and not host._minigame_locked, "leaving clears lock and the lounge stays separate")
	await close_all()


func cosmetics() -> void:
	var group := await room(2)
	var host: Node = group[0]
	var guest: Node = group[1]
	var gear := {"outfit": "og", "skin": "og", "victory": "og", "banner": "original_player", "knockout": "og",
			"frame": "og", "badge": "og", "title": "og", "nameplate": "og"}
	guest._send({"t": "loadout", "name": "Guest", "char": "noel", "rarity": "standard", "gear": gear})
	await drain()
	check(host.lobby.players[1].gear == gear and guest.lobby.players[1].gear == gear, "all OG collection keys survive host validation and lobby sync")
	check(host._clean_gear({"badge": "not_a_badge", "nameplate": "grandmaster", "outfit": "legend"}, "noel") == {"outfit": "legend"}, "unknown and wrong-category rewards stripped")
	host.set_match_settings({"custom_fighters": true})
	await drain()
	var custom := {"name": "Test Hero", "base": "noel", "moveset": "kaden", "ultimate": "owen", "stats": Custom.preset("Balanced Fighter"), "gear": gear}
	guest.set_loadout("noel", "standard", custom)
	await settle(group)
	check(host.lobby.players[1].get("custom", {}).get("gear") == gear, "custom fighters retain their badge and nameplate")
	if check(await start(group), "cosmetics agree at normal match start"):
		check(host.get_meta("cfg").players[1].gear == gear and guest.get_meta("cfg").players[1].gear == gear, "both match configs carry the same gear")
	await close_all()
