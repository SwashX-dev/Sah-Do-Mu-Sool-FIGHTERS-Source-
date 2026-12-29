extends Node2D
## Runs and shows one match. See Documentation/CONTRACTS.md section 5.
##
##   var mv := preload("res://Scripts/match/match_view.tscn").instantiate()
##   mv.setup(cfg, session)      # session = null runs a local session
##   parent.add_child(mv)        # starts at once
##
## The view never writes to the simulation, except for the training tools, which only exist in "training" mode.

signal finished(result: Dictionary)
signal quit_requested()
signal paused_changed(paused: bool)
signal match_event(event: Array) ## every simulation event once, for the HUD
signal training_changed()

const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const LocalSession = preload("res://Scripts/match/local_session.gd")
const FighterView = preload("res://Scripts/match/fighter_view.gd")
const ArenaView = preload("res://Scripts/match/arena_view.gd")
const Fx = preload("res://Scripts/match/fx.gd")
const Cam = preload("res://Scripts/match/camera.gd")
const Overlay = preload("res://Scripts/match/overlay.gd")
const UltimateFx = preload("res://Scripts/match/ultimate_fx.gd")
const HUD_SCENE := "res://UI/hud/hud.tscn"
const AI_BRAIN := "res://Scripts/ai/ai_brain.gd"
const DEFAULT_COLORS: Array[Color] = [Color("#e8483f"), Color("#3f8ef0"), Color("#f0b83a"), Color("#46b86a"), Color("#b17cf5"), Color("#29cacf")]
const FREE_STATES: Array[int] = [C.St.IDLE, C.St.WALK, C.St.RUN, C.St.SPRINT, C.St.CROUCH, C.St.AIR, C.St.BLOCK, C.St.JUMPSQUAT]

var cfg: Dictionary = {}
var sim: Sim
## World-space goals supplied by a scenario. No simulation or network state.
var objective_points := PackedVector2Array()
var session: RefCounted
var fighters: Array[FighterView] = []
var gear: Array[Dictionary] = [] ## what each fighter wears and carries in this match
var fx: Fx
var cam: Cam
var arena_view: ArenaView
var overlay: Overlay
var ultimate_fx: UltimateFx
var hud_slot: CanvasLayer
var hud: Node
var online := false
var _signatures := PackedInt32Array()
var _ult_hits := PackedInt32Array()
var local_slot := 0 ## the player on this machine, for the HUD and the result
var paused := false
## Replaces device and AI input when set: func(tick: int, sim) -> PackedInt32Array. For tests and replays.
var input_override: Callable = Callable()
## Training options, see set_training().
var training := {"infinite_health": false, "dummy": "stand", "hitboxes": false, "frame_data": false, "refill_ultimate": true}

var _world: Node2D
var _boxes: Node2D
var _brains: Dictionary = {}
var _prev := PackedInt64Array()
var _cur := PackedInt64Array()
var _smooth: Array[Vector2] = []
var _pos: Array[Vector2] = []
var _settings: Node
var _audio: Node
var _controls: Node
var _built := false
var _done := false
var _result: Dictionary = {}
var _surfaces: Array = []
var _cine := 0.0
var _cine_point := Vector2.ZERO
var _slow := 1.0
var _smoke_t: Array[float] = []
var _frame_info: Dictionary = {}
var _adv: Dictionary = {}
var _last_skid := 0
var _posed_for := Vector2.ZERO ## view size the fighters and the camera were last placed for


class Boxes:
	extends Node2D
	var view: Node2D

	func _draw() -> void:
		view.call(&"_draw_boxes", self)


func setup(p_cfg: Dictionary, p_session: RefCounted = null) -> void:
	cfg = p_cfg
	session = p_session
	online = str(cfg.get("mode", "")) == "online"
	if is_inside_tree():
		_build()


func _ready() -> void:
	if not cfg.is_empty():
		_build()


