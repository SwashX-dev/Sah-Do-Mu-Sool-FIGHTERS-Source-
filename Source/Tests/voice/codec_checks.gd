extends RefCounted
## Synthetic audio only. Run with --headless --audio-driver Dummy.
const Codec := preload("res://Scripts/voice/voice_codec.gd")
const Queue := preload("res://Scripts/voice/voice_playout.gd")
const Microphone := preload("res://Scripts/voice/voice_input.gd")

var checks := 0
var failed := 0


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failed += 1
		printerr("FAIL ", label)


func run(tree: SceneTree) -> bool:
	check(not Microphone.available() and Microphone.devices().is_empty(), "headless never queries a microphone")
	var data := PackedByteArray()
	for rate: int in [16000, 44100, 48000, 96000]:
		var frames := PackedVector2Array()
		for i in roundi(rate * 0.02):
			frames.append(Vector2.ONE * sin(TAU * 550.0 * i / rate) * 0.5)
		var pcm := Codec.downmix(frames, 1.0)
		data = Codec.encode(pcm)
		var decoded := Codec.decode(data)
		check(pcm.size() == 320 and data.size() == 164 and decoded.size() == 320, "exact frame size at %d" % rate)
		check(absf(Codec.level_db(pcm) + 9.03) < 0.2, "level at %d" % rate)
		var error := 0.0
		for i in pcm.size():
			error += pow(pcm[i] - decoded[i].x, 2)
		check(sqrt(error / pcm.size()) < 0.018, "low distortion at %d" % rate)
		check(Codec.level_db(Codec.downmix(frames, 0.0)) < -90.0, "zero gain")
	var corrupt := data.duplicate()
	for i in [0, 1, 163]:
		corrupt[i] = 255
		check(Codec.decode(corrupt).is_empty(), "malformed byte %d" % i)
		corrupt = data.duplicate()
	check(Codec.decode(data.slice(1)).is_empty() and Codec.decode(data + data).is_empty(), "reject truncation and trailing data")
	check(Codec.encode(PackedFloat32Array()).is_empty(), "reject wrong PCM length")
	var q := Queue.new()
	var quiet := PackedFloat32Array()
	quiet.resize(320)
	var zeros := Codec.encode(quiet)
	check(not q.push(-1, data, 0) and not q.push(65536, data, 0), "sequence bounds")
	check(q.push(65535, data, 0) and q.push(65534, zeros, 1) and q.push(0, data, 2), "reorder and wrap")
	check(not q.push(65535, data, 3) and q.pull(20).is_empty(), "no duplicates, jitter prefill")
	check(q.pull(32)[10] == Vector2.ZERO and absf(q.pull(52)[10].x) > 0.15, "played in order")
	check(not q.push(65535, data, 54) and q.pull(72).size() == 320, "late packet dropped")
	check(q.push(2, data, 75) and q.pull(92)[10] == Vector2.ZERO and q.pull(112).size() == 320, "one lost frame concealed")
	for i in range(3, 1000):
		q.push(i, data, 116)
	check(q.pending.size() <= Queue.WINDOW and q.pull(500).is_empty() and q.pending.is_empty(), "bound queue and expire stale speech")
	check(q.push(1000, data, 600), "recover after stall")
	q.mix(tree.root, 0.6, 640)
	check(q.player != null and q.pending.is_empty() and is_equal_approx(q.player.volume_linear, 0.6), "synthetic stream playback")
	await tree.create_timer(0.05).timeout
	q.close()
	check(q.player == null, "free audio immediately")
	# Let the Dummy audio thread relinquish its playback reference.
	await tree.create_timer(0.15).timeout
	print("VOICE CODEC ", checks, " checks, ", failed, " failed")
	return failed == 0 and checks == 32
