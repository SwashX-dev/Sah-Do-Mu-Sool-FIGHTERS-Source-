extends HBoxContainer
## Tab strip. Q/E or the shoulder buttons switch tabs from anywhere on the screen.
## tabs.setup(["Video", "Audio"]); tabs.tab_changed.connect(func(i): ...)

const T := preload("res://UI/theme/ui_theme.gd")
const Glyph := preload("res://UI/widgets/glyph.gd")

signal tab_changed(index: int)

var current := 0
var _buttons: Array[Button] = []


func _init() -> void:
	add_theme_constant_override(&"separation", 6)


func setup(names: Array, start: int = 0) -> void:
	for c in get_children():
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
		if T.mobile:
			b.custom_minimum_size.y = 74
		b.add_theme_font_size_override(&"font_size", T.fs(&"h3"))
		for n: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
			b.add_theme_stylebox_override(n, T.flat(Color(0, 0, 0, 0), 20, 12))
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
		var col := T.PAPER if i == current else T.PAPER_MUTE
		for n: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color"]:
			_buttons[i].add_theme_color_override(n, T.PAPER if n == &"font_hover_color" else col)
		_buttons[i].queue_redraw()


func _draw_tab(b: Button, i: int) -> void:
	if i == current:
		var side := b.get_theme_stylebox(&"normal").get_margin(SIDE_LEFT)
		b.draw_rect(Rect2(side, b.size.y - 8, b.size.x - side * 2.0, 5), T.RED)


func _unhandled_input(e: InputEvent) -> void:
	if not is_visible_in_tree() or App.is_blocked():
		return
	if e.is_action_pressed(&"menu_tab_prev"):
		select(current - 1)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(&"menu_tab_next"):
		select(current + 1)
		get_viewport().set_input_as_handled()
