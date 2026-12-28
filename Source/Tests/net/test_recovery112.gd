extends SceneTree
## Six complete Net nodes and real sessions over in-memory links that can be cut at an exact message.
## Covers what random timing over WebRTC cannot reach reliably: a lost start, a cancelled rematch,
## players finishing at different times and several losses at once. No sockets.
## Run only through qa111.py. Options: only=<name,name> runs those parts (see PARTS), for running halves side by side.

const NetScript := preload("res://Networking/net.gd")
const Proto := preload("res://Networking/protocol.gd")
const Sim := preload("res://Tests/net/relay_sim111.gd")

const PARTS := ["sizes", "teams_and_cpus", "lost_start", "lost_rematch_start", "cancelled_rematch", "early_finisher", "reconnect_after_the_end",
	"missed_peer_state", "forfeit_while_cut", "host_loss", "abort_after_result", "double_timeout", "late_loadout", "repeated_find", "versions", "screens"]

var fails := 0
var wires: Array = []
var nodes: Array = []


class Versioned extends "res://Networking/net.gd":
	var number := ""
	func _version() -> String:
		return number


class Wire extends RefCounted:
	signal ctl(bytes: PackedByteArray)
	signal inp(bytes: PackedByteArray)
	signal voice(bytes: PackedByteArray)
	var other: WeakRef
	var queue: Array = []
	var up := true
	var is_open := true
	var last_rx_ms := Time.get_ticks_msec()
	var opened_after_ms := 1
	## Message type after which this direction goes silent, that message included.
	var cut_at := ""
	## Runs right before a message of type `hook_at` leaves.
	var hook_at := ""
	var hook := Callable()

	func send_ctl(b: PackedByteArray) -> bool:
		if hook_at != "" and Proto.parse_ctl(b).get("t") == hook_at:
			hook_at = ""
			hook.call()
		if cut_at != "" and Proto.parse_ctl(b).get("t") == cut_at:
			up = false
		return _push(ctl, b)

	func send_input(b: PackedByteArray) -> bool:
		return _push(inp, b)

	func send_voice(b: PackedByteArray) -> bool:
		return _push(voice, b)

	func _push(channel: Signal, b: PackedByteArray) -> bool:
		var to: Wire = other.get_ref() if other != null else null
		if not is_open or not up or to == null:
			return false
		to.queue.append([channel.get_name(), b])
		return true

	func poll() -> void:
		var batch := queue
		queue = []
		for m: Array in batch:
			if not is_open:
				return
			last_rx_ms = Time.get_ticks_msec()
			emit_signal(m[0], m[1])

	func close() -> void:
		is_open = false

	func is_dead() -> bool:
		return not is_open


func check(ok: bool, what: String) -> bool:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
	return ok


