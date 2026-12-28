extends RefCounted
## Catalog, universal ownership, atomic purchases, equipment and three per-character presets.
## Never writes a preview to the profile. Every successful mutation is on disk before it returns.

const PATH := "res://Data/shop.json"
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const GEAR_KEYS: PackedStringArray = [
	"outfit", "weapon", "skin", "attribute", "animation", "style", "effect", "victory", "banner",
	"intro", "defeat", "trail", "knockout", "frame", "title", "hair", "accessory", "icon", "badge", "nameplate",
]
const STATS: PackedStringArray = ["", "stamina", "defense", "attack_speed", "power", "agility", "move_speed", "recovery", "knockback"]
const COIN_LIMIT := 999_999_999
const TOKEN_LIMIT := 999_999
const RECEIPTS := 256
const SEQUENCE_LIMIT := 2_000_000_000

var save: Node
var content: Node
var errors: PackedStringArray = []
var _items: Dictionary = {}
var _categories: Array[Dictionary] = []
var _weapons: Dictionary = {}


func _init() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		save = tree.root.get_node_or_null(^"Save")
		content = tree.root.get_node_or_null(^"Content")
	reload_catalog()


func reload_catalog() -> void:
	_items.clear()
	_categories.clear()
	errors.clear()
	var weapons: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://Data/weapons.json"))
	_weapons = _dict(_dict(weapons).get("defaults"))
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
	if not parsed is Dictionary or not parsed.get("items") is Array or not parsed.get("categories") is Array:
		errors.append("Shop catalog is unavailable.")
		return
	var seen := {}
	for row: Variant in parsed.categories:
		if not row is Dictionary or not row.get("id") is String or not row.get("name") is String:
			errors.append("Invalid category.")
			continue
		var id: String = row.id
		if seen.has(id) or (id not in GEAR_KEYS and id != "token"):
			errors.append("Unknown or repeated category: " + id)
			continue
		seen[id] = true
		_categories.append(row.duplicate(true))
	if seen.size() != GEAR_KEYS.size() + 1:
		errors.append("A shop category is missing.")
	for row: Variant in parsed.items:
		if not row is Dictionary or not row.get("id") is String or not row.get("category") is String:
			errors.append("Invalid item.")
			continue
		var key := "%s:%s" % [row.category, row.id]
		if not str(row.id).is_valid_identifier() or str(row.id).length() > 40 or _items.has(key) or not seen.has(row.category):
			errors.append("Unknown or repeated item: " + key)
			continue
		if not row.get("name") is String or not row.get("description") is String or not _whole(row.get("price"), COIN_LIMIT):
			errors.append("Invalid item details: " + key)
			continue
		if not row.get("stat", "") in STATS or not _whole(row.get("percent", 0), 5):
			errors.append("Invalid item effect: " + key)
			continue
		if row.has("eligible") and not row.eligible is Array:
			errors.append("Invalid eligibility: " + key)
			continue
		if row.has("mastery") and (int(row.price) != 0 or row.get("eligible", []).size() != 1 or row.id != "mastery_" + str(row.eligible[0])):
			errors.append("Invalid mastery reward: " + key)
			continue
		if row.has("exclusive") or row.has("reward") or Exclusive.is_exclusive(key):
			if not Exclusive.valid_row(key, row):
				errors.append("Invalid exclusive reward: " + key)
				continue
		_items[key] = row.duplicate(true)
	for group: String in Exclusive.GROUPS:
		for key: String in Exclusive.GROUPS[group]:
			if not _items.has(key):
				errors.append("Missing exclusive reward: " + key)
	# Partial catalogs must not sell something the rest of the game cannot describe.
	if not errors.is_empty():
		_items.clear()


func categories() -> Array[Dictionary]:
	return _categories.duplicate(true)


