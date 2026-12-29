extends RefCounted
## Loads and caches character sprites (contract section 3). A character without sprites logs an error and gets a
## plain silhouette generated in memory, so development can go on. That stand-in is never written to disk.

static var _catalog: Dictionary = {}

const BackPrints := preload("res://Scripts/match/back_prints.gd")
## The longest red name patch, in atlas pixels.
const NAME_PATCH_MAX := 75.0
## Parsed banks kept for reuse: one for every player of a full match. One bank holds 70 to 130 MB of textures.
## A bank that a fighter still shows stays alive through that fighter, even when it leaves this cache.
const BANK_LIMIT := 6
## The renderers of the game accept textures from any thread. The stand-in renderer of --headless does not (its texture
## list has no lock), so tests and servers decode one sheet after another when the bank is needed.
static var threaded := DisplayServer.get_name() != "headless"

## What to show when an animation has not been painted: nearest relative first.
const FALLBACK := {
	"walk": ["run", "idle"], "crouch": ["land", "idle"], "jump": ["idle"], "djump": ["jump"], "fall": ["jump"], "land": ["crouch", "idle"],
	"light1": ["idle"], "light2": ["light1"], "light3": ["light2"], "light_side": ["light3", "light2"], "light_up": ["light2"],
	"light_down": ["light_side", "light1"], "heavy_side": ["light3"], "heavy_up": ["light3"], "heavy_down": ["light3"],
	"air_n": ["light3"], "air_f": ["light3"], "air_b": ["light3"], "air_u": ["light3"], "air_d": ["light3"],
	"special_n": ["light2"], "special_s": ["light1"], "special_u": ["light3"], "special_d": ["light2"],
	"block": ["idle"], "hurt": ["idle"], "launch": ["hurt"], "down": ["launch"], "getup": ["land"], "roll": ["crouch", "land"],
	"spotdodge": ["block"], "airdodge": ["jump"], "grab": ["light1"], "hold": ["grab"], "throw_f": ["light2"], "throw_u": ["light2"],
	"ledge": ["jump"], "ledge_climb": ["land"], "victory": ["idle"], "defeat": ["hurt", "idle"], "run": ["walk", "idle"],
}


## Textures are cached on the root window, not in static variables, so they are freed with the tree at exit.
static func _store(key: StringName) -> Dictionary:
	var root := (Engine.get_main_loop() as SceneTree).root
	if not root.has_meta(key):
		root.set_meta(key, {})
	return root.get_meta(key)


static func catalog() -> Dictionary:
	if _catalog.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://Animations/catalog.json"))
		if d is Dictionary:
			_catalog = d
	return _catalog


