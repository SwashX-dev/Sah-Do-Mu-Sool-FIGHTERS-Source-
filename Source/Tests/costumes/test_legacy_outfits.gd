extends SceneTree
## Check every shop fabric against every actual pose of each new fighter.
const Outfit := preload("res://Scripts/match/outfit.gd")
const Bank := preload("res://Scripts/match/sprite_bank.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Harness := preload("res://Tests/meta/harness.gd")
var t := Harness.new()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var shop := Shop.new()
	for id: String in ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]:
		var bank := Bank.get_bank(id)
		t.check(not bank.placeholder and bank.anims.size() >= 42, id + " complete animation bank")
		var view := Fighter.new()
		view.preview_effects = false
		root.add_child(view)
		view.setup(id, "grandmaster" if id == "mastergeorge" else "standard")
		var seen := {}
		var tested := 0
		var errors := PackedStringArray()
		for row: Dictionary in shop.items("outfit", id):
			if row.id == "classic" or not shop.eligible("outfit", row.id, id):
				continue
			var gear := {"outfit": row.id}
			view.set_gear(gear)
			var current := view.current_frame()
			var fitted: bool = row.id in ["tank", "sleeveless"]
			var key := str(row.id) if fitted else str(current.get("fabric", []))
			seen[key] = true
			var style: Variant = view._mat.get_shader_parameter("cloth_style")
			if current.get("outfit_id") != row.id or not style is int or (style == 0) != fitted:
				errors.append(row.id + "/material")
			for clip: Array in bank.anims.values():
				for pose: Dictionary in clip:
					var worn := Outfit.apply(id, gear, pose)
					tested += 1
					var valid: bool = worn.get("fabric", []).size() == (0 if fitted else 5)
					valid = valid and (worn.tex != pose.tex) == fitted
					if not valid or worn.get("outfit_id") != row.id or worn.belt != pose.belt or worn.rect != pose.rect or worn.pivot != pose.pivot or pose.has("fabric"):
						errors.append(row.id + "/" + str(pose.get("pose_id", "")))
		t.check(seen.size() == 44 and tested > 4400 and errors.is_empty(), "%s, %d distinct outfits across %d pose checks, %s" % [id, seen.size(), tested, str(errors.slice(0, 4))])
		view.set_gear({"outfit": "quarter_zip"})
		t.check(view._mat.get_shader_parameter("cloth_style") == 0 and not view.current_frame().has("fabric"), id + " cannot wear Kyle's exclusive")
		view.free()
		Bank.clear()
		Outfit.clear()
	t.finish(self)
