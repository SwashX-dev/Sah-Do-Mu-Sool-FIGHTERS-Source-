extends SceneTree
## Exercise independently chosen moves on a single base rig. Every call here
## uses a private state vector, no controls, audio playback or player profile.

const C = preload("res://Scripts/sim/sim_const.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const Arrows = preload("res://Scripts/sim/arrows.gd")
const View = preload("res://Scripts/match/fighter_view.gd")
const Film = preload("res://Scripts/match/ultimate_fx.gd")
const Timeline = preload("res://Scripts/match/ultimate_timeline.gd")
const Aura = preload("res://Scripts/match/legacy_aura.gd")
const Fx = preload("res://Scripts/match/fx.gd")
const Camera = preload("res://Scripts/match/camera.gd")
const Plate = preload("res://UI/hud/hud_plate.gd")
var failures := 0
var checked := 0


class Arena:
	extends RefCounted
	var arena := {"solids": [[-600, 0, 1200, 100]], "platforms": [[-290, -180, 560]]}


func _initialize() -> void:
	create_timer(72).timeout.connect(func() -> void:
		push_error("FX200 timeout")
		quit(1))
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checked += 1
	if not ok:
		failures += 1
		push_error(label)
	print(("PASS " if ok else "FAIL ") + label)


func _run() -> void:
	await process_frame
	var parent := Node2D.new()
	root.add_child(parent)
	var effects := Fx.new()
	var camera := Camera.new()
	var overlay := CanvasLayer.new()
	parent.add_child(effects)
	parent.add_child(camera)
	parent.add_child(overlay)
	camera.setup([-1080, -720, 1080, 425])
	camera.set_process(false)
	effects.set_process(false)
	var ids := Timeline.LEGACY + ["owen"]
	var actors: Array[View] = []
	var loadouts: Array[Dictionary] = []
	var s := PackedInt64Array()
	s.resize(Arrows.offset(6) + Arrows.region_size(6))
	s[C.H.COUNT] = 6
	s[C.H.PHASE] = C.Ph.FIGHT
	for site: int in C.PICKUP_SLOTS:
		s[C.H.PICKUP_T + site] = -1
	var slot := Arrows.offset(6)
	s[slot + Arrows.A.LIVE] = 1
	s[slot + Arrows.A.KIND] = 1
	s[slot + Arrows.A.X] = 120 * C.SUB
	s[slot + Arrows.A.Y] = -230 * C.SUB
	s[slot + Arrows.A.VX] = -24 * C.SUB
	s[slot + Arrows.A.VY] = 4 * C.SUB
	s[slot + Arrows.A.AGE] = 3
	s[slot + Arrows.A.LIFE] = 55
	for i in 6:
		var id: String = ids[i]
		var f := View.new()
		f.slot = i
		parent.add_child(f)
		f.set_process(false)
		f.preview_effects = false
		f.setup("noel")
		var gear := {"weapon": "longbow", "effect": "aurora" if i % 2 else "sunburst", "knockout": ["petals", "nova", "frostburst"][i % 3]}
		var custom := {"name": "Player %d" % (i + 1), "base": "noel", "height_cm": 182, "moveset": "kaden", "ultimate": id, "gear": gear}
		f.set_gear(gear)
		f.set_custom(custom)
		f.preview_ultimate(id)
		f._process(0.41)
		check(f.char_id == "noel" and f.ultimate_id == id and f.display_name == custom.name and f.height == 182 and not f.is_grandmaster(), "custom %s stays on the selected body with no passive aura" % id)
		f.enter_match(effects)
		actors.append(f)
		var kit := {"id": "noel", "ultimate_id": id, "weapon": {"id": "longbow", "kind": "longbow"}, "gear": gear}
		loadouts.append(kit)
		var b := C.H.SIZE + i * C.F.SIZE
		s[b + C.F.STOCKS] = 3
		s[b + C.F.GROUNDED] = 1
		s[b + C.F.FACING] = -1 if i % 2 else 1
		s[b + C.F.X] = (i - 3) * 115 * C.SUB
		s[b + C.F.ULT_X] = s[b + C.F.X] + (160 * C.SUB if id == "annemarie" else 0)
		s[b + C.F.ULT_TARGET] = (i + 1) % 6
		var plate := Plate.new()
		parent.add_child(plate)
		plate.setup({"char": "noel", "custom": custom}, Color.WHITE, 3, i, {}, kit)
		plate.set_compact(true)
		plate.ability.set_state(0, 90, 20, 2)
		check(plate.ultimate_id == id and plate.ability._id == id and plate.player_name == custom.name and not plate.ability.active_title().is_empty(), "HUD binds %s to the custom name" % id)
	var film := Film.new()
	parent.add_child(film)
	film.setup(actors, effects, camera, overlay, false, Arena.new())
	film.set_loadouts(loadouts)
	var cues: Array = []
	film.cue.connect(func(sound: StringName, _p: Vector2, _level: float) -> void: cues.append(sound))
	var pose_ok := true
	for id: String in Timeline.LEGACY:
		for age in int(Arts.DURATION[id]):
			var stage := Arts.stage_at(id, age)
			var pose := Timeline.hero_pose(id, age, stage)
			if stage <= 0:
				pose_ok = pose_ok and pose.is_empty()
			else:
				pose_ok = pose_ok and not pose.is_empty() and pose == Timeline.hero_pose(id, age, stage)
				pose_ok = pose_ok and actors[0].bank.anims.has(pose.anim) and pose.frame >= 0 and pose.frame < actors[0].bank.anims[pose.anim].size()
				pose_ok = pose_ok and absf(pose.lean) <= 0.15 and (pose.shift as Vector2).length() <= 8.0
	check(pose_ok, "every phase seeks to an in-bounds painting, including Natalie's unlocked field")
	var before := JSON.stringify(loadouts)
	var immutable := true
	var weapons := true
	var restored := {}
	for age: int in [0, 12, 18, 21, 25, 36, 44, 55, 60, 61, 65, 74, 81, 90, 96, 103, 114, 120, 135, 147, 61]:
		s[C.H.TICK] = age
		for i in 6:
			var id: String = ids[i]
			var b := C.H.SIZE + i * C.F.SIZE
			s[b + C.F.ULT_AGE] = age
			s[b + C.F.ULT_T] = maxi(0, int(Arts.DURATION.get(id, 150)) - age)
			s[b + C.F.ULT_STAGE] = Arts.stage_at(id, age) if Arts.has(id) else 3
			if id == "mastergeorge":
				s[b + C.F.ULT_AUX] = Arts.wave_radius(age) * C.SUB
			var f := actors[i]
			f.tick(s, b, {}, loadouts[i])
			f.frame(1.0 / 60, Vector2(s[b + C.F.X] / float(C.SUB), 0), {}, 0)
			var armed := id in Timeline.LEGACY and s[b + C.F.ULT_T] > 0 and (id != "younggeorge" or age >= 90)
			weapons = weapons and f.weapon.visible == armed and f.weapon.loadout_id() == "longbow"
		var original := s.duplicate()
		film.sync(s, 0.5, false)
		film.project()
		immutable = immutable and original == s
		if age == 61:
			var sample := {"light": film._crimson, "motion": film.ambience_speed(), "age": film._strip.ages.duplicate(),
				"pose": actors[4].anim, "frame": actors[4].frame_index, "wave": film._ripple}
			if restored.is_empty():
				restored = sample
			else:
				check(sample == restored and sample.motion == 0 and sample.wave.z == Arts.wave_radius(61), "rewinding recreates impact hold and wavefront at identical radius")
		await process_frame
	check(weapons, "ultimate signature weapons override the bow only during their choreography")
	check(immutable and JSON.stringify(loadouts) == before and cues.is_empty(), "repeated snapshots leave loadouts, audio and simulation unchanged")
	check(film._arrows.size() == 1 and film._arrows[0].kind == "longbow" and film._arrows[0].vx < 0 and film._arrows[0].vy > 0, "a leftward descending longbow shot keeps its owner and velocity")
	for i in 5:
		check(film.present_event([C.Ev.ULTIMATE, i, 0, 0, 0, 0, 0], s) and film.present_event([C.Ev.ULT_IMPACT, i, 0, 0, -1, [5, 3, 5, 7, 0][i], 0], s), "confirmed %s cast and impact use cinematic events" % ids[i])
		film.present_event([C.Ev.KO, i, 0, 0, 0, i, 1], s)
	check(cues.has(&"ground_impact") and effects._made <= Fx.MAX_PARTICLES, "confirmed shockwave audio and pooled effects including purchased knockouts")
	camera.reduce_motion = true
	effects.density = 0
	effects.flash_scale = 0.35
	film.sync(s, 0.5, false)
	check(film._over.visible and not film._ghost.visible and not film._air.visible and camera._action_weight == 0, "accessible settings keep arrows and warnings without shake, afterimages or distortion")
	s[slot + Arrows.A.LIVE] = 0
	film.sync(s, 0, true)
	check(film._arrows.is_empty() and not film._over.visible and film._crimson == 0, "game set clears projectiles and cinematic light")
	var preview := View.new()
	parent.add_child(preview)
	preview.set_process(false)
	preview.preview_effects = false
	for id: String in Aura.TIERS:
		preview.setup("noel", id)
		preview._process(0.15)
		check(preview._aura.visible and preview._rar_level > 0, "%s trim enabled in selection" % id)
		await process_frame
	for id: String in Timeline.LEGACY:
		preview.setup(id)
		preview.preview_ultimate(id)
		var painted := not bool(preview.bank.placeholder)
		var final_age := int(Arts.LAST_CONTACT[id])
		for age: int in [0, 18, Arts.FIRST_CONTACT[id], final_age - 3, final_age, final_age + 9]:
			preview._solo_t = (float(age) + 0.1) / C.TICK_RATE
			preview._process(0.0)
			var painting := preview.current_frame()
			painted = painted and painting.get("pose_id") == preview.anim and painting.get("pose_index") == preview.frame_index and preview._xf.is_finite()
			await process_frame
		check(painted, "%s uses its own painted windup, contact and recovery" % id)
	preview.setup("mastergeorge", "standard")
	preview._process(0.15)
	check(preview.is_grandmaster() and preview.rarity_id == "grandmaster" and preview._aura.visible and not preview.bank.placeholder,
		"Master selection uses the Grandmaster sheet and permanent aura even on an ordinary rarity request")
	for clip: String in ["idle", "run", "jump", "light1", "victory"]:
		preview.play(clip)
		preview._process(0.22)
		check(preview._aura.visible and preview._body.visible and preview.current_frame().pose_id == clip, "Master keeps a visible body and aura during " + clip)
		await process_frame
	preview.preview_weapon()
	preview._process(0.3)
	check(preview._aura.visible and preview.anim == "armed" and preview.current_frame().get("baked_weapon", false) and not preview.weapon.visible, "Master's cane and aura coexist")
	preview.preview_ultimate()
	preview._process(0.92)
	check(preview._aura.visible and preview._aura_power() > 1.0, "formation intensifies the Grandmaster aura")
	preview._setting_changed("reduce_aura", true)
	check(preview.is_grandmaster() and preview._reduce_aura, "reduced aura preserves the Grandmaster identity")
	preview._process(0.2)
	await process_frame
	preview._setting_changed("reduce_aura", false)
	preview._process(0.2)
	await process_frame
	preview.play("idle")
	preview.set_custom({"name": "Custom", "ultimate": "mastergeorge"})
	check(not preview.is_grandmaster() and preview.rarity_id == "standard" and not preview._aura.visible, "custom Master body plus Master technique still has no permanent aura")
	parent.free()
	print("FX200 %d checks, %d failures" % [checked, failures])
	quit(1 if failures else 0)
