extends HBoxContainer
## Tab strip. Q/E or the shoulder buttons switch tabs from anywhere on the screen.
## tabs.setup(["Video", "Audio"]); tabs.tab_changed.connect(func(i): ...)

const T := preload("res://UI/theme/ui_theme.gd")
const Glyph := preload("res://UI/widgets/glyph.gd")

signal tab_changed(index: int)

var current := 0
var _buttons: Array[Button] = []
var embedded := false


func _init() -> void:
	add_theme_constant_override(&"separation", 6)


func setup(names: Array, start: int = 0) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_buttons.clear()
	current = start
	if not T.mobile:
		add_child(Glyph.make(&"menu_tab_prev"))
	for i in names.size():
		var b := Button.new()
		b.text = String(names[i]).to_upper()
		b.theme = T.theme()
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if T.mobile:
			b.custom_minimum_size.y = 74
		b.add_theme_font_size_override(&"font_size", clampi(T.fs(&"h3"), 34 if T.mobile else 27, 44))
		b.add_theme_stylebox_override(&"hover", T.flat(T.INK_4, 20, 12))
		b.add_theme_stylebox_override(&"pressed", T.flat(T.RED_DEEP, 20, 12))
		b.pressed.connect(select.bind(i))
		b.draw.connect(_draw_tab.bind(b, i))
		_buttons.append(b)
		add_child(b)
	if not T.mobile:
		add_child(Glyph.make(&"menu_tab_next"))
	_paint()


func select(i: int, silent: bool = false) -> void:
	i = posmod(i, maxi(1, _buttons.size()))
	if i == current:
		return
	current = i
	_paint()
	if not silent:
		AudioDirector.play_ui(&"move")
	tab_changed.emit(current)


func _paint() -> void:
	for i in _buttons.size():
		_buttons[i].add_theme_stylebox_override(&"normal", T.flat(T.RED_DEEP if i == current else Color(T.INK_2, 0.75), 20, 12))
		_buttons[i].accessibility_description = "Selected tab" if i == current else "Tab"
		var col := T.PAPER if i == current else T.PAPER_DIM
		for n: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color"]:
			_buttons[i].add_theme_color_override(n, T.PAPER if n == &"font_hover_color" else col)
		_buttons[i].queue_redraw()


func _draw_tab(b: Button, i: int) -> void:
	if i == current:
		b.draw_rect(Rect2(0, b.size.y - 5, b.size.x, 5), T.RED_HOT)
		T.draw_stitch(b, Vector2(5, b.size.y - 3), Vector2(b.size.x - 5, b.size.y - 3), T.PAPER_DIM)


func _unhandled_input(e: InputEvent) -> void:
	# Settings can itself be the pause modal. A nested dialog hides it.
	if not is_visible_in_tree() or (App.is_blocked() and not embedded):
		return
	if e.is_action_pressed(&"menu_tab_prev"):
		select(current - 1)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(&"menu_tab_next"):
		select(current + 1)
		get_viewport().set_input_as_handled()
