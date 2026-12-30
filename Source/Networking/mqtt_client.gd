extends RefCounted
## The part of MQTT 3.1.1 that signaling needs, over a secure WebSocket: CONNECT, SUBSCRIBE, PUBLISH
## at QoS 0, PING. Reconnects by itself with growing pauses. Same interface as ws_signal_client.gd.

signal received(topic: String, payload: PackedByteArray)
signal became_ready()

const KEEPALIVE_S := 50
const CONNECT_TIMEOUT_MS := 15000
const ANSWER_MS := 4000
const REDIAL_MS := 250
const MAX_BUFFER := 131072
const MAX_PAYLOAD := 16384
const BURST := 24.0
const PER_SECOND := 8.0

var url := ""
var ready := false
var ready_after_ms := -1
var last_error := ""
var _topics := PackedStringArray()
var _ws: WebSocketPeer
var _buf := PackedByteArray()
var _connect_sent := false
var _accepted := false
var _started := 0
var _attempt_at := 0
var _next_try := 0
var _fails := 0
var _last_tx := 0
var _last_rx := 0
var _check_at := 0 ## a ping from recheck() that has no answer yet
var _tokens := BURST
var _token_at := 0
var _stopped := true


func open(p_url: String, topics: PackedStringArray) -> void:
	url = p_url
	_topics = topics
	_stopped = false
	_started = Time.get_ticks_msec()
	_token_at = _started
	_dial()


## Topics may arrive after the connection was started, so dialing and key derivation can overlap.
func set_topics(topics: PackedStringArray) -> void:
	_topics = topics
	if _accepted and not ready:
		_subscribe()


func close() -> void:
	_stopped = true
	ready = false
	if _ws != null:
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_ws.send(PackedByteArray([0xE0, 0x00]))
		_ws.close()
		_ws = null


## Something about the network changed. A closed route is dialed now instead of at the end of its pause. An open one
## has to answer a ping: after a change of network a dead socket can look open for more than a minute.
func recheck() -> void:
	if _stopped:
		return
	var now := Time.get_ticks_msec()
	if _ws == null:
		_next_try = mini(_next_try, now + REDIAL_MS)
	elif ready and _check_at == 0:
		_check_at = now
		_send(0xC0, PackedByteArray())


func publish(topic: String, payload: PackedByteArray) -> bool:
	if not ready or payload.size() > MAX_PAYLOAD:
		return false
	var now := Time.get_ticks_msec()
	_tokens = minf(BURST, _tokens + (now - _token_at) * PER_SECOND / 1000.0)
	_token_at = now
	if _tokens < 1.0:
		return false
	_tokens -= 1.0
	var body := _string(topic)
	body.append_array(payload)
	return _send(0x30, body)


func poll() -> void:
	if _stopped:
		return
	var now := Time.get_ticks_msec()
	if _ws == null:
		if now >= _next_try:
			_dial()
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not _connect_sent:
			_connect_sent = true
			if not OS.has_feature("web"):
				_ws.set_no_delay(true)
			var body := _string("MQTT")
			body.append_array(PackedByteArray([4, 2, 0, KEEPALIVE_S]))
			body.append_array(_string("sf" + Crypto.new().generate_random_bytes(10).hex_encode()))
			_send(0x10, body)
		while _ws != null and _ws.get_available_packet_count() > 0:
			_buf.append_array(_ws.get_packet())
			_last_rx = now
			_check_at = 0
			if _buf.size() > MAX_BUFFER:
				_drop("oversized data")
				return
		_parse()
		if _ws == null:
			return
		if ready and now - _last_tx > KEEPALIVE_S * 500:
			_send(0xC0, PackedByteArray())
		if ready and now - _last_rx > KEEPALIVE_S * 1500:
			_drop("silent")
		elif _check_at > 0 and now - _check_at > ANSWER_MS:
			_drop("silent")
			_next_try = now
		if _ws == null:
			return
	elif st == WebSocketPeer.STATE_CLOSED:
		_drop("closed %d" % _ws.get_close_code())
		return
	if not ready and not (_accepted and _topics.is_empty()) and _ws != null and now - _attempt_at > CONNECT_TIMEOUT_MS:
		_drop("timeout")


func _dial() -> void:
	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray(["mqtt"])
	_ws.inbound_buffer_size = MAX_BUFFER
	_ws.max_queued_packets = 256
	_buf.clear()
	_connect_sent = false
	_accepted = false
	_check_at = 0
	_attempt_at = Time.get_ticks_msec()
	_last_rx = _attempt_at
	if _ws.connect_to_url(url) != OK:
		_drop("cannot connect")


func _drop(why: String) -> void:
	last_error = why
	ready = false
	if _ws != null:
		_ws.close()
		_ws = null
	_fails += 1
	_next_try = Time.get_ticks_msec() + mini(20000, 1000 << mini(_fails, 5)) + randi() % 700


func _parse() -> void:
	while _buf.size() >= 2:
		var length := 0
		var i := 1
		var done := false
		while i < 5 and i < _buf.size():
			length |= (_buf[i] & 0x7F) << (7 * (i - 1))
			i += 1
			if _buf[i - 1] < 0x80:
				done = true
				break
		if not done:
			if i >= 5:
				_drop("bad length")
			return
		if length > MAX_BUFFER:
			_drop("oversized packet")
			return
		if _buf.size() < i + length:
			return
		var head := _buf[0]
		var body := _buf.slice(i, i + length)
		_buf = _buf.slice(i + length)
		_packet(head, body)
		if _ws == null:
			return


func _packet(head: int, body: PackedByteArray) -> void:
	match head >> 4:
		2:
			if body.size() < 2 or body[1] != 0:
				_drop("refused")
				return
			_accepted = true
			if not _topics.is_empty():
				_subscribe()
		9:
			if body.size() < 3 or body[2] == 0x80:
				_drop("subscribe refused")
				return
			ready = true
			_fails = 0
			if ready_after_ms < 0:
				ready_after_ms = Time.get_ticks_msec() - _started
			became_ready.emit()
		3:
			if body.size() < 2 or (head & 0x06) != 0:
				return
			var n := (body[0] << 8) | body[1]
			if n > 200 or body.size() < 2 + n or body.size() - 2 - n > MAX_PAYLOAD:
				return
			received.emit(body.slice(2, 2 + n).get_string_from_ascii(), body.slice(2 + n))


func _subscribe() -> void:
	var sub := PackedByteArray([0, 1])
	for t in _topics:
		sub.append_array(_string(t))
		sub.append(0)
	_send(0x82, sub)


func _send(head: int, body: PackedByteArray) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var out := PackedByteArray([head])
	var n := body.size()
	while true:
		var b := n & 0x7F
		n >>= 7
		out.append(b | (0x80 if n > 0 else 0))
		if n == 0:
			break
	out.append_array(body)
	_last_tx = Time.get_ticks_msec()
	return _ws.send(out) == OK


static func _string(s: String) -> PackedByteArray:
	var b := s.to_utf8_buffer()
	var out := PackedByteArray([b.size() >> 8, b.size() & 255])
	out.append_array(b)
	return out
