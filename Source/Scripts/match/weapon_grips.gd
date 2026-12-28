extends RefCounted
## Explicit per-pose local-pixel sockets take precedence over baked measured
## sockets. No fighter borrows another fighter's proportions or hand positions.

const DATA := "res://Assets/Gear/weapon_grips.json"
static var _data: Dictionary = {}
static var _measured: Dictionary = {}
static var _loaded := false
# The painter marks only the visible palm in a handful of turned or tucked
# drawings. Place the other hilt at that drawing's hidden wrist in local px.
const JOVANNI_REAR := {
	"djump/1": Vector2(59,134), "djump/2": Vector2(156,31),
	"block/1": Vector2(139,55), "roll/3": Vector2(151,36),
	"heavy_side/1": Vector2(121,65), "down/0": Vector2(155,117),
	"heavy_down/0": Vector2(44,86), "air_b/0": Vector2(144,95),
}


static func _points(raw: Variant, pivot: Vector2, ppu: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if raw is Array or raw is PackedVector2Array:
		for p: Variant in raw:
			if p is Vector2:
				out.append((p - pivot) / maxf(ppu, 0.001))
			elif p is Array and p.size() >= 2:
				out.append((Vector2(float(p[0]), float(p[1])) - pivot) / maxf(ppu, 0.001))
	return out


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if FileAccess.file_exists(DATA):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		if parsed is Dictionary:
			_data = parsed.get("characters", {})
			_measured = parsed.get("measured", {})


## True when the hands in every frame of this pose were located by eye. The
## automatic fallback can mistake a foot or a face for a hand in other poses.
static func verified(id: String, anim: String) -> bool:
	_load()
	return anim in (_measured.get(id, []) as Array)


static func sample(id: String, anim: String, index: int, bank: Dictionary) -> Array[Vector2]:
	if bank.get("placeholder", false):
		return [Vector2(37,-121), Vector2(7,-109)]
	var sequence: Array = bank.get("anims", {}).get(anim, [])
	if not sequence.is_empty():
		var frame: Dictionary = sequence[posmod(index, sequence.size())]
		var explicit := _points(frame.get("weapon_grips", []), frame.get("pivot", Vector2.ZERO), float(bank.get("ppu", 1.0)))
		if explicit.size() == 1 and id == "jovanni":
			var key := "%s/%d" % [anim,posmod(index,sequence.size())]
			if JOVANNI_REAR.has(key):
				explicit.append((JOVANNI_REAR[key]-frame.pivot)/float(bank.ppu))
		if not explicit.is_empty():
			return explicit
	_load()
	var poses: Array = _data.get(id, {}).get(anim, [])
	if poses.is_empty():
		return []
	return _points(poses[posmod(index, poses.size())], Vector2.ZERO, 1.0)


## Fit to the actual span of the extended arms. A vertical release needs a
## high palm, a level release a fist ahead of the shoulder. Rear shots swap
## the roles of the hands. The caller caches the result for this sprite bank.
static func archery(id: String, bank: Dictionary, angle: float, length: float) -> Dictionary:
	var aim := Vector2.from_angle(angle)
	var best := INF
	var result := {"anim":"light1", "index":1}
	var choices := ["light1", "grab", "light2", "walk", "throw_f", "light_up", "throw_u"]
	if absf(aim.y) > 0.42 or aim.x < 0:
		choices.append_array(["air_u","air_f","air_n","air_b","air_d","jump","light_down"])
	for anim: String in choices:
		var frames: Array = bank.get("anims", {}).get(anim, [])
		for f in frames.size():
			var pair := sample(id, anim, f, bank)
			if pair.size() < 2:
				continue
			var delta := pair[0] - pair[1]
			var front := pair[0] if aim.dot(delta) >= 0 else pair[1]
			var target := Vector2(aim.x * 56, -110 + aim.y * 36)
			var cost := absf(aim.cross(delta)) * 1.5 + absf(absf(aim.dot(delta)) - (66 if length > 120 else 55))
			cost += front.distance_to(target) * 0.46
			if cost < best:
				best = cost
				result = {"anim":anim, "index":f}
	return result


## Skin the existing pose in source-pixel space, keeping the original UVs,
## outfit shader, patches and reflection. A small flat centre in each weight
## field keeps the fingers rigid. Smoothly distribute travel along the sleeve.
const COLUMNS := 25
const ROWS := 29
static var _indices := PackedInt32Array()


static func draw_arms(ci: CanvasItem, xf: Transform2D, alpha: float, pose: Dictionary, ppu: float,
		anchors: Array[Vector2], grips: Array) -> void:
	if _indices.is_empty():
		for y in ROWS-1:
			for x in COLUMNS-1:
				var a := y*COLUMNS+x
				var b := a+COLUMNS
				_indices.append_array([a,b,a+1,a+1,b,b+1])
	var vertices := PackedVector2Array()
	var uv := PackedVector2Array()
	vertices.resize(COLUMNS*ROWS)
	uv.resize(COLUMNS*ROWS)
	var texture: Texture2D = pose.tex
	var rect: Rect2 = pose.rect
	var pivot: Vector2 = pose.pivot
	var delta0: Vector2 = grips[0] - anchors[0]
	var delta1: Vector2 = grips[1] - anchors[1]
	var radius := clampf(anchors[0].distance_to(anchors[1]), 21, 44)
	var tex_size := texture.get_size()
	for y in ROWS:
		for x in COLUMNS:
			var i := y*COLUMNS+x
			var p := (rect.size + Vector2(16,16)) * Vector2(x,y) / Vector2(COLUMNS-1,ROWS-1) - Vector2(8,8)
			var local := (p - pivot) / ppu
			var w0 := 1.0 - smoothstep(9, radius, local.distance_to(anchors[0]))
			var w1 := 1.0 - smoothstep(9, radius, local.distance_to(anchors[1]))
			vertices[i] = p + (delta0*w0 + delta1*w1) * ppu / maxf(w0+w1,1)
			uv[i] = (rect.position + p) / tex_size
	ci.draw_set_transform_matrix(xf)
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), _indices, vertices,
		PackedColorArray([Color(1,1,1,alpha)]), uv, PackedInt32Array(), PackedFloat32Array(), texture.get_rid())
