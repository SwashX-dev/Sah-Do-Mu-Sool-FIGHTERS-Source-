extends SceneTree
## Run with the isolated project and Content autoload. All inks, grips,
## poses and HUD portraits are real game resources. No profile writes.
const Look = preload("res://Scripts/story/custom_look.gd")
const View = preload("res://Scripts/match/fighter_view.gd")
const Rig = preload("res://Scripts/match/custom_rig.gd")
const Art = preload("res://Scripts/match/custom_wardrobe.gd")
const Portrait = preload("res://Scripts/match/custom_portrait.gd")
const Weapon = preload("res://Scripts/match/equipped_weapon.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const HUD = preload("res://UI/hud/hud_plate.gd")
const Callout = preload("res://Scripts/match/ultimate_callout.gd")
const Ultimate = preload("res://Scripts/match/ultimate_fx.gd")
const Motion = preload("res://Scripts/match/custom_motion.gd")
var checked := 0
var bad := 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checked += 1
	if not condition:
		if bad < 12:
			push_error(label)
		bad += 1


func _run() -> void:
	quit(1)
	var custom := {"name":"Tester", "base":Look.RIG, "moveset":"kaden", "ultimate":"owen",
		"height_cm":173, "look":Look.original(), "gear":{}}
	var view := View.new()
	root.add_child(view)
	view.preview_effects = false
	view.setup(Look.RIG)
	view.set_custom(custom)
	var rig := view._custom_look.studio
	var hud := HUD.new()
	root.add_child(hud)
	var callout := Callout.new()
	root.add_child(callout)
	var players: Array[View] = [view]
	callout.setup(players)
	var portrait := Portrait.texture(custom)
	hud.setup({"char":Look.RIG,"custom":custom},Color.WHITE,3)
	check(portrait != null and portrait == hud._student and callout._icons[0] == portrait,"HUD and ultimate portraits")
	check(rig.atlas != null and rig.atlas.get_size() == Vector2(Rig.ATLAS_SIZE),"atlas size")
	check(not view.bank.anims.idle[0].has("original"),"shared bank is immutable")
	var first := rig.atlas
	for stance: String in Look.ORIGINAL_OPTIONS.stance:
		custom.look.stance = stance
		view.set_custom(custom)
		check(rig.atlas == first and rig.look.stance == stance,"stance uses live rig "+stance)
	var start := Time.get_ticks_usec()
	var pictures := {}
	for i in Look.ORIGINAL_OPTIONS.hair.size():
		var l := Look.original(Look.PRESETS.keys()[i%6])
		l.hair = Look.ORIGINAL_OPTIONS.hair[i]
		l.glasses = Look.ORIGINAL_OPTIONS.glasses[i%4]
		custom.look = l
		view.set_custom(custom)
		var icon := Portrait.texture(custom)
		check(icon != null and rig.atlas != null and (rig.atlas == first) == (i == 0),"reuse only unchanged art "+l.hair)
		var doc := Portrait.document(rig.art)
		pictures[doc.hash()] = true
		check(view._custom_look.eye_position(view).y < -116,"tracked face "+l.hair)
	check(pictures.size() == 25,"unique hair illustrations")
	print("25 full redraws + portraits (ms): ",(Time.get_ticks_usec()-start)/1000.0)
	var proof := Art.new(Look.original("Ember"),{})
	for key: String in Look.ORIGINAL_OPTIONS:
		if key in ["hand","stance","brow_sync","build"]:
			continue
		var words := {}
		for value: String in Look.ORIGINAL_OPTIONS[key]:
			var l := Look.original()
			l[key] = value
			proof = Art.new(l,{})
			var document := Rig.document(Rig.parts(proof)) + str(proof.face_scale())
			words[document.hash()] = true
		check(words.size() == Look.ORIGINAL_OPTIONS[key].size(),"visible independent choice "+key)
	check(root.get_meta(&"original_atlases").size() <= 8 and root.get_meta(&"original_portraits").size() <= 24,"bounded caches")
	view.set_gear({"outfit":"endless_master","badge":"og","hair":"braid"})
	check(rig.art.motif == 43 and rig.art.badge == "og" and rig.art.l.hair == "braided","earned appearance")
	view.set_gear({})
	view.set_custom({"name":"Rin","look":Look.original("Ember"),"height_cm":169})
	var n := 0
	for anim: String in view.bank.anims:
		if anim in ["armed","armed_run","draw"]:
			continue
		check(anim == "idle" or Motion.CLIPS.has(anim),"animation "+anim)
		for i in view.bank.anims[anim].size():
			view.anim = anim
			view.frame_index = i
			view._stride = i
			view._present(1.0/60,Vector2.ZERO,Vector2.ZERO)
			n += 1
			var ok := rig.layers.size() >= 14 and rig.space.is_finite()
			for part: Array in rig.layers:
				var matrix: Transform2D = part[1]
				ok = ok and matrix.is_finite() and absf(matrix.determinant()) > 0.001
			check(ok and rig.eye.is_finite(),"%s/%d" % [anim,i])
	print("poses: ",n)
	for f in [1.0,-1.0]:
		view.facing = f
		for weapon: String in Weapon.WEAPON_LENGTHS:
			view.set_gear({"weapon":weapon})
			for anim: String in ["idle","run","jump","block"]:
				view.preview_weapon(anim)
				for tick in 6:
					view._process(0.087)
					var held := not view.weapon._stowed and not view.weapon._planted
					var count := 2 if view.weapon._dual or view.weapon._two_handed or view.weapon._nocked else 1
					check(view.weapon.visible and (not held or rig.hands.size() == count),"equipped "+weapon+" "+anim)
					for j in rig.hands.size():
						var grip := view.weapon.grip_transform(j).origin
						var palm: Vector2 = rig.space*rig.hands[j][1].origin
						check(grip.distance_to(palm)<0.01,"grip "+weapon+" "+anim)
	view.set_gear({})
	var content := root.get_node("Content")
	_attacks(view,rig,content)
	for id: String in content.character_ids():
		view.preview_ultimate(id)
		for tick in 9:
			view._process(0.18)
			check(view._custom_look.studio == rig and rig.layers.size() >= 14 and rig.space.is_finite(),"ultimate "+id)
	view.setup(Look.RIG)
	check(view._custom_look.studio == null and view._body.material == view._mat,"legacy view restored")
	view.free()
	hud.free()
	callout.free()
	print("Custom Base sprites: %d/%d checks passed" % [checked-bad,checked])
	quit(1 if bad else 0)


func _attacks(view: View, rig: Rig, content: Node) -> void:
	var count := 0
	var state := PackedInt64Array()
	state.resize(C.F.SIZE)
	state[C.F.WEAPON] = 1
	state[C.F.STATE] = C.St.ATTACK
	for id: String in Weapon.WEAPON_LENGTHS:
		var worn := {"weapon":id}
		view.set_gear(worn)
		var kit: Dictionary = content.loadout(Look.RIG,"standard",false,worn)
		var sampled := 0
		for move: Dictionary in kit.moves:
			if not str(move.get("id","")).begins_with("weapon_") or move.get("hits",[]).is_empty():
				continue
			state[C.F.FACING] = 1 if sampled%2 else -1
			state[C.F.GROUNDED] = int(not str(move.id).contains("_air_"))
			var tick := int(move.hits[0].from)
			state[C.F.STATE_T] = tick
			state[C.F.MOVE_T] = tick
			view.tick(state,0,move,kit)
			view.frame(1.0/60.0,Vector2.ZERO,move,tick)
			check(view.weapon.visible and not rig.hands.is_empty(),id+" held at "+move.id)
			for j in rig.hands.size():
				var point: Vector2 = rig.space*rig.hands[j][1].origin
				check(point.distance_to(view.weapon.grip_transform(j).origin)<0.01,id+" contact "+move.id)
			sampled += 1
		check(sampled > 0,"sampled weapon attacks "+id)
		count += sampled
	view.set_gear({})
	print("weapon contacts: ",count)
