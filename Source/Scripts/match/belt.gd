extends Node2D
## The two hanging belt tails. Verlet cloth strips in the fighter's parent space, solved at a fixed 120 Hz with
## interpolated anchors, so the motion is the same at any frame rate. Drawn as an inked ribbon.

const N := 7
const ROWS := (N - 1) * 2 + 1 + 2 ## smoothed rows, plus ink and feather rows at the cut end
const COLS := 9
# Paired vertices on each side of a colour boundary keep all five woven
# bands crisp as the cloth twists. Positions are fractions of half-width.
const BAND_EDGES := [-1.0, -0.61, -0.59, -0.21, -0.19, 0.19, 0.21, 0.59, 0.61, 1.0]
const SUBSTEP := 1.0 / 120.0
const GRAVITY := 1500.0
const MAX_SPEED := 2600.0
const TELEPORT := 150.0
const INK := Color(0.022, 0.02, 0.026)

var base := Color("#17171a")
var edge := Color("#4a4b55")
var length := 46.0
var width := 3.4
var outline := 0.4
var floor_y := INF
var stride_speed := 0.0
## Extra wind acceleration, px/s2. Decays on its own.
var gust := Vector2.ZERO
var wind := Vector2.ZERO
var owner_pos := Vector2.ZERO
var asleep := false
var striped := false

var _p: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]
var _q: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]
var _anchor := Vector2.ZERO
var _angle := 0.0
var _local := Vector2.ZERO
var _facing := 1.0
var _acc := 0.0
var _time := 0.0
var _calm := 0.0
var _ready_once := false
var _seed := 0.0
var _lag := Vector2.ZERO
var _breath := 0.0
var _rest_v := 0.0
var _idx := PackedInt32Array()
var _cols := PackedColorArray()
var _verts := PackedVector2Array()
var _line := PackedVector2Array()


func configure(def: Dictionary, seed_value: float = 0.0) -> void:
	base = Color(str(def.get("color", "#17171a")))
	edge = Color(str(def.get("edge", "#4a4b55")))
	length = clampf(float(def.get("length_px", 44)), 38.0, 46.0)
	# At the fighter's world scale, the entire ribbon including its contour
	# should match the width of the painted wrap, even when the tails overlap.
	width = clampf(float(def.get("width_px", 6)) * 0.56, 3.0, 3.5)
	striped = bool(def.get("dahn_bo_nim", false))
	if striped:
		base = Color("#a15b31")
		edge = Color("#cb8248")
		width = 4.5
	_seed = seed_value
	_ready_once = false
	_bake()


func add_gust(v: Vector2) -> void:
	gust = (gust + v).limit_length(9000.0)
	asleep = false
	_calm = 0.0


func _rest_dir(tail: int, angle: float) -> Vector2:
	var side := -1.0 if tail == 0 else 1.0
	return Vector2.DOWN.rotated(angle + side * 0.34 - 0.08 * _facing)


func _seg(tail: int) -> float:
	return length * (1.0 if tail == 0 else 0.84) / (N - 1)


func reset(anchor: Vector2, angle: float, facing: float) -> void:
	_anchor = anchor
	_angle = angle
	_facing = facing
	for k in 2:
		var pts := PackedVector2Array()
		var d := _rest_dir(k, angle).lerp(Vector2.DOWN, 0.5).normalized()
		for i in N:
			pts.append(anchor + d * _seg(k) * i)
		_p[k] = pts
		_q[k] = pts.duplicate()
	_acc = 0.0
	_ready_once = true
	asleep = false


## Advance to a new knot position. Call once per rendered frame.
func advance(delta: float, anchor: Vector2, angle: float, facing: float, origin: Vector2) -> void:
	owner_pos = origin
	if not anchor.is_finite():
		return
	if not _ready_once:
		reset(anchor, angle, facing)
		_local = anchor - origin
	# A new drawing moves the knot at once. Carry the tails along, or the small bob of an idle stance
	# would crack them like a whip. Real body travel still acts in full.
	var local := anchor - origin
	var jump := local - _local
	# A crouching drawing can move the knot by half a body in one frame.
	# Limit the resulting impulse without damping actual fighter movement.
	if jump.length_squared() > 81.0:
		jump -= jump.limit_length(3.0)
	_local = local
	if jump.length() > 0.01:
		for k in 2:
			for i in N:
				_p[k][i] += jump
				_q[k][i] += jump
		_anchor += jump
	var move := anchor - _anchor
	if move.length() > TELEPORT:
		for k in 2:
			for i in N:
				_p[k][i] += move
				_q[k][i] += move
		_anchor = anchor
		move = Vector2.ZERO
	delta = minf(delta, 0.1)
	_time += delta
	if facing != _facing:
		asleep = false
		_calm = 0.0
	# asleep: hang at rest and breathe, no solving
	var still := move.length() < 0.35 * maxf(delta * 60.0, 0.2) and absf(angle_difference(angle, _angle)) < 0.02 and gust.length() < 60.0
	if asleep and still:
		_breath = minf(_breath + delta * 0.8, 1.0)
		for k in 2:
			for i in N:
				_p[k][i] += move
				_q[k][i] = _p[k][i]
		_anchor = anchor
		_angle = angle
		queue_redraw()
		return
	if _breath > 0.0:
		for k in 2:
			for i in N:
				var off := _breathe(k, float(i) / (N - 1))
				_p[k][i] += off
				_q[k][i] += off
		_breath = 0.0
	asleep = false
	_acc += delta
	var steps := int(_acc / SUBSTEP)
	if steps > 0:
		_acc -= steps * SUBSTEP
		var tip0 := _p[0][N - 1]
		var a0 := _anchor
		var g0 := _angle
		for s in steps:
			var f := float(s + 1) / steps
			_solve(a0.lerp(anchor, f), lerp_angle(g0, angle, f), facing)
		_anchor = anchor
		_angle = angle
		_facing = facing
		gust *= exp(-7.0 * delta)
		_rest_v = lerpf(_rest_v, _p[0][N - 1].distance_to(tip0) / (steps * SUBSTEP), 0.25)
		_calm = _calm + delta if _rest_v < 14.0 and still else 0.0
		if _calm > 0.6:
			asleep = true
	# between two solver steps the knot has already moved on: draw the root where it is now
	_lag = anchor - _anchor
	queue_redraw()


