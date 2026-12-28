extends RefCounted
## Campaign-only builds. Never mutate a cached loadout or accept story overrides over the wire.
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Loadout = preload("res://Scripts/sim/loadout.gd")
const CATALOG := "res://Data/Story/instructors.json"


static func instructor(id: String) -> Dictionary:
	var entries: Dictionary = Content.read_json(CATALOG)
	return entries.get(id, {})


static func resolve(id: String) -> String:
	return str(instructor(id).get("base", id))


static func prepare(player: Dictionary, data: Dictionary) -> void:
	if data.is_empty():
		return
	player["char"] = data.base
	player["name"] = data.name
	player["gear"] = data.gear.duplicate(true)
	player["story_build"] = data


static func compile_player(player: Dictionary) -> Dictionary:
	var data: Dictionary = player.story_build
	var body: Dictionary = Content.character(data.base).duplicate(true)
	var technique: Dictionary = Content.character(data.get("moveset", data.base))
	body.stats = data.stats
	body.name = data.name
	body.moves = technique.moves
	body.combo = technique.combo
	if data.has("ai"):
		body.ai = data.ai
	var result := Loadout.compile(body, Content.rarity("standard"), Content.damping, Content.curves,
		true, data.gear, true, Content.weapons, Content.shop)
	# The combat engine dispatches ultimate logic by id. FighterView uses the original body id.
	if data.has("moveset"):
		result.id = data.ultimate
	if data.get("rarity", "") == "grandmaster" and data.stats.power == 7:
		# Campaign boss only. Keep the roster's six-star limit and shared curves intact.
		result.stars.power = 7
		result.damage_pct = 130
		result.p[Loadout.P.DAMAGE_PCT] = 130
	return result
