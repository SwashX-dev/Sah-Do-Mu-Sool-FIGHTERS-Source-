extends "res://UI/widgets/screen.gd"
## The open training hall. Story progress is read-only here. Drills are free practice.

const Progress := preload("res://Scripts/story/story_progress.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")
const Journey := preload("res://Scripts/story/story_journey.gd")
const Stars := preload("res://UI/widgets/stars.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const STOPS := [245.0, 595.0, 960.0, 1325.0, 1675.0]
const SIGNS := ["MY FIGHTER", "TRAINING", "MISSIONS", "FOOTWORK", "STRIKES"]
## A new student practices open-hand strikes. The rack opens with the color belt chapters.
const RACK_FROM := 45
const ROUTE := [1, 4, 2, 0]
const HUB_DATA := "res://Data/Story/hub.json"
## Visitors stand between the stations. Their stop index follows the five stations.
const SPOTS := [420.0, 778.0, 1142.0, 1500.0]
const STATION_REACH := 112.0
const VISITOR_REACH := 62.0
const SPEED := Vector2(475, 215)
const MIN_POS := Vector2(148, 770)
const MAX_POS := Vector2(1772, 906)

var _room := Node2D.new()
var _layers: Array[Texture2D] = []
var _player: Fighter
var _coach: Fighter
var _rival: Fighter
var _visitors: Array[Dictionary] = [] ## {data, view, x}
var _talk: Dictionary = {}
var _talk_line := 0
var _foot := Vector2(960, 864)
var _target := Vector2.ZERO
var _auto_use := false
var _face := 1
var _walking := false
var _near := 2
var _elapsed := 0.0
var _reduced := false
var _cleared := 0
var _total := 0
var _last := ""
var _next_title := "Class continues"
var _stage := Journey.AFTER
var _student := ""
var _student_bust: Texture2D
var _board: PanelContainer
var _drill := ""
var _step := 0
var _timer := 0.0
var _swing := 0.0
var _practice_start := 0.0
var _practice_time := 0.0
var _feedback := ""


func _ready() -> void:
	bg = &"none"
	focus_mode = Control.FOCUS_ALL
	add_child(_room)
	for layer: String in ["sky", "far", "mid", "near", "stage"]:
		_layers.append(T.art("res://Arenas/Dojo/%s.webp" % layer))
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	_room.scale = Vector2.ONE * minf(size.x / 1920.0, size.y / 1080.0)
	_room.position = (size - Vector2(1920, 1080) * _room.scale) * 0.5
	queue_redraw()


func enter(args: Dictionary = {}) -> void:
	AudioDirector.play_music(&"evening_practice" if ResourceLoader.exists("res://Audio/Music/evening_practice.ogg") else &"dojo")
	_reduced = T.reduced_motion()
	var next := Progress.next_id()
	for mission: Dictionary in Progress.missions():
		_total += 1
		if mission.id == next:
			_next_title = str(mission.title)
			_stage = Journey.stage(int(mission.chapter))
		if Progress.stars(mission.id) > 0:
			_cleared += 1
			_last = mission.id
	var custom := Custom.active()
	var equipped := Save.equipped()
	var base := str(custom.get("base", equipped.get("char", "noel")))
	_student = str(custom.get("name", Kit.char_name(base)))
	if not custom.is_empty() and ResourceLoader.exists("res://Scripts/match/custom_portrait.gd"):
		_student_bust = load("res://Scripts/match/custom_portrait.gd").texture(custom)
	var trainer := "noel" if base != "noel" else "owen"
	var partner := "kyle" if base != "kyle" else "logan"
	_coach = _fighter(trainer, Vector2(STOPS[1] - 66, 761), 1.13)
	_rival = _fighter(partner, Vector2(STOPS[3] + 66, 761), -1.13)
	_player = _fighter(base, _foot, 1.32, str(equipped.get("rarity", "standard")) if custom.is_empty() else "standard")
	_player.set_gear(Kit.gear_for(base) if custom.is_empty() else custom.gear)
	if not custom.is_empty() and _player.has_method(&"set_custom"):
		_player.call(&"set_custom", custom)
	_invite([base, trainer, partner])
	_player.set_player_color(T.player_color(0))
	_player.z_index = 12
	_foot.x = STOPS[clampi(int(args.get("station", 2)), 0, 4)]
	_near = _nearest(_foot.x)
	_place()
	_controls()
	set_process(true)


## The cast changes with the campaign. Nobody appears twice in the same hall.
func _invite(present: Array) -> void:
	var taken := {}
	for data: Dictionary in Content.read_json(HUB_DATA).get("visitors", []):
		var spot := int(data.spot)
		if taken.has(spot) or present.has(data.char) or _cleared < int(data.get("from", 0)) or _cleared >= int(data.get("until", 999)):
			continue
		taken[spot] = true
		present.append(data.char)
		var x: float = SPOTS[spot]
		var tier := "grandmaster" if data.char == "mastergeorge" else "standard"
		var view := _fighter(data.char, Vector2(x, 770), 1.08 if x < 960.0 else -1.08, tier)
		view.play("idle")
		_visitors.append({"data": data, "view": view, "x": x})


func _fighter(id: String, at: Vector2, zoom: float, rarity := "standard") -> Fighter:
	var view := Fighter.new()
	view.preview_effects = false
	view.position = at
	view.floor_y = at.y
	view.scale = Vector2(zoom, absf(zoom))
	_room.add_child(view)
	view.setup(id, rarity)
	view.set_light(Color("fff6ea"), Color(1, 0.85, 0.6, 0.45), Vector2(-0.7, -0.7))
	return view


func first_focus() -> Control:
	return self


func leave() -> void:
	exit()


func exit() -> void:
	set_process(false)
	set_process_unhandled_input(false)


func _controls() -> void:
	if _board:
		footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Return to hall", App.back]])
	elif _drill == "strikes":
		footer([[&"ui_accept", "Strike", _strike], [&"ui_cancel", "End practice", App.back]])
	elif _drill == "shuttle":
		footer([[&"nav", "Run to the marked station"], [&"ui_cancel", "Stop drill", App.back]])
	elif not _talk.is_empty():
		var last: bool = _talk_line + 1 >= _talk.lines.size()
		footer([[&"ui_accept", "Finish" if last else "Next", _use], [&"ui_cancel", "Stop talking", App.back]])
	else:
		var action := "Interact"
		if _near >= STOPS.size():
			action = "Talk to " + Kit.char_name(_visitors[_near - STOPS.size()].data.char)
		elif _near >= 0:
			action = ["Edit fighter", "Talk to " + Kit.char_name(_coach.char_id), "Open missions",
				"Talk to " + Kit.char_name(_rival.char_id), "Practice strikes"][_near]
		var keys := [[&"nav", "Walk"], [&"ui_accept", action, _use]]
		if not _last.is_empty():
			keys.append([&"menu_alt", "Review last mission", _review])
		if _cleared >= 2:
			keys.append([&"menu_tab_next", "Practice board", _show_board])
		keys.append([&"ui_cancel", "Back", App.back])
		footer(keys)
	prompts.z_index = 32
	_describe()


## The hall is painted, not built from labels. Repeat what is on screen in words for a screen reader.
func _describe() -> void:
	accessibility_live = AccessibilityServer.LIVE_POLITE
	accessibility_name = "Dojo hall. %s, %s. Next mission: %s. %d of %d cleared" % [_student, _stage, _next_title, _cleared, _total]
	if not _talk.is_empty():
		var line: Array = _talk.lines[_talk_line]
		accessibility_description = "%s: %s" % [_student if line[0] == "You" else line[0], line[1]]
	elif _drill == "strikes":
		accessibility_description = "%d of 5 strikes. %s" % [_step, _feedback]
	elif _drill == "shuttle":
		accessibility_description = "Run to " + str(SIGNS[ROUTE[_step]]).to_lower()
	elif _near >= STOPS.size():
		accessibility_description = "Near " + Kit.char_name(_visitors[_near - STOPS.size()].data.char)
	else:
		accessibility_description = "Near " + str(SIGNS[_near]).to_lower() if _near >= 0 else ""


func _pose(id := "") -> void:
	if _cleared >= RACK_FROM:
		_player.preview_weapon(id) if not id.is_empty() else _player.preview_weapon()
	else:
		_player.play(id if not id.is_empty() else "idle", id.is_empty())

func _nearest(x: float) -> int:
	for i in _visitors.size():
		if absf(x - _visitors[i].x) <= VISITOR_REACH:
			return STOPS.size() + i
	for i in STOPS.size():
		if absf(x - STOPS[i]) <= STATION_REACH:
			return i
	return -1


func _place() -> void:
	_player.position = _foot
	_player.floor_y = _foot.y
	_player.scale = Vector2(_face, 1) * lerpf(1.19, 1.39, inverse_lerp(MIN_POS.y, MAX_POS.y, _foot.y))


func _process(delta: float) -> void:
	if _player == null or App.is_blocked() or _board:
		return
	var before := _elapsed
	_elapsed += delta
	if not _reduced:
		if int(before / 4.1) != int(_elapsed / 4.1):
			_coach.play("light1", false)
		if int(before / 5.3) != int(_elapsed / 5.3):
			_rival.play("light_side", false)
		# Background practice, one visitor at a time.
		if int(before / 6.7) != int(_elapsed / 6.7) and not _visitors.is_empty():
			var busy: Dictionary = _visitors[int(_elapsed / 6.7) % _visitors.size()]
			if busy.data.char != "mastergeorge":
				busy.view.play("light1", false)
	if not _talk.is_empty():
		queue_redraw()
		return
	if _drill == "strikes":
		if _swing > 0.0:
			_swing -= delta
			if _swing <= 0.0:
				if _step == 5:
					_end_drill("Five clean strikes in %.1f seconds." % _practice_time)
					queue_redraw()
					return
				_pose()
		else:
			_timer += delta
		queue_redraw()
		return
	var direction := Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down")
	var old := _foot
	if direction != Vector2.ZERO:
		_target = Vector2.ZERO
		_auto_use = false
		_foot = (_foot + direction * SPEED * delta).clamp(MIN_POS, MAX_POS)
	elif _target != Vector2.ZERO:
		_foot = _foot.move_toward(_target, SPEED.x * delta)
	if _foot.x != old.x:
		_face = 1 if _foot.x > old.x else -1
	var moving := _foot != old
	if moving != _walking:
		_walking = moving
		_player.play(("run" if _drill == "shuttle" else "walk") if moving else "idle")
	_place()
	var station := _nearest(_foot.x)
	if station != _near:
		_near = station
		if _drill.is_empty():
			_controls()
	if _drill == "shuttle":
		_timer -= delta
		if _timer <= 0.0:
			_end_drill("Time. You reached %d of 4 stations." % _step)
		elif _near == ROUTE[_step]:
			_step += 1
			AudioDirector.play_ui(&"confirm")
			if _step == ROUTE.size():
				_end_drill("Four stations in %.1f seconds." % (14.0 - _timer))
			else:
				_describe()
	if _foot == _target:
		_target = Vector2.ZERO
		if _auto_use:
			_auto_use = false
			_use()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if App.is_blocked() or event.is_echo() or _player == null or _board:
		return
	if event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		_use()
	elif event.is_action_pressed(&"menu_tab_next") and _cleared >= 2 and _drill.is_empty() and _talk.is_empty():
		get_viewport().set_input_as_handled()
		_show_board()
	elif event.is_action_pressed(&"menu_alt"):
		get_viewport().set_input_as_handled()
		_review()


func _gui_input(event: InputEvent) -> void:
	if _board or not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if App.is_blocked() or _player == null:
		return
	var point: Vector2 = (event.position - _room.position) / _room.scale
	if point.y > 950 or (point.y < 125 and _drill != "strikes"):
		return
	accept_event()
	if _drill == "strikes":
		_strike()
		return
	if not _talk.is_empty():
		_use()
		return
	var station := _nearest(point.x)
	_auto_use = point.y >= 414 and point.y < MIN_POS.y and station >= 0 and _drill.is_empty()
	_target = Vector2(_stop_x(station), 856) if _auto_use else point.clamp(MIN_POS, MAX_POS)


func _stop_x(index: int) -> float:
	if index < 0:
		return 0.0
	return STOPS[index] if index < STOPS.size() else float(_visitors[index - STOPS.size()].x)


func handle_back() -> bool:
	if _board:
		_board.queue_free()
		_board = null
		_controls()
		grab_focus()
		return true
	if not _talk.is_empty():
		_talk = {}
		_controls()
		queue_redraw()
		return true
	if _drill.is_empty():
		return false
	_end_drill("")
	return true


func _review() -> void:
	if not App.is_blocked() and _drill.is_empty() and _talk.is_empty() and not _last.is_empty():
		App.goto(&"story", {"id": _last})


func _use() -> void:
	if App.is_blocked():
		return
	if _drill == "strikes":
		_strike()
		return
	if not _drill.is_empty():
		return
	_target = Vector2.ZERO
	_auto_use = false
	_walking = false
	if not _talk.is_empty():
		_next_line()
		return
	_player.play("idle")
	AudioDirector.play_ui(&"confirm")
	if _near >= STOPS.size():
		_talk = _visitors[_near - STOPS.size()].data
		_talk_line = 0
		_controls()
		queue_redraw()
		return
	match _near:
		0:
			App.goto(&"creator")
		1:
			var tip := "Hands up, knees soft. Step in, one clean strike, step back out. Want to try it on the practice dummy?"
			if _cleared >= 150:
				tip = "You know all of this. That is why we practice it again. Slow first, then as you would on test day."
			elif _cleared >= 90:
				tip = "Pick something you find easy and explain it to me while you do it. You learn a lot that way."
			elif _cleared >= 45:
				tip = "Everyone wants the first hit today. Try blocking it. Watch how long it takes your partner to get their guard back."
			elif _cleared >= 15:
				tip = "You will use these basics at every belt. Block, breathe, answer. Shall we set up the dummy?"
			if await App.confirm(Kit.char_name(_coach.char_id), tip, "Start training", "Keep walking"):
				App.goto(&"training")
		2:
			App.goto(&"story")
		3:
			if await App.confirm(Kit.char_name(_rival.char_id), "Quick feet make everything else easier. Reach four marked stations in 14 seconds, starting at Training. Want a turn?", "Run drill", "Maybe later"):
				_drill = "shuttle"
				_step = 0
				_timer = 14.0
				_controls()
		4:
			_drill = "strikes"
			_face = -1
			_place()
			_step = 0
			_timer = 0.0
			_swing = 0.0
			_practice_start = _elapsed
			_feedback = "Strike when the marker enters the gold band"
			_pose()
			_controls()
		_:
			App.toast("Walk closer to a station or click its sign.")


## After the last line a visitor may offer an optional challenge.
func _next_line() -> void:
	AudioDirector.play_ui(&"move")
	_talk_line += 1
	if _talk_line < _talk.lines.size():
		_controls()
		queue_redraw()
		return
	var id := str(_talk.get("challenge", ""))
	var who := Kit.char_name(_talk.char)
	_talk = {}
	_controls()
	queue_redraw()
	_offer_challenge(id, who)


## Earlier guests may have gone home, but their lessons stay on the board.
func _show_board() -> void:
	if _board or App.is_blocked():
		return
	_target = Vector2.ZERO
	_auto_use = false
	_walking = false
	_player.play("idle")
	_board = PanelContainer.new()
	_board.z_index = 24
	add_child(_board)
	_board.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_board.offset_left = -600
	_board.offset_right = 600
	_board.offset_top = -402
	_board.offset_bottom = 398
	_board.add_theme_stylebox_override(&"panel", T.panel_box())
	var rows := T.vbox(12)
	_board.add_child(rows)
	rows.add_child(T.label("PRACTICE BOARD", &"h2", T.GOLD))
	var list := T.vbox(7)
	rows.add_child(T.scroll(list))
	for challenge: Dictionary in Progress.extras():
		if not Progress.unlocked(challenge.id):
			continue
		var rating := Progress.stars(challenge.id)
		var label := "%s   /   %s" % [challenge.title, "%d of 3 stars" % rating if rating > 0 else "%d coins" % challenge.reward]
		var button := Btn.make(label, &"secondary", _offer_challenge.bind(challenge.id, ""))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override(&"font_size", mini(33, T.scaled(28)))
		list.add_child(button)
	var close := Btn.make("Return to hall", &"ghost", handle_back)
	rows.add_child(close)
	_controls()
	var initial := list.get_child(0) as Button if list.get_child_count() else close
	initial.grab_focus()


func _offer_challenge(id: String, who: String) -> void:
	var challenge := Progress.mission(id)
	if challenge.is_empty() or not Progress.unlocked(id):
		return
	var best := Progress.stars(id)
	var reward := "Best: %d of 3 stars." % best if best > 0 else "First clear pays %d coins." % int(challenge.reward)
	var resolved := Progress.resolved(challenge)
	var source := "Practice with %s." % who if not who.is_empty() else str(resolved.bonus) + "."
	if await App.confirm(str(challenge.title), "%s\n%s %s" % [resolved.objective, source, reward], "Accept", "Maybe later"):
		App.goto(&"story_match", {"mission": challenge})


func _marker() -> float:
	return fposmod(_timer * (0.85 + 0.08 * _step), 1.0)


func _strike() -> void:
	if _swing > 0.0 or App.is_blocked() or _drill != "strikes":
		return
	_swing = 0.36
	_pose("light_side" if _step % 2 == 1 else "light1")
	var offset := _marker() - 0.5
	if absf(offset) <= 0.13:
		_step += 1
		_feedback = "Clean strike!"
		AudioDirector.play_ui(&"confirm")
		if _step == 5:
			_practice_time = _elapsed - _practice_start
	else:
		_feedback = "A little early" if offset < 0 else "A little late"
		AudioDirector.play_ui(&"back")
	_timer = 0.0
	_describe()


func _end_drill(message: String) -> void:
	_drill = ""
	_target = Vector2.ZERO
	_auto_use = false
	_walking = false
	_player.play("idle")
	_controls()
	if not message.is_empty():
		App.toast(message)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), T.INK)
	if _player == null:
		return
	draw_set_transform(_room.position, 0, _room.scale)
	# Stretch only the paving, keeping the banners, roof and skyline in proportion.
	var scene := Rect2(0, -80, 1920, 1080)
	for i in 3:
		draw_texture_rect(_layers[i], scene, false)
	draw_texture_rect_region(_layers[2], Rect2(0, 752, 1920, 198), Rect2(0, 1110, 2560, 117))
	draw_texture_rect(_layers[3], scene, false)
	draw_rect(Rect2(0, 950, 1920, 130), T.INK)
	draw_texture_rect_region(_layers[4], Rect2(0, 944, 1920, 27), Rect2(8, 10, 2400, 86))
	# Sunlight and petals drifting in from the courtyard.
	draw_colored_polygon(PackedVector2Array([Vector2(240, 124), Vector2(470, 124),
		Vector2(980, 939), Vector2(598, 939)]), Color("fff4b818"))
	var t := 0.0 if _reduced else _elapsed
	for i in 24:
		var x := fposmod(137.0 * i + t * 23.0 + 20 * sin(i + t), 1910.0)
		var y := fposmod(213.0 * i + t * (28 + i % 11), 750.0) + 160.0
		draw_line(Vector2(x, y), Vector2(x + cos(t + i) * 7, y + 4), Color("ffd5e4bc"), 4, true)
	_bench()
	_notice_board()
	_rack()
	for i in STOPS.size():
		_sign(i, STOPS[i], t)
	for i in _visitors.size():
		_nameplate(i)
	# This marker remains visible underneath the player even when passing another fighter.
	var player_color := T.player_color(0)
	draw_set_transform(_room.position + _foot * _room.scale, 0, _room.scale * Vector2(1, 0.23))
	draw_arc(Vector2.ZERO, 85, 0, TAU, 64, Color(T.INK, 0.65), 12, true)
	draw_arc(Vector2.ZERO, 85, 0, TAU, 64, player_color, 6, true)
	draw_set_transform(_room.position, 0, _room.scale)
	draw_rect(Rect2(_foot.x - 36, _foot.y + 21, 72, 28), T.INK_3)
	_text("YOU", _foot.x, _foot.y + 42, 70, 21, T.PAPER)
	_status()
	if not _talk.is_empty():
		_bubble()


