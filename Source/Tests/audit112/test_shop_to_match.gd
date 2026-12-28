extends SceneTree
## Exercise the path from a paid item to a running match in an isolated headless project.
## The only profile this script creates lives under its throwaway test directory.

const Files := preload("res://Scripts/meta/user_files.gd")
const Profile := preload("res://Scripts/meta/save.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Bank := preload("res://Scripts/match/sprite_bank.gd")
const Outfit := preload("res://Scripts/match/outfit.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const T := preload("res://Tests/meta/harness.gd")
const ROSTER := ["kyle", "kaden", "gavin", "isaiah", "logan", "noel", "nolan", "mason", "owen", "jonathan"]
const KIT := {"outfit": "tank", "weapon": "batons", "skin": "emerald", "animation": "defensive",
	"style": "aggressive", "attribute": "endurance", "effect": "lotus", "victory": "bow", "banner": "dragon"}

var checks := T.new()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		checks.check(false, "Requires isolated game data")
		checks.finish(self)
		return
	var save := Profile.new()
	save.dir = Files.base() + "shop_to_match/"
	save.load_profile()
	save.profile.coins = 100000
	for who: String in ROSTER:
		save.grant(who, "uncommon" if who == "isaiah" else "standard")
	save.equip("isaiah", "uncommon")
	var shop := Shop.new()
	shop.save = save
	var cost := 0
	var receipts := 0
	for category: Dictionary in shop.categories():
		for row: Dictionary in shop.items(category.id):
			if row.has("exclusive"):
				checks.check(not shop.purchase(category.id, row.id, shop.new_transaction_id()).ok
					and not shop.owns(category.id, row.id), "Purchases never unlock %s/%s" % [category.id, row.id])
				continue
			if row.price == 0:
				continue
			var tx := shop.new_transaction_id()
			var buyer := "kyle" if row.id in ["bamboo_staff", "classic"] else "isaiah"
			if not row.get("eligible", []).is_empty():
				buyer = str(row.eligible[0])
			var bought := shop.purchase(category.id, row.id, tx, buyer)
			var replay := shop.purchase(category.id, row.id, tx, buyer)
			cost += int(row.price)
			receipts += 1
			checks.check(bought.ok and replay.get("replayed", false) and shop.coins() == 100000 - cost,
				"Single debit and replay for %s/%s" % [category.id, row.id])
	for key: String in KIT:
		checks.check(shop.equip("isaiah", key, KIT[key]).ok, "Equip " + key)
	checks.check(shop.save_loadout("isaiah", 2).ok and shop.equip("isaiah", "outfit", "").ok, "Save and change kit")
	var reloaded := Profile.new()
	reloaded.dir = save.dir
	reloaded.load_profile()
	shop.save = reloaded
	checks.check(shop.coins() == 100000 - cost and reloaded.profile.shop_transactions.size() == receipts,
		"%d purchases for %d coins persisted" % [receipts, cost])
	checks.check(shop.apply_loadout("isaiah", 2).ok and reloaded.gear_for("isaiah") == KIT
		and reloaded.equipped() == {"char": "isaiah", "rarity": "uncommon"} and shop.coins() == 100000 - cost,
		"Third slot restores all nine categories for green Isaiah without cost")
	for row: Dictionary in shop.items("token"):
		checks.check(shop.token_count(row.id) == 1, "One saved " + row.id)
	for who: String in ROSTER:
		check_outfits(shop, who)
	check_match(reloaded.gear_for("isaiah"))
	Bank.clear()
	Outfit.clear()
	Files.remove_dir(save.dir)
	reloaded.free()
	save.free()
	checks.finish(self)


func check_outfits(shop: Shop, who: String) -> void:
	var bank := Bank.get_bank(who)
	var sources := {}
	for clip: Array in bank.anims.values():
		for frame: Dictionary in clip:
			sources[frame.source_path] = true
	var missing := PackedStringArray()
	for row: Dictionary in shop.items("outfit"):
		if not shop.eligible("outfit", row.id, who):
			continue
		if row.get("mastery", 0) > 0 or row.has("exclusive"):
			checks.check(not shop.owns("outfit", row.id, who), "Purchases never grant %s to %s" % [row.id, who])
			continue
		checks.check(shop.owns("outfit", row.id, who), who + " owns " + row.id)
		if row.id == Outfit.normalized_id(who, {}):
			continue
		if Outfit.FABRICS.has(row.id):
			var preview := Outfit.apply(who, {"outfit": row.id}, bank.anims.idle[0])
			checks.check(preview.get("outfit_id") == row.id and not preview.get("fabric", []).is_empty(),
				"Fabric and base cut applied for %s/%s" % [who, row.id])
			continue
		var files: Dictionary = Outfit.manifest(who).get("outfits", {}).get(row.id, {})
		for source: String in sources:
			var rel := str(files.get(source.get_file(), ""))
			var path := "res://Assets/Outfits/%s/%s" % [who, rel]
			if rel.is_empty() or not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
				missing.append(row.id + "/" + source.get_file())
	checks.check(missing.is_empty(), "%s alternate sheets missing %d %s" % [who, missing.size(), ", ".join(missing)])
	for pose: String in ["idle", "armed"]:
		var src: Dictionary = bank.anims[pose][0]
		var dst := Outfit.apply(who, {"outfit": "tank"}, src)
		checks.check(dst.get("outfit_id") == "tank" and dst.tex != src.tex and dst.rect == src.rect
			and dst.belt == src.belt and dst.pivot == src.pivot, "%s tank replaces %s, preserving anchors" % [who, pose])
	Bank.clear()
	Outfit.clear()


func check_match(gear: Dictionary) -> void:
	var scene: PackedScene = load("res://Scripts/match/match_view.tscn")
	var view := scene.instantiate()
	var players := [{"name": "A", "char": "isaiah", "kind": "human", "rarity": "uncommon", "gear": gear},
		{"name": "B", "char": "noel", "kind": "cpu", "rarity": "standard"}]
	view.setup({"mode": "training", "seed": 112, "time": 0, "stocks": 3, "arena": "dojo", "players": players,
		"ultimates": false, "weapons": true, "bonuses": true})
	root.add_child(view)
	view.set_process(false)
	view.set_physics_process(false)
	view.input_override = func(_tick: int, _sim: RefCounted) -> PackedInt32Array: return PackedInt32Array([0, 0])
	for step in 184:
		view._physics_process(1.0 / 60)
	view._process(1.0 / 60)
	var offset: int = C.H.SIZE
	var cap := int(view.sim.loadouts[0].stamina_max)
	checks.check(view.sim.S[C.H.PHASE] == C.Ph.FIGHT and view.gear[0] == KIT and view.fighters[0].rarity_id == "uncommon"
		and view.fighters[0].current_frame().get("outfit_id") == "tank", "Saved green Isaiah is dressed in a running match")
	checks.check(view.sim.loadouts[0].weapon.id == "batons" and view.sim.S[offset + C.F.WEAPON] == 0,
		"Saved weapon changes the pickup without a free spawn")
	checks.check(cap == 1050 and view.sim.S[offset + C.F.STAMINA] == cap and is_equal_approx(view.player_info(0).stamina, 1.0),
		"Tank and Endurance grant 1050 stamina, displayed as 100 percent")
	checks.check(view.sim.S[offset + C.F.ULT_METER] == 0, "Disabled ultimates override training auto-refill")
	view.reset_positions()
	checks.check(view.sim.S[offset + C.F.ULT_METER] == 0, "Training reset respects disabled ultimates")
	checks.check(view.sim.S[offset + C.F.STAMINA] == cap, "Training reset restores purchased stamina")
	view.free()
