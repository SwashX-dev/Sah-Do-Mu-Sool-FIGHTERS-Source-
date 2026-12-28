extends SceneTree
## Exercises the compiled match loadout, the displayed frame, HUD, effects and results together.

const C = preload("res://Scripts/sim/sim_const.gd")
const View = preload("res://Scripts/match/match_view.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Callout = preload("res://Scripts/match/ultimate_callout.gd")
const STANCES := {"traditional": ["idle", 0], "relaxed": ["idle", 5], "aggressive": ["light1", 0], "defensive": ["block", 0]}
const BANNERS := ["studio", "crimson", "dragon", "midnight"]
const EFFECTS := ["ink", "embers", "lotus", "frost"]
const WEAPONS := ["wood_staff", "batons", "reinforced", "practice_sword"]
var failures := 0
var checks := 0
var content: Node


func _initialize() -> void:
	create_timer(90.0).timeout.connect(func() -> void:
		push_error("MATCH112 presentation test timed out")
		quit(1))
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)


func _build(ids: Array, bonuses: bool, training := false) -> View:
	var players: Array = []
	for i in ids.size():
		var gear := {"banner": BANNERS[i % 4], "animation": STANCES.keys()[i % 4], "victory": "bow" if i % 2 == 0 else "confident",
			"effect": EFFECTS[i % 4], "outfit": "tank", "attribute": "endurance", "weapon": WEAPONS[i % 4], "style": "aggressive"}
		players.append({"name": str(ids[i]).capitalize(), "kind": "human", "char": ids[i], "rarity": "uncommon", "gear": gear, "local_slot": i})
	var view := View.new()
	view.setup({"players": players, "mode": "training" if training else "local", "arena": "dojo",
		"stocks": 3, "seed": 211, "time": 180, "bonuses": bonuses, "ultimates": not training})
	view.input_override = func(_t: int, sim: RefCounted) -> PackedInt32Array:
		var inputs := PackedInt32Array()
		inputs.resize(sim.loadouts.size())
		return inputs
	root.add_child(view)
	view.set_physics_process(false)
	view.set_process(false)
	view._controls = null
	view._audio = null
	view.fx.density = 1.0
	return view


func _poses(f: Fighter, kit: Dictionary) -> void:
	var state := PackedInt64Array()
	state.resize(C.F.SIZE)
	state[C.F.FACING] = 1
	state[C.F.GROUNDED] = 1
	state[C.F.STAMINA] = kit.stamina_max
	var gear := f.gear.duplicate(true)
	for stance: String in STANCES:
		gear.animation = stance
		f.set_gear(gear)
		f.tick(state, 0, {}, kit)
		f.frame(0.0, Vector2.ZERO, {}, 0.0)
		var frame := f.current_frame()
		check([frame.pose_id, frame.pose_index] == STANCES[stance], f.char_id + " " + stance)
		check(frame.get("outfit_id") == "tank" and f.rarity_id == "uncommon", f.char_id + " outfit and rarity " + stance)
	state[C.F.WEAPON] = 1
	state[C.F.STATE] = C.St.VICTORY
	state[C.F.STATE_T] = 115
	for finish: String in ["bow", "confident"]:
		gear.victory = finish
		f.set_gear(gear)
		f.tick(state, 0, {}, kit)
		f.frame(0.0, Vector2.ZERO, {}, 0.0)
		var frame := f.current_frame()
		var salute := f.char_id in ["owen", "nolan"]
		var expected := (3 if salute else 2) if finish == "bow" else (2 if salute else (1 if f.char_id == "jonathan" else 3))
		check(not f.weapon.visible and frame.pose_id == "victory" and frame.pose_index == expected, f.char_id + " " + finish)
		check(frame.get("outfit_id") == "tank", f.char_id + " finish outfit")
		if salute:
			check((f._bow_angle > 0.45) == (finish == "bow"), f.char_id + " bends only for a bow")
	state[C.F.STATE] = C.St.DEFEAT
	f.tick(state, 0, {}, kit)
	f.frame(0.0, Vector2.ZERO, {}, 0.0)
	check(not f.weapon.visible and f.current_frame().pose_id == "defeat", f.char_id + " weapon stowed on defeat")
	f.set_gear(kit.gear)


