extends Control
@warning_ignore_start("integer_division")
## Campaign battle screen: a real MatchView with its own local config, mission objective, bonus and stars.
## It never goes through App.start_match, so no ordinary match reward, XP or history is recorded and
## No George Mode never applies. The Grandmaster challenge runs here too.
## App calls enter(args) and leave(). args = {mission, difficulty, hero (roster id, when there is no custom fighter)}
## and for a boss fight {boss: mode id, fighters: [player rows], devices: [one per human]}.

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Session := preload("res://Scripts/story/story_session.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const Markers := preload("res://Scripts/story/story_markers.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Awards := preload("res://Scripts/meta/achievements.gd")
const Boss := preload("res://Scripts/story/boss_progress.gd")
const MATCH := preload("res://Scripts/match/match_view.tscn")
const MASTERY := "res://Scripts/mastery/mastery.gd"
const MASTERY_STRIP := "res://UI/widgets/mastery_strip.gd"

const GAUNTLET_HEAL := 300 ## tenths of a percent recovered between gauntlet rounds
const LOST := {
	"stocks": "You ran out of stocks. Take a breath, then bow back in.", "ally": "Your partner ran out of stocks. Stay close enough to help.",
	"time": "Time ran out before the objective was done. You can start again whenever you are ready.",
	"limit": "You took too much damage. Try keeping your guard up a little longer.", "jumps": "You used too many jumps. Double jumps count too.",
}

enum Mode { IDLE, STARTING, PLAYING, PAUSED, RESULT }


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
var boss := "" ## mode id during a Grandmaster challenge
var view: Node2D
var session: Session

var _mode := Mode.IDLE
var _kind := "duel"
var _heroes: Array = []
var _devices: Array = []
var _run_id := ""
var _part: Dictionary = {} ## the rules of the round being played
var _round := 0
var _rounds := 1
var _series_wins := 0
var _carry: Dictionary = {}
var _carry_stocks := 0
var _carry_damage := 0
var _entry: Dictionary = {} ## totals when this part began, for another try at the same part
var _stars := 0
var _secret := false
var _outcome: Dictionary = {}
var _unsaved := false
var _say_left := 0.0
var _resumed_at := 0
var _tick_ui := 0.0

var _viewport: SubViewport
var _play_focus: Control
var _hud_box: Control
var _title: Label
var _objective: Label
var _count: Label
var _bonus_label: Label
var _say: Label
var _say_box: PanelContainer
var _strip: Control
var _rows: VBoxContainer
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
	_title = T.paragraph("", 480, &"small", T.PAPER_DIM)
	rows.add_child(_title)
	_objective = T.paragraph("", 480, &"small", T.PAPER)
	rows.add_child(_objective)
	_count = T.paragraph("", 480, &"h3", T.GOLD)
	_count.add_theme_font_size_override(&"font_size", mini(36, T.scaled(32)))
	rows.add_child(_count)
	_bonus_label = T.paragraph("", 480, &"small")
	rows.add_child(_bonus_label)
	_say_box = PanelContainer.new()
	_say_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_say_box.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK_2, 0.9), 30, 14))
	_say_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_say_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_say_box.offset_top = 236
	_say_box.visible = false
	add_child(_say_box)
	# Narrow enough to stay clear of the objective panel, which grows with the text size.
	_say = T.paragraph("", 760, &"h3", T.PAPER)
	_say.add_theme_font_size_override(&"font_size", mini(34, T.scaled(30)))
	_say.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Read out coaching and the current task without moving focus away from the match.
	_say.accessibility_live = AccessibilityServer.LIVE_POLITE
	_objective.accessibility_live = AccessibilityServer.LIVE_POLITE
	_say_box.add_child(_say)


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
	_rows = rows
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
	mission = Progress.resolved(raw) if raw is Dictionary else {}
	boss = str(args.get("boss", ""))
	var id := str(mission.get("id", ""))
	if args.get("secret_trial") == true and boss.is_empty() and id in ["c6m15", "c12m15"] and Progress.stars(id) > 0:
		mission = Setup.secret_trial(Progress.resolved(Progress.mission(id)))
	var chosen := str(args.get("difficulty", "normal")).to_lower()
	difficulty = chosen if Setup.LEVELS.has(chosen) else "normal"
	if not Setup.known(str(mission.get("kind", "duel"))):
		push_warning("Unknown story mission kind '%s', played as a duel" % mission["kind"])
		mission["kind"] = "duel"
	_heroes = _cast(args)
	hero = str(_heroes[0]["char"])
	_rounds = Setup.rounds(mission)
	_devices = args.get("devices", [])
	Controls.use_single_player_devices()
	for i in _devices.size():
		Controls.assign(i, _devices[i])
	_restart()


