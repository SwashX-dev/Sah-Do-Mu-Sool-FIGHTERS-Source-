extends Control
## Dialog with a title, text and buttons. Use App.confirm() or App.alert(). For custom content put a
## control in `content` before App.push_modal().

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const Panel2 := preload("res://UI/widgets/panel.gd")
const Patch := preload("res://UI/widgets/hangul_patch.gd")

signal answered(value: Variant)

var content: VBoxContainer = T.vbox(20)
var buttons: HBoxContainer = T.hbox(20)
var cancellable := true
var _first: Control = null
var _done := false
var _panel: Control


## buttons: [[text, value, kind], ..]. The last one is the cancel answer.
func setup(title: String, text: String, button_list: Array, width: float = 760.0) -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(T.INK, 0.78)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(shade)
	add_child(shade)
	var centre := CenterContainer.new()
	T.full(centre)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	var row := T.hbox(32)
	row.add_child(Patch.make(26))
	var col := T.vbox(20)
	col.custom_minimum_size.x = width
	row.add_child(col)
	if title != "":
		col.add_child(T.label(title, &"h1"))
	if text != "":
		col.add_child(T.paragraph(text, width))
	col.add_child(content)
	col.add_child(T.spacer(0, 8))
	col.add_child(buttons)
	for b: Array in button_list:
		var btn := Btn.make(String(b[0]), b[2] if b.size() > 2 else &"secondary", _answer.bind(b[1]))
		btn.custom_minimum_size.x = 200
		if b[1] is bool and not b[1]:
			btn.set(&"press_sound", &"back")
		buttons.add_child(btn)
		if _first == null:
			_first = btn
	_panel = Panel2.make(row, &"full", Vector2(48, 44))
	centre.add_child(_panel)


func _ready() -> void:
	if T.reduced_motion():
		return
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, T.FAST)


func first_focus() -> Control:
	return _first


func _answer(v: Variant) -> void:
	if _done:
		return
	_done = true
	answered.emit(v)


func cancel() -> void:
	if cancellable:
		AudioDirector.play_ui(&"back")
		_answer(false)
