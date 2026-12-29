extends RefCounted
## Drafts never share dictionaries with the profile. Only a complete build can
## become the protagonist, and selecting one does not touch story receipts.

const Loadout = preload("res://Scripts/sim/loadout.gd")
const Profile = preload("res://Scripts/meta/save.gd")
const Exclusive = preload("res://Scripts/meta/exclusive.gd")
const Look = preload("res://Scripts/story/custom_look.gd")
const SLOT_COUNT := 5
const BUDGET := 44 # Jonathan 45, Kaden 43
const STATS := Loadout.STATS
const PRESETS := {
	"Balanced Fighter":     [4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4],
	"Speed Specialist":     [6, 3, 4, 5, 3, 3, 5, 4, 3, 5, 3],
	"Aerial Specialist":    [4, 3, 6, 5, 3, 3, 4, 5, 3, 4, 4],
	"Heavy Hitter":         [3, 6, 3, 3, 5, 4, 3, 3, 5, 4, 5],
	"Defensive Specialist": [3, 3, 3, 4, 5, 6, 3, 5, 3, 5, 4],
	"Agile Counterfighter": [4, 3, 4, 6, 3, 4, 5, 4, 3, 4, 4],
}


static func preset(title: String) -> Dictionary:
	var values: Array = PRESETS.get(title, PRESETS["Balanced Fighter"])
	var stats := {}
	for i in STATS.size():
		stats[STATS[i]] = values[i]
	return stats


static func remaining(stats: Dictionary) -> int:
	var left := BUDGET
	for key in STATS:
		left -= int(stats.get(key, 0))
	return left


static func valid_stats(stats: Variant, complete := true) -> bool:
	if not stats is Dictionary or stats.size() != STATS.size():
		return false
	var sixes := 0
	for key in STATS:
		var n: Variant = stats.get(key)
		if not (n is int or n is float) or not is_finite(float(n)):
			return false
		if n < 1 or n > 6 or n != int(n):
			return false
		sixes += int(n == 6)
	var left := remaining(stats)
	return sixes <= 1 and (left == 0 if complete else left >= 0)


