extends "res://UI/widgets/modal.gd"
## A draft is applied atomically; closing the editor never changes the live roster.

const Cycler := preload("res://UI/widgets/cycler.gd")
const Model := preload("res://Scripts/meta/match_rules.gd")

var draft: Dictionary = {}
var _local_match := false
var _team_only := false
var _locked_human := false
var _rows: Dictionary = {}
var _devices: Dictionary = {}
var _list: VBoxContainer


func setup_slot(info: Dictionary, index: int, local_match: bool, device_options: Array = [], team_only: bool = false, default_difficulty: String = "normal", team_editable: bool = true) -> void:
	_local_match = local_match
	_team_only = team_only
	_locked_human = local_match and index == 0 and info.get("kind", "human") == "human"
	draft = info.duplicate(true)
	draft.merge({"kind": "cpu", "char": "noel", "rarity": "standard", "team": 0, "difficulty": default_difficulty, "device": "kb1"})
	var actions: Array = [["Apply", "apply", &"primary"]]
	if not info.is_empty() and not _locked_human and not team_only and (draft.kind == "cpu" or local_match):
		actions.append(["Remove", "remove", &"secondary"])
	actions.append(["Cancel", false, &"ghost"])
	setup("Slot %d" % (index + 1), "Assign a team." if team_only else "Choose a fighter and how this slot plays.", actions, 850)
	_list = T.vbox(0)
	var scroll := T.scroll(_list)
	scroll.custom_minimum_size.y = 370 if not team_only else 80
	content.add_child(scroll)
	if local_match and not _locked_human:
		_row("kind", "Controlled by", [["cpu", "CPU"], ["human", "Local player"]])
	if not team_only:
		_row("char", "Fighter", [])
		_row("rarity", "Rarity", [])
		var levels: Array = []
		for id: String in Model.LEVELS:
			levels.append([id, id.capitalize()])
		_row("difficulty", "CPU difficulty", levels)
		if local_match:
			var options: Array = []
			for entry: Array in device_options:
				options.append([entry[0], entry[1]])
				_devices[str(entry[0])] = entry[2].duplicate()
			if options.is_empty():
				options = [["", "No free input device"]]
			if not options.any(func(o: Array) -> bool: return str(o[0]) == str(draft.device)):
				draft.device = options[0][0]
			_row("device", "Input device", options)
	_row("team", "Team", [[0, "Free-for-all"], [1, "Team 1"], [2, "Team 2"], [3, "Team 3"]])
	(_rows.team as Cycler).disabled = not team_editable
	_refresh()


## The first choice, not the buttons, so a stray press never applies or removes a slot.
func first_focus() -> Control:
	for row: Control in _rows.values():
		if row.focus_mode == Control.FOCUS_ALL and row.visible:
			return row
	return super()


func _row(key: String, label_text: String, options: Array) -> void:
	var row := Cycler.make(label_text, options, draft.get(key, ""), func(value: Variant) -> void:
		draft[key] = value
		_refresh()) as Cycler
	_rows[key] = row
	_list.add_child(row)


func _refresh() -> void:
	var cpu: bool = draft.kind == "cpu"
	if _team_only:
		return
	var fighters: Array = [["random", "Random on apply"]]
	var pool := Content.character_ids() if cpu else Save.owned_characters()
	for id in pool:
		fighters.append([id, str(Content.character(id).get("name", id.capitalize()))])
	if not fighters.any(func(o: Array) -> bool: return o[0] == draft.char):
		draft.char = fighters[0][0]
	var fighter_row: Cycler = _rows.char
	fighter_row.options = fighters
	fighter_row.select(draft.char)
	var rarities: Array = []
	if cpu or draft.char == "random":
		rarities = [["standard", "Standard" if cpu else "Owned variant"]]
	else:
		for id in Save.owned_rarities(str(draft.char)):
			rarities.append([id, str(Content.rarity(id).get("name", id.capitalize()))])
	if rarities.is_empty():
		rarities = [["standard", "Standard"]]
	if not rarities.any(func(o: Array) -> bool: return o[0] == draft.rarity):
		draft.rarity = rarities[0][0]
	var rarity_row: Cycler = _rows.rarity
	rarity_row.options = rarities
	rarity_row.select(draft.rarity)
	rarity_row.disabled = cpu or draft.char == "random"
	(_rows.difficulty as Control).visible = cpu
	if _rows.has("device"):
		(_rows.device as Control).visible = not cpu


func selection() -> Dictionary:
	var out := draft.duplicate(true)
	var cpu: bool = out.kind == "cpu"
	if out.char == "random":
		out.char = Model.random_character(not cpu)
	if not cpu:
		var owned := Save.owned_rarities(str(out.char))
		if not owned.has(str(out.rarity)) and not owned.is_empty():
			out.rarity = owned[0]
		out.gear = Save.gear_for(str(out.char)) if Save.has_method("gear_for") else {}
	else:
		out.rarity = "standard"
		out.gear = {}
	if _local_match and not cpu:
		out.input = (_devices.get(str(out.get("device", "")), {}) as Dictionary).duplicate()
	return out
