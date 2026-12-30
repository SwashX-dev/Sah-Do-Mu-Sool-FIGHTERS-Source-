extends RefCounted
## Per-view state only. The sprite bank, atlas, gear and animation dictionaries
## are shared by mirrors and by two players who may use the same base fighter.
const Look = preload("res://Scripts/story/custom_look.gd")
const Rig = preload("res://Scripts/match/custom_rig.gd")
var studio: Rig
const HAIR := ["natural", "swept", "spiked", "waves", "topknot", "cropped", "braid"]
const TRIM := ["natural", "cheek_tape", "war_paint", "stud", "headband", "glasses", "earrings"]
static var _sockets := {}

var rig_scale := Vector2.ONE
var _look := {}
var _enabled := false
var _poses := {}
var _last_anim := ""
var _last_index := -1
var _eye := Vector2.INF
var _tail := {}


func clear(view: Node2D) -> void:
	studio = null
	view._body.material = view._mat
	rig_scale = Vector2.ONE
	_look = {}
	_poses = {}
	_enabled = false
	_tail = {}
	_eye = Vector2.INF
	view._mat.set_shader_parameter(&"custom_enabled", false)


func apply(view: Node2D, data: Dictionary) -> void:
	var original := float(view.def.get("height_cm", 170))
	var cm: Variant = data.get("height_cm", original)
	view.height = float(cm) if Look.valid_size(cm) else original
	_look = data.get("look", {}).duplicate() if Look.valid(data.get("look", {})) else {}
	if Look.is_original(_look):
		_look = Look.normalized(_look)
		if studio == null:
			studio = Rig.new()
	else:
		studio = null
	view._body.material = view._studio_mat if studio != null else view._mat
	rig_scale = Vector2(Look.width_pct(_look) * 0.01, 1.0) * (view.height / original)
	# The dynamic tails and painted knot must be the same dye. Capture the
	# signature once so resetting a draft restores even a striped instructor belt.
	if _tail.is_empty():
		_tail = view.def.get("belt", {}).duplicate()
		_tail.color = _tail.get("tail", "#dcdce2" if view.char_id == "noel" else "#141418")
		_tail.edge = _tail.get("tail_edge", "#ffffff" if view.char_id == "noel" else "#3a3c46")
		_tail.dahn_bo_nim = view.char_id in ["gavin", "isaiah"]
	var belt := _tail.duplicate()
	var dye := Look.color(_look,"belt")
	if dye.a > 0.0:
		belt.color = dye.to_html(false)
		belt.edge = dye.lightened(0.22).to_html(false)
		belt.dahn_bo_nim = false
	view.belt.configure(belt, float(hash(view.char_id) % 100) * 0.07 + view.slot)
	equip(view, view.gear if studio != null and not view.gear.is_empty() else data.get("gear", view.gear))


func _color(key: String) -> Color:
	var palette: Dictionary = Look.PALETTES[key]
	return Color(palette[_look[key]]) if palette.has(_look.get(key)) else Color.TRANSPARENT


func _index(key: String) -> int:
	return maxi(0, Look.OPTIONS[key].find(_look.get(key, "natural")))


func equip(view: Node2D, gear: Dictionary) -> void:
	var mat: ShaderMaterial = view._mat
	if studio != null:
		studio.configure(_look,gear)
		_enabled = false
		mat.set_shader_parameter(&"custom_enabled", false)
		return
	var hair := maxi(0, HAIR.find(gear.get("hair", _look.get("hair", "natural"))))
	var accessory := maxi(0, TRIM.find(gear.get("accessory", _look.get("accessory", "natural"))))
	_enabled = hair != 0 or accessory != 0 or not _look.is_empty()
	mat.set_shader_parameter(&"custom_enabled", _enabled)
	if not _enabled:
		return
	if _sockets.is_empty():
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://Data/custom_sockets.json"))
		if saved is Dictionary:
			_sockets = saved
	_poses = _sockets.get(view.char_id, {})
	_last_index = -1
	_last_anim = ""
	mat.set_shader_parameter(&"custom_cut", Vector4(hair, _index("hair_length"), accessory, float(view.char_id == "noel")))
	mat.set_shader_parameter(&"custom_face", Vector4(_index("face"), _index("eyes"), _index("brows"), _index("proportions")))
	mat.set_shader_parameter(&"custom_uniform", _index("uniform"))
	for key: String in Look.PALETTES:
		mat.set_shader_parameter("custom_" + key, _color(key))


func frame(mat: ShaderMaterial, cur: Dictionary) -> void:
	if not _enabled:
		return
	var anim: String = cur.get("pose_id", "")
	var index: int = cur.get("pose_index", 0)
	if anim == _last_anim and index == _last_index:
		return
	_last_anim = anim
	_last_index = index
	var seq: Array = _poses.get(anim, [])
	var knot: Vector2 = cur.belt
	var shoulder := knot + Vector2.UP.rotated(cur.belt_rot) * 86.0
	var head := Vector4(0, 0, 0, 0)
	var axes := Vector4(1, 0, 0, 1)
	if index >= 0 and index < seq.size():
		var socket: Array = seq[index]
		shoulder = Vector2(socket[4], socket[5])
		if socket.size() == 7:
			var down := Vector2.DOWN.rotated(deg_to_rad(socket[2]))
			var side := down.orthogonal() * signf(socket[3])
			head = Vector4(socket[0], socket[1], absf(socket[3]), socket[6])
			axes = Vector4(side.x, side.y, down.x, down.y)
	mat.set_shader_parameter(&"custom_head", head)
	_eye = Vector2(head.x, head.y) if head.z > 0 else Vector2.INF
	mat.set_shader_parameter(&"custom_axes", axes)
	mat.set_shader_parameter(&"custom_spine", Vector4(knot.x, knot.y, shoulder.x, shoulder.y))


func eye_position(view: Node2D) -> Vector2:
	if studio != null:
		return studio.space * studio.eye
	if _enabled and _eye.is_finite():
		return view._xf * _eye
	return Vector2(6, -view.height * 0.81)
