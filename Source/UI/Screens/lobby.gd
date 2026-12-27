extends "res://UI/widgets/screen.gd"
## Room: code, both players, rules, ready and leave. Reads Net.lobby and shows every connection state.

const Rules := preload("res://UI/widgets/rules_form.gd")
const Card := preload("res://UI/widgets/lobby_card.gd")
const Modal := preload("res://UI/widgets/modal.gd")


## Shared by Private Match and the live room. Off is a UI choice, never a zero
## spawn interval in the simulation. Guests follow the host's selection live.
class RoomRules extends Rules:
	const Proto := preload("res://Networking/protocol.gd")
	var _weapons: Cycler

	static func room_summary(settings: Dictionary) -> String:
		var pickups := "weapons off"
		if settings.get("weapons", Proto.DEFAULT_SETTINGS.weapons):
			pickups = "weapons every %d s" % settings.get("weapon_interval", Proto.DEFAULT_SETTINGS.weapon_interval)
		return Rules.summary(settings) + ",  " + pickups

	func load_rules(settings: Dictionary, editable: bool = true) -> void:
		super.load_rules(settings, editable)
		rules.merge(Proto.DEFAULT_SETTINGS)
		var choice: int = rules.weapon_interval if rules.weapons else 0
		if _weapons == null:
			var options := [[0, "Off"]]
			for interval: int in Proto.WEAPON_INTERVALS:
				options.append([interval, "Every %d s" % interval])
			_weapons = Cycler.make("Weapon pickups", options, choice, _set_weapons) as Cycler
			add_child(_weapons)
		_weapons.select(choice)
		_weapons.disabled = not editable

	func _set_weapons(seconds: int) -> void:
		rules.weapons = seconds != 0
		if rules.weapons:
			rules.weapon_interval = seconds
		rules_changed.emit(rules.duplicate())


var _code: Label
var _status: Label
var _rules_line: Label
var _cards: Array[Card] = []
var _ready_btn: Button
var _settings_btn: Button
var _copy: Button
var _leaving := false
var _rules_modal: Modal = null
var _rules_form: RoomRules = null


func _ready() -> void:
	bg = &"menu"
	header("Room")
	var row := T.hbox(72)
	body().add_child(row)
	var left := T.vbox(12)
	left.custom_minimum_size.x = 560
	row.add_child(left)
	left.add_child(T.label("Room code", &"body", T.PAPER_DIM))
	_code = T.label("------", &"hero")
	# The display face has tall built-in margins. The box keeps only the height of the letters.
	var code_box := Control.new()
	code_box.custom_minimum_size = Vector2(540, 146)
	_code.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	T.full(_code)
	_code.grow_vertical = Control.GROW_DIRECTION_BOTH
	code_box.add_child(_code)
	left.add_child(code_box)
	_copy = Btn.make("Copy code", &"secondary", _copy_code)
	_copy.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(_copy)
	_status = T.paragraph("", 540, &"body", T.PAPER_DIM)
	_status.custom_minimum_size.y = 72
	left.add_child(_status)
	# Large text needs the height of the divider.
	if T.text_scale() < 1.2:
		left.add_child(Belt.make(540))
	var list := T.vbox(0)
	left.add_child(list)
	_ready_btn = MenuItem.make("Ready", "", _toggle_ready)
	_ready_btn.custom_minimum_size.y = 72
	list.add_child(_ready_btn)
	list.add_child(MenuItem.make("Change Character", "", _change_character))
	_settings_btn = MenuItem.make("Room Settings", "", _open_rules)
	list.add_child(_settings_btn)
	list.add_child(MenuItem.make("Leave Room", "", _ask_leave))

	var right := T.vbox(24)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var cards := T.hbox(28)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(cards)
	for i in 2:
		var c := Card.new()
		c.slot = i
		_cards.append(c)
		cards.add_child(c)
	_rules_line = T.paragraph("", 640, &"body", T.PAPER)
	_rules_line.add_theme_stylebox_override(&"normal", T.flat(Color(T.INK, 0.86), 28, 12))
	right.add_child(_rules_line)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"menu_alt", "Copy code", _copy_code], [&"ui_cancel", "Leave room", App.back]])
	Net.lobby_changed.connect(func(_l: Dictionary) -> void: _refresh())
	Net.state_changed.connect(func(_s: int) -> void: _refresh())
	Net.room_created.connect(func(_c: String) -> void: _refresh())
	Net.ping_changed.connect(func(ms: int, quality: int) -> void:
		for c in _cards:
			c.set_ping(ms, quality))
	Net.peer_joined.connect(func(_i: Dictionary) -> void: AudioDirector.play_ui(&"room_joined"))
	Net.peer_left.connect(_on_peer_left)
	Net.room_error.connect(_on_error)


