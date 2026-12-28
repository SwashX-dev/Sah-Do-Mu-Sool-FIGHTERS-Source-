extends RefCounted
## Tank and sleeveless use fitted paintings on every body. Other fabrics
## can reuse a long-sleeved cut, with a paired cloth mask when available.
## Cache lifetime belongs to the SceneTree; no GPU objects outlive the game.

const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Catalog = preload("res://Scripts/mastery/mastery_catalog.gd")
const LegacyGear = preload("res://Scripts/match/legacy_gear.gd")
const IDS := ["classic", "tank", "hoodie", "sleeveless", "white", "red", "midnight", "dragon", "tee", "elite"]
const CACHE_LIMIT := 16
static var _sockets: Dictionary = {}
# Base tailoring, jacket, trousers, trim, weave. Each base retains its own
# seams, underlayer, printed patches and collar on every atlas.
const FABRICS := {
	"traditional_white": ["midnight", "fff6df", "21202b", "32283b", 1],
	"crimson_instructor": ["dragon", "bc1835", "291d2a", "ffbc68", 2],
	"midnight_competition": ["midnight", "283865", "1a203b", "91c3ff", 3],
	"royal_blue": ["midnight", "345bd1", "243370", "e5e8fc", 1],
	"ceremonial_gold": ["dragon", "edbd55", "6b2931", "ffe99a", 2],
	"long_sleeve": ["tee", "438681", "2d323d", "9aded0", 4],
	"hooded_vest": ["hoodie", "b24742", "262633", "ede4ce", 5],
	"sweatshirt": ["tee", "1e1e28", "343746", "848b97", 4],
	"demonstration": ["midnight", "e1e0dc", "9d1a34", "d33348", 1],
	"winter_jacket": ["elite", "6589ac", "263041", "ddeafa", 6],
	"lightweight": ["midnight", "5dbcb3", "193651", "d7f5e9", 3],
	"embroidered": ["dragon", "7e396c", "321e40", "f8c65e", 7],
}
# Original collection on the Legacy cast. The standard jacket is always
# the fighter's own unmodified drawing.
const LEGACY := {
	"hoodie": ["hoodie", "505461", "393d46", "dad9d2", 8],
	"white": ["white", "eeeae1", "e3ded7", "c82637", 1],
	"red": ["red", "9d2033", "761829", "211f29", 1],
	"midnight": ["midnight", "252e48", "1e2437", "788fb7", 3],
	"dragon": ["dragon", "312c32", "272531", "e7b447", 7],
	"tee": ["tee", "454856", "262631", "647daa", 9],
	"elite": ["elite", "283449", "202532", "d6ac6c", 10],
}


static func normalized_id(character_id: String, gear: Dictionary) -> String:
	var id := str(gear.get("outfit", ""))
	if id == "" or (id == "quarter_zip" and character_id != "kyle"):
		return "quarter_zip" if character_id == "kyle" else "classic"
	if id == "quarter_zip" and character_id == "kyle":
		return id
	if id in IDS or FABRICS.has(id) or LegacyGear.FABRICS.has(id) or (id.begins_with("mastery_") and not character_id.is_empty() and Catalog.char_of(id) == character_id):
		return id
	return "quarter_zip" if character_id == "kyle" else "classic"


static func _store() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return {}
	if not tree.root.has_meta(&"outfit_cache"):
		tree.root.set_meta(&"outfit_cache", {"manifests": {}, "textures": {}, "order": []})
	return tree.root.get_meta(&"outfit_cache")


static func manifest(character_id: String) -> Dictionary:
	var store := _store()
	if store.is_empty():
		return {}
	var manifests: Dictionary = store.manifests
	if not manifests.has(character_id):
		var path := "res://Assets/Outfits/%s/manifest.json" % character_id
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		manifests[character_id] = parsed if parsed is Dictionary else {}
	return manifests[character_id]


static func _atlas(path: String, size: Vector2) -> Texture2D:
	var store := _store()
	var textures: Dictionary = store.textures
	var order: Array = store.order
	if not textures.has(path):
		var tex := Bank.load_texture(path)
		if tex == null or tex.get_size() != size:
			return null
		textures[path] = tex
	order.erase(path)
	order.append(path)
	while order.size() > CACHE_LIMIT:
		textures.erase(order.pop_front())
	return textures[path]


static func _fabric(character_id: String, id: String) -> Array:
	if id == "mastery_" + character_id:
		var colors := Catalog.outfit_colors(id)
		if colors.is_empty():
			return []
		return ["dragon", colors.primary, colors.secondary, colors.trim, 7]
	return LegacyGear.FABRICS.get(id, FABRICS.get(id, LEGACY.get(id, [])))


static func _socket(character_id: String, frame: Dictionary) -> Array:
	if _sockets.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://Data/custom_sockets.json"))
		if data is Dictionary:
			_sockets = data
	var poses: Array = _sockets.get(character_id, {}).get(frame.get("pose_id", ""), [])
	var index := int(frame.get("pose_index", -1))
	return poses[index] if index >= 0 and index < poses.size() else []


