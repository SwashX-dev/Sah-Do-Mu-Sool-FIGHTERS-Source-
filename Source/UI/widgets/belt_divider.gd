extends Control
## Belt drawn across the layout with a tied knot. Separates groups. knot_at is 0..1 along the width.

const T := preload("res://UI/theme/ui_theme.gd")

var knot_at := 0.0
var tint := T.PAPER_MUTE


static func make(width: float = 0.0, knot: float = 0.0) -> Control:
	var d: Control = (load("res://UI/widgets/belt_divider.gd") as GDScript).new()
	d.custom_minimum_size = Vector2(width, 48)
	d.set(&"knot_at", knot)
	return d


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	custom_minimum_size.y = 48


func _draw() -> void:
	var y := 14.0
	var x := lerpf(30.0, size.x - 30.0, knot_at)
	var c := Color(tint, 0.55)
	for seg: Array in [[0.0, x - 15.0], [x + 15.0, size.x]]:
		if seg[1] - seg[0] > 4.0:
			draw_line(Vector2(seg[0], y - 5), Vector2(seg[1], y - 5), c, 2.0)
			draw_line(Vector2(seg[0], y + 5), Vector2(seg[1], y + 5), c, 2.0)
			T.draw_stitch(self, Vector2(seg[0] + 3, y), Vector2(seg[1], y), Color(tint, 0.3), 1.5)
	var art := T.ui_art("knot.webp")
	if art != null:
		draw_texture_rect(art, Rect2(x - 31, y - 25, 62, 62), false, Color(1.5, 1.45, 1.4))
		return
	# Two tails, then the knot over them.
	draw_colored_polygon(PackedVector2Array([Vector2(x - 4, y + 4), Vector2(x + 5, y + 8), Vector2(x - 9, y + 25), Vector2(x - 19, y + 21)]), T.RED_DEEP)
	draw_colored_polygon(PackedVector2Array([Vector2(x - 4, y + 8), Vector2(x + 6, y + 4), Vector2(x + 19, y + 22), Vector2(x + 9, y + 26)]), T.RED)
	draw_colored_polygon(PackedVector2Array([Vector2(x - 14, y - 6), Vector2(x + 12, y - 9), Vector2(x + 14, y + 6), Vector2(x - 12, y + 9)]), T.RED)
	draw_line(Vector2(x - 9, y + 4), Vector2(x + 9, y - 4), Color(T.PAPER, 0.55), 1.5, true)
