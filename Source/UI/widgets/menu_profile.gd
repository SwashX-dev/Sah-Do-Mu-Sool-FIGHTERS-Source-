extends Button
## The profile strip shows the selected roster fighter and actual social connection state.

const T := preload("res://UI/theme/ui_theme.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Badge := preload("res://UI/widgets/player_badge.gd")

var _portrait: Texture2D
var _player := ""
var _fighter := ""
var _status := ""
var _online := false
var _rarity_color := T.PAPER_DIM


func _ready() -> void:
	custom_minimum_size = Vector2(436, 112)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	add_theme_stylebox_override(&"normal", T.flat(Color(T.INK_2, 0.92)))
	add_theme_stylebox_override(&"hover", T.flat(T.INK_4))
	add_theme_stylebox_override(&"pressed", T.flat(T.RED_DEEP))
	add_theme_stylebox_override(&"focus", T.outlined(Color.TRANSPARENT, T.PAPER, 3))
	pressed.connect(func() -> void:
		AudioDirector.play_ui(&"confirm")
		App.goto(&"profile"))


func set_player(id: String, rarity: String) -> void:
	_player = Save.username()
	_fighter = Badge.describe(id, rarity)
	_portrait = T.portrait(id, "icon")
	_rarity_color = Badge.rarity_color(rarity)
	set_presence(_online, _status)


func set_presence(online: bool, status: String) -> void:
	_online = online
	_status = status
	accessibility_name = "Player Profile, %s, %s, %s" % [_player, _fighter, _status]
	tooltip_text = "%s   /   %s\n%s" % [_player, _fighter, _status]
	queue_redraw()


func _draw() -> void:
	var icon := Rect2(12, 12, 88, 88)
	draw_rect(icon, T.INK_4)
	if _portrait:
		draw_texture_rect(_portrait, icon, false)
	draw_rect(Rect2(12, 96, 88, 4), _rarity_color)
	_line(_player, &"display", 35, Vector2(116, 24), T.PAPER)
	_line(_fighter, &"strong", 22, Vector2(116, 58), T.PAPER_DIM)
	draw_circle(Vector2(123, 87), 6.0, Color("82dba8") if _online else T.PAPER_MUTE, true, -1.0, true)
	_line(_status, &"strong", 20, Vector2(140, 87), T.PAPER_DIM)


func _line(value: String, face: StringName, desired: int, at: Vector2, color: Color) -> void:
	var font := T.font(face)
	var px := Kit.fit_px(font, value, mini(T.scaled(desired), desired + 2), size.x - at.x - 14)
	at.y += (font.get_ascent(px) - font.get_descent(px)) * 0.5
	draw_string(font, at, value, HORIZONTAL_ALIGNMENT_LEFT, size.x - at.x - 12, px, color)
