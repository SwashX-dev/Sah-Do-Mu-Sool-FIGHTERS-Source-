extends RefCounted
## Local card projection. Only display fields cross into public view, never the save or raw achievement records.

const Achievements := preload("res://Scripts/meta/achievements.gd")
const Mastery := preload("res://Scripts/mastery/mastery.gd")
const Story := preload("res://Scripts/story/story_progress.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const LIMIT := 3

var shop := Shop.new()
var earned := {}
var total := 0


func refresh() -> void:
	earned.clear()
	var rows := Achievements.collection()
	total = rows.size()
	for row in rows:
		if row.unlocked:
			earned[row.id] = {"name": row.name, "rarity": row.rarity}


func _settings() -> Dictionary:
	var raw: Variant = Save.profile.get("showcase")
	return raw if raw is Dictionary else {}


func public_stats() -> bool:
	var visible: Variant = _settings().get("public_stats")
	return visible is bool and visible


func pins() -> Array[String]:
	var out: Array[String] = []
	var stored: Variant = _settings().get("pins")
	if stored is Array:
		for id: Variant in stored:
			if id is String and earned.has(id) and not out.has(id):
				out.append(id)
				if out.size() == LIMIT:
					break
	return out


func toggle_pin(id: String) -> bool:
	var list := pins()
	if not earned.has(id) or not Achievements.is_unlocked(id):
		return false
	if list.has(id):
		list.erase(id)
	elif list.size() < LIMIT:
		list.append(id)
	else:
		return false
	return _write("pins", list)


func toggle_stats() -> bool:
	return _write("public_stats", not public_stats())


func _write(key: String, value: Variant) -> bool:
	var before := Save.profile.duplicate(true)
	var settings := _settings().duplicate(true)
	settings[key] = value
	Save.profile["showcase"] = settings
	if Save.commit():
		return true
	Save.profile = before
	return false


func card(public_view: bool) -> Dictionary:
	var equipped := Save.equipped()
	var fighter := str(equipped.char)
	# Old saves can retain removed roster IDs. Use a real starter for display only.
	if Content.character(fighter).is_empty():
		equipped = {"char":"noel", "rarity":"standard"}
		fighter = "noel"
	var gear := shop.gear_for(fighter)
	var labels := {}
	for slot: String in ["outfit", "badge", "weapon", "skin", "frame", "banner", "title", "victory", "icon", "nameplate"]:
		var id := shop.effective_id(fighter, slot, gear)
		if not id.is_empty():
			labels[slot] = str(shop.item(slot, id).get("name", id.capitalize()))
	var result := {
		"name": Policy.safe_name(Save.username()) if public_view else Save.username(),
		"fighter": str(Content.character(fighter).get("name", fighter.capitalize())),
		"char": fighter, "rarity": str(equipped.rarity), "gear": gear, "labels": labels,
		"og": int(Save.profile.get("founders_claimed_at", 0)) > 0, "pins": [],
	}
	for id in pins():
		result.pins.append(earned[id].duplicate())
	if not public_view or public_stats():
		result["stats"] = _record(fighter)
	return result


func _record(fighter: String) -> Dictionary:
	var stats := Save.stats()
	var favorite := "Unranked"
	var most := 0
	# Use roster order to break ties. Never print an arbitrary historical save key.
	for id in Content.character_ids():
		var count := int(stats.chars.get(id, {}).get("matches", 0))
		if count > most:
			most = count
			favorite = str(Content.character(id).get("name", id.capitalize()))
	var trials: Array[String] = []
	if earned.has("solo"):
		trials.append("Solo")
	if earned.has("coop"):
		trials.append("Co-op")
	var mini: Variant = Save.profile.get("minigames")
	return {
		"wins": stats.total.wins, "matches": stats.total.matches, "favorite": favorite,
		"mastery": Mastery.level(fighter), "story": "%d / %d" % [Story.cleared(), Story.missions().size()],
		"trials": " + ".join(trials) if not trials.is_empty() else "Uncleared",
		"mini": maxi(0, int(mini.get("wins", 0))) if mini is Dictionary else 0,
		"achievements": "%d / %d" % [earned.size(), total],
	}
