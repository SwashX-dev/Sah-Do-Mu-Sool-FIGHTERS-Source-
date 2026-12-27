extends HBoxContainer
## Coin icon with the balance. Counts up when the balance changes. Follows Economy unless live is false.

const T := preload("res://UI/theme/ui_theme.gd")

var live := true
var shown := 0
var _label: Label
var _icon: Control
var _tween: Tween = null


static func make(follow_balance: bool = true) -> HBoxContainer:
	var c: HBoxContainer = (load("res://UI/widgets/coin_counter.gd") as GDScript).new()
	c.set(&"live", follow_balance)
	return c


static func grouped(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(-3)
	return ("-" if n < 0 else "") + s + out


func _init() -> void:
	add_theme_constant_override(&"separation", 12)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_icon = Control.new()
	_icon.custom_minimum_size = Vector2(40, 40)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.draw.connect(_draw_coin)
	add_child(_icon)
	_label = T.label("0", &"num", T.GOLD)
	add_child(_label)
	if live:
		shown = Economy.coins()
		Economy.coins_changed.connect(func(balance: int, _delta: int) -> void: count_to(balance))
	_label.text = grouped(shown)


func set_amount(n: int) -> void:
	shown = n
	if _label != null:
		_label.text = grouped(n)


func count_to(n: int, seconds: float = 0.7) -> void:
	if _tween != null:
		_tween.kill()
	if T.reduced_motion() or not is_inside_tree():
		set_amount(n)
		return
	if n > shown:
		AudioDirector.play_ui(&"coin")
	_tween = create_tween()
	_tween.tween_method(func(v: float) -> void: set_amount(roundi(v)), float(shown), float(n), seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _draw_coin() -> void:
	var tex := T.ui_art("coin.webp")
	if tex != null:
		_icon.draw_texture_rect(tex, Rect2(Vector2.ZERO, Vector2(40, 40)), false)
		return
	var c := Vector2(20, 20)
	_icon.draw_circle(c, 19, T.GOLD_DEEP, true, -1.0, true)
	_icon.draw_circle(c, 17, T.GOLD, true, -1.0, true)
	_icon.draw_arc(c, 13, 0, TAU, 40, T.GOLD_DEEP, 1.5, true)
	# Square hole of an old Korean coin.
	_icon.draw_rect(Rect2(15, 15, 10, 10), T.INK_2)
	_icon.draw_rect(Rect2(15, 15, 10, 10), T.GOLD_DEEP, false, 2.0)
