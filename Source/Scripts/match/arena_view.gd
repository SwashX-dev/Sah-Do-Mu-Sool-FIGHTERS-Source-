extends Node2D
## Draws an arena from arena.json (layers, stage, ambience, light) and art.json (measured art geometry).
##
## Visual fields of arena.json, all optional:
##   layers    [{file, parallax, offset, scale, z, drift:[vx,0], sway:[px, seconds], blend, fit:"cover"}]
##             A layer can own water, glows and props, measured from the texture's top left in pixels.
##   stage_art [{file, solid: index}]  platform_art {file, cap}
##   ambient   [{kind, rate, color, area:[x,y,w,h], parallax, z}]  kinds: petals leaves snow fireflies embers mist rain city
##   clouds    {count, y:[a,b], speed, color, parallax, scale:[a,b]}
##   shafts    [{pos, angle, size:[w,h], color, parallax, speed}]
##   props     [{kind:"lantern"|"banner", pos, scale, color, len, parallax, logo}]
##   water     [{rect:[x,y,w,h], parallax, color, speed}]
##   light     {tint, key:[x,y], shadow, rim, rim_strength, outline, dust, reflection, points:[{pos,color,radius,energy,flicker}]}

const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Catalog = preload("res://Scripts/match/arena_catalog.gd")
const EnvironmentFX = preload("res://Scripts/match/arena_environment.gd")


class Part:
	extends Node2D
	var arena: Node2D
	var draw_fn: Callable
	var parallax := 1.0
	var live := true

	func _draw() -> void:
		draw_fn.call(self)


class Mote:
	extends RefCounted
	var pos: Vector2
	var vel: Vector2
	var rot: float
	var spin: float
	var size: float
	var seed: float
	var reg: Rect2


class Swarm:
	extends RefCounted
	var kind := ""
	var list: Array[Mote] = []
	var col := Color.WHITE
	var area := Rect2()
	var part: Part


var data: Dictionary = {}
var art: Dictionary = {}
var dir := ""
var tint := Color.WHITE
var rim := Color(1.0, 0.86, 0.62, 0.5)
var key_dir := Vector2(-0.7, -0.7)
var dust := Color("#d9cfc0")
var reflection := 0.0
var outline := 0.55
var density := 1.0
var missing_art := false
var zoom_home := 1.15
var environment: EnvironmentFX

var _layers: Array[Dictionary] = []
var _parts: Array[Part] = []
var _swarms: Array[Swarm] = []
var _clouds: Array[Dictionary] = []
var _points: Array = []
var _t := 0.0
var _wind := 0.0
var _gust := 0.0
var _cover_for := Vector2.ZERO
var _bounds := Rect2()
var _zmin := 0.8
var _zmax := 1.57
var _rng := RandomNumberGenerator.new()
var _logo: Texture2D


func setup(arena: Dictionary, arena_dir: String) -> void:
	data = arena
	dir = arena_dir if arena_dir != "" else "res://Arenas/" + str(arena.get("id", "")).capitalize()
	_rng.seed = hash(str(arena.get("id", "")))
	if FileAccess.file_exists(dir + "/art.json"):
		var a: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/art.json"))
		if a is Dictionary:
			art = a
	var cb: Array = data.get("camera", [-1100, -880, 1100, 420])
	_bounds = Rect2(float(cb[0]), float(cb[1]), float(cb[2]) - float(cb[0]), float(cb[3]) - float(cb[1]))
	var li: Dictionary = data.get("light", {})
	tint = Color(str(li.get("tint", "#ffffff")))
	rim = Color(Color(str(li.get("rim", art.get("light", "#ffdb9d") if art.get("light") is String else "#ffdb9d"))), float(li.get("rim_strength", 0.2)))
	var kd: Array = li.get("key", [-0.7, -0.7])
	key_dir = Vector2(float(kd[0]), float(kd[1])).normalized()
	dust = Color(str(li.get("dust", "#d9cfc0")))
	reflection = float(li.get("reflection", 0.0))
	outline = float(li.get("outline", 0.55))
	_points = li.get("points", [])
	if arena.get("id") in Catalog.NEW:
		environment = EnvironmentFX.new()
		add_child(environment)
		environment.setup(arena, density)
	_build_layers()
	_build_clouds()
	_build_stage()
	for w: Dictionary in data.get("water", []):
		_part(_draw_water.bind(w), int(w.get("z", -45)), float(w.get("parallax", 0.4)), true)
	for i in (data.get("shafts", []) as Array).size():
		var s: Dictionary = data["shafts"][i]
		_part(_draw_shaft.bind(s, i), int(s.get("z", -20)), float(s.get("parallax", 0.5)), true)
	for p: Dictionary in data.get("props", []):
		_part(_draw_prop.bind(p), int(p.get("z", -10)), float(p.get("parallax", 1.0)), false)
	for a: Dictionary in data.get("ambient", []):
		_build_swarm(a)