## Deadlines are generous because test machines can be busy. Nothing waits this long when it works.
func until(condition: Callable, seconds: float = 20.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await process_frame
	return false


func make(who: String) -> Node:
	var net: Node = NetScript.new()
	root.add_child(net)
	nodes.append(net)
	return prepare(net, who)


func prepare(net: Node, who: String) -> Node:
	net.player_name = who
	net.config.signaling_url = ""
	net.config.mqtt_brokers = [] # a reconnect attempt must never leave this process
	for key: String in ["aborts", "left", "returned", "starts"]:
		net.set_meta(key, 0)
	net.set_meta("abort_state", -1)
	net.match_aborted.connect(func(_why: String) -> void:
		net.set_meta("aborts", net.get_meta("aborts") + 1)
		net.set_meta("abort_state", net.state))
	net.peer_left.connect(func(_why: String) -> void: net.set_meta("left", net.get_meta("left") + 1))
	net.returned_to_lobby.connect(func() -> void: net.set_meta("returned", net.get_meta("returned") + 1))
	net.match_starting.connect(func(cfg: Dictionary, _slot: int) -> void:
		net.set_meta("starts", net.get_meta("starts") + 1)
		net.set_meta("cfg", cfg)
		var sim := Sim.new()
		sim.setup(cfg)
		var session: RefCounted = net.create_session()
		if net._multi:
			session.cpu_input = func(slot: int, current: RefCounted) -> int: return (int(current.S[0]) * 3 + slot) & 255
		session.start(sim, cfg))
	return net


func pair(host: Node, guest: Node) -> Array:
	var a := Wire.new()
	var b := Wire.new()
	a.other = weakref(b)
	b.other = weakref(a)
	a.ctl.connect(func(m: PackedByteArray) -> void: host._on_ctl_channel(a, m))
	a.inp.connect(func(m: PackedByteArray) -> void: host._on_input_channel(a, m))
	b.ctl.connect(func(m: PackedByteArray) -> void: guest._on_ctl_channel(b, m))
	b.inp.connect(func(m: PackedByteArray) -> void: guest._on_input_channel(b, m))
	a.voice.connect(func(m: PackedByteArray) -> void: host._on_voice_channel(a, m))
	b.voice.connect(func(m: PackedByteArray) -> void: guest._on_voice_channel(b, m))
	wires.append_array([a, b])
	guest.set_meta("wire", b)
	guest.set_meta("host_wire", a)
	return [a, b]


func join(host: Node, guest: Node) -> void:
	var w := pair(host, guest)
	guest._load_identity({})
	guest._cid = NetScript.Box.random_hex(16)
	guest._pub = "key of " + guest.player_name
	guest._room = host._room.duplicate()
	guest._slot = 1
	guest._set_state(guest.S.CONNECTING)
	guest._attempt = {"nj": NetScript.Box.random_hex(16), "link": w[1]}
	host._pending[w[0]] = {"nj": guest._attempt.nj, "cid": guest._cid, "pub": guest._pub, "slot": -1, "at": Time.get_ticks_msec(), "resume": false}
	guest._on_link_open(w[1])


## What a finished reconnect through signaling does on both sides.
func resume(host: Node, guest: Node) -> void:
	var slot := -1
	for s: int in host._peers:
		if host._peers[s].cid == guest._cid:
			slot = s
	guest._interrupt()
	var w := pair(host, guest)
	var nj: String = NetScript.Box.random_hex(16)
	guest._attempt = {"nj": nj, "link": w[1]}
	host._attempts[nj] = {"nj": nj, "cid": guest._cid, "pub": guest._pub, "slot": slot, "at": Time.get_ticks_msec(), "resume": true, "link": w[0]}
	host._on_link_open(w[0])
	guest._on_link_open(w[1])


## Both sides notice at their next look at the line.
func cut(guest: Node) -> void:
	for side: String in ["wire", "host_wire"]:
		var w: Wire = guest.get_meta(side)
		w.up = false
		w.queue.clear()
		w.last_rx_ms = Time.get_ticks_msec() - 2000


func room(humans: int, cpus: int = 0) -> Array:
	var host := make("Host")
	host._host = true
	host._room = {"code": "ABC234", "master": "test".sha256_buffer(), "topic": "ab".repeat(16)}
	host._settings = Proto.DEFAULT_SETTINGS.duplicate()
	host._load_identity({})
	host._open_room()
	var group := [host]
	for i in humans - 1:
		var guest := make("Guest%d" % (i + 1))
		group.append(guest)
		join(host, guest)
		await until(func() -> bool: return guest.state == guest.S.LOBBY)
	for i in cpus:
		host.add_cpu("noel", "hard", 0)
	await settle(group)
	return group


func settle(group: Array) -> void:
	await until(func() -> bool:
		var host: Node = group[0]
		return group.all(func(net: Node) -> bool: return net.lobby.get("players", []) == host.lobby.players and net.lobby.get("settings") == host.lobby.settings))
	for i in 3:
		await process_frame


func all_state(group: Array, state: int) -> bool:
	return group.all(func(net: Node) -> bool: return net.state == state)


func start(group: Array) -> bool:
	for net: Node in group:
		net.set_ready(true)
	return await until(func() -> bool: return all_state(group, group[0].S.IN_MATCH))


func step(net: Node) -> void:
	var session: RefCounted = net.create_session()
	if net.state == net.S.IN_MATCH and session != null and not session.finished:
		session.advance(PackedInt32Array([(session.tick * 7 + net.local_slot() * 11) & 255]))


## Plays until every member has simulated `ticks`. Someone who gets there first waits.
func play(group: Array, ticks: int, seconds: float = 40.0) -> bool:
	var ok: bool = await until(func() -> bool:
		var done := true
		for net: Node in group:
			if net.state != net.S.IN_MATCH:
				return false
			step(net)
			done = done and net.create_session().tick >= ticks
		return done, seconds)
	if not ok:
		for net: Node in group:
			print("INFO slot %d state %d tick %s" % [net.local_slot(), net.state, net.create_session().tick if net.create_session() != null else "-"])
	return ok


func finish(net: Node) -> void:
	net.report_result({"winner": 0, "players": [], "duration_ticks": net.create_session().tick})


func close_all() -> void:
	for net: Node in nodes:
		net.leave_room()
	for i in 3:
		await process_frame
	for net: Node in nodes:
		net.free()
	nodes.clear()
	for w: Wire in wires:
		for sig: Signal in [w.ctl, w.inp, w.voice]:
			for link: Dictionary in sig.get_connections():
				sig.disconnect(link.callable)
		w.hook = Callable()
	wires.clear()


func _initialize() -> void:
	await process_frame
	var parts := PARTS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("only="):
			parts = Array(arg.substr(5).split(","))
	for part: String in parts:
		var at := Time.get_ticks_msec()
		await call(part)
		print("INFO %s took %.1f s" % [part, (Time.get_ticks_msec() - at) / 1000.0])
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func sizes() -> void:
	# The largest lobby six players can produce has to fit through the parser.
	var gear := {}
	for key: String in Proto.GEAR_KEYS:
		gear[key] = "x".repeat(40)
	var players := []
	var custom := {"name": "\u4e00".repeat(16), "base": "b".repeat(32), "moveset": "m".repeat(32), "ultimate": "u".repeat(32),
		"height_cm": 200, "width_pct": 112, "gear": gear, "stats": {}, "look": {}}
	for i in 11:
		custom.stats["attack_speed%d" % i] = 6
	for i in 10:
		custom.look["accessory%d" % i] = "v".repeat(16)
	check(Proto.custom_shape_ok(custom), "a custom fighter with every field at its longest fits (%d bytes)" % JSON.stringify(custom).to_utf8_buffer().size())
	for i in 6:
		players.append({"slot": i, "id": "%016x" % (i + 1), "name": "\u4e00".repeat(16), "char": "c".repeat(32), "rarity": "r".repeat(24),
			"ready": false, "connected": false, "kind": "human", "team": 3, "difficulty": "nightmare", "gear": gear, "voice": false, "custom": custom})
	var settings := Proto.DEFAULT_SETTINGS.duplicate()
	settings.arena = "a".repeat(32)
	var lobby := {"code": "ABC234", "host_slot": 0, "settings": settings, "lounge": false, "players": players, "you": 5}
	for m: Dictionary in [{"t": "lobby", "lobby": lobby}, {"t": "start", "mid": 65000, "commit": "a".repeat(64), "lobby": lobby},
			{"t": "welcome", "slot": 5, "token": "a".repeat(32), "lobby": lobby, "phase": 5, "mid": 65000}]:
		var bytes := Proto.encode_ctl(m)
		check(not Proto.parse_ctl(bytes).is_empty(), "largest six-seat %s message is accepted (%d bytes)" % [m.t, bytes.size()])


func teams_and_cpus() -> void:
	for mix: Array in [[6, 0], [5, 1], [3, 3], [2, 4], [2, 1]]:
		var group := await room(mix[0], mix[1])
		var host: Node = group[0]
		var count: int = mix[0] + mix[1]
		for i in count:
			host.set_team(i, 1 + i % (3 if count == 6 else 2))
		for i in range(mix[0], count):
			host.set_cpu(i, "random", ["easy", "nightmare"][i % 2], 1 + i % 2)
		await settle(group)
		check(await start(group), "%d humans and %d CPUs start in teams" % mix)
		check(await play(group, 95), "%d humans and %d CPUs play 95 ticks" % mix)
		var digest: String = host._cfg_check(host.get_meta("cfg"))
		var same := true
		for net: Node in group:
			var cfg: Dictionary = net.get_meta("cfg")
			same = same and net._cfg_check(cfg) == digest and net.create_session().stats.desyncs == 0 and net.create_session().stats.checks > 0
			for i in count:
				same = same and cfg.players[i].team == host.get_meta("cfg").players[i].team and cfg.players[i].char == host.get_meta("cfg").players[i].char and cfg.players[i].char != "random"
		check(same, "teams, CPU fighters, difficulty and checksums agree on every machine")
		# Two rematches in a row keep the roster.
		for round_no in 2:
			for net: Node in group:
				finish(net)
			for net: Node in group:
				net.vote_rematch(true)
			var want: int = round_no + 2
			check(await until(func() -> bool: return group.all(func(net: Node) -> bool: return net.get_meta("starts") == want)) and await play(group, 65), "rematch %d of the same teams plays" % (round_no + 1))
		check(host.get_meta("cfg").players.map(func(p: Dictionary) -> int: return p.team) == host.lobby.players.map(func(p: Dictionary) -> int: return p.team), "teams survive the rematches")
		await close_all()


## The connection drops while the go-ahead is on its way: that player never enters the match.
func lost_start() -> void:
	for humans: int in [6, 2]:
		var group := await room(humans)
		var host: Node = group[0]
		var victim: Node = group[1]
		victim.get_meta("host_wire").cut_at = "start_go"
		var rest := group.filter(func(net: Node) -> bool: return net != victim)
		for net: Node in group:
			net.set_ready(true)
		check(await until(func() -> bool: return all_state(rest, host.S.IN_MATCH)) and victim.state == victim.S.LOBBY, "%d players: one misses the start" % humans)
		cut(victim)
		resume(host, victim)
		var freed := await until(func() -> bool:
			for net: Node in rest:
				step(net)
			return all_state(group, host.S.LOBBY))
		check(freed, "%d players: nobody is left waiting for a player who never got the start" % humans)
		if freed:
			await settle(group)
			check(await start(group) and await play(group, 40), "%d players: the next start works" % humans)
		await close_all()


func lost_rematch_start() -> void:
	var group := await room(3)
	var host: Node = group[0]
	var victim: Node = group[2]
	check(await start(group) and await play(group, 35), "three players play before a rematch")
	for net: Node in group:
		finish(net)
	victim.get_meta("host_wire").cut_at = "start_go"
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return host.state == host.S.IN_MATCH and group[1].state == host.S.IN_MATCH) and victim.state == victim.S.RESULTS, "one player misses the rematch start")
	cut(victim)
	resume(host, victim)
	var freed := await until(func() -> bool:
		step(host)
		step(group[1])
		return all_state(group, host.S.LOBBY))
	check(freed, "a lost rematch start brings everyone back to the lobby")
	check(victim.get_meta("aborts") == 0, "the player who still showed results keeps them")
	await close_all()