func leave() -> void:
	_mode = Mode.IDLE
	Controls.release_all()
	if not _devices.is_empty():
		Controls.use_single_player_devices()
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
## Who the player controls: a historical fighter the mission asks for, the challenge's own pick, the custom
## fighter, or a roster fighter when no student exists yet.
func _cast(args: Dictionary) -> Array:
	var given: Array = args.get("fighters", [])
	if not given.is_empty():
		return given.duplicate(true)
	var played := str(mission.get("hero", ""))
	if not Content.character(played).is_empty():
		return [Setup.fighter(Content, played)]
	var custom := Custom.active()
	if not custom.is_empty():
		return [Setup.student(custom)]
	var id := str(args.get("hero", "kaden"))
	if Content.character(id).is_empty():
		id = str(Content.character_ids()[0])
	var row := Setup.fighter(Content, id)
	row["name"] = "You"
	row["gear"] = Save.gear_for(id)
	return [row]


# ---------------------------------------------------------------- match flow
func _restart() -> void:
	_round = 0
	_series_wins = 0
	_carry = {"hits": 0, "dealt": 0, "taken": 0, "falls": 0, "combo": 0, "ticks": 0, "kos": 0}
	for id in Session.DOES + ["signatures", "ult_hits", "pickups"]:
		if id != "combo":
			_carry[id] = 0
	_carry_stocks = 0
	_carry_damage = 0
	_entry = _carry.duplicate()
	_stars = 0
	_secret = false
	_outcome = {}
	_unsaved = false
	# One receipt per attempt, so a retried save can never pay mastery twice.
	_run_id = "story:%s:%d" % [boss if boss != "" else str(mission.get("id", "")), int(Time.get_unix_time_from_system() * 1000.0)]
	_start_round()


## Another try at the part that was lost. Earlier parts stay done, but the lost stocks count against the star.
func _retry_part() -> void:
	_carry = _entry.duplicate()
	_carry["falls"] += 1
	_entry = _carry.duplicate()
	_outcome = {}
	_start_round()


## A gauntlet is fought in one go, so only the parts after it can be tried again on their own.
func _can_retry_part() -> bool:
	return _round >= Setup.opening_rounds(mission)


