extends "res://UI/widgets/screen.gd"
## Six canonical online slots. Host actions use Net; guests only edit their own loadout/readiness.

const Rules := preload("res://UI/widgets/rules_form.gd")
const Card := preload("res://UI/widgets/lobby_card.gd")
const Modal := preload("res://UI/widgets/modal.gd")
const Model := preload("res://Scripts/meta/match_rules.gd")
const Board := preload("res://UI/widgets/battle_board.gd")
const Editor := preload("res://UI/widgets/battle_slot_editor.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Book := preload("res://Scripts/meta/arena_book.gd")


# Kept for existing Private Match callers.
class RoomRules extends Rules:
	func _init() -> void:
		super()
		online = true
		rules = Model.normalize({}, true)

	static func room_summary(settings: Dictionary) -> String:
		return Rules.summary(settings, true)


var _code: Label
var _status: Label
var _board: Board
var _cards: Array[Card] = []
var _ready_btn: Button
var _settings_btn: Button
var _copy: Button
var _add: Button
var _weapons: Cycler
var _george: Cycler
var _arena_mode: Cycler
var _invite: Button
var _chat: Button
var _voice: Button
var _social: Node = null
var _formation: Cycler
var _leaving := false
var _editing := false
var _rules_modal: Modal = null
var _rules_form: RoomRules = null


func _ready() -> void:
	bg = &"menu"
	header("Online Room")
	var row := T.hbox(28)
	body().add_child(row)
	var left := T.vbox(12)
	var scroll := T.scroll(left)
	scroll.custom_minimum_size.x = 470
	scroll.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(scroll)
	left.add_child(T.label("ROOM CODE", &"small", T.PAPER_MUTE))
	var code_row := T.hbox(18)
	_code = T.label("------", &"num_l")
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(_code)
	_copy = Btn.make("Copy", &"secondary", _copy_code)
	code_row.add_child(_copy)
	left.add_child(code_row)
	_status = T.paragraph("", 0, &"small", T.PAPER_DIM)
	left.add_child(_status)
	_ready_btn = Btn.make("Ready", &"primary", _toggle_ready)
	left.add_child(_ready_btn)
	_invite = Btn.make("Invite friends", &"secondary", _invite_friends)
	_invite.visible = has_node(^"/root/Friends")
	left.add_child(_invite)
	_weapons = Cycler.make("Weapons", [[true, "On"], [false, "Off - unarmed"]], true, func(value: bool) -> void:
		if Net.is_host():
			Net.set_match_settings({"weapons": value})) as Cycler
	left.add_child(_weapons)
	_george = Cycler.make("No George Mode", Model.GEORGE_MODES, 1, func(value: int) -> void:
		if _can_edit():
			Net.set_match_settings({"no_george": value})) as Cycler
	left.add_child(_george)
	_arena_mode = Cycler.make("Arena", Rules.ARENA_MODES, "host", func(value: String) -> void:
		if _can_edit():
			Net.set_match_settings({"arena_mode": value})) as Cycler
	left.add_child(_arena_mode)
	_settings_btn = Btn.make("Match rules & presets", &"secondary", _open_rules)
	left.add_child(_settings_btn)
	_formation = Cycler.make("Match format", Model.FORMATIONS, "ffa", _set_formation) as Cycler
	left.add_child(_formation)
	_add = Btn.make("Add CPU", &"secondary", _add_cpu)
	left.add_child(_add)
	left.add_child(Btn.make("Change character", &"secondary", _change_character))
	# Side by side, or below each other when large text needs the width.
	var talk := HFlowContainer.new()
	talk.add_theme_constant_override(&"h_separation", 12)
	talk.add_theme_constant_override(&"v_separation", 12)
	_chat = Btn.make("Text chat", &"secondary", _open_chat)
	_voice = Btn.make("Voice chat", &"secondary", _open_voice)
	for b: Button in [_chat, _voice]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		talk.add_child(b)
	left.add_child(talk)
	left.add_child(Btn.make("Gift gold", &"secondary", func() -> void: App.goto(&"gifts")))
	left.add_child(preload("res://UI/widgets/community_link.gd").make())
	left.add_child(Btn.make("Leave room", &"ghost", _ask_leave))
	_board = Board.new()
	_board.online = true
	_board.slot_pressed.connect(_edit_slot)
	row.add_child(_board)
	_cards = _board.cards
	footer([[&"nav", "Move"], [&"ui_accept", "Choose"], [&"menu_alt", "Copy code", _copy_code], [&"ui_cancel", "Leave room", App.back]])
	Net.lobby_changed.connect(func(_l: Dictionary) -> void: _refresh())
	Net.state_changed.connect(func(_s: int) -> void: _refresh())
	Net.room_created.connect(func(_c: String) -> void: _refresh())
	Net.ping_changed.connect(func(ms: int, quality: int) -> void:
		for card in _cards:
			card.set_ping(ms, quality))
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)
	Net.room_error.connect(_on_error)
	_social = get_node_or_null(^"/root/Social")
	if _social != null and _social.has_signal(&"changed"):
		_social.connect(&"changed", _refresh_chat)


