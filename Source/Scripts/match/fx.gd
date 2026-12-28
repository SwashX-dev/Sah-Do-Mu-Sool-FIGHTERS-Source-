extends Node2D
## Pooled effects for a match: one node, four draw layers, one atlas. Positions are in this node's space (world px).
## Every effect is a set of plain particles, smear ribbons, motion trails or number popups. Nothing is allocated
## per hit after the pools have warmed up.

const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const SMEAR = preload("res://Assets/VFX/smear.png")

enum L { GROUND, BACK, FRONT, ADD }
enum Cv { FADE, POP, RING, PUFF, HOLD }

const MAX_PARTICLES := 420
const INK := Color(0.03, 0.025, 0.035)
const HOT := Color(1.0, 0.95, 0.78)


class P:
	extends RefCounted
	var reg: Rect2
	var pos: Vector2
	var vel: Vector2
	var grav: float
	var drag: float
	var rot: float
	var spin: float
	var size: Vector2
	var grow: float
	var t: float
	var life: float
	var col: Color
	var curve: int
	var floor_y: float
	var sway: float


class Smear:
	extends RefCounted
	var on := false
	var owner := -1
	var origin: Vector2
	var center: Vector2
	var radius: Vector2
	var a0: float
	var a1: float
	var width: float
	var t: float
	var dur: float
	var col: Color
	var tilt: float
	var line := false


class Trail:
	extends RefCounted
	var pts := PackedVector2Array()
	var age := PackedFloat32Array()
	var col := Color.WHITE
	var width := 20.0
	var life := 0.2


class Num:
	extends RefCounted
	var on := false
	var text: PackedStringArray
	var pos: Vector2
	var vel: Vector2
	var t: float
	var size: float
	var col: Color


class Fragment:
	extends RefCounted
	var on := false
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var size := Vector2.ONE
	var angle := 0.0
	var spin := 0.0
	var t := 0.0
	var life := 0.7
	var metal := false
	var color := Color.WHITE


class Layer:
	extends Node2D
	var fx: Node2D
	var idx := 0
	var parts: Array[P] = []
	var dirty := false

	func _draw() -> void:
		fx.call(&"_draw_layer", self)


var layers: Array[Layer] = []
var smears: Array[Smear] = []
var trails: Dictionary = {}
var nums: Array[Num] = []
var fragments: Array[Fragment] = []
## Fighter positions this frame, so smears follow the body.
var origins: Array[Vector2] = []
var density := 1.0
var flash_scale := 1.0
var show_numbers := true
var reduce_motion := false
var dust_color := Color("#d9cfc0")
var time_scale := 1.0
var active_count := 0
var _free: Array[P] = []
var _made := 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 7
	for i in 4:
		var l := Layer.new()
		l.fx = self
		l.idx = i
		l.name = ["Ground", "Back", "Front", "Add"][i]
		l.z_index = [2, 6, 40, 41][i]
		if i == L.ADD:
			var m := CanvasItemMaterial.new()
			m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			l.material = m
		layers.append(l)
		add_child(l)
	for i in 18:
		smears.append(Smear.new())
	for i in 18:
		nums.append(Num.new())
	for i in 24:
		fragments.append(Fragment.new())


func apply_settings(settings: Node) -> void:
	if settings == null:
		return
	var q: String = str(settings.call(&"get_value", "particle_quality", "high"))
	density = {"off": 0.0, "low": 0.4, "medium": 0.7}.get(q, 1.0)
	flash_scale = 0.35 if settings.call(&"get_value", "reduce_flashing", false) else 1.0
	show_numbers = bool(settings.call(&"get_value", "damage_numbers", true))
	reduce_motion = bool(settings.call(&"get_value", "reduce_motion", false))


func clear() -> void:
	for l in layers:
		for p in l.parts:
			_free.append(p)
		l.parts.clear()
		l.queue_redraw()
	for s in smears:
		s.on = false
	for n in nums:
		n.on = false
	for fragment in fragments:
		fragment.on = false
	trails.clear()
	active_count = 0


func _r(a: float, b: float) -> float:
	return _rng.randf_range(a, b)


func _pick(base: String, n: int) -> Rect2:
	return Atlas.region(base + str(_rng.randi() % n))


## Adds one particle. Returns null when the pool is exhausted, so effects degrade instead of stalling.
func spawn(layer: int, reg: Rect2, pos: Vector2, size: Vector2, life: float, col: Color, curve: int = Cv.FADE) -> P:
	var p: P
	if _free.is_empty():
		if _made >= MAX_PARTICLES:
			return null
		p = P.new()
		_made += 1
	else:
		p = _free.pop_back()
	p.reg = reg
	p.pos = pos
	p.vel = Vector2.ZERO
	p.grav = 0.0
	p.drag = 0.0
	p.rot = 0.0
	p.spin = 0.0
	p.size = size
	p.grow = 0.0
	p.t = 0.0
	p.life = life
	p.col = col
	if layer == L.ADD:
		p.col.a *= flash_scale
	p.curve = curve
	p.floor_y = INF
	p.sway = 0.0
	layers[layer].parts.append(p)
	return p


func _process(delta: float) -> void:
	step(delta * time_scale)