func _nameplate(i: int) -> void:
	var near := _near == STOPS.size() + i
	var id := str(_visitors[i].data.char)
	var x: float = _visitors[i].x
	var plate := Rect2(x - 68, 776, 136, 30)
	draw_rect(plate, T.RED if near else Color(T.INK_3, 0.86))
	_text(Kit.char_name(id), x, 799, 126, 21, T.PAPER if near else T.PAPER_DIM, &"strong")
	var offer := str(_visitors[i].data.get("challenge", ""))
	if offer != "" and Progress.stars(offer) == 0:
		draw_circle(Vector2(x + 78, 791), 13, T.GOLD)
		_text("!", x + 78, 799, 20, 24, T.INK)


func _bubble() -> void:
	var line: Array = _talk.lines[_talk_line]
	var panel := Rect2(300, 150, 1320, 216)
	draw_rect(panel.grow(4), Color(T.INK, 0.7))
	draw_rect(panel, Color(T.INK_2, 0.97))
	draw_rect(Rect2(panel.position, Vector2(8, panel.size.y)), T.RED)
	var id := str(_talk.char) if line[0] != "You" else _player.char_id
	var bust := _student_bust if line[0] == "You" and _student_bust else T.portrait(id)
	if bust:
		draw_texture_rect(bust, Rect2(328, 160, 196, 196), false)
	var who := _student if line[0] == "You" else str(line[0])
	draw_string(T.font(&"display"), Vector2(556, 206), who.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, 1030, T.scaled(34), T.GOLD)
	draw_multiline_string(T.font(&"strong"), Vector2(556, 252), str(line[1]), HORIZONTAL_ALIGNMENT_LEFT, 1030, mini(T.scaled(29), 36), 3, T.PAPER)


