extends Node2D
## Menu-only sample of the fighter's own cast poses and equipped ultimate accent.
## Never start a match, play attack audio, or modify a player loadout to try a look.

const C := preload("res://Scripts/sim/sim_const.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const Accents := preload("res://Scripts/match/ultimate_expansion.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const T := preload("res://UI/theme/ui_theme.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")

var _sample := PackedInt64Array()
var _age := 0.0
var _length := 0
var _motion := false


func _init() -> void:
	_sample.resize(C.F.SIZE)
	_sample[C.F.FACING] = 1
	_sample[C.F.GROUNDED] = 1
	_sample[C.F.STAMINA] = 1000
	z_index = 6
	hide()
	set_process(false)


func start() -> void:
	var fighter := get_parent() as Fighter
	# Timed fields outlast their casting animation. Loop just the opening pose.
	_length = int(Sim.ULT_INTRO.get(fighter.char_id, Sim.ULT_DURATION.get(fighter.char_id, 60)))
	if fighter.char_id == "mason":
		_length = 30
	elif fighter.char_id == "nolan":
		_length = 42
	_motion = not Kit.reduced_motion()
	_age = 0.0 if _motion else float(_length) * 0.55
	fighter.play("idle")
	fighter.set_process(false)
	show()
	set_process(_motion)
	_process(0.0)


func stop() -> void:
	if not visible:
		return
	hide()
	set_process(false)
	var fighter := get_parent() as Fighter
	fighter.play("idle")
	# Clear the cast's lean and offset before returning to ordinary menu clips.
	if not fighter.bank.is_empty():
		fighter.frame(0.0, fighter.position, {}, 0.0)
	fighter.set_process(true)


func _process(delta: float) -> void:
	if not visible:
		return
	var fighter := get_parent() as Fighter
	if fighter.bank.is_empty():
		return
	_age = fmod(_age + delta * C.TICK_RATE, _length + 24.0)
	_sample[C.F.ULT_AGE] = int(_age)
	_sample[C.F.ULT_T] = maxi(0, _length - int(_age))
	_sample[C.F.ULT_STAGE] = 1
	fighter.tick(_sample, 0, {}, {})
	fighter.frame(delta, fighter.position, {}, 0.0)
	queue_redraw()


func _draw() -> void:
	var fighter := get_parent() as Fighter
	Accents.cosmetic(self, str(fighter.gear.get("effect", "")), Vector2.ZERO, fighter.height,
		_age, _sample[C.F.ULT_T], Kit.particles(), _motion, 0.4 if T.setting("reduce_flashing", false) else 1.0)
