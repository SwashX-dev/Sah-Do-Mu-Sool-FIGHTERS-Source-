extends SceneTree
## Run in the isolated QA clone with Dummy audio and -- ABSOLUTE_OUTPUT_FOLDER.
## The headless path exercises the same frozen poses without reading a viewport.
const View = preload("res://Scripts/match/fighter_view.gd")
const Gear = preload("res://Scripts/match/legacy_gear.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const ROSTER := ["kyle", "kaden", "gavin", "isaiah", "logan", "noel", "jonathan", "owen", "nolan", "mason",
	"annemarie", "natalie", "jovanni", "younggeorge", "mastergeorge"]
const STATES := ["idle", "run", "jump", "light1", "block", "armed", "ultimate", "custom"]
const CUTS := ["classic", "tank", "sleeveless", "hoodie", "og", "grandmaster_slayer", "skybreaker", "veteran"]
const SKINS := ["og", "engraved", "crimson_lightning"]
var board: SubViewport
var output := ""
var failed := false


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("SDMS_QA_111_") or args.is_empty():
		push_error("Pass a destination folder and run only in a QA clone")
		quit(1)
		return
	output = args[0]
	if not output.is_absolute_path() or DirAccess.make_dir_recursive_absolute(output) != OK:
		quit(1)
		return
	await process_frame
	if args.size() == 1 or "badges" in args:
		for page in 3:
			await _fittings(page)
	if args.size() == 1 or "outfits" in args:
		await _fabrics()
	if args.size() == 1 or "victory" in args:
		await _victories()
	if args.size() == 1 or "weapons" in args:
		await _weapons()
	quit(1 if failed else 0)


func _start(size: Vector2i) -> void:
	board = SubViewport.new()
	board.size = size
	board.disable_3d = true
	board.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(board)
	var bg := ColorRect.new()
	bg.color = Color("273345")
	bg.size = size
	board.add_child(bg)


func _label(at: Vector2, title: String) -> void:
	var label := Label.new()
	label.position = at
	var title_case := title.replace("_", " ").capitalize().replace("Og", "OG").replace("Ko", "KO")
	label.text = {"Annemarie":"Anne Marie", "Younggeorge":"Young George", "Mastergeorge":"Master George"}.get(title_case, title_case)
	label.add_theme_font_size_override("font_size", 12 if title in ["annemarie", "mastergeorge", "younggeorge"] else 17)
	label.add_theme_color_override("font_color", Color("ffe09a"))
	label.z_index = 100
	board.add_child(label)


func _actor(id: String, gear: Dictionary, mode: String, t: float, at: Vector2, zoom: float, flipped := false) -> View:
	var view := View.new()
	board.add_child(view)
	view.preview_effects = false
	view.show_shadow = false
	view.set_process(false)
	view.setup(id, "transcendent" if mode == "custom" else "standard")
	view.position = at
	view.scale = Vector2.ONE * zoom
	view.facing = -1.0 if flipped else 1.0
	if mode == "custom":
		view.set_custom({"name":"Fitting", "height_cm":184, "look":{"skin_tone":"umber", "build":"broad",
				"proportions":"long_torso", "primary":"lilac", "secondary":"jade", "hair":"spiked"}})
	view.set_gear(gear)
	match mode:
		"armed": view.preview_weapon()
		"ultimate": view.preview_ultimate()
		"custom": view.play("idle")
		_: view.play(mode)
	view._process(t)
	return view


func _save(id: String) -> void:
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var img := board.get_texture().get_image()
		if img == null or img.is_empty() or img.save_png(output.path_join(id + ".png")) != OK:
			push_error("Capture failed " + id)
			failed = true
	print("GEAR ", id)
	board.free()
	Bank.clear()
	Skins.clear()
	await process_frame


