extends SceneTree
## Match flow without a window: a full CPU match to a result, pause, forfeit, training tools, online session shape.

const C = preload("res://Scripts/sim/sim_const.gd")
const View = preload("res://Scripts/match/match_view.tscn")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const KEYS: Array[String] = ["name", "char", "rarity", "kos", "falls", "damage", "hits", "max_combo", "stocks"]
var failed := 0
var results: Array = []


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed += 1


func start(mode: String, kinds: Array, chars: Array = ["kyle", "kaden"], stocks: int = 1) -> Node2D:
	var mv: Node2D = View.instantiate()
	var pl: Array = []
	for i in kinds.size():
		pl.append({"name": "P%d" % (i + 1), "char": chars[i], "rarity": "standard", "kind": kinds[i], "local_slot": i})
	mv.call(&"setup", {"seed": 4, "arena": "dojo", "stocks": stocks, "time": 120, "balanced": false, "mode": mode, "difficulty": "hard", "players": pl})
	results.clear()
	mv.connect(&"finished", func(r: Dictionary) -> void: results.append(r))
	root.add_child(mv)
	mv.set_physics_process(false)
	mv.set_process(false)
	return mv


func run(mv: Node2D, ticks: int) -> int:
	for i in ticks:
		mv.call(&"_physics_process", 1.0 / 60.0)
		if i % 2 == 0:
			mv.call(&"_process", 1.0 / 30.0)
			(mv.get(&"fx") as Node).call(&"step", 1.0 / 30.0)
		if not results.is_empty():
			return i
	return ticks


func _initialize() -> void:
	_run()


func _check_presentation(f: Fighter) -> void:
	var loadout: Dictionary = root.get_node(^"Content").call(&"loadout", f.char_id, f.rarity_id, false)
	var s := PackedInt64Array()
	s.resize(C.F.SIZE)
	s[C.F.STATE] = C.St.LEDGE
	for side: int in [-1, 1]:
		s[C.F.FACING] = side
		f.tick(s, 0, {}, loadout)
		f.frame(1.0 / 60.0, Vector2.ZERO, {}, 0.0)
		if f._ledge_grip.is_finite():
			var corner := Vector2(side * float(loadout["half_w"]) / C.SUB, -float(loadout["height_px"]))
			check((f._xf * f._ledge_grip).distance_to(corner) < 0.01, "%s grips ledge facing %d" % [f.char_id, side])
	s[C.F.STATE] = C.St.SPOTDODGE
	s[C.F.INVULN] = 6
	f.tick(s, 0, {}, loadout)
	f.frame(1.0 / 60.0, Vector2.ZERO, {}, 0.0)
	var pulse: Color = f._mat.get_shader_parameter(&"flash")
	check(pulse.a > 0.0 and pulse == f._belt_mat.get_shader_parameter(&"flash"), "%s belt follows dodge" % f.char_id)
	s[C.F.STATE] = C.St.HITSTUN
	s[C.F.INVULN] = 0
	s[C.F.HITSTUN] = 21
	f.tick(s, 0, {}, loadout)
	f.on_hit(Vector2.RIGHT, 0.3, Color.WHITE, f.height * 0.9)
	var high := f.frame_index
	f.frame(1.0 / 60.0, Vector2.ZERO, {}, 0.0)
	pulse = f._mat.get_shader_parameter(&"flash")
	check(pulse.a > 0.0 and pulse == f._belt_mat.get_shader_parameter(&"flash"), "%s belt follows hit" % f.char_id)
	s[C.F.HITSTUN] = 2
	f.tick(s, 0, {}, loadout)
	check(f.frame_index == high, "%s keeps the hurt pose through the hit" % f.char_id)
	f.on_hit(Vector2.RIGHT, 0.3, Color.WHITE, f.height * 0.3)
	check(f.frame_index != high, "%s responds differently to a lower hit" % f.char_id)


