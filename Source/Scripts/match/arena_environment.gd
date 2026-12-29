extends Node2D
## Pure presentation. Parts drawn in painting pixels follow their parent layer.
## The bridge, entrance, light washes and victory effects use world coordinates.

const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Stadium = preload("res://Scripts/match/arena_stadium.gd")
const Transit = preload("res://Scripts/match/arena_transit.gd")

var id := ""
var layer_file := ""
var sound := AudioStreamPlayer.new()
var light := Color.WHITE
var reduced := false
var flash := 1.0
var density := 1.0
var time := 0.0
var gust := 0.0
var storm := 0.0
var tunnel := 0.0
var stadium: Stadium
var transit: Transit
var entrance := Vector2.INF
var _started := false


func setup(arena: Dictionary, quality: float) -> void:
	id = arena.id
	density = quality
	z_index = -6
	add_child(sound)
	match id:
		"seoul", "garage":
			layer_file = "mid.webp"
		"gym", "championship":
			layer_file = "sky.webp"
			stadium = Stadium.new()
		"construction", "subway", "backstreet", "train", "suspended":
			layer_file = "sky.webp"
	if layer_file != "" and not stadium and id != "suspended":
		transit = Transit.new()
		transit.setup(id)


## Only a match starts audio. A preview or standalone ArenaView remains silent.
func start(players: Array, settings: Node) -> void:
	apply_settings(settings)
	if id == "hall":
		for i in mini(players.size(), get_parent().data.spawns.size()):
			if players[i].get("char") == "mastergeorge":
				var spot: Array = get_parent().data.spawns[i]
				entrance = Vector2(spot[0], spot[1])
				break
	var path := "res://Audio/Arenas/%s.ogg" % id
	var loop: AudioStreamOggVorbis
	if ResourceLoader.exists(path):
		loop = load(path) as AudioStreamOggVorbis
	elif FileAccess.file_exists(path):
		loop = AudioStreamOggVorbis.load_from_file(path)
	if not loop:
		push_error("Missing arena ambience " + path)
		return
	loop.loop = true
	sound.stream = loop
	sound.bus = &"SFX"
	sound.volume_db = -15.0
	sound.play()


func apply_settings(settings: Node) -> void:
	if not settings:
		return
	reduced = bool(settings.call("get_value", "reduce_motion", false))
	flash = 0.0 if settings.call("get_value", "reduce_flashing", false) else 1.0
	density = float({"off": 0.0, "low": 0.4, "medium": 0.7}.get(settings.call("get_value", "particle_quality", "high"), 1.0))


func match_state(state: PackedInt64Array, clock: int) -> void:
	if stadium:
		stadium.sync(state, clock)
	if not _started and state[C.H.PHASE] != C.Ph.COUNTDOWN:
		_started = true
		entrance = Vector2.INF
		queue_redraw()


func advance(delta: float, impulse: float) -> void:
	time += delta
	gust = impulse
	# Slow variations in skylight, separate from the warm local light sources.
	var energy := 0.989 + 0.011 * sin(time * 0.84)
	match id:
		"thunder":
			var phase := fmod(time, 16.0)
			var age := minf(absf(phase - 3.35), absf(phase - 11.65))
			storm = (1.0 - smoothstep(0.0, 0.48, age)) * flash
			energy += storm * 0.22
		"train":
			var phase := fmod(time, 16.0)
			tunnel = smoothstep(9.1, 10.0, phase) * (1.0 - smoothstep(13.0, 13.9, phase))
			energy -= tunnel * (0.09 if reduced else 0.19)
		"hall":
			if entrance.is_finite():
				energy += 0.14 * sin(PI * minf(1.0, time / 3.0))
		"gym", "championship":
			stadium.advance(delta)
			sound.volume_db = -15.0 + minf(4.0, impulse * 3.0)
	light = Color(energy, energy, energy)
	if id in ["suspended", "thunder", "train", "championship"] or entrance.is_finite():
		queue_redraw()


