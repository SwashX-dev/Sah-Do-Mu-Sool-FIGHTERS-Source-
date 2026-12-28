extends Control
@warning_ignore_start("integer_division")
## Campaign battle screen: a real MatchView with its own local config, mission objective, bonus and stars.
## It never goes through App.start_match, so no ordinary match reward, XP or history is recorded.
## App calls enter(args) and leave(). args = {mission, difficulty, hero, rarity (optional)}.

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const Build := preload("res://Scripts/story/story_build.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const MATCH := preload("res://Scripts/match/match_view.tscn")

const LEVELS: Array[String] = ["easy", "normal", "hard", "expert", "nightmare"]
## Kinds decided by the objective. Their opponents never run out of stocks.
const OBJECTIVE_KINDS: Array[String] = ["survive", "hits", "damage", "combo", "recovery", "protect"]
const TIMED_KINDS: Array[String] = ["survive", "protect"]
const ARMED_KINDS: Array[String] = ["duel", "team", "ffa", "weapon", "gauntlet"]
const OBJECTIVE_SECONDS := 180
const MATCH_SECONDS := 300
const GAUNTLET_HEAL := 300 ## tenths of a percent recovered between gauntlet rounds

enum Mode { IDLE, STARTING, PLAYING, PAUSED, RESULT }


## Local session that also watches the objective. It ends the match through the sim, so the normal finish plays.
class StorySession:
	extends RefCounted

	var sim: Sim
	var kind := "duel"
	var goal := 1
	var outcome := 0 ## 1 won, -1 lost, 0 left to the match itself
	var allies: Array[int] = []
	var enemies: Array[int] = []
	var full_stocks := 3
	var hero_stocks := 0 ## carried between gauntlet rounds, 0 = full
	var hero_damage := 0
	var enemy_stocks := 0
	var fight_ticks := 0
	var recoveries := 0
	var ultimates := 0
	var pickups := 0
	var blocks := 0
	var _events: Array = []
	var _wait_release := true
	var _off_ticks := 0
	var _left := 0
	var _right := 0

	func start(p_sim: RefCounted, _cfg: Dictionary) -> void:
		sim = p_sim as Sim
		if hero_stocks > 0:
			put(0, C.F.STOCKS, hero_stocks)
			put(0, C.F.DAMAGE, hero_damage)
		if enemy_stocks > 0:
			for i in enemies:
				put(i, C.F.STOCKS, enemy_stocks)
		var first := true
		for solid: Array in sim.arena.get("solids", []):
			# [x, y, width, height] in world pixels
			var a := int(solid[0]) * C.SUB
			var z := (int(solid[0]) + int(solid[2])) * C.SUB
			_left = a if first else mini(_left, a)
			_right = z if first else maxi(_right, z)
			first = false

	## The button that started or resumed the match must not also attack.
	func hold_input() -> void:
		_wait_release = true

	func advance(local_inputs: PackedInt32Array) -> int:
		if sim == null:
			return 0
		var inputs := local_inputs.duplicate()
		if _wait_release and not inputs.is_empty():
			if inputs[0] == 0:
				_wait_release = false
			inputs[0] = 0
		sim.step(inputs)
		if sim.S[C.H.PHASE] == C.Ph.FIGHT and outcome == 0:
			fight_ticks += 1
			_watch()
		_events.append_array(sim.events)
		return 1

	func poll_events() -> Array:
		var out := _events
		_events = []
		return out

	func status() -> Dictionary:
		return {"ping": 0, "rollback": 0, "stalled": false, "quality": 4, "desync": false}

	func finish() -> void:
		sim = null
		_events = []

	func value(slot: int, field: int) -> int:
		return int(sim.S[C.H.SIZE + slot * C.F.SIZE + field]) if sim != null else 0

	func put(slot: int, field: int, number: int) -> void:
		sim.S[C.H.SIZE + slot * C.F.SIZE + field] = number

	func amount() -> int:
		match kind:
			"hits": return value(0, C.F.HITS)
			"damage": return value(0, C.F.DMG_DEALT) / 10
			"combo": return value(0, C.F.MAX_COMBO)
			"recovery": return recoveries
			"survive", "protect": return fight_ticks / C.TICK_RATE
		return 0

	func _watch() -> void:
		for e: Array in sim.events:
			match int(e[0]):
				C.Ev.ULTIMATE:
					ultimates += int(int(e[1]) == 0)
				C.Ev.PICKUP:
					pickups += int(int(e[1]) == 0)
				C.Ev.BLOCKED:
					blocks += int(int(e[1]) == 0)
				C.Ev.KO:
					if int(e[1]) == 0:
						_off_ticks = 0
		if OBJECTIVE_KINDS.has(kind):
			for i in enemies:
				if value(i, C.F.STOCKS) < full_stocks:
					put(i, C.F.STOCKS, full_stocks)
		_watch_recovery()
		# Out of stocks loses at once. In a team battle the teammate may still win it.
		if value(0, C.F.STOCKS) <= 0 and kind != "team":
			_decide(false)
			return
		if kind == "protect":
			for i in allies:
				if value(i, C.F.STOCKS) <= 0:
					_decide(false)
					return
		if TIMED_KINDS.has(kind):
			# One tick before the clock runs out, so the sim never ranks the sides itself.
			if sim.S[C.H.TIME_LEFT] <= 1:
				_decide(true)
		elif OBJECTIVE_KINDS.has(kind) and amount() >= goal:
			_decide(true)

	func _watch_recovery() -> void:
		var state := value(0, C.F.STATE)
		if state == C.St.KO or state == C.St.RESPAWN:
			_off_ticks = 0
			return
		var x := value(0, C.F.X)
		var grounded := value(0, C.F.GROUNDED) == 1
		if not grounded and state != C.St.LEDGE and state != C.St.LEDGE_CLIMB and (x < _left or x > _right):
			_off_ticks += 1
		elif grounded:
			if _off_ticks >= 8 and x >= _left and x <= _right:
				recoveries += 1
			_off_ticks = 0

	func _decide(won: bool) -> void:
		outcome = 1 if won else -1
		if sim.S[C.H.PHASE] != C.Ph.FIGHT:
			return
		var winner := 0
		if not won:
			winner = enemies[0] if not enemies.is_empty() else -1
			for i in enemies:
				if value(i, C.F.STOCKS) > value(winner, C.F.STOCKS):
					winner = i
		sim.call(&"_end_match", winner, 0)


class StarRow:
	extends Control
	var filled := 0

	func _init() -> void:
		custom_minimum_size = Vector2(300, 92)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		for k in 3:
			var center := Vector2(size.x * 0.5 + (k - 1) * 100.0, 48.0)
			var points := PackedVector2Array()
			for p in 10:
				points.append(center + Vector2.from_angle(-PI / 2.0 + p * PI / 5.0) * (42.0 if p % 2 == 0 else 18.0))
			draw_colored_polygon(points, T.GOLD if k < filled else T.INK_4)
			points.append(points[0])
			draw_polyline(points, T.GOLD if k < filled else T.LINE, 2.0, true)


var bg: StringName = &"none"
var mission: Dictionary = {}
var difficulty := "normal"
var hero := "kyle"
var rarity := "standard"
var view: Node2D
var session: StorySession

var _mode := Mode.IDLE
var _kind := "duel"
var _goal := 1
var _opponents: Array[Dictionary] = []
var _ally: Dictionary = {}
var _round := 0
var _rounds := 1
var _carry: Dictionary = {}
var _carry_stocks := 0
var _carry_damage := 0
var _bonus: Dictionary = {}
var _stars := 0
var _unsaved := false
var _resumed_at := 0
var _tick_ui := 0.0

var _viewport: SubViewport
var _play_focus: Control
var _hud_box: Control
var _title: Label
var _objective: Label
var _count: Label
var _bonus_label: Label
var _overlay: Control
var _head: Label
var _star_row: StarRow
var _summary: Label
var _note: Label
var _primary: Button
var _retry: Button
var _save_retry: Button
var _leave: Button


func _ready() -> void:
	T.full(self)
	_play_focus = Control.new()
	_play_focus.name = "PlayFocus"
	_play_focus.focus_mode = Control.FOCUS_ALL
	_play_focus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(T.full(_play_focus))
	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play_focus.add_child(T.full(box))
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1920, 1080)
	_viewport.world_2d = World2D.new()
	_viewport.disable_3d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	box.add_child(_viewport)
	_build_hud()
	_build_overlay()
	Controls.pause_pressed.connect(_on_pause_pressed)
	Controls.device_lost.connect(_on_device_lost)