func _start_round() -> void:
	_destroy_view()
	_part = Setup.part(mission, _round)
	_kind = str(_part.get("kind", "duel"))
	var cfg := Setup.config(Content, mission, _heroes, difficulty, _round, randi() & 0x7fffffff)
	session = Session.new()
	Setup.referee(session, _part, cfg)
	session.hero_stocks = _carry_stocks
	session.hero_damage = _carry_damage
	session.step_done.connect(_on_step_done)
	session.phase_started.connect(_on_phase)
	view = MATCH.instantiate() as Node2D
	view.call(&"setup", cfg, session)
	view.connect(&"finished", _on_finished.bind(view), CONNECT_DEFERRED)
	_viewport.add_child(view)
	if session.steps.any(func(s: Dictionary) -> bool: return s["do"] in ["bell", "landing", "marker"]):
		_frame_target(session.marker())
		session.target_changed.connect(_frame_target)
	Markers.dress_arena(view, int(mission.get("chapter", 0)), _round)
	view.call(&"set_paused", true)
	var markers := Markers.new()
	markers.session = session
	view.add_child(markers)
	_overlay.visible = false
	_hud_box.visible = true
	_say_box.visible = false
	_mode = Mode.STARTING
	if _kind == "championship":
		_speak("Best of three", "Deciding round" if _round == 2 else "Round %d   •   First to two" % (_round + 1))
	elif _kind == "exchange":
		_speak("Loan", "Bamboo staff" if _round == 0 else "Dual short swords")
	elif _part.has("say"):
		_speak(str(_part["say"][0]), str(_part["say"][1]), 5.5)
	elif not session.steps.is_empty() and not session.steps[0]["say"].is_empty():
		_speak(str(session.steps[0]["say"][0]), str(session.steps[0]["say"][1]), 5.5)
	_play_focus.grab_focus()
	_refresh_hud()


## Keep the scoring floor visible even when both fighters are off to one side.
func _frame_target(at: Vector2) -> void:
	view.objective_points = PackedVector2Array([at]) if at.is_finite() else PackedVector2Array()


## A trial changes pace each time the instructor loses a stock.
func _on_phase(index: int) -> void:
	var data: Dictionary = session.phases[index]
	var slot: int = session.enemies[0]
	var row: Dictionary = view.cfg["players"][slot]
	row["difficulty"] = Setup.level(str(row["difficulty"]), int(data.get("skill", 0)))
	view.call(&"_make_brain", slot)
	_speak(str(row["name"]), str(data.get("say", "")))


func _on_step_done(index: int) -> void:
	AudioDirector.play_ui(&"confirm")
	if index + 1 < session.steps.size():
		var next: Dictionary = session.steps[index + 1]
		var said: Array = next["say"]
		if said.is_empty():
			_speak("Next", str(next["text"]))
		else:
			_speak(str(said[0]), str(said[1]), 5.0)
	_refresh_hud.call_deferred()


func _speak(who: String, line: String, seconds := 3.6) -> void:
	if line == "":
		return
	_say.text = "%s:  %s" % [who, line]
	_say_box.visible = true
	_say_box.reset_size()
	# Longer lines stay up longer, so nobody has to race the text during a drill.
	_say_left = maxf(seconds, 1.5 + 0.06 * line.length())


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
	_summary.text = "%s\n%s" % [_heading(), str(_part.get("objective", ""))]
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


func _on_finished(result: Dictionary, from: Node) -> void:
	if from != view or session == null or session.sim == null or _mode == Mode.RESULT:
		return
	var won := session.outcome == 1
	if session.outcome == 0 and session.steps.is_empty():
		won = session.sim.is_winner(0)
	if (boss in ["duel", "coop"] or _kind == "legacy_duel") and won:
		var george := session.enemies[0]
		won = result.get("reason") == "stocks" and session.sim.S[C.H.R1] == 0 and session.value(george, C.F.FALLS) == 3 and session.value(george, C.F.STOCKS) == 0
		if not won:
			session.reason = "time"
	_secret = _secret or session.secret or (won and _kind == "legacy_duel")
	var totals := _totals()
	if _kind == "championship":
		_series_wins += int(won)
		var losses := _round + 1 - _series_wins
		if _series_wins >= 2 or losses >= 2:
			_show_result(_series_wins == 2, totals)
			return
	if (won or _kind == "championship") and _round + 1 < _rounds:
		_carry = totals
		_entry = totals.duplicate()
		_round += 1
		# The rotation carries all damage. Only the gauntlet allows a breather.
		var same := _round < Setup.opening_rounds(mission) and _kind in ["gauntlet", "rotation"]
		_carry_stocks = maxi(1, session.value(0, C.F.STOCKS)) if same else 0
		var heal := GAUNTLET_HEAL if _kind == "gauntlet" else 0
		_carry_damage = maxi(0, session.value(0, C.F.DAMAGE) - heal) if same else 0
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
	for foe in session.enemies:
		t["kos"] += session.value(foe, C.F.FALLS)
	for id: String in session.counts:
		if id != "combo":
			t[id] += session.counts[id]
	return t


