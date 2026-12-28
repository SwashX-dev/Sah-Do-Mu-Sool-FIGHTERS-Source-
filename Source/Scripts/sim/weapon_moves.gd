extends RefCounted
## Authored in the same units as character.json. Loadout compiles these once per
## character/rarity. The sim and the weapon renderer share the resulting hit windows.
@warning_ignore_start("integer_division")

const ATTACKS := [
	"light1", "light2", "light3", "light_side", "light_up", "light_down",
	"heavy_side", "heavy_up", "heavy_down", "air_n", "air_f", "air_b", "air_u", "air_d"]
const COMBO := ["weapon_light1", "weapon_light2", "weapon_light3"]
## Their light2 drawing is a kick with both fists at the chin. Strike with the
## two-handed reach instead. Pose only: timing, reach and damage are unchanged.
const KICKING_LIGHT2 := ["jonathan", "kaden", "isaiah", "logan", "jovanni"]
## The same for a light_up that is drawn as a high kick: lift with both hands.
const KICKING_LIGHT_UP := ["jovanni", "natalie", "younggeorge"]


## Fighters with their own way of handling a plain bamboo staff.
const PERSONAL := ["gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan"]
## Body height each shared kit was authored on. Personal kits were authored on their own fighter.
const RIGS := {"extended": 160, "dual_swords": 186}
const BLADES := ["sword", "dual_swords", "steel_sword"]


static func for_fighter(id: String, unarmed: Dictionary, weapon: Dictionary = {}, authored_height: int = 173,
		donor_height: int = 0, body_id: String = "") -> Dictionary:
	var kit: String = weapon.get("kit", "signature")
	if kit == "signature":
		kit = {"kyle": "extended", "kaden": "dual_swords"}.get(id, "bamboo" if id in PERSONAL else "training")
	var moves: Dictionary
	var rig: int = RIGS.get(kit, 173)
	match kit:
		"extended":
			moves = _extended_staff()
		"dual_swords":
			moves = _dual_swords()
		"training":
			moves = _training_staff()
		"bamboo" when id in PERSONAL:
			rig = donor_height if donor_height > 0 else authored_height
			match id:
				"gavin": moves = _pressure_staff()
				"isaiah": moves = _power_staff(unarmed)
				"logan": moves = _vaulting_staff()
				_: moves = _new_staff(id)
		"steel_sword", "spear", "fans", "training_cane", "cane": moves = _master_kit(kit)
		"short_bow": moves = _short_bow()
		"longbow": moves = _longbow()
		_: moves = _shop_kit(kit)
	if rig != authored_height:
		# Scale vertical contact to the actual body; horizontal weapon length
		# is independent of height.
		for move: Dictionary in moves.values():
			for hit: Dictionary in move.hits:
				hit.box[1] = int(hit.box[1]) * authored_height / rig
				hit.box[3] = maxi(1, int(hit.box[3]) * authored_height / rig)
			if move.extra.has("projectile"):
				move.extra.projectile.y = int(move.extra.projectile.y) * authored_height / rig
	var kind: String = weapon.get("kind", "dual_swords" if id == "kaden" else "staff")
	var trail := "sword" if kind in BLADES else "staff"
	# A custom fighter borrows the techniques, but the drawings belong to the body.
	var drawn := id if body_id.is_empty() else body_id
	for attack: String in ATTACKS:
		var move: Dictionary = moves[attack]
		if drawn in KICKING_LIGHT2 and move["anim"] == "light2":
			move["anim"] = "grab"
		elif drawn in KICKING_LIGHT_UP and move["anim"] == "light_up":
			move["anim"] = "throw_u"
			# The lift has three drawings, so recovery stays on the last one.
			move["keys"] = move["keys"].filter(func(key: Array) -> bool: return key[1] < 3)
		move["trail"] = trail
		move["extra"]["weapon_kind"] = kind
		var heavy := attack.begins_with("heavy_")
		if heavy:
			var charge: Dictionary = unarmed[attack].get("charge", {"max": 60, "dmg": 35, "kb": 22}).duplicate()
			# The body holds the windup until release, then starts its swing.
			# A bow holds at full draw and looses right after the button is released.
			var contact: int = move["hits"][0]["from"] if not move["hits"].is_empty() else move["extra"]["projectile"]["at"]
			charge["at"] = contact - 4
			for step: Dictionary in move.get("motion", []):
				charge["at"] = mini(charge["at"], step["at"])
			move["charge"] = charge
		for hit: Dictionary in move["hits"]:
			hit["kind"] = "heavy" if heavy else trail
	return moves