func enter(_args: Dictionary) -> void:
	AudioDirector.play_music(&"menu")
	_refresh()


func first_focus() -> Control:
	return _ready_btn if not _ready_btn.disabled else _copy


func _me() -> Dictionary:
	for p: Dictionary in Net.lobby.get("players", []):
		if int(p.get("slot", -1)) == Net.local_slot():
			return p
	return {}


func _refresh() -> void:
	var l := Net.lobby
	var code := String(l.get("code", ""))
	_code.text = code if code != "" else "------"
	_copy.disabled = code == ""
	var players: Array = l.get("players", [])
	var connected := 0
	for i in 2:
		var info: Dictionary = {}
		for p: Dictionary in players:
			if int(p.get("slot", -1)) == i:
				info = p
		if not info.is_empty() and bool(info.get("connected", true)):
			connected += 1
		_cards[i].show_player(info, i == Net.local_slot(), i == int(l.get("host_slot", 0)))
	var me := _me()
	var i_am_ready := bool(me.get("ready", false))
	_ready_btn.call(&"set_label", "Not Ready" if i_am_ready else "Ready")
	_ready_btn.disabled = connected < 2
	_rules_line.text = RoomRules.room_summary(l.get("settings", {}))
	match Net.state:
		Net.S.CREATING: _status.text = "Opening the room."
		Net.S.CONNECTING: _status.text = "Connecting to the other player."
		Net.S.OFFLINE: _status.text = "You are not in a room."
		_:
			if connected < 2:
				_status.text = "Waiting for the second player. Send them the code."
			elif i_am_ready:
				_status.text = "Waiting for the other player to be ready."
			else:
				_status.text = "Both players are here. The match starts when both are ready."
	if _rules_form != null and not Net.is_host():
		_rules_form.load_rules(l.get("settings", {}), false)


func _copy_code() -> void:
	var code := String(Net.lobby.get("code", ""))
	if code == "":
		return
	DisplayServer.clipboard_set(code)
	AudioDirector.play_ui(&"confirm")
	_copy.text = "Copied"
	await get_tree().create_timer(1.6).timeout
	if is_instance_valid(_copy):
		_copy.text = "Copy code"


func _unhandled_input(e: InputEvent) -> void:
	if not App.is_blocked() and e.is_action_pressed(&"menu_alt"):
		get_viewport().set_input_as_handled()
		_copy_code()


func _toggle_ready() -> void:
	var on := not bool(_me().get("ready", false))
	Net.set_ready(on)
	if on:
		AudioDirector.play_ui(&"ready")
	_refresh()


func _change_character() -> void:
	Net.set_ready(false)
	App.goto(&"select", {"mode": "online", "slots": 1})


func _open_rules() -> void:
	var host := Net.is_host()
	_rules_modal = Modal.new()
	_rules_modal.setup("Room settings", "" if host else "Only the host can change these.", [["Done", true, &"primary"]], 860)
	_rules_form = RoomRules.new()
	_rules_form.load_rules(Net.lobby.get("settings", {}), host)
	_rules_form.rules_changed.connect(func(r: Dictionary) -> void: Net.set_match_settings(r))
	_rules_modal.content.add_child(_rules_form)
	var m := _rules_modal
	App.push_modal(m)
	await m.answered
	_rules_form = null
	_rules_modal = null
	App.close_modal(m)


func handle_back() -> bool:
	_ask_leave()
	return true


func _ask_leave() -> void:
	if _leaving:
		return
	if await App.confirm("Leave this room?", "The other player is told that you left.", "Leave", "Stay"):
		_leaving = true
		Net.leave_room()
		App.clear_history()
		App.goto(&"online")


func _on_peer_left(_reason: String) -> void:
	App.toast("The other player left the room.")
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
