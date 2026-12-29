extends Node
## Local chat state. Neither channel subscribes automatically. Membership, message
## history and session IDs never enter the save file. Only preferences and the
## player's moderation choices survive a restart.
const GlobalChat := preload("res://Scripts/social/global_chat.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const Proto := preload("res://Networking/protocol.gd")
const Box := preload("res://Networking/crypto_box.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const REPORT_FILE := "chat_reports.json"

signal changed()

var _global: GlobalChat
var _room_id := ""
var _history := {"global": [], "room": []}
var _unread := {"global": 0, "room": 0}
var _watching := ""
var _last_sound := -1000
var _by_id := {"muted": {}, "blocked": {}}
var _overlay: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	Net.room_text.connect(_on_room_text)
	Net.room_text_refused.connect(_team_refused)
	Net.state_changed.connect(_room_changed)
	Net.lobby_changed.connect(_room_changed)


func _process(_delta: float) -> void:
	if _global != null:
		_global.poll()


func _exit_tree() -> void:
	if _global != null:
		_global.close()
		_global = null


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		if App.current in [&"lobby", &"results", &"lounge"] and Net.in_room() and not App.is_blocked():
			get_viewport().set_input_as_handled()
			open_room()


func open_room() -> void:
	if is_instance_valid(_overlay) and not _overlay.is_queued_for_deletion():
		return
	_overlay = load("res://UI/Screens/social.tscn").instantiate()
	_overlay.set("overlay", true)
	App.push_modal(_overlay)
	_overlay.call("enter", {"channel": "room"})


func _local_id() -> String:
	for p: Dictionary in Net.lobby.get("players", []):
		if int(p.slot) == Net.local_slot():
			return str(p.get("id", ""))
	return ""


func _room_changed(_event: Variant) -> void:
	# A moved slot or a reconnect keeps the same identity. A fresh room does not.
	if _room_id != "" and (Net.state == Net.S.OFFLINE or (Net.in_room() and _room_id != _local_id())):
		leave("room")
	else:
		changed.emit()


func joined(channel: String) -> bool:
	return _global != null if channel == "global" else channel == "room" and not _room_id.is_empty()


func join(channel: String) -> bool:
	if joined(channel):
		return true
	if channel == "room":
		if not Net.in_room() or not Proto.is_hex(_local_id(), 16):
			return false
		_room_id = _local_id()
	elif channel == "global" and not option("rooms_only"):
		_global = GlobalChat.new()
		_global.received.connect(_on_global_text)
		_global.changed.connect(_global_changed)
		_global.blocked = _blocked_profile
		var friends := get_node_or_null("/root/Friends")
		if friends != null:
			_global.contact = Callable(friends, "chat_card")
		_global.start(public_profile(), Net.config)
		set_process(true)
	else:
		return false
	changed.emit()
	return true


func public_profile() -> Dictionary:
	return {"name": Policy.safe_name(Save.username()), "char": str(Save.equipped().get("char", "noel"))}


func _global_changed() -> void:
	changed.emit()


func leave(channel: String) -> void:
	if channel == "global":
		set_process(false)
		if _global != null:
			_global.close()
			_global = null
	elif channel == "room":
		_room_id = ""
	else:
		return
	_history[channel].clear()
	_unread[channel] = 0
	changed.emit()


func status(channel: String) -> String:
	if channel == "global":
		if option("rooms_only"):
			return "Global chat is locked in Privacy."
		return _global.status() if _global != null else "Disconnected"
	if not Net.in_room():
		return "Reconnecting…" if joined("room") else "Open a private room in Play Online."
	return "Private room  ·  Host routed" if joined("room") else "Room chat is off."


func players(channel: String) -> Array:
	if channel == "global":
		return _global.players() if _global != null else []
	var out := []
	if Net.in_room():
		for p: Dictionary in Net.lobby.get("players", []):
			if p.get("kind") != "cpu" and p.get("connected", true) and Proto.is_hex(p.get("id"), 16):
				var player := {"id": p.id, "name": Policy.safe_name(p.name), "char": p.char, "self": p.slot == Net.local_slot()}
				if Proto.is_hex(p.get("friend_code"), 20):
					player["friend_code"] = p.friend_code
				out.append(player)
	return out


func can_send(channel: String) -> bool:
	if not option("visible") or not joined(channel):
		return false
	if channel == "global":
		return _global.direct_count() > 0
	return Net.in_room() and _room_id == _local_id() and players("room").size() > 1


func send(channel: String, raw: String, team_only: bool = false, audience: String = "") -> String:
	if not can_send(channel):
		return "offline"
	if raw.length() > Proto.TEXT_MAX:
		return "long"
	var line := Proto.clean_text(raw)
	if line.is_empty():
		return "empty"
	if option("quick_only") and not line in Policy.PHRASES:
		return "quick"
	if Policy.contains_contact(line):
		return "private"
	if channel == "room":
		return Net.send_room_text(line, team_only, audience)
	if team_only:
		return "no_team"
	return _global.send(line)


func _team_refused(_reason: String) -> void:
	if joined("room"):
		App.toast("The room changed before delivery. Your team message was not sent.", &"error")


func _on_room_text(_slot: int, player_id: String, text: String, team_only: bool) -> void:
	if _room_id.is_empty() or _room_id != _local_id():
		return
	for p: Dictionary in players("room"):
		if p.id == player_id:
			_record("room", p, text, Box.random_hex(16), team_only)
			return


func _on_global_text(player: Dictionary, text: String, mid: String) -> void:
	if _global != null:
		_record("global", player, text, mid, false)


func _record(channel: String, player: Dictionary, text: String, mid: String, team: bool) -> void:
	if not player.self and (_listed("muted", player) or _blocked_profile(player)):
		return
	var line := Proto.clean_text(text)
	if line.is_empty() or (option("quick_only") and line not in Policy.PHRASES):
		return
	var who := player.duplicate()
	who.name = Policy.safe_name(who.name)
	var entries: Array = _history[channel]
	if entries.size() >= Policy.MAX_HISTORY:
		entries.pop_front()
	entries.append({"mid": mid, "player": who, "text": Policy.display(line, option("filter")),
			"at": Time.get_time_string_from_system().left(5), "team": team})
	if not player.self and option("visible"):
		if channel != _watching and option("badges"):
			_unread[channel] = mini(99, _unread[channel] + 1)
		if option("sounds") and Time.get_ticks_msec() - _last_sound > 900:
			_last_sound = Time.get_ticks_msec()
			AudioDirector.play_ui(&"room_joined")
	changed.emit()


func history(channel: String) -> Array:
	return _history.get(channel, []) if option("visible") else []


func unread(channel: String) -> int:
	return _unread.get(channel, 0) if option("badges") and option("visible") else 0


func watch(channel: String) -> void:
	_watching = channel
	if unread(channel) > 0:
		_unread[channel] = 0
		changed.emit()


func option(key: String) -> bool:
	var value: Variant = Save.profile.get("social", {}).get(key)
	return value if value is bool else Policy.DEFAULTS.get(key, false)


func set_option(key: String, value: bool) -> void:
	if not Policy.DEFAULTS.has(key):
		return
	Save.profile.social[key] = value
	if key == "rooms_only" and value:
		leave("global")
	if key in ["badges", "visible", "quick_only"]:
		_unread = {"global": 0, "room": 0}
	if key == "quick_only" and value:
		for channel: String in _history:
			_history[channel] = _history[channel].filter(func(m: Dictionary) -> bool: return m.text in Policy.PHRASES)
	if key == "filter" and value:
		for entries: Array in _history.values():
			for entry: Dictionary in entries:
				entry.text = Policy.display(entry.text, true)
	_save()


func _save() -> void:
	Save.mark_dirty()
	if not Save.commit():
		App.toast("Chat settings changed for this session. Save failed.", &"error")
	changed.emit()


# Online IDs are temporary. Match active speakers by ID; also remember local
# choices by display name across visits. Names are not authenticated accounts.
func names(kind: String) -> Dictionary:
	var saved: Variant = Save.profile.get("social", {}).get(kind)
	return saved if saved is Dictionary else {}


func _listed(kind: String, player: Dictionary) -> bool:
	if player.get("self", false):
		return false
	if kind == "blocked" and player.has("friend_code"):
		var friends := get_node_or_null("/root/Friends")
		if friends != null and friends.blocked(player.friend_code):
			return true
	return _by_id[kind].has(player.id) or names(kind).get(Policy.safe_name(player.name).to_lower()) == true


func _blocked_profile(player: Dictionary) -> bool:
	return _listed("blocked", player)


func _listed_id(kind: String, player_id: String) -> bool:
	if _by_id[kind].has(player_id):
		return true
	if names(kind).is_empty():
		if kind != "blocked":
			return false
		var friends := get_node_or_null("/root/Friends")
		if friends == null or friends.entries("blocked").is_empty():
			return false
	for p: Dictionary in players("room" if player_id.length() == 16 else "global"):
		if p.id == player_id:
			return _listed(kind, p)
	return false


func is_silenced(player_id: String) -> bool:
	return is_blocked(player_id) or is_muted(player_id)


func is_muted(player_id: String) -> bool:
	return _listed_id("muted", player_id)


func is_blocked(player_id: String) -> bool:
	return _listed_id("blocked", player_id)


func moderate(kind: String, player: Dictionary, on: bool) -> bool:
	if not _by_id.has(kind) or player.get("self", false):
		return false
	var display := Policy.safe_name(player.name).to_lower()
	var saved := names(kind)
	var ids: Dictionary = _by_id[kind]
	if on:
		if saved.size() >= Policy.MAX_NAMES and not saved.has(display):
			return false
		saved[display] = true
		if ids.size() >= Policy.MAX_NAMES:
			ids.erase(ids.keys().front())
		ids[player.id] = display
		for channel: String in _history:
			_history[channel] = _history[channel].filter(func(m: Dictionary) -> bool: return not _listed(kind, m.player))
	else:
		saved.erase(display)
		for id: String in ids.keys():
			if ids[id] == display or id == player.id:
				ids.erase(id)
	Save.profile.social[kind] = saved
	if kind == "blocked" and Proto.is_hex(player.get("friend_code"), 20):
		var friends := get_node_or_null("/root/Friends")
		if friends != null:
			if on:
				friends.end(player.friend_code, true, true, player)
			else:
				friends.unblock(player.friend_code)
	_save()
	return true


func reports() -> Array:
	var path := Save.dir.path_join(REPORT_FILE)
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(Files.read_text(path))
	var out := []
	if parsed is Array:
		for item: Variant in parsed.slice(-Policy.MAX_REPORTS):
			if item is Dictionary and item.get("reason") in Policy.REASONS and item.get("channel") in ["global", "room"]:
				out.append(item)
	return out


# Only an explicit report writes a single selected excerpt. No automatic upload,
# raw network IDs, room codes, local paths or voice samples.
func report(channel: String, player: Dictionary, reason: String, excerpt: String = "") -> bool:
	if channel not in _history or player.get("self", false) or reason not in Policy.REASONS:
		return false
	var records := reports()
	records.append({"at": Time.get_datetime_string_from_system(true), "channel": channel, "reason": reason,
			"player": Policy.safe_name(player.name), "excerpt": Policy.display(excerpt, true)})
	return Files.write_atomic(Save.dir.path_join(REPORT_FILE), JSON.stringify(records.slice(-Policy.MAX_REPORTS), "  "))


func clear_reports() -> bool:
	return Files.write_atomic(Save.dir.path_join(REPORT_FILE), "[]")