func _build() -> void:
	if _built:
		return
	_built = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var root := get_tree().root
	_settings = root.get_node_or_null(^"Settings")
	_audio = root.get_node_or_null(^"AudioDirector")
	_controls = root.get_node_or_null(^"Controls")
	var content := root.get_node(^"Content")
	var arena_id := str(cfg.get("arena", "dojo"))
	var arena: Dictionary = content.call(&"arena", arena_id)
	if arena.is_empty():
		push_error("Unknown arena '%s'" % arena_id)
		return
	var loadouts: Array[Dictionary] = content.call(&"loadouts_for", cfg)
	sim = Sim.new()
	sim.setup(cfg, loadouts, arena)
	if session == null:
		session = LocalSession.new()
	session.call(&"start", sim, cfg)
	local_slot = _find_local_slot()
	for s: Array in arena["solids"]:
		_surfaces.append([float(s[0]), float(s[1]), float(s[2])])
	for p: Array in arena["platforms"]:
		_surfaces.append([float(p[0]), float(p[1]), float(p[2])])

	arena_view = ArenaView.new()
	var q := str(_setting("graphics_quality", "high"))
	var pq := str(_setting("particle_quality", "high"))
	arena_view.density = float({"off": 0.0, "low": 0.4, "medium": 0.7}.get(pq, 1.0))
	add_child(arena_view)
	arena_view.setup(arena, str(content.call(&"arena_dir", arena_id)))
	if arena_view.environment:
		arena_view.environment.start(cfg.get("players", []), _settings)
	_world = Node2D.new()
	add_child(_world)
	fx = Fx.new()
	fx.apply_settings(_settings)
	fx.dust_color = arena_view.dust
	_world.add_child(fx)
	var players: Array = cfg.get("players", [])
	_signatures.resize(players.size())
	_ult_hits.resize(players.size())
	for i in players.size():
		var pl: Dictionary = players[i]
		var f := FighterView.new()
		f.slot = i
		_world.add_child(f)
		f.setup(str(pl["char"]), str(pl.get("rarity", "standard")))
		# The compiled gear, so a rule that disables shop weapons also shows the signature weapon.
		var worn: Variant = loadouts[i].get("gear", pl.get("gear", {})) if i < loadouts.size() else {}
		f.set_gear(worn if worn is Dictionary else {})
		if loadouts[i].has("custom") and f.has_method(&"set_custom"):
			f.call(&"set_custom", loadouts[i].custom)
		gear.append(f.gear)
		f.set_player_color(_player_color(i))
		f.enter_match(fx)
		f.show_marker = true
		f.reflection = arena_view.reflection if q != "low" else 0.0
		fighters.append(f)
		_smooth.append(Vector2.ZERO)
		_pos.append(Vector2.ZERO)
		_smoke_t.append(0.0)
		# Online, the host's session owns the CPU fighters and shares their inputs.
		if str(pl.get("kind", "human")) == "cpu" and not online:
			_make_brain(i)
	_boxes = Boxes.new()
	(_boxes as Boxes).view = self
	_boxes.z_index = 90
	_boxes.visible = false
	_world.add_child(_boxes)
	cam = Cam.new()
	cam.setup(arena.get("camera", []))
	cam.shake_scale = float(_setting("screen_shake", 1.0))
	cam.reduce_motion = bool(_setting("reduce_motion", false))
	add_child(cam)
	cam.make_current()
	var ol := CanvasLayer.new()
	ol.layer = 5
	add_child(ol)
	ultimate_fx = UltimateFx.new()
	_world.add_child(ultimate_fx)
	ultimate_fx.setup(fighters, fx, cam, ol, q == "low", sim)
	var shown: Array[Dictionary] = []
	for i in gear.size():
		shown.append({"gear": gear[i], "id": loadouts[i].id, "ultimate_id": loadouts[i].get("ultimate_id", loadouts[i].id)})
	ultimate_fx.set_loadouts(shown)
	ultimate_fx.cue.connect(func(sound: StringName, at: Vector2, volume: float) -> void: _sfx(sound, at.x, volume))
	overlay = Overlay.new()
	overlay.fighters = fighters
	overlay.cam = cam
	overlay.flash_scale = 0.25 if _setting("reduce_flashing", false) else 1.0
	ol.add_child(overlay)
	hud_slot = CanvasLayer.new()
	hud_slot.name = "HudSlot"
	hud_slot.layer = 10
	add_child(hud_slot)
	_cur = sim.S.duplicate()
	_prev = _cur
	_tick_fighters()
	if ResourceLoader.exists(HUD_SCENE):
		hud = (load(HUD_SCENE) as PackedScene).instantiate()
		hud_slot.add_child(hud)
		if hud.has_method(&"setup"):
			hud.call(&"setup", self)
	if _settings and _settings.has_signal(&"changed"):
		_settings.connect(&"changed", _on_setting_changed)
	if _audio:
		_audio.call(&"play_match_music", cfg, StringName(str(arena.get("music", "dojo"))))


func _find_local_slot() -> int:
	if cfg.has("local_slot"):
		return int(cfg["local_slot"])
	if online and session.get(&"local_slot") != null:
		return int(session.get(&"local_slot"))
	var players: Array = cfg.get("players", [])
	for i in players.size():
		if str(players[i].get("kind", "human")) == "human":
			return i
	return 0


func _setting(key: String, default: Variant) -> Variant:
	return _settings.call(&"get_value", key, default) if _settings else default


## Settings can change behind the pause menu.
func _on_setting_changed(key: String, _value: Variant) -> void:
	if arena_view.environment:
		arena_view.environment.apply_settings(_settings)
	match key:
		"graphics_quality":
			ultimate_fx.low_quality = _value == "low"
		"screen_shake", "reduce_motion":
			cam.shake_scale = float(_setting("screen_shake", 1.0))
			cam.reduce_motion = bool(_setting("reduce_motion", false))
		"reduce_flashing", "particle_quality", "damage_numbers":
			fx.apply_settings(_settings)
			overlay.flash_scale = 0.25 if _setting("reduce_flashing", false) else 1.0
		"colorblind_colors":
			for i in fighters.size():
				fighters[i].set_player_color(_player_color(i))


func _player_color(i: int) -> Color:
	var list: Array = DEFAULT_COLORS
	if _settings:
		var name_ := "PLAYER_COLORS_SAFE" if _setting("colorblind_colors", false) else "PLAYER_COLORS"
		var consts: Dictionary = (_settings.get_script() as Script).get_script_constant_map()
		list = consts.get(name_, DEFAULT_COLORS)
	return list[i % list.size()]


func _make_brain(i: int) -> void:
	if not ResourceLoader.exists(AI_BRAIN):
		return
	var b: RefCounted = (load(AI_BRAIN) as GDScript).new()
	b.call(&"setup", i, str(cfg["players"][i].get("difficulty", cfg.get("difficulty", "normal"))), int(cfg.get("seed", 1)) + i * 7919)
	_brains[i] = b


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if session and _built:
		session.call(&"finish")


# ---------------------------------------------------------------- fixed 60 Hz
func _physics_process(_delta: float) -> void:
	if sim == null or _done:
		return
	if paused and not online:
		_prev = _cur
		return
	var n: int = session.call(&"advance", _gather_inputs())
	if n > 0:
		_prev = _cur
		_cur = sim.S.duplicate()
		_correct_smoothing()
		_tick_fighters()
		_watch_training()
	else:
		_prev = _cur
	for e: Array in session.call(&"poll_events"):
		_on_event(e)
		match_event.emit(e)
	if _cur[C.H.PHASE] == C.Ph.DONE and not _done:
		_finish("time" if _cur[C.H.R1] == 1 else "stocks", int(_cur[C.H.WINNER]))


var menu_has_input := false


func _gather_inputs() -> PackedInt32Array:
	if input_override.is_valid():
		return input_override.call(int(_cur[C.H.TICK]), sim)
	var players: Array = cfg["players"]
	var out := PackedInt32Array()
	out.resize(players.size())
	if online and menu_has_input:
		# Keep the network clock running, but never turn a draft into attacks.
		if _controls:
			_controls.call(&"release_all")
		return out
	for i in players.size():
		var kind := str(players[i].get("kind", "human"))
		if str(cfg.get("mode", "")) == "training" and i > 0:
			out[i] = _dummy_input(i)
		elif kind == "cpu":
			if _brains.has(i):
				out[i] = int((_brains[i] as RefCounted).call(&"think", sim))
		elif kind == "human" and _controls:
			var armed: bool = _cur[C.H.SIZE + i * C.F.SIZE + C.F.WEAPON] != 0
			out[i] = int(_controls.call(&"sample", int(players[i].get("local_slot", 0)), armed))
	return out


