extends LineEdit
## Single-line text entry. submit is emitted on Enter when the text is valid.

const T := preload("res://UI/theme/ui_theme.gd")

signal submitted(text: String)


static func make(placeholder: String, limit: int = 16, value: String = "") -> LineEdit:
	var f: LineEdit = (load("res://UI/widgets/text_field.gd") as GDScript).new()
	f.placeholder_text = placeholder
	f.accessibility_name = placeholder
	f.max_length = limit
	f.text = value
	return f


func _ready() -> void:
	theme = T.theme()
	custom_minimum_size.y = 76
	add_theme_font_override(&"font", T.font(&"strong"))
	add_theme_font_size_override(&"font_size", T.scaled(32))
	caret_blink = not T.reduced_motion() and not T.setting("reduce_flashing", false)
	text_submitted.connect(func(t: String) -> void: submitted.emit(t.strip_edges()))
