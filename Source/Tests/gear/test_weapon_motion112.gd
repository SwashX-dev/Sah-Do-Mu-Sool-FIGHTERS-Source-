extends SceneTree
## Drives the real FighterView through every carried state and every weapon
## attack for all ten fighters, with signature and purchased weapons. Reads
## visuals only. Optional user args: fighter ids, and --dump for a pose log.

const View = preload("res://Scripts/match/fighter_view.gd")
const Weapon = preload("res://Scripts/match/equipped_weapon.gd")
const Grips = preload("res://Scripts/match/weapon_grips.gd")
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Loadout = preload("res://Scripts/sim/loadout.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const IDS := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan"]
const KITS := ["", "batons", "practice_sword", "wood_staff", "reinforced"]
# state, planned length, grounded
const HELD := {
	"hitstun": [C.St.HITSTUN, 14, 1], "tumble": [C.St.TUMBLE, 20, 0], "down": [C.St.DOWN, 10, 1],
	"getup": [C.St.GETUP, 18, 1], "roll": [C.St.ROLL, 27, 1], "spotdodge": [C.St.SPOTDODGE, 24, 1],
	"airdodge": [C.St.AIRDODGE, 24, 0], "crouch": [C.St.CROUCH, 6, 1], "block": [C.St.BLOCK, 8, 1],
	"land": [C.St.LAND, 8, 1], "air": [C.St.AIR, 26, 0], "run": [C.St.RUN, 20, 1], "walk": [C.St.WALK, 20, 1],
	"guardbreak": [C.St.GUARDBREAK, 30, 1], "grabbed": [C.St.GRABBED, 8, 1],
}
const WORN := {"grab_hold": [C.St.GRAB_HOLD, 10, 1], "ledge": [C.St.LEDGE, 10, 0], "ledge_climb": [C.St.LEDGE_CLIMB, 21, 1]}
var passed := 0
var failed := 0
var log_rows: Array = []
var dumping := false
var view: View
var state := PackedInt64Array()


func _initialize() -> void:
	create_timer(170.0).timeout.connect(func(): print("FAIL weapon motion timed out"); quit(2))
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		if failed <= 60:
			print("FAIL ", what)


func json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://" + path))


