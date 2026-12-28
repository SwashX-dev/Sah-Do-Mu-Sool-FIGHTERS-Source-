extends Control
## Portrait border for one rarity. Each tier has its own construction, not only its own colour:
## Cursed is cracked, Weakened is frayed, Standard is a plain stitched seam, and higher tiers add
## corner knots, a second band, a moving light and finally the moving red and gold Mythical border.

const Rarity = preload("res://UI/widgets/rarity.gd")
const T = preload("res://UI/theme/ui_theme.gd")

var rarity := "standard": set = set_rarity
var width := 5.0
var active := true
var reduced_motion := false: set = set_reduced_motion
var _clock := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(_is_animated())


func set_rarity(v: String) -> void:
	rarity = v
	set_process(_is_animated())
	queue_redraw()


func _is_animated() -> bool:
	return not reduced_motion and not T.reduced_motion() and Rarity.animated(rarity)


func set_reduced_motion(v: bool) -> void:
	reduced_motion = v
	set_process(_is_animated())
	queue_redraw()


func _process(delta: float) -> void:
	if active and is_visible_in_tree():
		_clock += delta
		queue_redraw()


func _draw() -> void:
	draw_frame(self, Rect2(Vector2.ZERO, size), rarity, width, 0.0 if reduced_motion else _clock)


static func draw_frame(ci: CanvasItem, r: Rect2, id: String, w: float, clock: float) -> void:
	if r.size.x <= w * 5.0 or r.size.y <= w * 5.0:
		return
	if T.reduced_motion() or bool(T.setting("reduce_flashing", false)):
		clock = 0.0
	var col := Rarity.color(id)
	var tier := Rarity.tier(id)
	var inner := r.grow(-w * 0.5)
	match id:
		"mythical", "celestial", "transcendent", "divine", "ethereal", "grandmaster":
			var second := Rarity.accent(id)
			_moving_border(ci, inner, w * 1.35, clock, col, second)
			ci.draw_rect(r.grow(-w * 2.1), Color(second, 0.9), false, 1.5)
			_corners(ci, r.grow(-w * 2.0), w * 2.4, second, col)
			if id == "celestial":
				for side: float in [-1.0, 1.0]:
					var at := r.get_center() + Vector2(side * (r.size.x * 0.5 - w * 2.5), 0)
					ci.draw_line(at - Vector2(0, w * 3), at + Vector2(0, w * 3), col, 1.5, true)
			elif id == "grandmaster":
				_corners(ci, r.grow(-w * 3.4), w * 2.1, col, second)
			elif id == "transcendent":
				_dashed(ci, r.grow(-w * 3.0), Color(col, 0.6), 1.0, w * 2.0, w * 2.0)
			if clock > 0.0:
				_sparks(ci, r.grow(-w * 3.0), clock, col, second)
			return
		"shattered":
			_dashed(ci, inner, col, w, w * 4.0, w * 2.0)
			_cracks(ci, r, col, w * 1.3)
			return
		"cursed":
			ci.draw_rect(inner, col, false, w)
			_cracks(ci, r, col, w)
			return
		"weakened":
			_dashed(ci, inner, col, w, w * 3.6, w * 1.6)
			return
		"worn":
			ci.draw_rect(inner, col, false, w)
			_dashed(ci, r.grow(-w * 1.8), Color(col, 0.45), 1.0, w * 3.0, w * 2.0)
			return
	ci.draw_rect(inner, col, false, w)
	_dashed(ci, r.grow(-w * 1.9), Color(col, 0.75), maxf(1.0, w * 0.3), w * 1.7, w * 1.1)
	if tier >= Rarity.tier("rare"):
		_corners(ci, r.grow(-w * 2.0), w * (2.2 + 0.3 * float(tier - Rarity.tier("rare"))), col, Color("0b090c"))
	if tier >= Rarity.tier("epic"):
		ci.draw_rect(r.grow(-w * 0.9), Color(col, 0.55), false, maxf(1.0, w * 0.35))
	if id in ["legendary", "ascendant", "exalted"]:
		var p := fmod(clock * 0.22, 1.0)
		var at := _on_edge(inner, p)
		for i in 5:
			ci.draw_circle(at, w * (1.7 - 0.28 * float(i)), Color(1.0, 0.95, 0.75, 0.13 + 0.05 * float(i)))


