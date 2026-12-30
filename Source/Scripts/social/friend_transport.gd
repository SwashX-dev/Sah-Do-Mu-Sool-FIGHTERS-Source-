extends RefCounted
## One addressed subscription per route. MQTT publishes directly. The optional
## private relay restricts publication to subscribers of the same room, so it
## needs a short-lived send connection on the opposite, unsubscribed direction.
const Mqtt := preload("res://Networking/mqtt_client.gd")
const Ws := preload("res://Networking/ws_signal_client.gd")
const Browser := preload("res://Networking/browser.gd")
const Wire := preload("res://Scripts/social/friend_wire.gd")
const MAX_QUEUE := 128
const MAX_PAYLOAD := 4096

signal received(id: String, pub: String, msg: Dictionary)

var _routes: Array[RefCounted] = []
var _relay := ""
var _writers := {}
var _id := ""
var _key: CryptoKey
var _queue := []
var _seen := {}
var _packets := {}
var _job := -1
var _result := {}
var _next_send := 0
var _budget := 48.0
var _last := 0


func open(config: Dictionary, key: CryptoKey) -> void:
	_key = CryptoKey.new()
	_key.load_from_string(key.save_to_string())
	_id = Wire.fingerprint(key.save_to_string(true))
	_relay = config.get("signaling_url", "")
	if not Browser.can_dial(_relay):
		_relay = ""
	if _relay != "":
		_subscribe(Ws.new(), _relay)
	for url: String in config.get("mqtt_brokers", []):
		_subscribe(Mqtt.new(), url)


static func _topic(id: String) -> String:
	return "sdmsf/1/" + (Wire.DOMAIN + "address/" + id).sha256_text().left(32)


func _subscribe(route: RefCounted, url: String) -> void:
	_routes.append(route)
	route.received.connect(_receive)
	route.open(url, PackedStringArray([_topic(_id) + "/h"]))


func close() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
	for r in _routes:
		r.close()
	for w: Dictionary in _writers.values():
		w.route.close()
	_writers.clear()
	_routes.clear()
	_queue.clear()
	_key = null


func online() -> bool:
	for r in _routes:
		if r.ready:
			return true
	return false


func discard(id: String) -> void:
	for task: Dictionary in _queue.duplicate():
		if task.get("id") == id:
			_queue.erase(task)
	if _writers.has(id):
		_writers[id].route.close()
		_writers.erase(id)
	if _result.get("id") == id:
		_result.discard = true


func send(id: String, pub: String, msg: Dictionary) -> bool:
	if not online() or _queue.size() >= MAX_QUEUE:
		return false
	if msg.t == "presence":
		for task: Dictionary in _queue:
			if task.get("id") == id and task.msg.t == msg.t:
				task.msg = msg
				return true
	var next := {"id":id, "pub":pub, "msg":msg}
	if msg.t in ["answer", "check", "invite", "end", "offline", "decline"]:
		_queue.push_front(next)
	else:
		_queue.append(next)
	return true


func _receive(topic: String, bytes: PackedByteArray) -> void:
	if topic != _topic(_id) + "/h" or bytes.size() > MAX_PAYLOAD or bytes.is_empty() or _queue.size() >= MAX_QUEUE:
		return
	var tag := bytes.slice(-32).hex_encode()
	if _packets.has(tag):
		return
	var now := Time.get_ticks_msec()
	_budget = minf(48.0, _budget + (now - _last) * 0.016)
	_last = now
	if _budget < 1.0:
		return
	_budget -= 1.0
	_remember(_packets, tag)
	_queue.append({"bytes":bytes})


static func _remember(table: Dictionary, id: String) -> void:
	if table.size() >= 2048:
		table.erase(table.keys()[0])
	table[id] = true


func _publish(id: String, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var topic := _topic(id) + "/h"
	for r in _routes:
		if r is Mqtt:
			r.publish(topic, bytes)
	if _relay == "":
		return
	if not _writers.has(id):
		if _writers.size() >= 6:
			var old: String = _writers.keys().front()
			_writers[old].route.close()
			_writers.erase(old)
		var route := Ws.new()
		route.open(_relay, PackedStringArray([_topic(id) + "/j"]))
		_writers[id] = {"route":route, "packets":[], "last":0}
	var w: Dictionary = _writers[id]
	w.last = Time.get_ticks_msec()
	if w.packets.size() < 12:
		w.packets.append(bytes)


# No scene or other mutable game state is accessed on the worker. In particular,
# it owns an independent CryptoKey and handles only one job at a time.
static func _work(key: CryptoKey, local: String, task: Dictionary, result: Array) -> void:
	if task.has("id"):
		result.append(Wire.pack(key, task.id, task.pub, task.msg))
	else:
		result.append(Wire.unpack(key, local, task.bytes))


func poll() -> void:
	for route in _routes:
		route.poll()
	var now := Time.get_ticks_msec()
	for id: String in _writers.keys():
		var w: Dictionary = _writers[id]
		w.route.poll()
		while w.route.ready and not w.packets.is_empty():
			w.route.publish(_topic(id) + "/h", w.packets.pop_front())
		if now - w.last > (5000 if w.packets.is_empty() else 12000):
			w.route.close()
			_writers.erase(id)
	if _job >= 0:
		if not WorkerThreadPool.is_task_completed(_job):
			return
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		if not _result.data.is_empty() and not _result.has("discard"):
			if _result.has("id"):
				_publish(_result.id, _result.data[0])
			else:
				var opened: Dictionary = _result.data[0]
				if not opened.is_empty() and not _seen.has(opened.mid):
					_remember(_seen, opened.mid)
					received.emit(opened.src, opened.pub, opened.msg)
		_result = {}
	if _queue.is_empty() or _key == null:
		return
	var i := 0
	if now < _next_send:
		while i < _queue.size() and _queue[i].has("id"):
			i += 1
	if i >= _queue.size():
		return
	var task: Dictionary = _queue.pop_at(i)
	_result = {"data":[]}
	if task.has("id"):
		_result.id = task.id
		_next_send = now + 130
	_job = WorkerThreadPool.add_task(_work.bind(_key, _id, task, _result.data))
