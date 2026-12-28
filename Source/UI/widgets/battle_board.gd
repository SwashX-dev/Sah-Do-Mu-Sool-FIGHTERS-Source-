extends VBoxContainer
## The same responsive six-seat board is used offline and in an online room.

const T := preload("res://UI/theme/ui_theme.gd")
const Card := preload("res://UI/widgets/lobby_card.gd")
const Rules := preload("res://UI/widgets/rules_form.gd")
const Model := preload("res://Scripts/meta/match_rules.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")

signal slot_pressed(slot: int)

var cards: Array[Card] = []
var online := false
var _heading: Label
var _summary: Label
var _grid: GridContainer


## Sets the "Match format" row from the teams the players really have.
static func show_format(row: Cycler, players: Array) -> void:
	var sides := {}
	for p: Dictionary in players:
		var team := int(p.get("team", 0))
		sides[team] = int(sides.get(team, 0)) + 1
	var shown := str(row.value())
	var id := "ffa"
	if not sides.is_empty() and sides.keys() != [0]:
		id = "custom"
		for known: String in ["2v2", "3v3", "2v2v2"]:
			var need := {}
			for team: int in Model.teams_for(known, Model.formation_size(known, players.size())):
				need[team] = int(need.get(team, 0)) + 1
			if need == sides:
				id = known
	elif shown.begins_with("ffa") and Model.formation_size(shown, players.size()) == players.size():
		id = shown
	row.options = Model.FORMATIONS + [["custom", "Custom teams"]] if id == "custom" else Model.FORMATIONS
	row.select(id)


func _init() -> void:
	add_theme_constant_override(&"separation", 14)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_heading = T.label("FIGHTERS / 6 SLOTS", &"h3")
	add_child(_heading)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override(&"h_separation", 16)
	_grid.add_theme_constant_override(&"v_separation", 16)
	add_child(T.scroll(_grid))
	for i in 6:
		var card := Card.new()
		card.slot = i
		card.pressed.connect(func() -> void: slot_pressed.emit(i))
		_grid.add_child(card)
		cards.append(card)
	_summary = T.paragraph("", 0, &"small", T.PAPER_DIM)
	_summary.add_theme_stylebox_override(&"normal", T.flat(Color(T.INK, 0.88), 18, 12))
	add_child(_summary)
	resized.connect(func() -> void: _grid.columns = 3 if size.x >= 940 else 2)


func show_roster(players: Array, settings: Dictionary, local_slot: int = 0, host_slot: int = -1, empty_text: String = "Add a fighter") -> void:
	_heading.text = "FIGHTERS / %d OF 6" % players.size()
	for i in 6:
		var info := {}
		for j in players.size():
			var p: Dictionary = players[j]
			if int(p.get("slot", j)) == i:
				info = p
		cards[i].empty_hint = empty_text
		var problem := "" if info.is_empty() else Model.fighter_error(info, Model.normalize(settings, online))
		cards[i].show_player(info, i == local_slot, i == host_slot, problem)
	_summary.text = Rules.summary(settings, online)
