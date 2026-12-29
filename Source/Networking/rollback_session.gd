extends RefCounted
## Online session with rollback. Implements the Session interface from CONTRACTS.md section 5.
##
## Every tick the local input is scheduled `delay` ticks ahead and sent with everything the peer has
## not acknowledged yet, so a lost packet costs nothing once the next one arrives. Missing remote
## inputs are predicted by repeating the last known one. When a prediction turns out wrong, the state
## from before that tick is restored and the ticks are simulated again.
##
## The session knows nothing about WebRTC. Net (or a test) feeds it packets and gives it two Callables.

const C := preload("res://Scripts/sim/sim_const.gd")
const Proto := preload("res://Networking/protocol.gd")

const RING := 512
const MAX_ROLLBACK := 10
const MIN_DELAY := 1
const MAX_DELAY := 4
const DEFAULT_DELAY := 2
const CHECK_EVERY := 30
const EVENT_SLACK := 8
const MAX_RESYNCS := 6
const RESYNC_GAP_MS := 700
const FINISH_TAIL := 90
const BUTTONS := C.IN_JUMP | C.IN_LIGHT | C.IN_HEAVY | C.IN_SPECIAL | C.IN_GRAB | C.IN_DODGE | C.IN_WEAPON | C.IN_ULTIMATE
## Confirm one-shot cues before presentation. The live HUD and timed effects read
## the predicted state directly, so they can also rewind and resume mid-effect.
const HELD_EVENTS: Array[int] = [C.Ev.KO, C.Ev.GAME_SET, C.Ev.WEAPON_SPAWN, C.Ev.PICKUP, C.Ev.DISCARD,
	C.Ev.ULTIMATE, C.Ev.ULT_IMPACT, C.Ev.MARK, C.Ev.MARK_USED, C.Ev.MARK_FADE, C.Ev.BLESSING, C.Ev.EVADE, C.Ev.WEAPON_BREAK, C.Ev.BOON]

enum Peer { WAITING, OK, INTERRUPTED, LOST, LEFT, FORFEIT }

## func(bytes: PackedByteArray) -> void
var send_unreliable := Callable()
## func(message: Variant) -> void. A Dictionary goes out as JSON, a PackedByteArray as is.
var send_reliable := Callable()
## func() -> void. Called at the top of advance() so packets are read as late as possible.
var pump_network := Callable()
## func() -> int, milliseconds. Tests replace it.
var clock := Callable(Time, "get_ticks_msec")

var match_id := 1
var local_slot := 0
var players := 2
var is_host := true
var ping_ms := 0
var jitter_ms := 0
var quality := 4
var peer_state: int = Peer.WAITING
var adaptive_delay := true

var tick := 0 ## next tick to simulate
var delay := DEFAULT_DELAY
var running := false
var finished := false
var desynced := false
var failed := false ## recovery gave up, the match cannot go on
var stats := {"rollbacks": 0, "resim_ticks": 0, "max_rollback": 0, "stalls": 0, "skips": 0, "extra": 0, "resyncs": 0, "desyncs": 0, "checks": 0, "bad_packets": 0, "delay_changes": 0}

var _sim: RefCounted
var _rules: Dictionary
var _inputs: Array[PackedInt32Array] = [] ## [player][tick % RING], real inputs
var _used: Array[PackedInt32Array] = [] ## what the simulation was given
var _last := PackedInt32Array() ## newest tick with a real input, per player
var _acked := PackedInt32Array() ## newest local tick each peer has confirmed
var _states: Array[PackedInt64Array] = []
var _dirty := -1 ## oldest tick simulated with a wrong prediction
var _remote_tick := PackedInt32Array()
var _remote_adv := PackedFloat32Array()
var _local_adv := PackedFloat32Array()
var _since_skip := 0
var _stall_ticks := 0
var _recent_rollback := 0
var _recent_at := 0
var _checks := {} ## tick -> checksum computed locally
var _remote_checks := {}
var _checked_to := -1
var _sent_check := -1
var _events: Array = []
var _held := {} ## tick -> events waiting for confirmation
var _held_done := -1
var _log: Array = [] ## [tick, event] already handed out, for matching after a rollback
var _resync_req := 0
var _resync_serial := 0
var _resync_at := -100000
var _served_at := -100000
var _served := 0
var _delay_votes := 0
var _delay_at := 0
var _peer_ready := false
var _hello_at := -100000
var _carry := 0