func draw_scenery(ci: CanvasItem) -> void:
	var size: Vector2 = (ci.get_parent() as Sprite2D).texture.get_size()
	ci.draw_set_transform(Vector2.ZERO, 0, size / Vector2(1920, 1080))
	match id:
		"suspended":
			for i in 7:
				var x := fposmod(195 * sin(i * 2.4) + time * 42 + 600, 2300.0) - 190
				var y := 240 + sin(i * 13.0) * 50 + 22 * sin(time * 0.4 + i)
				var wing := sin(time * 4.2 + i * 0.9) * 5.0
				var origin := Vector2(x, y)
				for side: float in [-1.0, 1.0]:
					ci.draw_line(origin, origin + Vector2(8 * side, wing - 2), Color("34354db0"), 1.7, true)
		"gym", "championship":
			stadium.paint(ci, id, time, gust, reduced, density)
		_:
			transit.paint(ci, id, time, reduced, tunnel)
	ci.draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	match id:
		"suspended":
			_bridge()
		"thunder":
			if storm > 0:
				Atlas.draw(self, "glow", Vector2(410, -540), Vector2(2200, 1800), Color(0.66, 0.79, 1, storm * 0.38))
				draw_rect(Rect2(-2000, -1600, 4000, 2400), Color(0.62, 0.74, 1, storm * 0.10))
		"train":
			draw_rect(Rect2(-2100, -1600, 4200, 2400), Color(0.02, 0.05, 0.14, tunnel * (0.22 if reduced else 0.58)))
			if not reduced:
				for i in 4:
					var x := 1530 - fmod(time * 1180 + i * 775, 3100.0)
					Atlas.draw(self, "glow", Vector2(x, -460), Vector2(620, 220), Color(1, 0.62, 0.27, tunnel * 0.55))
		"championship":
			stadium.celebrate(self, density, reduced)
		"hall":
			if entrance.is_finite():
				_arrival()


func _arrival() -> void:
	# A gold pool opens under George and sparks lift past the brass door frame.
	var value := smoothstep(0.0, 0.45, time) * (1.0 - smoothstep(2.1, 3.0, time))
	var gold := Color(1.0, 0.71, 0.26, value * 0.8)
	Atlas.draw(self, "glow", entrance - Vector2(0, 148), Vector2(465, 740), gold)
	Atlas.draw(self, "streak_1", entrance, Vector2(615, 28), gold)
	for i in int(40 * density):
		var u := fmod(time * (0.35 if reduced else 0.7) + i * 0.617, 1.0)
		var pos := entrance + Vector2(sin(i * 47.0 + u) * (70 + u * 98), -u * 450)
		Atlas.draw(self, "spark_dot", pos, Vector2(7, 14), Color(gold, gold.a * sin(u * PI)))


func _bridge() -> void:
	var scale_motion := 0.15 if reduced else 1.0
	var cord := Color("472c29")
	for side: int in [-1, 1]:
		var post := Rect2(side * 890 - 18, -406, 36, 410)
		draw_rect(post.grow(4), Color("241b20"))
		draw_rect(post, Color("804a33"))
		draw_rect(Rect2(post.position, Vector2(6, 406)), Color("b6794c"))
		for y in [-382, -344, -101, -41]:
			var clamp_band := Rect2(side * 890 - 23, y, 46, 17)
			draw_rect(clamp_band, Color("372937"))
			draw_rect(Rect2(clamp_band.position, Vector2(46, 3)), Color("ce9162"))
		draw_line(Vector2(side * 890, -365), Vector2(side * 960, 12), cord, 9, true)
	var cable := PackedVector2Array()
	for i in 49:
		var u := i / 48.0
		var sway := sin(PI * u) * sin(time * 1.8 + u * 4) * (4 + gust * 4) * scale_motion
		var p := Vector2(lerpf(-890, 890, u), -365 + 244 * 4 * u * (1 - u) + sway)
		cable.append(p)
		if i % 3 == 0 and i > 0 and i < 48:
			var tie := PackedVector2Array([p, Vector2(p.x + sway, p.y * 0.5), Vector2(p.x, 0)])
			draw_polyline(tie, cord, 4.5, true)
			draw_circle(p, 8, Color("ac7043"))
	draw_polyline(cable, cord, 11, true)
	draw_polyline(cable, Color("b88352"), 4, true)
