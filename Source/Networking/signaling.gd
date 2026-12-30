extends RefCounted
## Sends small sealed messages between the two players in a room before a direct connection exists.
## Uses every configured route at once and removes the duplicates. The self-hosted server, when set,
## goes first. Public brokers join in after a short head start.

const Box := preload("res://Networking/crypto_box.gd")
const Proto := preload("res://Networking/protocol.gd")
const Mqtt := preload("res://Networking/mqtt_client.gd")
const WsSignal := preload("res://Networking/ws_signal_client.gd")
const NetConfig := preload("res://Networking/net_config.gd")
const Browser := preload("res://Networking/browser.gd")

signal message(msg: Dictionary)
signal route_ready(count: int)

const TOPIC_ROOT := "sdmsf/1/"
const SERVER_HEAD_START_MS := 2500
const REMEMBER := 512
## Wide, because player clocks are often wrong. Binding every reply to a fresh nonce does the real work.
const MAX_CLOCK_SKEW_S := 86400

var turn: Array = []
## Addresses this page is not allowed to open, see Browser.can_dial().
var blocked := PackedStringArray()
## Message types that are let through. The global chat brings its own.
var schema: Dictionary = Proto.SIGNAL_SCHEMA
var _box: RefCounted
var _topic := ""
var _listen := PackedStringArray()
var _cfg := {}
var _routes: Array[RefCounted] = []
var _brokers_at := -1
var _seen := {}
var _seen_order: Array[String] = []
var _opened_at := 0


## Starts dialing. Nothing is sent or received until set_room() supplies the keys.
## `listen`: which directions to receive, "h" (to the host) and or "j" (to guests).
func open(cfg: Dictionary, listen: PackedStringArray) -> void:
	close()
	_cfg = cfg
	_listen = listen
	_opened_at = Time.get_ticks_msec()
	blocked.clear()
	var server := str(cfg.signaling_url)
	if server != "" and not Browser.can_dial(server):
		blocked.append(server)
		server = ""
	if server != "":
		var ws := WsSignal.new()
		ws.relay_offered.connect(func(t: Array) -> void: turn = NetConfig.clean_turn(t))
		_add(ws, server)
		_brokers_at = _opened_at + SERVER_HEAD_START_MS
	else:
		_open_brokers()


func set_room(room: Dictionary) -> void:
	_box = Box.from_secret(room.master, "room")
	_topic = TOPIC_ROOT + str(room.topic)
	for r in _routes:
		r.set_topics(_topics())


func close() -> void:
	for r in _routes:
		r.close()
	_routes.clear()
	_brokers_at = -1


func is_open() -> bool:
	return not _routes.is_empty()


## Nothing to connect to, now or later.
func is_hopeless() -> bool:
	return _routes.is_empty() and _brokers_at < 0


## See mqtt_client.gd.
func recheck() -> void:
	for r in _routes:
		r.recheck()


func ready_count() -> int:
	var n := 0
	for r in _routes:
		if r.ready:
			n += 1
	return n


func route_count() -> int:
	return _routes.size()


## [{"url","ready","ready_after_ms","error"}] for logs and the diagnostics screen.
func routes() -> Array:
	var out := []
	for r in _routes:
		out.append({"url": r.url, "ready": r.ready, "ready_after_ms": r.ready_after_ms, "error": r.last_error})
	return out


func poll() -> void:
	if _brokers_at >= 0 and Time.get_ticks_msec() >= _brokers_at:
		_open_brokers()
	for r in _routes.duplicate():
		r.poll()


func send(to: String, msg: Dictionary) -> int:
	var full := msg.duplicate()
	full["id"] = Box.random_hex(8)
	full["ts"] = int(Time.get_unix_time_from_system())
	_remember(full.id)
	var sealed: PackedByteArray = _box.seal_json(full, to)
	var sent := 0
	for r in _routes:
		if r.publish(_topic + "/" + to, sealed):
			sent += 1
	return sent


func _open_brokers() -> void:
	_brokers_at = -1
	for u: String in _cfg.mqtt_brokers:
		_add(Mqtt.new(), u)


func _add(route: RefCounted, url: String) -> void:
	route.received.connect(_on_received)
	route.became_ready.connect(func() -> void: route_ready.emit(ready_count()))
	_routes.append(route)
	route.open(url, _topics())


func _topics() -> PackedStringArray:
	var out := PackedStringArray()
	if _topic != "":
		for d in _listen:
			out.append(_topic + "/" + d)
	return out


func _on_received(topic: String, payload: PackedByteArray) -> void:
	if not topic.begins_with(_topic + "/"):
		return
	var to := topic.substr(_topic.length() + 1)
	if not _listen.has(to):
		return
	var raw: Dictionary = _box.open_json(payload, to)
	var id: Variant = raw.get("id")
	if not Proto.is_hex(id, 16) or _seen.has(id):
		return
	if not Proto.is_int(raw.get("ts"), 0, 1 << 40) or absi(int(raw.ts) - int(Time.get_unix_time_from_system())) > MAX_CLOCK_SKEW_S:
		return
	_remember(id)
	var msg := Proto.validate(raw, schema)
	if not msg.is_empty():
		message.emit(msg)


func _remember(id: String) -> void:
	_seen[id] = true
	_seen_order.append(id)
	if _seen_order.size() > REMEMBER:
		_seen.erase(_seen_order.pop_front())
