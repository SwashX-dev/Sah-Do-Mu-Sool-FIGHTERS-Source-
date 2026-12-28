extends SceneTree
## An in-memory private room, a synthetic source and Dummy playout only.
## No real microphone, discovery, sockets, user controls, user data or saved media.
const VoiceService := preload("res://Scripts/voice/voice.gd")
const Codec := preload("res://Scripts/voice/voice_codec.gd")
const Proto := preload("res://Networking/protocol.gd")
const ME := "1111111111111111"
const ALLY := "2222222222222222"
const OTHER := "3333333333333333"

class Source extends "res://Scripts/voice/voice_input.gd":
	var active := false
	var starts := 0
	var next := PackedVector2Array()
	var error := ""

	func start(_parent: Node, _selected: String) -> String:
		starts += 1
		active = error.is_empty()
		return error

	func healthy() -> bool:
		return active

	func read_frame() -> PackedVector2Array:
		var frames := next
		next = PackedVector2Array()
		return frames

	func supply(amplitude: float) -> void:
		next.resize(960)
		for i in 960:
			next[i] = Vector2.ONE * sin(TAU * 10.0 * i / 960) * amplitude

	func stop() -> void:
		active = false
		next = PackedVector2Array()


class Room extends Node:
	signal lobby_changed(lobby: Dictionary)
	signal state_changed(state: int)
	signal voice_packet(sender: int, player_id: String, seq: int, payload: PackedByteArray, team_only: bool)
	enum S { OFFLINE, WAITING, LOBBY, IN_MATCH, RESULTS }
	var state := S.OFFLINE
	var lobby := {"players": [
		{"id": ME, "name": "Me", "slot": 0, "team": 1, "voice": false, "connected": true, "kind": "human"},
		{"id": ALLY, "name": "Partner", "slot": 1, "team": 1, "voice": true, "connected": true, "kind": "human"},
		{"id": OTHER, "name": "Opponent", "slot": 2, "team": 2, "voice": true, "connected": true, "kind": "human"},
		{"id": "bot", "name": "Bot", "slot": 3, "team": 2, "voice": true, "connected": true, "kind": "cpu"},
	]}
	var sent := 0
	var last := PackedByteArray()
	var team := false
	var opted_in := false

	func local_slot() -> int:
		return 0

	func in_room() -> bool:
		return state != S.OFFLINE

	func can_team_talk() -> bool:
		return lobby.players[0].team == 1 and lobby.players[1].team == 1

	func set_voice(on: bool) -> void:
		opted_in = on
		lobby.players[0].voice = on
		lobby_changed.emit(lobby)

	func voice_audience() -> String:
		return Proto.audience(lobby.players, true)

	func send_voice(bytes: PackedByteArray, team_only: bool, audience: String = "") -> bool:
		if audience != voice_audience():
			return false
		sent += 1
		team = team_only
		last = bytes
		return true

	func enter(next: int) -> void:
		state = next
		state_changed.emit(state)


class Profile extends Node:
	var profile := {"voice": {"enabled": true, "open_mic": true, "input": 900.0, "output": "0", "pad": -9, "threshold": -100, "team_only": "true"}}
	var dirty := false

	func mark_dirty() -> void:
		dirty = true


class Moderation extends Node:
	signal changed()
	var blocked := ""
	var muted := ""
	var filtering := true

	func option(_key: String) -> bool:
		return filtering

	func is_silenced(id: String) -> bool:
		return muted == id or is_blocked(id)

	func is_blocked(id: String) -> bool:
		return blocked == id


class Pipe extends RefCounted:
	var packets: Array[PackedByteArray] = []
	var last_rx_ms := 0
	var is_open := true

	func send_ctl(_data: PackedByteArray) -> bool:
		return true

	func send_voice(data: PackedByteArray) -> bool:
		packets.append(data)
		return true


var room := Room.new()
var profile := Profile.new()
var social := Moderation.new()
var mic := Source.new()
var voice := VoiceService.new()
var checks := 0
var failed := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failed += 1
		printerr("FAIL ", label)


func hold(pressed: bool, code: Key = KEY_V) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = pressed
	voice._input_event(e)


