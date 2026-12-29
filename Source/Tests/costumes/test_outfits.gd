extends SceneTree
## Run only through qa111.py COSTUME res://Tests/costumes/test_outfits.gd.
const Outfit = preload("res://Scripts/match/outfit.gd")
const Motion = preload("res://Scripts/match/outfit_motion.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Shop = preload("res://Scripts/meta/shop_service.gd")
var errors := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	check(Outfit.normalized_id("kyle", {}) == "quarter_zip", "Kyle default quarter zip")
	check(Outfit.normalized_id("isaiah", {"outfit": "quarter_zip"}) == "classic", "Kyle quarter zip exclusive")
	check(Outfit.normalized_id("kyle", {"outfit": "classic"}) == "classic", "Kyle can use classic")
	var bank := Bank.get_bank("kyle")
	var frame: Dictionary = bank.anims.idle[0]
	var original: Texture2D = frame.tex
	var gear := {"outfit": "tank", "animation": "defensive"}
	var dressed := Outfit.apply("kyle", gear, frame)
	check(dressed.tex != original, "Baked costume replaces atlas")
	check(frame.tex == original and not frame.has("outfit_id"), "Shared bank remains immutable")
	for key: String in ["rect", "pivot", "belt", "belt_rot", "back", "source_path", "source_rect", "pose_id", "pose_index"]:
		check(frame[key] == dressed[key], "Preserved " + key)
	check((dressed.tex as Texture2D).get_size() == original.get_size(), "Atlas dimensions preserve sockets")
	check(Outfit.apply("kyle", {}, frame).tex == original, "Default art untouched")
	var pose := Motion.select(bank, gear, "idle", 4, 1.3)
	check(pose.anim == "block", "Defensive stance uses own guarded body")
	check(Motion.select(bank, gear, "light1", 1, 1.3).index == 1, "Attacks keep authored timing")
	check(Motion.select(bank, {"victory": "confident"}, "victory", 3, 1.5).index == 0, "Confident victory holds salute")
	check(Motion.select(bank, {"victory": "bow"}, "victory", 0, 1.5).index > 0, "Bow reaches formal pose")
	check(Motion.select(bank, {"intro": "flourish"}, "intro", 0, 0.6).anim == "light1", "Opening flourish uses actual attack art")
	check(Motion.select(bank, {"intro": "ready"}, "intro", 0, 0.6).anim == "block", "Opening ready guard")
	check(Motion.select(bank, {"defeat": "kneel"}, "defeat", 0, 1.5).anim == "crouch", "Kneeling loss")
	check(Motion.select(bank, {"defeat": "recover"}, "defeat", 0, 1.1).anim == "getup", "Recovery loss")
	check(Motion.select(bank, {"victory": "encore"}, "victory", 0, 0.7).anim == "light2", "Encore victory")
	check(Motion.select(bank, {"victory": "steady"}, "victory", 0, 0.7).anim == "block", "Steady victory")
	var view := Fighter.new()
	view.preview_effects = false
	root.add_child(view)
	view.setup("kyle", "uncommon")
	view.set_gear(gear)
	gear.outfit = "white"
	check(view.gear.outfit == "tank", "View owns copied gear")
	check(view.rarity_id == "uncommon", "Costume keeps rarity")
	view.preview_weapon()
	check(view.anim == "armed" and not view.weapon.visible, "Signature preview is integrated painted pose")
	view.set_gear({"outfit": "tank", "weapon": "batons"})
	view.preview_weapon("run")
	check(view.anim == "run" and view.weapon.visible, "Purchased weapon uses body and equipped renderer")
	view.play("idle")
	check(not view.weapon.visible, "Leaving weapon preview hides equipment")
	view.set_gear({"outfit": "royal_blue"})
	check(view.current_frame().get("outfit_id") == "royal_blue" and view._mat.get_shader_parameter("cloth_style") == 1, "new uniform binds real fighter material")
	check(view._mat.get_shader_parameter("cloth_mask") is Texture2D and view._mat.get_shader_parameter("cloth_paired"), "tailored mask and source pair")
	view.set_gear({})
	check(view._mat.get_shader_parameter("cloth_style") == 0 and view.current_frame().tex == original, "restore default clears the dye")
	view.free()
	check_roster()
	Bank.clear()
	print("Costume functional checks: ", "PASS" if errors == 0 else str(errors) + " failures")
	quit(0 if errors == 0 else 1)


## Keep all original bakes, and verify that the new collection reuses the
## existing matching sheet pair for each atlas, including weapon poses.
func check_roster() -> void:
	var fighters := ["kyle", "kaden", "gavin", "isaiah", "logan", "noel", "nolan", "mason", "owen", "jonathan"]
	var shop := Shop.new()
	for id: String in fighters:
		var poses := 0
		var sheets := {}
		for anim: Array in Bank.get_bank(id).anims.values():
			for frame: Dictionary in anim:
				sheets[str(frame.source_path).get_file()] = frame
				poses += 1
		check(poses > 100, id + " has a full set of poses")
		check(sheets.has("weapon.webp"), id + " has armed poses")
		for outfit: String in Outfit.IDS:
			if outfit == "classic" and id != "kyle":
				continue
			var baked: Dictionary = (Outfit.manifest(id).get("outfits", {}) as Dictionary).get(outfit, {})
			for sheet: String in sheets:
				var path := "res://Assets/Outfits/%s/%s" % [id, baked.get(sheet, "missing")]
				check(baked.has(sheet) and (ResourceLoader.exists(path) or FileAccess.file_exists(path)), "%s %s %s is baked" % [id, outfit, sheet])
		var stand: Dictionary = Bank.get_bank(id).anims.idle[0]
		for outfit: String in ["white", "tank", "sleeveless"]:
			var worn := Outfit.apply(id, {"outfit": outfit}, stand)
			check(worn.tex != stand.tex and worn.get("outfit_id") == outfit, "%s wears %s" % [id, outfit])
		var seen := {}
		for row: Dictionary in shop.items("outfit", id):
			if row.id in Outfit.IDS or row.id == "quarter_zip":
				continue
			var worn := Outfit.apply(id, {"outfit": row.id}, stand)
			var fabric: Array = worn.get("fabric", [])
			check(worn.get("outfit_id") == row.id and fabric.size() == 5, "%s gets %s fabric" % [id, row.id])
			check(worn.get("cloth_mask") is Texture2D and worn.get("cloth_cut") == worn.tex and worn.tex != stand.tex, "pair for " + str(row.id))
			check(worn.rect == stand.rect and worn.belt == stand.belt and worn.pivot == stand.pivot, "pose unchanged")
			seen[str(fabric)] = true
			for source: String in sheets:
				var sets: Dictionary = Outfit.manifest(id).outfits
				check(sets.white.has(source) and sets[fabric[0]].has(source), "%s %s has both mask sheets" % [row.id, source])
		check(seen.size() == 47, "twelve shop fabrics, thirty-four exclusives and one mastery outfit for " + id)
		check(Outfit.normalized_id(id, {"outfit": "quarter_zip"}) == ("quarter_zip" if id == "kyle" else "classic"), id + " quarter zip rule")
		Bank.clear()
		Outfit.clear()
