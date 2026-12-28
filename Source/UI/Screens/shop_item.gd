extends Button
## Focusable catalog row. Text wraps, and the price/status line never competes with the title.

const T := preload("res://UI/theme/ui_theme.gd")
var item_id := ""
var _accent := T.PAPER_MUTE
var _favorite := false
var _pad: MarginContainer
var _title: Label
var _status: Label


func configure(row: Dictionary, status: String, selected: bool, favorite := false) -> void:
	item_id = str(row.get("id", ""))
	_accent = Color(str(row.get("color", "988d82")))
	_favorite = favorite
	tooltip_text = str(row.get("name", "")) + "\n" + str(row.get("description", ""))
	if _title == null:
		theme = T.theme()
		custom_minimum_size = Vector2(240, 34 + mini(T.scaled(25), 32) * 2.4 + mini(T.scaled(20), 26) * 1.2)
		_pad = MarginContainer.new()
		_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		T.full(_pad)
		_pad.add_theme_constant_override("margin_left", 22)
		for edge: String in ["top", "bottom"]:
			_pad.add_theme_constant_override("margin_" + edge, 12)
		var col := T.vbox(5)
		_title = T.label("", &"label")
		_title.add_theme_font_size_override(&"font_size", mini(T.scaled(25), 32))
		_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_title.max_lines_visible = 2
		_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_status = T.label("", &"small", T.PAPER_DIM)
		_status.clip_text = true
		_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_status.add_theme_font_size_override(&"font_size", mini(T.scaled(20), 26))
		col.add_child(_title)
		col.add_child(_status)
		_pad.add_child(col)
		add_child(_pad)
		add_theme_stylebox_override(&"hover", T.outlined(T.INK_4, T.PAPER_MUTE, 1))
		add_theme_stylebox_override(&"pressed", T.outlined(T.RED_DEEP, T.RED, 1))
		add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)
		mouse_entered.connect(func() -> void: grab_focus())
	_pad.add_theme_constant_override("margin_right", 40 if favorite else 22)
	_title.text = str(row.get("name", ""))
	_status.text = status
	_status.add_theme_color_override(&"font_color", T.GOLD if status == "EQUIPPED" else T.PAPER_DIM)
	tooltip_text += "\n" + status + ("  ·  Favorite" if favorite else "")
	set_selected(selected)


func set_selected(selected: bool) -> void:
	add_theme_stylebox_override(&"normal", T.outlined(T.INK_4 if selected else T.INK_2, T.PAPER_MUTE if selected else T.LINE_SOFT, 1))
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 10, 4, size.y - 20), _accent)
	if _favorite:
		var center := Vector2(size.x - 22, 25)
		var star := PackedVector2Array()
		for i in 10:
			star.append(center + Vector2.from_angle(i * PI / 5 - PI / 2) * (11 if i % 2 == 0 else 5))
		draw_colored_polygon(star, T.GOLD)
	if has_focus():
		draw_rect(Rect2(Vector2.ONE * 2, size - Vector2.ONE * 4), T.PAPER, false, 2)
