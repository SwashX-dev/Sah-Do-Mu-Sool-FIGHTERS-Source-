extends "res://UI/widgets/screen.gd"
## Custom offline battles. The established Solo and local 1v1 select flows stay independent.

const Model := preload("res://Scripts/meta/match_rules.gd")
const Rules := preload("res://UI/widgets/rules_form.gd")
const Board := preload("res://UI/widgets/battle_board.gd")
const Editor := preload("res://UI/widgets/battle_slot_editor.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")

var players: Array = []
var settings: Dictionary = {}
var _form: Rules
var _board: Board
var _start_button: Button
var _status: Label
var _formation: Cycler
var _starting := false
var _editing := false


func _ready() -> void:
	bg = &"menu"
	header("Custom Match")
	var row := T.hbox(28)
	body().add_child(row)
	var controls := T.vbox(14)
	controls.custom_minimum_size.x = 500
	row.add_child(controls)
	_start_button = Btn.make("Start match", &"primary", _start)
	controls.add_child(_start_button)
	_status = T.paragraph("", 500, &"small", T.PAPER_DIM)
	controls.add_child(_status)
	_formation = Cycler.make("Match format", Model.FORMATIONS, "ffa", _set_formation) as Cycler
	controls.add_child(_formation)
	controls.add_child(T.label("HOST RULES", &"h3"))
	_form = Rules.new()
	_form.viewport_height = 310
	_form.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_form.load_rules({})
	_form.rules_changed.connect(_set_rules)
	_form.preset_applied.connect(func(id: String) -> void:
		if id == "chaos":
			_set_formation("ffa6"))
	controls.add_child(_form)
	_board = Board.new()
	_board.slot_pressed.connect(_edit_slot)
	row.add_child(_board)
	footer([[&"nav", "Move"], [&"ui_accept", "Choose"], [&"ui_cancel", "Back", App.back]])
	Controls.device_changed.connect(func(_slot: int, _device: Dictionary) -> void:
		if not _starting:
			_refresh())


func enter(args: Dictionary) -> void:
	var cfg: Dictionary = args.get("config", {})
	var initial: Dictionary = cfg.get("rules_preference", cfg) if not cfg.is_empty() else args.get("settings", Model.saved())
	settings = Model.normalize(initial)
	var source: Array = cfg.get("players", args.get("players", []))
	players = source.duplicate(true).slice(0, 6)
	if players.is_empty():
		var first := {"kind": "human", "device": "kb1", "input": {"type": "keyboard", "profile": "kb1"}, "team": 0}
		first.merge(Model.allowed_loadout(settings))
		var device := Controls.assigned(0)
		if str(device.get("type", "")) == "pad":
			first.device = "pad%d" % int(device.get("id", 0))
			first.input = device
		players = [first, _cpu()]
	for i in players.size():
		var p: Dictionary = players[i]
		p.merge({"kind": "cpu", "char": "noel", "rarity": "standard", "team": 0, "difficulty": settings.difficulty})
		if p.kind == "remote":
			p.kind = "cpu"
		if p.kind == "human" and not p.has("input"):
			var device := Controls.assigned(int(p.get("local_slot", i)))
			p.input = device
			p.device = _device_key(device)
	_replace_excluded_cpus()
	_form.load_rules(settings)
	_refresh()


func first_focus() -> Control:
	return _start_button if not _start_button.disabled else _board.cards[0]


func _cpu() -> Dictionary:
	var cpu := {"kind": "cpu", "difficulty": str(settings.get("difficulty", "normal")), "team": 0}
	cpu.merge(Model.seat_fields(Model.random_character(false, settings), "", false))
	return cpu


## A computer player takes another fighter at once. A person keeps the seat and has to choose again,
## so trying out a rule never throws a player's own choice away.
func _replace_excluded_cpus() -> void:
	for p: Dictionary in players:
		if p.get("kind", "cpu") == "cpu" and not Model.fighter_error(p, settings).is_empty():
			p.erase("custom")
			p.merge(Model.seat_fields(Model.random_character(false, settings), "", false), true)


func _set_rules(value: Dictionary) -> void:
	settings = Model.normalize(value)
	_replace_excluded_cpus()
	_refresh()


func _set_formation(id: String) -> void:
	var target := Model.formation_size(id, players.size())
	var humans := players.filter(func(p: Dictionary) -> bool: return p.get("kind", "cpu") == "human").size()
	if humans > target:
		App.toast("Remove a local player before choosing a smaller match.")
		Board.show_format(_formation, players)
		return
	while players.size() > target:
		for i in range(players.size() - 1, -1, -1):
			if players[i].get("kind", "cpu") == "cpu":
				players.remove_at(i)
				break
	while players.size() < target:
		players.append(_cpu())
	var teams := Model.teams_for(id, players.size())
	for i in players.size():
		players[i].team = teams[i]
	_formation.select(id)
	_refresh()


static func _device_key(device: Dictionary) -> String:
	if device.get("type", "") == "pad":
		return "pad%d" % int(device.get("id", -1))
	return str(device.get("profile", "kb1"))