func _fittings(page: int) -> void:
	_start(Vector2i(2060, 1560))
	for x in STATES.size():
		_label(Vector2(112 + x * 244, 7), "Idle / Classic or zip" if x == 0 else STATES[x] + " / " + CUTS[x])
	for y in 5:
		var id: String = ROSTER[page * 5 + y]
		_label(Vector2(7, 50 + y * 300), id)
		for x in STATES.size():
			var outfit: String = "quarter_zip" if x == 0 and id == "kyle" else CUTS[x]
			var gear := {"outfit":outfit, "badge":"og"}
			var t: float = [0.0, 0.19, 0.09, 0.12, 0.17, 0.05, 0.32, 0.0][x]
			var v := _actor(id, gear, STATES[x], t, Vector2.ZERO, 1.0, x % 2 == 1)
			# Center each cell on the photographed torso, including crouches.
			# Crop only after the live arm mesh and silhouette shader have drawn.
			var frame := v.current_frame()
			var box := Gear.badge_box(id, frame)
			if box == Vector4.ZERO:
				push_error("Missing socket for " + id + " / " + STATES[x])
				failed = true
			var chest: Vector2 = v._xf * (Vector2(box.x, box.y) - frame.rect.position)
			var crop := Control.new()
			crop.position = Vector2(100 + x * 244, 42 + y * 300)
			crop.size = Vector2(241, 296)
			crop.clip_contents = true
			board.add_child(crop)
			v.reparent(crop, false)
			v.scale = Vector2.ONE * 2.65
			v.position = Vector2(120, 155) - chest * 2.65
	await _save("og_fittings_%d" % (page + 1))


func _fabrics() -> void:
	_start(Vector2i(1872, 1656))
	for i in Gear.FABRICS.size():
		var id: String = Gear.FABRICS.keys()[i]
		var cell := Vector2((i % 6) * 312, floori(i / 6.0) * 414)
		_label(cell + Vector2(18, 12), id)
		_actor("kaden" if i % 2 == 0 else "natalie", {"outfit":id}, "idle", 0.31,
				cell + Vector2(156, 389), 1.84, i % 2 == 1)
	for i in Gear.BADGES.size():
		var node := Node2D.new()
		node.position = Vector2(1335 + (i % 2) * 305, 1338 + floori(i / 2.0) * 196)
		board.add_child(node)
		node.draw.connect(Gear.draw_badge.bind(node, Vector2.ZERO, 160.0, Gear.BADGES[i]))
		_label(node.position + Vector2(-65, 60), Gear.BADGES[i])
	await _save("exclusive_fabrics")


func _victories() -> void:
	_start(Vector2i(1820, 1750))
	for y in Gear.VICTORIES.size():
		var id: String = Gear.VICTORIES[y]
		_label(Vector2(16, 7 + 302 * y), id)
		for x in 5:
			var outfit: String = ["grandmaster_slayer", "twin_crimson", "og", "legend", "blackout"][y]
			var t: float = [0.13, 0.54, 0.95, 1.44, 2.17][x]
			_actor("kyle", {"outfit":outfit, "victory":id}, "victory", t, Vector2(181 + x * 364, 274 + 302 * y), 1.47)
	_label(Vector2(16, 1514), "OG KO")
	for i in 5:
		var node := Node2D.new()
		node.position = Vector2(182 + i * 364, 1634)
		board.add_child(node)
		node.draw.connect(Gear.draw_ko.bind(node, Vector2.ZERO, 0.07 + i * 0.22, 0.88, false))
	await _save("victories_and_knockout")


func _weapons() -> void:
	_start(Vector2i(1900, 1275))
	for y in SKINS.size():
		_label(Vector2(12, y * 425 + 8), SKINS[y])
		for x in 4:
			var id: String = ["kaden", "kyle", "annemarie", "jovanni"][x]
			var gear := {"badge":"og", "skin":SKINS[y]}
			if x == 3:
				gear.weapon = "practice_sword"
			_actor(id, gear, "armed", 0.0, Vector2(217 + x * 475, 398 + y * 425), 1.57 if id == "kyle" else 1.94, x % 2 == 1)
	await _save("weapon_collections")
