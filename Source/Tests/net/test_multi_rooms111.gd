extends SceneTree
## Real WebRTC data channels and production encrypted signaling, six isolated Net instances.
## Run only using qa111.py. Optional server=ws://...; otherwise public brokers are used.
const NetScript := preload("res://Networking/net.gd")
const Proto := preload("res://Networking/protocol.gd")
const Sim := preload("res://Tests/net/relay_sim111.gd")
var fails := 0
var nodes: Array = []
var server := ""

func check(ok: bool, what: String) -> bool:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
	return ok

func make(who: String) -> Node:
	var net := NetScript.new()
	root.add_child(net)
	net.player_name = who
	if server != "":
		net.config.signaling_url = server
		net.config.mqtt_brokers = []
	net.set_meta("error", "")
	net.set_meta("aborts", 0)
	net.set_meta("left", 0)
	net.set_meta("starts", 0)
	net.set_meta("agrees", 0)
	net.set_meta("messages", [])
	net.room_error.connect(func(kind: String, text: String) -> void:
		net.set_meta("error", kind)
		print("INFO %s: %s (%s)" % [who, text, net.diagnostics]))
	net.peer_left.connect(func(_reason: String) -> void: net.set_meta("left", net.get_meta("left") + 1))
	net.match_aborted.connect(func(_reason: String) -> void: net.set_meta("aborts", net.get_meta("aborts") + 1))
	net.match_starting.connect(func(cfg: Dictionary, slot: int) -> void:
		net.set_meta("cfg", cfg)
		net.set_meta("slot", slot)
		net.set_meta("starts", net.get_meta("starts") + 1))
	net.result_checked.connect(func(agreed: bool, _detail: Dictionary) -> void:
		if agreed:
			net.set_meta("agrees", net.get_meta("agrees") + 1))
	net.lounge_message.connect(func(sender: int, message: Dictionary) -> void:
		net.get_meta("messages").append([sender, message]))
	nodes.append(net)
	return net

