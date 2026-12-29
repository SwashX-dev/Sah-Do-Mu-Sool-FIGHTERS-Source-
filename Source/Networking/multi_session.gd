extends "res://Networking/rollback_session.gd"
## Host-routed rollback for up to six fighters, including host-only CPU rooms.
## Net supplies authenticated sender slots and routes opaque packets by target.
## CPU commands are sampled once by the host, then retained just like human
## commands. Replaying a speculative frame never advances a CPU brain again.

signal outgoing(bytes: PackedByteArray, reliable: bool, target: int)

const PK_MULTI_INPUT := 16
const PK_MULTI_RESYNC := 17
const MULTI_HEADER := 18
const MULTI_MAX := 4096
const MAX_TICK := 10000000
const Brain := preload("res://Scripts/ai/ai_brain.gd")

## Optional deterministic input provider for headless tests: (slot, sim) -> bits.
## Called on the host only, once per new simulation tick per CPU.
var cpu_input := Callable()

var _humans := PackedInt32Array()
var _cpus := PackedInt32Array()
var _peers := PackedInt32Array()
var _brains := {}
var _seen_acks: Array[PackedInt32Array] = []
var _slot_states := PackedInt32Array()
var _ready_slots := PackedByteArray()
var _peer_checks: Array[Dictionary] = []
var _check_to := PackedInt32Array()
var _serve_at := PackedInt64Array()
var _serve_count := PackedInt32Array()
var _recovery_floor := 0
var _match_seed := 1
var _levels := {} # CPU slot -> difficulty


func start(sim: RefCounted, cfg: Dictionary) -> void:
	_humans.clear()
	_cpus.clear()
	_peers.clear()
	_brains.clear()
	_levels.clear()
	_seen_acks.clear()
	_peer_checks.clear()
	_recovery_floor = 0
	super.start(sim, cfg)
	_match_seed = int(cfg.get("seed", 1))
	var roster: Array = cfg.get("players", [])
	if roster.size() != players or local_slot < 0 or local_slot >= players or is_host != (local_slot == 0):
		failed = true
		running = false
		return
	_slot_states.resize(players)
	_slot_states.fill(Peer.OK)
	_ready_slots.resize(players)
	_ready_slots.fill(0)
	_check_to.resize(players)
	_check_to.fill(-1)
	_serve_at.resize(players)
	_serve_at.fill(-100000)
	_serve_count.resize(players)
	_serve_count.fill(0)
	for p in players:
		var ack := PackedInt32Array()
		ack.resize(players)
		ack.fill(-1)
		_seen_acks.append(ack)
		_peer_checks.append({})
		if str(roster[p].get("kind", "human")) == "cpu":
			_cpus.append(p)
			_levels[p] = str(roster[p].get("difficulty", cfg.get("difficulty", "normal")))
			if is_host and not cpu_input.is_valid():
				_add_brain(p, _levels[p])
		else:
			_humans.append(p)
	if not _humans.has(0) or not _humans.has(local_slot):
		failed = true
		running = false
		return
	for p in _humans:
		if p != local_slot and (is_host or p == 0):
			_peers.append(p)
			_slot_states[p] = Peer.WAITING
	_refresh_peer_state()


func _add_brain(slot: int, difficulty: String) -> void:
	var brain := Brain.new()
	brain.setup(slot, difficulty, _match_seed + slot * 7919)
	_brains[slot] = brain


## Only for a match of two people, one of whom is gone: a CPU plays on in `slot`. A guest without a host also takes
## over every CPU, so from here on this machine alone decides. What was on the screen until now stays what happened.
func take_over(slot: int, difficulty: String) -> bool:
	if not running or finished or failed or tick < 1 or _humans.size() != 2 or slot == local_slot or not _humans.has(slot):
		return false
	_correct()
	var orphans := PackedInt32Array([slot])
	if not is_host:
		orphans.append_array(_cpus)
	for p in orphans:
		while _last[p] < tick - 1:
			var t := _last[p] + 1
			_store(p, t, _used[p][t % RING])
		if not cpu_input.is_valid():
			_add_brain(p, difficulty if p == slot else _levels[p])
	_humans = PackedInt32Array([local_slot])
	_cpus.append(slot)
	_peers.clear()
	is_host = true
	desynced = false
	_resync_req = 0
	ping_ms = 0
	jitter_ms = 0
	quality = 4
	_refresh_peer_state()
	return true


func receive(bytes: PackedByteArray, from_slot: int) -> void:
	if not running or bytes.is_empty():
		return
	# Guests never trust a relayed guest, even if a transport mistakenly forwards
	# one. Only the host is allowed to assert another fighter's input or state.
	if not _peers.has(from_slot):
		stats.bad_packets += 1
		return
	match bytes[0]:
		PK_MULTI_INPUT:
			_receive_inputs(bytes, from_slot)
		PK_MULTI_RESYNC:
			if not is_host or bytes.size() != 5 or bytes.decode_u16(1) != match_id or bytes.decode_u16(3) == 0:
				stats.bad_packets += 1
				return
			_serve_request(from_slot, bytes.decode_u16(3))
		Proto.PK_STATE:
			if is_host:
				stats.bad_packets += 1
				return
			on_state_packet(bytes)
		_:
			stats.bad_packets += 1


