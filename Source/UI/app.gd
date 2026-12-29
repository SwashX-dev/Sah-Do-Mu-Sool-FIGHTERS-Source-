extends Node
## Screen router and shell services: transitions, focus memory, back handling, toasts, modal dialogs,
## loading, pause menu, match start and the online flow. Screens are res://UI/Screens/<id>.tscn.
##
## A screen root script has `enter(args: Dictionary)` and `leave()`. Optional members the router reads:
##   var bg: StringName            "title", "menu", "dim" or "none": which living background sits behind it
##   var keep_history := false     true for screens that back() must never return to
##   func first_focus() -> Control the control that takes focus on the first visit
##   func handle_back() -> bool    true when the screen handled back itself

signal screen_changed(id: StringName)
## true = gamepad, false = keyboard or mouse. Prompt glyphs follow this.
signal device_kind_changed(gamepad: bool)
signal match_ended(result: Dictionary)
signal training_options_changed(options: Dictionary)

const T := preload("res://UI/theme/ui_theme.gd")
# These are referenced by several screens. Hold one main-thread instance so
# concurrent screen loads cannot race while populating Godot's resource cache.
const SHELL_ART := [
	preload("res://UI/theme/brush.gdshader"),
	preload("res://UI/theme/breathe.gdshader"),
	preload("res://Assets/VFX/fx.png"),
]
const SCREEN_DIR := "res://UI/Screens/%s.tscn"
const Bank := preload("res://Scripts/match/sprite_bank.gd")
const MATCH_SCENE := "res://Scripts/match/match_view.tscn"
const LOCAL_SESSION := "res://Scripts/match/local_session.gd"
## Fallback targets when there is no history.
const PARENT: Dictionary = {
	&"minigames": &"menu", &"profile": &"menu", &"achievements": &"menu",
	&"events": &"menu", &"redeem": &"shop", &"gifts": &"menu",
	&"boss": &"menu", &"mastery": &"menu", &"social": &"menu", &"voice": &"menu",
	&"story": &"menu", &"creator": &"menu", &"friends": &"menu",
	&"coop": &"menu", &"endless": &"menu", &"endless_run": &"endless", &"map_vote": &"lobby", &"dojo_hub": &"menu", &"story_match": &"story",
	&"daily": &"menu", &"patch_notes": &"menu",
	&"menu": &"title", &"online": &"menu", &"lobby": &"online", &"select": &"menu", &"results": &"menu",
	&"collection": &"menu", &"crates": &"menu", &"training": &"menu", &"stats": &"menu", &"settings": &"menu",
	&"credits": &"settings", &"shop": &"menu", &"tutorial": &"menu", &"lounge": &"menu", &"battle": &"menu",
}

var current: StringName = &""
var screen: Control = null
## Set while a match runs.
var match_view: Node = null
var match_cfg: Dictionary = {}
## Keys of match_view.set_training(), plus "difficulty" for a computer opponent (applies from the next match).
var training_options: Dictionary = {
	"dummy": "stand", "difficulty": "normal", "infinite_health": false, "hitboxes": false, "frame_data": false,
	"refill_ultimate": true,
}

var _mobile: Node
var _host: Control = null
var _backdrop: Control = null
var _overlay: CanvasLayer = null
var _modal_layer: CanvasLayer = null
var _wipe: ColorRect = null
var _loading: Control = null
var _toasts: VBoxContainer = null
var _modals: Array[Control] = []
var _pause: Control = null
var _history: Array = [] ## [id, args]
var _focus_memory: Dictionary = {}
var _args: Dictionary = {}
var _busy := false
var _queued: Array = []
var _gamepad := false
var _pad_ps := false
var _match_online := false
var _match_over := false
var _nav_sound_at := 0
var _kept: Array[Resource] = []
var _pause_frame := -1
var _pause_closed_at := -1000


