extends Node2D
## Equipment is drawn in the same coordinate system as each painted pose.
## Fists are measured relative to the floor pivot, at 1 world unit per px.
## Stroke timing and endpoints come from the compiled move, including rarity,
## charge holds, repeat hits and the back half of a sweep.

const INK := Color("#17131c")
const GOLD := Color("#ffc777")
const STEEL := Color("#c1edff")
const SWORD_REACH := 60.0
const BURIED_REACH := 48.5
const BAMBOO_LENGTH := 185.0
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const Grips = preload("res://Scripts/match/weapon_grips.gd")
const Art = preload("res://Scripts/match/weapon_art.gd")
const WEAPON_LENGTHS := {
	"bamboo_staff": BAMBOO_LENGTH, "extended_bamboo": 238.0, "training_staff": 151.0,
	"wood_staff": 178.0, "reinforced": 192.0, "batons": 58.0, "practice_sword": 86.0,
	"dual_swords": 74.0, "steel_sword": 92.0, "spear": 214.0, "fans": 40.0,
	"training_cane": 98.0, "cane": 102.0, "short_bow": 104.0, "longbow": 158.0,
}
const SIGNATURE := {
	"kyle": "extended_bamboo", "noel": "training_staff", "kaden": "dual_swords",
	"jonathan": "batons", "jovanni": "steel_sword", "natalie": "spear",
	"annemarie": "fans", "younggeorge": "training_cane", "mastergeorge": "cane",
}
const CASTS := ["jovanni","natalie","annemarie","younggeorge","mastergeorge"]
const TRAILS := {"comet": Color("79dbff"), "firefly": Color("ffc25a"), "orchid": Color("d190ff")}
# The hands hold the ledge, salute or rest in these poses. The weapon is worn
# at the hip. Every other measured pose keeps it in the same hands.
const HANDS_BUSY := ["ledge", "ledge_climb", "victory", "defeat"]
const REACTIONS := ["hurt", "launch", "roll", "djump", "spotdodge", "airdodge", "down", "getup"]
# Matches MatchMarks.weapon: world offset and angle of each piece on the floor.
const FLOOR_SWORD := [Vector3(-27.0, -5.0, 0.0)]
const FLOOR_BATONS := [Vector3(8.0, -10.0, 0.08), Vector3(-8.0, -5.0, -0.08)]
const FLOOR := {
	"batons": FLOOR_BATONS, "practice_sword": FLOOR_SWORD,
	"steel_sword": [Vector3(-30,-7,0.03)], "spear": [Vector3(0,-7,0)],
	"fans": [Vector3(6,-13,0.18), Vector3(-29,-5,-0.22)],
	"cane": [Vector3(-33,-4,0)], "training_cane": [Vector3(-31,-4,0)],
	"short_bow": [Vector3(0,-23,-PI/2)], "longbow": [Vector3(0,-29,-PI/2)],
}
const SETTLE_RATE := 28.0
const JUMP_SUPPORT := {
	"kyle": Vector2(25,-147), "gavin": Vector2(6,-166),
	"isaiah": Vector2(7,-157), "noel": Vector2(-4,-144),
}
const GUARDS := {"kyle": -0.94, "gavin": -1.19, "isaiah": -0.52, "logan": -0.79, "noel": -0.69,
	"nolan": -0.77, "mason": -0.38, "owen": -0.63, "jonathan": -0.78,
	"jovanni": -0.71, "natalie": -0.49, "annemarie": -0.6, "younggeorge": -1.14, "mastergeorge": -0.93}