## Complete kits in ATTACKS order. Each row authors its own timing, contact
## geometry and launch. Shared construction only supplies pose/cancel wiring.
## [name,total,from,to,x,y,w,h,damage,angle,base,growth,stun,optional move fields]
static func _table(rows: Array) -> Dictionary:
	var animations := ["light1", "light2", "grab", "grab", "light_up", "light_down",
		"light2", "throw_u", "light_down", "air_n", "air_f", "air_b", "air_u", "air_d"]
	var actions := ["thrust", "swing", "thrust", "thrust", "rise", "sweep",
		"thrust", "rise", "sweep", "spin", "swing", "reverse", "rise", "dive"]
	var result := {}
	for index in ATTACKS.size():
		var row: Array = rows[index]
		var options: Dictionary = row[13].duplicate(true) if row.size() > 13 else {}
		var hits: Array = [_hit(row[2], row[3], [row[4], row[5], row[6], row[7]], row[8], row[9], row[10], row[11], row[12])]
		# Extra contacts of the same stroke, or a second stroke in its own group.
		for extra: Array in options.get("also", []):
			hits.append(_hit(extra[0], extra[1], [extra[2], extra[3], extra[4], extra[5]], extra[6], extra[7], extra[8], extra[9], extra[10],
				extra[11] if extra.size() > 11 else 0))
		options.erase("also")
		if index < 2:
			options["cancel"] = _link(int(row[3]) + 3, COMBO[index + 1], ["weapon_light_up", "weapon_light_down", "grab"])
		if index == 1 and not options.has("motion"):
			options["motion"] = [{"at": 2, "vx": 145}]
		elif index == 2 and not options.has("motion"):
			options["motion"] = [{"at": 4, "vx": 265}]
		if index >= 9 and not options.has("landing_lag"):
			options["landing_lag"] = 10 if index != 13 else 14
		var action: String = options.get("action", actions[index])
		options.erase("action")
		result[ATTACKS[index]] = _move(row[0], animations[index], action, row[1], hits, options)
	return result


## Nolan changes levels quickly; Mason keeps broad defensive coverage;
## Owen drives from a planted stance; Jonathan angles long arcs down at
## shorter bodies. All four retain their own unarmed specials and throws.
static func _new_staff(id: String) -> Dictionary:
	match id:
		"nolan":
			return _table([
				["Quick-End Check",20,5,7,6,-116,118,35,30,18,115,35,18],
				["Compact Return",24,6,9,4,-117,133,42,39,24,145,45,22],
				["Turning Bamboo Drive",39,10,14,2,-120,149,55,72,39,650,1080,13,{"anim":"throw_f"}],
				["Slip-Step Poke",33,8,11,8,-108,143,36,62,32,470,740,12,{"motion":[{"at":4,"vx":290}]}],
				["Compact High Guard",30,7,11,-17,-214,105,131,58,83,575,420,14,{"cancel":_link(14,"",["jump","special_u"])}],
				["Low Pivot Check",29,6,10,0,-42,131,41,47,70,380,310,14,{"cancel":_link(13,"",["weapon_light_up","jump"])}],
				["Turning Staff Breaker",54,16,21,7,-120,154,49,132,39,740,1670,14,{"motion":[{"at":12,"vx":270}]}],
				["Rising Bamboo Wheel",51,14,20,-40,-239,130,164,124,87,735,1570,14],
				["Compact Low Orbit",50,15,21,-68,-57,217,56,120,47,670,1470,14],
				["Agile Air Wheel",33,6,11,-65,-123,193,58,68,49,470,860,11],
				["Airborne End Snap",36,8,12,5,-116,146,43,83,36,550,1090,12],
				["Turning Rear Tap",35,8,12,-134,-119,130,44,87,142,570,1180,12],
				["High Bamboo Flick",33,7,12,-43,-224,113,133,74,86,510,935,11],
				["Quick Staff Descent",42,11,17,-18,-65,72,131,97,280,490,1080,14,{"extra":{"bounce":430}}]])
		"mason":
			return _table([
				["Guarding Staff Tap",24,6,9,4,-113,120,37,33,18,120,40,19],
				["Intercepting Return",28,7,11,2,-116,136,45,41,22,150,55,23],
				["Rooted Bamboo Push",43,11,16,4,-118,151,51,76,39,660,1100,13],
				["Guarded Stop Thrust",36,9,14,7,-108,143,43,66,35,500,800,13],
				["Defensive High Lever",33,8,13,-31,-211,127,139,64,82,600,510,14,{"cancel":_link(16,"",["jump","special_u"])}],
				["Ankle Intercept",31,8,12,-16,-47,157,46,54,72,420,360,15],
				["Planted Staff Breaker",58,18,23,5,-120,155,53,140,40,775,1790,15],
				["Sheltering Arc",55,17,22,-51,-236,142,160,133,86,760,1690,15],
				["Rooted Leg Clearance",55,17,23,-82,-55,233,54,127,47,700,1550,15],
				["Covered Air Turn",36,7,13,-80,-121,208,62,72,52,490,920,12],
				["Airborne Stop Thrust",40,9,14,4,-111,145,48,86,37,565,1170,12],
				["Retreating End Strike",39,9,14,-137,-117,135,48,90,141,580,1250,12],
				["Skyward Barrier",36,8,14,-50,-220,122,141,78,86,535,990,12],
				["Guarded Staff Plant",44,12,18,-21,-68,78,132,100,280,510,1130,14]])
		"owen":
			return _table([
				["Driving End Check",25,7,10,6,-139,123,40,37,18,125,40,20],
				["Braced Return Blow",30,8,12,2,-131,141,54,45,23,155,50,24],
				["Momentum Staff Drive",46,12,17,6,-134,157,58,84,38,705,1190,14,{"motion":[{"at":6,"vx":310}]}],
				["Advancing Bamboo Check",38,10,14,8,-125,151,50,74,31,520,860,13,{"motion":[{"at":5,"vx":330}]}],
				["Powerful Rising Lever",35,9,14,-20,-240,126,156,72,81,640,590,14],
				["Planted Shin Sweep",34,9,13,0,-56,149,55,62,66,455,400,14],
				["Charging Staff Breaker",62,19,25,10,-139,158,56,153,37,820,1870,15,{"motion":[{"at":14,"vx":355}]}],
				["Explosive High Press",59,18,24,-45,-265,142,182,145,86,815,1780,15],
				["Driving Ground Sweep",59,18,25,-82,-67,244,66,140,43,755,1680,15],
				["Airborne Body Guard",39,8,14,-72,-140,215,73,82,48,535,1020,12],
				["Flying Bamboo Drive",43,10,15,7,-131,154,52,98,35,615,1300,13,{"motion":[{"at":5,"vx":140,"set":false}]}],
				["Reverse Power Swing",43,10,15,-145,-133,141,56,103,141,640,1380,13],
				["High Power Lift",40,9,15,-48,-251,128,151,88,85,585,1120,12],
				["Falling Bamboo Hammer",49,14,20,-22,-82,93,152,116,282,570,1280,16,{"motion":[{"at":13,"vy":570}]}]])
		_:
			return _table([
				["Descending Staff Tap",24,6,9,6,-143,131,64,35,19,120,40,19],
				["Long Return Arc",28,7,11,3,-143,143,65,44,24,150,50,23],
				["High-to-Low Bamboo Drive",44,11,16,4,-153,158,89,81,42,690,1150,14,{"anim":"throw_f"}],
				["Extended Stop Thrust",36,9,13,9,-138,146,57,71,34,510,840,12],
				["Long Ascending Arc",34,8,13,-28,-280,137,191,69,84,635,560,14,{"cancel":_link(16,"",["jump","special_u"])}],
				["Long Ankle Reap",33,8,13,-11,-65,165,64,59,71,445,390,14],
				["Long Lever Breaker",58,18,23,7,-154,162,80,147,40,800,1850,15],
				["Towering Bamboo Arc",56,17,23,-48,-303,150,220,139,87,795,1740,15],
				["Descending Staff Axe",57,17,23,-10,-166,159,164,137,60,740,1640,15],
				["Long Air Crescent",37,7,13,-79,-157,221,89,78,50,515,980,12],
				["Far-Reaching Air Thrust",41,9,14,6,-149,155,64,94,37,600,1270,13],
				["Long Rear Extension",40,9,14,-150,-146,146,62,99,142,620,1350,13],
				["Overhead Bamboo Wheel",38,8,14,-53,-289,140,169,84,86,560,1080,12],
				["Falling Long Lever",47,13,19,-23,-110,94,192,111,277,550,1230,16,{"extra":{"bounce":450}}]])


