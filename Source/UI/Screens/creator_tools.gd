extends RefCounted
## Compact studio controls. Keep keyboard, mouse and controller behavior from the shell.
const T = preload("res://UI/theme/ui_theme.gd")
const Btn = preload("res://UI/widgets/button.gd")
const Field = preload("res://UI/widgets/text_field.gd")


static func button(title: String, action: Callable, primary := false) -> Button:
	var b := Btn.make(title, &"primary" if primary else &"secondary", action)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.ready.connect(func() -> void:
		if b.custom_minimum_size.y <= 68:
			b.custom_minimum_size.y = 74 if T.mobile else 50
		b.add_theme_font_size_override(&"font_size", 30 if T.mobile else mini(T.fs(&"button"), 27))
		for state: StringName in [&"normal", &"hover", &"pressed", &"disabled"]:
			var box := b.get_theme_stylebox(state).duplicate() as StyleBox
			box.content_margin_left = 12
			box.content_margin_right = 12
			box.content_margin_top = 5
			box.content_margin_bottom = 5
			b.add_theme_stylebox_override(state, box)
	)
	return b


static func field(title: String, limit: int) -> LineEdit:
	var f := Field.make(title, limit)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.ready.connect(func() -> void:
		f.custom_minimum_size.y = 74 if T.mobile else 52
		f.add_theme_font_size_override(&"font_size", 31 if T.mobile else mini(T.fs(&"label"), 27))
		for state: StringName in [&"normal", &"focus"]:
			var box := f.get_theme_stylebox(state).duplicate() as StyleBox
			box.content_margin_top = 7
			box.content_margin_bottom = 7
			box.content_margin_left = 12
			box.content_margin_right = 12
			f.add_theme_stylebox_override(state, box)
	)
	return f


static func line(title: String, color := T.PAPER_DIM, style: StringName = &"small") -> Label:
	var l := T.label(title, style, color)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override(&"font_size", mini(T.fs(style), 25))
	return l


static func choice(title: String, options: Array, action: Callable) -> Choice:
	var row := Choice.new()
	row.label_text = title
	row.options = options
	row.value_changed.connect(action)
	return row


class Choice:
	extends "res://UI/widgets/cycler.gd"
	var palette := {}
	var height := 53
	var ratio := 0.36
	var edit_color: Callable

	func _ready() -> void:
		super()
		custom_minimum_size.y = maxi(74, height) if T.mobile else height

	func _activate() -> void:
		if edit_color.is_valid():
			edit_color.call()
		else:
			super()

	func _mouse(event: InputEventMouse) -> void:
		if edit_color.is_valid() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var rect := value_rect().grow_individual(-78 if T.mobile else -30, 0, -78 if T.mobile else -30, 0)
			if rect.has_point(event.position):
				edit_color.call()
				accept_event()
				return
		super(event)

	func _draw() -> void:
		if has_focus():
			draw_rect(Rect2(Vector2.ZERO, size), T.INK_4)
			draw_rect(Rect2(0, 0, 5, size.y), T.RED)
			# Keep the focus ring inside the scroll viewport, even at the first and last rows.
			draw_rect(Rect2(Vector2.ZERO, size).grow(-1.5), T.PAPER, false, 3.0)
		else:
			draw_line(Vector2(0, size.y - 1), Vector2(size.x, size.y - 1), T.LINE_SOFT)
		var label_color := T.PAPER if has_focus() else T.PAPER_DIM
		draw_text(label_text, Vector2(13, 0), value_rect().position.x - 18, HORIZONTAL_ALIGNMENT_LEFT, label_color, &"label" if T.mobile else &"small")
		_draw_value(value_rect(), T.PAPER if not disabled else T.PAPER_MUTE)

	func value_rect() -> Rect2:
		return Rect2(size.x * ratio, 0, size.x * (1.0 - ratio) - 4, size.y)

	func _draw_value(r: Rect2, col: Color) -> void:
		if options.is_empty():
			return
		var mid := r.size.y * 0.5
		var arrow := T.PAPER if has_focus() else T.PAPER_MUTE
		if options.size() > 1:
			draw_arrow(Vector2(r.position.x + 14, mid), -1, arrow if wrap or index > 0 else T.LINE)
			draw_arrow(Vector2(r.end.x - 14, mid), 1, arrow if wrap or index < options.size()-1 else T.LINE)
		var start := r.position.x + 32
		if palette.has(value()):
			draw_circle(Vector2(start + 13, mid), 13, T.PAPER_DIM, true, -1, true)
			draw_circle(Vector2(start + 13, mid), 11, Color(palette[value()]), true, -1, true)
			start += 32
		draw_text(options[index][1], Vector2(start, 0), r.end.x - start - 31, HORIZONTAL_ALIGNMENT_CENTER, col)


class StarRow:
	extends "res://UI/widgets/row.gd"
	const Stars = preload("res://UI/widgets/stars.gd")
	var rating := 4
	var effect := ""

	func _ready() -> void:
		super()
		custom_minimum_size.y = maxf(76.0 if T.mobile else 36.0, T.fs(&"small") + 7.0)

	func _step(direction: int) -> void:
		value_changed.emit(rating + direction)

	func value_rect() -> Rect2:
		return Rect2(size.x * 0.31, 0, size.x * 0.39, size.y)

	func _draw() -> void:
		var r := value_rect()
		if has_focus():
			draw_rect(Rect2(Vector2.ZERO, size), T.INK_4)
			draw_rect(Rect2(0, 0, 5, size.y), T.RED)
			draw_rect(Rect2(Vector2.ZERO, size).grow(-1.5), T.PAPER, false, 3.0)
		else:
			draw_line(Vector2(0, size.y - 1), Vector2(size.x, size.y - 1), T.LINE_SOFT)
		var col := T.PAPER if has_focus() else T.PAPER_DIM
		draw_text(label_text, Vector2(9, 0), r.position.x - 13, HORIZONTAL_ALIGNMENT_LEFT, col, &"label" if T.mobile else &"small")
		draw_arrow(Vector2(r.position.x + 12, size.y * 0.5), -1, col if rating > 1 else T.LINE)
		draw_arrow(Vector2(r.end.x - 12, size.y * 0.5), 1, col if rating < 6 else T.LINE)
		var step := (r.size.x - 52.0) / 6.0
		for i in 6:
			var at := Vector2(r.position.x + 26 + (i + 0.5) * step, size.y * 0.5)
			Stars.star(self, at, minf(11.0, step * 0.43), (T.GOLD if rating == 6 else T.PAPER) if i < rating else Stars.EMPTY)
		draw_text(effect, Vector2(r.end.x + 4, 0), size.x - r.end.x - 12, HORIZONTAL_ALIGNMENT_RIGHT, T.GOLD, &"small")
