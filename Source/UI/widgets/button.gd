extends Button
## Standard button. kind: &"primary" (lacquer red patch), &"secondary" (ink with outline), &"ghost" (text only).
## const Btn = preload("res://UI/widgets/button.gd")
## var b := Btn.make("Ready", &"primary")

const T := preload("res://UI/theme/ui_theme.gd")

var kind: StringName = &"secondary"
## Sound played when pressed. &"" for none.
var press_sound: StringName = &"confirm"


static func make(label_text: String, button_kind: StringName = &"secondary", on_press: Callable = Callable()) -> Button:
	var b: Button = (load("res://UI/widgets/button.gd") as GDScript).new()
	b.set(&"kind", button_kind)
	b.text = label_text
	if on_press.is_valid():
		b.pressed.connect(on_press)
	return b


func _ready() -> void:
	theme = T.theme()
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	# The custom ring is outside the stitched face. Plain buttons use the theme ring.
	add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
	restyle()
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	pressed.connect(_on_pressed)


func set_kind(k: StringName) -> void:
	kind = k
	if is_inside_tree():
		restyle()
		queue_redraw()


func restyle() -> void:
	custom_minimum_size.y = maxf(custom_minimum_size.y, 76.0 if T.mobile else 68.0)
	match kind:
		&"primary":
			add_theme_stylebox_override(&"normal", T.flat(T.RED, 40, 12))
			add_theme_stylebox_override(&"hover", T.flat(T.RED_HOT, 40, 12))
			add_theme_stylebox_override(&"pressed", T.flat(T.RED_DEEP, 40, 12))
			add_theme_stylebox_override(&"disabled", T.flat(T.INK_4, 40, 12))
		&"ghost":
			add_theme_stylebox_override(&"normal", T.flat(Color(0, 0, 0, 0), 20, 12))
			add_theme_stylebox_override(&"hover", T.flat(Color(T.PAPER, 0.07), 20, 12))
			add_theme_stylebox_override(&"pressed", T.flat(Color(T.PAPER, 0.12), 20, 12))
			add_theme_stylebox_override(&"disabled", T.flat(Color(0, 0, 0, 0), 20, 12))
		_:
			for n: StringName in [&"normal", &"hover", &"pressed", &"disabled"]:
				remove_theme_stylebox_override(n)


func _gui_input(event: InputEvent) -> void:
	# A list scrolling under a stationary cursor must not take back pad focus.
	if event is InputEventMouseMotion and event.relative != Vector2.ZERO and event.button_mask == 0 \
			and not disabled and not has_focus() and focus_mode == Control.FOCUS_ALL:
		grab_focus()


func _on_pressed() -> void:
	if press_sound != &"":
		AudioDirector.play_ui(press_sound)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if kind == &"primary" and not disabled:
		T.draw_stitched_rect(self, r, Color(T.PAPER, 0.60 if has_focus() else 0.42), 6.0)
	if has_focus() and not disabled:
		T.draw_focus(self, r.grow(-2.0))
