extends RefCounted
## Authored in the same units as character.json. Loadout compiles these once per
## character/rarity. The sim and the weapon renderer share the resulting hit windows.
@warning_ignore_start("integer_division")

const ATTACKS := [
	"light1", "light2", "light3", "light_side", "light_up", "light_down",
	"heavy_side", "heavy_up", "heavy_down", "air_n", "air_f", "air_b", "air_u", "air_d"]
const COMBO := ["weapon_light1", "weapon_light2", "weapon_light3"]


static func for_fighter(id: String, unarmed: Dictionary) -> Dictionary:
	var moves: Dictionary
	match id:
		"kyle": moves = _extended_staff()
		"kaden": moves = _dual_swords()
		"gavin": moves = _pressure_staff()
		"isaiah": moves = _power_staff(unarmed)
		"logan": moves = _vaulting_staff()
		_: moves = _training_staff()
	var trail := "sword" if id == "kaden" else "staff"
	for attack: String in ATTACKS:
		var move: Dictionary = moves[attack]
		move["trail"] = trail
		var heavy := attack.begins_with("heavy_")
		if heavy:
			var charge: Dictionary = unarmed[attack].get("charge", {"max": 60, "dmg": 35, "kb": 22}).duplicate()
			# The body holds the windup until release, then starts its swing.
			charge["at"] = int(move["hits"][0]["from"]) - 4
			for step: Dictionary in move.get("motion", []):
				charge["at"] = mini(charge["at"], step["at"])
			move["charge"] = charge
		for hit: Dictionary in move["hits"]:
			hit["kind"] = "heavy" if heavy else trail
	return moves


## Adjacent phases of one arc share a group. A second group can hit the same
## opponent again, e.g. on the return stroke of a different blade.
static func _hit(start: int, end: int, box: Array, damage: int, angle: int, base: int,
		growth: int, stun: int, group: int = 0) -> Dictionary:
	return {"from": start, "to": end, "box": box, "dmg": damage, "angle": angle,
		"base_kb": base, "growth": growth, "hitstun": stun, "group": group}


## The selected reach, turn, lift, sweep and airborne body clips all use
## frame 1 at contact. Re-chamber between separate strokes of a multi-hit.
static func _move(label: String, anim: String, action: String, total: int, hits: Array,
		options: Dictionary = {}) -> Dictionary:
	var keys := [[0, 0]]
	var end := -1
	for hit: Dictionary in hits:
		if hit["from"] > end:
			if end >= 0:
				keys.append([end, 2])
			keys.append([hit["from"], 1])
		end = maxi(end, int(hit["to"]) + 1)
	keys.append([end, 2])
	if anim.begins_with("air_") or anim.begins_with("light_"):
		keys.append([(end + total) / 2, 3])
	var move := {"name": label, "anim": anim, "total": total, "iasa": total - mini(5, total / 8),
		"keys": keys, "hits": hits, "extra": {}}
	move.merge(options, true)
	move["extra"]["weapon_action"] = action
	return move


static func _link(at: int, next: String, on_hit: Array) -> Dictionary:
	return {"from": at, "into": [next] if next != "" else [], "hit_from": at, "hit_into": on_hit}


