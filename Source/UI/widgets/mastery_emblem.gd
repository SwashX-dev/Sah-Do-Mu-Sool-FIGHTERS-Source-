extends RefCounted
## Draws the stitched mastery patch: portrait, level plate and an XP ring in the fighter's own colours.
## The patch gains detail at every milestone. Level 25 has a light that travels around the ring.
## const Emblem := preload("res://UI/widgets/mastery_emblem.gd")

const T := preload("res://UI/theme/ui_theme.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Catalog := preload("res://Scripts/mastery/mastery_catalog.gd")


static func colors(char_id: String) -> Dictionary:
	var out := Catalog.frame_colors(Catalog.item_id(char_id))
	return out if not out.is_empty() else {"a": T.RED, "b": T.RED_DEEP, "glow": T.PAPER}


## `clock` < 0 draws a still image. `locked` dims the portrait.
static func draw(ci: CanvasItem, r: Rect2, char_id: String, level: int, ratio: float, clock := -1.0, locked := false) -> void:
	var side := minf(r.size.x, r.size.y)
	var c := r.get_center()
	var radius := side * 0.5
	var col := colors(char_id)
	var top := level >= Catalog.max_level()
	ci.draw_circle(c, radius, T.INK_2, true, -1.0, true)
	if top:
		ci.draw_circle(c, radius * 0.98, col.b, true, -1.0, true)
	# Portrait inside an octagon, like a cut cloth patch.
	var inner := radius * 0.74
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 8:
		var v := Vector2.from_angle(TAU * (float(i) + 0.5) / 8.0)
		points.append(c + v * inner)
		uvs.append(Vector2(0.5, 0.5) + v * 0.5)
	ci.draw_colored_polygon(points, (col.b as Color).lerp(T.INK, 0.35))
	var tex := Kit.portrait(char_id, "icon")
	if tex != null:
		ci.draw_polygon(points, PackedColorArray([Color(0.28, 0.26, 0.3) if locked else Color.WHITE]), uvs, tex)
	else:
		var f := T.font(&"poster")
		var letter := Kit.char_name(char_id).left(1)
		Kit.text_c(ci, f, c - Vector2(0, radius * 0.06), letter, roundi(radius * 0.8), col.glow)
	points.append(points[0])
	ci.draw_polyline(points, col.a, maxf(1.5, radius * 0.045), true)
	# XP ring.
	var ring := radius * 0.9
	var width := maxf(3.0, radius * 0.11)
	ci.draw_arc(c, ring, 0.0, TAU, 64, T.LINE_SOFT, width, true)
	if ratio > 0.0:
		ci.draw_arc(c, ring, -PI * 0.5, -PI * 0.5 + TAU * clampf(ratio, 0.0, 1.0), 64, col.a if not top else col.glow, width, true)
	# One stitched mark per milestone that has been reached.
	for i in 5:
		var v := Vector2.from_angle(-PI * 0.5 + TAU * float(i + 1) / 5.0)
		var reached := level >= (i + 1) * 5
		ci.draw_circle(c + v * ring, width * 0.62, T.INK, true, -1.0, true)
		ci.draw_circle(c + v * ring, width * 0.42, col.glow if reached else T.LINE, true, -1.0, true)
	if top and clock >= 0.0:
		var angle := clock * 1.7
		for i in 6:
			var at := c + Vector2.from_angle(angle - float(i) * 0.11) * ring
			ci.draw_circle(at, width * (0.62 - float(i) * 0.08), Color(col.glow, 0.85 - float(i) * 0.14), true, -1.0, true)
	_plate(ci, c + Vector2(0, radius * 0.74), radius, str(level), col, top)


static func _plate(ci: CanvasItem, at: Vector2, radius: float, text: String, col: Dictionary, top: bool) -> void:
	var w := radius * 0.66
	var h := radius * 0.42
	var cut := h * 0.32
	var p := PackedVector2Array([at + Vector2(-w * 0.5 + cut, -h * 0.5), at + Vector2(w * 0.5 - cut, -h * 0.5), at + Vector2(w * 0.5, 0),
		at + Vector2(w * 0.5 - cut, h * 0.5), at + Vector2(-w * 0.5 + cut, h * 0.5), at + Vector2(-w * 0.5, 0)])
	ci.draw_colored_polygon(p, col.a if top else T.INK)
	p.append(p[0])
	ci.draw_polyline(p, col.glow if top else col.a, maxf(1.5, radius * 0.035), true)
	var f := T.font(&"num")
	var ink: Color = T.PAPER
	if top and (col.a as Color).get_luminance() > 0.45:
		ink = T.INK
	Kit.text_c(ci, f, at, text, roundi(h * 0.9), ink)