func configure(p_match_id: int, p_local_slot: int, p_players: int, p_is_host: bool) -> void:
	match_id = p_match_id
	local_slot = p_local_slot
	players = clampi(p_players, 1, C.MAX_FIGHTERS)
	is_host = p_is_host


# ---- Session interface ----

func start(sim: RefCounted, cfg: Dictionary) -> void:
	_sim = sim
	_rules = Proto.clean_settings(cfg, {}, PackedStringArray())
	tick = 0
	running = false
	finished = false
	desynced = false
	failed = false
	peer_state = Peer.WAITING
	_peer_ready = false
	_dirty = -1
	_since_skip = 0
	_stall_ticks = 0
	_recent_rollback = 0
	_recent_at = 0
	_checks.clear()
	_remote_checks.clear()
	_checked_to = -1
	_sent_check = -1
	_events.clear()
	_held.clear()
	_held_done = -1
	_log.clear()
	_resync_req = 0
	_resync_serial = 0
	_resync_at = -100000
	_served_at = -100000
	_served = 0
	_delay_votes = 0
	_hello_at = -100000
	_carry = 0
	for key: String in stats:
		stats[key] = 0
	_inputs.clear()
	_used.clear()
	_states.clear()
	_last.resize(players)
	_acked.resize(players)
	_remote_tick.resize(players)
	_remote_adv.resize(players)
	_local_adv.resize(players)
	for p in players:
		var a := PackedInt32Array()
		a.resize(RING)
		_inputs.append(a)
		_used.append(a.duplicate())
		_last[p] = -1
		_acked[p] = -1
		_remote_tick[p] = 0
		_remote_adv[p] = 0.0
		_local_adv[p] = 0.0
	_states.resize(MAX_ROLLBACK + CHECK_EVERY * 2)
	if adaptive_delay:
		delay = _wanted_delay()
	_delay_at = clock.call()
	running = true


## `local_inputs` may hold just the local player's bits, or one entry per slot.
func advance(local_inputs: PackedInt32Array) -> int:
	if pump_network.is_valid():
		pump_network.call()
	if not running or finished or failed:
		return 0
	var now: int = clock.call()
	if not _peer_ready:
		if peer_state == Peer.LOST or peer_state == Peer.LEFT or peer_state == Peer.FORFEIT:
			return 0
		if now - _hello_at >= 50:
			_hello_at = now
			_send_inputs()
		return 0
	var bits := 0
	if local_inputs.size() == 1:
		bits = local_inputs[0]
	elif local_slot < local_inputs.size():
		bits = local_inputs[local_slot]
	_correct()
	_exchange_checks()
	_adapt_delay(now)
	# A button tapped during a tick that is not simulated still counts on the next one.
	bits |= _carry
	_carry = bits & BUTTONS
	if tick - 1 - _confirmed() >= MAX_ROLLBACK:
		_stall_ticks += 1
		stats.stalls += 1
		_send_inputs()
		return 0
	_stall_ticks = 0
	if _should_wait():
		_send_inputs()
		return 0
	_push_local(bits)
	_simulate(tick)
	_collect(tick)
	tick += 1
	var done := 1
	if _behind() >= 3.0 and _since_skip > 4 and tick - 1 - _confirmed() < 1:
		# The peer has already played past this point, so an extra tick costs no accuracy.
		_push_local(bits)
		_simulate(tick)
		_collect(tick)
		tick += 1
		done = 2
		_since_skip = 0
		stats.extra += 1
	_since_skip += 1
	_release_held()
	_send_inputs()
	return done


func poll_events() -> Array:
	var out := _events
	_events = []
	return out


## Contract keys plus: "peer" ("waiting|ok|interrupted|lost|left|forfeit"), "delay", "resyncs", "jitter", "tick", "failed".
func status() -> Dictionary:
	var names := ["waiting", "ok", "interrupted", "lost", "left", "forfeit"]
	return {"ping": ping_ms, "rollback": _recent_rollback, "stalled": _stall_ticks > 5 or (running and not _peer_ready),
			"quality": quality, "desync": desynced or failed, "peer": names[peer_state], "delay": delay,
			"resyncs": stats.resyncs, "jitter": jitter_ms, "tick": tick, "failed": failed}


