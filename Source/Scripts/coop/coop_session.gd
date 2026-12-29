extends "res://Networking/multi_session.gd"
## MultiSession owns transport, command history, recovery and all CPU minds.
## Story additionally needs a referee snapshot at each rollback boundary.
const Rules := preload("res://Scripts/coop/coop_rules.gd")
const Referee := preload("res://Scripts/story/story_session.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
## Stable order for the shared checksum. Only mutable referee fields go here,
## never scene objects, output events, immutable level data or AI instances.
const TRACKED := ["jumps", "showing", "bell_ticks", "in_ring", "outcome", "reason",
	"secret", "step", "phase", "fight_ticks", "counts", "_wait_release", "_base",
	"_step_tick", "_swings", "_tracks", "_lesson_move", "_exam_strike"]

signal updated()

var options := {}
var post_choices := {}
var post_page := 0
var picks := ["", ""]
var following := {} # only populated after matching final results
var verified := false
var story: Referee
var mission := {}
var part := {}
var run := {}
var revives := 0
var channel := 0
var required := 0
var _history := {}
var _passive := PackedInt32Array()
var _brain_phase := 0


func start(sim: RefCounted, cfg: Dictionary) -> void:
	super.start(sim, cfg)
	options = cfg.coop
	post_choices = options.get("choices", {})
	if _humans != PackedInt32Array([0, 1]) or _cpus.is_empty():
		failed = true
		return
	if options.mode == "story":
		_start_story(sim, cfg)
	elif options.mode == "endless":
		run = cfg.coop_run.duplicate(true)
	var app := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("App")
	if app != null and app.match_view != null and app.match_view.session == self:
		var hud: GDScript = load("res://Scripts/coop/coop_hud.gd")
		hud.attach.call_deferred(app.match_view, self)
		var net := app.get_node("/root/Net")
		net.coop_message.connect(receive_choice)


func receive_choice(sender: int, message: Dictionary) -> void:
	if not verified or sender != 1 - local_slot or message.get("mid") != match_id:
		return
	if options.mode == "endless" and message.get("op") == "pick" and message.get("id") is String:
		if load("res://Scripts/coop/coop_endless.gd").pick(self, sender, message.id, message.get("rolls", 0)):
			updated.emit()
	elif sender == 0 and options.mode == "story" and message.get("op") == "scene":
		var index: Variant = message.get("page")
		if not (index is int or index is float) or index < -1 or index > 256 or index != int(index):
			return
		if not message.get("choices") is Dictionary or post_page == -1 or index == post_page:
			return
		post_choices = Rules.Progress.choices(message.choices)
		post_page = int(index)
		updated.emit()


func _start_story(sim: RefCounted, cfg: Dictionary) -> void:
	mission = Rules.mission(options)
	var state: Dictionary = cfg.coop_state
	part = Setup.part(mission, state.get("round", 0))
	story = Referee.new()
	Setup.referee(story, part, cfg)
	story.start(sim, cfg)
	for i in _cpus:
		if cfg.players[i].get("passive", false):
			_passive.append(i)
	if state.has("carry"):
		for i in 2:
			story.put(i, C.F.STOCKS, state.carry[i][0])
			story.put(i, C.F.DAMAGE, state.carry[i][1])
	if options.revive and not story.protect and story.kind not in ["sudden", "tournament", "assist", "championship"]:
		required = Rules.REVIVE_TICKS[options.difficulty]
		revives = 2 if options.difficulty == "easy" else 1


func _snapshot(t: int) -> void:
	var row := [channel, revives]
	for key: String in TRACKED:
		var v: Variant = story.get(key)
		if v is Dictionary or v is Array:
			v = v.duplicate(true)
		elif v is PackedInt32Array or v is PackedInt64Array or v is PackedByteArray:
			v = v.duplicate()
		row.append(v)
	_history[t] = row
	_history.erase(t - RING)


func _rewind_events(from: int) -> void:
	super._rewind_events(from)
	if story == null:
		return
	# A host recovery may have advanced beyond our local timeline. Never
	# invent objective progress or pay a result from an unknown checkpoint.
	if not _history.has(from):
		if from != tick:
			failed = true
		return
	var row: Array = _history[from]
	channel = row[0]
	revives = row[1]
	for i in TRACKED.size():
		story.set(TRACKED[i], row[i + 2])


func _simulate(t: int) -> void:
	if story == null:
		super._simulate(t)
		return
	_snapshot(t)
	# Same command stream as MultiSession. A replay always reuses the host's
	# stored CPU commands, even for an instructor demonstrating a technique.
	if is_host:
		for p in _cpus:
			if _last[p] < t:
				var bits := 0
				if not _passive.has(p):
					if p == story.enemies[0] and _brain_phase != story.phase and not cpu_input.is_valid():
						var level: String = _levels[p]
						for i in story.phase:
							level = Setup.level(level, int(story.phases[i].get("skill", 0)))
						_add_brain(p, level)
						_brain_phase = story.phase
					bits = cpu_input.call(p, _sim) if cpu_input.is_valid() else _brains[p].think(_sim)
				_store(p, t, bits)
	if t % CHECK_EVERY == 0:
		_checks[t] = (int(_sim.checksum()) ^ hash(_history[t])) & 0xffffffff
		if _checks.size() > 24:
			_checks.erase(_checks.keys()[0])
	_states[t % _states.size()] = _sim.save_state()
	var commands := PackedInt32Array()
	for p in players:
		var bits := _predict(p, t)
		commands.append(bits)
		_used[p][t % RING] = bits
	story.advance(commands)
	story.poll_events()
	if required > 0 and revives > 0 and _sim.S[C.H.PHASE] == C.Ph.FIGHT:
		_revive(commands)


func down() -> int:
	if story == null or required == 0 or revives <= 0:
		return -1
	for seat in 2:
		if story.value(seat, C.F.STOCKS) <= 0:
			return seat
	return -1


func _revive(commands: PackedInt32Array) -> void:
	var fallen := down()
	if fallen < 0:
		channel = 0
		return
	var helper := 1 - fallen
	# A KO can be far beyond the blast bounds. Channel on any safe floor.
	# Guarding through a hit causes blockstun, which interrupts the rescue.
	var held := (commands[helper] & (C.IN_DOWN | C.IN_BLOCK)) == (C.IN_DOWN | C.IN_BLOCK)
	var stable := story.value(helper, C.F.GROUNDED) != 0 and story.value(helper, C.F.STATE) in [C.St.CROUCH, C.St.BLOCK, C.St.IDLE]
	if not held or not stable or story.value(helper, C.F.HITLAG) > 0 or story.value(helper, C.F.STOCKS) <= 0:
		channel = 0
		return
	channel += 1
	if channel >= required:
		# The normal KO state machine now runs its own respawn and protection.
		story.put(fallen, C.F.STOCKS, 1)
		revives -= 1
		channel = 0
