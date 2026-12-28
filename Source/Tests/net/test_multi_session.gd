extends SceneTree
## Host-routed sessions over loss, jitter, duplication and temporary outages.
## All clients must reproduce an offline replay of every authoritative command.
## -- real runs actual match simulation/brains; ticks=N changes the run length.

const C := preload("res://Scripts/sim/sim_const.gd")
const Multi := preload("res://Networking/multi_session.gd")
const Fake := preload("res://Tests/net/multi_fake_sim.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const Proto := preload("res://Networking/protocol.gd")

var fails := 0
var now := 0
var ticks := 1000
var real := false
var wire: Array = []
var reliable_at := {}
var rng := RandomNumberGenerator.new()
var config := {}
var blocked := -1
var cpu_calls := {}
var packets := 0
var retry_only := false


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		fails += 1


func _initialize() -> void:
	await process_frame
	for arg in OS.get_cmdline_user_args():
		if arg == "real":
			real = true
		elif arg == "retry":
			retry_only = true
		elif arg.begins_with("ticks="):
			ticks = maxi(400, int(arg.substr(6)))
	if retry_only:
		run_recovery_retry()
	elif real:
		run_case("real 2 humans + 4 CPUs", 6, [0, 3], {"lat": 30, "jit": 16, "loss": 0.05})
		run_case("real CPU snapshot recovery", 6, [0, 4], {"lat": 40, "jit": 20, "loss": 0.05, "corrupt": [4]})
		run_case("real 6 humans recovery", 6, [0, 1, 2, 3, 4, 5], {"lat": 35, "jit": 10, "loss": 0.03, "corrupt": [1, 5]})
	else:
		for count in range(3, 7):
			var humans := []
			for p in count:
				humans.append(p)
			run_case("%d humans" % count, count, humans, {"lat": 35, "jit": 25, "loss": 0.05})
		for count in range(2, 7):
			run_case("host + %d CPUs" % (count - 1), count, [0], {"lat": 0, "jit": 0, "loss": 0.0})
		for count in range(3, 7):
			run_case("2 humans + %d CPUs" % (count - 2), count, [0, count - 1], {"lat": 50, "jit": 20, "loss": 0.08})
		run_case("3 humans interleaved + outage", 6, [0, 2, 5], {"lat": 70, "jit": 60, "loss": 0.1, "outage": 5})
		run_case("6 humans separate recovery", 6, [0, 1, 2, 3, 4, 5], {"lat": 60, "jit": 40, "loss": 0.05, "corrupt": [1, 5]})
		run_case("CPUs recovery", 6, [0, 4], {"lat": 45, "jit": 30, "loss": 0.05, "corrupt": [4]})
		run_validation()
		run_recovery_retry()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func make_cfg(count: int, humans: Array) -> Dictionary:
	var roster := []
	var ids := ["gavin", "logan", "kyle", "isaiah", "noel", "kaden"]
	for p in count:
		roster.append({"name": "P%d" % p, "char": ids[p], "rarity": "standard", "team": (p % 2) + 1,
			"kind": "human" if humans.has(p) else "cpu", "difficulty": ["easy", "normal", "hard", "expert", "nightmare"][p % 5],
			"gear": {"skin": "crimson", "outfit": "tank", "attribute": "recovery"}})
	return {"players": roster, "seed": 444, "stocks": 10, "time": 0, "arena": "dojo", "balanced": false,
		"bonuses": true, "weapons": true, "ultimates": true, "friendly_fire": false, "weapon_interval": 10, "mode": "online"}


func make_sim(cfg: Dictionary) -> RefCounted:
	if not real:
		var fake := Fake.new()
		fake.setup(cfg, [] as Array[Dictionary], {})
		return fake
	var content := root.get_node("/root/Content")
	var sim := Sim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.PHASE_T] = 0
	for p: int in cfg.players.size():
		var o: int = C.H.SIZE + p * C.F.SIZE
		sim.S[o + C.F.ULT_METER] = C.ULT_MAX
		# Begin with live gear and one nearly expired weapon so rollback and
		# snapshot comparisons exercise durability as well as ultimate timers.
		sim.S[o + C.F.WEAPON] = 1
		sim.S[o + C.F.DURABILITY_MAX] = int(sim.loadouts[p].get("duration", 3300))
		sim.S[o + C.F.DURABILITY] = 3 if p == cfg.players.size() - 1 else sim.S[o + C.F.DURABILITY_MAX]
	return sim


