extends "res://UI/widgets/screen.gd"
## Training setup: opponent behaviour and displays, then the character selection.

const Form := preload("res://UI/widgets/training_form.gd")
const Art := preload("res://UI/widgets/character_art.gd")

var _start: Button


func _ready() -> void:
	bg = &"menu"
	var art := Art.new()
	art.anchor_left = 0.56
	art.anchor_right = 0.97
	art.anchor_top = 0.08
	art.anchor_bottom = 1.0
	add_child(art)
	art.show_character(String(Save.equipped().get("char", "")))
	header("Training")
	var v := T.vbox(28)
	var sc := T.scroll(v)
	body(980).add_child(sc)
	v.add_child(T.paragraph("You can also change these in the pause menu.", 900))
	var panel: PanelContainer = Panel2.make(Form.new(), &"top", Vector2(28, 24))
	v.add_child(panel)
	_start = Btn.make("Choose characters", &"primary", func() -> void: App.goto(&"select", {"mode": "training", "slots": 1, "difficulty": App.training_options["difficulty"]}))
	_start.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var pad := MarginContainer.new()
	pad.add_theme_constant_override(&"margin_left", 8)
	pad.add_theme_constant_override(&"margin_top", 6)
	pad.add_theme_constant_override(&"margin_bottom", 10)
	pad.add_child(_start)
	v.add_child(pad)
	footer([[&"nav", "Move"], [&"nav_h", "Change"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])


func first_focus() -> Control:
	return _start
