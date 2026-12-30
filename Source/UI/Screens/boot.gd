extends "res://UI/widgets/screen.gd"
## First screen: loads the menus, checks for an update, and never blocks a player who is offline.

const Bar := preload("res://UI/widgets/progress_bar.gd")
const Lockup := preload("res://UI/widgets/title_lockup.gd")
const UpdatePrompt := preload("res://UI/widgets/update_prompt.gd")
const Dedication := preload("res://UI/Screens/dedication.gd")
const CHECK_LIMIT := 6.0
const PRELOAD: Array[String] = [
	"res://UI/Screens/title.tscn", "res://UI/Screens/menu.tscn", "res://UI/Screens/online.tscn", "res://UI/Screens/select.tscn",
]

var keep_history := true
var _status: Label
var _bar: Bar


func _ready() -> void:
	bg = &"dim"
	var v := T.vbox(22)
	v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	v.grow_vertical = Control.GROW_DIRECTION_BEGIN
	v.offset_left = T.MARGIN_X
	v.offset_bottom = -T.MARGIN_TOP
	v.add_child(Lockup.make(180))
	v.add_child(T.spacer(0, 6))
	_status = T.label("Loading", &"body", T.PAPER_DIM)
	v.add_child(_status)
	_bar = Bar.new()
	_bar.custom_minimum_size.x = 760
	v.add_child(_bar)
	add_child(v)


func enter(_args: Dictionary) -> void:
	_run.call_deferred()


func _run() -> void:
	if _args_skip():
		return
	if not OS.has_feature("web"):
		Updater.check()
	var todo: Array[String] = []
	for p in PRELOAD:
		if ResourceLoader.exists(p):
			ResourceLoader.load_threaded_request(p)
			todo.append(p)
	var held: Array[Resource] = []
	for i in todo.size():
		while ResourceLoader.load_threaded_get_status(todo[i]) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
		if ResourceLoader.load_threaded_get_status(todo[i]) == ResourceLoader.THREAD_LOAD_LOADED:
			held.append(ResourceLoader.load_threaded_get(todo[i]))
		_bar.value = float(i + 1) / todo.size()
	App.keep_loaded(held)
	if Updater.state == Updater.S.CHECKING:
		_status.text = "Checking for updates"
		_bar.value = -1.0
	var waited := 0.0
	while Updater.state == Updater.S.CHECKING and waited < CHECK_LIMIT:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_bar.value = 1.0
	if Updater.state == Updater.S.AVAILABLE or Updater.state == Updater.S.READY:
		await UpdatePrompt.open()
	if is_inside_tree():
		App.goto(&"dedication" if Dedication.first_visit() else &"title")


## Tests drive the router themselves.
func _args_skip() -> bool:
	return bool(App.get_meta(&"hold_boot", false))
