extends Node
## Mobile routes one finger to menu controls. Touch input for a fight is
## owned by Controls, independently of UI focus and mouse emulation.

const DESIGN := Vector2(1920, 1080)
const DRAG := 20.0
const Pad := preload("res://UI/mobile/touch_controls.gd")
const SliderRow := preload("res://UI/widgets/slider.gd")
var _finger := -1
var _origin := Vector2.ZERO
var _last := Vector2.ZERO
var _surface: Control
var _list: ScrollContainer
var _dragging := false
var _mouse_down := false
var _speed := Vector2.ZERO
var _stamp := 0
var _ime_root: Control
var _ime_lift := 0.0
var _insets := Rect2()


func _ready() -> void:
	get_viewport().size_changed.connect(_resize)
	_resize()


## Keep the full bleed background, but never put interactive content behind
## the camera or navigation bar. Safe area is reported in physical pixels.
static func design_rect(canvas: Vector2, pixels: Vector2, safe: Rect2) -> Rect2:
	return Pad.canvas_safe_rect(canvas, Rect2(Vector2.ZERO, pixels), safe)


func _resize() -> void:
	cancel_touch()
	_insets = Pad.safe_rect(get_viewport())
	_ime_lift = 0
	for root: Control in [App.screen, App._pause] + App._modals:
		if is_instance_valid(root):
			fit(root)


func fit(root: Control) -> void:
	if not _insets.has_area():
		return
	# Never resize a live match camera. Its HUD and controls have their own safe area.
	if root == App.screen and App.current in [&"story_match", &"endless_run"]:
		var hud := root.get(&"_hud_box") as Control
		if hud:
			hud.position = _insets.position + Vector2(28, 24 if App.current == &"story_match" else 64)
		return
	var k := minf(1.0, minf(_insets.size.x / DESIGN.x, _insets.size.y / DESIGN.y))
	root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.scale = Vector2.ONE * k
	root.position = _insets.position
	root.size = (_insets.size / k).ceil()


func _top() -> Control:
	if not App._modals.is_empty():
		return App._modals.back()
	if App._pause != null:
		return App._pause
	return App.screen


func _in_game() -> bool:
	var touch: Node = Controls.get(&"touch")
	return touch != null and touch.in_game()


func go_back() -> void:
	cancel_touch()
	if not OS.has_feature("web") and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) and DisplayServer.virtual_keyboard_get_height() > 0:
		DisplayServer.virtual_keyboard_hide()
		var f := get_viewport().gui_get_focus_owner()
		if f is LineEdit:
			f.release_focus()
		return
	if App._modals.is_empty() and App._pause == null:
		if _in_game():
			Controls.get(&"touch").pause_game()
			return
		if App.match_view != null:
			App.open_pause()
			return
		if App.current == &"title":
			if OS.has_feature("web"):
				return
			if await App.confirm("Exit game?", "Close FIGHTERS and return to Android?", "Exit", "Stay"):
				App.quit_game()
			return
	App.back()


func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton and e.pressed:
		cancel_touch()
	if e is InputEventScreenTouch:
		if e.pressed and not e.canceled:
			if _finger >= 0 or App._busy or _top() == null or not _insets.has_point(e.position):
				return
			if _in_game() and (App.current != &"creator" or e.position.y > _insets.position.y + 160.0):
				return
			_surface = _top()
			_finger = e.index
			_origin = e.position
			_last = _origin
			_list = _scroll_under(_surface, _origin)
			_dragging = false
			_speed = Vector2.ZERO
			_stamp = Time.get_ticks_msec()
		elif e.index == _finger:
			if e.canceled or not _valid() or not _insets.has_point(e.position):
				cancel_touch()
				return
			# Some custom rows act on mouse-down. Wait until a tap is
			# confirmed, including when the OS coalesces all drag events.
			if not _dragging and not _mouse_down and e.position.distance_to(_origin) < DRAG:
				_press(_origin)
			if _mouse_down:
				_button(e.position, false)
			_finger = -1
			_surface = null
			if Time.get_ticks_msec() - _stamp > 90:
				_speed = Vector2.ZERO
	elif e is InputEventScreenDrag and e.index == _finger:
		if not _valid():
			cancel_touch()
			return
		_drag(e.position)