const LENGTH := {"kyle": 238.0, "noel": 151.0}
# The sprint drawings have both arms extended. Fit the shaft to the
# moving line between the palms instead of sweeping past the back fist.
const RUN_SUPPORT := {
	"kyle": [Vector2(-26,-87), Vector2(-21,-72), Vector2(-25,-85), Vector2(-21,-79), Vector2(-23,-77), Vector2(-24,-89)],
	"noel": [Vector2(-32,-84), Vector2(-28,-78), Vector2(-36,-94), Vector2(-36,-82), Vector2(-32,-79), Vector2(-35,-83)],
	"gavin": [Vector2(-42,-95), Vector2(-33,-84), Vector2(-29,-93), Vector2(-30,-93), Vector2(-31,-88), Vector2(-25,-97)],
	"isaiah": [Vector2(-31,-82), Vector2(-11,-74), Vector2(-28,-85), Vector2(-29,-79), Vector2(-28,-86), Vector2(-36,-93)],
	"logan": [Vector2(-26,-88), Vector2(-25,-79), Vector2(-21,-76), Vector2(-29,-86), Vector2(-29,-84), Vector2(-26,-86)],
}
const KYLE := {
	"idle": [Vector2(18,-111), Vector2(19,-116), Vector2(20,-117), Vector2(18,-114), Vector2(16,-100), Vector2(17,-100)],
	"walk": [Vector2(21,-111), Vector2(23,-111), Vector2(20,-112), Vector2(20,-111), Vector2(25,-113), Vector2(21,-114)],
	"run": [Vector2(52,-101), Vector2(41,-84), Vector2(42,-117), Vector2(60,-99), Vector2(33,-96), Vector2(38,-116)],
	"crouch": [Vector2(26,-82)], "block": [Vector2(14,-117), Vector2(19,-105)],
	"jump": [Vector2(-37,-55), Vector2(37,-140), Vector2(26,-123), Vector2(48,-95)],
	"fall": [Vector2(53,-94), Vector2(54,-119)], "land": [Vector2(-39,-54), Vector2(26,-92)],
	"light1": [Vector2(5,-103), Vector2(68,-114), Vector2(19,-111)],
	"light2": [Vector2(28,-111), Vector2(62,-114), Vector2(28,-113)],
	"grab": [Vector2(59,-121), Vector2(74,-92), Vector2(58,-96)],
	"light_up": [Vector2(29,-51), Vector2(48,-142), Vector2(30,-147), Vector2(18,-112)],
	"light_down": [Vector2(19,-86), Vector2(-34,-5), Vector2(-39,-30), Vector2(28,-101)],
	"throw_u": [Vector2(30,-27), Vector2(19,-89), Vector2(29,-140)],
	"throw_f": [Vector2(7,-127), Vector2(49,-57), Vector2(42,-57)],
	"air_n": [Vector2(22,-106), Vector2(-15,-100), Vector2(59,-100), Vector2(31,-115)],
	"air_f": [Vector2(21,-112), Vector2(23,-112), Vector2(23,-111), Vector2(28,-118)],
	"air_b": [Vector2(-29,-107), Vector2(38,-112), Vector2(33,-109), Vector2(24,-117)],
	"air_u": [Vector2(8,-102), Vector2(54,-31), Vector2(44,-46), Vector2(26,-114)],
	"air_d": [Vector2(25,-105), Vector2(64,-89), Vector2(36,-97), Vector2(36,-106)],
}
const NOEL := {
	"idle": [Vector2(24,-116), Vector2(24,-120), Vector2(23,-122), Vector2(22,-126), Vector2(24,-115), Vector2(24,-110)],
	"walk": [Vector2(26,-118), Vector2(25,-117), Vector2(25,-118), Vector2(26,-117), Vector2(27,-117), Vector2(25,-117)],
	"run": [Vector2(51,-100), Vector2(51,-95), Vector2(62,-112), Vector2(46,-113), Vector2(48,-109), Vector2(46,-118)],
	"crouch": [Vector2(22,-92)], "block": [Vector2(37,-123), Vector2(24,-116)],
	"jump": [Vector2(-36,-57), Vector2(22,-138), Vector2(31,-111), Vector2(45,-110)],
	"fall": [Vector2(45,-99), Vector2(51,-99)], "land": [Vector2(51,-66), Vector2(40,-100)],
	"light1": [Vector2(39,-128), Vector2(71,-126), Vector2(40,-117)],
	"light2": [Vector2(38,-122), Vector2(67,-124), Vector2(34,-121)],
	"grab": [Vector2(85,-111), Vector2(90,-113), Vector2(34,-79)],
	"light_up": [Vector2(30,-109), Vector2(22,-150), Vector2(27,-163), Vector2(24,-115)],
	"light_down": [Vector2(6,-91), Vector2(15,-90), Vector2(19,-90), Vector2(26,-118)],
	"throw_u": [Vector2(21,-33), Vector2(35,-124), Vector2(46,-157)],
	"air_n": [Vector2(31,-114), Vector2(23,-112), Vector2(19,-102), Vector2(30,-111)],
	"air_f": [Vector2(38,-108), Vector2(82,-115), Vector2(75,-74), Vector2(37,-111)],
	"air_b": [Vector2(-49,-77), Vector2(-35,-120), Vector2(-46,-116), Vector2(25,-116)],
	"air_u": [Vector2(39,-71), Vector2(14,-169), Vector2(40,-160), Vector2(33,-109)],
	"air_d": [Vector2(30,-114), Vector2(75,-88), Vector2(31,-110), Vector2(30,-114)],
}
const ISAIAH := {
	"idle": [Vector2(17,-122), Vector2(18,-125), Vector2(19,-129), Vector2(37,-94), Vector2(32,-99), Vector2(18,-117)],
	"walk": [Vector2(25,-111), Vector2(31,-109), Vector2(31,-113), Vector2(32,-114), Vector2(32,-110), Vector2(30,-113)],
	"run": [Vector2(49,-101), Vector2(47,-100), Vector2(54,-116), Vector2(53,-119), Vector2(50,-115), Vector2(52,-110)],
	"crouch": [Vector2(19,-96)], "block": [Vector2(16,-126), Vector2(18,-124)],
	"jump": [Vector2(-46,-81), Vector2(17,-154), Vector2(41,-97), Vector2(47,-118)],
	"fall": [Vector2(49,-114), Vector2(45,-128)], "land": [Vector2(14,-10), Vector2(40,-82)],
	"light1": [Vector2(46,-116), Vector2(79,-117), Vector2(10,-93)],
	"grab": [Vector2(56,-120), Vector2(69,-114), Vector2(50,-94)],
	"light_down": [Vector2(-6,-61), Vector2(-2,-55), Vector2(14,-7), Vector2(25,-101)],
	"throw_f": [Vector2(38,-106), Vector2(-29,-108), Vector2(60,-43)],
	"throw_u": [Vector2(50,-63), Vector2(51,-132), Vector2(45,-146)],
	"air_n": [Vector2(23,-114), Vector2(50,-102), Vector2(37,-96), Vector2(39,-101)],
	"air_f": [Vector2(13,-105), Vector2(53,-107), Vector2(27,-102), Vector2(57,-89)],
	"air_b": [Vector2(-31,-109), Vector2(37,-73), Vector2(35,-75), Vector2(25,-106)],
	"air_u": [Vector2(7,-120), Vector2(30,-79), Vector2(58,-66), Vector2(51,-62)],
	"air_d": [Vector2(26,-107), Vector2(27,-116), Vector2(53,-102), Vector2(53,-86)],
}
const LOGAN := {
	"idle": [Vector2(32,-114), Vector2(34,-122), Vector2(35,-129), Vector2(35,-127), Vector2(34,-114), Vector2(28,-111)],
	"walk": [Vector2(45,-118), Vector2(46,-116), Vector2(48,-116), Vector2(44,-117), Vector2(45,-114), Vector2(44,-116)],
	"run": [Vector2(52,-110), Vector2(52,-99), Vector2(36,-74), Vector2(47,-110), Vector2(55,-98), Vector2(57,-114)],
	"crouch": [Vector2(28,-97)], "block": [Vector2(19,-135), Vector2(31,-111)],
	"jump": [Vector2(-27,-67), Vector2(39,-128), Vector2(35,-129), Vector2(46,-100)],
	"fall": [Vector2(62,-112), Vector2(57,-116)], "land": [Vector2(-41,-73), Vector2(33,-99)],
	"light1": [Vector2(14,-100), Vector2(80,-121), Vector2(24,-110)],
	"grab": [Vector2(71,-120), Vector2(79,-110), Vector2(56,-97)],
	"light_down": [Vector2(54,-39), Vector2(63,-49), Vector2(60,-51), Vector2(33,-115)],
	"throw_u": [Vector2(48,-45), Vector2(35,-124), Vector2(38,-159)],
	"air_n": [Vector2(27,-109), Vector2(68,-113), Vector2(58,-91), Vector2(65,-100)],
	"air_f": [Vector2(26,-116), Vector2(17,-114), Vector2(21,-116), Vector2(24,-112)],
	"air_b": [Vector2(26,-113), Vector2(31,-110), Vector2(31,-110), Vector2(36,-110)],
	"air_u": [Vector2(27,-109), Vector2(0,-102), Vector2(-10,-81), Vector2(38,-101)],
	"air_d": [Vector2(55,-113), Vector2(27,-111), Vector2(46,-76), Vector2(49,-77)],
}
const GAVIN := {
	"idle": [Vector2(14,-129), Vector2(13,-133), Vector2(13,-136), Vector2(16,-131), Vector2(14,-126), Vector2(15,-125)],
	"walk": [Vector2(19,-123), Vector2(20,-127), Vector2(21,-131), Vector2(22,-129), Vector2(21,-128), Vector2(23,-128)],
	"run": [Vector2(47,-119), Vector2(47,-105), Vector2(54,-122), Vector2(54,-119), Vector2(45,-105), Vector2(49,-122)],
	"crouch": [Vector2(20,-110)], "block": [Vector2(24,-137), Vector2(36,-124)],
	"jump": [Vector2(-44,-84), Vector2(19,-162), Vector2(36,-110), Vector2(51,-127)],
	"fall": [Vector2(52,-121), Vector2(48,-132)], "land": [Vector2(13,-11), Vector2(33,-105)],
	"light1": [Vector2(26,-129), Vector2(64,-128), Vector2(20,-127)],
	"grab": [Vector2(65,-130), Vector2(80,-121), Vector2(24,-109)],
	"light_down": [Vector2(27,-121), Vector2(61,-77), Vector2(39,-96), Vector2(23,-129)],
	"throw_f": [Vector2(36,-118), Vector2(29,-110), Vector2(72,-64)],
	"throw_u": [Vector2(54,-87), Vector2(36,-127), Vector2(37,-161)],
	"air_n": [Vector2(56,-98), Vector2(30,-112), Vector2(43,-112), Vector2(61,-98)],
	"air_f": [Vector2(18,-114), Vector2(18,-113), Vector2(37,-106), Vector2(25,-124)],
	"air_b": [Vector2(17,-103), Vector2(19,-105), Vector2(35,-99), Vector2(26,-127)],
	"air_u": [Vector2(9,-114), Vector2(11,-113), Vector2(42,-111), Vector2(58,-111)],
	"air_d": [Vector2(27,-111), Vector2(59,-86), Vector2(61,-53), Vector2(73,-76)],
}
# Lead hand and trailing hand, one blade each. Airborne and turned frames
# retain their own sockets instead of assuming an upright torso.
const KADEN := {
	"idle": [Vector4(16,-140,-9,-138), Vector4(23,-143,-10,-140), Vector4(23,-146,-10,-143), Vector4(23,-137,0,-134), Vector4(18,-129,-2,-126), Vector4(19,-134,-3,-135)],
	"walk": [Vector4(21,-129,5,-126), Vector4(27,-130,16,-127), Vector4(27,-134,15,-131), Vector4(23,-131,12,-127), Vector4(29,-132,19,-128), Vector4(32,-135,21,-131)],
	"run": [Vector4(48,-119,-46,-85), Vector4(50,-106,-34,-83), Vector4(50,-135,-31,-90), Vector4(58,-117,-36,-85), Vector4(54,-105,-31,-79), Vector4(51,-137,-33,-95)],
	"crouch": [Vector4(22,-115,-3,-111)], "block": [Vector4(18,-144,-15,-143), Vector4(20,-143,9,-143)],
	"jump": [Vector4(-49,-95,-52,-79), Vector4(19,-164,7,-167), Vector4(45,-120,16,-122), Vector4(55,-121,-55,-127)],
	"fall": [Vector4(56,-121,-55,-121), Vector4(54,-132,-50,-130)], "land": [Vector4(15,-12,-8,-10), Vector4(46,-94,16,-87)],
	"light1": [Vector4(29,-135,3,-123), Vector4(93,-133,12,-127), Vector4(41,-128,-4,-127)],
	"grab": [Vector4(62,-136,-4,-134), Vector4(76,-127,7,-115), Vector4(52,-109,7,-110)],
	"hold": [Vector4(75,-135,-11,-112)],
	"throw_f": [Vector4(44,-120,24,-121), Vector4(-15,-134,-32,-124), Vector4(69,-50,47,-46)],
	"throw_u": [Vector4(50,-72,13,-70), Vector4(52,-153,34,-158), Vector4(46,-171,31,-176)],
	"light_down": [Vector4(72,-98,1,-94), Vector4(68,-74,-39,-7), Vector4(54,-88,-25,-6), Vector4(44,-114,-12,-105)],
	"air_n": [Vector4(52,-112,-29,-97), Vector4(56,-122,-37,-88), Vector4(19,-125,-24,-103), Vector4(40,-131,22,-129)],
	"air_f": [Vector4(6,-128,-18,-113), Vector4(23,-117,-31,-102), Vector4(17,-129,-13,-115), Vector4(29,-126,2,-115)],
	"air_b": [Vector4(37,-74,-39,-71), Vector4(47,-108,7,-110), Vector4(35,-70,-28,-117), Vector4(34,-126,8,-121)],
	"air_u": [Vector4(12,-130,-48,-65), Vector4(-9,-65,-23,-115), Vector4(58,-75,46,-76), Vector4(29,-122,1,-120)],
	"air_d": [Vector4(43,-88,-5,-119), Vector4(72,-109,-56,-120), Vector4(58,-97,-30,-88), Vector4(32,-120,2,-119)],
	"special_s": [Vector4(108,-104,96,-99), Vector4(10,-8,-20,-7), Vector4(-5,-6,-19,-8), Vector4(50,-5,40,-11), Vector4(77,-85,63,-77), Vector4(73,-13,-30,-84)],
}

var lean := 0.0
var drive := 0.0
var _id := ""
var _height := 0.0
var _dual := false
var _length := 0.0
var _guard := 0.0
var _stowed := false
var _action := ""
var _far_side := false
var _grip := [Vector2.ZERO, Vector2.ZERO]
var _painted_grip: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _pose: Dictionary
var _ppu := 1.0
var _pickup_weight := 1.0
var _lifting := false
var _two_handed := false
var _angle := [0.0, 0.0]
var _tip := [0.0, 0.0]
var _active := [false, false]
var _history: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]
var _ages: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var _previous := ""
var _last_t := 0.0
var _face := 0.0
var _origin := Vector2.ZERO
var _gear: Dictionary = {}
var _bank: Dictionary = {}
var _weapon_id := ""
var _skin := ""
var _short := false
var _pose_key := ""
var _last_key := ""
var _was_stowed := false
var _settled := false
var _seed_painted := false
var _last_grip := [Vector2.ZERO, Vector2.ZERO]
var _last_angle := [0.0, 0.0]
var _last_tip := [0.0, 0.0]
var _grip_slack := [Vector2.ZERO, Vector2.ZERO]
var _angle_slack := [0.0, 0.0]
var _tip_slack := [0.0, 0.0]
var _flip := [1.0, 1.0]
var _on_floor := false
var _loadout_id := ""
var _cast := ""
var _cast_age := 0.0
var _bow := false
var _aim := 0.0
var _pull := 0.0
var _nocked := false
var _limb_strike := false
var _fan := [0.0, 0.0]
var _wave := 0.0
var _flourish := false
var _hook := false
var _was_hook := false
var _was_limb := false
var _planted := false
var _bend := false
var _pose_cache: Dictionary = {}
var _knuckles: Node2D


func _ready() -> void:
	# The weapon uses stage lighting only. The small strip of fingers above
	# it must also inherit the body's costume, skin tone, flash and rim.
	_knuckles = Node2D.new()
	_knuckles.draw.connect(_draw_knuckles)
	add_child(_knuckles)
	var fighter := get_parent()
	if fighter != null and "_mat" in fighter:
		_knuckles.material = fighter.get("_mat")


func configure(id: String, height: float) -> void:
	_id = id
	_height = height
	_guard = GUARDS.get(id, -0.92)
	_pose = {}
	_bank = {}
	_cast = ""
	_aim = 0.0
	_pose_cache.clear()
	configure_gear({})
	visible = false
	clear_trails()


func configure_gear(gear: Dictionary) -> void:
	_gear = gear.duplicate(true)
	_skin = Skins.valid_skin(_gear.get("skin", ""))
	set_loadout("")
	clear_trails()
	queue_redraw()


static func resolve_id(id: String, gear: Dictionary) -> String:
	var chosen := str(gear.get("weapon", ""))
	return chosen if WEAPON_LENGTHS.has(chosen) else SIGNATURE.get(id, "bamboo_staff")


func set_loadout(id: String) -> void:
	_loadout_id = id if WEAPON_LENGTHS.has(id) else resolve_id(_id, _gear)
	if _cast.is_empty():
		_equip(_loadout_id)


func loadout_id() -> String:
	return _loadout_id


func set_ultimate(id: String, age: float) -> void:
	_cast_age = age
	_cast = id if id in CASTS and (id != "younggeorge" or age >= 90.0) else ""
	_equip(SIGNATURE[_cast] if _cast != "" else _loadout_id)


