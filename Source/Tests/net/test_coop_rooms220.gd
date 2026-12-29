extends "res://Tests/net/test_recovery112.gd"
## Co-op rooms: seats, options, messages, and what happens when the partner is gone. Complete Net nodes with the real
## simulation and AI over in-memory links. Tests/coop covers whole fights and rewards over WebRTC.
## Options: only=<name,name> runs those parts.

const TRIAL := {"mode": "trials", "difficulty": "hard"}
const STORY := {"mode": "story", "id": "c1m01", "difficulty": "normal", "revive": true, "page": 0}
const COOP_PARTS := ["seats", "gate", "messages", "tampered", "reconnect", "host_alone", "guest_alone", "impatient", "early", "rounds"]


class LocalHost extends "res://Networking/net.gd":
	func _new_code() -> void:
		_room = {"code": _fixed_code, "master": "test".sha256_buffer(), "topic": "ab".repeat(16)}
		_open_room()


## Changes the options after the partner has agreed to them.
class Cheat extends LocalHost:
	func _begin_match(pick: String = "") -> void:
		lobby.coop = {"mode": "trials", "difficulty": "easy"}
		super._begin_match(pick)


const MatchSim := preload("res://Scripts/sim/match_sim.gd")


func prepare(net: Node, who: String) -> Node:
	super.prepare(net, who)
	for link: Dictionary in net.match_starting.get_connections():
		net.match_starting.disconnect(link.callable)
	net.match_starting.connect(func(cfg: Dictionary, _slot: int) -> void:
		net.set_meta("starts", net.get_meta("starts") + 1)
		net.set_meta("cfg", cfg)
		var sim := MatchSim.new()
		var content: Node = root.get_node("Content")
		sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
		net.create_session().start(sim, cfg))
	return net


func _initialize() -> void:
	await process_frame
	var parts := COOP_PARTS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("only="):
			parts = Array(arg.trim_prefix("only=").split(","))
	for part: String in parts:
		await call("t_" + part)
		await close_all()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func drain(frames: int = 6) -> void:
	for i in frames:
		await process_frame


func listen(net: Node) -> Node:
	net.set_meta("lost", [])
	net.set_meta("said", [])
	net.set_meta("votes", 0)
	net.coop_partner_lost.connect(func(slot: int, why: String) -> void: net.get_meta("lost").append([slot, why]))
	net.coop_message.connect(func(from: int, m: Dictionary) -> void: net.get_meta("said").append([from, m]))
	net.arena_vote_opened.connect(func(_v: Dictionary) -> void: net.set_meta("votes", 1))
	return net


func duo(options: Dictionary = TRIAL, extra: Dictionary = {}, script: GDScript = LocalHost) -> Array:
	var host: Node = script.new()
	root.add_child(host)
	nodes.append(host)
	listen(prepare(host, "Hana"))
	if not host.host_coop(options, extra.merged({"code": "ABC234"})):
		return []
	var guest := listen(make("Gyu"))
	join(host, guest)
	await until(func() -> bool: return guest.state == guest.S.LOBBY)
	await settle([host, guest])
	return [host, guest]


func fighting(options: Dictionary = TRIAL) -> Array:
	var group := await duo(options)
	check(await start(group) and await play(group, 40), "both play")
	return group


## Notices of an ordinary match that must stay silent here.
func quiet(net: Node) -> bool:
	return net.get_meta("aborts") == 0 and net.get_meta("left") == 0 and net.get_meta("returned") == 0


func t_seats() -> void:
	var lone: Node = LocalHost.new()
	root.add_child(lone)
	nodes.append(lone)
	prepare(lone, "Solo")
	check(not lone.host_coop({"mode": "versus"}) and not lone.host_coop({}) and not lone.host_coop({"mode": "story", "id": "nowhere"}) and lone.state == lone.S.OFFLINE, "unknown modes and missions open no room")
	check(lone.host_coop(TRIAL, {"code": "ABC234", "settings": {"arena": "bridge", "arena_mode": "vote"}}), "a trial opens one")
	check(lone.is_coop() and lone.invite_slots() == 1 and lone.room_info() == {"code": "ABC234", "kind": "coop", "mode": "trials", "players": 1, "max": 2, "joinable": true, "host": true}, "one seat to fill")
	lone.set_ready(true)
	await drain()
	check(lone.state == lone.S.WAITING and lone.get_meta("starts") == 0, "nobody starts alone")
	await close_all()
	var group := await duo(TRIAL, {"settings": {"arena_mode": "vote"}})
	var host: Node = group[0]
	check(group[1].is_coop() and group[1].lobby.coop == host.lobby.coop and host.lobby.coop.mode == "trials" and group[1].room_info().mode == "trials", "the partner knows what is played")
	host.add_cpu("noel", "easy")
	check(host.lobby.players.size() == 2 and host.invite_slots() == 0 and not host.room_info().joinable, "no CPU seats, and the room is full")
	var third := make("Third")
	var said := []
	third.room_error.connect(func(kind: String, _text: String) -> void: said.append(kind))
	join(host, third)
	await until(func() -> bool: return not said.is_empty(), 5.0)
	check(said == ["full"] and host.lobby.players.size() == 2, "a third player is told that it is full")
	check(await start(group) and host.get_meta("votes") == 0 and group[1].get_meta("votes") == 0, "co-op starts without an arena vote")
	var cfg: Dictionary = host.get_meta("cfg")
	check(cfg.players.size() == 3 and cfg.players[2].kind == "cpu" and cfg.coop.mode == "trials" and host._cfg_check(cfg) == group[1]._cfg_check(group[1].get_meta("cfg")), "both built the same fight")


