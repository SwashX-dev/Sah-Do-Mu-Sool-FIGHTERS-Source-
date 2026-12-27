extends HBoxContainer
## Player strip: portrait icon, username, equipped character and rarity.

const T := preload("res://UI/theme/ui_theme.gd")

var _icon: Control
var _name: Label
var _sub: Label
var _char := ""
var _rarity := ""
var _tint := T.RED


static func make() -> HBoxContainer:
	return (load("res://UI/widgets/player_badge.gd") as GDScript).new()


func _init() -> void:
	add_theme_constant_override(&"separation", 20)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon = Control.new()
	_icon.custom_minimum_size = Vector2(88, 88)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_icon.draw.connect(_draw_icon)
	add_child(_icon)
	var v := T.vbox(0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_name = T.label("", &"h2")
	_sub = T.label("", &"small", T.PAPER_DIM)
	v.add_child(_name)
	v.add_child(_sub)
	add_child(v)


func show_player(username: String, char_id: String, rarity_id: String, tint: Color = T.RED) -> void:
	_char = char_id
	_rarity = rarity_id
	_tint = tint
	_name.text = username
	_sub.text = describe(char_id, rarity_id)
	_icon.queue_redraw()


## "Noel, Standard"
static func describe(char_id: String, rarity_id: String) -> String:
	if char_id == "":
		return "No character"
	var c := String(Content.character(char_id).get("name", char_id.capitalize()))
	var r := String(Content.rarity(rarity_id).get("name", rarity_id.capitalize()))
	return "%s, %s" % [c, r] if r != "" else c


static func rarity_color(rarity_id: String) -> Color:
	var c := String(Content.rarity(rarity_id).get("color", ""))
	return Color(c) if c.is_valid_html_color() else T.PAPER_MUTE


func _draw_icon() -> void:
	var r := Rect2(Vector2.ZERO, Vector2(88, 88))
	_icon.draw_rect(r, T.INK_4)
	var tex := T.portrait(_char, "icon")
	if tex != null:
		_icon.draw_texture_rect(tex, r.grow(-4), false)
	else:
		# No portrait yet: the initial on a stitched patch.
		var f := T.font(&"poster")
		var ch := _char.left(1).to_upper()
		var w := f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x
		_icon.draw_string(f, Vector2((88 - w) * 0.5, 64), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 52, T.PAPER)
		T.draw_stitched_rect(_icon, r, Color(T.PAPER, 0.35), 7.0)
	_icon.draw_rect(Rect2(0, 82, 88, 6), rarity_color(_rarity))
	_icon.draw_rect(Rect2(0, 0, 6, 82), _tint)