func _part(fn: Callable, z: int, parallax: float, additive: bool, layer: Sprite2D = null) -> Part:
	var p := Part.new()
	p.arena = self
	p.draw_fn = fn
	p.z_index = z
	p.parallax = parallax
	if additive:
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		p.material = m
	if layer != null:
		# Inherit the painting's overscan, zoom, drift and sway exactly.
		layer.add_child(p)
		p.position = -layer.texture.get_size() * 0.5
	else:
		add_child(p)
	_parts.append(p)
	return p


# ---------------------------------------------------------------- painted layers
func _build_layers() -> void:
	var list: Array = data.get("layers", [])
	if list.is_empty():
		list = [{"file": "sky.webp", "parallax": 0.03, "z": -100}, {"file": "far.webp", "parallax": 0.12, "z": -90},
			{"file": "mid.webp", "parallax": 0.26, "z": -80}, {"file": "near.webp", "parallax": 0.45, "z": -60},
			{"file": "foreground.webp", "parallax": 1.15, "z": 60, "optional": true}]
	for l: Dictionary in list:
		var tex := Bank.load_texture(dir + "/" + str(l["file"]))
		if tex == null:
			if not l.get("optional", false) and not missing_art:
				missing_art = true
				push_error("Arena art missing: %s/%s. Showing a debug backdrop." % [dir, l["file"]])
			continue
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.z_index = int(l.get("z", -50))
		if str(l.get("blend", "mix")) == "add":
			var m := CanvasItemMaterial.new()
			m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			sp.material = m
		add_child(sp)
		if environment and environment.layer_file == str(l["file"]):
			_part(environment.draw_scenery, 1, 1.0, false, sp)
		for w: Dictionary in l.get("water", []):
			_part(_draw_water.bind(w), 1, 1.0, true, sp)
		for p: Dictionary in l.get("props", []):
			var cloth: Texture2D
			if p.has("file"):
				cloth = Bank.load_texture(dir + "/" + str(p["file"]))
			_part(_draw_prop.bind(p, cloth), 1, 1.0, false, sp)
		if l.has("glows"):
			_part(_draw_glows.bind(l["glows"]), 1, 1.0, true, sp)
		_layers.append({"node": sp, "p": float(l.get("parallax", 0.3)), "off": _v2(l.get("offset", [0, 0])), "scale": float(l.get("scale", 1.0)),
			"drift": _v2(l.get("drift", [0, 0])), "sway": _v2(l.get("sway", [0, 7])), "cover": 1.0, "fit": str(l.get("fit", "cover"))})
	if missing_art:
		_part(_draw_backdrop, -110, 0.0, false).live = false


static func _v2(a: Variant) -> Vector2:
	return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() >= 2 else Vector2.ZERO


## Layers react to zoom according to their depth, so distant art hardly grows when the camera closes in.
func _zoom_for(parallax: float, zoom: float) -> float:
	return 1.0 + (zoom / zoom_home - 1.0) * clampf(parallax, 0.0, 1.0) if parallax <= 1.0 else zoom / zoom_home