func _text(value: String, x: float, baseline: float, width: float, px: int, color: Color, font_id := &"display") -> void:
	var font := T.font(font_id)
	var fitted := Kit.fit_px(font, value, px, width)
	draw_string(font, Vector2(x - width * 0.5, baseline), value, HORIZONTAL_ALIGNMENT_CENTER, width, fitted, color)


func _status() -> void:
	draw_rect(Rect2(0, 0, 1920, 125), Color("100c10"))
	draw_rect(Rect2(0, 121, 1920, 5), T.RED)
	draw_texture_rect(T.logo(), Rect2(66, 12, 96, 96), false)
	_text("DOJO HALL", 315, 79, 280, 58, T.PAPER, &"poster")
	if _drill == "shuttle":
		_text("FOOTWORK     %d / 4" % _step, 705, 75, 390, 38, T.PAPER_DIM)
		_text("Run to " + str(SIGNS[ROUTE[_step]]), 1185, 77, 480, 45, T.PAPER)
		_text("%.1f s" % _timer, 1690, 82, 285, 62, T.GOLD, &"num")
	elif _drill == "strikes":
		_text("STRIKES    %d / 5" % _step, 650, 76, 310, 39, T.PAPER)
		_text(_feedback, 1320, 47, 930, 28, T.PAPER, &"strong")
		draw_rect(Rect2(870, 69, 900, 22), T.LINE)
		draw_rect(Rect2(1203, 69, 234, 22), T.GOLD)
		draw_rect(Rect2(864 + 900 * _marker(), 59, 12, 42), T.PAPER)
	else:
		_text(_student, 692, 58, 375, 34, T.PAPER, &"strong")
		_text(_stage.to_upper(), 692, 94, 375, 25, T.GOLD, &"strong")
		_text("NEXT MISSION", 1175, 44, 465, 23, T.PAPER_DIM, &"strong")
		_text(_next_title, 1175, 89, 515, 37, T.PAPER)
		_text("%d / %d CLEARED" % [_cleared, _total], 1680, 62, 320, 32, T.PAPER)
		draw_rect(Rect2(1530, 80, 300, 7), T.LINE)
		draw_rect(Rect2(1530, 80, 300.0 * _cleared / maxi(1, _total), 7), T.GOLD)


