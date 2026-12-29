extends SceneTree

const Gear = preload("res://Scripts/match/legacy_gear.gd")
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Outfit = preload("res://Scripts/match/outfit.gd")
const View = preload("res://Scripts/match/fighter_view.gd")
const Fx = preload("res://Scripts/match/fx.gd")
const ROSTER := ["kyle", "kaden", "gavin", "isaiah", "logan", "noel", "jonathan", "owen", "nolan", "mason",
	"annemarie", "natalie", "jovanni", "younggeorge", "mastergeorge"]
const SKINS := ["og", "engraved", "crimson_lightning", "bamboo_forest", "crimson_survivor"]
# Poses where a studio roundel or back lettering sits in the usual pin location.
const PRINTS := {
	"natalie": ["idle/0", "jump/0", "light1/1", "armed/0"],
	"owen": ["run/3", "jump/0"],
	"isaiah": ["heavy_side/1"],
	"younggeorge": ["jump/0"],
}
var failures := 0
var checked := 0
var poses := 0
var weapon_sheets: Dictionary


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	checked += 1
	if not ok:
		failures += 1
		if failures <= 20:
			push_error(what)


func run() -> void:
	weapon_sheets = JSON.parse_string(FileAccess.get_file_as_string(Skins.MASKS)).atlases
	var designs := {}
	for badge: String in Gear.BADGES:
		var tex := Gear.badge_texture(badge)
		check(tex != null and tex.get_size() == Vector2(256, 192), "Enamel dimensions " + badge)
		check(tex == Gear.badge_texture(badge), "Shared badge " + badge)
		var img := tex.get_image()
		check(img != null and img.has_mipmaps() and img.get_pixel(128, 96).a > 0.95 and img.get_pixel(0, 0).a == 0.0, "Opaque center, clear corners " + badge)
		designs[hash(img.get_data())] = true
	check(designs.size() == 4, "Four distinct emblems")
	check(Gear.badge_texture("unknown") == null, "Invalid badge")
	var fx := Fx.new()
	root.add_child(fx)
	var before := fx.get_child_count()
	Gear.knockout(fx, Vector2(16, 32), true)
	check(fx.get_child_count() == before + 1, "One gold burst")
	fx.get_child(-1)._process(1.2)
	check(fx.get_child(-1).is_queued_for_deletion(), "KO expires")
	fx.free()
	var styles := {}
	for outfit: String in Gear.FABRICS:
		var fabric: Array = Gear.FABRICS[outfit]
		check(fabric.size() == 5 and fabric[4] in range(11, 45), "Known shader " + outfit)
		styles[fabric[4]] = true
	check(styles.size() == 34, "One distinct weave per exclusive uniform")
	for skin: String in SKINS:
		var samples := {}
		for x in 32:
			samples[Skins.surface(skin, 0.6, Vector2(x, 4)).to_html()] = true
		check(Skins.valid_skin(skin) == skin and samples.size() >= 4, "Inlaid finish " + skin)
	for character: String in ROSTER:
		_fitter(character)
		Bank.clear()
		Skins.clear()
	check(poses >= 2734, "Full cast pose coverage")
	print("Gear 2.1 / %d poses / %d checks / %d failures" % [poses, checked, failures])
	quit(1 if failures else 0)


# Expand only the current fighter's painted weapon pixels into a one-byte mask.
func _weapon_mask(sheet: Dictionary) -> Image:
	var mask := Image.create(int(sheet.width), int(sheet.height), false, Image.FORMAT_R8)
	mask.fill(Color.BLACK)
	for run: Array in sheet.runs:
		mask.fill_rect(Rect2i(int(run[1]), int(run[0]), int(run[2]), 1), Color.WHITE)
	return mask