func enter(_args: Dictionary) -> void:
	AudioDirector.play_music(&"menu")
	# The room can close while the player reads the chat or voice screen. Back would lead to an empty lobby.
	if App.screen == self and Net.state == Net.S.OFFLINE and Net.lobby.is_empty():
		App.clear_history()
		App.goto.call_deferred(&"online")
		return
	_update_favorites()
	_refresh()
	_refresh_chat()


## Favorites marked since the pool was sent, for example during the last vote.
func _update_favorites() -> void:
	var settings: Dictionary = Net.lobby.get("settings", {})
	if _can_edit() and settings.get("arena_pool") == "favorites":
		var mine := Model.normalize({"arena_list": Book.favorites(Save)}, true)
		if settings.get("arena_list") != mine.arena_list:
			Net.set_match_settings({"arena_list": mine.arena_list})


## The host invites. A guest sees the party, so they can add the others as friends.
func _invite_friends() -> void:
	var friends := get_node_or_null(^"/root/Friends")
	if friends != null:
		friends.call(&"open_overlay", "friends" if Net.is_host() else "party")


func first_focus() -> Control:
	return _ready_btn if not _ready_btn.disabled else (_add if not _add.disabled else _copy)


func _player(slot: int) -> Dictionary:
	var players: Array = Net.lobby.get("players", [])
	for i in players.size():
		var p: Dictionary = players[i]
		if int(p.get("slot", i)) == slot:
			return p
	return {}


func _me() -> Dictionary:
	return _player(Net.local_slot())


func _can_edit() -> bool:
	return Net.is_host() and Net.state in [Net.S.LOBBY, Net.S.WAITING] and not _leaving


func _rules() -> Dictionary:
	return Model.normalize(Net.lobby.get("settings", {}), true)


## Custom fighters belong to people. The room protocol has no custom computer players.
func _cpu_rules() -> Dictionary:
	return _rules().merged({"custom_fighters": false}, true)


func _refresh() -> void:
	if _board == null:
		return
	var lobby := Net.lobby
	var code := str(lobby.get("code", ""))
	_code.text = code if not code.is_empty() else "------"
	_copy.disabled = code.is_empty()
	var players: Array = lobby.get("players", [])
	var settings: Dictionary = lobby.get("settings", {})
	var host := _can_edit()
	_board.show_roster(players, settings, Net.local_slot(), int(lobby.get("host_slot", 0)), "Add CPU / invite a player" if host else "Waiting for a player")
	for i in 6:
		var p := _player(i)
		_cards[i].disabled = not host and (p.is_empty() or i != Net.local_slot())
	var ready := bool(_me().get("ready", false))
	var error := Model.roster_error(players, Model.normalize(settings, true))
	_ready_btn.text = "Cancel ready" if ready else "Ready"
	_ready_btn.disabled = not error.is_empty() or _me().is_empty() or Net.state not in [Net.S.WAITING, Net.S.LOBBY]
	_add.disabled = not host or players.size() >= 6
	_weapons.select(bool(settings.get("weapons", true)))
	_weapons.disabled = not host
	_george.select(int(settings.get("no_george", 1)))
	_george.disabled = not host
	_arena_mode.select(str(settings.get("arena_mode", "host")))
	_arena_mode.disabled = not host
	_invite.text = "Invite friends" if Net.is_host() else "Party and friends"
	_invite.disabled = Net.is_host() and Net.invite_slots() == 0
	var in_room: bool = not _me().is_empty()
	_chat.disabled = not in_room
	_voice.disabled = not in_room
	Board.show_format(_formation, Net.lobby.get("players", []))
	_formation.disabled = not host
	match Net.state:
		Net.S.CREATING: _status.text = "Opening the room."
		Net.S.CONNECTING: _status.text = "Connecting to the room."
		Net.S.OFFLINE: _status.text = "You are not in a room."
		_:
			if not error.is_empty():
				_status.text = error
			elif ready:
				_status.text = "Waiting for every human player to be ready. CPUs are ready."
			else:
				_status.text = "Ready when you are. All human players confirm; CPUs join automatically."
			if error.is_empty() and settings.get("arena_mode") == "vote":
				_status.text += " Then everybody votes on the arena."
	if _rules_form != null:
		_rules_form.load_rules(settings, host)


