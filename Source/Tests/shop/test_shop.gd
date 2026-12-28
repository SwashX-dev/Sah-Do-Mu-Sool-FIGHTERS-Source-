extends SceneTree
## Purchase idempotency, save failure atomicity, eligibility and durable three-slot loadouts.
const Harness := preload("res://Tests/meta/harness.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")
const Files := preload("res://Scripts/meta/user_files.gd")

class MemorySave extends Node:
	signal profile_changed()
	var profile := {"coins": 100_000, "inventory": {"noel":["standard"], "kyle":["epic"]}, "equipped":{"char":"kyle","rarity":"epic"}}
	var fail := false
	var writes := 0
	var during_commit: Callable
	func owns(char_id: String) -> bool:
		return profile.get("inventory", {}).has(char_id)
	func commit() -> bool:
		writes += 1
		if during_commit.is_valid():
			during_commit.call()
		profile_changed.emit()
		return not fail

var t := Harness.new()
var shop: Shop
var memory: MemorySave


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	t.check(Files.is_temporary() and "SDMS_QA_111_" in str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")), "isolated project and throwaway profile required")
	if t.failed > 0:
		t.finish(self)
		return
	memory = MemorySave.new()
	shop = Shop.new()
	shop.save = memory
	t.check(shop.errors.is_empty() and shop.categories().size() == 21, "catalog validates with badge and nameplate slots")
	var catalog_count := 0
	for category: Dictionary in shop.categories():
		var rows := shop.items(str(category.id))
		t.check(not rows.is_empty(), "%s has items" % category.id)
		catalog_count += rows.size()
	t.check(catalog_count == 259, "the 211 existing entries and 48 exclusive rewards are catalogued")
	t.check(shop.items("weapon").size() == 15 and shop.items("skin", "kyle").size() == 24, "all fifteen weapons, twenty shop finishes, three exclusive collections and one mastery finish")
	var signature := shop.purchase("weapon", "dual_swords", shop.new_transaction_id(), "kaden")
	t.check(signature.get("owned", false) and shop.coins() == 100_000 and not shop.owns("weapon", "dual_swords", "noel"), "signature weapons are free for their owner only")
	for fighter: String in ["natalie", "jovanni", "mastergeorge", "annemarie", "younggeorge"]:
		var weapon := shop.effective_id(fighter, "weapon", {})
		t.check(shop.owns("weapon", weapon, fighter) and weapon not in ["", "bamboo_staff"], "included signature for " + fighter)
		var reward := "mastery_" + fighter
		t.check(shop.eligible("outfit", reward, fighter) and not shop.eligible("outfit", reward, "noel")
			and not shop.purchase("outfit", reward, shop.new_transaction_id(), fighter).ok, "mastery rewards cannot be bought or passed to Noel")
	var row := shop.item("outfit", "tank")
	row.price = 1
	t.check(int(shop.item("outfit", "tank").price) == 300, "catalog callers cannot mutate prices")
	t.check(shop.owns("outfit", "quarter_zip", "kyle") and not shop.owns("outfit", "quarter_zip", "noel"), "Kyle alone owns the exclusive default")
	t.check(shop.owns("outfit", "classic", "noel") and not shop.owns("outfit", "classic", "kyle"), "classic uniform is included except for Kyle")
	var before := memory.profile.duplicate(true)
	t.check(not shop.purchase("outfit", "quarter_zip", shop.new_transaction_id(), "noel").ok and memory.profile == before, "quarter-zip cannot be bought for another fighter")
	var tx := shop.new_transaction_id()
	var result := shop.purchase("outfit", "tank", tx, "kyle")
	t.check(result.ok and shop.coins() == 99_700 and shop.owns("outfit", "tank", "noel"), "one purchase unlocks the outfit universally")
	t.check(shop.gear_for("kyle").is_empty(), "purchasing does not silently equip")
	var writes := memory.writes
	t.check(shop.purchase("outfit", "tank", tx).get("replayed", false) and memory.writes == writes and shop.coins() == 99_700, "replayed purchase never writes or spends again")
	t.check(shop.purchase("outfit", "tank", shop.new_transaction_id()).get("owned", false) and shop.coins() == 99_700, "new confirmation for an owned cosmetic cannot double charge")
	t.check(not shop.purchase("weapon", "batons", tx).ok, "receipt cannot be replayed for a different item")
	t.check(not shop.purchase("token", "char_gold").ok, "consumable requires explicit confirmation id")
	tx = shop.new_transaction_id()
	t.check(shop.purchase("token", "char_gold", tx).ok and shop.token_count("char_gold") == 1, "token purchase grants exactly one inventory unit")
	before = memory.profile.duplicate(true)
	t.check(shop.purchase("token", "char_gold", tx).get("replayed", false) and memory.profile == before, "replayed token confirmation preserves coins and inventory")
	var recreated := Shop.new()
	recreated.save = memory
	t.check(recreated.purchase("token", "char_gold", tx).get("replayed", false) and memory.profile == before, "receipt survives service recreation")
	t.check(not shop.purchase("token", "char_gold", "shop:999").ok and memory.profile == before, "future sequence cannot skip confirmation order")
	t.check(not shop.purchase("attribute", "missing", shop.new_transaction_id()).ok, "unknown item cannot be sold")
	t.check(shop.equip("kyle", "outfit", "tank").ok and shop.gear_for("kyle").get("outfit") == "tank", "owned outfit equips")
	t.check(not shop.equip("noel", "outfit", "quarter_zip").ok, "exclusive outfit cannot be equipped on Noel")
	t.check(not shop.equip("gavin", "outfit", "tank").ok, "locked fighter cannot equip even universal purchases")
	t.check(not shop.equip("kyle", "attribute", "guard").ok, "unowned equipment cannot be equipped")
	before = memory.profile.duplicate(true)
	var preview := shop.preview_gear("kyle", "outfit", "red")
	preview.skin = "gold"
	t.check(preview.outfit == "red" and memory.profile == before, "previewing unowned cosmetics never mutates the profile")
	t.check(shop.bonus_summary({"outfit":"hoodie", "attribute":"guard", "style":"defensive"}).get("defense") == 7, "comparison adds the exact single-slot gameplay bonuses")
	t.check(shop.save_loadout("kyle", 0).ok, "first loadout saves")
	t.check(shop.equip("kyle", "outfit", "quarter_zip").ok and shop.save_loadout("kyle", 1).ok, "second loadout preserves distinct defaults")
	t.check(shop.equip("kyle", "outfit", "").ok and shop.save_loadout("kyle", 2).ok, "third loadout can hold character defaults")
	t.check(shop.apply_loadout("kyle", 0).ok and shop.gear_for("kyle").outfit == "tank", "loadout reapplies owned gear for free")
	var slots := shop.loadouts_for("kyle")
	slots[0].outfit = "red"
	t.check(shop.loadouts_for("kyle")[0].outfit == "tank", "returned loadout copies cannot mutate saved presets")
	t.check(not shop.save_loadout("kyle", 3).ok and not shop.apply_loadout("kyle", -1).ok, "exactly three slots, bounded on both sides")
	memory.profile.loadouts.kyle[2] = {"skin":"gold"}
	before = memory.profile.duplicate(true)
	t.check(not shop.apply_loadout("kyle", 2).ok and memory.profile == before, "tampered loadout with unowned item is rejected atomically")
	memory.profile.loadouts.kyle[2] = {"token":"char_gold"}
	t.check(not shop.apply_loadout("kyle", 2).ok, "tokens cannot occupy equipment slots")
	memory.fail = true
	before = memory.profile.duplicate(true)
	t.check(not shop.purchase("weapon", "batons", shop.new_transaction_id()).ok and memory.profile == before, "failed write rolls back coins, ownership and transaction sequence")
	t.check(not shop.equip("kyle", "outfit", "quarter_zip").ok and memory.profile == before, "failed equip rolls back the entire profile")
	t.check(not shop.save_loadout("kyle", 1).ok and memory.profile == before, "failed preset save restores all three slots")
	memory.fail = false
	var reentry := {}
	memory.during_commit = func() -> void: reentry.merge(shop.purchase("token", "char_bronze", shop.new_transaction_id()))
	t.check(shop.purchase("weapon", "batons", shop.new_transaction_id()).ok and reentry.get("error") == "busy" and shop.token_count("char_bronze") == 0, "commit signal reentry cannot spend twice")
	memory.during_commit = Callable()
	for invalid: Variant in [-1, 1.5, "999999", true, INF, NAN, COIN_TOO_LARGE()]:
		memory.profile.coins = invalid
		before = memory.profile.duplicate(true)
		t.check(shop.purchase("weapon", "reinforced", shop.new_transaction_id()).get("error") == "balance", "malformed balance fails closed: %s" % str(invalid))
	memory.profile.coins = 100
	before = memory.profile.duplicate(true)
	t.check(shop.purchase("token", "char_gold", shop.new_transaction_id()).get("error") == "coins" and memory.profile == before, "insufficient funds preserve profile")
	memory.profile.coins = 1_000_000
	memory.profile.tokens.char_gold = -2
	t.check(shop.purchase("token", "char_gold", shop.new_transaction_id()).get("error") == "limit", "malformed token inventory fails closed")
	memory.profile.tokens.char_gold = 1
	for i in 258:
		shop.purchase("token", "char_bronze", shop.new_transaction_id())
	t.check(memory.profile.shop_transactions.size() == 256 and not shop.purchase("token", "char_gold", tx).ok, "bounded ledger rejects evicted stale confirmations")
	t.check(memory.profile.inventory == {"noel":["standard"], "kyle":["epic"]} and memory.profile.equipped == {"char":"kyle", "rarity":"epic"}, "purchases and loadouts never downgrade fighters or rarity")
	_test_disk()
	_test_custom()
	_test_everything()
	memory.free()
	t.finish(self)


func COIN_TOO_LARGE() -> int:
	return Shop.COIN_LIMIT + 1


func _test_custom() -> void:
	var store := MemorySave.new()
	store.profile = SaveScript._new_profile()
	store.profile.coins = 10_000
	var hero := {"name":"Heron", "base":"noel", "moveset":"kaden", "ultimate":"gavin", "gear":{}, "stats":Custom.preset("Balanced Fighter")}
	store.profile.custom_fighters = {"active":0, "slots":[hero, hero.duplicate(true)]}
	shop.save = store
	var before := store.profile.duplicate(true)
	t.check(not shop.equip_custom(1, "weapon", "longbow").ok and not shop.equip_custom(1, "outfit", "quarter_zip").ok and store.profile == before, "custom fighter cannot take unowned or ineligible gear")
	t.check(shop.equip_custom(1, "weapon", "dual_swords").ok and not shop.equip_custom(1, "weapon", "training_staff").ok, "custom signature follows the moveset donor")
	for category: String in ["outfit", "weapon", "skin", "hair", "accessory", "frame", "intro", "title", "icon"]:
		var item_id := str(shop.items(category, "noel")[2 if category == "outfit" else 0].id)
		var buyer := "kaden" if category == "weapon" else "noel"
		t.check(shop.purchase(category, item_id, shop.new_transaction_id(), buyer).ok and shop.equip_custom(1, category, item_id).ok and store.profile.custom_fighters.slots[1].gear.get(category) == item_id, "one purchase equips custom " + category)
	t.check(store.profile.custom_fighters.active == 0 and store.profile.custom_fighters.slots[0] == hero and store.profile.gear.is_empty(), "custom gear does not switch story heroes or overwrite roster gear")
	before = store.profile.duplicate(true)
	store.fail = true
	t.check(not shop.equip_custom(1, "outfit", "").ok and store.profile == before, "failed custom equip rolls back")
	store.free()


func _test_disk() -> void:
	var save := SaveScript.new()
	save.dir = Files.base() + "shop_persistence/"
	save.load_profile()
	save.profile.coins = 10_000
	t.check(save.commit(), "temporary real profile initialized")
	shop.save = save
	var tx := shop.new_transaction_id()
	t.check(shop.purchase("token", "protection", tx).ok, "real token transaction committed")
	t.check(shop.purchase("outfit", "tank", shop.new_transaction_id()).ok and shop.equip("noel", "outfit", "tank").ok and shop.save_loadout("noel", 2).ok, "real ownership, equipment and preset committed")
	var balance := shop.coins()
	var restarted := SaveScript.new()
	restarted.dir = save.dir
	restarted.load_profile()
	shop.save = restarted
	t.check(shop.coins() == balance and shop.token_count("protection") == 1 and shop.owns("outfit", "tank", "noel"), "restart keeps balance, tokens and purchases")
	t.check(shop.loadouts_for("noel")[2].get("outfit") == "tank" and shop.gear_for("noel").get("outfit") == "tank", "restart keeps equipped gear and third preset")
	t.check(shop.purchase("token", "protection", tx).get("replayed", false) and shop.coins() == balance and shop.token_count("protection") == 1, "persisted token confirmation remains exactly once after restart")
	Files.remove_dir(save.dir)
	save.free()
	restarted.free()

## Every item, every fighter: bought once, equipped, kept in three sets and spent, across a restart.
func _test_everything() -> void:
	# Hundreds of changes run in memory. The finished profile then goes through a real save and restart.
	var store := MemorySave.new()
	store.profile = SaveScript._new_profile()
	var fighters: PackedStringArray = root.get_node("/root/Content").call("character_ids")
	t.check(fighters.size() == 15, "all fifteen fighters are installed")
	for id: String in fighters:
		store.profile.inventory[id] = ["grandmaster" if id == "mastergeorge" else "rare"]
	store.profile.coins = 100_000
	store.profile.first_crate_opened = true
	shop.save = store
	var spent := 0
	var failed := PackedStringArray()
	for category: Dictionary in shop.categories():
		for row: Dictionary in shop.items(str(category.id)):
			if int(row.price) == 0:
				if row.has("mastery") or row.has("exclusive"):
					t.check(not shop.purchase(row.category, row.id).ok, "no sale of " + row.category + ":" + row.id)
					store.profile.owned_items[row.category + ":" + row.id] = true
				continue
			var bought := shop.purchase(row.category, row.id, shop.new_transaction_id())
			spent += int(row.price)
			if not bought.ok or shop.coins() != 100_000 - spent:
				failed.append("%s:%s" % [row.category, row.id])
	t.check(failed.is_empty(), "every priced item sells once at its exact price " + str(failed))
	var sets := {}
	for id: String in fighters:
		sets[id] = []
		for slot: int in 3:
			var wanted := {}
			for key: String in Shop.GEAR_KEYS:
				var rows := shop.items(key).filter(func(row: Dictionary) -> bool: return shop.eligible(key, str(row.id), id))
				wanted[key] = str(rows[-1 if slot == 2 else (slot + fighters.find(id)) % rows.size()].id)
				if not shop.equip(id, key, wanted[key]).ok:
					failed.append("%s %s:%s" % [id, key, wanted[key]])
			if not shop.save_loadout(id, slot).ok or shop.gear_for(id) != wanted:
				failed.append("%s set %d" % [id, slot])
			sets[id].append(wanted)
		for key: String in Shop.GEAR_KEYS:
			for row: Dictionary in shop.items(key):
				if shop.owns(key, str(row.id), id) != shop.eligible(key, str(row.id), id):
					failed.append("%s owns %s:%s" % [id, key, row.id])
	t.check(failed.is_empty(), "every fighter equips and stores three complete sets " + str(failed))
	var save := SaveScript.new()
	save.dir = Files.base() + "shop_everything/"
	save.load_profile()
	save.profile = store.profile.duplicate(true)
	t.check(save.commit(), "the complete collection saves")
	save.free()
	store.free()
	save = SaveScript.new()
	save.dir = Files.base() + "shop_everything/"
	save.load_profile()
	shop.save = save
	for id: String in fighters:
		if shop.loadouts_for(id) != Array(sets[id], TYPE_DICTIONARY, &"", null) or shop.gear_for(id) != sets[id][2]:
			failed.append(id + " after restart")
		for slot: int in [fighters.find(id) % 2]:
			if not shop.apply_loadout(id, slot).ok or shop.gear_for(id) != sets[id][slot] or save.gear_for(id) != sets[id][slot]:
				failed.append("%s set %d" % [id, slot])
	t.check(failed.is_empty() and shop.coins() == 100_000 - spent, "after a restart all 45 sets are intact, apply for free, and the match reads the same gear " + str(failed))
	# The tokens sold here are the tokens the crates accept.
	var economy: Node = (load("res://Scripts/meta/economy.gd") as GDScript).new()
	economy.set("save", save)
	var known: Dictionary = economy.call("token_catalog")
	t.check(known.size() == shop.items("token").size(), "the shop and the crates list the same tokens")
	save.profile.inventory.erase("gavin")
	for row: Dictionary in shop.items("token"):
		var id := str(row.id)
		var axis := str(known.get(id, {}).get("axis", ""))
		var options := {axis + "_token": id, axis: "kyle" if axis == "character" else "epic"}
		if id == "discovery" and shop.save.call("owns", "gavin"):
			save.profile.inventory.erase("gavin")
		var before := shop.coins()
		var quote: Dictionary = economy.call("crate_quote", "standard", options)
		var opened: Dictionary = economy.call("open_crate", "standard", options, str(quote.get("transaction_id", "")))
		var refund := int(opened.get("result", {}).get("refund", -1))
		if not opened.ok or shop.token_count(id) != 0 or shop.coins() != before - 200 + refund:
			failed.append(id)
		if economy.call("open_crate", "standard", options).get("error") not in ["token_missing", "token_incompatible"]:
			failed.append(id + " twice")
	t.check(failed.is_empty(), "every purchased token opens one crate and is then used up " + str(failed))
	economy.free()
	Files.remove_dir(save.dir)
	save.free()