func _equip(id: String) -> void:
	if id == _weapon_id:
		return
	_weapon_id = id
	_bow = id in ["short_bow", "longbow"]
	_dual = id in ["dual_swords", "batons", "fans"]
	_short = _dual or _bow or id in ["practice_sword", "steel_sword", "training_cane", "cane"]
	_length = WEAPON_LENGTHS[id]
	_pose_cache.clear()
	clear_trails()


func configure_frames(bank: Dictionary) -> void:
	_bank = bank
	_pose_cache.clear()


func carries_batons() -> bool:
	return _weapon_id == "batons"


func carries_staff() -> bool:
	return not _short


func uses_painted_poses() -> bool:
	if _id == "jonathan":
		# Older art has a single long staff. Never double it up with the
		# new short sticks or use new painted batons for a staff purchase.
		var frames: Array = _bank.get("anims", {}).get("armed", [])
		if frames.is_empty():
			return false
		var style := str(frames[0].get("weapon_style",""))
		return (style == "batons" and _weapon_id == "batons") or (style == "staff" and _weapon_id == "bamboo_staff")
	return _weapon_id == SIGNATURE.get(_id, "bamboo_staff")


func is_dual_swords() -> bool:
	return _weapon_id == "dual_swords"


func set_aim(extra_tilt: float) -> void:
	_aim = extra_tilt


func pickup_pose(age: int) -> Dictionary:
	if age < 3:
		return {"anim": "crouch", "index": 0}
	if age < 7:
		return {"anim": "throw_u" if _id in ["kyle","noel","jonathan"] else "land", "index": 0}
	return {"anim": "land", "index": 1}


func draw_pose(anim: String, frame: int, move: Dictionary = {}, t: float = 0.0) -> Dictionary:
	var extra: Dictionary = move.get("extra", {})
	var normal := {"anim": anim, "index": frame}
	if not _cast.is_empty() or extra.get("weapon_action", "") == "":
		return normal
	if _bow and _drawing(extra,t):
		var release := _release(extra)
		if t < 1 or t > release + 5:
			return normal
		# Keep the same planted stance while steering, including a charge hold.
		var angle := _shot_angle(extra) - _aim
		var key := roundi(rad_to_deg(angle))
		if not _pose_cache.has(key):
			_pose_cache[key] = Grips.archery(_id, _bank, angle, _length)
		return _pose_cache[key]
	# A low kick leaves both fists too high for the short weapons. Use the
	# kneeling chamber on those individual drawings for the striking phase.
	if frame == 1 and _id == "jovanni" and anim == "air_u" and _short:
		return {"anim":"air_u","index":0}
	if frame == 1 and _id == "mastergeorge" and anim == "air_d" and _short:
		return {"anim":"air_d","index":2}
	if frame == 1 and _id == "mastergeorge" and anim == "air_b" and _weapon_id == "extended_bamboo":
		return {"anim":"air_b","index":0}
	if frame == 1 and _id == "isaiah" and anim == "light_down" and _weapon_id in ["extended_bamboo","training_staff"]:
		return {"anim":"land","index":0}
	if frame == 1 and _weapon_id == "dual_swords" and anim == "light_down":
		if _id == "gavin":
			return {"anim":"land","index":0}
		if _id in ["nolan","owen"] or (_id == "mason" and move.get("id") == "weapon_light_down"):
			return {"anim":"throw_u","index":0}
	if frame == 1 and _short and extra.get("weapon_action") in ["sweep","dive"]:
		var hands := Grips.sample(_id,anim,frame,_bank)
		var hits: Array = move.get("hits",[])
		if hands.size() == 2 and not hits.is_empty():
			var top := float(hits[0].box[1])
			var palm_y := maxf(hands[0].y,hands[1].y) if _dual else hands[0].y
			if palm_y + _short_reach() < top+1:
				if anim == "light_down":
					return {"anim":"crouch" if _id == "mason" else "throw_u","index":0}
				if anim == "air_d":
					return {"anim":"air_n","index":1}
	return normal


func bends_arms() -> bool:
	return _bend and not _stowed


func draw_arms(ci: CanvasItem, xf: Transform2D, alpha: float) -> void:
	Grips.draw_arms(ci, xf, alpha, _pose, _ppu, _painted_grip, _grip)


static func apply_skin(character_id: String, gear: Dictionary, frame: Dictionary) -> Dictionary:
	return Skins.apply_skin(character_id, gear, frame)


## The view calls this while a painted pose replaces the weapon, so the next
## drawn frame must not ease from wherever the weapon was before that.
func clear_trails() -> void:
	_settled = false
	_seed_painted = true
	_clear_history()


func _clear_history() -> void:
	for i in 2:
		_history[i].clear()
		_ages[i].clear()


# Use the exact same falloff on the painted forearm and on the grip.
static func arm_offset(swing: Vector2, p: Vector2, height: float) -> Vector2:
	var hand := smoothstep(0.15, 0.26, absf(p.x) / height)
	var sleeve := smoothstep(0.37, 0.50, -p.y / height) * (1.0 - smoothstep(0.69, 0.78, -p.y / height))
	return swing * hand * sleeve * signf(p.x)


func pump_arms(swing: Vector2) -> void:
	for i in (2 if _dual or _two_handed else 1):
		_grip[i] += arm_offset(swing, _grip[i], _height)
	if _two_handed:
		_fit_staff()


func _fit_staff() -> void:
	var span: Vector2 = _grip[0] - _grip[1]
	_angle[0] = span.angle()
	_tip[0] = (_length - span.length()) * 0.5
	if _weapon_id == "spear":
		_tip[0] = maxf(36.0, minf(_tip[0]+20, _length-span.length()-9))


func _hands(anim: String, frame: int) -> void:
	var poses: Dictionary = {}
	match _id:
		"kaden": poses = KADEN
		"kyle": poses = KYLE
		"noel": poses = NOEL
		"isaiah": poses = ISAIAH
		"logan": poses = LOGAN
		"gavin": poses = GAVIN
	var measured := Grips.sample(_id, anim, frame, _bank)
	var sequence: Array = _bank.get("anims", {}).get(anim, [])
	var explicit: bool = not sequence.is_empty() and sequence[posmod(frame, sequence.size())].has("weapon_grips")
	if not measured.is_empty() and (explicit or not uses_painted_poses() or _cast != "" or _id in CASTS):
		_grip[0] = measured[0]
		_grip[1] = measured[1] if measured.size() > 1 else measured[0] + Vector2(-14.0, 6.0)
		return
	var keys: Array = poses.get(anim, [])
	if keys.is_empty():
		if measured.is_empty() or not (explicit or Grips.verified(_id, anim)):
			_stowed = true
		else:
			_grip[0] = measured[0]
			_grip[1] = measured[1] if measured.size() > 1 else measured[0] + Vector2(-14.0, 6.0)
		return
	var i := posmod(frame, keys.size())
	if keys[i] is Vector4:
		var pair: Vector4 = keys[i]
		var s := _height / 186.0
		_grip[0] = Vector2(pair.x, pair.y) * s
		_grip[1] = Vector2(pair.z, pair.w) * s
	else:
		_grip[0] = keys[i]
		_grip[1] = measured[1] if measured.size() > 1 else _grip[0] + Vector2(-14.0, 6.0)