static func directory(char_id: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var content := tree.root.get_node_or_null(^"/root/Content") if tree else null
	var dir := ""
	if content and content.has_method(&"character_dir"):
		dir = str(content.call(&"character_dir", char_id))
	return dir if dir != "" else "res://Characters/" + char_id.capitalize()


## Loads a painting with mipmaps. Without them, art at 40 % of its size shimmers and shows stair steps.
static func load_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var t := load(path) as Texture2D
		if t:
			return t # imported with mipmaps, see [importer_defaults] in project.godot
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img and not img.is_empty():
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


## Starts decoding the sheets of these characters on worker threads and returns at once. Optional: get_bank() then only
## waits for what is not finished. Call it as soon as the fighters are known, for example when the screen starts to cover.
static func prepare(char_ids: Array) -> void:
	if OS.has_feature("android"):
		# Evict the last match's unrelated banks before decoding the new
		# line-up. A six-fighter rematch can otherwise retain twelve banks.
		var cache := _store(&"sprite_banks")
		for id: String in cache.keys():
			if not char_ids.has(id):
				cache.erase(id)
	var pending := _store(&"sprite_pending")
	for id: String in pending.keys():
		# Drop what an abandoned start left behind.
		if not char_ids.has(id) and _finished(pending[id]):
			_collect(id, false)
	for id: Variant in char_ids:
		if id is String:
			_start(id)


static func _start(char_id: String) -> void:
	var pending := _store(&"sprite_pending")
	if pending.has(char_id) or _store(&"sprite_banks").has(char_id):
		return
	var paths := _sheet_paths(directory(char_id) + "/sprites")
	if not paths.is_empty():
		pending[char_id] = _decode(paths)


## True when get_bank() will not have to wait for any of these characters' prepared sheets.
static func is_prepared(char_ids: Array) -> bool:
	var pending := _store(&"sprite_pending")
	for id: Variant in char_ids:
		if pending.has(id) and not _finished(pending[id]):
			return false
	return true


static func _finished(job: Dictionary) -> bool:
	return job.group < 0 or WorkerThreadPool.is_group_task_completed(job.group)


static func _sheet_paths(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	while true:
		var path := "%s/atlas_%d.webp" % [dir, out.size()]
		if not ResourceLoader.exists(path) and not FileAccess.file_exists(path):
			break
		out.append(path)
	if FileAccess.file_exists(dir + "/weapon.json"):
		out.append(dir + "/weapon.webp")
	return out


## Decoding is most of the cost of a bank, and every sheet is independent, so each gets its own task.
static func _decode(paths: PackedStringArray) -> Dictionary:
	var out: Array = []
	out.resize(paths.size())
	return {"paths": paths, "out": out, "group": -1 if not threaded else
		WorkerThreadPool.add_group_task(_decode_one.bind(paths, out), paths.size(), -1, true, "Fighter sheets")}


static func _decode_one(i: int, paths: PackedStringArray, out: Array) -> void:
	out[i] = load_texture(paths[i])


## Every group task has to be waited for once, or the pool never releases it. Returns {path: Texture2D or null}.
static func _collect(char_id: String, wanted: bool = true) -> Dictionary:
	var pending := _store(&"sprite_pending")
	var job: Dictionary = pending[char_id]
	pending.erase(char_id)
	if job.group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(job.group)
	elif wanted:
		for i in job.paths.size():
			_decode_one(i, job.paths, job.out)
	var sheets := {}
	for i in job.paths.size():
		sheets[job.paths[i]] = job.out[i]
	return sheets


## {"ppu": float, "tex": Array[Texture2D], "anims": {name: Array[Dictionary]}, "placeholder": bool}
static func get_bank(char_id: String) -> Dictionary:
	var cache := _store(&"sprite_banks")
	if cache.has(char_id):
		var known: Dictionary = cache[char_id]
		# Dictionaries keep insertion order, so the first key is always the one unused for longest.
		cache.erase(char_id)
		cache[char_id] = known
		return known
	var dir := directory(char_id) + "/sprites"
	_start(char_id) # not prepare(), which would release the other fighters of this match
	var sheets := _collect(char_id) if _store(&"sprite_pending").has(char_id) else {}
	var bank := {}
	if FileAccess.file_exists(dir + "/sprites.json"):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/sprites.json"))
		if d is Dictionary and not ((d as Dictionary).get("anims", {}) as Dictionary).is_empty():
			bank = _parse(d, dir, sheets)
	if bank.is_empty():
		push_error("Sprites missing for character '%s' in %s. Showing a debug silhouette." % [char_id, dir])
		bank = _placeholder()
	else:
		# Optional painted weapon poses live in a separate sheet so rebuilding
		# unarmed animation never invalidates the draw and carry frames.
		if FileAccess.file_exists(dir + "/weapon.json"):
			var w: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/weapon.json"))
			var atlas: Texture2D = sheets.get(dir + "/weapon.webp")
			if w is Dictionary and w.get("anims") is Dictionary and atlas != null and is_equal_approx(float(w.get("px_per_unit", 0)), float(bank.ppu)):
				var sheet: Array[Texture2D] = [atlas]
				var clips := _clips(w, sheet, dir, true)
				bank.tex.append(atlas)
				bank.anims.merge(clips)
			else:
				push_error("Invalid weapon atlas or scale for " + char_id)
		var missing := PackedStringArray()
		for a: String in catalog():
			if a != "_doc" and not (bank["anims"] as Dictionary).has(a):
				missing.append(a)
		if not missing.is_empty():
			push_warning("%s has no frames for: %s" % [char_id, ", ".join(missing)])
	cache[char_id] = bank
	while cache.size() > (2 if OS.has_feature("android") else BANK_LIMIT):
		cache.erase(cache.keys()[0])
	return bank


static func _parse(d: Dictionary, dir: String, sheets: Dictionary) -> Dictionary:
	var tex: Array[Texture2D] = []
	var i := 0
	while true:
		var t: Texture2D = sheets.get("%s/atlas_%d.webp" % [dir, i])
		if t == null:
			break
		tex.append(t)
		i += 1
	if tex.is_empty():
		return {}
	return {"ppu": float(d.get("px_per_unit", 2.4)), "tex": tex, "anims": _clips(d, tex, dir), "placeholder": false}


static func _clips(d: Dictionary, tex: Array[Texture2D], dir: String = "", painted_weapon: bool = false) -> Dictionary:
	var anims := {}
	var prints: Dictionary = BackPrints.BOXES.get(dir.get_base_dir().get_file().to_lower(), {})
	for a: String in d["anims"]:
		var out: Array[Dictionary] = []
		for f: Dictionary in d["anims"][a]:
			var r: Array = f["rect"]
			var pv: Array = f["pivot"]
			var b: Array = f.get("belt", [pv[0], float(pv[1]) - 180.0, 0.0])
			var atlas_index := clampi(int(f.get("atlas", 0)), 0, tex.size() - 1)
			# Preserve optional artist sockets and occlusion metadata through every
			# costume/skin pass; callers never modify the shared parsed bank.
			var parsed := f.duplicate(true)
			parsed.merge({"tex": tex[atlas_index],
				"rect": Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])), "pivot": Vector2(float(pv[0]), float(pv[1])),
				"belt": Vector2(float(b[0]), float(b[1])), "belt_rot": deg_to_rad(float(b[2]) if b.size() > 2 else 0.0),
				"back": bool(f.get("back", false)), "patches": _patches(f.get("patches", []), prints.get("%s/%d" % [a, out.size()], []), r),
				"atlas_index": atlas_index, "pose_id": a, "pose_index": out.size(),
				"source_path": dir + ("/weapon.webp" if painted_weapon else "/atlas_%d.webp" % atlas_index),
				"source_rect": Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])),
				"baked_weapon": bool(f.get("baked_weapon", painted_weapon))}, true)
			out.append(parsed)
		if not out.is_empty():
			anims[a] = out
	return anims


