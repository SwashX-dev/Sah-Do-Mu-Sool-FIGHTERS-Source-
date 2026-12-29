extends SceneTree
## Claim handlers own eligibility and commit. Exercise their shared staging API
## against a throwaway Save, including the local custom and roster equip paths.

const Files := preload("res://Scripts/meta/user_files.gd")
const Harness := preload("res://Tests/meta/harness.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const GROUP_SIZES := {
	"solo": 6, "coop": 4, "og": 9, "skybreaker": 1, "holy_vanguard": 1, "rosary_guardian": 1,
	"reality_fracture": 1, "unstoppable_force": 1, "last_second": 1, "perfect_discipline": 1,
	"the_untouchable": 1, "master_of_arms": 1, "the_original_rival": 2, "high_honor": 1,
	"the_completionist": 1, "centurion": 1, "veteran": 1, "legend_of_the_dojo": 4, "developer": 10,
	"chapter_7": 2,
	"chapter_8": 2,
	"chapter_9": 2,
	"chapter_10": 2,
	"chapter_11": 2,
	"chapter_12": 4,
	"perfect_campaign": 1,
	"wave_10": 1,
	"wave_25": 1,
	"wave_50": 1,
	"wave_75": 1,
	"wave_100": 1,
	"wave_150": 1,
	"wave_200": 1,
	"wave_250": 1,
	"wave_300": 1,
}
var t := Harness.new()
var shop: Shop
var save: Node
var all_items: Array[String] = []


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	save = root.get_node("Save")
	shop = Shop.new()
	t.check(shop.errors.is_empty(), "valid catalog " + str(shop.errors))
	if not shop.errors.is_empty():
		t.finish(self)
		return
	save.profile.coins = 100_000
	save.profile.tokens = {"char_gold": 2}
	save.grant("kyle", "rare")
	save.profile.owned_items["icon:mastery_kyle"] = true
	save.profile.item_acquired["icon:mastery_kyle"] = 123
	save.profile["extension"] = {"data": [1, 2, 3]}
	t.check(shop.purchase("outfit", "dragon").ok and shop.purchase("accessory", "glasses").ok and save.owns("kyle", "rare")
		and int(save.profile.item_acquired.get("outfit:dragon", 0)) > 0, "ordinary purchases record acquisition")
	t.check(not shop.owns("outfit", "golden_dragon", "kyle"), "ordinary Golden Dragon stays separate")
	_check_catalog()
	_check_locked()
	_check_staging()
	_check_badge()
	_check_collection()
	Files.cleanup()
	t.finish(self)


func _check_catalog() -> void:
	var before: Dictionary = save.profile.duplicate(true)
	for group: String in GROUP_SIZES:
		var items := Exclusive.items_for(group)
		var expected := "achievement"
		if group == "og":
			expected = "event"
		elif group == "developer":
			expected = "developer"
		var valid: bool = items.size() == GROUP_SIZES[group]
		for key: String in items:
			var parts := key.split(":")
			var row := shop.item(parts[0], parts[1])
			valid = valid and not all_items.has(key) and Exclusive.valid_row(key, row) and row.reward == group \
				and row.exclusive == expected and Exclusive.source(key) == expected and row.price == 0 \
				and not shop.owns(parts[0], parts[1], "noel") and not Exclusive.owns(key) \
				and shop.purchase(parts[0], parts[1], shop.new_transaction_id(), "noel").get("error") == "exclusive" \
				and not shop.equip("noel", parts[0], parts[1]).ok \
				and shop.preview_gear("noel", parts[0], parts[1]).get(parts[0]) == parts[1]
			all_items.append(key)
		items.clear()
		t.check(valid and Exclusive.items_for(group).size() == GROUP_SIZES[group], group + " is preview-only before claiming")
	t.check(all_items.size() == 72 and before == save.profile, "no preview, equip or sale granted anything")
	var invalid := shop.item("badge", "og")
	invalid.default_for = "except_kyle"
	t.check(not Exclusive.valid_row("badge:og", invalid), "a reward cannot be a default")
	invalid.erase("default_for")
	invalid.price = 100
	t.check(not Exclusive.valid_row("badge:og", invalid), "a reward cannot be priced")
	t.check(Exclusive.items_for("missing").is_empty() and Exclusive.source("outfit:dragon").is_empty(), "no fallback to another grant")