func sample(move: Dictionary, t: float, anim: String, frame: int, stage: int, time: float, lifting: bool = false) -> void:
	var move_id := str(move.get("id", ""))
	var hits: Array = move.get("hits", [])
	var extra: Dictionary = move.get("extra", {})
	_lifting = lifting
	_action = str(extra.get("weapon_action", "")) if not lifting and (_bow or not hits.is_empty()) else ""
	_pull = 0.0
	_nocked = false
	_planted = false
	_limb_strike = _bow and not hits.is_empty() and not _drawing(extra,t) and not lifting
	if _bow and _drawing(extra,t):
		_action = "shoot"
	_fan.fill(0.0)
	_wave = time * 5.0 if _action.is_empty() else t * 0.43
	_flourish = extra.get("flourish", false)
	_hook = extra.get("hook", false) and _weapon_id in ["cane","training_cane"]
	_bend = false
	# The near wrist stays visible over the shaft. Only turn the weapon
	# behind the body on drawings where the arm is actually hidden.
	_far_side = (anim == "air_b" and _id == "noel" and frame in [1, 2]) \
		or (anim == "air_n" and _id == "kyle" and frame == 0) \
		or (anim == "air_b" and _id == "gavin" and frame == 2)
	var free_hands := not move.is_empty() or anim in ["grab", "hold", "throw_f", "throw_u", "special_s"]
	_stowed = _cast.is_empty() and not lifting and (stage > 0 or anim in HANDS_BUSY or (_action == "" and free_hands))
	_pose_key = "%s/%d/%s" % [anim, frame, move_id]
	if move_id != _previous or t < _last_t:
		_clear_history()
	_previous = move_id
	_last_t = t
	lean = 0.0
	drive = 0.0
	_active.fill(false)
	_on_floor = false
	_hands(anim, frame)
	_two_handed = not _short and not _stowed and anim == "run" and RUN_SUPPORT.has(_id) and uses_painted_poses()
	if _two_handed:
		_grip[1] = RUN_SUPPORT[_id][posmod(frame, 6)]
	elif not _short and not _stowed and anim == "run" and _grip[0].distance_to(_grip[1]) > 12.0:
		_two_handed = true
	elif not _short and anim == "jump" and frame == 1 and JUMP_SUPPORT.has(_id) and uses_painted_poses():
		_two_handed = true
		_grip[1] = JUMP_SUPPORT[_id]
	elif not _short and anim == "land" and frame == 0 and _id in ["gavin", "isaiah"] and uses_painted_poses():
		_two_handed = true
		_grip[1] = Vector2(-6, _grip[0].y)
	elif not _short and lifting and frame == 0:
		if anim == "land" and _id == "logan":
			# The lower palm takes the catch. His upper fist carries in normal landings.
			_grip[0] = Vector2(19,-7)
		elif anim == "throw_u" and _id == "kyle":
			_two_handed = true
			_grip[1] = Vector2(10,-26)
	if is_dual_swords() and anim == "hold" and move_id == "weapon_light2":
		_grip.reverse()
	if _stowed:
		return
	# Remember the atlas coordinates before the run mesh moves the wrists.
	_painted_grip[0] = _grip[0]
	_painted_grip[1] = _grip[1]
	var carrying := anim in ["run", "walk", "jump", "fall"]
	var guard := _guard + 0.024 * sin(time * 3.4)
	if carrying:
		guard = -0.33 if anim == "run" else -0.54
	elif anim == "block":
		guard = -1.36
	elif anim == "idle":
		lean = 0.02 if _id == "gavin" else -0.026
	_angle[0] = guard
	_tip[0] = _short_reach() if _short else _length * (0.40 if carrying else 0.45)
	_tip[1] = _short_reach()
	if _cast != "":
		_signature_pose()
		return
	if anim in REACTIONS and not lifting:
		_reaction_carry(anim, frame)
	elif _dual:
		_sword_guard(anim, frame)
	elif _bow and not _limb_strike:
		_bow_pose(extra, t, anim, lifting)
		return
	elif _limb_strike:
		_angle[0] = -1.3
	elif _two_handed:
		_fit_staff()
	elif _weapon_id == "spear" and _action.is_empty() and anim in ["idle","walk","block","crouch","fall"] and not lifting:
		_two_handed = true
		_fit_staff()
		# Hold the point slightly high in guard, letting both wrists roll.
		_spear_support(-0.18 if anim != "block" else -0.9, anim != "fall")
	elif _weapon_id in ["training_cane","cane"] and _action.is_empty() and not lifting:
		_angle[0] = guard + 0.16
		if anim == "idle" and _weapon_id == "cane" and _id == "mastergeorge":
			_tip[0] = clampf(-_grip[0].y-2.0, _short_reach(), _length-9)
			_angle[0] = 1.49
		_clear_floor(0)
	elif anim == "land" and frame == 0:
		_angle[0] = -0.04
	elif anim == "jump" and frame == 0:
		_angle[0] = 0.28
		_tip[0] = _length * 0.28
	elif not _short and (anim == "crouch" or anim == "block"):
		_tip[0] = maxf(_tip[0], _length + _grip[0].y + 7.0)
	if lifting and ((anim in ["throw_u", "land"] and frame == 0) or (anim == "light_down" and frame == 3)):
		_angle[0] = 0.0
		_angle[1] = PI
		if not _short:
			_tip[0] = _length * 0.5
	if _weapon_id == "fans":
		_fan_pose(extra.get("fan_keys", []), t, anim)
	if _action == "" or hits.is_empty():
		return
	# Select the approaching stroke in a combination. Duplicate windows
	# describe the opposite ends of a single two-sided cut.
	var index := 0
	for j in range(1, hits.size()):
		if t > (float(hits[index]["to"]) + float(hits[j]["from"])) * 0.5 and hits[j]["from"] != hits[index]["from"]:
			index = j
	var h: Dictionary = hits[index]
	var first := float(h["from"])
	var last := float(h["to"])
	var total := float(move["total"])
	var load_up := smoothstep(0.0, maxf(first - 3.0, 1.0), t)
	var release := smoothstep(maxf(first - 4.0, 0.0), first, t)
	var follow := smoothstep(first, last + 1.0, t)
	var recovery := smoothstep(last + 1.0, minf(total, last + 11.0), t)
	var power := 1.28 if move_id.contains("heavy") else 1.0
	if _id == "isaiah":
		power *= 1.12
	elif _id == "gavin":
		power *= 0.82
	drive = (-4.5 * load_up + 10.0 * release) * (1.0 - recovery) * power
	lean = drive * (0.006 if _action == "sweep" else 0.004)
	var alternate := move_id == "weapon_light2" or move_id == "weapon_air_b" or (move_id == "weapon_light_side" and index > 0)
	var contact := release * (1.0 - recovery)
	if _weapon_id == "spear" and _action == "thrust":
		drive += 6.0 * contact
		lean += 0.025 * contact
	var struck := Rect2()
	for i in (2 if _dual else 1):
		if _dual and _action in ["swing", "reverse"] and (i == 1) != alternate:
			# The resting blade stays below the extended arm, clear of the face.
			_angle[i] = 0.72 if i or anim == "hold" else -0.83
			continue
		var hit := h
		if i == 1 and index + 1 < hits.size() and hits[index + 1]["from"] == h["from"]:
			hit = hits[index + 1]
		var box: Array = hit["box"]
		var target := Vector2(float(box[0]) + float(box[2]), float(box[1]) + float(box[3]) * 0.5)
		if target.x <= 3.0 or move_id == "weapon_air_b":
			target.x = float(box[0])
		if _action == "rise" and (float(box[3]) > float(box[2]) or not _dual):
			target = Vector2(float(box[0]) + float(box[2]) * 0.5, float(box[1]))
		elif _action == "dive":
			target = Vector2(float(box[0]) + float(box[2]) * (0.72 if i == 0 else 0.24), float(box[1]) + float(box[3]))
		var aim := target - (_grip[i] as Vector2)
		var region := Rect2(float(box[0]), float(box[1]), float(box[2]), float(box[3]))
		if i == 0:
			struck = region
		var side := 1.0 if i == 0 else -1.0
		var swing := 1.25 * side
		var end := aim.angle()
		if _short and not uses_painted_poses() and _action in ["sweep", "dive"]:
			end = _reach_into(region, _grip[i], end)
		match _action:
			"thrust": swing = 0.15
			"sweep": swing = 0.62 * signf(aim.x)
			"rise": swing = -1.13
			"dive": swing = 0.64
			"reverse": swing = -1.26
			"cross":
				swing = 1.52 * side
				end = -0.26 + side * 0.32
			"spin":
				# Each point passes through its own hit sector at contact.
				swing = PI
				if i == 1 and hit == h:
					end += PI
		# A short downward strike has only a few pixels of overlap at full
		# extension. Keep it pointed inside the target through contact.
		if _short and _action == "dive" and t >= first and t <= last:
			swing = 0.0
			if _grip[i].x > region.end.x:
				# Counter the forward lean of the diving body.
				end += 0.14
		if _weapon_id == "steel_sword" and _action == "swing":
			swing *= 1.36
		if _hook:
			swing = -2.48
			_angle[i] += PI
		if _flourish and _action not in ["dive","thrust"]:
			swing *= 1.18
		var windup := lerp_angle(float(_angle[i]), end - swing, load_up)
		var cutting := lerp_angle(windup, end - 0.24 * swing, release) + swing * 0.48 * follow
		_angle[i] = lerp_angle(cutting, float(_angle[i]), recovery)
		if not _short:
			# Feed the shaft through the palm for reach. The butt retreats by
			# the same amount, so the bamboo never changes length.
			var reach := aim.length()
			if _low_strike(anim, frame):
				# From raised fists, slide the grip toward the butt. The spare
				# end stays by the hands instead of crossing the face.
				reach += 24.0
			_tip[i] = lerpf(float(_tip[i]), clampf(reach, _length * 0.25, _length * 0.91), contact)
		_active[i] = t >= first - 3.0 and t <= last + 2.0
	if _id == "logan" and move_id == "weapon_air_n" and not _short and struck.end.x < 12.0:
		_tip[0] = maxf(_tip[0], _length * 0.83 * contact)
	if _dual:
		_sword_clearance(anim, frame)
	elif _weapon_id == "spear":
		_spear_support(_angle[0], not anim.begins_with("air_"))
	elif _short and not anim.begins_with("air_"):
		_clear_floor(0)
	elif not _short:
		_staff_clearance(anim, frame, struck, contact)


func _drawing(extra: Dictionary, t: float) -> bool:
	# Heavy up is a melee check followed by a vertical shot.
	return extra.has("projectile") and (extra.get("weapon_action") == "shoot" or t >= float(extra.bow.draw))


func _release(extra: Dictionary) -> float:
	return float(extra.projectile.at)


func _shot_angle(extra: Dictionary) -> float:
	var shot: Dictionary = extra.projectile
	return Vector2(shot.vx,shot.vy).angle() + _aim


func _bow_pose(extra: Dictionary, t: float, anim: String, lifting: bool) -> void:
	if _action != "shoot":
		_angle[0] = -PI/2 if lifting or anim in ["land","jump"] and _grip[0].y > -_length*0.5 else -0.26
		return
	var timing: Dictionary = extra.get("bow", {})
	var release := _release(extra)
	var start := float(timing.get("draw", 0))
	var full := maxf(start+1, float(timing.get("full", release-2)))
	var aim := _shot_angle(extra)
	var return_to_guard := smoothstep(release+4, release+10, t)
	_angle[0] = lerp_angle(aim, -0.26, return_to_guard)
	_nocked = t < release
	_pull = smoothstep(start, full, t) * (1.0-smoothstep(release,release+2,t))
	var span: Vector2 = _grip[0] - _grip[1]
	if span.dot(Vector2.from_angle(aim)) < 0:
		_grip.reverse()
		_painted_grip.reverse()
		span = -span
	# The riser presses forward while the other hand draws toward the cheek.
	# Both motions are also applied to the visible sleeves in draw_arms.
	var axis := Vector2.from_angle(aim)
	var drawn := 67.0 if _weapon_id == "longbow" else 56.0
	# Fit the middle of the draw before adding the continuous pull. Reserve
	# travel in both directions, including for foreshortened vertical shots.
	var alignment := (axis * (drawn-11) - span) * 0.5
	var travel := clampf(16.0 - alignment.length(), 4.5, 6.0)
	var shift := (alignment.limit_length(16-travel) + axis*travel*(2*_pull-1)) * (1.0-return_to_guard)
	_grip[0] += shift
	_grip[1] -= shift
	_two_handed = _nocked
	_bend = shift.length_squared() > 0.01
	drive = (-3.0 * _pull + 2.0 * smoothstep(release, release+2, t)) * (1.0-return_to_guard)


func _fan_pose(keys: Array, t: float, anim: String) -> void:
	if keys.is_empty():
		if anim == "block":
			_fan[0] = 0.97
			_fan[1] = 0.81
			_angle[0] = -0.28
			_angle[1] = 2.79
		return
	var a: Array = keys[0]
	for b: Array in keys:
		if t <= float(b[0]):
			var u := clampf((t-float(a[0])) / maxf(1, float(b[0])-float(a[0])), 0, 1)
			for i in 2:
				_fan[i] = lerpf(float(a[i+1]),float(b[i+1]),u) * 0.01
			return
		a = b
	_fan[0] = float(a[1])*0.01
	_fan[1] = float(a[2])*0.01