func step(delta: float) -> void:
	active_count = 0
	for l in layers:
		var arr := l.parts
		var i := arr.size() - 1
		while i >= 0:
			var p := arr[i]
			p.t += delta
			if p.t >= p.life:
				_free.append(p)
				arr[i] = arr[arr.size() - 1]
				arr.pop_back()
			elif p.t > 0.0:
				p.vel.y += p.grav * delta
				if p.drag > 0.0:
					p.vel *= exp(-p.drag * delta)
				p.pos += p.vel * delta
				if p.sway != 0.0:
					p.pos.x += sin(p.t * 5.0 + p.sway * 9.0) * absf(p.sway) * 30.0 * delta
				p.rot += p.spin * delta
				if p.pos.y > p.floor_y:
					p.pos.y = p.floor_y
					p.vel = Vector2(p.vel.x * 0.5, -absf(p.vel.y) * 0.35)
					p.spin *= 0.4
			i -= 1
		active_count += arr.size()
		var busy := not arr.is_empty()
		if l.idx == L.FRONT:
			busy = _step_extra(delta) or busy
		if busy or l.dirty:
			l.queue_redraw()
		l.dirty = busy


func _step_extra(delta: float) -> bool:
	var busy := false
	for fragment in fragments:
		if not fragment.on:
			continue
		busy = true
		fragment.t += delta
		if fragment.t >= fragment.life:
			fragment.on = false
			continue
		if not reduce_motion:
			fragment.vel.y += 880 * delta
			fragment.pos += fragment.vel * delta
			fragment.angle += fragment.spin * delta
	for s in smears:
		if s.on:
			s.t += delta
			busy = true
			if s.owner >= 0 and s.owner < origins.size():
				s.origin = origins[s.owner]
			if s.t >= s.dur:
				s.on = false
	for n in nums:
		if n.on:
			n.t += delta
			n.vel *= exp(-3.2 * delta)
			n.pos += n.vel * delta
			busy = true
			if n.t > 0.8:
				n.on = false
	for k: int in trails.keys():
		var tr: Trail = trails[k]
		for j in tr.age.size():
			tr.age[j] += delta
		while not tr.age.is_empty() and tr.age[0] > tr.life:
			tr.age.remove_at(0)
			tr.pts.remove_at(0)
		if not tr.pts.is_empty():
			busy = true
	return busy


func _draw_layer(l: Layer) -> void:
	if l.idx == L.FRONT:
		_draw_trails(l)
		_draw_smears(l)
	var tex := Atlas.texture()
	# ink pass: every puff's contour goes down first, so overlapping smoke merges into one inked shape
	var ink_a := 0.72 if l.idx == L.BACK else 0.26 # launch smoke is inked, floor dust stays light
	for p in l.parts:
		if p.curve == Cv.PUFF and p.t >= 0.0:
			var pu := p.t / p.life
			var ps := p.size * _puff_scale(p, pu) + Vector2(4.4, 4.4)
			l.draw_set_transform(p.pos, p.rot, Vector2.ONE)
			l.draw_texture_rect_region(tex, Rect2(-ps * 0.5, ps), p.reg, Color(INK, ink_a * p.col.a * (1.0 - smoothstep(0.5, 0.95, pu))))
	for p in l.parts:
		if p.t < 0.0:
			continue
		var u := p.t / p.life
		var a := 1.0
		var k := 1.0 + p.grow * u
		match p.curve:
			Cv.FADE:
				a = 1.0 - u * u
			Cv.POP:
				var q := minf(u / 0.22, 1.0)
				k *= (0.45 + 0.55 * (1.0 - pow(1.0 - q, 3.0))) * (1.0 - smoothstep(0.6, 1.0, u) * 0.55)
				a = 1.0 - smoothstep(0.72, 1.0, u)
			Cv.RING:
				k = 0.12 + (1.0 + p.grow) * (1.0 - pow(1.0 - u, 3.0))
				a = 1.0 - smoothstep(0.35, 1.0, u)
			Cv.PUFF:
				# swell, then shrink away: reads as solid drawn smoke, never as torn paper
				k = _puff_scale(p, u)
				a = 1.0 - smoothstep(0.55, 1.0, u)
			Cv.HOLD:
				a = 1.0 - smoothstep(0.7, 1.0, u)
		var c := p.col
		c.a *= a
		var s := p.size * k
		l.draw_set_transform(p.pos, p.rot, Vector2.ONE)
		l.draw_texture_rect_region(tex, Rect2(-s * 0.5, s), p.reg, c)
	l.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if l.idx == L.FRONT:
		_draw_fragments(l)
		_draw_nums(l)


func _draw_fragments(layer: Layer) -> void:
	for fragment in fragments:
		if not fragment.on:
			continue
		var alpha := 1.0 - smoothstep(0.3, 1.0, fragment.t / fragment.life)
		var size := fragment.size
		layer.draw_set_transform(fragment.pos, fragment.angle)
		var shape := PackedVector2Array([Vector2(-size.x * 0.5, -size.y * 0.5),
			Vector2(size.x * 0.37, -size.y * 0.5), Vector2(size.x * 0.5, -size.y * 0.1),
			Vector2(size.x * 0.38, size.y * 0.15), Vector2(size.x * 0.47, size.y * 0.45),
			Vector2(-size.x * 0.5, size.y * 0.5)])
		layer.draw_colored_polygon(shape, Color(fragment.color, alpha))
		var edge := shape.duplicate()
		edge.append(shape[0])
		layer.draw_polyline(edge, Color(INK, alpha * 0.85), 1.8, true)
		layer.draw_line(Vector2(-size.x * 0.46, -size.y * 0.2), Vector2(size.x * 0.3, -size.y * 0.2),
			Color(fragment.color.lightened(0.45), alpha), 1.5, true)
		if fragment.metal:
			layer.draw_line(Vector2(-size.x * 0.48, size.y * 0.3), Vector2(size.x * 0.37, size.y * 0.3), Color(HOT, alpha * 0.8), 1.2, true)
		else:
			for j in 2:
				var x := size.x * (-0.24 + j * 0.38)
				layer.draw_line(Vector2(x, -size.y * 0.5), Vector2(x, size.y * 0.5), Color(fragment.color.darkened(0.32), alpha), 2.4, true)
	layer.draw_set_transform(Vector2.ZERO)


