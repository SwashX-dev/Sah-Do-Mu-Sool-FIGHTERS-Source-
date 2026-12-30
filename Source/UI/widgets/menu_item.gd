extends Button
## One entry of a left-weighted menu list. The focused entry gets a red brush stroke and shifts right.
## item.hint is the one-line explanation a screen may show next to the list.

const T := preload("res://UI/theme/ui_theme.gd")
const Brush := preload("res://UI/widgets/brush.gd")

var hint: String = ""
var big: bool = false
var compact := false
## Optional short text on the right side of the stroke, for example "New".
var note: String = ""

var _brush: Brush
var _label: Label
var _shift: float = 0.0
var _tween: Tween = null


static func make(label_text: String, hint_text: String = "", on_press: Callable = Callable(), is_big: bool = false) -> Button:
	var b: Button = (load("res://UI/widgets/menu_item.gd") as GDScript).new()
	b.set_meta(&"label", label_text)
	b.set(&"hint", hint_text)
	b.set(&"big", is_big)
	if on_press.is_valid():
		b.pressed.connect(on_press)
	return b


func _ready() -> void:
	accessibility_name = String(get_meta(&"label", ""))
	accessibility_description = hint
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for n: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus", &"hover_pressed"]:
		add_theme_stylebox_override(n, StyleBoxEmpty.new())
	_brush = Brush.new(T.RED, 130.0)
	_brush.show_behind_parent = true
	add_child(_brush)
	_label = T.label(String(get_meta(&"label", "")), &"title" if big else &"item", T.PAPER_DIM)
	_label.uppercase = true
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_label)
	if compact:
		_label.add_theme_font_size_override(&"font_size", roundi((64.0 if big else 38.0) * T.text_scale()))
	var min_size := _label.get_minimum_size()
	custom_minimum_size = Vector2(maxf(custom_minimum_size.x, min_size.x + 200.0), maxf(custom_minimum_size.y, maxf(112.0, T.fs(&"title") * 1.33) if big else maxf(64.0, T.fs(&"item") * 1.2)))
	if compact:
		custom_minimum_size = Vector2(min_size.x + 48.0, maxf(custom_minimum_size.y, maxf(88.0 if big else 52.0, min_size.y + 4.0)))
	resized.connect(_layout)
	focus_entered.connect(_set_active.bind(true))
	focus_exited.connect(_set_active.bind(false))
	pressed.connect(func() -> void: AudioDirector.play_ui(&"confirm"))
	_layout()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.relative != Vector2.ZERO and event.button_mask == 0 \
			and not disabled and not has_focus() and focus_mode == Control.FOCUS_ALL:
		grab_focus()


func set_label(t: String) -> void:
	set_meta(&"label", t)
	accessibility_name = t
	if _label != null:
		_label.text = t


func _layout() -> void:
	if _label == null:
		return
	var text_w := _label.get_minimum_size().x
	_brush.position = Vector2(-24, 3)
	_brush.size = Vector2(minf(text_w + 210.0, size.x + 48.0), size.y - 6.0)
	_label.size = Vector2(size.x, size.y)
	_label.position = Vector2(_shift, 0)


func _set_active(on: bool) -> void:
	_brush.paint(on)
	_label.add_theme_color_override(&"font_color", T.PAPER if on else (T.PAPER_MUTE if disabled else T.PAPER_DIM))
	if _tween != null:
		_tween.kill()
	var target := 16.0 if on else 0.0
	if T.reduced_motion():
		_set_shift(target)
		return
	_tween = create_tween()
	_tween.tween_method(_set_shift, _shift, target, T.FAST).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_shift(v: float) -> void:
	_shift = v
	_label.position.x = v