# ---------------------------------------------------------------- result
func _show_result(won: bool, totals: Dictionary) -> void:
	_mode = Mode.RESULT
	Controls.release_all()
	_outcome = totals.duplicate()
	_outcome["won"] = won
	var bonus_met := Setup.bonus_met(mission, totals)
	var clean := int(totals["falls"]) == 0
	_stars = 1 + int(clean) + int(bonus_met) if won else 0
	_head.text = "WELL DONE" if won else "KEEP PRACTICING"
	if boss != "":
		_head.text = str(mission["won_title"] if won else mission["lost_title"]).to_upper()
	elif _secret:
		_head.text = "EXTRA ROUND COMPLETE"
	_star_row.filled = _stars
	_star_row.visible = boss == "" and _kind not in ["secret_trial", "legacy_duel"]
	_star_row.queue_redraw()
	_star_row.accessibility_name = "%d of 3 stars" % _stars
	var lines := PackedStringArray([str(mission.get("title", ""))])
	if _kind == "championship":
		lines.append("Best of three     %d – %d" % [_series_wins, _round + 1 - _series_wins])
		if won:
			_head.text = "SERIES COMPLETE"
	if _kind in ["secret_trial", "legacy_duel"]:
		if _kind == "secret_trial":
			lines.append("Your knockouts  %d / 3" % session.value(0, C.F.KOS))
		lines.append("Extra scene unlocked. Your test rating is unchanged." if won else LOST.get(session.reason, LOST["stocks"]))
	elif won and boss == "":
		lines.append("Objective: done")
		lines.append("No stocks lost: %s" % ("done" if clean else "missed"))
		lines.append("%s: %s" % [str(mission["bonus"]), "done" if bonus_met else "missed"])
	elif not won:
		if _can_retry_part():
			lines[0] = _heading()
		if boss in ["duel", "coop"] and session.reason == "time":
			lines.append("Time expired. Take all three of Master George's stocks before the bell.")
		else:
			lines.append(LOST.get(session.reason, LOST["stocks"]) if boss == "" else str(mission.get("objective", "")))
	lines.append("Hits %d   Best combo %d   Dealt %d%%   Taken %d%%   Time %s" % [totals["hits"], totals["combo"],
		roundi(totals["dealt"] / 10.0), roundi(totals["taken"] / 10.0), _clock(int(totals["ticks"]) / C.TICK_RATE)])
	_summary.text = "\n".join(lines)
	_note.visible = false
	_save_retry.visible = false
	var part_again := not won and _can_retry_part()
	_primary.text = "Continue" if won else ("Try this part again" if part_again else "Try again")
	_retry.text = "Fight again" if boss != "" else ("Restart mission" if part_again else "Retry mission")
	_retry.visible = won or part_again
	_leave.text = "Leave mission" if boss == "" else "Leave challenge"
	_leave.visible = not won
	_overlay.visible = true
	_hud_box.visible = false
	_say_box.visible = false
	if won:
		AudioDirector.play_music(&"victory_ceremony" if ResourceLoader.exists("res://Audio/Music/victory_ceremony.ogg") else &"results")
	if won or boss != "":
		_save_result()
	_primary.grab_focus()


