extends RefCounted
## Exercise the shipped scene and its modal path with a headless, in-memory room.
const Fixtures := preload("res://Tests/voice/test_voice.gd")

var failed := 0
var checks := 0


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failed += 1
		printerr("FAIL ", label)


func run(tree: SceneTree) -> bool:
	var root := tree.root
	var app := root.get_node("App")
	var voice := root.get_node("Voice")
	if not voice.has_method(&"open_room"):
		return false
	var original_net: Node = voice._net
	var original_save: Node = voice._save
	var original_input: RefCounted = voice._mic
	var mic := Fixtures.Source.new()
	var room := Fixtures.Room.new()
	var store := Fixtures.Profile.new()
	voice._net = room
	voice._save = store
	voice._mic = mic
	room.lobby_changed.connect(voice._room_changed)
	room.state_changed.connect(voice._room_changed)
	# A real cold, threaded scene transition, with neither chat service joined.
	await app.goto(&"social")
	check(app.current == &"social" and not root.get_node("Social").joined("global"), "social screen stays offline")
	await app.goto(&"voice")
	var screen: Control = app.screen
	check(app.current == &"voice" and not app.is_blocked(), "social to voice transition completes")
	if screen == null or not screen.has_method(&"_test_input"):
		return false
	await tree.process_frame
	check(screen._join.disabled and not voice.enabled and mic.starts == 0, "offline cannot enable")
	check(screen.first_focus() != null, "controller focus available")
	screen._tabs.select(1)
	screen._find_devices()
	check(mic.starts == 0 and screen._devices.options.size() == 1, "settings never initiate capture")
	screen._test_input()
	check(voice.testing and mic.active, "explicit test only")
	screen._tabs.select(2)
	check(not voice.testing and not mic.active, "leaving test tab releases input")
	screen._tabs.select(0)
	await app.back()
	check(app.current == &"social" and not app.is_blocked(), "voice back to social")
	await tree.process_frame
	room.enter(Fixtures.Room.S.LOBBY)
	voice.open_room()
	await tree.process_frame
	var modal: Control = voice._dialog
	check(is_instance_valid(modal) and app.is_blocked(), "opens in place through App")
	if not is_instance_valid(modal):
		return false
	check(not modal._join.disabled and modal.embedded and not voice.enabled, "room opt in available")
	modal._join.pressed.emit()
	check(voice.enabled and not mic.active and not voice.open_mic, "join does not start capture")
	modal._mic.pressed.emit()
	check(voice.mic_muted and not mic.active, "mute button")
	modal._tabs.select(2)
	check(modal._mute_buttons.size() == 2, "per-player controls")
	modal._mute_buttons[Fixtures.ALLY].pressed.emit()
	check(voice.muted(Fixtures.ALLY) and not voice.muted(Fixtures.OTHER), "individual mute")
	modal._rows.get_child(1).set_value(0.35)
	check(is_equal_approx(voice.player_volume(Fixtures.ALLY), 0.35), "individual volume")
	modal._tabs.select(1)
	modal._test_input()
	app.back()
	await tree.process_frame
	check(not voice.testing and not mic.active and not app.is_blocked() and voice.enabled, "back keeps room and stops local test")
	voice.open_room()
	await tree.process_frame
	room.enter(Fixtures.Room.S.OFFLINE)
	await tree.process_frame
	check(not app.is_blocked() and not voice.enabled and not room.opted_in, "room close dismisses panel and resets consent")
	app._close_screen()
	app._set_backdrop(&"none")
	app._host.queue_free()
	app.queue_free()
	# As in the audio suite, release all UI sounds before the Dummy driver shuts down.
	var director := root.get_node("AudioDirector")
	director.stop_music(0.01)
	await tree.create_timer(0.25).timeout
	director.queue_free()
	voice._net = original_net
	voice._save = original_save
	voice._mic = original_input
	room.free()
	store.free()
	await tree.create_timer(0.25).timeout
	print("VOICE UI ", checks, " checks, ", failed, " failed")
	return failed == 0 and checks == 17