func _sign(index: int, x: float, t: float) -> void:
	var selected := index == _near
	if _drill == "shuttle":
		selected = index == ROUTE[_step]
	var edge := T.PAPER if selected else T.PAPER_MUTE
	var panel := Rect2(x - 131, 423, 262, 60)
	draw_rect(panel.grow(3), Color(T.INK, 0.8))
	draw_rect(panel, T.RED if selected else Color(T.INK_3, 0.92))
	draw_rect(panel.grow(-4), edge, false, 1.5)
	_text(SIGNS[index], x, 464, 241, 32, T.PAPER)
	if selected:
		var tip := 510.0 + sin(t * 4.0) * 5.0
		draw_colored_polygon(PackedVector2Array([Vector2(x - 17, tip - 19), Vector2(x + 17, tip - 19),
			Vector2(x, tip)]), T.RED)
		draw_line(Vector2(x - 17, tip - 19), Vector2(x, tip), T.PAPER, 3.0, true)
		draw_line(Vector2(x, tip), Vector2(x + 17, tip - 19), T.PAPER, 3.0, true)


func _bench() -> void:
	# A low wooden bench with a stack of focus pads.
	for x: float in [165.0, 299.0]:
		draw_rect(Rect2(x, 697, 23, 64), Color("482426"))
		draw_rect(Rect2(x + 3, 697, 7, 62), Color("955033"))
	draw_texture_rect_region(_layers[4], Rect2(118, 667, 250, 44), Rect2(9, 9, 2398, 208))
	for i in 3:
		var pad := Rect2(179 + (i % 2) * 13, 640 - i * 28, 123, 24)
		draw_rect(pad.grow(3), T.INK_4)
		draw_rect(pad, T.RED_DEEP if i != 1 else T.INK_3)
		draw_rect(Rect2(pad.position, Vector2(123, 5)), T.RED_HOT if i != 1 else T.LINE)
		draw_rect(Rect2(pad.position + Vector2(75, 1), Vector2(14, 22)), T.PAPER_DIM)


