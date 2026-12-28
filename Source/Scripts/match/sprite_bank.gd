extends RefCounted
## Loads and caches character sprites (contract section 3). A character without sprites logs an error and gets a
## plain silhouette generated in memory, so development can go on. That stand-in is never written to disk.

static var _catalog: Dictionary = {}

const BackPrints := preload("res://Scripts/match/back_prints.gd")
## The longest red name patch, in atlas pixels.
const NAME_PATCH_MAX := 75.0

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


## {"ppu": float, "tex": Array[Texture2D], "anims": {name: Array[Dictionary]}, "placeholder": bool}
static func get_bank(char_id: String) -> Dictionary:
	var cache := _store(&"sprite_banks")
	if cache.has(char_id):
		return cache[char_id]
	var dir := directory(char_id) + "/sprites"
	var bank := {}
	if FileAccess.file_exists(dir + "/sprites.json"):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/sprites.json"))
		if d is Dictionary and not ((d as Dictionary).get("anims", {}) as Dictionary).is_empty():
			bank = _parse(d, dir)
	if bank.is_empty():
		push_error("Sprites missing for character '%s' in %s. Showing a debug silhouette." % [char_id, dir])
		bank = _placeholder()
	else:
		# Optional painted weapon poses live in a separate sheet so rebuilding
		# unarmed animation never invalidates the draw and carry frames.
		if FileAccess.file_exists(dir + "/weapon.json"):
			var w: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/weapon.json"))
			var atlas := load_texture(dir + "/weapon.webp")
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
	return bank


static func _parse(d: Dictionary, dir: String) -> Dictionary:
	var tex: Array[Texture2D] = []
	var i := 0
	while true:
		var t := load_texture("%s/atlas_%d.webp" % [dir, i])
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
	_store(&"sprite_banks").clear()
	_store(&"sprite_icons").clear()
	var tree := Engine.get_main_loop() as SceneTree
	if tree and tree.root.has_meta(&"outfit_cache"):
		tree.root.remove_meta(&"outfit_cache")
