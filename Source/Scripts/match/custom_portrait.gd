extends RefCounted
## Heads in the round plate, selection tile and cast cut-in all use the same
## ink and garments. The small texture cache is local to the current tree.
const Look = preload("res://Scripts/story/custom_look.gd")
const Art = preload("res://Scripts/match/custom_wardrobe.gd")
const Hair = preload("res://Scripts/match/custom_hair.gd")


static func key(look: Dictionary, gear: Dictionary) -> String:
	return "%s|%s|%s|%s|%s" % [Look.pack(look), gear.get("outfit",""), gear.get("hair",""),
		gear.get("accessory",""), gear.get("badge","")]


static func texture(custom: Dictionary) -> Texture2D:
	var look: Variant = custom.get("look")
	if not Look.is_original(look) or not Look.valid(look):
		return null
	var gear: Dictionary = custom.gear if custom.get("gear") is Dictionary else {}
	var id := key(look, gear)
	var root := (Engine.get_main_loop() as SceneTree).root
	if not root.has_meta(&"original_portraits"):
		root.set_meta(&"original_portraits",{})
	var cache: Dictionary = root.get_meta(&"original_portraits")
	if not cache.has(id):
		var art := Art.new(look, gear)
		cache[id] = Art.texture_of(document(art))
		if cache.size() > 24:
			cache.erase(cache.keys()[0])
	return cache[id]


static func document(art: Art) -> String:
	var f := art.face_scale()
	var h := "translate(80 91) scale(%s %s)" % [f.x,f.y]
	var s := Art.group(Hair.back(art),h)
	var bulk := 1.0+(Look.width_pct(art.l)-100)*0.007
	var body := Art.group(art.upper("left"),"translate(60 -153) rotate(-19)")
	body += art.jacket()
	body += Art.group(art.upper("right"),"translate(-64 -155) rotate(19)")
	s += Art.group(body,"translate(64 346) rotate(3) scale(%s 1)" % bulk)
	s += Art.group(art.head(),h)
	if art.l.hair == "afro":
		s = Art.group(s,"translate(14 22) scale(0.83)")
	return Art.svg(336,336,Art.group(s,"scale(2)"))