func _check_weapon_poses(f: Fighter) -> void:
	var kit: Dictionary = root.get_node(^"Content").call(&"loadout", f.char_id, f.rarity_id, false)
	var s := PackedInt64Array()
	s.resize(C.F.SIZE)
	s[C.F.WEAPON] = 1
	s[C.F.GROUNDED] = 1
	s[C.F.FACING] = 1
	s[C.F.DRAW_X] = 60 * C.SUB
	var clips: Dictionary = f.bank.anims
	if not clips.has_all(["draw", "armed", "armed_run"]):
		check(false, "%s missing painted weapon poses" % f.char_id)
		return
	var seen := {}
	var clean := true
	for i in 90:
		s[C.F.DRAW_T] = maxi(C.DRAW_TICKS - i, 0)
		f.tick(s, 0, {}, kit)
		f.frame(1.0 / 60, Vector2.ZERO, {}, 0.0)
		if i >= 3:
			clean = clean and not f.weapon.visible and f.anim in ["draw", "armed"]
			seen[f.anim + str(f.frame_index)] = true
	check(clean and seen.size() == clips.draw.size() + clips.armed.size(), "%s draws and holds a single painted weapon set" % f.char_id)
	s[C.F.STATE] = C.St.RUN
	var carried := {}
	for i in 90:
		s[C.F.X] += 7 * C.SUB
		s[C.F.VX] = 7 * C.SUB
		if i == 45:
			s[C.F.FACING] = -1
		f.tick(s, 0, {}, kit)
		f.frame(1.0 / 60, Vector2(s[C.F.X] / float(C.SUB), 0), {}, 0.0)
		clean = clean and not f.weapon.visible and f.anim == "armed_run"
		carried[f.frame_index] = true
	check(clean and carried.size() == clips.armed_run.size(), "%s carries through every running pose and a turn" % f.char_id)
	s[C.F.STATE] = C.St.ATTACK
	var attack: Dictionary = kit.moves[kit.move_index.weapon_light1]
	s[C.F.MOVE] = kit.move_index.weapon_light1
	s[C.F.MOVE_T] = int(attack.hits[0].from)
	f.tick(s, 0, attack, kit)
	f.frame(1.0 / 60, Vector2.ZERO, attack, s[C.F.MOVE_T])
	# Kaden's strikes are painted together with both swords, so nothing is drawn over them.
	var painted := clips.has("weapon_light1") and f.anim == "weapon_light1" and not f.weapon.visible
	check(painted or f.weapon.visible and f.weapon.grip_transform().is_finite() and f.anim != "armed_run", "%s takes the weapon into a live strike" % f.char_id)
	s[C.F.STATE] = C.St.IDLE
	s[C.F.WEAPON] = 0
	f.tick(s, 0, {}, kit)
	f.frame(1.0 / 60, Vector2.ZERO, {}, 0.0)
	check(not f.weapon.visible and f.anim == "idle", "%s returns to the unarmed guard after discard" % f.char_id)