func _puff_scale(p: P, u: float) -> float:
	return (0.45 + 0.55 * (1.0 - pow(1.0 - u, 2.5)) + p.grow * u) * (1.0 - 0.7 * smoothstep(0.4, 1.0, u))


# ---------------------------------------------------------------- ribbons
func _strip(l: Layer, pts: PackedVector2Array, widths: PackedFloat32Array, cols: PackedColorArray, inner: float) -> void:
	var n := pts.size()
	if n < 2:
		return
	var v := PackedVector2Array()
	var uv := PackedVector2Array()
	var cc := PackedColorArray()
	var idx := PackedInt32Array()
	v.resize(n * 2)
	uv.resize(n * 2)
	cc.resize(n * 2)
	for i in n:
		var d := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)])
		var nn := Vector2(d.y, -d.x).normalized() if d.length_squared() > 0.001 else Vector2.UP
		v[i * 2] = pts[i] + nn * widths[i] * (1.0 - inner)
		v[i * 2 + 1] = pts[i] - nn * widths[i] * inner
		var u := float(i) / (n - 1)
		uv[i * 2] = Vector2(u, 0.0)
		uv[i * 2 + 1] = Vector2(u, 1.0)
		cc[i * 2] = cols[i]
		cc[i * 2 + 1] = cols[i]
		if i > 0:
			var b := i * 2
			idx.append_array(PackedInt32Array([b - 2, b - 1, b, b, b - 1, b + 1]))
	RenderingServer.canvas_item_add_triangle_array(l.get_canvas_item(), idx, v, cc, uv,
		PackedInt32Array(), PackedFloat32Array(), SMEAR.get_rid())


func _draw_smears(l: Layer) -> void:
	const N := 18
	for s in smears:
		if not s.on or s.t < 0.0:
			continue
		var u := s.t / s.dur
		var head := 1.0 - pow(1.0 - minf(u * 2.4, 1.0), 2.0)
		var tail := smoothstep(0.22, 1.0, u)
		if head - tail < 0.02:
			continue
		var fade := 1.0 - smoothstep(0.6, 1.0, u)
		for pass_i in 2:
			var pts := PackedVector2Array()
			var ws := PackedFloat32Array()
			var cs := PackedColorArray()
			for i in N:
				var f := float(i) / (N - 1)
				var k := lerpf(tail, head, f)
				var q: Vector2
				if s.line:
					q = s.radius * (k - 0.55)
				else:
					var a := lerpf(s.a0, s.a1, k)
					q = Vector2(cos(a) * s.radius.x, sin(a) * s.radius.y).rotated(s.tilt)
				pts.append(s.origin + s.center + q)
				var w := s.width * pow(f, 0.75) * (1.0 - 0.25 * u)
				if s.line:
					w = s.width * sin(clampf(f * 0.92 + 0.04, 0.0, 1.0) * PI) ** 0.6 * (1.0 - 0.6 * u)
				ws.append(w * (1.22 if pass_i == 0 else 1.0))
				var c := INK if pass_i == 0 else s.col.lerp(Color(1, 1, 1), smoothstep(0.45, 1.0, f))
				c.a = (0.55 if pass_i == 0 else 0.95) * fade * smoothstep(0.0, 0.35, f)
				cs.append(c)
			_strip(l, pts, ws, cs, 0.5 if s.line else 0.82)


func _draw_trails(l: Layer) -> void:
	for k: int in trails:
		var tr: Trail = trails[k]
		var n := tr.pts.size()
		if n < 3:
			continue
		for pass_i in 2:
			var ws := PackedFloat32Array()
			var cs := PackedColorArray()
			for i in n:
				var f := float(i) / (n - 1)
				var alive := 1.0 - clampf(tr.age[i] / tr.life, 0.0, 1.0)
				ws.append(tr.width * (0.25 + 0.75 * f) * (0.3 + 0.7 * alive) * (1.2 if pass_i == 0 else 1.0))
				var c := INK if pass_i == 0 else tr.col.lerp(Color.WHITE, f * f * 0.8)
				c.a = alive * (0.4 if pass_i == 0 else 0.85) * smoothstep(0.0, 0.3, f)
				cs.append(c)
			_strip(l, tr.pts, ws, cs, 0.5)


## Extends the motion trail of a limb. Call once per frame while a strike travels.
func trail_point(id: int, pos: Vector2, col: Color, width: float, life: float = 0.2) -> void:
	var tr: Trail = trails.get(id)
	if tr == null:
		tr = Trail.new()
		trails[id] = tr
	tr.col = col
	tr.width = width
	tr.life = life
	var n := tr.pts.size()
	if n > 0:
		var gap := tr.pts[n - 1].distance_to(pos)
		if gap < 3.0:
			return
		if gap > 220.0:
			tr.pts.clear()
			tr.age.clear()
	tr.pts.append(pos)
	tr.age.append(0.0)
	if tr.pts.size() > 40:
		tr.pts.remove_at(0)
		tr.age.remove_at(0)


func _smear() -> Smear:
	var best := smears[0]
	for s in smears:
		if not s.on:
			best = s
			break
		if s.t > best.t:
			best = s
	best.on = true
	best.t = 0.0
	best.line = false
	best.tilt = 0.0
	return best