## Smallest scale that keeps a layer larger than the screen for every camera position and zoom.
func _fit_layers(view: Vector2) -> void:
	_cover_for = view
	_zmin = maxf(view.x / _bounds.size.x, view.y / _bounds.size.y)
	for l in _layers:
		var ts: Vector2 = ((l["node"] as Sprite2D).texture as Texture2D).get_size()
		var need := 0.1
		for z: float in [_zmin, lerpf(_zmin, _zmax, 0.33), lerpf(_zmin, _zmax, 0.66), _zmax, 1.95]:
			var range_ := ((_bounds.size - view / z) * 0.5).max(Vector2.ZERO)
			var ze := _zoom_for(l["p"], z)
			var half := view * 0.5 + (range_ + Vector2(20, 30)) * float(l["p"]) * ze
			need = maxf(need, maxf(half.x * 2.0 / (ts.x * ze), half.y * 2.0 / (ts.y * ze)))
		l["cover"] = need if l["fit"] == "cover" else 1.0


# ---------------------------------------------------------------- main update
func update(delta: float, cam_center: Vector2, zoom: float, view: Vector2) -> void:
	_t += delta
	_gust = maxf(0.0, _gust - delta * 1.4)
	_wind = sin(_t * 0.37) * 0.5 + sin(_t * 0.83 + 1.0) * 0.3 + _gust * 2.0
	if environment:
		environment.advance(delta, _gust)
	if view != _cover_for:
		_fit_layers(view)
	var rel := cam_center - _bounds.get_center()
	for l in _layers:
		var sp: Sprite2D = l["node"]
		var ze := _zoom_for(l["p"], zoom)
		var off: Vector2 = l["off"]
		var sway: Vector2 = l["sway"]
		off.x += sin(_t * TAU / maxf(sway.y, 0.5)) * sway.x
		off += (l["drift"] as Vector2) * _t
		sp.position = cam_center + (off - rel * float(l["p"])) * ze / zoom
		sp.scale = Vector2.ONE * float(l["cover"]) * float(l["scale"]) * ze / zoom
	for p in _parts:
		if p.parallax != 1.0:
			var ze2 := _zoom_for(p.parallax, zoom)
			p.position = cam_center - rel * p.parallax * ze2 / zoom
			p.scale = Vector2.ONE * ze2 / zoom
		if p.live:
			p.queue_redraw()
	for s in _swarms:
		_step_swarm(s, delta)
	for c in _clouds:
		var pos: Vector2 = c["pos"]
		pos.x += float(c["speed"]) * delta
		if pos.x > 1500.0:
			pos.x = -1500.0
		c["pos"] = pos


## Wind from a big hit: stirs petals, banners and lanterns.
func stir(k: float) -> void:
	_gust = minf(_gust + k, 1.5)


## Colour cast by local lights at a world position, added on top of `tint`.
func light_at(pos: Vector2) -> Color:
	var c := tint
	if environment:
		c *= environment.light
	for p: Dictionary in _points:
		var d := pos.distance_to(_v2(p.get("pos", [0, 0])))
		var r := float(p.get("radius", 300))
		if d < r:
			var e := float(p.get("energy", 0.4)) * pow(1.0 - d / r, 1.5)
			var fl := float(p.get("flicker", 0.0))
			e *= 1.0 - fl * (0.5 + 0.5 * sin(_t * 11.0 + d * 0.01) * sin(_t * 7.3))
			c += Color(str(p.get("color", "#ffc070"))) * e
	return c


# ---------------------------------------------------------------- stage
func _surface(name_: String, tex: Texture2D) -> Dictionary:
	if art.get(name_) is Dictionary:
		var d: Dictionary = art[name_]
		return {"top": float(d["top_y"]), "l": float(d["left"]), "r": float(d["right"]) + 1.0}
	return {"top": 0.0, "l": 0.0, "r": tex.get_size().x}


func _build_stage() -> void:
	var stage := Bank.load_texture(dir + "/stage.webp")
	var plat := Bank.load_texture(dir + "/platform.webp")
	if stage == null or plat == null:
		if not missing_art:
			push_error("Arena art missing: stage.webp or platform.webp in %s. Showing debug blocks." % dir)
		missing_art = true
	_part(_draw_platforms.bind(plat), 0, 1.0, false).live = false
	_part(_draw_stage.bind(stage), 0, 1.0, false).live = false


