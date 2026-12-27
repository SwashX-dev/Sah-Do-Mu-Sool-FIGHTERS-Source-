extends PanelContainer
## Ink panel with a stitched double border along the top. Shows the woven cloth of panel_ink.webp when present.

const T := preload("res://UI/theme/ui_theme.gd")

var accent := T.LINE
## &"top": double line on the top edge. &"full": stitched frame. &"none": plain.
var edge: StringName = &"top"


static func make(child: Control = null, edge_kind: StringName = &"top", pad: Vector2 = Vector2(36, 32)) -> PanelContainer:
	var p: PanelContainer = (load("res://UI/widgets/panel.gd") as GDScript).new()
	p.set(&"edge", edge_kind)
	p.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK_2, 0.93), pad.x, pad.y))
	if child != null:
		p.add_child(child)
	return p


func _init() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


func _draw() -> void:
	# Woven dobok cloth, tiled at its own size so the threads never stretch.
	var cloth := T.ui_art("panel_ink.webp")
	if cloth != null:
		draw_texture_rect(cloth, Rect2(Vector2.ZERO, size), true, Color(1, 1, 1, 0.92))
	match edge:
		&"top":
			T.draw_double(self, Vector2(0, 1), Vector2(size.x, 1), accent, -7.0)
		&"full":
			draw_rect(Rect2(Vector2.ONE, size - Vector2.ONE * 2.0), accent, false, 2.0)
			T.draw_stitched_rect(self, Rect2(Vector2.ZERO, size), Color(accent, 0.8), 9.0)