func _check_locked() -> void:
	var draft := {"base": "kyle", "moveset": "noel", "ultimate": "isaiah", "name": "Rae",
		"stats": Custom.preset("Balanced Fighter"), "gear": {"outfit": "quarter_zip", "accessory": "glasses"}}
	t.check(Custom.save_slot(0, draft), "existing custom build saved")
	draft.gear.badge = "og"
	draft.gear.nameplate = "og"
	var before: Dictionary = save.profile.duplicate(true)
	t.check(not Custom.save_slot(1, draft) and not shop.equip_custom(0, "badge", "og").ok
		and before == save.profile, "locked gear cannot enter custom slots")
	t.check(Custom.validated(draft).gear == draft.gear, "valid remote cosmetics are independent of local ownership")
	save.profile.gear.kyle = draft.gear.duplicate()
	save.profile.loadouts.kyle = [draft.gear.duplicate()]
	save.profile.custom_fighters.slots[1] = draft.duplicate(true)
	save.profile.shop_transactions["shop:1"] = {"item": "badge:og", "price": 0}
	var tampered: Dictionary = save.profile.duplicate(true)
	var expected := {"outfit": "quarter_zip", "accessory": "glasses"}
	t.check(shop.gear_for("kyle") == expected and save.gear_for("kyle") == expected and Custom.slot(1).gear == expected
		and not shop.apply_loadout("kyle", 0).ok and not shop.purchase("badge", "og", "shop:1").ok
		and save.profile == tampered, "stale gear, a preset and a forged receipt confer no ownership")
	save.profile = before


func _check_staging() -> void:
	var before: Dictionary = save.profile.duplicate(true)
	var blocked := not Exclusive.grant([])
	for bad: Variant in [null, 1, {}, true, "", "badge:OG", "badge:og ", "badge:og:og", "token:char_gold",
			"weapon:batons", "outfit:classic", "skin:gold", "outfit:mastery_kyle", "outfit:quarter_zip"]:
		blocked = blocked and not Exclusive.grant(["badge:og", bad]) and save.profile == before
	t.check(blocked, "invalid and ordinary items reject the entire batch")
	save.profile.owned_items = []
	t.check(not Exclusive.grant(["badge:og"]) and save.profile.owned_items == [], "malformed ownership fails closed")
	save.profile = before.duplicate(true)
	var founders := Exclusive.items_for("og")
	t.check(Exclusive.grant(founders) and Exclusive.owns("badge:og") and not Exclusive.owns("badge:grandmaster")
		and not Exclusive.owns("badge:founder_approved"), "only the requested event rewards are staged")
	var unchanged: Dictionary = save.profile.duplicate(true)
	unchanged.owned_items = before.owned_items
	unchanged.item_acquired = before.item_acquired
	t.check(unchanged == before, "no grant changes gear, balances, tokens, claims, revisions or other records")
	save.load_profile()
	t.check(before == save.profile and not Exclusive.owns("badge:og"), "no write before caller commits")
	t.check(Exclusive.grant(founders) and save.profile.item_acquired.get("badge:og", 0) > 0, "claim records acquisition")
	save.profile.item_acquired["badge:og"] = 456
	var staged: Dictionary = save.profile.duplicate(true)
	t.check(Exclusive.grant(["badge:og", "badge:og"]) and Exclusive.grant(founders)
		and save.profile == staged and save.commit(), "duplicate grants preserve the original date")
	save.load_profile()
	t.check(Exclusive.owns("badge:og") and not shop.purchase("badge", "og").ok, "claimed items persist and remain off sale")


func _check_badge() -> void:
	var expected := {"outfit": "quarter_zip", "accessory": "glasses", "badge": "og", "nameplate": "og"}
	for category: String in expected:
		var roster := shop.equip("kyle", category, expected[category])
		var custom := shop.equip_custom(0, category, expected[category])
		t.check(roster.ok and custom.ok, "roster and custom equip %s (%s, %s)" % [
			category, roster.get("error", "ok"), custom.get("error", "ok")])
	t.check(shop.save_loadout("kyle", 2).ok and shop.equip("kyle", "badge", "").ok
		and shop.gear_for("kyle") == {"outfit": "quarter_zip", "accessory": "glasses", "nameplate": "og"}
		and shop.apply_loadout("kyle", 2).ok, "badge toggles without replacing any other slot")
	save.load_profile()
	t.check(save.gear_for("kyle") == expected and shop.gear_for("kyle") == expected and shop.loadouts_for("kyle")[2] == expected
		and Custom.active().gear == expected and Custom.save_slot(1, Custom.active()), "roster, custom and preset slots survive reload")
	var content := root.get_node("Content")
	t.check(content.loadout("kyle", "rare", false, expected).gear == expected
		and content.custom_loadout(Custom.active()).gear == expected, "both match paths compile badge and nameplate")


func _check_collection() -> void:
	var balance := shop.coins()
	t.check(Exclusive.grant(all_items) and save.commit(), "commit complete collection once")
	save.load_profile()
	var available := true
	for key: String in all_items:
		var parts := key.split(":")
		for id: String in root.get_node("Content").character_ids():
			available = available and shop.owns(parts[0], parts[1], id) and shop.bonus_summary({parts[0]: parts[1]}).is_empty()
	t.check(available, "every exclusive is universal and cosmetic only")
	t.check(shop.coins() == balance and save.profile.tokens == {"char_gold": 2}
		and save.profile.item_acquired["badge:og"] == 456 and save.profile.item_acquired["icon:mastery_kyle"] == 123
		and shop.owns("icon", "mastery_kyle", "kyle") and shop.owns("outfit", "dragon", "kyle")
		and save.profile.extension == {"data": [1, 2, 3]}, "older purchases, mastery, tokens and extension records stay intact")