func _tick_fighters() -> void:
	for i in fighters.size():
		var b := C.H.SIZE + i * C.F.SIZE
		fighters[i].tick(_cur, b, sim.move_def(i), sim.loadouts[i])
		if sim.loadouts[i].get("ultimate_id", sim.loadouts[i].id) == "kaden" and _cur[b + C.F.ULT_AGE] >= 12 and _cur[b + C.F.ULT_AGE] < 34 and _prev[b + C.F.ULT_AGE] < 12:
			var launch := Vector2(float(_cur[b + C.F.X]), float(_cur[b + C.F.ULT_AUX])) / C.SUB
			fx.sky_launch(launch)
			cam.shake(0.23, Vector2.UP)
			arena_view.stir(0.7)


func _raw_pos(s: PackedInt64Array, i: int) -> Vector2:
	var b := C.H.SIZE + i * C.F.SIZE
	return Vector2(s[b + C.F.X], s[b + C.F.Y]) / C.SUB


## Online, a corrected prediction moves a fighter in one tick. Fold that jump into an offset that fades out.
func _correct_smoothing() -> void:
	if not online:
		return
	for i in fighters.size():
		var b := C.H.SIZE + i * C.F.SIZE
		var moved := _raw_pos(_cur, i) - _raw_pos(_prev, i)
		var v0 := Vector2(_prev[b + C.F.VX] + _prev[b + C.F.KBX], _prev[b + C.F.VY] + _prev[b + C.F.KBY]) / C.SUB
		var v1 := Vector2(_cur[b + C.F.VX] + _cur[b + C.F.KBX], _cur[b + C.F.VY] + _cur[b + C.F.KBY]) / C.SUB
		var slack := maxf(v0.length(), v1.length()) + 8.0
		if moved.length() > slack and moved.length() < 160.0:
			_smooth[i] = (_smooth[i] - (moved - v1)).limit_length(90.0)


# ---------------------------------------------------------------- every rendered frame
func _process(delta: float) -> void:
	if sim == null or cam == null:
		return
	var real := delta / maxf(Engine.time_scale, 0.05)
	var d := 0.0 if paused and not online else delta
	var alpha := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	fx.time_scale = 0.0 if d == 0.0 else 1.0
	# A match that starts paused, or is resized while paused, still needs one placed picture.
	var view := get_viewport_rect().size
	var place := d > 0.0 or view != _posed_for
	_posed_for = view
	_update_cinematic(real if d > 0.0 else 0.0)
	ultimate_fx.sync(_cur, alpha if _cur[C.H.TICK] != _prev[C.H.TICK] and d > 0.0 else 0.0, _done)
	fx.origins.resize(fighters.size())
	var pts: Array[Vector2] = []
	var vels: Array[Vector2] = []
	var hs: Array[float] = []
	for i in fighters.size():
		var f := fighters[i]
		var b := C.H.SIZE + i * C.F.SIZE
		var p0 := _raw_pos(_prev, i)
		var p1 := _raw_pos(_cur, i)
		var p := p1 if p0.distance_to(p1) > 130.0 else p0.lerp(p1, alpha)
		if f.state == C.St.LEDGE or (_cur[b + C.F.ULT_STAGE] == 4 and _prev[b + C.F.ULT_STAGE] != 4):
			# Keep the hanging hand or the landing foot in contact on a corrected tick.
			p = p1
			_smooth[i] = Vector2.ZERO
		elif _smooth[i] != Vector2.ZERO:
			_smooth[i] *= exp(-16.0 * d)
			if _smooth[i].length() < 0.2:
				_smooth[i] = Vector2.ZERO
			p += _smooth[i]
		_pos[i] = p
		fx.origins[i] = p
		_ground_under(f, p)
		var light := arena_view.light_at(p + Vector2(0, -f.height * 0.5))
		ultimate_fx.light_actor(i, light, arena_view.rim, arena_view.key_dir, arena_view.outline)
		var t := lerpf(float(_prev[b + C.F.MOVE_T]), float(_cur[b + C.F.MOVE_T]), alpha) if _prev[b + C.F.MOVE] == _cur[b + C.F.MOVE] else float(_cur[b + C.F.MOVE_T])
		if place:
			f.frame(d, p, sim.move_def(i), t)
			_flight_smoke(i, f, d)
		f.z_index = 8 + (6 if f.state == C.St.ATTACK or f.state == C.St.THROW or f.state == C.St.GRAB_HOLD or _cur[b + C.F.ULT_STAGE] > 0 else 0) + i
		if f.state != C.St.KO and _cur[b + C.F.STOCKS] > 0:
			pts.append(p)
			vels.append(f.velocity if f.state != C.St.TUMBLE else f.velocity * 0.5)
			hs.append(f.height)
	for goal in objective_points:
		pts.append(goal)
		vels.append(Vector2.ZERO)
		hs.append(120.0)
	for point in ultimate_fx.camera_points():
		pts.append(point)
		vels.append(Vector2.ZERO)
		hs.append(0.0)
	if place:
		cam.update(real, pts, vels, hs)
		if arena_view.environment:
			arena_view.environment.match_state(_cur, time_left())
		arena_view.update(d * ultimate_fx.ambience_speed(), cam.base_center(), cam.current_zoom(), view)
		# Heavenfall can rise beyond the painted camera bounds. Stop vertical
		# parallax at that edge without shifting the stage or collision surfaces.
		var overscan := cam.view_rect().position.y - cam.bounds.position.y
		if overscan < -0.01:
			for layer: Dictionary in arena_view._layers:
				var depth := float(layer["p"])
				var painted: Sprite2D = layer["node"]
				painted.position.y += overscan * depth * arena_view._zoom_for(depth, cam.current_zoom()) / cam.current_zoom()
	ultimate_fx.project()
	overlay.update(real)
	if _boxes.visible:
		_boxes.queue_redraw()


func _ground_under(f: FighterView, p: Vector2) -> void:
	var best := INF
	f.floor_l = -INF
	f.floor_r = INF
	for s: Array in _surfaces:
		if p.x > float(s[0]) - 24.0 and p.x < float(s[0]) + float(s[2]) + 24.0 and float(s[1]) >= p.y - 5.0 and float(s[1]) < best:
			best = float(s[1])
			f.floor_l = float(s[0])
			f.floor_r = float(s[0]) + float(s[2])
	f.floor_y = best


