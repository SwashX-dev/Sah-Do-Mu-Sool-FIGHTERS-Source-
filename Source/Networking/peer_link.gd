extends RefCounted
## One WebRTC connection to one peer, with an unreliable channel for inputs, a second one for voice and
## a reliable one for everything else. Trickle ICE: candidates are handed out in small batches as they are found.

const Proto := preload("res://Networking/protocol.gd")

signal local_description(type: String, sdp: String)
signal local_candidates(list: Array)
signal opened()
signal closed(reason: String)
signal ctl_packet(bytes: PackedByteArray)
signal input_packet(bytes: PackedByteArray)
signal voice_packet(bytes: PackedByteArray)

const BATCH_MS := 150
const MAX_REMOTE_CANDIDATES := 40
const MAX_PACKETS_PER_POLL := 256
## Voice waits for nobody: it is dropped as soon as inputs, or older voice, are still queued.
const VOICE_BUFFER := 4096
const VOICE_YIELD := 1024
# Native SCTP can drain into the OS faster than it reports queued bytes.
# Bound bursts even on those links, allowing five simultaneous 60 Hz voices
# plus headroom for relay jitter. Input and control packets never share this budget.
const VOICE_FRAMES_PER_SECOND := 375.0
const VOICE_FRAME_BURST := 60.0
## A browser channel stores what arrives between two polls in a buffer of fixed size and drops the rest without a word,
## reliable or not. The engine's 64 KB hold less than one full snapshot. Kilobytes for [inputs and voice, control].
const PAGE_BUFFERS := [256, 2048]
const BUFFER_SETTING := "network/limits/webrtc/max_channel_in_buffer_kb"
## Browsers throw an error at 16 MB. Nobody plays on with this much unsent, so the link gives up and is replaced.
const PAGE_BACKLOG := 4 << 20
var _voice_budget := VOICE_FRAME_BURST
var _voice_updated := 0

var is_open := false
var last_rx_ms := 0
var created_ms := 0
var opened_after_ms := -1
var remote_set := false
var bytes_in := 0
var bytes_out := 0
## Test hook: keep only local candidates of this type ("srflx", "relay"). Empty = all.
var candidate_filter := ""
var _pc: WebRTCPeerConnection
var _ctl: WebRTCDataChannel
var _inp: WebRTCDataChannel
var _voice: WebRTCDataChannel
var _batch := []
var _batch_at := 0
var _early := []
var _remote_count := 0
var _dead := false
var _choked := false
var _web := OS.has_feature("web")


func open(ice_servers: Array, relay_only: bool, as_host: bool) -> bool:
	created_ms = Time.get_ticks_msec()
	last_rx_ms = created_ms
	if relay_only:
		candidate_filter = "relay"
	_pc = WebRTCPeerConnection.new()
	var setup := {"iceServers": ice_servers}
	if _web and relay_only:
		# The filter above keeps other addresses out of the signaling. This keeps the browser from using them at all.
		setup["iceTransportPolicy"] = "relay"
	if _pc.initialize(setup) != OK:
		return false
	_pc.session_description_created.connect(_on_description)
	_pc.ice_candidate_created.connect(_on_candidate)
	_page_buffer(PAGE_BUFFERS[0])
	_inp = _pc.create_data_channel("in", {"negotiated": true, "id": 1, "ordered": false, "maxRetransmits": 0})
	_page_buffer(PAGE_BUFFERS[1])
	_ctl = _pc.create_data_channel("ctl", {"negotiated": true, "id": 2, "ordered": true})
	_page_buffer(PAGE_BUFFERS[0])
	_voice = _pc.create_data_channel("voice", {"negotiated": true, "id": 3, "ordered": false, "maxRetransmits": 0})
	if _inp == null or _ctl == null or _voice == null:
		return false
	_voice.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
	_inp.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
	_ctl.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
	return _pc.create_offer() == OK if as_host else true


## Read by the engine when a channel is made.
func _page_buffer(kilobytes: int) -> void:
	if _web:
		ProjectSettings.set_setting(BUFFER_SETTING, kilobytes)


func set_remote(type: String, sdp: String) -> bool:
	if _pc == null or remote_set or _pc.set_remote_description(type, sdp) != OK:
		return false
	remote_set = true
	for c: Array in _early:
		_pc.add_ice_candidate(c[0], c[1], c[2])
	_early.clear()
	return true