func _exit_tree() -> void:
	T.release_resources()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if T.mobile:
		get_tree().quit_on_go_back = false
		_mobile = load("res://UI/mobile/navigation.gd").new()
		add_child(_mobile)
	_setup_actions()
	if Controls.has_method(&"apply_menu_bindings"):
		Controls.call(&"apply_menu_bindings")
	Net.match_starting.connect(_on_match_starting)
	Net.arena_vote_opened.connect(func(_vote: Dictionary) -> void: goto(&"map_vote"))
	Net.match_aborted.connect(_on_match_aborted)
	Net.peer_left.connect(_on_peer_left)
	Net.room_error.connect(_on_room_error)
	Net.loadout_rejected.connect(func(_kind: String, message: String) -> void: toast(message, &"error"))
	Net.returned_to_lobby.connect(_on_returned_to_lobby)
	Settings.changed.connect(_on_setting_changed)
	if Controls.has_signal(&"pause_pressed"):
		Controls.connect(&"pause_pressed", _on_pause_pressed)
	if Controls.has_signal(&"device_lost"):
		Controls.connect(&"device_lost", func(slot: int) -> void:
			if match_view != null and not _match_over:
				open_pause()
				toast("Player %d: controller disconnected." % (slot + 1), &"error"))


# ---- Input ----

## Menus use Godot's ui_* actions plus these. Added in code so they never collide with remapped fight controls.
func _setup_actions() -> void:
	_bind(&"ui_accept", [], [JOY_BUTTON_A])
	_bind(&"ui_cancel", [], [JOY_BUTTON_B])
	_bind(&"ui_up", [KEY_W], [JOY_BUTTON_DPAD_UP])
	_bind(&"ui_down", [KEY_S], [JOY_BUTTON_DPAD_DOWN])
	_bind(&"ui_left", [KEY_A], [JOY_BUTTON_DPAD_LEFT])
	_bind(&"ui_right", [KEY_D], [JOY_BUTTON_DPAD_RIGHT])
	_bind(&"menu_alt", [KEY_R], [JOY_BUTTON_X])
	_bind(&"menu_extra", [KEY_F], [JOY_BUTTON_Y])
	_bind(&"menu_tab_prev", [KEY_Q, KEY_PAGEUP], [JOY_BUTTON_LEFT_SHOULDER])
	_bind(&"menu_tab_next", [KEY_E, KEY_PAGEDOWN], [JOY_BUTTON_RIGHT_SHOULDER])
	_bind(&"menu_pause", [KEY_ESCAPE], [JOY_BUTTON_START])


func _bind(action: StringName, keys: Array, buttons: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.5)
	for k: Key in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		if not InputMap.action_has_event(action, e):
			InputMap.action_add_event(action, e)
	for b: JoyButton in buttons:
		var j := InputEventJoypadButton.new()
		j.button_index = b
		j.device = -1
		if not InputMap.action_has_event(action, j):
			InputMap.action_add_event(action, j)


func using_gamepad() -> bool:
	return _gamepad


func gamepad_is_playstation() -> bool:
	return _pad_ps


func _input(e: InputEvent) -> void:
	var pad := _gamepad
	if e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf((e as InputEventJoypadMotion).axis_value) > 0.5):
		pad = true
		var n := Input.get_joy_name(e.device).to_lower()
		_pad_ps = n.contains("ps4") or n.contains("ps5") or n.contains("dualsense") or n.contains("dualshock") or n.contains("playstation") or n.contains("sony")
	elif e is InputEventKey or e is InputEventMouseButton or (e is InputEventMouseMotion and (e as InputEventMouseMotion).relative.length_squared() > 9.0):
		pad = false
	if pad != _gamepad:
		_gamepad = pad
		device_kind_changed.emit(pad)
	if _busy and (e is InputEventKey or e is InputEventJoypadButton or e is InputEventMouseButton):
		get_viewport().set_input_as_handled()
		return
	# Navigation with nothing focused: put focus back instead of dropping the key press.
	if match_view == null or _pause != null or not _modals.is_empty():
		for a: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_accept", &"ui_focus_next"]:
			if e.is_action_pressed(a) and get_viewport().gui_get_focus_owner() == null and _restore_focus():
				if a != &"ui_accept":
					get_viewport().set_input_as_handled()
				return


