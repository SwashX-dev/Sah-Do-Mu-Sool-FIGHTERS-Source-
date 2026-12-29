extends RefCounted
## Weapon-only material replacement. Outfit.apply runs first; source atlas
## coordinates and alpha stay identical. Masks are baked, never inferred from
## costume colours at runtime, so skin/gi/lettering cannot be recoloured.

const MASKS := "res://Assets/Gear/weapon_masks.json"
const MAX_ATLASES := 12
const PALETTES := {
	"obsidian": ["131722", "30384d", "909aaf", "b7b2ce", "17151f"],
	"gold": ["67451c", "d6a642", "fff0b2", "a84528", "413224"],
	"crimson": ["491825", "ad2939", "f38676", "e7bb72", "281c29"],
	"marble": ["717d92", "dce0df", "ffffff", "b3a17b", "3b4653"],
	"emerald": ["10372f", "2a9274", "abedbd", "e5c77f", "20372e"],
	"blue": ["111d3e", "304e8e", "a9c9f1", "9ebac9", "20263e"],
	"blossom": ["723e59", "dd9cad", "fff0e8", "f6d4a8", "573446"],
	"hardwood": ["43251c", "956038", "e2b47a", "cc995a", "302521"],
	"crimson_steel": ["430c29", "c32243", "fff3d4", "f8c573", "280f22"],
	"midnight_obsidian": ["06081a", "1f244b", "9db5ff", "aa89ff", "101124"],
	"polished_silver": ["34455a", "a1bfd1", "ffffff", "e0f7ff", "263047"],
	"imperial_gold": ["753516", "eead23", "fffcd8", "bc311f", "47231f"],
	"emerald_jade": ["083331", "14af82", "deffcd", "fcd382", "113a35"],
	"royal_sapphire": ["0c1640", "204cc4", "acf1ff", "f6d699", "1a1d37"],
	"white_blossom": ["995970", "fff3e4", "ffffff", "e15578", "663245"],
	"darkwood": ["2b1519", "673e2d", "e2a15d", "c99358", "200e12"],
	"black_gold": ["080712", "242227", "ffd667", "ffb634", "11141b"],
	"celestial_glass": ["334b97", "59cedf", "f8ffff", "c7a6ff", "252647"],
	"dragon_embroidery": ["2c122b", "97303c", "ffdf75", "ffad23", "17393d"],
	"antique_bronze": ["343027", "b1703e", "ffdb91", "56a18b", "482c23"],
	"og": ["512716", "f1a432", "fff6ac", "171326", "24152c"],
	"engraved": ["132333", "638399", "ebf8fa", "ffd387", "162c3b"],
	"crimson_lightning": ["2d092a", "be0d39", "ffd1de", "ff5967", "260d21"],
	"bamboo_forest": ["0b3327", "629836", "e1ff9e", "f6cf6b", "26351c"],
	"crimson_survivor": ["4f0c27", "e0133e", "ffceb7", "ffbf53", "270e21"],
}


static func _palette_colors(skin: String) -> Array:
	if skin.begins_with("mastery_"):
		return preload("res://Scripts/mastery/mastery_catalog.gd").skin_palette(skin)
	return PALETTES.get(skin, [])


static func valid_skin(value: Variant) -> String:
	return str(value) if value is String and _palette_colors(value).size() == 5 else ""


static func palette(skin: String) -> Dictionary:
	var c := _palette_colors(skin)
	if c.size() != 5:
		return {}
	return {"shadow": Color(c[0]), "base": Color(c[1]), "light": Color(c[2]),
		"accent": Color(c[3]), "grip": Color(c[4])}