func items(category: String, char_id: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in _items.values():
		if row.category == category and (char_id.is_empty() or not row.has("mastery") or char_id in row.eligible):
			out.append(row.duplicate(true))
	return out


func item(category: String, id: String) -> Dictionary:
	return (_items.get(category + ":" + id, {}) as Dictionary).duplicate(true)


func eligible(category: String, id: String, char_id: String) -> bool:
	var row := item(category, id)
	return not row.is_empty() and (not row.has("eligible") or char_id in row.eligible)


func _included(row: Dictionary, char_id: String) -> bool:
	if char_id.is_empty() or row.has("exclusive"):
		return false
	if row.category == "weapon":
		return row.id == _weapons.get(char_id, _weapons.get("default", ""))
	var rule := str(row.get("default_for", ""))
	return rule == char_id or (rule == "except_kyle" and char_id != "kyle")


func owns(category: String, id: String, char_id: String = "") -> bool:
	if id.is_empty():
		return category in GEAR_KEYS
	var row := item(category, id)
	if row.is_empty() or category == "token" or (not char_id.is_empty() and not eligible(category, id, char_id)):
		return false
	if _included(row, char_id):
		return true
	var value: Variant = _dict(_profile().get("owned_items")).get(category + ":" + id, false)
	return value is bool and value


func coins() -> int:
	var value: Variant = _profile().get("coins", 0)
	return int(value) if _whole(value, COIN_LIMIT) else 0


func token_count(id: String) -> int:
	var value: Variant = _dict(_profile().get("tokens")).get(id, 0)
	return int(value) if _whole(value, TOKEN_LIMIT) else 0


func new_transaction_id() -> String:
	var sequence: Variant = _profile().get("shop_sequence", 0)
	return "shop:%d" % (int(sequence) + 1) if _whole(sequence, SEQUENCE_LIMIT - 1) else ""


## Tokens require a confirmation ID. Replays return the saved receipt; expired IDs are rejected.
## A purchase grants ownership only. Equipping is a separate free operation.
func purchase(category: String, id: String, transaction_id: String = "", char_id: String = "") -> Dictionary:
	var row := item(category, id)
	if row.is_empty():
		return _error("content")
	# No sale or receipt replay for a claim-only reward, even if already owned.
	if row.has("exclusive"):
		return _error("exclusive")
	if save == null:
		return _error("save")
	if not char_id.is_empty() and not eligible(category, id, char_id):
		return _error("eligible")
	var key := category + ":" + id
	var profile := _profile()
	var sequence: Variant = profile.get("shop_sequence", 0)
	if not _whole(sequence, SEQUENCE_LIMIT - 1):
		return _error("transaction")
	if transaction_id.is_empty():
		if category == "token":
			return _error("transaction")
		transaction_id = new_transaction_id()
	var ledger := _dict(profile.get("shop_transactions"))
	if ledger.has(transaction_id):
		var receipt := _dict(ledger[transaction_id])
		if receipt.get("item") != key:
			return _error("transaction")
		return {"ok": true, "replayed": true, "item": key, "price": int(receipt.get("price", 0)), "transaction_id": transaction_id}
	if transaction_id != "shop:%d" % (int(sequence) + 1):
		return _error("transaction")
	if category != "token" and owns(category, id, char_id):
		return {"ok": true, "owned": true, "price": 0, "item": key}
	# A character-exclusive default can never be sold as a universal item.
	if int(row.price) == 0:
		return _error("eligible")
	if not _whole(profile.get("coins"), COIN_LIMIT):
		return _error("balance")
	if coins() < int(row.price):
		return _error("coins")
	if category == "token":
		var count: Variant = _dict(profile.get("tokens")).get(id, 0)
		if not _whole(count, TOKEN_LIMIT - 1):
			return _error("limit")
	if not _begin():
		return _error("busy")
	var next := profile.duplicate(true)
	next.coins = int(profile.coins) - int(row.price)
	if category == "token":
		next.tokens = _dict(next.get("tokens"))
		next.tokens[id] = token_count(id) + 1
	else:
		next.owned_items = _dict(next.get("owned_items"))
		next.owned_items[key] = true
		next.item_acquired = _dict(next.get("item_acquired"))
		if not next.item_acquired.has(key):
			next.item_acquired[key] = int(Time.get_unix_time_from_system())
	next.shop_sequence = int(sequence) + 1
	next.shop_transactions = ledger.duplicate(true)
	next.shop_transactions[transaction_id] = {"item": key, "price": int(row.price), "sequence": int(next.shop_sequence)}
	for tx: String in next.shop_transactions.keys():
		var receipt := _dict(next.shop_transactions[tx])
		if int(receipt.get("sequence", 0)) <= int(next.shop_sequence) - RECEIPTS:
			next.shop_transactions.erase(tx)
	return _commit(next, {"ok": true, "item": key, "price": int(row.price), "transaction_id": transaction_id, "replayed": false})


## Returns a copy containing only currently owned, eligible equipment. Empty means character defaults.
func gear_for(char_id: String) -> Dictionary:
	var raw := _dict(_dict(_profile().get("gear")).get(char_id))
	var out := {}
	for key: String in GEAR_KEYS:
		var value: Variant = raw.get(key, "")
		if value is String and not value.is_empty() and eligible(key, value, char_id) and owns(key, value, char_id):
			out[key] = value
	return out


func effective_id(char_id: String, category: String, gear: Dictionary) -> String:
	var selected := str(gear.get(category, ""))
	if not selected.is_empty():
		return selected
	if not char_id.is_empty():
		if category == "weapon":
			return str(_weapons.get(char_id, _weapons.get("default", "")))
		if category == "outfit":
			return "quarter_zip" if char_id == "kyle" else "classic"
	return ""


func equip(char_id: String, category: String, id: String) -> Dictionary:
	if not _owns_character(char_id):
		return _error("character")
	if category not in GEAR_KEYS:
		return _error("category")
	if not id.is_empty() and (not eligible(category, id, char_id) or not owns(category, id, char_id)):
		return _error("owned")
	var gear := gear_for(char_id)
	if id.is_empty():
		gear.erase(category)
	else:
		gear[category] = id
	return _write_gear(char_id, gear)


## Applying a purchase to a saved creation must not change the active
## story slot, another fighter's gear, or the equipped roster character.
func equip_custom(slot: int, category: String, id: String) -> Dictionary:
	var state := _dict(_profile().get("custom_fighters"))
	var slots: Variant = state.get("slots")
	if slot < 0 or slot >= Custom.SLOT_COUNT or not slots is Array or slot >= slots.size():
		return _error("slot")
	var fighter := Custom.local_build(slots[slot], _profile())
	if fighter.is_empty() or category not in GEAR_KEYS:
		return _error("category")
	var owner := str(fighter.moveset if category == "weapon" else fighter.base)
	if not id.is_empty() and (not eligible(category, id, owner) or not owns(category, id, owner)):
		return _error("owned")
	if id.is_empty():
		fighter.gear.erase(category)
	else:
		fighter.gear[category] = id
	fighter = Custom.validated(fighter)
	if fighter.is_empty() or str(fighter.gear.get(category, "")) != id:
		return _error("eligible")
	if not _begin():
		return _error("busy")
	var next := _profile().duplicate(true)
	next.custom_fighters.slots[slot] = fighter
	return _commit(next, {"ok": true, "gear": fighter.gear.duplicate(true)})


func loadouts_for(char_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{}, {}, {}]
	var value: Variant = _dict(_profile().get("loadouts")).get(char_id, [])
	if value is Array:
		for i in mini(3, value.size()):
			if value[i] is Dictionary:
				out[i] = value[i].duplicate(true)
	return out


func save_loadout(char_id: String, slot: int) -> Dictionary:
	if slot < 0 or slot >= 3:
		return _error("slot")
	if not _owns_character(char_id):
		return _error("character")
	if not _begin():
		return _error("busy")
	var next := _profile().duplicate(true)
	var slots := loadouts_for(char_id)
	slots[slot] = gear_for(char_id)
	next.loadouts = _dict(next.get("loadouts"))
	next.loadouts[char_id] = slots
	return _commit(next, {"ok": true, "slot": slot})


func apply_loadout(char_id: String, slot: int) -> Dictionary:
	if slot < 0 or slot >= 3:
		return _error("slot")
	if not _owns_character(char_id):
		return _error("character")
	var gear: Dictionary = loadouts_for(char_id)[slot]
	for key: Variant in gear:
		if not key is String or key not in GEAR_KEYS or not gear[key] is String:
			return _error("loadout")
		if not str(gear[key]).is_empty() and (not eligible(key, gear[key], char_id) or not owns(key, gear[key], char_id)):
			return _error("owned")
	return _write_gear(char_id, gear)


## A preview replaces one slot on a COPY. It intentionally permits unowned catalog items.
func preview_gear(char_id: String, category: String, id: String) -> Dictionary:
	var gear := gear_for(char_id)
	if category in GEAR_KEYS and eligible(category, id, char_id):
		gear[category] = id
	return gear


func bonus_summary(gear: Dictionary) -> Dictionary:
	var out := {}
	for category: String in ["outfit", "attribute", "style"]:
		var row := item(category, str(gear.get(category, "")))
		var stat := str(row.get("stat", ""))
		if not stat.is_empty():
			out[stat] = int(out.get(stat, 0)) + int(row.get("percent", 0))
	return out


func _write_gear(char_id: String, gear: Dictionary) -> Dictionary:
	if not _begin():
		return _error("busy")
	var next := _profile().duplicate(true)
	next.gear = _dict(next.get("gear"))
	next.gear[char_id] = gear.duplicate(true)
	return _commit(next, {"ok": true, "gear": gear.duplicate(true)})


func _owns_character(char_id: String) -> bool:
	if save == null or content == null or not content.has_method("character") or _dict(content.call("character", char_id)).is_empty():
		return false
	return save.has_method("owns") and bool(save.call("owns", char_id))


func _begin() -> bool:
	if save == null or bool(save.get_meta(&"shop_busy", false)):
		return false
	save.set_meta(&"shop_busy", true)
	return true


func _commit(next: Dictionary, result: Dictionary) -> Dictionary:
	var before := _profile().duplicate(true)
	save.set("profile", next)
	var ok := bool(save.call("commit"))
	if not ok:
		save.set("profile", before)
		if save.has_signal("profile_changed"):
			save.emit_signal("profile_changed")
	save.set_meta(&"shop_busy", false)
	return result if ok else _error("save")


func _profile() -> Dictionary:
	return _dict(save.get("profile")) if save != null else {}


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _whole(value: Variant, limit: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0.0 and float(value) <= float(limit) and float(value) == floorf(float(value))


static func _error(reason: String) -> Dictionary:
	return {"ok": false, "error": reason}