func _copy_code() -> void:
	var code := str(Net.lobby.get("code", ""))
	if code.is_empty():
		return
	DisplayServer.clipboard_set(code)
	AudioDirector.play_ui(&"confirm")
	_copy.text = "Copied"
	await get_tree().create_timer(1.6).timeout
	if is_instance_valid(_copy):
		_copy.text = "Copy"


func _unhandled_input(event: InputEvent) -> void:
	if not App.is_blocked() and event.is_action_pressed(&"menu_alt"):
		get_viewport().set_input_as_handled()
		_copy_code()


func _toggle_ready() -> void:
	if not Model.roster_error(Net.lobby.get("players", []), _rules()).is_empty():
		return
	var on := not bool(_me().get("ready", false))
	Net.set_ready(on)
	if on:
		AudioDirector.play_ui(&"ready")
	_refresh()


func _change_character() -> void:
	if _editing or _rules_modal != null or _me().is_empty() or Net.state not in [Net.S.WAITING, Net.S.LOBBY]:
		return
	# The original two-player select remains the familiar 1v1 flow. Larger rooms
	# use an owned-loadout editor that is independent of the local canonical slot.
	if Net.lobby.get("players", []).size() <= 2 and Net.local_slot() < 2:
		Net.set_ready(false)
		App.goto(&"select", {"mode": "online", "slots": 1})
		return
	_editing = true
	Net.set_ready(false)
	var editor := Editor.new()
	editor.setup_slot(_me(), Net.local_slot(), false, [], false, "normal", false, _rules())
	App.push_modal(editor)
	var answer: Variant = await editor.answered
	if answer is String and answer == "apply" and Net.state in [Net.S.WAITING, Net.S.LOBBY]:
		var selection := editor.selection()
		# The host may have changed the rules while this was open.
		var problem := Model.fighter_error(selection, _rules())
		if problem.is_empty():
			Net.set_loadout(str(selection.char), str(selection.rarity), selection.get("custom", {}))
		else:
			App.toast(problem, &"error")
	App.close_modal(editor)
	_editing = false
	_refresh()


func _add_cpu() -> void:
	if not _can_edit():
		return
	Net.add_cpu(Model.random_character(false, _cpu_rules()), str(Net.lobby.get("settings", {}).get("difficulty", "normal")), 0)


func _set_formation(id: String) -> void:
	if not _can_edit():
		return
	var players: Array = Net.lobby.get("players", [])
	var target := Model.formation_size(id, players.size())
	var humans := players.filter(func(p: Dictionary) -> bool: return p.get("kind", "human") != "cpu").size()
	if humans > target:
		App.toast("There are too many human players for that format.")
		Board.show_format(_formation, Net.lobby.get("players", []))
		return
	while Net.lobby.players.size() > target:
		for i in range(Net.lobby.players.size() - 1, -1, -1):
			if Net.lobby.players[i].get("kind", "human") == "cpu":
				Net.remove_cpu(i)
				break
	while Net.lobby.players.size() < target:
		var count: int = Net.lobby.players.size()
		_add_cpu()
		if Net.lobby.players.size() == count:
			break # A joining human may already have reserved this seat.
	if Net.lobby.players.size() != target:
		App.toast("A player is joining. Try the format again once they arrive.")
		Board.show_format(_formation, Net.lobby.get("players", []))
		return
	var teams := Model.teams_for(id, target)
	for i in target:
		Net.set_team(i, teams[i])
	_formation.select(id)