func _flight_smoke(i: int, f: FighterView, d: float) -> void:
	if f.state != C.St.TUMBLE or f.hidden_body:
		return
	var sp := f.velocity.length()
	if sp < 700.0:
		return
	# spaced by distance, not time: puffs always overlap, whatever the speed or frame rate
	_smoke_t[i] += sp * d
	if _smoke_t[i] < 26.0:
		return
	var c := f.position + Vector2(0, -f.height * 0.5)
	var k := clampf(sp / 2600.0, 0.0, 1.0)
	var n := mini(int(_smoke_t[i] / 26.0), 12)
	for j in n:
		fx.launch_smoke(c - f.velocity.normalized() * 26.0 * j, f.velocity, k)
	_smoke_t[i] = fmod(_smoke_t[i], 26.0)
	if k > 0.4 and randf() < 0.3:
		fx.whoosh_lines(c, f.velocity.normalized(), 1, f.player_color.lightened(0.5), 40.0)


func _update_cinematic(d: float) -> void:
	if _cine <= 0.0:
		return
	_cine -= d
	# first the hit that ended it, then the fighter left standing
	var w := int(_cur[C.H.WINNER])
	if _cine < 2.35 and w >= 0 and w < fighters.size():
		# the HUD banner fills the band above the middle, so the winner stands in the lower half
		cam.focus(_pos[w] + Vector2(0, -205.0), 1.6)
	if not online:
		_slow = 0.3 if _cine > 2.5 else move_toward(_slow, 1.0, d * 1.8)
		Engine.time_scale = _slow
	if _cine <= 0.0:
		Engine.time_scale = 1.0


# ---------------------------------------------------------------- events
func _sfx(sound: StringName, x: float = 0.0, volume: float = 1.0) -> void:
	if _audio:
		_audio.call(&"play_sfx", sound, {"x": x, "volume": volume})


func _rumble(i: int, weak: float, strong: float, time: float) -> void:
	if i < 0 or i >= fighters.size() or _controls == null:
		return
	var pl: Dictionary = cfg["players"][i]
	if str(pl.get("kind", "")) == "human":
		_controls.call(&"rumble", int(pl.get("local_slot", 0)), weak, strong, time)


