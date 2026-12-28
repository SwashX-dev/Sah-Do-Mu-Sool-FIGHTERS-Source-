extends Control
## Living fighter preview. Feet stand on the bottom centre of the control. `zoom` is canvas px per world px,
## so two previews with the same zoom show the true height difference.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const VIEW_PATH := "res://Scripts/match/fighter_view.gd"
const STILL := 0.48

signal move_shown(text: String)

var zoom := 2.5: set = set_zoom
var facing := 1: set = set_facing
var locked := false
var tint := T.PAPER

var _char := ""
var _rarity := ""
var _view: Node2D = null
var _queue: Array[String] = []
var _wait := 0.0
var _pose := "guard"
var _pose_t := 0.0
var _clock := 0.0
var _cycle := -1
var _gear: Dictionary = {}
var _custom: Dictionary = {}
var equipment_mode := ""
var weapon_zoom_limit := 1.25


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_place)


func set_zoom(v: float) -> void:
	zoom = v
	_place()


func set_facing(v: int) -> void:
	facing = v
	_place()


func has_art() -> bool:
	return _view != null


static func art_ready(id: String) -> bool:
	var dir := str(Kit.content().call("character_dir", id))
	return not dir.is_empty() and ResourceLoader.exists(VIEW_PATH) and FileAccess.file_exists(dir.path_join("sprites/sprites.json"))


## `id` may be a roster key. `custom` is a build that is not saved here, such as a remote player's.
func show_fighter(id: String, rarity: String, is_locked := false, color := T.PAPER, gear: Dictionary = {}, custom: Dictionary = {}) -> void:
	tint = color
	if custom.is_empty():
		custom = Kit.custom_data(id)
	if not custom.is_empty():
		id = str(custom["base"])
		rarity = "standard"
		gear = custom.get("gear", {})
	var same_gear := gear == _gear and custom == _custom
	# A build changes height, colors and moves, so another one starts from a fresh figure.
	var same_build := custom == _custom
	_gear = gear.duplicate(true)
	_custom = custom.duplicate(true)
	if id == _char and rarity == _rarity and is_locked == locked and same_gear:
		return
	locked = is_locked
	_queue.clear()
	_wait = 0.0
	_cycle = -1
	move_shown.emit("")
	if id != _char or rarity != _rarity or not same_build:
		_char = id
		_rarity = rarity
		if _view != null:
			_view.hide()
			_view.queue_free()
			_view = null
		var script: GDScript = load(VIEW_PATH) as GDScript if id != "" and art_ready(id) else null
		if script != null and script.can_instantiate():
			_view = script.new() as Node2D
			add_child(_view)
			_view.call("setup", id, rarity)
			if _view.has_method("set_player_color"):
				_view.call("set_player_color", color)
	if _view != null:
		if _view.has_method("set_gear"):
			_view.call("set_gear", _gear)
		if not _custom.is_empty():
			_apply_custom()
		# The fighter's shader ignores modulate, so a locked fighter stands in no light, with a red edge.
		if locked:
			_view.call("set_light", Color(0.22, 0.19, 0.20), Color(T.RED_HOT, 0.88), Vector2(-0.7, -0.7), 0.6)
		else:
			_view.call("set_light", Color.WHITE, Color(1.0, 0.86, 0.62, 0.55), Vector2(-0.7, -0.7))
	_idle()
	_place()


func set_gear(gear: Dictionary) -> void:
	show_fighter(_char, _rarity, locked, tint, gear, _custom)


## The body plays the attacks of its chosen moveset.
func _apply_custom() -> void:
	if _view.has_method("set_custom"):
		_view.call("set_custom", _custom)
	var def: Dictionary = (_view.get("def") as Dictionary).duplicate()
	def["moves"] = _sheet().get("moves", {})
	_view.set("def", def)


## The shown fighter's sheet, with the moves, ultimate and height that belong to this build.
func _sheet() -> Dictionary:
	return Kit.custom_sheet(_custom) if not _custom.is_empty() else Kit.character(_char)


func world_height() -> float:
	return float(_sheet().get("height_cm", 170))


func _place() -> void:
	if _view != null:
		_view.position = Vector2(size.x * 0.5, size.y)
		var scale_factor := minf(zoom, weapon_zoom_limit) if is_wide() else zoom
		_view.scale = Vector2(scale_factor * float(facing), scale_factor)
		_view.set("floor_y", size.y)
	queue_redraw()


