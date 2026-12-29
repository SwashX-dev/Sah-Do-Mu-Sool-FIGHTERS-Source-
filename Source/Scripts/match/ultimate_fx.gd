extends Node2D
## Match-only presentation. Persistent visuals are sampled from the state vector,
## including on resimulation. Only short, disposable bursts use the event queue.

signal cue(sound: StringName, at: Vector2, volume: float)

const Sim = preload("res://Scripts/sim/match_sim.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const LegacyGear = preload("res://Scripts/match/legacy_gear.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Fx = preload("res://Scripts/match/fx.gd")
const Cam = preload("res://Scripts/match/camera.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Callout = preload("res://Scripts/match/ultimate_callout.gd")
const Strokes = preload("res://Scripts/match/ultimate_strokes.gd")
const Timeline = preload("res://Scripts/match/ultimate_timeline.gd")
const Expansion = preload("res://Scripts/match/ultimate_expansion.gd")
const Legacy = preload("res://Scripts/match/ultimate_legacy.gd")
const Arrows = preload("res://Scripts/sim/arrows.gd")
const Marks = preload("res://Scripts/match/match_marks.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const AIR = preload("res://Scripts/match/warped_air.gdshader")
const GHOST = preload("res://Scripts/match/ghost.gdshader")


class Layer:
	extends Node2D
	var paint: Callable

	func _draw() -> void:
		paint.call(self)


var _actors: Array[Fighter] = []
var _cam: Cam
var _fx: Fx
var _strip := Callout.new()
var _air := Polygon2D.new()
var _shader := ShaderMaterial.new()
var _sky: Layer
var _under: Layer
var _ghost: Layer
var _over: Layer
var _labels: Layer
var _s := PackedInt64Array()
var _tick := 0.0
var _digital := 0.0
var _stasis := 0.0
var _focus := 0.0
var low_quality := false
var _ripple := Vector4.ZERO
var _light := PackedFloat32Array()
var _colors: Array[Color] = []
var _motion := true
var _density := 1.0
var _flash := 1.0
var _holy_veil := 0.0
var _effects := PackedStringArray()
var _gears: Array[Dictionary] = []
var _simulation: RefCounted
var _pickups: Array[Dictionary] = []
var _camera_points: Array[Vector2] = []
var _arrows: Array[Dictionary] = []
var _surfaces: Array = []
var _crimson := 0.0
var _impact_hold := false


func setup(actors: Array[Fighter], fx: Fx, cam: Cam, hud_layer: CanvasLayer, low: bool, simulation: RefCounted = null) -> void:
	_actors = actors
	_fx = fx
	_cam = cam
	low_quality = low
	set_simulation(simulation)
	_light.resize(actors.size())
	_colors.clear()
	_effects.resize(actors.size())
	_gears.resize(actors.size())
	for i in actors.size():
		_gears[i] = {}
	for f in actors:
		_colors.append(Callout.COLORS.get(f.ultimate_id, T.PAPER))
	_strip.setup(actors)
	hud_layer.add_child(_strip)
	_air.z_index = -2
	var r := cam.bounds.grow(375.0)
	_air.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	_air.visible = false
	_shader.shader = AIR
	_air.material = _shader
	add_child(_air)
	_sky = _layer(-1, _draw_sky)
	_under = _layer(3, _draw_under)
	_ghost = _layer(6, _draw_ghosts)
	var gm := ShaderMaterial.new()
	gm.shader = GHOST
	_ghost.material = gm
	_over = _layer(32, _draw_over)
	_labels = _layer(47, _draw_labels)


func set_simulation(simulation: RefCounted) -> void:
	_simulation = simulation
	_surfaces.clear()
	if simulation != null and "arena" in simulation:
		var arena: Dictionary = simulation.get("arena")
		_surfaces.append_array(arena.get("solids", []))
		_surfaces.append_array(arena.get("platforms", []))


## Copy only presentation data; never retain or mutate cfg / Save dictionaries.
func set_loadouts(players: Array) -> void:
	for i in _actors.size():
		var player: Dictionary = players[i] if i < players.size() and players[i] is Dictionary else {}
		_actors[i].ultimate_id = str(player.get("ultimate_id", player.get("id", _actors[i].ultimate_id)))
		_colors[i] = Callout.COLORS.get(_actors[i].ultimate_id, T.PAPER)
		var gear: Variant = player.get("gear", {})
		_gears[i] = gear.duplicate(true) if gear is Dictionary else {}
		var effect := str(_gears[i].get("effect", ""))
		_effects[i] = effect if effect in Expansion.EFFECTS else ""


func camera_points() -> Array[Vector2]:
	return _camera_points.duplicate()


func status_for(slot: int) -> Dictionary:
	if slot < 0 or slot >= _actors.size() or _s.size() < C.H.SIZE + (slot + 1) * C.F.SIZE:
		return {}
	var b := C.H.SIZE + slot * C.F.SIZE
	var left := int(_s[b + C.F.ULT_T])
	var id := _actors[slot].ultimate_id
	return {"attack_slow": int(_s[b + C.F.SLOW_T]),
		"blessing": id == "mason" and left > 0 and _s[b + C.F.ULT_AUX] == 1,
		"mark": _s[b + C.F.MARK], "mark_counts": _s[b + C.F.MARKS],
		"protection": maxi(int(_s[b + C.F.GUARD_T]), left if id in ["mason", "natalie"] else 0),
		"wind": int(_s[b + C.F.WIND_T]),
		"movement_boost": left if id == "mason" or (id == "nolan" and _s[b + C.F.ULT_AGE] >= 30) else 0}


func _layer(z: int, paint: Callable) -> Layer:
	var l := Layer.new()
	l.paint = paint
	l.z_index = z
	l.visible = false
	add_child(l)
	return l


func _show(layer: Node2D, active: bool) -> void:
	layer.visible = active
	if active:
		layer.queue_redraw()


## Called once per displayed frame before the fighters are lit. In a mirror match
## the longest remaining field wins. Each fighter keeps their own ability clock.
func sync(s: PackedInt64Array, fraction: float, done: bool) -> void:
	if s.size() < C.H.SIZE + _actors.size() * C.F.SIZE:
		return
	_s = s
	_tick = s[C.H.TICK] + fraction
	_motion = not _cam.reduce_motion
	_flash = _fx.flash_scale
	var cast_count := 0
	for i in _actors.size():
		if s[C.H.SIZE + i * C.F.SIZE + C.F.ULT_T] > 0:
			cast_count += 1
	_density = _fx.density * (0.38 if low_quality else 0.68) / (1.0 + maxf(0, cast_count - 1) * 0.16)
	_digital = 0.0
	_stasis = 0.0
	_focus = 0.0
	_crimson = 0.0
	_impact_hold = false
	_holy_veil = 0.0
	_camera_points.clear()
	_ripple = Vector4.ZERO
	var casting := false
	var marked := false
	var intro := false
	var moving := false
	var guarded := false
	var point := Vector2.ZERO
	var magnify := 0.0
	var total := 0.0
	var headroom := 0.0
	var live := not done and s[C.H.PHASE] == C.Ph.FIGHT
	_sync_pickups(live)
	_arrows.clear()
	if live and Arrows.present(s, _actors.size()):
		_arrows = Arrows.list(s, _actors.size())
	for i in _actors.size():
		_strip.ages[i] = -1.0
		_light[i] = 0.0
		if not live:
			continue
		var b := C.H.SIZE + i * C.F.SIZE
		var f := _actors[i]
		var at := Vector2(s[b + C.F.X], s[b + C.F.Y]) / C.SUB
		if f.is_grandmaster() and not f._reduce_aura and not f.hidden_body and _motion and _ripple.w == 0:
			# Reuse the scenery pass. One subtle heat ripple even in mirror matches.
			_ripple = Vector4(at.x, at.y - f.height * 0.49, f.height * (0.56 + 0.07 * sin(_tick * 0.082)), 0.0021)
		marked = marked or s[b + C.F.MARK] > 0
		marked = marked or s[b + C.F.SLOW_T] > 0
		guarded = guarded or s[b + C.F.GUARD_T] > 0
		if s[b + C.F.FLAGS] & C.FL_ABSOLUTE:
			moving = true
			# Hold the point of contact, then open out in the launch direction.
			if s[b + C.F.HITLAG] > 0:
				var lag := float(s[b + C.F.HITLAG])
				var spot := at - Vector2(0, f.height * 0.55)
				_ripple = Vector4(spot.x, spot.y, (14.0 - lag) * 21.0, 0.012 * lag / 13.0)
				point += spot
				magnify += 1.23
			else:
				point += at + Vector2(-f.facing * 170, -f.height * 0.5)
				magnify += 0.84
			total += 1.0
		var left := s[b + C.F.ULT_T]
		if left <= 0:
			continue
		var age := s[b + C.F.ULT_AGE] + fraction
		_strip.ages[i] = age
		casting = true
		intro = intro or age < Callout.LENGTH
		var ramp := smoothstep(0, 9, age + 1)
		var weight := ramp * (1.0 - smoothstep(14.0, 29.0, age))
		var zoom_to := 1.13
		var mid := at + Vector2(45 * f.facing, -f.height * 0.61)
		match f.ultimate_id:
			"jovanni":
				weight = ramp * (1.0 - smoothstep(15, 25, age)) + smoothstep(76, 86, age) * (1.0 - smoothstep(91, 108, age))
				zoom_to = 1.38 if age < 18 else 1.13
				_light[i] = smoothstep(0, 14, age) * (1.0 - smoothstep(92, 117, age)) * 0.83
				if age >= 18 and age <= 89:
					_camera_points.append(Vector2(s[b + C.F.ULT_X], s[b + C.F.ULT_Y]) / C.SUB)
			"natalie":
				weight = ramp * (1.0 - smoothstep(22, 42, age)) + 0.75 * smoothstep(92, 112, age) * (1.0 - smoothstep(120, 141, age))
				zoom_to = 1.19 if age < 30 else 0.93
				_light[i] = 0.25 * smoothstep(0, 27, left) + 0.48 * weight
			"annemarie":
				var eye := Vector2(s[b + C.F.ULT_X], s[b + C.F.ULT_Y]) / C.SUB - Vector2(0, Arts.TEMPEST_CENTER)
				weight = ramp * (1.0 - smoothstep(114, 138, age))
				mid = mid.lerp(eye, 0.58 * smoothstep(15, 38, age))
				zoom_to = lerpf(1.18, 0.94, smoothstep(13, 40, age))
				_light[i] = weight * 0.63
				if age >= 24 and age <= 128:
					_camera_points.append(eye - Vector2(Arts.TEMPEST_PULL_RADIUS, 0))
					_camera_points.append(eye + Vector2(Arts.TEMPEST_PULL_RADIUS, 0))
			"younggeorge":
				weight = ramp * (1.0 - smoothstep(99, 122, age))
				zoom_to = 1.1 + 0.12 * smoothstep(81, 95, age)
				_light[i] = weight * (0.24 + 0.6 * smoothstep(15, 77, age))
			"mastergeorge":
				mid = at - Vector2(0, f.height * 0.65)
				weight = ramp * (1.0 - smoothstep(65, 92, age))
				zoom_to = lerpf(1.48, 0.82, smoothstep(52, 71, age))
				_crimson = maxf(_crimson, smoothstep(0, 24, age) * (1.0 - smoothstep(66, 110, age)) * (0.52 if f._reduce_aura else 1.0))
				_light[i] = weight
				if age >= 60 and age < 100:
					_impact_hold = _impact_hold or age < 65
					var origin := Vector2(s[b + C.F.ULT_X], s[b + C.F.ULT_Y]) / C.SUB
					var front := float(s[b + C.F.ULT_AUX]) / C.SUB
					if not f._reduce_aura:
						_ripple = Vector4(origin.x, origin.y, front, 0.017 * (1.0 - smoothstep(60, 93, age)))
			"gavin":
				var field := smoothstep(0, 23, age + 1) * smoothstep(0, 39, left - fraction)
				_digital = maxf(_digital, field)
				_light[i] = field * 0.76
			"logan":
				var slow := smoothstep(0, 35, age + 1) * smoothstep(0, 45, left - fraction)
				_stasis = maxf(_stasis, slow)
				_light[i] = slow * 0.45
				marked = marked or age < 66
			"kaden":
				var landing := Vector2(s[b + C.F.ULT_X], s[b + C.F.ULT_Y]) / C.SUB
				var rise := smoothstep(7, 17, age) * (1.0 - smoothstep(44, 57, age))
				var dive := smoothstep(37, 54, age)
				weight = ramp * (1.0 - smoothstep(63, 79, age))
				mid = (at - Vector2(0, f.height * 0.5)).lerp(landing, 0.22 * rise + 0.48 * dive)
				mid.y -= 114 * rise
				# Pan up from the compression and anticipate the return. Include
				# the target throughout, even when there is nobody at the marker.
				headroom = maxf(headroom, minf(340 * rise, _cam.bounds.position.y - at.y + f.height + 106.0))
				zoom_to = 1.22 - 0.38 * rise - 0.27 * dive
				var span := lerpf(float(Sim.HEAVENFALL_CORE), Sim.HEAVENFALL_RADIUS, smoothstep(46, 62, age)) / C.SUB
				span *= 1 - smoothstep(69, 80, age)
				_camera_points.append(landing - Vector2(span, 0))
				_camera_points.append(landing + Vector2(span, 0))
				if age >= Sim.HEAVENFALL_LAND:
					_impact_hold = _impact_hold or age < 59
					_ripple = Vector4(landing.x, landing.y, Strokes.wave_radius(age), 0.017 * (1.0 - smoothstep(56, 74, age)))
				_light[i] = weight
			"isaiah":
				weight = ramp * (1.0 - smoothstep(24, 38, age))
				_light[i] = weight
				mid.x += f.facing * 67
			"nolan":
				weight = ramp * (1.0 - smoothstep(30, 43, age))
				zoom_to = lerpf(1.2, 0.95, smoothstep(12, 29, age))
				_light[i] = maxf(weight * 0.7, 0.18 * smoothstep(0, 35, left))
				marked = marked or age < 62
			"mason":
				weight = ramp * (1.0 - smoothstep(22, 38, age))
				if s[b + C.F.ULT_STAGE] == 0:
					weight *= 1.0 - smoothstep(30, 38, age)
				_holy_veil = maxf(_holy_veil, weight * 0.18)
				_light[i] = (0.5 + 0.4 * _guard_response(b)) * smoothstep(0, 10, age + 1) * smoothstep(0, 45, left)
			"owen":
				var landing := Vector2(s[b + C.F.ULT_X], s[b + C.F.ULT_Y]) / C.SUB
				weight = ramp * (1.0 - smoothstep(116, 138, age))
				zoom_to = lerpf(1.1, 0.92, smoothstep(11, Sim.TOUCHDOWN_START, age))
				if age < Sim.TOUCHDOWN_START:
					_camera_points.append(at + Vector2(360 * f.facing, 0))
				if age >= Timeline.FOOTBALL_SHOW:
					var ball := Timeline.football(landing, age, i)
					if not ball.is_empty():
						var top: Vector2 = ball.center - Vector2(0, ball.size.y * 0.5 + 35)
						_camera_points.append(top)
						_camera_points.append(landing + Vector2(-310, 35))
						_camera_points.append(landing + Vector2(310, 35))
						mid = mid.lerp((top + landing) * 0.5, 0.55)
						headroom = maxf(headroom, maxf(0, _cam.bounds.position.y - top.y))
					zoom_to = 0.87
				_light[i] = weight * 0.5
			"jonathan":
				var landing := Vector2(s[b + C.F.ULT_X], s[b + C.F.ULT_Y]) / C.SUB
				weight = ramp * (1.0 - smoothstep(78, 99, age))
				zoom_to = 1.12 if age < 12 else 0.89
				if age >= 12 and age < 78:
					_camera_points.append(landing + Vector2(-240, 25))
					_camera_points.append(landing + Vector2(240, 25))
					headroom = maxf(headroom, maxf(0, _cam.bounds.position.y - at.y + f.height + 85))
					mid = mid.lerp(landing - Vector2(0, f.height * 0.5), 0.3)
				_light[i] = weight * 0.72
			_:
				_light[i] = weight
		_focus = maxf(_focus, weight)
		point += mid * weight
		magnify += zoom_to * weight
		total += weight
	if total > 0.0:
		point /= total
		magnify /= total
	_cam.frame_action(point, minf(total, 1.0), magnify, headroom)
	_strip.reduced = not _motion
	_strip.detail = _fx.density * (0.5 if low_quality else 1.0)
	_show(_strip, intro)
	_show(_sky, _focus > 0 or _digital > 0 or _stasis > 0 or _holy_veil > 0 or _crimson > 0)
	_show(_under, casting or not _pickups.is_empty() or moving or guarded)
	_show(_ghost, (moving or casting) and _density > 0 and _motion)
	_show(_over, casting or guarded or not _arrows.is_empty())
	_show(_labels, marked)
	_air.visible = not low_quality and (_digital > 0 or _stasis > 0 or (_motion and _ripple.w > 0))


func _sync_pickups(live: bool) -> void:
	_pickups.clear()
	if not live:
		return
	# Query the declared site layout, including future additions, rather than
	# treating every odd site as swords or assuming a two-player roster.
	for site: int in C.PICKUP_SLOTS:
		var left := int(_s[C.H.PICKUP_T + site])
		if left < 0 or left > C.PICKUP_WARNING:
			continue
		var kind := "staff"
		if _simulation != null and _simulation.has_method(&"pickup_kind"):
			kind = str(_simulation.call(&"pickup_kind", site))
		elif not _actors.is_empty():
			kind = "dual_swords" if (_actors[0].char_id == "kaden") != (site != 0) else "staff"
		_pickups.append({"at": Vector2(_s[C.H.PICKUP_X + site], _s[C.H.PICKUP_Y + site]) / C.SUB,
			"left": left, "kind": kind, "dropped": false})
	if _simulation != null and _simulation.has_method(&"dropped_weapons"):
		for drop: Dictionary in _simulation.call(&"dropped_weapons"):
			var site := int(drop.get("slot", 0))
			var kind := str(drop.get("kind", ""))
			if kind.is_empty() and _simulation.has_method(&"pickup_kind"):
				kind = str(_simulation.call(&"pickup_kind", site))
			var slot := int(drop.get("owner", -1))
			var known := slot >= 0 and slot < _actors.size()
			var worn := _gears[slot].duplicate() if known else {}
			if known and not _actors[slot].weapon.loadout_id().is_empty():
				worn.weapon = _actors[slot].weapon.loadout_id()
			_pickups.append({"owner_id": _actors[slot].char_id if known else "",
				"gear": worn, "at": Vector2(float(drop.get("x", 0)), float(drop.get("y", 0))) / C.SUB,
				"left": 0, "kind": kind, "dropped": true,
				"durability": int(drop.get("durability", 0)), "max": maxi(1, int(drop.get("durability_max", 1)))})


## Convert world positions after the camera has selected this frame's zoom.
func project() -> void:
	if not _air.visible:
		return
	var rect := _cam.view_rect()
	var uv := (Vector2(_ripple.x, _ripple.y) - rect.position) / rect.size
	_shader.set_shader_parameter(&"ripple", Vector4(uv.x, uv.y, _ripple.z / rect.size.y, _ripple.w))
	_shader.set_shader_parameter(&"digital", _digital)
	_shader.set_shader_parameter(&"stasis", _stasis)
	_shader.set_shader_parameter(&"tick", _tick)
	_shader.set_shader_parameter(&"motion", _fx.flash_scale if _motion else 0.0)


func ambience_speed() -> float:
	if _impact_hold and _motion:
		return 0.0
	return 1.0 - 0.85 * _stasis


func light_actor(i: int, light: Color, rim: Color, key: Vector2, outline: float) -> void:
	if _crimson > 0:
		rim = rim.lerp(Color(Legacy.RED, 0.79), _crimson)
		light = light.lerp(Color(1.15, 0.77, 0.75), 0.62 * _crimson)
	for other in _actors:
		if other != _actors[i] and other.is_grandmaster() and not other._reduce_aura and not other.hidden_body:
			var gap := other.position.distance_to(_actors[i].position)
			rim = rim.lerp(Color(Legacy.RED, 0.48), 0.62 * (1.0 - smoothstep(40, 277, gap)))
	if _digital > 0:
		rim = rim.lerp(Color(Strokes.MINT, 0.67), _digital)
		light = light.lerp(Color(0.92, 1.07, 1.0), 0.68 * _digital)
	if _light[i] > 0:
		rim = rim.lerp(Color(_colors[i], 0.94), _light[i])
		light = light.lerp(Color.WHITE.lerp(_colors[i], 0.14) * 1.17, _light[i])
	_actors[i].set_light(light, rim, key, outline)


func _draw_sky(ci: Node2D) -> void:
	var r := _cam.view_rect().grow(44.0)
	if low_quality:
		ci.draw_rect(r, Color(0.11, 0.07, 0.18, _stasis * 0.29))
		ci.draw_rect(r, Color(0.01, 0.095, 0.067, _digital * 0.76))
	ci.draw_rect(r, Color(T.INK, maxf(_holy_veil, _focus * 0.31 * (1.0 - 0.65 * _digital)) * _flash))
	if _crimson > 0.0:
		ci.draw_rect(r, Color(Color("330511"), _crimson * 0.55 * _flash))
		Atlas.draw(ci, "glow", r.get_center() + Vector2(0, r.size.y * 0.25), r.size * 1.47, Color(Legacy.RED, 0.39 * _crimson * _flash))
	if _digital <= 0 or _density <= 0:
		return
	var font := T.font(&"num")
	var count := int(42 * _density)
	var time := _tick if _motion else _tick * 0.12
	# Each column has a different depth, stride and start phase. A discretely
	# changing alphabet leaves a short, brighter head and a dissolving tail.
	const GLYPHS := "10101100110F0X+71A0<>"
	for j in count:
		var speed := 1.8 + fposmod(j * 0.753, 1.0) * 3.6
		var x := r.position.x + fposmod(j * 0.618034 * r.size.x - _cam.base_center().x * 0.09, r.size.x)
		var y := r.position.y + fposmod(j * 257.0 + time * speed, r.size.y + 355.0)
		var size_px := 12 + (j % 4) * 2
		var alpha := _digital * (0.26 + 0.085 * (j % 5))
		for k in 12:
			var pos := Vector2(x, y - k * (size_px + 2.0))
			if not r.has_point(pos):
				continue
			var index := posmod(j * 117 + k * 17 + floori(time / (6 + j % 11)), GLYPHS.length())
			var col := Color(Color("ccffec") if k == 0 else Strokes.MINT, alpha * (1.0 - k / 12.0))
			ci.draw_char(font, pos, GLYPHS.substr(index, 1), size_px, col)
			if k == 0:
				Atlas.draw(ci, "glow", pos + Vector2(4, -6), Vector2.ONE * 48, Color(Strokes.MINT, alpha * 0.4))


func _guard_response(b: int) -> float:
	if _s[b + C.F.STATE] not in [C.St.HITSTUN, C.St.TUMBLE, C.St.BLOCKSTUN]:
		return 0.0
	return smoothstep(0, 5, _s[b + C.F.HITLAG])


func _draw_under(ci: Node2D) -> void:
	var t := _tick if _motion else 0.0
	for pickup: Dictionary in _pickups:
		Marks.weapon(ci, pickup.at, pickup.left, t, _density, pickup.kind,
			pickup.get("owner_id", ""), pickup.get("gear", {}))
		if pickup.dropped:
			var ratio := clampf(float(pickup.durability) / float(pickup.max), 0, 1)
			var start: Vector2 = pickup.at + Vector2(-23, 12)
			ci.draw_line(start, start + Vector2(46, 0), Color(T.INK, 0.88), 5, true)
			ci.draw_line(start, start + Vector2(46 * ratio, 0), Color("f39a69") if ratio < 0.2 else Color("a5d7bd"), 2, true)
	for i in _actors.size():
		var f := _actors[i]
		if f.hidden_body:
			continue
		var b := C.H.SIZE + i * C.F.SIZE
		var mid := f.position - Vector2(0, f.height * 0.5)
		if _s[b + C.F.FLAGS] & C.FL_ABSOLUTE and _s[b + C.F.HITLAG] == 0:
			Strokes.launch(ci, mid, f.velocity, Strokes.FIRE, _density)
		if _stasis > 0 and _s[b + C.F.ULT_AUX2] == 15:
			Strokes.clock_face(ci, f.position + Vector2(0, -7), t * 0.15, _stasis * 0.79, Vector2(0.53, 0.135))
		if _s[b + C.F.GUARD_T] > 0 and not (f.ultimate_id == "mason" and _s[b + C.F.ULT_T] > 0):
			Expansion.rosary(ci, f.position, f.height, _tick, _s[b + C.F.GUARD_T], false, _density, _motion, _flash, true)
		var age := _strip.ages[i]
		if age < 0:
			continue
		match f.ultimate_id:
			"kyle":
				Strokes.holy_spin(ci, f.position, f.facing, age, false, _density)
			"kaden":
				var landing := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB
				Strokes.heavenfall(ci, f.position, float(_s[b + C.F.ULT_AUX]) / C.SUB, age, _density, _motion, _flash, landing, _surfaces)
			"isaiah", "noel":
				Strokes.thrust(ci, f.position, f.facing, age, f.ultimate_id == "isaiah", _density)
			"logan":
				if age < 56.0:
					Strokes.clock_face(ci, mid, age, 0.56 * smoothstep(0, 10, age) * (1.0 - smoothstep(33, 56, age)), Vector2.ONE * 0.85)
			"gavin":
				_draw_pixels(ci, mid, t)
			"nolan":
				Expansion.nolan_pulse(ci, f.position, f.height, age, _density, _motion, _flash)
				if age >= Timeline.NOLAN_PULSE:
					Expansion.tempo(ci, f.position, age, _s[b + C.F.ULT_T], _motion)
				if age >= 42 and absf(f.velocity.x) > 80 and _density > 0 and _motion:
					Strokes.launch(ci, f.position - Vector2(0, 12), f.velocity * 0.5, Expansion.ROSE, _density * 0.45)
			"mason":
				Expansion.rosary(ci, f.position, f.height, age, _s[b + C.F.ULT_T], false, _density, _motion, _flash,
					false, _s[b + C.F.ULT_AUX] == 1, _guard_response(b))
			"owen":
				var landing := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB
				Expansion.touchdown(ci, landing, age, i, f.player_color, _density, _motion, _flash, false)
				if _s[b + C.F.ULT_STAGE] in [2, 3] and _motion:
					Strokes.launch(ci, mid, _charge_velocity(f, age), Expansion.AMBER, _density)
			"jonathan":
				var landing := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB
				Expansion.judgment_arc(ci, f.position, f.height, f.facing, landing, age, _density, _motion, _flash)
			_:
				_draw_legacy(ci, f, b, age, false)
		if i < _effects.size() and not _effects[i].is_empty():
			Expansion.cosmetic(ci, _effects[i], f.position, f.height, age, _s[b + C.F.ULT_T], _density, _motion, _flash, i)


func _draw_legacy(ci: Node2D, f: Fighter, b: int, age: float, front: bool) -> void:
	var target := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB
	var aux := float(_s[b + C.F.ULT_AUX])
	var detail := _density * (0.25 if f._reduce_aura and f.ultimate_id == "mastergeorge" else 1.0)
	Legacy.draw(ci, f.ultimate_id, f.position, f.height, f.facing, age, target, aux, detail, _motion, _flash, front)
	if f.ultimate_id == "mastergeorge" and not front and age >= 60 and age < 100:
		Legacy.wave(ci, target, aux / C.SUB, _surfaces, detail, _flash)


func _draw_pixels(ci: Node2D, mid: Vector2, t: float) -> void:
	Atlas.draw(ci, "glow", mid, Vector2(210, 309), Color(Strokes.MINT, _digital * 0.41))
	for i in int(16 * _density):
		var u := fposmod(i * 0.386 + t * (0.008 + 0.003 * (i % 3)), 1.0)
		var p := mid + Vector2(sin(i * 12.1) * 68, 95.0 - u * 213)
		var col := Color(Strokes.MINT, _digital * sin(u * PI))
		ci.draw_rect(Rect2(p, Vector2(4 + i % 3, 4 + i % 3)), col)
		if i % 4 == 0:
			ci.draw_line(p, p + Vector2(46, 0), col, 1.5)


# The scripted charge and dive change position directly, leaving VX at zero.
func _charge_velocity(f: Fighter, age: float) -> Vector2:
	return Vector2(f.facing * Sim.touchdown_speed(floori(age)) * C.TICK_RATE / C.SUB, 0)


func _draw_ghosts(ci: Node2D) -> void:
	for i in _actors.size():
		var f := _actors[i]
		var b := C.H.SIZE + i * C.F.SIZE
		var velocity := f.velocity
		var age := _strip.ages[i]
		var dash := f.ultimate_id == "jovanni" and age >= 18 and age < 84 and fmod(age - 18, 12.0) < 8
		if f.ultimate_id == "owen" and _s[b + C.F.ULT_STAGE] in [2, 3]:
			velocity = _charge_velocity(f, age)
		elif f.ultimate_id == "kaden" and age >= 44 and age < Sim.HEAVENFALL_LAND:
			var remaining := Sim.HEAVENFALL_LAND - floori(age)
			velocity.x = float(_s[b + C.F.ULT_X] - _s[b + C.F.X]) / C.SUB * C.TICK_RATE / remaining
		elif dash:
			# Flashstep advances X/Y directly, with zero physics velocity.
			var gap := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB - f.position
			velocity = gap.normalized() * 2060.0 if gap.length() > 2 else Vector2(-f.facing * 1510.0, 0)
		if f.hidden_body or _s[b + C.F.HITLAG] > 0 or velocity.length_squared() < 2500.0:
			continue
		var col := Color.TRANSPARENT
		var digital := _digital > 0 and _s[b + C.F.ULT_AUX2] in [60, 130]
		if _s[b + C.F.FLAGS] & C.FL_ABSOLUTE:
			col = Strokes.FIRE
		elif dash:
			col = Legacy.ICE
		elif f.ultimate_id == "kaden" and _s[b + C.F.ULT_STAGE] > 0:
			col = Strokes.ICE
		elif f.ultimate_id == "owen" and _s[b + C.F.ULT_STAGE] in [2, 3]:
			col = Expansion.AMBER
		elif f.ultimate_id == "jonathan" and _s[b + C.F.ULT_STAGE] in [2, 4]:
			col = Expansion.BLUE
		elif digital:
			col = Color(Strokes.MINT, _digital)
		elif _stasis > 0 and _s[b + C.F.ULT_AUX2] == 15:
			col = Color(Strokes.LILAC, _stasis)
		else:
			continue
		var fr := f.current_frame()
		if fr.is_empty():
			continue
		var r: Rect2 = fr["rect"]
		for j in range(1, 4 if _density > 0.5 else 2):
			var dist := clampf(velocity.length() * 0.029, 9, 89) * j
			var pos := f.position - velocity.normalized() * dist
			var fade := Color(col, col.a * (0.32 - j * 0.083))
			var studio := f._custom_look.studio
			if studio != null:
				studio.draw(ci,Transform2D(0,pos)*studio.space,studio.layers,fade)
				continue
			var bands := 9 if digital else 1
			ci.draw_set_transform_matrix(Transform2D(0, pos) * f._xf)
			for k in bands:
				var src := Rect2(r.position + Vector2(0, r.size.y * k / bands), Vector2(r.size.x, r.size.y / bands))
				var tear := sin(floorf(_tick / 4.0) + 8.1 * k) * 9.0 if digital else 0.0
				ci.draw_texture_rect_region(fr["tex"], Rect2(src.position - r.position + Vector2(tear, 0), src.size), src, fade)
	ci.draw_set_transform(Vector2.ZERO)


func _draw_over(ci: Node2D) -> void:
	for i in _actors.size():
		var f := _actors[i]
		if f.hidden_body:
			continue
		var b := C.H.SIZE + i * C.F.SIZE
		var age := _strip.ages[i]
		if _s[b + C.F.GUARD_T] > 0 and not (f.ultimate_id == "mason" and age >= 0):
			Expansion.rosary(ci, f.position, f.height, _tick, _s[b + C.F.GUARD_T], true, _density, _motion, _flash, true)
		if age < 0:
			continue
		match f.ultimate_id:
			"kyle":
				Strokes.holy_spin(ci, f.position, f.facing, age, true, _density)
			"kaden":
				var landing := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB
				Strokes.landing_mark(ci, landing, age, f.player_color, _motion)
			"mason":
				Expansion.rosary(ci, f.position, f.height, age, _s[b + C.F.ULT_T], true, _density, _motion, _flash,
					false, _s[b + C.F.ULT_AUX] == 1, _guard_response(b))
			"owen":
				var landing := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB
				Expansion.tackle_warning(ci, f.position, f.facing, age, f.player_color, _motion)
				Expansion.touchdown(ci, landing, age, i, f.player_color, _density, _motion, _flash, true)
			"jonathan":
				var landing := Vector2(_s[b + C.F.ULT_X], _s[b + C.F.ULT_Y]) / C.SUB
				var target := int(_s[b + C.F.ULT_TARGET])
				var target_at := landing
				var target_height := 170.0
				if target >= 0 and target < _actors.size():
					target_at = _actors[target].position
					target_height = _actors[target].height
				Expansion.judgment_target(ci, landing, target_at, target_height, age, i, f.player_color, _motion)
			_:
				if f.ultimate_id in Timeline.LEGACY:
					_draw_legacy(ci, f, b, age, true)
	for shot in _arrows:
		Legacy.arrow(ci, shot, _actors[shot.owner].player_color, _tick - _s[C.H.TICK], _motion)


## One book shared by all owners, with a small player-coloured base for
## each independent pair of golden pips. The marker below remains visible.
func _draw_mark(ci: Node2D, head: Vector2, packed: int) -> void:
	var time := _tick if _motion else 0.0
	Marks.bible(ci, head - Vector2(0, 24), time)
	var owners := 0
	for i in _actors.size():
		if packed & (3 << (i * 2)):
			owners += 1
	var center := head + Vector2((1 - owners) * 15, -40 + sin(time * 0.075) * 2)
	for i in _actors.size():
		var left := (packed >> (i * 2)) & 3
		if left == 0:
			continue
		var wing := Vector2(7, 0)
		ci.draw_line(center - wing, center + wing, Color(T.INK, 0.93), 15, true)
		ci.draw_line(center - wing + Vector2(0, 7), center + wing + Vector2(0, 7), _actors[i].player_color, 4, true)
		for j in left:
			var p := center + Vector2((j - (left - 1) * 0.5) * 11, 0)
			Atlas.draw(ci, "glow", p, Vector2.ONE * 21, Color(Strokes.SUN, _flash * 0.83))
			ci.draw_circle(p, 4.3, Strokes.SUN, true, -1, true)
			ci.draw_circle(p - Vector2(0.9, 1), 2.1, Color.WHITE, true, -1, true)
		center.x += 30


func _draw_labels(ci: Node2D) -> void:
	for i in _actors.size():
		var f := _actors[i]
		if f.hidden_body:
			continue
		var b := C.H.SIZE + i * C.F.SIZE
		var age := _strip.ages[i]
		var marked := _s[b + C.F.MARK] != 0
		if marked:
			_draw_mark(ci, f.head_pos(), _s[b + C.F.MARKS])
		if age >= 0 and age < 66 and f.ultimate_id == "logan":
			Marks.mumble(ci, f.head_pos() - Vector2(0, 75 if marked else 0), age, f.facing, not _motion)
		if age >= 0 and f.ultimate_id == "nolan":
			Expansion.censorship(ci, f.head_pos() - Vector2(0, 75 if marked else 0), f.facing, age, not _motion, i)
		if _s[b + C.F.SLOW_T] > 0:
			Expansion.slow_symbols(ci, f.head_pos() - Vector2(0, 101 if marked else 18), _tick, _s[b + C.F.SLOW_T], i, _motion)


## Invoke from the confirmed event route only. A true return means this method
## owns that event's new cinematic bursts; HUD and gameplay still receive it.
func present_event(event: Array, snapshot: PackedInt64Array = PackedInt64Array()) -> bool:
	if event.size() < 5 or _fx == null:
		return false
	var type := int(event[0])
	var slot := int(event[1])
	if slot < 0 or slot >= _actors.size():
		return false
	var f := _actors[slot]
	var at := Vector2(float(event[2]), float(event[3])) / C.SUB
	var gear: Dictionary = _gears[slot] if slot < _gears.size() else {}
	if type == C.Ev.KO:
		var owner := int(event[5]) if event.size() > 5 else -1
		var item := str(_gears[owner if owner >= 0 and owner < _gears.size() else slot].get("knockout", ""))
		var view := _cam.view_rect().grow(-16)
		if item == "og":
			LegacyGear.knockout(_fx, at.clamp(view.position + Vector2(60, 60), view.end - Vector2(60, 60)), _cam.reduce_motion)
		else:
			_accent(at.clamp(view.position, view.end), item, true)
		return false
	if type in [C.Ev.MARK, C.Ev.MARK_USED, C.Ev.MARK_FADE, C.Ev.BLESSING]:
		# Blast-line events usually occur beyond the visible world. Resolve
		# them on the same edge of the shot, clear of the stock plates.
		var view := _cam.view_rect()
		var inset := 1.0 / maxf(0.1, _cam.current_zoom())
		var edge := view.grow_individual(-55 * inset, -105 * inset, -55 * inset, -196 * inset)
		var spot := at - Vector2(0, f.height + 90)
		if type == C.Ev.MARK_FADE:
			spot = spot.clamp(edge.position, edge.end)
		if type == C.Ev.BLESSING:
			spot = (at - Vector2(0, f.height * 0.5)).clamp(edge.position, edge.end)
			_fx.counter(spot, Expansion.GOLD)
			_fx.holy_motes(spot, true)
			cue.emit(&"respawn", spot, 0.68)
		elif type == C.Ev.MARK_FADE:
			var expired: bool = event.size() > 5 and event[5] == 0
			_fx.holy_motes(spot, expired)
			cue.emit(&"guard_break" if expired else &"ledge", spot, 0.48)
		elif type == C.Ev.MARK:
			_fx.holy_motes(spot, false)
			cue.emit(&"ledge", spot, 0.54)
		else:
			_fx.spawn(Fx.L.ADD, Atlas.region("glint"), spot, Vector2(65, 39), 0.15, Strokes.SUN, Fx.Cv.POP)
		return true
	if type == C.Ev.HIT and f.ultimate_id == "mason":
		var b := C.H.SIZE + slot * C.F.SIZE
		if snapshot.size() >= b + C.F.SIZE and snapshot[b + C.F.ULT_T] > 0:
			var shield := at - Vector2(0, f.height * 0.52)
			_fx.spawn(Fx.L.FRONT, Atlas.region("ring_thin"), shield, Vector2(205, 252), 0.28, Expansion.GOLD, Fx.Cv.RING)
			cue.emit(&"block", shield, 0.42)
		return false
	if type == C.Ev.PROJECTILE:
		cue.emit(&"whoosh_light", at, 0.45)
		return false
	if type == C.Ev.PROJECTILE_END and event.size() > 5:
		if event[5] in [1, 4]:
			_fx.whoosh_lines(at, Vector2(-f.facing, -0.55), 5, f.player_color, 18)
			cue.emit(&"bamboo" if event[5] == 1 else &"block", at, 0.46)
		return false
	if type == C.Ev.WEAPON_BREAK:
		_fx.reduce_motion = _cam.reduce_motion
		var weapon_id := f.weapon.loadout_id()
		if weapon_id.is_empty():
			weapon_id = str(gear.get("weapon", ""))
		var kind := "dual_swords" if f.char_id == "kaden" and weapon_id.is_empty() else "staff"
		if weapon_id in ["batons", "fans"]:
			kind = "batons"
		elif weapon_id in ["practice_sword", "steel_sword", "dual_swords"]:
			kind = "dual_swords" if weapon_id == "dual_swords" else "sword"
		_fx.weapon_break(at - Vector2(0, f.height * 0.58), kind, str(gear.get("skin", "")), f.facing)
		cue.emit(&"swords" if kind in ["sword", "dual_swords"] else &"bamboo", at, 0.78)
		return true
	if type not in [C.Ev.ULTIMATE, C.Ev.ULT_IMPACT]:
		return false
	var color: Color = _colors[slot]
	var effect := _effects[slot] if slot < _effects.size() else ""
	# Everyone gets the equipped accent. Legacy cinematics still belong to MatchView.
	# Sample contact at the victim for strikes, at the landing point for area attacks.
	var victim := int(event[4])
	var spot := at
	if type == C.Ev.ULT_IMPACT and victim >= 0 and victim < _actors.size():
		var base := C.H.SIZE + victim * C.F.SIZE
		var target := _actors[victim].position
		if snapshot.size() >= base + C.F.SIZE:
			target = Vector2(snapshot[base + C.F.X], snapshot[base + C.F.Y]) / C.SUB
		spot = target - Vector2(0, _actors[victim].height * 0.32)
	if type == C.Ev.ULT_IMPACT and f.ultimate_id == "annemarie":
		var b := C.H.SIZE + slot * C.F.SIZE
		if snapshot.size() >= b + C.F.SIZE and snapshot[b + C.F.ULT_T] > 0:
			at = Vector2(snapshot[b + C.F.ULT_X], snapshot[b + C.F.ULT_Y]) / C.SUB
			spot = at - Vector2(0, Arts.TEMPEST_CENTER)
	if effect in ["aurora", "sunburst"]:
		_accent(spot, effect, type == C.Ev.ULT_IMPACT)
	else:
		_fx.ultimate_accent(spot, effect, color, type == C.Ev.ULT_IMPACT)
	if f.ultimate_id in Timeline.LEGACY:
		_legacy_event(f, type, at, spot, victim, int(event[5]) if event.size() > 5 else 0)
		return true
	if type == C.Ev.ULT_IMPACT and f.ultimate_id == "kaden":
		cue.emit(&"ground_impact", at, 0.92)
		cue.emit(&"dive", at, 0.43)
		return false
	if f.ultimate_id not in Timeline.NEW_FIGHTERS:
		return false
	if type == C.Ev.ULTIMATE:
		if f.ultimate_id == "mason":
			_fx.holy_motes(at - Vector2(0, f.height * 0.5), false)
			cue.emit(&"ledge", at, 0.42)
		if f.ultimate_id != "nolan":
			cue.emit(&"burst", at, 0.6 if f.ultimate_id == "mason" else 0.75)
		return true
	match f.ultimate_id:
		"nolan":
			cue.emit(&"nolan_censor", at, 0.68)
			_cam.shake(0.15, Vector2(f.facing, 0))
		"owen":
			if victim < 0:
				# The confirmed football event already carries its landing coordinates.
				# A later snapshot can have cleared ULT_X/Y by the time it arrives.
				_fx.ground_impact(at, 0.65, color)
				_cam.shake(0.38, Vector2.DOWN)
				cue.emit(&"ground_impact", at, 0.85)
			else:
				_fx.whoosh_lines(at - Vector2(0, f.height * 0.5), Vector2(f.facing, -0.22), 5, color)
				_cam.shake(0.22, Vector2(f.facing, -0.16))
		"jonathan":
			if victim < 0:
				_fx.ground_impact(at, 0.45, color)
				_cam.shake(0.32, Vector2.DOWN)
				cue.emit(&"ground_impact", at, 0.78)
			else:
				_fx.finisher(at - Vector2(0, f.height * 0.5), f.facing, f.ultimate_id, color)
	return true


func _legacy_event(f: Fighter, type: int, at: Vector2, spot: Vector2, victim: int, beat: int) -> void:
	var id := f.ultimate_id
	var color: Color = Legacy.PALETTE[id]
	if type == C.Ev.ULTIMATE:
		match id:
			"mastergeorge":
				cue.emit(&"bamboo", at, 0.66)
				cue.emit(&"burst", at, 0.62)
			"jovanni": cue.emit(&"swords", at, 0.74)
			"annemarie":
				cue.emit(&"whoosh_heavy", at, 0.63)
				cue.emit(&"whoosh_light", at, 0.47)
			_: cue.emit(&"burst", at, 0.68)
		return
	var dir := Vector2(f.facing, -0.29)
	if id == "mastergeorge":
		if victim < 0:
			_fx.ground_impact(at, 0.93, color)
			_fx.ring_jump(at, Legacy.GOLD)
			cue.emit(&"ground_impact", at, 0.95)
			cue.emit(&"dive", at, 0.48)
			if not _cam.reduce_motion:
				_cam.shake(0.52, Vector2.DOWN)
		else:
			_fx.whoosh_lines(spot, Vector2(signf(spot.x - at.x), -0.34), 9, color, 48)
		return
	var finish := (id == "jovanni" and beat == 5) or (id == "younggeorge" and beat == 7)
	var radial := (id == "natalie" and beat == 3) or (id == "annemarie" and beat == 5)
	if radial:
		_fx.ground_impact(at, 0.45, color)
		_fx.ring_jump(at, Legacy.GOLD if id == "natalie" else Legacy.SILVER)
		cue.emit(&"whoosh_heavy", at, 0.84)
	elif finish:
		_fx.finisher(spot, f.facing, id, color)
		cue.emit(&"swords" if id == "jovanni" else &"bamboo", at, 0.83)
	elif id == "natalie" and beat == 4:
		_fx.counter(at - Vector2(0, f.height * 0.56), Legacy.GOLD)
		cue.emit(&"guard_break", at, 0.54)
	else:
		_fx.whoosh_lines(spot, dir, 4, color, 28)
		cue.emit(&"swords" if id == "jovanni" else &"whoosh_light", at, 0.36)
	if (finish or radial) and not _cam.reduce_motion:
		_cam.shake(0.28, Vector2.DOWN if radial else dir)


## Confirmed events only. The existing particle pool caps simultaneous KOs.
func _accent(at: Vector2, id: String, strong: bool) -> void:
	const TINT := {"nova": Color("ffcb70"), "petals": Color("ffa5c9"), "frostburst": Color("8ce5ff"),
		"aurora": Color("71ffcb"), "sunburst": Color("ffc15b")}
	if not TINT.has(id) or _fx.density <= 0:
		return
	var col: Color = TINT[id]
	var count := ceili((22 if strong else 9) * _fx.density)
	var speed := 0.35 if _cam.reduce_motion else 1.0
	for j in count:
		var a := j * 2.39996
		var art := "glint" if id in ["nova", "frostburst"] else "streak_1"
		var size := Vector2.ONE * (16 + j % 5 * 4) if art == "glint" else Vector2(37, 6)
		if id == "petals":
			art = "petal_%d" % (j % 3)
			size = Vector2(19, 15)
		var p := _fx.spawn(Fx.L.FRONT, Atlas.region(art), at, size, 0.42 + j % 6 * 0.064, col)
		if p:
			p.vel = Vector2.from_angle(a) * (135 + j % 5 * 58) * speed
			p.vel.y -= 67 * speed
			p.grav = (310 if id == "petals" else -70) * speed
			p.drag = 1.2
			p.rot = a
			p.spin = (1.2 if j % 2 else -1.2) * speed
	_fx.spawn(Fx.L.ADD, Atlas.region("glow"), at, Vector2(188, 92), 0.25, Color(col, _fx.flash_scale * 0.39))