func _draw_stage(ci: Part, tex: Texture2D) -> void:
	for s: Array in data.get("solids", []):
		var r := Rect2(float(s[0]), float(s[1]), float(s[2]), float(s[3]))
		if tex == null:
			_debug_block(ci, r)
			continue
		var m := _surface("stage", tex)
		var whole: Dictionary = {"w": 0.0}
		for q: Array in data["solids"]:
			whole["w"] = maxf(float(whole["w"]), float(q[2]))
		var k := r.size.x / (float(m["r"]) - float(m["l"]))
		if r.size.x > 900.0:
			ci.draw_texture_rect(tex, Rect2(Vector2(r.position.x - float(m["l"]) * k, r.position.y - float(m["top"]) * k), tex.get_size() * k), false)
		else:
			# short grounds use the ends of the painting at its natural scale, so nothing is squashed
			_slice(ci, tex, m, r.position, r.size.x, minf(0.5, 640.0 / tex.get_size().x * 1.4), 0.42)


func _draw_platforms(ci: Part, tex: Texture2D) -> void:
	for p: Array in data.get("platforms", []):
		var at := Vector2(float(p[0]), float(p[1]))
		var w := float(p[2])
		if tex == null:
			_debug_block(ci, Rect2(at, Vector2(w, 18)))
			continue
		var m := _surface("platform", tex)
		# Long platforms are painted larger, so the middle never stretches by more than about half.
		var k := maxf(240.0, w / 1.2) / (float(m["r"]) - float(m["l"]))
		_slice(ci, tex, m, at, w, k, 0.3)
		# A thin lit edge keeps the landing line readable over busy scenery.
		ci.draw_line(at + Vector2(3, 1), at + Vector2(w - 3, 1), Color(rim.lightened(0.45), 0.6), 2.0)


## Three-slice: both painted ends keep their proportions, the middle stretches.
func _slice(ci: CanvasItem, tex: Texture2D, m: Dictionary, at: Vector2, width: float, k: float, cap: float) -> void:
	var l := float(m["l"])
	var r := float(m["r"])
	var h := tex.get_size().y
	var cw := (r - l) * cap
	if cw * 2.0 * k > width:
		k = width / (r - l)
	var y := at.y - float(m["top"]) * k
	ci.draw_texture_rect_region(tex, Rect2(at.x - l * k, y, (l + cw) * k, h * k), Rect2(0, 0, l + cw, h))
	ci.draw_texture_rect_region(tex, Rect2(at.x + cw * k, y, width - cw * k * 2.0, h * k), Rect2(l + cw, 0, r - l - cw * 2.0, h))
	var tw := tex.get_size().x
	ci.draw_texture_rect_region(tex, Rect2(at.x + width - cw * k, y, (tw - r + cw) * k, h * k), Rect2(r - cw, 0, tw - r + cw, h))


func _debug_block(ci: CanvasItem, r: Rect2) -> void:
	ci.draw_rect(r, Color("#3a2c26"))
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x, minf(9.0, r.size.y))), Color("#a9774a"))
	ci.draw_rect(r, Color("#120d0c"), false, 3.0)


func _draw_backdrop(ci: Part) -> void:
	var w := 2200.0
	var pts := PackedVector2Array([Vector2(-w, -1100), Vector2(w, -1100), Vector2(w, 1000), Vector2(-w, 1000)])
	var a := Color("#e7b48f") * tint
	var b := Color("#5d6f92") * tint
	ci.draw_polygon(pts, PackedColorArray([b, b, a, a]))
	for i in 3:
		var ridge := PackedVector2Array([Vector2(-w, 1000)])
		for j in 41:
			var x := lerpf(-w, w, j / 40.0)
			ridge.append(Vector2(x, 40.0 + i * 130.0 - absf(sin(j * 0.9 + i * 2.0) * 150.0 + sin(j * 2.3 + i) * 60.0)))
		ridge.append(Vector2(w, 1000))
		ci.draw_colored_polygon(ridge, Color("#8f93a8").lerp(Color("#3d3a4a"), i * 0.45) * tint)