## Kyle changes ends rapidly. The extended staff can poke from far outside
## kick range, with narrow thrusts and relatively light damage per hit.
static func _extended_staff() -> Dictionary:
	return {
		"light1": _move("Lead-End Tap", "light1", "thrust", 17, [
			_hit(4, 5, [6, -132, 168, 32], 24, 20, 125, 40, 12)],
			{"cancel": _link(8, COMBO[1], ["weapon_light_up", "weapon_light_down", "special_n", "grab"])}),
		"light2": _move("Reverse-End Snap", "light2", "swing", 20, [
			_hit(5, 7, [4, -143, 182, 40], 30, 24, 155, 55, 15)],
			{"motion": [{"at": 2, "vx": 180}], "cancel": _link(10, COMBO[2], ["weapon_heavy_up", "special_s"])}),
		"light3": _move("Full-Turn Staff", "throw_f", "spin", 39, [
			_hit(7, 8, [-148, -122, 149, 46], 49, 139, 565, 905, 10),
			_hit(9, 12, [0, -146, 198, 56], 60, 39, 610, 1070, 12)],
			{"motion": [{"at": 5, "vx": 265}]}),
		"light_side": _move("Sliding Long Thrust", "grab", "thrust", 33, [
			_hit(8, 10, [18, -113, 206, 30], 57, 31, 405, 645, 11)],
			{"motion": [{"at": 3, "vx": 355}], "cancel": _link(14, "", ["jump", "special_s"])}),
		"light_up": _move("Rising Whirl", "light_up", "rise", 29, [
			_hit(6, 7, [8, -177, 149, 98], 51, 69, 530, 410, 13),
			_hit(8, 10, [-28, -284, 110, 177], 55, 84, 590, 445, 13)],
			{"cancel": _link(13, "", ["jump", "special_u"])}),
		"light_down": _move("Skimming Sweep", "light_down", "sweep", 27, [
			_hit(6, 8, [0, -34, 186, 34], 42, 72, 405, 280, 13)],
			{"cancel": _link(12, "", ["weapon_light_up", "jump", "special_n"])}),
		"heavy_side": _move("Long Staff Breaker", "light2", "thrust", 54, [
			_hit(17, 20, [14, -135, 218, 45], 122, 39, 740, 1770, 14)],
			{"motion": [{"at": 14, "vx": 295}]}),
		"heavy_up": _move("Spiral Lift", "throw_u", "rise", 51, [
			_hit(14, 16, [-70, -170, 191, 101], 28, 89, 195, 60, 12),
			_hit(20, 24, [-55, -301, 150, 205], 89, 88, 730, 1690, 13, 1)]),
		"heavy_down": _move("Low Orbit", "light_down", "sweep", 50, [
			_hit(14, 17, [-4, -48, 197, 48], 108, 31, 680, 1560, 14),
			_hit(18, 21, [-190, -51, 188, 51], 102, 149, 650, 1510, 13)]),
		"air_n": _move("Whirling Guard", "air_n", "spin", 32, [
			_hit(5, 7, [-10, -130, 162, 52], 57, 44, 430, 805, 10),
			_hit(8, 11, [-146, -120, 148, 50], 52, 136, 410, 755, 10)], {"landing_lag": 8}),
		"air_f": _move("Twin-End Flurry", "air_f", "swing", 37, [
			_hit(6, 8, [8, -128, 163, 43], 26, 26, 140, 45, 13),
			_hit(12, 15, [8, -135, 189, 48], 53, 43, 480, 955, 11, 1)], {"landing_lag": 11}),
		"air_b": _move("Rear Extension", "air_b", "reverse", 35, [
			_hit(8, 11, [-187, -123, 175, 41], 79, 141, 535, 1220, 11)], {"landing_lag": 11}),
		"air_u": _move("High Rotor", "air_u", "rise", 33, [
			_hit(6, 10, [-73, -270, 155, 137], 60, 84, 455, 815, 11)], {"landing_lag": 9}),
		"air_d": _move("Spring Pole", "air_d", "dive", 42, [
			_hit(11, 16, [-20, -72, 55, 165], 85, 279, 440, 955, 14)],
			{"landing_lag": 14, "extra": {"bounce": 470}})}