func cancelled_rematch() -> void:
	var group := await room(4)
	var host: Node = group[0]
	check(await start(group) and await play(group, 35), "four players play")
	for net: Node in group:
		finish(net)
	await until(func() -> bool: return all_state(group, host.S.RESULTS))
	# Hold one answer back so the start is still open when somebody changes their mind.
	var slow: Node = group[3]
	slow.get_meta("wire").cut_at = "start_ack"
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return not host._start.is_empty() and not group[1]._start.is_empty()), "a rematch start is waiting for the last answer")
	group[1].vote_rematch(false)
	await until(func() -> bool: return host._start.is_empty() or host.state == host.S.IN_MATCH, 1.0)
	slow.get_meta("wire").cut_at = ""
	slow.get_meta("wire").up = true
	for i in 10:
		await process_frame
	check(all_state(group, host.S.RESULTS), "Cancel rematch stops a start that is still being agreed")
	var seen: Array = host.rematch_votes()
	check(seen.size() == 4 and seen[1] == false, "the withdrawn vote stays withdrawn %s" % [seen])
	check(await until(func() -> bool: return group.all(func(net: Node) -> bool: return net.rematch_votes() == host.rematch_votes()), 2.0), "everybody sees the same votes after the cancelled start")
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return all_state(group, host.S.IN_MATCH)), "voting again starts the rematch")
	await close_all()