func _build_hud() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(28, 24)
	panel.custom_minimum_size.x = 520
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK_2, 0.84), 20, 14))
	add_child(panel)
	_hud_box = panel
	var rows := T.vbox(4)
	panel.add_child(rows)
	_title = T.label("", &"small", T.PAPER_MUTE)
	rows.add_child(_title)
	_objective = T.paragraph("", 480, &"small", T.PAPER)
	rows.add_child(_objective)
	_count = T.label("", &"h3", T.GOLD)
	rows.add_child(_count)
	_bonus_label = T.paragraph("", 480, &"small")
	rows.add_child(_bonus_label)


func _build_overlay() -> void:
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(T.INK, 0.72)
	add_child(T.full(_overlay))
	var center := CenterContainer.new()
	_overlay.add_child(T.full(center))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", T.panel_box())
	center.add_child(panel)
	var rows := T.vbox(16)
	rows.custom_minimum_size.x = 720
	panel.add_child(rows)
	_head = T.label("", &"h1")
	_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_head)
	_star_row = StarRow.new()
	rows.add_child(_star_row)
	_summary = T.paragraph("", 720, &"body")
	rows.add_child(_summary)
	_note = T.paragraph("", 720, &"small", T.GOLD)
	rows.add_child(_note)
	_primary = Btn.make("Resume", &"primary", _primary_action)
	rows.add_child(_primary)
	_save_retry = Btn.make("Retry save", &"secondary", _save_result)
	rows.add_child(_save_retry)
	_retry = Btn.make("Retry mission", &"secondary", _restart)
	rows.add_child(_retry)
	_leave = Btn.make("Leave mission", &"secondary", _exit_to_story)
	rows.add_child(_leave)
	_overlay.visible = false