## Kaden alternates blade hands, crosses both for the finisher and can
## carry a rising or descending cut into the air. Only separate cuts re-hit.
## Fit the 60 px blades after the reach stat scales the outer edges (106%
## at standard). FighterView uses hold for the off-hand cut and special_s
## for both crosses, so all three combo strokes reach about 143 px.
static func _dual_swords() -> Dictionary:
	return {
		"light1": _move("Lead Blade", "grab", "swing", 22, [
			_hit(5, 7, [36, -151, 98, 47], 37, 18, 135, 50, 16)],
			{"motion": [{"at": 2, "vx": 155}], "cancel": _link(10, COMBO[1], ["weapon_light_down", "grab"])}),
		"light2": _move("Off-Hand Cut", "throw_u", "reverse", 27, [
			_hit(7, 10, [36, -157, 97, 46], 45, 26, 165, 65, 20)],
			{"motion": [{"at": 1, "vx": 525}], "cancel": _link(13, COMBO[2], ["weapon_heavy_up", "special_n"])}),
		# The off-hand step already closes the gap. Plant before rising so the
		# crossing blades catch a nearby opponent as well as one at the tip.
		"light3": _move("Crossed Finish", "grab", "cross", 44, [
			_hit(11, 15, [36, -127, 99, 73], 85, 45, 755, 1300, 13)],
			{"motion": [{"at": 0, "vx": 0}, {"at": 7, "vx": 85, "vy": -325}], "landing_lag": 8,
			"extra": {"impact": 355, "drift": 30}}),
		"light_side": _move("Passing Blades", "throw_u", "swing", 38, [
			_hit(8, 10, [26, -162, 86, 46], 29, 24, 140, 50, 13),
			_hit(14, 17, [14, -164, 82, 46], 51, 36, 505, 850, 12, 1)],
			{"motion": [{"at": 5, "vx": 335}, {"at": 10, "vx": 450}],
			"cancel": _link(20, "", ["jump", "special_s"])}),
		"light_up": _move("Flanking Blades", "throw_u", "rise", 35, [
			_hit(7, 9, [24, -178, 89, 66], 65, 74, 620, 525, 13),
			_hit(10, 12, [8, -218, 66, 90], 72, 84, 675, 565, 13)],
			{"cancel": _link(16, "", ["jump", "special_u"])}),
		"light_down": _move("Low Scissors", "light_down", "sweep", 32, [
			_hit(8, 11, [32, -70, 88, 49], 59, 73, 505, 370, 14),
			_hit(8, 11, [-18, -32, 44, 31], 59, 73, 505, 370, 14)],
			{"cancel": _link(15, "", ["weapon_light_up", "jump"])}),
		"heavy_side": _move("Cross Breaker", "grab", "cross", 60, [
			_hit(19, 20, [34, -125, 100, 64], 158, 40, 855, 1890, 15),
			_hit(21, 23, [34, -128, 104, 74], 144, 37, 775, 1780, 14)],
			{"motion": [{"at": 14, "vx": 340}]}),
		# The second cut catches the first cut's tip before turning overhead.
		"heavy_up": _move("Twin Ascension", "throw_u", "rise", 58, [
			_hit(15, 18, [20, -177, 91, 66], 39, 88, 275, 75, 15),
			_hit(22, 23, [20, -190, 97, 74], 106, 87, 810, 1700, 15, 1),
			_hit(24, 26, [14, -218, 69, 108], 106, 87, 810, 1700, 15, 1)],
			{"motion": [{"at": 18, "vy": -435}], "landing_lag": 13}),
		"heavy_down": _move("Split Sweep", "light_down", "sweep", 57, [
			_hit(17, 21, [12, -69, 111, 46], 139, 33, 780, 1680, 14),
			_hit(17, 21, [-86, -45, 86, 43], 131, 147, 750, 1610, 14)]),
		"air_n": _move("Twin Blade Spin", "air_n", "spin", 42, [
			_hit(6, 9, [0, -158, 111, 82], 30, 74, 130, 45, 15),
			_hit(6, 9, [-82, -132, 82, 82], 30, 74, 130, 45, 15),
			_hit(13, 17, [0, -160, 118, 84], 63, 45, 510, 1040, 11, 1),
			_hit(13, 17, [-85, -138, 85, 82], 63, 135, 510, 1040, 11, 1)],
			{"landing_lag": 11, "extra": {"float": [4, 15, 60]}}),
		"air_f": _move("Flying Crosscut", "air_f", "cross", 44, [
			_hit(10, 14, [0, -150, 86, 63], 111, 39, 630, 1390, 12)],
			{"motion": [{"at": 5, "vx": 315, "set": false}], "landing_lag": 13}),
		"air_b": _move("Reverse Edge", "air_b", "reverse", 41, [
			_hit(8, 12, [-44, -134, 42, 48], 110, 142, 640, 1480, 12)],
			{"motion": [{"at": 3, "vx": -285, "set": false}], "landing_lag": 13}),
		"air_u": _move("Skyward Blades", "air_u", "rise", 39, [
			_hit(7, 13, [-10, -171, 49, 103], 94, 85, 570, 1110, 12)], {"landing_lag": 11}),
		"air_d": _move("Descending Blades", "air_d", "dive", 48, [
			_hit(10, 19, [-46, -116, 126, 62], 128, 284, 590, 1330, 16)],
			{"motion": [{"at": 3, "vy": -95}, {"at": 10, "vx": 290, "vy": 1050}],
			"landing_lag": 16, "extra": {"drift": 22, "bounce": 355, "impact": 620}})}


