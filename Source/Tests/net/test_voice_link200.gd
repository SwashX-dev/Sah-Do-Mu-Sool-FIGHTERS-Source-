extends SceneTree
## Two real WebRTC connections inside this process, without signaling or any server: does voice arrive on its own
## channel, does a flood of it leave the inputs alone, and do the three channels stay apart?
## Run through the isolated test runner.

const PeerLink := preload("res://Networking/peer_link.gd")
const Proto := preload("res://Networking/protocol.gd")
var fails := 0
var aud := "cd".repeat(8)
var got := {"input": [], "ctl": [], "voice": []}


func check(ok: bool, what: String) -> bool:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
	return ok


func until(links: Array, condition: Callable, seconds: float = 15.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		for link: RefCounted in links:
			link.poll()
		if condition.call():
			return true
		await process_frame
	return false


func open_pair() -> Array:
	var a := PeerLink.new()
	var b := PeerLink.new()
	var links := [a, b]
	a.local_description.connect(func(type: String, sdp: String) -> void: b.set_remote(type, sdp))
	b.local_description.connect(func(type: String, sdp: String) -> void: a.set_remote(type, sdp))
	a.local_candidates.connect(func(list: Array) -> void: for c: Array in list: b.add_remote_candidate(c[0], c[1], c[2]))
	b.local_candidates.connect(func(list: Array) -> void: for c: Array in list: a.add_remote_candidate(c[0], c[1], c[2]))
	b.input_packet.connect(func(p: PackedByteArray) -> void: got.input.append(p))
	b.ctl_packet.connect(func(p: PackedByteArray) -> void: got.ctl.append(p))
	b.voice_packet.connect(func(p: PackedByteArray) -> void: got.voice.append(p))
	if not check(b.open([], false, false) and a.open([], false, true), "both ends open"):
		close_pair(links)
		return []
	if await until(links, func() -> bool: return a.is_open and b.is_open and a._voice.get_ready_state() == WebRTCDataChannel.STATE_OPEN \
			and b._voice.get_ready_state() == WebRTCDataChannel.STATE_OPEN):
		return links
	for link: PeerLink in links:
		print("INFO handshake timeout: remote=%s candidates=%d open=%s dead=%s" % [
			link.remote_set, link._remote_count, link.is_open, link.is_dead()])
	close_pair(links)
	return []


func _initialize() -> void:
	await process_frame
	var links := await open_pair()
	# Allow one new ICE negotiation on fresh sockets after a connection timeout.
	# Never retry initialization errors, packet loss, queue or channel failures.
	if links.is_empty() and fails == 0:
		await process_frame
		links = await open_pair()
	if check(links.size() == 2, "connected with all three channels"):
		var a: PeerLink = links[0]
		var b: PeerLink = links[1]
		var frame := PackedByteArray()
		frame.resize(168)
		check(a.send_voice(Proto.encode_voice(frame, 1, false, aud)) and a.send_input(PackedByteArray([2, 0, 0, 0, 1])) and a.send_ctl(PackedByteArray([123, 125])), "one packet on each channel")
		await until(links, func() -> bool: return got.voice.size() == 1 and got.input.size() == 1 and got.ctl.size() == 1, 5.0)
		check(got.voice.size() == 1 and Proto.decode_voice(got.voice[0], false).get("bytes") == frame and got.input.size() == 1 and got.ctl.size() == 1, "each arrives on its own channel")
		var full := PackedByteArray()
		full.resize(Proto.VOICE_MAX)
		check(a.send_voice(Proto.encode_voice(full, 2, true, aud, "ab".repeat(8))), "largest frame sent")
		check(await until(links, func() -> bool: return got.voice.size() == 2, 5.0) and got.voice[1].size() == Proto.VOICE_MAX + Proto.VOICE_FROM_HEADER, "largest frame arrives whole")
		# Far more voice than allowed, together with a normal stream of inputs.
		got.input.clear()
		var n := {"inputs": 0, "spoken": 0, "held": 0} # lambdas copy plain numbers
		var began := Time.get_ticks_msec()
		await until(links, func() -> bool:
			for i in 40:
				n["spoken" if a.send_voice(Proto.encode_voice(full, i, false, aud)) else "held"] += 1
			while n.inputs < (Time.get_ticks_msec() - began) * 60 / 1000: # catches up after a slow frame
				if not a.send_input(PackedByteArray([1, n.inputs & 255])):
					break
				n.inputs += 1
			return Time.get_ticks_msec() - began > 3000, 6.0)
		await until(links, func() -> bool: return got.input.size() >= n.inputs, 2.0)
		print("INFO voice sent %d, held back %d, inputs %d of %d" % [n.spoken, n.held, got.input.size(), n.inputs])
		check(n.spoken > 0 and n.inputs >= 100 and got.input.size() >= n.inputs * 95 / 100, "inputs get through a voice flood (%d of %d)" % [got.input.size(), n.inputs])
		check(a._voice.get_buffered_amount() <= PeerLink.VOICE_BUFFER + Proto.VOICE_MAX + Proto.VOICE_HEADER, "voice never piles up")
		# More at once than the line can take: voice has to give way, and an input sent right after still arrives.
		got.input.clear()
		n = {"spoken": 0, "held": 0}
		for i in 6000:
			n["spoken" if a.send_voice(Proto.encode_voice(full, i, false, aud)) else "held"] += 1
		var queued: int = a._voice.get_buffered_amount()
		check(a.send_input(PackedByteArray([1, 200])), "an input is accepted behind a burst of voice")
		check(await until(links, func() -> bool: return got.input.size() == 1, 5.0), "and arrives")
		print("INFO burst: sent %d, held back %d, %d bytes queued" % [n.spoken, n.held, queued])
		check(n.held > 0 and queued <= PeerLink.VOICE_BUFFER + Proto.VOICE_MAX + Proto.VOICE_HEADER, "voice is held back once the line is full")
		check(not a.is_dead() and not b.is_dead(), "the connection survives")
		close_pair(links)
		check(not a.send_voice(PackedByteArray([1])), "a closed connection sends nothing")
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func close_pair(links: Array) -> void:
	for link: PeerLink in links:
		link.close()
	for link: RefCounted in links: # the two hold each other through these
		for sig: Signal in [link.local_description, link.local_candidates, link.input_packet, link.ctl_packet, link.voice_packet]:
			for made: Dictionary in sig.get_connections():
				sig.disconnect(made.callable)
