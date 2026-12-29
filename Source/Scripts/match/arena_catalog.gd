extends RefCounted
## The voting UI and rules can classify arenas without decoding any paintings.
## Content.arena_ids() remains the authority for installed arenas and their order.

const Bank = preload("res://Scripts/match/sprite_bank.gd")
const NEW := ["crimson", "bamboo", "monastery", "suspended", "lotus", "thunder",
	"seoul", "garage", "subway", "gym", "construction", "backstreet",
	"championship", "forgotten", "train", "celestial", "hall", "original"]
const ENVIRONMENTS := {
	"nature": ["forest", "falls", "bridge", "reeds", "blossoms", "tide", "mist", "bamboo", "lotus", "crimson"],
	"urban": ["rooftop", "harbor", "market", "skyline", "courtyard", "seoul", "construction", "backstreet", "train"],
	"indoor": ["dojo", "palace", "temple", "garage", "subway", "forgotten", "hall", "original"],
	"mountain": ["summit", "canyon", "glacier", "caldera", "monastery", "suspended", "thunder"],
	"stadium": ["gym", "championship"],
	"fantasy": ["observatory", "aurora", "citadel", "celestial"],
}


static func info(arena: Dictionary) -> Dictionary:
	var id := str(arena.get("id", ""))
	var biome := "other"
	for group: String in ENVIRONMENTS:
		if id in ENVIRONMENTS[group]:
			biome = group
			break
	var solids: Array = arena.get("solids", [])
	var beams: Array = arena.get("platforms", [])
	var left := INF
	var right := -INF
	for piece: Array in solids + beams:
		left = minf(left, piece[0])
		right = maxf(right, piece[0] + piece[2])
	var span := right - left
	var size := "small" if span < 1250 else ("large" if span >= 1500 else "medium")
	var complexity := "complex" if solids.size() > 1 or beams.size() > 3 else ("flat" if beams.is_empty() else "simple")
	# Tournament pool requires a continuous, centered floor and mirrored routes.
	var fair := solids.size() == 1 and span >= 1100 and span <= 1800 and beams.size() <= 3
	if fair:
		fair = 2 * int(solids[0][0]) + int(solids[0][2]) == 0
		for piece: Array in beams:
			var mirror := -int(piece[0]) - int(piece[2])
			var paired := false
			for other: Array in beams:
				if other[0] == mirror and other[1] == piece[1] and other[2] == piece[2]:
					paired = true
			fair = fair and paired
	return {"size": size, "environment": biome, "players": {"small": 2, "medium": 4, "large": 6}[size],
		"complexity": complexity, "competitive": fair, "new": id in NEW}


static func thumbnail(content: Node, id: String) -> Texture2D:
	var arena: Dictionary = content.call("arena", id)
	if arena.is_empty():
		return null
	var path := str(content.call("arena_dir", id)).path_join(str(arena.get("thumbnail", "thumbnail.webp")))
	var card := Bank.load_texture(path)
	if card != null:
		return card
	# The first four maps predate thumbnails. Their small composites are separate
	# assets so a page visit never keeps four full-size layers alive per card.
	return Bank.load_texture("res://Assets/ArenaPreviews/%s.webp" % id)


static func draw_preview(canvas: CanvasItem, texture: Texture2D, rect: Rect2, time: float) -> void:
	if texture == null or not rect.has_area():
		return
	var size := texture.get_size()
	var zoom := 1.04 + 0.035 * sin(time * 0.61)
	var crop := rect.size / (zoom * maxf(rect.size.x / size.x, rect.size.y / size.y))
	var center := Vector2(0.5 + 0.14 * sin(time * 0.43), 0.5 + 0.1 * sin(time * 0.35))
	canvas.draw_texture_rect_region(texture, rect, Rect2((size - crop) * center, crop))
