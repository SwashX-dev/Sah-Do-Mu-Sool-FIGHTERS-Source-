extends Control
## Official logo with the game title set in type next to it. The logo is drawn unaltered, always square.
## Lockup.make(96) puts the title beside the logo. Lockup.make(250, true) puts it below, for the title screen.

const T := preload("res://UI/theme/ui_theme.gd")

var px := 96.0
var stacked := false


static func make(logo_px: float, below: bool = false) -> Control:
	var l: Control = (load("res://UI/widgets/title_lockup.gd") as GDScript).new()
	l.set(&"px", logo_px)
	l.set(&"stacked", below)
	l.call(&"_measure")
	return l


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _sizes() -> Array:
	return [int(px * 0.52), int(px * 0.33)] if stacked else [int(px * 0.50), int(px * 0.335)]


func _measure() -> void:
	var f := T.font(&"poster")
	var s := _sizes()
	if stacked:
		custom_minimum_size = Vector2(f.get_string_size("SAH DO MU SOOL", HORIZONTAL_ALIGNMENT_LEFT, -1, s[0]).x, px * 2.2)
		return
	custom_minimum_size = Vector2(px * 1.2 + f.get_string_size("SAH DO MU SOOL", HORIZONTAL_ALIGNMENT_LEFT, -1, s[0]).x, px)


func _draw() -> void:
	var tex := T.logo()
	if tex != null:
		draw_texture_rect(tex, Rect2(0, 0, px, px), false)
	var f := T.font(&"poster")
	var s := _sizes()
	var x := 0.0 if stacked else px * 1.2
	var top := px * 1.16 if stacked else 0.0
	var w := f.get_string_size("SAH DO MU SOOL", HORIZONTAL_ALIGNMENT_LEFT, -1, s[0]).x
	draw_string(f, Vector2(x, top + px * (0.56 if stacked else 0.53)), "SAH DO MU SOOL", HORIZONTAL_ALIGNMENT_LEFT, -1, s[0], T.PAPER)
	# Second line: red patch with the subtitle, the rest of the width is belt stitching.
	var fw := f.get_string_size("FIGHTERS", HORIZONTAL_ALIGNMENT_LEFT, -1, s[1]).x
	var bar := Rect2(x, top + px * (0.67 if stacked else 0.62), fw + px * (0.2 if stacked else 0.16), px * 0.38)
	draw_rect(bar, T.RED)
	draw_string(f, Vector2(x + px * (0.1 if stacked else 0.08), bar.position.y + bar.size.y * 0.5 + (f.get_ascent(s[1]) - f.get_descent(s[1])) * 0.5), "FIGHTERS", HORIZONTAL_ALIGNMENT_LEFT, -1, s[1], T.PAPER)
	T.draw_double(self, Vector2(bar.end.x + px * 0.1, bar.get_center().y + 3), Vector2(x + w, bar.get_center().y + 3), Color(T.PAPER_MUTE, 0.7))