func _save_result() -> void:
	var text := "Progress saved."
	if boss != "":
		var saved := Boss.finish(boss, {"won": _outcome["won"], "ticks": _outcome["ticks"],
			"damage": int(_outcome["dealt"]) / 10, "run_id": _run_id}, view, session)
		_unsaved = not saved["saved"]
		var news := PackedStringArray()
		for badge: Dictionary in saved["badges"]:
			news.append("New badge: %s (+%d coins)" % [badge["name"], int(badge["reward"])])
		if not (saved["records"] as Array).is_empty():
			news.append("New personal best")
		text = "\n".join(news) if not news.is_empty() else "Result saved."
	elif _kind in ["secret_trial", "legacy_duel"]:
		_unsaved = not Progress.finish_secret_trial(_secret, str(mission.id))
	else:
		var first := Progress.stars(str(mission.id)) == 0
		var award := "chapter_%d" % int(mission.get("chapter", 0))
		var chapter_earned := Awards.is_unlocked(award)
		var prestige := Awards.is_unlocked("perfect_campaign")
		_unsaved = not Progress.complete(mission, _stars, _secret, difficulty)
		if first and not _unsaved:
			var reward: Variant = mission.get("reward", 0)
			text = "First clear  +%d coins" % int(reward.get("coins", 0) if reward is Dictionary else reward)
		if not _unsaved:
			if not chapter_earned and Awards.is_unlocked(award):
				text += "    •    Chapter %d rewards unlocked" % int(mission.chapter)
			if not prestige and Awards.is_unlocked("perfect_campaign"):
				text += "\nCampaign Prestige uniform unlocked!"
	_note.text = "Progress was not saved. Retry the save before you leave." if _unsaved else text
	_note.visible = true
	_save_retry.visible = _unsaved
	_retry.disabled = _unsaved
	if not _unsaved:
		if boss == "" and _kind not in ["secret_trial", "legacy_duel"]:
			_award_mastery()
		_primary.grab_focus()


## The receipt in _run_id keeps a repeated call free of charge.
func _award_mastery() -> void:
	if not ResourceLoader.exists(MASTERY):
		return
	var lead: Dictionary = _heroes[0]
	var gain: Dictionary = load(MASTERY).award_story(str(mission["id"]), _stars, {"char": lead["char"], "custom": lead.get("custom", {}),
		"signatures": _outcome["signatures"], "ult_uses": _outcome["ultimate"], "ult_hits": _outcome["ult_hits"], "combos": 0,
		"pickups": _outcome["pickups"]}, _run_id)
	if int(gain.get("xp", 0)) <= 0 or not ResourceLoader.exists(MASTERY_STRIP):
		return
	if _strip != null:
		_strip.queue_free()
	_strip = load(MASTERY_STRIP).make()
	_rows.add_child(_strip)
	_rows.move_child(_strip, _note.get_index() + 1)
	_strip.call(&"show_gain", gain)


func _primary_action() -> void:
	if _mode == Mode.PAUSED:
		_resume()
	elif _mode == Mode.RESULT and _outcome.get("won") == true:
		_exit_to_story()
	elif _mode == Mode.RESULT and _can_retry_part():
		_retry_part()
	elif _mode == Mode.RESULT:
		_restart()


func _exit_to_story() -> void:
	if _unsaved and not await App.confirm("Progress is not saved", "This victory will be lost if you leave now. Leave anyway?", "Leave", "Stay"):
		return
	if boss != "":
		App.goto(&"boss", {"mode": boss})
	elif mission.has("from"):
		App.goto(&"dojo_hub")
	else:
		var after: bool = _mode == Mode.RESULT and _outcome.get("won") == true
		App.goto(&"story", {"id": str(mission.get("id", "")), "after": after, "secret": after and _secret})


# ---------------------------------------------------------------- HUD and input
func _process(delta: float) -> void:
	if _mode == Mode.STARTING and not App.is_blocked():
		_begin()
	elif _mode == Mode.PLAYING and App.is_blocked():
		_pause()
	if _say_left > 0.0 and _mode == Mode.PLAYING:
		_say_left -= delta
		_say_box.visible = _say_left > 0.0
	_tick_ui += delta
	if _tick_ui >= 0.1:
		_tick_ui = 0.0
		if _mode == Mode.PLAYING:
			_refresh_hud()


