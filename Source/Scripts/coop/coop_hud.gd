extends CanvasLayer
## Attached to the lifetime of exactly one online MatchView.
const T := preload("res://UI/theme/ui_theme.gd")
const Markers := preload("res://Scripts/story/story_markers.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
var session: RefCounted
var heading: Label
var line: Label
var panel: PanelContainer
var asked := false
var alone := false
var clock := 0.0
var hint := ""
var cue := ""
var until_tick := 0
var last_step := -1
var last_phase := 0


static func attach(view: Node, active: RefCounted) -> void:
	if not is_instance_valid(view) or not view.is_inside_tree() or view.session != active:
		return
	var h: Node = load("res://Scripts/coop/coop_hud.gd").new()
	h.session = active
	if active.options.mode == "endless":
		preload("res://Scripts/endless/endless_fx.gd").attach(view)
	view.add_child(h)


func _ready() -> void:
	layer = 11
	var v := T.vbox(2)
	panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", T.flat(Color(T.INK, 0.84), 20, 10))
	panel.add_child(v)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	panel.position = Vector2(40, 99)
	heading = T.label("", &"small", T.GOLD)
	heading.add_theme_font_size_override("font_size", 23)
	line = T.paragraph("", 600, &"small", T.PAPER)
	line.add_theme_font_size_override("font_size", 25)
	v.add_child(heading)
	v.add_child(line)
	match session.options.mode:
		"story":
			var m := Markers.new()
			m.session = session.story
			get_parent().add_child.call_deferred(m)
			Markers.dress_arena(get_parent(), session.mission.chapter, get_parent().cfg.coop_state.get("round", 0))
			heading.text = str(session.mission.title).to_upper()
			hint = str(session.part.get("objective", ""))
		"trials":
			heading.text = "TWO AGAINST THE MASTER"
			hint = "Take all three stocks before the bell."
		"endless":
			var api: GDScript = load("res://Scripts/endless/endless_run.gd")
			var wave: Dictionary = api.wave(session.run)
			heading.text = "WAVE %d    %s" % [wave.number, str(wave.title).to_upper()]
			hint = "%s    •    %d opponents" % [wave.tier, wave.foes.size()] if wave.foes.size() > 1 else "%s    •    One opponent" % wave.tier
			for id: String in wave.rules:
				hint += "\n" + str(api.rule(id).text)
	Net.coop_partner_lost.connect(_lost)


func _lost(_slot: int, why: String) -> void:
	if asked or Net.state != Net.S.IN_MATCH:
		return
	asked = true
	App.close_pause()
	if why not in ["protocol", "desync"] and await App.confirm("Partner disconnected",
			"Finish this fight with a CPU partner for practice? Online rewards require both players.", "Continue with CPU", "Leave"):
		if Net.continue_coop_alone():
			alone = true
			heading.text = "CPU PARTNER    /    PRACTICE"
			return
	App.quit_match()


func _process(delta: float) -> void:
	clock -= delta
	if clock > 0:
		return
	clock = 0.1
	var status: Dictionary = session.status()
	if status.peer == "interrupted":
		panel.show()
		line.text = "Connection interrupted. Waiting for your partner…"
		return
	if status.peer in ["lost", "left", "forfeit"] and not asked:
		_lost(1 - session.local_slot, status.peer)
		return
	var ref: RefCounted = session.story
	line.text = hint
	panel.visible = alone or ref != null or session.tick < 450
	if ref == null:
		return
	var target: Vector2 = ref.marker()
	get_parent().objective_points = PackedVector2Array([target]) if target.is_finite() else PackedVector2Array()
	if ref.step != last_step:
		last_step = ref.step
		var say: Array = session.part.get("say", []) if last_step == 0 else []
		if last_step < ref.steps.size() and not ref.steps[last_step].get("say", []).is_empty():
			say = ref.steps[last_step].say
		_speak(say)
	if ref.phase != last_phase:
		last_phase = ref.phase
		if last_phase > 0:
			var speaker: String = get_parent().cfg.players[ref.enemies[0]].name
			_speak([speaker, str(ref.phases[last_phase - 1].get("say", ""))])
	if ref.step < ref.steps.size():
		line.text = "%s    %d / %d" % [ref.steps[ref.step].text, ref.amount(), ref.goal()]
		var action := str(ref.steps[ref.step]["do"])
		if ref.showing:
			line.text = "Watch your instructor"
		elif Setup.DRILL_ACTIONS.has(action):
			line.text += "    " + Setup.drill_hint(action, Controls, ref, session.local_slot)
	var bonus := str(session.mission.get("bonus_rule", ""))
	if bonus in ["duck", "punch", "kick"]:
		var carried: Dictionary = get_parent().cfg.coop_state.get("totals", {})
		var total := int(carried.get(bonus, 0)) + int(ref.counts[bonus])
		line.text += "\nBonus: %s  (%d / %d)" % [session.mission.bonus, total, session.mission.get("bonus_goal", 1)]
	if ref.jump_limit >= 0:
		line.text += "    Jumps %d / %d" % [ref.jumps, ref.jump_limit]
	if until_tick > session.tick and not cue.is_empty():
		line.text += "\n" + cue
	if session.down() >= 0:
		var instruction := "Partner can revive you" if session.down() == session.local_slot else "Hold Down + Block on solid ground"
		line.text += "\n%s   •   %d%%" % [instruction, roundi(100.0 * session.channel / session.required)]


func _speak(pair: Array) -> void:
	if pair.size() == 2 and not str(pair[1]).is_empty():
		cue = "%s    %s" % pair
		until_tick = session.tick + 300
