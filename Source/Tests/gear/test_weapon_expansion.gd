extends SceneTree
## Roster × equipment matrix. Uses the compiled gameplay clocks and the actual
## sprite banks. Optional fighter IDs restrict the suite for art iteration.
const Weapon = preload("res://Scripts/match/equipped_weapon.gd")
const Grips = preload("res://Scripts/match/weapon_grips.gd")
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Kit = preload("res://Scripts/sim/loadout.gd")
const Moves = preload("res://Scripts/sim/weapon_moves.gd")
const Marks = preload("res://Scripts/match/match_marks.gd")
const IDS := ["gavin","isaiah","jonathan","kaden","kyle","logan","mason","noel","nolan","owen",
	"jovanni","natalie","annemarie","younggeorge","mastergeorge"]
var failed := 0
var passed := 0
var attacks := 0
var contacts := 0
var weapon: Weapon
var bank: Dictionary
var gear := {}
var name_tag := ""


class Floor extends Node2D:
	func _draw() -> void:
		for item: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://Data/weapons.json")).weapons:
			Marks.weapon(self,Vector2(120,120),0,1,1,item.kind,"",{"weapon":item.id,"skin":"imperial_gold"})


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, msg: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		if failed < 65:
			print("FAIL ", name_tag, " ", msg)


func run() -> void:
	await process_frame
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Data/weapons.json"))
	var curves: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Data/stat_curves.json"))
	var masks: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Skins.MASKS)).atlases
	var floor_display := Floor.new()
	root.add_child(floor_display)
	weapon = Weapon.new()
	root.add_child(weapon)
	var args := OS.get_cmdline_user_args()
	for id: String in IDS:
		if not args.is_empty() and id not in args:
			continue
		var dir := Bank.directory(id)
		var ch: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/character.json"))
		name_tag = id
		check(FileAccess.file_exists(dir+"/sprites/sprites.json"),"installed sprite bank")
		bank = Bank.get_bank(id)
		weapon.configure(id,ch.height_cm)
		weapon.configure_frames(bank)
		weapon.visible = true
		check(weapon.loadout_id() == Kit.default_weapon(id,catalog),"signature matches simulation")
		if id in Weapon.CASTS:
			check(weapon.uses_painted_poses() and bank.anims.has_all(["draw","armed","armed_run"]),"painted signature")
			var art_mask: Dictionary = masks.get(dir+"/sprites/weapon.webp",{})
			check(not art_mask.get("runs",[]).is_empty(),"signature material mask")
		check(Skins.palette("mastery_"+id).size() == 5,"mastery finish")
		for anim: String in ["idle","walk","run","block","land","jump","light1","grab","throw_u","air_b","air_d"]:
			for f in Bank.resolve(bank,anim).size():
				var pair := Grips.sample(id,anim,f,bank)
				check(pair.size() == 2 and pair[0].is_finite() and pair[1].is_finite(),"%s/%d sockets" % [anim,f])
		for item: Dictionary in catalog.weapons:
			name_tag = id + "/" + item.id
			gear = {"weapon":item.id,"skin":"midnight_obsidian","trail":"comet"}
			var loadout := Kit.compile(ch, {}, {}, curves, false, gear)
			weapon.configure_gear(loadout.gear)
			weapon.set_loadout(loadout.weapon.id)
			check(weapon.loadout_id() == item.id,"selected model matches compiled kit")
			check(weapon._dual == (item.id in ["dual_swords","fans","batons"]),"piece count")
			if item.id in Weapon.FLOOR:
				pickup(id)
			for attack: String in Moves.ATTACKS:
				var move: Dictionary = loadout.moves[loadout.move_index["weapon_"+attack]]
				test_attack(id,move)
		for cast: String in Weapon.CASTS:
			weapon.set_ultimate(cast,96)
			weapon.sample({},96,"light1",1,3,1.6)
			check(weapon._weapon_id == Weapon.SIGNATURE[cast] and not weapon._stowed,cast+" cast carries signature")
			weapon.set_ultimate("",0)
			check(weapon._weapon_id == gear.weapon,"cast restores equipment")
		print("Tested ",id," through ",attacks," attacks")
		await process_frame
	check(attacks > 0,"attack matrix nonempty")
	weapon.free()
	floor_display.free()
	Bank.clear()
	Skins.clear()
	print("test_weapon_expansion: %d attacks, %d contacts, %d passed, %d failed" % [attacks,contacts,passed,failed])
	quit(1 if failed else 0)


func body(frame: Dictionary, side: float) -> Transform2D:
	return Transform2D(0, Vector2(side,1.0)/float(bank.ppu),0,Vector2.ZERO) * Transform2D(0,-frame.pivot)


