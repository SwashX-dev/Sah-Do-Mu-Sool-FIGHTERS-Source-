extends SceneTree
## Run only through qa111.py. No sockets or profile mutations in this unit suite.

const NetScript := preload("res://Networking/net.gd")
const Proto := preload("res://Networking/protocol.gd")
var fails := 0

class Link extends RefCounted:
	var sent: Array = []
	func send_ctl(b: PackedByteArray) -> bool:
		sent.append(b)
		return true
	func send_input(b: PackedByteArray) -> bool:
		sent.append(b)
		return true
	func close() -> void:
		pass
	func poll() -> void:
		pass

class Session extends RefCounted:
	var received: Array = []
	func receive(bytes: PackedByteArray, sender: int) -> void:
		received.append([bytes, sender])

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		fails += 1

func _initialize() -> void:
	await process_frame
	var net := NetScript.new()
	root.add_child(net)
	net.set_process(false)
	net.set_physics_process(false)
	net._host = true
	net._room = {"code": "ABC234"}
	net._settings = Proto.DEFAULT_SETTINGS.duplicate()
	net._me = {"name": "Host", "char": "noel", "rarity": "standard", "gear": {}}
	net._open_room()
	for i in 5:
		net.add_cpu("noel", "hard", i % 3)
	check(net.lobby.players.size() == 6, "host plus five CPU slots")
	net.add_cpu("noel", "normal")
	check(net.lobby.players.size() == 6, "seventh slot rejected")
	net.set_cpu(3, "kyle", "nightmare", 2)
	check(net.lobby.players[3].difficulty == "nightmare" and net.lobby.players[3].team == 2, "CPU character difficulty and team edits")
	net.set_cpu(3, "noel", "impossible", 7)
	check(net.lobby.players[3].char == "kyle", "invalid CPU edits leave existing roster intact")
	net.set_match_settings({"ultimates": false, "bonuses": false, "friendly_fire": true, "weapons": false, "arena": "random"})
	var wire := Proto.parse_ctl(Proto.encode_ctl({"t": "lobby", "lobby": net.lobby}))
	check(wire.lobby.players.size() == 6 and not wire.lobby.settings.ultimates and not wire.lobby.settings.bonuses and wire.lobby.settings.friendly_fire, "six-seat rules round trip")
	for bad: Variant in [{"outfit": {"power": 999}}, {"power": "9000"}, {"outfit": "../secret"}, {"weapon": 200}]:
		check(Proto.parse_ctl(Proto.encode_ctl({"t": "loadout", "char": "noel", "rarity": "standard", "name": "Player", "gear": bad})).is_empty(), "gear shape rejects arbitrary stats paths and objects")
	check(net._clean_gear({"outfit": "quarter_zip", "weapon": "not_shipped"}, "noel").is_empty(), "gear catalog rejects missing and ineligible IDs")
	check(net._clean_gear({"outfit": "tank", "skin": "gold"}, "noel") == {"outfit": "tank", "skin": "gold"}, "shipped gear IDs accepted")
	var cfg: Dictionary = net._build_cfg(net.lobby, 97)
	check(cfg.players.size() == 6 and cfg.players[3].kind == "cpu" and cfg.players[3].team == 2 and cfg.arena != "random" and net.lobby.settings.arena == "random", "seed resolves arena and retains preference")
	var digest := net._cfg_check(cfg)
	for delta: Dictionary in [{"bonuses": true}, {"ultimates": true}, {"friendly_fire": false}]:
		var changed := cfg.duplicate(true)
		changed.merge(delta, true)
		check(net._cfg_check(changed) != digest, "new rule participates in config commitment")
	for i in 6:
		net.set_team(i, 1)
	net.set_ready(true)
	check(net.state == net.S.WAITING, "same positive team cannot start despite friendly fire")
	net.set_team(5, 2)
	net.set_ready(true)
	check(net.state == net.S.IN_MATCH and net._multi and net.create_session() != null, "host-only CPU room starts a real Multi session")
	net._go_lobby()
	check(net.lobby.players.size() == 6 and net.lobby.players[5].team == 2, "return retains CPU roster teams and rules")
	net._session = null
	net.remove_cpu(2)
	check(net.lobby.players.size() == 5 and net.lobby.players[2].char == "kyle" and net.lobby.players[2].slot == 2, "CPU removal compacts canonical slots")
	net._reset_votes()
	var votes := net.rematch_votes()
	votes[0] = true
	check(net.rematch_votes()[0] == null, "rematch accessor cannot mutate votes")
	var a := Link.new()
	var b := Link.new()
	net._peers = {1: {"slot": 1, "link": a}, 2: {"slot": 2, "link": b}}
	net._multi = true
	var session := Session.new()
	net._session = session
	var payload := PackedByteArray([16, 2, 3, 4])
	net._receive_session_packet(Proto.encode_relay(payload, 2, 0), 1, false)
	check(session.received.is_empty(), "guest cannot impersonate another relay source")
	net._receive_session_packet(Proto.encode_relay(payload, 1, 2), 1, false)
	check(session.received.is_empty(), "guest cannot direct private session messages to another guest")
	net._receive_session_packet(Proto.encode_relay(payload, 1, 0), 1, false)
	check(session.received.size() == 1 and session.received[0][1] == 1 and b.sent.is_empty(), "host-only guest packets have authenticated sender and are not forwarded")
	net._receive_session_packet(Proto.encode_relay(payload, 1, -1), 1, false)
	check(session.received.size() == 2 and a.sent.is_empty() and b.sent.size() == 1, "explicit fanout excludes sender")
	a.sent.clear()
	b.sent.clear()
	net._send_session_packet(payload, true, 2)
	check(a.sent.is_empty() and b.sent.size() == 1 and Proto.decode_relay(b.sent[0], true).sender == 0, "host recovery is private to requested seat")
	net._session = null
	net._lounge = true
	var messages := []
	net.lounge_message.connect(func(sender: int, message: Dictionary) -> void: messages.append([sender, message]))
	net._on_message({"t": "lounge", "message": {"action": "ready", "sender": 0}}, 2)
	check(messages.size() == 1 and messages[0][0] == 2, "lounge sender ignores forged payload sender")
	var bet := {"channel": "velvet1", "command": {"amount": 100, "round": 1, "choice": {"type": "split", "numbers": [1, 2]}}, "half": 0.5}
	var arrived := Proto.parse_ctl(Proto.encode_ctl({"t": "lounge", "message": bet}))
	check(arrived.message == bet, "a lounge command arrives equal to the one that was sent, whole numbers included")
	check(not Proto.lounge_ok({"bad": Callable()}) and not Proto.lounge_ok({"text": "x".repeat(5000)}), "lounge data rejects objects and oversized text")
	check(Proto.decode_relay(PackedByteArray([5, 7, 0, 16]), false).is_empty() and Proto.decode_relay(PackedByteArray([5, 1, 0]), false).is_empty(), "malformed relay envelope rejected")
	net._peers = {}
	net._session = null
	net.leave_room()
	net.free()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)