func add_remote_candidate(media: String, index: int, line: String) -> void:
	if _pc == null or _remote_count >= MAX_REMOTE_CANDIDATES:
		return
	_remote_count += 1
	if remote_set:
		_pc.add_ice_candidate(media, index, line)
	else:
		_early.append([media, index, line])


func send_ctl(bytes: PackedByteArray) -> bool:
	if not is_open or _ctl.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return false
	if _web and (_choked or _ctl.get_buffered_amount() > PAGE_BACKLOG):
		_choked = true
		return false
	bytes_out += bytes.size()
	return _ctl.put_packet(bytes) == OK


func send_input(bytes: PackedByteArray) -> bool:
	if not is_open or _inp.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return false
	# A full queue means the path is congested. Newer packets repeat the same inputs anyway.
	if _inp.get_buffered_amount() > 16384:
		return false
	bytes_out += bytes.size()
	return _inp.put_packet(bytes) == OK


func send_voice(bytes: PackedByteArray) -> bool:
	if not is_open or _voice.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return false
	if _voice.get_buffered_amount() > VOICE_BUFFER or _inp.get_buffered_amount() > VOICE_YIELD:
		return false
	var now := Time.get_ticks_usec()
	_voice_budget = minf(VOICE_FRAME_BURST, _voice_budget + (now - _voice_updated) * VOICE_FRAMES_PER_SECOND / 1_000_000.0)
	_voice_updated = now
	if _voice_budget < 1.0 or _voice.put_packet(bytes) != OK:
		return false
	_voice_budget -= 1.0
	bytes_out += bytes.size()
	return true


func poll() -> void:
	if _pc == null or _dead:
		return
	_pc.poll()
	if _dead or _pc == null:
		return
	var now := Time.get_ticks_msec()
	if not _batch.is_empty() and now - _batch_at >= BATCH_MS:
		var out := _batch
		_batch = []
		local_candidates.emit(out)
	if not is_open and _ctl.get_ready_state() == WebRTCDataChannel.STATE_OPEN and _inp.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
		is_open = true
		opened_after_ms = now - created_ms
		last_rx_ms = now
		opened.emit()
	if is_open:
		_drain(_inp, input_packet, now)
		_drain(_ctl, ctl_packet, now)
		_drain(_voice, voice_packet, now)
	if _dead or _pc == null:
		return
	var st := _pc.get_connection_state()
	if st == WebRTCPeerConnection.STATE_FAILED or st == WebRTCPeerConnection.STATE_CLOSED:
		_die("failed" if st == WebRTCPeerConnection.STATE_FAILED else "closed")
	elif is_open and (_choked or _ctl.get_ready_state() == WebRTCDataChannel.STATE_CLOSED):
		_die("closed")


func close() -> void:
	_dead = true
	is_open = false
	if _pc != null:
		_pc.close()
		_pc = null


func is_dead() -> bool:
	return _dead


func _drain(ch: WebRTCDataChannel, sig: Signal, now: int) -> void:
	var n := 0
	while n < MAX_PACKETS_PER_POLL and not _dead and ch.get_available_packet_count() > 0:
		var p := ch.get_packet()
		n += 1
		last_rx_ms = now
		bytes_in += p.size()
		sig.emit(p)


func _die(why: String) -> void:
	close()
	closed.emit(why)


func _on_description(type: String, sdp: String) -> void:
	if _pc == null:
		return
	_pc.set_local_description(type, sdp)
	local_description.emit(type, sdp)


func _on_candidate(media: String, index: int, line: String) -> void:
	if candidate_filter != "" and line.find(" typ " + candidate_filter) < 0:
		return
	if _batch.is_empty():
		_batch_at = Time.get_ticks_msec()
	_batch.append([media, index, line])


## Lines from the other side, already decrypted. Returns only well-formed ones.
static func clean_candidates(raw: Variant) -> Array:
	var out := []
	if raw is Array:
		for c: Variant in raw:
			if c is Array and (c as Array).size() == 3 and c[0] is String and (c[0] as String).length() <= 32 and Proto.is_int(c[1], 0, 8) \
					and c[2] is String and (c[2] as String).length() <= Proto.CANDIDATE_MAX and (c[2] as String).find("candidate:") in [0, 2] \
					and (c[2] as String).find("\n") < 0 and out.size() < MAX_REMOTE_CANDIDATES:
				out.append([c[0], int(c[1]), (c[2] as String).trim_prefix("a=")]) # browsers want the bare form
	return out
