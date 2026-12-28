extends RefCounted
## Lounge typography and reusable controls. All sizes are in the shell's 1920px canvas.

const T := preload("res://UI/theme/ui_theme.gd")
const INK := Color("110c10")
const PANEL := Color("21161c")
const VELVET := Color("591f32")
const GOLD := Color("dfba76")
const GOLD_DIM := Color("8b6b45")
const PAPER := Color("f5ebda")
const MUTED := Color("baaaa0")
const GREEN := Color("a8c8b1")


static func box(color: Color = PANEL, border: Color = Color("49343b"), pad: int = 20, radius: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


static func label(value: String, pixels: int = 24, color: Color = PAPER, font_id: StringName = &"body") -> Label:
	var l := Label.new()
	l.text = value
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override(&"font", T.font(font_id))
	l.add_theme_font_size_override(&"font_size", T.scaled(pixels))
	l.add_theme_color_override(&"font_color", color)
	return l


static func paragraph(value: String, pixels: int = 24, color: Color = MUTED) -> Label:
	var l := label(value, pixels, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func button(value: String, action: Callable = Callable(), primary: bool = false) -> Button:
	var b := Button.new()
	b.text = value
	b.custom_minimum_size = Vector2(0, 54)
	b.add_theme_font_override(&"font", T.font(&"strong"))
	b.add_theme_font_size_override(&"font_size", T.scaled(23))
	b.add_theme_color_override(&"font_color", INK if primary else PAPER)
	b.add_theme_color_override(&"font_hover_color", INK if primary else PAPER)
	b.add_theme_color_override(&"font_pressed_color", INK if primary else PAPER)
	b.add_theme_color_override(&"font_focus_color", INK if primary else PAPER)
	b.add_theme_color_override(&"font_hover_pressed_color", INK if primary else PAPER)
	b.add_theme_color_override(&"font_disabled_color", Color("746b67"))
	b.add_theme_stylebox_override(&"normal", box(GOLD if primary else PANEL, GOLD if primary else Color("59424a"), 14, 8))
	b.add_theme_stylebox_override(&"hover", box(Color("f4ce87") if primary else Color("38252e"), GOLD, 14, 8))
	b.add_theme_stylebox_override(&"pressed", box(Color("b38d53") if primary else VELVET, GOLD_DIM, 14, 8))
	b.add_theme_stylebox_override(&"disabled", box(Color("1b1419"), Color("352a30"), 14, 8))
	var focus := box(Color(0, 0, 0, 0), PAPER, 14, 8)
	focus.set_border_width_all(3)
	b.add_theme_stylebox_override(&"focus", focus)
	if action.is_valid():
		b.pressed.connect(action)
	return b


static func panel(child: Control, padding: int = 24) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override(&"panel", box(Color(PANEL, 0.97), Color("49343b"), padding))
	if child != null:
		p.add_child(child)
	return p


static func number_input(value: int, minimum: int, maximum: int, step_value: int = 10) -> SpinBox:
	var n := SpinBox.new()
	n.min_value = minimum
	n.max_value = maximum
	n.step = step_value
	n.value = value
	n.custom_minimum_size = Vector2(160, 54)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.get_line_edit().add_theme_font_override(&"font", T.font(&"num"))
	n.get_line_edit().add_theme_font_size_override(&"font_size", T.scaled(28))
	n.get_line_edit().add_theme_color_override(&"font_color", PAPER)
	n.get_line_edit().gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			if event.is_action_pressed(&"ui_left", true) or event.is_action_pressed(&"ui_right", true):
				n.value += n.step if event.is_action_pressed(&"ui_right", true) else -n.step
				n.get_line_edit().accept_event())
	return n