## Lettering boxes in the layout of fighter.gdshader: [centre and width, height].
## Anything longer than a name patch is a guess at a back print and often wrong: highlights in curly hair look like its
## gold crown. The real ones are measured in back_prints.gd.
static func _patches(found: Array, print_box: Array, corner: Array) -> Array:
	var list := found.filter(func(p: Array) -> bool:
		return maxf(Vector2(p[2], p[3]).length(), Vector2(p[4], p[5]).length()) <= NAME_PATCH_MAX)
	if not print_box.is_empty():
		list.push_front([print_box[0] + corner[0], print_box[1] + corner[1]] + print_box.slice(2))
	if list.is_empty():
		return []
	var a := PackedVector4Array()
	var b := PackedVector4Array()
	a.resize(mini(list.size(), 3))
	b.resize(a.size())
	for i in a.size():
		var p: Array = list[i]
		a[i] = Vector4(p[0], p[1], p[2], p[3])
		b[i] = Vector4(p[4], p[5], 0.0, 0.0)
	return [a, b]


static func resolve(bank: Dictionary, anim: String) -> Array:
	var anims: Dictionary = bank["anims"]
	var a := anim
	for guard in 6:
		if anims.has(a):
			return anims[a]
		var next := ""
		for f: String in FALLBACK.get(a, []):
			if next == "" or anims.has(f):
				next = f
				if anims.has(f):
					break
		if next == "":
			break
		a = next
	return anims.get("idle", anims.values()[0])


static func _placeholder() -> Dictionary:
	const W := 110
	const H := 178
	var img := Image.create_empty(W, H, false, Image.FORMAT_RGBA8)
	# capsules: ax, ay, bx, by, radius
	var caps := [[55, 24, 55, 26, 17], [54, 58, 54, 88, 18], [50, 96, 34, 134, 11], [34, 134, 24, 168, 8], [60, 96, 78, 132, 11],
		[78, 132, 88, 168, 8], [66, 56, 82, 72, 8], [82, 72, 92, 54, 7], [42, 58, 38, 80, 8], [38, 80, 62, 66, 7]]
	for y in H:
		for x in W:
			var best := 99.0
			for c: Array in caps:
				var a := Vector2(c[0], c[1])
				var ab := Vector2(c[2], c[3]) - a
				var t := clampf((Vector2(x, y) - a).dot(ab) / maxf(ab.length_squared(), 0.01), 0.0, 1.0)
				best = minf(best, Vector2(x, y).distance_to(a + ab * t) - float(c[4]))
			if best < 0.5:
				img.set_pixel(x, y, Color(0.03, 0.03, 0.04) if best > -2.0 else Color(0.32, 0.34, 0.40))
	var tex := ImageTexture.create_from_image(img)
	var f: Dictionary = {"tex": tex, "rect": Rect2(0, 0, W, H), "pivot": Vector2(55, 175), "belt": Vector2(56, 92), "belt_rot": 0.0, "back": false}
	return {"ppu": 1.0, "tex": [tex], "anims": {"idle": [f]}, "placeholder": true}


static func icon(char_id: String) -> Texture2D:
	var icons := _store(&"sprite_icons")
	if not icons.has(char_id):
		icons[char_id] = load_texture(directory(char_id) + "/portraits/icon.webp")
	return icons[char_id]


static func clear() -> void:
	for id: String in _store(&"sprite_pending").keys():
		_collect(id, false)
	_store(&"sprite_banks").clear()
	_store(&"sprite_icons").clear()
	var tree := Engine.get_main_loop() as SceneTree
	if tree and tree.root.has_meta(&"outfit_cache"):
		tree.root.remove_meta(&"outfit_cache")
