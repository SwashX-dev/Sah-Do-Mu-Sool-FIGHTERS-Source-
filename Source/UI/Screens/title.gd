extends "res://UI/widgets/screen.gd"
## Title screen. Any button continues. Asks for a username on the first run.

const Lockup := preload("res://UI/widgets/title_lockup.gd")
const NamePrompt := preload("res://UI/widgets/name_prompt.gd")

var _prompt: Label
var _left := false


func _ready() -> void:
	bg = &"title"
	var v := T.vbox(40)
	v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	v.grow_vertical = Control.GROW_DIRECTION_BEGIN
	v.offset_left = T.MARGIN_X
	v.offset_bottom = -112
	v.add_child(Lockup.make(246, true))
	var start := T.hbox(18)
	var marker := T.spacer(26, 36)
	marker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	marker.draw.connect(func() -> void:
		marker.draw_colored_polygon(PackedVector2Array([Vector2(0, 2), Vector2(24, 18), Vector2(0, 34)]), T.RED_HOT))
	start.add_child(marker)
	_prompt = T.label("Tap to begin" if T.mobile else "Press any button", &"h2", T.PAPER)
	start.add_child(_prompt)
	v.add_child(start)
	add_child(v)
	var ver := T.label("Version " + Content.game_version(), &"small", T.PAPER_DIM)
	if Content.game_version() == "2.2.1":
		ver.text = "Community Polish (1/3)   /   " + ver.text
	# On the left, clear of the painted fighters.
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ver.offset_left = T.MARGIN_X
	ver.offset_bottom = -48
	add_child(ver)
	if not T.reduced_motion():
		var tw := create_tween().set_loops()
		tw.tween_property(marker, "modulate:a", 0.55, 0.95).set_trans(Tween.TRANS_SINE)
		tw.tween_property(marker, "modulate:a", 1.0, 0.95).set_trans(Tween.TRANS_SINE)


func enter(_args: Dictionary) -> void:
	AudioDirector.play_music(&"menu")


## Esc continues too. Leaving the game is in the menu.
func handle_back() -> bool:
	_continue()
	return true


func _unhandled_input(e: InputEvent) -> void:
	if App.is_blocked() or not e.is_pressed() or e.is_echo():
		return
	if e is InputEventKey or e is InputEventMouseButton or e is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		_continue()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.is_pressed():
		_continue()


func _continue() -> void:
	if _left or App.is_blocked():
		return
	_left = true
	AudioDirector.play_ui(&"confirm")
	if NamePrompt.needed():
		await NamePrompt.open(true)
	App.goto(&"menu")
