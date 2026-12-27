extends HBoxContainer
## Key prompts at the bottom of a screen. bar.set_prompts([[&"ui_accept", "Select"], [&"ui_cancel", "Back", callable]])
## An entry with a callable can also be clicked.

const T := preload("res://UI/theme/ui_theme.gd")
const Glyph := preload("res://UI/widgets/glyph.gd")


func _init() -> void:
	add_theme_constant_override(&"separation", 36)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_prompts(list: Array) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	for p: Array in list:
		var h := T.hbox(12)
		h.add_child(Glyph.make(p[0]))
		var l := T.label(String(p[1]), &"small", T.PAPER_DIM)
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