func run() -> void:
	await process_frame
	var chosen: Array = []
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--dump":
			dumping = true
		elif arg in IDS:
			chosen.append(arg)
	var curves := json("Data/stat_curves.json")
	for id: String in (IDS if chosen.is_empty() else chosen):
		var ch := json("Characters/%s/character.json" % id.capitalize())
		view = View.new()
		root.add_child(view)
		view.setup(id)
		view.set_process(false)
		view.enter_match(null)
		sockets(id)
		for kit: String in KITS:
			var gear := {} if kit.is_empty() else {"weapon": kit}
			var loadout := Loadout.compile(ch, {}, {}, curves, false, gear)
			view.set_gear(gear)
			for label: String in HELD:
				carried(id, kit, label, HELD[label], loadout, true)
			for label: String in WORN:
				carried(id, kit, label, WORN[label], loadout, false)
			for i in 14:
				attack(id, kit, loadout.moves[int(loadout.move_index["weapon_light1"]) + i], loadout)
		view.free()
	pickups()
	kaden_mask()
	if dumping:
		var out := FileAccess.open("user://weapon_motion112.json", FileAccess.WRITE)
		out.store_string(JSON.stringify(log_rows))
		out.close()
		print("DUMP ", ProjectSettings.globalize_path("user://weapon_motion112.json"))
	Skins.clear()
	Bank.clear()
	print("Elapsed %.1f s" % (Time.get_ticks_msec() / 1000.0))
	print("test_weapon_motion112: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


## Every pose that carries a weapon needs hands located by eye.
func sockets(id: String) -> void:
	var bank: Dictionary = view.bank
	for anim: String in ["idle", "walk", "run", "crouch", "block", "jump", "djump", "fall", "land", "light1", "light2", "grab", "hold",
			"light_up", "light_down", "throw_f", "throw_u", "air_n", "air_f", "air_b", "air_u", "air_d", "hurt", "launch", "roll",
			"spotdodge", "airdodge", "down", "getup"]:
		check(Grips.verified(id, anim), "%s %s has measured hands" % [id, anim])
		for f in (bank.anims[anim] as Array).size():
			var pair := Grips.sample(id, anim, f, bank)
			var rect: Rect2 = bank.anims[anim][f].rect
			var box := Rect2(-(bank.anims[anim][f].pivot as Vector2) / float(bank.ppu), rect.size / float(bank.ppu)).grow(3.0)
			check(pair.size() == 2 and box.has_point(pair[0]) and box.has_point(pair[1]), "%s %s/%d hands lie on the drawing" % [id, anim, f])


func begin(grounded: int = 1) -> void:
	state = PackedInt64Array()
	state.resize(C.F.SIZE)
	state[C.F.FACING] = 1
	state[C.F.WEAPON] = 1
	state[C.F.GROUNDED] = grounded
	state[C.F.STATE] = C.St.IDLE


func step(id: String, kit: String, label: String, t: int, move: Dictionary, loadout: Dictionary) -> Dictionary:
	state[C.F.STATE_T] = t
	state[C.F.MOVE_T] = t
	state[C.F.X] += state[C.F.VX]
	view.tick(state, 0, move, loadout)
	view.frame(1.0 / 60.0, Vector2.ZERO, move, t)
	var w := view.weapon
	var row := {"id": id, "kit": kit, "label": label, "t": t, "anim": view.anim, "frame": view.frame_index, "baked": not w.visible,
		"stowed": w._stowed, "grip": w._grip.duplicate(), "angle": w._angle.duplicate(), "tip": w._tip.duplicate(),
		"active": w._active[0] or w._active[1], "slack": w._grip_slack[0].length()}
	if dumping:
		var r: Rect2 = view._cur.source_rect
		var log := row.duplicate()
		log.grip = [[w._grip[0].x, w._grip[0].y], [w._grip[1].x, w._grip[1].y]]
		log.merge({"path": view._cur.source_path, "rect": [r.position.x, r.position.y, r.size.x, r.size.y],
			"pivot": [view._cur.pivot.x, view._cur.pivot.y], "dual": w._dual, "short": w._short, "length": w._length})
		log_rows.append(log)
	return row


func carried(id: String, kit: String, label: String, spec: Array, loadout: Dictionary, held: bool) -> void:
	var name := "%s/%s %s" % [id, kit if kit != "" else "signature", label]
	begin()
	var last := {}
	for t in 8:
		last = step(id, kit, label + ":lead", t, {}, loadout)
	state[C.F.STATE] = spec[0]
	state[C.F.STATE_D] = spec[1]
	state[C.F.GROUNDED] = spec[2]
	if label in ["run", "walk"]:
		state[C.F.VX] = int(loadout.get("run", 2400)) / (1 if label == "run" else 3)
	var w := view.weapon
	for t in int(spec[1]):
		if label == "air":
			state[C.F.VY] = -900 + t * 80
		var now := step(id, kit, label, t, {}, loadout)
		if not now.baked:
			check(now.stowed != held, "%s stays %s at %d (%s/%d)" % [name, "in hand" if held else "at the hip", t, now.anim, now.frame])
			for i in (2 if w._dual else 1):
				var grip: Vector2 = now.grip[i]
				check(grip.is_finite() and is_finite(now.angle[i]) and float(now.tip[i]) > 0.0, name + " finite")
				if held and label not in ["run", "walk"]:
					# Pose sockets are the authority. Only a hip draw may travel.
					var socket := Grips.sample(id, now.anim, now.frame, view.bank)
					check(float(now.slack) > 0.0 or grip.distance_to(socket[i]) < 6.5, "%s hand %d leaves the weapon at %d by %.1f (%s/%d)" % [name, i, t, grip.distance_to(socket[i]), now.anim, now.frame])
				if not last.baked and not w._two_handed:
					var turn := absf(angle_difference(last.angle[i], now.angle[i]))
					check(turn < 1.75, "%s snaps %.2f rad at %d (%s/%d)" % [name, turn, t, now.anim, now.frame])
				if held and spec[2] == 1 and t > 5 and label in ["hitstun", "down", "getup", "roll", "spotdodge", "guardbreak", "grabbed"]:
					var tip_y := grip.y + sin(now.angle[i]) * float(now.tip[i])
					var butt := 16.0 if w._short else w._length - float(now.tip[i])
					var butt_y := grip.y - sin(now.angle[i]) * butt
					check(maxf(tip_y, butt_y) < 9.0, "%s sinks %.1f below the floor at %d (%s/%d)" % [name, maxf(tip_y, butt_y), t, now.anim, now.frame])
			if not last.baked and last.stowed != now.stowed:
				var hip: Vector2 = now.grip[0]
				check(float(now.slack) > 0.0 and hip.distance_to(last.grip[0]) < 90.0, name + " eases between hand and hip")
		last = now


func attack(id: String, kit: String, move: Dictionary, loadout: Dictionary) -> void:
	var name := "%s/%s %s" % [id, kit if kit != "" else "signature", move.id]
	begin(0 if str(move.id).contains("_air_") else 1)
	var last := {}
	for t in 6:
		last = step(id, kit, str(move.id) + ":lead", t, {}, loadout)
	state[C.F.STATE] = C.St.ATTACK
	var turned := 0.0
	var poses := {}
	var w := view.weapon
	var closest: Array = []
	for hit: Dictionary in move.hits:
		closest.append(INF)
	for t in int(move.total):
		var now := step(id, kit, move.id, t, move, loadout)
		poses["%s/%d" % [now.anim, now.frame]] = true
		check(now.baked or not now.stowed, "%s keeps the weapon drawn at %d" % [name, t])
		if now.baked and id == "kaden" and move.id in ["weapon_air_b", "weapon_air_u", "weapon_air_f"]:
			var hit: Dictionary = move.hits[0]
			if t >= int(hit.from) and t <= int(hit.to):
				var box := Rect2(float(hit.box[0]), float(hit.box[1]), float(hit.box[2]), float(hit.box[3]))
				var crosses := false
				for line: Array in view.current_frame().get("weapon_lines", []):
					var a := view._xf * Vector2(line[0][0], line[0][1])
					var b := view._xf * Vector2(line[1][0], line[1][1])
					for j in 17:
						crosses = crosses or box.has_point(a.lerp(b, j / 16.0))
				check(crosses, "%s visible blade enters the active box at %d" % [name, t])
				if move.id == "weapon_air_f":
					check(view._far_arm.visible, "Flying Crosscut keeps the far grip connected")
		elif not now.baked:
			for i in (2 if w._dual else 1):
				var grip: Vector2 = now.grip[i]
				var anim: String = now.anim
				var socket := Grips.sample(id, anim, now.frame, view.bank)
				check(grip.distance_to(socket[i]) < 6.5, "%s hand %d off by %.1f at %d (%s/%d)" % [name, i, grip.distance_to(socket[i]), t, anim, now.frame])
				if not last.baked:
					turned += absf(angle_difference(last.angle[i], now.angle[i]))
			for h in move.hits.size():
				var hit: Dictionary = move.hits[h]
				if t >= int(hit.from) and t <= int(hit.to):
					var box := Rect2(float(hit.box[0]), float(hit.box[1]), float(hit.box[2]), float(hit.box[3]))
					for i in (2 if w._dual else 1):
						for k in 13:
							var p: Vector2 = now.grip[i] + Vector2.from_angle(now.angle[i]) * (float(now.tip[i]) * k / 12.0)
							closest[h] = minf(closest[h], p.distance_to(p.clamp(box.position, box.end)))
		last = now
	check(poses.size() >= 2, name + " changes body pose")
	for h in closest.size():
		if closest[h] == INF:
			continue
		check(turned > 0.25, "%s weapon swings (%.2f rad)" % [name, turned])
		check(closest[h] < 6.0, "%s weapon enters hit region %d (%.1f)" % [name, h, closest[h]])


## The catch must begin on the same pixels as MatchMarks.weapon, whichever way
## the fighter faces. The mark itself is never mirrored.
func pickups() -> void:
	var marks := {
		"batons": [Transform2D(-0.08, Vector2(-8, -5)), Transform2D(0.08, Vector2(8, -10))],
		"practice_sword": [Transform2D(0.0, Vector2(-27, -5))],
		"wood_staff": [Transform2D(0.0, Vector2(0, -4))],
		"": [Transform2D(PI * 0.5 - 0.17, Vector2(-19, -48)), Transform2D(PI * 0.5 + 0.17, Vector2(19, -48))]}
	var at := Vector2(23, -2)
	for id: String in ["kaden", "mason"]:
		for kit: String in marks:
			if id == "mason" and kit == "":
				continue
			var w := Weapon.new()
			root.add_child(w)
			w.configure(id, 186.0 if id == "kaden" else 135.0)
			var bank := Bank.get_bank(id)
			w.configure_frames(bank)
			w.configure_gear({"weapon": kit})
			w.visible = true
			for side: float in [1.0, -1.0]:
				var pose: Dictionary = bank.anims.land[0]
				var body := Transform2D(0.0, Vector2(side / float(bank.ppu), 1.0 / float(bank.ppu)), 0.0, Vector2.ZERO) * Transform2D(0.0, -(pose.pivot as Vector2))
				var before: Array = []
				for k in 15:
					w.sample({}, 0, "land", 0, 0, 0, true)
					w.present(body, pose, float(bank.ppu), Vector2.ZERO, side, 1.0 / 60.0, false)
					w.pickup_from(at, k / 13.0)
					var pieces: Array = []
					for i in (2 if w._dual else 1):
						pieces.append(w.grip_transform(i))
					if k == 0:
						for mark: Transform2D in marks[kit]:
							var best := INF
							for piece: Transform2D in pieces:
								# A staff is centred, so either end may lead.
								var off := (piece.origin - at).distance_to(mark.origin)
								var bend := absf(angle_difference(piece.x.angle(), mark.x.angle()))
								if kit == "wood_staff":
									bend = minf(bend, PI - bend)
								best = minf(best, off + bend * 60.0)
							check(best < 0.5, "%s %s starts on its floor mark facing %d (%.2f)" % [id, kit, side, best])
					elif not before.is_empty():
						for i in pieces.size():
							check((pieces[i] as Transform2D).origin.distance_to((before[i] as Transform2D).origin) < 62.0, "%s %s catch travels smoothly" % [id, kit])
					before = pieces
				check(w._pickup_weight >= 1.0, "%s %s catch completes" % [id, kit])
			w.free()


## The rising cut's lead blade must be fully covered by the skin mask.
func kaden_mask() -> void:
	var frame: Dictionary = Bank.get_bank("kaden").anims.weapon_light_up[1]
	var mask: Dictionary = json("Assets/Gear/weapon_masks.json").atlases["res://Characters/Kaden/sprites/weapon.webp"]
	var origin: Vector2 = (frame.source_rect as Rect2).position
	for spot: Vector2 in [Vector2(305, 50), Vector2(320, 37), Vector2(335, 25)]:
		var p := origin + spot
		var covered := false
		for row: Array in mask.runs:
			if int(row[0]) == int(p.y) and int(row[1]) <= p.x and p.x < int(row[1]) + int(row[2]):
				covered = true
		check(covered, "rising blade recolours at %s" % spot)
