extends Camera2D
## Frames every fighter, keeps inside the arena camera bounds and leads the action a little.

var bounds := Rect2(-1100, -880, 2200, 1300)
var zoom_max := 1.57
var shake_scale := 1.0
var reduce_motion := false
var home := Vector2(0, -170)

var _center := Vector2(0, -170)
var _zoom := 1.0
var _trauma := 0.0
var _kick := Vector2.ZERO
var _kick_v := Vector2.ZERO
var _t := 0.0
var _focus := Vector2.ZERO
var _focus_w := 0.0
var _focus_goal := 0.0
var _focus_zoom := 1.9
var _ready_once := false
var _action_point := Vector2.ZERO
var _action_weight := 0.0
var _action_zoom := 1.0
var _headroom := 0.0
var _hud_top := 72.0
var _hud_bottom := 174.0


func setup(limits: Array) -> void:
	if limits.size() == 4:
		bounds = Rect2(float(limits[0]), float(limits[1]), float(limits[2]) - float(limits[0]), float(limits[3]) - float(limits[1]))
	home = Vector2(bounds.get_center().x, -170.0)
	_center = home
	_ready_once = false


func zoom_min(view: Vector2) -> float:
	return maxf(view.x / maxf(bounds.size.x, 1.0), view.y / maxf(bounds.size.y + _headroom, 1.0))


## HUD supplies logical viewport pixels after laying out two to six plates.
func set_hud_insets(top: float, bottom: float) -> void:
	_hud_top = maxf(0.0, top)
	_hud_bottom = maxf(0.0, bottom)


## Impact shake. `dir` pushes the picture along the blow first, then noise settles it.
func shake(amount: float, dir: Vector2 = Vector2.ZERO) -> void:
	if reduce_motion:
		amount *= 0.3
	_trauma = minf(1.0, _trauma + amount * shake_scale)
	_kick_v += dir * amount * 900.0 * shake_scale


## Slow push-in on a point (last stock, game set).
func focus(point: Vector2, zoom_to: float = 1.9) -> void:
	_focus = point
	_focus_goal = 1.0
	_focus_zoom = zoom_to


func release() -> void:
	_focus_goal = 0.0


## Set each frame from the simulation envelope. Never take control away from the final KO.
func frame_action(point: Vector2, weight: float, magnification: float, headroom: float) -> void:
	_action_point = point
	_action_weight = 0.0 if reduce_motion else clampf(weight, 0.0, 1.0)
	_action_zoom = maxf(0.1, magnification)
	_headroom = maxf(0.0, headroom)


func update(delta: float, points: Array[Vector2], vels: Array[Vector2], heights: Array[float]) -> void:
	var view := get_viewport_rect().size
	var top := minf(_hud_top, view.y * 0.16)
	var bottom := minf(_hud_bottom, view.y * 0.27)
	var usable := Vector2(maxf(1.0, view.x - 48.0), maxf(1.0, view.y - top - bottom))
	var hud_offset := Vector2(0, (bottom - top) * 0.5)
	var zmin := zoom_min(view)
	var goal := home
	var gz := 1.0
	if not points.is_empty():
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for i in points.size():
			var lead := vels[i] * Vector2(0.20, 0.10) if i < vels.size() else Vector2.ZERO
			var p := points[i] + lead.limit_length(170.0)
			var height := heights[i] if i < heights.size() else 195.0
			# Include both the live body and its lead; a fast launch must not crop
			# the fighter behind the look-ahead position.
			lo = lo.min(p.min(points[i]) + Vector2(-100, -height - 64.0))
			hi = hi.max(p.max(points[i]) + Vector2(100, 56))
		lo = lo.max(bounds.position - Vector2(0, _headroom))
		hi = hi.min(bounds.end)
		if hi.x < lo.x:
			lo.x = clampf(lo.x, bounds.position.x, bounds.end.x - 300.0)
			hi.x = lo.x + 300.0
		if hi.y < lo.y:
			lo.y = clampf(lo.y, bounds.position.y, bounds.end.y - 300.0)
			hi.y = lo.y + 300.0
		var span := hi - lo
		goal = (lo + hi) * 0.5
		gz = clampf(minf(usable.x / (span.x + 150.0), usable.y / (span.y + 72.0)), zmin, maxf(zmin, zoom_max))
		if _action_weight > 0.0 and _focus_goal == 0.0:
			# Keep the entire playable group in the shot, even with simultaneous supers.
			var safe_zoom := minf(usable.x / maxf(span.x, 1.0), usable.y / maxf(span.y, 1.0))
			gz = lerpf(gz, clampf(gz * _action_zoom, zmin, maxf(zmin, minf(1.95, safe_zoom))), _action_weight)
			var slack := (usable / gz - span).max(Vector2.ZERO) * 0.5
			goal = goal.lerp(_action_point, _action_weight).clamp((lo + hi) * 0.5 - slack, (lo + hi) * 0.5 + slack)
		goal += hud_offset / gz
	if _focus_w > 0.001 or _focus_goal > 0.0:
		_focus_w = move_toward(_focus_w, _focus_goal, delta * (1.1 if _focus_goal > 0.0 else 1.8))
		var w := smoothstep(0.0, 1.0, _focus_w)
		goal = goal.lerp(_focus, w)
		gz = lerpf(gz, maxf(_focus_zoom, zmin), w)
	if not _ready_once:
		_ready_once = true
		_center = goal
		_zoom = maxf(gz * 0.82, zmin)
	# open up quickly, close in gently
	var kz := 6.5 if gz < _zoom else 2.8
	kz += 10.0 * _action_weight
	_zoom = lerpf(_zoom, gz, 1.0 - exp(-kz * delta))
	_zoom = maxf(_zoom, zmin)
	var far := clampf(_center.distance_to(goal) / 260.0, 0.0, 1.0)
	_center = _center.lerp(goal, 1.0 - exp(-(4.2 + 4.0 * far + 3.0 * _focus_w + 10.0 * _action_weight) * delta))
	var half := view * 0.5 / _zoom
	_center.x = _fit(_center.x, half.x, bounds.position.x, bounds.end.x)
	_center.y = _fit(_center.y, half.y, bounds.position.y - _headroom, bounds.end.y)
	# shake
	_t += delta
	_trauma = maxf(0.0, _trauma - delta * 1.9)
	_kick_v += (-_kick * 620.0 - _kick_v * 30.0) * minf(delta, 0.03)
	_kick += _kick_v * minf(delta, 0.03)
	var s := _trauma * _trauma * 17.0
	var n := Vector2(sin(_t * 61.0) + sin(_t * 37.0 + 1.3), sin(_t * 53.0 + 2.1) + sin(_t * 71.0)) * 0.5 * s
	position = _center
	offset = (n + _kick.limit_length(26.0)) / _zoom
	rotation = 0.0
	zoom = Vector2(_zoom, _zoom)


func _fit(v: float, half: float, lo: float, hi: float) -> float:
	return (lo + hi) * 0.5 if half * 2.0 >= hi - lo else clampf(v, lo + half, hi - half)


func base_center() -> Vector2:
	return _center


func current_zoom() -> float:
	return _zoom


## Visible world rectangle without shake.
func view_rect() -> Rect2:
	var s := get_viewport_rect().size / _zoom
	return Rect2(_center - s * 0.5, s)
