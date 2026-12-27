extends Control
## Screen-space layer above the arena: off-screen bubbles, flashes, final-hit bars.

const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")

var fighters: Array = []
var hud_plates: Array = []
var cam: Camera2D
var flash_scale := 1.0
var _flash := 0.0
var _flash_col := Color.WHITE
var _bars := 0.0
var _bars_goal := 0.0
var _was := false
var _clip: Array[Panel] = []


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func flash(col: Color, amount: float) -> void:
	_flash_col = col
	_flash = maxf(_flash, amount * flash_scale)


func bars(on: bool) -> void:
	_bars_goal = 1.0 if on else 0.0


func update(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 3.6)
	_bars = move_toward(_bars, _bars_goal, delta * 2.6)
	var busy := _flash > 0.0 or _bars > 0.0
	if not busy and cam:
		var r := cam.get_canvas_transform()
		for f: Node2D in fighters:
			busy = busy or _outside(r * (f.position + Vector2(0, -float(f.get(&"height")) * 0.5)))
	if busy or _was:
		queue_redraw()
	_was = busy


func _outside(p: Vector2) -> bool:
	return p.x < -10.0 or p.y < -10.0 or p.x > size.x + 10.0 or p.y > size.y + 10.0


func _draw() -> void:
	if _bars > 0.0:
		var h := size.y * 0.085 * smoothstep(0.0, 1.0, _bars)
		draw_rect(Rect2(0, 0, size.x, h), Color(0.02, 0.018, 0.024))
		draw_rect(Rect2(0, size.y - h, size.x, h), Color(0.02, 0.018, 0.024))
	if _flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(_flash_col, minf(_flash, 0.85)))
	if cam == null:
		return
	var xf := cam.get_canvas_transform()
	for f: Node2D in fighters:
		if f.get(&"hidden_body"):
			continue
		var p: Vector2 = xf * (f.position + Vector2(0, -float(f.get(&"height")) * 0.5))
		if _outside(p):
			_bubble(f, p)


func _bubble_center(p: Vector2, m: float) -> Vector2:
	var q := Vector2(clampf(p.x, m, size.x - m), clampf(p.y, m, size.y - m))
	# The HUD draws above this layer. Keep the fighter and arrow clear of the
	# actual scaled plates, leaving the gaps between players available.
	for plate: Control in hud_plates:
		if not is_instance_valid(plate) or not plate.is_visible_in_tree():
			continue
		var bounds := plate.get_global_rect().grow(m)
		if bounds.has_point(q):
			q.y = maxf(m, bounds.position.y)
	return q


func _bubble(f: Node2D, p: Vector2) -> void:
	const R := 58.0
	var q := _bubble_center(p, R + 26.0)
	var far := clampf(p.distance_to(q) / 700.0, 0.0, 1.0)
	var s := lerpf(1.0, 0.72, far)
	var col: Color = f.get(&"player_color")
	var a := (p - q).angle()
	draw_set_transform(q, 0.0, Vector2.ONE * s)
	Atlas.draw(self, "bubble_fill", Vector2.ZERO, Vector2(136, 136), Color(0.07, 0.06, 0.08, 0.92))
	var icon := Bank.icon(str(f.get(&"char_id")))
	if icon:
		draw_texture_rect(icon, Rect2(-50, -52, 100, 100), false)
	else:
		# live frame, scaled to fit inside the ring
		var fr: Dictionary = f.call(&"current_frame")
		if not fr.is_empty():
			var r: Rect2 = fr["rect"]
			var k := 88.0 / maxf(r.size.x, r.size.y)
			draw_texture_rect_region(fr["tex"], Rect2(-r.size * k * 0.5, r.size * k), r)
	Atlas.draw(self, "bubble", Vector2.ZERO, Vector2(136, 136), col)
	draw_set_transform(q + Vector2.from_angle(a) * (R + 12.0) * s, a, Vector2.ONE * s)
	Atlas.draw(self, "pointer", Vector2.ZERO, Vector2(38, 38), col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