func _notification(what: int) -> void:
	if _mobile == null:
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not _busy:
		_mobile.go_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_mobile.cancel_touch()


func _unhandled_input(e: InputEvent) -> void:
	if _busy or e.is_echo() or _pause_frame == Engine.get_process_frames():
		return
	if match_view != null and _pause == null and _modals.is_empty():
		if e.is_action_pressed(&"menu_pause"):
			get_viewport().set_input_as_handled()
			open_pause()
		return
	if e.is_action_pressed(&"ui_cancel") or (_pause != null and e.is_action_pressed(&"menu_pause")):
		get_viewport().set_input_as_handled()
		back()


## True while a dialog, the pause menu or a transition has the input. Screens check this in _unhandled_input.
func is_blocked() -> bool:
	return _busy or not _modals.is_empty()


## Keeps preloaded scenes in memory so the first visit of a screen is instant.
func keep_loaded(list: Array[Resource]) -> void:
	_kept = list


# ---- Host ----

## Called by UI/Main.tscn. Without it (tests, single scenes) the router builds a host on first use.
func attach(host: Control) -> void:
	_host = host
	_build()


func _ensure() -> void:
	if _host != null and is_instance_valid(_host):
		return
	var h := Control.new()
	h.name = "ScreenHost"
	T.full(h)
	get_tree().root.add_child(h)
	attach(h)


func _build() -> void:
	_host.theme = T.theme()
	if _overlay != null:
		return
	_modal_layer = CanvasLayer.new()
	_modal_layer.layer = 90
	add_child(_modal_layer)
	_overlay = CanvasLayer.new()
	_overlay.layer = 100
	add_child(_overlay)
	_wipe = ColorRect.new()
	_wipe.color = Color.WHITE
	T.full(_wipe)
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe.visible = false
	var m := ShaderMaterial.new()
	m.shader = load("res://UI/theme/ink_wipe.gdshader")
	m.set_shader_parameter(&"noise_tex", T.noise())
	_wipe.material = m
	_overlay.add_child(_wipe)
	_loading = (load("res://UI/widgets/loading_view.gd") as GDScript).new()
	_loading.visible = false
	_overlay.add_child(_loading)
	_toasts = T.vbox(10)
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toasts.offset_right = -T.MARGIN_X
	_toasts.offset_top = 150
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_overlay.add_child(_toasts)
	get_viewport().gui_focus_changed.connect(_on_focus_changed)


func _on_focus_changed(_c: Control) -> void:
	# One quiet tick per navigation step, not for focus set by the program.
	var now := Time.get_ticks_msec()
	if _busy or now - _nav_sound_at < 45:
		return
	for a: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev"]:
		if Input.is_action_pressed(a):
			_nav_sound_at = now
			AudioDirector.play_ui(&"move")
			return


# ---- Navigation ----

func goto(id: StringName, args: Dictionary = {}) -> void:
	_ensure()
	if _busy:
		_queued = [id, args, false]
		return
	await _change(id, args, false)


func back() -> void:
	if not _modals.is_empty():
		var top := _modals[-1]
		if top.has_method(&"cancel"):
			top.call(&"cancel")
		return
	if _pause != null:
		close_pause()
		return
	if _busy or screen == null:
		return
	if screen.has_method(&"handle_back") and bool(screen.call(&"handle_back")):
		return
	AudioDirector.play_ui(&"back")
	if not _history.is_empty():
		var h: Array = _history.pop_back()
		# A room can disappear while the editor is open. Keep the draft until
		# the player chooses how to leave, then avoid a stale online cursor.
		if current == &"creator" and h[0] == &"select" and h[1].get("mode") == "online" and Net.state == Net.S.OFFLINE:
			clear_history()
			await _change(&"online", {}, true)
			return
		await _change(h[0], h[1], true)
	elif PARENT.has(current):
		await _change(PARENT[current], {}, true)


