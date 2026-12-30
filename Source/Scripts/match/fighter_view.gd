extends Node2D
## One fighter on screen. In a match, match_view drives it with tick() and frame(). In menus it runs on its own:
##   setup(char_id, rarity_id), play(anim, loop), play_move(move_id), set_player_color(color)
## The node's origin is the feet centre. 1 unit = 1 world px, so scale the parent for larger previews.

signal animation_finished(anim: String)

const C = preload("res://Scripts/sim/sim_const.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Belt = preload("res://Scripts/match/belt.gd")
const Weapon = preload("res://Scripts/match/equipped_weapon.gd")
const PaintedWeaponPose = preload("res://Scripts/match/kaden_weapon_pose.gd")
const Outfit = preload("res://Scripts/match/outfit.gd")
const LegacyGear = preload("res://Scripts/match/legacy_gear.gd")
const VictoryArt = preload("res://Scripts/match/legacy_victory.gd")
const OutfitMotion = preload("res://Scripts/match/outfit_motion.gd")
const WeaponSkin = preload("res://Scripts/match/weapon_skin.gd")
const UltimateTimeline = preload("res://Scripts/match/ultimate_timeline.gd")
const Aura = preload("res://Scripts/match/legacy_aura.gd")
const Appearance = preload("res://Scripts/match/custom_appearance.gd")
const Strokes = preload("res://Scripts/match/ultimate_strokes.gd")
const Expansion = preload("res://Scripts/match/ultimate_expansion.gd")
const Legacy = preload("res://Scripts/match/ultimate_legacy.gd")
const Fx = preload("res://Scripts/match/fx.gd")
const BODY_SHADER = preload("res://Scripts/match/fighter.gdshader")
const PAINTED_SHADER = preload("res://Scripts/match/painted_fighter.gdshader")
const BELT_SHADER = preload("res://Scripts/match/belt.gdshader")
const GHOST_SHADER = preload("res://Scripts/match/ghost.gdshader")
const PAD := 8.0
const GHOSTS := 7
# Distance between successive contacts of the same foot in body heights,
# forward lean at race pace (radians), and vertical hip travel in world px.
const GAIT := {
	"kyle": Vector3(1.53, 0.041, 4.0), "kaden": Vector3(1.68, 0.034, 5.0),
	"gavin": Vector3(1.44, 0.026, 3.2), "isaiah": Vector3(1.55, 0.042, 2.4),
	"logan": Vector3(1.57, 0.032, 4.2), "noel": Vector3(1.49, 0.023, 3.4),
	"jovanni": Vector3(1.68, 0.052, 4.7), "natalie": Vector3(1.57, 0.028, 3.2),
	"annemarie": Vector3(1.53, 0.033, 3.7), "younggeorge": Vector3(1.65, 0.037, 4.1),
	"mastergeorge": Vector3(1.58, 0.012, 2.4),
}
const RUN_ROWS := 16
const RUN_COLS := 15
const SPIN_WORDS: PackedStringArray = ["spin", "round", "crescent", "sweep", "hook", "turn", "wheel", "spiral", "heel kick"]
# Open both fans, alternate sweeps on the 14-tick gusts, lift on the
# burst at 114, then fold them in reverse before the cast releases.
const TEMPEST_POSES := [
	[0, 0], [6, 1], [12, 2], [18, 3], [23, 4], [26, 5], [30, 6], [37, 7],
	[44, 8], [51, 9], [58, 10], [65, 11], [72, 12], [79, 13], [86, 14],
	[93, 15], [100, 6], [106, 12], [114, 10], [121, 11], [129, 15],
	[137, 16], [142, 4], [148, 3], [154, 2], [160, 1], [165, 0],
]


class Canvas:
	extends Node2D
	var host: Node2D
	var part := &""

	func _draw() -> void:
		host.call(part, self)


class Ghost:
	extends RefCounted
	var frame: Dictionary
	var xf: Transform2D
	var t := 9.0
	var life := 0.2
	var col: Color


var char_id := ""
var ultimate_id := "":
	get:
		return char_id if ultimate_id.is_empty() else ultimate_id
var display_name := ""
var _custom := false
var _custom_look := Appearance.new()
var _solo_ultimate := false
var _intro_time := -1.0
var _reduce_aura := false
var _density := 1.0
var rarity_id := "standard"
var def: Dictionary = {}
var bank: Dictionary = {}
var gear: Dictionary = {}
var height := 170.0
var slot := -1
var player_color := Color(0.75, 0.8, 0.9)
var trail_color := Color.WHITE
## Shared effects node in a match. In menus one is created on demand when `preview_effects` is on.
var fx: Fx
var preview_effects := true
var show_marker := false
var show_shadow := true
var reflection := 0.0
var belt: Belt
var weapon: Weapon
var _draw_left := 0
var _floor_catch := false
var _draw_origin := Vector2.ZERO

# state read by match_view and the overlay
var anim := "idle"
var frame_index := 0
var facing := 1.0
var state := 0
var velocity := Vector2.ZERO
var hidden_body := false
var floor_y := INF
var floor_l := -INF
var floor_r := INF
var stamina := 1.0
var ledge_point := Vector2.ZERO

var _mat: ShaderMaterial
var _studio_mat := ShaderMaterial.new()
var _belt_mat: ShaderMaterial
var _ledge_grip := Vector2.INF
var _high_hurt_frame := 0
var _body: Canvas
var _far_arm: Canvas
var _aura: Canvas
var _shadow: Canvas
var _ghost_node: Canvas
var _front: Canvas
var _ghosts: Array[Ghost] = []
var _cur: Dictionary = {}
var _xf := Transform2D.IDENTITY
var _state_t := 0
var _prev_state := -1
var _move_t := 0
var _move_id := ""
var _smeared := {}
var _run_phase := 0.0
var _run_half := 0
var _last_x := 0
var _run_prev := 0.0
var _run_weight := 0.0
var _stride := 0.0
var _step_px := 0.0
var _hip_offset := Vector2.ZERO
var _arm_swing := Vector2.ZERO
var _running_mesh := false
var _bow_angle := 0.0
var _victory_time := 0.0
var _run_indices := PackedInt32Array()
var _run_vertices := PackedVector2Array()
var _run_uv := PackedVector2Array()
var _run_colors := PackedColorArray([Color.WHITE])
var _gait := Vector3.ZERO
var _ult_age := 0
var _ult_stage := 0
var _pose_angle := 0.0
var _pose_shift := Vector2.ZERO
var _idle_t := 0.0
var _air_anim := "jump"
var _air_t := 0
var _squash := 0.0
var _squash_v := 0.0
var _lean := 0.0
var _flash := 0.0
var _flash_col := Color.WHITE
var _shake := 0.0
var _shake_dir := Vector2.RIGHT
var _time := 0.0
var _ghost_t := 0.0
var _mote_t := 0.0
var _wisp_t := 0.0
var _rar_a := Color.WHITE
var _rar_b := Color.WHITE
var _rar_level := 0
var _fast := false
var _smoke := false
var _light := Color.WHITE
var _rim := Color(1.0, 0.86, 0.62, 0.2)
var _rim_dir := Vector2(-0.7, -0.7)
var _line_px := 1.25
var _line_strength := 0.55
var _high_contrast := false
var _reduce_flash := false
var _reduce_motion := false
var _hitlag := 0
var _tick := 0
var _invuln := 0
var _charge := 0.0
var _trail_on := false
var _trail_box := Rect2()
# standalone playback
var _solo := false
var _solo_weapon := false
var _preview_attack: Dictionary = {}
var _solo_anim := "idle"
var _solo_loop := true
var _solo_finished := false
var _solo_move: Dictionary = {}
var _solo_t := 0.0
var _own_fx := false
var _speed_ratio := 1.0


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_aura = _canvas(&"_draw_aura", 0)
	_shadow = _canvas(&"_draw_shadow", 0)
	_ghost_node = _canvas(&"_draw_ghosts", 1)
	var gm := ShaderMaterial.new()
	gm.shader = GHOST_SHADER
	_ghost_node.material = gm
	_body = _canvas(&"_draw_body", 3)
	_mat = ShaderMaterial.new()
	_mat.shader = PAINTED_SHADER
	_studio_mat.shader = preload("res://Scripts/match/custom_studio.gdshader")
	_body.material = _mat
	belt = Belt.new()
	_belt_mat = ShaderMaterial.new()
	_belt_mat.shader = BELT_SHADER
	belt.material = _belt_mat
	_far_arm = _canvas(&"_draw_far_arm", 2)
	_far_arm.material = _belt_mat
	_far_arm.visible = false
	belt.z_index = 4
	add_child(belt)
	weapon = Weapon.new()
	weapon.material = _belt_mat
	add_child(weapon)
	_front = _canvas(&"_draw_front", 5)
	for i in GHOSTS:
		_ghosts.append(Ghost.new())


func _canvas(part: StringName, z: int) -> Canvas:
	var c := Canvas.new()
	c.host = self
	c.part = part
	c.z_index = z
	add_child(c)
	return c


func setup(p_char: String, p_rarity: String = "standard") -> void:
	_custom_look.clear(self)
	_custom = false
	ultimate_id = p_char
	char_id = p_char
	rarity_id = "grandmaster" if p_char == "mastergeorge" else p_rarity
	if rarity_id == "grandmaster" and p_char != "mastergeorge":
		rarity_id = "standard"
	gear = {}
	var content := get_node_or_null(^"/root/Content") if is_inside_tree() else (Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"/root/Content")
	var rar: Dictionary = {}
	if content:
		def = content.call(&"character", p_char)
		rar = content.call(&"rarity", rarity_id)
	display_name = str(def.get("name", p_char))
	bank = Bank.get_bank(p_char)
	height = float(def.get("height_cm", 170))
	_gait = GAIT.get(char_id, GAIT.noel)
	weapon.configure(char_id, height)
	if weapon.has_method(&"configure_frames"):
		weapon.call(&"configure_frames", bank)
	if weapon.has_method(&"configure_gear"):
		weapon.call(&"configure_gear", gear)
	var presentation: Dictionary = def.get("presentation", {})
	var grip: Array = presentation.get("ledge_grip_px", [])
	_ledge_grip = Vector2(grip[0], grip[1]) if grip.size() == 2 else Vector2.INF
	_high_hurt_frame = clampi(int(presentation.get("high_hurt_frame", 0)), 0, 1)
	var vfx: Dictionary = def.get("vfx", {})
	var theme: Dictionary = def.get("theme", {})
	trail_color = Color(str(vfx.get("trail", theme.get("accent", "#ffd98a"))))
	var stats: Dictionary = def.get("stats", {})
	_fast = bool(vfx.get("afterimage", int(stats.get("attack_speed", 3)) >= 6))
	_smoke = bool(vfx.get("smoke", p_char == "noel"))
	var bd: Dictionary = (def.get("belt", {}) as Dictionary).duplicate()
	# Tail colours follow the painted belts: near-black with a slate edge, white for Noel.
	bd["color"] = bd.get("tail", "#dcdce2" if _smoke else "#141418")
	bd["edge"] = bd.get("tail_edge", "#ffffff" if _smoke else "#3a3c46")
	bd["dahn_bo_nim"] = char_id in ["gavin", "isaiah"]
	belt.configure(bd, float(hash(p_char) % 100) * 0.07 + slot)
	_rar_a = Color(str(rar.get("color", "#f2f2f2")))
	_rar_b = Color(str(rar.get("color2", "#b9bcc2"))).lightened(0.25)
	_rar_level = {"refined": 1, "uncommon": 1, "enhanced": 1, "rare": 1, "elite": 2, "epic": 2,
		"exalted": 2, "legendary": 3, "ascendant": 3, "mythical": 4, "divine": 4, "celestial": 4,
		"ethereal": 4, "transcendent": 4, "grandmaster": 4,
		"cursed": -1, "shattered": -1, "weakened": -1, "worn": -1}.get(rarity_id, 0)
	var settings := (Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"/root/Settings")
	if settings:
		_reduce_flash = bool(settings.call(&"get_value", "reduce_flashing", false))
		_reduce_motion = bool(settings.call(&"get_value", "reduce_motion", false))
		_reduce_aura = bool(settings.call(&"get_value", "reduce_aura", false))
		_density = {"off": 0.0, "low": 0.4, "medium": 0.7}.get(settings.call(&"get_value", "particle_quality", "high"), 1.0)
		if settings.has_signal(&"changed") and not settings.is_connected(&"changed", _setting_changed):
			settings.connect(&"changed", _setting_changed)
		_high_contrast = bool(settings.call(&"get_value", "high_contrast_outlines", false))
		_line_px = 2.4 if _high_contrast else 1.25
	_update_line()
	_solo = true
	play("idle", true)


func _setting_changed(key: String, value: Variant) -> void:
	match key:
		"reduce_aura": _reduce_aura = bool(value)
		"reduce_motion": _reduce_motion = bool(value)
		"reduce_flashing": _reduce_flash = bool(value)
		"particle_quality": _density = {"off": 0.0, "low": 0.4, "medium": 0.7}.get(value, 1.0)
		"high_contrast_outlines":
			_high_contrast = bool(value)
			_line_px = 2.4 if _high_contrast else 1.25
		_: return
	_update_line()
	_aura.queue_redraw()


func is_grandmaster() -> bool:
	return char_id == "mastergeorge" and not _custom


func set_custom(data: Dictionary) -> void:
	if data.is_empty():
		if _custom:
			var worn := gear
			setup(char_id)
			set_gear(worn)
		return
	_custom = true
	ultimate_id = str(data.get("ultimate", char_id))
	display_name = str(data.get("name", def.get("name", char_id)))
	rarity_id = "standard"
	_rar_level = 0
	_custom_look.apply(self, data)
	_update_line()
	if not bank.is_empty():
		_present(0.0, position, Vector2.ZERO)


## Shared shop, loadout and network presentation. Never retain a caller's mutable
## dictionary and never write to the loaded bank, rarity or simulation loadout.
func set_gear(value: Dictionary) -> void:
	gear = value.duplicate(true)
	_custom_look.equip(self, gear)
	if weapon.has_method(&"configure_gear"):
		weapon.call(&"configure_gear", gear)
	if not bank.is_empty():
		_present(0.0, position, Vector2.ZERO)


func _uses_painted_weapon() -> bool:
	if _custom_look.studio != null:
		return false
	return bool(weapon.call(&"uses_painted_poses")) if weapon.has_method(&"uses_painted_poses") else true


func _is_dual_swords() -> bool:
	return bool(weapon.call(&"is_dual_swords")) if weapon.has_method(&"is_dual_swords") else char_id == "kaden"


## Standalone preview only. Ordinary matches still require a weapon pickup.
## `idle`, `run`, `jump` and other body clips accept purchased weapon silhouettes.
func preview_weapon(p_anim: String = "idle") -> void:
	p_anim = p_anim.trim_prefix("weapon_")
	play(p_anim, true)
	_solo_weapon = true
	# The dojo requests ordinary attack names. Reuse the signature's
	# compiled timing so painted previews never cycle through raw indices.
	var attack := "weapon_" + p_anim
	if _uses_painted_weapon() and bank.get("anims", {}).has(attack):
		var content := (Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"Content")
		if content:
			var kit: Dictionary = content.call(&"loadout", char_id, rarity_id, false, gear)
			if kit.get("move_index", {}).has(attack):
				_preview_attack = kit.moves[kit.move_index[attack]]
	state = C.St.IDLE
	anim = p_anim
	frame_index = 0
	_sample_preview_weapon()
	if not bank.is_empty():
		_present(0.0, position, Vector2.ZERO)


func _sample_preview_weapon() -> void:
	weapon.visible = true
	if _uses_painted_weapon():
		var painted := {"idle": "armed", "walk": "armed_run", "run": "armed_run"}
		var clip := str(painted.get(_solo_anim, ""))
		if clip != "" and (bank.get("anims", {}) as Dictionary).has(clip):
			anim = clip
			var count: int = (bank.anims[clip] as Array).size()
			frame_index = int(_solo_t * (7.0 if clip == "armed_run" else 4.0)) % maxi(count, 1)
			weapon.visible = false
		elif not _preview_attack.is_empty():
			_select_painted_weapon(_preview_attack, fposmod(_solo_t * 60.0, float(_preview_attack.total)))
		elif bank.anims.has(anim) and bank.anims[anim][0].get("baked_weapon", false):
			weapon.visible = false
		else:
			_select_painted_weapon({}, _solo_t * 60.0)
	if weapon.visible:
		var pose := OutfitMotion.select(bank, gear, anim, frame_index, _time, _reduce_motion)
		weapon.sample({}, _solo_t * 60.0, str(pose.anim), int(pose.index), 0, _time, false)
	else:
		weapon.clear_trails()


func _select_painted_weapon(move: Dictionary, tick_: float) -> void:
	# Called only for the equipped signature. Fans and dual swords share
	# the same chamber, impact, follow-through and recovery indices.
	if char_id not in ["kaden", "annemarie"] or _ult_stage != 0:
		return
	var selection := PaintedWeaponPose.select(bank, anim, frame_index, move, tick_)
	anim = str(selection.get("anim", anim))
	frame_index = int(selection.get("index", frame_index))
	if bool(selection.get("baked", false)):
		weapon.visible = false
		weapon.clear_trails()


## Hands the view to match_view: shared effects, and shadow, glow and afterimages behind every fighter.
func enter_match(shared_fx: Fx) -> void:
	_solo = false
	fx = shared_fx
	for pair: Array in [[_shadow, 4], [_aura, 5], [_ghost_node, 7]]:
		(pair[0] as Canvas).z_as_relative = false
		(pair[0] as Canvas).z_index = pair[1]


func set_player_color(c: Color) -> void:
	player_color = c
	_update_line()


func _update_line() -> void:
	var lc := Color(0.72, 0.78, 0.87).lerp(player_color, 0.12)
	lc.a = clampf(_line_strength * (1.6 if _high_contrast else 1.0), 0.0, 1.0)
	_mat.set_shader_parameter(&"line_color", lc)
	_mat.set_shader_parameter(&"line_px", _line_px)
	_studio_mat.set_shader_parameter(&"line_color", Color(lc,lc.a*(0.86 if _high_contrast else 0.38)))
	_studio_mat.set_shader_parameter(&"line_px", _line_px*0.7)
	_mat.set_shader_parameter(&"aura_a", Color(_rar_a, 1.0))
	_mat.set_shader_parameter(&"aura_b", Color(_rar_b if _rar_level >= 4 else Color(1.0, 0.97, 0.8), 1.0))
	var strength := 0.85 if _rar_level >= 3 else 0.0
	if rarity_id in Aura.TIERS:
		strength = _rar_level * 0.2
	if is_grandmaster():
		_mat.set_shader_parameter(&"aura_a", Aura.RED)
		_mat.set_shader_parameter(&"aura_b", Aura.HOT)
		strength = 0.4 if _reduce_aura else 1.0
	_mat.set_shader_parameter(&"aura", strength)


## Stage light on this fighter: multiply tint, rim colour (alpha = strength) and the direction towards the key.
## `outline` is the strength of the cool contour: high on dark stages, low on bright ones.
func set_light(tint: Color, rim: Color, dir: Vector2, outline: float = 0.55) -> void:
	if not is_equal_approx(outline, _line_strength):
		_line_strength = outline
		_update_line()
	_light = tint
	_rim = rim
	_rim_dir = dir.normalized()


# ---------------------------------------------------------------- standalone playback
func play(p_anim: String, loop: bool = true) -> void:
	_solo = true
	_solo_weapon = false
	_preview_attack = {}
	_solo_ultimate = false
	_intro_time = -1.0
	weapon.set_ultimate("", 0)
	weapon.set_aim(0)
	weapon.visible = false
	_draw_left = 0
	_floor_catch = false
	_ult_stage = 0
	_pose_angle = 0.0
	_pose_shift = Vector2.ZERO
	_run_weight = 0.0
	_solo_anim = p_anim
	anim = p_anim
	frame_index = 0
	_solo_loop = loop
	_solo_finished = false
	_solo_move = {}
	_solo_t = 0.0
	_smeared.clear()


func play_move(move_id: String) -> void:
	var moves: Dictionary = def.get("moves", {})
	if not moves.has(move_id):
		push_warning("%s has no move '%s'" % [char_id, move_id])
		return
	play("idle")
	_solo_move = moves[move_id]
	_solo_anim = str(_solo_move.get("anim", move_id))
	_move_id = move_id
	_solo_loop = false
	_solo_finished = false
	_solo_t = 0.0
	_smeared.clear()


## A silent seekable preview. No simulated events, hitstop or match camera.
func preview_ultimate(id: String = "") -> void:
	play("idle")
	if not id.is_empty():
		ultimate_id = id
	_solo_ultimate = true
	_sample_showcase()
	_present(0, position, Vector2.ZERO)


func _sample_showcase() -> void:
	var duration := int(UltimateTimeline.SHOWCASE.get(ultimate_id, 90))
	_ult_age = int(_solo_t * C.TICK_RATE) % (duration + 32)
	_ult_stage = 1 if _ult_age < duration else 0
	if ultimate_id == "owen" and _ult_age >= 38 and _ult_age <= UltimateTimeline.OWEN_THROW:
		_ult_stage = 3
	_pose_angle = 0
	_pose_shift = Vector2.ZERO
	state = C.St.IDLE
	anim = "idle"
	frame_index = 0
	if _ult_stage > 0:
		_ultimate_pose()
		_cast_motion()
	_set_cast_weapon()
	if weapon.visible:
		weapon.sample({}, float(_ult_age), anim, frame_index, _ult_stage, _time, false)
	else:
		weapon.clear_trails()


func _set_cast_weapon() -> void:
	weapon.set_ultimate(ultimate_id if _ult_stage > 0 else "", float(_ult_age))
	weapon.visible = _ult_stage > 0 and ultimate_id in UltimateTimeline.LEGACY and not _painted_tempest() and (ultimate_id != "younggeorge" or _ult_age >= 90)


func _painted_tempest() -> bool:
	# A custom fighter borrowing her ultimate still needs procedural fans.
	return char_id == "annemarie" and ultimate_id == "annemarie" and bank.anims.has("twin_tempest")


func _process(delta: float) -> void:
	if not _solo or bank.is_empty():
		return
	_time += delta
	if preview_effects and fx == null:
		fx = Fx.new()
		_own_fx = true
		for i in 4:
			fx.layers[i].z_index = [0, 1, 6, 7][i]
		add_child(fx)
	_solo_t += delta
	anim = _solo_anim
	var ended := false
	if not _solo_move.is_empty():
		var t := int(_solo_t * 60.0)
		_move_t = t
		frame_index = _key_frame(_solo_move.get("keys", [[0, 0]]), t)
		_strike(_solo_move, t, Vector2.ZERO if _own_fx else position)
		ended = t >= int(_solo_move.get("total", 30))
	else:
		var info: Dictionary = Bank.catalog().get(anim, {})
		var n := maxi(1, Bank.resolve(bank, anim).size())
		var fps := float(info.get("fps", 11))
		var f := int(_solo_t * fps)
		frame_index = f % n if _solo_loop else mini(f, n - 1)
		if anim == "run":
			_run_weight = 1.0
			_stride = _solo_t * fps
			frame_index = roundi(_stride) % n
		ended = not _solo_loop and f >= n + 2
	if ended and not _solo_finished:
		_solo_finished = true
		var done := anim
		if anim != "victory" and anim != "defeat":
			play("idle", true)
		animation_finished.emit(done)
	if floor_y == INF:
		floor_y = position.y
	if _solo_ultimate:
		_sample_showcase()
	elif _solo_weapon:
		_sample_preview_weapon()
	_present(delta, position, Vector2.ZERO)


# ---------------------------------------------------------------- match: once per simulated tick
## S is the live state, b the index of this fighter's block, mv the current move definition or {}.
func tick(S: PackedInt64Array, b: int, mv: Dictionary, loadout: Dictionary) -> void:
	_solo = false
	_solo_ultimate = false
	_intro_time = S[C.H.PHASE_T] / float(C.TICK_RATE) if S[C.H.PHASE] == C.Ph.COUNTDOWN else -1.0
	ultimate_id = str(loadout.get("ultimate_id", loadout.get("id", ultimate_id)))
	weapon.set_loadout(str(loadout.get("weapon", {}).get("id", "")))
	weapon.set_aim(deg_to_rad(float(S[b + C.F.AIM])))
	_tick += 1
	state = S[b + C.F.STATE]
	_state_t = S[b + C.F.STATE_T]
	facing = 1.0 if S[b + C.F.FACING] >= 0 else -1.0
	velocity = Vector2(S[b + C.F.VX] + S[b + C.F.KBX], S[b + C.F.VY] + S[b + C.F.KBY]) * (60.0 / C.SUB)
	_hitlag = S[b + C.F.HITLAG]
	_invuln = S[b + C.F.INVULN]
	stamina = S[b + C.F.STAMINA] / maxf(1.0, float(loadout.get("stamina_max", 1000)))
	_charge = S[b + C.F.CHARGE] / 1000.0
	_ult_age = S[b + C.F.ULT_AGE]
	_ult_stage = S[b + C.F.ULT_STAGE] if S[b + C.F.ULT_T] > 0 else 0
	hidden_body = state == C.St.KO
	# Stow the weapon during a signature pose. As soon as normal attacks
	# are available the held weapon returns, including during timed fields.
	_set_cast_weapon()
	if _ult_stage == 0:
		weapon.visible = S[b + C.F.WEAPON] != 0 and state not in [C.St.KO, C.St.VICTORY, C.St.DEFEAT]
	_draw_left = S[b + C.F.DRAW_T] if weapon.visible and _ult_stage == 0 else 0
	_floor_catch = false
	if _draw_left:
		_draw_origin = Vector2(S[b + C.F.DRAW_X], S[b + C.F.DRAW_Y]) / C.SUB
	var run_speed := maxf(float(loadout.get("run", 2400)) * 60.0 / C.SUB, 60.0)
	_speed_ratio = clampf(absf(velocity.x) / run_speed, 0.0, 1.6)
	var changed := state != _prev_state
	if changed:
		_enter(_prev_state)
	var frames := 1
	var dur := S[b + C.F.STATE_D]
	# Measure travel in simulation space. Slow fields, sprint and friction
	# all change it. Camera interpolation and rollback smoothing do not.
	var travel := minf(absf(float(S[b + C.F.X] - _last_x)) / C.SUB, 24.0)
	_last_x = S[b + C.F.X]
	_run_prev = _run_phase
	if _ult_stage > 0:
		_ultimate_pose()
		_prev_state = state
		return
	match state:
		C.St.IDLE, C.St.RESPAWN:
			if state == C.St.IDLE and _run_weight > 0.15 and travel > 1.0:
				_cycle("run", travel)
			else:
				_idle_t += 1.0 / 60.0
				anim = "idle"
				frame_index = int(_idle_t * 8.0)
				if weapon.visible:
					# Breathe through the high guard. The unarmed low guard
					# would drag the butt of a long weapon through the floor.
					frame_index = [0, 1, 2, 2, 1, 0][int(_idle_t * 6.0) % 6]
		C.St.WALK:
			_cycle("walk", travel)
		C.St.RUN, C.St.SPRINT:
			_cycle("run", travel)
		C.St.CROUCH:
			anim = "crouch"
			frame_index = 0
		C.St.JUMPSQUAT:
			anim = "jump"
			frame_index = 0
		C.St.AIR, C.St.HELPLESS:
			_air()
		C.St.LAND:
			anim = "land"
			frame_index = 0 if _state_t < maxi(dur, 5) * 0.55 else 1
		C.St.ATTACK, C.St.GRAB_TRY, C.St.THROW:
			anim = str(mv.get("anim", "grab" if state == C.St.GRAB_TRY else "light1"))
			_move_t = S[b + C.F.MOVE_T]
			_move_id = str(mv.get("id", ""))
			frame_index = _key_frame(mv.get("keys", [[0, 0]]), _move_t)
		C.St.BLOCK:
			anim = "block"
			frame_index = 0 if _state_t < 3 else 1
		C.St.BLOCKSTUN:
			anim = "block"
			frame_index = 1
		C.St.GUARDBREAK:
			anim = "hurt"
			@warning_ignore("integer_division")
			frame_index = (_state_t / 14) % 2
		C.St.GRAB_HOLD:
			anim = "hold"
			frame_index = 0
		C.St.GRABBED:
			anim = "hurt"
			frame_index = 0
		C.St.HITSTUN:
			anim = "hurt"
			# The hit event picks a pose once. Don't switch poses as stun counts down.
			if changed:
				frame_index = _high_hurt_frame
		C.St.TUMBLE, C.St.THROWN, C.St.KO:
			anim = "launch"
			@warning_ignore("integer_division")
			frame_index = _state_t / 6
		C.St.DOWN:
			anim = "down"
			frame_index = 0
		C.St.GETUP:
			anim = "getup"
			frame_index = 0 if _state_t < maxi(dur, 16) * 0.5 else 1
		C.St.ROLL:
			anim = "roll"
			frames = dur if dur > 0 else int(loadout.get("roll_ticks", 27))
			@warning_ignore("integer_division")
			frame_index = mini(_state_t * 6 / maxi(frames, 1), 5)
		C.St.SPOTDODGE, C.St.AIRDODGE:
			anim = "spotdodge" if state == C.St.SPOTDODGE else "airdodge"
			frames = dur if dur > 0 else int(loadout.get(anim + "_ticks", 26))
			@warning_ignore("integer_division")
			frame_index = 0 if _state_t < frames * 2 / 3 else 1
		C.St.LEDGE:
			anim = "ledge"
			frame_index = 0
			ledge_point = Vector2(facing * float(loadout.get("half_w", 0)) / C.SUB, -height)
		C.St.LEDGE_CLIMB:
			anim = "ledge_climb"
			frame_index = mini(int(_state_t * 3.0 / maxi(dur, 21)), 2)
		C.St.VICTORY, C.St.DEFEAT:
			anim = "victory" if state == C.St.VICTORY else "defeat"
			frame_index = mini(int(_state_t / 11.0), 3 if state == C.St.VICTORY else 2)
	if _intro_time >= 0 and anim == "idle" and not str(gear.get("intro", "")).is_empty() and not weapon.visible:
		anim = "intro"
	if weapon.visible and _uses_painted_weapon():
		_weapon_pose(S[b + C.F.GROUNDED] != 0)
		# The opening crouch is unarmed until the painted draw starts.
		if weapon.visible and not _floor_catch:
			_select_painted_weapon(mv if state == C.St.ATTACK else {}, float(_move_t))
	elif weapon.visible and _draw_left > 2 and S[b + C.F.GROUNDED] != 0 and (state <= C.St.CROUCH or state == C.St.LAND):
		var pick := weapon.pickup_pose(C.DRAW_TICKS - _draw_left)
		anim = pick.anim
		frame_index = pick.index
	_prev_state = state


# Each full-body drawing already includes the weapon. During these clips
# the two hands, shaft or blades and costume are one indivisible pose.
func _weapon_pose(grounded: bool) -> void:
	var clips: Dictionary = bank.anims
	if _draw_left > 2 and grounded and (state <= C.St.CROUCH or state == C.St.LAND):
		var age := C.DRAW_TICKS - _draw_left
		if age < 3:
			anim = "crouch"
			frame_index = 0
			_floor_catch = clips.has("draw")
		elif clips.has("draw"):
			anim = "draw"
			frame_index = floori((age - 3) * clips.draw.size() / float(C.DRAW_TICKS - 5))
			weapon.visible = false
		else:
			# Characters without a weapon sheet still use their own hand sockets.
			anim = "throw_u" if age < 7 and char_id in ["kyle", "noel"] else "land"
			frame_index = 0 if age < 7 else 1
		return
	if anim == "idle" and state == C.St.IDLE and clips.has("armed"):
		anim = "armed"
		var last: int = clips.armed.size() - 1
		var phase := posmod(int(_idle_t * 5.0), maxi(2 * last, 1))
		frame_index = last - absi(phase - last)
		weapon.visible = false
	elif anim in ["run", "walk"] and clips.has("armed_run"):
		anim = "armed_run"
		var count: int = clips.armed_run.size()
		frame_index = roundi(_run_phase * count / 6.0) % count
		weapon.visible = false


func _enter(from: int) -> void:
	_trail_on = false
	_smeared.clear()
	match state:
		C.St.JUMPSQUAT:
			_squash_v = 0.0
			_squash = 0.10
		C.St.AIR:
			if from == C.St.JUMPSQUAT:
				_air_anim = "jump"
				_air_t = 0
				_squash = -0.17
			elif from != C.St.AIR:
				_air_anim = "fall" if velocity.y > -40.0 else "jump"
				_air_t = 6
		C.St.LAND:
			_squash = clampf(absf(velocity.y) / 6000.0 + 0.10, 0.10, 0.2)
		C.St.IDLE:
			_idle_t = 0.0 if from != C.St.RUN else 0.2


func on_double_jump() -> void:
	_air_anim = "djump"
	_air_t = 0
	_squash = -0.13


func on_swing() -> void:
	_smeared.clear()


func on_hit(dir: Vector2, k: float, col: Color, impact_height: float) -> void:
	if state == C.St.HITSTUN:
		frame_index = _high_hurt_frame if impact_height >= height * 0.65 else 1 - _high_hurt_frame
	_flash = 0.55 if _reduce_flash else 1.0
	_flash_col = Color(1, 1, 1).lerp(col, 0.12)
	_shake = lerpf(3.0, 13.0, k)
	_shake_dir = dir
	_squash = 0.06 + 0.12 * k
	belt.add_gust(dir * lerpf(1500.0, 7500.0, k))


func flash(col: Color, amount: float) -> void:
	_flash_col = col
	_flash = amount * (0.5 if _reduce_flash else 1.0)


func _cycle(name_: String, travel: float) -> void:
	anim = name_
	var running := name_ == "run"
	if _prev_state not in [C.St.RUN, C.St.SPRINT, C.St.WALK, C.St.IDLE] or (_prev_state == C.St.IDLE and _run_weight < 0.1):
		# Step out from a planted foot, never from the airborne split pose.
		_run_phase = 1.0 if running else 0.0
		_run_prev = _run_phase
		_run_half = 0
	var length_px := height * (_gait.x if running else 0.81)
	if running:
		length_px *= 0.85 + 0.15 * smoothstep(0.15, 1.0, _speed_ratio) + 0.16 * smoothstep(1.0, 1.45, _speed_ratio)
	_step_px = length_px / 6.0
	_run_phase += minf(6.0 * travel / length_px, 0.30)
	frame_index = roundi(_run_phase) % 6
	var half := floori((_run_phase + (2.0 if running else 0.0)) / 3.0)
	if half != _run_half:
		_run_half = half
		if fx and running and travel > 2.0:
			fx.dust_step(position + Vector2(facing * height * 0.19, 0.0), facing, clampf(_speed_ratio, 0.4, 1.4))
		if absf(velocity.x) > 60.0:
			_sfx(&"step", {"volume": 0.35 if name_ == "walk" else 0.6})


func _sfx(sound: StringName, opts: Dictionary = {}) -> void:
	var audio := get_node_or_null(^"/root/AudioDirector")
	if audio:
		opts["x"] = position.x
		audio.call(&"play_sfx", sound, opts)


func _air() -> void:
	_air_t += 1
	var vy := velocity.y
	if _air_anim == "djump" and _air_t < 24:
		anim = "djump"
		@warning_ignore("integer_division")
		frame_index = mini(_air_t / 6, 3)
	elif vy > 130.0 or _air_anim == "fall":
		anim = "fall"
		@warning_ignore("integer_division")
		frame_index = _air_t / 8
		_air_anim = "fall"
		if vy < -200.0:
			_air_anim = "jump"
	else:
		anim = "jump"
		frame_index = 1 if _air_t < 5 else (2 if vy < -210.0 else 3)


func _key_frame(keys: Array, t: int) -> int:
	var f := 0
	for k: Array in keys:
		if t >= int(k[0]):
			f = int(k[1])
		else:
			break
	return f


# Locked ultimates use IDLE/AIR in the simulation. Sample the cast age
# directly so a corrected prediction can jump to any pose in the sequence.
func _ultimate_pose() -> void:
	var t := _ult_age
	if _painted_tempest():
		anim = "twin_tempest"
		frame_index = mini(_key_frame(TEMPEST_POSES, t), bank.anims.twin_tempest.size() - 1)
		return
	var hero := UltimateTimeline.hero_pose(ultimate_id, t, _ult_stage)
	if not hero.is_empty():
		var preferred := str(hero.get("preferred", ""))
		var has_preferred := char_id == ultimate_id and preferred != "" and (bank.anims as Dictionary).has(preferred)
		anim = preferred if has_preferred else str(hero.get("anim", "idle"))
		frame_index = int(hero.get("preferred_frame", 0)) if has_preferred else int(hero.get("frame", 0))
		frame_index = clampi(frame_index, 0, Bank.resolve(bank, anim).size() - 1)
		return
	match ultimate_id:
		"kyle":
			anim = "light3"
			frame_index = _key_frame([[0, 0], [7, 1], [12, 2], [20, 3], [27, 4], [36, 5]], t)
		"isaiah":
			anim = "heavy_side"
			frame_index = _key_frame([[0, 0], [9, 1], [24, 2], [36, 3], [48, 4]], t)
		"noel":
			anim = "heavy_side"
			frame_index = _key_frame([[0, 0], [11, 1], [18, 2], [24, 3], [35, 4]], t)
		"gavin":
			anim = "block" if t < 9 else "idle"
			frame_index = _key_frame([[0, 0], [4, 1], [9, 3], [14, 2]], t)
		"logan":
			anim = "procrastinate" if bank["anims"].has("procrastinate") else "idle"
			frame_index = mini(floori(t / 6.0), 5)
	frame_index = clampi(frame_index, 0, Bank.resolve(bank, anim).size() - 1)


# Follow the heel plant, recoil and return with small shifts around the
# supporting foot. Keep the extension intact for the whole impact freeze.
func _cast_motion() -> void:
	var t := float(_ult_age)
	var hero := UltimateTimeline.hero_pose(ultimate_id, t, _ult_stage)
	if not hero.is_empty():
		_pose_angle = float(hero.get("lean", 0.0))
		_pose_shift = hero.get("shift", Vector2.ZERO)
		return
	match ultimate_id:
		"isaiah", "kyle", "noel":
			var at := 24.0 if ultimate_id == "isaiah" else (12.0 if ultimate_id == "kyle" else 18.0)
			var turn := smoothstep(0.0, at - 3.0, t) * (1.0 - smoothstep(at - 3.0, at, t))
			var strike := smoothstep(at - 3.0, at, t) * (1.0 - smoothstep(at + 7.0, at + 18.0, t))
			_pose_angle = -0.05 * turn + (0.085 if ultimate_id == "noel" else -0.035) * strike
			_pose_shift.x = -4.0 * turn + 8.0 * strike
		"logan":
			_pose_angle = 0.019 * sin(t * 0.28)
		"gavin":
			_pose_angle = 0.055 * sin(t * PI / 17.0)


# ---------------------------------------------------------------- match: once per rendered frame
func frame(delta: float, pos: Vector2, mv: Dictionary, move_t: float) -> void:
	_time += delta
	position = pos
	var jitter := Vector2.ZERO
	if _hitlag > 0 and state in [C.St.HITSTUN, C.St.TUMBLE, C.St.BLOCKSTUN, C.St.GRABBED, C.St.THROWN, C.St.GUARDBREAK]:
		var s := 1.0 if _tick % 2 == 0 else -1.0
		jitter = Vector2(_shake_dir.x * s, _shake_dir.y * s * 0.5) * minf(_shake, _hitlag * 1.1) * (0.4 if _reduce_motion else 1.0)
	if not mv.is_empty() and state in [C.St.ATTACK, C.St.THROW, C.St.GRAB_TRY]:
		_strike(mv, int(move_t), pos)
	else:
		_trail_on = false
	_pose_angle = 0.0
	_pose_shift = Vector2.ZERO
	if _ult_stage > 0:
		_cast_motion()
	elif anim == "run" or anim == "walk":
		_stride = lerpf(_run_prev, _run_phase, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
		frame_index = roundi(_stride) % 6
	elif anim == "armed_run":
		var stride := lerpf(_run_prev, _run_phase, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
		var count: int = bank.anims.armed_run.size()
		frame_index = roundi(stride * count / 6.0) % count
	if weapon.visible:
		# Short batons need a lowered wrist. Use the kneeling chamber
		# instead of a low kick with the hands at chin height.
		if state == C.St.ATTACK and frame_index == 1 and weapon.carries_batons():
			if anim == "light_down" and char_id in ["nolan", "owen", "mason"]:
				anim = "crouch" if char_id == "mason" else "throw_u"
				frame_index = 0
			elif anim == "air_d" and char_id == "nolan":
				anim = "air_n"
		# The grab reaches with spread fingers. Close the hands on the
		# shaft for contact, retaining each fighter's windup and recovery.
		if state == C.St.ATTACK and frame_index == 1 and weapon.carries_staff():
			if anim == "grab" and char_id == "gavin":
				anim = "light1"
			elif anim == "grab" and char_id == "jonathan":
				anim = "throw_f"
			elif char_id == "logan" and _move_id in ["weapon_heavy_side", "weapon_light3"]:
				anim = "hold"
				frame_index = 0
		if char_id == "kaden" and _is_dual_swords() and frame_index == 1 and state == C.St.ATTACK:
			# Present both hands ahead for the crossed finish. The turning
			# off-hand cut instead reaches across with the other wrist.
			match _move_id:
				"weapon_light3", "weapon_heavy_side":
					anim = "special_s"
					frame_index = 4
				"weapon_light2":
					anim = "hold"
					frame_index = 0
		if state == C.St.ATTACK and _ult_stage == 0:
			var drawn := weapon.draw_pose(anim, frame_index, mv, move_t)
			anim = drawn.anim
			frame_index = drawn.index
		var pose := OutfitMotion.select(bank, gear if _ult_stage == 0 else {}, anim, frame_index, _time, _reduce_motion)
		weapon.sample(mv if state == C.St.ATTACK else {}, move_t, str(pose.anim), int(pose.index), _ult_stage, _time, _draw_left > 0)
		_pose_angle += weapon.lean
		_pose_shift.x += weapon.drive
	else:
		weapon.clear_trails()
	_ambient_effects(delta, mv)
	_present(delta, pos, jitter)


func _present(delta: float, pos: Vector2, jitter: Vector2) -> void:
	var pose_time := _solo_t if _solo else (float(_state_t) / 60.0 if anim in ["victory", "defeat"] else _time)
	if anim == "intro" and _intro_time >= 0:
		pose_time = _intro_time
	if anim == "victory" and _solo and _solo_loop and gear.get("victory", "") in LegacyGear.VICTORIES:
		pose_time = fmod(pose_time, 4.2)
	var cosmetic := OutfitMotion.select(bank, gear if _ult_stage == 0 else {}, anim, frame_index, pose_time, _reduce_motion)
	_bow_angle = 0.0
	if anim == "victory" and _ult_stage == 0 and bank.anims.has("victory"):
		_victory_pose(cosmetic, pose_time)
	var seq := Bank.resolve(bank, str(cosmetic.anim))
	var source: Dictionary = seq[posmod(int(cosmetic.index), seq.size())]
	var studio := _custom_look.studio
	var key: Array = []
	if studio != null:
		# Only the animation clock and pivot belong to the shared bank.
		_cur = source.duplicate()
		key = studio.prepare(self,_cur,bank.ppu)
	else:
		_cur = Outfit.apply(char_id, gear, source)
		_cur = WeaponSkin.apply_skin(char_id, gear, _cur)
	# squash spring
	_squash_v += (-_squash * 420.0 - _squash_v * 24.0) * minf(delta, 0.033)
	_squash = clampf(_squash + _squash_v * minf(delta, 0.033), -0.25, 0.25)
	if absf(_squash) < 0.001 and absf(_squash_v) < 0.01:
		_squash = 0.0
		_squash_v = 0.0
	_flash = maxf(0.0, _flash - delta * 8.5)
	# lean: into runs, with the arc in the air, along the path when launched
	var want := 0.0
	var running := anim in ["run", "armed_run"] and _ult_stage == 0
	if not _solo:
		_run_weight = move_toward(_run_weight, smoothstep(0.0, 0.88, _speed_ratio) if running else 0.0, delta * 9.0)
		if running and anim != "armed_run":
			want = _gait.y * _run_weight * facing
		elif anim == "walk":
			want = clampf(velocity.x / 16000.0, -0.02, 0.02)
		elif state in [C.St.AIR, C.St.HELPLESS]:
			want = clampf(velocity.x / 6500.0, -0.10, 0.10) * (1.0 if velocity.y < 0.0 else -0.4)
		elif state == C.St.TUMBLE or state == C.St.THROWN:
			want = clampf(velocity.x * signf(velocity.y + 1.0) / 3600.0, -0.35, 0.35)
	_lean = lerpf(_lean, want, 1.0 - exp(-14.0 * delta))
	var angle := _lean + (_pose_angle + float(cosmetic.angle)) * facing
	jitter += (_pose_shift + (cosmetic.shift as Vector2)) * Vector2(facing, 1.0)
	var sx := 1.0 + _squash * 0.85
	var sy := 1.0 - _squash
	if state == C.St.ATTACK and _charge > 0.01 and _hitlag == 0:
		jitter += Vector2(sin(_time * 71.0), cos(_time * 57.0)) * 1.3 * _charge
	var ppu: float = bank["ppu"]
	_running_mesh = studio == null and anim == "run" and running and (_run_weight > 0.001 or not _solo) and seq.size() == 6
	if _running_mesh:
		# Keep a continuous centre of mass across the six drawings. At
		# contact the pelvis sinks, then the weight rolls over the foot.
		var knot_px: Vector2 = (_cur["belt"] - _cur["pivot"]) / ppu * _custom_look.rig_scale
		var step := (_stride - 1.1) * TAU / 3.0
		var high := (0.475 if char_id != "kyle" else 0.50) * height
		var pelvis := Vector2(height * 0.045 - 2.2 * sin(step), -high + cos(step) * _gait.z)
		_hip_offset = (pelvis - knot_px).clampf(-12.0, 12.0)
		_arm_swing = Vector2(2.0 * cos(step), 3.4 * sin(step)) * _run_weight
		# Rotate about the hips instead of tipping a planted foot below the stage.
		jitter += _hip_offset * Vector2(facing, 1.0)
		jitter.y -= angle * knot_px.x * facing
	var hip := Vector2(0, -height * 0.5) if state in [C.St.AIR, C.St.TUMBLE, C.St.THROWN, C.St.AIRDODGE, C.St.HELPLESS] else Vector2.ZERO
	# frame pixels -> fighter space
	_xf = Transform2D(0.0, jitter + hip) * Transform2D(angle, Vector2.ZERO) * Transform2D(0.0, Vector2(sx, sy), 0.0, Vector2.ZERO) \
		* Transform2D(0.0, -hip) * Transform2D(0.0, Vector2(facing / ppu, 1.0 / ppu) * _custom_look.rig_scale, 0.0, Vector2.ZERO) * Transform2D(0.0, -(_cur["pivot"] as Vector2))
	if studio != null and not _solo and state == C.St.LEDGE:
		_xf.origin += ledge_point - _xf * (_cur.pivot + Vector2(key[3],key[4])*ppu)
	elif not _solo and state == C.St.LEDGE and _ledge_grip.is_finite():
		# Anchor the painted hand after stretch, lean and facing, before solving the belt.
		_xf.origin += ledge_point - _xf * _ledge_grip
	var knot := _xf * (_cur["belt"] as Vector2)
	var rot: float = float(_cur["belt_rot"]) * facing + angle
	belt.stride_speed = velocity.x if running and not _solo else 0.0
	belt.floor_y = floor_y if pos.x > floor_l - 10.0 and pos.x < floor_r + 10.0 and pos.y <= floor_y + 4.0 else INF
	belt.z_index = 2 if _cur["back"] else 4
	belt.visible = not hidden_body
	belt.advance(delta, pos + knot, rot, facing, pos)
	if weapon.visible:
		if _running_mesh:
			weapon.pump_arms(_arm_swing)
		weapon.present(_xf, _cur, ppu, pos, facing, delta, _reduce_motion or (fx != null and fx.density <= 0.0))
		if _floor_catch:
			# Three floor samples, ages 0..2. Reach the painted grip on the
			# last sample, including when the pickup was at maximum range.
			var catch := float(C.DRAW_TICKS - _draw_left) * 0.5
			var grip_x := 5.0 if _is_dual_swords() else 12.0
			weapon.pickup_from((_draw_origin - pos).lerp(Vector2(grip_x * facing, 0), catch), 0.0)
		elif _draw_left > 0:
			weapon.pickup_from(_draw_origin - pos, float(C.DRAW_TICKS - _draw_left) / (C.DRAW_TICKS - 1))
	if studio != null:
		studio.pose_frame(self,key,delta)
	_body.visible = not hidden_body
	_far_arm.visible = _body.visible and char_id == "kaden" and _cur.get("source_pose", "") == "a4"
	if _far_arm.visible:
		_far_arm.queue_redraw()
	_aura.visible = not hidden_body and (_rar_level != 0 or _solo_ultimate or gear.get("outfit") == "grandmaster_slayer" \
			or (anim == "victory" and gear.get("victory", "") in LegacyGear.VICTORIES))
	_shadow.visible = show_shadow and not hidden_body
	var r: Rect2 = _cur["rect"]
	var ts := (_cur["tex"] as Texture2D).get_size()
	# Ordinary painted outfits do not need the procedural cloth or portrait
	# branches. Keep the same uniforms, badge, rim and animated outline.
	var styled: bool = _mat.get_shader_parameter(&"custom_enabled") == true or not _cur.get("fabric", []).is_empty()
	var shader: Shader = BODY_SHADER if styled else PAINTED_SHADER
	if _mat.shader != shader:
		_mat.shader = shader
	_mat.set_shader_parameter(&"region", Vector4(r.position.x / ts.x, r.position.y / ts.y, r.end.x / ts.x, r.end.y / ts.y))
	Outfit.bind(_mat, _cur)
	_custom_look.frame(_mat, _cur)
	var marks: Array = _cur.get("patches", [])
	# Menu previews mirror the whole node instead of setting `facing`.
	var mirrored := facing * global_transform.determinant() < 0.0
	var badge := str(gear.get("badge", "")) if studio == null else ""
	LegacyGear.bind_badge(_mat, char_id, _cur, badge, mirrored)
	if not badge.is_empty() or LegacyGear.FABRICS.has(gear.get("outfit", "")):
		_mat.set_shader_parameter(&"cloth_time", 0.0 if _reduce_motion else _time)
	_mat.set_shader_parameter(&"patches", marks[0].size() if mirrored and not marks.is_empty() else 0)
	if mirrored and not marks.is_empty():
		_mat.set_shader_parameter(&"patch_a", marks[0])
		_mat.set_shader_parameter(&"patch_b", marks[1])
	var rim := _rim
	if is_grandmaster():
		rim = rim.lerp(Color(Aura.RED, 0.66 + _aura_power() * 0.25), 0.24 if _reduce_aura else 0.75)
	_mat.set_shader_parameter(&"rim_color", rim)
	_mat.set_shader_parameter(&"rim_dir", Vector2(_rim_dir.x * facing, _rim_dir.y))
	var light := Vector3(_light.r, _light.g, _light.b)
	var pulse := Color(_flash_col, clampf(_flash, 0.0, 1.0) * 0.88)
	# invulnerable after a respawn or during a dodge: a bright pulse, never see-through
	if not _solo and _invuln > 0 and state not in [C.St.ROLL, C.St.LEDGE_CLIMB] and _flash < 0.3:
		pulse = Color(0.92, 0.96, 1.0, 0.24 + 0.16 * sin(_time * (6.0 if _reduce_flash else 20.0)))
	_mat.set_shader_parameter(&"stage_light", light)
	_mat.set_shader_parameter(&"flash", pulse)
	if studio != null:
		_studio_mat.set_shader_parameter(&"stage_light", light)
		_studio_mat.set_shader_parameter(&"flash", pulse)
		_studio_mat.set_shader_parameter(&"rim_color", rim)
		_studio_mat.set_shader_parameter(&"rim_dir", Vector2(_rim_dir.x*facing,_rim_dir.y))
	_belt_mat.set_shader_parameter(&"stage_light", light)
	_belt_mat.set_shader_parameter(&"flash", pulse)
	for g in _ghosts:
		g.t += delta
	_body.queue_redraw()
	_shadow.queue_redraw()
	_ghost_node.queue_redraw()
	_front.queue_redraw()
	if _aura.visible:
		_aura.queue_redraw()


## These clips are individual paintings, not a uniform salute-to-bow sequence.
## Hold the finish in a match. Only a looping menu preview stands back up.
func _victory_pose(pose: Dictionary, seconds: float) -> void:
	var t := fmod(seconds, 4.2) if _solo and _solo_loop else seconds
	_victory_time = 2.0 if _reduce_motion else t
	if _reduce_motion:
		t = 1.0
	match str(gear.get("victory", "")):
		"":
			if is_grandmaster():
				# A measured salute, a small bow at the waist, then a held
				# upright finish. The belt and both planted feet stay fixed.
				pose.index = 0 if t < 0.34 else (1 if t < 0.89 else (2 if t < 1.88 else 3))
				if not _reduce_motion:
					_bow_angle = 0.16 * smoothstep(0.8, 1.28, t) * (1.0 - smoothstep(1.52, 1.93, t))
		"confident":
			# Owen's fist, Nolan's salute and Jonathan's flex precede the last frame.
			var finish := 2 if char_id in ["owen", "nolan"] else (1 if char_id == "jonathan" else 3)
			pose.index = 0 if t < 0.24 else finish
		"brothers_in_arms":
			if not _reduce_motion:
				_bow_angle = 0.25 * smoothstep(1.08, 1.46, t) * (1.0 - smoothstep(1.73, 2.15, t))
		"og":
			if t >= 0.91:
				pose.index = 2 if char_id in ["owen", "nolan"] else (1 if char_id == "jonathan" else 3)
		"obsidian":
			if t >= 1.0:
				_bow_angle = 0.11 * (1.0 if _reduce_motion else smoothstep(1.0, 1.56, t))
		"bow":
			var depth := smoothstep(0.18, 0.76, t)
			if _solo and _solo_loop:
				depth *= 1.0 - smoothstep(2.85, 3.55, t)
			if char_id in ["nolan", "owen"]:
				# Both raise a hand at frame 2. Bend their two-feet-planted guard instead.
				pose.index = 3
				_bow_angle = 0.53 * depth
			else:
				pose.index = 2 if depth >= 0.5 else 1
				if char_id == "jonathan" and pose.index == 2:
					_bow_angle = 0.22 * depth


func _ambient_effects(delta: float, mv: Dictionary) -> void:
	if fx == null or hidden_body:
		return
	var dodge := state in [C.St.ROLL, C.St.SPOTDODGE, C.St.AIRDODGE]
	var strike := _fast and state == C.St.ATTACK and _is_fast(mv)
	_ghost_t -= delta
	if (dodge or strike or (state == C.St.SPRINT and _fast)) and _hitlag == 0 and _ghost_t <= 0.0 and fx.density > 0.0:
		_ghost_t = 0.045
		add_ghost(player_color.lerp(trail_color, 0.6) if strike else player_color.lightened(0.25), 0.2)
	if _smoke:
		_wisp_t -= delta * (1.0 + _speed_ratio * 2.2 + (1.5 if state == C.St.ATTACK else 0.0))
		if _wisp_t <= 0.0:
			_wisp_t = 0.17
			var p := position + Vector2(-facing * randf_range(4, 20), -height * randf_range(0.3, 1.0))
			fx.wisp(p, velocity * 0.1 + Vector2(-facing * 14.0, 0), 0.8)
	if (_rar_level >= 3 or _rar_level == -1) and not is_grandmaster():
		_mote_t -= delta
		if _mote_t <= 0.0:
			_mote_t = 0.11 if _rar_level == 4 else (0.18 if _rar_level == 3 else 0.35)
			var q := position + Vector2(randf_range(-34, 34), -randf_range(0, height * 0.85))
			fx.mote(q, _rar_a if randf() < 0.6 else _rar_b, randf_range(5, 11), randf() < 0.3)


func _is_fast(mv: Dictionary) -> bool:
	var hits: Array = mv.get("hits", [])
	return not hits.is_empty() and int(hits[0]["from"]) <= 9


func add_ghost(col: Color, life: float) -> void:
	var best := _ghosts[0]
	for g in _ghosts:
		if g.t - g.life > best.t - best.life:
			best = g
	best.frame = _cur
	best.xf = Transform2D(0.0, position) * _xf
	var studio := _custom_look.studio
	if studio != null:
		best.frame = {"layers":studio.layers}
		best.xf = Transform2D(0.0, position) * studio.space
	best.t = 0.0
	best.life = life
	best.col = col


## Smears and limb trails from the move data: hit boxes give reach and height, `kind` and the name give the path.
func _strike(mv: Dictionary, t: int, origin: Vector2) -> void:
	if fx == null or str(mv.get("id", "")).begins_with("weapon_"):
		return
	var hits: Array = mv.get("hits", [])
	_trail_on = false
	for i in hits.size():
		var h: Dictionary = hits[i]
		var from := int(h["from"])
		var to := int(h["to"])
		var bx: Array = h["box"]
		var ctr := Vector2(float(bx[0]) + float(bx[2]) * 0.5, float(bx[1]) + float(bx[3]) * 0.5)
		if t >= from and t <= to and to - from >= 6 and velocity.length() > 260.0:
			_trail_on = true
			fx.trail_point(slot, origin + Vector2(ctr.x * facing, ctr.y), trail_color, clampf(float(bx[3]) * 0.42, 14.0, 34.0), 0.22)
		if t < from or t > to + 2 or _smeared.has(from):
			continue
		_smeared[from] = true
		if str(mv.get("trail", "foot")) == "none":
			continue
		_smear_for(mv, h, bx, ctr, origin)


func _smear_for(mv: Dictionary, h: Dictionary, bx: Array, ctr: Vector2, origin: Vector2) -> void:
	var kind := str(h.get("kind", "hand"))
	var hand := str(mv.get("trail", kind)) == "hand" or kind == "hand"
	var nm := str(mv.get("name", "")).to_lower()
	var spin := false
	for w in SPIN_WORDS:
		if nm.contains(w):
			spin = true
	var from_pt := Vector2(0, -height * (0.70 if hand else 0.52))
	if anim.begins_with("light_down") or ctr.y > -height * 0.28:
		from_pt = Vector2(0, -height * 0.3)
	var d := ctr - from_pt
	var reach := d.length() + float(bx[2]) * 0.30
	var th := d.angle()
	var strong := kind == "heavy" or anim.begins_with("heavy") or anim == "light3"
	var wd := (30.0 if hand else 44.0) * (1.25 if strong else 1.0)
	var dur := 0.17 if hand else 0.23
	if strong:
		dur += 0.05
	var mir := Vector2(facing, 1.0)
	if hand and absf(d.x) > absf(d.y) * 1.1:
		fx.smear_line(slot, origin, (from_pt + d * 0.92) * mir, d.normalized() * mir * reach * 1.15, wd * 0.62, dur, trail_color)
	elif spin and absf(d.y) < reach * 0.8:
		# a horizontal turn seen from the side: a flat ellipse passing in front of the body
		var back := PI if d.x >= 0.0 else 0.0
		var front := 0.0 if d.x >= 0.0 else PI
		fx.smear_arc(slot, origin, from_pt * mir, Vector2(reach * facing, reach * 0.30), back + 0.5 * signf(back - 0.1), front - 0.06, wd, dur + 0.03, trail_color,
			(th if d.x >= 0.0 else th - PI) * facing)
	else:
		var a0 := th + 1.75
		if ctr.y > -height * 0.35 and d.y > 0.0 and not anim.begins_with("light_down"):
			a0 = th - 1.9
		if d.x < 0.0:
			a0 = th - 1.6 if d.y <= 0.0 else th + 1.6
		fx.smear_arc(slot, origin, from_pt * mir, Vector2(reach * facing, reach), a0, th - 0.05, wd, dur, trail_color)
	_sfx(&"whoosh_heavy" if strong else &"whoosh_light")
	if strong or _fast:
		fx.whoosh_lines(origin + ctr * mir, (d.normalized() * mir), 4 if strong else 2, trail_color, 26.0)


## Head position for markers and bubbles, in this node's parent space.
func head_pos() -> Vector2:
	return position + Vector2(0, -height - 18.0)


func current_frame() -> Dictionary:
	return _cur


func fighter_icon() -> Texture2D:
	return _custom_look.studio.portrait() if _custom_look.studio != null else Bank.icon(char_id)


# ---------------------------------------------------------------- drawing
func _draw_frame(ci: CanvasItem, f: Dictionary, xf: Transform2D, col: Color, pad: float) -> void:
	var r: Rect2 = f["rect"]
	var g := r.grow(pad)
	ci.draw_set_transform_matrix(xf)
	ci.draw_texture_rect_region(f["tex"], Rect2(Vector2(-pad, -pad), g.size), g, col, false, false)


## Flying Crosscut has an occluded wrist behind the crossed blades.
## Draw the far forearm in source coordinates underneath both hilts, so
## the two painted hands, skins, outlines and costume stay in front.
func _draw_far_arm(ci: Canvas) -> void:
	var top := PackedVector2Array([Vector2(352,113), Vector2(366,117), Vector2(381,127), Vector2(394,139), Vector2(404,150)])
	var underside := PackedVector2Array([Vector2(410,172), Vector2(398,168), Vector2(384,157), Vector2(368,144), Vector2(350,136)])
	var skin := PackedColorArray()
	for i in top.size():
		skin.append(Color("f5b778"))
	for i in underside.size():
		skin.append(Color("ad623c"))
	ci.draw_set_transform_matrix(_xf)
	ci.draw_polygon(top + underside, skin)
	ci.draw_polyline(top, Color("25151b"), 2.3, true)
	ci.draw_polyline(underside, Color("25151b"), 2.3, true)


func _draw_body(ci: Canvas) -> void:
	if _cur.is_empty():
		return
	var studio := _custom_look.studio
	if studio != null and studio.atlas != null:
		if reflection > 0.0 and floor_y < INF and position.y > floor_y - 60.0:
			var mirror := Transform2D(Vector2(1,0),Vector2(0,-0.42),Vector2(0,(floor_y-position.y)*1.42))
			studio.draw(ci,mirror*studio.space,studio.layers,Color(1,1,1,reflection*0.4))
		studio.draw(ci,studio.space,studio.layers)
		return
	if reflection > 0.0 and floor_y < INF and position.y > floor_y - 60.0:
		var m := Transform2D(Vector2(1, 0), Vector2(0, -0.42), Vector2(0, (floor_y - position.y) * 1.42))
		if weapon.visible and weapon.bends_arms():
			weapon.draw_arms(ci, m * _xf, reflection * 0.4)
		elif _running_mesh or _bow_angle > 0.0:
			_draw_pose_mesh(ci, m * _xf, reflection * 0.4)
		else:
			_draw_frame(ci, _cur, m * _xf, Color(1, 1, 1, reflection * 0.4), 0.0)
	if weapon.visible and weapon.bends_arms():
		weapon.draw_arms(ci, _xf, 1.0)
	elif _running_mesh or _bow_angle > 0.0:
		_draw_pose_mesh(ci, _xf, 1.0)
	else:
		_draw_frame(ci, _cur, _xf, Color.WHITE, PAD)


# Piecewise leg rig for the hand-painted run. Work in the current drawing's
# local space. The torso and fists follow one rigid transform, each ankle
# travels independently and the knee takes up the remaining bend.
func _draw_pose_mesh(ci: Canvas, xf: Transform2D, alpha: float) -> void:
	if _run_indices.is_empty():
		_run_vertices.resize(RUN_COLS * RUN_ROWS)
		_run_uv.resize(RUN_COLS * RUN_ROWS)
		for row in RUN_ROWS - 1:
			for column in RUN_COLS - 1:
				var a := row * RUN_COLS + column
				var b := a + RUN_COLS
				_run_indices.append_array(PackedInt32Array([a, b, a+1, a+1, b, b+1]))
	var tex := _cur["tex"] as Texture2D
	var rect: Rect2 = _cur["rect"]
	var pivot: Vector2 = _cur["pivot"]
	if _bow_angle > 0.0:
		# Rotate the torso around the belt knot. Blend through the hips only,
		# leaving both legs planted and the physics belt attached to its socket.
		var hip: Vector2 = _cur["belt"]
		var band := height * float(bank.ppu) * 0.12
		for row in RUN_ROWS:
			var y := -PAD + (rect.size.y + 2 * PAD) * row / (RUN_ROWS - 1)
			var bend := _bow_angle * (1.0 - smoothstep(hip.y - band, hip.y + band, y))
			for col in RUN_COLS:
				var point := Vector2(-PAD + (rect.size.x + 2 * PAD) * col / (RUN_COLS - 1), y)
				var index := row * RUN_COLS + col
				_run_vertices[index] = hip + (point - hip).rotated(bend)
				_run_uv[index] = (rect.position + point) / tex.get_size()
	else:
		_stride_vertices(rect, pivot, tex.get_size())
	_run_colors[0] = Color(1, 1, 1, alpha)
	ci.draw_set_transform_matrix(xf)
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), _run_indices, _run_vertices, _run_colors, _run_uv,
		PackedInt32Array(), PackedFloat32Array(), tex.get_rid())


func _stride_vertices(rect: Rect2, pivot: Vector2, tex_size: Vector2) -> void:
	var ppu := float(bank["ppu"])
	var waist := float((_cur["belt"] as Vector2).y - pivot.y) / ppu
	var f := _stride - roundf(_stride)
	var px := (_gait.x * height / 6.0 if _solo else _step_px)
	var plant := -clampf(px * f, -14.0, 14.0)
	var front := Vector2.ZERO
	var rear := Vector2.ZERO
	var knee := 0.0
	match frame_index % 3:
		0: # Suspended split. Reach out, then sweep down into contact.
			var clearance := maxf((pivot.y - rect.size.y) / ppu, 0.0)
			front = Vector2(-absf(f) * 20.0, minf(f * 20.0, clearance))
			rear = Vector2(-8.0 * f, minf(-f * 12.0, clearance))
			knee = f * 13.0
		1: # Plant. Counter the actual distance covered over the floor.
			front = Vector2(plant, 0.0)
			rear = Vector2(f * 22.0, minf(0.0, -f * 19.0))
			knee = -5.0 * cos(f * PI)
		2: # Toe-off. The raised knee leads the extending shin.
			front = Vector2(f * 35.0, f * 12.0)
			rear = Vector2(plant, -maxf(f, 0.0) * 14.0)
			knee = -8.0 * sin((f + 0.5) * PI)
	var region := rect.grow(PAD)
	for row in RUN_ROWS:
		var y := -PAD + region.size.y * row / (RUN_ROWS - 1)
		var py := (y - pivot.y) / ppu
		var shin := smoothstep(waist + 3.0, -13.0, py)
		var bend := sin(PI * shin)
		for column in RUN_COLS:
			var x := -PAD + region.size.x * column / (RUN_COLS - 1)
			var px_local := (x - pivot.x) / ppu
			# Move the blend away from the supporting leg (even the centered
			# plant in Isaiah's fourth frame). The widest opposing displacements
			# are 31.5 px over a 104 px blend, so the slope stays below 0.46.
			var center := 0.0 if frame_index % 3 == 0 else (-52.0 if frame_index % 3 == 1 else 52.0)
			var lead := smoothstep(center - 52.0, center + 52.0, px_local)
			var offset := (rear.lerp(front, lead) - _hip_offset) * shin
			if py < waist + 5.0:
				offset += Weapon.arm_offset(_arm_swing, Vector2(px_local, py), height)
			offset.y -= _lean * facing * px_local * shin
			offset.x += bend * (3.5 + 0.42 * knee) * _run_weight
			offset.y += bend * knee * lead
			var index := row * RUN_COLS + column
			_run_vertices[index] = Vector2(x,y) + offset * ppu
			_run_uv[index] = (rect.position + Vector2(x,y)) / tex_size


func _draw_ghosts(ci: Canvas) -> void:
	var inv := Transform2D(0.0, -position)
	for g in _ghosts:
		if g.t < g.life and not g.frame.is_empty():
			var a := 1.0 - g.t / g.life
			if g.frame.has("layers"):
				if _custom_look.studio != null:
					_custom_look.studio.draw(ci,inv*g.xf,g.frame.layers,Color(g.col,0.5*a))
			elif _custom_look.studio == null:
				_draw_frame(ci, g.frame, inv * g.xf, Color(g.col, 0.5 * a), 0.0)


func _draw_showcase(ci: Canvas) -> void:
	var age := float(_ult_age)
	var detail := _density * 0.55
	var strength := 0.35 if _reduce_flash else 1.0
	var mid := Vector2(0, -height * 0.5)
	match ultimate_id:
		"kyle":
			Strokes.holy_spin(ci, Vector2.ZERO, facing, age, false, detail)
		"kaden":
			Strokes.heavenfall(ci, Vector2.ZERO, 0, age, detail, not _reduce_motion, strength)
		"isaiah", "noel":
			Strokes.thrust(ci, Vector2.ZERO, facing, age, ultimate_id == "isaiah", detail)
		"logan":
			Strokes.clock_face(ci, mid, age, 0.74, Vector2.ONE * 0.72)
		"gavin":
			Atlas.draw(ci, "glow", mid, Vector2(240, 300), Color(Strokes.MINT, 0.7))
			for j in int(20 * detail):
				var y := fposmod(j * 23 + (0 if _reduce_motion else age * 2.5), height)
				ci.draw_rect(Rect2(sin(15.7 * j) * 75, -y, 5, 5), Strokes.MINT)
		"nolan":
			Expansion.nolan_pulse(ci, Vector2.ZERO, height, age, detail, not _reduce_motion, strength)
		"mason":
			Expansion.rosary(ci, Vector2.ZERO, height, age, 480, false, detail, not _reduce_motion, strength)
		"owen":
			Expansion.tackle_warning(ci, Vector2.ZERO, facing, age, player_color, not _reduce_motion)
			Expansion.touchdown(ci, Vector2.ZERO, age, 0, player_color, detail, not _reduce_motion, strength, false)
			Expansion.touchdown(ci, Vector2.ZERO, age, 0, player_color, detail, not _reduce_motion, strength, true)
		"jonathan":
			Expansion.judgment_arc(ci, Vector2.ZERO, height, facing, Vector2.ZERO, age, detail, not _reduce_motion, strength)
		_:
			Legacy.draw(ci, ultimate_id, Vector2.ZERO, height, facing, age, Vector2.ZERO, 0.0, detail, not _reduce_motion, strength, false)
			Legacy.draw(ci, ultimate_id, Vector2.ZERO, height, facing, age, Vector2.ZERO, 0.0, detail, not _reduce_motion, strength, true)
	Expansion.cosmetic(ci, str(gear.get("effect", "")), Vector2.ZERO, height, age, 48, detail, not _reduce_motion, strength)


func _aura_power() -> float:
	if _ult_stage > 0:
		return 0.6 + 0.65 * smoothstep(15, 54, _ult_age) * (1.0 - smoothstep(78, 140, _ult_age))
	if state in [C.St.ATTACK, C.St.THROW, C.St.GRAB_TRY] or (_solo and not _solo_move.is_empty()):
		return 0.69
	return clampf(velocity.length() * 0.00065, 0.0, 0.44)


func _draw_aura(ci: Canvas) -> void:
	if _solo_ultimate and _ult_stage > 0:
		_draw_showcase(ci)
	var strength := _density * (0.44 if _reduce_aura else 1.0)
	if gear.get("outfit") == "grandmaster_slayer" and not _reduce_motion:
		VictoryArt.embers(ci, height, _time, strength)
	if anim == "victory" and _ult_stage == 0 and gear.get("victory", "") in LegacyGear.VICTORIES:
		VictoryArt.draw(ci, gear.victory, height, _victory_time, strength, _reduce_motion, _reduce_flash or _reduce_aura)
	if is_grandmaster():
		Aura.crimson(ci, height, _time, velocity, _aura_power(), _density, _reduce_aura, not _reduce_motion, not _reduce_flash)
		return
	if rarity_id in Aura.TIERS:
		Aura.trim(ci, rarity_id, height, 0.0 if _reduce_motion else _time, _rar_a, _rar_b, _density)
	var pulse := 0.5 + 0.5 * sin(_time * 2.4)
	var lv := absi(_rar_level)
	var a: float = [0.0, 0.10, 0.15, 0.24 + 0.08 * pulse, 0.28 + 0.12 * pulse][lv]
	var s := height * (1.5 + 0.12 * pulse)
	Atlas.draw(ci, "glow", Vector2(0, -height * 0.5), Vector2(s * 0.95, s * 1.25), Color(_rar_a, a))
	if _rar_level == 4:
		Atlas.draw(ci, "glow", Vector2(0, -height * 0.18), Vector2(s * 1.3, s * 0.6), Color(_rar_b, a * 0.8))


func _draw_shadow(ci: Canvas) -> void:
	if floor_y == INF:
		return
	var h := floor_y - position.y
	if h < -6.0 or h > 620.0:
		return
	var k := 1.0 - clampf(h / 620.0, 0.0, 1.0)
	var w := height * lerpf(0.42, 0.92, k)
	var x0 := maxf(position.x - w * 0.5, floor_l)
	var x1 := minf(position.x + w * 0.5, floor_r)
	if x1 - x0 < 4.0:
		return
	var reg := Atlas.region("shadow")
	var u0 := (x0 - position.x + w * 0.5) / w
	var u1 := (x1 - position.x + w * 0.5) / w
	# only the near half of the ellipse: the floor is seen edge-on, so nothing may fall on the wall behind it
	var src := Rect2(reg.position.x + reg.size.x * u0, reg.position.y + reg.size.y * 0.46, reg.size.x * (u1 - u0), reg.size.y * 0.54)
	ci.draw_texture_rect_region(Atlas.texture(), Rect2(x0 - position.x, h - 1.0, x1 - x0, 11.0 * (0.5 + 0.5 * k)), src, Color(1, 1, 1, 0.8 * k * k))


func _draw_front(ci: Canvas) -> void:
	var studio := _custom_look.studio
	if studio != null and weapon.visible and not hidden_body and weapon.z_index >= _body.z_index:
		studio.draw(ci,studio.space,studio.hands,_light.lerp(_flash_col,clampf(_flash,0,1)*0.88))
	if not weapon.visible and anim.begins_with("weapon_") and frame_index in [1, 4] \
			and not _reduce_motion and _density > 0.0 and (fx == null or fx.density > 0.0):
		weapon.draw_painted_trails(ci, _cur, _xf)
	if state == C.St.RESPAWN and not _solo:
		var bob := sin(_time * 3.0) * 2.0
		Atlas.draw(ci, "glow", Vector2(0, 14), Vector2(260, 90), Color(player_color, 0.45))
		Atlas.draw(ci, "stand", Vector2(0, 20 + bob), Vector2(150, 52), player_color.lerp(Color(0.95, 0.9, 0.82), 0.55))
	if (state == C.St.BLOCK or state == C.St.BLOCKSTUN) and not _solo:
		var st := clampf(stamina, 0.0, 1.0)
		var s := height * lerpf(0.80, 1.14, st) * (1.0 + 0.05 * sin(_time * 9.0) + (0.10 if state == C.St.BLOCKSTUN and _hitlag > 0 else 0.0))
		var col := Color(1.0, 0.25, 0.18).lerp(player_color.lerp(Color(0.85, 0.95, 1.0), 0.45), smoothstep(0.12, 0.6, st))
		var a := 0.85 if st > 0.3 else 0.6 + 0.3 * sin(_time * 24.0)
		ci.draw_set_transform(Vector2(facing * 5.0, -height * 0.5), _time * 0.7, Vector2.ONE)
		Atlas.draw(ci, "shield", Vector2.ZERO, Vector2(s, s), Color(col, a))
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if show_marker and not hidden_body:
		var y := -height - 30.0 + sin(_time * 4.0) * 2.5
		Atlas.draw(ci, "marker", Vector2(0, y), Vector2(27, 20), player_color)