func post(from: int, to: int, bytes: PackedByteArray, reliable: bool) -> void:
	packets += 1
	if bytes.size() > (65536 if reliable else 4096):
		check(false, "packet fits transport bound")
	if blocked == from or blocked == to:
		# The data channel retains ordered messages while a connection is paused.
		if not reliable:
			return
	var lost: bool = rng.randf() < config.get("loss", 0.0)
	if lost and not reliable:
		return
	var due := now + int(config.get("lat", 0)) + rng.randi_range(0, int(config.get("jit", 0)))
	if reliable:
		var key := "%d/%d" % [from, to]
		due = maxi(due, int(reliable_at.get(key, -1)) + 1)
		reliable_at[key] = due
	wire.append([due, from, to, bytes.duplicate(), reliable])
	if not reliable and rng.randf() < 0.08:
		wire.append([due + rng.randi_range(1, 35), from, to, bytes.duplicate(), reliable])


func deliver(sessions: Dictionary) -> void:
	var due := []
	var keep := []
	for item: Array in wire:
		if item[0] <= now and item[1] != blocked and item[2] != blocked:
			due.append(item)
		else:
			keep.append(item)
	wire = keep
	due.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for item: Array in due:
		sessions[item[2]].receive(item[3], item[1])


func bits_at(t: int, p: int) -> int:
	var bits := C.IN_RIGHT if (t / 21 + p) % 2 == 0 else C.IN_LEFT
	if t % 23 == p:
		bits |= C.IN_JUMP | C.IN_LIGHT
	if t % 41 == p:
		bits |= C.IN_WEAPON
	if t % 61 == p:
		bits |= C.IN_ULTIMATE
	if t % 17 == p:
		bits |= C.IN_HEAVY
	return bits


func cpu_bits(p: int, sim: RefCounted) -> int:
	cpu_calls[p] = int(cpu_calls.get(p, 0)) + 1
	return bits_at(int(sim.S[0]) + int(sim.S[1] % 11), p)