static func surface(skin: String, value: float, point: Vector2, colors: Dictionary = {}) -> Color:
	var p := colors if not colors.is_empty() else palette(skin)
	if p.is_empty():
		return Color(value, value, value)
	var v := clampf(value, 0.0, 1.0)
	var col: Color = (p.shadow as Color).lerp(p.base, smoothstep(0.04, 0.58, v))
	col = col.lerp(p.light, smoothstep(0.56, 1.0, v))
	var grain := sin(point.x * 0.19 + sin(point.y * 0.10) * 2.4)
	match skin:
		"hardwood", "darkwood": col = col.darkened(0.15 * smoothstep(0.62, 0.98, grain))
		"marble":
			var vein := sin(point.x * 0.083 + point.y * 0.17 + sin(point.y * 0.041) * 4.0)
			col = col.lerp(p.shadow, smoothstep(0.95, 0.998, vein) * 0.42)
		"obsidian", "midnight_obsidian":
			col = col.lerp(p.light, smoothstep(0.984, 0.999, sin(point.x * 0.11 - point.y * 0.13)) * 0.32)
		"blossom", "white_blossom":
			var cell := Vector2(fposmod(point.x + point.y * 0.16, 43.0) - 21.5, fposmod(point.y, 37.0) - 18.5)
			var petal := 3.8 + 1.5 * cos(cell.angle() * 5.0)
			col = col.lerp(p.accent if skin == "white_blossom" else p.light, (1.0 - smoothstep(petal - 0.8, petal + 0.8, cell.length())) * 0.78)
		"emerald", "emerald_jade": col = col.lightened(smoothstep(0.93, 1.0, grain) * 0.08)
		"dragon_embroidery", "black_gold":
			var braid := sin(point.x * 0.24 + point.y * 0.15) + sin(point.y * 0.39)
			col = col.lerp(p.accent, smoothstep(1.36, 1.66, braid) * 0.85)
		"celestial_glass", "polished_silver", "imperial_gold", "crimson_steel", "royal_sapphire":
			col = col.lerp(p.light, smoothstep(0.92, 1.0, sin(point.x * 0.14 + point.y * 0.08)) * 0.48)
		"antique_bronze":
			col = col.lerp(p.accent, smoothstep(0.53, 0.9, grain) * (1.0 - v))
		"og":
			# Two black enamel inlays separated by a bevel of pale gold.
			var band := absf(fposmod(point.x + point.y * 0.63, 32.0) - 16.0)
			col = col.lerp(p.accent, (1.0 - smoothstep(0.78, 1.55, absf(band - 2.5))) * 0.94)
			col = col.lerp(p.light, (1.0 - smoothstep(0.5, 1.4, band)) * 0.78)
		"engraved":
			# Interlocking chiselled lozenges, with a gold lip on one face.
			var cut := absf(fposmod(point.x, 21.0) - 10.5) + absf(fposmod(point.y, 12.0) - 6.0) * 1.75
			col = col.lerp(p.shadow, (1.0 - smoothstep(0.4, 2.2, absf(cut - 9.0))) * 0.9)
			col = col.lerp(p.accent, (1.0 - smoothstep(0.5, 1.7, absf(cut - 11.5))) * 0.94)
		"bamboo_forest":
			var joint := absf(fposmod(point.x + 0.38 * point.y, 27.0) - 13.5)
			col = col.darkened(0.17 * absf(grain))
			col = col.lerp(p.shadow, 1.0 - smoothstep(2.1, 3.5, joint))
			col = col.lerp(p.accent, 1.0 - smoothstep(0.7, 1.8, joint))
		"crimson_survivor":
			col = col.darkened(0.11 * (0.5 + grain * 0.5))
			var slash := absf(fposmod(point.x + point.y, 21.0) - 10.5)
			var cross := absf(fposmod(point.x - point.y, 21.0) - 10.5)
			col = col.lerp(p.accent, 1.0 - smoothstep(0.4, 2.2, minf(slash, cross)))
			col = col.lerp(p.light, 1.0 - smoothstep(1.5, 3.7, slash + cross))
		"crimson_lightning":
			var arc := point.y + point.x * 0.23 + absf(fposmod(point.x, 22.0) - 11.0) * 0.73
			var fork := absf(fposmod(arc - point.x * 0.6, 29.0) - 14.5)
			var bolt := minf(fork * 1.75, absf(fposmod(arc, 13.0) - 6.5))
			col = col.lerp(p.accent, 1.0 - smoothstep(0.8, 3.7, bolt))
			col = col.lerp(p.light, 1.0 - smoothstep(0.28, 1.25, bolt))
	return col


static func _store() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return {}
	if not tree.root.has_meta(&"weapon_skin_cache"):
		tree.root.set_meta(&"weapon_skin_cache", {"textures": {}, "masks": {}})
	return tree.root.get_meta(&"weapon_skin_cache")


static func apply_skin(_character_id: String, gear: Dictionary, frame: Dictionary) -> Dictionary:
	var skin := valid_skin(gear.get("skin", ""))
	if skin.is_empty() or frame.is_empty() or not frame.get("tex") is Texture2D:
		return frame
	var tex: Texture2D = frame.tex
	var source := str(frame.get("source_path", tex.resource_path))
	if source.is_empty():
		return frame
	var cache := _store()
	if cache.is_empty():
		return frame
	if not cache.has("loaded"):
		cache.loaded = true
		if FileAccess.file_exists(MASKS):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MASKS))
			if data is Dictionary:
				cache.masks = data.get("atlases", {})
	var masks: Dictionary = cache.masks
	if not masks.has(source):
		return frame
	var mask: Dictionary = masks[source]
	if tex.get_width() != int(mask.get("width", 0)) or tex.get_height() != int(mask.get("height", 0)):
		return frame
	var key := "%s:%s:%s" % [tex.get_instance_id(), source, skin]
	var textures: Dictionary = cache.textures
	if not textures.has(key):
		var image := tex.get_image()
		if image == null or image.is_empty():
			return frame
		if image.is_compressed() and image.decompress() != OK:
			return frame
		image.clear_mipmaps()
		image.convert(Image.FORMAT_RGBA8)
		var colors := palette(skin)
		for run: Array in mask.get("runs", []):
			var y := int(run[0])
			var x0 := int(run[1])
			var x1 := mini(x0 + int(run[2]), image.get_width())
			if y < 0 or y >= image.get_height() or x0 < 0:
				continue
			for x in range(x0, x1):
				var original := image.get_pixel(x, y)
				if original.a <= 0.0:
					continue
				var value := original.r * 0.26 + original.g * 0.62 + original.b * 0.12
				var replacement := surface(skin, value, Vector2(x, y), colors)
				replacement.a = original.a
				image.set_pixel(x, y, replacement)
		image.generate_mipmaps()
		if textures.size() >= MAX_ATLASES:
			textures.erase(textures.keys()[0])
		textures[key] = ImageTexture.create_from_image(image)
	var result := frame.duplicate()
	result.tex = textures[key]
	result.weapon_skin = skin
	return result


static func clear() -> void:
	var cache := _store()
	if not cache.is_empty():
		(cache.textures as Dictionary).clear()
