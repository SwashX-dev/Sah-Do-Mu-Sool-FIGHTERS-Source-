extends "res://UI/widgets/screen.gd"
## The room votes on the next arena. Net keeps the count (Net.arena_vote()), this screen shows it.
## Choosing an arena votes for it, choosing it again confirms. It opens and closes with the vote.

const Grid := preload("res://UI/widgets/arena_grid.gd")
const Tile := preload("res://UI/widgets/arena_tile.gd")
const Reveal := preload("res://UI/widgets/arena_reveal.gd")
const Modal := preload("res://UI/widgets/modal.gd")
const Catalog := preload("res://Scripts/match/arena_catalog.gd")

const SIDE := 560.0
const HURRY := 5 ## seconds left when the clock turns red and ticks

## Back never returns to a vote that is over.
var keep_history := true
var _grid: Grid = null
var _side: VBoxContainer
var _clock: Label
var _count: Label
var _preview: Control
var _picture: Texture2D = null
var _name: Label
var _facts: Label
var _voters: Control
var _confirm: Button
var _pass: Button
var _reveal: Reveal = null
var _asking: Modal = null
var _looking := ""
var _seconds := -1
var _time := 0.0
var _left := false


func _ready() -> void:
	bg = &"menu"
	var head := header("Vote for an arena")
	_count = T.label("", &"body", T.PAPER_DIM)
	_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_count)
	_clock = T.label("", &"num_l")
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.custom_minimum_size.x = 90
	head.add_child(_clock)
	var row := T.hbox(40)
	row.name = "Row"
	body(0.0, 164.0).add_child(row)
	_side = T.vbox(12)
	_side.custom_minimum_size.x = SIDE
	# Keep the roster and preview caption readable over the sunlit menu floor.
	_side.draw.connect(func() -> void:
		var bounds := Rect2(Vector2.ZERO, _side.size).grow(10.0)
		_side.draw_rect(bounds, Color(T.INK_2, 0.96))
		_side.draw_rect(bounds, T.LINE, false, 2.0))
	_preview = Control.new()
	_preview.custom_minimum_size.y = 130
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_preview.draw.connect(_draw_preview)
	_side.add_child(_preview)
	_name = T.label("", &"h2")
	_name.clip_text = true
	_side.add_child(_name)
	_facts = T.paragraph("", SIDE, &"small")
	_side.add_child(_facts)
	_voters = Control.new()
	_voters.draw.connect(_draw_voters)
	_side.add_child(_voters)
	var buttons := T.hbox(12)
	_confirm = Btn.make("Confirm vote", &"primary", _toggle_confirm)
	_pass = Btn.make("No preference", &"secondary", func() -> void: _vote("", true))
	for b: Button in [_confirm, _pass]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.add_theme_font_size_override(&"font_size", mini(T.fs(&"button"), 34))
		buttons.add_child(b)
	_side.add_child(buttons)
	row.add_child(_side)
	footer([[&"nav", "Move"], [&"ui_accept", "Vote, again to confirm"], [&"menu_alt", "Confirm", _toggle_confirm], [&"menu_extra", "Favorite"], [&"menu_tab_next", "Filter"], [&"ui_cancel", "Leave the vote", App.back]])
	Net.arena_vote_changed.connect(func(_v: Dictionary) -> void: _refresh())
	Net.arena_vote_closed.connect(_on_closed)
	Net.lobby_changed.connect(func(_l: Dictionary) -> void: _refresh())
	Net.room_error.connect(_on_error)
	Net.peer_left.connect(_on_peer_left)


func enter(_args: Dictionary) -> void:
	var vote := Net.arena_vote()
	if vote.is_empty():
		_leave.call_deferred(&"lobby")
		return
	# Rules, chat or a slot editor may still be open from the lobby.
	App._close_room_dialogs()
	_grid = Grid.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var few: bool = vote.options.size() <= 6
	_grid.setup(vote.options, 2 if vote.options.size() in [2, 4] else (3 if few else 4), 300.0 if few else 196.0)
	_grid.recent = Net.lobby.get("recent", [])
	_grid.picked.connect(_on_picked)
	_grid.looked_at.connect(_look_at)
	var row := _side.get_parent()
	row.add_child(_grid)
	row.move_child(_grid, 0)
	_look_at(vote.options[0])
	_refresh()
	AudioDirector.play_ui(&"room_joined")
	if vote.result != "":
		_show_winner(vote)