## Stops simulating. Net keeps calling linger() until the peer has every input it still needs.
func finish() -> void:
	if finished:
		return
	finished = true
	if running:
		var target := tick + FINISH_TAIL
		while _last[local_slot] < target:
			_store(local_slot, _last[local_slot] + 1, 0)
		_send_inputs()


func linger() -> bool:
	if not finished or not running:
		return false
	_send_inputs()
	for p in players:
		if p != local_slot and _acked[p] < _last[local_slot]:
			return true
	return false


# ---- Network side ----

func on_input_packet(from_slot: int, bytes: PackedByteArray) -> void:
	var d := Proto.decode_input(bytes)
	if d.is_empty() or d.mid != match_id or d.slot != from_slot or from_slot == local_slot or from_slot >= players:
		stats.bad_packets += 1
		return
	if not running:
		return
	if peer_state == Peer.WAITING or peer_state == Peer.INTERRUPTED:
		peer_state = Peer.OK
	_peer_ready = true
	if d.ack > _acked[from_slot] and d.ack <= _last[local_slot]:
		_acked[from_slot] = d.ack
	if d.tick > _remote_tick[from_slot]:
		_remote_tick[from_slot] = d.tick
		_remote_adv[from_slot] = lerpf(_remote_adv[from_slot], float(d.adv), 0.12)
		_local_adv[from_slot] = lerpf(_local_adv[from_slot], float(tick - d.tick), 0.12)
	var first: int = d.first
	var list: PackedInt32Array = d.inputs
	if first <= _last[from_slot] + 1:
		for i in list.size():
			var t := first + i
			# Never accept inputs further ahead than the ring can hold behind the oldest needed tick.
			if t == _last[from_slot] + 1 and t < tick + RING / 4:
				_store(from_slot, t, list[i])
				if t < tick and _used[from_slot][t % RING] != list[i] and (_dirty < 0 or t < _dirty):
					_dirty = t
	if d.cs_tick >= 0 and d.cs_tick % CHECK_EVERY == 0 and d.cs_tick > _checked_to:
		_remote_checks[d.cs_tick] = d.cs
		if _remote_checks.size() > 32:
			_remote_checks.erase(_remote_checks.keys()[0])


## Guest asks for the host's state. Only the host answers, and not too often.
func on_resync_request(req: int) -> void:
	var now: int = clock.call()
	if not is_host or not running or finished or now - _served_at < RESYNC_GAP_MS / 2 or _served >= MAX_RESYNCS * 2:
		return
	_correct()
	var t := mini(_confirmed() + 1, tick)
	var s := _state_at(t)
	if s.is_empty():
		return
	_served_at = now
	_served += 1
	send_reliable.call(Proto.encode_state(match_id, req, t, s))


func on_state_packet(bytes: PackedByteArray) -> void:
	if is_host or not running or finished or _resync_req == 0:
		return
	var reference: PackedInt64Array = _sim.S
	var d := Proto.decode_state(bytes, reference.size())
	if d.is_empty() or d.mid != match_id or d.req != _resync_req or d.state[C.H.TICK] != d.tick:
		stats.bad_packets += 1
		return
	var arena: Variant = _sim.get("arena")
	if not Proto.state_ok(d.state, reference, _loadouts(), arena if arena is Dictionary else {}, _rules):
		stats.bad_packets += 1
		return
	var t: int = d.tick
	if t > _last[local_slot] + 1 or t < tick - RING / 2 or t > tick + RING / 4:
		return
	_resync_req = 0
	stats.resyncs += 1
	for p in players:
		# The host had real inputs up to here, so any gap below it no longer matters.
		# Preserve the last button levels across the gap to predict held actions correctly.
		if _last[p] < t - 1 and reference.size() >= C.H.SIZE + players * C.F.SIZE:
			_store(p, t - 1, d.state[C.H.SIZE + p * C.F.SIZE + C.F.IN_PREV])
		_last[p] = maxi(_last[p], t - 1)
	var until := maxi(tick, t)
	_sim.load_state(d.state)
	# Discard speculative events from the replaced timeline. Rebuild the rest
	# just like a normal rollback, matching cues that were already presented.
	_held.clear()
	_held_done = maxi(_held_done, t - 1)
	_rewind_events(t)
	_checks.clear()
	_remote_checks.clear()
	_checked_to = t - 1
	_sent_check = t - 1
	_dirty = -1
	tick = t
	while tick < until:
		_simulate(tick)
		_collect(tick)
		tick += 1
	desynced = false


