extends Node
## One player for run.mjs, in a browser or in a native build. Everything about the connection is production code.
## The notes both sides leave on the test server only carry the room code and values to compare.
## Options: case= role= notes=<url> server=<ws url> mqtt=1 (the server is a broker) version=

const C := preload("res://Scripts/sim/sim_const.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const Box := preload("res://Networking/crypto_box.gd")

var opt := {"case": "", "role": "", "notes": "", "server": "", "mqtt": "", "version": ""}
var net: Node
var host := false
var cfg := {}
var errors: Array = []
var losses: Array = []
var interrupted_ms := 0
var interruptions := 0
var _was_interrupted := false
var worst_frame := 0
var worst_at := ""
var _frame_at := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var k := a.get_slice("=", 0)
		if opt.has(k):
			opt[k] = a.substr(k.length() + 1)
	host = opt.role == "host"
	if opt.version != "":
		ProjectSettings.set_setting("application/config/version", opt.version)
	get_tree().process_frame.connect(func() -> void:
		var now := Time.get_ticks_msec()
		if _frame_at > 0:
			if now - _frame_at > worst_frame:
				worst_frame = now - _frame_at
				worst_at = "state %d, %d ms after the start" % [net.state, now - int(net.diagnostics.get("began", now))] if net != null else ""
		if net != null:
			var cut: bool = net._any_interrupted()
			interrupted_ms += now - _frame_at if cut and _was_interrupted else 0
			interruptions += 1 if cut and not _was_interrupted else 0
			_was_interrupted = cut
		_frame_at = now)
	await get_tree().process_frame
	net = get_node("/root/Net")
	net.config = {"signaling_url": "" if opt.mqtt == "1" else opt.server, "mqtt_brokers": [opt.server] if opt.mqtt == "1" else [], "stun": [], "turn": [], "force_relay": false}
	net.player_name = "Alpha" if host else "Bravo"
	net.room_error.connect(func(kind: String, text: String) -> void:
		errors.append([kind, text])
		say("room_error %s: %s" % [kind, text]))
	net.peer_left.connect(func(why: String) -> void: losses.append(why))
	net.match_starting.connect(func(c: Dictionary, _slot: int) -> void: cfg = c)
	say("platform=%s threads=%s" % [OS.get_name(), OS.has_feature("threads")])
	var ok: bool = await call("run_" + opt.case)
	say("frames worst=%d ms, diagnostics=%s" % [worst_frame, net.diagnostics])
	print("QA PASS" if ok else "QA FAIL")
	await note(opt.role + "-over", "pass" if ok else "fail")
	if opt.case in ["play", "hidden", "keys", "social", "restart", "meet"]:
		await read_note(("guest" if host else "host") + "-over", 8)
	net.leave_room()
	await get_tree().create_timer(0.8).timeout
	get_tree().quit(0 if ok else 1)


func say(text: String) -> void:
	print("QA %s %s" % [opt.role, text])


func wait_for(what: String, ready: Callable, seconds: float = 30.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if ready.call():
			return true
		await get_tree().process_frame
	say("gave up waiting for %s, state %d, errors %s" % [what, net.state, errors])
	return false


func note(key: String, value: String) -> void:
	var http := HTTPRequest.new()
	add_child(http)
	http.request(opt.notes + key, [], HTTPClient.METHOD_PUT, value)
	await http.request_completed
	http.queue_free()


func read_note(key: String, seconds: float = 40.0) -> String:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		var http := HTTPRequest.new()
		add_child(http)
		http.request(opt.notes + key)
		var answer: Array = await http.request_completed
		http.queue_free()
		if answer[0] == HTTPRequest.RESULT_SUCCESS and answer[1] == 200:
			return (answer[3] as PackedByteArray).get_string_from_utf8()
		await get_tree().create_timer(0.1).timeout
	say("no note " + key)
	return ""


func same(key: String, value: String) -> bool:
	await note(opt.role + "-" + key, value)
	var other := await read_note(("guest-" if host else "host-") + key)
	if other != value:
		say("%s differs: %s / %s" % [key, value, other])
	return other == value


func link() -> RefCounted:
	if host:
		return net._peers[1].link if net._peers.has(1) else null
	return net._link


## Room, WebRTC and both players in the lobby.
func meet() -> bool:
	if host:
		net.create_room({"settings": {"arena": "falls", "weapon_interval": 10}})
		if not await wait_for("room", func() -> bool: return net.state == net.S.WAITING or not errors.is_empty()) or not errors.is_empty():
			return false
		await note("code", net.lobby.code)
	else:
		net.join_room(await read_note("code"))
	return await wait_for("lobby", func() -> bool: return net.state == net.S.LOBBY and net.lobby.players.size() == 2 or not errors.is_empty(), 45) and errors.is_empty()


func run_meet() -> bool:
	return await meet()


## A real match across a forced reconnect. Both must confirm the same simulation, bit for bit.
func run_play() -> bool:
	if not await meet():
		return false
	say("lobby reached, content %s" % net._content_hash())
	net.set_loadout("isaiah" if host else "logan", "standard" if host else "rare")
	if not await wait_for("loadouts", func() -> bool: return net.lobby.players[0].char == "isaiah" and net.lobby.players[1].char == "logan"):
		return false
	net.set_ready(true)
	if not await wait_for("match", func() -> bool: return net.state == net.S.IN_MATCH and not cfg.is_empty()):
		return false
	var content := get_node("/root/Content")
	var sim := Sim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	var session: RefCounted = net.create_session()
	session.start(sim, cfg)
	if not await fight(session, 300):
		return false
	var old := link()
	if not host:
		old.close()
		net._interrupt()
	if not await wait_for("a new link", func() -> bool: return link() != null and link() != old and link().is_open and (host or not net._interrupted), 14):
		return false
	say("reconnected in the running match")
	return await fight(session, 660) and losses.is_empty()


func fight(session: RefCounted, target: int) -> bool:
	var end := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < end and net.state == net.S.IN_MATCH and not session.failed:
		var t: int = session.tick
		if t < target + 12:
			var bits := C.IN_RIGHT if host else C.IN_LEFT
			if t % 80 > 36:
				bits = C.IN_LIGHT if host else C.IN_SPECIAL
			if t % 120 == 0:
				bits |= C.IN_JUMP | C.IN_WEAPON
			session.advance(PackedInt32Array([bits]))
		else:
			session._correct()
			session._exchange_checks()
			session._send_inputs()
			if session.confirmed_tick() >= target and session._dirty < 0:
				var sum: int = session.checksum_at(target)
				say("tick %d checksum %d, %s" % [target, sum, session.stats])
				return sum >= 0 and session.stats.desyncs == 0 and session.stats.checks > 0 and await same("tick%d" % target, str(sum))
		await get_tree().process_frame
	say("fight stopped at %d, state %d, %s" % [session.tick, net.state, session.stats])
	return false


## The runner hides the other player's tab for 20 s, longer than the 15 s a lost player gets.
func run_hidden() -> bool:
	if not await meet():
		return false
	var first := link()
	await note(opt.role + "-ready", "1")
	if await read_note("shown", 60) == "":
		return false
	await get_tree().create_timer(2.0).timeout
	say("losses %s, interrupted %d times for %d ms in all, same link %s, connected %s" % [losses, interruptions, interrupted_ms, link() == first, net.has_peer()])
	return losses.is_empty() and errors.is_empty() and link() == first and net.state == net.S.LOBBY


## The server was away long enough for the host to dial it only every now and then. Losing the connection to the
## other player right after that must still end well before the 15 s are over.
func run_restart() -> bool:
	if not await meet():
		return false
	await note(opt.role + "-ready", "1")
	if await read_note("back", 30) == "":
		return false
	var old := link()
	if not host:
		old.close()
		net._interrupt()
	var began := Time.get_ticks_msec()
	var back := await wait_for("the way back", func() -> bool: return link() != null and link() != old and link().is_open and (host or not net._interrupted), 20)
	say("back after %d ms, losses %s" % [Time.get_ticks_msec() - began, losses])
	return back and losses.is_empty() and Time.get_ticks_msec() - began < 8000


## The runner closes, reloads or leaves the guest's page. The host must hear about it soon instead of after 15 s.
func run_leave() -> bool:
	if not await meet():
		return false
	await note(opt.role + "-ready", "1")
	if not host:
		await get_tree().create_timer(60).timeout
		return false
	await read_note("gone")
	var began := Time.get_ticks_msec()
	if not await wait_for("the goodbye", func() -> bool: return not losses.is_empty(), 30):
		return false
	say("peer_left %s after %d ms" % [losses, Time.get_ticks_msec() - began])
	return losses == ["left"] and Time.get_ticks_msec() - began < 5000


## Twelve large reliable packets reach a page that does not run for a moment. None may be lost.
func run_burst() -> bool:
	if not await meet():
		return false
	var got: Array = []
	if host:
		await read_note("guest-ready")
		for i in 12:
			var b := PackedByteArray()
			b.resize(40000)
			b.fill(i + 1)
			link()._ctl.put_packet(b)
		return await read_note("guest-over") == "pass"
	link().ctl_packet.connect(func(b: PackedByteArray) -> void: if b.size() == 40000: got.append(b[0]))
	net.set_process(false)
	net.set_physics_process(false)
	await note("guest-ready", "1")
	await get_tree().create_timer(3.0).timeout
	net.set_process(true)
	net.set_physics_process(true)
	await get_tree().create_timer(1.0).timeout
	say("large packets %s" % [got])
	return got == range(1, 13)


## Opening a room and searching for one must not freeze the page.
func run_keys() -> bool:
	await same("booted", "1")
	await get_tree().create_timer(1.0).timeout
	# Net does this first thing. It blocks and cannot be moved elsewhere, so it is measured on its own.
	var began := Time.get_ticks_msec()
	load("res://Networking/browser.gd").has_webrtc()
	say("first WebRTC connection of this browser took %d ms" % (Time.get_ticks_msec() - began))
	await get_tree().process_frame
	await get_tree().process_frame
	worst_frame = 0
	if not await meet():
		return false
	say("worst frame while connecting %d ms (%s), keys after %s ms" % [worst_frame, worst_at, net.diagnostics.get("keys_ms")])
	return worst_frame < 400


## Global chat and a friend identity: both make an RSA key of their own, then talk over the same kind of routes.
func run_social() -> bool:
	await same("booted", "1")
	await get_tree().create_timer(1.0).timeout
	worst_frame = 0
	var friends: Node = load("res://Scripts/social/friend_network.gd").new()
	add_child(friends)
	friends.start("user://friends-" + opt.role, net.config)
	if not await wait_for("friend identity", func() -> bool: return friends.friend_code() != ""):
		say("friends: " + friends.status())
		return false
	friends.set_option("enabled", true)
	if not await wait_for("friend routes", friends.is_online):
		return false
	var chat: RefCounted = load("res://Scripts/social/global_chat.gd").new()
	var heard: Array = []
	chat.received.connect(func(_player: Dictionary, text: String, _mid: String) -> void: heard.append(text))
	get_tree().process_frame.connect(chat.poll)
	chat.start({"name": net.player_name, "char": "noel"}, net.config)
	if not await wait_for("a chat partner", func() -> bool: return chat.direct_count() > 0, 25):
		say("chat: " + chat.status())
		return false
	var freeze := worst_frame
	await same("chat-ready", "1")
	chat.send("hello from " + opt.role)
	var wanted := "hello from " + ("guest" if host else "host")
	if not await wait_for("a chat line", func() -> bool: return heard.has(wanted), 10):
		return false
	await same("chat-heard", "1")
	say("friend code made, chat line received, worst frame %d ms" % freeze)
	chat.close()
	return true


## Ends in the lobby or in an error. The runner reads the text.
func run_error() -> bool:
	return not await meet() and not errors.is_empty()