# ---------------------------------------------------------------- clouds, shafts, water
func _build_clouds() -> void:
	var c: Dictionary = data.get("clouds", {})
	if c.is_empty():
		return
	var ys := _v2(c.get("y", [-420, -160]))
	var sc := _v2(c.get("scale", [0.4, 0.9]))
	for i in int(c.get("count", 4)):
		_clouds.append({"pos": Vector2(_rng.randf_range(-1500, 1500), _rng.randf_range(ys.x, ys.y)), "i": i % 2,
			"scale": _rng.randf_range(sc.x, sc.y), "speed": float(c.get("speed", 9.0)) * _rng.randf_range(0.6, 1.4), "flip": 1.0 if i % 3 else -1.0})
	_part(_draw_clouds.bind(Color(str(c.get("color", "#ffffffb0")))), int(c.get("z", -95)), float(c.get("parallax", 0.08)), false)


func _draw_clouds(ci: Part, col: Color) -> void:
	for c in _clouds:
		var s := Vector2(1100, 330) * float(c["scale"])
		ci.draw_set_transform(c["pos"], 0.0, Vector2(float(c["flip"]), 1.0))
		ci.draw_texture_rect_region(Atlas.texture(), Rect2(-s * 0.5, s), Atlas.region("mist"), col)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_shaft(ci: Part, s: Dictionary, i: int) -> void:
	var sz := _v2(s.get("size", [260, 900]))
	var a := 0.62 + 0.38 * sin(_t * float(s.get("speed", 0.35)) + i * 2.1)
	var c := Color(str(s.get("color", "#ffe2a840")))
	c.a *= a
	ci.draw_set_transform(_v2(s.get("pos", [0, 0])), deg_to_rad(float(s.get("angle", 20)) + sin(_t * 0.2 + i) * 0.8), Vector2.ONE)
	ci.draw_texture_rect_region(Atlas.texture(), Rect2(-sz.x * 0.5, 0, sz.x, sz.y), Atlas.region("shaft"), c)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_water(ci: Part, w: Dictionary) -> void:
	var r: Array = w["rect"]
	var rc := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	var c := Color(str(w.get("color", "#cfeaff60")))
	var falling := bool(w.get("fall", false))
	var speed := float(w.get("speed", 1.0))
	var drift := float(w.get("drift", 0.0))
	var n := int(clampf(rc.size.x * rc.size.y / 5200.0, 8.0, 46.0))
	var tex := Atlas.texture()
	var reg := Atlas.region("streak_1")
	for i in n:
		var h := fposmod(sin(i * 91.7) * 4375.5, 1.0)
		var h2 := fposmod(sin(i * 47.3 + 2.0) * 9131.3, 1.0)
		var tw := 0.5 + 0.5 * sin(_t * (1.2 + h * 2.0) + i * 1.9)
		if falling:
			# A sheet accelerates as it falls. Its edge can follow a sloping rock face.
			var t := fposmod(h2 + _t * speed * (0.35 + h * 0.25), 1.0)
			var y := t * (0.55 + 0.45 * t)
			var pos := rc.position + Vector2(h * rc.size.x + drift * y, y * rc.size.y)
			var length := (68.0 + 96.0 * h2) * (0.65 + y)
			ci.draw_set_transform(pos, atan2(rc.size.y, drift), Vector2.ONE)
			ci.draw_texture_rect_region(tex, Rect2(-length * 0.5, -4, length, 8), reg, Color(c, c.a * sin(t * PI)))
		else:
			ci.draw_set_transform(rc.position + Vector2(fposmod(h + _t * speed * 0.006, 1.0) * rc.size.x, h2 * rc.size.y), 0.0, Vector2.ONE)
			var len_ := (26.0 + 70.0 * h2) * (0.6 + 0.4 * tw)
			ci.draw_texture_rect_region(tex, Rect2(-len_ * 0.5, -1.5, len_, 3.2), reg, Color(c, c.a * tw * tw))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if falling:
		# Short arcs of spray at the foot of the falls, behind the nearer banks.
		var base := rc.position + Vector2(drift, rc.size.y)
		for i in int(36 * density):
			var seed_x := fposmod(i * 0.618034, 1.0)
			var t := fposmod(i * 0.413 + _t * (0.72 + 0.6 * seed_x), 1.0)
			var lateral := sin(i * 3.27) * 130.0
			var rise := (40.0 + 70.0 * absf(cos(i * 7.13))) * t * (1.0 - t) * 4.0
			var pos := base + Vector2(seed_x * rc.size.x + lateral * t, -rise)
			Atlas.draw(ci, "spark_dot", pos, Vector2.ONE * (6 + 8 * seed_x), Color(c, c.a * (1.0 - t)))