## Gavin can change levels, close distance or jump out of a confirmed
## strike. Little launch on the initial blows keeps his opponent in reach.
static func _pressure_staff() -> Dictionary:
	return {
		"light1": _move("Guard Tap", "light1", "thrust", 18, [
			_hit(5, 6, [8, -144, 114, 35], 30, 16, 120, 35, 13)],
			{"motion": [{"at": 2, "vx": 140}], "cancel": _link(9, COMBO[1],
			["weapon_light_up", "weapon_light_down", "special_s", "grab"])}),
		"light2": _move("Short-End Hook", "throw_f", "swing", 23, [
			_hit(6, 8, [2, -125, 130, 51], 42, 22, 145, 55, 17)],
			{"motion": [{"at": 3, "vx": 235}], "cancel": _link(11, COMBO[2],
			["weapon_light_down", "weapon_heavy_up", "special_n", "jump"])}),
		"light3": _move("Driving Staff", "grab", "thrust", 36, [
			_hit(9, 12, [8, -129, 143, 46], 67, 37, 660, 1075, 13)],
			{"motion": [{"at": 6, "vx": 325}]}),
		"light_side": _move("Skip-Step Double", "light1", "swing", 33, [
			_hit(7, 8, [4, -145, 126, 41], 21, 18, 120, 35, 10),
			_hit(12, 14, [8, -118, 144, 46], 43, 30, 495, 640, 11, 1)],
			{"motion": [{"at": 3, "vx": 380}, {"at": 10, "vx": 205}],
			"cancel": _link(17, "", ["jump", "special_s"])}),
		"light_up": _move("Inside Lift", "throw_u", "rise", 27, [
			_hit(6, 10, [-14, -229, 106, 142], 55, 81, 580, 395, 14)],
			{"cancel": _link(12, "", ["jump", "special_u"])}),
		"light_down": _move("Low Check", "light_down", "sweep", 25, [
			_hit(6, 9, [4, -49, 131, 48], 46, 64, 355, 260, 15)],
			{"cancel": _link(11, "", ["weapon_light_up", "weapon_light_side", "special_n", "jump"])}),
		"heavy_side": _move("Stepping Body Blow", "grab", "thrust", 53, [
			_hit(16, 19, [14, -124, 147, 44], 130, 35, 750, 1610, 14)],
			{"motion": [{"at": 11, "vx": 395}]}),
		"heavy_up": _move("Rising Double", "throw_u", "rise", 51, [
			_hit(12, 14, [-6, -144, 122, 98], 32, 84, 195, 45, 14),
			_hit(19, 23, [-27, -263, 135, 172], 86, 83, 720, 1530, 14, 1)],
			{"motion": [{"at": 16, "vx": 95, "vy": -255}], "landing_lag": 8}),
		"heavy_down": _move("Turning Leg Sweep", "light_down", "sweep", 47, [
			_hit(14, 17, [2, -57, 149, 56], 112, 34, 685, 1470, 14),
			_hit(18, 20, [-96, -52, 96, 52], 96, 143, 615, 1290, 13)]),
		"air_n": _move("Compact Turn", "air_n", "spin", 31, [
			_hit(5, 10, [-72, -137, 182, 62], 67, 55, 475, 810, 11)],
			{"landing_lag": 8, "cancel": _link(13, "", ["jump"])}),
		"air_f": _move("Air Push", "air_f", "thrust", 35, [
			_hit(7, 11, [9, -116, 145, 41], 80, 28, 565, 1020, 11)],
			{"motion": [{"at": 6, "vx": 130, "set": false}], "landing_lag": 10}),
		"air_b": _move("Blind-Side Snap", "air_b", "reverse", 34, [
			_hit(7, 10, [-132, -139, 130, 47], 78, 144, 535, 1120, 11)], {"landing_lag": 9}),
		"air_u": _move("Quick High Guard", "air_u", "rise", 32, [
			_hit(6, 10, [-38, -238, 110, 128], 70, 86, 510, 915, 11)], {"landing_lag": 8}),
		"air_d": _move("Short-End Drop", "air_d", "dive", 39, [
			_hit(10, 14, [-12, -83, 92, 134], 94, 288, 490, 1090, 14)], {"landing_lag": 13})}