## A crescent left by a kick or swing: an ellipse arc from a0 to a1 round `center` (relative to the fighter).
func smear_arc(owner: int, origin: Vector2, center: Vector2, radius: Vector2, a0: float, a1: float, width: float,
		dur: float, col: Color, tilt: float = 0.0) -> void:
	var s := _smear()
	s.owner = owner
	s.origin = origin
	s.center = center
	s.radius = radius
	s.a0 = a0
	s.a1 = a1
	s.width = width
	s.dur = dur
	s.col = col
	s.tilt = tilt


## A straight thrust: `along` is the full travel vector, centred slightly behind `center`.
func smear_line(owner: int, origin: Vector2, center: Vector2, along: Vector2, width: float, dur: float, col: Color) -> void:
	var s := _smear()
	s.owner = owner
	s.origin = origin
	s.center = center
	s.radius = along
	s.width = width
	s.dur = dur
	s.col = col
	s.line = true


# ---------------------------------------------------------------- damage numbers
func damage_number(pos: Vector2, tenths: int, strength: float, col: Color) -> void:
	if not show_numbers or tenths <= 0:
		return
	var best := nums[0]
	for n in nums:
		if not n.on:
			best = n
			break
		if n.t > best.t:
			best = n
	best.on = true
	best.t = 0.0
	var s := str(maxi(1, roundi(tenths / 10.0)))
	# numbers from the same flurry climb out of each other's way
	for n in nums:
		if n.on and n != best and n.t < 0.6 and n.pos.distance_to(pos) < 110.0:
			n.pos.y -= n.size * 0.8
	best.text = PackedStringArray()
	for ch in s:
		best.text.append("d_" + ch)
	best.pos = pos + Vector2(_r(-14, 14), _r(-8, 4))
	best.vel = Vector2(_r(-50, 50), -190.0 - 90.0 * strength)
	best.size = 25.0 + 27.0 * strength
	best.col = col


func _draw_nums(l: Layer) -> void:
	var tex := Atlas.texture()
	for n in nums:
		if not n.on:
			continue
		# solid until the end, then it shrinks out quickly: fill and contour leave together
		var pop := (1.0 + 0.7 * exp(-n.t * 22.0) * cos(n.t * 30.0)) * (1.0 - 0.75 * smoothstep(0.66, 0.8, n.t))
		var a := 1.0 - smoothstep(0.74, 0.8, n.t)
		var h := n.size * pop
		var total := 0.0
		for d in n.text:
			var r := Atlas.region(d)
			total += r.size.x * h / 88.0 * 0.82
		var x := -total * 0.5
		l.draw_set_transform(n.pos, -0.07, Vector2.ONE)
		for d in n.text:
			var r := Atlas.region(d)
			var w := r.size.x * h / 88.0
			l.draw_texture_rect_region(tex, Rect2(x, -h * 0.5, w, h), r, Color(n.col, a))
			x += w * 0.82
	l.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------------------------------------------------------- composed effects
func _n(count: float) -> int:
	return int(ceilf(count * density)) if density > 0.0 else 0


## A strike lands. dir = launch direction, k = knockback 0..1, kind = hand | foot | heavy.
func impact(pos: Vector2, dir: Vector2, k: float, kind: String, col: Color, crit: bool) -> void:
	var big := kind == "heavy" or k > 0.62 or crit
	var s := lerpf(50.0, 250.0, pow(k, 0.85))
	var ang := dir.angle()
	var life := lerpf(0.15, 0.30, k)
	var base: Rect2
	var aspect := Vector2.ONE
	if big:
		base = _pick("hit_heavy_", 3)
		s *= 1.2
	elif kind == "foot":
		base = _pick("hit_foot_", 2)
		aspect = Vector2(1.5, 0.875)
	else:
		base = _pick("hit_hand_", 3)
	var p := spawn(L.FRONT, base, pos, Vector2(s, s) * aspect, life, col, Cv.POP)
	if p:
		p.rot = ang if kind == "foot" and not big else _r(0, TAU)
		p.grow = 0.18
	p = spawn(L.FRONT, _pick("core_", 2), pos, Vector2(s, s) * 0.62 * aspect, life * 0.72, HOT, Cv.POP)
	if p:
		p.rot = ang
	spawn(L.ADD, Atlas.region("glow"), pos, Vector2(s, s) * 2.1, life * 1.1, Color(col, 0.42), Cv.FADE)
	if k > 0.16 or big:
		p = spawn(L.FRONT, Atlas.region("ring"), pos, Vector2(s * 0.55, s * 1.35), life * 0.95, Color(1, 1, 1, 0.7), Cv.RING)
		if p:
			p.rot = ang
	# directional ink streaks, thrown mostly along the launch
	for i in _n(4.0 + 9.0 * k):
		var a := ang + _r(-0.75, 0.75) if i % 4 != 0 else _r(0, TAU)
		var v := _r(260, 620) * (0.7 + k)
		p = spawn(L.FRONT, Atlas.region("streak_" + str(i % 2)), pos + Vector2.from_angle(a) * s * 0.28,
			Vector2(_r(36, 84) * (0.7 + k), _r(5, 9)), _r(0.14, 0.26), HOT if i % 2 else col, Cv.FADE)
		if p:
			p.vel = Vector2.from_angle(a) * v
			p.rot = a
			p.drag = 7.0
	for i in _n(3.0 + 7.0 * k):
		var a2 := ang + _r(-1.3, 1.3)
		p = spawn(L.ADD, Atlas.region("spark_dot"), pos, Vector2.ONE * _r(8, 17), _r(0.25, 0.5), Color(col.lerp(HOT, 0.5), 0.95))
		if p:
			p.vel = Vector2.from_angle(a2) * _r(160, 520)
			p.grav = 700.0
			p.drag = 2.5
	if crit:
		p = spawn(L.ADD, Atlas.region("glint"), pos, Vector2(s * 1.9, s * 1.1), 0.22, Color(col.lerp(Color.WHITE, 0.6), 0.6), Cv.POP)
		p = spawn(L.FRONT, Atlas.region("ring_thin"), pos, Vector2.ONE * s * 1.45, 0.30, Color(col, 0.55), Cv.RING)
	if k > 0.5:
		for i in _n(4):
			puff(pos + Vector2(_r(-16, 16), _r(-16, 16)), dir.rotated(_r(-0.6, 0.6)) * _r(60, 190), _r(34, 58), 0.42, L.BACK, dust_color)


