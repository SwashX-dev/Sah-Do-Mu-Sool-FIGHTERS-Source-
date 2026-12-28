extends SceneTree
## Private text, privacy and UI integration. Run in an isolated test project only.
## Do not open a signaling route, an audio input device or a live room here.
const Policy := preload("res://Scripts/social/chat_policy.gd")
const Proto := preload("res://Networking/protocol.gd")
const Config := preload("res://Networking/net_config.gd")
const Files := preload("res://Scripts/meta/user_files.gd")

class LocalPeer extends RefCounted:
	var sent := []
	func send_ctl(packet: PackedByteArray) -> bool:
		sent.append(Proto.parse_ctl(packet))
		return true

var fails := 0
var social: Node
var net: Node
var app: Node
var save: Node
var buddy: Dictionary
var rival: Dictionary


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		fails += 1


func _initialize() -> void:
	await process_frame
	social = root.get_node_or_null("Social")
	net = root.get_node_or_null("Net")
	app = root.get_node_or_null("App")
	save = root.get_node_or_null("Save")
	if social == null or not social.has_method("join") or not Files.is_temporary():
		print("FAIL missing autoload or isolated profile")
		quit(1)
		return
	net.set_process(false)
	net.set_physics_process(false)
	net.config = Config.clean({})
	check(not social.joined("global") and not social.joined("room") and social._global == null, "No automatic connections")
	check(not social.join("room") and social.send("global", "Hello!") == "offline", "Offline input rejected")
	check(social.option("filter") and not social.option("sounds"), "Quiet defaults and language filter")
	check(Policy.display("class SHIT one", true) == "class ••• one" and Policy.display("SHIT", false) == "SHIT", "Whole-word optional filter")
	check(Policy.display("192.0.2.88", false) == "[private]" and Policy.safe_name("192.0.2.88") == "Player", "No address in display text")
	social.set_option("rooms_only", true)
	check(not social.join("global") and not social.is_processing(), "Global lock independent of local room")
	_setup_room()
	_test_messages()
	_test_controls()
	await _test_screen()
	net._peers.clear()
	net.leave_room()
	check(not social.joined("room") and social.history("room").is_empty() and social.unread("room") == 0, "Disconnect clears room membership and history")
	social.set_option("rooms_only", false)
	check(social.join("global") and social._global._cfg.mqtt_brokers.is_empty(), "Opt in using empty isolated configuration")
	social.set_option("rooms_only", true)
	check(not social.joined("global") and not social.is_processing(), "Global lock closes a pending connection")
	print("Social failures = ", fails)
	quit(1 if fails else 0)


func _setup_room() -> void:
	net._host = true
	net._room = {"code": "ABC234"}
	net._settings = Proto.DEFAULT_SETTINGS.duplicate()
	net._me = {"name": "Tester", "char": "noel", "rarity": "standard", "gear": {}}
	net._open_room()
	net.lobby.players[0].team = 1
	buddy = net._new_player(1, {"name": "Buddy", "char": "kyle"})
	buddy.team = 1
	rival = net._new_player(2, {"name": "Rival", "char": "noel"})
	rival.team = 2
	var cpu: Dictionary = net._new_player(3, {"name": "CPU", "char": "noel"})
	cpu.kind = "cpu"
	net.lobby.players.append_array([buddy, rival, cpu])
	net._peers[1] = {"link": LocalPeer.new(), "interrupted": false}
	net._peers[2] = {"link": LocalPeer.new(), "interrupted": false}
	net.lobby_changed.emit(net.lobby)
	net._set_state(net.S.LOBBY)


func _test_messages() -> void:
	net._on_message({"t": "say", "text": "Before joining", "team": false, "aud": ""}, 1)
	check(social.history("room").is_empty() and social.unread("room") == 0, "Incoming private text ignored before enabling it")
	check(net._peers[2].link.sent.size() == 1 and not net._peers[2].link.sent[0].team, "A host with chat disabled still routes lobby messages")
	net._peers[2].link.sent.clear()
	check(social.join("room") and social.players("room").size() == 3, "Opt in to real room roster without CPUs")
	check(social.send("room", "Good game!", true) == "" and social.history("room").size() == 1, "Team line has one local echo")
	check(net._peers[1].link.sent.size() == 1 and net._peers[2].link.sent.is_empty() and net._peers[1].link.sent[0].team, "Team delivery to teammate only")
	check(social.send("room", "See www.example.org") == "private" and social.send("room", "x".repeat(241)) == "long" and social.send("room", "\t\n") == "empty", "Local send guards")
	net._on_message({"t": "say", "text": "Hello\n[b]all[/b] " + String.chr(0x202e) + "shit", "team": false, "aud": ""}, 1)
	var line: Dictionary = social.history("room").back()
	check(line.text == "Hello [b]all[/b] •••" and line.player.name == "Buddy" and line.at.length() == 5, "Identity, timestamp, direction controls and plain text")
	check(social.unread("room") == 1, "Only others count toward unread")
	social.watch("room")
	check(social.unread("room") == 0, "Viewing consumes unread")
	social.watch("")
	social.set_option("quick_only", true)
	net.room_text.emit(1, buddy.id, "Unknown", false)
	net.room_text.emit(1, buddy.id, "Ready?", false)
	check(social.history("room").size() == 2 and social.send("room", "Not a phrase") == "quick" and social.send("room", "Hello!") == "", "Preset-only applies both ways and removes old custom lines")
	social.set_option("quick_only", false)
	social.set_option("visible", false)
	check(social.history("room").is_empty() and social.unread("room") == 0 and not social.can_send("room"), "Hidden text and badges")
	social.set_option("visible", true)