## Isaiah trades 7% of both launch components for reach and wider arcs.
## Start with the corresponding unarmed strike so his six-star stat and
## charge multiplier still apply exactly once, at every damage percentage.
static func _power_hit(base: Dictionary, start: int, end: int, box: Array, rear: bool = false) -> Dictionary:
	var h: Dictionary = base["hits"][0]
	var angle := int(h["angle"])
	return _hit(start, end, box, int(h["dmg"]), 180 - angle if rear else angle,
		int(h["base_kb"]) * 93 / 100, int(h["growth"]) * 93 / 100, int(h.get("hitstun", 12)))


static func _power_staff(base: Dictionary) -> Dictionary:
	return {
		"light1": _move("Measured Jab", "light1", "thrust", 26, [
			_power_hit(base.light1, 7, 10, [6, -134, 121, 37])],
			{"cancel": _link(12, COMBO[1], ["weapon_light_down", "grab"])}),
		"light2": _move("Waist Sweep", "throw_f", "swing", 31, [
			_power_hit(base.light2, 8, 12, [0, -115, 144, 62])],
			{"motion": [{"at": 5, "vx": 205}], "cancel": _link(15, COMBO[2], ["weapon_heavy_down", "special_n"])}),
		"light3": _move("Planted Drive", "grab", "thrust", 47, [
			_power_hit(base.light3, 12, 17, [8, -130, 154, 53])],
			{"motion": [{"at": 8, "vx": 275}]}),
		"light_side": _move("Guarding Arc", "throw_f", "swing", 39, [
			_power_hit(base.light_side, 10, 12, [8, -151, 125, 68]),
			_power_hit(base.light_side, 13, 16, [6, -119, 145, 75])],
			{"cancel": _link(20, "", ["special_s"])}),
		"light_up": _move("Rising Lever", "throw_u", "rise", 37, [
			_power_hit(base.light_up, 9, 11, [0, -156, 124, 86]),
			_power_hit(base.light_up, 12, 15, [-38, -242, 146, 145])],
			{"cancel": _link(19, "", ["jump", "special_u"])}),
		"light_down": _move("Clearing Sweep", "light_down", "sweep", 36, [
			_power_hit(base.light_down, 9, 12, [0, -50, 151, 50]),
			_power_hit(base.light_down, 13, 15, [-105, -49, 105, 49], true)],
			{"cancel": _link(18, "", ["weapon_light_up", "jump"])}),
		"heavy_side": _move("Turning Breaker", "throw_f", "spin", 64, [
			_power_hit(base.heavy_side, 18, 20, [-135, -136, 135, 66], true),
			_power_hit(base.heavy_side, 21, 26, [0, -149, 158, 76])],
			{"motion": [{"at": 15, "vx": 195}]}),
		"heavy_up": _move("Overhead Wheel", "throw_u", "rise", 59, [
			_power_hit(base.heavy_up, 17, 19, [0, -187, 137, 116]),
			_power_hit(base.heavy_up, 20, 23, [-70, -271, 159, 170]),
			_power_hit(base.heavy_up, 24, 26, [-114, -194, 114, 109], true)]),
		"heavy_down": _move("Ground Clearance", "throw_f", "sweep", 61, [
			_power_hit(base.heavy_down, 18, 22, [0, -100, 137, 94]),
			_power_hit(base.heavy_down, 23, 27, [-155, -84, 155, 80], true)]),
		"air_n": _move("Wide Guard", "air_n", "spin", 41, [
			_power_hit(base.air_n, 8, 11, [0, -136, 135, 65]),
			_power_hit(base.air_n, 12, 15, [-124, -136, 124, 65], true)], {"landing_lag": 12}),
		"air_f": _move("Braced Air Thrust", "air_f", "thrust", 45, [
			_power_hit(base.air_f, 11, 16, [6, -126, 152, 52])], {"landing_lag": 14}),
		"air_b": _move("Turning Back Swing", "air_b", "reverse", 46, [
			_power_hit(base.air_b, 11, 16, [-132, -127, 128, 61])], {"landing_lag": 14}),
		"air_u": _move("High Barrier", "air_u", "rise", 42, [
			_power_hit(base.air_u, 9, 15, [-70, -254, 159, 143])], {"landing_lag": 12}),
		"air_d": _move("Falling Hammer", "air_d", "dive", 52, [
			_power_hit(base.air_d, 14, 19, [-21, -97, 113, 171])],
			{"motion": [{"at": 14, "vy": 645}], "landing_lag": 17, "extra": {"impact": 465}})}


