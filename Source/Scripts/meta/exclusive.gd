extends RefCounted
## Permanent cosmetic rewards. Only trusted claim handlers call grant after they
## validate eligibility. They own the surrounding save transaction and rollback.

# Explicit grants are independent of price. A zero-price default, a mastery item
# or a new shop entry must never become a reward through its catalog metadata.
const GROUPS := {
	"solo": ["title:george_slayer", "outfit:grandmaster_slayer", "frame:crimson", "icon:broken_cane",
		"victory:grandmaster_slayer", "badge:grandmaster"],
	"coop": ["title:brothers_in_arms", "outfit:twin_crimson", "victory:brothers_in_arms",
		"badge:brothers_in_arms"],
	"og": ["badge:og", "outfit:og", "title:og", "frame:og", "skin:og", "victory:og", "banner:original_player",
		"knockout:og", "nameplate:og"],
	"skybreaker": ["outfit:skybreaker"],
	"holy_vanguard": ["outfit:holy_vanguard"],
	"rosary_guardian": ["outfit:rosary_guardian"],
	"reality_fracture": ["outfit:reality_fracture"],
	"unstoppable_force": ["outfit:unstoppable_force"],
	"last_second": ["frame:heartbeat"],
	"perfect_discipline": ["outfit:perfect_discipline"],
	"the_untouchable": ["outfit:untouchable"],
	"master_of_arms": ["skin:engraved"],
	"the_original_rival": ["banner:rivalry", "outfit:rivalry"],
	"high_honor": ["outfit:high_honor"],
	"the_completionist": ["outfit:completionist"],
	"centurion": ["outfit:centurion"],
	"veteran": ["outfit:veteran"],
	"legend_of_the_dojo": ["outfit:legend", "title:legend", "frame:legend", "victory:legend"],
	"chapter_7": ["outfit:selection_team", "title:representing_dojo"],
	"chapter_8": ["outfit:mountain_retreat", "skin:bamboo_forest"],
	"chapter_9": ["outfit:rival_school", "title:mutual_respect"],
	"chapter_10": ["outfit:regional_champion", "banner:championship"],
	"chapter_11": ["outfit:three_rivals", "victory:rivalry_resolved"],
	"chapter_12": ["outfit:legacy_ceremonial", "title:beyond_dojo", "frame:golden_legacy", "victory:passing_torch"],
	"perfect_campaign": ["outfit:prestige"],
	"wave_10": ["title:endurance"],
	"wave_25": ["outfit:bronze_survivor"],
	"wave_50": ["outfit:silver_survivor"],
	"wave_75": ["outfit:golden_survivor"],
	"wave_100": ["outfit:endless_master"],
	"wave_150": ["skin:crimson_survivor"],
	"wave_200": ["frame:infinite_dojo"],
	"wave_250": ["title:unbroken"],
	"wave_300": ["outfit:eternal_tide"],
	"developer": ["outfit:blackout", "outfit:imperial_crimson", "outfit:white_phantom", "outfit:golden_dragon",
		"outfit:midnight_sovereign", "outfit:emerald_specter", "skin:crimson_lightning", "frame:developers_choice",
		"badge:founder_approved", "victory:obsidian"],
}

static var _group_by_item := _index()


static func _index() -> Dictionary:
	var groups := {}
	for group: String in GROUPS:
		for key: String in GROUPS[group]:
			groups[key] = group
	return groups


static func items_for(group: String) -> Array[String]:
	var result: Array[String] = []
	result.assign(GROUPS.get(group, []))
	return result


static func is_exclusive(key: String) -> bool:
	return _group_by_item.has(key)


static func source(key: String) -> String:
	match _group_by_item.get(key, ""):
		"og": return "event"
		"developer": return "developer"
		"": return ""
		_: return "achievement"


static func valid_row(key: String, row: Dictionary) -> bool:
	return is_exclusive(key) and row.get("reward") == _group_by_item[key] and row.get("exclusive") == source(key) \
		and row.get("unlock") is String and not row.unlock.is_empty() and row.get("price") == 0 \
		and row.get("stat", "") == "" and row.get("percent", 0) == 0 and not row.has("mastery") \
		and not row.has("eligible") and not row.has("default_for")


static func _save() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(^"Save") if tree != null else null


static func owns(key: String) -> bool:
	var save := _save()
	if save == null or not is_exclusive(key):
		return false
	var owned: Variant = save.profile.get("owned_items")
	return owned is Dictionary and owned.get(key) is bool and owned[key]


## Stage the complete list or nothing. Replay never refreshes acquisition dates.
static func grant(items: Array) -> bool:
	if items.is_empty():
		return false
	for key: Variant in items:
		if not key is String or not is_exclusive(key):
			return false
	var save := _save()
	if save == null or save.get_meta(&"shop_busy", false):
		return false
	var profile: Dictionary = save.profile
	if not profile.get("owned_items", {}) is Dictionary or not profile.get("item_acquired", {}) is Dictionary:
		return false
	var owned: Dictionary = profile.get("owned_items", {})
	var acquired: Dictionary = profile.get("item_acquired", {})
	# Only used to sort the collection. Event timing belongs to the claim handler.
	var now := int(Time.get_unix_time_from_system())
	for key: String in items:
		if owned.get(key) is bool and owned[key]:
			continue
		owned[key] = true
		if not acquired.has(key):
			acquired[key] = now
	profile["owned_items"] = owned
	profile["item_acquired"] = acquired
	return true