func puff(pos: Vector2, vel: Vector2, size: float, life: float, layer: int, col: Color) -> P:
	var p := spawn(layer, _pick("puff_", 4), pos, Vector2(1.2, 1.0) * size, life, col, Cv.PUFF)
	if p:
		p.vel = vel
		p.drag = 4.5
		p.rot = _r(-0.5, 0.5)
		p.spin = _r(-1.2, 1.2)
		p.grow = 0.25
	return p


func dust_step(pos: Vector2, facing: float, strength: float = 0.5) -> void:
	if density > 0.0:
		for i in 3:
			puff(pos + Vector2(-facing * (4.0 + i * 9.0), -4.0 - i), Vector2(-facing * _r(40, 120), _r(-34, -8)), (13.0 + 9.0 * strength) * (1.0 - i * 0.22), 0.26 + 0.05 * i, L.FRONT, Color(dust_color, 0.8))


func dust_skid(pos: Vector2, facing: float, strength: float = 1.0) -> void:
	var p := spawn(L.FRONT, _pick("skid_", 2), pos + Vector2(facing * 24.0, -13.0), Vector2(94 * signf(facing), 36) * (0.7 + 0.4 * strength), 0.34, dust_color, Cv.PUFF)
	if p:
		p.vel = Vector2(facing * 120.0, -8.0)
		p.drag = 5.0
	dust_step(pos, facing, strength)


func dust_jump(pos: Vector2, vx: float) -> void:
	for i in _n(4):
		var sx := -1.0 if i % 2 else 1.0
		puff(pos + Vector2(sx * _r(4, 18), -6), Vector2(sx * _r(60, 150) - vx * 0.12, _r(-46, -8)), _r(20, 34), _r(0.28, 0.4), L.FRONT, dust_color)
	var p := spawn(L.GROUND, Atlas.region("ring_thin"), pos, Vector2(110, 24), 0.26, Color(1, 1, 1, 0.55), Cv.RING)
	if p:
		p.grow = 0.1


func ring_jump(pos: Vector2, col: Color) -> void:
	spawn(L.BACK, Atlas.region("ring"), pos, Vector2(120, 38), 0.32, Color(1, 1, 1, 0.8), Cv.RING)
	spawn(L.ADD, Atlas.region("glow"), pos, Vector2(120, 50), 0.22, Color(col, 0.4))
	for i in _n(5):
		var p := spawn(L.BACK, Atlas.region("streak_1"), pos + Vector2(_r(-34, 34), _r(4, 24)), Vector2(_r(24, 44), 5), 0.24, Color(1, 1, 1, 0.7))
		if p:
			p.rot = PI * 0.5
			p.vel = Vector2(0, _r(140, 300))


func dust_land(pos: Vector2, k: float) -> void:
	for i in _n(4.0 + 6.0 * k):
		var sx := -1.0 if i % 2 else 1.0
		puff(pos + Vector2(sx * _r(8, 24), -6), Vector2(sx * _r(80, 230) * (0.7 + k), _r(-50, -6) * (0.6 + k)), _r(20, 34) * (0.9 + 0.6 * k), _r(0.3, 0.48), L.FRONT, dust_color)
	if k > 0.35:
		spawn(L.GROUND, Atlas.region("ring"), pos, Vector2(230, 42) * (0.6 + k * 0.7), 0.34, Color(1, 1, 1, 0.6), Cv.RING)


## A dive or slam meets the floor: cracks stay for a moment, a flat ring runs outward, chips jump.
func ground_impact(pos: Vector2, k: float, col: Color) -> void:
	var s := 0.65 + 0.75 * k
	var p := spawn(L.GROUND, _pick("crack_", 2), pos + Vector2(0, 5), Vector2(330, 74) * s, 1.5, Color(1, 1, 1, 0.95), Cv.HOLD)
	p = spawn(L.GROUND, Atlas.region("ring"), pos, Vector2(430, 82) * s, 0.42, Color(1, 1, 1, 0.95), Cv.RING)
	p = spawn(L.GROUND, Atlas.region("ring_thin"), pos, Vector2(560, 100) * s, 0.5, Color(col, 0.8), Cv.RING)
	p = spawn(L.FRONT, _pick("hit_foot_", 2), pos + Vector2(0, -12), Vector2(230, 96) * s, 0.2, col, Cv.POP)
	spawn(L.ADD, Atlas.region("glow"), pos, Vector2(420, 180) * s, 0.28, Color(col, 0.5))
	for i in _n(8.0 + 8.0 * k):
		var sx := -1.0 if i % 2 else 1.0
		puff(pos + Vector2(sx * _r(10, 60) * s, -8), Vector2(sx * _r(140, 420) * s, _r(-120, -10)), _r(30, 56) * s, _r(0.38, 0.62), L.FRONT, dust_color)
	for i in _n(5.0 + 7.0 * k):
		p = spawn(L.FRONT, _pick("chip_", 3), pos + Vector2(_r(-40, 40) * s, -6), Vector2.ONE * _r(9, 20), _r(0.5, 0.9), dust_color.darkened(0.25), Cv.HOLD)
		if p:
			p.vel = Vector2(_r(-260, 260), _r(-620, -240) * (0.6 + 0.5 * k))
			p.grav = 1900.0
			p.spin = _r(-16, 16)
			p.floor_y = pos.y - 3.0