# ---------------------------------------------------------------- props
func _draw_glows(ci: Part, glows: Array) -> void:
	for g: Array in glows:
		var pos := _v2(g)
		var glow := 0.26 + 0.06 * sin(_t * 4.2 + pos.x) * sin(_t * 6.4 + pos.y)
		Atlas.draw(ci, "glow", pos, Vector2.ONE * float(g[2]), Color(1.0, 0.52, 0.16, glow))


func _draw_prop(ci: Part, p: Dictionary, cloth: Texture2D = null) -> void:
	var at := _v2(p.get("pos", [0, 0]))
	var sc := float(p.get("scale", 1.0))
	var ph := at.x * 0.013
	var sw := sin(_t * 1.3 + ph) * 0.045 + _wind * 0.05 + sin(_t * 9.0 + ph) * 0.04 * _gust
	var col := Color(str(p.get("color", "#c22b22")))
	if str(p.get("kind", "")) == "lantern":
		var len_ := float(p.get("len", 60.0))
		ci.draw_set_transform(at, sw, Vector2.ONE * sc)
		ci.draw_line(Vector2.ZERO, Vector2(0, len_), Color(0.05, 0.04, 0.05), 2.4, true)
		var o := Vector2(0, len_ + 24)
		var body := PackedVector2Array()
		var inner := PackedVector2Array()
		for i in 25:
			var a := i * TAU / 24.0
			var e := Vector2(signf(cos(a)) * pow(absf(cos(a)), 0.72) * 21.0, sin(a) * 24.0)
			body.append(o + e * 1.13)
			inner.append(o + e)
		ci.draw_colored_polygon(body, Color(0.05, 0.035, 0.04))
		ci.draw_colored_polygon(inner, col)
		var glow := 0.85 + 0.15 * sin(_t * 5.0 + ph) * sin(_t * 3.1)
		ci.draw_texture_rect_region(Atlas.texture(), Rect2(o - Vector2(19, 22), Vector2(38, 44)), Atlas.region("glow"), Color(1.0, 0.86, 0.5, 0.95 * glow))
		for k in [-10.0, 0.0, 10.0]:
			var hw := 20.0 * sqrt(maxf(0.0, 1.0 - pow(k / 27.0, 2.0)))
			ci.draw_line(o + Vector2(-hw, k), o + Vector2(hw, k), Color(0.25, 0.05, 0.04, 0.55), 1.4, true)
		ci.draw_rect(Rect2(o + Vector2(-10, -28), Vector2(20, 5)), Color(0.09, 0.06, 0.05))
		ci.draw_rect(Rect2(o + Vector2(-10, 23), Vector2(20, 5)), Color(0.09, 0.06, 0.05))
		ci.draw_line(o + Vector2(0, 28), o + Vector2(sw * 40.0, 50), Color("#d9a441"), 3.0, true)
		ci.draw_texture_rect_region(Atlas.texture(), Rect2(o - Vector2(80, 80), Vector2(160, 160)), Atlas.region("glow"), Color(1.0, 0.6, 0.3, 0.22 * glow))
	else:
		var w := float(p.get("width", 70.0)) * sc
		var h := float(p.get("len", 190.0)) * sc
		const N := 9
		var l := PackedVector2Array()
		var r := PackedVector2Array()
		for i in N + 1:
			var u := float(i) / N
			var x := (sin(_t * 2.1 - u * 3.4 + ph) * 7.0 * u + (sw * 150.0) * u * u) * (w / 60.0 if cloth else 1.0)
			l.append(at + Vector2(-w * 0.5 + x, h * u))
			r.append(at + Vector2(w * 0.5 + x + sin(_t * 2.1 - u * 3.4 + ph + 0.8) * 3.0 * u, h * u))
		if cloth:
			# Keep the hem free to swing, with the opposite end bolted to the stone.
			var side := -1.0 if p.get("flip", false) else 1.0
			var bolt := at - Vector2(w * side, 0)
			var tip := at + Vector2(w * 0.58 * side, 0)
			ci.draw_line(bolt, tip, Color("#321524"), 13.0, true)
			ci.draw_line(bolt, tip, Color("#d7923a"), 6.0, true)
			for end: Vector2 in [bolt, tip]:
				ci.draw_circle(end, 12.0, Color("#462535"))
				ci.draw_circle(end, 8.0, Color("#ffce76"))
			var a := 0.5 - side * 0.5
			for i in N:
				var v := float(i) / N
				var v2 := float(i + 1) / N
				var uv := PackedVector2Array([Vector2(a, v), Vector2(1.0 - a, v), Vector2(1.0 - a, v2), Vector2(a, v2)])
				var shade := 0.94 + 0.06 * cos(_t * 2.1 - i * 0.42 + ph)
				var quad := PackedVector2Array([l[i], r[i], r[i + 1], l[i + 1]])
				ci.draw_polygon(quad, PackedColorArray([Color(shade, shade, shade)]), uv, cloth)
			return
		for i in N:
			var shade := 0.86 + 0.16 * cos(_t * 2.1 - i * 0.42 + ph)
			ci.draw_colored_polygon(PackedVector2Array([l[i], r[i], r[i + 1], l[i + 1]]), Color(col.r * shade, col.g * shade, col.b * shade))
		var ol := l.duplicate()
		var rr := r.duplicate()
		rr.reverse()
		ol.append_array(rr)
		ol.append(l[0])
		ci.draw_polyline(ol, Color(0.05, 0.035, 0.04), 3.2, true)
		ci.draw_line(at + Vector2(-w * 0.6, 0), at + Vector2(w * 0.6, 0), Color(0.1, 0.06, 0.05), 7.0, true)
		if p.get("logo", false):
			if _logo == null:
				_logo = load("res://Assets/Branding/logo_official.png") as Texture2D
			var mid := (l[4] + r[4]) * 0.5
			var ls := w * 0.72
			ci.draw_set_transform(mid, sw * 0.6, Vector2.ONE)
			ci.draw_texture_rect(_logo, Rect2(-ls * 0.5, -ls * 0.5, ls, ls), false)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------------------------------------------------------- ambient swarms