func set_peer_state(s: int) -> void:
	if peer_state == Peer.LEFT or peer_state == Peer.LOST or peer_state == Peer.FORFEIT:
		return
	if s == Peer.OK and not _peer_ready:
		s = Peer.WAITING
	peer_state = s


## True once both sides have loaded and the first tick has run.
func has_begun() -> bool:
	return _peer_ready and tick > 0


func confirmed_tick() -> int:
	return _confirmed()


## Checksum both sides computed at `t`, or -1.
func checksum_at(t: int) -> int:
	return _checks.get(t, -1)


# ---- Internals ----

func _loadouts() -> Array:
	var l: Variant = _sim.get("loadouts")
	return l if l is Array else []


func _confirmed() -> int:
	var c := 1 << 30
	for p in players:
		if p != local_slot:
			c = mini(c, _last[p])
	return c


func _store(p: int, t: int, bits: int) -> void:
	_inputs[p][t % RING] = bits & C.IN_MASK
	_last[p] = t


func _push_local(bits: int) -> void:
	bits &= C.IN_MASK
	var target := tick + delay
	# A shorter adaptive delay can leave this tick already scheduled. In that
	# case keep this frame's taps for the next genuinely new input.
	if _last[local_slot] >= target:
		return
	_carry = 0
	while _last[local_slot] < target:
		# The gap at the start of a match is empty. Later gaps come from a longer delay and repeat the input.
		_store(local_slot, _last[local_slot] + 1, bits if _last[local_slot] >= delay - 1 or tick > 0 else 0)


func _predict(p: int, t: int) -> int:
	if t <= _last[p]:
		return _inputs[p][t % RING]
	return _inputs[p][_last[p] % RING] if _last[p] >= 0 else 0


func _simulate(t: int) -> void:
	if t % CHECK_EVERY == 0:
		_checks[t] = int(_sim.checksum()) & 0xFFFFFFFF
		if _checks.size() > 24:
			_checks.erase(_checks.keys()[0])
	_states[t % _states.size()] = _sim.save_state()
	var step := PackedInt32Array()
	step.resize(players)
	for p in players:
		step[p] = _predict(p, t)
		_used[p][t % RING] = step[p]
	_sim.step(step)


func _state_at(t: int) -> PackedInt64Array:
	if t == tick:
		return _sim.save_state()
	if t < 0 or t > tick or tick - t >= _states.size():
		return PackedInt64Array()
	return _states[t % _states.size()]


func _correct() -> void:
	if _dirty < 0:
		return
	var from := _dirty
	_dirty = -1
	if from >= tick:
		return
	var depth := tick - from
	var s := _state_at(from)
	if s.is_empty():
		desynced = true
		return
	stats.rollbacks += 1
	stats.resim_ticks += depth
	stats.max_rollback = maxi(stats.max_rollback, depth)
	var now: int = clock.call()
	if depth >= _recent_rollback or now - _recent_at > 1000:
		_recent_rollback = depth
		_recent_at = now
	_sim.load_state(s)
	_rewind_events(from)
	for t in range(from, tick):
		_simulate(t)
		_collect(t)


func _rewind_events(from: int) -> void:
	for e: Array in _log:
		if e[0] >= from:
			e[2] = false


## Hands out the events of tick t. After a rollback, an event that was already shown (same type, fighter
## and first detail, within a few ticks) is matched to the earlier one instead of being shown again.
func _collect(t: int) -> void:
	_held.erase(t)
	for e: Array in _sim.events:
		# A repeated predicted input can start a phantom swing. Keep local
		# attack feedback immediate and confirm remote attack sounds first.
		if HELD_EVENTS.has(e[0]) or (e[1] != local_slot and e[0] in [C.Ev.SWING, C.Ev.SPECIAL]):
			if t > _held_done:
				if not _held.has(t):
					_held[t] = []
				_held[t].append(e.duplicate())
			continue
		if _claim(t, e):
			continue
		_events.append(e.duplicate())
		_log.append([t, e.duplicate(), true])
	while _log.size() > 0 and _log[0][0] < t - RING / 4:
		_log.pop_front()