func block_hit(pos: Vector2, dir: float, k: float, col: Color) -> void:
	var p := spawn(L.FRONT, _pick("hit_foot_", 2), pos, Vector2(120, 80) * (0.7 + k), 0.17, Color(0.78, 0.92, 1.0), Cv.POP)
	if p:
		p.rot = PI * 0.5
	spawn(L.ADD, Atlas.region("glow"), pos, Vector2(150, 210), 0.2, Color(col, 0.5))
	for i in _n(7):
		var a := (0.0 if dir > 0.0 else PI) + _r(-1.1, 1.1)
		p = spawn(L.FRONT, Atlas.region("streak_1"), pos, Vector2(_r(24, 48), 5), _r(0.14, 0.24), Color(0.9, 0.97, 1.0))
		if p:
			p.rot = a
			p.vel = Vector2.from_angle(a) * _r(220, 480)
			p.drag = 6.0


func guard_break(pos: Vector2, col: Color) -> void:
	for i in _n(16):
		var a := i * TAU / 16.0 + _r(-0.15, 0.15)
		var p := spawn(L.FRONT, _pick("chip_", 3), pos + Vector2.from_angle(a) * 60.0, Vector2.ONE * _r(16, 32), _r(0.45, 0.8), col.lightened(0.55), Cv.HOLD)
		if p:
			p.vel = Vector2.from_angle(a) * _r(220, 460)
			p.grav = 900.0
			p.drag = 1.6
			p.spin = _r(-14, 14)
	spawn(L.FRONT, _pick("hit_heavy_", 3), pos, Vector2.ONE * 250.0, 0.28, col, Cv.POP)
	spawn(L.FRONT, Atlas.region("ring"), pos, Vector2.ONE * 320.0, 0.42, Color.WHITE, Cv.RING)
	spawn(L.ADD, Atlas.region("glow"), pos, Vector2.ONE * 480.0, 0.34, Color(col, 0.7))


func counter(pos: Vector2, col: Color) -> void:
	spawn(L.ADD, Atlas.region("glint"), pos, Vector2(420, 260), 0.34, Color(1, 1, 1, 1), Cv.POP)
	spawn(L.FRONT, Atlas.region("ring"), pos, Vector2.ONE * 230.0, 0.34, col, Cv.RING)
	spawn(L.FRONT, Atlas.region("ring_thin"), pos, Vector2.ONE * 330.0, 0.44, Color.WHITE, Cv.RING)
	for i in _n(8):
		var a := i * TAU / 8.0
		var p := spawn(L.FRONT, Atlas.region("streak_0"), pos + Vector2.from_angle(a) * 70.0, Vector2(70, 9), 0.24, HOT)
		if p:
			p.rot = a + PI
			p.vel = -Vector2.from_angle(a) * 230.0


func whoosh_lines(pos: Vector2, dir: Vector2, count: int, col: Color, spread: float = 60.0) -> void:
	var side := dir.orthogonal()
	for i in _n(count):
		var p := spawn(L.BACK, Atlas.region("streak_" + str(i % 2)), pos + side * _r(-spread, spread) - dir * _r(0, 50),
			Vector2(_r(70, 150), _r(4, 8)), _r(0.14, 0.24), Color(col, 0.7))
		if p:
			p.rot = dir.angle()
			p.vel = -dir * _r(60, 200)


func launch_smoke(pos: Vector2, vel: Vector2, k: float) -> void:
	puff(pos + Vector2(_r(-7, 7), _r(-7, 7)), vel * 0.05, lerpf(34, 74, k), lerpf(0.34, 0.6, k), L.BACK, dust_color.lerp(Color.WHITE, 0.4))


func wisp(pos: Vector2, vel: Vector2, size: float = 1.0) -> void:
	if density <= 0.0:
		return
	var p := spawn(L.BACK, _pick("wisp_", 3), pos, Vector2(17, 32) * size * _r(0.7, 1.2), _r(0.5, 0.9), Color(0.03, 0.03, 0.035, 0.85))
	if p:
		p.vel = vel + Vector2(_r(-12, 12), _r(-64, -34))
		p.rot = _r(-0.4, 0.4)
		p.spin = _r(-0.6, 0.6)
		p.grow = 0.35
		p.sway = _r(0.4, 1.0)


func mote(pos: Vector2, col: Color, size: float = 8.0, glint: bool = false) -> void:
	if density <= 0.0:
		return
	var p := spawn(L.ADD, Atlas.region("glint" if glint else "spark_dot"), pos, Vector2.ONE * size, _r(0.6, 1.1), Color(col, 0.85))
	if p:
		p.vel = Vector2(_r(-8, 8), _r(-70, -30))
		p.sway = _r(0.3, 0.9)


