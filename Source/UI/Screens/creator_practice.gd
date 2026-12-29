extends Control
## Local training in an isolated viewport, with no match router, results or rewards.
const T = preload("res://UI/theme/ui_theme.gd")
const Tools = preload("res://UI/Screens/creator_tools.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Prompts = preload("res://UI/widgets/prompt_bar.gd")

signal finished(main_menu: bool)
var view: Node2D
var _devices: Array[Dictionary] = []
var _music: StringName
var _hold := 0
var _active := false


func start(draft: Dictionary) -> void:
	_music = AudioDirector.current_music()
	for i in Controls.MAX_SLOTS:
		_devices.append(Controls.assigned(i))
	Controls.use_single_player_devices()
	Controls.release_all()
	_active = true
	var container := SubViewportContainer.new()
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(T.full(container))
	var viewport := SubViewport.new()
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	container.add_child(viewport)
	# Match effects and their textures are only needed if the player enters practice.
	view = (load("res://Scripts/match/match_view.tscn") as PackedScene).instantiate()
	view.setup({
		"mode": "training", "arena": "dojo", "weapons": true, "ultimates": true, "time": 0,
		"stocks": 3, "seed": 17, "players": [
			{"char": draft.base, "custom": draft.duplicate(true), "name": draft.name, "gear": draft.gear.duplicate(true),
				"kind": "human", "local_slot": 0, "rarity": "standard", "team": 0},
			{"char": "kaden", "name": "Training dummy", "gear": {}, "kind": "dummy", "rarity": "standard", "team": 0},
		],
	})
	viewport.add_child(view)
	view.set_training_options({"infinite_health": true, "refill_ultimate": true, "dummy": "stand"})
	view.sim.S[C.H.PHASE] = C.Ph.FIGHT
	_reset()
	var row := T.hbox(12)
	row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	row.offset_left = 36
	row.offset_top = 24
	row.offset_right = -36
	row.offset_bottom = 86
	add_child(row)
	row.add_child(_action("Back to editor", finished.emit.bind(false)))
	row.add_child(_action("Reset & equip", _reset))
	row.add_child(_action("Main menu", finished.emit.bind(true)))
	if Controls.touch != null:
		return
	row.add_child(T.grow())
	var keys := Prompts.new()
	keys.set_prompts([[&"light", "Attack"], [&"special", "Special"], [&"ultimate", "Ultimate"], [&"menu_pause", "Back"]])
	var legend := PanelContainer.new()
	legend.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK, 0.88), 18, 8))
	row.add_child(legend)
	legend.add_child(keys)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK, 0.8), 18, 8))
	panel.position = Vector2(36, 98)
	add_child(panel)
	panel.add_child(T.label("PRACTICE    /    Unlimited ultimate    /    Hold Cancel to return", &"small", T.PAPER))


func _action(text: String, cb: Callable) -> Button:
	var b := Tools.button(text, cb)
	# Jump and attack must never activate a hidden or hovered menu button.
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_FILL
	return b


func _reset() -> void:
	view.reset_positions()
	var sim: RefCounted = view.sim
	# Equip through training state, without spending a pickup or changing the slot.
	sim.S[C.H.SIZE + C.F.WEAPON] = 1
	sim.S[C.H.SIZE + C.F.DURABILITY_MAX] = sim.loadouts[0].duration
	sim.S[C.H.SIZE + C.F.DURABILITY] = sim.loadouts[0].duration
	sim.S[C.H.SIZE + C.F.X] = -86 * C.SUB
	sim.S[C.H.SIZE + C.F.SIZE + C.F.X] = 86 * C.SUB
	sim.S[C.H.SIZE + C.F.SIZE + C.F.FACING] = -1


func _input(event: InputEvent) -> void:
	if not _active or App.is_blocked() or event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		return
	# Controls already sampled window_input. Keep gameplay events out of the menu.
	get_viewport().set_input_as_handled()
	if event.is_action_pressed(&"menu_pause") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		finished.emit(false)
	elif event.is_action_pressed(&"ui_cancel"):
		# The default Cancel button doubles as Special during a match.
		_hold = Time.get_ticks_msec()
	elif event.is_action_released(&"ui_cancel"):
		_hold = 0


func _process(_delta: float) -> void:
	if _active and _hold > 0 and Time.get_ticks_msec() - _hold >= 650:
		_hold = 0
		finished.emit(false)


func stop() -> void:
	if not _active:
		return
	_active = false
	Controls.release_all()
	for i in _devices.size():
		if not _devices[i].get("auto", false) and not _devices[i].is_empty():
			Controls.assign(i, _devices[i])
	if _music.is_empty():
		AudioDirector.stop_music()
	else:
		AudioDirector.play_music(_music)
	Engine.time_scale = 1.0


func _exit_tree() -> void:
	stop()