## _log entries: [tick, event, claimed].
func _claim(t: int, e: Array) -> bool:
	var best := -1
	var best_d := EVENT_SLACK + 1
	for i in range(_log.size() - 1, -1, -1):
		var l: Array = _log[i]
		if l[2] or l[1][0] != e[0] or l[1][1] != e[1] or l[1][4] != e[4]:
			continue
		var d := absi(l[0] - t)
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return false
	_log[best][0] = t
	_log[best][2] = true
	return true


func _release_held() -> void:
	var safe := mini(_confirmed(), tick - 1)
	if _dirty >= 0:
		safe = mini(safe, _dirty - 1)
	while _held_done < safe:
		_held_done += 1
		if _held.has(_held_done):
			_events.append_array(_held[_held_done])
			_held.erase(_held_done)


func _exchange_checks() -> void:
	_release_held()
	# A checksum taken before tick t is final once every input below t is real and applied.
	var safe := mini(_confirmed() + 1, tick - 1)
	for t: int in _checks.keys():
		if t > safe or t <= _checked_to:
			continue
		_sent_check = maxi(_sent_check, t)
		if _remote_checks.has(t):
			_checked_to = maxi(_checked_to, t)
			stats.checks += 1
			if _remote_checks[t] != _checks[t]:
				if not desynced:
					stats.desyncs += 1
				desynced = true
			_remote_checks.erase(t)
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
			send_reliable.call({"t": "resync", "mid": match_id, "req": _resync_req})
	elif desynced and is_host and _served > 0 and _checked_to >= 0 and clock.call() - _served_at > 1500:
		desynced = false


## Positive = this side is ahead. Half the difference between both sides' views cancels the latency.
func _ahead() -> float:
	var most := -1000.0
	for p in players:
		if p != local_slot:
			most = maxf(most, (_local_adv[p] - _remote_adv[p]) * 0.5)
	return most


func _behind() -> float:
	return -_ahead()


func _should_wait() -> bool:
	if tick < 10:
		return false
	var ahead := _ahead()
	if (ahead >= 4.0 and _since_skip > 3) or (ahead >= 0.9 and _since_skip > 14):
		_since_skip = 0
		stats.skips += 1
		return true
	return false


func _wanted_delay() -> int:
	var one_way := (ping_ms * 0.5 + jitter_ms) * C.TICK_RATE / 1000.0
	if one_way <= 0.9:
		return 1 if ping_ms > 0 else DEFAULT_DELAY
	if one_way <= 4.0:
		return 2
	return 3 if one_way <= 6.0 else MAX_DELAY


## Moves one step at a time, and only after the connection has asked for it four seconds in a row.
func _adapt_delay(now: int) -> void:
	if not adaptive_delay or now - _delay_at < 1000:
		return
	_delay_at = now
	var want := _wanted_delay()
	if want == delay:
		_delay_votes = 0
		return
	_delay_votes += 1 if want > delay else -1
	if absi(_delay_votes) >= 4:
		delay = clampi(delay + signi(_delay_votes), MIN_DELAY, MAX_DELAY)
		_delay_votes = 0
		stats.delay_changes += 1


func _send_inputs() -> void:
	if not send_unreliable.is_valid():
		return
	for p in players:
		if p == local_slot:
			continue
		var first := _acked[p] + 1
		var count := clampi(_last[local_slot] - first + 1, 0, Proto.MAX_INPUTS_PER_PACKET)
		var list := PackedInt32Array()
		list.resize(count)
		for i in count:
			list[i] = _inputs[local_slot][(first + i) % RING]
		var cs := -1
		if _sent_check >= 0 and _checks.has(_sent_check):
			cs = _sent_check
		send_unreliable.call(Proto.encode_input(match_id, local_slot, maxi(tick, cs), roundi(_local_adv[p]), _last[p],
				cs, _checks.get(cs, 0), first, list))