func _match(ids: Array, bonuses: bool) -> void:
	var view := _build(ids, bonuses)
	var untouched := view.sim.save_state()
	var original := view.cfg.duplicate(true)
	for i in ids.size():
		var f := view.fighters[i]
		var kit := view.sim.loadouts[i]
		var plate: Control = view.hud._plates[i]
		check(f.gear == kit.gear and f.gear.has("weapon") == bonuses, f.char_id + " effective gear")
		check(plate._weapon_kind == kit.weapon.kind and not f.weapon.visible, f.char_id + " pickup type and unarmed start")
		check(plate._banner.get("id") == BANNERS[i % 4], f.char_id + " live banner")
		check(view.ultimate_fx._effects[i] == EFFECTS[i % 4], f.char_id + " equipped effect")
		view.fx.clear()
		view.ultimate_fx.present_event([C.Ev.ULTIMATE, i, 0, 0, 60], untouched)
		var particles := 0
		for layer in view.fx.layers:
			particles += layer.parts.size()
		check(particles > 0, f.char_id + " confirmed activation accent")
		view.fx.clear()
		view.fx.density = 0
		view.ultimate_fx.present_event([C.Ev.ULTIMATE, i, 0, 0, 60], untouched)
		check(view.fx.layers.all(func(layer: Node2D) -> bool: return layer.parts.is_empty()), f.char_id + " particle-off")
		view.fx.density = 1
		_poses(f, kit)
	check(view.sim.save_state() == untouched and view.cfg == original, "presentation does not change gameplay or configuration")
	var result := view._make_result("stocks", 0)
	var screen: Control = load("res://UI/Screens/results.gd").new()
	root.add_child(screen)
	screen.enter({"cfg": view.cfg, "result": result})
	for i in ids.size():
		check(screen._table.banner_item(i).get("id") == BANNERS[i % 4], str(ids[i]) + " final banner")
	check(screen._finisher != null and screen._finisher.gear == view.gear[0], "winning pose uses match equipment")
	result.players[0].gear.clear()
	check(view.gear[0].has("banner"), "result has independent gear")
	screen.leave()
	screen.free()
	view.free()


func _training() -> void:
	var view := _build(["kaden", "kyle"], true, true)
	view.sim.S[C.H.PHASE] = C.Ph.FIGHT
	var transient := [C.F.AIR_SHOTS, C.F.OFFSTAGE, C.F.AERIAL_HIT, C.F.EVADED]
	for i in 2:
		for field: int in transient:
			view.sim.S[C.H.SIZE + i * C.F.SIZE + field] = 1
	view.reset_positions()
	for i in 2:
		for field: int in transient:
			check(view.sim.S[C.H.SIZE + i * C.F.SIZE + field] == 0, "training clears transient combat state")
	view._physics_process(1.0 / 60)
	var b := C.H.SIZE
	check(view.sim.S[b + C.F.ULT_METER] == 0, "disabled training ultimate stays empty")
	check(view.sim.S[b + C.F.STAMINA] == 1050 and is_equal_approx(view.player_info(0).stamina, 1.0), "training resets boosted stamina")
	view._on_event([C.Ev.WEAPON_BREAK, 0, 0, 0, 0, 0, 0])
	check(view.fx.fragments[0].on and not view.fx.fragments[0].metal, "Kaden's purchased staff breaks as wood")
	var f := view.fighters[0]
	f.set_gear({})
	var swords: Dictionary = content.loadout("kaden", "standard", false)
	var sample := view.sim.save_state()
	sample[b + C.F.WEAPON] = 1
	for age in 4:
		sample[b + C.F.DRAW_T] = C.DRAW_TICKS - age
		f.tick(sample, b, {}, swords)
		f.frame(1.0 / 60, Vector2.ZERO, {}, 0.0)
		check((f.anim == "crouch" and f.weapon.visible) if age < 3 else (f.anim == "draw" and not f.weapon.visible), "Kaden pickup tick %d" % age)
	view.free()


func _catalog() -> void:
	var base: Dictionary = content.loadout("kyle", "standard", false)
	var fighter := Fighter.new()
	root.add_child(fighter)
	fighter.preview_effects = false
	fighter.setup("kyle")
	for item: Dictionary in content.shop.items:
		var id := str(item.id)
		var category := str(item.category)
		if category == "token":
			continue
		var selection := {category: id}
		var owner := "kyle" if item.get("eligible", []).is_empty() else str(item.eligible[0])
		var kit: Dictionary = content.loadout(owner, "grandmaster" if owner == "mastergeorge" else "standard", false, selection)
		if owner != "kyle":
			var wrong: Dictionary = content.loadout("kyle", "standard", false, selection)
			check(not wrong.gear.has(category), "foreign mastery reward refused " + category + "/" + id)
		if category in ["skin", "outfit"] and fighter.char_id != owner:
			fighter.setup(owner, "grandmaster" if owner == "mastergeorge" else "standard")
		check(kit.gear.get(category) == id, "compiled " + category + "/" + id)
		if int(item.get("percent", 0)) > 0:
			var off: Dictionary = content.loadout("kyle", "standard", false, selection, false)
			check(kit.p != base.p and off.p == base.p, "bonus applied and suppressed " + category + "/" + id)
		if category == "skin":
			fighter.set_gear(kit.gear)
			fighter.preview_weapon()
			check(fighter.current_frame().get("weapon_skin") == id, "painted weapon skin " + id)
		elif category == "outfit":
			fighter.play("idle")
			fighter.set_gear(kit.gear)
			check(fighter.current_frame().get("outfit_id", "quarter_zip") == id, "outfit atlas " + id)
	fighter.free()


func _run() -> void:
	await process_frame
	content = root.get_node("Content")
	for size: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1080)]:
		for i in 6:
			var bounds: Rect2 = Callout.layout(size, i, 6).rect
			check(bounds.end.y <= size.y / 3.0, "six-player ultimate leaves the action visible")
	_catalog()
	_match(["kyle", "isaiah", "gavin", "noel", "logan", "kaden"], false)
	_match(["owen", "mason", "jonathan", "nolan"], true)
	_training()
	print("MATCH112 checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures > 0 else 0)
