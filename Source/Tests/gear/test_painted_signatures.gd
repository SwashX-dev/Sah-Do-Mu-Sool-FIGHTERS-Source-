extends SceneTree
## Exercise the full view, including outfit/skin resolution and layer visibility,
## with the same attack and ultimate clocks used by a live match.
const C = preload("res://Scripts/sim/sim_const.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const Moves = preload("res://Scripts/sim/weapon_moves.gd")
const View = preload("res://Scripts/match/fighter_view.gd")
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const Weapon = preload("res://Scripts/match/equipped_weapon.gd")
const B := C.H.SIZE
const SKIN := "imperial_gold"
var passed := 0
var failed := 0
var actor: View
var state := PackedInt64Array()


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		if failed < 25:
			print("FAIL ", message)


func run() -> void:
	await process_frame
	state.resize(B + C.F.SIZE)
	state[C.H.PHASE] = C.Ph.FIGHT
	state[B + C.F.FACING] = 1
	state[B + C.F.WEAPON] = 1
	actor = View.new()
	root.add_child(actor)
	actor.set_process(false)
	actor.preview_effects = false
	var masks: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Skins.MASKS)).atlases
	for id: String in Weapon.CASTS + ["jonathan"]:
		actor.setup(id)
		if not actor.bank.anims.has_all(["armed", "armed_run", "draw"]):
			check(false, id + " signature sheet missing")
			continue
		_check_masks(masks)
		_check_carry(id)
	actor.setup("annemarie")
	var gear := {"weapon": "fans", "skin": SKIN, "trail": "orchid"}
	actor.set_gear(gear)
	var kit: Dictionary = root.get_node("Content").call(&"loadout", "annemarie", "standard", false, gear)
	for name: String in ["jump", "djump", "fall", "land", "crouch", "block", "spotdodge", "airdodge"]:
		actor.preview_weapon(name)
		actor._process(0.1)
		_check_painted("armed_" + name)
	for name: String in Moves.ATTACKS:
		var id := "weapon_" + name
		var move: Dictionary = kit.moves[kit.move_index[id]]
		actor.preview_weapon(name)
		actor._process((move.hits[0].from + 0.1) / C.TICK_RATE)
		_check_painted(id)
		check(actor.frame_index == 1, id + " preview first contact")
		actor.enter_match(null)
		state[B + C.F.STATE] = C.St.ATTACK
		state[B + C.F.FACING] *= -1
		state[B + C.F.GROUNDED] = int(not name.begins_with("air_"))
		for tick in int(move.total):
			state[B + C.F.MOVE_T] = tick
			actor.tick(state, B, move, kit)
			actor.frame(1.0 / C.TICK_RATE, Vector2.ZERO, move, tick)
			_check_painted(id)
			for hit: Dictionary in move.hits:
				if tick >= hit.from and tick <= hit.to:
					check(actor.frame_index in [1, 4], id + " contact")
					check(_touches(hit.box), id + " fan intersects the active box")
					if tick == hit.from:
						await process_frame
	_test_tempest()
	actor.free()
	Skins.clear()
	print("test_painted_signatures: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _touches(box: Array) -> bool:
	var region := Rect2(box[0], box[1], box[2], box[3])
	for fan: Array in actor.current_frame().get("weapon_regions", []):
		for point: Array in fan:
			var p := actor._xf * Vector2(point[0], point[1])
			if region.has_point(p * Vector2(actor.facing, 1)):
				return true
	return false


func _check_painted(id: String) -> void:
	var frame := actor.current_frame()
	check(actor.anim == id and frame.pose_id == id and frame.pose_index == actor.frame_index, id + " displayed")
	check(frame.get("baked_weapon", false) and not actor.weapon.visible, id + " single weapon layer")
	check(frame.get("weapon_style") == "fans" and frame.get("weapon_grips", []).size() == 2, id + " both grips")
	check(frame.get("weapon_skin") == SKIN, id + " finish")


func _check_carry(id: String) -> void:
	var gear := {"skin": SKIN}
	var kit: Dictionary = root.get_node("Content").call(&"loadout", id, actor.rarity_id, false, gear)
	actor.set_gear(gear)
	check(actor.weapon.uses_painted_poses() and actor.weapon.loadout_id() == kit.weapon.id, id + " equipped signature")
	for name: String in ["idle", "run"]:
		actor.preview_weapon(name)
		actor._process(0.2)
		var frame := actor.current_frame()
		check(actor.anim == ("armed" if name == "idle" else "armed_run"), id + " preview " + name)
		check(frame.get("baked_weapon", false) and not actor.weapon.visible, id + " painted once")
		check(frame.get("weapon_skin") == SKIN, id + " painted finish")
		if id == "jonathan":
			check(frame.get("weapon_style") == "batons" and frame.get("weapon_lines", []).size() == 2, "two baton paintings")
	actor.enter_match(null)
	state[B + C.F.GROUNDED] = 1
	state[B + C.F.STATE] = C.St.IDLE
	var seen := {}
	for age in C.DRAW_TICKS:
		state[B + C.F.DRAW_T] = C.DRAW_TICKS - age
		actor.tick(state, B, {}, kit)
		actor.frame(1.0 / C.TICK_RATE, Vector2.ZERO, {}, 0.0)
		if age < 3:
			check(actor.anim == "crouch" and actor.weapon.visible, id + " floor catch")
		elif state[B + C.F.DRAW_T] > 2:
			check(actor.anim == "draw" and not actor.weapon.visible, id + " painted draw")
			seen[actor.frame_index] = true
	check(seen.size() == actor.bank.anims.draw.size(), id + " full draw")
	state[B + C.F.DRAW_T] = 0


func _check_masks(masks: Dictionary) -> void:
	var path: String = actor.bank.anims.armed[0].source_path
	var mask: Dictionary = masks.get(path, {})
	check(mask.get("source") == FileAccess.get_sha256(path), "mask matches " + path)
	var rows := {}
	for run: Array in mask.get("runs", []):
		var y := int(run[0])
		if not rows.has(y):
			rows[y] = []
		rows[y].append(int(run[1]))
	var covered := {}
	for clip: String in actor.bank.anims:
		for frame: Dictionary in actor.bank.anims[clip]:
			if frame.source_path != path or covered.has(frame.source_rect):
				continue
			var rect := Rect2i(frame.source_rect)
			for y in range(rect.position.y, rect.end.y):
				for x: int in rows.get(y, []):
					if x >= rect.position.x and x < rect.end.x:
						covered[frame.source_rect] = true
						break
				if covered.has(frame.source_rect):
					break
			check(covered.has(frame.source_rect), "%s %s/%d material" % [actor.char_id, clip, frame.pose_index])


func _test_tempest() -> void:
	var gear := {"weapon": "longbow", "skin": SKIN}
	var kit: Dictionary = root.get_node("Content").call(&"loadout", "annemarie", "standard", false, gear)
	actor.set_gear(gear)
	actor.preview_weapon("light1")
	check(actor.weapon.visible and not actor.current_frame().baked_weapon, "guest bow suppresses painted attack")
	actor.preview_ultimate("annemarie")
	var sequence := []
	var used := {}
	for age in int(Arts.DURATION.annemarie):
		actor._solo_t = (age + 0.1) / C.TICK_RATE
		actor._process(0.0)
		_check_painted("twin_tempest")
		sequence.append(actor.frame_index)
		used[actor.frame_index] = true
	check(used.size() == actor.bank.anims.twin_tempest.size(), "all Tempest poses used")
	actor.enter_match(null)
	state[B + C.F.STATE] = C.St.IDLE
	state[B + C.F.GROUNDED] = 1
	for age in range(sequence.size() - 1, -1, -1):
		state[B + C.F.ULT_T] = sequence.size() - age
		state[B + C.F.ULT_STAGE] = Arts.stage_at("annemarie", age)
		state[B + C.F.ULT_AGE] = age
		actor.tick(state, B, {}, kit)
		actor.frame(1.0 / C.TICK_RATE, Vector2.ZERO, {}, 0.0)
		_check_painted("twin_tempest")
		check(actor.frame_index == sequence[age], "rollback matches preview at %d" % age)
	state[B + C.F.ULT_T] = 0
	actor.tick(state, B, {}, kit)
	actor.frame(1.0 / C.TICK_RATE, Vector2.ZERO, {}, 0.0)
	check(actor.weapon.visible and actor.weapon._weapon_id == "longbow", "cast restores guest bow")
	actor.setup("noel")
	actor.preview_ultimate("annemarie")
	actor._process(1.0)
	check(actor.weapon.visible and actor.weapon._weapon_id == "fans" and not actor.current_frame().baked_weapon,
		"borrowed Tempest retains body and draws procedural fans")