static func _shop_kit(id: String) -> Dictionary:
	match id:
		"batons":
			return _table([
				["Lead Baton Tap",22,5,8,9,-135,95,40,32,18,110,35,20],
				["Off-Hand Baton",26,6,10,7,-131,108,46,40,23,140,45,24],
				["Crossing Baton Finish",41,10,15,5,-135,127,57,77,40,650,1110,14,{"anim":"throw_f"}],
				["Passing Baton Check",33,8,12,10,-126,113,43,65,31,460,770,12,{"motion":[{"at":4,"vx":250}]}],
				["Twin Baton Lift",32,7,12,-18,-219,101,136,63,82,590,530,13],
				["Low Baton Scissors",30,7,12,-26,-53,145,52,54,70,400,350,14],
				["Crossing Baton Breaker",56,17,22,8,-139,125,56,141,39,770,1780,15],
				["Twin Overhead Check",53,16,22,-33,-243,117,163,133,87,770,1690,14],
				["Low Crossing Sweep",52,16,22,-67,-61,193,60,126,48,705,1530,14],
				["Compact Baton Wheel",34,6,12,-70,-139,184,68,71,47,475,920,11],
				["Forward Baton Cut",38,8,13,7,-130,120,48,85,37,550,1150,12],
				["Rear Baton Snap",37,8,13,-115,-134,111,51,90,141,570,1240,12],
				["High Baton Guard",35,7,13,-40,-230,104,139,77,86,525,990,11],
				["Descending Baton Cross",44,11,17,-27,-73,80,136,101,280,505,1120,14]])
		"practice_sword":
			return _table([
				["Practice Sword Point",24,6,9,16,-137,107,38,34,18,115,40,20],
				["Returning Wooden Edge",28,7,11,10,-142,120,48,42,24,145,50,24],
				["Turning Wooden Cut",43,11,16,7,-144,139,67,79,42,665,1140,14,{"anim":"throw_f"}],
				["Stepping Sword Point",35,9,13,16,-126,126,40,68,33,495,820,12,{"motion":[{"at":5,"vx":240}]}],
				["Rising Wooden Edge",33,8,13,-19,-233,109,148,66,82,610,570,14],
				["Low Wooden Cut",32,8,13,0,-62,136,59,57,69,430,380,14],
				["Two-Handed Wooden Cut",58,18,23,13,-147,136,66,145,40,785,1820,15,{"anim":"throw_f"}],
				["High Wooden Arc",55,17,23,-34,-259,125,177,137,87,785,1730,15],
				["Descending Wooden Edge",55,17,23,2,-153,137,151,132,56,730,1600,15],
				["Airborne Wooden Arc",36,7,13,-61,-145,192,71,75,48,495,960,12],
				["Flying Wooden Cut",40,9,14,9,-139,130,59,90,38,580,1230,13],
				["Reverse Wooden Edge",39,9,14,-130,-137,125,55,95,142,600,1310,13],
				["Skyward Wooden Edge",37,8,14,-39,-247,113,150,81,86,545,1040,12],
				["Falling Wooden Point",46,12,18,-17,-88,70,151,106,279,530,1190,15]])
		"reinforced":
			return _table([
				["Braced Bamboo Tap",25,7,10,7,-139,116,39,35,18,115,40,21],
				["Weighted Return",29,8,12,3,-132,134,50,43,23,145,50,25],
				["Reinforced Staff Drive",45,12,17,5,-137,153,58,80,39,675,1130,14],
				["Braced Long Check",37,10,14,9,-125,144,45,69,33,500,820,13],
				["Reinforced High Lever",35,9,14,-25,-244,119,158,68,83,620,560,14],
				["Weighted Leg Sweep",34,9,14,-13,-58,160,57,58,68,430,390,15],
				["Reinforced Body Breaker",61,19,25,9,-143,151,57,147,39,795,1810,15],
				["Heavy Bamboo Press",58,18,24,-42,-269,137,184,139,87,790,1730,15],
				["Weighted Ground Sweep",58,18,24,-82,-65,237,64,134,46,725,1610,15],
				["Reinforced Air Guard",38,8,14,-76,-142,211,71,77,48,505,970,12],
				["Braced Aerial Drive",42,10,15,7,-133,146,51,92,37,590,1230,13],
				["Heavy Rear Swing",41,10,15,-140,-137,136,54,97,142,610,1310,13],
				["Reinforced High Wheel",39,9,15,-47,-255,128,150,83,86,550,1050,12],
				["Weighted Staff Plant",48,13,19,-21,-78,83,145,109,281,535,1200,15]])
		"bamboo":
			return _table([
				["Bamboo End Tap",23,6,8,8,-137,114,36,33,18,115,40,19],
				["Turning Bamboo Return",27,7,10,3,-131,130,46,41,23,145,50,23],
				["Two-Handed Bamboo Drive",42,11,15,5,-134,148,52,76,39,660,1100,13],
				["Bamboo Side Poke",35,9,12,10,-122,142,38,65,34,485,790,12],
				["Rising Bamboo Lever",33,8,12,-22,-238,113,148,65,83,605,540,13,{"cancel":_link(15,"",["jump","special_u"])}],
				["Bamboo Ankle Sweep",32,8,12,-8,-51,150,50,55,69,415,370,14],
				["Full Bamboo Swing",57,17,22,8,-138,149,52,141,39,780,1780,15,{"anim":"throw_f","action":"swing"}],
				["Bamboo Skyward Press",55,16,22,-38,-261,128,176,133,87,770,1690,15],
				["Circling Low Bamboo",55,16,22,-90,-60,238,59,126,47,705,1550,15],
				["Bamboo Air Wheel",36,7,12,-74,-137,202,62,72,49,485,930,12],
				["Bamboo Air Poke",40,8,13,6,-130,142,44,87,38,570,1190,12],
				["Bamboo Rear Extension",39,9,13,-136,-132,132,48,92,142,590,1270,12],
				["Bamboo High Wheel",37,8,13,-43,-249,120,142,78,86,535,1000,12],
				["Bamboo Pole Plant",45,12,17,-19,-71,75,136,102,280,515,1140,14]])
		_:
			return _table([
				["Wooden End Tap",24,6,9,7,-136,116,38,34,18,115,40,20],
				["Wooden Return Swing",28,7,11,3,-132,132,47,42,23,145,50,24],
				["Two-Handed Wooden Drive",44,11,16,5,-135,151,55,78,39,665,1110,14],
				["Wooden Staff Poke",36,9,13,9,-123,144,40,67,34,490,800,12],
				["Wooden High Lever",34,8,13,-23,-241,115,151,66,83,610,540,14],
				["Wooden Ankle Sweep",33,8,13,-10,-53,155,52,56,69,420,370,14],
				["Wooden Staff Breaker",59,18,24,8,-140,151,52,144,40,785,1800,15],
				["Wooden Overhead Press",56,17,23,-39,-264,130,179,136,87,780,1710,15],
				["Wooden Low Orbit",56,17,23,-75,-61,226,60,131,47,715,1580,15],
				["Wooden Air Turn",37,7,13,-72,-139,203,65,74,49,490,950,12],
				["Wooden Aerial Poke",41,9,14,6,-131,143,46,89,38,575,1210,12],
				["Wooden Rear Extension",40,9,14,-137,-134,133,49,94,142,595,1290,12],
				["Wooden High Wheel",38,8,14,-44,-251,121,143,80,86,540,1020,12],
				["Wooden Staff Plant",46,12,18,-20,-72,76,137,104,280,520,1160,15]])