func t_gate() -> void:
	var group := await duo(STORY)
	var host: Node = group[0]
	for net: Node in group:
		net.set_ready(true)
	await drain(20)
	check(host.get_meta("starts") == 0 and host.state == host.S.LOBBY, "nothing starts while the story is being told")
	check(not group[1].set_coop(STORY.merged({"page": -1}, true)), "only the host turns the page")
	check(not host.set_coop({"mode": "story", "id": "nowhere"}) and host.lobby.coop.id == "c1m01", "a wrong mission changes nothing")
	check(host.set_coop(STORY.merged({"page": -1}, true)) and host.lobby.players.all(func(p: Dictionary) -> bool: return not p.ready), "a new page asks both again")
	await settle(group)
	check(group[1].lobby.coop.page == -1 and await start(group), "then it starts")


func t_messages() -> void:
	var group := await duo()
	var host: Node = group[0]
	var guest: Node = group[1]
	check(host.send_coop({"op": "a", "n": [1, true, {"x": "y"}]}) and guest.send_coop({"op": "b"}), "both can speak")
	await drain()
	check(guest.get_meta("said") == [[0, {"op": "a", "n": [1, true, {"x": "y"}]}]] and host.get_meta("said") == [[1, {"op": "b"}]], "each hears the other, with the right seat, and never themselves")
	check(not host.send_coop({"x": "y".repeat(9000)}) and not host.send_coop({"x": NAN}) and not host.send_coop({"x": Vector2.ONE}), "too long or not plain data is refused")
	var deep: Variant = 1
	for i in 30:
		deep = [deep]
	check(not host.send_coop({"x": deep}), "too deep is refused")
	var sent := 0
	for i in 400:
		sent += int(host.send_coop({"i": i}))
	await drain()
	check(sent < 100 and guest.get_meta("said").size() == sent + 1 and guest.state == guest.S.LOBBY, "a flood stops at the sender (%d of 400)" % sent)
	guest.leave_room()
	await drain()
	check(not host.send_coop({"op": "a"}) and host.coop_partner_state() == "gone", "nobody there")
	await close_all()
	group = await room(2)
	listen(group[0])
	group[1]._send({"t": "coop", "message": {"op": "a"}})
	await drain()
	check(not group[1].send_coop({"op": "a"}) and group[0].get_meta("said").is_empty() and group[0].state == group[0].S.LOBBY, "ordinary rooms have no co-op messages")


func t_tampered() -> void:
	var group := await duo(TRIAL, {}, Cheat)
	for net: Node in group:
		net.set_ready(true)
	await drain(30)
	check(group.all(func(n: Node) -> bool: return n.get_meta("starts") == 0 and n.state == n.S.LOBBY), "a start that differs from what the partner agreed to is refused")
	var good := {"settings": Proto.DEFAULT_SETTINGS.duplicate(true), "recent": [], "coop": TRIAL, "players": [{"slot": 0, "id": "1".repeat(16), "name": "A", "char": "noel", "rarity": "standard"},
		{"slot": 1, "id": "2".repeat(16), "name": "B", "char": "noel", "rarity": "standard"}]}
	check(Proto.clean_lobby(good).get("coop", {}).get("mode") == "trials", "a co-op lobby is read")
	var refused := true
	var cpu: Dictionary = good.players[1].merged({"kind": "cpu", "difficulty": "easy"})
	var third: Dictionary = good.players[1].merged({"slot": 2, "id": "3".repeat(16)}, true)
	for change: Dictionary in [{"coop": {"mode": "versus"}}, {"coop": 5}, {"coop": {}}, {"players": [good.players[0], cpu]}, {"players": good.players + [third]}, {"lounge": true}, {"minigames": true}]:
		if not Proto.clean_lobby(good.merged(change, true)).is_empty():
			print("INFO accepted %s" % [change])
			refused = false
	check(refused, "one with a CPU, a third player, another room kind or an unknown mode is not")


func t_reconnect() -> void:
	var group := await fighting()
	var host: Node = group[0]
	var guest: Node = group[1]
	cut(guest)
	host._interrupt(1)
	guest._interrupt()
	await drain()
	check(host.coop_partner_state() == "interrupted" and guest.coop_partner_state() == "interrupted" and host.coop_partner_present(), "both know that the line is cut")
	var at := Time.get_ticks_msec()
	host._peers[1].lost = at - 30000
	guest._lost_since = at - 30000
	for i in 30:
		step(host)
		step(guest)
		await process_frame
	check(host.state == host.S.IN_MATCH and guest.state == guest.S.IN_MATCH and quiet(host) and quiet(guest) and host.get_meta("lost").is_empty(), "after 30 s both still wait")
	var stood: int = host.create_session().tick
	for i in 30:
		step(host)
		await process_frame
	check(host.create_session().tick == stood, "the fight stands still meanwhile")
	resume(host, guest)
	check(await play(group, stood + 90), "back again, it goes on from there")
	check(host.coop_partner_state() == "ok" and host.create_session().stats.desyncs == 0 and not host.continue_coop_alone(), "in sync, and nobody can be replaced while they are there")