func run_case(label: String, count: int, humans: Array, network: Dictionary) -> void:
	config = network
	blocked = -1
	now = 0
	wire.clear()
	reliable_at.clear()
	cpu_calls.clear()
	rng.seed = 7919 + count
	var cfg := make_cfg(count, humans)
	var sessions := {}
	var sims := {}
	var log: Array[Dictionary] = []
	var captured := PackedInt32Array()
	captured.resize(count)
	captured.fill(-1)
	var got := {}
	var truth_events := []
	for p in count:
		log.append({})
	for p: int in humans:
		var session := Multi.new()
		sessions[p] = session
		sims[p] = make_sim(cfg)
		got[p] = []
		session.configure(93, p, count, p == 0)
		session.clock = func() -> int: return now
		session.ping_ms = int(config.get("lat", 0)) * 2
		session.jitter_ms = int(config.get("jit", 0)) / 3
		if not real:
			session.cpu_input = cpu_bits if p == 0 else func(_p: int, _s: RefCounted) -> int:
				check(false, "guest must not simulate CPUs")
				return 0
		session.outgoing.connect(func(b: PackedByteArray, reliable: bool, to: int) -> void: post(p, to, b, reliable))
		session.start(sims[p], cfg)
	var frame := 0
	var corrupted := false
	var outage_at := -1
	var outage_tick := -1
	while frame < ticks * 7:
		if config.has("outage") and outage_at == -1 and sessions[0].tick >= 200:
			blocked = int(config.outage)
			outage_at = frame
			outage_tick = sessions[0].tick
			sessions[0].set_slot_state(blocked, Multi.Peer.INTERRUPTED)
			sessions[blocked].set_slot_state(0, Multi.Peer.INTERRUPTED)
		if blocked >= 0 and frame - outage_at >= 180:
			check(sessions[0].tick <= outage_tick + Multi.MAX_ROLLBACK + Multi.MAX_DELAY + 1, label + ": bounded prediction during outage")
			sessions[0].set_slot_state(blocked, Multi.Peer.OK)
			sessions[blocked].set_slot_state(0, Multi.Peer.OK)
			blocked = -1
		deliver(sessions)
		if config.has("corrupt") and not corrupted and sessions[0].tick >= 250:
			corrupted = true
			for p: int in config.corrupt:
				var field: int = C.H.SIZE + C.F.DAMAGE if real else 5
				var amount := 13 if real else 12345
				sims[p].S[field] += amount
				# Damage the rewind history too: an ordinary input correction
				# must not accidentally repair this before checksums can detect it.
				for i in sessions[p]._states.size():
					if not sessions[p]._states[i].is_empty():
						sessions[p]._states[i][field] += amount
		var complete := true
		for p: int in humans:
			var s: RefCounted = sessions[p]
			if s.tick < ticks:
				complete = false
				if s.tick >= ticks - 2:
					s._since_skip = 0 # stop precisely at the comparison boundary
				s.advance(PackedInt32Array([bits_at(s.tick, p)]))
			else:
				s._send_inputs()
			got[p].append_array(s.poll_events())
		for p in count:
			var owner: RefCounted = sessions[p if humans.has(p) else 0]
			for t in range(captured[p] + 1, owner._last[p] + 1):
				log[p][t] = owner._inputs[p][t % Multi.RING]
			captured[p] = owner._last[p]
		if complete:
			break
		now += 17
		frame += 1
	blocked = -1
	for i in 160:
		now += 17
		for s: RefCounted in sessions.values():
			s._send_inputs()
		deliver(sessions)
		for s: RefCounted in sessions.values():
			s._correct()
			s._exchange_checks()
	var truth := make_sim(cfg)
	for t in ticks:
		var inputs := PackedInt32Array()
		for p in count:
			inputs.append(int(log[p].get(t, 0)))
		truth.step(inputs)
		for event: Array in truth.events:
			if Multi.HELD_EVENTS.has(event[0]):
				truth_events.append(event)
	for p: int in humans:
		var s: RefCounted = sessions[p]
		got[p].append_array(s.poll_events())
		print("INFO %s slot %d tick %d checks %d rollback %d resync %d bad %d" % [label, p, s.tick, s.stats.checks, s.stats.rollbacks, s.stats.resyncs, s.stats.bad_packets])
		check(s.tick == ticks and sims[p].S == truth.S and sims[p].checksum() == truth.checksum(), "%s: slot %d equals full offline state" % [label, p])
		check(not s.failed and s.stats.bad_packets == 0 and s.stats.max_rollback <= Multi.MAX_ROLLBACK, "%s: slot %d valid bounded rollback" % [label, p])
		if humans.size() > 1:
			check(s.stats.checks > ticks / 100, "%s: slot %d exchanged confirmed checksums" % [label, p])
		if config.has("corrupt"):
			if config.corrupt.has(p):
				check(s.stats.resyncs >= 1 and not s.desynced, "%s: slot %d targeted host recovery" % [label, p])
			elif p != 0:
				check(s.stats.resyncs == 0, "%s: healthy slot %d not reset" % [label, p])
		else:
			check(s.stats.desyncs == 0, "%s: slot %d no false desync" % [label, p])
			var held := []
			for event: Array in got[p]:
				if Multi.HELD_EVENTS.has(event[0]):
					held.append(event)
			check(held == truth_events, "%s: slot %d irreversible events exactly once" % [label, p])
	if real:
		var types := []
		for event: Array in truth_events:
			types.append(event[0])
		check(types.has(C.Ev.ULTIMATE) and types.has(C.Ev.WEAPON_BREAK), label + ": active ultimates and durability expiry exercised")
	if not real:
		for p in count:
			if not humans.has(p):
				check(cpu_calls.get(p, 0) == ticks, "%s: CPU %d sampled once per tick despite rollback" % [label, p])
	for s: RefCounted in sessions.values():
		s.finish()
	for i in 80:
		now += 17
		for s: RefCounted in sessions.values():
			s.linger()
		deliver(sessions)
	for p: int in humans:
		check(not sessions[p].linger(), "%s: slot %d final inputs acknowledged" % [label, p])