# ---------------------------------------------------------------- App lifecycle
func enter(args: Dictionary) -> void:
	var raw: Variant = args.get("mission", {})
	mission = (raw as Dictionary).duplicate(true) if raw is Dictionary else {}
	var level := str(args.get("difficulty", "normal")).to_lower()
	difficulty = level if LEVELS.has(level) else "normal"
	hero = str(Build.Custom.active().get("base", args.get("hero", "kaden")))
	if Content.character(hero).is_empty():
		hero = "kyle" if not Content.character("kyle").is_empty() else str(Content.character_ids()[0])
	rarity = str(args.get("rarity", "standard"))
	if Content.rarity(rarity).is_empty():
		rarity = "standard"
	_kind = str(mission.get("kind", "duel"))
	if not OBJECTIVE_KINDS.has(_kind) and not ARMED_KINDS.has(_kind):
		push_warning("Unknown story mission kind '%s', played as a duel" % _kind)
		_kind = "duel"
	_goal = maxi(1, int(mission.get("goal", 1)))
	_bonus = _read_bonus(str(mission.get("bonus", "")))
	_cast()
	Controls.use_single_player_devices()
	_restart()


func leave() -> void:
	_mode = Mode.IDLE
	Controls.release_all()
	_destroy_view()


## Same as leave(), for callers that use the other name.
func exit() -> void:
	leave()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func first_focus() -> Control:
	return _primary if _overlay.visible else _play_focus