func _breathe(k: int, u: float) -> Vector2:
	return Vector2(sin(_time * 1.7 + _seed + k * 0.9 - u * 1.4) * 4.4 * u * u * _breath, 0.0)


func _solve(anchor: Vector2, angle: float, facing: float) -> void:
	const H := SUBSTEP
	for k in 2:
		var p := _p[k]
		var q := _q[k]
		var seg := _seg(k)
		var phase := _seed + k * 1.7
		var rest := _rest_dir(k, angle)
		var push := Vector2(sin(_time * 1.9 + phase) * 170.0, GRAVITY) + wind * 2.4
		var blow := gust * (1.0 + 0.2 * sin(_time * 23.0 + phase))
		var flap := sin(_time * 34.0 + phase * 2.0)
		var up := anchor
		for i in range(1, N):
			var u := float(i) / (N - 1)
			var here := p[i]
			var v := (here - q[i]) / H
			# cloth drag: strong across the face of the strip, weak along it
			var tang := (here - up).normalized()
			var across := v - tang * v.dot(tang)
			up = here
			# flutter grows with speed, so running and falling make the tails snap
			var wave := flap if i % 2 == 0 else -flap
			v += (push - across * 4.6 - v * 2.4 + blow * (0.35 + 0.65 * u) + tang.orthogonal() * (wave * minf(across.length() * 1.1, 620.0) * u)) * H
			q[i] = here
			p[i] = here + v.limit_length(MAX_SPEED) * H
		p[0] = anchor
		q[0] = anchor
		# the knot holds the first segment out, and woven cotton resists bending further down
		p[1] = p[1].lerp(anchor + rest * seg, 0.16)
		# (equal and opposite pushes on each joint: a one-sided push would feed energy in and make the tail kick by itself)
		for i in range(2, N):
			var off := ((p[i - 2] + p[i]) * 0.5 - p[i - 1]) * (0.22 if i < N - 1 else 0.5)
			p[i - 1] += off
			q[i - 1] += off * 0.6
			p[i] -= off * 0.5
			q[i] -= off * 0.3
			if i > 2:
				p[i - 2] -= off * 0.5
				q[i - 2] -= off * 0.3
		for i in range(1, N):
			var d := p[i] - p[i - 1]
			var c := d * (0.5 * (1.0 - seg / maxf(d.length(), 0.001)))
			if i > 1:
				p[i - 1] += c
			p[i] -= c
		# On a grounded run the broad face of the cotton streams behind
		# the hip. A joint cannot fold all the way back through the knot
		# or the shaft held at the waist, even on the first quick stride.
		var streaming := smoothstep(95.0, 400.0, absf(stride_speed))
		var flow := Vector2(-signf(stride_speed), 0.44 + 0.29 * k).normalized()
		# exact lengths from the knot down, so the strip can never stretch
		for i in range(1, N):
			var e := p[i] - p[i - 1]
			var l := e.length()
			if streaming > 0.0:
				var bend := clampf(flow.angle_to(e), -0.62, 0.62)
				var wanted := flow.rotated(bend) * seg
				var correction := (wanted - e) * streaming
				p[i] += correction
				q[i] += correction
			elif l > seg:
				p[i] = p[i - 1] + e * (seg / l)
			if streaming > 0.0:
				var delta := p[i] - p[i - 1]
				p[i] = p[i - 1] + delta.limit_length(seg)
			if p[i].y > floor_y - 1.5:
				p[i].y = floor_y - 1.5
				q[i] = Vector2(lerpf(q[i].x, p[i].x, 0.35), p[i].y)
		_p[k] = p
		_q[k] = q
		if not p[N - 1].is_finite():
			reset(anchor, angle, facing)
			return


