extends RefCounted
## Palette and ink primitives for the Custom Base drawings. Paths are authored
## at four pixels per combat unit. No profile strings are used as SVG markup.
const Look = preload("res://Scripts/story/custom_look.gd")
const Outfit = preload("res://Scripts/match/outfit.gd")
const Gear = preload("res://Scripts/match/legacy_gear.gd")

var l: Dictionary
var shade := {"i":"#15111d", "w":"#fff8e8", "red":"#bd2539", "blue":"#174285", "none":"none"}
var motif := 0
var badge := ""
var earrings := ""


func _init(look: Dictionary, gear: Dictionary) -> void:
	l = Look.normalized(look)
	var id := Outfit.normalized_id(Look.RIG, gear)
	var cloth := Outfit._fabric(Look.RIG, id)
	if gear.get("outfit","") == "classic":
		cloth = ["classic","262633","20202b","707283",0]
	if not cloth.is_empty():
		l.primary = "#" + str(cloth[1]).trim_prefix("#")
		l.pants = "#" + str(cloth[2]).trim_prefix("#")
		l.trim = "#" + str(cloth[3]).trim_prefix("#")
		l.secondary = l.pants
		motif = int(cloth[4])
		l.uniform = {"hoodie":"hoodie", "tee":"training_shirt", "elite":"athletic_jacket"}.get(cloth[0], "traditional")
		if id in ["sweatshirt", "long_sleeve"]:
			l.uniform = "sweatshirt"
	elif id in ["sleeveless", "tank"]:
		l.uniform = "sleeveless" if id == "sleeveless" else "tank_top"
	badge = str(gear.get("badge", ""))
	if badge not in Gear.BADGES:
		badge = ""
	l.hair = {"swept":"side_swept","spiked":"spiked","waves":"long_wavy",
		"topknot":"bun","cropped":"crew_cut","braid":"braided"}.get(gear.get("hair",""),l.hair)
	match gear.get("accessory", ""):
		"stud", "earrings": earrings = gear.accessory
		"war_paint", "cheek_tape": l.detail = gear.accessory
		"headband": l.headband = "tied"
		"glasses": l.glasses = "square"
	var labels := {"s":"skin_tone", "h":"hair_color", "u":"hair_secondary", "e":"eye_color",
		"b":"brow_color", "p":"primary", "a":"secondary", "t":"trim", "n":"pants", "f":"shoes", "k":"belt"}
	for key: String in labels:
		var color := Look.color(l, labels[key])
		dye(key, color)
	var skin := Look.color(l,"skin_tone")
	dye("r", skin.lerp(Color("a02c38"),0.45))
	dye("z", Look.color(l, "hair_color").lerp(Look.color(l,"hair_secondary"),0.28))
	dye("v", skin.lerp(Look.color(l,"hair_color"),0.5))


func dye(key: String, c: Color) -> void:
	var dark := Color("150e21") if key != "s" else Color("571c25")
	shade[key] = "#" + c.to_html(false)
	shade[key+"1"] = "#" + c.lerp(dark,0.30).darkened(0.08).to_html(false)
	shade[key+"2"] = "#" + c.lerp(dark,0.54).darkened(0.27).to_html(false)
	shade[key+"3"] = "#" + c.lerp(Color("fff6de"),0.24).to_html(false)
	shade[key+"4"] = "#" + c.lerp(Color("fffbec"),0.55).to_html(false)


func p(fill: String, d: String, weight := 0.0, line := "i") -> String:
	var stroke := ' stroke="%s" stroke-width="%s"' % [shade[line],weight] if weight > 0.0 else ""
	return '<path fill="%s"%s d="%s"/>' % [shade[fill], stroke, d]


func dot(fill: String, x: float, y: float, r: float, weight := 0.0, line := "i") -> String:
	return '<circle cx="%s" cy="%s" r="%s" fill="%s" stroke="%s" stroke-width="%s"/>' % [x,y,r,shade[fill],shade[line],weight]


static func group(body: String, trans: String) -> String:
	return '<g transform="%s">%s</g>' % [trans,body]


static func svg(w: int, h: int, content: String) -> String:
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" stroke-linecap="round" stroke-linejoin="round">%s</svg>' % [w,h,content]


static func image_of(document: String) -> Image:
	var result := Image.new()
	if result.load_svg_from_string(document) != OK:
		return null
	return result


static func texture_of(document: String) -> Texture2D:
	var result := image_of(document)
	if result == null:
		return null
	result.fix_alpha_edges()
	result.generate_mipmaps()
	return ImageTexture.create_from_image(result)
