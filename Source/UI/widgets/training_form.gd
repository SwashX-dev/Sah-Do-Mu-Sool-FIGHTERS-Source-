extends VBoxContainer
## Training options as rows. Values live in App.training_options and reach a running match at once
## through match_view.set_training(key, value).

const Cycler := preload("res://UI/widgets/cycler.gd")
const ToggleRow := preload("res://UI/widgets/toggle.gd")


func _init() -> void:
	add_theme_constant_override(&"separation", 0)


func _ready() -> void:
	var o: Dictionary = App.training_options
	_cycle("dummy", "Opponent", [["stand", "Stands still"], ["jump", "Jumps"], ["block", "Blocks"], ["cpu", "Fights back"]], o)
	_cycle("difficulty", "Opponent level", [["easy", "Easy"], ["normal", "Normal"], ["hard", "Hard"], ["expert", "Expert"], ["nightmare", "Nightmare"]], o)
	_toggle("infinite_health", "Damage resets to 0%", o)
	_toggle("refill_ultimate", "Refill your ultimate after use", o)
	_toggle("hitboxes", "Show hit areas", o)
	_toggle("frame_data", "Show frame data", o)


func _cycle(key: String, text: String, options: Array, o: Dictionary) -> void:
	add_child(Cycler.make(text, options, o[key], func(v: Variant) -> void: App.set_training_option(key, v)))


func _toggle(key: String, text: String, o: Dictionary) -> void:
	add_child(ToggleRow.make(text, bool(o[key]), func(v: Variant) -> void: App.set_training_option(key, v)))