func _notice_board() -> void:
	for x: float in [839.0, 1057.0]:
		draw_rect(Rect2(x, 568, 24, 195), Color("442024"))
		draw_rect(Rect2(x + 4, 564, 7, 197), Color("9c5836"))
	draw_rect(Rect2(813, 538, 294, 163), Color("421e20"))
	draw_rect(Rect2(820, 545, 280, 149), Color("a35b34"))
	draw_rect(Rect2(829, 554, 262, 130), Color("382128"))
	draw_texture_rect_region(_layers[4], Rect2(799, 522, 322, 36), Rect2(8, 8, 2400, 202))
	var papers := T.ui_art("panel_paper.webp")
	var first := mini(9, int(_cleared / 45.0) * 3)
	for i in 3:
		var page := Rect2(843 + 82 * i, 570, 69, 99)
		draw_texture_rect(papers, page, false)
		draw_circle(page.position + Vector2(35, 5), 4, T.RED_DEEP)
		_text("%02d" % (first + i + 1), page.get_center().x, 624, 54, 42, T.RED_DEEP, &"num")
		var ink := T.GOLD if _cleared >= (first + i + 1) * 15 else Color("805948")
		draw_rect(Rect2(page.position.x + 11, 636, 47, 3), ink)
		draw_rect(Rect2(page.position.x + 11, 644, 33, 3), ink)
		if _cleared >= (first + i + 1) * 15:
			Stars.star(self, Vector2(page.get_center().x, 712), 17, T.GOLD)


func _rack() -> void:
	for x: float in [1596.0, 1726.0]:
		draw_rect(Rect2(x, 547, 22, 212), Color("341c22"))
		draw_rect(Rect2(x + 3, 547, 6, 208), Color("834130"))
		draw_rect(Rect2(x - 17, 742, 56, 19), Color("381c1a"))
	for i in 3:
		var y := 576.0 + i * 55.0
		draw_rect(Rect2(1545, y, 251, 14), Color("3b1e22"))
		draw_rect(Rect2(1548, y + 2, 245, 5), Color("dda768"))
		draw_rect(Rect2(1560, y - 1, 58, 16), T.INK_4)
		for j in 6:
			draw_line(Vector2(1561 + j * 9, y), Vector2(1567 + j * 9, y + 13), T.RED, 3.0, true)
		draw_rect(Rect2(1618, y - 6, 7, 26), T.GOLD)