# ---------------------------------------------------------------- drawing
## Indices and colours never change, so they are built once. Only the vertices move.
func _bake() -> void:
	_idx = PackedInt32Array()
	_cols = PackedColorArray()
	var clear := Color(INK, 0.0)
	var mid := base.lerp(edge, 0.16)
	var dark := base.darkened(0.28)
	var stitch := edge.lerp(Color.WHITE, 0.25) if base.get_luminance() < 0.5 else Color("#7d7f8a")
	var columns := BAND_EDGES.size() + 4 if striped else COLS
	for i in ROWS:
		var end_row := i - (ROWS - 3)
		var c := [clear, INK, INK, edge, mid, dark, INK, INK, clear]
		if striped:
			var black := Color("#111015")
			c = [clear, INK, edge, base, black, INK, edge, base, black, INK, base, dark, INK, clear]
		elif end_row == -1 or end_row == -3:
			c[3] = stitch
			c[4] = stitch
			c[5] = stitch.darkened(0.2)
		if end_row == 1:
			c.fill(INK)
			c[0] = clear
			c[-1] = clear
		elif end_row == 2:
			c.fill(clear)
		for q: Color in c:
			_cols.append(q)
		if i > 0:
			for j in columns - 1:
				var b0 := (i - 1) * columns + j
				var b1 := b0 + columns
				_idx.append_array(PackedInt32Array([b0, b1, b0 + 1, b0 + 1, b1, b1 + 1]))
	_verts.resize(ROWS * columns)
	_line.resize(ROWS - 2)


func _draw() -> void:
	if not _ready_once:
		return
	_ribbon(1)
	_ribbon(0)


func _ribbon(k: int) -> void:
	var src := _p[k]
	var shift := _lag - owner_pos
	const LAST := N - 1
	for i in N:
		var u0 := float(i) / LAST
		_line[i * 2] = src[i] + shift + (_breathe(k, u0) if _breath > 0.0 else Vector2.ZERO) \
			+ Vector2(sin(u0 * 5.2 + k * 2.4 + _seed) * 4.0 * u0 * (1.0 - u0), 0.0) # the ribbon is never ruler-straight
	for i in LAST:
		_line[i * 2 + 1] = _line[i * 2].cubic_interpolate(_line[i * 2 + 2], _line[maxi(i * 2 - 2, 0)], _line[mini(i * 2 + 4, LAST * 2)], 0.5)
	const TOP := ROWS - 3
	var o := outline
	var n := 0
	for i in ROWS:
		var r := mini(i, TOP)
		var u := float(r) / TOP
		var t := (_line[mini(r + 1, TOP)] - _line[maxi(r - 1 if r < TOP - 1 else TOP - 4, 0)]).normalized() # the cut end stays square to the ribbon
		var pos := _line[r]
		if i > TOP:
			pos += t * (o if i == TOP + 1 else o + 0.8)
		# the strip hangs slightly edge-on and turns over itself: a slow fold twist
		var tw := sin(u * 4.2 + _seed + k * 2.1 + _time * 0.6) * minf(u * 1.6, 0.85)
		var w := width * 0.5 * (1.0 - 0.42 * absf(tw) * (1.0 - u * u)) * (0.72 + 0.28 * minf(u * 3.0, 1.0))
		var nn := Vector2(-t.y, t.x) * _facing
		var ridge := tw * w * 0.5
		if striped:
			w = width * 0.5 * (1.0 - 0.17 * absf(tw))
			_verts[n] = pos - nn * (w + o + 0.45)
			_verts[n + 1] = pos - nn * (w + o)
			for j in BAND_EDGES.size():
				_verts[n + 2 + j] = pos + nn * (float(BAND_EDGES[j]) * w)
			n += BAND_EDGES.size() + 4
			_verts[n - 2] = pos + nn * (w + o)
			_verts[n - 1] = pos + nn * (w + o + 0.45)
			continue
		_verts[n] = pos - nn * (w + o + 0.45)
		_verts[n + 1] = pos - nn * (w + o)
		_verts[n + 2] = pos - nn * w
		_verts[n + 3] = pos - nn * (w - 0.5)
		_verts[n + 4] = pos - nn * (w * 0.15 + ridge)
		_verts[n + 5] = pos + nn * (w - 0.5)
		_verts[n + 6] = pos + nn * w
		_verts[n + 7] = pos + nn * (w + o)
		_verts[n + 8] = pos + nn * (w + o + 0.45)
		n += COLS
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _idx, _verts, _cols)


## Lowest point of the tails, for tests.
func tip(k: int = 0) -> Vector2:
	return _p[k][N - 1] + _lag if _ready_once else Vector2.ZERO


## Longest segment relative to its rest length, for tests.
func stretch() -> float:
	var m := 0.0
	for k in 2:
		for i in range(1, N):
			m = maxf(m, _p[k][i].distance_to(_p[k][i - 1]) / _seg(k))
	return m