## Signature weapons of the instructors who joined in 2.0. The sword cuts in
## quick crescents. The spear rewards its point and leaves a long recovery.
## The fans alternate hands and stay close. Both canes hook low and lift; the
## master's version is heavier and slower than the training cane.
static func _master_kit(id: String) -> Dictionary:
	match id:
		"steel_sword":
			return _table([
				["Steel Point",22,5,8,12,-138,114,36,33,17,115,40,19],
				["Returning Crescent",26,6,10,8,-144,128,50,41,22,145,50,24],
				["Turning Crescent Cut",41,10,15,4,-146,146,70,79,41,670,1150,14,{"anim":"throw_f","action":"spin"}],
				["Gliding Point",34,8,12,14,-128,138,38,67,32,490,820,12,{"motion":[{"at":4,"vx":310}]}],
				["Rising Crescent",32,7,12,-20,-242,114,158,66,83,615,560,14,{"cancel":_link(15,"",["jump","special_u"])}],
				["Low Drawing Cut",31,7,12,0,-58,142,56,56,70,425,370,14,{"cancel":_link(15,"",["weapon_light_up","jump"])}],
				["Mountain-Splitting Cut",56,17,22,10,-150,148,72,146,39,790,1840,15,{"anim":"throw_f","action":"swing","motion":[{"at":13,"vx":240}]}],
				["Soaring Crescent",54,16,22,-38,-268,134,186,136,87,785,1740,15],
				["Grounded Half Moon",54,16,22,-70,-64,220,64,130,45,725,1580,15],
				["Airborne Crescent",35,6,12,-66,-146,202,74,74,48,495,950,12],
				["Flying Draw Cut",39,8,13,8,-142,138,64,91,38,585,1240,13,{"motion":[{"at":5,"vx":160,"set":false}]}],
				["Turning Edge",38,8,13,-138,-138,132,56,94,142,600,1310,13],
				["Moonward Cut",36,7,13,-42,-254,118,154,80,86,545,1040,12],
				["Falling Steel",45,12,18,-18,-90,74,154,106,279,530,1200,15]])
		"spear":
			# The point is listed first: when it and the shaft both touch, the point counts.
			return _table([
				["Lead Point",25,6,10,10,-134,148,32,33,16,115,40,21],
				["Drawn Point",30,8,12,8,-138,162,38,41,20,145,50,25,{"action":"thrust"}],
				["Passing Lunge",46,12,17,8,-130,176,46,79,36,670,1130,14],
				["Long Lunge",40,10,14,138,-120,68,34,76,30,505,860,13,{"motion":[{"at":5,"vx":250}],
					"cancel":_link(24,"",["special_d","jump","block"]),
					"also":[[10,14,12,-118,126,32,60,30,465,720,12]]}],
				["Rising Spearhead",35,9,14,-22,-262,118,176,66,84,620,560,14,{"cancel":_link(17,"",["jump","special_u"])}],
				["Low Spear Check",32,7,12,4,-52,174,48,56,68,425,380,14],
				["Committed Thrust",61,19,24,132,-140,74,46,156,38,810,1880,15,{"motion":[{"at":15,"vx":250}],
					"also":[[19,24,10,-138,122,44,115,39,705,1540,14]]}],
				["Skyward Spear",58,18,24,-34,-284,126,198,137,88,785,1730,15],
				["Wide Spear Reap",59,18,24,-118,-62,278,61,132,44,725,1590,15],
				["Turning Shaft",38,8,14,-88,-138,222,62,73,48,490,950,12],
				["Diving Point",43,10,15,8,-128,174,44,91,34,585,1240,13,{"action":"thrust"}],
				["Butt-End Strike",41,10,15,-150,-132,146,48,93,142,590,1290,13],
				["High Point",39,9,15,-30,-272,98,166,81,86,545,1040,12],
				["Falling Spear",48,13,19,-16,-70,64,152,108,280,530,1190,15]])
		"fans":
			return _fan_keys(_table([
				["Opening Fan",20,4,8,6,-138,110,46,30,18,110,35,20,{"action":"swing"}],
				["Alternating Fan",24,5,9,4,-142,120,54,38,23,140,45,24],
				["Twin Crescent",39,9,14,-16,-146,154,74,74,43,645,1080,13,{"anim":"throw_f","action":"spin"}],
				["Flowing Fan Step",33,6,9,6,-136,127,52,30,26,140,45,14,{"action":"swing","motion":[{"at":3,"vx":285}],
					"also":[[12,15,8,-132,132,56,44,34,490,760,12,1]]}],
				["Lifting Breeze",31,7,12,-34,-228,126,150,60,84,585,500,14,{"cancel":_link(14,"",["jump","special_u"])}],
				["Low Fan Circle",29,7,11,-56,-50,180,50,50,72,395,330,14,{"cancel":_link(14,"",["weapon_light_up","jump"])}],
				["Folding Fan Strike",54,16,21,4,-144,134,64,136,40,760,1740,15,{"action":"cross","motion":[{"at":12,"vx":230}]}],
				["Twin Fan Ascent",52,15,21,-58,-250,148,172,129,88,765,1660,14],
				["Ring of Fans",51,15,21,-104,-64,220,64,122,50,695,1500,14],
				["Floating Fan Wheel",34,6,13,-86,-140,188,74,68,50,470,890,11,{"extra":{"float":[4,15,55]}}],
				["Fan Glide Cut",37,7,12,5,-136,133,58,83,37,550,1140,12,{"landing_lag":8}],
				["Rear Fan Sweep",37,8,13,-124,-138,120,58,87,142,570,1220,12],
				["Skyward Fan",35,7,14,-52,-234,126,144,75,86,520,970,11],
				["Settling Fans",43,11,17,-34,-74,92,138,98,281,495,1100,14]]))
		"training_cane":
			return _hooks(_table([
				["Cane Point",23,6,9,11,-138,112,37,34,18,118,40,20],
				["Crook Return",27,7,11,7,-140,126,48,43,22,148,50,24],
				["Turning Cane Drive",42,10,15,5,-144,146,62,81,40,680,1160,14,{"anim":"throw_f","action":"spin"}],
				["Stepping Cane Thrust",34,8,12,12,-126,140,38,69,33,500,830,13,{"motion":[{"at":4,"vx":300}]}],
				["Underhook Lift",33,8,13,-20,-240,114,156,68,84,620,550,14,{"cancel":_link(16,"",["jump","special_u"])}],
				["Ankle Hook",32,8,13,2,-52,138,50,54,112,330,240,16,{"cancel":_link(16,"",["weapon_light_up","jump"])}],
				["Instructor's Cane Strike",57,17,22,10,-146,144,58,148,39,795,1840,15,{"anim":"throw_f","action":"swing"}],
				["Rising Crook",55,17,23,-40,-262,132,182,138,87,790,1740,15],
				["Crook Reap",55,17,23,-74,-62,222,62,131,48,730,1600,15],
				["Air Cane Circle",36,7,13,-70,-142,202,70,75,48,500,965,12],
				["Flying Cane Strike",40,9,14,8,-138,136,56,92,37,595,1260,13],
				["Reverse Crook",39,9,14,-136,-138,130,54,95,142,610,1320,13],
				["High Cane Arc",37,8,14,-44,-250,118,152,81,86,550,1050,12],
				["Planting Cane",46,12,18,-18,-84,74,150,107,280,535,1210,15]]))
		_:
			return _hooks(_table([
				["Quiet Correction",24,6,9,12,-140,116,38,36,17,118,40,21],
				["Turning Handle",28,7,11,8,-142,130,50,45,21,148,50,25],
				["Grandmaster's Drive",44,11,16,6,-146,152,64,86,39,695,1190,14,{"anim":"throw_f","action":"spin"}],
				["Measured Thrust",35,9,13,13,-128,146,40,72,32,510,850,13,{"motion":[{"at":5,"vx":270}]}],
				["Crook Lift",34,8,13,-22,-246,120,162,71,84,630,565,14,{"cancel":_link(16,"",["jump","special_u"])}],
				["Sweeping Hook",33,8,13,-18,-54,164,52,57,114,335,245,16,{"cancel":_link(16,"",["weapon_light_up","jump"])}],
				["Dark Wood Verdict",59,18,23,10,-150,150,62,155,38,815,1890,15,{"anim":"throw_f","action":"swing"}],
				["Heaven-Turning Crook",57,17,23,-46,-270,142,190,144,87,800,1780,15],
				["Circle of Humility",57,17,23,-92,-64,248,64,137,47,740,1640,15],
				["Suspended Cane Circle",37,7,13,-76,-146,214,74,79,48,515,985,12],
				["Descending Judgment",41,9,14,8,-140,142,58,96,37,610,1290,13],
				["Unseen Crook",40,9,14,-142,-140,136,56,99,142,625,1350,13],
				["Heaven Point",38,8,14,-46,-256,122,156,84,86,560,1070,12],
				["Rooted Cane Drop",47,12,18,-20,-88,78,156,111,280,545,1240,15]]))