func handle_back() -> bool:
	match _mode:
		Mode.PLAYING, Mode.STARTING:
			_pause()
		Mode.PAUSED:
			_resume()
		_:
			_exit_to_story()
	return true


# ---------------------------------------------------------------- cast and config
func _cast() -> void:
	var used: Array[String] = [hero]
	_opponents.clear()
	var wanted: Variant = mission.get("opponents", [])
	var list: Array = wanted if wanted is Array else []
	if list.is_empty():
		list = ["opponent"]
	# Real roster picks first, so a stand-in never doubles somebody who is in this mission.
	for id: Variant in list:
		if not Content.character(str(id)).is_empty():
			used.append(str(id))
	var room := C.MAX_FIGHTERS - (2 if _kind in ["team", "protect"] else 1)
	for id: Variant in (list if _kind == "gauntlet" else list.slice(0, room)):
		_opponents.append(_fighter(str(id), used))
	_ally = {}
	if _kind in ["team", "protect"]:
		_ally = _fighter(str(mission.get("ally", "")), used)
	_rounds = 1
	if _kind == "gauntlet":
		_rounds = _goal if _goal > 1 else _opponents.size()


## A character that is not in the game yet keeps its name and borrows an unused fighter.
func _fighter(id: String, used: Array[String]) -> Dictionary:
	var instructor := Build.instructor(id)
	if not instructor.is_empty():
		used.append(instructor.base)
		return {"char": instructor.base, "name": instructor.name, "instructor": instructor}
	var data: Dictionary = Content.character(id)
	if not data.is_empty():
		return {"char": id, "name": str(data.get("name", id.capitalize()))}
	var ids := Content.character_ids()
	var start := absi(id.hash()) % ids.size()
	var pick := str(ids[start])
	for k in ids.size():
		var other := str(ids[(start + k) % ids.size()])
		if not used.has(other):
			pick = other
			break
	used.append(pick)
	var shown := id.capitalize() if id != "" and id != "opponent" else str(Content.character(pick).get("name", pick.capitalize()))
	return {"char": pick, "name": shown}


func _config() -> Dictionary:
	var sided := _kind != "ffa"
	var players: Array = [{"char": hero, "rarity": rarity, "name": "You", "kind": "human", "local_slot": 0,
		"team": 1 if sided else 0, "gear": Save.gear_for(hero)}]
	Build.prepare(players[0], Build.Custom.active())
	if not _ally.is_empty():
		players.append(_cpu(_ally, 1, "normal" if difficulty == "easy" else difficulty))
	var foes: Array[Dictionary] = _opponents
	if _kind == "gauntlet":
		foes = [_opponents[_round % _opponents.size()]]
	for foe in foes:
		players.append(_cpu(foe, 2 if sided else 0, difficulty))
	var stocks := 3 if OBJECTIVE_KINDS.has(_kind) or _kind == "gauntlet" else 2
	if _kind == "duel" and _goal > 1:
		stocks = mini(_goal, 5)
	var seconds := MATCH_SECONDS
	if TIMED_KINDS.has(_kind):
		seconds = _goal
	elif OBJECTIVE_KINDS.has(_kind):
		seconds = OBJECTIVE_SECONDS
	var arena := str(mission.get("arena", "dojo"))
	if Content.arena(arena).is_empty():
		arena = "dojo"
	return {"mode": "solo", "story": true, "campaign": true, "arena": arena, "seed": randi() & 0x7fffffff, "stocks": stocks, "time": seconds,
		"balanced": false, "bonuses": true, "weapons": bool(mission.get("weapons", ARMED_KINDS.has(_kind))),
		"weapon_interval": 8 if _kind == "weapon" else 20, "ultimates": bool(mission.get("ultimates", true)),
		"friendly_fire": false, "difficulty": difficulty, "local_slot": 0, "players": players}