func _spear_support(target: float, grounded: bool) -> void:
	var span := _painted_grip[0] - _painted_grip[1]
	var distance := span.length()
	# The rear hand slides along the wood during thrusts. For a large reversal
	# the supporting hand releases and catches again as the shaft comes round.
	var angle := angle_difference(span.angle(),target)
	_two_handed = distance > 7 and (absf(angle) < 0.65 or _action.is_empty() and _cast.is_empty())
	if _two_handed:
		var arc := clampf(angle, -19.0/distance, 19.0/distance)
		_angle[0] = span.angle()+arc
		var axis := Vector2.from_angle(_angle[0])
		var slide := 0.0
		if _action == "thrust":
			slide = clampf(drive,-4,8)
		var shift := (axis * (distance+slide) - span)*0.5
		_grip[0] += shift
		_grip[1] -= shift
		_bend = shift.length_squared() > 0.01
		_tip[0] = minf(_tip[0],_length-distance-slide-6)
	_tip[0] = clampf(_tip[0],37,_length-8)
	if not grounded:
		return
	# Slide the shaft first. Only change its inclination if there is no
	# further wood to run through the hands. In that case release the rear.
	var dy := sin(_angle[0])
	var room := maxf(-_grip[0].y-4.0,0.0)
	if dy > 0.01:
		_tip[0] = minf(_tip[0],maxf(37.0,room/dy))
	elif dy < -0.01:
		_tip[0] = maxf(_tip[0],minf(_length-8,_length+room/dy))
	var before: float = _angle[0]
	_clear_floor(0)
	if _two_handed and (absf(angle_difference(before,_angle[0]))>0.001 or _length-_tip[0] < _grip[0].distance_to(_grip[1])):
		_two_handed = false
		_bend = false
		_grip[0] = _painted_grip[0]
		_grip[1] = _painted_grip[1]
		_clear_floor(0)


func _signature_pose() -> void:
	var age := _cast_age
	var turn := 0.0
	var active := false
	match _cast:
		"jovanni":
			var beat := fposmod(age-18,12)
			if age >= 18 and age < 78:
				var side := 1.0 if int((age-18)/12.0)%2 == 0 else -1.0
				turn = side * lerpf(-1.45,1.45,smoothstep(3,11,beat))
				active = beat >= 4 and beat <= 10
			elif age >= 78:
				turn = -TAU * (1.0-smoothstep(78,91,age)) - 0.65*smoothstep(96,107,age)
				active = age < 97
			else:
				turn = lerpf(-0.55,-1.45,smoothstep(0,18,age))
		"natalie":
			var swing := clampf((age-36)/22.0,-0.5,2.5)
			turn = sin(swing*PI)*1.21
			if age >= 102:
				turn = lerpf(1.21,0.0,smoothstep(102,109,age)) + TAU*smoothstep(109,131,age)
				turn -= 0.56*smoothstep(131,147,age)
			active = (age >= 30 and age < 95) or (age >= 109 and age <= 131)
			_tip[0] = 132.0 if active else 95.0
			_angle[0] = turn
			_spear_support(turn,true)
			turn = _angle[0]
		"annemarie":
			var wheel := clampf((age-30)/14.0,0,6)*PI
			var burst := smoothstep(102,114,age)-smoothstep(125,150,age)
			for i in 2:
				_fan[i] = smoothstep(i*7,17+i*7,age) * (1.0-smoothstep(136+i*8,158+i*8,age))
				_angle[i] = (1.0 if i == 0 else -1.0) * (wheel - 0.58 + burst*0.65) + i*PI
				_active[i] = age >= 29 and age < 126
			return
		"younggeorge":
			turn = lerpf(-2.38,0.84,smoothstep(90,100,age)) - 1.55*smoothstep(102,122,age)
			active = age < 104
		"mastergeorge":
			var plant := smoothstep(4,22,age)-smoothstep(99,131,age)
			# The palm strike frees his leading hand. Leave the planted cane
			# where the stance put it until the same palm returns to the crook.
			_planted = age >= 54 and age < 92
			if _planted:
				var resting := Grips.sample(_id, "idle", 0, _bank)
				if not resting.is_empty():
					_grip[0] = resting[0]
			# Lower the ferrule to the floor, then keep the crook at the hand.
			var y := maxf(0,-_grip[0].y-2)
			var reach := clampf(y, _short_reach(), _length-10)
			_tip[0] = lerpf(_short_reach(),reach,plant)
			turn = lerpf(0.44,asin(minf(1,y/reach)),plant)
			if _planted:
				_grip[0].y = -reach-2.0
				turn = PI/2
			drive = -2*plant
	_angle[0] = turn
	_active[0] = active


# Some low attacks are drawn as a kick with both fists still at the chest.
func _low_strike(anim: String, frame: int) -> bool:
	return anim == "light_down" and frame in [1, 2] and _grip[0].y < -60.0


# A short weapon held outside the target turns only as far as it needs to.
func _reach_into(region: Rect2, palm: Vector2, end: float) -> float:
	var near := (palm.clamp(region.position, region.end) - palm).angle()
	for step in 9:
		var angle := lerp_angle(end, near, step / 8.0)
		for k in range(3, 9):
			if region.has_point(palm + Vector2.from_angle(angle) * _short_reach() * k / 8.0):
				return angle
	return end


func _short_reach() -> float:
	match _weapon_id:
		"batons": return 43.0
		"practice_sword": return 70.0
		"steel_sword": return 76.0
		"short_bow","longbow": return _length * 0.5
		"fans": return 40.0
		"cane","training_cane": return _length - 23.0
		_: return SWORD_REACH


func _sword_clearance(anim: String, frame: int) -> void:
	# Keep the trailing blade on one side of the lead wrist for the entire
	# stroke. Choosing the nearest side per frame makes it snap at contact.
	var rear := wrapf(_angle[1], -PI, PI)
	if anim == "throw_u" and _action != "sweep":
		if frame == 0:
			_angle[1] = maxf(0.26, rear)
		else:
			_angle[1] = minf(-0.53, rear - 0.91) if _active[1] and _action in ["reverse", "swing"] else minf(-0.64, rear - 0.28)
			_angle[0] = maxf(wrapf(_angle[0], -PI, PI), _angle[1] + 0.32)
	elif anim == "special_s" and frame == 4:
		# Scissor beyond the knuckles, never across the other hilt.
		_angle[0] += 0.32
		_angle[1] = 0.51 + rear * 0.32
	elif anim == "light_down" and frame in [1, 2] and absf(rear) < 0.4:
		_angle[1] = minf(rear, -0.18)
	elif anim == "air_u" and frame == 2:
		_angle[1] = minf(-1.18, rear)
		_angle[0] = maxf(wrapf(_angle[0], -PI, PI), _angle[1] + 0.33)
	elif _action == "cross" and anim in ["air_f", "grab"]:
		_angle[1] = maxf(0.04 if anim == "air_f" else 0.28, rear)
	# Allow for the guard as well as the width of the cutting edge.
	for i in 2:
		var offset: Vector2 = _grip[1 - i] - _grip[i]
		var span := offset.length()
		if span > _short_reach() + 7.0 or span < 1.0:
			continue
		var bearing := offset.angle()
		var gap := asin(minf(11.0 / span, 1.0))
		var delta := angle_difference(bearing, _angle[i])
		if absf(delta) < gap:
			_angle[i] = bearing + (gap if delta >= 0.0 else -gap)


func _staff_clearance(anim: String, frame: int, struck: Rect2, contact: float) -> void:
	# Carry the butt across the chest below the chin. In the back-facing
	# shoulder throw the gripping hand is behind the head, reversing the tilt.
	var palm: Vector2 = _grip[0]
	var angle := wrapf(_angle[0], -PI, PI)
	var axis := wrapf(angle + PI * 0.5, 0.0, PI) - PI * 0.5
	if _action == "rise" and frame == 1:
		var back := -1.92
		if struck.has_area() and struck.end.x < palm.x:
			# Follow the far side of an overhead wheel, still above the head.
			back = minf(back, (Vector2(struck.end.x - 4.0, struck.position.y + 4.0) - palm).angle())
		angle = clampf(angle, lerpf(-1.92, back, contact), -0.82)
	elif _action == "dive" and frame == 1:
		angle = clampf(angle, 1.89 if _id == "gavin" else 1.12, 2.04)
	elif anim == "throw_f" and _id == "isaiah" and frame == 1:
		var least := 0.24
		if cos(angle) < 0.0 and struck.position.y + 4.0 > palm.y:
			# The returning end reaches behind him and down to its own target.
			least = lerpf(least, -asin(clampf((struck.position.y + 4.0 - palm.y) / maxf(_tip[0], 1.0), 0.0, 0.5)), contact)
		angle += maxf(least - axis, 0.0) * (1.0 - smoothstep(0.6, 1.35, absf(axis)))
	elif _low_strike(anim, frame):
		# Slope down from the fists along the leg, with the tip off the floor.
		var slope := asin(clampf((-palm.y - 5.0) / maxf(_tip[0], 1.0), 0.0, 1.0))
		if cos(angle) > 0.0:
			angle = minf(angle, slope)
	elif anim == "light_down" and frame in [1, 2]:
		var tilt := 0.21 if palm.x > 30.0 else 0.0
		angle += clampf(axis, -0.08, tilt) - axis
	elif palm.y < -90.0 and palm.x > 0.0:
		# Preserve the swing on the way into and out of horizontal contact.
		var limit := -0.19 + 0.16 * axis
		# Tip the shaft down just enough to meet a target below the hands.
		var drop := struck.position.y + 4.0 - palm.y
		if drop > 0.0 and _action in ["thrust", "swing"]:
			limit = lerpf(limit, maxf(limit, asin(minf(drop / maxf(_tip[0], 1.0), 0.5))), contact)
		angle -= maxf(axis - limit, 0.0) * (1.0 - smoothstep(0.56, 1.28, absf(axis)))
	_angle[0] = angle
	# Keep both ends above the floor on low sweeps and their recoveries.
	if not anim.begins_with("air_"):
		var dy := sin(angle)
		var clearance := maxf(-palm.y - 4.0, 0.0)
		if dy < -0.01:
			_tip[0] = maxf(_tip[0], minf(_length - 8.0, _length + clearance / dy))
		elif dy > 0.01:
			_tip[0] = minf(_tip[0], maxf(8.0, clearance / dy))


func _sword_guard(anim: String, frame: int) -> void:
	# High lead guard and a reverse grip across the chest. Keep clearance
	# between the pommels when the wrists draw together.
	_angle[0] = -0.68
	_angle[1] = 0.61
	match anim:
		"walk":
			_angle[0] = -1.06
			_angle[1] = 0.94
		"run", "fall":
			_angle[0] = -0.41
			_angle[1] = 2.76
		"block":
			_angle[0] = -1.35
			_angle[1] = -1.85
		"jump":
			if frame == 0:
				_angle[0] = -2.84
				_angle[1] = 2.78
			elif frame == 1:
				_angle[0] = -1.05
				_angle[1] = -2.1
			elif frame == 3:
				_angle[0] = 0.42
				_angle[1] = 2.72
		"land", "light_down":
			if _grip[1].y > -18.0:
				_angle[0] = -0.24
				_angle[1] = -2.98