## The mission title, with the part number once a mission has more than one.
func _heading() -> String:
	var title := str(mission.get("title", "Story mission"))
	var first := Setup.opening_rounds(mission)
	var parts := _rounds - first + 1
	return title if parts < 2 else "%s  •  Part %d of %d" % [title, maxi(0, _round - first + 1) + 1, parts]


func _refresh_hud() -> void:
	if session == null or session.sim == null:
		return
	_title.text = "%s  •  %s" % [_heading(), Setup.LEVEL_NAMES[difficulty]]
	_objective.text = str(_part.get("objective", ""))
	_count.text = _progress_text()
	var totals := _totals()
	_bonus_label.visible = boss == "" and _kind not in ["secret_trial", "legacy_duel"]
	if not _bonus_label.visible:
		return
	var extra := "  (%d%%)" % roundi(totals["taken"] / 10.0) if mission.get("bonus_rule") == "taken" else ""
	if mission.get("bonus_rule") in ["duck", "punch", "kick"]:
		extra = "  (%d / %d)" % [totals[mission.bonus_rule], mission.get("bonus_goal", 1)]
	_bonus_label.text = "Bonus: %s%s" % [mission["bonus"], extra]
	_bonus_label.add_theme_color_override(&"font_color", T.GOLD if Setup.bonus_met(mission, totals) else T.PAPER_MUTE)


func _progress_text() -> String:
	if not session.steps.is_empty():
		var now: Dictionary = session.steps[session.step]
		var goal := session.goal()
		var done := session.amount() if session.to_the_bell else mini(session.amount(), goal)
		var text := "%s  %d / %d" % [now["text"], done, goal]
		match str(now["do"]):
			"survive":
				text = "%s  %s" % ["Protect " + str(view.cfg["players"][1]["name"]) if session.protect else now["text"], _clock(goal - done)]
				if session.exam and session.secret_falls > 0:
					text += "\nYour KOs  %d / %d" % [session.value(0, C.F.KOS), session.secret_falls]
			"bell":
				text = "Bell  %.1f / %d s" % [float(session.bell_ticks) / C.TICK_RATE, goal]
			"damage":
				text = "%s  %d%% / %d%%" % [now["text"], done, goal]
			"duck", "punch", "kick", "block":
				text += "\n" + Setup.drill_hint(str(now["do"]), Controls, session)
		match _kind:
			"limited_jump":
				text += "\nJumps  %d / %d" % [session.jumps, session.jump_limit]
			"rotation":
				text += "\nPartner  %d / %d" % [_round + 1, Setup.opening_rounds(mission)]
			"exchange":
				text = "%s  •  %d / 2" % ["Staff" if _round == 0 else "Dual swords", _round + 1]
			"riposte":
				text = "Counter now!" if session._opening > 0 else "Counters  %d / %d" % [done, goal]
			"demo":
				if session.showing:
					text = "Watch your instructor"
		if session.steps.size() > 1:
			text = "%d of %d:  %s" % [session.step + 1, session.steps.size(), text]
		if session.limit > 0:
			text += "\nDamage taken  %d%% / %d%%" % [session.value(0, C.F.DMG_TAKEN) / 10, session.limit]
		return text
	if _kind == "championship":
		return "Round %d    •    You  %d – %d  %s" % [_round + 1, _series_wins, _round - _series_wins, view.cfg["players"][session.enemies[0]]["name"]]
	if _kind in ["gauntlet", "tournament"]:
		return "Partner  %d / %d" % [_round + 1, Setup.opening_rounds(mission)]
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
	if slot < _heroes.size() and Time.get_ticks_msec() - _resumed_at > 250:
		_pause()


func _on_device_lost(slot: int) -> void:
	if slot < maxi(1, _devices.size()):
		_pause("Controller disconnected. Reconnect it or use the keyboard, then resume.")