func _on_event(e: Array) -> void:
	var type: int = e[0]
	var i: int = e[1]
	var at := Vector2(float(e[2]), float(e[3])) / C.SUB
	var f: FighterView = fighters[i] if i >= 0 and i < fighters.size() else null
	if f != null:
		if type == C.Ev.SPECIAL:
			_signatures[i] += 1
		elif type == C.Ev.ULT_IMPACT and int(e[4]) >= 0:
			_ult_hits[i] += 1
	# The newer ultimates and a breaking weapon bring their own burst, shake and sound.
	var cinematic := ultimate_fx.present_event(e, _cur)
	# Play from confirmed match events so re-simulation never repeats a swing or cue.
	if type == C.Ev.PICKUP or type == C.Ev.SWING:
		var swing := type == C.Ev.SWING
		if not swing or str(sim.loadouts[i].moves[int(e[4])].id).begins_with("weapon_"):
			var kind := str(sim.loadouts[i].get("weapon", {}).get("kind", "staff"))
			_sfx(&"swords" if kind in ["dual_swords", "sword", "steel_sword"] else &"bamboo", at.x, 0.68 if swing else 0.9)
	elif type == C.Ev.WEAPON_SPAWN:
		_sfx(&"ledge", at.x, 0.55)
	elif type == C.Ev.DISCARD:
		_sfx(&"whoosh_light", at.x, 0.45)
	elif type == C.Ev.ULTIMATE and not cinematic and sim.loadouts[i].get("ultimate_id", sim.loadouts[i].id) != "logan":
		_sfx(&"burst", at.x)
	match type:
		C.Ev.WEAPON_SPAWN, C.Ev.PICKUP, C.Ev.DISCARD:
			if type == C.Ev.PICKUP and f:
				at = Vector2(e[4], e[5]) / C.SUB
			fx.weapon_burst(at, type == C.Ev.WEAPON_SPAWN, type == C.Ev.DISCARD)
		C.Ev.ULTIMATE:
			if cinematic:
				arena_view.stir(0.62)
			elif f.ultimate_id != "logan":
				arena_view.stir(0.62)
				fx.ring_jump(at, UltimateFx.Callout.COLORS.get(f.ultimate_id, Color.WHITE))
		C.Ev.ULT_IMPACT when cinematic:
			_ultimate_wind(f, at, int(e[4]))
		C.Ev.ULT_IMPACT:
			var tint: Color = UltimateFx.Callout.COLORS.get(f.ultimate_id, Color.WHITE)
			var victim := int(e[4])
			if f.ultimate_id == "kaden":
				fx.ground_impact(at, 0.65, tint)
				cam.shake(0.48, Vector2.DOWN)
				arena_view.stir(1.4)
				for other in fighters:
					var push := other.position - at
					var radius := float(Sim.HEAVENFALL_RADIUS) / C.SUB
					if push.length() < radius:
						other.belt.add_gust(Vector2(signf(push.x) * 6800, -6400) * (1.0 - push.length() / radius))
			elif victim >= 0 and victim < fighters.size():
				var spot := _raw_pos(_cur, victim) - Vector2(0, fighters[victim].height * 0.55)
				fx.finisher(spot, f.facing, f.ultimate_id, tint)
				if f.ultimate_id == "isaiah":
					cam.shake(0.33, Vector2(f.facing, -0.18))
			overlay.flash(tint.lightened(0.35), 0.09 if f.ultimate_id == "noel" else 0.16)
		C.Ev.WEAPON_BREAK:
			f.belt.add_gust(Vector2(-f.facing * 1800.0, -900.0))
			_rumble(i, 0.35, 0.5, 0.12)
		C.Ev.COUNTDOWN:
			_sfx(&"count_fight" if int(e[4]) == 0 else &"count_tick")
			if int(e[4]) == 0:
				arena_view.stir(0.5)
		C.Ev.GAME_SET:
			_sfx(&"game_set")
			_cine = maxf(_cine, 3.0)
			overlay.bars(true)
			if _audio:
				_audio.call(&"set_intensity", 0.0)
		C.Ev.JUMP:
			fx.dust_jump(at, f.velocity.x)
			_sfx(&"jump", at.x)
		C.Ev.DJUMP:
			f.on_double_jump()
			fx.ring_jump(at, f.player_color)
			_sfx(&"djump", at.x)
		C.Ev.LAND:
			var k := clampf(float(e[4]) / 1000.0, 0.0, 1.0)
			fx.dust_land(at, k * 0.7)
			f.belt.add_gust(Vector2(0, -2600.0 * k))
			_sfx(&"land_heavy" if k > 0.75 else &"land", at.x, 0.5 + 0.5 * k)
		C.Ev.FASTFALL:
			fx.whoosh_lines(at + Vector2(0, -f.height * 0.5), Vector2.DOWN, 5, Color.WHITE, 34.0)
			fx.spawn(Fx.L.ADD, Fx.Atlas.region("glint"), at + Vector2(0, -f.height * 0.5), Vector2(110, 110), 0.18, Color(1, 1, 1, 0.8), Fx.Cv.POP)
		C.Ev.SWING, C.Ev.SPECIAL:
			f.on_swing()
			_note_move(i)
			var mv_name := str(sim.move_def(i).get("name", "")).to_lower()
			if mv_name.contains("div") or (str(sim.move_def(i).get("id", "")) == "air_d"):
				_sfx(&"dive", at.x)
		C.Ev.HIT:
			_on_hit(e, i, f, at)
		C.Ev.BLOCKED:
			var a := fighters[int(e[4])] if int(e[4]) >= 0 else f
			var dirx := signf(f.position.x - a.position.x)
			var perfect := int(e[6]) == 1
			fx.block_hit(f.position + Vector2(-dirx * 32.0, -f.height * 0.55), -dirx, clampf(float(e[5]) / 160.0, 0.1, 1.0), f.player_color)
			if perfect:
				fx.counter(f.position + Vector2(-dirx * 32.0, -f.height * 0.55), Color(0.8, 0.95, 1.0))
			f.flash(Color(0.75, 0.9, 1.0), 0.45)
			f.belt.add_gust(Vector2(dirx * 5000.0, -800.0))
			cam.shake(0.10, Vector2(dirx, 0))
			_sfx(&"block", at.x)
			_begin_advantage(int(e[4]), i)
		C.Ev.GUARDBREAK:
			fx.guard_break(at + Vector2(0, -f.height * 0.5), f.player_color)
			f.flash(Color.WHITE, 0.9)
			overlay.flash(f.player_color.lightened(0.6), 0.18)
			cam.shake(0.45)
			_sfx(&"guard_break", at.x)
		C.Ev.GRAB:
			fx.spawn(Fx.L.FRONT, Fx.Atlas.region("ring_thin"), at + Vector2(f.facing * 44.0, -f.height * 0.62), Vector2(90, 90), 0.22, Color.WHITE, Fx.Cv.RING)
			_sfx(&"grab", at.x)
		C.Ev.THROW:
			fx.whoosh_lines(at + Vector2(0, -f.height * 0.5), Vector2(f.facing, -0.3).normalized(), 5, f.trail_color, 40.0)
			_sfx(&"throw", at.x)
		C.Ev.GRAB_BREAK, C.Ev.CLANK:
			fx.block_hit(at + Vector2(f.facing * 38.0, -f.height * 0.6), f.facing, 0.5, Color.WHITE)
			cam.shake(0.14)
			_sfx(&"block", at.x)
		C.Ev.COUNTER:
			fx.counter(at + Vector2(0, -f.height * 0.55), f.player_color)
			f.flash(Color.WHITE, 0.8)
			overlay.flash(Color(0.9, 0.95, 1.0), 0.22)
			cam.shake(0.25)
			_sfx(&"hit_crit", at.x)
		C.Ev.DODGE:
			f.add_ghost(f.player_color.lightened(0.3), 0.26)
			_sfx(&"dodge", at.x)
		C.Ev.ROLL, C.Ev.TECH:
			fx.dust_skid(at, -f.facing, 0.9)
			_sfx(&"roll", at.x)
		C.Ev.LEDGE_GRAB:
			fx.spawn(Fx.L.ADD, Fx.Atlas.region("glint"), at + f.ledge_point, Vector2(120, 120), 0.22, Color(1, 1, 1, 0.9), Fx.Cv.POP)
			_sfx(&"ledge", at.x)
		C.Ev.GROUND_IMPACT:
			var g := clampf(float(e[4]) / 1000.0, 0.1, 1.0)
			fx.ground_impact(Vector2(at.x, f.floor_y if f.floor_y < INF else at.y), g, f.trail_color)
			cam.shake(0.25 + 0.4 * g, Vector2.DOWN)
			arena_view.stir(0.4 * g)
			for o in fighters:
				var dd := o.position - at
				if dd.length() < 420.0:
					o.belt.add_gust(Vector2(signf(dd.x + 0.01) * 5200.0, -5200.0) * g * (1.0 - dd.length() / 420.0))
			_sfx(&"ground_impact", at.x, 0.6 + 0.4 * g)
		C.Ev.KO:
			_on_ko(e, i, f, at)
		C.Ev.RESPAWN:
			fx.respawn(at, f.player_color)
			_sfx(&"respawn", at.x)
		C.Ev.SUDDEN_DEATH:
			overlay.flash(Color(0.7, 0.05, 0.06), 0.5)


## A football landing or a falling axe kick pushes belts and scenery around its landing point.
func _ultimate_wind(f: FighterView, at: Vector2, victim: int) -> void:
	var tint: Color = UltimateFx.Callout.COLORS.get(f.ultimate_id, Color.WHITE)
	if victim >= 0:
		overlay.flash(tint.lightened(0.35), 0.1)
		return
	# Owen's confirmed impact event carries the landing point even when
	# the current snapshot has already cleared the ultimate.
	overlay.flash(tint.lightened(0.35), 0.14)
	arena_view.stir(1.1)
	for other in fighters:
		var push := other.position - at
		if push.length() < 520.0:
			other.belt.add_gust(Vector2(signf(push.x + 0.01) * 6000.0, -5200.0) * (1.0 - push.length() / 520.0))


