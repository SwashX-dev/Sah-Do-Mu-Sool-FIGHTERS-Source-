extends SceneTree
## Run through qa111.py ARMS210 res://Tests/costumes/test_arms210.gd.
## The optional output folder lets a graphical QA clone capture the same fits.

const Outfit := preload("res://Scripts/match/outfit.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")
const Bank := preload("res://Scripts/match/sprite_bank.gd")
const Weapons := preload("res://Scripts/match/weapon_skin.gd")
const ROSTER := ["annemarie", "gavin", "isaiah", "jonathan", "jovanni",
		"kaden", "kyle", "logan", "mason", "mastergeorge",
		"natalie", "noel", "nolan", "owen", "younggeorge"]
const CUTS := ["tank", "sleeveless"]
const STATES := ["idle", "run", "jump", "light1", "block", "armed", "ultimate", "custom"]
var failures := 0
var sampled := 0
var poses := 0
var output := ""


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		if failures < 15:
			push_error(message)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and DisplayServer.get_name() != "headless":
		output = args[0]
		if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("SDMS_QA_111_") or not output.is_absolute_path() or DirAccess.make_dir_recursive_absolute(output) != OK:
			push_error("Capture requires an isolated QA clone and an absolute output path")
			quit(1)
			return
	await process_frame
	for id: String in ROSTER:
		var bank := Bank.get_bank(id)
		check(not bank.placeholder, "Missing art for " + id)
		for cut: String in CUTS:
			var gear := {"outfit":cut}
			for seq: Array in bank.anims.values():
				for frame: Dictionary in seq:
					var fitted := Outfit.apply(id, gear, frame)
					var path := "res://Assets/Outfits/%s/%s/%s" % [id, cut, str(frame.source_path).get_file()]
					check(fitted.get("outfit_path") == path and fitted.tex != frame.tex and fitted.tex.get_size() == frame.tex.get_size(), path)
					check(fitted.get("arm_mask") is Texture2D, "No arm coverage at " + path)
					check(fitted.rect == frame.rect and fitted.belt == frame.belt and fitted.pivot == frame.pivot and fitted.source_rect == frame.source_rect and not frame.has("outfit_id"), "Changed socket or shared frame " + path)
					poses += 1
		await review(id)
		Bank.clear()
		Outfit.clear()
		Weapons.clear()
		print("ARMS ", id, " complete")
	print("ARMS %d pose checks, %d live views, %d failures" % [poses, sampled, failures])
	quit(0 if failures == 0 else 1)


func review(id: String) -> void:
	var board := SubViewport.new()
	board.size = Vector2i(2048, 740)
	board.disable_3d = true
	board.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(board)
	var bg := ColorRect.new()
	bg.size = Vector2(board.size)
	bg.color = Color("2a3445")
	board.add_child(bg)
	for row in CUTS.size():
		var cut: String = CUTS[row]
		for col in STATES.size():
			var state: String = STATES[col]
			var tile := Control.new()
			tile.size = Vector2(254, 368)
			tile.position = Vector2(col*256, row*370)
			tile.clip_contents = true
			board.add_child(tile)
			var view := Fighter.new()
			view.preview_effects = false
			view.show_shadow = false
			tile.add_child(view)
			view.setup(id, "transcendent" if state == "block" else "standard")
			view.set_process(false)
			view.facing = -1.0 if state in ["run", "block", "custom"] else 1.0
			if state == "custom":
				view.set_custom({"name":"Review", "height_cm":178, "look":{"skin_tone":"umber", "build":"athletic",
						"primary":"teal", "secondary":"gold", "uniform":"side_panels", "proportions":"long_torso"}})
			view.set_gear({"outfit":cut})
			match state:
				"armed": view.preview_weapon()
				"ultimate": view.preview_ultimate()
				"custom": view.play("idle")
				_: view.play(state)
			view._process([.0, .18, .09, .11, .14, .04, .44, .0][col])
			var frame := view.current_frame()
			check(frame.get("outfit_id") == cut and frame.has("outfit_path"), "%s / %s / %s" % [id, cut, state])
			check(view._mat.get_shader_parameter("custom_bare") == true and view._mat.get_shader_parameter("custom_arms") == frame.get("arm_mask"), "Arm material " + id)
			check(view._mat.get_shader_parameter("custom_tank") == (cut == "tank"), "Neckline " + id)
			if state == "custom":
				check(view._mat.get_shader_parameter("custom_enabled") == true, "Custom material " + id)
				view.set_gear({"outfit":"classic"})
				check(view._mat.get_shader_parameter("custom_bare") == false, "Changed sleeve " + id)
				check((view._mat.get_shader_parameter("custom_arms") is Texture2D) == (id == "noel"), "Hand coverage " + id)
				view.set_gear({"outfit":cut})
				check(view._mat.get_shader_parameter("custom_arms") == frame.arm_mask, "Restored mask " + id)
			if state == "block":
				check(view.rarity_id == ("grandmaster" if id == "mastergeorge" else "transcendent"), "Rarity changed " + id)
			if state == "armed":
				check(frame.get("baked_weapon", false), "Painted grip " + id)
			# The pivot may be well outside a tucked or airborne sprite.
			var center: Vector2 = view._xf * (Vector2(frame.belt) - Vector2(0, 24))
			view.scale = Vector2.ONE * 2.12
			view.position = Vector2(127, 195) - center * view.scale
			var label := Label.new()
			label.text = "%s    %s" % [cut.capitalize(), state.capitalize()]
			label.position = Vector2(8, 7)
			label.add_theme_font_size_override("font_size", 15)
			label.add_theme_color_override("font_color", Color("ffde9d"))
			tile.add_child(label)
			sampled += 1
	if not output.is_empty():
		await process_frame
		await RenderingServer.frame_post_draw
		var image := board.get_texture().get_image()
		check(image != null and image.save_png(output.path_join(id + ".png")) == OK, "Save " + id)
	board.free()
	await process_frame