func pickup(id: String) -> void:
	var at := Vector2(47,0)
	for side: float in [-1.0,1.0]:
		var pose := weapon.pickup_pose(0)
		var frame: Dictionary = Bank.resolve(bank,pose.anim)[pose.index]
		weapon.sample({},0,pose.anim,pose.index,0,0,true)
		weapon.present(body(frame,side),frame,bank.ppu,Vector2.ZERO,side,1.0/60,false)
		weapon.pickup_from(at,0)
		var marks: Array = Weapon.FLOOR[gear.weapon]
		for i in marks.size():
			var piece := weapon.grip_transform(i)
			var mark: Vector3 = marks[i if side > 0 else marks.size()-1-i]
			check(piece.origin.distance_to(at+Vector2(mark.x,mark.y))<0.1 and absf(angle_difference(piece.x.angle(),mark.z))<0.001, id+" floor registration")


func test_attack(id: String, move: Dictionary) -> void:
	attacks += 1
	var is_shot: bool = move.extra.has("projectile")
	var release := int(move.extra.projectile.at) if is_shot else -1
	var tilt := deg_to_rad(23.0) if move.extra.get("aim",{}).get("tilt",0)>0 else 0.0
	var side := -1.0 if attacks%2 else 1.0
	var opened := false
	var drew := false
	var contact := false
	var nearest := PackedFloat32Array()
	nearest.resize(move.hits.size())
	nearest.fill(INF)
	var max_pull := 0.0
	var first_span := INF
	var last_span := 0.0
	weapon.set_aim(tilt)
	for tick in int(move.total):
		var index := 0
		for key: Array in move.keys:
			if key[0] <= tick:
				index = key[1]
		var pose := weapon.draw_pose(move.anim,index,move,tick)
		var seq := Bank.resolve(bank,pose.anim)
		var frame: Dictionary = seq[posmod(pose.index,seq.size())]
		weapon.sample(move,tick,pose.anim,pose.index,0,tick/60.0)
		weapon.present(body(frame,side),frame,bank.ppu,Vector2.ZERO,side,1.0/60.0,false)
		check(not weapon._stowed and weapon.grip_transform().is_finite(),move.id+" attached")
		if not weapon._stowed:
			for hand in (2 if weapon._dual or weapon._two_handed else 1):
				var dist: float = weapon._grip[hand].distance_to(weapon._painted_grip[hand])
				check(dist < (16.01 if weapon.bends_arms() else 0.1), move.id+" wrist")
		if gear.weapon == "spear" and weapon._two_handed:
			var support: Vector2 = weapon._grip[0]-weapon._grip[1]
			check(absf(support.cross(Vector2.from_angle(weapon._angle[0])))<0.15,move.id+" coaxial spear grips")
		if gear.weapon == "fans":
			opened = opened or maxf(weapon._fan[0],weapon._fan[1])>=0.95
			if move.id == "weapon_light1":
				check(weapon._fan[1]<0.01,"rear fan remains closed")
			if move.id == "weapon_light2":
				check(weapon._fan[0]<0.01,"lead fan remains closed")
		if is_shot:
			if tick >= int(move.extra.bow.draw) and tick < release:
				check(weapon._nocked and weapon._two_handed,move.id+" visible nock")
				var axis := Vector2(move.extra.projectile.vx,move.extra.projectile.vy).rotated(tilt) * Vector2(side,1)
				check(absf(angle_difference(axis.angle(),weapon.grip_transform().x.angle())) < 0.001,move.id+" launch axis")
				drew = drew or weapon._pull > 0.0
				max_pull = maxf(max_pull,weapon._pull)
				var span: float = weapon._grip[0].distance_to(weapon._grip[1])
				first_span = minf(first_span,span)
				last_span = maxf(last_span,span)
			if tick >= release:
				check(not weapon._nocked,move.id+" single release")
		for h in move.hits.size():
			var hit: Dictionary = move.hits[h]
			if tick >= hit.from and tick <= hit.to:
				contact = contact or weapon._active[0] or weapon._active[1]
				var box := Rect2(hit.box[0],hit.box[1],hit.box[2],hit.box[3])
				for i in (2 if weapon._dual else 1):
					var axis := Vector2.from_angle(weapon._angle[i])
					var grip: Vector2 = weapon._grip[i]
					for j in 17:
						var p := grip + axis*weapon.tip_distance(i)*j/16.0
						nearest[h] = minf(nearest[h],p.distance_to(p.clamp(box.position,box.end)))
	if is_shot:
		check(drew and max_pull > 0.98,move.id+" reaches full draw")
		check(last_span-first_span>1.0,move.id+" drawing hand travels")
	if not move.hits.is_empty():
		check(contact,move.id+" weapon active on impact")
		for h in nearest.size():
			contacts += 1
			check(nearest[h] < 6, "%s misses active box %d by %.1f" % [move.id,h,nearest[h]])
	if gear.weapon == "fans":
		check(opened and maxf(weapon._fan[0],weapon._fan[1])<0.01,move.id+" opens and closes")