func first_focus() -> Control:
	return _grid.first_focus() if _grid != null else _pass


func _me() -> int:
	return Net.local_slot()


func _look_at(id: String) -> void:
	if id == _looking:
		return
	_looking = id
	var tile := _grid.tile(id)
	_picture = tile.picture if tile != null and tile.picture != null else Catalog.thumbnail(Content, id)
	_name.text = Grid.name_of(id).to_upper()
	_facts.text = Grid.facts(id)
	_time = 0.0
	_preview.queue_redraw()


func _on_picked(id: String) -> void:
	var vote := Net.arena_vote()
	if vote.is_empty() or vote.result != "":
		return
	# The second press on the same arena confirms it. A third one changes nothing.
	_vote(id, vote.picks[_me()] == id)


func _vote(id: String, done: bool) -> void:
	if not Net.cast_arena_vote(id, done):
		if not Net.arena_vote().is_empty() and Net.arena_vote().result == "":
			App.toast("Your vote was not sent. Try again in a moment.", &"error")
		return
	if done:
		AudioDirector.play_ui(&"ready")


func _toggle_confirm() -> void:
	var vote := Net.arena_vote()
	if vote.is_empty() or vote.result != "":
		return
	if vote.done[_me()]:
		_vote(vote.picks[_me()], false)
	elif vote.picks[_me()] != "":
		_vote(vote.picks[_me()], true)
	elif _grid.focused() != "":
		_vote(_grid.focused(), true)


func _refresh() -> void:
	var vote := Net.arena_vote()
	var players: Array = Net.lobby.get("players", [])
	if _grid == null or vote.is_empty() or vote.picks.size() != players.size() or _me() >= players.size():
		return
	var by_arena := {}
	var humans := 0
	var done := 0
	for i in players.size():
		if players[i].get("kind", "human") == "cpu":
			continue
		humans += 1
		done += int(vote.done[i])
		if vote.picks[i] != "":
			by_arena.get_or_add(vote.picks[i], []).append([i, str(players[i].get("char", "")), vote.done[i]])
	for id: String in vote.options:
		var tile := _grid.tile(id)
		tile.votes = by_arena.get(id, [])
		tile.marked = vote.picks[_me()] == id
	_count.text = "%d of %d confirmed" % [done, humans]
	_confirm.text = "Change my vote" if vote.done[_me()] else "Confirm vote"
	_voters.custom_minimum_size.y = humans * _voter_height()
	_voters.queue_redraw()


func _voter_height() -> float:
	return maxf(44.0, T.fs(&"small") * 1.7)


func _draw_voters() -> void:
	var vote := Net.arena_vote()
	var players: Array = Net.lobby.get("players", [])
	if vote.is_empty() or vote.picks.size() != players.size():
		return
	var h := _voter_height()
	var font := T.style_font(&"small")
	var px := T.fs(&"small")
	var y := 0.0
	for i in players.size():
		var p: Dictionary = players[i]
		if p.get("kind", "human") == "cpu":
			continue
		Tile.badge(_voters, Rect2(0, y + (h - 38.0) * 0.5, 38, 38), i, str(p.get("char", "")), vote.done[i])
		var base := y + (h + font.get_ascent(px) - font.get_descent(px)) * 0.5
		var half := (_voters.size.x - 56.0) * 0.5
		var who := str(p.get("name", "Player")) + (" (you)" if i == _me() else "")
		_line(who, Vector2(54, base), half - 10.0, px, T.PAPER, HORIZONTAL_ALIGNMENT_LEFT)
		var state := "Choosing"
		if not bool(p.get("connected", true)):
			state = "Reconnecting"
		elif vote.picks[i] != "":
			state = Grid.name_of(vote.picks[i])
		elif vote.done[i]:
			state = "No preference"
		_line(state, Vector2(54.0 + half, base), half, px, T.PAPER if vote.done[i] else T.PAPER_MUTE, HORIZONTAL_ALIGNMENT_RIGHT)
		_voters.draw_line(Vector2(0, y + h - 1.0), Vector2(_voters.size.x, y + h - 1.0), T.LINE_SOFT, 1.0)
		y += h