## Logan steps into short vaults during his swings.
## He can chase a lift with a jump or spring back up off a connected dive.
static func _vaulting_staff() -> Dictionary:
	return {
		"light1": _move("Forward Check", "grab", "thrust", 23, [
			_hit(6, 8, [8, -135, 112, 36], 33, 22, 140, 45, 16)],
			{"cancel": _link(11, COMBO[1], ["weapon_light_up", "grab"])}),
		"light2": _move("Rising Return", "light1", "swing", 27, [
			_hit(7, 10, [4, -143, 131, 58], 43, 34, 175, 65, 19)],
			{"motion": [{"at": 3, "vx": 240}], "cancel": _link(13, COMBO[2], ["jump", "special_n"])}),
		"light3": _move("Vaulting Swing", "air_n", "spin", 41, [
			_hit(10, 14, [0, -116, 146, 71], 74, 47, 670, 1120, 13)],
			{"motion": [{"at": 5, "vx": 325, "vy": -425}], "landing_lag": 8,
			"extra": {"drift": 45, "impact": 305}}),
		"light_side": _move("Skipping Thrust", "air_f", "thrust", 36, [
			_hit(9, 13, [8, -102, 146, 43], 67, 32, 490, 765, 12)],
			{"motion": [{"at": 5, "vx": 395, "vy": -235}], "landing_lag": 7}),
		"light_up": _move("Vault Starter", "throw_u", "rise", 32, [
			_hit(7, 11, [-18, -236, 112, 151], 61, 83, 610, 460, 13)],
			{"cancel": _link(14, "", ["jump", "special_u"])}),
		"light_down": _move("Pivot Sweep", "light_down", "sweep", 31, [
			_hit(8, 11, [0, -47, 139, 46], 52, 71, 415, 340, 13)],
			{"cancel": _link(14, "", ["weapon_light_up", "jump"])}),
		"heavy_side": _move("Leaping Arc", "air_n", "swing", 55, [
			_hit(17, 22, [4, -119, 157, 74], 138, 43, 765, 1690, 14)],
			{"motion": [{"at": 11, "vx": 360, "vy": -485}], "landing_lag": 14, "extra": {"impact": 400}}),
		"heavy_up": _move("Pole Vault", "air_u", "rise", 53, [
			_hit(14, 16, [-8, -168, 132, 106], 38, 86, 310, 80, 14),
			_hit(20, 24, [-50, -234, 146, 165], 91, 86, 730, 1540, 14, 1)],
			{"motion": [{"at": 17, "vy": -525}], "landing_lag": 13}),
		"heavy_down": _move("Cartwheel Sweep", "light_down", "sweep", 54, [
			_hit(15, 17, [-109, -58, 109, 55], 110, 144, 640, 1390, 13),
			_hit(18, 22, [0, -59, 156, 59], 122, 38, 705, 1510, 14)]),
		"air_n": _move("Suspended Whirl", "air_n", "spin", 35, [
			_hit(6, 9, [-97, -136, 103, 57], 67, 136, 455, 880, 10),
			_hit(10, 14, [0, -137, 124, 61], 79, 45, 505, 965, 11)],
			{"landing_lag": 8, "extra": {"float": [4, 14, 55]}}),
		"air_f": _move("Gliding Swing", "air_f", "swing", 38, [
			_hit(8, 12, [4, -132, 142, 64], 90, 39, 575, 1190, 12)],
			{"motion": [{"at": 5, "vx": 210, "set": false}], "landing_lag": 10}),
		"air_b": _move("Reverse Vault", "air_b", "reverse", 37, [
			_hit(8, 12, [-139, -125, 135, 52], 94, 141, 590, 1280, 12)],
			{"motion": [{"at": 6, "vx": -145, "set": false}], "landing_lag": 11}),
		"air_u": _move("Somersault Lift", "air_u", "rise", 35, [
			_hit(6, 12, [-61, -256, 138, 129], 82, 85, 540, 1020, 12)],
			{"landing_lag": 9, "cancel": _link(15, "", ["jump"])}),
		"air_d": _move("Rebounding Plant", "air_d", "dive", 44, [
			_hit(10, 17, [-20, -69, 73, 147], 104, 277, 515, 1150, 15)],
			{"motion": [{"at": 10, "vy": 725}], "landing_lag": 14, "extra": {"bounce": 640, "impact": 375}})}