func _device_options(editing_slot: int) -> Array:
	var used: Array[String] = []
	for i in players.size():
		if i != editing_slot and players[i].get("kind", "cpu") == "human":
			var key := str(players[i].get("device", ""))
			used.append("kb1" if key == "kb_solo" else key)
	var result: Array = []
	var first_human := true
	if T.mobile:
		for i in mini(editing_slot, players.size()):
			if players[i].get("kind", "cpu") == "human":
				first_human = false
				break
	for key: String in ["kb1", "kb2"]:
		if not used.has(key):
			var label := "Keyboard left" if key == "kb1" else "Keyboard right"
			if T.mobile and first_human:
				label = "Touch + " + label.to_lower()
			result.append([key, label, {"type": "keyboard", "profile": key}])
	for id in Input.get_connected_joypads():
		var key := "pad%d" % id
		if not used.has(key):
			result.append([key, "Gamepad %d: %s" % [id + 1, Input.get_joy_name(id)], {"type": "pad", "id": id}])
	return result


func _input_error() -> String:
	var used := {}
	for p: Dictionary in players:
		if p.get("kind", "cpu") != "human":
			continue
		var input: Dictionary = p.get("input", {})
		var key := _device_key(input)
		if key == "kb_solo":
			key = "kb1"
		if input.is_empty() or used.has(key):
			return "Choose a separate input device for each local player."
		if input.get("type", "") == "pad" and not Input.get_connected_joypads().has(int(input.get("id", -1))):
			return "Reconnect the selected gamepad or choose another input."
		used[key] = true
	return "Add a local player to start." if used.is_empty() else ""


func _refresh() -> void:
	if _board == null:
		return
	var humans := 0
	for i in players.size():
		var p: Dictionary = players[i]
		p.slot = i
		p.ready = true
		p.connected = true
		if p.get("kind", "cpu") == "human":
			p.name = Save.username() if humans == 0 else "Player %d" % (humans + 1)
			var device := str(p.get("device", "kb1"))
			p.device_label = "Gamepad %d" % (int(device.trim_prefix("pad")) + 1) if device.begins_with("pad") else str({"kb1": "Keyboard left", "kb2": "Keyboard right"}.get(device, "Keyboard"))
			if T.mobile and humans == 0 and not device.begins_with("pad"):
				p.device_label = "Touch"
			humans += 1
		else:
			p.name = "CPU %d" % (i + 1)
			p.erase("device_label")
	var error := Model.roster_error(players, settings)
	if error.is_empty():
		error = _input_error()
	_start_button.disabled = _starting or not error.is_empty()
	_status.text = error if not error.is_empty() else "%d local %s, %d %s. Select any slot to edit." % [humans, "player" if humans == 1 else "players", players.size() - humans, "CPU" if players.size() - humans == 1 else "CPUs"]
	Board.show_format(_formation, players)
	_board.show_roster(players, settings, -1, -1, "Add CPU or local player")


func _edit_slot(index: int) -> void:
	if _editing or _starting:
		return
	_editing = true
	var editor := Editor.new()
	var info: Dictionary = players[index] if index < players.size() else {}
	editor.setup_slot(info, index, true, _device_options(index), false, str(settings.difficulty), true, settings)
	App.push_modal(editor)
	var answer: Variant = await editor.answered
	if answer is String and answer == "apply":
		var selected := editor.selection()
		if selected.kind == "human" and (selected.get("input", {}) as Dictionary).is_empty():
			App.toast("Connect another controller or choose a free keyboard half.")
		elif index < players.size():
			players[index] = selected
		else:
			players.append(selected)
	elif answer is String and answer == "remove" and index < players.size() and index > 0:
		players.remove_at(index)
	App.close_modal(editor)
	_editing = false
	_refresh()


func build_config() -> Dictionary:
	var cfg := settings.duplicate(true)
	cfg.seed = randi() & 0x7fffffff
	cfg.rules_preference = settings.duplicate(true)
	cfg.arena = Model.resolve_arena(str(settings.arena), int(cfg.seed))
	cfg.mode = "local"
	cfg.custom = true
	cfg.players = players.duplicate(true)
	var local_slot := 0
	for p: Dictionary in cfg.players:
		var human: bool = p.get("kind", "cpu") == "human"
		p.local_slot = local_slot if human else -1
		local_slot += int(human)
		var seat := Model.seat_fields(str(p.char), str(p.get("rarity", "standard")), human, p.get("custom", {}))
		p.erase("custom")
		p.merge(seat, true)
	return cfg


func _start() -> void:
	if _starting or not Model.roster_error(players, settings).is_empty() or not _input_error().is_empty():
		return
	_starting = true
	if not Model.remember(settings):
		App.toast("Rules could not be saved; this battle will still use them.")
	var cfg := build_config()
	Controls.use_single_player_devices()
	for p: Dictionary in cfg.players:
		if p.kind == "human":
			Controls.assign(int(p.local_slot), p.get("input", {}))
	_refresh()
	App.start_match(cfg)


func leave() -> void:
	if not _starting and not settings.is_empty() and not Model.remember(settings):
		App.toast("Rules could not be saved.")
