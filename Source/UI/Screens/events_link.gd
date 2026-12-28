extends Button
## One clock shared by menu, patch notes, shop and profile. No per-button web requests.

const Founders := preload("res://Scripts/meta/founders.gd")
const T := preload("res://UI/theme/ui_theme.gd")
var compact := false
var _poll := 0.0


static func make(small := false) -> Button:
	var button: Button = (load("res://UI/Screens/events_link.gd") as GDScript).new()
	button.set(&"compact", small)
	button.custom_minimum_size = Vector2(212, 52) if small else Vector2(320, 68)
	return button


func _ready() -> void:
	theme = T.theme()
	add_theme_font_override(&"font", T.font(&"num"))
	add_theme_font_size_override(&"font_size", mini(T.scaled(25), 26) if compact else mini(T.scaled(28), 28))
	add_theme_color_override(&"font_color", T.GOLD)
	var pad := 8 if compact else 20
	add_theme_stylebox_override(&"normal", T.outlined(T.INK_2, T.GOLD_DEEP, 2, pad, 4))
	add_theme_stylebox_override(&"hover", T.outlined(T.INK_4, T.GOLD, 2, pad, 4))
	add_theme_stylebox_override(&"pressed", T.outlined(T.RED_DEEP, T.GOLD, 2, pad, 4))
	add_theme_stylebox_override(&"focus", T.outlined(Color.TRANSPARENT, T.PAPER, 3))
	mouse_entered.connect(grab_focus)
	pressed.connect(func() -> void:
		AudioDirector.play_ui(&"confirm")
		App.goto(&"events"))
	Founders.refresh()
	_update_caption()


func _process(delta: float) -> void:
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.25
		Founders.refresh()
		_update_caption()


func _update_caption() -> void:
	var short := Founders.caption()
	text = short if compact else short.replace("OG •", "OG Founders •")
	tooltip_text = "OG Founders Event"