static func _node(id: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(id) if tree != null else null


static func _state() -> Dictionary:
	var save := _node("Save")
	var state: Variant = save.profile.get("custom_fighters") if save != null else null
	return state if state is Dictionary else {}


static func active_slot() -> int:
	var index: Variant = _state().get("active", 0)
	if (index is int or index is float) and index >= 0 and index < SLOT_COUNT and index == int(index):
		return int(index)
	return 0


static func active() -> Dictionary:
	return slot(active_slot())


static func slot(index: int) -> Dictionary:
	if index < 0 or index >= SLOT_COUNT:
		return {}
	var slots: Variant = _state().get("slots")
	if not slots is Array or index >= slots.size() or not slots[index] is Dictionary:
		return {}
	return local_build(slots[index], _node("Save").profile)


## Local gear must be earned on this profile. Ignore stale rewards on a copy
## when loading so an otherwise usable fighter stays playable. Reject a new
## draft containing a locked reward before writing anything to the slot.
static func local_build(data: Variant, profile: Dictionary, reject_locked := false) -> Dictionary:
	var fighter := validated(data)
	if fighter.is_empty():
		return {}
	var owned: Variant = profile.get("owned_items")
	var original := Look.is_original(fighter.look)
	var content := _node("Content")
	for category: String in fighter.gear.keys():
		var key := category + ":" + str(fighter.gear[category])
		# Keep the pre-2.2 contract for legacy slots. Some were created before
		# ownership records existed. Exclusive rewards always require a grant.
		if not original and not Exclusive.is_exclusive(key):
			continue
		if owned is Dictionary and owned.get(key) is bool and owned[key]:
			continue
		if original and _included(fighter, category, content):
			continue
		if reject_locked:
			return {}
		fighter.gear.erase(category)
	return fighter


static func _included(fighter: Dictionary, category: String, content: Node) -> bool:
	var owner: String = fighter.moveset if category == "weapon" else fighter.base
	for row: Dictionary in content.shop.get("items", []):
		if category == row.category and fighter.gear[category] == row.id:
			return Loadout.included_item(row, owner, content.weapons.get("defaults", {}))
	return false


## Codec only. Keep the host's full build validation (including stats and
## catalogue IDs) separate from the protocol's bounded JSON shape checks.
static func to_wire(build: Dictionary) -> Dictionary:
	if not Look.is_original(build.get("look")):
		return build
	var encoded := Look.pack(build.look)
	return {} if encoded.is_empty() else build.merged({"look": encoded}, true)


static func from_wire(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	if not raw.get("look") is String:
		return raw
	var decoded := Look.unpack(raw.look)
	return {} if decoded.is_empty() else raw.merged({"look": decoded}, true)


## Previews and remote players are validated against content independently
## of the local player's collection.
static func validated(data: Variant) -> Dictionary:
	if not data is Dictionary or not valid_stats(data.get("stats")):
		return {}
	if not data.get("name") is String or data.name.length() > 128 or not data.get("gear") is Dictionary:
		return {}
	if not Look.valid(data.get("look", {})):
		return {}
	var clean := Profile.clean_username(data.name)
	var content := _node("Content")
	if clean.is_empty() or content == null:
		return {}
	var out := {"name": clean, "stats": {}}
	for key: String in ["base", "moveset", "ultimate"]:
		if not data.get(key) is String or data[key].length() > 64 or content.character(data[key]).is_empty():
			return {}
		out[key] = data[key]
	var original := Look.is_original(data.get("look"))
	if original and out.base != Look.RIG:
		return {}
	var cm: Variant = data.get("height_cm", content.character(out.base).get("height_cm", 170))
	if not Look.valid_size(cm):
		return {}
	out["height_cm"] = int(cm)
	out["look"] = Look.normalized(data.get("look", {}))
	# Width is derived locally, even if an untrusted peer sends another value.
	out["width_pct"] = Look.width_pct(out.look)
	for key in STATS:
		out.stats[key] = int(data.stats[key])
	# Keep canonical catalogue IDs only. Unknown categories, bonuses, arbitrary
	# paths and item IDs from the wrong category cannot reach the compiler.
	var gear := Loadout.normalize_gear(out.base, data.gear, content.shop)
	out["gear"] = {}
	for item: Dictionary in content.shop.get("items", []):
		var category: String = item.category
		if gear.get(category) == item.id:
			# Borrowing a rig never confers its owner's personal equipment.
			if original and not item.get("eligible", []).is_empty():
				continue
			out.gear[category] = item.id
			if not original and category in ["hair", "accessory"]:
				out.look.erase(category)
	return out


static func save_slot(index: int, data: Dictionary) -> bool:
	return save_slots({index: data}, index)


## One transaction for Save and Exit, even when several slots changed.
## No draft or partial write becomes visible before all edits are valid.
static func save_slots(edits: Dictionary, active_index: int) -> bool:
	var save := _node("Save")
	if save == null or active_index < 0 or active_index >= SLOT_COUNT or edits.size() > SLOT_COUNT:
		return false
	var state := _state().duplicate(true)
	var slots: Array = state.slots if state.get("slots") is Array else []
	slots.resize(SLOT_COUNT)
	for index: Variant in edits:
		if not index is int or index < 0 or index >= SLOT_COUNT:
			return false
		var fighter := local_build(edits[index], save.profile, true)
		if fighter.is_empty():
			return false
		slots[index] = fighter
	if not edits.has(active_index) and local_build(slots[active_index], save.profile).is_empty():
		return false
	state["slots"] = slots
	state["active"] = active_index
	var before: Dictionary = save.profile.duplicate(true)
	save.profile["custom_fighters"] = state
	if save.commit():
		return true
	save.profile = before
	return false
