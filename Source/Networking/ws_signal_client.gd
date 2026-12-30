extends RefCounted
## Client for the optional self-hosted server in "Multiplayer Server/". Same interface as mqtt_client.gd.
## The server only ever sees the derived topic and sealed payloads, exactly like a public broker.

signal received(topic: String, payload: PackedByteArray)
signal became_ready()
signal relay_offered(turn: Array)

const CONNECT_TIMEOUT_MS := 10000
const MAX_PAYLOAD := 16384
const PING_MS := 20000
const ANSWER_MS := 4000
const REDIAL_MS := 250

var url := ""
var ready := false
var ready_after_ms := -1
var last_error := ""
var _topics := PackedStringArray()
var _ws: WebSocketPeer
var _joined := false
var _started := 0
var _attempt_at := 0
var _next_try := 0
var _fails := 0
var _last_tx := 0
var _check_at := 0 ## a ping from recheck() that has no answer yet
var _stopped := true


func open(p_url: String, topics: PackedStringArray) -> void:
	url = p_url
	_topics = topics
	_stopped = false
	_started = Time.get_ticks_msec()
	_dial()


func set_topics(topics: PackedStringArray) -> void:
	_topics = topics


func close() -> void:
	_stopped = true
	ready = false
	if _ws != null:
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
		_send({"op": "ping"})


func publish(topic: String, payload: PackedByteArray) -> bool:
	if not ready or payload.size() > MAX_PAYLOAD:
		return false
	return _send({"op": "pub", "topic": topic, "d": Marshalls.raw_to_base64(payload)})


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
		if not _joined and not _topics.is_empty():
			_joined = true
			if not OS.has_feature("web"):
				_ws.set_no_delay(true)
			_send({"op": "sub", "topics": Array(_topics)})
		while _ws != null and _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet()
			_check_at = 0
			if pkt.size() <= MAX_PAYLOAD * 2:
				_message(pkt.get_string_from_utf8())
		if ready and now - _last_tx > PING_MS:
			_send({"op": "ping"})
		if _check_at > 0 and now - _check_at > ANSWER_MS:
			_drop("silent")
			_next_try = now
			return
	elif st == WebSocketPeer.STATE_CLOSED:
		_drop("closed %d" % _ws.get_close_code())
		return
	if not ready and not (st == WebSocketPeer.STATE_OPEN and _topics.is_empty()) and _ws != null and now - _attempt_at > CONNECT_TIMEOUT_MS:
		_drop("timeout")


func _dial() -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 131072
	_joined = false
	_check_at = 0
	_attempt_at = Time.get_ticks_msec()
	if _ws.connect_to_url(url) != OK:
		_drop("cannot connect")


func _drop(why: String) -> void:
	last_error = why
	ready = false
	if _ws != null:
		_ws.close()
		_ws = null
	_fails += 1
	_next_try = Time.get_ticks_msec() + mini(20000, 500 << mini(_fails, 6)) + randi() % 500


func _message(text: String) -> void:
	var j := JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return
	var d: Dictionary = j.data
	match d.get("op"):
		"ok":
			ready = true
			_fails = 0
			if ready_after_ms < 0:
				ready_after_ms = Time.get_ticks_msec() - _started
			if d.get("turn") is Array:
				relay_offered.emit(d.turn)
			became_ready.emit()
		"msg":
			if d.get("topic") is String and d.get("d") is String:
				received.emit(d.topic, Marshalls.base64_to_raw(d.d))
		"err":
			last_error = str(d.get("why", "")).left(40)


func _send(d: Dictionary) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	_last_tx = Time.get_ticks_msec()
	return _ws.send_text(JSON.stringify(d)) == OK