# Struck, tumbling and rolling bodies keep hold of the weapon. Kaden's angles
# continue his painted guard: lead blade forward, trailing blade behind.
func _reaction_carry(anim: String, frame: int) -> void:
	if _dual:
		var wide: bool = anim in ["launch", "airdodge", "djump"] or _grip[0].x - _grip[1].x > 60.0
		_angle[0] = -0.41 if wide else -0.72
		_angle[1] = 2.76 if wide else 2.5
	else:
		match anim:
			"hurt": _angle[0] = -0.42 if frame == 0 else -0.16
			"launch", "djump": _angle[0] = -0.24
			"airdodge": _angle[0] = -0.54
			"roll": _angle[0] = -0.08 if frame < 5 else -0.42
			"down": _angle[0] = 0.0
			"getup": _angle[0] = -0.06 if frame == 0 else -0.42
		if not _short and anim != "spotdodge":
			_tip[0] = _length * 0.5
	_on_floor = anim not in ["launch", "djump", "airdodge"]
	if _on_floor:
		for i in (2 if _dual else 1):
			_clear_floor(i)


# Lay the weapon flatter when a low hand would push either end into the stage.
func _clear_floor(i: int) -> void:
	var dir := Vector2.from_angle(_angle[i])
	var butt := 16.0 if _short else _length - float(_tip[i])
	var reach: float = maxf(float(_tip[i]) if dir.y > 0.0 else butt, 1.0)
	var room := maxf(-_grip[i].y - 3.0, 0.0)
	if absf(dir.y) * reach > room:
		var tilt := asin(clampf(room / reach, 0.0, 1.0)) * signf(dir.y)
		_angle[i] = tilt if dir.x >= 0.0 else PI - tilt


# The drawings change from one frame to the next. Carry the previous angle and
# palm position over a few frames so the weapon turns instead of jumping. The
# grip itself only travels between the hand and the hip, never off the hand.
func _settle(delta: float) -> void:
	var count := 2 if _dual else 1
	if not _settled and _seed_painted:
		_settled = _seed()
	_seed_painted = false
	var changed: bool = _settled and _pose_key != _last_key
	# Re-express the previous physical pose about the new striking end.
	# A hook attack turns the cane AND slides the hand along the shaft.
	if _settled and _hook != _was_hook:
		_last_angle[0] += PI
		_last_tip[0] = _length - _last_tip[0]
		changed = true
	if _settled and _limb_strike != _was_limb:
		_last_angle[0] += -PI/2 if _limb_strike else PI/2
		changed = true
	_was_hook = _hook
	_was_limb = _limb_strike
	for i in count:
		if not _settled or _lifting or (_bow and _action == "shoot") or _cast != "" or (_two_handed and not _stowed):
			_grip_slack[i] = Vector2.ZERO
			_angle_slack[i] = 0.0
			_tip_slack[i] = 0.0
		elif _active[i]:
			# Contact follows the compiled hit window exactly.
			_grip_slack[i] = Vector2.ZERO
			_angle_slack[i] = float(_angle_slack[i]) * exp(-70.0 * delta)
			_tip_slack[i] = float(_tip_slack[i]) * exp(-70.0 * delta)
		else:
			if changed or _stowed != _was_stowed:
				_angle_slack[i] = angle_difference(_angle[i], _last_angle[i])
				var down := angle_difference(_angle[i], PI * 0.5)
				if _short and _on_floor and signf(down) == signf(_angle_slack[i]) and absf(down) < absf(_angle_slack[i]):
					# Turn over the top, not through the floor.
					_angle_slack[i] = float(_angle_slack[i]) - TAU * signf(_angle_slack[i])
				_tip_slack[i] = float(_last_tip[i]) - float(_tip[i])
			if _stowed != _was_stowed:
				_grip_slack[i] = _last_grip[i] - _grip[i]
			var keep := exp(-SETTLE_RATE * delta)
			_grip_slack[i] *= keep
			_angle_slack[i] = float(_angle_slack[i]) * keep
			_tip_slack[i] = float(_tip_slack[i]) * keep
			if _grip_slack[i].length_squared() < 1.0:
				_grip_slack[i] = Vector2.ZERO
		_grip[i] += _grip_slack[i]
		_angle[i] = float(_angle[i]) + float(_angle_slack[i])
		_tip[i] = float(_tip[i]) + float(_tip_slack[i])
		if _on_floor and not _stowed and (not _short or sin(_angle[i]) > 0.0):
			# A short grip may pass upright beside a low hand mid-turn.
			_clear_floor(i)
		_last_grip[i] = _grip[i]
		_last_angle[i] = _angle[i]
		_last_tip[i] = _tip[i]
	_was_stowed = _stowed
	_settled = true
	_last_key = _pose_key


# A painted guard was on screen just before this frame. Start from its blades.
func _seed() -> bool:
	if not uses_painted_poses() or _lifting:
		return false
	var armed: Array = _bank.get("anims", {}).get("armed", [])
	if armed.is_empty() or (armed[0].get("weapon_lines", []) as Array).size() < (2 if _dual else 1):
		return false
	var painted := Grips.sample(_id, "armed", 0, _bank)
	for i in (2 if _dual else 1):
		if i >= painted.size():
			return false
		var line: Array = armed[0].weapon_lines[i]
		_last_grip[i] = painted[i]
		_last_angle[i] = Vector2(line[1][0] - line[0][0], line[1][1] - line[0][1]).angle()
		_last_tip[i] = _tip[i]
	_was_stowed = false
	return true


func present(body: Transform2D, pose: Dictionary, ppu: float, origin: Vector2, facing: float, delta: float, reduced: bool) -> void:
	_pickup_weight = 1.0
	_pose = pose
	_ppu = ppu
	transform = body * Transform2D(0.0, Vector2.ONE * ppu, 0.0, pose["pivot"])
	z_index = 2 if _stowed or _far_side else 4
	if facing != _face or origin.distance_to(_origin) > 120.0 or reduced:
		_clear_history()
		_settled = false
		_seed_painted = false
	_face = facing
	_origin = origin
	if _stowed:
		var knot: Vector2 = (pose["belt"] - pose["pivot"]) / ppu
		# Keep the mounting point inside the silhouette, including tucked
		# somersaults. A pair of lacquer scabbards rides on the rear hip.
		if _dual:
			_grip[0] = knot + Vector2(2.0, -6.0)
			_grip[1] = knot + Vector2(-2.0, 3.0)
			_angle[0] = PI - 0.19
			_angle[1] = PI - 0.36
			_tip.fill(_short_reach())
		elif _bow:
			_grip[0] = knot
			_angle[0] = -0.38
			_tip[0] = _length*0.5
		elif _short:
			_grip[0] = knot + Vector2(0.0, -3.0)
			_angle[0] = PI - 0.24
			_tip[0] = _short_reach()
		else:
			_grip[0] = knot
			_angle[0] = -0.24
			_tip[0] = _length * 0.34
	_flip.fill(1.0)
	if _bow and _action == "shoot":
		# Undo body lean/squash for the launch axis only. Projectiles move in
		# simulation space, including on a mirrored or custom-scaled body.
		var world_axis := Vector2.from_angle(_angle[0]) * Vector2(facing,1)
		_angle[0] = transform.affine_inverse().basis_xform(world_axis).angle()
	_settle(delta)
	for i in (2 if _dual else 1):
		var point: Vector2 = _grip[i] + Vector2.from_angle(_angle[i]) * float(_tip[i])
		var world := origin + transform * point
		var hist := _history[i]
		var age := _ages[i]
		for j in age.size():
			age[j] += delta
		while not age.is_empty() and (age[0] > 0.125 or age.size() > 20):
			age.remove_at(0)
			hist.remove_at(0)
		if _active[i] and not reduced and (hist.is_empty() or world.distance_squared_to(hist[-1]) > 2.5):
			hist.append(world)
			age.append(0.0)
	if _knuckles:
		_knuckles.queue_redraw()
	queue_redraw()


func grip_transform(i: int = 0) -> Transform2D:
	return transform * Transform2D(_angle[i], _grip[i])


func tip_distance(i: int = 0) -> float:
	return _tip[i]


# Called after present. Use the current pose as the target every frame, so
# turns and changes of state during the catch cannot detach the equipment.
func pickup_from(ground_local: Vector2, progress: float) -> void:
	# The 14-tick draw crouches for three frames, catches on frame 6, then
	# rises with the wrists. Stop interpolating once the fingers close.
	if _lifting:
		progress = inverse_lerp(2.0, 6.0, progress * 13.0)
	if progress >= 1.0:
		return
	z_index = 4
	clear_trails()
	_seed_painted = false
	var weight := smoothstep(0.0, 1.0, progress)
	_pickup_weight = weight
	# Marks on the floor are never mirrored, but the fighter is. Ease in the
	# lean and stretch after lift-off from an upright, mirrored-only space.
	var ground := Transform2D(0.0, Vector2(_face, 1.0), 0.0, Vector2.ZERO)
	transform = ground.interpolate_with(transform, weight)
	var start := transform.affine_inverse() * ground_local
	var floor_poses: Array = FLOOR.get(_weapon_id, [])
	for i in (2 if _dual else 1):
		var at := start + Vector2(0.0, -4.0)
		var angle := 0.0
		var from := 0.0
		if not floor_poses.is_empty():
			if _weapon_id == "spear":
				_tip[i] = lerpf(_length*0.5, _tip[i], weight)
			# The front hand always takes the nearer piece.
			var pose: Vector3 = floor_poses[i if _face >= 0.0 else floor_poses.size() - 1 - i]
			at = start + Vector2(pose.x * _face, pose.y)
			angle = pose.z
			if _face < 0.0:
				# Undo the mirror, then turn the point over the top to the front.
				angle = -PI - pose.z
				_flip[i] = -1.0 if weight < 0.5 else 1.0
			from = lerpf(angle, wrapf(_angle[i], -PI, PI), weight) if _face < 0.0 and not _bow else lerp_angle(angle, _angle[i], weight)
		elif _dual:
			var side := 1.0 if i == 0 else -1.0
			at = start + Vector2(19.0 * side, -48.0)
			angle = PI * 0.5 + side * 0.17
			from = lerp_angle(angle, _angle[i], weight)
		else:
			_tip[i] = lerpf(BAMBOO_LENGTH * 0.5, _tip[i], weight)
			from = lerp_angle(angle, _angle[i], weight)
		# Clear the floor before turning the points into a low landing pose.
		var lift := minf(20.0, absf(_grip[i].y) * 0.19)
		if _dual:
			lift = 27.0 * smoothstep(-100.0, -35.0, _grip[i].y)
		_grip[i] = at.lerp(_grip[i], weight) + Vector2.UP * sin(PI * weight) * lift
		_angle[i] = from
	queue_redraw()


