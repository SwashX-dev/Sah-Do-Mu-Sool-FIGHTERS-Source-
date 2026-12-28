extends SceneTree
## No renderer or save access: verifies painted timing against actual weapon
## moves, complete transition coverage, and stateless rollback selection.
const Pose = preload("res://Scripts/match/kaden_weapon_pose.gd")
const WeaponMoves = preload("res://Scripts/sim/weapon_moves.gd")
var failed := 0
var passed := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL ", label)


func run() -> void:
	var art: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Characters/Kaden/sprites/weapon.json"))
	var character: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Characters/Kaden/character.json"))
	var bank := {"anims": art.anims}
	var moves: Dictionary = WeaponMoves.for_fighter("kaden", character.moves)
	var original := JSON.stringify(moves)
	var source := JSON.stringify(bank)
	check(is_equal_approx(float(art.px_per_unit), 2.2), "PPU preserved")
	check(int(art.blade_cm) == 49, "short blade identity")
	var unique := {}
	for anim: String in art.anims:
		for f: Dictionary in art.anims[anim]:
			unique[str(f.source_pose)] = true
			check(f.get("baked_weapon", false), anim + " integrated weapon")
			check(f.get("weapon_grips", []).size() == 2 and f.get("weapon_lines", []).size() == 2, anim + " two measured grips/blades")
	check(unique.size() == 50, "50 unique paintings, including preserved draw/guard/run")
	for name: String in moves:
		var move: Dictionary = moves[name].duplicate(true)
		move["id"] = "weapon_" + name
		check(art.anims.has(move.id), name + " has dedicated full-body clip")
		var sampled := {}
		for tick in range(-2, int(move.total) + 6):
			var frame: Dictionary = Pose.select(bank, str(move.anim), 0, move, tick)
			check(frame.baked and frame.anim == move.id, name + " painted throughout")
			check(int(frame.index) >= 0 and int(frame.index) < art.anims[move.id].size(), name + " valid index")
			var active := false
			for hit: Dictionary in move.hits:
				active = active or (tick >= int(hit.from) and tick <= int(hit.to))
			if active:
				check(frame.index in [1, 4], name + " contact matches hit window")
			sampled[tick] = frame
		# Rewind and repeat ticks: no hidden interpolation or timer can drift.
		for tick in range(int(move.total) + 5, -3, -1):
			check(Pose.select(bank, str(move.anim), 0, move, tick) == sampled[tick], name + " rollback")
	for anim: String in Pose.MOTION:
		for i in range(4):
			var frame: Dictionary = Pose.select(bank, anim, i)
			check(frame.baked and frame.anim == Pose.MOTION[anim], anim + " integrated transition")
	for anim: String in ["draw", "armed", "armed_run"]:
		check(Pose.select(bank, anim, 0).baked, anim + " preserved")
	check(not Pose.select({}, "jump", 0).baked, "missing bank is safe")
	check(not Pose.select(bank, "special_s", 4, {"id":"special_s"}).baked, "unarmed special remains unchanged")
	check(JSON.stringify(moves) == original and JSON.stringify(bank) == source, "read-only moves and shared bank")
	print("test_kaden_painted.gd: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)