func _valid() -> bool:
	return is_instance_valid(_surface) and _top() == _surface and not App._busy


func cancel_touch() -> void:
	if _mouse_down and is_inside_tree():
		_button(Vector2(-100, -100), false)
	_finger = -1
	_surface = null
	_list = null
	_speed = Vector2.ZERO


func _scroll_under(c: Control, p: Vector2) -> ScrollContainer:
	if not c.visible:
		return null
	if c.clip_contents and not Rect2(Vector2.ZERO, c.size).has_point(c.get_global_transform_with_canvas().affine_inverse() * p):
		return null
	for child: Node in c.get_children():
		if child is Control:
			var nested := _scroll_under(child, p)
			if nested:
				return nested
	if c is ScrollContainer and (c.get_v_scroll_bar().visible or c.get_h_scroll_bar().visible):
		return c
	return null


func _drag(to: Vector2) -> void:
	var travel := to - _origin
	if not _dragging and not _mouse_down:
		if travel.length() < DRAG:
			return
		var vertical := absf(travel.y) > absf(travel.x)
		if is_instance_valid(_list) and ((_list.get_v_scroll_bar().visible and vertical) or (_list.get_h_scroll_bar().visible and not vertical)):
			_dragging = true
		else:
			# Preserve dragging sliders and selecting text. A sideways swipe
			# on a button in a vertical list must never activate the button.
			_motion(_origin, Vector2.ZERO)
			var target := get_viewport().gui_get_hovered_control()
			if target is LineEdit or target is Slider or target is SliderRow or target is ScrollBar:
				_button(_origin, true)
			else:
				cancel_touch()
				return
	if _dragging and is_instance_valid(_list):
		var now := Time.get_ticks_msec()
		var diff := (_last - to) / _list.get_global_transform_with_canvas().get_scale()
		_scroll(diff)
		_speed = _speed.lerp(diff * (1000.0 / maxf(8, now - _stamp)), 0.48).limit_length(4800)
		_stamp = now
	elif _mouse_down:
		_motion(to, to - _last)
	_last = to


func _scroll(d: Vector2) -> void:
	_list.scroll_vertical += roundi(d.y)
	_list.scroll_horizontal += roundi(d.x)


func _press(p: Vector2) -> void:
	_motion(p, Vector2.ZERO)
	var over := get_viewport().gui_get_hovered_control()
	if over is OptionButton and not over.disabled:
		_open_choices(over)
		return
	_button(p, true)
	if OS.has_feature("android") or OS.has_feature("ios") or (OS.has_feature("web") and not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD)):
		var field := get_viewport().gui_get_focus_owner() as LineEdit
		if field and field.editable and field.virtual_keyboard_enabled and field.get_global_rect().has_point(p):
			_ensure_keyboard(field)


func _ensure_keyboard(field: LineEdit) -> void:
	# A field pre-focused by a dialog may not reopen the keyboard when
	# tapped. Let the normal request finish before considering a fallback.
	await get_tree().create_timer(0.28).timeout
	if not is_instance_valid(field) or not field.has_focus() or not field.is_visible_in_tree():
		return
	var native := DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD)
	var before := field.text
	if native:
		if DisplayServer.virtual_keyboard_get_height() > 0:
			return
		var bounds := field.get_screen_transform() * Rect2(Vector2.ZERO, field.size)
		var start := field.get_selection_from_column() if field.has_selection() else field.caret_column
		var end := field.get_selection_to_column() if field.has_selection() else field.caret_column
		DisplayServer.virtual_keyboard_show(field.text, bounds, int(field.virtual_keyboard_type) as DisplayServer.VirtualKeyboardType,
			field.max_length if field.max_length else -1, start, end)
		await get_tree().create_timer(0.5).timeout
	if not is_instance_valid(field) or not field.has_focus() or not field.is_visible_in_tree() or field.text != before:
		return
	if not native or DisplayServer.virtual_keyboard_get_height() <= 0:
		_open_keyboard(field)