func _on_hit(e: Array, i: int, f: FighterView, at: Vector2) -> void:
	var a := int(e[4])
	var dmg := int(e[5])
	var k := clampf(float(e[6]) / 1000.0, 0.0, 1.0)
	var att: FighterView = fighters[a] if a >= 0 and a < fighters.size() else null
	var b := C.H.SIZE + i * C.F.SIZE
	var dir := Vector2(float(_cur[b + C.F.KBX]), float(_cur[b + C.F.KBY]))
	if dir.length() < 1.0:
		dir = Vector2(f.position.x - (att.position.x if att else at.x - 1.0), -20.0)
	dir = dir.normalized()
	var kind := "hand"
	var col := Color("#ffd98a")
	var spot := at
	if att:
		col = att.trail_color
		if _cur[C.H.SIZE + a * C.F.SIZE + C.F.ULT_STAGE] >= 2:
			col = UltimateFx.Callout.COLORS.get(att.ultimate_id, col)
			kind = "heavy"
		var mv := sim.move_def(a)
		var hits: Array = mv.get("hits", [])
		if not hits.is_empty():
			var h: Dictionary = hits[0]
			for q: Dictionary in hits:
				if att._move_t >= int(q["from"]):
					h = q
			kind = str(h.get("kind", "hand"))
			# put the spark where the limb meets the body, not at the victim's feet
			var bx: Array = h["box"]
			var y := att.position.y + float(bx[1]) + float(bx[3]) * 0.5
			spot = Vector2(lerpf(f.position.x, att.position.x + (float(bx[0]) + float(bx[2]) * 0.8) * att.facing, 0.45),
				clampf(y, f.position.y - f.height * 0.95, f.position.y - 12.0))
		else:
			spot = f.position + Vector2(0, -f.height * 0.55)
	var finishing := att != null and _cur[C.H.SIZE + a * C.F.SIZE + C.F.ULT_STAGE] >= 2
	var crit := k > 0.72
	# A finisher also emits its own directional wave. Keep the contact
	# spark tight and let that wave carry the motion, with just one flash.
	if finishing:
		fx.impact(spot - dir * 14.0, dir, 0.18, "hand", col, false)
	else:
		fx.impact(spot, dir, k, kind, col, crit)
	f.on_hit(dir, k, col, f.position.y - spot.y)
	if att:
		att.belt.add_gust(dir * lerpf(700.0, 4200.0, k))
	var number_x := dir.x * 26.0
	if _cur[b + C.F.MARK] != 0:
		number_x = 69.0 if dir.x >= 0.0 else -69.0
	fx.damage_number(f.position + Vector2(number_x, -f.height - 8.0), dmg, clampf(dmg / 180.0 + k * 0.4, 0.0, 1.0), Color.WHITE.lerp(Color("#ff5a35"), clampf(float(_cur[b + C.F.DAMAGE]) / 1500.0, 0.0, 0.9)))
	if not finishing:
		cam.shake(lerpf(0.05, 0.62, pow(k, 0.8)), dir * k)
	if crit and not finishing:
		overlay.flash(Color(1.0, 0.97, 0.88), 0.24)
	arena_view.stir(k * 0.7)
	for o in fighters:
		if o != f and o != att and o.position.distance_to(spot) < 300.0:
			o.belt.add_gust((o.position - spot).normalized() * 3000.0 * k)
	_sfx(&"hit_crit" if crit else (&"hit_heavy" if k > 0.42 else (&"hit_medium" if k > 0.19 else &"hit_light")), spot.x)
	_rumble(i, 0.25 + 0.5 * k, k, 0.10 + 0.22 * k)
	_rumble(a, 0.2 * k, 0.45 * k, 0.08)
	if _audio:
		_audio.call(&"set_intensity", clampf(float(_cur[b + C.F.DAMAGE]) / 1500.0, 0.2, 1.0))
	_begin_advantage(a, i)


func _on_ko(e: Array, i: int, f: FighterView, at: Vector2) -> void:
	var side := int(e[4])
	var last := int(e[6]) <= 0
	var vr := cam.view_rect().grow(-10.0)
	var p := at.clamp(vr.position, vr.end)
	fx.ko_burst(p, side, f.player_color)
	if _prev[C.H.SIZE + i * C.F.SIZE + C.F.FLAGS] & C.FL_ABSOLUTE:
		fx.absolute_ko(p, 1.0 if side == 0 else -1.0)
	overlay.flash(f.player_color.lightened(0.55), 0.5 if last else 0.34)
	cam.shake(1.0 if last else 0.85, [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][clampi(side, 0, 3)])
	arena_view.stir(1.4)
	for o in fighters:
		if o != f:
			o.belt.add_gust((o.position - p).normalized() * 9000.0)
	_sfx(&"ko", p.x)
	if _audio and int(e[6]) == 1 and _sides_left() > 1:
		_audio.call(&"play_final_stock")
	_rumble(i, 1.0, 1.0, 0.45)
	if last:
		if _sides_left() <= 1:
			_cine = 3.3
			_cine_point = p.lerp(vr.get_center(), 0.35)
			cam.focus(_cine_point, 1.45)
			overlay.bars(true)


## Teams count once, everybody without a team counts alone.
func _sides_left() -> int:
	var sides := {}
	for j in fighters.size():
		if _cur[C.H.SIZE + j * C.F.SIZE + C.F.STOCKS] > 0:
			var team := int(_cur[C.H.SIZE + j * C.F.SIZE + C.F.TEAM])
			sides[team if team > 0 else -j - 1] = true
	return sides.size()


# ---------------------------------------------------------------- flow
## Freezes the match in place, offline only. App pauses the whole tree for its menu instead, both work.
func set_paused(on: bool) -> void:
	if online or on == paused:
		return
	paused = on
	if arena_view.environment:
		arena_view.environment.sound.stream_paused = on
	if on:
		Engine.time_scale = 1.0
	paused_changed.emit(paused)


## Leaves without a result, for solo, local and training matches.
func quit() -> void:
	_done = true
	Engine.time_scale = 1.0
	quit_requested.emit()


## The given slot gives up. The others win. Use slot = local slot for the leave button in an online match.
func forfeit(slot: int, reason: String = "forfeit") -> void:
	if _done or sim == null:
		return
	var winner := -1
	for i in fighters.size():
		if sim.are_opponents(slot, i) and (winner < 0 or _cur[C.H.SIZE + i * C.F.SIZE + C.F.STOCKS] > _cur[C.H.SIZE + winner * C.F.SIZE + C.F.STOCKS]):
			winner = i
	_finish(reason, winner)