func run_validation() -> void:
	var cfg := make_cfg(6, [0, 4])
	var host := Multi.new()
	var guest := Multi.new()
	host.configure(9, 0, 6, true)
	guest.configure(9, 4, 6, false)
	host.cpu_input = cpu_bits
	host.start(make_sim(cfg), cfg)
	guest.start(make_sim(cfg), cfg)
	var good := guest._input_packet(0)
	var forged := good.duplicate()
	forged[Multi.MULTI_HEADER + 6 * 4] = 1
	host.receive(forged, 4)
	host.receive(good, 1)
	forged = good.duplicate()
	forged.encode_u16(1, 10)
	host.receive(forged, 4)
	host.receive(good.slice(0, good.size() - 1), 4)
	forged = good.duplicate()
	forged.encode_s32(4, 200000)
	host.receive(forged, 4)
	host.receive(Proto.encode_state(9, 1, 0, host._sim.S), 4)
	check(host.stats.bad_packets == 6 and host._last[4] == -1 and not host.has_begun(), "reject CPU spoof, wrong match, truncated/future packet and guest snapshot")
	guest.receive(good, 4)
	check(guest.stats.bad_packets == 1, "guest refuses guest authority")
	host.receive(good, 4)
	guest.receive(host._input_packet(4), 0)
	check(host.advance(PackedInt32Array([C.IN_LIGHT])) == 1, "valid handshake after rejected packets")
	host.set_slot_state(1, Multi.Peer.LOST)
	check(host.peer_state == Multi.Peer.OK, "CPU is never a disconnected peer")
	host.set_slot_state(4, Multi.Peer.LEFT)
	check(host.advance(PackedInt32Array([0])) == 0 and host.peer_state == Multi.Peer.LEFT, "departed human is not silently replaced")
	host.finish()
	host.start(make_sim(cfg), cfg)
	check(host.tick == 0 and not host.finished and not host.failed and host.stats.bad_packets == 0 and host._last[0] == -1
		and host.poll_events().is_empty() and not host._peer_ready and host._check_to[4] == -1, "reused session resets commands, peers, events and checks")


func run_recovery_retry() -> void:
	var cfg := make_cfg(2, [0, 1])
	var guest := Multi.new()
	guest.configure(55, 1, 2, false)
	guest.clock = func() -> int: return now
	guest.start(make_sim(cfg), cfg)
	guest.desynced = true
	guest._exchange_checks()
	var request := guest._resync_req
	var response := Proto.encode_state(55, request, 0, guest._sim.S)
	for i in 3:
		now += Multi.RESYNC_GAP_MS + 1
		guest._exchange_checks()
	check(request != 0 and guest._resync_req == request, "slow reliable recovery retries retain the pending request ID")
	guest.receive(response, 0)
	check(guest.stats.resyncs == 1 and not guest.desynced, "delayed response is still accepted after multiple retry intervals")
	guest.desynced = true
	now += Multi.RESYNC_GAP_MS + 1
	guest._exchange_checks()
	check(guest._resync_req != request, "a later recovery uses a new request ID")
	guest.receive(response, 0)
	check(guest.stats.resyncs == 1 and guest.desynced, "old snapshot cannot satisfy a newer recovery request")
	guest.receive(Proto.encode_state(55, guest._resync_req, 0, guest._sim.S), 0)
	check(guest.stats.resyncs == 2 and not guest.desynced, "matching later recovery succeeds")