func _build_swarm(a: Dictionary) -> void:
	var s := Swarm.new()
	s.kind = str(a.get("kind", "petals"))
	s.col = Color(str(a.get("color", "#ffc4d0")))
	var ar: Array = a.get("area", [-1250, -820, 2500, 1300])
	s.area = Rect2(float(ar[0]), float(ar[1]), float(ar[2]), float(ar[3]))
	var add := s.kind in ["fireflies", "embers", "city"]
	s.part = _part(_draw_swarm.bind(s), int(a.get("z", 44 if s.kind != "city" else -70)), float(a.get("parallax", 1.0)), add)
	var n := int(float(a.get("rate", 24)) * density)
	for i in n:
		var m := Mote.new()
		m.seed = _rng.randf() * 100.0
		m.pos = s.area.position + Vector2(_rng.randf(), _rng.randf()) * s.area.size
		m.rot = _rng.randf() * TAU
		m.spin = _rng.randf_range(-1.6, 1.6)
		var depth := _rng.randf()
		match s.kind:
			"petals", "leaves":
				m.size = lerpf(9.0, 19.0, depth)
				m.vel = Vector2(_rng.randf_range(26, 62), _rng.randf_range(34, 70)) * lerpf(0.7, 1.2, depth)
				m.reg = Atlas.region(("petal_%d" % (i % 3)) if s.kind == "petals" else ("leaf_%d" % (i % 2)))
			"snow":
				m.size = lerpf(4.0, 9.0, depth)
				m.vel = Vector2(_rng.randf_range(-10, 10), _rng.randf_range(40, 80))
				m.reg = Atlas.region("spark_dot")
			"rain":
				m.size = lerpf(28.0, 52.0, depth)
				m.vel = Vector2(-190, _rng.randf_range(1050, 1400))
				m.reg = Atlas.region("streak_1")
			"mist":
				m.size = lerpf(420.0, 900.0, depth)
				m.vel = Vector2(_rng.randf_range(8, 24), 0)
				m.reg = Atlas.region("mist")
			"embers":
				m.size = lerpf(5.0, 12.0, depth)
				m.vel = Vector2(_rng.randf_range(-14, 22), _rng.randf_range(-70, -28))
				m.reg = Atlas.region("spark_dot")
			"city":
				m.size = lerpf(3.0, 8.0, depth)
				m.reg = Atlas.region("spark_dot")
			_:
				m.size = lerpf(9.0, 20.0, depth)
				m.reg = Atlas.region("spark_dot")
		s.list.append(m)
	_swarms.append(s)


