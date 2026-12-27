extends Control
## Loading view shown on the ink while something large loads.

const T := preload("res://UI/theme/ui_theme.gd")
const Bar := preload("res://UI/widgets/progress_bar.gd")
const Lockup := preload("res://UI/widgets/title_lockup.gd")

var _bar: Bar


func _init() -> void:
	T.full(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = T.INK
	T.full(bg)
	add_child(bg)
	var v := T.vbox(20)
	v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	v.grow_vertical = Control.GROW_DIRECTION_BEGIN
	v.offset_left = T.MARGIN_X
	v.offset_bottom = -T.MARGIN_TOP
	v.add_child(Lockup.make(96))
	v.add_child(T.label("Loading", &"small", T.PAPER_DIM))
	_bar = Bar.new()
	v.add_child(_bar)
	add_child(v)


func set_progress(v: float) -> void:
	_bar.value = v
