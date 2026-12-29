extends Control
## Pause menu over a running match. Offline it stops the game. Online the match keeps running.

const T := preload("res://UI/theme/ui_theme.gd")
const MenuItem := preload("res://UI/widgets/menu_item.gd")
const Patch := preload("res://UI/widgets/hangul_patch.gd")
const Prompts := preload("res://UI/widgets/prompt_bar.gd")
const TrainingForm := preload("res://UI/widgets/training_form.gd")
const Modal := preload("res://UI/widgets/modal.gd")

var _list: VBoxContainer
var _online := false


func setup(cfg: Dictionary, online: bool, view: Node) -> void:
	_online = online
	var training := String(cfg.get("mode", "")) == "training"
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	g.colors = PackedColorArray([Color(T.INK, 0.97), Color(T.INK, 0.86), Color(T.INK, 0.35)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(shade)
	add_child(shade)
	var patch: Control = Patch.make(40, "사도무술", 30.0)
	patch.position = Vector2(T.MARGIN_X, -10)
	add_child(patch)
	var v := T.vbox(10)
	v.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	v.offset_left = T.MARGIN_X + (96 if T.mobile else 0)
	v.offset_right = v.offset_left + 820
	v.offset_top = 94 if T.mobile else 260
	v.offset_bottom = -60 if T.mobile else -120
	add_child(v)
	v.add_child(T.label("MATCH MENU" if online else "PAUSED", &"title"))
	if online:
		v.add_child(T.label("The match continues while this menu is open.", &"body", T.PAPER_DIM))
	v.add_child(T.spacer(0, 16))
	_list = T.vbox(0)
	v.add_child(_list)
	_add("Resume", App.close_pause)
	if training:
		_add("Training Options", _open_training)
		for e: Array in [["Reset Positions", &"reset_positions"], ["Reset Damage", &"reset_percent"]]:
			if view.has_method(e[1]):
				_add(e[0], func() -> void:
					view.call(e[1])
					App.close_pause())
	if not online:
		_add("Restart", App.restart_match)
	if online:
		_add("Room Chat", func() -> void: get_node("/root/Social").call(&"open_room"))
		_add("Voice Chat", func() -> void: get_node("/root/Voice").call(&"open_room"))
	_add("Settings", _open_settings)
	_add("Leave Match", _leave)
	if T.mobile:
		return
	var p := Prompts.new()
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	p.offset_left = T.MARGIN_X
	p.offset_top = -72
	p.offset_bottom = -32
	add_child(p)
	p.set_prompts([[&"ui_accept", "Select"], [&"ui_cancel", "Resume", App.close_pause]])


func first_focus() -> Control:
	return _list.get_child(0) as Control


func _add(text: String, action: Callable) -> void:
	var item := MenuItem.make(text, "", action)
	if T.mobile:
		item.custom_minimum_size.y = 90
	_list.add_child(item)


func _open_training() -> void:
	var m := Modal.new()
	m.setup("Training options", "", [["Done", true, &"primary"]], 940)
	var form := TrainingForm.new()
	m.content.add_child(form)
	App.push_modal(m)
	await m.answered
	App.close_modal(m)


func _open_settings() -> void:
	var s := (load("res://UI/Screens/settings.tscn") as PackedScene).instantiate() as Control
	s.set(&"embedded", true)
	App.push_modal(s)
	await Signal(s, &"answered")
	App.close_modal(s)


func _leave() -> void:
	var text := "This counts as a loss, and the other player is told that you left." if _online else "The result is not saved."
	if await App.confirm("Leave this match?", text, "Leave", "Stay"):
		App.quit_match()
