extends RefCounted
## Full-pose, offline-tailored atlases. The body shader, original belt and weapon
## sockets keep working because every replacement retains its source layout.
## Cache lifetime belongs to the SceneTree; no GPU objects outlive the game.

const Bank = preload("res://Scripts/match/sprite_bank.gd")
const IDS := ["classic", "tank", "hoodie", "sleeveless", "white", "red", "midnight", "dragon", "tee", "elite"]
const CACHE_LIMIT := 12


static func normalized_id(character_id: String, gear: Dictionary) -> String:
	var id := str(gear.get("outfit", ""))
	if id == "" or (id == "quarter_zip" and character_id != "kyle"):
		return "quarter_zip" if character_id == "kyle" else "classic"
	if id == "quarter_zip" and character_id == "kyle":
		return id
	return id if id in IDS else ("quarter_zip" if character_id == "kyle" else "classic")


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


static func apply(character_id: String, gear: Dictionary, frame: Dictionary) -> Dictionary:
	var id := normalized_id(character_id, gear)
	if id == "quarter_zip" or (id == "classic" and character_id != "kyle"):
		return frame
	var source := str(frame.get("source_path", ""))
	if source.is_empty():
		return frame
	var outfits: Dictionary = manifest(character_id).get("outfits", {})
	var sheets: Dictionary = outfits.get(id, {})
	var relative := str(sheets.get(source.get_file(), ""))
	if relative.is_empty():
		return frame
	var path := "res://Assets/Outfits/%s/%s" % [character_id, relative]
	var store := _store()
	var textures: Dictionary = store.textures
	var order: Array = store.order
	if not textures.has(path):
		var tex := Bank.load_texture(path)
		if tex == null or tex.get_size() != (frame.tex as Texture2D).get_size():
			return frame
		textures[path] = tex
	order.erase(path)
	order.append(path)
	while order.size() > CACHE_LIMIT:
		textures.erase(order.pop_front())
	var result := frame.duplicate()
	result["tex"] = textures[path]
	result["outfit_id"] = id
	result["outfit_path"] = path
	return result


static func clear() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree and tree.root.has_meta(&"outfit_cache"):
		tree.root.remove_meta(&"outfit_cache")