## Openness of each fan in percent: closed in the windup, open through contact,
## closed again in recovery. The combination alternates hands.
static func _fan_keys(moves: Dictionary) -> Dictionary:
	for attack: String in moves:
		var move: Dictionary = moves[attack]
		var first: int = move.hits[0].from
		var last: int = move.hits[-1].to
		var lead := 100 if attack != "light2" else 0
		var rear := 100 if attack != "light1" else 0
		var keys := [[0, 0, 0], [maxi(1, first - 5), 0, 0]]
		if attack == "light_side":
			# One fan opens for each of the two cuts.
			var second: int = move.hits[-1].from
			keys.append_array([[first, 100, 0], [move.hits[0].to, 100, 0], [second, 35, 100]])
			lead = 35
		else:
			keys.append([first, lead, rear])
		keys.append_array([[last + 2, lead, rear], [mini(int(move.total) - 1, last + 10), 0, 0]])
		move.extra["fan_keys"] = keys
	return moves


## These strokes catch with the curved handle instead of the tip.
static func _hooks(moves: Dictionary) -> Dictionary:
	for attack: String in ["light_up", "light_down", "heavy_up", "heavy_down", "air_b"]:
		moves[attack].extra["hook"] = true
	return moves


## Bows strike with the limbs up close and loose arrows from range. The short
## bow draws fast and keeps the archer walking. The longbow plants the archer
## for a long draw, then hits harder and more than twice as far.
static func _short_bow() -> Dictionary:
	var moves := _table([
		["Upper Limb Check",22,5,8,8,-136,102,40,28,18,110,35,19,{"action":"swing"}],
		["Lower Limb Return",26,6,10,6,-138,114,46,35,23,140,45,24],
		["",40,10,14,0,0,1,1,1,0,0,0,1],
		["",33,10,10,0,0,1,1,1,0,0,0,1],
		["Rising Limb",32,7,12,-18,-226,106,142,58,83,585,520,13,{"cancel":_link(15,"",["jump","special_u"])}],
		["Low Limb Sweep",31,7,12,-10,-52,138,50,49,70,400,350,14],
		["",49,16,16,0,0,1,1,1,0,0,0,1],
		["Skyward Release",52,14,19,-30,-240,116,158,96,87,740,1480,14],
		["",48,15,15,0,0,1,1,1,0,0,0,1],
		["Turning Bow",34,6,12,-66,-138,186,66,66,48,470,890,11],
		["",38,10,10,0,0,1,1,1,0,0,0,1],
		["Rear Limb Strike",37,8,13,-118,-134,114,50,84,142,560,1200,12],
		["High Limb Arc",35,7,13,-40,-234,108,142,73,86,515,960,11],
		["",42,12,12,0,0,1,1,1,0,0,0,1]])
	var arrow := {"x": 58, "y": -118, "w": 46, "h": 12, "vx": 1260, "range": 520, "gravity": 260, "falloff_at": 65, "falloff_pct": 75, "move_pct": 80}
	moves["light3"] = _shot("Close Release", 40, 10, 3, arrow, [60, 38, 640, 1040, 13], {"vx": 1180}, {"motion": [{"at": 4, "vx": 120}]})
	moves["light_side"] = _shot("Quick Arrow", 33, 10, 3, arrow, [48, 32, 430, 640, 12])
	moves["heavy_side"] = _shot("Drawn Arrow", 49, 16, 5, arrow, [92, 38, 690, 1430, 14])
	moves["heavy_down"] = _shot("Pinning Arrow", 48, 15, 5, arrow, [86, 58, 610, 1240, 15], {"vx": 1120, "vy": 330, "angle": -16, "gravity": 0})
	moves["air_f"] = _shot("Flying Arrow", 38, 10, 3, arrow, [62, 37, 510, 980, 12], {"y": -106, "vy": 60, "angle": -3}, {"landing_lag": 9})
	moves["air_d"] = _shot("Diving Arrow", 42, 12, 4, arrow, [78, 281, 460, 980, 14], STEEP, {"landing_lag": 12})
	_overhead(moves["heavy_up"], arrow, 22, [62, 88, 560, 1080, 13], {"range": 420})
	return moves


