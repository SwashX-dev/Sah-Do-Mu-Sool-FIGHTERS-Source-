extends "res://UI/widgets/screen.gd"
## A welcome shared by new and returning students. The acknowledgement is
## separate from the save so replaying it never writes to the player's career.

const Files := preload("res://Scripts/meta/user_files.gd")
const MARK := "community_welcome.seen"
const PAGES := [
	[
		"Sah Do Mu Sool: FIGHTERS is an independent passion project inspired by the students, instructors and friendships of Sah Do Mu Sul in O’Fallon, Missouri.",
		"It’s for everyone who made room in line for a new student, stayed to practice one more time or cheered for a training partner at a belt test.",
		"Those moments of dedication, discipline and perseverance make our dojang more than a martial arts school. We made this game to celebrate them."
	],
	[
		"Many fighters are inspired by real members of our community. Their moves, statistics, dialogue and relationships are fictional. They don’t describe anyone’s real skill, personality or friendships.",
		"We hope you’ll enjoy some friendly rivalry, share a laugh and treat each other with the same respect you bring to the mat.",
		"Thank you for playing, training and supporting one another.",
		"This is an independent fan project and is not an official Sah Do Mu Sul product."
	],
]

var keep_history := true
var _replay := false
var _page := 0
var _index: Label
var _copy: Label
var _reader: ScrollContainer
var _next: Button
var _prev: Button
var _leaving := false


static func first_visit() -> bool:
	return not Files.is_temporary() and not FileAccess.file_exists(Files.base() + MARK)


func _ready() -> void:
	bg = &"dim"
	var frame := T.hbox(0)
	T.full(frame)
	frame.offset_left = T.MARGIN_X
	frame.offset_right = -T.MARGIN_X
	frame.offset_top = T.MARGIN_TOP
	frame.offset_bottom = -T.MARGIN_TOP
	add_child(frame)
	var left := T.vbox(20)
	left.custom_minimum_size.x = 544
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	frame.add_child(left)
	var badge := TextureRect.new()
	badge.texture = preload("res://Assets/Branding/logo_official.png")
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.custom_minimum_size = Vector2(190, 190)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(badge)
	left.add_child(T.label("MADE FOR THE", &"h3", T.PAPER_DIM))
	var heading := T.label("SAH DO MU SUL\nCOMMUNITY", &"title")
	heading.add_theme_font_size_override("font_size", 76)
	left.add_child(heading)
	left.add_child(T.label("O’FALLON, MISSOURI", &"label", T.PAPER_DIM))
	var stripe := ColorRect.new()
	stripe.custom_minimum_size.x = 8
	stripe.color = T.RED
	frame.add_child(stripe)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", T.flat(Color("0e0b0ef2"), 64, 48))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.add_child(card)
	var column := T.vbox(28)
	card.add_child(column)
	_index = T.label("", &"h3", T.PAPER_DIM)
	column.add_child(_index)
	_copy = T.label("")
	_copy.add_theme_font_size_override("font_size", T.scaled(34))
	_copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reader = T.scroll(_copy)
	_reader.focus_mode = Control.FOCUS_ALL
	column.add_child(_reader)
	var bottom := T.hbox(22)
	column.add_child(bottom)
	_prev = Btn.make("Previous", &"secondary", _previous)
	bottom.add_child(_prev)
	bottom.add_child(T.grow())
	_next = Btn.make("Continue", &"primary", _advance)
	_next.custom_minimum_size = Vector2(296, 88)
	bottom.add_child(_next)


func enter(args: Dictionary) -> void:
	_replay = args.get("replay", false)
	AudioDirector.play_music(&"menu")
	_show_page()


func first_focus() -> Control:
	return _next


func _show_page() -> void:
	_index.text = "FROM OUR DOJANG     /     1 OF 2" if _page == 0 else "ON THE MAT TOGETHER     /     2 OF 2"
	_copy.text = "\n\n".join(PAGES[_page])
	_reader.scroll_vertical = 0
	_prev.visible = _page > 0
	_next.text = "Continue" if _page == 0 else ("Back to credits" if _replay else "To title screen")
	_next.grab_focus()
	if not T.reduced_motion():
		_copy.modulate.a = 0.35
		create_tween().tween_property(_copy, "modulate:a", 1.0, T.MED)


func _process(delta: float) -> void:
	var direction := Input.get_axis(&"ui_up", &"ui_down")
	if not App.is_blocked() and absf(direction) > 0.1:
		_reader.scroll_vertical += int(direction * 820 * delta)


func _previous() -> void:
	_page = 0
	_show_page()


func _advance() -> void:
	if _leaving or App.is_blocked():
		return
	if _page == 0:
		_page = 1
		_show_page()
	else:
		_finish()


func _finish() -> void:
	if _leaving:
		return
	_leaving = true
	if _replay:
		App.back()
	else:
		if not Files.write_atomic(Files.base() + MARK, "seen"):
			App.toast("This welcome may appear again. Check your storage.", &"error")
		App.goto(&"title")


func handle_back() -> bool:
	if _leaving:
		return false
	if _page == 1:
		_previous()
		return true
	if _replay:
		return false
	_finish()
	return true