func _fitter(character: String) -> void:
	var view := View.new()
	view.preview_effects = false
	root.add_child(view)
	view.set_process(false)
	view.setup(character, "transcendent")
	var bank := view.bank
	check(not bank.placeholder, "Real bank " + character)
	var images := {}
	var arm_masks := {}
	var weapons := {}
	var paths: Dictionary = Outfit.manifest(character).get("arms", {})
	for clip: Array in bank.anims.values():
		for frame: Dictionary in clip:
			var label := "%s %s %d" % [character, frame.pose_id, frame.pose_index]
			var box := Gear.badge_box(character, frame)
			var center := Vector2(box.x, box.y)
			var axis := Vector2(box.z, box.w)
			check(box.is_finite() and axis.length() > 0.02 and axis.length() < 0.06, label + " properly sized")
			check((frame.rect as Rect2).grow(-9.0).has_point(center), label + " within painting")
			var chest := center - (frame.rect as Rect2).position
			check((chest - (frame.belt as Vector2)).dot(axis.normalized().orthogonal()) > 10.0, label + " on torso side of belt")
			if character == "noel" and frame.pose_id == "block" and frame.pose_index == 1:
				check(chest.distance_to(Vector2(151, 101)) < 30.0, "Crossed block follows the shoulder, not raised knee")
			if not images.has(frame.tex):
				var img := (frame.tex as Texture2D).get_image()
				if img.is_compressed():
					img.decompress()
				images[frame.tex] = img
				if weapon_sheets.has(frame.source_path):
					weapons[frame.tex] = _weapon_mask(weapon_sheets[frame.source_path])
				var sheet := str(frame.source_path).get_file()
				if paths.has(sheet):
					var mask := Bank.load_texture("res://Assets/Outfits/%s/%s" % [character, paths[sheet]])
					var arm := mask.get_image()
					if arm.is_compressed():
						arm.decompress()
					arm_masks[frame.tex] = arm
			var source: Image = images[frame.tex]
			check(source.get_pixelv(Vector2i(center)).a >= 0.9, label + " attached to body")
			var across := axis / axis.length_squared()
			if ("%s/%d" % [frame.pose_id, frame.pose_index]) in PRINTS.get(character, []):
				var embroidery := 0
				for x in range(-7, 8):
					for y in range(-5, 6):
						var pixel := center + across * (x * 0.065) + across.orthogonal() * (y * 0.06)
						var ink := source.get_pixelv(Vector2i(pixel.round()))
						if minf(ink.r, minf(ink.g, ink.b)) > 0.56:
							embroidery += 1
				check(embroidery < 3, label + " clears white studio print")
			if arm_masks.has(frame.tex):
				var arm: Image = arm_masks[frame.tex]
				var weapon: Image = weapons.get(frame.tex)
				var crosses_weapon := false
				var covered := 0
				# Sample both letters, allowing the outer embroidery to pass
				# behind a crossed arm or upper sleeve in profile.
				for x in range(-5, 6):
					for y in range(-4, 5):
						var pixel := center + across * (x * 0.07) + across.orthogonal() * (y * 0.055)
						if arm.get_pixelv(Vector2i(pixel / 4.0)).r > 0.45:
							covered += 1
						if weapon and weapon.get_pixelv(Vector2i(pixel.round())).r > 0.5:
							crosses_weapon = true
				check(covered < 32, label + " visible on tank and sleeveless")
				if weapon:
					check(not crosses_weapon, label + " lettering clear of equipped weapon")
			poses += 1
	check(arm_masks.size() == images.size(), "Arm occlusion masks for " + character)
	check(not weapons.is_empty(), "Weapon occlusion mask for " + character)
	weapons.clear()
	arm_masks.clear()
	images.clear()
	var original: Dictionary = bank.anims.idle[0]
	var rarity := view.rarity_id
	var mat := view._mat
	for outfit: String in Gear.FABRICS:
		view.set_gear({"outfit":outfit, "badge":"og", "accessory":"stud"})
		var f := view.current_frame()
		check(f.get("outfit_id") == outfit and f.rect == original.rect and f.belt == original.belt, character + " / " + outfit)
		check(mat.get_shader_parameter("cloth_style") == Gear.FABRICS[outfit][4], outfit + " shader")
		check(mat.get_shader_parameter("badge_box") == Gear.badge_box(character, original), outfit + " fitted badge")
		check(mat.get_shader_parameter("custom_enabled") and view.rarity_id == rarity, "Accessory and rarity preserved")
	check(not original.has("outfit_id") and not original.has("fabric"), "Immutable source")
	for outfit: String in ["classic", "tank", "sleeveless", "hoodie", "quarter_zip"]:
		view.set_gear({"outfit":outfit, "badge":"og"})
		check(mat.get_shader_parameter("badge_enamel") == Gear.badge_texture("og"), "Badge independent of " + outfit)
	view.set_custom({"height_cm":186, "look":{"build":"broad", "proportions":"long_torso", "primary":"jade"}})
	view.facing = -1.0
	view.set_gear({"badge":"founder_approved", "outfit":"veteran"})
	check(mat.get_shader_parameter("badge_mirror") and mat.get_shader_parameter("custom_enabled"), "Mirrored custom " + character)
	view.scale.x = -1.0
	view.play("run")
	view._process(0.23)
	check(view._running_mesh and not mat.get_shader_parameter("badge_mirror"), "Double mirror and gait " + character)
	check(mat.get_shader_parameter("badge_box") == Gear.badge_box(character, view.current_frame()), "Updated running socket")
	view.preview_ultimate()
	view._process(0.49)
	check(mat.get_shader_parameter("badge_box") == Gear.badge_box(character, view.current_frame()), "Ultimate socket")
	view.play("victory")
	var beats := {}
	for id: String in Gear.VICTORIES:
		view.set_gear({"victory":id, "outfit":"grandmaster_slayer", "badge":"grandmaster"})
		var sequence := []
		for time: float in [0.1, 0.37, 0.53, 0.96, 1.47, 2.14]:
			view._solo_t = time
			view._process(0.0)
			var current := view.current_frame()
			check(view._aura.visible and mat.get_shader_parameter("badge_box") == Gear.badge_box(character, current), "Victory pin " + id)
			sequence.append([current.pose_id, current.pose_index, view._bow_angle])
		beats[str(sequence)] = true
	check(beats.size() == 7, "Seven victory sequences " + character)
	view._reduce_motion = true
	view._process(0.5)
	check(mat.get_shader_parameter("cloth_time") == 0.0 and view._victory_time == 2.0, "Reduced motion")
	view.set_gear({})
	check(mat.get_shader_parameter("badge_box") == Vector4.ZERO and mat.get_shader_parameter("badge_enamel") == null, "Unequip clears badge")
	check(mat.get_shader_parameter("cloth_style") == 0, "Unequip clears weave")
	if character == "kaden":
		var armed: Dictionary = bank.anims.armed[0]
		for skin: String in SKINS:
			var result := Skins.apply_skin(character, {"skin":skin}, armed)
			check(result.get("weapon_skin") == skin and result.tex != armed.tex and armed.rect == result.rect, "Painted weapon " + skin)
			check(Skins.apply_skin(character, {"skin":skin}, armed).tex == result.tex, "Cache " + skin)
	view.free()
