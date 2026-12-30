extends RefCounted
## One slow key operation that does not hold up the game. Ask is_alive() once per frame, then call wait_to_finish(),
## like a Thread. Native builds use a worker thread. The web build has no threads: there the browser's own WebCrypto
## does the work. Without that (a page that is neither https nor localhost) the room key is worked out in small steps,
## while a new RSA key blocks the page for some seconds. The results are the same kind of keys everywhere.

const Box := preload("res://Networking/crypto_box.gd")
const Browser := preload("res://Networking/browser.gd")
const STEP_USEC := 6000
const STEP_ROUNDS := 200

var _task := -1
var _made: Array = [] ## filled by the worker thread
var _callback: JavaScriptObject
var _then: Callable ## turns the page's answer into the result, null when it is unusable
var _instead: Callable ## the engine's own way
var _password := PackedByteArray()
var _steps: Array = []
var _left := 0
var _result: Variant
var _done := false


## Result: CryptoKey, null on failure.
static func rsa() -> RefCounted:
	var work := _new()
	work._instead = func() -> CryptoKey: return Crypto.new().generate_rsa(Box.RSA_BITS)
	if Browser.has_crypto():
		work._then = read_key
		work._callback = JavaScriptBridge.create_callback(work._answered)
		Browser.page().rsa(Box.RSA_BITS, work._callback)
	else:
		work._engine()
	return work


## Result: {"master", "topic"} for a room code.
static func room(code: String) -> RefCounted:
	var work := _new()
	work._instead = func() -> Dictionary: return Box.derive_room(code)
	if Browser.has_crypto():
		work._then = read_master
		work._callback = JavaScriptBridge.create_callback(work._answered)
		Browser.page().pbkdf2(code, Box.SALT, Box.PBKDF2_ITERATIONS, work._callback)
	elif has_threads():
		work._engine()
	else:
		work.in_steps(code)
	return work


## Already finished, without a result.
static func nothing() -> RefCounted:
	var work := _new()
	work._done = true
	return work


static func has_threads() -> bool:
	return OS.has_feature("threads")


static func _new() -> RefCounted:
	return (load("res://Networking/key_work.gd") as GDScript).new()


func is_alive() -> bool:
	if _done:
		return false
	if _task >= 0:
		return not WorkerThreadPool.is_task_completed(_task)
	if _left > 0:
		var until := Time.get_ticks_usec() + STEP_USEC
		while _left > 0 and Time.get_ticks_usec() < until:
			var n := mini(_left, STEP_ROUNDS)
			Box.pbkdf2_step(_password, _steps, n)
			_left -= n
		if _left == 0:
			_finish(Box.room_keys(Box.pbkdf2_result(_steps)))
	return not _done


## Waits for a worker thread. Work in the page cannot be waited for: null when it is not finished.
func wait_to_finish() -> Variant:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_finish(_made[0])
	return _result


## Room keys on the only thread there is, a few milliseconds per frame.
func in_steps(code: String) -> void:
	_password = code.to_utf8_buffer()
	_steps = Box.pbkdf2_start(_password, Box.SALT.to_utf8_buffer())
	_left = Box.PBKDF2_ITERATIONS - 1


func _engine() -> void:
	if has_threads():
		var made := _made
		var work := _instead
		_task = WorkerThreadPool.add_task(func() -> void: made.append(work.call()), false, "room keys")
	else:
		_finish(_instead.call())


func _answered(args: Array) -> void:
	var made: Variant = _then.call(str(args[0]) if not args.is_empty() else "")
	if made == null:
		_engine()
	else:
		_finish(made)


func _finish(value: Variant) -> void:
	_result = value
	_done = true
	_callback = null


static func read_key(pem: String) -> Variant:
	var key := CryptoKey.new()
	if not pem.begins_with("-----BEGIN PRIVATE KEY-----") or key.load_from_string(pem) != OK or key.is_public_only():
		return null
	return key


static func read_master(base64: String) -> Variant:
	var master := Marshalls.base64_to_raw(base64) if base64.length() == 44 else PackedByteArray()
	return Box.room_keys(master) if master.size() == 32 else null