## Side: 0 left, 1 right, 2 top, 3 bottom. The burst fires back into the arena.
func ko_burst(pos: Vector2, side: int, col: Color) -> void:
	var dir: Vector2 = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP][clampi(side, 0, 3)]
	var a0 := dir.angle()
	var p: P
	for i in maxi(_n(20), 6):
		var a := a0 + _r(-0.42, 0.42)
		p = spawn(L.FRONT, Atlas.region("streak_0"), pos + dir * _r(60, 260), Vector2(_r(320, 860), _r(18, 62)), _r(0.35, 0.65),
			[col, Color.WHITE, col.lightened(0.45)][i % 3], Cv.FADE)
		if p:
			p.rot = a
			p.vel = Vector2.from_angle(a) * _r(700, 1900)
			p.drag = 4.0
			p.t = -_r(0.0, 0.07)
	for i in 3:
		p = spawn(L.FRONT, Atlas.region("ring"), pos + dir * (60.0 + i * 120.0), Vector2(170, 620 + i * 160.0), 0.5 + i * 0.09, Color.WHITE if i % 2 == 0 else col, Cv.RING)
		if p:
			p.rot = a0
			p.t = -i * 0.05
	p = spawn(L.FRONT, _pick("hit_heavy_", 3), pos + dir * 40.0, Vector2(760, 760), 0.42, col, Cv.POP)
	p = spawn(L.FRONT, _pick("core_", 2), pos + dir * 40.0, Vector2(470, 470), 0.34, HOT, Cv.POP)
	spawn(L.ADD, Atlas.region("glow"), pos + dir * 90.0, Vector2(1300, 1300), 0.5, Color(col, 0.75))
	for i in _n(16):
		puff(pos + dir * _r(0, 90) + dir.orthogonal() * _r(-90, 90), dir.rotated(_r(-0.7, 0.7)) * _r(200, 900), _r(70, 130), _r(0.55, 0.95), L.BACK, col.lerp(Color.WHITE, 0.55))
	for i in _n(18):
		p = spawn(L.ADD, Atlas.region("spark_dot"), pos, Vector2.ONE * _r(16, 32), _r(0.6, 1.2), Color(col.lerp(HOT, 0.4), 1))
		if p:
			p.vel = dir.rotated(_r(-0.8, 0.8)) * _r(400, 1500)
			p.grav = 800.0
			p.drag = 1.8


func respawn(pos: Vector2, col: Color) -> void:
	spawn(L.ADD, Atlas.region("shaft"), pos + Vector2(0, -170), Vector2(230, 520), 0.7, Color(col, 0.6))
	spawn(L.BACK, Atlas.region("ring"), pos, Vector2(240, 60), 0.5, Color.WHITE, Cv.RING)
	for i in _n(10):
		mote(pos + Vector2(_r(-60, 60), _r(-20, 10)), col, _r(8, 16), i % 3 == 0)


# ---------------------------------------------------------------- pickups and finishers
## At the old grip, not the floor: readable broken sections bridge the weapon's
## removal and return to unarmed. Twenty-four reusable pieces cover all six slots.
func weapon_break(at: Vector2, kind: String = "staff", skin: String = "", face: float = 1.0) -> void:
	var metal := kind in ["sword", "dual_swords"]
	var color := Color("a3c6d6") if metal else Color("ba935b")
	const SKIN_COLORS := {"obsidian": Color("514955"), "gold": Color("d8b158"), "crimson": Color("a84642"),
		"marble": Color("d6d0c3"), "emerald": Color("4a9f83"), "blue": Color("587ebc"),
		"blossom": Color("d39cb8"), "hardwood": Color("986d42")}
	color = SKIN_COLORS.get(skin, color)
	var count := 2 if density <= 0 else (4 if kind in ["batons", "dual_swords"] else 3)
	for j in count:
		var piece: Fragment
		for candidate in fragments:
			if not candidate.on:
				piece = candidate
				break
		if piece == null:
			break
		piece.on = true
		piece.t = 0
		piece.life = 0.46 if reduce_motion else 0.63 + j * 0.035
		piece.metal = metal
		piece.color = color
		var side := -1.0 if j % 2 else 1.0
		piece.pos = at + Vector2(side * (16 + j * 6), (j - 1) * 7)
		piece.vel = Vector2(side * (95 + j * 36) + face * 40, -155 - j * 22)
		piece.angle = side * (0.14 + j * 0.21)
		piece.spin = side * (2.4 + j * 0.6)
		piece.size = Vector2(27 + j * 7, 6 if metal else 8) if kind in ["batons", "dual_swords"] else Vector2(48 + j * 12, 7 if metal else 9)
	spawn(L.FRONT, Atlas.region("streak_1"), at, Vector2(43, 6), 0.13, HOT, Cv.POP)
	for j in _n(5):
		var p := spawn(L.FRONT, _pick("chip_", 3), at, Vector2(5, 11), 0.38, color.lightened(0.2))
		if p:
			p.vel = Vector2(_r(-155, 155), _r(-170, -70))
			p.grav = 690
			p.spin = _r(-5, 5)
	if metal and density > 0:
		spawn(L.ADD, Atlas.region("glint"), at, Vector2(58, 35), 0.17, Color(HOT, 0.6), Cv.POP)
	layers[L.FRONT].queue_redraw()