func _line(text: String, at: Vector2, width: float, px: int, color: Color, align: HorizontalAlignment) -> void:
	var font := T.style_font(&"small")
	while px > 14 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	_voters.draw_string(font, at, text, align, width, px, color)


func _draw_preview() -> void:
	var r := Rect2(Vector2.ZERO, _preview.size)
	_preview.draw_rect(r, T.INK_3)
	Catalog.draw_preview(_preview, _picture, r, 0.0 if T.reduced_motion() else _time)
	_preview.draw_rect(r, T.LINE, false, 2.0)


func _process(delta: float) -> void:
	if _left or _grid == null:
		return
	var vote := Net.arena_vote()
	if vote.is_empty():
		# The start failed after the vote, or this screen came up too late.
		if Net.state in [Net.S.LOBBY, Net.S.WAITING] and not App._busy:
			_leave(&"lobby")
		return
	_time += delta
	if not T.reduced_motion():
		_preview.queue_redraw()
	var left := 0 if vote.result != "" else maxi(0, ceili((vote.ends_ms - Time.get_ticks_msec()) / 1000.0))
	if left != _seconds:
		_clock.text = str(left) if vote.result == "" else ""
		_clock.add_theme_color_override(&"font_color", T.RED_HOT if left <= HURRY else T.PAPER)
		if left <= HURRY and left > 0 and _seconds > left:
			AudioDirector.play_ui(&"move")
		_seconds = left


func _unhandled_input(e: InputEvent) -> void:
	if not App.is_blocked() and _reveal == null and e.is_action_pressed(&"menu_alt"):
		get_viewport().set_input_as_handled()
		_toggle_confirm()


func _on_closed(arena: String) -> void:
	if arena == "":
		if not _left:
			App.toast("The vote was stopped.")
		_leave(&"lobby")
	else:
		_show_winner(Net.arena_vote())


func _show_winner(vote: Dictionary) -> void:
	if _reveal != null or _grid == null:
		return
	_refresh()
	_grid.lock()
	for b: Button in [_confirm, _pass]:
		b.disabled = true
	_reveal = Reveal.new()
	_reveal.setup(vote.result, vote.tied, vote.picks.count(vote.result))
	add_child(_reveal)


func handle_back() -> bool:
	_ask_leave()
	return true


## Nobody can sit out a vote alone: without everybody ready there is no match.
func _ask_leave() -> void:
	if _asking != null or _left:
		return
	_asking = Modal.new()
	_asking.setup("Leave the vote?", "Going back to the lobby ends the vote for everybody. You can also choose No preference and let the others decide.",
		[["Keep voting", "stay", &"primary"], ["Back to the lobby", "lobby"], ["Leave room", "leave", &"ghost"]], 860)
	var modal := _asking
	App.push_modal(modal)
	var answer: Variant = await modal.answered
	App.close_modal(modal)
	_asking = null
	if _left:
		return
	if answer is String and answer == "lobby":
		if Net.is_host():
			Net.cancel_arena_vote()
		else:
			Net.set_ready(false)
	elif answer is String and answer == "leave":
		_left = true
		Net.leave_room()
		App.clear_history()
		App.goto(&"online")


func _leave(to: StringName, args: Dictionary = {}) -> void:
	if _left:
		return
	_left = true
	if Net.state == Net.S.OFFLINE and to == &"lobby":
		to = &"online"
	if to == &"online":
		App.clear_history()
	App.goto(to, args)


func _on_peer_left(_reason: String) -> void:
	if not _left:
		App.toast("A player left the room.")


func _on_error(kind: String, message: String) -> void:
	if _left:
		return
	if Net.state == Net.S.OFFLINE:
		App._close_room_dialogs()
		_leave(&"online", {"error": message, "kind": kind})
	else:
		App.toast(message, &"error")