## The last ticks do not end at the same moment everywhere.
func early_finisher() -> void:
	var group := await room(3)
	var host: Node = group[0]
	check(await start(group) and await play(group, 40), "three players near the end")
	finish(group[1])
	group[1].return_to_lobby()
	for i in 5:
		await process_frame
	check(host.state == host.S.IN_MATCH and group[2].state == host.S.IN_MATCH and host.get_meta("aborts") == 0, "a player who finished and went back does not cancel the others' result")
	check(await until(func() -> bool:
		step(host)
		step(group[2])
		return host.state != host.S.IN_MATCH or (host.create_session().tick >= 50 and group[2].create_session().tick >= 50)) and host.state == host.S.IN_MATCH, "the others can play their last ticks")
	if host.state == host.S.IN_MATCH:
		finish(host)
		host.return_to_lobby()
		for i in 5:
			await process_frame
		check(host.rematch_votes()[1] == null and group[2].state == host.S.IN_MATCH and group[2].get_meta("aborts") == 0, "the host leaving the results does not cancel a slower player's result")
		if group[2].state == host.S.IN_MATCH:
			finish(group[2])
			group[2].return_to_lobby()
		await settle(group)
		check(all_state(group, host.S.LOBBY) and await start(group), "all three can start again")
	await close_all()