## Purchased ultimate accents are small and capped; the signature warning,
## hitbox and palette always remain legible. No gameplay data is read or changed.
func ultimate_accent(at: Vector2, effect: String, signature: Color, impact_: bool = false) -> void:
	if effect not in ["ink", "embers", "lotus", "frost"] or density <= 0:
		return
	var color: Color = {"ink": Color("e7e1d3"), "embers": Color("ffae66"),
		"lotus": Color("ecb6cf"), "frost": Color("a4d9ff")}[effect]
	for j in _n(12 if impact_ else 7):
		var angle := -PI + _r(0.12, PI - 0.12)
		var region := "streak_1" if effect in ["ink", "lotus"] else "spark_dot"
		var size := Vector2(18, 6) if effect in ["ink", "lotus"] else Vector2.ONE * _r(5, 9)
		var layer := L.FRONT if effect in ["ink", "lotus"] else L.ADD
		var p := spawn(layer, Atlas.region(region), at - Vector2(0, 36), size, _r(0.35, 0.68), color)
		if p:
			p.vel = Vector2.from_angle(angle) * _r(90, 225)
			p.drag = 1.8
			p.grav = 110 if effect == "embers" else 240
			p.rot = angle
			p.spin = _r(-2, 2)
	if effect == "ink":
		for j in _n(3):
			puff(at - Vector2(0, 23), Vector2(_r(-60, 60), -70), 18, 0.35, L.BACK, Color(INK, 0.75))
	elif impact_:
		spawn(L.ADD, Atlas.region("glow"), at, Vector2(180, 50), 0.25, Color(color.lerp(signature, 0.3), 0.2))


func weapon_burst(at: Vector2, appeared: bool, discarded: bool) -> void:
	var col := Color("ffcf65") if discarded else Color("5dffd4")
	var mid := at - Vector2(0, 90 if discarded else 14)
	if appeared:
		spawn(L.ADD, Atlas.region("shaft"), mid - Vector2(0, 23), Vector2(86, 127), 0.27, Color(col, 0.34))
	if not discarded:
		spawn(L.ADD, Atlas.region("glint"), mid, Vector2(38, 27), 0.14, Color.WHITE, Cv.POP)
	for j in _n(5):
		var dir := Vector2.from_angle(j * 2.4)
		var p := spawn(L.FRONT, Atlas.region("chip_" + str(j % 3)), mid, Vector2(9, 12), _r(0.29, 0.54), col)
		if p:
			p.vel = dir * _r(110, 270) + Vector2(0, -110)
			p.spin = _r(-11, 11)
			p.grav = 1060 if discarded else 330


func holy_motes(at: Vector2, consumed: bool) -> void:
	const SUN := Color("ffd358")
	if density <= 0.0:
		return
	spawn(L.ADD, Atlas.region("glint"), at, Vector2(168, 149), 0.32, SUN, Cv.POP)
	spawn(L.FRONT, Atlas.region("ring_thin"), at, Vector2.ONE * (153 if consumed else 78), 0.34, SUN, Cv.RING)
	for j in _n(22 if consumed else 7):
		var dir := Vector2.from_angle(j * 2.4)
		var p := spawn(L.FRONT, Atlas.region("glint" if j % 3 == 0 else "spark_dot"), at + dir * 13,
			Vector2.ONE * (39 if j % 3 == 0 else 11), _r(0.31, 0.67), SUN if j % 2 == 0 else HOT)
		if p:
			p.vel = dir * (_r(140, 380) if consumed else _r(32, 95))
			p.grav = 320
			p.drag = 2.7
			p.spin = _r(-3, 3)


func sky_launch(at: Vector2) -> void:
	dust_land(at, 1.0)
	spawn(L.ADD, Atlas.region("shaft"), at - Vector2(0, 230), Vector2(210, 610), 0.37, Color("79dfff"))
	for j in _n(14):
		var p := spawn(L.BACK, Atlas.region("streak_0"), at + Vector2(_r(-67, 67), -37),
			Vector2(_r(100, 211), _r(4, 14)), _r(0.24, 0.43), HOT if j % 3 == 0 else Color("9ffaff"))
		if p:
			p.rot = -PI * 0.5 + _r(-0.12, 0.12)
			p.vel = Vector2.from_angle(p.rot) * _r(480, 1410)


func finisher(at: Vector2, face: float, id: String, col: Color) -> void:
	if id == "kyle":
		holy_motes(at, true)
		spawn(L.ADD, Atlas.region("shaft"), at - Vector2(0, 125), Vector2(110, 420), 0.32, Color(col, 0.41))
	elif id == "isaiah":
		# The moving crescent already carries the impact. Leave the boot and
		# the defender's silhouette visible while the pressure wave passes.
		var p := spawn(L.BACK, Atlas.region("ring_thin"), at + Vector2(face * 49, -6),
				Vector2(99, 213), 0.22, Color(col, 0.8), Cv.RING)
		if p:
			p.rot = -0.13 * face
		whoosh_lines(at + Vector2(face * 94, 0), Vector2(face, -0.14), 6, col, 52)
	else:
		whoosh_lines(at + Vector2(face * 57, -7), Vector2(face, -0.07), 4, Color.WHITE, 35)


func absolute_ko(at: Vector2, inward: float) -> void:
	const EMBER := Color("ff6f42")
	for j in 4:
		var p := spawn(L.BACK, Atlas.region("streak_0"), at + Vector2(365 * inward, 43),
			Vector2(1410, 158 - j * 33), 0.42 + j * 0.05, EMBER if j % 2 == 0 else HOT)
		if p:
			p.rot = (0.12 + (j - 1) * 0.055) * inward
			p.vel = Vector2(inward * 280, 30)
	spawn(L.ADD, Atlas.region("glint"), at, Vector2(1080, 870), 0.44, EMBER, Cv.POP)