## Noel and new characters without a dedicated style get a short training staff.
## The simple straight combination has generous links, with no automatic jumps.
static func _training_staff() -> Dictionary:
	return {
		"light1": _move("Staff Tap", "light1", "thrust", 24, [
			_hit(6, 8, [8, -137, 104, 34], 34, 18, 150, 45, 16)],
			{"cancel": _link(11, COMBO[1], ["weapon_light_down", "grab"])}),
		"light2": _move("Return Tap", "light2", "swing", 28, [
			_hit(7, 10, [4, -130, 118, 42], 40, 22, 170, 65, 21)],
			{"motion": [{"at": 4, "vx": 205}], "cancel": _link(13, COMBO[2], ["weapon_light_up", "special_n"])}),
		"light3": _move("Two-Handed Push", "grab", "thrust", 43, [
			_hit(11, 15, [6, -132, 130, 46], 78, 38, 655, 1110, 13)],
			{"motion": [{"at": 8, "vx": 300}]}),
		"light_side": _move("Long Poke", "grab", "thrust", 35, [
			_hit(10, 13, [10, -122, 132, 33], 66, 36, 475, 785, 11)],
			{"motion": [{"at": 6, "vx": 240}]}),
		"light_up": _move("Staff Lift", "light_up", "rise", 34, [
			_hit(9, 13, [-12, -236, 86, 142], 65, 81, 605, 600, 12)],
			{"cancel": _link(17, "", ["jump", "special_u"])}),
		"light_down": _move("Ankle Tap", "light_down", "sweep", 32, [
			_hit(8, 11, [2, -39, 121, 38], 54, 69, 420, 390, 13)]),
		"heavy_side": _move("Braced Thrust", "light2", "thrust", 58, [
			_hit(19, 23, [10, -141, 142, 46], 143, 41, 775, 1830, 15)],
			{"motion": [{"at": 16, "vx": 235}]}),
		"heavy_up": _move("Overhead Press", "throw_u", "rise", 55, [
			_hit(17, 22, [-32, -255, 104, 174], 135, 87, 780, 1740, 14)]),
		"heavy_down": _move("Low Staff Swing", "light_down", "sweep", 54, [
			_hit(17, 22, [-8, -57, 140, 56], 130, 51, 720, 1560, 14)]),
		"air_n": _move("Jumping Swing", "air_n", "swing", 35, [
			_hit(7, 12, [-38, -138, 140, 52], 71, 46, 455, 945, 10)], {"landing_lag": 10}),
		"air_f": _move("Jumping Poke", "air_f", "thrust", 40, [
			_hit(9, 13, [5, -130, 128, 38], 86, 40, 520, 1180, 11)], {"landing_lag": 12}),
		"air_b": _move("Back Tap", "air_b", "reverse", 39, [
			_hit(9, 13, [-119, -132, 115, 46], 91, 140, 560, 1270, 11)], {"landing_lag": 12}),
		"air_u": _move("High Poke", "air_u", "rise", 36, [
			_hit(8, 12, [-35, -242, 85, 113], 75, 86, 490, 925, 10)], {"landing_lag": 10}),
		"air_d": _move("Staff Plant", "air_d", "dive", 43, [
			_hit(12, 17, [-16, -61, 57, 116], 93, 280, 475, 1010, 13)], {"landing_lag": 14})}