## The others finish and stop resending while one player is reconnecting.
func reconnect_after_the_end() -> void:
	for humans: int in [3, 2]:
		var group := await room(humans)
		var host: Node = group[0]
		var victim: Node = group[1]
		var rest := group.filter(func(net: Node) -> bool: return net != victim)
		await start(group)
		await play(group, 40)
		cut(victim)
		# Everyone runs into the rollback limit, then the match is over for them.
		await until(func() -> bool:
			for net: Node in group:
				step(net)
			return false, 0.5)
		for net: Node in rest:
			finish(net)
		await create_timer(3.3).timeout
		var end: int = host.create_session().tick
		check(victim.state == victim.S.IN_MATCH, "%d players: the match ended during a connection loss" % humans)
		resume(host, victim)
		check(await until(func() -> bool:
			step(victim)
			return victim.create_session().confirmed_tick() >= end - 1 and victim.create_session().tick >= end, 2.5), "%d players: the returning player still gets the last inputs (%d of %d)" % [humans, victim.create_session().tick, end])
		await close_all()


func missed_peer_state() -> void:
	var group := await room(4)
	var host: Node = group[0]
	await start(group)
	await play(group, 40)
	cut(group[1])
	cut(group[2])
	await until(func() -> bool: return host._peers[1].interrupted and host._peers[2].interrupted)
	resume(host, group[1])
	await until(func() -> bool: return group[1].lobby.players[1].connected and not group[1]._interrupted)
	for i in 3:
		await process_frame
	check(group[1].create_session().status().peer == "interrupted", "a returning player learns who else is still missing (%s)" % group[1].create_session().status().peer)
	cut(group[1])
	resume(host, group[2])
	for i in 3:
		await process_frame
	resume(host, group[1])
	check(await play(group, 80), "the match goes on after two overlapping reconnects")
	check(group.all(func(net: Node) -> bool: return net.create_session().status().peer == "ok"), "nobody is still shown as interrupted %s" % [group.map(func(net: Node) -> String: return net.create_session().status().peer)])
	await close_all()