func _test_controls() -> void:
	check(social.moderate("muted", buddy, true) and social.is_silenced(buddy.id), "Mute applies to chat and voice by authenticated ID")
	var before: int = social.history("room").size()
	net.room_text.emit(1, buddy.id, "Hidden", false)
	check(social.history("room").size() == before, "Muted lines discarded")
	buddy.id = "123456789abcdef0"
	save.load_profile()
	check(social.is_muted(buddy.id) and social.option("rooms_only") and not JSON.stringify(save.profile.social).contains("Hidden"), "New visit with same name muted after save reload, no transcript")
	social.moderate("muted", buddy, false)
	check(not social.is_silenced(buddy.id), "Unmute")
	check(social.moderate("blocked", rival, true) and social.is_blocked(rival.id), "Block")
	rival.slot = 1
	buddy.slot = 2
	net.lobby.players[1] = rival
	net.lobby.players[2] = buddy
	net.lobby_changed.emit(net.lobby)
	before = social.history("room").size()
	net.room_text.emit(1, rival.id, "Blocked", false)
	net.room_text.emit(2, buddy.id, "Allowed", false)
	check(social.history("room").size() == before + 1 and social.history("room").back().text == "Allowed", "Block follows player across slot changes")
	social.moderate("blocked", rival, false)
	check(not social.is_blocked(rival.id), "Unblock")
	check(social.reports().is_empty() and not social.report("room", buddy, "Invalid"), "No implicit or arbitrary report")
	check(social.report("room", buddy, "Spam", "test") and social.reports().size() == 1, "Explicit local report")
	var report := JSON.stringify(social.reports())
	check(not report.contains(buddy.id) and not report.contains("ABC234") and social.clear_reports() and social.reports().is_empty(), "Report omits room code and IDs, can be cleared")
	for i in 110:
		net.room_text.emit(2, buddy.id, str(i), false)
	check(social.history("room").size() == Policy.MAX_HISTORY and social.unread("room") == 99, "Bounded history and notifications")


func _test_screen() -> void:
	social.set_option("rooms_only", false)
	var scene: PackedScene = load("res://UI/Screens/social.tscn")
	var screen := scene.instantiate()
	if not screen.has_method("enter"):
		screen.free()
		check(false, "Chat screen script")
		return
	var host := Control.new()
	host.size = Vector2(1920, 1080)
	root.add_child(host)
	host.add_child(screen)
	screen.enter({})
	for i in 4:
		await process_frame
	check(screen._channel == "global" and screen._action.visible and social._global == null, "Main screen is disconnected until consent")
	check(screen._action.get_global_rect().end.y <= 952 and screen._people.get_child(0).texture != null, "Join control in bounds, equipped portrait available")
	screen._select("room")
	for i in 5:
		await process_frame
	check(screen._history.get_child_count() == 100 and screen._scroll.get_v_scroll_bar().max_value > screen._scroll.size.y, "Scrollable history")
	check(screen._field.max_length == 240 and screen._send.get_global_rect().end.x <= 1808 and screen._send.get_global_rect().end.y <= 952, "Composer and send action fit")
	screen._toggle_team()
	screen._field.text = "Draft"
	screen._count_text("Draft")
	rival.team = 1
	screen._refresh()
	check(social.send("room", "Draft", true, screen._draft_audience) == "changed", "Team draft stays bound to the original recipients")
	rival.team = 2
	buddy.team = 0
	net.lobby_changed.emit(net.lobby)
	await process_frame
	check(screen._team_only and social.send("room", "Private", true) == "no_team", "Team audience never silently downgraded")
	screen._toggle_team()
	screen._field.text = "Test from UI"
	screen._send_field()
	await process_frame
	check(screen._field.text == "" and social.history("room").back().text == "Test from UI", "Composer delivers through Net")
	screen._settings()
	await process_frame
	check(app._modals.size() == 1, "Privacy modal")
	app.back()
	await process_frame
	screen._controls(social.players("room")[2], "Hello")
	await process_frame
	check(app._modals.size() == 1, "Player controls modal")
	app.back()
	await process_frame
	host.queue_free()
	await process_frame
	social.open_room()
	await process_frame
	check(app._modals.size() == 1 and app._modals.back()._channel == "room", "Lobby opens in-place room chat")
	app.back()
	await process_frame
	check(app._modals.is_empty() and net.in_room(), "Back dismisses overlay without leaving room")