func until(condition: Callable, seconds: float = 20.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await process_frame
	return false

func all_state(group: Array, state: int) -> bool:
	for net: Node in group:
		if net.state != state:
			return false
	return true

func drive(group: Array, target: int = 180) -> bool:
	for net: Node in group:
		var session: RefCounted = net.create_session()
		var sim := Sim.new()
		var cfg: Dictionary = net.get_meta("cfg")
		sim.setup(cfg)
		if net._multi:
			session.cpu_input = func(slot: int, current: RefCounted) -> int: return (int(current.S[0]) * 3 + slot) & 255
		session.start(sim, cfg)
	var end := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < end:
		var done := true
		for net: Node in group:
			var session: RefCounted = net.create_session()
			if net.state != net.S.IN_MATCH or session == null or session.failed:
				return false
			if session.tick < target + 12:
				session.advance(PackedInt32Array([(session.tick * 7 + net.local_slot() * 11) & 255]))
			else:
				# Stopped here, a real match would keep going: apply late inputs and resend ours.
				session._correct()
				session._exchange_checks()
				session._send_inputs()
			if session.confirmed_tick() < target or session.tick <= target or session._dirty >= 0:
				done = false
		if done:
			var sum: int = group[0].create_session()._checks.get(target, -1)
			for net: Node in group:
				if net.create_session()._checks.get(target, -2) != sum or net.create_session().stats.desyncs > 0:
					print("INFO slot %d check %s host %s stats %s" % [net.local_slot(), net.create_session()._checks.get(target, -2), sum, net.create_session().stats])
					return false
			return sum >= 0
		await process_frame
	for net: Node in group:
		print("INFO slot %d tick %d confirmed %d stats %s" % [net.local_slot(), net.create_session().tick, net.create_session().confirmed_tick(), net.create_session().stats])
	return false

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("server="):
			server = arg.substr(7)
	await process_frame
	var host := make("Host111")
	host.create_room({"settings": {"arena": "random", "stocks": 4}})
	if not check(await until(func() -> bool: return host.state == host.S.WAITING, 40), "real encrypted room created"):
		await finish()
		return
	var code: String = host.lobby.code
	var clients := [host]
	for i in 5:
		var guest := make("Guest%d" % i)
		clients.append(guest)
		guest.join_room(code)
	if not check(await until(func() -> bool: return all_state(clients, host.S.LOBBY) and host.lobby.players.size() == 6, 75), "five independent WebRTC links join one room concurrently"):
		await finish()
		return
	var assigned := []
	for guest: Node in clients:
		assigned.append(guest.local_slot())
	assigned.sort()
	check(assigned == [0, 1, 2, 3, 4, 5] and host._peers.size() == 5, "unique authenticated slots for all six humans")
	var extra := make("Seventh")
	extra.join_room(code)
	check(await until(func() -> bool: return extra.get_meta("error") == "full", 25), "seventh human is refused")
	for i in 6:
		host.set_team(i, 1 if i % 2 == 0 else 2)
	host.set_match_settings({"ultimates": false, "bonuses": false, "friendly_fire": true, "weapons": false})
	check(await until(func() -> bool:
		for guest: Node in clients:
			if guest.lobby.settings != host.lobby.settings or guest.lobby.players[5].team != 2:
				return false
		return true), "rules and six team assignments synchronize")
	for guest: Node in clients:
		guest.set_ready(true)
	if not check(await until(func() -> bool: return all_state(clients, host.S.IN_MATCH)), "six humans commit and start the same match"):
		await finish()
		return
	var digest: String = host._cfg_check(host.get_meta("cfg"))
	var same := true
	for guest: Node in clients:
		same = same and guest._cfg_check(guest.get_meta("cfg")) == digest and guest._multi
	check(same, "all loadouts rules teams and random arena agree")
	check(await drive(clients), "six real human streams produce matching confirmed checksums")
	var first_seed: int = host.get_meta("cfg").seed
	for guest: Node in clients:
		guest.report_result({"winner": 0, "players": [], "duration_ticks": 180})
		guest.vote_rematch(true)
	check(await until(func() -> bool:
		for guest: Node in clients:
			if guest.get_meta("starts") < 2:
				return false
		return true), "six-person rematch without disbanding")
	check(host.get_meta("cfg").seed != first_seed and host.lobby.settings.arena == "random", "rematch has fresh seed and retained arena preference")
	var reconnect: Node = clients[3]
	var slot: int = reconnect.local_slot()
	var identity: String = host.lobby.players[slot].id
	reconnect._link.close()
	reconnect._interrupt()
	check(await until(func() -> bool: return reconnect.diagnostics.get("reconnects", 0) > 0 and not reconnect._interrupted, 25), "cut data connection reconnects through signaling")
	check(reconnect.local_slot() == slot and host.lobby.players[slot].id == identity and host._peers.size() == 5, "reconnect retains identity slot and other links")
	var departed: Node = clients.pop_back()
	departed.leave_room()
	check(await until(func() -> bool: return all_state(clients, host.S.LOBBY) and host.lobby.players.size() == 5), "one active departure ends multi as no contest and keeps room")
	var clean_abort := true
	for guest: Node in clients:
		clean_abort = clean_abort and guest.get_meta("aborts") == 1 and guest.get_meta("left") == 0
	check(clean_abort, "multi loss never invokes 1v1 peer-left victory path")
	host.add_cpu("noel", "hard", 2)
	check(await until(func() -> bool:
		for guest: Node in clients:
			if guest.lobby.players.size() != 6:
				return false
		return true), "real remote lobby receives replacement CPU")
	for guest: Node in clients:
		guest.set_ready(true)
	if check(await until(func() -> bool: return all_state(clients, host.S.IN_MATCH)), "five humans and CPU start"):
		check(await drive(clients), "remote CPU stream is synchronized with five humans")
	for guest: Node in clients:
		guest.leave_room()
	await create_timer(0.6).timeout
	# Reuse these isolated clients for private lounge traffic and stable seats.
	host.create_room({"lounge": true})
	if check(await until(func() -> bool: return host.state == host.S.WAITING, 40), "lounge creates through normal signaling"):
		var a: Node = clients[1]
		var b: Node = clients[2]
		a.join_room(host.lobby.code)
		b.join_room(host.lobby.code)
		if check(await until(func() -> bool: return all_state([host, a, b], host.S.LOBBY), 45), "two remote guests join lounge"):
			a.send_lounge({"channel": "velvet1", "action": "ready", "sender": 0})
			check(await until(func() -> bool: return host.get_meta("messages").size() == 1), "guest lounge command reaches host")
			check(host.get_meta("messages")[0][0] == a.local_slot() and b.get_meta("messages").is_empty(), "guest lounge command authenticates seat and stays private")
			host.send_lounge({"channel": "velvet1", "private": [3, 7]}, b.local_slot())
			check(await until(func() -> bool: return b.get_meta("messages").size() == 1) and a.get_meta("messages").is_empty(), "private lounge view reaches only intended guest")
			var stable: int = b.local_slot()
			a.leave_room()
			await create_timer(0.7).timeout
			check(b.local_slot() == stable and host.lobby.players.size() == 3, "lounge disconnect cannot move active financial seats")
			host.set_ready(true)
			b.set_ready(true)
			check(host.state == host.S.LOBBY and b.state == b.S.LOBBY, "lounge never auto-starts fighting")
	await finish()

func finish() -> void:
	for net: Node in nodes:
		net.leave_room()
	await create_timer(0.7).timeout
	for net: Node in nodes:
		net.free()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)
