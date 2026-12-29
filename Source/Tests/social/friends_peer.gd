extends SceneTree
## Run a pair with isolated app data and a local WS server, then restart the
## pair with the same two test profiles. Arguments after -- are role (host,
## guest), phase (pair, optional minigames/lounge/open/trials/story/endless,
## restart), shared scratch folder, loopback WS URL and
## --profile=NAME. Only the initial manual room join uses a shared room code.
const Wire := preload("res://Scripts/social/friend_wire.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
var app: Node
var net: Node
var friends: Node
var role: String
var other: String
var folder: String
var phase: String
var peer: String
var failed := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 5 or not args[3].begins_with("ws://127.0.0.1:") or not args[4].begins_with("--profile=") \
			or not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("QA_"):
		print("SKIP Friends pair requires isolated profiles and loopback relay")
		quit()
		return
	role = args[0]
	other = "guest" if role == "host" else "host"
	phase = args[1]
	folder = args[2]
	await process_frame
	net = root.get_node("Net")
	friends = root.get_node("Friends")
	app = root.get_node("App")
	if net.config.signaling_url != args[3] or net.config.mqtt_brokers or net.config.stun or net.config.turn:
		quit(2)
		return
	net.room_error.connect(func(kind: String, _message: String) -> void: check(false, "room error " + kind))
	await app.goto(&"menu")
	if not await wait_until("Identity ready", func(): return friends.friend_code() != ""):
		return
	if phase == "pair":
		friends.set_option("enabled", true)
		write("identity", friends.friend_code())
	peer = Wire.parse(await read("identity"))
	check(peer != "" and friends.friend_code() == Files.read_text(path(role, "identity")), "Local friend code stable")
	if not await wait_until("Discovery connected", friends.is_online):
		return
	if phase == "pair":
		await add_from_party()
	elif phase in ["minigames", "lounge", "open", "trials", "story", "endless"]:
		await extra_room()
	else:
		await accept_invitation()
	if failed:
		return
	await barrier("done-" + phase)
	# A server-close notification is an error during the scenario. Always have
	# the guest leave first in teardown, including when both leave via a wipe.
	if role == "host":
		await read("left-" + phase)
	if is_instance_valid(friends._overlay):
		friends._overlay.cancel()
	if app.current in [&"minigames", &"lounge"]:
		await app.goto(&"menu")
	net.leave_room()
	if role == "guest":
		write("left-" + phase, "ok")
	root.get_node("AudioDirector").stop_music(0)
	await create_timer(0.6).timeout
	print("PASS Friends pair ", phase)
	quit(0)


func check(value: bool, label: String) -> bool:
	print("PASS " if value else "FAIL ", label)
	if not value:
		failed = true
		quit(1)
	return value


func wait_until(label: String, test: Callable) -> bool:
	var until := Time.get_ticks_msec() + 22000
	while not failed and Time.get_ticks_msec() < until:
		if test.call():
			return check(true, label)
		await process_frame
	return check(false, label)


func path(who: String, tag: String) -> String:
	return folder.path_join(who + "-" + tag)


func write(tag: String, value: String) -> void:
	Files.write_atomic(path(role, tag), value)


func read(tag: String) -> String:
	if await wait_until("Read " + tag, func(): return FileAccess.file_exists(path(other, tag))):
		return Files.read_text(path(other, tag))
	return ""


func barrier(tag: String) -> void:
	write(tag, "ready")
	await read(tag)


func action(caption: String) -> bool:
	var k := peer + "/" + caption
	if not await wait_until("Focus action " + caption, func(): return friends._overlay._items.has(k)):
		return false
	var btn: Button = friends._overlay._items[k]
	btn.grab_focus()
	if not check(btn.has_focus() and not btn.disabled, "Control reachable"):
		return false
	btn.pressed.emit()
	await process_frame
	return true


func add_from_party() -> void:
	if role == "host":
		net.create_room()
		if not await wait_until("Manual room ready", net.in_room):
			return
		write("manual", net.lobby.code)
	else:
		net.join_room(await read("manual"))
	if not await wait_until("Current room identity", func(): return friends.party.has(peer) and friends.entries("recent").has(peer)):
		return
	var shortcut := InputEventKey.new()
	shortcut.keycode = KEY_TAB
	shortcut.shift_pressed = true
	shortcut.pressed = true
	Input.parse_input_event(shortcut)
	if not await wait_until("Keyboard opens overlay", func(): return is_instance_valid(friends._overlay)):
		return
	friends._overlay._select("requests")
	if role == "guest":
		friends._overlay._field.text = Wire.display(peer)
		friends._overlay._add()
		await read("received")
		if not await action("Cancel request"):
			return
	else:
		if not await wait_until("Request by typed code", func(): return friends.entries("incoming").has(peer)):
			return
		write("received", "yes")
		if not await wait_until("Cancelled request removed remotely", func(): return not friends.entries("incoming").has(peer)):
			return
	if role == "host":
		friends._overlay._select("party")
		if not await action("Add friend"):
			return
		check(friends.request(peer) != "" and not friends.entries("friends").has(peer), "No duplicates or automatic friendship")
	else:
		friends._overlay._select("requests")
		if not await action("Accept"):
			return
	if not await wait_until("Mutual friend authenticated", func(): return friends.live.has(peer)):
		return
	await barrier("live")
	friends._overlay.cancel()
	await process_frame
	check(not app.is_blocked(), "Close returns to the menu")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_RIGHT_STICK
	pad.pressed = true
	Input.parse_input_event(pad)
	if not await wait_until("Controller shortcut opens overlay", func(): return app.is_blocked() and is_instance_valid(friends._overlay)):
		return
	app.back()
	await process_frame
	check(not app.is_blocked(), "Back closes overlay without leaving room")
	check(friends.entries("friends").has(peer), "Relationship stored")
	check(friends.live[peer].room == "", "Room private without an invitation")


func accept_invitation() -> void:
	check(friends.entries("friends").has(peer), "Friend survives process restart")
	if not await wait_until("First live response after restart", func(): return friends.live.has(peer)):
		return
	await barrier("awake")
	if role == "host":
		net.create_room()
		if not await wait_until("Open room for invitation", friends.can_offer):
			return
		await app.goto(&"lobby")
		if not check(app.screen._invite.visible and not app.screen._invite.disabled, "Lobby invitation button"):
			return
		app.screen._invite.pressed.emit()
		if not await action("Invite"):
			return
		if not await wait_until("Decline reaches inviter", func(): return not friends.offered(peer)):
			return
		check(friends.invite(peer) != "", "Invite spam prevented")
		# Only accelerate the local test cooldown. Network delivery, timestamps
		# and the host challenge are production traffic in both attempts.
		friends._cooldowns.erase("offer" + peer)
		if not await action("Invite"):
			return
	else:
		if not await wait_until("Menu invitation banner", func(): return friends._banner != null):
			return
		check(net.state == net.S.OFFLINE and friends.invites[peer].slots == 5 and friends.remaining(peer) > 0, "No automatic join")
		friends.open_overlay("invites")
		if not await action("Decline"):
			return
		friends._cooldowns.erase("invite" + peer)
		if not await wait_until("Second offer", func(): return friends.invites.has(peer)):
			return
		var ms: int = friends.invites[peer].deadline
		friends.invites[peer].deadline = Time.get_ticks_msec() - 1
		check(friends.join(peer) != "" and not friends.joining(), "Refuse expired invitation")
		friends.invites[peer].deadline = ms
		if not await action("Accept"):
			return
	if not await wait_until("Joined invited room", func(): return net.state == net.S.LOBBY and net.lobby.players.size() == 2):
		return
	if role == "guest":
		if not await wait_until("Lobby screen ready", func(): return app.current == &"lobby" and not app.is_blocked()):
			return
	write("lobby", str(net.lobby.code).sha256_text())
	check(str(net.lobby.code).sha256_text() == await read("lobby"), "Correct room on both clients")
	if role == "guest":
		check(friends.end(peer, true) == "" and friends.blocked(peer) and friends.join(peer) != "", "Block stops joining")
	else:
		if not await wait_until("Relationship revoked", func(): return not friends.entries("friends").has(peer)):
			return
		check(friends.invite(peer) != "", "Blocked invitation refused")


func extra_room() -> void:
	if not await wait_until("Mutual presence", func(): return friends.live.has(peer)):
		return
	await barrier("ready-" + phase)
	var team := phase in ["trials", "story", "endless"]
	var target := &"coop" if team else &"lobby" if phase == "open" else StringName(phase)
	if role == "host":
		if team:
			if not check(net.host_coop({"mode":phase}), "Create co-op room"):
				return
		else:
			net.create_room({phase:true} if phase != "open" else {})
		if not await wait_until("Room created", friends.can_offer):
			return
		await app.goto(target, {"room":true})
		if phase == "open":
			friends.set_option("join", true)
			friends.set_option("activity", false)
			await barrier("hidden")
			friends.set_option("activity", true)
		else:
			if not check(friends.invite(peer) == "", "Send " + phase + " invitation"):
				return
	else:
		if phase == "open":
			if not await wait_until("Activity hidden", func(): return friends.live[peer].state == "online" and friends.live[peer].room == ""):
				return
			await barrier("hidden")
			if not await wait_until("Joinable presence", func(): return friends.live[peer].room != ""):
				return
			friends.open_overlay("friends")
			if not await action("Join"):
				return
		else:
			if not await wait_until("Delivery " + phase, func(): return friends.invites.has(peer) and friends.invites[peer].mode == phase):
				return
			friends.open_overlay("invites")
			if not await action("Accept"):
				return
	if not await wait_until("Both seated in " + phase, func(): return net.state == net.S.LOBBY and net.lobby.players.size() == 2 and app.current == target and not app.is_blocked()):
		return
	if team:
		check(net.room_info().mode == phase and net.invite_slots() == 0, "Co-op mode matches and room full")
		check(friends.invite(peer) != "", "Full room rejects invitation")
	if phase == "open":
		friends.set_option("join", false)
	write(phase, str(net.lobby.code).sha256_text())
	check(str(net.lobby.code).sha256_text() == await read(phase), "Same room " + phase)