func forfeit_while_cut() -> void:
	var group := await room(3)
	var host: Node = group[0]
	await start(group)
	await play(group, 40)
	cut(group[1])
	group[1]._interrupt()
	group[1].return_to_lobby()
	resume(host, group[1])
	check(await until(func() -> bool:
		step(host)
		step(group[2])
		return all_state(group, host.S.LOBBY)), "giving up during a connection loss reaches the others after the reconnect")
	await close_all()


func host_loss() -> void:
	var group := await room(4)
	var host: Node = group[0]
	await start(group)
	await play(group, 40)
	host.leave_room()
	var guests := group.slice(1)
	check(await until(func() -> bool: return all_state(guests, host.S.OFFLINE)), "every guest leaves a closed match")
	check(guests.all(func(net: Node) -> bool: return net.get_meta("aborts") == 1 and net.get_meta("abort_state") == net.S.OFFLINE), "the no-contest signal already reports the closed room %s" % [guests.map(func(net: Node) -> int: return net.get_meta("abort_state"))])
	await close_all()


func abort_after_result() -> void:
	var group := await room(4)
	var host: Node = group[0]
	await start(group)
	await play(group, 40)
	finish(group[1])
	group[3].leave_room()
	check(await until(func() -> bool: return host.state == host.S.LOBBY and group[1].state == host.S.LOBBY and group[2].state == host.S.LOBBY), "a loss in the last ticks returns the room to the lobby")
	check(group[1].get_meta("aborts") == 0 and group[1].get_meta("returned") == 1 and group[2].get_meta("aborts") == 1, "a player with a finished result is not told that the match had none")
	await close_all()


func double_timeout() -> void:
	var group := await room(6)
	var host: Node = group[0]
	var long_ago := Time.get_ticks_msec() - 60000
	for slot: int in [1, 2, 5]:
		host._peers[slot].interrupted = true
		host._peers[slot].lost = long_ago
	var ids := [host.lobby.players[0].id, host.lobby.players[3].id, host.lobby.players[4].id]
	host._check_timers(Time.get_ticks_msec())
	check(host._peers.keys() == [1, 2] and host.lobby.players.map(func(p: Dictionary) -> String: return p.id) == ids, "three players timing out together free exactly their seats %s" % [host._peers.keys()])
	await settle([host, group[3], group[4]])
	check(group[3].local_slot() == 1 and group[4].local_slot() == 2, "the remaining guests move up")
	check(await start([host, group[3], group[4]]) and await play([host, group[3], group[4]], 40), "the smaller room can play")
	await close_all()


## A new fighter is chosen in the instant the match starts. The host can no longer take it.
func late_loadout() -> void:
	var group := await room(3)
	var host: Node = group[0]
	var victim: Node = group[1]
	var wire: Wire = victim.get_meta("host_wire")
	wire.hook = func() -> void: victim.set_loadout("kyle", "standard")
	wire.hook_at = "start_go"
	for net: Node in group:
		net.set_ready(true)
	check(await until(func() -> bool: return all_state(group, host.S.IN_MATCH)) and await play(group, 35) and wire.hook_at == "" and group.all(func(net: Node) -> bool: return net.get_meta("cfg").players[1].char != "kyle"), "the match runs with the agreed fighters")
	for net: Node in group:
		finish(net)
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return group.all(func(net: Node) -> bool: return net.get_meta("starts") == 2), 3.0), "a late fighter change does not block the rematch")
	await close_all()


