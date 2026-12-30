extends HBoxContainer
## Key prompts at the bottom of a screen. bar.set_prompts([[&"ui_accept", "Select"], [&"ui_cancel", "Back", callable]])
## An entry with a callable can also be clicked.

const T := preload("res://UI/theme/ui_theme.gd")
const Glyph := preload("res://UI/widgets/glyph.gd")


func _init() -> void:
	add_theme_constant_override(&"separation", 14 if T.mobile else 30)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_prompts(list: Array) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	if T.mobile:
		_touch_actions(list)
		return
	for p: Array in list:
		var h := T.hbox(12)
		h.add_child(Glyph.make(p[0]))
		var l := T.label(String(p[1]), &"small", T.PAPER_DIM)
		l.add_theme_font_override(&"font", T.font(&"strong"))
		l.add_theme_font_size_override(&"font_size", clampi(T.fs(&"small"), 21, 28))
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(l)
		if p.size() > 2:
			h.mouse_filter = Control.MOUSE_FILTER_STOP
			h.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var cb: Callable = p[2]
			h.gui_input.connect(func(e: InputEvent) -> void:
				var b := e as InputEventMouseButton
				if b != null and b.pressed and b.button_index == MOUSE_BUTTON_LEFT:
					cb.call())
			h.mouse_entered.connect(func() -> void: l.add_theme_color_override(&"font_color", T.PAPER))
			h.mouse_exited.connect(func() -> void: l.add_theme_color_override(&"font_color", T.PAPER_DIM))
		add_child(h)


## On a phone, the footer is an action bar. Never require a hardware key
## to reach a shortcut. The active item keeps focus while its action runs.
func _touch_actions(list: Array) -> void:
	for p: Array in list:
		var key := StringName(p[0])
		if p.size() < 3 and key not in [&"menu_alt", &"menu_extra", &"menu_tab_next", &"menu_tab_prev", &"ui_cancel", &"menu_pause"]:
			continue
		var b := Button.new()
		b.text = str(p[1])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(172, 74)
		b.theme = T.theme()
		b.add_theme_font_size_override(&"font_size", clampi(T.fs(&"button"), 30, 35))
		var primary := key == &"ui_accept"
		b.add_theme_stylebox_override(&"normal", T.outlined(T.RED if primary else T.INK_3, T.RED if primary else T.PAPER_MUTE, 2, 27, 6))
		b.add_theme_stylebox_override(&"hover", T.outlined(T.RED if primary else T.INK_4, T.PAPER_MUTE, 2, 27, 6))
		b.add_theme_stylebox_override(&"pressed", T.outlined(T.RED_DEEP, T.RED_HOT, 2, 27, 6))
		if p.size() > 2:
			var action: Callable = p[2]
			b.pressed.connect(action)
		elif key in [&"ui_cancel", &"menu_pause"]:
			b.pressed.connect(App.back)
		else:
			b.pressed.connect(_shortcut.bind(key))
		add_child(b)


func _shortcut(key: StringName) -> void:
	for down: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = key
		ev.pressed = down
		get_viewport().push_input(ev, true)