static func _longbow() -> Dictionary:
	var moves := _table([
		["Longbow Limb Check",26,7,10,8,-140,114,42,33,18,118,40,21,{"action":"swing"}],
		["Sweeping Lower Limb",31,8,12,6,-142,126,48,42,22,150,50,27],
		["",50,13,17,0,0,1,1,1,0,0,0,1],
		["",51,20,20,0,0,1,1,1,0,0,0,1],
		["Rising Longbow",37,9,14,-24,-256,118,170,67,83,615,560,14,{"cancel":_link(17,"",["jump","special_u"])}],
		["Long Limb Sweep",36,9,14,-16,-56,166,54,58,69,430,390,15],
		["",74,28,28,0,0,1,1,1,0,0,0,1],
		["Skyward Longbow",66,18,23,-40,-268,132,184,112,87,770,1600,15],
		["",72,26,26,0,0,1,1,1,0,0,0,1],
		["Longbow Wheel",39,8,14,-82,-142,214,70,75,48,495,960,12],
		["",50,17,17,0,0,1,1,1,0,0,0,1],
		["Rear Longbow Strike",42,10,15,-142,-138,138,54,94,142,595,1290,13],
		["High Longbow Arc",40,9,15,-48,-258,124,158,82,86,545,1040,12],
		["",53,18,18,0,0,1,1,1,0,0,0,1]])
	var arrow := {"x": 66, "y": -124, "w": 58, "h": 12, "vx": 1720, "range": 1180, "gravity": 150, "falloff_at": 85, "falloff_pct": 90, "move_pct": 25}
	moves["light3"] = _shot("Half-Draw Release", 50, 13, 6, arrow, [76, 38, 680, 1150, 14], {"vx": 1500}, {"motion": [{"at": 5, "vx": 110}]})
	moves["light_side"] = _shot("Measured Arrow", 51, 20, 5, arrow, [82, 33, 540, 960, 13])
	moves["heavy_side"] = _shot("Full-Draw Arrow", 74, 28, 7, arrow, [158, 38, 825, 1900, 15])
	moves["heavy_down"] = _shot("Grounding Arrow", 72, 26, 7, arrow, [142, 56, 740, 1640, 16], {"vx": 1560, "vy": 430, "angle": -15, "gravity": 0})
	# The archer hangs while the opponent falls, so a level shot would pass overhead.
	moves["air_f"] = _shot("Suspended Arrow", 48, 15, 4, arrow, [98, 37, 610, 1290, 13], {"y": -96, "vy": 150, "angle": -5}, {"landing_lag": 15, "extra": {"float": [7, 15, 75]}})
	moves["air_d"] = _shot("Falling Arrow", 53, 18, 5, arrow, [118, 281, 550, 1260, 15], STEEP, {"landing_lag": 18})
	_overhead(moves["heavy_up"], arrow, 29, [92, 88, 690, 1420, 14], {"range": 760})
	return moves


