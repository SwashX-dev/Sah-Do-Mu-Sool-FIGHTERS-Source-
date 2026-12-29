extends Control
## Screen-space layer above the arena: off-screen bubbles, flashes, final-hit bars.

const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")

var fighters: Array = []
var hud_plates: Array = []
var cam: Camera2D
var flash_scale := 1.0
var _flash := 0.0
var _flash_col := Color.WHITE
var _bars := 0.0
var _bars_goal := 0.0
var _was := false
var _players: Array = []
var _show_labels := false


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func configure(cfg: Dictionary) -> void:
	_players = cfg.get("players", []).duplicate(true)
	_show_labels = _players.size() > 2
	for player: Dictionary in _players:
		_show_labels = _show_labels or int(player.get("team", 0)) > 0
	queue_redraw()


func flash(col: Color, amount: float) -> void:
	_flash_col = col
	_flash = maxf(_flash, amount * flash_scale)


func bars(on: bool) -> void:
	_bars_goal = 1.0 if on else 0.0


func update(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 3.6)
	_bars = move_toward(_bars, _bars_goal, delta * 2.6)
	var busy := _flash > 0.0 or _bars > 0.0 or _show_labels
	if not busy and cam:
		var r := cam.get_canvas_transform()
		for f: Node2D in fighters:
			if is_instance_valid(f) and not f.get(&"hidden_body"):
				busy = busy or _outside(r * (f.global_position + Vector2(0, -float(f.get(&"height")) * 0.5)))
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
	var offscreen: Array[Dictionary] = []
	var points: Array[Vector2] = []
	var labels: Array[Rect2] = []
	for i in fighters.size():
		var f: Node2D = fighters[i]
		if not is_instance_valid(f) or f.get(&"hidden_body"):
			continue
		var p: Vector2 = xf * (f.global_position + Vector2(0, -float(f.get(&"height")) * 0.5))
		if _outside(p):
			offscreen.append({"fighter": f, "slot": i})
			points.append(p)
		elif _show_labels:
			var head := xf * (f.global_position + Vector2(0, -float(f.get(&"height"))))
			_position_label(i, head, labels)
	var radius := 36.0 if fighters.size() > 4 else 48.0
	var centers := bubble_positions(points, radius)
	for i in offscreen.size():
		_bubble(offscreen[i].fighter, points[i], centers[i], radius, offscreen[i].slot)


func _bubble_center(p: Vector2, m: float) -> Vector2:
	var top := maxf(m, 88.0)
	var q := Vector2(clampf(p.x, m, maxf(m, size.x - m)), clampf(p.y, top, maxf(top, size.y - m)))
	# The HUD draws above this layer. Keep the fighter and arrow clear of the
	# actual scaled plates, leaving the gaps between players available.
	for plate: Control in hud_plates:
		if not is_instance_valid(plate) or not plate.is_visible_in_tree():
			continue
		# Both canvas layers share viewport pixels; convert to this Control's
		# local coordinates so a nested tutorial viewport works too.
		var bounds := Rect2(get_global_transform().affine_inverse() * plate.get_global_rect().position, plate.get_global_rect().size).grow(m)
		if bounds.has_point(q):
			q.y = maxf(top, bounds.position.y - 1.0)
	return q


## Stable slot order, bounded work (at most six fighters), and no shared bubbles.
func bubble_positions(points: Array[Vector2], radius: float) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var margin := radius + 26.0
	var spacing := radius * 2.0 + 22.0
	for p in points:
		var base := _bubble_center(p, margin)
		var chosen := base
		if not _clear_of_bubbles(base, result, spacing):
			var best := INF
			for step in range(-6, 7):
				var d := float(step) * spacing
				# Search the perimeter so crowded bubbles never migrate into the fight.
				for edge: Vector2 in [Vector2(margin, base.y + d), Vector2(size.x - margin, base.y + d), Vector2(base.x + d, 88), Vector2(base.x + d, size.y - margin)]:
					var candidate := _bubble_center(edge, margin)
					var distance := candidate.distance_squared_to(base)
					if distance < best and _clear_of_bubbles(candidate, result, spacing):
						best = distance
						chosen = candidate
		result.append(chosen)
	return result