func _cpu(who: Dictionary, team: int, level: String) -> Dictionary:
	var cpu := {"char": who["char"], "rarity": "standard", "name": who["name"], "kind": "cpu", "difficulty": level, "team": team, "gear": {}}
	Build.prepare(cpu, who.get("instructor", {}))
	return cpu


# ---------------------------------------------------------------- match flow
func _restart() -> void:
	_round = 0
	_carry = {"hits": 0, "dealt": 0, "taken": 0, "falls": 0, "combo": 0, "ticks": 0, "ultimates": 0, "pickups": 0, "blocks": 0}
	_carry_stocks = 0
	_carry_damage = 0
	_stars = 0
	_unsaved = false
	_start_round()


func _start_round() -> void:
	_destroy_view()
	var cfg := _config()
	session = StorySession.new()
	session.kind = _kind
	session.goal = _goal
	session.full_stocks = int(cfg["stocks"])
	session.hero_stocks = _carry_stocks
	session.hero_damage = _carry_damage
	session.enemy_stocks = 1 if _kind == "gauntlet" else 0
	for i in range(1, (cfg["players"] as Array).size()):
		if i == 1 and not _ally.is_empty():
			session.allies.append(i)
		else:
			session.enemies.append(i)
	view = MATCH.instantiate() as Node2D
	view.call(&"setup", cfg, session)
	view.connect(&"finished", _on_finished.bind(view), CONNECT_DEFERRED)
	_viewport.add_child(view)
	view.call(&"set_paused", true)
	_overlay.visible = false
	_hud_box.visible = true
	_mode = Mode.STARTING
	_play_focus.grab_focus()
	_refresh_hud()


func _destroy_view() -> void:
	if is_instance_valid(view):
		view.set_physics_process(false)
		view.set_process(false)
		if view.get_parent() != null:
			view.get_parent().remove_child(view)
		view.queue_free()
	view = null
	session = null
	Engine.time_scale = 1.0


func _begin() -> void:
	_mode = Mode.PLAYING
	_resumed_at = Time.get_ticks_msec()
	_overlay.visible = false
	Controls.release_all()
	session.hold_input()
	view.call(&"set_paused", false)
	_play_focus.grab_focus()


func _pause(note: String = "") -> void:
	if _mode != Mode.PLAYING and _mode != Mode.STARTING:
		return
	_mode = Mode.PAUSED
	if is_instance_valid(view):
		view.call(&"set_paused", true)
	Controls.release_all()
	_head.text = "PAUSED"
	_star_row.visible = false
	_summary.text = "%s\n%s" % [str(mission.get("title", "Story mission")), str(mission.get("objective", ""))]
	_note.text = note
	_note.visible = note != ""
	_primary.text = "Resume"
	_save_retry.visible = false
	_leave.visible = true
	_overlay.visible = true
	_primary.grab_focus()


func _resume() -> void:
	if _mode == Mode.PAUSED and is_instance_valid(view):
		_begin()


func _on_finished(_result: Dictionary, from: Node) -> void:
	if from != view or session == null or session.sim == null or _mode == Mode.RESULT:
		return
	var won := session.outcome == 1
	if session.outcome == 0 and not OBJECTIVE_KINDS.has(_kind):
		won = session.sim.is_winner(0)
	var totals := _totals()
	if won and _round + 1 < _rounds:
		_carry = totals
		_carry_stocks = maxi(1, session.value(0, C.F.STOCKS))
		_carry_damage = maxi(0, session.value(0, C.F.DAMAGE) - GAUNTLET_HEAL)
		_round += 1
		_start_round()
		return
	_show_result(won, totals)