## Straight down past the archer's own feet, with just enough slope to clear them.
const STEEP := {"x": 14, "y": -66, "w": 22, "h": 46, "vx": 130, "vy": 1240, "angle": -84, "gravity": 0}


## result is [damage, angle, base, growth, stun]. The archer can walk while the
## string is drawn, at the bow's own pace. Frame 1 is the extended bow arm.
static func _shot(label: String, total: int, at: int, draw: int, arrow: Dictionary, result: Array,
		changes: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	var move := {"name": label, "anim": "light1", "total": total, "iasa": total - mini(5, total / 8),
		"keys": [[0, 0], [at, 1], [at + 7, 2]], "hits": [], "extra": {}}
	move.merge(options, true)
	move["extra"]["weapon_action"] = "shoot"
	move["extra"]["aim"] = {"from": 1, "to": at + 3, "move_pct": arrow["move_pct"], "tilt": 0 if changes.has("vy") else 30}
	_nock(move, arrow, at, draw, result, changes)
	return move


## The upward release follows the rising limb, so it covers the same column.
static func _overhead(move: Dictionary, arrow: Dictionary, at: int, result: Array, changes: Dictionary) -> void:
	var up := {"x": 22, "y": -206, "w": 14, "h": 46, "vx": 90, "vy": -int(arrow["vx"]), "angle": 86}
	up.merge(changes, true)
	_nock(move, arrow, at, int(move["hits"][0]["to"]) - 3, result, up)


static func _nock(move: Dictionary, arrow: Dictionary, at: int, draw: int, result: Array, changes: Dictionary) -> void:
	var shot := {"at": at, "vy": 0, "angle": 0, "dmg": result[0], "hit_angle": result[1], "base_kb": result[2], "growth": result[3], "hitstun": result[4]}
	shot.merge(arrow)
	shot.merge(changes, true)
	shot.erase("move_pct")
	move["extra"]["projectile"] = shot
	move["extra"]["bow"] = {"draw": draw, "full": at - 4, "release": at}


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
		"heavy_side": _move("Long Staff Breaker", "light2", "thrust", 57, [
			_hit(18, 21, [14, -135, 218, 45], 116, 39, 720, 1660, 14)],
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
			_hit(8, 12, [-113, -134, 111, 48], 110, 142, 640, 1480, 12)],
			{"motion": [{"at": 3, "vx": -285, "set": false}], "landing_lag": 13}),
		"air_u": _move("Skyward Blades", "air_u", "rise", 39, [
			_hit(7, 13, [-10, -199, 81, 131], 94, 85, 570, 1110, 12)], {"landing_lag": 11}),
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
			{"motion": [{"at": 5, "vx": 200, "vy": -350}], "landing_lag": 7}),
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