func _open_keyboard(field: LineEdit) -> void:
	var panel := preload("res://UI/mobile/keyboard.gd").new()
	panel.build(field)
	App.push_modal(panel)
	var apply: Variant = await panel.answered
	App.close_modal(panel)
	if apply == true and is_instance_valid(field) and field.is_visible_in_tree() and field.editable:
		if field.text != panel.draft.text:
			field.text = panel.draft.text
			field.caret_column = panel.draft.caret_column
			field.text_changed.emit(field.text)
	panel.draft.clear()


func _motion(p: Vector2, delta: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = p
	ev.global_position = p
	ev.relative = delta
	if _mouse_down:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(ev, true)


func _button(p: Vector2, down: bool) -> void:
	_mouse_down = down
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = p
	ev.global_position = p
	ev.pressed = down
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	get_viewport().push_input(ev, true)


func _process(delta: float) -> void:
	if _finger < 0 and _speed.length_squared() > 900 and is_instance_valid(_list) and _list.is_visible_in_tree() and _top() != null and _top().is_ancestor_of(_list):
		_scroll(_speed * delta)
		_speed *= exp(-6.8 * delta)
	_keyboard()


## Keep the entire focused field above the IME. Use the actual keyboard height
## so floating and hardware keyboards do not displace the page.
func _keyboard() -> void:
	# Safari resizes its visual viewport. Godot Web supports keyboard input
	# but doesn't implement virtual_keyboard_get_height().
	if OS.has_feature("web"):
		return
	var top := _top()
	var field := get_viewport().gui_get_focus_owner() as LineEdit
	if top != _ime_root or field == null:
		if is_instance_valid(_ime_root) and _ime_lift > 0:
			_ime_root.position.y += _ime_lift
		_ime_lift = 0
		_ime_root = top
	if top == null or field == null or not top.is_ancestor_of(field):
		return
	var height := DisplayServer.virtual_keyboard_get_height() if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0
	var lift := 0.0
	if height > 0:
		var bottom := (field.get_global_transform_with_canvas() * field.size).y + _ime_lift
		var usable := get_viewport().get_visible_rect().size.y * (1.0 - float(height) / maxf(1.0, get_window().size.y))
		lift = maxf(0.0, bottom + 30 - usable)
	if not is_equal_approx(lift, _ime_lift):
		top.position.y += _ime_lift - lift
		_ime_lift = lift


## A native popup is a separate Window and would swallow touch events before
## the main viewport. Keep long shop, gift and crate lists inside a modal.
func _open_choices(option: OptionButton) -> void:
	var dialog := preload("res://UI/widgets/modal.gd").new()
	dialog.setup("Choose an option", "", [["Cancel", false]], 900)
	var choices := preload("res://UI/theme/ui_theme.gd").vbox(8)
	var scroll := preload("res://UI/theme/ui_theme.gd").scroll(choices)
	scroll.custom_minimum_size.y = minf(590, option.item_count * 100)
	dialog.content.add_child(scroll)
	# A gift recipient or token can disappear while this dialog is open.
	var snapshot := []
	for i in option.item_count:
		var label := option.get_item_text(i)
		snapshot.append([label, option.get_item_metadata(i)])
		var button := preload("res://UI/widgets/button.gd").make(label, &"primary" if i == option.selected else &"secondary", dialog._answer.bind(i))
		button.disabled = option.is_item_disabled(i)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size.y = 92
		choices.add_child(button)
		if i == option.selected and not button.disabled:
			dialog._first = button
	App.push_modal(dialog)
	var picked: Variant = await dialog.answered
	App.close_modal(dialog)
	if not picked is int or not is_instance_valid(option) or option.disabled or not option.is_visible_in_tree():
		return
	var index := int(picked)
	if index >= option.item_count or option.is_item_disabled(index) or snapshot[index] != [option.get_item_text(index), option.get_item_metadata(index)]:
		App.toast("The list changed. Please choose again.")
		return
	option.select(index)
	option.item_selected.emit(index)