func _totals() -> Dictionary:
	var t := _carry.duplicate()
	if session == null or session.sim == null:
		return t
	t["hits"] += session.value(0, C.F.HITS)
	t["dealt"] += session.value(0, C.F.DMG_DEALT)
	t["taken"] += session.value(0, C.F.DMG_TAKEN)
	t["falls"] += session.value(0, C.F.FALLS)
	t["combo"] = maxi(int(t["combo"]), session.value(0, C.F.MAX_COMBO))
	t["ticks"] += session.fight_ticks
	t["ultimates"] += session.ultimates
	t["pickups"] += session.pickups
	t["blocks"] += session.blocks
	return t


# ---------------------------------------------------------------- result
func _show_result(won: bool, totals: Dictionary) -> void:
	_mode = Mode.RESULT
	Controls.release_all()
	var bonus_met := _bonus_met(totals)
	var clean := int(totals["falls"]) == 0
	_stars = 1 + int(clean) + int(bonus_met) if won else 0
	_head.text = "MISSION COMPLETE" if won else "MISSION FAILED"
	_star_row.filled = _stars
	_star_row.visible = true
	_star_row.queue_redraw()
	var lines := PackedStringArray([str(mission.get("title", ""))])
	if won:
		lines.append("Objective: done")
		lines.append("No stocks lost: %s" % ("done" if clean else "missed"))
		lines.append("%s: %s" % [str(_bonus["text"]), "done" if bonus_met else "missed"])
	else:
		lines.append(str(mission.get("objective", "")))
	lines.append("Hits %d   Best combo %d   Dealt %d%%   Taken %d%%   Time %s" % [totals["hits"], totals["combo"],
		roundi(totals["dealt"] / 10.0), roundi(totals["taken"] / 10.0), _clock(int(totals["ticks"]) / C.TICK_RATE)])
	_summary.text = "\n".join(lines)
	_note.visible = false
	_save_retry.visible = false
	_primary.text = "Continue" if won else "Try again"
	_retry.visible = won
	_leave.visible = not won
	_overlay.visible = true
	_hud_box.visible = false
	if won:
		_save_result()
	_primary.grab_focus()


func _save_result() -> void:
	_unsaved = not Progress.complete(mission, _stars)
	_note.text = "Progress was not saved. Retry the save before you leave." if _unsaved else "Progress saved."
	_note.visible = true
	_save_retry.visible = _unsaved
	if not _unsaved:
		_primary.grab_focus()


func _primary_action() -> void:
	if _mode == Mode.PAUSED:
		_resume()
	elif _mode == Mode.RESULT and _stars > 0:
		_exit_to_story()
	elif _mode == Mode.RESULT:
		_restart()


func _exit_to_story() -> void:
	if _unsaved and not await App.confirm("Progress is not saved", "This victory will be lost if you leave now. Leave anyway?", "Leave", "Stay"):
		return
	App.goto(&"story", {"id": str(mission.get("id", ""))})


# ---------------------------------------------------------------- bonus
## Bonuses are written as text, so the rule is read from the sentence.
func _read_bonus(text: String) -> Dictionary:
	var low := text.to_lower()
	var number := 0
	var found := RegEx.create_from_string("\\d+").search(low)
	if found != null:
		number = int(found.get_string())
	var rule := "falls"
	if number > 0 and low.contains("combo"):
		rule = "combo"
	elif number > 0 and low.contains("second"):
		rule = "time"
	elif number > 0 and low.contains("damage"):
		rule = "dealt" if low.contains("deal") else "taken"
	elif number > 0 and low.contains("hit"):
		rule = "hits"
	elif low.contains("ultimate"):
		rule = "no_ultimate" if low.contains("without") or low.contains("no ") else "ultimate"
	elif low.contains("weapon"):
		rule = "no_weapon" if low.contains("without") or low.contains("no ") else "weapon"
	elif low.contains("block"):
		rule = "no_block" if low.contains("without") or low.contains("no ") else "block"
	elif text != "" and not (low.contains("stock") or low.contains("fall") or low.contains("knocked") or low.contains("ko")):
		push_warning("Story bonus not understood, using 'no stocks lost': " + text)
		text = "Finish without losing a stock"
	return {"rule": rule, "number": number, "text": text if text != "" else "Finish without losing a stock"}