static func apply(character_id: String, gear: Dictionary, frame: Dictionary) -> Dictionary:
	var id := normalized_id(character_id, gear)
	if id == "quarter_zip" or (id == "classic" and character_id != "kyle"):
		return frame
	var sheet := str(frame.get("source_path", "")).get_file()
	if sheet.is_empty() or not frame.get("tex") is Texture2D:
		return frame
	var sets: Dictionary = manifest(character_id).get("outfits", {})
	var fabric := _fabric(character_id, id)
	var tailored := sets.has(id)
	var cut := id if tailored or fabric.is_empty() else str(fabric[0])
	var relative := str(sets.get(cut, {}).get(sheet, ""))
	var result := frame.duplicate()
	if not relative.is_empty():
		var path := "res://Assets/Outfits/%s/%s" % [character_id, relative]
		var size := (frame.tex as Texture2D).get_size()
		var tex := _atlas(path, size)
		if tex == null:
			return frame
		result.tex = tex
		result.outfit_path = path
		if id in ["tank", "sleeveless"]:
			var mask := str(manifest(character_id).get("arms", {}).get(sheet, ""))
			if not mask.is_empty():
				var mask_path := "res://Assets/Outfits/%s/%s" % [character_id, mask]
				result.arm_mask = _atlas(mask_path, (size / 4.0).ceil())
		if not tailored:
			var white := str(sets.get("white", {}).get(sheet, ""))
			var reference := _atlas("res://Assets/Outfits/%s/%s" % [character_id, white], size) if white != "" else null
			if reference:
				result.cloth_mask = reference
				result.cloth_cut = tex
	if not tailored:
		if fabric.is_empty():
			return frame
		result.fabric = fabric
		result.cloth_socket = _socket(character_id, frame)
	result.outfit_id = id
	return result


## The shader runs on the same UVs as all body meshes, including twisted
## recovery poses and mirrored throws. Never tint the separate belt or weapon.
static func bind(material: ShaderMaterial, frame: Dictionary) -> void:
	var arm_mask := frame.get("arm_mask") as Texture2D
	var bare := arm_mask != null
	var tank: bool = bare and frame.get("outfit_id") == "tank"
	if not bare and str(frame.get("source_path", "")).begins_with("res://Characters/Noel/sprites/") and material.get_shader_parameter(&"custom_enabled") == true:
		# Noel has no hue contrast between palm and cuff. The green channel
		# follows his hands, including when the full uniform is equipped.
		var source := str(frame.get("source_path", ""))
		var mask := str(manifest("noel").get("arms", {}).get(source.get_file(), ""))
		if not mask.is_empty():
			arm_mask = _atlas("res://Assets/Outfits/noel/" + mask, ((frame.tex as Texture2D).get_size() / 4.0).ceil())
	var sheet := arm_mask.get_instance_id() if arm_mask else 0
	if material.get_meta(&"arm_sheet_id", 0) != sheet:
		material.set_shader_parameter(&"custom_arms", arm_mask)
		material.set_meta(&"arm_sheet_id", sheet)
	var cut := str(frame.get("outfit_id")) if bare else ""
	if material.get_meta(&"bare_cut", "") != cut:
		material.set_shader_parameter(&"custom_bare", bare)
		material.set_shader_parameter(&"custom_tank", tank)
		material.set_meta(&"bare_cut", cut)
	var fabric: Array = frame.get("fabric", [])
	var id := str(frame.get("outfit_id", "")) if not fabric.is_empty() else ""
	if material.get_meta(&"fabric_id", "-") != id:
		material.set_meta(&"fabric_id", id)
		material.set_shader_parameter(&"cloth_style", int(fabric[4]) if not fabric.is_empty() else 0)
		if fabric.is_empty():
			material.set_shader_parameter(&"cloth_mask", null)
			material.set_shader_parameter(&"cloth_cut", null)
		else:
			for i in 3:
				var dye: Color = fabric[i + 1] if fabric[i + 1] is Color else Color(str(fabric[i + 1]))
				material.set_shader_parameter([&"cloth_top", &"cloth_legs", &"cloth_edge"][i], Vector3(dye.r, dye.g, dye.b))
	if fabric.is_empty():
		return
	material.set_shader_parameter(&"cloth_paired", frame.has("cloth_mask"))
	material.set_shader_parameter(&"cloth_mask", frame.get("cloth_mask"))
	material.set_shader_parameter(&"cloth_cut", frame.get("cloth_cut"))
	var r: Rect2 = frame.rect
	var belt: Vector2 = frame.belt
	var a := float(frame.get("belt_rot", 0.0))
	var span := clampf((frame.pivot as Vector2).distance_to(belt), 100, 260)
	var axis := Vector2.from_angle(a) / span
	var head := Vector3.ZERO
	var socket: Array = frame.get("cloth_socket", [])
	if socket.size() >= 6:
		var spine := belt - Vector2(socket[4], socket[5])
		if spine.length() > 30:
			axis = spine.orthogonal().normalized() / clampf(spine.length() * 2.26, 100, 260)
		if socket.size() == 7:
			head = Vector3(r.position.x + float(socket[0]), r.position.y + float(socket[1]), absf(float(socket[3])))
	material.set_shader_parameter(&"cloth_origin", r.position + belt)
	material.set_shader_parameter(&"cloth_axis", axis)
	material.set_shader_parameter(&"cloth_head", head)
	material.set_shader_parameter(&"cloth_back", bool(frame.get("back", false)))


static func clear() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree and tree.root.has_meta(&"outfit_cache"):
		tree.root.remove_meta(&"outfit_cache")