func t_host_alone() -> void:
	var group := await fighting()
	var host: Node = group[0]
	cut(group[1])
	host._interrupt(1)
	host._peers[1].lost = Time.get_ticks_msec() - host.COOP_GRACE_MS - 1000
	await drain()
	check(host.get_meta("lost") == [[1, "timeout"]] and quiet(host) and host.state == host.S.IN_MATCH and not host.coop_partner_present(), "after the window the host is asked, without a forfeit or an abort")
	var at: int = host.create_session().tick
	for i in 20:
		step(host)
		await process_frame
	check(host.create_session().tick == at, "the fight waits for the answer")
	check(not host.continue_coop_alone("god") and host.continue_coop_alone("hard") and await play([host], at + 200), "a CPU takes over and the fight goes on")
	check(not host.coop_partner_present() and host.create_session()._cpus.has(1) and host.lobby.players.size() == 2, "the partner stays out of this fight")
	finish(host)
	await drain()
	check(host.state == host.S.RESULTS, "it ends with a result")
	host.return_to_lobby()
	await drain()
	check(host.state == host.S.WAITING and host.lobby.players.size() == 1 and host.is_coop() and host.invite_slots() == 1, "then the seat is free again")
	var back := listen(make("Gyu"))
	join(host, back)
	await until(func() -> bool: return back.state == back.S.LOBBY)
	check(await start([host, back]) and await play([host, back], 40) and host.coop_partner_present(), "and a new partner can join and play")


func t_guest_alone() -> void:
	var group := await fighting()
	var guest: Node = group[1]
	group[0].leave_room()
	await until(func() -> bool: return not guest.get_meta("lost").is_empty(), 5.0)
	check(guest.get_meta("lost") == [[0, "forfeit"]] and quiet(guest) and guest.state == guest.S.IN_MATCH, "the guest is asked when the host leaves")
	var at: int = guest.create_session().tick
	check(guest.continue_coop_alone() and guest.create_session().is_host and await play([guest], at + 200), "their machine runs the CPUs from now on")
	check(guest.create_session()._cpus.has(0) and guest.create_session()._cpus.has(2) and guest.local_slot() == 1, "the host's fighter and the boss are both played")
	finish(guest)
	await drain()
	guest.return_to_lobby()
	check(guest.state == guest.S.OFFLINE, "without a host there is no room to go back to")


func t_impatient() -> void:
	var group := await fighting()
	var host: Node = group[0]
	var guest: Node = group[1]
	cut(guest)
	host._interrupt(1)
	guest._interrupt()
	check(host.continue_coop_alone() and host.get_meta("lost").is_empty() and not host.coop_partner_present(), "nobody has to wait for the whole window")
	var at: int = host.create_session().tick
	check(await play([host], at + 60), "the fight goes on at once")
	check(host._peers.is_empty() and host.lobby.players[1].connected == false, "the seat is given up, so the partner cannot come back into it")
	guest._lost_since = Time.get_ticks_msec() - guest.COOP_GRACE_MS - 1000
	await until(func() -> bool: return not guest.get_meta("lost").is_empty(), 5.0)
	check(guest.get_meta("lost") == [[0, "timeout"]] and guest.state == guest.S.IN_MATCH, "their own game asks them as well when their window ends")


func t_early() -> void:
	var group := await duo()
	check(await start(group), "both are loading")
	group[1].leave_room()
	await until(func() -> bool: return group[0].get_meta("aborts") == 1, 5.0)
	check(group[0].get_meta("aborts") == 1 and group[0].get_meta("lost").is_empty() and group[0].state == group[0].S.WAITING and not group[0].continue_coop_alone(), "a loss before the first tick just goes back to the room")


func t_rounds() -> void:
	var group := await fighting(STORY.merged({"page": -1}, true))
	var host: Node = group[0]
	for net: Node in group:
		finish(net)
	await drain()
	check(host.set_coop(STORY) and host.state == host.S.RESULTS, "the next scene is set from the results")
	await drain()
	for net: Node in group:
		net.vote_rematch(true)
	await drain(20)
	check(host.get_meta("starts") == 1 and host.state == host.S.RESULTS, "both agreeing during a scene starts nothing")
	check(host.set_coop(STORY.merged({"page": -1}, true)), "the scene is over")
	await drain()
	check(group[1].lobby.coop.page == -1, "for both")
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return group.all(func(n: Node) -> bool: return n.get_meta("starts") == 2), 6.0) and await play(group, 40), "the next round starts without the lobby")
	check(quiet(host) and quiet(group[1]) and host.get_meta("cfg").seed == group[1].get_meta("cfg").seed, "with a common seed")