func _edit_slot(index: int) -> void:
	if _editing or _rules_modal != null:
		return
	var info := _player(index).duplicate(true)
	if not _can_edit():
		if index == Net.local_slot():
			_change_character()
		return
	_editing = true
	var editor := Editor.new()
	var team_only: bool = not info.is_empty() and info.get("kind", "human") != "cpu"
	editor.setup_slot(info, index, false, [], team_only, str(Net.lobby.get("settings", {}).get("difficulty", "normal")), true, _cpu_rules())
	App.push_modal(editor)
	var answer: Variant = await editor.answered
	# Slot indices can move while the editor is open; never edit a different occupant.
	var current := _player(index)
	var same: bool = current.is_empty() if info.is_empty() else (not current.is_empty() and current.get("id", "") == info.get("id", "") and current.get("kind", "human") == info.get("kind", "human") and current.get("name", "") == info.get("name", "") and current.get("char", "") == info.get("char", ""))
	if _can_edit() and same and answer is String:
		if answer == "apply":
			if team_only:
				Net.set_team(index, int(editor.draft.team))
			else:
				var selection := editor.selection()
				if info.is_empty():
					Net.add_cpu(str(selection.char), str(selection.difficulty), int(selection.team))
				else:
					Net.set_cpu(index, str(selection.char), str(selection.difficulty), int(selection.team))
		elif answer == "remove" and not team_only:
			Net.remove_cpu(index)
	elif not same and answer is String:
		App.toast("The roster changed. Reopen the slot to edit it.")
	App.close_modal(editor)
	_editing = false
	_refresh()


func _open_rules() -> void:
	if _rules_modal != null or _editing:
		return
	var host := _can_edit()
	_rules_modal = Modal.new()
	_rules_modal.setup("Match rules", "Host rules apply to everyone." if host else "The host controls these rules. Changes appear here live.", [["Done", true, &"primary"]], 940)
	_rules_form = RoomRules.new()
	_rules_form.viewport_height = 440
	_rules_form.load_rules(Net.lobby.get("settings", {}), host)
	_rules_form.rules_changed.connect(func(rules: Dictionary) -> void:
		if _can_edit():
			Net.set_match_settings(rules))
	_rules_form.preset_applied.connect(func(id: String) -> void:
		if id == "chaos":
			_set_formation("ffa6"))
	_rules_modal.content.add_child(_rules_form)
	var modal := _rules_modal
	App.push_modal(modal)
	await modal.answered
	if _can_edit() and not Model.remember(Net.lobby.get("settings", {}), true):
		App.toast("Rules could not be saved; the room still uses them.")
	_rules_form = null
	_rules_modal = null
	App.close_modal(modal)


## Chat and voice open over the lobby when their service runs. Otherwise the screen comes up and Back
## returns here. The room stays open either way.
func _open_chat() -> void:
	if _social != null and _social.has_method(&"open_room"):
		_social.call(&"open_room")
	else:
		App.goto(&"social", {"channel": "room"})


func _open_voice() -> void:
	var service := get_node_or_null(^"/root/Voice")
	if service != null and service.has_method(&"open_room"):
		service.call(&"open_room")
	else:
		App.goto(&"voice", {"from": "lobby"})


func _refresh_chat() -> void:
	var unread := 0
	if _social != null and _social.has_method(&"unread"):
		unread = int(_social.call(&"unread", "room"))
	_chat.text = "Text chat" if unread <= 0 else "Text chat (%s)" % ("9+" if unread > 9 else str(unread))


func handle_back() -> bool:
	_ask_leave()
	return true


func _ask_leave() -> void:
	if _leaving:
		return
	if await App.confirm("Leave this room?", "Your room closes if you are the host.", "Leave", "Stay"):
		_leaving = true
		if Net.is_host():
			Model.remember(Net.lobby.get("settings", {}), true)
		Net.leave_room()
		App.clear_history()
		App.goto(&"online")


## A method, because a lambda without `self` would stay connected after this screen is gone.
func _on_peer_joined(_info: Dictionary) -> void:
	AudioDirector.play_ui(&"room_joined")


func _on_peer_left(_reason: String) -> void:
	App.toast("A player left the room.")
	_refresh()


func _on_error(kind: String, message: String) -> void:
	if _leaving:
		return
	if Net.state == Net.S.OFFLINE:
		_leaving = true
		App.clear_history()
		App.goto(&"online", {"error": message, "kind": kind})
	else:
		App.toast(message, &"error")