## Ends the match without a winner, when the two games no longer agree.
func no_contest() -> void:
	if not _done and sim != null:
		_finish("no_contest", -1)


func _finish(reason: String, winner: int) -> void:
	_done = true
	Engine.time_scale = 1.0
	_result = _make_result(reason, winner)
	finished.emit(_result)


func _make_result(reason: String, winner: int) -> Dictionary:
	var list: Array = []
	var players: Array = cfg["players"]
	for i in players.size():
		var b := C.H.SIZE + i * C.F.SIZE
		var pl: Dictionary = players[i]
		list.append({"name": pl.get("name", "P%d" % (i + 1)), "char": pl["char"], "rarity": pl.get("rarity", "standard"), "kos": int(_cur[b + C.F.KOS]),
			"falls": int(_cur[b + C.F.FALLS]), "damage": roundi(_cur[b + C.F.DMG_DEALT] / 10.0), "hits": int(_cur[b + C.F.HITS]),
			"max_combo": int(_cur[b + C.F.MAX_COMBO]), "stocks": int(_cur[b + C.F.STOCKS]),
			"kind": pl.get("kind", "human"), "team": int(pl.get("team", 0)), "gear": gear[i].duplicate(true) if i < gear.size() else {},
			"final_damage": floori(_cur[b + C.F.DAMAGE] / 10.0), "damage_taken_raw": int(_cur[b + C.F.DMG_TAKEN]),
			"weapon": str(sim.loadouts[i].weapon.get("kind", "")) if cfg.get("weapons", true) else "",
			"damage_taken": roundi(_cur[b + C.F.DMG_TAKEN] / 10.0), "damage_avoided": roundi(_cur[b + C.F.DMG_AVOIDED] / 10.0),
			"signatures": _signatures[i], "ult_hits": _ult_hits[i], "custom": pl.get("custom", {}),
			"combos": int(_cur[b + C.F.COMBOS]), "ult_uses": int(_cur[b + C.F.ULT_USES]), "pickups": int(_cur[b + C.F.PICKUPS])})
		list[i].merge(sim.stats(i))
	var team := int(players[winner].get("team", 0)) if winner >= 0 and winner < players.size() else 0
	return {"mode": str(cfg.get("mode", "local")), "winner": winner, "winner_team": team, "local_slot": local_slot, "match_id": str(cfg.get("match_id", "")),
		"duration_ticks": int(_cur[C.H.TICK]), "reason": reason, "difficulty": str(cfg.get("difficulty", "normal")), "players": list}


# ---------------------------------------------------------------- data for the HUD
func player_info(i: int) -> Dictionary:
	var b := C.H.SIZE + i * C.F.SIZE
	var pl: Dictionary = cfg["players"][i]
	return {"name": pl.get("name", "P%d" % (i + 1)), "char": pl["char"], "rarity": pl.get("rarity", "standard"), "kind": pl.get("kind", "human"),
		"color": fighters[i].player_color, "damage": _cur[b + C.F.DAMAGE] / 10.0, "stocks": int(_cur[b + C.F.STOCKS]),
		"stamina": fighters[i].stamina, "charge": _cur[b + C.F.CHARGE] / 1000.0, "state": int(_cur[b + C.F.STATE]),
		"cooldowns": [int(_cur[b + C.F.CD_N]), int(_cur[b + C.F.CD_S]), int(_cur[b + C.F.CD_U]), int(_cur[b + C.F.CD_D])],
		"combo": int(_cur[b + C.F.COMBO_HITS]), "kos": int(_cur[b + C.F.KOS]), "falls": int(_cur[b + C.F.FALLS])}


func player_count() -> int:
	return fighters.size()


## Ticks left, or -1 when the match has no timer.
func time_left() -> int:
	return int(_cur[C.H.TIME_LEFT]) if int(cfg.get("time", 0)) > 0 or _cur[C.H.R0] == 1 else -1


func phase() -> int:
	return int(_cur[C.H.PHASE])


func net_status() -> Dictionary:
	return session.call(&"status") if session else {}


## Screen position above a fighter's head, for labels.
func screen_pos(i: int) -> Vector2:
	return cam.get_canvas_transform() * fighters[i].head_pos()


# ---------------------------------------------------------------- training
## Training-only switches. Refill applies to the human slot after an ultimate has finished.
func set_training(key: String, value: Variant) -> void:
	if str(cfg.get("mode", "")) != "training" or not training.has(key):
		return
	training[key] = value
	if key == "hitboxes":
		_boxes.visible = bool(value)
	if key == "dummy" and str(value) == "cpu":
		for i in range(1, fighters.size()):
			if not _brains.has(i):
				_make_brain(i)
	training_changed.emit()


## Applies every known key of a dictionary. App keeps the player's choices in this form.
func set_training_options(options: Dictionary) -> void:
	for key: String in options:
		if training.has(key) and training[key] != options[key]:
			set_training(key, options[key])


