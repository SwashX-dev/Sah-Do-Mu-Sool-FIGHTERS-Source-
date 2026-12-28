extends RefCounted
## The browser opens only on deliberate activation of a community button.
const INVITE := "https://discord.gg/cAxQ9P85h7"
const Btn := preload("res://UI/widgets/button.gd")


static func make(compact := false) -> Button:
	var button := Btn.make("Discord" if compact else "Join the official Discord", &"ghost", _open)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.tooltip_text = "Open the official community invitation in your browser"
	button.icon = _icon()
	button.add_theme_constant_override(&"h_separation", 13)
	button.add_theme_color_override(&"font_color", Color("c6cbff"))
	button.add_theme_font_size_override(&"font_size", 26 if compact else 28)
	button.accessibility_name = "Join the official Discord"
	return button


static func _open() -> void:
	if OS.shell_open(INVITE) != OK:
		App.toast("Could not open the Discord invitation in your browser.", &"error")


static func _icon() -> Texture2D:
	var image := Image.new()
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="38" height="32" viewBox="0 0 38 32">
	<path fill="#a5afff" d="M8 4Q12 2 15 2L16 5Q19 4 22 5L23 2Q27 2 31 5Q37 13 37 24Q33 28 27 30L24 26L28 24Q19 28 10 24L14 26L11 30Q5 28 1 24Q1 13 8 4Z"/>
	<g fill="#131627"><ellipse cx="13" cy="17" rx="3.1" ry="4"/><ellipse cx="25" cy="17" rx="3.1" ry="4"/></g></svg>"""
	if image.load_svg_from_string(svg) != OK:
		return null
	return ImageTexture.create_from_image(image)
