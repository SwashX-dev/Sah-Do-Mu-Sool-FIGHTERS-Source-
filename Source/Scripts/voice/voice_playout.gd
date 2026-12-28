extends RefCounted
## Per-speaker jitter buffer. Discard stale voice after a stall.
const Codec := preload("res://Scripts/voice/voice_codec.gd")
const WINDOW := 6
const START_MS := 32
const STALE_MS := WINDOW * Codec.FRAME_MS

var pending := {}
var teams := Vector2i.ZERO
var last_rx := -1
var speaking_until := 0
var player: AudioStreamPlayer
var _next := -1
var _due := 0
var _priming := true


func push(seq: int, data: PackedByteArray, now: int) -> bool:
	if seq < 0 or seq > 65535 or not Codec.valid(data) or pending.has(seq):
		return false
	var distance := (seq - _next + 32768) & 65535
	distance -= 32768
	if _next >= 0 and distance < 0:
		if not _priming or distance < -2 or now >= _due:
			return false
		for queued: int in pending:
			if ((queued - seq) & 65535) >= WINDOW:
				return false
		_next = seq
	if _next == -1 or distance >= WINDOW or now - last_rx > STALE_MS or now - _due > STALE_MS:
		pending.clear()
		_next = seq
		_due = now + START_MS
		_priming = true
	last_rx = now
	pending[seq] = data
	return true


func pull(now: int) -> PackedVector2Array:
	if pending.is_empty() or now < _due:
		return PackedVector2Array()
	if now - last_rx > STALE_MS:
		pending.clear()
		return PackedVector2Array()
	var bytes: PackedByteArray = pending.get(_next, PackedByteArray())
	pending.erase(_next)
	_next = (_next + 1) & 65535
	_due += Codec.FRAME_MS
	_priming = false
	if bytes.is_empty():
		# One missing packet gets one silent frame. The next block is independent.
		var silence := PackedVector2Array()
		silence.resize(Codec.SAMPLES)
		return silence
	speaking_until = now + 220
	return Codec.decode(bytes)


func mix(parent: Node, gain: float, now: int) -> void:
	if player == null:
		var stream := AudioStreamGenerator.new()
		stream.mix_rate = Codec.RATE
		stream.buffer_length = 0.10
		player = AudioStreamPlayer.new()
		player.stream = stream
		parent.add_child(player)
		player.play()
	player.volume_linear = gain
	var playback := player.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null:
		return
	for i in 3:
		var samples := pull(now)
		if samples.is_empty():
			break
		if playback.can_push_buffer(samples.size()):
			playback.push_buffer(samples)


func close() -> void:
	pending.clear()
	speaking_until = 0
	if player != null:
		player.volume_linear = 0.0
		player.stop()
		player.stream = null
		player.queue_free()
		player = null