func _run() -> void:
	await process_frame
	var mv := start("solo", ["cpu", "cpu"])
	var seen := {}
	mv.connect(&"match_event", func(e: Array) -> void: seen[e[0]] = int(seen.get(e[0], 0)) + 1)
	run(mv, 8400)
	check(results.size() == 1, "a one-stock CPU match ends with exactly one result")
	if results.size() == 1:
		var r: Dictionary = results[0]
		var ok: bool = r.has_all(["mode", "winner", "local_slot", "duration_ticks", "reason", "difficulty", "players"])
		for p: Dictionary in r["players"]:
			ok = ok and p.has_all(KEYS)
		check(ok and str(r["reason"]) in ["stocks", "time"], "result has every contract field: winner %s, %d ticks, %s" % [r["winner"], r["duration_ticks"], r["reason"]])
	check(int(seen.get(C.Ev.HIT, 0)) > 0 and int(seen.get(C.Ev.COUNTDOWN, 0)) == 4, "events reach the HUD: %d hits" % int(seen.get(C.Ev.HIT, 0)))
	check(is_equal_approx(Engine.time_scale, 1.0), "slow motion is undone at the end")
	mv.free()

	mv = start("local", ["human", "human"])
	run(mv, 200)
	mv.call(&"set_paused", true)
	var t0: int = mv.get(&"sim").S[C.H.TICK]
	run(mv, 30)
	check(mv.get(&"sim").S[C.H.TICK] == t0, "pause stops the match")
	mv.call(&"set_paused", false)
	run(mv, 5)
	check(mv.get(&"sim").S[C.H.TICK] == t0 + 5, "resume continues it")
	mv.call(&"forfeit", 0)
	check(results.size() == 1 and results[0]["reason"] == "forfeit" and results[0]["winner"] == 1, "forfeit gives the other player the win")
	mv.free()

	mv = start("training", ["human", "cpu"], ["kaden", "noel"], 3)
	mv.set(&"input_override", Callable())
	run(mv, 190)
	mv.call(&"set_training_options", {"dummy": "jump", "infinite_health": true, "hitboxes": true, "unknown": 1})
	var b: int = C.H.SIZE + C.F.SIZE
	var high := 0
	for i in 120:
		run(mv, 1)
		high = maxi(high, -int(mv.get(&"sim").S[b + C.F.Y]))
	check(high > 40 * C.SUB, "training dummy jumps")
	mv.call(&"set_training", "dummy", "block")
	run(mv, 60)
	check(int(mv.get(&"sim").S[b + C.F.STATE]) == C.St.BLOCK, "training dummy blocks")
	var s: PackedInt64Array = mv.get(&"sim").save_state()
	s[b + C.F.DAMAGE] = 900
	s[b + C.F.X] = 0
	mv.get(&"sim").load_state(s)
	run(mv, 3)
	check(mv.get(&"sim").S[b + C.F.DAMAGE] == 0, "infinite health resets the percentage")
	var practice: RefCounted = mv.get(&"sim")
	practice.S[C.H.SIZE + C.F.ULT_METER] = 0
	run(mv, 1)
	check(practice.S[C.H.SIZE + C.F.ULT_METER] == C.ULT_MAX, "training refills the human ultimate")
	practice.S[b + C.F.MARK] = 1
	practice.S[C.H.SIZE + C.F.ULT_T] = 900
	practice.S[C.H.SIZE + C.F.ULT_STAGE] = 1
	practice.S[C.H.SIZE + C.F.ULT_METER] = 0
	mv.call(&"reset_positions")
	check(practice.S[b + C.F.MARK] == 0 and practice.S[C.H.SIZE + C.F.ULT_T] == 0 and practice.S[C.H.SIZE + C.F.ULT_STAGE] == 0, "training reset clears active effects")
	mv.call(&"set_training", "refill_ultimate", false)
	mv.call(&"reset_positions")
	run(mv, 1)
	check(practice.S[C.H.SIZE + C.F.ULT_METER] == 0, "training can return to normal meter gain")
	var sp: Array = mv.get(&"sim").arena["spawns"][1]
	check(mv.get(&"sim").S[b + C.F.X] == int(sp[0]) * C.SUB, "position reset")
	mv.free()

	# standalone previews for menus: every move of every character plays through and reports its end
	var played := 0
	var ended: Array = []
	for id: String in root.get_node(^"Content").call(&"character_ids"):
		var fv := Fighter.new()
		root.add_child(fv)
		fv.call(&"setup", id, "mythical")
		fv.connect(&"animation_finished", func(a: String) -> void: ended.append(a))
		for m: String in fv.get(&"def")["moves"]:
			fv.call(&"play_move", m)
			played += 1
			for i in 150:
				fv.call(&"_process", 1.0 / 60.0)
				if ended.size() == played:
					break
		_check_presentation(fv)
		_check_weapon_poses(fv)
		fv.free()
	check(played >= 69 and ended.size() == played, "preview plays all moves to the end: %d of %d" % [ended.size(), played])
	# The accelerated previews can enqueue many sounds in one frame. Let the mixer drain before teardown.
	root.get_node(^"AudioDirector").queue_free()
	await process_frame
	await create_timer(0.25).timeout
	quit(1 if failed > 0 else 0)
