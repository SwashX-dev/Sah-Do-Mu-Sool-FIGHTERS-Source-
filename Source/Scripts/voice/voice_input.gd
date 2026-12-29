extends RefCounted
## No device lookup or capture on construction. Only a test, a held talk button,
## or explicit open-mic consent may start this muted, capture-only bus.
const Codec := preload("res://Scripts/voice/voice_codec.gd")
const DEFAULT := "Default"

var _player: AudioStreamPlayer
var _tap: AudioEffectCapture
var _name: StringName
var _frames := 0
var _device := DEFAULT


static func available() -> bool:
	return DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy" and bool(ProjectSettings.get_setting("audio/driver/enable_input", false))


static func devices() -> PackedStringArray:
	return AudioServer.get_input_device_list() if available() else PackedStringArray()


static func permission_hint() -> String:
	if OS.has_feature("android"):
		return "Allow microphone access for FIGHTERS in Android app permissions, then try again."
	if OS.get_name() == "macOS":
		return "Allow microphone access in System Settings > Privacy & Security > Microphone, then reopen the game."
	return "Allow desktop apps to use the microphone in Windows Settings > Privacy & security > Microphone."


func start(parent: Node, device: String) -> String:
	stop()
	if not available():
		return "Microphone input is unavailable in this build."
	if OS.has_feature("android") and not OS.request_permission("RECORD_AUDIO"):
		return permission_hint()
	if device not in devices():
		return "Select an available microphone. " + permission_hint()
	_device = device
	AudioServer.input_device = device
	if AudioServer.input_device != device:
		return "The selected microphone is unavailable. Choose a different input."
	var bus := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus, "RoomMic%d" % get_instance_id())
	_name = AudioServer.get_bus_name(bus)
	AudioServer.set_bus_mute(bus, true)
	_tap = AudioEffectCapture.new()
	_tap.buffer_length = 0.125
	AudioServer.add_bus_effect(bus, _tap)
	_frames = roundi(AudioServer.get_mix_rate() * Codec.FRAME_MS / 1000.0)
	_player = AudioStreamPlayer.new()
	_player.bus = _name
	_player.stream = AudioStreamMicrophone.new()
	parent.add_child(_player)
	_player.play()
	if not _player.playing:
		stop()
		return permission_hint()
	return ""


func healthy() -> bool:
	return _player != null and _player.playing and AudioServer.input_device == _device and (_device == DEFAULT or _device in devices())


func read_frame() -> PackedVector2Array:
	if _tap == null or not _tap.can_get_buffer(_frames):
		return PackedVector2Array()
	# Never drain old speech after an extended frame stall.
	if _tap.get_frames_available() > _frames * 4:
		_tap.clear_buffer()
		return PackedVector2Array()
	return _tap.get_buffer(_frames)


func stop() -> void:
	if _player != null:
		_player.stop()
		_player.stream = null
		_player.queue_free()
		_player = null
	if _tap != null:
		_tap.clear_buffer()
		_tap = null
		var bus := AudioServer.get_bus_index(_name)
		if bus > 0:
			AudioServer.remove_bus(bus)
