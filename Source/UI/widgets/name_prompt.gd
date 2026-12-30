extends "res://UI/widgets/modal.gd"
## Username dialog, used on the first run and from the settings.

const Field := preload("res://UI/widgets/text_field.gd")
const LIMIT := 16

var _field: LineEdit
var _note: Label


## True in the first session while the profile still has its generated name ("Player" and digits).
static func needed() -> bool:
	return is_default() and String(Save.load_status) in ["new", "reset"]


static func is_default() -> bool:
	var n := Save.username()
	return n == "" or (n.begins_with("Player") and (n.length() == 6 or n.substr(6).is_valid_int()))


## Returns true when a name was saved.
static func open(first_run: bool = false) -> bool:
	var d: Control = (load("res://UI/widgets/name_prompt.gd") as GDScript).new()
	d.call(&"build", first_run)
	App.push_modal(d)
	var answer: Variant = await Signal(d, &"answered")
	App.close_modal(d)
	return answer == true


func build(first_run: bool) -> void:
	setup("Choose a username", "Other players see this name in online rooms. For your privacy, use a nickname instead of your real name.",
		[["Save", true, &"primary"], ["Keep " + Save.username(), false, &"secondary"]] if first_run else [["Save", true, &"primary"], ["Cancel", false, &"secondary"]], 720)
	_field = Field.make("Username", LIMIT, "" if is_default() else Save.username())
	_note = T.label("2–16 characters", &"small", T.PAPER_DIM)
	_field.accessibility_description = _note.text
	content.add_child(_field)
	content.add_child(_note)
	_field.connect(&"submitted", func(_t: String) -> void: _answer(true))
	_field.text_changed.connect(func(t: String) -> void: _set_note("%d / %d characters · Minimum 2" % [t.strip_edges().length(), LIMIT], false))


func first_focus() -> Control:
	_field.caret_column = _field.text.length()
	return _field


func _set_note(text: String, bad: bool) -> void:
	_note.text = text
	_field.accessibility_description = text
	_note.add_theme_color_override(&"font_color", T.PAPER if bad else T.PAPER_DIM)


func _answer(v: Variant) -> void:
	if v == true:
		var t := _field.text.strip_edges()
		if t.length() < 2:
			_set_note("Enter at least 2 characters.", true)
			AudioDirector.play_ui(&"error")
			_field.grab_focus()
			return
		Save.set_username(t)
	super(v)