## Noel and future characters without a dedicated style get a short training staff.
## The simple straight combination has generous links, with no automatic jumps.
static func _training_staff() -> Dictionary:
	return {
		"light1": _move("Staff Tap", "light1", "thrust", 24, [
			_hit(5, 8, [8, -137, 112, 36], 34, 18, 150, 45, 18)],
			{"cancel": _link(11, COMBO[1], ["weapon_light_down", "grab"])}),
		"light2": _move("Return Tap", "light2", "swing", 28, [
			_hit(7, 10, [4, -130, 125, 42], 40, 22, 170, 65, 23)],
			{"motion": [{"at": 4, "vx": 205}], "cancel": _link(13, COMBO[2], ["weapon_light_up", "special_n"])}),
		"light3": _move("Two-Handed Push", "grab", "thrust", 43, [
			_hit(11, 15, [6, -132, 138, 46], 78, 38, 660, 1140, 13)],
			{"motion": [{"at": 8, "vx": 300}]}),
		"light_side": _move("Long Poke", "grab", "thrust", 33, [
			_hit(8, 12, [10, -122, 142, 38], 69, 36, 500, 810, 12)],
			{"motion": [{"at": 4, "vx": 240}]}),
		"light_up": _move("Staff Lift", "light_up", "rise", 34, [
			_hit(9, 13, [-12, -236, 86, 142], 65, 81, 605, 600, 12)],
			{"cancel": _link(17, "", ["jump", "special_u"])}),
		"light_down": _move("Ankle Tap", "light_down", "sweep", 32, [
			_hit(8, 11, [2, -39, 121, 38], 54, 69, 420, 390, 13)]),
		"heavy_side": _move("Braced Thrust", "light2", "thrust", 56, [
			_hit(16, 21, [10, -141, 160, 46], 143, 41, 805, 1870, 15)],
			{"motion": [{"at": 14, "vx": 235}]}),
		"heavy_up": _move("Overhead Press", "throw_u", "rise", 55, [
			_hit(16, 21, [-42, -255, 128, 174], 135, 87, 780, 1740, 14)]),
		"heavy_down": _move("Low Staff Swing", "light_down", "sweep", 54, [
			_hit(16, 21, [-14, -57, 151, 56], 130, 51, 720, 1560, 14)]),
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