func _step_swarm(s: Swarm, delta: float) -> void:
	if s.kind == "city":
		return
	var a := s.area
	for m in s.list:
		var v := m.vel
		match s.kind:
			"petals", "leaves", "snow":
				v.x += sin(_t * 1.1 + m.seed) * 24.0 + _wind * 70.0
				v.y += cos(_t * 1.7 + m.seed * 1.3) * 16.0 - _gust * 60.0
				m.rot += m.spin * delta * (1.0 + _gust * 4.0)
			"embers":
				v.x += sin(_t * 1.6 + m.seed) * 22.0
			"fireflies":
				v = Vector2(sin(_t * 0.7 + m.seed) + sin(_t * 1.9 + m.seed * 2.0), cos(_t * 0.9 + m.seed * 1.7)) * 20.0
		m.pos += v * delta
		m.pos.x = a.position.x + fposmod(m.pos.x - a.position.x, a.size.x)
		m.pos.y = a.position.y + fposmod(m.pos.y - a.position.y, a.size.y)


func _draw_swarm(ci: Part, s: Swarm) -> void:
	var tex := Atlas.texture()
	for m in s.list:
		var ux := (m.pos.x - s.area.position.x) / s.area.size.x
		var uy := (m.pos.y - s.area.position.y) / s.area.size.y
		var edge := minf(1.0, minf(minf(ux, 1.0 - ux), minf(uy, 1.0 - uy)) * 9.0)
		var c := s.col
		c.a *= edge
		match s.kind:
			"petals", "leaves":
				# tumbling: the short axis opens and closes
				var flip := cos(_t * 2.3 + m.seed * 3.0)
				var shade := 0.80 + 0.20 * flip
				ci.draw_set_transform(m.pos, m.rot, Vector2(1.0, 0.25 + 0.75 * absf(flip)))
				ci.draw_texture_rect_region(tex, Rect2(-m.size * 0.6, -m.size * 0.42, m.size * 1.2, m.size * 0.84), m.reg, Color(c.r * shade, c.g * shade, c.b * shade, c.a))
			"rain":
				ci.draw_set_transform(m.pos, m.vel.angle(), Vector2.ONE)
				ci.draw_texture_rect_region(tex, Rect2(-m.size * 0.5, -1.2, m.size, 2.4), m.reg, c)
			"mist":
				ci.draw_set_transform(m.pos, 0.0, Vector2.ONE)
				c.a *= 0.6 + 0.4 * sin(_t * 0.4 + m.seed)
				ci.draw_texture_rect_region(tex, Rect2(-m.size * 0.5, -m.size * 0.13, m.size, m.size * 0.26), m.reg, c)
			_:
				var tw := 0.5 + 0.5 * sin(_t * (1.1 + fposmod(m.seed, 1.7)) + m.seed)
				c.a *= tw if s.kind != "city" else 0.25 + 0.75 * smoothstep(0.35, 0.6, tw)
				ci.draw_set_transform(m.pos, 0.0, Vector2.ONE)
				ci.draw_texture_rect_region(tex, Rect2(-m.size * 0.5, -m.size * 0.5, m.size, m.size), m.reg, c)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