func set_slot_state(slot: int, state: int) -> void:
	if slot < 0 or slot >= _slot_states.size() or slot == local_slot or not _humans.has(slot) or state < Peer.WAITING or state > Peer.FORFEIT:
		return
	if _slot_states[slot] in [Peer.LOST, Peer.LEFT, Peer.FORFEIT]:
		return
	_slot_states[slot] = state
	_refresh_peer_state()


func set_peer_state(state: int) -> void:
	for p in _peers:
		set_slot_state(p, state)


func _refresh_peer_state() -> void:
	_peer_ready = true
	peer_state = Peer.OK
	for p in _peers:
		_peer_ready = _peer_ready and bool(_ready_slots[p])
	for p in _humans:
		if p == local_slot:
			continue
		peer_state = maxi(peer_state, _slot_states[p])
		if _slot_states[p] in [Peer.LOST, Peer.LEFT, Peer.FORFEIT]:
			_peer_ready = false
	if not _peer_ready and peer_state == Peer.OK:
		peer_state = Peer.WAITING


func _receive_inputs(bytes: PackedByteArray, from_slot: int) -> void:
	var d := _decode_inputs(bytes)
	if d.is_empty() or d.mid != match_id or d.tick > tick + RING / 4:
		stats.bad_packets += 1
		return
	var streams: Array = d.streams
	if streams.size() != (1 if is_host else players - 1):
		stats.bad_packets += 1
		return
	for stream: Dictionary in streams:
		if (is_host and stream.slot != from_slot) or (not is_host and stream.slot == local_slot):
			stats.bad_packets += 1
			return
	_ready_slots[from_slot] = 1
	if _slot_states[from_slot] in [Peer.WAITING, Peer.INTERRUPTED]:
		_slot_states[from_slot] = Peer.OK
	_refresh_peer_state()
	if d.tick > _remote_tick[from_slot]:
		_remote_tick[from_slot] = d.tick
		_remote_adv[from_slot] = lerpf(_remote_adv[from_slot], float(d.adv), 0.12)
		_local_adv[from_slot] = lerpf(_local_adv[from_slot], float(tick - d.tick), 0.12)
	for stream: Dictionary in streams:
		var p: int = stream.slot
		var list: PackedInt32Array = stream.inputs
		for i in list.size():
			var t: int = stream.first + i
			if t == _last[p] + 1 and t < tick + RING / 4:
				_store(p, t, list[i])
				if t < tick and _used[p][t % RING] != list[i] and (_dirty < 0 or t < _dirty):
					_dirty = t
	# Each destination acknowledges every source independently. In particular,
	# a guest's acknowledgement of the host is not an acknowledgement of CPUs.
	for p in players:
		_seen_acks[from_slot][p] = maxi(_seen_acks[from_slot][p], mini(d.acks[p], _last[p]))
	_acked[from_slot] = _seen_acks[from_slot][local_slot]
	if d.cs_tick >= _recovery_floor and d.cs_tick % CHECK_EVERY == 0 and d.cs_tick > _check_to[from_slot]:
		_peer_checks[from_slot][d.cs_tick] = d.cs
		if _peer_checks[from_slot].size() > 32:
			_peer_checks[from_slot].erase(_peer_checks[from_slot].keys()[0])


func _decode_inputs(b: PackedByteArray) -> Dictionary:
	if b.size() < MULTI_HEADER + players * 4 or b.size() > MULTI_MAX or b[3] != players:
		return {}
	var remote_tick := b.decode_s32(4)
	var cs_tick := b.decode_s32(9)
	if remote_tick < 0 or remote_tick > MAX_TICK or cs_tick < -1 or cs_tick > remote_tick or b[17] > players:
		return {}
	var acks := PackedInt32Array()
	var offset := MULTI_HEADER
	for p in players:
		var ack := b.decode_s32(offset)
		if ack < -1 or ack > MAX_TICK:
			return {}
		acks.append(ack)
		offset += 4
	var streams := []
	var seen := 0
	for i in b[17]:
		if offset + 6 > b.size():
			return {}
		var p := int(b[offset])
		var first := b.decode_s32(offset + 1)
		var count := int(b[offset + 5])
		offset += 6
		if p >= players or seen & (1 << p) or first < 0 or first + count > MAX_TICK or count > Proto.MAX_INPUTS_PER_PACKET or offset + count * 2 > b.size():
			return {}
		seen |= 1 << p
		var inputs := PackedInt32Array()
		for j in count:
			var bits := b.decode_u16(offset)
			if bits & ~C.IN_MASK:
				return {}
			inputs.append(bits)
			offset += 2
		streams.append({"slot": p, "first": first, "inputs": inputs})
	if offset != b.size():
		return {}
	return {"mid": b.decode_u16(1), "tick": remote_tick, "adv": b.decode_s8(8), "cs_tick": cs_tick,
		"cs": b.decode_u32(13), "acks": acks, "streams": streams}