func _bonus_met(t: Dictionary) -> bool:
	var n := int(_bonus["number"])
	match str(_bonus["rule"]):
		"taken": return int(t["taken"]) < n * 10 and int(t["falls"]) == 0
		"dealt": return int(t["dealt"]) >= n * 10
		"combo": return int(t["combo"]) >= n
		"hits": return int(t["hits"]) >= n
		"time": return int(t["ticks"]) <= n * C.TICK_RATE
		"ultimate": return int(t["ultimates"]) > 0
		"no_ultimate": return int(t["ultimates"]) == 0
		"weapon": return int(t["pickups"]) > 0
		"no_weapon": return int(t["pickups"]) == 0
		"block": return int(t["blocks"]) > 0
		"no_block": return int(t["blocks"]) == 0
	return int(t["falls"]) == 0


# ---------------------------------------------------------------- HUD and input
func _process(delta: float) -> void:
	if _mode == Mode.STARTING and not App.is_blocked():
		_begin()
	elif _mode == Mode.PLAYING and App.is_blocked():
		_pause()
	_tick_ui += delta
	if _tick_ui >= 0.1:
		_tick_ui = 0.0
		if _mode == Mode.PLAYING:
			_refresh_hud()


func _refresh_hud() -> void:
	if session == null or session.sim == null:
		return
	_title.text = "%s  •  %s" % [str(mission.get("title", "Story mission")), difficulty.capitalize()]
	_objective.text = str(mission.get("objective", ""))
	_count.text = _progress_text()
	var totals := _totals()
	var extra := "  (%d%%)" % roundi(totals["taken"] / 10.0) if _bonus["rule"] == "taken" else ""
	_bonus_label.text = "Bonus: %s%s" % [_bonus["text"], extra]
	_bonus_label.add_theme_color_override(&"font_color", T.GOLD if _bonus_met(totals) else T.PAPER_MUTE)


func _progress_text() -> String:
	var done := mini(session.amount(), _goal)
	match _kind:
		"hits": return "Hits  %d / %d" % [done, _goal]
		"damage": return "Damage  %d%% / %d%%" % [done, _goal]
		"combo": return "Best combo  %d / %d" % [done, _goal]
		"recovery": return "Recoveries  %d / %d" % [done, _goal]
		"survive": return "Survive  %s" % _clock(_goal - done)
		"protect": return "Protect %s  %s" % [str(_ally.get("name", "")), _clock(_goal - done)]
		"gauntlet": return "Opponent  %d / %d" % [_round + 1, _rounds]
	var left := 0
	for i in session.enemies:
		left += int(session.value(i, C.F.STOCKS) > 0)
	return "Opponents left  %d" % left


func _clock(seconds: int) -> String:
	return "%d:%02d" % [maxi(0, seconds) / 60, maxi(0, seconds) % 60]


func _input(event: InputEvent) -> void:
	if App.is_blocked():
		return
	# Escape is also Back, which App sends to handle_back. Start on a controller is only Pause.
	if _mode == Mode.PAUSED and event.is_action_pressed(&"menu_pause") and not event.is_action(&"ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		_resume()
		return
	if _mode != Mode.PLAYING:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		# Controls has already seen this event. Keep attack and dodge keys away from menu navigation.
		if event.is_action_pressed(&"menu_pause") and not event.is_echo():
			_pause()
		get_viewport().set_input_as_handled()


## Controls reports the press on the next tick, which can be after the same key resumed the match.
func _on_pause_pressed(slot: int) -> void:
	if slot == 0 and Time.get_ticks_msec() - _resumed_at > 250:
		_pause()


func _on_device_lost(slot: int) -> void:
	if slot == 0:
		_pause("Controller disconnected. Reconnect it or use the keyboard, then resume.")
