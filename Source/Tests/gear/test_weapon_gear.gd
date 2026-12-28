extends SceneTree

const Weapon = preload("res://Scripts/match/equipped_weapon.gd")
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const Grips = preload("res://Scripts/match/weapon_grips.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Moves = preload("res://Scripts/sim/weapon_moves.gd")
var failed := 0
var passed := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func(): print("FAIL gear test timed out"); quit(2))
	call_deferred(&"run")


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL ", what)


func run() -> void:
	var w := Weapon.new()
	root.add_child(w)
	for id: String in ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan"]:
		w.configure(id, 186.0 if id == "kaden" else 173.0)
		check(w.uses_painted_poses() == (id != "jonathan"), id + " default painted poses")
		check(w.carries_batons() == (id == "jonathan"), id + " signature dual staffs")
		check(w.is_dual_swords() == (id == "kaden"), id + " signature identity")
		var path := "res://Characters/" + id.capitalize() + "/sprites/sprites.json"
		var bank: Dictionary = Bank.get_bank(id) if FileAccess.file_exists(path) else {}
		w.configure_frames(bank)
		var baton_art: bool = id == "jonathan" and not bank.is_empty() and bank.anims.armed[0].get("weapon_style","") == "batons"
		check(w.uses_painted_poses() == (id != "jonathan" or baton_art), id + " matches installed weapon sheet")
		for kind: String in ["wood_staff", "batons", "reinforced", "practice_sword"]:
			var gear := {"weapon": kind, "skin": "emerald"}
			w.configure_gear(gear)
			gear.weapon = ""
			check(w.uses_painted_poses() == (baton_art and kind == "batons") and not w.is_dual_swords(), id + ": " + kind + " copies selection")
			if bank.is_empty():
				continue
			for anim: String in ["idle", "run", "jump", "land", "light1", "light2", "light_up", "light_down", "air_n", "air_b", "air_d"]:
				var seq := Bank.resolve(bank, anim)
				for f in seq.size():
					w.sample({}, 0, anim, f, 0, 0)
					w.present(Transform2D.IDENTITY, seq[f], float(bank.ppu), Vector2.ZERO, 1, 1.0 / 60.0, true)
					check(w.grip_transform().origin.is_finite(), id + " finite " + anim)
					check(w.tip_distance() > 0, id + " positive reach")
		w.configure_gear({"weapon": "invalid", "skin": []})
		check(w.uses_painted_poses() == (id != "jonathan" or baton_art) and w.carries_batons() == (id == "jonathan"), "invalid gear defaults")
	# Explicit author sockets always override the fallback, in source pixel units.
	var explicit := {"ppu": 2.0, "anims": {"idle": [{"pivot": Vector2(20, 100), "weapon_grips": [[40, 20], [10, 25]]}]}}
	var points := Grips.sample("nolan", "idle", 0, explicit)
	check(points == [Vector2(10, -40), Vector2(-5, -37.5)], "per-pose metadata conversion")
	# Legacy and current Jonathan sheets must never show the wrong number
	# of weapons when an equipped item or the installed sheet changes.
	w.configure("jonathan", 196)
	for style: String in ["staff","batons"]:
		w.configure_frames({"anims":{"armed":[{"weapon_style":style}]}})
		for selected: String in ["", "bamboo_staff", "batons", "spear"]:
			w.configure_gear({"weapon":selected})
			var expected := style == "batons" if selected in ["","batons"] else style == "staff" and selected == "bamboo_staff"
			check(w.uses_painted_poses() == expected, "Jonathan %s with %s" % [style,selected])
	# Existing Kaden contact windows remain exactly as authored in v1.1.0.
	var moves := Moves.for_fighter("kaden", {"heavy_side": {}, "heavy_up": {}, "heavy_down": {}})
	for row: Array in [["light1", 22, 5, 7], ["light2", 27, 7, 10], ["light3", 44, 11, 15], ["heavy_side", 60, 19, 20]]:
		var move: Dictionary = moves[row[0]]
		check(move.total == row[1] and move.hits[0].from == row[2] and move.hits[0].to == row[3], "Kaden " + row[0] + " timing unchanged")
	for skin: String in Skins.PALETTES:
		var p := Skins.palette(skin)
		check(p.size() == 5 and Skins.surface(skin, 0.6, Vector2(4, 5)).a == 1.0, "valid material " + skin)
	painted_mask()
	w.free()
	Skins.clear()
	Bank.clear()
	print("test_weapon_gear: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func painted_mask() -> void:
	var bank := Bank.get_bank("kaden")
	var f: Dictionary = bank.anims.armed[0].duplicate()
	f.source_path = "res://Characters/Kaden/sprites/weapon.webp"
	# Source art can land before the coordinator performs centralized imports.
	var original := Image.load_from_file(ProjectSettings.globalize_path(f.source_path))
	f.tex = ImageTexture.create_from_image(original)
	var after := Skins.apply_skin("kaden", {"skin": "emerald"}, f)
	check(after.tex != f.tex, "painted skin creates replacement texture")
	check(after.rect == f.rect and after.pivot == f.pivot, "painted skin preserves coordinates")
	check(not f.has("weapon_skin"), "painted source frame immutable")
	check(Skins.apply_skin("kaden", {}, f) == f, "default skin no-op")
	var painted: Image = after.tex.get_image()
	check(painted.get_size() == original.get_size(), "atlas dimensions preserved")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Skins.MASKS))
	var mask := Image.create_empty(original.get_width(), original.get_height(), false, Image.FORMAT_L8)
	for row: Array in data.atlases[f.source_path].runs:
		for x in range(int(row[1]), int(row[1]) + int(row[2])):
			mask.set_pixel(x, int(row[0]), Color.WHITE)
	var unchanged := true
	var alpha := true
	var changed := 0
	for y in original.get_height():
		for x in original.get_width():
			var a := original.get_pixel(x, y)
			var b := painted.get_pixel(x, y)
			if not is_equal_approx(a.a, b.a):
				alpha = false
			if a != b:
				changed += 1
				if mask.get_pixel(x, y).r < 0.5:
					unchanged = false
	check(unchanged and changed > 100, "only weapon mask changes")
	check(alpha, "all alpha preserved")
	check(Skins.apply_skin("kaden", {"skin": "emerald"}, f).tex == after.tex, "painted texture cache reused")