func _input_packet(to: int) -> PackedByteArray:
	var cs := _sent_check if _checks.has(_sent_check) else -1
	var b := PackedByteArray()
	b.resize(MULTI_HEADER + players * 4)
	b[0] = PK_MULTI_INPUT
	b.encode_u16(1, match_id)
	b[3] = players
	b.encode_s32(4, maxi(tick, cs))
	b.encode_s8(8, clampi(roundi(_local_adv[to]), -100, 100))
	b.encode_s32(9, cs)
	b.encode_u32(13, int(_checks.get(cs, 0)))
	b[17] = players - 1 if is_host else 1
	for p in players:
		b.encode_s32(MULTI_HEADER + p * 4, _last[p])
	for p in players:
		if (is_host and p == to) or (not is_host and p != local_slot):
			continue
		var first := maxi(_seen_acks[to][p] + 1, _last[p] - RING + 1)
		var count := clampi(_last[p] - first + 1, 0, Proto.MAX_INPUTS_PER_PACKET)
		var offset := b.size()
		b.resize(offset + 6 + count * 2)
		b[offset] = p
		b.encode_s32(offset + 1, first)
		b[offset + 5] = count
		for i in count:
			b.encode_u16(offset + 6 + i * 2, _inputs[p][(first + i) % RING])
	return b


func _send_inputs() -> void:
	if not running:
		return
	for p in _peers:
		outgoing.emit(_input_packet(p), false, p)


func _simulate(t: int) -> void:
	if is_host:
		for p in _cpus:
			if _last[p] < t:
				var bits: int = cpu_input.call(p, _sim) if cpu_input.is_valid() else _brains[p].think(_sim)
				_store(p, t, bits)
	super._simulate(t)


func _confirmed() -> int:
	var c := MAX_TICK
	for p in players:
		c = mini(c, _last[p])
	return c


func _ahead() -> float:
	if _peers.is_empty():
		return 0.0
	var most := -1000.0
	for p in _peers:
		most = maxf(most, (_local_adv[p] - _remote_adv[p]) * 0.5)
	return most


func _exchange_checks() -> void:
	_release_held()
	var safe := mini(_confirmed() + 1, tick - 1)
	for t: int in _checks.keys():
		if t > safe or t < _recovery_floor:
			continue
		_sent_check = maxi(_sent_check, t)
		for p in _peers:
			if t <= _check_to[p] or not _peer_checks[p].has(t):
				continue
			_check_to[p] = t
			stats.checks += 1
			if _peer_checks[p][t] != _checks[t]:
				if not desynced:
					stats.desyncs += 1
				desynced = true
			_peer_checks[p].erase(t)
	if desynced and not is_host:
		var now: int = clock.call()
		if now - _resync_at >= RESYNC_GAP_MS:
			if stats.resyncs >= MAX_RESYNCS:
				failed = true
				return
			_resync_at = now
			if _resync_req == 0:
				_resync_serial = (_resync_serial % 65000) + 1
				_resync_req = _resync_serial
			var b := PackedByteArray([PK_MULTI_RESYNC, 0, 0, 0, 0])
			b.encode_u16(1, match_id)
			b.encode_u16(3, _resync_req)
			outgoing.emit(b, true, 0)
	elif desynced and is_host and _served > 0 and clock.call() - _served_at > 1500:
		desynced = false


func _serve_request(from_slot: int, req: int) -> void:
	var now: int = clock.call()
	if finished or now - _serve_at[from_slot] < RESYNC_GAP_MS / 2 or _serve_count[from_slot] >= MAX_RESYNCS * 2:
		return
	_correct()
	var t := mini(_confirmed() + 1, tick)
	var state := _state_at(t)
	if state.is_empty():
		return
	_serve_at[from_slot] = now
	_serve_count[from_slot] += 1
	_served_at = now
	_served += 1
	outgoing.emit(Proto.encode_state(match_id, req, t, state), true, from_slot)


func on_state_packet(bytes: PackedByteArray) -> void:
	# receive() authenticates the host before this decoder can be reached.
	if bytes.size() < Proto.STATE_HEADER or bytes.decode_s32(5) < _recovery_floor:
		stats.bad_packets += 1
		return
	var before: int = stats.resyncs
	super.on_state_packet(bytes)
	if stats.resyncs == before:
		return
	_recovery_floor = bytes.decode_s32(5)
	for p in players:
		_peer_checks[p].clear()
		_check_to[p] = _recovery_floor - 1
	# The snapshot is from confirmed host history, so our own commands below
	# that boundary have necessarily arrived there already.
	_seen_acks[0][local_slot] = maxi(_seen_acks[0][local_slot], _recovery_floor - 1)


func finish() -> void:
	if finished:
		return
	finished = true
	if not running:
		return
	for p in players:
		if p != local_slot and not (is_host and _cpus.has(p)):
			continue
		while _last[p] < tick + FINISH_TAIL:
			_store(p, _last[p] + 1, 0)
	_send_inputs()


func linger() -> bool:
	if not finished or not running:
		return false
	_send_inputs()
	for to in _peers:
		for p in players:
			if (is_host and p != to) or (not is_host and p == local_slot):
				if _seen_acks[to][p] < _last[p]:
					return true
	return false