## Drops the back history, for example after a match.
func clear_history() -> void:
	_history.clear()


func _change(id: StringName, args: Dictionary, going_back: bool) -> void:
	# Room codes, invitations and history can all lead back to the same room.
	if id == &"lobby" and Net.lobby.has("coop"):
		id = &"coop"
		args = {"mode": Net.lobby.coop.mode}
	var path := SCREEN_DIR % id
	if not ResourceLoader.exists(path):
		push_warning("Screen not available: %s" % id)
		toast("This screen is not available.", &"error")
		return
	_busy = true
	var first := screen == null and match_view == null
	if screen != null:
		_remember_focus()
		if not going_back and id != current:
			var keep: Variant = screen.get(&"keep_history")
			if not (keep is bool and keep):
				_push_history(id)
	# Preload while the ink covers the screen. The loading view only shows when that takes a while.
	ResourceLoader.load_threaded_request(path)
	if not first:
		await _cover()
	_close_screen()
	_end_match_view()
	var packed: PackedScene = await _wait_load(path)
	if packed == null:
		_busy = false
		await _reveal()
		toast("This screen could not be loaded.", &"error")
		return
	screen = packed.instantiate() as Control
	T.full(screen)
	screen.theme = T.theme()
	current = id
	_args = args
	_host.add_child(screen)
	if _mobile != null:
		_mobile.fit(screen)
	# Screens may choose their background in _ready, so it is read after they enter the tree.
	var bg: Variant = screen.get(&"bg")
	_set_backdrop(StringName(bg) if bg != null else &"menu")
	if screen.has_method(&"enter"):
		screen.call(&"enter", args)
	screen_changed.emit(id)
	await get_tree().process_frame
	_busy = false
	# A remembered row would override the mission or reward selected by a direct link.
	if not going_back and (id in [&"story", &"creator", &"friends"] or (id != &"menu" and not args.is_empty())):
		_focus_memory.erase(id)
	_restore_focus()
	if first:
		_wipe.visible = false
	else:
		await _reveal()
	await _follow_queued_change()


func _follow_queued_change() -> void:
	if not _queued.is_empty():
		var q := _queued
		_queued = []
		await _change(q[0], q[1], q[2])


func _push_history(target: StringName) -> void:
	for i in _history.size():
		if _history[i][0] == target:
			_history.resize(i)
			return
	var resume := _args.duplicate()
	if current == &"online":
		# Back must never accept the same invitation twice.
		resume.erase("join")
	if target == &"creator" and screen.has_method(&"creator_return_args"):
		resume = screen.call(&"creator_return_args", resume)
	_history.append([current, resume])
	if _history.size() > 12:
		_history.pop_front()


func _close_screen() -> void:
	if screen == null:
		return
	if screen.has_method(&"leave"):
		screen.call(&"leave")
	_host.remove_child(screen)
	screen.queue_free()
	screen = null


## Living background shared by screens, so it keeps moving while the content changes.
func _set_backdrop(kind: StringName) -> void:
	if kind == &"none":
		if _backdrop != null:
			_backdrop.queue_free()
			_backdrop = null
		return
	if _backdrop == null:
		_backdrop = (load("res://UI/widgets/living_bg.gd") as GDScript).new()
		_host.add_child(_backdrop)
		_host.move_child(_backdrop, 0)
	_backdrop.call(&"set_kind", kind)


# ---- Focus memory ----

func _remember_focus() -> void:
	var f := get_viewport().gui_get_focus_owner()
	if f == null or screen == null or not screen.is_ancestor_of(f):
		return
	# Child positions, not node names: generated names differ each time a screen is built.
	var path: Array[int] = []
	var n: Node = f
	while n != screen:
		path.push_front(n.get_index())
		n = n.get_parent()
	_focus_memory[current] = path


func _remembered_focus() -> Control:
	var n: Node = screen
	for i: int in _focus_memory.get(current, []):
		if i >= n.get_child_count():
			return null
		n = n.get_child(i)
	return n as Control if n != screen else null