## The published 1.1.1 and this update must refuse each other with a message that names both versions.
func versions() -> void:
	for row: Array in [["1.1.2", "1.1.1", Proto.PROTOCOL - 1], ["1.1.1", "1.1.2", Proto.PROTOCOL + 1], ["1.1.2", "1.1.2", Proto.PROTOCOL - 1], ["1.1.2", "1.1.2", Proto.PROTOCOL]]:
		var host: Node = Versioned.new()
		var guest: Node = Versioned.new()
		host.number = row[0]
		guest.number = row[1]
		for net: Node in [host, guest]:
			root.add_child(net)
			net.config.mqtt_brokers = []
			nodes.append(net)
		host._host = true
		host._room = {"code": "ABC234", "master": "test".sha256_buffer(), "topic": "ab".repeat(16)}
		host._settings = Proto.DEFAULT_SETTINGS.duplicate()
		host._load_identity({})
		host._open_room()
		var said := []
		guest.room_error.connect(func(kind: String, text: String) -> void: said.append([kind, text]))
		var w := pair(host, guest)
		host._pending[w[0]] = {"nj": "", "cid": "c", "pub": "p", "slot": -1, "at": Time.get_ticks_msec(), "resume": false}
		guest._link = w[1]
		guest._room = host._room.duplicate()
		guest._set_state(guest.S.CONNECTING)
		guest._load_identity({})
		var hello: Dictionary = guest._loadout_message()
		hello.merge({"t": "hello", "ver": row[1], "proto": row[2], "hash": guest._content_hash()}, true)
		guest._send(hello)
		await until(func() -> bool: return not said.is_empty() or guest.state == guest.S.LOBBY)
		var want: String = "version" if row[0] != row[1] else "protocol" if row[2] != Proto.PROTOCOL else ""
		var got: String = said[0][0] if not said.is_empty() else ""
		var text: String = said[0][1] if not said.is_empty() else "joined"
		check(got == want and (want != "version" or (row[0] in text and row[1] in text)) and host.lobby.players.size() == (1 if want != "" else 2), "%s host, %s guest, protocol %d: %s" % [row[0], row[1], row[2], text])
		await close_all()


## A search that was sent twice, or repeated after the welcome was lost, must not take a second seat.
func repeated_find() -> void:
	var group := await room(5)
	var host: Node = group[0]
	var peer: Dictionary = host._peers[2]
	host._phase = "open"
	var crypto := Crypto.new()
	var pub: String = crypto.generate_rsa(2048).save_to_string(true)
	peer.pub = pub
	var find := {"t": "find", "nj": peer.get("nj", ""), "cid": peer.cid, "pub": pub, "proto": Proto.PROTOCOL, "ver": host._version(), "hash": host._content_hash(), "token": ""}
	host._sig = NetScript.Signaling.new()
	host._on_find(find)
	check(host._reserved_joins() == 0, "a late copy of an answered search reserves nothing")
	find.nj = "ab".repeat(16)
	host._on_find(find)
	check(host._reserved_joins() == 0 and host._attempts.has(find.nj) and host._attempts[find.nj].slot == 2, "a guest whose welcome was lost gets the same seat back")
	host.add_cpu("noel", "normal")
	check(host.lobby.players.size() == 6, "the sixth seat stays free for somebody else")
	await close_all()


## The real App and its Net: where a guest ends up when the host is gone in the middle of a match.
func screens() -> void:
	var app := root.get_node("/root/App")
	var mine := root.get_node("/root/Net")
	prepare(mine, "Me")
	mine.match_starting.disconnect(app._on_match_starting) # the match view itself is not needed here
	var idle := func(screen: StringName) -> bool: return app.current == screen and not app._busy
	var group := await room(3)
	var host: Node = group[0]
	join(host, mine)
	await until(func() -> bool: return mine.state == mine.S.LOBBY)
	await app.goto(&"lobby")
	group.append(mine)
	await settle(group)
	check(await start(group) and await play(group, 40), "the game's own Net plays in a four-player room")
	group[1].leave_room()
	group.remove_at(1)
	check(await until(func() -> bool: return idle.call(&"lobby") and mine.state == mine.S.LOBBY and mine.lobby.players.size() == 3), "another guest leaving brings the app back to the open lobby")
	await settle(group)
	check(await start(group) and await play(group, 40), "the remaining three play again")
	host.leave_room()
	await until(func() -> bool: return mine.state == mine.S.OFFLINE)
	check(await until(func() -> bool: return idle.call(&"online"), 10.0), "the host leaving brings the app to Play Online, not to a dead lobby (%s)" % app.current)
	await close_all()