func _draw() -> void:
	if _pose.is_empty():
		return
	for i in (2 if _dual else 1):
		_draw_trail(i)
	for i in range(1 if _dual else 0, -1, -1):
		draw_set_transform(_grip[i], _angle[i], Vector2(1.0, _flip[i]))
		if is_dual_swords() and _stowed and _pickup_weight >= 1.0 and _grip_slack[i] == Vector2.ZERO:
			_sword(self, true, false, _skin)
		elif _bow:
			if _limb_strike:
				# The limb is perpendicular to the firing axis.
				draw_set_transform(_grip[i], _angle[i]+PI/2)
			var nock: Vector2 = (_grip[1]-_grip[0]).rotated(-_angle[0])
			Art.bow(self, _length, _pull, nock, _nocked, Skins.palette(_skin))
		elif _weapon_id == "fans":
			Art.fan(self, _fan[i], i, _wave+i*PI, Skins.palette(_skin))
		elif _weapon_id == "spear":
			Art.spear(self, _tip[0], _length, Skins.palette(_skin), sin(_wave)* (4.0 if _active[0] else 0.9))
		elif _hook:
			draw_set_transform(_grip[i], _angle[i]+PI)
			Art.cane(self, _length-_tip[i], _length, _weapon_id == "training_cane", Skins.palette(_skin))
		elif not _short and _pickup_weight < 1.0:
			_bamboo(self, _id, lerpf(BAMBOO_LENGTH, _length, _pickup_weight), _tip[i], _pickup_weight, _skin, _weapon_id)
		else:
			draw_piece(self, _id, _tip[i], _pickup_weight == 0.0, {"weapon":_weapon_id, "skin":_skin})


func _draw_knuckles() -> void:
	# Custom Base draws its own gloves over the resolved handle in FighterView.
	if _pose.get("original",false):
		return
	if not _stowed and not _far_side and not _planted and _pickup_weight >= 1.0 and _pose.has("rect"):
		for i in (2 if _dual or _two_handed else 1):
			# No knuckles over the handle until it has reached the palm.
			if _grip_slack[i] == Vector2.ZERO:
				_draw_hand(i)


# Composite the painted knuckles over an uninterrupted handle. Transparent
# pixels between the fingers reveal the wrap, even when the palm is open.
func _draw_hand(i: int) -> void:
	var radius := Vector2.ONE * 5.6
	var rect: Rect2 = _pose["rect"]
	var center: Vector2 = rect.position + _pose["pivot"] + _painted_grip[i] * _ppu
	var part := Rect2(center - radius * _ppu, 2.0 * radius * _ppu).intersection(rect)
	if part.has_area():
		var dest := Rect2(_grip[i] + (part.position - center) / _ppu, part.size / _ppu)
		_knuckles.draw_texture_rect_region(_pose["tex"], dest, part)


func _trail_tint() -> Color:
	var tint := STEEL if _dual or _weapon_id in ["steel_sword","spear"] else (GOLD if _id == "kyle" else Color("#f5d19a"))
	if not _skin.is_empty():
		tint = Skins.palette(_skin).light
	return TRAILS.get(str(_gear.get("trail", "")), tint)


## The painted contact already includes the weapon. Trace only the path
## from its preceding chamber to that edge, even when seeking backwards.
func draw_painted_trails(ci: CanvasItem, pose: Dictionary, xf: Transform2D) -> void:
	if _weapon_id != "fans" and not TRAILS.has(_gear.get("trail", "")):
		return
	var clip: Array = _bank.get("anims", {}).get(pose.get("pose_id", ""), [])
	var chamber := 6 if pose.get("pose_index") == 1 else 5
	if clip.size() <= chamber or not pose.get("baked_weapon", false):
		return
	var before: Dictionary = clip[chamber]
	var lines: Array = pose.get("weapon_lines", [])
	var previous: Array = before.get("weapon_lines", [])
	var tint := _trail_tint()
	for i in mini(lines.size(), previous.size()):
		var a: Array = previous[i]
		var b: Array = lines[i]
		var origin := Vector2(a[0][0], a[0][1]) + (pose.pivot as Vector2) - (before.pivot as Vector2)
		var wrist := Vector2(b[0][0], b[0][1])
		var start := Vector2(a[1][0] - a[0][0], a[1][1] - a[0][1])
		var end := Vector2(b[1][0], b[1][1]) - wrist
		var distance := (xf * (origin + start)).distance_to(xf * (wrist + end))
		if distance < 9.0 or distance > 134.0:
			continue
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		for j in 17:
			var u := j / 16.0
			points.append(xf * (origin.lerp(wrist, u) + start.slerp(end, u)))
			colors.append(Color(tint, u * u * 0.32))
		_paint_trail(ci, points, colors, xf * wrist, tint, false)


func _draw_trail(i: int) -> void:
	var hist := _history[i]
	if hist.size() < 2:
		return
	var inv := transform.affine_inverse()
	var tint := _trail_tint()
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	# Round the corners of sparse 60 Hz samples. Never draw a straight chord
	# across the fighter when the second end of a staff enters the arc.
	var start := 0
	for j in range(1, hist.size()):
		if hist[j].distance_squared_to(hist[j-1]) > 18000.0:
			start = j
	for j in range(start, hist.size()):
		var prev := hist[maxi(start, j-1)]
		var next := hist[mini(j+1, hist.size()-1)]
		var p := hist[j]
		var a := clampf(1.0 - _ages[i][j] / 0.125, 0.0, 1.0)
		for k in 4:
			var u := k / 4.0
			var q := ((prev + p) * 0.5).lerp(p, u).lerp(p.lerp((p + next) * 0.5, u), u)
			points.append(inv * (q - _origin))
			colors.append(Color(tint, a * a * 0.37))
	if hist.size() - start < 2:
		return
	_paint_trail(self, points, colors, _grip[i], tint, _flourish)


func _paint_trail(ci: CanvasItem, points: PackedVector2Array, colors: PackedColorArray,
		wrist: Vector2, tint: Color, flourish: bool) -> void:
	var trail := str(_gear.get("trail", ""))
	ci.draw_polyline_colors(points, colors, 14.0 if flourish or _weapon_id == "fans" else (12.0 if _dual else 9.0), true)
	if _weapon_id == "fans" or trail == "comet":
		var wisp := points.duplicate()
		for j in wisp.size():
			wisp[j] = wisp[j].lerp(wrist,0.23)
		ci.draw_polyline_colors(wisp,colors,2.6,true)
	if trail == "firefly" or trail == "orchid":
		for j in range(1,points.size(),7):
			var offset := Vector2.from_angle(j*2.3)*5
			ci.draw_circle(points[j]+offset,1.8 if trail == "orchid" else 1.2,Color(tint,colors[j].a*2.4),true,-1,true)
	for j in colors.size():
		colors[j] = Color(tint.lightened(0.6), colors[j].a * 1.9)
	ci.draw_polyline_colors(points, colors, 2.0, true)


# Shared with the ground pickup. The caller sets the local transform at
# the handle center, with +X along the weapon toward the striking end.
static func draw_piece(ci: CanvasItem, id: String, tip: float = -1.0, buried: bool = false, gear: Dictionary = {}, hand: int = 0) -> void:
	var kind := resolve_id(id,gear)
	var skin := Skins.valid_skin(gear.get("skin", ""))
	var length: float = WEAPON_LENGTHS[kind]
	if kind == "batons":
		_baton(ci, skin)
	elif kind == "practice_sword":
		_practice_sword(ci, skin)
	elif kind == "dual_swords":
		_sword(ci, false, buried, skin)
	elif kind == "steel_sword":
		Art.steel_sword(ci, Skins.palette(skin))
	elif kind == "spear":
		Art.spear(ci, length*0.5 if tip < 0 else tip, length, Skins.palette(skin), 0)
	elif kind == "fans":
		Art.fan(ci, 0.0, hand, 0, Skins.palette(skin))
	elif kind in ["cane","training_cane"]:
		Art.cane(ci, length-23 if tip < 0 else tip, length, kind == "training_cane", Skins.palette(skin))
	elif kind in ["short_bow","longbow"]:
		Art.bow(ci,length,0.0,Vector2.ZERO,false,Skins.palette(skin))
	else:
		var ground_staff := tip < 0.0 and length == BAMBOO_LENGTH
		_bamboo(ci, id, length, length * 0.5 if tip < 0.0 else tip, 0.0 if ground_staff else 1.0, skin, kind)


static func _bar(ci: CanvasItem, x0: float, x1: float, y: float, col: Color, width: float, thickness: float = 1.0) -> void:
	ci.draw_line(Vector2(x0,y * thickness), Vector2(x1,y * thickness), col, width * thickness, true)


static func _bamboo(ci: CanvasItem, id: String, length: float, finish: float, weight: float = 1.0, skin: String = "", kind: String = "") -> void:
	var start := finish - length
	# Match the diameter of the painted carry poses. Every dropped staff
	# has the same dimensions until the fighter takes it in hand.
	var gauge := 0.72
	if id == "kyle" or id == "gavin":
		gauge = lerpf(gauge, 0.46, weight)
	elif id == "noel" or id == "logan":
		gauge = lerpf(gauge, 0.59, weight)
	var wood := Color("#cd9145")
	var wrap := Color("#433032")
	if kind == "training_staff":
		wood = wood.lerp(Color("#82572e"), weight)
	if kind == "extended_bamboo":
		wood = wood.lerp(Color("#eda73c"), weight)
		wrap = wrap.lerp(Color("#75322b"), weight)
	if kind == "wood_staff":
		wood = Color("#9f6940")
		wrap = Color("#382a28")
	elif kind == "reinforced":
		wood = Color("#b49857")
		gauge *= 1.22
	var colors := Skins.palette(skin)
	var shade := Color("#754127")
	var light := Color("#ffe0a0")
	var metal := GOLD
	if not colors.is_empty():
		wood = colors.base
		wrap = colors.grip
		shade = colors.shadow
		light = colors.light
		metal = colors.accent
	_bar(ci, start, finish, 0, INK, 6.5, gauge)
	_bar(ci, start, finish, 0, shade, 4.8, gauge)
	_bar(ci, start, finish, -0.55, wood, 3.5, gauge)
	_bar(ci, start, finish, -1.4, light, 1.05, gauge)
	_material_marks(ci, start + 2.0, finish - 2.0, gauge * 2.0, skin, colors)
	if kind == "wood_staff":
		for j in 3:
			var x := start + 13.0 + j * length * 0.29
			ci.draw_polyline(PackedVector2Array([Vector2(x, 0.5 * gauge), Vector2(x + 8.0, 0), Vector2(x + 19.0, 0.8 * gauge)]), shade.lightened(0.12), 0.55, true)
	# Raised bamboo joints with a narrow light-facing lip. The wrapping
	# and fittings follow the wood as the fighter slides their grip.
	var mid := start + length * 0.5
	for side in [-1.0, 1.0]:
		var end: float = mid + side * length * 0.5
		var x: float = mid + side * 31.0
		while kind != "wood_staff" and absf(end - x) > 13.0 and absf(x - mid) < length * 0.5:
			_bar(ci, x - 1.1, x + 1.1, 0, shade, 5.7, gauge)
			_bar(ci, x - 0.4, x + 0.8, -0.5, wood.lightened(0.17), 4.3, gauge)
			x += 29.0 * side
		var inner: float = end - 11.0 * side
		_bar(ci, inner, end, 0, INK, 7.5, gauge)
		_bar(ci, inner + side, end - side, -0.5, wrap, 4.7, gauge)
		_bar(ci, inner + side, end - side, -1.7, wrap.lightened(0.3), 0.85, gauge)
		for band in [2.4, 8.4]:
			var bx: float = inner + band * side
			_bar(ci, bx - 0.9, bx + 0.9, 0, metal.darkened(0.15), 6.0, gauge)
			_bar(ci, bx - 0.9, bx + 0.9, -1.2, metal.lightened(0.35), 2.4, gauge)
		if kind == "reinforced":
			for band in [0.27, 0.67]:
				var band_x: float = mid + side * length * 0.5 * band
				_bar(ci, band_x - 2.0, band_x + 2.0, 0, INK, 7.5, gauge)
				_bar(ci, band_x - 1.35, band_x + 1.35, -0.3, colors.get("accent", Color("#a5b1b6")), 5.9, gauge)
				_bar(ci, band_x - 1.3, band_x + 1.3, -1.8, Color("#eef2e4"), 1.2, gauge)
	_bar(ci, mid - 20.0, mid + 20.0, 0, INK, 6.8, gauge)
	_bar(ci, mid - 19.0, mid + 19.0, -0.25, wrap, 4.7, gauge)
	for j in range(-4, 5):
		var x := mid + j * 4.0
		ci.draw_line(Vector2(x-1.0,2 * gauge), Vector2(x+1.0,-2 * gauge), wrap.lightened(0.3), 0.95 * gauge, true)
	for x in [mid - 19.0, mid + 19.0]:
		_bar(ci, x - 0.8, x + 0.8, -0.3, metal, 5.2, gauge)


