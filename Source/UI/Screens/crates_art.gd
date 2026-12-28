extends Control
## Painted crate illustration with material-specific ambient and opening motion.
const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
var definition: Dictionary = {}
var texture: Texture2D
var progress := 0.0
var clock := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func configure(data: Dictionary) -> void:
	definition = data.duplicate(true)
	texture = T.art(str(data.get("art", "")))
	progress = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	clock += delta
	queue_redraw()

func _draw() -> void:
	if texture == null:
		return
	var calm := T.reduced_motion()
	var accent := Color(str(definition.get("color", "#bd2630")))
	var kind := str(definition.get("animation", "signature"))
	var k := minf(size.x / texture.get_width(), size.y / texture.get_height()) * 0.91
	var extent := texture.get_size() * k
	var float_y := 0.0 if calm or kind in ["wood", "metal", "signature"] else sin(clock * 1.5) * 5.0
	var p := size * 0.5 + Vector2(0, float_y)
	var intensity := sin(progress * PI)
	if not calm:
		p.x += sin(progress * 95.0) * intensity * (5.0 if kind == "metal" else 2.0)
		extent *= 1.0 + intensity * (0.07 if kind == "celestial" else 0.035)
	# A simple stitched baseline anchors the painted object without a radial glow.
	draw_line(Vector2(size.x * 0.16, size.y * 0.96), Vector2(size.x * 0.84, size.y * 0.96), Color(accent, 0.35), 2.0)
	draw_texture_rect(texture, Rect2(p - extent * 0.5, extent), false, Color.WHITE)
	if calm:
		return
	if kind not in ["wood", "signature"]:
		var n := 18 if kind == "celestial" else (10 if kind != "metal" else 5)
		var density := Kit.particles()
		if density <= 0.0:
			return
		for i: int in n:
			var phase := fmod(clock * (0.12 if kind == "celestial" else 0.2) + float(i) * 0.618, 1.0)
			var x := size.x * (0.1 + 0.8 * fmod(float(i) * 0.38197, 1.0))
			var y := size.y * (0.95 - phase * 0.8)
			var alpha := sin(phase * PI) * (0.4 + intensity * 0.5)
			var at := Vector2(x + sin(clock + float(i)) * 9.0, y)
			var r := 2.0 + float(i % 3)
			if kind in ["crystal", "violet"]:
				draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r * 0.6, 0), at + Vector2(0, r), at - Vector2(r * 0.6, 0)]), Color(accent, alpha))
			else:
				draw_circle(at, r * 0.6, Color(accent, alpha), true, -1.0, true)
	if progress > 0.0 and not bool(T.setting("reduce_flashing", false)):
		var seam_y := p.y - extent.y * 0.08
		draw_line(Vector2(p.x - extent.x * 0.28, seam_y), Vector2(p.x + extent.x * 0.28, seam_y), Color(accent.lightened(0.3), intensity * 0.7), 2.0 + intensity * 4.0, true)