static func _on_edge(r: Rect2, p: float) -> Vector2:
	var d := fposmod(p, 1.0) * 2.0 * (r.size.x + r.size.y)
	if d < r.size.x:
		return r.position + Vector2(d, 0)
	d -= r.size.x
	if d < r.size.y:
		return r.position + Vector2(r.size.x, d)
	d -= r.size.y
	if d < r.size.x:
		return r.end - Vector2(d, 0)
	return Vector2(r.position.x, r.end.y - (d - r.size.x))


static func _moving_border(ci: CanvasItem, r: Rect2, w: float, clock: float, first := Rarity.RED, second := Rarity.GOLD) -> void:
	var n := 56
	for i in n:
		var a := float(i) / float(n)
		var b := float(i + 1) / float(n)
		var k := 0.5 + 0.5 * sin(a * TAU * 3.0 - clock * 3.6)
		var c := first.lerp(second, k * k)
		var pa := _on_edge(r, a)
		var pb := _on_edge(r, b)
		if absf(pa.x - pb.x) > 0.5 and absf(pa.y - pb.y) > 0.5:
			var corner := Vector2(pb.x, pa.y) if (a < 0.5) == (pa.y <= r.position.y + 0.5) else Vector2(pa.x, pb.y)
			ci.draw_line(pa, corner, c, w)
			ci.draw_line(corner, pb, c, w)
		else:
			ci.draw_line(pa, pb, c, w)
	for c: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		ci.draw_rect(Rect2(c - Vector2(w, w) * 0.5, Vector2(w, w)), second)


static func _dashed(ci: CanvasItem, r: Rect2, col: Color, w: float, dash: float, gap: float) -> void:
	if r.size.x < 4.0 or r.size.y < 4.0:
		return
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		var a: Vector2 = c[i]
		var b: Vector2 = c[(i + 1) % 4]
		var length := a.distance_to(b)
		var dir := (b - a) / length
		var n := maxi(1, roundi(length / (dash + gap)))
		var pitch := length / float(n)
		for k in n:
			var s := a + dir * (pitch * float(k) + gap * 0.5)
			ci.draw_line(s, s + dir * (pitch - gap), col, w)


static func _corners(ci: CanvasItem, r: Rect2, s: float, col: Color, core: Color) -> void:
	for c: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0)]), col)
		var q := s * 0.45
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -q), c + Vector2(q, 0), c + Vector2(0, q), c + Vector2(-q, 0)]), core)


static func _cracks(ci: CanvasItem, r: Rect2, col: Color, w: float) -> void:
	var starts := [[0.12, 1.0, 1.0], [0.36, -1.0, 1.0], [0.62, 1.0, -1.0], [0.88, 1.0, 1.0]]
	for s: Array in starts:
		var p := _on_edge(r, float(s[0]))
		var to_c := (r.get_center() - p).normalized()
		var side := to_c.orthogonal() * float(s[1])
		var u := minf(r.size.x, r.size.y) * 0.075
		var line := PackedVector2Array([p, p + to_c * u + side * u * 0.7, p + to_c * u * 1.7 - side * u * 0.2, p + to_c * u * 2.9 + side * u * 0.5])
		ci.draw_polyline(line, col, maxf(1.0, w * 0.45), true)


static func _sparks(ci: CanvasItem, r: Rect2, clock: float, first := Rarity.GOLD, second := Rarity.RED) -> void:
	var settings := T._settings()
	var count := roundi(10.0 * float(settings.call("particle_scale"))) if settings != null and settings.has_method("particle_scale") else 10
	for i in mini(14, count):
		var h := absf(fmod(sin(float(i) * 78.233) * 43758.5453, 1.0))
		var life := fmod(clock * (0.3 + 0.25 * h) + h * 5.0, 1.0)
		var p := _on_edge(r, h + float(i) * 0.071) + Vector2(sin(clock * 2.0 + float(i)) * 3.0, -life * 26.0)
		p = p.clamp(r.position, r.end)
		ci.draw_circle(p, 1.7 * (1.0 - 0.6 * life), Color(first.lerp(second, life), sin(life * PI)))