func _restore_focus() -> bool:
	if not _modals.is_empty():
		return _focus_first(_modals[-1])
	if _pause != null:
		return _focus_first(_pause)
	if screen == null:
		return false
	var c := _remembered_focus()
	if not _can_focus(c) and screen.has_method(&"first_focus"):
		c = screen.call(&"first_focus") as Control
	if _can_focus(c):
		c.grab_focus()
		return true
	return _focus_first(screen)


func _can_focus(c: Control) -> bool:
	return c != null and is_instance_valid(c) and c.is_inside_tree() and c.is_visible_in_tree() and c.focus_mode == Control.FOCUS_ALL and not (c is BaseButton and (c as BaseButton).disabled)


func _focus_first(root: Node) -> bool:
	if root.has_method(&"first_focus"):
		var f := root.call(&"first_focus") as Control
		if _can_focus(f):
			f.grab_focus()
			return true
	for c in root.get_children():
		if c is Control and _can_focus(c as Control):
			(c as Control).grab_focus()
			return true
		if _focus_first(c):
			return true
	return false


# ---- Transition ----

func _wipe_to(param: String, seconds: float) -> void:
	var m := _wipe.material as ShaderMaterial
	var tw := create_tween()
	if T.reduced_motion():
		_wipe.modulate.a = 0.0 if param == "cover" else 1.0
		m.set_shader_parameter(&"cover", 1.0)
		m.set_shader_parameter(&"reveal", 0.0)
		tw.tween_property(_wipe, "modulate:a", 1.0 if param == "cover" else 0.0, 0.14)
	else:
		_wipe.modulate.a = 1.0
		tw.tween_property(m, "shader_parameter/" + param, 1.0, seconds).from(0.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished


func _cover() -> void:
	(_wipe.material as ShaderMaterial).set_shader_parameter(&"reveal", 0.0)
	(_wipe.material as ShaderMaterial).set_shader_parameter(&"cover", 0.0)
	_wipe.visible = true
	await _wipe_to("cover", 0.34)


func _reveal() -> void:
	await _wipe_to("reveal", 0.38)
	_wipe.visible = false


func _wait_load(path: String) -> PackedScene:
	var progress: Array = []
	var started := Time.get_ticks_msec()
	while true:
		var st := ResourceLoader.load_threaded_get_status(path, progress)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			break
		if st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_loading.visible = false
			return null
		if Time.get_ticks_msec() - started > 250:
			_loading.visible = true
			_loading.call(&"set_progress", float(progress[0]) if not progress.is_empty() else 0.0)
		await get_tree().process_frame
	_loading.visible = false
	return ResourceLoader.load_threaded_get(path) as PackedScene


# ---- Toasts and dialogs ----

## kind: &"info", &"error", &"reward"
func toast(text: String, kind: StringName = &"info") -> void:
	_ensure()
	var t: Control = (load("res://UI/widgets/toast.gd") as GDScript).new()
	t.call(&"setup", text, kind)
	_toasts.add_child(t)
	while _toasts.get_child_count() > 3:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	if kind == &"error":
		AudioDirector.play_ui(&"error")


## Shows any control as a dialog. The control may have `cancel()` for back. Close it with close_modal().
func push_modal(c: Control) -> void:
	_ensure()
	if _modals.is_empty():
		_remember_focus()
	else:
		_modals[-1].visible = false
	c.theme = T.theme()
	T.full(c)
	_modals.append(c)
	_modal_layer.add_child(c)
	if _mobile != null:
		_mobile.fit(c)
	# A room can close this dialog before the deferred call runs.
	_restore_focus.call_deferred()


func close_modal(c: Control) -> void:
	if not _modals.has(c):
		return
	_modals.erase(c)
	c.queue_free()
	if not _modals.is_empty():
		_modals[-1].visible = true
	if match_view == null or _pause != null or not _modals.is_empty():
		_restore_focus.call_deferred()


## Yes/no question. `if await App.confirm("Leave room?", "..", "Leave"): ...`
func confirm(title: String, text: String, yes: String = "OK", no: String = "Cancel") -> bool:
	var d: Control = (load("res://UI/widgets/modal.gd") as GDScript).new()
	d.call(&"setup", title, text, [[yes, true, &"primary"], [no, false, &"secondary"]] if no != "" else [[yes, true, &"primary"]])
	push_modal(d)
	var answer: Variant = await Signal(d, &"answered")
	close_modal(d)
	return answer == true


func alert(title: String, text: String, ok: String = "OK") -> void:
	await confirm(title, text, ok, "")


# ---- Pause ----

func open_pause() -> void:
	if match_view == null or _pause != null or _match_over:
		return
	AudioDirector.play_ui(&"confirm")
	_pause_frame = Engine.get_process_frames()
	_pause = (load("res://UI/widgets/pause_menu.gd") as GDScript).new()
	_pause.theme = T.theme()
	T.full(_pause)
	_modal_layer.add_child(_pause)
	if _mobile != null:
		_mobile.fit(_pause)
	_pause.call(&"setup", match_cfg, _match_online, match_view)
	if _match_online:
		Controls.release_all()
		match_view.set(&"menu_has_input", true)
	# An online match keeps running for both players. The menu owns Esc and Start while it is open.
	_pause_match(true)
	match_view.set_process_unhandled_input(false)
	_restore_focus.call_deferred()


func close_pause() -> void:
	if _pause == null:
		return
	_pause.queue_free()
	_pause = null
	_pause_frame = Engine.get_process_frames()
	_pause_closed_at = Time.get_ticks_msec()
	if match_view != null:
		_pause_match(false)
		# Wait a frame, so the key that closed the menu does not open it again.
		get_tree().process_frame.connect(_give_input_back, CONNECT_ONE_SHOT)
	var f := get_viewport().gui_get_focus_owner()
	if f != null:
		f.release_focus()


## Controls reports the press on the next simulated tick, which can be after the same key closed the menu.
func _on_pause_pressed(_slot: int) -> void:
	if Time.get_ticks_msec() - _pause_closed_at > 250:
		open_pause()


func _give_input_back() -> void:
	if match_view != null and _pause == null:
		if _match_online:
			Controls.release_all()
			match_view.set(&"menu_has_input", false)
		match_view.set_process_unhandled_input(true)


func _pause_match(on: bool) -> void:
	if match_view == null or _match_online:
		return
	if match_view.has_method(&"set_paused"):
		match_view.call(&"set_paused", on)
	else:
		get_tree().paused = on


# ---- Matches ----

func start_match(cfg: Dictionary, session: RefCounted = null) -> void:
	_ensure()
	while _busy:
		await get_tree().process_frame
	var online := String(cfg.get("mode", "")) == "online"
	if online and (Net.state != Net.S.IN_MATCH or session != Net.create_session()):
		return
	if not ResourceLoader.exists(MATCH_SCENE):
		toast("Matches are not available in this build.", &"error")
		return
	_busy = true
	close_pause()
	match_cfg = cfg.duplicate(true)
	var sheet_ids: Array = match_cfg.players.map(func(p: Dictionary) -> String: return str(p.char))
	Bank.prepare(sheet_ids)
	# Online rosters are already agreed, including each player's equipment.
	if not online:
		for pl: Dictionary in match_cfg["players"]:
			if pl.get("kind", "human") == "human" and not pl.has("gear"):
				pl["gear"] = Save.gear_for(pl["char"])
	# One id per match, so a reward can never be paid twice for the same result.
	if online:
		match_cfg["match_id"] = "net-%d-%d" % [int(match_cfg.get("seed", 0)), int(session.get(&"match_id"))]
	else:
		match_cfg["match_id"] = "local-%d-%d" % [int(Time.get_unix_time_from_system() * 1000.0), Time.get_ticks_usec()]
	_match_online = online
	_match_over = false
	ResourceLoader.load_threaded_request(MATCH_SCENE)
	if screen != null:
		_remember_focus()
		var keep: Variant = screen.get(&"keep_history")
		if not (keep is bool and keep):
			_push_history(&"")
	await _cover()
	_close_screen()
	_end_match_view()
	_set_backdrop(&"none")
	current = &"match"
	var packed: PackedScene = await _wait_load(MATCH_SCENE)
	while not Bank.is_prepared(sheet_ids):
		await get_tree().process_frame
	# The other player may have left or rejected the start while the screen was covered.
	if online and (Net.state != Net.S.IN_MATCH or session != Net.create_session()):
		_busy = false
		await _follow_queued_change()
		return
	if packed == null:
		_busy = false
		await _reveal()
		toast("The match could not be loaded.", &"error")
		await goto(&"menu")
		return
	if session == null and ResourceLoader.exists(LOCAL_SESSION):
		session = (load(LOCAL_SESSION) as GDScript).new()
	if match_cfg.get("mode") != "local":
		Controls.use_single_player_devices()
	match_view = packed.instantiate()
	match_view.process_mode = Node.PROCESS_MODE_PAUSABLE
	if match_view.has_signal(&"finished"):
		match_view.connect(&"finished", _on_match_finished)
	if match_view.has_signal(&"quit_requested"):
		match_view.connect(&"quit_requested", quit_match)
	if match_view.has_signal(&"pause_requested"):
		match_view.connect(&"pause_requested", open_pause)
	# The view takes its setup before it enters the tree.
	if match_view.has_method(&"setup"):
		match_view.call(&"setup", match_cfg, session)
	_host.add_child(match_view)
	if String(match_cfg.get("mode", "")) == "training" and match_view.has_method(&"set_training"):
		for key: String in training_options:
			match_view.call(&"set_training", key, training_options[key])
	screen_changed.emit(&"match")
	await get_tree().process_frame
	_busy = false
	await _reveal()
	await _follow_queued_change()


func _end_match_view() -> void:
	close_pause()
	if match_view == null:
		return
	if match_view.get_parent() != null:
		match_view.get_parent().remove_child(match_view)
	match_view.queue_free()
	match_view = null
	get_tree().paused = false
	Engine.time_scale = 1.0
	# A match camera leaves its transform on the viewport.
	get_viewport().canvas_transform = Transform2D.IDENTITY


func _on_match_finished(result: Dictionary) -> void:
	if _match_over:
		return
	_match_over = true
	close_pause()
	if match_cfg.has("coop"):
		load("res://Scripts/coop/coop_flow.gd").finish(match_view, Net.create_session(), match_cfg, result)
		return
	match_ended.emit(result)
	var award: Dictionary = {}
	if String(match_cfg.get("mode", "")) != "training":
		var previous := preload("res://Scripts/meta/achievements.gd").collection()
		award = Economy.award_match(result)
		if award.get("paid", false) and not award.get("replayed", false):
			award["achievement_before"] = previous
		award["mastery"] = load("res://Scripts/mastery/mastery.gd").award_match(result, award)
	if _match_online:
		Net.report_result(result)
	await goto(&"results", {"result": result, "award": award, "cfg": match_cfg, "online": _match_online})


## Leaves the running match. Online this ends the match for both players.
func quit_match() -> void:
	if match_view == null:
		return
	_match_over = true
	close_pause()
	if match_cfg.has("coop"):
		var mode: String = match_cfg.coop.mode
		Net.leave_room()
		clear_history()
		await goto(&"coop", {"mode": mode})
		return
	if _match_online:
		# Leaving is a loss. The view builds the final result, and leave_room tells the other player.
		if match_view.has_method(&"forfeit"):
			match_view.disconnect(&"finished", _on_match_finished)
			match_view.connect(&"finished", func(r: Dictionary) -> void: Economy.award_match(r), CONNECT_ONE_SHOT)
			match_view.call(&"forfeit", Net.local_slot())
		Net.leave_room()
		clear_history()
		await goto(&"online")
		return
	var target: StringName = &"menu"
	var args: Dictionary = {}
	while not _history.is_empty():
		var h: Array = _history.pop_back()
		if h[0] == &"battle":
			target = &"battle"
			args = {"config": match_cfg}
			break
		if h[0] in [&"select", &"menu", &"training"]:
			target = h[0]
			args = h[1]
			break
	await goto(target, args)


func set_training_option(key: String, value: Variant) -> void:
	training_options[key] = value
	training_options_changed.emit(training_options)
	if match_view != null and match_view.has_method(&"set_training"):
		match_view.call(&"set_training", key, value)


func restart_match() -> void:
	if match_view == null or _match_online:
		return
	await start_match(match_cfg)


# ---- Online flow ----

func _close_room_dialogs() -> void:
	while not _modals.is_empty():
		var m := _modals[-1]
		if m.has_method(&"cancel"):
			m.call(&"cancel")
		close_modal(m)


func _on_match_starting(cfg: Dictionary, local_slot: int) -> void:
	_close_room_dialogs()
	var with_slot := cfg.duplicate(true)
	with_slot["local_slot"] = local_slot
	await start_match(with_slot, Net.create_session())


func _on_match_aborted(reason: String) -> void:
	# A missing peer in a larger match has no single opponent to credit.
	# Never commit a partial result, pay a prize or carry a pending pause over.
	_match_over = true
	_close_room_dialogs()
	close_pause()
	clear_history()
	toast("Match ended without a result. " + ("The players lost sync." if reason == "desync" else "A player disconnected."))
	if Net.state == Net.S.OFFLINE or Net.lobby.is_empty():
		await goto(&"online")
	else:
		await goto(&"lobby")


func _on_peer_left(reason: String) -> void:
	if current in [&"lounge", &"minigames"] or Net.lobby.get("lounge", false) or Net.lobby.get("minigames", false):
		return
	if Net.state == Net.S.IN_MATCH and not Net.create_session().has_begun():
		# No shared tick was played. Unwind the pending start without recording a result.
		toast("Your opponent left before the match started.")
		Net.return_to_lobby()
		return
	if match_view == null or not _match_online or _match_over:
		return
	if match_cfg.has("coop"):
		await _on_match_aborted(reason)
		return
	# A short pause, so a match that ends at the same moment keeps its real result.
	var view := match_view
	var me := Net.local_slot()
	await get_tree().create_timer(1.0).timeout
	if match_view == view and not _match_over:
		if reason in ["desync", "protocol"]:
			# Nobody's fault, so nobody wins.
			view.call(&"no_contest")
			return
		if view.has_method(&"forfeit"):
			view.call(&"forfeit", 1 - me, "forfeit" if reason == "forfeit" else "disconnect")
			return
		_match_over = true
		toast("Your opponent disconnected.", &"error")
		clear_history()
		await goto(&"lobby" if not Net.lobby.is_empty() else &"online")


func _on_room_error(kind: String, message: String) -> void:
	if current == &"lobby" and Net.state == Net.S.OFFLINE:
		_close_room_dialogs()
	if current in [&"online", &"lobby", &"map_vote", &"coop", &"lounge", &"minigames"]:
		return # Those screens show the message in place.
	if current == &"select" and _args.get("mode") == "online" and Net.state == Net.S.OFFLINE:
		clear_history()
		await goto(&"online", {"error": message, "kind": kind})
		return
	if message != "":
		toast(message, &"error")


func _on_returned_to_lobby() -> void:
	if current in [&"lounge", &"minigames", &"gifts"]:
		return
	if Net.state == Net.S.OFFLINE:
		clear_history()
		await goto(&"online")
	elif current != &"lobby" or _busy:
		clear_history()
		_history.append([&"online", {}])
		await goto(&"lobby")


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "ui_text_scale":
		if _host != null:
			_host.theme = T.theme()


func quit_game() -> void:
	if Net.state != Net.S.OFFLINE:
		Net.leave_room()
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
	get_tree().quit()