func pad(pressed: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 27
	e.button_index = JOY_BUTTON_PADDLE1
	e.pressed = pressed
	voice._input_event(e)


func supply(amplitude: float) -> void:
	mic.supply(amplitude)
	voice._capture(Time.get_ticks_msec())


func run() -> void:
	if DisplayServer.get_name() != "headless":
		quit(2)
		return
	voice._net = room
	voice._save = profile
	voice._social = social
	voice._mic = mic
	root.add_child(voice)
	check(voice.display_name({"name": "192.0.2.44"}) == "Player", "hide contact data in nicknames")
	check(voice.display_name({"name": "kys"}) != "kys", "honor Social language filtering")
	social.filtering = false
	check(voice.display_name({"name": "kys"}) == "kys" and voice.display_name({"name": "192.0.2.44"}) == "Player", "contact filtering always on")
	social.filtering = true
	check(not voice.enabled and not voice.open_mic and not voice.testing, "saved flags cannot opt in")
	check(voice.prefs.input == 2.0 and voice.prefs.output == 0.8 and voice.prefs.pad == -1 and voice.prefs.threshold == -60 and not voice.prefs.team_only, "clean stored preferences")
	voice.set_preference("input", 1.0)
	voice.set_preference("threshold", -36.0)
	voice.set_preference("enabled", true)
	check(profile.dirty and profile.profile.voice.size() == 7 and not profile.profile.voice.has("enabled") and not profile.profile.voice.has("open_mic"), "write preference allowlist only")
	voice.set_enabled(true)
	hold(true)
	check(not voice.enabled and not room.opted_in and mic.starts == 0, "cannot arm outside room")
	voice.start_test()
	supply(0.25)
	check(voice.testing and mic.active and voice.level > -20.0 and room.sent == 0, "offline local meter")
	voice._capture(voice._test_until)
	check(not mic.active and not voice.testing, "test auto-stop")
	room.enter(Room.S.LOBBY)
	hold(true)
	check(not mic.active and room.sent == 0 and voice.peers().size() == 2, "no automatic opt-in or bots")
	voice.set_enabled(true)
	check(voice.enabled and room.opted_in and not mic.active, "opt-in is listen only before holding talk")
	# Load theme resources before measuring the short speaking indicator.
	voice._draw_indicator()
	check(root.get_visible_rect().encloses(voice._indicator.get_rect()), "speaking indicator in viewport")
	hold(true)
	supply(0.4)
	check(room.sent == 1 and not room.team and Codec.valid(room.last) and voice.speaking(), "PTT encoded room voice")
	hold(false)
	check(not mic.active and not voice.speaking() and voice.level < -90.0, "release clears capture")
	voice.start_test()
	hold(true)
	supply(0.4)
	voice.stop_test()
	check(not mic.active and room.sent == 1, "local test cannot send or leave a held key")
	voice.set_preference("team_only", true)
	voice.set_open_mic(true)
	supply(0.002)
	check(room.sent == 1 and voice.open_mic, "quiet open microphone gated")
	supply(0.4)
	check(room.sent == 2 and room.team, "above threshold to team")
	room.lobby.players[1].team = 2
	room.lobby_changed.emit(room.lobby)
	hold(true)
	check(not mic.active and not voice.open_mic and room.sent == 2, "team loss cannot widen audience")
	room.lobby.players[1].team = 1
	for reserved: int in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		voice.set_preference("pad", reserved)
		check(voice.prefs.pad == -1, "reject menu navigation button %d" % reserved)
	voice.set_preference("pad", JOY_BUTTON_PADDLE1)
	pad(true)
	supply(0.1)
	check(room.sent == 3 and mic.active, "bound controller talk")
	voice._pad_changed(27, false)
	check(not mic.active, "disconnect releases button")
	voice.set_open_mic(true)
	voice._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	voice._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(not mic.active and not voice.open_mic, "focus loss disarms")
	hold(true)
	hold(true, KEY_F7)
	hold(true)
	check(not mic.active and voice.mic_muted, "quick mute clears held input")
	voice.set_mic_muted(false)
	var field := LineEdit.new()
	root.add_child(field)
	voice.set_open_mic(true)
	field.grab_focus()
	check(mic.active and voice.open_mic and field.has_focus(), "open mic and text field active")
	hold(true, KEY_F7)
	check(voice.mic_muted and not mic.active and not voice.open_mic, "F7 mutes open mic while typing")
	hold(true, KEY_F7)
	check(voice.mic_muted, "typing cannot unmute")
	field.free()
	voice.set_mic_muted(false)
	mic.error = "permission denied"
	hold(true)
	check(not mic.active and voice.notice == mic.error, "permission failure remains off")
	mic.error = ""
	voice.select_device("test input")
	check(not profile.profile.voice.has("device") and not mic.active, "device local only")
	hold(true)
	social.blocked = ALLY
	social.changed.emit()
	check(not mic.active, "a block cuts outgoing speech")
	social.blocked = ""
	room.enter(Room.S.IN_MATCH)
	await receive_checks()
	listener_checks()
	hold(true)
	room.enter(Room.S.OFFLINE)
	check(not voice.enabled and not mic.active and not room.opted_in and voice._speakers.is_empty(), "disconnect resets consent, capture and playout")
	room.enter(Room.S.LOBBY)
	hold(true)
	check(not voice.enabled and not mic.active and not voice.muted(ALLY), "new room starts off")
	transport_checks()
	voice.set_enabled(true)
	voice.set_mic_muted(true)
	voice.set_muted(ALLY, true)
	voice.set_player_volume(ALLY, 0.5)
	room.lobby.players[0].id = "4444444444444444"
	room.lobby_changed.emit(room.lobby)
	check(not voice.enabled and not room.opted_in, "identity change resets consent")
	check(not voice.mic_muted and not voice.muted(ALLY) and voice.player_volume(ALLY) == 1.0, "new local identity starts a fresh mix")
	voice.queue_free()
	room.free()
	profile.free()
	social.free()
	await create_timer(0.2).timeout
	print("VOICE ROOM ", checks, " checks, ", failed, " failed")
	var codec := preload("res://Tests/voice/codec_checks.gd").new()
	var screen: RefCounted = (load("res://Tests/voice/screen_checks.gd") as GDScript).new()
	var codec_ok: bool = await codec.run(self)
	var screen_ok: bool = await screen.run(self)
	await process_frame
	Node.print_orphan_nodes()
	quit(0 if failed == 0 and codec_ok and screen_ok else 1)


func receive_checks() -> void:
	room.voice_packet.emit(2, OTHER, 1, room.last, false)
	room.voice_packet.emit(1, OTHER, 1, room.last, false)
	room.voice_packet.emit(0, ME, 1, room.last, true)
	room.voice_packet.emit(3, "bot", 1, room.last, false)
	room.voice_packet.emit(1, ALLY, 1, room.last.slice(1), false)
	check(voice._speakers.is_empty(), "reject non-team, wrong id, self, bot, malformed")
	voice.set_player_volume(ALLY, 0.5)
	room.voice_packet.emit(1, ALLY, 2, room.last, true)
	room.voice_packet.emit(1, ALLY, 2, room.last, true)
	check(voice._speakers.size() == 1 and voice._speakers[ALLY].pending.size() == 1, "one copy for authenticated teammate")
	var channel: RefCounted = voice._speakers[ALLY]
	channel._due = Time.get_ticks_msec()
	voice._process(0.02)
	check(voice.speaking(ALLY) and is_equal_approx(channel.player.volume_linear, 0.4), "speaker indicator and independent volume")
	await create_timer(0.05).timeout
	voice.set_muted(ALLY, true)
	room.voice_packet.emit(1, ALLY, 3, room.last, false)
	check(not voice.speaking(ALLY) and voice._speakers.is_empty() and channel.player == null, "mute flushes active and queued audio")
	voice.set_muted(ALLY, false)
	voice.set_preference("team_only", false)
	room.voice_packet.emit(2, OTHER, 1, room.last, true)
	check(voice._speakers.is_empty(), "team frames never cross sides")
	room.voice_packet.emit(2, OTHER, 1, room.last, false)
	check(voice._speakers.has(OTHER), "room-wide enabled")
	social.muted = OTHER
	social.changed.emit()
	check(voice._speakers.is_empty() and voice.muted(OTHER), "social moderation applied immediately")
	voice.set_preference("mute_all", true)
	room.voice_packet.emit(1, ALLY, 4, room.last, true)
	check(voice._speakers.is_empty(), "mute all")
	voice.set_preference("mute_all", false)
	await team_buffer_checks()
	voice.set_muted(ALLY, true)
	room.lobby.players[1].id = "aaaaaaaaaaaaaaaa"
	check(not voice.muted(room.lobby.players[1].id) and voice.player_volume(room.lobby.players[1].id) == 1.0, "seat change never inherits mix")
	room.lobby.players[1].id = ALLY


func team_buffer_checks() -> void:
	check(not voice.prefs.team_only, "room audio also receives team messages")
	for slot: int in [0, 1]:
		room.voice_packet.emit(1, ALLY, 5, room.last, true)
		var channel: RefCounted = voice._speakers[ALLY]
		channel._due = Time.get_ticks_msec()
		voice._process(0.02)
		var player: AudioStreamPlayer = channel.player
		await create_timer(0.05).timeout
		room.voice_packet.emit(1, ALLY, 6, room.last, true)
		check(player.playing and not channel.pending.is_empty(), "active and buffered team audio")
		room.lobby.players[slot].team = 2
		room.lobby_changed.emit(room.lobby)
		check(not player.playing and player.stream == null and channel.player == null and channel.pending.is_empty() and not voice.speaking(ALLY), "team change by slot %d discards both queues" % slot)
		room.lobby.players[slot].team = 1
		room.lobby_changed.emit(room.lobby)


func listener_checks() -> void:
	var sent := room.sent
	room.lobby.players[2].voice = false
	voice.set_open_mic(true)
	check(mic.active and voice.open_mic, "open mic with one listener")
	mic.supply(0.5)
	room.lobby.players[2].voice = true
	room.lobby_changed.emit(room.lobby)
	check(not mic.active and not voice.open_mic and mic.next.is_empty() and room.sent == sent, "new opt-in cuts open mic and discards pending audio")
	voice.set_preference("team_only", true)
	hold(true)
	room.lobby.players[2].connected = false
	room.lobby_changed.emit(room.lobby)
	room.lobby.players[2].connected = true
	room.lobby_changed.emit(room.lobby)
	check(mic.active, "non-listener outside team does not interrupt PTT")
	room.lobby.players[2].team = 1
	room.lobby_changed.emit(room.lobby)
	check(not mic.active and voice._held.is_empty() and room.sent == sent, "new teammate releases PTT")
	hold(false)
	hold(true)
	room.lobby.players[2].connected = false
	room.lobby_changed.emit(room.lobby)
	check(mic.active, "remaining listener stays eligible")
	room.lobby.players[2].connected = true
	room.lobby_changed.emit(room.lobby)
	check(not mic.active and room.sent == sent, "rejoining listener also stops PTT")
	room.lobby.players[2].team = 2
	voice.set_open_mic(true)
	room.lobby.players[2].team = 1
	supply(0.5)
	check(not mic.active and room.sent == sent, "capture rechecks listener set before sending even without a signal")
	room.lobby.players[2].team = 2
	voice.set_preference("team_only", false)


## Exercise real Net routing and wire framing. Detached nodes can never poll a network.
func transport_checks() -> void:
	var script := load("res://Networking/net.gd") as GDScript
	var host: Node = script.new()
	var guest: Node = script.new()
	var incoming := Pipe.new()
	var opposite := Pipe.new()
	host._host = true
	host.lobby = room.lobby.duplicate(true)
	host.state = host.S.LOBBY
	host._peers = {1: {"link": incoming, "interrupted": false}, 2: {"link": opposite, "interrupted": false}}
	var receiver := VoiceService.new()
	receiver._net = host
	receiver._mic = Source.new()
	root.add_child(receiver)
	receiver.set_enabled(true)
	guest._slot = 1
	guest._link = incoming
	guest._welcomed = true
	guest.lobby = host.lobby.duplicate(true)
	guest.state = guest.S.IN_MATCH
	var sender := VoiceService.new()
	var source := Source.new()
	sender._mic = source
	sender._net = guest
	root.add_child(sender)
	sender.set_enabled(true)
	sender.set_preference("team_only", true)
	var press := InputEventKey.new()
	press.physical_keycode = KEY_V
	press.pressed = true
	sender._input_event(press)
	source.supply(0.3)
	sender._capture(Time.get_ticks_msec())
	check(incoming.packets.size() == 1, "synthetic source through real guest transport")
	if not incoming.packets.is_empty():
		var bytes := incoming.packets.pop_front() as PackedByteArray
		host._on_voice_channel(opposite, bytes)
		check(receiver._speakers.is_empty(), "another team cannot impersonate speaker")
		host.lobby.players[1].team = 2
		host._on_voice_channel(incoming, bytes)
		check(opposite.packets.is_empty() and receiver._speakers.is_empty(), "delayed speech cannot follow a speaker to a different team")
		host.lobby.players[1].team = 1
		host.lobby.players[2].team = 1
		host._on_voice_channel(incoming, bytes)
		check(opposite.packets.is_empty() and receiver._speakers.is_empty(), "new teammate cannot receive a frame in flight")
		guest.lobby.players[2].team = 1
		guest.lobby.players[2].voice = false
		var before: String = guest.voice_audience()
		for team_only: bool in [true, false]:
			check(guest.send_voice(room.last, team_only, before) and incoming.packets.size() == 1, "voice frame before another teammate opts in")
			if not incoming.packets.is_empty():
				host._on_voice_channel(incoming, incoming.packets.pop_front())
				check(opposite.packets.is_empty() and receiver._speakers.is_empty(), "late voice opt-in cannot receive earlier speech")
		guest.lobby.players[2].voice = true
		check(not guest.send_voice(room.last, true, before) and not guest.send_voice(room.last, false, before), "stale voice snapshot rejected locally in both scopes")
		host.lobby.players[2].team = 2
		guest.lobby.players[2].team = 2
		host._peers[1].interrupted = true
		host._on_voice_channel(incoming, bytes)
		check(receiver._speakers.is_empty(), "interrupted open link cannot send")
		host._peers[1].interrupted = false
		host._on_voice_channel(incoming, bytes)
		check(receiver._speakers.has(ALLY) and not receiver._speakers.has(OTHER) and opposite.packets.is_empty(), "authenticated team delivery")
	check(host.send_voice(room.last, false), "host submits room frame")
	if not incoming.packets.is_empty():
		guest._on_voice_channel(incoming, incoming.packets.pop_front())
	check(sender._speakers.has(ME) and opposite.packets.size() == 1, "guest decodes room frame from host")
	sender.set_muted(OTHER, true)
	sender.set_player_volume(ME, 0.35)
	sender.set_mic_muted(true)
	sender.set_enabled(false)
	sender.set_enabled(true)
	sender._input_event(press)
	check(sender.mic_muted and not source.active and sender.muted(OTHER) and sender.player_volume(ME) == 0.35, "same visit retains mic mute and mix on leave and re-enable")
	guest._interrupt()
	check(not sender.enabled and not guest._voice_on and sender._speakers.is_empty(), "real guest interruption tears down live voice")
	guest._restored()
	check(not sender.enabled and sender.mic_muted and sender.muted(OTHER) and sender.player_volume(ME) == 0.35, "restored guest keeps choices without rearming")
	sender.set_enabled(true)
	sender.set_mic_muted(false)
	sender._input_event(press)
	check(source.active, "guest can explicitly talk again")
	guest._interrupt()
	guest._link = Pipe.new()
	guest._restored()
	check(not source.active and not sender.enabled and sender.muted(OTHER) and sender.player_volume(ME) == 0.35, "replacement link during PTT drops capture only")
	guest.state = guest.S.OFFLINE
	guest.state_changed.emit(guest.state)
	check(not sender.muted(OTHER) and sender.player_volume(ME) == 1.0, "actual exit clears the mix")
	sender.set_enabled(false)
	receiver.set_enabled(false)
	check(not guest.send_voice(room.last) and not host.send_voice(room.last), "both transports reject disabled voice")
	sender.free()
	receiver.free()
	host.free()
	guest.free()