func _clear_of_bubbles(p: Vector2, occupied: Array[Vector2], spacing: float) -> bool:
	for other in occupied:
		if p.distance_squared_to(other) < spacing * spacing - 0.1:
			return false
	return true


func _team(slot: int) -> int:
	return maxi(0, int(_players[slot].get("team", 0))) if slot >= 0 and slot < _players.size() else 0


func _position_label(slot: int, head: Vector2, occupied: Array[Rect2]) -> void:
	var team := _team(slot)
	var dimensions := Vector2(88 if team > 0 else 48, 28)
	var pos := Vector2(clampf(head.x - dimensions.x * 0.5, 12, maxf(12, size.x - dimensions.x - 12)), maxf(76, head.y - 48))
	var r := Rect2(pos, dimensions)
	for attempt in 7:
		var overlaps := false
		for other in occupied:
			overlaps = overlaps or other.grow(4).intersects(r)
		if not overlaps:
			break
		if r.position.y >= 112:
			r.position.y -= 34
		else:
			r.position.x = clampf(r.position.x + (dimensions.x + 10) * (1 if head.x < size.x * 0.5 else -1), 12, maxf(12, size.x - dimensions.x - 12))
	occupied.append(r)
	var col := T.player_color(slot)
	if r.get_center().distance_to(head - Vector2(0, 34)) > 20:
		draw_line(r.get_center() + Vector2(0, 14), head - Vector2(0, 8), Color(col, 0.65), 1.6, true)
	draw_rect(r, Color(T.INK, 0.92))
	draw_rect(Rect2(r.position, Vector2(4, r.size.y)), col)
	Kit.text_c(self, T.font(&"display"), r.position + Vector2(25, 14), "P%d" % (slot + 1), 23, col.lightened(0.35))
	if team > 0:
		var tag := Rect2(r.position + Vector2(48, 3), Vector2(37, 22))
		draw_rect(tag, T.player_color(team - 1))
		Kit.text_c(self, T.font(&"display"), tag.get_center(), "T%d" % team, 20, T.INK)


func _bubble(f: Node2D, p: Vector2, q: Vector2, radius: float, slot: int) -> void:
	var far := clampf(p.distance_to(q) / 700.0, 0.0, 1.0)
	var s := radius / 58.0 * lerpf(1.0, 0.9, far)
	var col := T.player_color(slot)
	var a := (p - q).angle()
	draw_set_transform(q, 0.0, Vector2.ONE * s)
	Atlas.draw(self, "bubble_fill", Vector2.ZERO, Vector2(136, 136), Color(0.07, 0.06, 0.08, 0.92))
	var icon: Texture2D = f.fighter_icon() if f.has_method(&"fighter_icon") else Bank.icon(str(f.get(&"char_id")))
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
	draw_set_transform(q + Vector2.from_angle(a) * 70.0 * s, a, Vector2.ONE * s)
	Atlas.draw(self, "pointer", Vector2.ZERO, Vector2(38, 38), col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var team := _team(slot)
	var label := "P%d" % (slot + 1)
	var r := Rect2(q + Vector2(-24, radius - 20), Vector2(48, 26))
	draw_rect(r, Color(T.INK, 0.94))
	Kit.text_c(self, T.font(&"display"), r.get_center(), label, 23, col.lightened(0.35))
	if team > 0:
		var tag := Rect2(q + Vector2(-18, -radius - 12), Vector2(36, 22))
		draw_rect(tag, T.player_color(team - 1))
		Kit.text_c(self, T.font(&"display"), tag.get_center(), "T%d" % team, 20, T.INK)
