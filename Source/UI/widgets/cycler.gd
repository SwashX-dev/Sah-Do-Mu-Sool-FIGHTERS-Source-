extends "res://UI/widgets/row.gd"
## Option row with arrows. options is an array of [value, text].
## const Cycler = preload("res://UI/widgets/cycler.gd"); Cycler.make("Stocks", [[3, "3"]], 3, callable)

var options: Array = []
var index := 0
var wrap := true


static func make(text: String, opts: Array, current: Variant, on_change: Callable = Callable()) -> Control:
	var s: Control = (load("res://UI/widgets/cycler.gd") as GDScript).new()
	s.set(&"label_text", text)
	s.set(&"options", opts)
	for i in opts.size():
		if typeof(opts[i][0]) == typeof(current) and opts[i][0] == current:
			s.set(&"index", i)
		elif (opts[i][0] is int or opts[i][0] is float) and (current is int or current is float) and is_equal_approx(float(opts[i][0]), float(current)):
			s.set(&"index", i)
	if on_change.is_valid():
		s.connect(&"value_changed", on_change)
	return s


func value() -> Variant:
	return options[index][0] if index < options.size() else null


## Selects a value without emitting value_changed.
func select(v: Variant) -> void:
	for i in options.size():
		if str(options[i][0]) == str(v):
			index = i
	queue_redraw()


func _step(dir: int) -> void:
	if options.size() < 2:
		return
	var next := index + dir
	next = posmod(next, options.size()) if wrap else clampi(next, 0, options.size() - 1)
	if next == index:
		return
	index = next
	AudioDirector.play_ui(&"move")
	value_changed.emit(value())
	queue_redraw()


func _value_label() -> String:
	return String(options[index][1]) if not options.is_empty() else ""


func _draw_value(r: Rect2, col: Color) -> void:
	if options.is_empty():
		return
	draw_text(_value_label(), Vector2(r.position.x + 40, 0), r.size.x - 80, HORIZONTAL_ALIGNMENT_CENTER, col)
	var arrow := T.PAPER if has_focus() else T.PAPER_MUTE
	if disabled or options.size() < 2:
		return
	draw_arrow(Vector2(r.position.x + 18, size.y * 0.5), -1, arrow)
	draw_arrow(Vector2(r.end.x - 18, size.y * 0.5), 1, arrow)