static func _sword(ci: CanvasItem, sheathed: bool = false, buried: bool = false, skin: String = "") -> void:
	var colors := Skins.palette(skin)
	var steel: Color = colors.get("base", Color("#8299af"))
	var edge: Color = colors.get("light", Color("#edfaff"))
	var metal: Color = colors.get("accent", Color("#e6a554"))
	var cord: Color = colors.get("grip", Color("#702528"))
	# Blackened tang, braided oxblood cord and a brass pommel.
	_bar(ci, -14.0, 12.0, 0, INK, 6.2)
	_bar(ci, -12.0, 10.0, -0.4, cord, 3.8)
	for j in range(-3, 3):
		var x := j * 3.2
		ci.draw_line(Vector2(x-1.1,1.9), Vector2(x+1.1,-1.9), colors.get("accent", Color("#db5740")), 1.35, true)
	_bar(ci, -14.0, -10.0, 0, INK, 7.7)
	_bar(ci, -13.3, -10.9, 0, Color("#b36a34"), 6.1)
	_bar(ci, -13.3, -10.9, -1.2, Color("#ffe39a"), 2.9)
	if sheathed:
		_bar(ci, 9.0, SWORD_REACH, 0, INK, 9.0)
		_bar(ci, 10.0, SWORD_REACH - 1.0, -0.4, colors.get("shadow", Color("#442126")), 6.0)
		_bar(ci, 10.0, SWORD_REACH - 1.0, 1.8, Color("#a75538"), 1.1)
		for x in [12.0, 17.0, 55.0, 58.0]:
			_bar(ci, x - 0.8, x + 0.8, 0, Color("#d89a54"), 7.2)
		return
	# A silver cutting edge on a blue-steel blade with a tapered fuller.
	var tip := Vector2(BURIED_REACH if buried else SWORD_REACH, -0.5)
	var blade := PackedVector2Array([Vector2(11,-3.2), Vector2(47,-2.8), tip, Vector2(49,2.1), Vector2(39,2.7), Vector2(11,3.2)])
	if buried:
		# Cut the existing bevel at floor level, keeping a flat visible edge.
		blade[2] = Vector2(BURIED_REACH, -2.54)
		blade[3] = Vector2(BURIED_REACH, 2.13)
	ci.draw_colored_polygon(blade, edge)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(12,-2.9), Vector2(46,-2.5), blade[2], Vector2(47,0.8), Vector2(12,1.6)]), steel)
	var bevel := PackedVector2Array([Vector2(13,-2.7), Vector2(46,-2.4), tip, Vector2(13,-0.2)])
	if buried:
		bevel.insert(2, blade[2])
	ci.draw_colored_polygon(bevel, colors.get("light", Color("#d3e4ed")))
	_material_marks(ci, 17.0, 43.0, 1.6, skin, colors)
	ci.draw_line(Vector2(17,0), Vector2(44,-0.4), steel.darkened(0.16), 0.75, true)
	ci.draw_line(Vector2(26,1.3), Vector2(31,-2.3), Color(1,1,1,0.62), 1.8, true)
	if buried:
		ci.draw_polyline(blade.slice(0, 3), Color("#364254"), 0.88, true)
		ci.draw_polyline(blade.slice(3), Color("#364254"), 0.88, true)
	else:
		ci.draw_polyline(blade, Color("#364254"), 0.88, true)
	# Short recurved guard, brighter on the upper edge.
	_bar(ci, 12.0, 16.0, 0, INK, 8.0)
	_bar(ci, 12.0, 15.3, -0.3, Color("#cd8b40"), 6.0)
	_bar(ci, 12.0, 15.3, -2.1, Color("#ffe5ab"), 1.5)
	var guard := PackedVector2Array([Vector2(8,-4),Vector2(10,-7),Vector2(13,-7),Vector2(12,-3),Vector2(12,3),Vector2(13,7),Vector2(10,7),Vector2(8,4),Vector2(8,-4)])
	ci.draw_colored_polygon(guard, metal)
	ci.draw_polyline(guard, Color("#462516"), 1.0, true)
	ci.draw_line(Vector2(9,-3.6), Vector2(10.8,-6.3), Color("#fff4ba"), 1.3, true)
	ci.draw_circle(Vector2(10,0), 1.65, INK, true, -1.0, true)
	ci.draw_circle(Vector2(10,-0.3), 0.9, Color("#fa6132"), true, -1.0, true)


static func _material_marks(ci: CanvasItem, start: float, finish: float, half_width: float, skin: String, colors: Dictionary) -> void:
	if colors.is_empty() or finish <= start:
		return
	var x := start
	while x < finish - 3.0:
		var col := Skins.surface(skin, 0.66, Vector2(x * 2.2, half_width * 2.2), colors)
		ci.draw_line(Vector2(x, 0.15), Vector2(minf(x + 3.0, finish), -0.2), col, minf(half_width, 1.25), true)
		x += 3.0
	if skin in ["marble", "obsidian", "midnight_obsidian", "celestial_glass"]:
		x = start + 7.0
		while x < finish - 6.0:
			ci.draw_polyline(PackedVector2Array([Vector2(x - 2.0, -half_width), Vector2(x, -0.1), Vector2(x + 4.0, half_width)]), Color(colors.light if skin == "obsidian" else colors.shadow, 0.6), 0.55, true)
			x += 25.0
	elif skin in ["blossom", "white_blossom"]:
		x = start + 9.0
		while x < finish - 3.0:
			for petal in 5:
				ci.draw_circle(Vector2(x, 0) + Vector2.from_angle(petal * TAU / 5.0) * minf(0.9, half_width * 0.45), minf(0.8, half_width * 0.4), colors.light, true, -1.0, true)
			x += 28.0


static func _baton(ci: CanvasItem, skin: String) -> void:
	var colors := Skins.palette(skin)
	var wood: Color = colors.get("base", Color("#bd8b54"))
	var shade: Color = colors.get("shadow", Color("#634029"))
	var light: Color = colors.get("light", Color("#ead2a1"))
	_bar(ci, -15, 43, 0, INK, 7.0)
	_bar(ci, -14, 42, 0, shade, 5.5)
	_bar(ci, -13, 42, -0.5, wood, 4.0)
	_bar(ci, -12, 41, -1.7, light, 0.9)
	_material_marks(ci, 12, 39, 1.5, skin, colors)
	_bar(ci, -10, 9, 0, colors.get("grip", Color("#37373d")), 5.8)
	for j in range(-3, 3):
		ci.draw_line(Vector2(j * 3.0 - 1, 2.6), Vector2(j * 3.0 + 1, -2.6), colors.get("accent", Color("#ad8a66")), 0.8, true)
	for x in [-12.0, 11.0, 40.0]:
		_bar(ci, x - 0.8, x + 0.8, 0, colors.get("accent", Color("#d6b778")), 5.2)


static func _practice_sword(ci: CanvasItem, skin: String) -> void:
	var colors := Skins.palette(skin)
	var wood: Color = colors.get("base", Color("#b47c43"))
	var light: Color = colors.get("light", Color("#eed19b"))
	var shade: Color = colors.get("shadow", Color("#65412b"))
	var shape := PackedVector2Array([Vector2(10, -4.4), Vector2(49, -4.0), Vector2(66, -2.5), Vector2(70, -0.2), Vector2(67, 2.3), Vector2(48, 3.6), Vector2(10, 4.4)])
	ci.draw_colored_polygon(shape, shade)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(11, -3.5), Vector2(49, -3.2), Vector2(66, -1.6), Vector2(69, -0.2), Vector2(48, 0.1), Vector2(11, 0.5)]), wood)
	ci.draw_polyline(PackedVector2Array([Vector2(12, -3.7), Vector2(49, -3.4), Vector2(65, -2.0)]), light, 1.0, true)
	_material_marks(ci, 16, 59, 2.1, skin, colors)
	var outline := shape.duplicate()
	outline.append(shape[0])
	ci.draw_polyline(outline, INK, 1.0, true)
	_bar(ci, -16, 10, 0, INK, 7.0)
	_bar(ci, -15, 10, -0.3, colors.get("grip", Color("#3b302c")), 5.2)
	for j in range(-4, 3):
		ci.draw_line(Vector2(j * 3.1 - 1, 2.3), Vector2(j * 3.1 + 1, -2.3), colors.get("accent", Color("#bb9a70")), 0.9, true)
	ci.draw_line(Vector2(10, -9), Vector2(10, 9), INK, 5.2, true)
	ci.draw_line(Vector2(10, -8), Vector2(10, 8), colors.get("accent", Color("#9a6740")), 3.2, true)