## Weapons and the wide ultimate effects need more room around the body, so they use a smaller scale.
func is_wide() -> bool:
	return equipment_mode in ["weapon", "ultimate"]


func _idle() -> void:
	_pose = "guard"
	equipment_mode = ""
	if _view != null:
		_view.call("play", "idle", true)
		_view.set_process(true)
		_place()


## Keep the combo first, then show the equipped pickup, specials, cast and finish.
func next_demo() -> String:
	if locked or _char == "":
		return ""
	var c := _sheet()
	var list: Array = c.get("ability_preview", Array(Kit.SPECIALS))
	_cycle = (_cycle + 1) % (list.size() + 4)
	if _cycle == 0:
		return play_combo()
	if _cycle == 1:
		return preview_equipment("weapon")
	if _cycle >= list.size() + 2:
		return preview_equipment("ultimate" if _cycle == list.size() + 2 else "victory")
	return play_move(str(list[_cycle - 2]))


func preview_equipment(mode: String, hold := false) -> String:
	if _view == null or locked:
		return ""
	_queue.clear()
	_idle()
	_wait = 0.0 if hold else 3.2
	equipment_mode = mode
	_place()
	var label := ""
	match mode:
		"stance":
			label = Kit.gear_name("animation", _gear.animation, _char) if _gear.has("animation") else "Stance"
		"weapon":
			_view.call("preview_weapon")
			label = Kit.gear_name("weapon", str(_gear.get("weapon", "")), _char)
		"ultimate":
			_view.call("preview_ultimate", str(_custom.get("ultimate", "")))
			if Kit.reduced_motion():
				# One still from the middle of the cast.
				_view.set_process(false)
				_view.call("_process", STILL)
			label = str(_sheet().get("ultimate", "Ultimate"))
		"victory":
			_view.call("play", "victory", true)
			label = Kit.gear_name("victory", _gear.victory, _char) if _gear.has("victory") else "Victory"
	move_shown.emit(label)
	return label


func play_combo() -> String:
	var c := _sheet()
	_idle()
	_queue.clear()
	for m: Variant in c.get("combo", ["light1", "light2", "light3"]):
		_queue.append(str(m))
	_wait = 0.0
	move_shown.emit("Three-hit combo")
	return "Three-hit combo"


func play_move(id: String) -> String:
	_idle()
	_queue = [id]
	_wait = 0.0
	var m: Dictionary = (_sheet().get("moves", {}) as Dictionary).get(id, {})
	var text := str(m.get("name", Kit.MOVE_LABELS.get(id, id)))
	move_shown.emit(text)
	return text


func victory() -> void:
	_queue.clear()
	_idle()
	if _view != null:
		_view.call("play", "victory", false)
	_wait = 9999.0


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_clock += delta
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0 and _queue.is_empty():
			_idle()
			move_shown.emit("")
	elif not _queue.is_empty():
		var id: String = _queue.pop_front()
		var m: Dictionary = (_sheet().get("moves", {}) as Dictionary).get(id, {})
		var ticks := int(m.get("total", 30))
		if not _queue.is_empty():
			# In a combo the next hit starts where the simulation would allow it.
			ticks = mini(ticks, int((m.get("cancel", {}) as Dictionary).get("from", ticks)) + 3)
		_wait = maxf(0.1, float(ticks) / 60.0)
		_pose = "kick" if id in ["light3", "heavy_side", "special_s", "air_f"] else ("rise" if id.ends_with("_u") or id.ends_with("_up") else "punch")
		_pose_t = _wait
		if _view != null:
			_view.call("play_move", id)
	if _view == null:
		queue_redraw()


func _draw() -> void:
	var feet := Vector2(size.x * 0.5, size.y)
	draw_set_transform(feet, 0.0, Vector2(1.0, 0.13))
	for i in 4:
		draw_circle(Vector2.ZERO, zoom * (30.0 + 9.0 * float(i)), Color(0, 0, 0, 0.2))
	draw_set_transform(Vector2.ZERO)
	if _view != null or _char == "":
		return
	var col := Color("151014") if locked else T.PAPER_DIM
	var belt := Color("151014") if locked else Color("171317")
	Kit.figure(self, feet, world_height() * zoom, float(facing), col, belt, _pose, sin(_clock * 2.2))