func reset_positions() -> void:
	if str(cfg.get("mode", "")) != "training" or sim.S[C.H.PHASE] != C.Ph.FIGHT:
		return
	var s := sim.save_state()
	var arena: Dictionary = sim.arena
	# Arrow slots follow the fixed fighter records only in bow matches.
	for k in range(C.H.SIZE + fighters.size() * C.F.SIZE, s.size()):
		s[k] = 0
	for i in fighters.size():
		var b := C.H.SIZE + i * C.F.SIZE
		for k: int in [C.F.VX, C.F.VY, C.F.KBX, C.F.KBY, C.F.HITLAG, C.F.HITSTUN, C.F.CHARGE, C.F.STATE_T, C.F.STATE_D, C.F.MOVE_T, C.F.COMBO_HITS, C.F.DAMAGE,
				C.F.CD_N, C.F.CD_S, C.F.CD_U, C.F.CD_D, C.F.BUF_BTN, C.F.BUF_T, C.F.FLAGS, C.F.RECOVERY_USED, C.F.AIRDODGE_USED,
				C.F.AIR_SHOTS, C.F.OFFSTAGE, C.F.AERIAL_HIT, C.F.EVADED,
				C.F.MARK, C.F.MARKS, C.F.ULT_T, C.F.ULT_AGE, C.F.ULT_STAGE, C.F.ULT_AUX, C.F.ULT_AUX2, C.F.RATE_ACCUM, C.F.DRAW_T, C.F.DRAW_X, C.F.DRAW_Y,
				C.F.INVULN, C.F.GRAB_T, C.F.GRAB_IMM, C.F.HIT_MASK, C.F.LAST_HIT_T, C.F.DROP_T, C.F.FASTFALL,
				C.F.ULT_X, C.F.ULT_Y, C.F.ULT_MASK, C.F.SLOW_T, C.F.GUARD_T, C.F.WIND_T, C.F.AIM, C.F.WEAPON_DROP_DUR, C.F.WEAPON_DROP_MAX]:
			s[b + k] = 0
		s[b + C.F.ULT_METER] = C.ULT_MAX if i == 0 and _refill_enabled() else 0
		s[b + C.F.LAST_HIT_BY] = -1
		s[b + C.F.ULT_TARGET] = -1
		var sp: Array = arena["spawns"][i]
		s[b + C.F.X] = int(sp[0]) * C.SUB
		s[b + C.F.Y] = int(sp[1]) * C.SUB
		s[b + C.F.FACING] = 1 if int(sp[0]) <= 0 else -1
		s[b + C.F.STATE] = C.St.IDLE
		s[b + C.F.MOVE] = -1
		s[b + C.F.GRAB_OTHER] = -1
		s[b + C.F.LEDGE_ID] = -1
		s[b + C.F.GROUNDED] = 1
		s[b + C.F.PLATFORM] = -1
		s[b + C.F.STAMINA] = int(sim.loadouts[i].stamina_max)
	sim.load_state(s)
	_cur = sim.S.duplicate()
	_prev = _cur
	_tick_fighters()
	_adv.clear()
	fx.clear()


func reset_percent() -> void:
	if str(cfg.get("mode", "")) != "training":
		return
	var s := sim.save_state()
	for i in fighters.size():
		s[C.H.SIZE + i * C.F.SIZE + C.F.DAMAGE] = 0
	sim.load_state(s)


## {move, startup, active, total, damage, kb_angle, advantage, on_block, state, tick}
func training_info() -> Dictionary:
	return _frame_info


func _dummy_input(i: int) -> int:
	var t := int(_cur[C.H.TICK])
	match str(training["dummy"]):
		"jump":
			return C.IN_JUMP if t % 70 < 6 else 0
		"block":
			return C.IN_BLOCK
		"cpu":
			return int((_brains[i] as RefCounted).call(&"think", sim)) if _brains.has(i) else 0
	return 0


func _note_move(i: int) -> void:
	if i != 0 or str(cfg.get("mode", "")) != "training":
		return
	var mv := sim.move_def(i)
	var hits: Array = mv.get("hits", [])
	var first := 0
	var last := 0
	var dmg := 0
	for h: Dictionary in hits:
		first = int(h["from"]) if first == 0 else mini(first, int(h["from"]))
		last = maxi(last, int(h["to"]))
		dmg = maxi(dmg, int(h["dmg"]))
	_frame_info = {"move": mv.get("name", ""), "id": mv.get("id", ""), "startup": first, "active": last - first + 1 if last > 0 else 0,
		"total": int(mv.get("total", 0)), "iasa": int(mv.get("iasa", 0)), "damage": dmg / 10.0, "advantage": null, "on_block": false}
	training_changed.emit()


func _begin_advantage(a: int, v: int) -> void:
	if a == 0 and str(cfg.get("mode", "")) == "training":
		_adv = {"a": a, "v": v, "ta": -1, "tv": -1}
		_frame_info["on_block"] = _cur[C.H.SIZE + v * C.F.SIZE + C.F.STATE] == C.St.BLOCKSTUN


func _refill_enabled() -> bool:
	return bool(cfg.get("ultimates", true)) and training["refill_ultimate"]


func _watch_training() -> void:
	if str(cfg.get("mode", "")) != "training":
		return
	if _refill_enabled() and _cur[C.H.PHASE] == C.Ph.FIGHT and _cur[C.H.SIZE + C.F.ULT_T] == 0:
		sim.S[C.H.SIZE + C.F.ULT_METER] = C.ULT_MAX
		_cur[C.H.SIZE + C.F.ULT_METER] = C.ULT_MAX
	if training["infinite_health"] and _cur[C.H.PHASE] == C.Ph.FIGHT:
		# damage returns to zero once a combo has ended, stocks never run out
		var s := PackedInt64Array()
		for i in fighters.size():
			var b := C.H.SIZE + i * C.F.SIZE
			var st := _cur[b + C.F.STATE]
			if (_cur[b + C.F.DAMAGE] > 0 and st in FREE_STATES) or _cur[b + C.F.STOCKS] < int(cfg.get("stocks", 3)):
				if s.is_empty():
					s = sim.save_state()
				if st in FREE_STATES:
					s[b + C.F.DAMAGE] = 0
				s[b + C.F.STOCKS] = int(cfg.get("stocks", 3))
		if not s.is_empty():
			sim.load_state(s)
	if _adv.is_empty():
		return
	var t := int(_cur[C.H.TICK])
	for k: String in ["a", "v"]:
		if int(_adv["t" + k]) < 0 and int(_cur[C.H.SIZE + int(_adv[k]) * C.F.SIZE + C.F.STATE]) in FREE_STATES:
			_adv["t" + k] = t
	if int(_adv["ta"]) >= 0 and int(_adv["tv"]) >= 0:
		_frame_info["advantage"] = int(_adv["tv"]) - int(_adv["ta"])
		_adv = {}
		training_changed.emit()


func _draw_boxes(ci: Node2D) -> void:
	for i in fighters.size():
		var d := sim.debug_boxes(i)
		for r: Array in d["hurt"]:
			var q := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
			ci.draw_rect(q, Color(0.25, 0.75, 1.0, 0.22))
			ci.draw_rect(q, Color(0.45, 0.85, 1.0, 0.9), false, 1.5)
		for r: Array in d["hit"]:
			var q := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
			ci.draw_rect(q, Color(1.0, 0.2, 0.15, 0.38))
			ci.draw_rect(q, Color(1.0, 0.4, 0.3, 1.0), false, 2.0)
